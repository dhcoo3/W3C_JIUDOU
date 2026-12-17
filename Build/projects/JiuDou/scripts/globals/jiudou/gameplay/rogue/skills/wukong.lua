--- 孙悟空技能 Lua 运行时。
--- 所有客户端执行相同事件和确定性随机，不在 GetLocalPlayer 分支中修改游戏状态。
local jass = J.Common
local config = JiuDou.module("gameplay.rogue.config")
local state_store = JiuDou.module("gameplay.rogue.state")
local skill_damage = JiuDou.module("gameplay.combat.skill_damage")
local damage_service = JiuDou.module("gameplay.combat.damage")
local evolution = JiuDou.module("gameplay.evolution.main")

local module = {}
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local resource_api = JiuDou.core and JiuDou.core.resource
local timer_service = JiuDou.core and JiuDou.core.timer
local runtime_scope = nil
local started = false
local heroes = {}
local combat_states = {}
local w_leaps = {}
local monkeys = {}
local assisting = {}
local spell_trigger = nil
local death_trigger = nil
local stack_timer = nil
local now = 0
local session_seed = 1
local attack_sequence = 0
local kill_sequence = 0

local Q_RAWCODE = "A0W1"
local Q_SWEEP_MODEL = "war3mapModel\\jd_wukong_sweep.mdx"
local Q_SWEEP_MODEL_RADIUS = 325
local W_RAWCODE = "A0W2"
local W_IMPACT_MODEL = "war3mapModel\\jd_wukong_dash_impact.mdx"
local W_IMPACT_DURATION = 2.2
-- Spell Throw Alternate 的砸地音效在动作开始后 750 ms。
local W_LEAP_INTERVAL = 0.03
local W_LEAP_STEPS = 25
local E_RAWCODE = "A0W3"
local R_RAWCODE = "A0W4"
local STACK_DISPLAY_RAWCODE = "R0W3"
local TIMED_LIFE_BUFF = "B0W2"
local MONKEY_ACQUIRE_RANGE = 900
local MODULUS = 2147483647
-- jd_hero_wukong.mdx 的动作索引，起始值为 0。
local ATTACK_2_ANIMATION = 1
local SPELL_THROW_ALTERNATE_ANIMATION = 2
local SPELL_CHANNEL_ALTERNATE_ANIMATION = 3

local function rawcode_to_integer(rawcode)
    if type(rawcode) ~= "string" or #rawcode ~= 4 then return nil end
    local a, b, c, d = string.byte(rawcode, 1, 4)
    return a * 0x1000000 + b * 0x10000 + c * 0x100 + d
end

local Q_ID = rawcode_to_integer(Q_RAWCODE)
local W_ID = rawcode_to_integer(W_RAWCODE)
local E_ID = rawcode_to_integer(E_RAWCODE)
local R_ID = rawcode_to_integer(R_RAWCODE)
local STACK_DISPLAY_ID = rawcode_to_integer(STACK_DISPLAY_RAWCODE)
local TIMED_LIFE_ID = rawcode_to_integer(TIMED_LIFE_BUFF)
local WUKONG_ID = rawcode_to_integer("H0W0")
local CROW_FORM_ID = rawcode_to_integer("Amrf")

local function play_wukong_animation(hero, sequence)
    local animate = J.SetUnitAnimationByIndex or jass.SetUnitAnimationByIndex
    if type(animate) == "function" and type(jass.GetUnitTypeId) == "function"
        and jass.GetUnitTypeId(hero) == WUKONG_ID then
        animate(hero, sequence)
    end
end

local function is_alive(unit_handle)
    if unit_handle == nil or type(jass.GetUnitState) ~= "function" then return false end
    return jass.GetUnitState(unit_handle, jass.UNIT_STATE_LIFE) > 0.405
end

local function ability_level(hero, ability_id)
    return type(jass.GetUnitAbilityLevel) == "function" and (jass.GetUnitAbilityLevel(hero, ability_id) or 0) or 0
end

local function skill_value(hero, skill_rawcode, key)
    local state = state_store.get_by_hero(hero)
    local values = state and state.skills[skill_rawcode] or nil
    return values and values[key] or 0
end

local function common_value(hero, key)
    local state = state_store.get_by_hero(hero)
    return state and state.common[key] or 0
end

local function final_skill_damage(hero, attribute_id, multiplier_tenth)
    return skill_damage.calculate(
        hero,
        attribute_id,
        multiplier_tenth,
        common_value(hero, "skill_damage_percent")
    )
end

local function damage(hero, target, amount, damage_type, origin)
    if amount <= 0 or not is_alive(target) or not jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then return end
    if not damage_service.deal(hero, target, amount, damage_type, origin) then
        print("悟空技能伤害执行失败：UnitDamageTarget 参数不兼容")
    end
end

local function sorted_enemies(hero, x, y, radius)
    local result = {}
    local group = jass.CreateGroup()
    jass.GroupEnumUnitsInRange(group, x, y, radius, nil)
    jass.ForGroup(group, function()
        local target = jass.GetEnumUnit()
        if is_alive(target) and jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then
            table.insert(result, target)
        end
    end)
    jass.DestroyGroup(group)
    table.sort(result, function(left, right)
        if type(jass.GetHandleId) == "function" then return jass.GetHandleId(left) < jass.GetHandleId(right) end
        return tostring(left) < tostring(right)
    end)
    return result
end

local function add_effect(path, x, y, scale, duration)
    if type(jass.AddSpecialEffect) ~= "function" then return end
    local effect = jass.AddSpecialEffect(path, x, y)
    if not effect or effect == 0 then return end
    if scale and scale ~= 1 then
        local effect_api = JiuDou.module("platform.effect")
        if effect_api then effect_api.set_size(effect, scale) end
    end
    if type(jass.DestroyEffect) ~= "function" then return end
    if duration and timer_service then
        local scope = runtime_scope
        if scope then resource_api.effect(scope, effect) end
        timer_service.after(duration, function()
            if scope then scope:detach(effect) end
            jass.DestroyEffect(effect)
        end, scope)
    else
        jass.DestroyEffect(effect)
    end
end

local function cast_q(hero, level)
    local runtime = config.get_skill_runtime("H0W0", Q_RAWCODE)
    local radius = runtime.area + skill_value(hero, Q_RAWCODE, "area_add")
    local target_count = runtime.targetCount + skill_value(hero, Q_RAWCODE, "target_count_add")
    local multiplier = runtime.damageMultiplierTenth[level] or runtime.damageMultiplierTenth[#runtime.damageMultiplierTenth]
    local amount = final_skill_damage(hero, runtime.damageAttribute, multiplier)
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    timer_service.after(0, function()
        if is_alive(hero) and not w_leaps[hero] then play_wukong_animation(hero, SPELL_CHANNEL_ALTERNATE_ANIMATION) end
    end, runtime_scope)
    if radius > 0 then add_effect(Q_SWEEP_MODEL, x, y, radius / Q_SWEEP_MODEL_RADIUS) end
    local targets = sorted_enemies(hero, x, y, radius)
    for index = 1, math.min(target_count, #targets) do damage(hero, targets[index], amount, nil, "skill.A0W1") end
end

local function walkable_position(from_x, from_y, target_x, target_y, maximum_range)
    local dx, dy = target_x - from_x, target_y - from_y
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance > maximum_range and distance > 0 then
        target_x = from_x + dx * maximum_range / distance
        target_y = from_y + dy * maximum_range / distance
    end
    if type(jass.IsTerrainPathable) ~= "function" or jass.PATHING_TYPE_WALKABILITY == nil then
        return target_x, target_y
    end
    local final_dx, final_dy = target_x - from_x, target_y - from_y
    local final_distance = math.sqrt(final_dx * final_dx + final_dy * final_dy)
    if final_distance <= 0 then return from_x, from_y end
    local ux, uy = final_dx / final_distance, final_dy / final_distance
    local probe = final_distance
    while probe > 0 do
        local x, y = from_x + ux * probe, from_y + uy * probe
        if not jass.IsTerrainPathable(x, y, jass.PATHING_TYPE_WALKABILITY) then return x, y end
        probe = probe - 32
    end
    return from_x, from_y
end

local mirror_strike

local function land_w(hero, level, start_x, start_y)
    local runtime = config.get_skill_runtime("H0W0", W_RAWCODE)
    local target_x, target_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    add_effect(W_IMPACT_MODEL, target_x, target_y, nil, W_IMPACT_DURATION)
    local branch = evolution.branch(hero, "H0W0")
    local radius = runtime.area + skill_value(hero, W_RAWCODE, "area_add") + evolution.area_bonus(hero, W_RAWCODE)
    if branch == 1 then
        add_effect("Abilities\\Spells\\Orc\\WarStomp\\WarStompCaster.mdl", target_x, target_y)
    end
    local multiplier = runtime.damageMultiplierTenth[level] or runtime.damageMultiplierTenth[#runtime.damageMultiplierTenth]
    local amount = final_skill_damage(hero, runtime.damageAttribute, multiplier)
    amount = math.floor(amount * (100 + skill_value(hero, W_RAWCODE, "slam_power")) / 100)
    if skill_value(hero, W_RAWCODE, "slam_origin") > 0 then
        add_effect("Abilities\\Spells\\Orc\\WarStomp\\WarStompCaster.mdl", start_x, start_y)
        for _, target in ipairs(sorted_enemies(hero, start_x, start_y, radius)) do
            damage(hero, target, math.floor(amount / 2), nil, "skill.A0W2.origin")
        end
    end
    local center = skill_value(hero, W_RAWCODE, "slam_center")
    local targets = sorted_enemies(hero, target_x, target_y, radius)
    for _, target in ipairs(targets) do
        local dx, dy = jass.GetUnitX(target) - target_x, jass.GetUnitY(target) - target_y
        local hit = dx * dx + dy * dy <= 180 * 180 and math.floor(amount * (100 + center) / 100) or amount
        damage(hero, target, hit, nil, "skill.A0W2")
    end
    if is_alive(hero) and (branch == 2 or evolution.awakened(hero, "H0W0")) then
        mirror_strike(hero, target_x, target_y, targets, branch)
    end
end

local function restore_leap_height(hero, leap)
    if leap.ground_height ~= nil then jass.SetUnitFlyHeight(hero, leap.ground_height, 0) end
end

local function stop_w_leap(hero)
    local leap = w_leaps[hero]
    if not leap then return end
    w_leaps[hero] = nil
    if runtime_scope then runtime_scope:detach(leap) end
    timer_service.cancel(leap.timer, runtime_scope)
    restore_leap_height(hero, leap)
end

local function cast_w(hero, level, target_x, target_y)
    stop_w_leap(hero)
    local runtime = config.get_skill_runtime("H0W0", W_RAWCODE)
    local start_x, start_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local maximum_range = runtime.range + skill_value(hero, W_RAWCODE, "range_add") + skill_value(hero, W_RAWCODE, "slam_range")
    target_x, target_y = walkable_position(start_x, start_y, target_x, target_y, maximum_range)
    local dx, dy = target_x - start_x, target_y - start_y
    local height = math.min(116, 48 + math.sqrt(dx * dx + dy * dy) * 0.10)
    local leap = {x = start_x, y = start_y, step = 0}
    if type(jass.GetUnitFlyHeight) == "function" and type(jass.SetUnitFlyHeight) == "function" then
        leap.ground_height = jass.GetUnitFlyHeight(hero)
        -- 为地面单位开启飞行高度控制，移除临时能力后仍可逐帧设置高度。
        if ability_level(hero, CROW_FORM_ID) == 0 and jass.UnitAddAbility(hero, CROW_FORM_ID) then
            jass.UnitRemoveAbility(hero, CROW_FORM_ID)
        end
    end
    w_leaps[hero] = leap
    if runtime_scope then
        runtime_scope:add(leap, function() restore_leap_height(hero, leap) end)
    end
    play_wukong_animation(hero, SPELL_THROW_ALTERNATE_ANIMATION)
    leap.timer = timer_service.every(W_LEAP_INTERVAL, function()
        local moved_x, moved_y = jass.GetUnitX(hero) - leap.x, jass.GetUnitY(hero) - leap.y
        if not is_alive(hero) or ability_level(hero, W_ID) <= 0
            or (jass.IsUnitPaused and jass.IsUnitPaused(hero)) or moved_x * moved_x + moved_y * moved_y > 72 * 72 then
            stop_w_leap(hero)
            return
        end
        leap.step = leap.step + 1
        local progress = leap.step / W_LEAP_STEPS
        local distance = progress * progress * (3 - 2 * progress)
        leap.x, leap.y = start_x + dx * distance, start_y + dy * distance
        jass.SetUnitX(hero, leap.x)
        jass.SetUnitY(hero, leap.y)
        if leap.step < W_LEAP_STEPS then
            if leap.ground_height ~= nil then
                jass.SetUnitFlyHeight(hero, leap.ground_height + 4 * height * progress * (1 - progress), 0)
            end
        else
            stop_w_leap(hero)
            land_w(hero, level, start_x, start_y)
        end
    end, runtime_scope)
end

local function deterministic_percent(sequence, hero, salt)
    local handle_id = type(jass.GetHandleId) == "function" and jass.GetHandleId(hero) or 1
    local value = (session_seed + sequence * 48271 + handle_id * 97 + salt * 7919) % MODULUS
    return value % 100 + 1
end

local function combat_state(hero)
    local state = combat_states[hero]
    if state == nil then
        state = {stacks = 0, remainingTicks = 0}
        combat_states[hero] = state
    end
    return state
end

local function update_stack_display(hero, stacks)
    if STACK_DISPLAY_ID == nil then return end
    if stacks > 0 then
        if ability_level(hero, STACK_DISPLAY_ID) <= 0 then jass.UnitAddAbility(hero, STACK_DISPLAY_ID) end
    elseif ability_level(hero, STACK_DISPLAY_ID) > 0 then
        jass.UnitRemoveAbility(hero, STACK_DISPLAY_ID)
    end
end

local function war_spirit_crit_chance(hero, runtime, level, stacks)
    local base = runtime.critChance[level] or runtime.critChance[#runtime.critChance]
    local per_stack = (runtime.critPerStack[level] or runtime.critPerStack[#runtime.critPerStack])
        + skill_value(hero, E_RAWCODE, "crit_per_stack_add")
    return math.min(100, base + stacks * per_stack)
end

local function on_attack(hero, target, is_critical)
    if is_critical then play_wukong_animation(hero, ATTACK_2_ANIMATION) end
    local level = ability_level(hero, E_ID)
    if level <= 0 or not is_alive(hero) or not is_alive(target)
        or not jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then return end
    local runtime = config.get_skill_runtime("H0W0", E_RAWCODE)
    local state = combat_state(hero)
    state.stacks = math.min(runtime.maxStacks, state.stacks + 1)
    local duration = runtime.duration + skill_value(hero, E_RAWCODE, "duration_add")
    state.remainingTicks = math.max(1, duration * 4)
    update_stack_display(hero, state.stacks)
    attack_sequence = attack_sequence + 1
    local chance = war_spirit_crit_chance(hero, runtime, level, state.stacks)
    if deterministic_percent(attack_sequence, hero, 31) <= chance then
        if not is_critical then play_wukong_animation(hero, ATTACK_2_ANIMATION) end
        local multiplier = runtime.procDamageMultiplierTenth[level]
            or runtime.procDamageMultiplierTenth[#runtime.procDamageMultiplierTenth]
        local bonus = final_skill_damage(hero, runtime.procDamageAttribute, multiplier)
        damage(hero, target, bonus, jass.DAMAGE_TYPE_NORMAL, "skill.A0W3")
        add_effect("Abilities\\Spells\\Other\\Stampede\\StampedeMissileDeath.mdl", jass.GetUnitX(target), jass.GetUnitY(target))
    end
end

local function reset_stacks(hero, state)
    state.stacks, state.remainingTicks = 0, 0
    update_stack_display(hero, 0)
end

local function distance_squared(unit, x, y)
    local dx, dy = jass.GetUnitX(unit) - x, jass.GetUnitY(unit) - y
    return dx * dx + dy * dy
end

local function order_monkey(monkey, state)
    if type(jass.IssueTargetOrder) ~= "function" then return end
    local hero, target = state.owner, state.target
    local x, y = jass.GetUnitX(monkey), jass.GetUnitY(monkey)
    local radius_squared = MONKEY_ACQUIRE_RANGE * MONKEY_ACQUIRE_RANGE
    if target ~= hero and is_alive(target) and jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero))
        and distance_squared(target, x, y) <= radius_squared
        and (type(jass.GetUnitCurrentOrder) ~= "function" or jass.GetUnitCurrentOrder(monkey) ~= 0) then
        return
    end

    local nearest, nearest_distance
    for _, enemy in ipairs(sorted_enemies(hero, x, y, MONKEY_ACQUIRE_RANGE)) do
        local distance = distance_squared(enemy, x, y)
        if nearest_distance == nil or distance < nearest_distance then
            nearest, nearest_distance = enemy, distance
        end
    end
    if nearest then
        state.target = jass.IssueTargetOrder(monkey, "attack", nearest) and nearest or nil
    elseif target ~= hero and is_alive(hero) then
        state.target = jass.IssueTargetOrder(monkey, "smart", hero) and hero or nil
    end
end

local function summon_monkeys(hero, x, y, count, duration, summon_rawcode, source)
    local unit_id = rawcode_to_integer(summon_rawcode)
    if unit_id == nil then return end
    for index = 1, count do
        local angle = (index - 1) * 6.283185307179586 / math.max(1, count)
        local spawn_x = x + math.cos(angle) * 96
        local spawn_y = y + math.sin(angle) * 96
        local summon = jass.CreateUnit(jass.GetOwningPlayer(hero), unit_id, spawn_x, spawn_y, angle * 57.29577951308232)
        if summon ~= nil then
            local state = {
                owner = hero, source = source, rawcode = summon_rawcode,
                duration = duration, expiresAt = now + duration,
            }
            monkeys[summon] = state
            damage_service.register_attack_source(summon, hero)
            if type(jass.SetUnitScale) == "function" then jass.SetUnitScale(summon, 0.75, 0.75, 0.75) end
            if type(jass.UnitApplyTimedLife) == "function" then jass.UnitApplyTimedLife(summon, TIMED_LIFE_ID, duration) end
            order_monkey(summon, state)
        end
    end
end

local function ordered_monkeys(hero)
    local result = {}
    for monkey, state in pairs(monkeys) do
        if not hero or (state.owner == hero and not state.dead and is_alive(monkey)) then
            result[#result + 1] = monkey
        end
    end
    table.sort(result, function(a, b) return jass.GetHandleId(a) < jass.GetHandleId(b) end)
    return result
end

local function remove_monkey(monkey)
    if not monkeys[monkey].dead then damage_service.unregister_attack_source(monkey) end
    monkeys[monkey] = nil
    jass.RemoveUnit(monkey)
end

mirror_strike = function(hero, x, y, targets, branch)
    local runtime = config.get_skill_runtime("H0W0", R_RAWCODE)
    if branch == 2 then
        summon_monkeys(hero, x, y, evolution.CLONE_COUNT + skill_value(hero, W_RAWCODE, "clone_count"),
            evolution.CLONE_SECONDS + skill_value(hero, W_RAWCODE, "clone_time"), runtime.summonRawcode, W_RAWCODE)
    end
    local assist = skill_value(hero, W_RAWCODE, "clone_assist") > 0
    local awakened = evolution.awakened(hero, "H0W0")
    if not awakened and not assist then return end
    local clones = ordered_monkeys(hero)
    if #clones == 0 then
        summon_monkeys(hero, x, y, 1, evolution.CLONE_SECONDS, runtime.summonRawcode, W_RAWCODE)
        clones = ordered_monkeys(hero)
    end
    local amount = final_skill_damage(hero, runtime.summonDamageAttribute, runtime.summonDamageMultiplierTenth)
    local count = math.min(assist and (awakened and 5 or 2) or evolution.STRIKE_LIMIT, #clones)
    assisting[hero] = true
    for i = 1, count do
        local angle = 2 * math.pi * (i - 1) / count
        local sx, sy = x + math.cos(angle) * 96, y + math.sin(angle) * 96
        local monkey = clones[i]
        jass.SetUnitPosition(monkey, sx, sy)
        add_effect("Abilities\\Spells\\Orc\\MirrorImage\\MirrorImageCaster.mdl", sx, sy)
        for _, target in ipairs(targets) do
            if is_alive(target) then damage(hero, target, amount, jass.DAMAGE_TYPE_NORMAL, "skill.A0W2.clone") end
        end
        monkeys[monkey].target = nil
        order_monkey(monkey, monkeys[monkey])
    end
    assisting[hero] = nil
end

local function on_kill(hero, dying)
    -- 分身伤害归属主人，但不能在同一伤害调用栈再次通过击杀召唤。
    if assisting[hero] then return end
    local level = ability_level(hero, R_ID)
    if level <= 0 then return end
    local runtime = config.get_skill_runtime("H0W0", R_RAWCODE)
    kill_sequence = kill_sequence + 1
    local chance = runtime.chance[level] or runtime.chance[#runtime.chance]
    if deterministic_percent(kill_sequence, hero, 73) > chance then return end
    local count = runtime.summonCount + skill_value(hero, R_RAWCODE, "summon_count_add")
    local duration = runtime.summonDuration + skill_value(hero, R_RAWCODE, "summon_duration_add")
    local x, y = jass.GetUnitX(dying), jass.GetUnitY(dying)
    add_effect("Abilities\\Spells\\Orc\\MirrorImage\\MirrorImageCaster.mdl", x, y)
    summon_monkeys(hero, x, y, count, duration, runtime.summonRawcode, R_RAWCODE)
end

-- 追影和觉醒唤出的短时分身不要求已学会击杀召唤被动。
local function monkey_damage(owner)
    local runtime = config.get_skill_runtime("H0W0", R_RAWCODE)
    local amount = final_skill_damage(owner, runtime.summonDamageAttribute, runtime.summonDamageMultiplierTenth)
    return math.floor(amount * (100 + skill_value(owner, W_RAWCODE, "clone_power")) / 100)
end

function module.summon_view(unit)
    local state = monkeys[unit]
    if not state or state.dead or not state.expiresAt or not is_alive(unit) then return end
    return {
        rawcode = state.rawcode,
        damage = is_alive(state.owner) and monkey_damage(state.owner) or 0,
        duration = state.duration,
        remaining = math.max(0, state.expiresAt - now),
    }
end

local function on_monkey_attack(owner, target)
    if assisting[owner] or not is_alive(owner) then return end
    local amount = monkey_damage(owner)
    assisting[owner] = true
    damage(owner, target, amount, jass.DAMAGE_TYPE_NORMAL, "skill.A0W4")
    assisting[owner] = nil
end

local function register_events()
    spell_trigger = jass.CreateTrigger()
    death_trigger = jass.CreateTrigger()
    if runtime_scope ~= nil then
        resource_api.trigger(runtime_scope, spell_trigger)
        resource_api.trigger(runtime_scope, death_trigger)
    end
    for player_id = 0, 15 do
        local player = jass.Player(player_id)
        jass.TriggerRegisterPlayerUnitEvent(spell_trigger, player, jass.EVENT_PLAYER_UNIT_SPELL_EFFECT, nil)
        jass.TriggerRegisterPlayerUnitEvent(death_trigger, player, jass.EVENT_PLAYER_UNIT_DEATH, nil)
    end
    jass.TriggerAddAction(spell_trigger, function()
        local hero = jass.GetTriggerUnit()
        if not heroes[hero] then return end
        local ability_id = jass.GetSpellAbilityId()
        local level = ability_level(hero, ability_id)
        if level <= 0 then return end
        if ability_id == Q_ID then
            cast_q(hero, level)
        elseif ability_id == W_ID then
            local target_x = jass.GetSpellTargetX()
            local target_y = jass.GetSpellTargetY()
            -- 位移从施法结算后开始，保留原生耗魔和冷却。
            timer_service.after(0, function()
                if is_alive(hero) and ability_level(hero, W_ID) > 0 then cast_w(hero, level, target_x, target_y) end
            end, runtime_scope)
        end
    end)
    local bus = JiuDou.core.events
    local hit = bus.on("combat.basic_hit", function(report)
        local hero, target = report.source, report.target
        local state = monkeys[hero]
        if state and not state.dead then on_monkey_attack(state.owner, target)
        elseif heroes[hero] then on_attack(hero, target, report.isCritical) end
    end)
    if runtime_scope then runtime_scope:own(function() bus.off(hit) end) end
    local switched = bus.on("skill.copy_switched", function(change)
        local hero, code = change.hero, change.from
        if code == E_RAWCODE and combat_states[hero] then reset_stacks(hero, combat_states[hero]) end
        if code == W_RAWCODE then stop_w_leap(hero) end
        if code == W_RAWCODE or code == R_RAWCODE then
            for _, monkey in ipairs(ordered_monkeys(hero)) do
                if monkeys[monkey].source == code then remove_monkey(monkey) end
            end
        end
    end)
    if runtime_scope then runtime_scope:own(function() bus.off(switched) end) end
    jass.TriggerAddAction(death_trigger, function()
        local dying = type(jass.GetDyingUnit) == "function" and jass.GetDyingUnit() or jass.GetTriggerUnit()
        if dying == nil then return end
        stop_w_leap(dying)
        local monkey = monkeys[dying]
        if monkey then
            monkey.dead = true
            damage_service.unregister_attack_source(dying)
        end
        if combat_states[dying] then reset_stacks(dying, combat_states[dying]) end
        local hero = type(jass.GetKillingUnit) == "function" and jass.GetKillingUnit() or nil
        if not heroes[hero] or not is_alive(hero) or not jass.IsUnitEnemy(dying, jass.GetOwningPlayer(hero)) then return end
        on_kill(hero, dying)
    end)
end

local function start_combat_timer()
    stack_timer = timer_service and timer_service.every(0.25, function()
        now = now + 0.25
        for hero, state in pairs(combat_states) do
            if state.stacks > 0 then
                state.remainingTicks = state.remainingTicks - 1
                if state.remainingTicks <= 0 then reset_stacks(hero, state) end
            end
        end
        for _, monkey in ipairs(ordered_monkeys()) do
            local state = monkeys[monkey]
            -- 离开原生死亡事件后再移除尸体，保留其他系统的死亡回调。
            if state.dead or not is_alive(monkey) then remove_monkey(monkey)
            else order_monkey(monkey, state) end
        end
    end, runtime_scope) or nil
end

function module.start(hero_results, seed, borrowing)
    if started then return false end
    runtime_scope = lifecycle and lifecycle.acquire("rogue.skills.wukong", function()
        for _, monkey in ipairs(ordered_monkeys()) do remove_monkey(monkey) end
        for hero, state in pairs(combat_states) do
            if state.stacks > 0 then reset_stacks(hero, state) end
        end
        heroes, combat_states, w_leaps, monkeys, assisting = {}, {}, {}, {}, {}
        now, attack_sequence, kill_sequence = 0, 0, 0
        started, spell_trigger, death_trigger, stack_timer = false, nil, nil, nil
    end) or nil
    started = true
    session_seed = math.max(1, math.floor(tonumber(seed) or 1))
    for _, result in ipairs(hero_results or {}) do
        if result.unit ~= nil and result.hero and (borrowing or result.hero.rawcode == "H0W0") then
            heroes[result.unit] = true
        end
    end
    register_events()
    start_combat_timer()
    return true
end

function module.stack_view(hero)
    local state = combat_states[hero]
    if state and state.stacks > 0 and state.remainingTicks > 0 then
        local level = ability_level(hero, E_ID)
        if level <= 0 then return end
        local runtime = config.get_skill_runtime("H0W0", E_RAWCODE)
        local next_stacks = math.min(runtime.maxStacks, state.stacks + 1)
        return state.stacks, runtime.maxStacks, state.remainingTicks / 4,
            war_spirit_crit_chance(hero, runtime, level, next_stacks)
    end
end

function module.stop()
    return lifecycle ~= nil and lifecycle.release("rogue.skills.wukong") or false
end

JiuDou.publish("gameplay.rogue.skills.wukong", module)
return module
