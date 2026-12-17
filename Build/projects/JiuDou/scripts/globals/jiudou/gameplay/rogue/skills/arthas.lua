--- 阿尔萨斯技能运行时：死亡缠绕、冰龙卷、霜之哀伤与亡灵大军。
--- 伤害、控制、召唤与特效分开结算；跨玩家的游戏状态不放入本地 UI 分支。
local jass = J.Common

local config = JiuDou.module("gameplay.rogue.config")
local state_store = JiuDou.module("gameplay.rogue.state")
local skill_damage = JiuDou.module("gameplay.combat.skill_damage")
local damage_service = JiuDou.module("gameplay.combat.damage")
local evolution = JiuDou.module("gameplay.evolution.main")
local recovery = JiuDou.module("gameplay.combat.recovery")
local effect = JiuDou.module("platform.effect")
local animation_timing = JiuDou.module("gameplay.rogue.animation_timing")
local cooldown = JiuDou.module("gameplay.skill.cooldown")


local module = {}
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local resource_api = JiuDou.core and JiuDou.core.resource
local timer_service = JiuDou.core and JiuDou.core.timer
local runtime_scope = nil
local started = false
local heroes = {}
local hero_states = {}
local summon_owners = {}
local active_tornadoes = {}
local active_frost_bolts = {}
local transient_effects = {}
local orb_timers = {}
local spell_trigger = nil
local death_trigger = nil
local update_timer = nil
local elapsed_ticks = 0
local now = 0

local Q_RAWCODE, W_RAWCODE, E_RAWCODE, R_RAWCODE = "A0E1", "A0E2", "A0E3", "A0E4"
local DISPLAY_RAWCODE, SACRIFICE_RAWCODE = "R0E3", "R0E4"
local TIMED_LIFE_RAWCODE = "BTLF"
local Q_ID = nil
local W_ID = nil
local E_ID = nil
local R_ID = nil
local DISPLAY_ID = nil
local SACRIFICE_ID = nil
local TIMED_LIFE_ID = nil
local SOUL_ORB_MODEL = "Abilities\\Spells\\Undead\\DeathCoil\\UndeadDeathCoilMissile.mdl"
local SOUL_IMPACT_MODEL = "Abilities\\Spells\\Undead\\DeathCoil\\UndeadDeathCoilSpecialArt.mdl"
local HEAL_MODEL = "Abilities\\Spells\\Undead\\VampiricAura\\VampiricAuraTarget.mdl"
local TORNADO_MODEL = "war3mapModel\\arthas_ice_tornado.mdx"
local FROST_BOLT_MODEL = "war3mapModel\\arthas_frost_bolt.mdx"
local FROSTMOURNE_HIT_MODEL = "Abilities\\Spells\\Undead\\FrostNova\\FrostNovaTarget.mdl"
local FROST_STACK_MODEL = "Abilities\\Spells\\Undead\\FrostArmor\\FrostArmorDamage.mdl"
local FROST_FULL_MODEL = "Abilities\\Spells\\Undead\\FrostArmor\\FrostArmorTarget.mdl"
local SUMMON_MODEL = "Abilities\\Spells\\Undead\\AnimateDead\\AnimateDeadTarget.mdl"
local SACRIFICE_MODEL = "Abilities\\Spells\\Undead\\DarkRitual\\DarkRitualTarget.mdl"
local TICK_SECONDS = 0.05

local function rawcode_to_integer(rawcode)
    if type(rawcode) ~= "string" or #rawcode ~= 4 then return nil end
    local a, b, c, d = string.byte(rawcode, 1, 4)
    return a * 0x1000000 + b * 0x10000 + c * 0x100 + d
end

local function integer_to_rawcode(value)
    value = math.floor(tonumber(value) or 0)
    if value <= 0 then return "" end
    local a = math.floor(value / 0x1000000) % 256
    local b = math.floor(value / 0x10000) % 256
    local c = math.floor(value / 0x100) % 256
    local d = value % 256
    return string.char(a, b, c, d)
end

local function is_alive(unit_handle)
    return unit_handle ~= nil and type(jass.GetUnitState) == "function"
        and (jass.GetUnitState(unit_handle, jass.UNIT_STATE_LIFE) or 0) > 0.405
end

local function ability_level(hero, ability_id)
    return type(jass.GetUnitAbilityLevel) == "function"
        and math.floor(jass.GetUnitAbilityLevel(hero, ability_id) or 0) or 0
end

local function skill_value(hero, skill_rawcode, key)
    local state = state_store.get_by_hero(hero)
    local values = state and state.skills[skill_rawcode] or nil
    return values and math.floor(tonumber(values[key]) or 0) or 0
end

local function common_value(hero, key)
    local state = state_store.get_by_hero(hero)
    return state and math.floor(tonumber(state.common[key]) or 0) or 0
end

local function final_skill_damage(hero, attribute, multiplier_tenth)
    return skill_damage.calculate(
        hero,
        attribute,
        multiplier_tenth,
        common_value(hero, "skill_damage_percent")
    )
end

local function final_skill_damage_hundredth(hero, attribute, multiplier_hundredth)
    return skill_damage.calculate_hundredth(
        hero,
        attribute,
        multiplier_hundredth,
        common_value(hero, "skill_damage_percent")
    )
end

local function damage(hero, target, amount, damage_type, origin)
    if amount <= 0 or not is_alive(target) or type(jass.IsUnitEnemy) ~= "function"
        or not jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then
        return false
    end
    return damage_service.deal(hero, target, amount, damage_type or jass.DAMAGE_TYPE_MAGIC, origin)
end

local function add_effect_at(path, x, y, scale)
    if type(jass.AddSpecialEffect) ~= "function" then return nil end
    local visual = jass.AddSpecialEffect(path, x, y)
    if visual == nil then return nil end

    if type(scale) == "number" and scale > 0 then
        effect.set_size(visual, scale)
    end

    transient_effects[visual] = true
    local function finish()
        if transient_effects[visual] then
            transient_effects[visual] = nil
            if type(jass.DestroyEffect) == "function" then jass.DestroyEffect(visual) end
        end
    end
    if timer_service ~= nil and type(timer_service.after) == "function" then
        timer_service.after(0.90, finish, runtime_scope)
    else
        finish()
    end
    return visual
end

local function show_hero_message(hero, message)
    if type(jass.GetOwningPlayer) ~= "function" or type(jass.DisplayTimedTextToPlayer) ~= "function" then return end
    jass.DisplayTimedTextToPlayer(jass.GetOwningPlayer(hero), 0.0, 0.0, 2.5, message)
end

local function play_target_effect(path, unit_handle, attachment)
    if type(jass.AddSpecialEffectTarget) ~= "function" then return nil end
    return jass.AddSpecialEffectTarget(path, unit_handle, attachment or "origin")
end

local function destroy_effect(effect)
    if effect ~= nil and type(jass.DestroyEffect) == "function" then jass.DestroyEffect(effect) end
end

-- 一次性技能特效需要留出播放时间；创建后立即 DestroyEffect 会让不同模型
-- 在游戏里都退化成同一帧的默认表现。由技能模块统一持有并在生命周期结束时清理。
local function clear_transient_effects()
    for visual in pairs(transient_effects) do
        destroy_effect(visual)
        transient_effects[visual] = nil
    end
end

local function distance_squared(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return dx * dx + dy * dy
end

local function sorted_enemies(hero, x, y, radius)
    local result = {}
    if type(jass.CreateGroup) ~= "function" or type(jass.GroupEnumUnitsInRange) ~= "function"
        or type(jass.ForGroup) ~= "function" then
        return result
    end
    local group = jass.CreateGroup()
    jass.GroupEnumUnitsInRange(group, x, y, radius, nil)
    jass.ForGroup(group, function()
        local target = jass.GetEnumUnit()
        if is_alive(target) and jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then
            table.insert(result, target)
        end
    end)
    if type(jass.DestroyGroup) == "function" then jass.DestroyGroup(group) end
    table.sort(result, function(left, right)
        local left_distance = distance_squared(jass.GetUnitX(left), jass.GetUnitY(left), x, y)
        local right_distance = distance_squared(jass.GetUnitX(right), jass.GetUnitY(right), x, y)
        if left_distance ~= right_distance then return left_distance < right_distance end
        if type(jass.GetHandleId) == "function" then return jass.GetHandleId(left) < jass.GetHandleId(right) end
        return tostring(left) < tostring(right)
    end)
    return result
end

local function update_summon_orders(hero, state)
    if type(jass.IssueTargetOrder) ~= "function" or type(jass.GetUnitX) ~= "function"
        or type(jass.GetUnitY) ~= "function" then
        return
    end

    local retarget_radius = 900
    local retarget_radius_squared = retarget_radius * retarget_radius
    for summon, summon_state in pairs(state.summons) do
        if is_alive(summon) and now >= summon_state.nextTargetScanAt then
            summon_state.nextTargetScanAt = now + 0.25
            local summon_x, summon_y = jass.GetUnitX(summon), jass.GetUnitY(summon)
            local target = summon_state.target
            if target ~= nil and (not is_alive(target)
                or not jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero))
                or distance_squared(summon_x, summon_y, jass.GetUnitX(target), jass.GetUnitY(target)) > retarget_radius_squared) then
                target = nil
                summon_state.target = nil
            end

            if target == nil then
                target = sorted_enemies(hero, summon_x, summon_y, retarget_radius)[1]
                summon_state.target = target
            end

            if target ~= nil then
                if summon_state.orderTarget ~= target or summon_state.orderType ~= "attack" then
                    jass.IssueTargetOrder(summon, "attack", target)
                    summon_state.orderTarget = target
                    summon_state.orderType = "attack"
                end
            elseif summon_state.orderTarget ~= hero or summon_state.orderType ~= "smart" then
                -- 没有敌人时跟随阿尔萨斯；扫描发现敌人后再切换为明确的攻击目标。
                jass.IssueTargetOrder(summon, "smart", hero)
                summon_state.orderTarget = hero
                summon_state.orderType = "smart"
            end
        end
    end
end

local function state_for(hero)
    local state = hero_states[hero]
    if state == nil then
        state = {
            stacks = 0,
            stackExpiresAt = 0,
            summonLevel = 0,
            summonActive = false,
            nextSummonAt = 0,
            nextSacrificeAt = 0,
            healedThisSummon = 0,
            summons = {},
            stackEffect = nil,
            fullStackEffect = nil,
        }
        hero_states[hero] = state
    end
    return state
end

local function update_stack_display(hero, stacks)
    local runtime = config.get_skill_runtime("H0E0", E_RAWCODE)
    local state = state_for(hero)
    if stacks > 0 then
        if ability_level(hero, DISPLAY_ID) <= 0 and type(jass.UnitAddAbility) == "function" then
            jass.UnitAddAbility(hero, DISPLAY_ID)
        end
        if state.stackEffect == nil then state.stackEffect = play_target_effect(FROST_STACK_MODEL, hero, "hand,right") end
        if stacks >= runtime.maxStacks and state.fullStackEffect == nil then
            state.fullStackEffect = play_target_effect(FROST_FULL_MODEL, hero, "hand,right")
        elseif stacks < runtime.maxStacks and state.fullStackEffect ~= nil then
            destroy_effect(state.fullStackEffect)
            state.fullStackEffect = nil
        end
    else
        if ability_level(hero, DISPLAY_ID) > 0 and type(jass.UnitRemoveAbility) == "function" then
            jass.UnitRemoveAbility(hero, DISPLAY_ID)
        end
        destroy_effect(state.stackEffect)
        destroy_effect(state.fullStackEffect)
        state.stackEffect = nil
        state.fullStackEffect = nil
    end
end

local function select_bounces(hero, first_target, maximum_bounces, radius)
    local selected = {first_target}
    local visited = {[first_target] = true}
    local current = first_target
    for _ = 1, maximum_bounces do
        if current == nil or not is_alive(current) then break end
        local x, y = jass.GetUnitX(current), jass.GetUnitY(current)
        local candidates = sorted_enemies(hero, x, y, radius)
        local next_target = nil
        for _, candidate in ipairs(candidates) do
            if not visited[candidate] then next_target = candidate; break end
        end
        if next_target == nil then break end
        visited[next_target] = true
        table.insert(selected, next_target)
        current = next_target
    end
    return selected
end

local function terrain_height(x, y)
    if type(jass.Location) ~= "function" or type(jass.GetLocationZ) ~= "function"
        or type(jass.RemoveLocation) ~= "function" then return 80 end
    local location = jass.Location(x, y)
    if location == nil then return 80 end
    local z = jass.GetLocationZ(location) or 0
    jass.RemoveLocation(location)
    return z + 80
end

local function finish_orb(timer)
    if not orb_timers[timer] then return end
    jass.PauseTimer(timer)
    destroy_effect(orb_timers[timer])
    orb_timers[timer] = nil
    jass.DestroyTimer(timer)
end

local function move_orb_through_targets(hero, targets)
    if #targets == 0 or type(jass.AddSpecialEffect) ~= "function" then return end
    local start_x, start_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local orb = jass.AddSpecialEffect(SOUL_ORB_MODEL, start_x, start_y)
    if orb == nil or type(jass.CreateTimer) ~= "function" or type(jass.TimerStart) ~= "function"
        or not effect.is_available() then
        for _, target in ipairs(targets) do add_effect_at(SOUL_IMPACT_MODEL, jass.GetUnitX(target), jass.GetUnitY(target)) end
        if orb ~= nil then destroy_effect(orb) end
        return
    end

    local timer = jass.CreateTimer()
    orb_timers[timer] = orb
    local segment = 1
    local origin_x, origin_y = start_x, start_y
    local target_x, target_y = jass.GetUnitX(targets[1]), jass.GetUnitY(targets[1])
    local progress = 0
    local duration = math.max(0.08, math.sqrt(distance_squared(origin_x, origin_y, target_x, target_y)) / 1500)
    local function set_position(x, y)
        effect.set_position(orb, x, y, terrain_height(x, y))
    end
    set_position(origin_x, origin_y)
    jass.TimerStart(timer, 0.025, true, function()
        if not orb_timers[timer] then return end
        progress = progress + 0.025 / duration
        if progress > 1 then progress = 1 end
        local x = origin_x + (target_x - origin_x) * progress
        local y = origin_y + (target_y - origin_y) * progress
        set_position(x, y)
        if progress < 1 then return end
        add_effect_at(SOUL_IMPACT_MODEL, target_x, target_y)
        segment = segment + 1
        if segment > #targets then
            return finish_orb(timer)
        end
        origin_x, origin_y = target_x, target_y
        target_x, target_y = jass.GetUnitX(targets[segment]), jass.GetUnitY(targets[segment])
        duration = math.max(0.08, math.sqrt(distance_squared(origin_x, origin_y, target_x, target_y)) / 1500)
        progress = 0
    end)
end

local function cast_q(hero, level)
    local target = type(jass.GetSpellTargetUnit) == "function" and jass.GetSpellTargetUnit() or nil
    -- Channel 版死亡缠绕自施法时，部分客户端不会返回目标句柄；Q 只能指定单位，空目标按自身处理。
    if target == nil then target = hero end
    local runtime = config.get_skill_runtime("H0E0", Q_RAWCODE)
    local base_heal = runtime.healMultiplierTenth[level] or runtime.healMultiplierTenth[#runtime.healMultiplierTenth]
    local heal_bonus = skill_value(hero, Q_RAWCODE, "self_heal_multiplier_tenth_add")
    if target == hero then
        local amount = recovery.calculate_fixed(hero, base_heal + heal_bonus, common_value(hero, "recovery_percent"))
        recovery.apply_fixed(hero, amount, "skill.A0E1")
        add_effect_at(HEAL_MODEL, jass.GetUnitX(hero), jass.GetUnitY(hero))
        return
    end
    if not is_alive(target) or not jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then return end
    local maximum_bounces = skill_value(hero, Q_RAWCODE, "extra_bounces_add")
    local targets = select_bounces(hero, target, maximum_bounces, runtime.bounceRange)
    local base_multiplier = runtime.damageMultiplierTenth[level]
        or runtime.damageMultiplierTenth[#runtime.damageMultiplierTenth]
    local previous_damage = final_skill_damage(hero, runtime.damageAttribute, base_multiplier)
    for index, victim in ipairs(targets) do
        local amount = previous_damage
        if index > 1 then
            amount = math.floor(previous_damage * runtime.bounceDamagePercent / 100)
            previous_damage = amount
        end
        damage(hero, victim, amount, jass.DAMAGE_TYPE_MAGIC, "skill.A0E1")
    end
    move_orb_through_targets(hero, targets)
end

local function create_persistent_effect(path, x, y)
    if type(jass.AddSpecialEffect) ~= "function" then return nil end
    local visual = jass.AddSpecialEffect(path, x, y)
    if visual ~= nil and effect.is_available() then
        effect.set_position(visual, x, y, terrain_height(x, y))
    end
    return visual
end

local function handle_id(handle)
    return type(jass.GetHandleId) == "function" and jass.GetHandleId(handle) or tostring(handle)
end

local function runtime_level_value(runtime, key, level)
    local values = runtime[key]
    if type(values) ~= "table" or #values == 0 then return 0 end
    return math.floor(tonumber(values[level] or values[#values]) or 0)
end

local function damage_tornado(tornado)
    tornado.pulses = tornado.pulses + 1
    if tornado.core and tornado.pulses % 3 == 0 then
        add_effect_at(FROSTMOURNE_HIT_MODEL, tornado.x, tornado.y)
        for _, unit in ipairs(sorted_enemies(tornado.hero, tornado.x, tornado.y, tornado.radius / 2)) do
            damage(tornado.hero, unit, tornado.damageAmount * 2, jass.DAMAGE_TYPE_MAGIC, "skill.A0E2.core")
        end
    end
    local enemies = sorted_enemies(tornado.hero, tornado.x, tornado.y, tornado.radius)
    if tornado.chain and #enemies > 0 then
        -- 只在主龙卷首次命中时起链，副龙卷与冰爆伤害都不会再次起链。
        tornado.chain = false
        local radius = config.get_skill_runtime("H0E0", E_RAWCODE).procRadius
        local chain = select_bounces(tornado.hero, enemies[1], evolution.ICE_BURSTS - 1, tornado.radius)
        for _, anchor in ipairs(chain) do
            if is_alive(anchor) then
                local x, y = jass.GetUnitX(anchor), jass.GetUnitY(anchor)
                add_effect_at(FROSTMOURNE_HIT_MODEL, x, y)
                for _, target in ipairs(sorted_enemies(tornado.hero, x, y, radius)) do
                    damage(tornado.hero, target, tornado.boltDamageAmount, jass.DAMAGE_TYPE_MAGIC, "skill.A0E2")
                end
            end
        end
    end
    for _, target in ipairs(enemies) do
        damage(tornado.hero, target, tornado.damageAmount, jass.DAMAGE_TYPE_MAGIC, "skill.A0E2")
    end
end

local function clear_frost_bolt(index)
    local bolt = active_frost_bolts[index]
    if bolt ~= nil then destroy_effect(bolt.visual) end
    table.remove(active_frost_bolts, index)
end

local function spawn_frost_bolt(tornado, index, total, target)
    if total <= 0 then return end
    local angle = tornado.angleOffset + (index - 1) * (2 * math.pi / total)
    local bolt = {
        hero = tornado.hero,
        target = target,
        launchAt = now + (target and (index - 1) * 0.10 or 0),
        x = tornado.x,
        y = tornado.y,
        dx = math.cos(angle),
        dy = math.sin(angle),
        travelled = 0,
        range = tornado.boltRange,
        speed = tornado.boltSpeed,
        collisionRadius = tornado.boltCollisionRadius,
        damageAmount = tornado.boltDamageAmount,
        hitTargets = {},
        visual = create_persistent_effect(FROST_BOLT_MODEL, tornado.x, tornado.y),
    }
    table.insert(active_frost_bolts, bolt)
end

local function pursue(tornado, count)
    local target = sorted_enemies(tornado.hero, tornado.x, tornado.y, tornado.boltRange)[1]
    for bolt = 1, count do spawn_frost_bolt(tornado, bolt, count, target) end
end

local function clear_tornado(index, scatter)
    local tornado = active_tornadoes[index]
    if tornado == nil then return end
    destroy_effect(tornado.visual)
    table.remove(active_tornadoes, index)
    if scatter then
        for bolt = 1, tornado.expiryBoltCount do
            spawn_frost_bolt(tornado, bolt, tornado.expiryBoltCount)
        end
        if tornado.pursuit then pursue(tornado, tornado.pursuit) end
    end
end

local function tornado_radius(hero, runtime)
    return math.max(0, math.floor(tonumber(runtime.area) or 0)) + evolution.area_bonus(hero, W_RAWCODE)
        + skill_value(hero, W_RAWCODE, "storm_width")
end

function module.w_aim_radius(hero)
    return tornado_radius(hero, config.get_skill_runtime("H0E0", W_RAWCODE))
end

local function spawn_tornado(hero, runtime, level, x, y, index, expiry_bolt_count)
    local duration = math.max(1, math.floor(tonumber(runtime.durationHundredths) or 0)) / 100
    local interval = math.max(1, math.floor(tonumber(runtime.tickIntervalHundredths) or 0)) / 100
    duration = duration + skill_value(hero, W_RAWCODE, "storm_time")
    local tornado = {
        pulses = 0, core = index == 0 and skill_value(hero, W_RAWCODE, "storm_core") > 0,
        hero = hero,
        x = x,
        y = y,
        radius = tornado_radius(hero, runtime),
        pursuit = index == 0 and evolution.branch(hero, "H0E0") == 2 and (evolution.ICE_ARROWS + skill_value(hero, W_RAWCODE, "bolt_count")),
        chain = index == 0 and evolution.awakened(hero, "H0E0"),
        damageAmount = final_skill_damage_hundredth(
            hero,
            runtime.damageAttribute,
            runtime_level_value(runtime, "tickDamageMultiplierHundredth", level)
        ),
        expiresAt = now + duration,
        nextTickAt = now + interval,
        tickInterval = interval,
        ticksRemaining = math.max(1, math.floor(duration / interval + 0.0001)),
        expiryBoltCount = math.max(0, expiry_bolt_count),
        boltRange = math.max(0, math.floor(tonumber(runtime.boltRange) or 0)),
        boltSpeed = math.max(0, math.floor(tonumber(runtime.boltSpeed) or 0)),
        boltCollisionRadius = math.max(0, math.floor(tonumber(runtime.boltCollisionRadius) or 0)),
        boltDamageAmount = final_skill_damage(
            hero,
            runtime.boltDamageAttribute,
            math.floor(tonumber(runtime.boltDamageMultiplierTenth) or 0)
        ),
        angleOffset = index * math.pi / 7,
        visual = create_persistent_effect(TORNADO_MODEL, x, y),
    }
    tornado.damageAmount = math.floor(tornado.damageAmount * (100 + skill_value(hero, W_RAWCODE, "storm_power")) / 100)
    tornado.boltRange = tornado.boltRange + skill_value(hero, W_RAWCODE, "bolt_range")
    tornado.boltDamageAmount = math.floor(tornado.boltDamageAmount * (100 + skill_value(hero, W_RAWCODE, "bolt_power")) / 100)
    if tornado.pursuit and skill_value(hero, W_RAWCODE, "bolt_open") > 0 then pursue(tornado, evolution.ICE_ARROWS) end
    if tornado.visual and effect.is_available() and tornado.radius > runtime.area and runtime.area > 0 then
        effect.set_size(tornado.visual, tornado.radius / runtime.area)
    end
    table.insert(active_tornadoes, tornado)
    -- 首跳在施法时立即结算，之后严格按 0.5 秒间隔结算。
    damage_tornado(tornado)
    tornado.ticksRemaining = tornado.ticksRemaining - 1
end

local function cast_w(hero, level)
    local runtime = config.get_skill_runtime("H0E0", W_RAWCODE)
    local x = type(jass.GetSpellTargetX) == "function" and jass.GetSpellTargetX() or jass.GetUnitX(hero)
    local y = type(jass.GetSpellTargetY) == "function" and jass.GetSpellTargetY() or jass.GetUnitY(hero)
    local extra_count = math.max(0, skill_value(hero, W_RAWCODE, "extra_tornado_count_add"))
    local expiry_bolt_count = math.max(0, skill_value(hero, W_RAWCODE, "expiry_bolt_count_add"))
    local ring_radius = math.max(0, math.floor(tonumber(runtime.extraTornadoRingRadius) or 0))

    spawn_tornado(hero, runtime, level, x, y, 0, expiry_bolt_count)
    for index = 1, extra_count do
        local angle = (index - 1) * (2 * math.pi / extra_count)
        spawn_tornado(
            hero,
            runtime,
            level,
            x + math.cos(angle) * ring_radius,
            y + math.sin(angle) * ring_radius,
            index,
            expiry_bolt_count
        )
    end
end

local function update_frost_tornadoes()
    for index = #active_tornadoes, 1, -1 do
        local tornado = active_tornadoes[index]
        while is_alive(tornado.hero) and tornado.ticksRemaining > 0 and now + 0.0001 >= tornado.nextTickAt do
            damage_tornado(tornado)
            tornado.ticksRemaining = tornado.ticksRemaining - 1
            tornado.nextTickAt = tornado.nextTickAt + tornado.tickInterval
        end
        if not is_alive(tornado.hero) then clear_tornado(index, false)
        elseif now + 0.0001 >= tornado.expiresAt then clear_tornado(index, true) end
    end
end

local function update_frost_bolts()
    for index = #active_frost_bolts, 1, -1 do
        local bolt = active_frost_bolts[index]
        local step = math.min(bolt.speed * TICK_SECONDS, bolt.range - bolt.travelled)
        if not is_alive(bolt.hero) then
            bolt.travelled = bolt.range
        elseif now >= bolt.launchAt and step > 0 then
            if bolt.target and is_alive(bolt.target) then
                local dx, dy = jass.GetUnitX(bolt.target) - bolt.x, jass.GetUnitY(bolt.target) - bolt.y
                local distance = math.sqrt(dx * dx + dy * dy)
                if distance > 0.01 then bolt.dx, bolt.dy = dx / distance, dy / distance end
                if distance <= bolt.collisionRadius + step then bolt.target = nil end
            end
            bolt.x = bolt.x + bolt.dx * step
            bolt.y = bolt.y + bolt.dy * step
            bolt.travelled = bolt.travelled + step
            if bolt.visual ~= nil and effect.is_available() then
                effect.set_position(bolt.visual, bolt.x, bolt.y, terrain_height(bolt.x, bolt.y))
            end
            for _, target in ipairs(sorted_enemies(bolt.hero, bolt.x, bolt.y, bolt.collisionRadius)) do
                local target_id = handle_id(target)
                if not bolt.hitTargets[target_id] then
                    bolt.hitTargets[target_id] = true
                    damage(bolt.hero, target, bolt.damageAmount, jass.DAMAGE_TYPE_MAGIC, "skill.A0E2")
                end
            end
        end
        if bolt.travelled + 0.0001 >= bolt.range then clear_frost_bolt(index) end
    end
end

local function clear_w_effects()
    for index = #active_tornadoes, 1, -1 do clear_tornado(index, false) end
    for index = #active_frost_bolts, 1, -1 do clear_frost_bolt(index) end
end

local function clear_stacks(hero, state)
    state.stacks = 0
    state.stackExpiresAt = 0
    update_stack_display(hero, 0)
end

local function play_attack_slam(hero, animation_index)
    if hero == nil then return false end
    local setter = J and J.SetUnitAnimationByIndex
    if type(setter) ~= "function" then return false end
    local index = math.max(0, math.floor(tonumber(animation_index) or 11))
    local ok = pcall(setter, hero, index)
    return ok
end

local function apply_frostmourne_attack(hero, target)
    local level = ability_level(hero, E_ID)
    if level <= 0 or target == nil or not jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then return end
    local runtime = config.get_skill_runtime("H0E0", E_RAWCODE)
    local state = state_for(hero)
    if state.stacks < runtime.maxStacks then
        state.stacks = math.min(runtime.maxStacks, state.stacks + 1)
        state.stackExpiresAt = now + runtime.duration
        update_stack_display(hero, state.stacks)
        if state.stacks == runtime.maxStacks then
            add_effect_at(FROST_FULL_MODEL, jass.GetUnitX(hero), jass.GetUnitY(hero))
        end
        return
    end

    local multiplier = runtime.procDamageMultiplierTenth[level]
        or runtime.procDamageMultiplierTenth[#runtime.procDamageMultiplierTenth]
    local amount = final_skill_damage(hero, runtime.procDamageAttribute, multiplier)
    local base_radius = tonumber(runtime.procRadius) or 0
    local radius = base_radius + skill_value(hero, E_RAWCODE, "proc_radius_add")
    local visual_scale = 1.0
    if base_radius > 0 and radius > 0 then
        visual_scale = radius / base_radius
    end

    local strike_x, strike_y = jass.GetUnitX(target), jass.GetUnitY(target)

    local timing = animation_timing.get("H0E0", E_RAWCODE, "proc")
    local animation_index = timing and tonumber(timing.animationIndex) or 11
    local hit_seconds = timing and tonumber(timing.hitSeconds) or 1.0
    hit_seconds = math.max(0, hit_seconds)
    play_attack_slam(hero, animation_index)

    -- 动画命中点之前立即清层，避免延时期间再次满层触发同一斩击。
    clear_stacks(hero, state)

    local function settle_proc()
        -- 以斩击落下时的位置选敌。主目标先死时，斩击仍在原命中点爆发。
        local target_alive = is_alive(target)
        local x, y = strike_x, strike_y
        if target_alive then
            x, y = jass.GetUnitX(target), jass.GetUnitY(target)
        end
        local splash_targets = radius > 0 and sorted_enemies(hero, x, y, radius) or {}
        add_effect_at(FROSTMOURNE_HIT_MODEL, x, y, visual_scale)
        if target_alive then
            damage(hero, target, amount, jass.DAMAGE_TYPE_MAGIC, "skill.A0E3")
        end

        for _, victim in ipairs(splash_targets) do
            if victim ~= target and damage(hero, victim, amount, jass.DAMAGE_TYPE_MAGIC, "skill.A0E3") then
                add_effect_at(SOUL_IMPACT_MODEL, jass.GetUnitX(victim), jass.GetUnitY(victim), visual_scale)
            end
        end

        local heal_multiplier = skill_value(hero, E_RAWCODE, "proc_heal_multiplier_tenth_add")
        if heal_multiplier > 0 then
            recovery.apply_fixed(hero, recovery.calculate_fixed(hero, heal_multiplier, 0), "skill.A0E3")
            add_effect_at(HEAL_MODEL, jass.GetUnitX(hero), jass.GetUnitY(hero))
        end
    end

    if timer_service ~= nil and type(timer_service.after) == "function" then
        timer_service.after(hit_seconds, settle_proc, runtime_scope)
    else
        settle_proc()
    end
end

local function count_living_ghouls(state)
    local count = 0
    for summon, summon_state in pairs(state.summons) do
        if summon_state.canSacrifice and is_alive(summon) then count = count + 1 end
    end
    return count
end

local function add_ability(unit_handle, ability_id, level)
    if type(jass.UnitAddAbility) ~= "function" then return false end
    if ability_level(unit_handle, ability_id) <= 0 and not jass.UnitAddAbility(unit_handle, ability_id) then return false end
    if level ~= nil and type(jass.SetUnitAbilityLevel) == "function" then
        jass.SetUnitAbilityLevel(unit_handle, ability_id, math.max(1, math.min(10, math.floor(level))))
    end
    return true
end

local function remove_ability(unit_handle, ability_id)
    if ability_level(unit_handle, ability_id) > 0 and type(jass.UnitRemoveAbility) == "function" then
        jass.UnitRemoveAbility(unit_handle, ability_id)
    end
end

local function switch_to_sacrifice(hero, state)
    remove_ability(hero, R_ID)
    if not add_ability(hero, SACRIFICE_ID, state.summonLevel) then
        add_ability(hero, R_ID, state.summonLevel)
        show_hero_message(hero, "亡灵大军已召唤，但献祭按钮切换失败。")
        return false
    end
    return true
end

local function restore_summon_cooldown(hero, state)
    -- R is replaced by the sacrifice ability while ghouls live; reapply the
    -- remaining native cooldown when the summon ability returns to the slot.
    local remaining = math.max(0, state.nextSummonAt - now)
    if remaining > 0 and type(jass.BlzStartUnitAbilityCooldown) == "function" then
        jass.BlzStartUnitAbilityCooldown(hero, R_ID, remaining)
        return
    end
    if remaining == 0 and type(jass.BlzEndUnitAbilityCooldown) == "function" then
        jass.BlzEndUnitAbilityCooldown(hero, R_ID)
        return
    end
    local api = JiuDou.runtime.japi
    if api.EXGetUnitAbility and api.EXSetAbilityState then
        local ability = api.EXGetUnitAbility(hero, R_ID)
        if ability and ability ~= 0 then api.EXSetAbilityState(ability, 1, remaining) end
    end
end

local function rollback_summon_attempt(hero, state, level, runtime)
    local mana_cost = runtime.summonManaCost[level] or runtime.summonManaCost[#runtime.summonManaCost] or 0
    if mana_cost > 0 and type(jass.GetUnitState) == "function" and type(jass.SetUnitState) == "function"
        and jass.UNIT_STATE_MANA ~= nil and jass.UNIT_STATE_MAX_MANA ~= nil then
        local mana = jass.GetUnitState(hero, jass.UNIT_STATE_MANA) or 0
        local max_mana = jass.GetUnitState(hero, jass.UNIT_STATE_MAX_MANA) or (mana + mana_cost)
        jass.SetUnitState(hero, jass.UNIT_STATE_MANA, math.min(max_mana, mana + mana_cost))
    end
    restore_summon_cooldown(hero, state)
end

local function switch_to_summon(hero)
    remove_ability(hero, SACRIFICE_ID)
    local state = state_for(hero)
    if not add_ability(hero, R_ID, state.summonLevel > 0 and state.summonLevel or 1) then
        show_hero_message(hero, "亡灵大军技能恢复失败，请重新选择阿尔萨斯。")
        return false
    end
    restore_summon_cooldown(hero, state)
    return true
end

local function remove_summon(hero, summon, remove_unit)
    local state = hero_states[hero]
    if state == nil or state.summons[summon] == nil then return end
    state.summons[summon] = nil
    damage_service.unregister_attack_source(summon)
    summon_owners[summon] = nil
    if remove_unit and type(jass.RemoveUnit) == "function" then jass.RemoveUnit(summon) end
    if state.summonActive and count_living_ghouls(state) <= 0 then
        state.summonActive = false
        switch_to_summon(hero)
    end
end

local function create_summons(hero, state, x, y, duration, group)
    local player = jass.GetOwningPlayer(hero)
    local rawcode = integer_to_rawcode(group.unitId)
    local created = 0
    for index = 1, group.count do
        local angle = (index - 1) * 2 * math.pi / group.count
        local spawn_x = x + math.cos(angle) * group.radius
        local spawn_y = y + math.sin(angle) * group.radius
        local summon = jass.CreateUnit(player, group.unitId, spawn_x, spawn_y, math.deg(angle))
        if is_alive(summon) then
            created = created + 1
            if type(jass.SetUnitPosition) == "function" then jass.SetUnitPosition(summon, spawn_x, spawn_y) end
            state.summons[summon] = {
                canSacrifice = group.canSacrifice,
                damageMultiplier = group.damageMultiplier,
                attackInterval = group.attackInterval,
                rawcode = rawcode,
                duration = duration,
                expiresAt = now + duration,
                lastAttackAt = -math.huge,
                nextTargetScanAt = 0,
            }
            summon_owners[summon] = hero
            damage_service.register_attack_source(summon, hero)
            if type(jass.UnitApplyTimedLife) == "function" then jass.UnitApplyTimedLife(summon, TIMED_LIFE_ID, duration) end
            if type(jass.IssueTargetOrder) == "function" then jass.IssueTargetOrder(summon, "smart", hero) end
        end
    end
    return created
end

local function summon_army(hero, level, x, y)
    local runtime = config.get_skill_runtime("H0E0", R_RAWCODE)
    local state = state_for(hero)
    if now < state.nextSummonAt then
        rollback_summon_attempt(hero, state, level, runtime)
        show_hero_message(hero, string.format("亡灵大军冷却中：还需 %d 秒。", math.ceil(state.nextSummonAt - now)))
        return
    end
    local count = (runtime.summonCount[level] or runtime.summonCount[#runtime.summonCount])
        + skill_value(hero, R_RAWCODE, "summon_count_add")
    local frost_wyrm_count = skill_value(hero, R_RAWCODE, "frost_wyrm_count_add")
    local duration = runtime.summonDuration[level] or runtime.summonDuration[#runtime.summonDuration]
    local unit_id = rawcode_to_integer(runtime.summonRawcode)
    local frost_wyrm_id = rawcode_to_integer(runtime.frostWyrmRawcode)
    if unit_id == nil or (frost_wyrm_count > 0 and frost_wyrm_id == nil) or type(jass.CreateUnit) ~= "function" then
        rollback_summon_attempt(hero, state, level, runtime)
        show_hero_message(hero, "亡灵大军召唤失败：召唤单位配置缺失。")
        return
    end
    state.summonLevel = level
    local created_count = create_summons(hero, state, x, y, duration, {
        count = count,
        radius = 96,
        unitId = unit_id,
        canSacrifice = true,
        damageMultiplier = runtime.summonDamageMultiplierHundredth,
        attackInterval = runtime.summonAttackIntervalHundredth / 100,
    })
    if created_count <= 0 then
        rollback_summon_attempt(hero, state, level, runtime)
        show_hero_message(hero, "食尸鬼没有找到可用位置，请换一个地点再召唤。")
        return
    end
    state.summonActive = true
    state.healedThisSummon = 0
    state.nextSummonAt = now + cooldown.seconds(hero, runtime.summonCooldown[level] or runtime.summonCooldown[#runtime.summonCooldown])
    if frost_wyrm_count > 0 then
        local created_wyrms = create_summons(hero, state, x, y, duration, {
            count = frost_wyrm_count,
            radius = frost_wyrm_count == 1 and 0 or 160,
            unitId = frost_wyrm_id,
            canSacrifice = false,
            damageMultiplier = runtime.frostWyrmDamageMultiplierHundredth,
            attackInterval = runtime.frostWyrmAttackIntervalHundredth / 100,
        })
        if created_wyrms < frost_wyrm_count then
            show_hero_message(hero, string.format("亡灵大军已召唤：%d/%d 只冰霜巨龙找到位置。", created_wyrms, frost_wyrm_count))
        end
    end
    add_effect_at(SUMMON_MODEL, x, y)
    switch_to_sacrifice(hero, state)
    if created_count < count then
        show_hero_message(hero, string.format("亡灵大军已召唤：%d/%d 只食尸鬼找到位置。", created_count, count))
    end
    if count_living_ghouls(state) <= 0 then
        state.summonActive = false
        switch_to_summon(hero)
    end
end

local function sacrifice_nearest_ghoul(hero)
    local state = state_for(hero)
    if not state.summonActive then
        switch_to_summon(hero)
        return
    end
    if now < state.nextSacrificeAt then
        show_hero_message(hero, string.format("献祭冷却中：还需 %d 秒。", math.ceil(state.nextSacrificeAt - now)))
        return
    end
    local hero_x, hero_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local nearest = nil
    local nearest_distance = nil
    for ghoul, summon_state in pairs(state.summons) do
        if summon_state.canSacrifice and is_alive(ghoul) then
            local distance = distance_squared(hero_x, hero_y, jass.GetUnitX(ghoul), jass.GetUnitY(ghoul))
            if nearest == nil or distance < nearest_distance
                or (distance == nearest_distance and type(jass.GetHandleId) == "function"
                    and jass.GetHandleId(ghoul) < jass.GetHandleId(nearest)) then
                nearest = ghoul
                nearest_distance = distance
            end
        end
    end
    if nearest == nil then
        state.summonActive = false
        switch_to_summon(hero)
        return
    end

    local runtime = config.get_skill_runtime("H0E0", R_RAWCODE)
    state.nextSacrificeAt = now + cooldown.seconds(hero, runtime.sacrificeCooldown)
    local bonus = skill_value(hero, R_RAWCODE, "sacrifice_heal_multiplier_tenth_add")
    local heal = recovery.calculate_fixed(hero, runtime.sacrificeHealMultiplierTenth + bonus, 0)
    local maximum = type(jass.GetUnitState) == "function" and jass.GetUnitState(hero, jass.UNIT_STATE_MAX_LIFE) or 0
    local cap = math.floor(maximum * runtime.healCapPercent / 100)
    heal = math.min(heal, math.max(0, cap - state.healedThisSummon))
    local before = type(jass.GetUnitState) == "function" and jass.GetUnitState(hero, jass.UNIT_STATE_LIFE) or 0

    local ghoul_x, ghoul_y = jass.GetUnitX(nearest), jass.GetUnitY(nearest)
    add_effect_at(SACRIFICE_MODEL, ghoul_x, ghoul_y)
    remove_summon(hero, nearest, true)
    recovery.apply_fixed(hero, heal, "skill.R0E4")
    local after = type(jass.GetUnitState) == "function" and jass.GetUnitState(hero, jass.UNIT_STATE_LIFE) or before
    state.healedThisSummon = state.healedThisSummon + math.max(0, math.floor(after - before))
    add_effect_at(HEAL_MODEL, hero_x, hero_y)
end

local function summon_damage(hero, summon_state)
    local runtime = config.get_skill_runtime("H0E0", R_RAWCODE)
    local attribute = summon_state.canSacrifice and runtime.summonDamageAttribute
        or (runtime.frostWyrmDamageAttribute or "primary")
    return final_skill_damage_hundredth(hero, attribute, summon_state.damageMultiplier)
end

function module.summon_view(unit)
    local hero = summon_owners[unit]
    local state = hero and hero_states[hero].summons[unit]
    if not state or not state.expiresAt or not is_alive(unit) then return end
    return {
        rawcode = state.rawcode,
        damage = is_alive(hero) and summon_damage(hero, state) or 0,
        duration = state.duration,
        remaining = math.max(0, state.expiresAt - now),
        triggerInterval = state.attackInterval,
    }
end

local function on_summon_attack(hero, summon, target)
    if not is_alive(hero) or not is_alive(target)
        or not jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero)) then return end
    local summon_state = hero_states[hero].summons[summon]
    if summon_state == nil or now < summon_state.lastAttackAt + summon_state.attackInterval then return end
    summon_state.lastAttackAt = now
    damage(hero, target, summon_damage(hero, summon_state), jass.DAMAGE_TYPE_NORMAL, "skill.A0E4")
end

local function on_attack(attacker, target)
    local summon_owner = summon_owners[attacker]
    if summon_owner ~= nil then
        on_summon_attack(summon_owner, attacker, target)
        return
    end
    if heroes[attacker] and ability_level(attacker, E_ID) > 0 then apply_frostmourne_attack(attacker, target) end
end

local function on_death(dying)
    local hero = summon_owners[dying]
    if hero ~= nil then remove_summon(hero, dying, false) end
end

local function update_states()
    elapsed_ticks = elapsed_ticks + 1
    now = elapsed_ticks * TICK_SECONDS
    for hero, state in pairs(hero_states) do
        if state.stacks > 0 and now >= state.stackExpiresAt then clear_stacks(hero, state) end
        update_summon_orders(hero, state)
        if state.summonActive and count_living_ghouls(state) <= 0 then
            state.summonActive = false
            switch_to_summon(hero)
        end
    end
    update_frost_tornadoes()
    update_frost_bolts()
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
        if ability_level(hero, ability_id) <= 0 then return end
        if ability_id == Q_ID then
            cast_q(hero, ability_level(hero, Q_ID))
        elseif ability_id == W_ID then
            cast_w(hero, ability_level(hero, W_ID))
        elseif ability_id == R_ID then
            local state = state_for(hero)
            if state.summonActive then
                sacrifice_nearest_ghoul(hero)
            else
                local level = ability_level(hero, R_ID)
                local x = type(jass.GetSpellTargetX) == "function" and jass.GetSpellTargetX() or jass.GetUnitX(hero)
                local y = type(jass.GetSpellTargetY) == "function" and jass.GetSpellTargetY() or jass.GetUnitY(hero)
                summon_army(hero, level, x, y)
            end
        elseif ability_id == SACRIFICE_ID then
            sacrifice_nearest_ghoul(hero)
        end
    end)
    local bus = JiuDou.core.events
    local hit = bus.on("combat.basic_hit", function(report)
        on_attack(report.source, report.target)
    end)
    if runtime_scope then runtime_scope:own(function() bus.off(hit) end) end
    local switched = bus.on("skill.copy_switched", function(change)
        local hero, code = change.hero, change.from
        local state = hero_states[hero]
        if code == E_RAWCODE and state then
            clear_stacks(hero, state)
        elseif code == W_RAWCODE then
            for index = #active_tornadoes, 1, -1 do
                if active_tornadoes[index].hero == hero then clear_tornado(index, false) end
            end
            for index = #active_frost_bolts, 1, -1 do
                if active_frost_bolts[index].hero == hero then clear_frost_bolt(index) end
            end
        elseif code == R_RAWCODE and state then
            state.summonActive = false
            local summons = {}
            for unit in pairs(state.summons) do summons[#summons + 1] = unit end
            table.sort(summons, function(a, b) return handle_id(a) < handle_id(b) end)
            for _, summon in ipairs(summons) do remove_summon(hero, summon, true) end
        end
    end)
    local upgraded = bus.on("skill.copy_upgraded", function(change)
        local state = hero_states[change.hero]
        if change.code == R_RAWCODE and state and state.summonActive then state.summonLevel = change.rank end
    end)
    if runtime_scope then runtime_scope:own(function() bus.off(switched) bus.off(upgraded) end) end
    jass.TriggerAddAction(death_trigger, function()
        local dying = type(jass.GetDyingUnit) == "function" and jass.GetDyingUnit() or jass.GetTriggerUnit()
        if dying ~= nil then on_death(dying) end
    end)
end

function module.start(hero_results, borrowing)
    if started then return false end
    runtime_scope = lifecycle and lifecycle.acquire("rogue.skills.arthas", function()
        clear_w_effects()
        clear_transient_effects()
        for timer in pairs(orb_timers) do finish_orb(timer) end
        local summons = {}
        for summon in pairs(summon_owners) do summons[#summons + 1] = summon end
        table.sort(summons, function(a, b) return handle_id(a) < handle_id(b) end)
        for _, summon in ipairs(summons) do
            summon_owners[summon] = nil
            damage_service.unregister_attack_source(summon)
            jass.RemoveUnit(summon)
        end
        for hero, state in pairs(hero_states) do
            if state.stacks > 0 then clear_stacks(hero, state) end
        end
        active_tornadoes, active_frost_bolts = {}, {}
        heroes, hero_states, summon_owners = {}, {}, {}
        elapsed_ticks, now = 0, 0
        started, spell_trigger, death_trigger, update_timer = false, nil, nil, nil
    end) or nil
    started = true
    Q_ID, W_ID, E_ID, R_ID = rawcode_to_integer(Q_RAWCODE), rawcode_to_integer(W_RAWCODE),
        rawcode_to_integer(E_RAWCODE), rawcode_to_integer(R_RAWCODE)
    DISPLAY_ID, SACRIFICE_ID = rawcode_to_integer(DISPLAY_RAWCODE), rawcode_to_integer(SACRIFICE_RAWCODE)
    TIMED_LIFE_ID = rawcode_to_integer(TIMED_LIFE_RAWCODE)
    for _, result in ipairs(hero_results or {}) do
        if result.unit ~= nil and result.hero and (borrowing or result.hero.rawcode == "H0E0") then
            heroes[result.unit] = true
            if result.hero.rawcode == "H0E0" then state_for(result.unit) end
        end
    end
    register_events()
    update_timer = timer_service and timer_service.every(TICK_SECONDS, update_states, runtime_scope) or nil
    return true
end

function module.stop()
    clear_w_effects()
    clear_transient_effects()
    return lifecycle ~= nil and lifecycle.release("rogue.skills.arthas") or false
end

-- R 槽切换技能时，原生按钮可能丢失冷却。只读实际施法校验使用的时间。
function module.remaining_cooldown(hero, ability)
    local state = hero_states[hero]
    if not state then return 0 end
    if ability == R_ID then return math.max(0, state.nextSummonAt - now) end
    if ability == SACRIFICE_ID then return math.max(0, state.nextSacrificeAt - now) end
    return 0
end

function module.stack_view(hero)
    local state = hero_states[hero]
    if state and state.stacks > 0 and state.stackExpiresAt > now then
        return state.stacks, config.get_skill_runtime("H0E0", E_RAWCODE).maxStacks, state.stackExpiresAt - now
    end
end

function module.get_state(hero)
    return hero_states[hero]
end

JiuDou.publish("gameplay.rogue.skills.arthas", module)
return module
