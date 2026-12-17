-- 仓库根目录执行 .\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_experience.lua
-- 纯逻辑回归。读取正式配置、经验系统和事件总线，以 Lua 模拟原生击杀、升级、同步接口。
local root = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(root .. "jiudou/" .. path .. ".lua") end
local function noop() end
local function identity(value) return value end
local function yes() return true end
local death, victim, killer
local jass = {
    CreateTrigger = function() return {} end, DestroyTrigger = noop,
    TriggerAddAction = function(trigger, callback) trigger.action = callback end,
    TriggerRegisterPlayerUnitEvent = function(trigger) death = trigger end,
    Player = identity, GetPlayerId = identity, GetHandleId = function(u) return u.id end,
    GetLocalPlayer = function() return 0 end, GetOwningPlayer = function(u) return u.owner end,
    GetDyingUnit = function() return victim end, GetKillingUnit = function() return killer end,
    GetHeroLevel = function(hero) return hero.level end,
    GetHeroSkillPoints = function(hero) return hero.skillPoints end,
    SetHeroLevel = function(hero, level)
        assert(level == hero.level + 1)
        hero.level = level
        if level <= (hero.nativePointLimit or math.huge) then hero.skillPoints = hero.skillPoints + 1 end
    end,
    SetPlayerHandicapXP = noop, SetHeroXP = noop,
}
J = {Common = jass}
load("core/00_namespace")
local core = JiuDou.core
core.log = {error = function(fmt, ...) error(string.format(fmt, ...)) end}
for _, name in ipairs({"20_event_bus", "30_resource", "85_lifecycle"}) do load("core/" .. name) end
for _, name in ipairs({"experience", "units", "regions", "abilities", "buffs", "boss_affixes"}) do
    dofile(root .. "config/" .. name .. ".lua")
end
local xp_trigger, xp_message
JiuDou.publish("platform.sync", {
    is_available = yes,
    register_sync_data = function(trigger) xp_trigger = trigger return true end,
    send_sync_data = function(_, message)
        xp_message = message
        xp_trigger.action()
        return true
    end,
    get_sync_player = function() return 0 end,
    get_sync_data = function() return xp_message end,
})
JiuDou.publish("gameplay.hero.stats", {refresh = noop})
load("gameplay/runMode/config")
load("gameplay/monster/config")
load("gameplay/experience/sync")
local formula = load("gameplay/experience/formula")
local xp = load("gameplay/experience/main")
local units = JiuDou.config.units
local levels = JiuDou.config.experience.levels

local function level_of(total)
    for i = 1, JiuDou.config.experience.settings.maxLevel - 1 do
        total = total - levels[tostring(i)].requiredExp
        if total < 0 then return i end
    end
    return JiuDou.config.experience.settings.maxLevel
end

-- 快速成长不封顶。开局段在6分钟时恢复原值。
assert(formula.opening_pool(0, 0, 0) == 0)
assert(formula.opening_pool(12, 0, 100) == 12)
assert(formula.opening_pool(60, 180, 400) == 60)
assert(formula.opening_pool(12, 60, 1800) == 3)
assert(formula.opening_pool(1, 60, 1800) == 1)
local before = 0
for tick = 0, 1440 do
    local adjusted = formula.opening_pool(300, tick / 4, 5000)
    assert(adjusted >= before and adjusted <= 300)
    if tick > 0 then assert(adjusted - before <= 2, "跨帧恢复不平滑") end
    before = adjusted
end
assert(before == 300 and formula.opening_pool(300, 900, 10000) == 300)
local fast = 0
for _ = 1, 400 do fast = fast + formula.opening_pool(15, 180, fast) end
assert(level_of(fast) > 8, "不能硬锁等级")
local split = formula.split_by_damage(15, {[1] = 50, [0] = 50})
assert(split[0] == 8 and split[1] == 7)

-- 每段阈值上沿不降速，超前一整级到达 25% 下限。两端的45秒平滑过渡。
local curve = assert(formula.pacing_curve(levels))
for stage=2,20 do
    assert(formula.stage_pool(400,180,4000,curve,stage)==100)
    assert(formula.stage_pool(400,450,4000,curve,stage)==250)
    assert(formula.stage_pool(400,540,4000,curve,stage)==400)
    assert(formula.stage_pool(400,450,0,curve,stage)==400)
end
local function reward(t, xp) return formula.monster_pool(400, t, xp, curve) end
for i, level in ipairs({9,12,15,18,22,25}) do
    local t, point = 360 + (i - 1) * 180, curve[i]
    assert(level_of(point.xp) == level and level_of(point.xp - 1) == level - 1)
    assert(point.width == levels[tostring(level - 1)].requiredExp)
    assert(reward(t, point.xp) == 400)
    if i > 1 and i < #curve then
        assert(reward(t, point.xp + point.width / 2) == 250)
        assert(reward(t, point.xp + point.width) == 100)
    end
    if i > 1 then
        local prev = curve[i - 1]
        local midpoint = (prev.xp + point.xp) / 2
        assert(reward(t - 90, midpoint) == 400)
        assert(reward(t - 90, midpoint + (prev.width + point.width) / 2) == 100)
    end
end
local cap = curve[#curve].xp
assert(cap == 12840)
assert(reward(360, 10000) == 400 and reward(382.5, 10000) == 250 and reward(405, 10000) == 100)
assert(reward(1215, cap - 1) < reward(1237.5, cap - 1) and reward(1237.5, cap - 1) < 400)
assert(reward(1260, cap - 1) == 400 and reward(1261, cap - 1) == 400)
for _,t in ipairs({30, 405, 900, 1215, 1237.5}) do
    assert(reward(t, cap) == 400 and reward(t, cap + 1500) == 400, "满级溢出经验不可降速")
end

-- 原始样本来自 outputs/JiuDou-RC-20261212/logs 中各自第 720 / 1440 帧累计经验。
-- 缺少逐次击杀时间，分两段等速投放；此处仅检验经验曲线，不能预测实际击杀速度和生存率。
local traces = {
    {"East", 1896, 3303}, {"West", 1788, 3507},
    {"Monkey", 1692, 2469}, {"Bull", 1704, 3045},
}
for _, sample in ipairs(traces) do
    local total, raw = 0, 0
    for stage = 1, 2 do
        local original = sample[stage + 1] - raw
        local amount = formula.base_reward(units, "N" .. stage .. "M1")
        assert(amount > 0)
        for part = 0, original - 1, amount do
            local time = (stage - 1 + part / original) * 180
            total = total + formula.opening_pool(math.min(amount, original - part), time, total)
        end
        raw = sample[stage + 1]
    end
    local projected = level_of(total)
    print(string.format("%s 6m estimate: %d XP L%d -> %d XP L%d", sample[1], raw, level_of(raw), total, projected))
    assert(projected >= 5 and projected <= 8)
end

-- 以下检查实际模块的难度开关、分配顺序、时钟、多人和下一局清理。
local a, b = {id = 10, owner = 0}, {id = 11, owner = 1}
local function total(hero) return xp.get_snapshot(hero).totalExp end
local function start(mode, level, training)
    core.lifecycle.begin("test")
    a.level, a.skillPoints, b.level, b.skillPoints = 1, 1, 1, 1
    local selection = {category = training and "TRAINING" or "PVE", modeId = mode, level = level}
    assert(xp.start(selection, {{playerId = 0, unit = a}, {playerId = 1, unit = b}}))
    assert(total(a) == 0 and total(b) == 0)
end
local function clock(seconds)
    core.events.emit("pve.tick", {tick = seconds * 4, elapsed = seconds})
end
local function kill(kind, code, source, first, second)
    victim, killer = {}, source
    assert(xp.register_monster(victim, kind, code, 1, 100))
    if first then core.events.emit("combat.damage", {source = a, target = victim, amount = first}) end
    if second then core.events.emit("combat.damage", {source = b, target = victim, amount = second}) end
    death.action()
    death.action()
end

start(1, 1)
clock(60)
assert(xp.grant(0, 800) and total(a) == 800)
kill("normal", "N1M1", a)
assert(total(a) == 803)
-- 低进度玩家参与击杀，共享池不受高进度队友压低。有效伤害裁定 60:40。
kill("elite", "E1M1", a, 60, 90)
assert(total(a) == 839 and total(b) == 24)
assert(xp.grant(1, 800) and xp.set_bonus_source(1, "test", 50))
kill("elite", "E1M1", a, 60, 40)
assert(total(a) == 848 and total(b) == 833)
kill("boss", "B1M1", a)
assert(total(a) == 923)
clock(360)
kill("normal", "N1M1", a)
assert(total(a) == 935 and a.level == 7)
kill("boss", "B1M1", b, 25, 75)
assert(total(a) == 1010 and total(b) == 1170)
clock(900)
assert(xp.grant(0, 9000))
kill("normal", "N1M1", a)
assert(total(a) == 10013)
kill("elite", "E1M1", b, 60, 40)
assert(total(a) == 10049 and total(b) == 1206)
clock(1260)
kill("normal", "N1M1", a)
assert(total(a) == 10061)

-- 满级英雄按原份额拿溢出经验，不能让同队的未满级超前者一起免除降速。
start(1, 1)
clock(900)
assert(xp.grant(0, cap) and xp.grant(1, 10000))
kill("normal", "N1M1", a)
assert(xp.get_overflow(a) == 12)
kill("elite", "E1M1", a, 60, 40)
assert(xp.get_overflow(a) == 48 and total(b) == 10006)
kill("boss", "B1M1", b, 40, 60)
assert(xp.get_overflow(a) == 168 and total(b) == 10051)
assert(xp.grant(1, cap - total(b)))
kill("boss", "B1M1", b, 40, 60)
assert(xp.get_overflow(a) == 288 and xp.get_overflow(b) == 180)

for _, spec in ipairs({{1, 2}, {1, 10}, {2, 1}, {2, 10}, {1, 1, true}}) do
    start(spec[1], spec[2], spec[3])
    clock(60)
    assert(xp.grant(0, 900))
    kill("normal", "N1M1", a)
    local early = spec[3] and 912 or 903
    assert(total(a) == early, "所有PVE关卡调节超前经验，训练场保持全额")
    clock(900)
    assert(xp.grant(0, 9000))
    kill("normal", "N1M1", a)
    assert(total(a) == early + 9012)
end
start(1, 1)
assert(xp.grant(0, 800))
kill("normal", "N1M1", a)
assert(total(a) == 803, "下一局不能沿用上局时钟")

-- 一次跨多级时，原生发的点不能重复发，原生停发后仍应每级获得一点。
local until_14 = 0
for level=1,13 do until_14 = until_14 + levels[tostring(level)].requiredExp end
for _, mode in ipairs({"PVE", "TRAINING"}) do
    start(1, 1, mode == "TRAINING")
    a.nativePointLimit = 14
    assert(xp.grant(0, until_14) and a.level == 14 and a.skillPoints == 14)
    assert(xp.get_extra_skill_points(a) == 0)
    a.skillPoints = 0
    assert(xp.grant(0, levels["14"].requiredExp) and a.level == 15 and a.skillPoints == 0)
    assert(xp.get_extra_skill_points(a) == 1)
    assert(xp.grant(0, cap - total(a)) and a.level == 25 and xp.get_extra_skill_points(a) == 11)
    xp_trigger.action()
    assert(xp.get_extra_skill_points(a) == 11 and xp.get_extra_skill_points(b) == 0 and b.skillPoints == 1,
        "经验回执重放不能重复发点或影响队友")
    assert(xp.modify_extra_skill_points(a, -1) and xp.get_extra_skill_points(a) == 10)
    assert(xp.modify_extra_skill_points(a, 1) and xp.get_extra_skill_points(a) == 11)
    assert(not xp.modify_extra_skill_points(b, -1))
    assert(xp.grant(0, 8000) and a.level == 50 and total(a) == 20840)
    assert(xp.get_extra_skill_points(a) == 36 and not xp.grant(0, 1))
    xp_trigger.action()
    assert(xp.get_extra_skill_points(a) == 36)
end
assert(core.lifecycle.finish())
for _, name in ipairs({"combat.damage", "pve.tick"}) do
    local _, count = core.events.emit(name, {})
    assert(count == 0, "局末不能残留事件监听")
end
print("Experience smoke OK: 4 traces, smooth ramp, splits, bonuses, training and mode isolation")
