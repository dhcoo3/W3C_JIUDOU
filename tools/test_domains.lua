-- 仓库根目录执行 .\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_domains.lua
-- 真实项目配置、随机流、事件总线、生命周期和九域代码。用两个模拟玩家验证同步请求，
-- 用帧的归一化边界检查 4:3 布局；无法验证字体渲染、引擎寻路或真实网络时序。
local root = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(root .. "jiudou/" .. path .. ".lua") end
local function noop() end
local function identity(x) return x end
local j = {}
J = {Common = j}
load("core/00_namespace")
local core = JiuDou.core
core.log = {error = function(message, ...) error(string.format(message, ...)) end}
for _, file in ipairs({"20_event_bus", "30_resource", "40_random", "85_lifecycle"}) do load("core/" .. file) end
for _, file in ipairs({"regions", "units", "abilities", "buffs", "boss_affixes", "equipment"}) do
    dofile(root .. "config/" .. file .. ".lua")
end
for _, file in ipairs({"runMode/config", "monster/config", "hero/attribute/native_projector",
        "adventure/field", "domain/panel", "domain/blessings"}) do load("gameplay/" .. file) end
local domain = load("gameplay/domain/main")
local function mock(path, value) JiuDou.publish("gameplay." .. path, value) end

-- 只保留九域使用的原生接口。按事件类型区分触发器，允许同一进程反复开局。
local triggers, frames, roster = {}, {}, {}
local sender, viewer, dying, enemy, command, message, lastPing
local summons, bolts, slows, relics, gold, level, refresh = 0, 0, 0, 0, 0, 1, 0
local hero, second, pending, deadline, watching, left
local boss = {hp = 100, x = 781, y = 276}
j.EVENT_PLAYER_UNIT_DEATH, j.EVENT_PLAYER_UNIT_SPELL_EFFECT = "death", "spell"
j.PLAYER_SLOT_STATE_PLAYING, j.UNIT_STATE_LIFE, j.UNIT_STATE_MAX_LIFE = 1, 0, 1
j.CreateTrigger = function() return {} end
j.TriggerAddAction = function(t, fn) t.action = fn end
j.TriggerRegisterPlayerUnitEvent = function(t, _, event) triggers[event] = t end
j.TriggerRegisterPlayerChatEvent = function(t) triggers.chat = t end
j.DestroyTrigger = function(t) t.action = nil end
j.GetEventPlayerChatString = function() return command end
j.GetTriggerPlayer = function() return sender end
j.Player, j.GetPlayerId = identity, identity
j.GetLocalPlayer = function() return viewer end
j.GetPlayerSlotState = function(id) return left == id and 0 or 1 end
j.GetDyingUnit = function() return dying end
j.GetTriggerUnit = function() return hero end
j.GetOwningPlayer = function(u) return u.owner end
j.GetHandleId = function(u) return u.handle end
j.GetUnitState = function(u, key) return key == 1 and 100 or u.hp end
j.GetWidgetLife = function(u) return u.hp end
j.GetUnitX = function(u) return u.x end
j.GetUnitY = function(u) return u.y end
j.CreateUnit = function(id, rawcode, x, y)
    assert(rawcode and rawcode > 0)
    local u = {owner = id, x = x, y = y, hp = 100, handle = #roster + 1}
    roster[#roster + 1] = u
    if id == 12 then summons = summons + 1 end
    return u
end
j.RemoveUnit = function(u) u.hp = 0 end
j.GetUnitAbilityLevel = function(u) return u.skill and 1 or 0 end
j.UnitAddAbility = function(u, id) u.skill = id return true end
j.UnitRemoveAbility = function(u, id) assert(u.skill == id) u.skill = nil end
j.AddSpecialEffectTarget, j.AddSpecialEffect, j.AddLightning = identity, identity, identity
j.DestroyEffect, j.DestroyLightning, j.UnitShareVision, j.SetUnitScale = noop, noop, noop, noop
j.DisplayTimedTextToPlayer = noop
j.GetEnumUnit = function() return enemy end
j.CreateGroup = function() return {} end
j.DestroyGroup, j.GroupEnumUnitsInRange = noop, noop
j.ForGroup = function(_, fn) if enemy then fn() end end
j.IssueTargetOrder = function(_, order, target)
    assert(order == "cripple" and target == enemy)
    slows = slows + 1
end
j.PingMinimap = function(x, y) lastPing = {x = x, y = y} end

local hud = dofile("tools/hud_frames.lua")

local function hit(unit, basic)
    local _, count = core.events.emit("combat.damage", {
        source = hero, target = unit, amount = 12, isBasicAttack = basic,
    })
    assert(count == 1, "战斗事件重复订阅或丢失")
end
local function receive(id, payload)
    sender, message = id, payload
    triggers.sync.action()
end
JiuDou.publish("platform.sync", {
    register_sync_data = function(t) triggers.sync = t return true end,
    send_sync_data = function(_, payload) receive(viewer, payload) return true end,
    get_sync_data = function() return message end, get_sync_player = function() return sender end,
})
mock("combat.damage", {register_target = noop, deal = function(_, unit, amount, _, origin)
    assert(amount > 0)
    assert(origin == "blessing.thunder" or origin == "blessing.shadow" or origin == "blessing.fire")
    bolts = bolts + 1
    hit(unit, false)
end})
mock("combat.skill_damage", {calculate = function(_, attribute, multiplier, bonus)
    assert(attribute == "primary" and multiplier > 0 and bonus == 15)
    return 10
end})
mock("gold.main", {add = function(_, amount) gold = gold + amount end})
mock("rogue.main", {grant_refresh_count = function(_, n) refresh = refresh + n end,
    get_common_value = function(_, key) assert(key == "skill_damage_percent") return 15 end})
mock("rogue.state", {get_by_hero = function() return {currentOffer = pending} end})
mock("evolution.main", {pending = function() return false end})
mock("runMode.match", {respawn_at = function() return deadline end, is_spectating = function() return watching end})
mock("adventure.main", {
    grant_relic = function() relics = relics + 1 end, get_boss = function() return boss end,
    get_quest_target = function() return 802, 302 end,
})
mock("experience.main", {get_snapshot = function() return {level = level, maxLevel = 25} end})
local templateId, template = next(JiuDou.config.equipment.templates)
local item = {uid = 1, level = template.level, templateId = templateId, stats = {}}
mock("equipment.instance", {get_item_in_slot = function() return item end, get_by_item = identity})
mock("equipment.stats", {refresh = noop})

local now, summary
local function start(seed, localId, houyi, solo)
    core.lifecycle.begin("test")
    triggers, roster, frames, viewer, sender = {}, {}, {}, localId, 0
    hud.frames = frames
    now, summary = 0, {kills = 0, killed = {}, limit = 1800}
    hero = houyi and j.CreateUnit(0, 1, 5328, -1200) or j.CreateUnit(0, 1, -5000, 3000)
    second = j.CreateUnit(1, 2, 0, 0)
    assert(domain.start({category = "PVE", level = 1, modeId = 1}, {
        {playerId = 0, unit = hero, blockId = houyi and 6 or 1, hero = houyi and {rawcode = "H0N0"} or nil},
        not solo and {playerId = 1, unit = second, blockId = 5} or nil,
    }, seed))
    local ids, n = {}, 0
    for key in domain.summary():gmatch(",(%a+)0") do
        n = n + 1
        assert(not ids[key])
        ids[key] = n
    end
    assert(n == 9 and domain.result(0).count == 0)
    return ids
end

local function step(dt)
    now = now + dt
    domain.tick(2, now, summary)
end
local function death(unit)
    dying, unit.hp = unit, 0
    triggers.death.action()
end
local function includes(frame, text)
    assert(frames[frame].value:find(text, 1, true), frame .. " 缺少 " .. text .. "，实际为 " .. frames[frame].value)
end
local function click(name)
    if name:match("^grid") and not frames.drawer.visible then frames.toggle.click() end
    frames[name].click()
end

-- 双视角重新开局，路线与刷怪公用随机数不应受客户端选择、复开及界面操作影响。
core.random.seed(12345)
for seed = 1, 80 do
    start(seed, 0)
    local snapshot = domain.summary()
    click("objective")
    assert(snapshot == domain.summary())
    start(seed, 1)
    assert(snapshot == domain.summary() and core.random.state == 12345)
    includes("tracker", "5区")
end
print("80 seeds x 2 local players OK")

-- 后羿同种子、同一出生点，正常分配产生雷霆和寒冰。用实际按钮选路，不注入祝福。
local function opening(key, id, name)
    local route = start(328732308, 0, true)
    assert(route.thunder == 6 and route.ice == 5)
    assert(frames.thunder.visible and frames.ice.visible and not frames.objective.visible)
    includes("thunder", "6区雷霆")
    includes("thunder", "普攻连锁")
    includes("ice", "5区寒冰")
    includes("ice", "技能减速")
    includes("boss", "1区狼王")
    local initial = domain.summary()
    local target = {hp = 100, x = id == 6 and 5000 or 80, y = -816}
    core.events.emit("pve.elite_spawn", {id = 10, blockId = id, unit = target})
    command = "-d" .. id
    triggers.chat.action()
    includes("tracker", "追" .. id .. "区")
    click(key == "thunder" and "ice" or "thunder")
    step(29.5)
    click(key)
    assert(lastPing.x == target.x and domain.summary() == initial)
    step(0.5)
    assert(not frames.thunder.visible and not frames.ice.visible and frames.objective.visible)
    includes("tracker", "追" .. id .. "区")
    hero.x, hero.y = target.x, target.y
    for i = 1, 10 do
        domain.on_kill("elite", id, 0, target.x, target.y)
        step(7)
    end
    includes("objective", "击败守护者")
    click("objective")
    local guardian = roster[#roster]
    assert(lastPing.x == guardian.x)
    death(guardian)
    step(0.5)
    includes("objective", name .. "生效")
    assert(domain.result(0).route == tostring(id) and domain.has_blessing(1, key))
    enemy = j.CreateUnit(12, 3, target.x, target.y)
    local beforeBolt, beforeSlow = bolts, slows
    for _ = 1, 5 do hit(enemy, true) end
    for _ = 1, 3 do hit(enemy, false) end
    step(0.25)
    assert(bolts - beforeBolt == (key == "thunder" and 1 or 0))
    assert(slows - beforeSlow == (key == "ice" and 1 or 0))
    step(10)
    includes("objective", key == "thunder" and "连续普攻" or "聚怪施法")
    click("objective")
    assert(lastPing.x == boss.x)
    step(160 - now)
    includes("objective", "横移躲冲锋")
    summary.kills, summary.killed[1] = 1, true
    step(1)
    includes("boss", "第2区")
    includes("objective", "下一站")
    return initial
end
local firstLayout = opening("thunder", 6, "雷霆")
assert(opening("ice", 5, "寒冰") == firstLayout)
bolts, slows, enemy = 0, 0, nil
print("Houyi opening seed 328732308: thunder 6, ice 5, distinct effects and first boss guidance OK")

local ids = start(328732114, 0)
assert(not frames.thunder.visible and not frames.ice.visible and frames.objective.visible)
assert(ids.shadow == 6 and ids.ice == 3 and ids.thunder == 1)
assert(not frames.drawer.visible)
for key, frame in pairs(frames) do
    if key=="toggle" or key=="glow" or key=="icon" or key=="shade" or key=="label" then
        assert(frame.left>0.64 and frame.left+frame.width<0.72 and frame.top>=0.38 and frame.top+frame.height<0.45,key)
    elseif key == "boss" or key == "bossBar" then
        assert(math.abs(frame.left + frame.width/2 - 0.4) < 1e-6 and frame.top >= 0.049 and frame.top < 0.06, key)
    else
        assert(frame.left >= 0 and frame.left + frame.width <= 0.28, key)
        assert(frame.top >= 0.079 and frame.top + frame.height <= 0.410, key)
    end
end
assert(frames.root.height < 0.055 and frames.drawer.left + frames.drawer.width < frames.toggle.left)
assert(frames.tracker.top + frames.tracker.height < frames.objective.top)
local hud = UIKit("jiudou_combat")
hud:open_drawer(hud, function() hud:release_drawer(hud) end, true)
assert(not frames.tracker:isShow() and frames.toggle:isShow() and frames.boss:isShow())
hud:close_meta()
assert(frames.tracker:isShow())
local banner = UIKit("jiudou_cataclysm")
banner:show()
assert(not frames.boss:isShow())
banner:hide()
assert(frames.boss:isShow())
includes("tracker", "连锁闪电")
includes("objective", "精英+10")
click("boss")
assert(lastPing.x == boss.x)
local far = {hp = 100, x = -3000, y = 4020}
local near = {hp = 100, x = -4800, y = 3080}
core.events.emit("pve.elite_spawn", {id = 1, blockId = 1, unit = near})
core.events.emit("pve.elite_spawn", {id = 2, blockId = 1, unit = far})
click("tracker")
assert(lastPing.x == near.x)
near.hp = 0
click("tracker")
assert(lastPing.x == far.x)
click("objective")
includes("tracker", "追")
click("toggle")
assert(frames.drawer.visible)
local attributes = UIKit("jiudou_hero_attributes")
attributes:show()
assert(attributes:is_visible() and not frames.drawer.visible)
click("toggle")
assert(frames.drawer.visible and not attributes:is_visible())
pending = {}
step(0.5)
assert(not frames.drawer.visible)
pending = nil
click("toggle")
step(12)
assert(not frames.drawer.visible)
domain.set_objective("追宝")
step(0.5)
click("objective")
assert(lastPing.x == 802)
domain.set_objective("")
hero.hp, deadline = 0, now + 10
step(0.5)
includes("objective", "00:10")
deadline, watching = nil, true
step(0.5)
includes("objective", "观战")
hero.hp, watching = 100, nil
print("4:3 bounds, elite, route, quest, modal and respawn OK")

-- 出生区与英雄、死亡点刻意错开，两个玩家同一帧越线只能生成一个守护者。
local function capture(key)
    local id, before = ids[key], summons
    domain.on_kill("boss", id, 1)
    domain.on_kill("special", id, 1)
    domain.on_kill("normal", id, nil)
    for i = 1, 9 do
        domain.on_kill("elite", id, 0, 0, 0)
        domain.on_kill("normal", id, 1, -5000, 3000)
    end
    assert(summons == before)
    click("grid" .. id)
    includes("tracker", "99/100")
    domain.on_kill("normal", id, 1, -5000, 3000)
    domain.on_kill("elite", id, 0, 0, 0)
    assert(summons == before + 1)
    local guardian = roster[#roster]
    step(0.5)
    click("tracker")
    assert(lastPing.x == guardian.x and lastPing.y == guardian.y)
    death(guardian)
    death(guardian)
    domain.on_kill("elite", id, 0)
    assert(summons == before + 1)
    step(0.5)
end
capture("ice")
includes("objective", "寒冰生效")
assert(domain.result(1).route == "3")
step(11)
includes("objective", "聚怪施法")
capture("thunder")
assert(domain.has_blessing(1, "ice") and domain.has_blessing(0, "thunder"))
assert(domain.result(0).blessings == "寒冰、雷霆")
for _, key in ipairs({"life", "wisdom", "fire", "shadow", "forge", "chaos", "greed"}) do capture(key) end
assert(domain.result(0).count == 9 and domain.result(0).route == domain.result(1).route)
print("Cross-region scoring and shared capture OK")

local function swap(key, slot)
    click("grid" .. ids[key])
    click("slot" .. slot)
end
enemy = j.CreateUnit(12, 3, 1, 1)
for i = 1, 5 do hit(enemy, true) end
step(0.25)
assert(bolts == 1)
for i = 1, 3 do hit(enemy, false) end
step(0.25)
assert(slows == 1)
swap("life", 1)
assert(domain.has_blessing(0, "ice"))
step(4)
local valid = message
receive(2, valid)
receive(0, "other" .. valid)
receive(0, "invalid")
left = 1
receive(1, valid)
left = nil
assert(domain.has_blessing(0, "ice") and domain.has_blessing(1, "ice"))
swap("life", 1)
assert(domain.has_blessing(0, "life") and domain.has_blessing(1, "ice"))
hero.hp = 20
step(0.25)
assert(hero.skill)
swap("wisdom", 1)
assert(not hero.skill)
receive(0, valid)
assert(domain.has_blessing(0, "wisdom"))
level = 2
step(1)
assert(refresh == 1)
swap("life", 1)
step(1)
assert(not hero.skill)
swap("wisdom", 1)
level = 25
step(1)
assert(refresh == 1 and relics == 0)
swap("forge", 1)
domain.on_kill("elite", 1, 0)
click("action")
assert(item.stats.attack)
item.stats.attack = nil
domain.on_kill("elite", 1, 0)
click("action")
assert(item.stats.attack == nil)
swap("chaos", 1)
local before = summons
click("action")
click("action")
assert(summons == before + 1)
death(roster[#roster])
assert(relics == 2)
swap("greed", 1)
domain.on_bounty(0)
assert(gold == 100)
swap("shadow", 1)
swap("fire", 2)
for i = 1, 4 do hit(enemy, true) end
local n = bolts
step(0.25)
assert(bolts == n + 1)
triggers.spell.action()
step(0.25)
assert(bolts == n + 2)
death(enemy)
enemy = j.CreateUnit(12, 4, 1, 1)
step(0.25)
step(0.75)
step(0.75)
assert(bolts == n + 5)
print("Nine blessings, sender, combat lock, stale packets and one-shot rewards OK")

local queued = {
    pending = {{key="thunder"}, {key="fire"}, {key="shadow"}, {key="fire"}, {key="ice"}},
    burn = {[hero]=1}, ring = {}, fireReady = 18, iceReady = 19, shieldReady = 60,
}
local remove = JiuDou.gameplay.domain.blessings.remove
remove(queued, "fire")
assert(#queued.pending == 3 and not queued.ring and not next(queued.burn) and queued.fireReady == 18)
remove(queued, "ice")
remove(queued, "shadow")
remove(queued, "life")
assert(#queued.pending == 1 and queued.pending[1].key == "thunder")
assert(queued.iceReady == 19 and queued.shieldReady == 60)
remove(queued, "thunder")
assert(#queued.pending == 0)
print("PASS: blessing ownership, cooldown persistence, queued attacks and skill bonus")

step(4)
command, sender = "-d1" .. ids.ice, 0
triggers.chat.action()
assert(domain.has_blessing(0, "ice"))
step(1440 - now)
includes("objective", "补杀")
step(180)
includes("objective", "决战")
summary.killed[9], summary.kills = true, 1
step(0.5)
includes("objective", "补杀")
assert(core.lifecycle.finish())
assert(domain.summary() == "")
for _, event in ipairs({"combat.damage", "pve.elite_spawn"}) do
    local _, count = core.events.emit(event, {})
    assert(count == 0)
end
load("gameplay/combat/recovery")
j.UNIT_STATE_MANA, j.UNIT_STATE_MAX_MANA = 2, 3
j.GetUnitState = function(u, key)
    if key == 0 then return u.hp end
    if key == 2 then return u.mp end
    return 100
end
j.SetUnitState = function(u, key, value)
    if key == 0 then u.hp = value else assert(key == 2) u.mp = value end
end
start(328732123, 0, true, true)
hero.hp, hero.mp = 25, 0
for i = 1, 5 do domain.on_kill("elite", 2, 0) end
assert(hero.hp == 65 and hero.mp == 40 and domain.summary():find("ice70"))
for i = 1, 5 do domain.on_kill("elite", 1, 0) end
assert(hero.hp == 65 and hero.mp == 40 and domain.summary():find("thunder50"))
for i = 1, 3 do domain.on_kill("elite", 2, 0) end
death(roster[#roster])
assert(hero.hp == 100 and hero.mp == 90 and domain.has_blessing(0,"ice"))
for i = 1, 5 do domain.on_kill("elite", 1, 0) end
death(roster[#roster])
assert(hero.mp == 90)
assert(core.lifecycle.finish())
print("Domains smoke OK")
