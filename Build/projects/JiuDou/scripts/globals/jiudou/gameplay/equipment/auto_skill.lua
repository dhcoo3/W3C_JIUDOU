--- 自动技能和战斗事件分发器。
--- 命中效果只响应战斗服务确认的原生普攻，击杀回复按英雄和技能共享冷却。
local jass = J.Common
local config = JiuDou.config.equipment
local instance = JiuDou.module("gameplay.equipment.instance")
local passive = JiuDou.module("gameplay.equipment.passive")
local combo = JiuDou.module("gameplay.equipment.combo")
local skill_damage = JiuDou.module("gameplay.combat.skill_damage")
local recovery = JiuDou.module("gameplay.combat.recovery")
local state_store = JiuDou.module("gameplay.rogue.state")
local damage_service = JiuDou.module("gameplay.combat.damage")
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local resource_api = JiuDou.core and JiuDou.core.resource
local timer_service = JiuDou.core and JiuDou.core.timer

local module = {}
local heroes = {}
local states = {}
local interval_timer = nil
local death_trigger = nil
local now = 0
local event_sequence = 0
local warned_damage = false
local runtime_scope = nil

local TICK = 0.25

local function is_alive(unit_handle)
    return unit_handle ~= nil and type(jass.GetWidgetLife) == "function" and jass.GetWidgetLife(unit_handle) > 0.405
end

local function state_for(hero)
    local state = states[hero]
    if state == nil then
        state = {cooldowns = {}}
        states[hero] = state
    end
    return state
end

local function get_level_row(level)
    return config.levels["LEVEL_" .. tostring(level)] or {skillPowerMultiplierPercent = 100}
end

local function get_auto_damage_bonus(hero)
    local equipments = instance.get_effective_equipment(hero)
    local passive_bonus = passive.get_stat_bonus(equipments)
    local combo_bonus = combo.get_stat_bonus(equipments)
    return passive_bonus.autoDamageBonus + combo_bonus.autoDamageBonus
end

local function get_common_value(hero, key)
    local state = state_store.get_by_hero(hero)
    return math.floor(tonumber(state and state.common[key]) or 0)
end

local function scaled_damage(hero, equipment, row)
    local level_row = get_level_row(equipment.level)
    local multiplier_tenth = math.floor(tonumber(row.damageMultiplierBaseTenth) or 0)
        + equipment.level * math.floor(tonumber(row.damageMultiplierPerLevelTenth) or 0)
    local percent = get_common_value(hero, "skill_damage_percent")
        + (tonumber(level_row.skillPowerMultiplierPercent) or 100) - 100
        + get_auto_damage_bonus(hero)
    return skill_damage.calculate(hero, row.damageAttribute or "primary", multiplier_tenth, percent)
end

local function can_damage(hero, target)
    if not is_alive(target) or type(jass.IsUnitEnemy) ~= "function" then
        return false
    end
    return jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero))
end

local function damage(hero, target, amount, origin)
    if not can_damage(hero, target) then
        return
    end
    if not damage_service.deal(hero, target, amount, jass.DAMAGE_TYPE_MAGIC, origin) and not warned_damage then
        warned_damage = true
        print("装备自动技能伤害执行失败：当前运行时缺少兼容的 UnitDamageTarget 参数")
    end
end

local function area_damage(hero, radius, amount, origin)
    if type(jass.CreateGroup) ~= "function" or type(jass.GroupEnumUnitsInRange) ~= "function"
        or type(jass.ForGroup) ~= "function" or type(jass.GetEnumUnit) ~= "function" then
        return
    end
    local group = jass.CreateGroup()
    jass.GroupEnumUnitsInRange(group, jass.GetUnitX(hero), jass.GetUnitY(hero), radius, nil)
    jass.ForGroup(group, function()
        damage(hero, jass.GetEnumUnit(), amount, origin)
    end)
    if type(jass.DestroyGroup) == "function" then
        jass.DestroyGroup(group)
    end
end

local function execute(hero, equipment, row, target)
    local origin = "equipment." .. (row.sourceId or row.rawcode)
    if row.handler == "heal_percent" then
        recovery.apply_percent(hero, tonumber(row.param2) or tonumber(row.param1) or 0, origin)
    elseif row.handler == "heal_primary" then
        local multiplier = tonumber(row.healMultiplierTenth) or tonumber(row.param1) or 0
        local amount = recovery.calculate_fixed(hero, multiplier, get_common_value(hero, "recovery_percent"))
        recovery.apply_fixed(hero, amount, origin)
    elseif equipment and row.handler == "single_damage" then
        damage(hero, target, scaled_damage(hero, equipment, row), origin)
    elseif equipment and row.handler == "area_damage" then
        area_damage(hero, tonumber(row.radius) or 0, scaled_damage(hero, equipment, row), origin)
    end
end

local function execute_effect(hero, effect, target)
    execute(hero, effect.equipment, effect, target)
end

-- HUD 和结算共用同一键。只有击杀触发按英雄共享冷却，其余按装备实例计算。
local function cooldown_key(kind, uid, source, event)
    if event == "on_kill" then return kind .. ":" .. source end
    if kind == "auto" then return "auto:" .. uid end
    return "passive:" .. uid .. ":" .. source
end

-- 本地 UI 不调用 state_for、事件分发或随机判定。
function module.cooldown_view(hero, kind, uid, source, event)
    local key = cooldown_key(kind, uid, source, event)
    local state = states[hero]
    local until_time = state and state.cooldowns[key]
    return key, math.max(0, (until_time or 0) - now)
end

local function trigger_equipment_event(hero, event_type, target)
    if not is_alive(hero) then
        return
    end
    event_sequence = event_sequence + 1
    local current_event = event_sequence
    local state = state_for(hero)
    local equipments = instance.get_effective_equipment(hero)
    for _, equipment in ipairs(equipments) do
        if equipment.autoSkillId ~= nil then
            local row = config.autoSkills[equipment.autoSkillId]
            if row ~= nil and row.eventType == event_type then
                local key = cooldown_key("auto", equipment.uid, equipment.autoSkillId, event_type)
                if now >= (state.cooldowns[key] or 0) then
                    local roll_key = current_event * 100000 + equipment.uid
                    local generator = JiuDou.module("gameplay.equipment.generator")
                    if generator.roll_percent(roll_key, row.chance) then
                        state.cooldowns[key] = now + math.max(0, tonumber(row.internalCooldown) or 0)
                        execute(hero, equipment, row, target)
                    end
                end
            end
        end
    end
    for _, effect in ipairs(passive.get_event_effects(equipments, event_type, current_event)) do
        local key = cooldown_key("passive", effect.uid, effect.sourceId, event_type)
        if now >= (state.cooldowns[key] or 0) then
            state.cooldowns[key] = now + math.max(0, tonumber(effect.internalCooldown) or 0)
            execute_effect(hero, effect, target)
        end
    end
end

local function process_interval()
    now = now + TICK
    for _, hero in ipairs(heroes) do
        if is_alive(hero) then
            local state = state_for(hero)
            local equipments = instance.get_effective_equipment(hero)
            event_sequence = event_sequence + 1
            local current_event = event_sequence
            for _, equipment in ipairs(equipments) do
                if equipment.autoSkillId ~= nil then
                    local row = config.autoSkills[equipment.autoSkillId]
                    local key = cooldown_key("auto", equipment.uid, equipment.autoSkillId, "on_interval")
                    if row ~= nil and row.eventType == "on_interval"
                        and now >= (state.cooldowns[key] or 0) then
                        local generator = JiuDou.module("gameplay.equipment.generator")
                        if generator.roll_percent(current_event * 100000 + equipment.uid, row.chance) then
                            execute(hero, equipment, row, nil)
                            state.cooldowns[key] = now + math.max(TICK, tonumber(row.interval) or 0)
                        end
                    end
                end
            end
            for _, effect in ipairs(passive.get_event_effects(equipments, "on_interval", current_event)) do
                local key = cooldown_key("passive", effect.uid, effect.sourceId, "on_interval")
                if now >= (state.cooldowns[key] or 0) then
                    execute_effect(hero, effect, nil)
                    state.cooldowns[key] = now + math.max(TICK, tonumber(effect.internalCooldown) or 0)
                end
            end
        end
    end
end

local function register_events(scope)
    death_trigger = jass.CreateTrigger()
    resource_api.trigger(scope, death_trigger)
    for player_id = 0, 15 do
        local player_handle = jass.Player(player_id)
        jass.TriggerRegisterPlayerUnitEvent(death_trigger, player_handle, jass.EVENT_PLAYER_UNIT_DEATH, nil)
    end
    local events = JiuDou.core.events
    local token = events.on("combat.damage", function(report)
        if report.kind == "native" and not report.synthetic and report.isBasicAttack
            and not report.parent and report.amount > 0 and states[report.source] then
            trigger_equipment_event(report.source, "on_attack_hit", report.target)
        end
    end)
    scope:own(function() events.off(token) end)
    jass.TriggerAddAction(death_trigger, function()
        local killer = type(jass.GetKillingUnit) == "function" and jass.GetKillingUnit() or nil
        local dying = type(jass.GetDyingUnit) == "function" and jass.GetDyingUnit() or jass.GetTriggerUnit()
        if killer ~= nil and states[killer] ~= nil then
            trigger_equipment_event(killer, "on_kill", dying)
        end
    end)
end

--- 重新读取英雄的装备列表；装备拾取、丢弃或合成后调用。
---@param hero unit 英雄句柄
function module.refresh_hero(hero)
    state_for(hero)
end

--- 启动自动技能调度器。
---@param hero_results HeroSelectionResult[] 英雄结果
---@return boolean started 是否启动成功
function module.start(hero_results)
    if runtime_scope then
        return true
    end
    heroes = {}
    for _, result in ipairs(hero_results or {}) do
        if result.unit ~= nil then
            table.insert(heroes, result.unit)
            state_for(result.unit)
        end
    end
    runtime_scope = lifecycle and lifecycle.acquire("equipment.auto_skill", function()
        heroes, states = {}, {}
        interval_timer, death_trigger, runtime_scope = nil, nil, nil
        now, event_sequence, warned_damage = 0, 0, false
    end) or nil
    if not runtime_scope then return false end
    register_events(runtime_scope)
    if timer_service ~= nil then
        interval_timer = timer_service.every(TICK, process_interval, runtime_scope)
    end
    return true
end

function module.stop()
    if lifecycle ~= nil and lifecycle.release("equipment.auto_skill") then return true end
    return false
end

JiuDou.publish("gameplay.equipment.auto_skill", module)
return module
