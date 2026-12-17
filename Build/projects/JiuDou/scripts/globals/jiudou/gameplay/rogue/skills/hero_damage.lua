--- 牛魔王的统一伤害结算。
--- 后羿拥有独立的 rogue.skills.houyi 模块，本文件只处理牛魔王。
local jass = J.Common
local config = JiuDou.module("gameplay.rogue.config")
local state_store = JiuDou.module("gameplay.rogue.state")
local hero_stats = JiuDou.module("gameplay.hero.stats")
local skill_damage = JiuDou.module("gameplay.combat.skill_damage")
local damage_service = JiuDou.module("gameplay.combat.damage")
local recovery = JiuDou.module("gameplay.combat.recovery")
local evolution = JiuDou.module("gameplay.evolution.main")
local events = JiuDou.core.events

local module = {}
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local resource_api = JiuDou.core and JiuDou.core.resource
local timer_service = JiuDou.core and JiuDou.core.timer
local runtime_scope = nil
local started = false
local heroes = {}
local hero_order = {}
local states = {}
local spell_trigger = nil
local clock_timer = nil
local now = 0
local B1_ID = nil
local B2_ID, B3_ID
local B4_ID = nil

local function skill_value(hero, rawcode, key)
    local state = hero and state_store.get_by_hero(hero)
    local skill = state and state.skills[rawcode]
    return skill and skill[key] or 0
end

-- W 的原生怒吼只提供范围、持续时间和状态图标。E 沿用硬化皮肤配置的两档强度。
module.REDUCTION_CAP = 40
function module.roar(level, hero)
    local ability = JiuDou.config.abilities.A0B2
    return ability.Area[level], ability.Dur[level] + skill_value(hero, "A0B2", "duration_add"), 5 + level * 5
end

function module.heal_amount(hero, rawcode)
    local key = rawcode == "A0B2" and "heal_multiplier_tenth" or "regen_multiplier_tenth"
    local multiplier = skill_value(hero, rawcode, key)
    return multiplier > 0 and recovery.calculate_fixed(hero, multiplier) or 0
end

function module.endurance(level)
    return JiuDou.config.abilities.A0B3.DataA[level], level
end

local function rawcode_to_integer(rawcode)
    if type(rawcode) ~= "string" or #rawcode ~= 4 then return nil end
    local a, b, c, d = string.byte(rawcode, 1, 4)
    return a * 0x1000000 + b * 0x10000 + c * 0x100 + d
end

local function is_alive(unit_handle)
    return unit_handle ~= nil and type(jass.GetUnitState) == "function"
        and (jass.GetUnitState(unit_handle, jass.UNIT_STATE_LIFE) or 0) > 0.405
end

local function ability_level(hero, ability_id)
    return type(jass.GetUnitAbilityLevel) == "function"
        and math.floor(jass.GetUnitAbilityLevel(hero, ability_id) or 0) or 0
end

local function common_value(hero, key)
    local state = state_store.get_by_hero(hero)
    return state and math.floor(tonumber(state.common[key]) or 0) or 0
end

local function state_for(hero)
    if states[hero] == nil then states[hero] = {cooldowns = {}, echoes = {}, lowBonus = 0} end
    return states[hero]
end

function module.remaining_proc_cooldown(hero)
    local state = states[hero]
    return state and math.max(0, (state.cooldowns.A0B4 or 0) - now) or 0
end

function module.status(hero)
    local state = states[hero]
    return state and state.empowered or false, state and state.hits or 0
end

local function scaled_damage(hero, ability_rawcode, prefix, level)
    local runtime = config.get_skill_runtime("H0B0", ability_rawcode)
    if runtime == nil then return 0 end
    local attribute_key = prefix == "" and "damageAttribute" or (prefix .. "DamageAttribute")
    local multiplier_key = prefix == "" and "damageMultiplierTenth" or (prefix .. "DamageMultiplierTenth")
    local multipliers = runtime[multiplier_key]
    if type(runtime[attribute_key]) ~= "string" or type(multipliers) ~= "table" then return 0 end
    local multiplier = multipliers[level] or multipliers[#multipliers] or 0
    return skill_damage.calculate(hero, runtime[attribute_key], multiplier, common_value(hero, "skill_damage_percent"))
end

local function sorted_enemies(hero, x, y, radius)
    local result = {}
    if type(jass.CreateGroup) ~= "function" or type(jass.GroupEnumUnitsInRange) ~= "function" then return result end
    local group = jass.CreateGroup()
    jass.GroupEnumUnitsInRange(group, x, y, radius, nil)
    jass.ForGroup(group, function()
        local target = jass.GetEnumUnit()
        if is_alive(target) and jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then table.insert(result, target) end
    end)
    if type(jass.DestroyGroup) == "function" then jass.DestroyGroup(group) end
    table.sort(result, function(left, right) return jass.GetHandleId(left) < jass.GetHandleId(right) end)
    return result
end

local function damage_area(hero, x, y, radius, amount, origin, seen)
    local targets = sorted_enemies(hero, x, y, radius)
    local hits = 0
    for _, target in ipairs(targets) do
        if not seen or not seen[target] then
            if seen then seen[target] = true end
            if damage_service.deal(hero, target, amount, jass.DAMAGE_TYPE_MAGIC, origin) then hits = hits + 1 end
        end
    end
    return hits
end

function module.echo_amount(hero, rawcode)
    local multiplier = skill_value(hero, rawcode, "echo_multiplier_tenth")
    return multiplier > 0 and skill_damage.calculate(hero, "primary", multiplier,
        common_value(hero, "skill_damage_percent")) or 0
end

local function queue_echo(hero, rawcode, x, y, radius)
    local amount = module.echo_amount(hero, rawcode)
    if amount <= 0 then return end
    local echoes = state_for(hero).echoes
    local index = #echoes + 1
    while index > 1 and echoes[index-1].time > now + 0.5 do index = index - 1 end
    table.insert(echoes, index, {time = now + 0.5, x = x, y = y, radius = radius,
        amount = amount, origin = "skill." .. rawcode .. ".echo"})
end

local function shockwave(x, y)
    local effect = jass.AddSpecialEffect("Abilities\\Spells\\Orc\\WarStomp\\WarStompCaster.mdl", x, y)
    if effect then jass.DestroyEffect(effect) end
end

local function cast_roar(hero)
    local level = ability_level(hero, B2_ID)
    if level <= 0 or not is_alive(hero) then return end
    local radius, duration, reduction = module.roar(level, hero)
    local state = state_for(hero)
    state.roarUntil, state.roarReduction = now + duration, reduction
    if skill_value(hero, "A0B4", "heavy_prime") > 0 then
        state.empowered, state.cooldowns.A0B4 = true, now
    end
    recovery.apply_fixed(hero, module.heal_amount(hero, "A0B2"), "skill.A0B2")
    -- 只下达一次转火指令，不反复中断怪物攻击，也不夺取其他玩家的单位控制权。
    for _, target in ipairs(sorted_enemies(hero, jass.GetUnitX(hero), jass.GetUnitY(hero), radius)) do
        if jass.GetPlayerId(jass.GetOwningPlayer(target)) == 12 then
            jass.IssueTargetOrder(target, "attack", hero)
        end
    end
    jass.DisplayTimedTextToPlayer(jass.GetOwningPlayer(hero), 0, 0, 2,
        module.can_mitigate() and string.format("|cffffd271妖王怒吼|r  减伤 %d%%，持续 %d 秒", reduction, duration)
            or "妖王怒吼  已嘲讽，当前平台不支持额外减伤")
end

local function low_health(hero)
    local maximum = jass.GetUnitState(hero, jass.UNIT_STATE_MAX_LIFE)
    local life = jass.GetUnitState(hero, jass.UNIT_STATE_LIFE)
    return life > 0.405 and life * 2 < maximum
end

function module.hud_status(hero)
    local state = states[hero]
    if not state then return end
    local max_hits = evolution.awakened(hero, "H0B0") and evolution.CHARGE_HITS or nil
    local level = ability_level(hero, B3_ID)
    local armor,regen
    if level>0 and low_health(hero) then armor,regen = module.endurance(level) end
    return math.max(0, (state.roarUntil or 0) - now), state.roarReduction, max_hits,
        state.hits or 0, state.empowered and evolution.branch(hero, "H0B0") == 2, state.lowBonus, armor, regen
end

local function update_low_bonus(hero, state, bonus)
    if bonus == state.lowBonus then return end
    if bonus > 0 then
        hero_stats.set_source(hero, "rogue.bull.low", {basic_attack_bonus_percent = bonus})
    else
        hero_stats.clear_source(hero, "rogue.bull.low")
    end
    state.lowBonus = bonus
end

local function update_defense()
    now = now + 0.25
    for _, hero in ipairs(hero_order) do
        local state = state_for(hero)
        while state.echoes[1] and state.echoes[1].time <= now do
            local echo = table.remove(state.echoes, 1)
            if is_alive(hero) then
                shockwave(echo.x, echo.y)
                damage_area(hero, echo.x, echo.y, echo.radius, echo.amount, echo.origin)
            end
        end
        local level = ability_level(hero, B3_ID)
        if now % 1 == 0 and level > 0 and low_health(hero) then
            local _, percent = module.endurance(level)
            local healed = recovery.apply_percent(hero, percent, "skill.A0B3")
            if recovery.apply_fixed(hero, module.heal_amount(hero, "A0B3"), "skill.A0B3") or healed then
                local visual = jass.AddSpecialEffectTarget("Abilities\\Spells\\Human\\Heal\\HealTarget.mdl", hero, "origin")
                if visual then jass.DestroyEffect(visual) end
            end
        end
        local bonus = level > 0 and skill_value(hero, "A0B3", "low_basic_percent") or 0
        update_low_bonus(hero, state, bonus > 0 and low_health(hero) and bonus or 0)
    end
end

function module.can_mitigate()
    local api = JiuDou.runtime.japi
    return type(api and api.EXSetEventDamage) == "function" or type(jass.BlzSetEventDamage) == "function"
end

local function mitigate(hero, report)
    local state = state_for(hero)
    local percent = now < (state.roarUntil or 0) and state.roarReduction or 0
    local level = ability_level(hero, B3_ID)
    if level > 0 and low_health(hero) then percent = percent + module.endurance(level) end
    if percent <= 0 then return end
    local raw = report.adjustedAmount or jass.GetEventDamage()
    local blocked = math.floor(raw * math.min(module.REDUCTION_CAP, percent) / 100)
    if blocked <= 0 then return end
    local api = JiuDou.runtime.japi
    local setter = (api and api.EXSetEventDamage) or jass.BlzSetEventDamage
    if type(setter) == "function" then
        local ok, result = pcall(setter, raw - blocked)
        if ok and result ~= false then report.amount = math.max(0, report.amount - blocked) end
    end
end

local function on_damaged(report)
    local hero = report.target
    if report.kind ~= "native" or not heroes[hero] or not is_alive(hero) then return end
    if not report.source or not jass.IsUnitEnemy(report.source, jass.GetOwningPlayer(hero)) then return end
    mitigate(hero, report)
    if ability_level(hero, B1_ID) <= 0 or not evolution.awakened(hero, "H0B0") then return end
    local state = state_for(hero)
    if state.hits == evolution.CHARGE_HITS then return end
    state.hits = (state.hits or 0) + 1
    if state.hits == evolution.CHARGE_HITS then
        jass.DisplayTimedTextToPlayer(jass.GetOwningPlayer(hero), 0, 0, 4,
            "|cffffd271混世魔王|r  冲撞就绪，朝目标方向施放裂地重锤！")
    end
end

local function charge(hero, radius, amount)
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local facing = jass.GetUnitFacing(hero) * math.pi / 180
    local dx, dy = math.cos(facing), math.sin(facing)
    local distance = 0
    for step = 32, evolution.CHARGE_RANGE, 32 do
        if jass.IsTerrainPathable(x + dx * step, y + dy * step, jass.PATHING_TYPE_WALKABILITY) then break end
        distance = step
    end
    if distance > 0 then jass.SetUnitPosition(hero, x + dx * distance, y + dy * distance) end
    local tx, ty = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local seen = {}
    for i = 0, 2 do
        local sx, sy = x + (tx - x) * i / 2, y + (ty - y) * i / 2
        shockwave(sx, sy)
        damage_area(hero, sx, sy, radius, amount, "skill.A0B1", seen)
        if distance == 0 then break end
    end
end

local function cast_bull_q(hero)
    local level = ability_level(hero, B1_ID)
    local runtime = config.get_skill_runtime("H0B0", "A0B1")
    if level <= 0 or runtime == nil then return end
    local state = state_for(hero)
    local amount = scaled_damage(hero, "A0B1", "", level)
    local radius = (runtime.area or JiuDou.config.abilities.A0B1.Area[level]) + skill_value(hero, "A0B1", "area_add")
    if state.hits == evolution.CHARGE_HITS and evolution.awakened(hero, "H0B0") then
        state.hits = 0
        charge(hero, radius, amount)
    else
        damage_area(hero, jass.GetUnitX(hero), jass.GetUnitY(hero), radius, amount, "skill.A0B1")
    end
    queue_echo(hero, "A0B1", jass.GetUnitX(hero), jass.GetUnitY(hero), radius)
end

local function bull_counterattack(hero)
    local level = ability_level(hero, B4_ID)
    local runtime = config.get_skill_runtime("H0B0", "A0B4")
    if level <= 0 or runtime == nil then return end
    local state = state_for(hero)
    if now < (state.cooldowns.A0B4 or 0) then return end
    state.cooldowns.A0B4 = now + math.max(0, tonumber(runtime.procCooldown) or 0)
    local branch = evolution.branch(hero, "H0B0")
    local radius = (runtime.procArea or 250) + evolution.area_bonus(hero, "A0B4")
        + skill_value(hero, "A0B4", "proc_radius_add")
    local amount = scaled_damage(hero, "A0B4", "proc", level)
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local empowered = branch == 2 and state.empowered
    radius = radius + skill_value(hero, "A0B4", empowered and "heavy_width" or "rift_width")
    local percent = empowered and (200 + skill_value(hero, "A0B4", "heavy_power"))
        or (100 + skill_value(hero, "A0B4", "rift_power"))
    amount = math.floor(amount * percent / 100)
    if branch == 1 then
        for i = 0, 3 do
            local angle = i * math.pi / 2
            shockwave(x + math.cos(angle) * radius * 0.65, y + math.sin(angle) * radius * 0.65)
        end
    elseif empowered then
        shockwave(x, y)
    end
    local hits = damage_area(hero, x, y, radius, amount, "skill.A0B4")
    local heal = skill_value(hero, "A0B4", "heavy_heal")
    if empowered and hits > 0 and heal > 0 then recovery.apply_fixed(hero, heal, "skill.A0B4.heal") end
    local crowd = skill_value(hero, "A0B4", "rift_crowd")
    if hits >= 3 and crowd > 0 then
        damage_area(hero, x, y, radius, math.floor(amount * crowd / 100), "skill.A0B4.crowd")
    end
    if hits > 0 and skill_value(hero, "A0B4", "rift_after") > 0 then
        for i = 1, 2 do
            table.insert(state.echoes, {time = now + i * 0.5, x = x, y = y, radius = radius,
                amount = math.floor(amount * 0.35), origin = "skill.A0B4.rift"})
        end
    end
    if hits > 0 then queue_echo(hero, "A0B4", x, y, radius) end
    if hits > 0 and branch == 2 then state.empowered = not empowered end
end

local function register_events()
    spell_trigger = jass.CreateTrigger()
    if runtime_scope ~= nil then
        resource_api.trigger(runtime_scope, spell_trigger)
    end
    for player_id = 0, 15 do
        local player = jass.Player(player_id)
        jass.TriggerRegisterPlayerUnitEvent(spell_trigger, player, jass.EVENT_PLAYER_UNIT_SPELL_EFFECT, nil)
    end
    jass.TriggerAddAction(spell_trigger, function()
        local hero = jass.GetTriggerUnit()
        if not heroes[hero] then return end
        local ability = jass.GetSpellAbilityId()
        if ability_level(hero, ability) <= 0 then return end
        if ability == B1_ID then cast_bull_q(hero)
        elseif ability == B2_ID then cast_roar(hero) end
    end)
    local bus = JiuDou.core.events
    local hit = bus.on("combat.basic_hit", function(report)
        if heroes[report.target] then bull_counterattack(report.target) end
    end)
    if runtime_scope then runtime_scope:own(function() bus.off(hit) end) end
end

function module.start(hero_results, borrowing)
    if started then return false end
    runtime_scope = lifecycle and lifecycle.acquire("rogue.skills.hero_damage", function()
        for _, hero in ipairs(hero_order) do update_low_bonus(hero, states[hero], 0) end
        started, spell_trigger, clock_timer, now = false, nil, nil, 0
        heroes, states, hero_order = {}, {}, {}
    end) or nil
    started = true
    B1_ID, B4_ID = rawcode_to_integer("A0B1"), rawcode_to_integer("A0B4")
    B2_ID, B3_ID = rawcode_to_integer("A0B2"), rawcode_to_integer("A0B3")
    for _, result in ipairs(hero_results or {}) do
        if result.unit ~= nil and result.hero and (borrowing or result.hero.rawcode == "H0B0") then
            heroes[result.unit] = true
            hero_order[#hero_order + 1] = result.unit
            if result.hero.rawcode == "H0B0" then damage_service.register_target(result.unit) end
            state_for(result.unit)
        end
    end
    register_events()
    if next(heroes) and events then
        local token = events.on("combat.damage", on_damaged, 100)
        local reset = events.on("evolution.training.changed", function(change)
            if heroes[change.hero] then
                local state = state_for(change.hero)
                state.hits, state.empowered, state.echoes = 0, false, {}
                update_low_bonus(change.hero, state, 0)
            end
        end)
        local switched = events.on("skill.copy_switched", function(change)
            local hero, code = change.hero, change.from
            if not heroes[hero] then return end
            local state = state_for(hero)
            if code == "A0B1" then state.hits = 0 end
            if code == "A0B2" then state.roarUntil, state.roarReduction = nil, nil end
            if code == "A0B3" then update_low_bonus(hero, state, 0) end
            if code == "A0B4" then state.empowered = false end
            for index = #state.echoes, 1, -1 do
                if state.echoes[index].origin:find(code, 1, true) then table.remove(state.echoes, index) end
            end
        end)
        if runtime_scope then runtime_scope:own(function()
            events.off(token)
            events.off(reset)
            events.off(switched)
        end) end
    end
    if next(heroes) then clock_timer = timer_service.every(0.25, update_defense, runtime_scope) end
    return true
end

function module.stop()
    return lifecycle ~= nil and lifecycle.release("rogue.skills.hero_damage") or false
end

JiuDou.publish("gameplay.rogue.skills.hero_damage", module)
return module
