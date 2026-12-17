--- 英雄主动技能冷却。延至原生冷却开始后，只写本次施法的剩余时间。
local jass, core = J.Common, JiuDou.core
local hero_stats = JiuDou.module("gameplay.hero.stats")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local module = {}

-- 三个 R 含肉鸽固定减秒，在各自的施法队列中合并结算。亡灵大军有独立的换技计时。
local custom = {A0Z4=true, A0L4=true, A0C4=true, A0E4=true}

function module.supports(rawcode)
    local ability = (JiuDou.config.abilities or {})[rawcode]
    if not ability or (ability.hero ~= 1 and rawcode ~= "R0E4") then return false end
    if type(ability.Cool) == "table" then
        for _, value in ipairs(ability.Cool) do
            if value > 0 then return true end
        end
        return false
    end
    return (ability.Cool or 0) > 0
end

function module.percent(hero)
    return hero_stats.get_stat(hero, "cooldown_reduction_percent") or 0
end

local function scaled(seconds, percent)
    return math.floor(math.max(0, seconds) * (100 - percent) + 0.5) / 100
end

function module.seconds(hero, base)
    return scaled(base, module.percent(hero))
end

function module.reduce_native(hero, ability_id, percent, flat)
    local api = JiuDou.runtime.japi
    if not api.EXGetUnitAbility or not api.EXGetAbilityState or not api.EXSetAbilityState then return end
    local ability = api.EXGetUnitAbility(hero, ability_id)
    if not ability or ability == 0 then return end
    local remaining = api.EXGetAbilityState(ability, 1)
    if remaining and remaining > 0 then
        api.EXSetAbilityState(ability, 1, math.min(remaining, scaled(remaining - flat, percent)))
    end
end

local function start(data)
    local api = JiuDou.runtime.japi
    if not api.EXGetUnitAbility or not api.EXGetAbilityState or not api.EXSetAbilityState then return end
    local scope = core.lifecycle.acquire("skill.cooldown")
    if not scope then return end
    local abilities = {}
    local trigger = core.resource.trigger(scope, jass.CreateTrigger())
    for _, result in ipairs(data.hero_results or {}) do
        local known = {}
        for _, rawcode in ipairs(result.hero and result.hero.abilities or {}) do
            if not custom[rawcode] and module.supports(rawcode) then
                known[projector.rawcode_to_integer(rawcode)] = true
            elseif rawcode == "A0E4" then
                known[projector.rawcode_to_integer("R0E4")] = true
            end
        end
        abilities[result.unit] = known
        jass.TriggerRegisterUnitEvent(trigger, result.unit, jass.EVENT_UNIT_SPELL_EFFECT)
    end
    jass.TriggerAddAction(trigger, function()
        local hero, ability_id = jass.GetTriggerUnit(), jass.GetSpellAbilityId()
        local known = abilities[hero]
        if not known then return end
        if not known[ability_id] then
            local copy = JiuDou.gameplay.skill and JiuDou.gameplay.skill.copy
            local code = J.I2C and J.I2C(ability_id)
            local main = code == "R0E4" and "A0E4" or code
            local slot = main and tonumber(main:sub(4,4))
            if not copy or not slot or copy.slot(hero, slot) ~= main or custom[code] or not module.supports(code) then
                return
            end
        end
        local percent = module.percent(hero)
        if percent > 0 then
            core.timer.after(0.01, function() module.reduce_native(hero, ability_id, percent, 0) end, scope)
        end
    end)
end

core.events.on("game.running", start)
JiuDou.publish("gameplay.skill.cooldown", module)
return module
