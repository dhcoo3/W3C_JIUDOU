-- 测试主线贡献的归属、上限、快照隔离及重复开局。复用正式事件、恢复、天灾、遗物和专精代码。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function load_module(name) return dofile(root .. name .. ".lua") end
local function identity(id) return id end
local function noop() end
local left = {}
J = {Common = {
    Player = identity, GetPlayerId = identity, GetOwningPlayer = function(u) return u.owner end,
    GetPlayerSlotState = function(id) return left[id] and 0 or 1 end, PLAYER_SLOT_STATE_PLAYING = 1,
    GetLocalPlayer = function() return 0 end, DisplayTimedTextToPlayer = noop,
    GetWidgetLife = function(u) return u.life end, GetUnitState = function(u, k) return u[k] end,
    SetUnitState = function(u, k, v) u[k] = v end, UNIT_STATE_MAX_LIFE = "max", UNIT_STATE_LIFE = "life",
    GetUnitX = function(u) return u.x end, GetUnitY = function(u) return u.y end,
    AddSpecialEffect = noop, RemoveItem = noop,
}}
load_module("core/00_namespace")
JiuDou.core.log = {error = function(fmt, ...) error(string.format(fmt, ...)) end}
load_module("core/20_event_bus")
load_module("core/40_random")
local events = JiuDou.core.events
local contribution = load_module("gameplay/runMode/contribution")
local empty = contribution.snapshot(0)
assert(empty.bossCount == 0 and #empty.bossDetails == 9 and empty.damage == 0 and not empty.awakened)

local function unit(owner, hp, x)
    return {owner = owner, life = hp, max = 100, x = x or 0, y = 0}
end
local hero, healer, idle = unit(0, 80), unit(1, 55, 1800), unit(2, 100)
local clone, boss1, boss2, mob = unit(0, 30), unit(12, 80), unit(12, 50), unit(12, 20)
local party = {
    {playerId = 0, unit = hero, hero = {rawcode = "H0N0"}},
    {playerId = 1, unit = healer, rawcode = "H0E0"},
    {playerId = 2, unit = idle},
}
local function snapshot(id) return contribution.snapshot(id, party[id+1], 37) end
contribution.start(party, events.on)
assert(snapshot(0).branch == 0 and #snapshot(0).cards == 0)
local function mock(name, value) JiuDou.publish("gameplay." .. name, value) end
mock("hero.stats", {get_primary_attribute = noop, get_primary_value = function() return 25 end})
local recovery = load_module("gameplay/combat/recovery")
load_module("gameplay/adventure/field")
load_module("gameplay/adventure/catalog")
local powers = load_module("gameplay/adventure/powers")
local drops = load_module("gameplay/adventure/relics")
local support = {id = 1, hero = healer, powers = {6}, relics = {1}, expires = 0, kills = 0, revision = 3}
local ground = drops.ground()
drops.init(support, 876, ground)
support.collected[1] = true
local item = {}
ground.byItem[item] = {item = item, id = 1, expires = 10}
assert(drops.pickup(ground, support, item, 3) and not drops.pickup(ground, support, item, 3))
assert(support.duplicateRelics == 1 and support.revision == 3 and #support.relics == 1)
mock("adventure.main", {result = function(id) return powers.result(id == 1 and support or nil) end})
local function hit(source, target, amount, parent, available)
    local report = {source = source, target = target, amount = amount, parent = parent, availableLife = available}
    events.emit("combat.damage", report)
    assert(report.amount == amount and report.parent == parent)
    return report
end
local function kill(unit, id, player)
    events.emit("pve.monster_death", {kind = "boss", unit = unit, blockId = id, playerId = player, x = 0, y = 0})
end
events.emit("pve.boss_spawn", {id = 1, unit = boss1})
events.emit("pve.boss_spawn", {id = 2, unit = boss2})
hit(idle, boss1, 0)
hit(hero, healer, 20)
hit(hero, clone, 20)
hit(boss1, clone, 20)
hit(hero, mob, 30)
hit(boss1, hero, 12)
local outer = hit(clone, boss1, 60)
hit(hero, boss1, 90, outer)
assert(snapshot(0).damage == 100 and snapshot(0).taken == 12 and snapshot(0).bossCount == 1)
assert(hero.life == 80 and boss1.life == 80 and snapshot(0).bossDetails[1].reason == "输出、承伤")
assert(recovery.apply_fixed(hero, 4, "unowned"))
assert(recovery.apply_fixed(hero, 3, "self", hero))
powers.kill({now = 2, players = {{hero = hero}, support}}, support, {kind = "elite"})
assert(hero.life == 100 and healer.life == 85)
assert(not recovery.apply_fixed(hero, 80, "overheal", healer))
local heal = snapshot(1)
assert(heal.healing == 13 and heal.bossCount == 1 and heal.bossDetails[1].reason == "治疗")
assert(heal.powers[1] == 6 and heal.duplicateRelics == 1 and snapshot(0).duplicateRelics == 0)
hit(boss2, hero, 10)
hero.life = 90
assert(recovery.apply_percent(hero, 15, "ally", healer))
hero.life = 0
left[2] = true
kill(boss2, 2, 0)
kill(boss2, 2, 0)
hit(hero, boss2, 15, nil, 8)
events.emit("pve.tick", {tick = 10})
kill(boss1, 1, 2)
events.emit("pve.monster_death", {kind = "elite", unit = mob, blockId = 1, playerId = 0})
local p, s, afk = snapshot(0), snapshot(1), snapshot(2)
assert(p.bossCount == 2 and p.damage == 108 and p.taken == 22 and p.healing == 0 and p.kills == 2 and p.elites == 1)
assert(p.bossDetails[2].killed and p.bossDetails[2].present and not p.bossDetails[2].alive and p.bossDetails[2].nearby)
assert(s.bossCount == 2 and s.healing == 23 and s.bossDetails[2].healing == 10 and not s.bossDetails[2].nearby)
assert(afk.bossCount == 0 and afk.bossDetails[1].lastHit and not afk.bossDetails[1].present)
assert(heal.bossCount == 1 and not heal.bossDetails[1].killed)

JiuDou.config.roguelike = {effects = {A = {name = "通用"}}}
load_module("gameplay/rogue/talents")
load_module("gameplay/rogue/config")
local owned = {T_wing_power = 2, A = 1, T_wing_burst = 1}
mock("rogue.state", {get_by_hero = function() return {owned = owned} end})
mock("evolution.main", {branch = function() return 1 end, awakened = function() return true end})
mock("domain.main", {result = function() return {routeIds = {9, 2}, blessingIds = {2}, blessingKeys = {"fire"}} end})
mock("breakthrough.main", {result = function() return {count = 3, sacrifices = 2, route = "测试"} end})
local eq = {uid = 99, level = 4, forgeRank = 2, artifact = true, item = item, passiveSkillIds = {"S"}}
mock("equipment.instance", {
    get_item_in_slot = function(_, i) if i == 5 then return item end end,
    get_by_item = function(v) assert(v == item) return eq end,
})
local build = snapshot(0)
for id=0,2 do
    local row,live=snapshot(id),contribution.live(id)
    assert(row.kills==live.kills and row.damage==live.damage and row.specialization==live.spec)
end
assert(build.heroCode == "H0N0" and build.branch == 1 and build.awakened and build.specialization == "万箭齐发")
assert(build.routeIds[2] == 2 and build.blessings[1] == 2 and build.blessingKeys[1] == "fire")
assert(build.breakthroughs == 3 and build.sacrifices == 2 and build.elapsed == 37)
assert(build.equipment[1].empty and build.equipment[6].uid == 99 and not build.equipment[6].item)
owned.T_wing_power, eq.passiveSkillIds[1], support.powers[1] = 3, "X", 4
assert(build.cards[1].id == "A" and build.cards[3].level == 2 and build.cards[3].name == "金羽")
assert(build.cards[2].rare and build.rareCardIds[1]=="T_wing_burst")
assert(build.equipment[6].passiveSkillIds[1] == "S" and s.powers[1] == 6)
contribution.stop()
assert(snapshot(0).bossCount == 0)
contribution.start(party, events.on)
hit(hero, mob, 12)
assert(snapshot(0).damage == 12 and snapshot(0).kills == 0 and snapshot(0).bossCount == 0)
assert(build.damage == 108 and build.bossDetails[2].damage == 8)
print("contribution OK")
