-- Simulate native spell effects with two heroes and the engine starting cooldown after the event.
local base = "Build/projects/JiuDou/scripts/globals/"
local function raw(code) return string.unpack(">I4", code) end
local q, utility, summon, sacrifice = raw("A0N1"), raw("A0TP"), raw("A0E4"), raw("R0E4")
local hero = {percent = 20, abilities = {[q] = {remaining = 0}, [utility] = {remaining = 30}}}
local ally = {percent = 0, abilities = {[summon] = {remaining = 35}, [sacrifice] = {remaining = 1}}}
local actor, spell, cast, pending
local j = {
    EVENT_UNIT_SPELL_EFFECT = 1,
    CreateTrigger = function() return {} end,
    TriggerRegisterUnitEvent = function(trigger, unit, event)
        assert(event == 1)
        trigger[unit] = true
    end,
    TriggerAddAction = function(trigger, action)
        assert(trigger[hero] and trigger[ally])
        cast = action
    end,
    GetTriggerUnit = function() return actor end,
    GetSpellAbilityId = function() return spell end,
}
J = {Common = j, Japi = {
    EXGetUnitAbility = function(unit, id) return unit.abilities[id] end,
    EXGetAbilityState = function(ability, key) assert(key == 1) return ability.remaining end,
    EXSetAbilityState = function(ability, key, remaining) assert(key == 1) ability.remaining = remaining end,
}}
dofile(base .. "jiudou/core/00_namespace.lua")
dofile(base .. "jiudou/core/20_event_bus.lua")
dofile(base .. "config/abilities.lua")
JiuDou.publish("gameplay.hero.stats", {
    get_stat = function(unit, id) assert(id == "cooldown_reduction_percent") return unit.percent end,
})
JiuDou.publish("gameplay.hero.attribute.native_projector", {rawcode_to_integer = raw})
local scope = {}
JiuDou.core.lifecycle = {acquire = function() return scope end}
JiuDou.core.resource = {trigger = function(owner, trigger) assert(owner == scope) return trigger end}
JiuDou.core.timer = {after = function(delay, cb, owner)
    assert(delay > 0 and owner == scope and not pending)
    pending = cb
end}
local cooldown = dofile(base .. "jiudou/gameplay/skill/cooldown.lua")
JiuDou.core.events.emit("game.running", {hero_results = {
    {unit = hero, hero = {abilities = {"A0N1"}}},
    {unit = ally, hero = {abilities = {"A0E4"}}},
}})
local function effect(unit, id)
    actor, spell = unit, id
    cast()
end
local function finish()
    local callback = assert(pending)
    pending = nil
    callback()
end

effect(hero, q)
assert(hero.abilities[q].remaining == 0)
hero.abilities[q].remaining = 12
hero.percent = 50
finish()
assert(hero.abilities[q].remaining == 9.6)
effect(hero, utility)
effect(ally, summon)
effect(ally, sacrifice)
assert(not pending and hero.abilities[utility].remaining == 30 and ally.abilities[summon].remaining == 35)
ally.percent = 25
effect(ally, sacrifice)
finish()
assert(ally.abilities[sacrifice].remaining == 0.75 and hero.abilities[q].remaining == 9.6)
assert(cooldown.seconds(hero, 12) == 6 and not cooldown.supports("A0B4"))
print("PASS native cooldown starts after the effect event, snapshots the percentage, and preserves other commands")
