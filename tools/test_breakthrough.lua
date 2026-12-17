-- 在仓库根目录执行 .\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_breakthrough.lua
-- 真正的经验、金币、进化、属性来源和生命周期，模拟平台延时回执及 Warcraft 原生投影。
local root = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(root .. "jiudou/" .. path .. ".lua") end
local function noop() end
local function identity(x) return x end
local function zero() return 0 end
local function yes() return true end
local triggers, balances, received, effects, notices = {}, {}, {}, {}, {}
local victim, killer, death, sender, data
local available, failed = true, false
local jass = {
    PLAYER_STATE_RESOURCE_GOLD = 1, DisplayTimedTextToPlayer = noop,
    CreateTrigger = function() return {} end, DestroyTrigger = noop,
    TriggerAddAction = function(t, cb) t.cb = cb end,
    TriggerRegisterPlayerUnitEvent = function(t) death = t end,
    TriggerRegisterPlayerChatEvent = noop,
    GetPlayerState = function(id) return balances[id] end,
    SetPlayerState = function(id, _, amount) balances[id] = amount end,
    SetHeroLevel = function(hero, level) hero.level = level end,
    SetHeroXP = noop, SetPlayerHandicapXP = noop,
    Player = identity, GetPlayerId = identity, GetLocalPlayer = zero,
    GetOwningPlayer = function(unit) return unit.id end,
    GetHandleId = function(unit) return unit.id + 1 end,
    GetDyingUnit = function() return victim end, GetKillingUnit = function() return killer end,
    GetUnitX = zero, GetUnitY = zero,
}
J = {Common = jass}
load("core/00_namespace")
local core = JiuDou.core
core.log = {error = function(fmt, ...) error(string.format(fmt, ...)) end}
for _, name in ipairs({"20_event_bus", "30_resource", "40_random", "85_lifecycle"}) do load("core/" .. name) end
for _, name in ipairs({"experience", "units", "regions", "abilities", "buffs", "boss_affixes", "gold"}) do
    dofile(root .. "config/" .. name .. ".lua")
end
local function game(path) return load("gameplay/" .. path) end
local publish = JiuDou.publish
publish("platform.sync", {
    is_available = function() return available end,
    register_sync_data = function(trigger, prefix) triggers[prefix] = trigger return available end,
    send_sync_data = function(prefix, msg)
        assert(prefix == "JiuDouExperience")
        received[#received + 1] = msg
        return true
    end,
    get_sync_player = function() return sender end, get_sync_data = function() return data end,
})
game("hero/attribute/schema")
local store = game("hero/attribute/source_store")
publish("gameplay.hero.stats", {
    get_primary_attribute = function(h) return h.attr end, refresh = noop,
    set_source = function(hero, key, values)
        assert(store.set(hero, key, values))
        return not failed
    end, clear_source = store.clear,
})
local blessings = {}
publish("gameplay.domain.main", {has_blessing = function(id, key) return blessings[id] == key end})
local field = game("adventure/field")
field.alive = yes
field.notice = function(text) notices[#notices + 1] = text end
field.effect = function(model) effects[#effects + 1] = assert(model) end
game("runMode/config")
game("monster/config")
game("rogue/state")
game("experience/sync")
game("experience/formula")
game("gold/sync")
game("gold/formula")
local gold, xp = game("gold/main"), game("experience/main")
local evo, bt = game("evolution/main"), game("breakthrough/main")
local levels = JiuDou.config.experience.levels
local threshold, cap = 0, 0
for i = 1, JiuDou.config.experience.settings.maxLevel - 1 do
    local required = levels[tostring(i)].requiredExp
    if i < xp.BREAKTHROUGH_LEVEL then threshold = threshold + required end
    cap = cap + required
end
assert(threshold == 12840 and cap == 20840)
local a, b = {id = 0, attr = "agility"}, {id = 1, attr = "strength"}
local function start(code, single, training)
    core.lifecycle.begin("repeat")
    local selection = {category = training and "TRAINING" or "PVE", modeId = 1, level = 1}
    local results = {{playerId = 0, hero = {rawcode = code}, unit = a}}
    if not single then results[2] = {playerId = 1, hero = {rawcode = "H0B0"}, unit = b} end
    if not training then assert(gold.start(selection, results)) end
    assert(xp.start(selection, results))
    if training then assert(not bt.start(selection, results, 523)) return end
    assert(evo.start(selection, results, 523))
    assert(bt.start(selection, results, 523))
    assert(not bt.start(selection, results, 523))
    assert(bt.result(0).count == 0 and not bt.view(0).pending)
end
local function deliver(msg, id)
    sender, data = id, msg
    triggers.JiuDouExperience.cb()
end
local function tick(t) bt.tick(t * 4, t) end
local function apply(i) return bt.apply(0, bt.view(0).revision, i) end
for i, target in ipairs({1000,2200,3700,5500,7700}) do
    assert(xp.BREAKTHROUGH_THRESHOLDS[i] == target)
end
local ledger = {}
core.events.on("pve.gold", function(event) ledger[#ledger + 1] = event end)

-- 房主先行计算多笔奖励，游戏内突破只能看到已同步的部分。
start("H0N0")
assert(not bt.view(2) and not apply(1) and gold.get(0) == 0)
local locked = bt.view(0).revision
assert(bt.view(0).info:find("1000") and xp.grant(0, threshold + 988))
victim, killer = {}, a
assert(xp.register_monster(victim, "normal", "N1M1", 1, 10))
core.events.emit("pve.tick", {elapsed = 1260})
death.cb()
death.cb()
assert(#received == 2 and a.level == 28)
local first, second = received[1], received[2]
deliver(second, 1)
deliver(second, nil)
tick(1)
assert(not xp.get_overflow(a) and not bt.view(0).pending and not apply(1))
deliver(first, 0)
tick(2)
assert(xp.get_overflow(a) == 988 and not bt.view(0).pending and bt.view(0).info == "经验 988/1000")
assert(not bt.apply(0, locked, 1))
blessings[0] = "thunder"
deliver(second, 0)
deliver(first, 0)
tick(3)
assert(xp.get_overflow(a) == 1000 and not xp.get_overflow(b))
local offer = bt.view(0)
assert(offer.pending and #offer.options == 3 and offer.options[2].label == "雷霆共鸣")
local seeded = offer.options[3].detail
offer.options[2].label = "篡改"
blessings[0] = "ice"
assert(bt.view(0).options[2].label == "雷霆共鸣")
assert(not bt.apply(1, offer.revision, 1) and not apply(0) and not apply(1.5) and not apply(4))
failed = true
assert(not apply(2) and bt.view(0).pending and store.sum(a).attack_speed_percent == 0)
failed = false
assert(apply(2) and not bt.apply(0, offer.revision, 2))
assert(store.sum(a).attack_speed_percent == 10 and bt.result(0).count == 1)
assert(bt.view(0).info == "经验 0/1200")
assert(not apply(1) and gold.get(0) == 0)
assert(gold.adjust_sync(0, 4500, "test"))
local idle = bt.view(0).revision
assert(apply(1) and not bt.apply(0, idle, 1) and not bt.sacrifice(0))
assert(gold.get(0) == 3000 and bt.view(0).options[2].detail == "智力+45")
assert(#ledger == 2 and ledger[1].delta == 4500 and ledger[2].delta == -1500
    and ledger[2].reason == "命运祭献" and ledger[2].playerId == 0)
assert(xp.grant(0, 999999) and not xp.grant(0, 1))
deliver(received[#received], 0)
assert(xp.get_overflow(a) == 7700 and xp.get_snapshot(a).totalExp == cap and a.level == 50)
tick(32.75)
assert(bt.view(0).pending and bt.result(0).count == 1 and store.sum(a).agility == 0)
tick(33)
assert(bt.result(0).sacrifices == 1 and store.sum(a).agility == 15)
assert(evo.area_bonus(a, "A0N1") == 7 and evo.describe(0, "A0N1"):find("半径 +7", 1, true))
assert(bt.view(0).pending and not bt.sacrifice(0))
for i = 2, 5 do
    assert(apply(1) and bt.result(0).count == i)
    tick(33 + i)
end
assert(not bt.view(0).pending and store.sum(a).agility == 55)
assert(evo.area_bonus(a, "A0N1") == 27)
assert(apply(1) and apply(2) and apply(1) and apply(3))
assert(bt.result(0).sacrifices == 3 and gold.get(0) == 0 and #bt.view(0).options == 0)
assert(gold.adjust_sync(0, 1500, "test") and not apply(1) and gold.get(0) == 1500)
assert(store.sum(b).agility == 0 and #effects == 8)
assert(xp.grant(1, threshold + 1200))
deliver(received[#received], 0)
tick(100)
assert(bt.view(1).pending and bt.apply(1, bt.view(1).revision, 1))
assert(store.sum(b).strength == 10 and evo.area_bonus(b, "A0B4") == 20)
assert(bt.view(1).info == "经验 200/1200")
print("PASS: host echo, cap, overflow queue, timeout, paid/invalid/replayed choices, two players", bt.summary())

-- 上局包篡改为更高事件号也不能进入新局，重复同一种子得到相同备选卡。
start("H0N0")
assert(store.sum(a).agility == 0 and store.sum(b).strength == 0 and evo.area_bonus(a, "A0N1") == 0)
deliver((second:gsub("STATE|1|%d+|", "STATE|1|888888|")), 0)
tick(1)
assert(xp.get_overflow(a) == nil and xp.get_snapshot(a).totalExp == 0)
blessings[0] = "thunder"
assert(xp.grant(0, threshold + 1200))
deliver(received[#received], 0)
tick(2)
assert(bt.view(0).options[3].detail == seeded and not bt.apply(0, offer.revision, 1))
tick(32)
assert(bt.result(0).count == 1 and evo.area_bonus(a, "A0N1") == 5)
available = false
local codes = {{"H0N0","A0N1",5}, {"H0B0","A0B4",20}, {"H0W0","A0W2",20}, {"H0E0","A0E2",16}}
for i, blessing in ipairs({"thunder","ice","fire","life","greed","wisdom","forge","shadow","chaos"}) do
    local hero = codes[(i - 1) % 4 + 1]
    start(hero[1], true)
    blessings[0] = blessing
    assert(xp.grant(0, threshold))
    tick(1)
    assert(xp.get_overflow(a) == 0 and not bt.view(0).pending)
    assert(xp.grant(0, 2400))
    tick(2)
    assert(bt.view(0).options[2].label:find("共鸣") and apply(2))
    tick(3)
    assert(apply(1) and evo.area_bonus(a, hero[2]) == hero[3])
    assert(evo.area_bonus(a, "other") == 0)
end
start("H0N0", true)
assert(xp.grant(0, threshold))
tick(1)
for i, cost in ipairs({1000,1200,1500,1800,2200}) do
    assert(xp.grant(0, cost - 1))
    tick(i * 2)
    assert(bt.view(0).info == "经验 " .. (cost - 1) .. "/" .. cost)
    assert(xp.grant(0, 1))
    tick(i * 2 + 1)
    assert(bt.view(0).options[1].detail:find("主属性+10", 1, true))
    assert(apply(1) and bt.result(0).count == i and store.sum(a).agility == i * 10)
end
assert(bt.view(0).info == "本局突破已满" and xp.grant(0, 300))
assert(a.level == 50 and not xp.grant(0, 1))
start("H0N0", true, true)
assert(xp.grant(0, cap) and not xp.grant(0, 1200) and not xp.get_overflow(a))
assert(core.lifecycle.finish() and bt.view(0) == nil and bt.summary() == "")
assert(not bt.sacrifice(0) and #notices > 0)
print("PASS: deterministic offers, all four heroes, nine blessings, solo fallback, restart and training isolation")
