--- 后羿技能运行时。
--- 原生物编只负责施法壳、目标约束、Buff 与视觉；所有伤害均经 combat.damage 结算。
local jass = J.Common
local config = JiuDou.module("gameplay.rogue.config")
local state_store = JiuDou.module("gameplay.rogue.state")
local skill_damage = JiuDou.module("gameplay.combat.skill_damage")
local damage_service = JiuDou.module("gameplay.combat.damage")
local evolution = JiuDou.module("gameplay.evolution.main")
local field = JiuDou.module("gameplay.adventure.field")
local events = JiuDou.core and JiuDou.core.events

local module = {}
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local resource_api = JiuDou.core and JiuDou.core.resource
local timer_service = JiuDou.core and JiuDou.core.timer
local runtime_scope = nil
local started = false
local heroes = {}
local hero_states = {}
local spell_trigger = nil
local death_trigger = nil
local mark_timer = nil
local clock = 0
local slow_dummies = {}

local Q_RAWCODE, W_RAWCODE, E_RAWCODE, R_RAWCODE = "A0N1", "A0N2", "A0N3", "A0N4"
local Q_ID, W_ID, E_ID, R_ID = nil, nil, nil, nil
local SLOW_DUMMY_ID = nil
local Q_SLOW_DUMMY_ID = nil
local Q_VISUAL_DUMMY_ID = nil
local W_BIRD_ID = nil
local CROW_FORM_ID = nil
local INVULNERABLE_ID = nil
local SUN_BOW_ID = nil
local Q_TICK_SECONDS = 0.03
local Q_REPEAT_SECONDS = 0.15
local W_TICK_HUNDREDTHS = 5
local W_ORBIT_RADIUS = 170
local W_ORBIT_PERIOD = 240
local W_PROJECTILE_STEP = 1800 * W_TICK_HUNDREDTHS / 100
local W_PROJECTILE_LIFETIME = 125
local FAN_ANGLE = math.pi / 12
local HIT_MODEL = "war3mapModel\\jdv_spark.mdx"
local TURN_MODEL = "war3mapModel\\jdv_return.mdx"
local Q_TRAIL_MODEL = "war3mapModel\\jdv_q_tail.mdx"
local R_TRAIL_MODEL = "war3mapModel\\jdv_r_dive.mdx"
local R_FINAL_TRAIL_MODEL = "war3mapModel\\jdv_r_finish.mdx"
local MARK_MODEL = "war3mapModel\\jdv_day.mdx"
local IMPACT_MODEL = "war3mapModel\\jdv_burst.mdx"

local function rawcode_to_integer(rawcode)
    if type(rawcode) ~= "string" or #rawcode ~= 4 then return nil end
    local a, b, c, d = string.byte(rawcode, 1, 4)
    return a * 0x1000000 + b * 0x10000 + c * 0x100 + d
end

local function handle_id(handle)
    return type(jass.GetHandleId) == "function" and jass.GetHandleId(handle) or 0
end

local function is_alive(unit_handle)
    return unit_handle ~= nil and type(jass.GetUnitState) == "function"
        and (jass.GetUnitState(unit_handle, jass.UNIT_STATE_LIFE) or 0) > 0.405
end

local function is_enemy(hero, target)
    return hero ~= nil and target ~= nil and type(jass.IsUnitEnemy) == "function"
        and jass.IsUnitEnemy(target, jass.GetOwningPlayer(hero))
end

local function ability_level(hero, ability_id)
    return type(jass.GetUnitAbilityLevel) == "function"
        and math.floor(jass.GetUnitAbilityLevel(hero, ability_id) or 0) or 0
end

local function list_value(values, level)
    return type(values) == "table" and math.floor(tonumber(values[level] or values[#values]) or 0) or 0
end

local function runtime(skill)
    return config.get_skill_runtime("H0N0", skill) or {}
end

local function skill_value(hero, skill, key)
    local state = state_store.get_by_hero(hero)
    local values = state and state.skills[skill] or nil
    return values and math.floor(tonumber(values[key]) or 0) or 0
end

local function common_value(hero, key)
    local state = state_store.get_by_hero(hero)
    return state and math.floor(tonumber(state.common[key]) or 0) or 0
end

local function calculate_damage(hero, attribute, multiplier, bonus_percent)
    return skill_damage.calculate(hero, attribute or "primary", multiplier,
        common_value(hero, "skill_damage_percent") + math.floor(tonumber(bonus_percent) or 0))
end

local function play_effect(path, x, y)
    if type(jass.AddSpecialEffect) ~= "function" then return end
    local effect = jass.AddSpecialEffect(path, x, y)
    if effect ~= nil and type(jass.DestroyEffect) == "function" then jass.DestroyEffect(effect) end
end

local function destroy_effect(effect)
    if effect ~= nil and type(jass.DestroyEffect) == "function" then jass.DestroyEffect(effect) end
end

local function sorted_enemies(hero, x, y, radius)
    local result = {}
    if type(jass.CreateGroup) ~= "function" or type(jass.GroupEnumUnitsInRange) ~= "function"
        or type(jass.ForGroup) ~= "function" then return result end
    local group = jass.CreateGroup()
    jass.GroupEnumUnitsInRange(group, x, y, radius, nil)
    jass.ForGroup(group, function()
        local target = jass.GetEnumUnit()
        if is_alive(target) and is_enemy(hero, target) then table.insert(result, target) end
    end)
    if type(jass.DestroyGroup) == "function" then jass.DestroyGroup(group) end
    table.sort(result, function(left, right)
        local left_dx, left_dy = jass.GetUnitX(left) - x, jass.GetUnitY(left) - y
        local right_dx, right_dy = jass.GetUnitX(right) - x, jass.GetUnitY(right) - y
        local left_distance, right_distance = left_dx * left_dx + left_dy * left_dy,
            right_dx * right_dx + right_dy * right_dy
        if left_distance ~= right_distance then return left_distance < right_distance end
        return handle_id(left) < handle_id(right)
    end)
    return result
end

local function damage_target(hero, target, amount, origin)
    if amount > 0 and is_alive(target) and is_enemy(hero, target) then
        return damage_service.deal(hero, target, amount, jass.DAMAGE_TYPE_MAGIC, origin)
    end
    return false
end

local function state_for(hero)
    local state = hero_states[hero]
    if state == nil then
        state = {marks = {}, casts = {}}
        hero_states[hero] = state
    end
    return state
end

local function has_sun_bow(hero)
    if SUN_BOW_ID == nil or type(jass.GetItemTypeId) ~= "function" then return false end
    for slot = 0, 5 do
        local item = type(jass.UnitItemInSlot) == "function" and jass.UnitItemInSlot(hero, slot)
            or (type(jass.GetUnitItemInSlot) == "function" and jass.GetUnitItemInSlot(hero, slot) or nil)
        if item ~= nil and jass.GetItemTypeId(item) == SUN_BOW_ID then return true end
    end
    return false
end

local function remove_dummy_later(dummy, seconds)
    if dummy == nil or type(jass.CreateTimer) ~= "function" or type(jass.TimerStart) ~= "function" then return end
    local timer = jass.CreateTimer()
    slow_dummies[timer] = dummy
    jass.TimerStart(timer, seconds, false, function()
        if not slow_dummies[timer] then return end
        slow_dummies[timer] = nil
        if type(jass.RemoveUnit) == "function" then jass.RemoveUnit(dummy) end
        if type(jass.DestroyTimer) == "function" then jass.DestroyTimer(timer) end
    end)
end

local function apply_native_slow(hero, target, dummy_id, order)
    if dummy_id == nil or type(jass.CreateUnit) ~= "function" or not is_alive(target) then return end
    local dummy = jass.CreateUnit(jass.GetOwningPlayer(hero), dummy_id, jass.GetUnitX(target), jass.GetUnitY(target), 0)
    if dummy == nil or dummy == 0 then return end
    if type(jass.IssueTargetOrder) == "function" then jass.IssueTargetOrder(dummy, order, target) end
    remove_dummy_later(dummy, 1.20)
end

local function clear_mark(hero, target)
    local state = state_for(hero)
    local mark = state.marks[target]
    if mark ~= nil then destroy_effect(mark.effect) end
    state.marks[target] = nil
end

function module.mark_bonus(hero)
    local e_runtime = runtime(E_RAWCODE)
    local bonus_damage = skill_value(hero, E_RAWCODE, "proc_damage_percent_add")
    local bonus_area = skill_value(hero, E_RAWCODE, "area_add")
    if has_sun_bow(hero) then
        bonus_damage = bonus_damage + math.floor(tonumber(e_runtime.itemProcDamagePercent) or 0)
        bonus_area = bonus_area + math.floor(tonumber(e_runtime.itemProcAreaAdd) or 0)
    end
    return bonus_damage, math.max(0, math.floor(tonumber(e_runtime.procArea) or 0) + bonus_area)
end

local function mark_damage(hero, level)
    local e_runtime = runtime(E_RAWCODE)
    local bonus_damage, area = module.mark_bonus(hero)
    local amount = calculate_damage(hero, e_runtime.procDamageAttribute,
        list_value(e_runtime.procDamageMultiplierTenth, level), bonus_damage)
    return amount, area
end

local function flash(model, x, y, duration)
    local show = field.hold or field.effect
    show(model, x, y, duration)
end

-- 与实际引爆共用公式，换装后重新读取 E 等级和专属弓。
function module.burst_preview(hero)
    local level = ability_level(hero, E_ID)
    if level > 0 then return mark_damage(hero, level) end
end

local function explode_mark(hero, target, level, cast)
    local amount, area = mark_damage(hero, level)
    local x, y = jass.GetUnitX(target), jass.GetUnitY(target)
    -- 只限演出，不限实际结算。连发和往返共用一次施法的预算。
    if not cast then
        play_effect(IMPACT_MODEL, x, y)
    elseif cast.bursts < 2 then
        cast.bursts = cast.bursts + 1
        if cast.detonate then
            flash(IMPACT_MODEL, x, y, 0.45)
            if cast.bursts == 1 then field.effect(field.fx.reward, x, y) end
        else
            play_effect(IMPACT_MODEL, x, y)
        end
    end
    for _, victim in ipairs(sorted_enemies(hero, x, y, area)) do damage_target(hero, victim, amount, "skill.A0N3") end
    apply_native_slow(hero, target, SLOW_DUMMY_ID, "cripple")
end

local function add_day_mark(hero, target, cast_hits, cast)
    local level = ability_level(hero, E_ID)
    if level <= 0 or not is_alive(target) or not is_enemy(hero, target) then return false end
    local id = handle_id(target)
    if cast_hits ~= nil then
        if cast_hits[id] then return false end
        cast_hits[id] = true
    end
    local e_runtime = runtime(E_RAWCODE)
    local state = state_for(hero)
    local mark = state.marks[target]
    if mark and cast and cast.detonate then
        clear_mark(hero, target)
        explode_mark(hero, target, level, cast)
        return true
    end
    if mark == nil then
        mark = {stacks = 0, effect = nil}
        state.marks[target] = mark
    end
    mark.stacks = math.min(math.max(1, math.floor(tonumber(e_runtime.maxStacks) or 3)), mark.stacks + 1)
    mark.expiresAt = clock + math.max(1, math.floor(tonumber(e_runtime.duration) or 5))
    if mark.stacks >= math.max(1, math.floor(tonumber(e_runtime.maxStacks) or 3)) then
        clear_mark(hero, target)
        explode_mark(hero, target, level, cast)
    elseif type(jass.AddSpecialEffectTarget) == "function" then
        local model = mark.stacks == 1 and MARK_MODEL or "war3mapModel\\jdv_zenith.mdx"
        if model ~= mark.model then
            destroy_effect(mark.effect)
            mark.effect = jass.AddSpecialEffectTarget(model, target, "overhead")
            mark.model = model
        end
    end
    return true
end

local function damage_area_with_mark(hero, x, y, radius, amount, cast_hits)
    for _, target in ipairs(sorted_enemies(hero, x, y, radius)) do
        damage_target(hero, target, amount, "skill.A0N4")
        add_day_mark(hero, target, cast_hits)
    end
end

local function destroy_q_arrow_visual(arrow)
    if arrow == nil or arrow.visualFinished then return end
    arrow.visualFinished = true
    if arrow.effect ~= nil then destroy_effect(arrow.effect) end
    destroy_effect(arrow.trail)
    if arrow.dummy ~= nil and type(jass.RemoveUnit) == "function" then jass.RemoveUnit(arrow.dummy) end
    if arrow.timer ~= nil then
        if type(jass.PauseTimer) == "function" then jass.PauseTimer(arrow.timer) end
        if type(jass.DestroyTimer) == "function" then jass.DestroyTimer(arrow.timer) end
        arrow.timer = nil
    end
end

local function remove_w_birds(cast)
    for _, bird in ipairs(cast.birds) do jass.RemoveUnit(bird.unit) end
    cast.birds = {}
end

local function clear_r_trail(impact)
    if impact.timer then
        timer_service.cancel(impact.timer)
        impact.timer = nil
    end
    destroy_effect(impact.trail)
    impact.trail = nil
end

local function cancel_cast(hero, cast)
    if cast == nil or cast.finished then return end
    cast.finished = true
    destroy_effect(cast.ring)
    cast.ring = nil
    for _, impact in ipairs(cast.impacts or {}) do clear_r_trail(impact) end
    if cast.timer ~= nil then
        if type(jass.PauseTimer) == "function" then jass.PauseTimer(cast.timer) end
        if type(jass.DestroyTimer) == "function" then jass.DestroyTimer(cast.timer) end
        cast.timer = nil
    end
    if cast.arrows ~= nil then
        local arrows = {}
        for arrow in pairs(cast.arrows) do table.insert(arrows, arrow) end
        for _, arrow in ipairs(arrows) do destroy_q_arrow_visual(arrow) end
        cast.arrows = {}
    end
    local state = state_for(hero)
    if state.sunbirds == cast then
        state.sunbirds = nil
        remove_w_birds(cast)
        for _, shot in ipairs(cast.projectiles) do
            if shot.unit then jass.RemoveUnit(shot.unit) end
        end
        cast.projectiles = {}
    end
    state.casts[cast] = nil
end

local function finish_q_arrow(cast, arrow)
    if arrow == nil or arrow.finished then return end
    arrow.finished = true
    destroy_q_arrow_visual(arrow)
    cast.arrows[arrow] = nil
    if not cast.finished and cast.roundsRemaining <= 0 and next(cast.arrows) == nil then
        cancel_cast(cast.hero, cast)
    end
end

local function q_facing_degrees(dx, dy)
    local radians = type(jass.Atan2) == "function" and jass.Atan2(dy, dx) or math.atan(dy, dx)
    return radians * 180 / math.pi
end

local function style_arrow(arrow)
    local unit = arrow.dummy
    if not unit then return end
    local scale, red, green, blue
    if arrow.returning then
        scale, red, green, blue = 1.45, 185, 245, 255
    elseif arrow.canReturn then
        scale, red, green, blue = 1.28, 215, 240, 255
    elseif arrow.wing then
        scale, red, green, blue = 1.08, 255, 186, 95
    elseif arrow.cast.detonate and arrow.main then
        scale, red, green, blue = 1.18, 255, 233, 142
    else
        return
    end
    if jass.SetUnitScale then jass.SetUnitScale(unit, scale, scale, scale) end
    if jass.SetUnitVertexColor then jass.SetUnitVertexColor(unit, red, green, blue, 255) end
end

local function hit_feedback(arrow, target)
    local cast = arrow.cast
    if arrow.returning then
        if cast.returnHit then return end
        cast.returnHit = true
        field.effect(TURN_MODEL, jass.GetUnitX(target), jass.GetUnitY(target))
    elseif (arrow.main or arrow.wing) and not cast.hits[arrow.lane] and not cast.hitUnits[target] then
        cast.hits[arrow.lane], cast.hitUnits[target] = true, true
        field.effect(HIT_MODEL, jass.GetUnitX(target), jass.GetUnitY(target))
    end
end

-- 逐段扫过完整箭路，避免每帧前进 45 后在伤害半径边缘留下漏判区。
local function q_damage_arrow(arrow, distance)
    local cast = arrow.cast
    local x, y = arrow.x - arrow.dx * distance, arrow.y - arrow.dy * distance
    local half = distance * 0.5
    local cx, cy = x + arrow.dx * half, y + arrow.dy * half
    local radius = cast.damageRadius + (arrow.wing and cast.wingWidth or arrow.returning and cast.returnWidth or 0)
    local bonus = arrow.wing and cast.wingPower or arrow.returning and cast.returnPower or 0
    local amount = math.floor(cast.amount * (100 + bonus) / 100)
    for _, target in ipairs(sorted_enemies(cast.hero, cx, cy, radius + half)) do
        if cast.finished or not is_alive(cast.hero) then return end
        local target_id = handle_id(target)
        local dx, dy = jass.GetUnitX(target) - x, jass.GetUnitY(target) - y
        local along = math.min(distance, math.max(0, dx * arrow.dx + dy * arrow.dy))
        dx, dy = dx - along * arrow.dx, dy - along * arrow.dy
        if not arrow.hitTargets[target_id] and dx * dx + dy * dy <= radius * radius then
            arrow.hitTargets[target_id] = true
            -- 往返、扇射与连发共享本次施法的日痕判定，不能引爆本轮刚加的标记。
            -- 已有日痕先引爆，避免低生命目标被直伤击杀后漏掉爆炸。
            local detonate = cast.detonate and not cast.marked[target_id] and state_for(cast.hero).marks[target] ~= nil
            if detonate then add_day_mark(cast.hero, target, cast.marked, cast) end
            -- 烙印随单支主箭保存，连射的另一支箭不能消费它。爆炸不施加觉醒日痕。
            local brand = arrow.returning and arrow.outbound and arrow.outbound[target_id]
            local split = arrow.wing and cast.split and not arrow.split
            local tx, ty = jass.GetUnitX(target), jass.GetUnitY(target)
            local dealt = damage_target(cast.hero, target, amount, "skill.A0N1")
            if dealt and not cast.finished then
                apply_native_slow(cast.hero, target, Q_SLOW_DUMMY_ID, "slow")
            end
            if dealt and not cast.finished and (brand or split) then
                if split then arrow.split = true end
                flash(IMPACT_MODEL, tx, ty, 0.30)
                for _, other in ipairs(sorted_enemies(cast.hero, tx, ty, 230)) do
                    damage_target(cast.hero, other, math.floor(cast.amount / 2), "skill.A0N1.burst")
                end
            end
            if dealt and not cast.finished and not detonate then
                hit_feedback(arrow, target)
                add_day_mark(cast.hero, target, cast.marked, cast)
            end
        end
    end
end

local function fire_q_arrow(cast, origin_x, origin_y, dx, dy, offset)
    local arrow = {
        cast = cast, x = origin_x, y = origin_y, dx = dx, dy = dy,
        travelled = 0, hitTargets = {}, dummy = nil, timer = nil,
        canReturn = offset == 0 and cast.returnMain,
        main = offset == 0, wing = math.abs(offset) == FAN_ANGLE, lane = offset,
    }
    cast.arrows[arrow] = true
    if Q_VISUAL_DUMMY_ID ~= nil and type(jass.CreateUnit) == "function" then
        arrow.dummy = jass.CreateUnit(jass.GetOwningPlayer(cast.hero), Q_VISUAL_DUMMY_ID,
            origin_x, origin_y, q_facing_degrees(dx, dy))
        style_arrow(arrow)
        if arrow.dummy and arrow.dummy ~= 0 and jass.AddSpecialEffectTarget then
            arrow.trail = jass.AddSpecialEffectTarget(Q_TRAIL_MODEL, arrow.dummy, "origin")
        end
    end
    if type(jass.CreateTimer) ~= "function" or type(jass.TimerStart) ~= "function" then
        q_damage_arrow(arrow, 0)
        return finish_q_arrow(cast, arrow)
    end
    arrow.timer = jass.CreateTimer()
    jass.TimerStart(arrow.timer, Q_TICK_SECONDS, true, function()
        if cast.finished or not is_alive(cast.hero) then return finish_q_arrow(cast, arrow) end
        local distance = math.min(arrow.returning and cast.returnStep or cast.step, cast.range - arrow.travelled)
        arrow.x, arrow.y = arrow.x + arrow.dx * distance, arrow.y + arrow.dy * distance
        arrow.travelled = arrow.travelled + distance
        if arrow.dummy ~= nil then
            -- SetUnitPosition refreshes the visible Locust carrier on Warcraft III 1.27.
            -- SetUnitX/Y remain as a compatibility fallback for stripped native tables.
            if type(jass.SetUnitPosition) == "function" then
                jass.SetUnitPosition(arrow.dummy, arrow.x, arrow.y)
            else
                if type(jass.SetUnitX) == "function" then jass.SetUnitX(arrow.dummy, arrow.x) end
                if type(jass.SetUnitY) == "function" then jass.SetUnitY(arrow.dummy, arrow.y) end
            end
        end
        q_damage_arrow(arrow, distance)
        if cast.finished or arrow.visualFinished then return end
        if arrow.travelled >= cast.range then
            if not arrow.canReturn then return finish_q_arrow(cast, arrow) end
            if not cast.turnShown then
                flash(TURN_MODEL, arrow.x, arrow.y, 0.30)
                cast.turnShown = true
            end
            if cast.brand then arrow.outbound = arrow.hitTargets end
            arrow.canReturn, arrow.travelled, arrow.hitTargets = false, 0, {}
            arrow.returning = true
            if arrow.dummy and jass.AddSpecialEffectTarget then
                arrow.effect = jass.AddSpecialEffectTarget("war3mapModel\\jdv_echo.mdx", arrow.dummy, "origin")
            end
            style_arrow(arrow)
            arrow.dx, arrow.dy = -arrow.dx, -arrow.dy
            if arrow.dummy and jass.SetUnitFacing then
                jass.SetUnitFacing(arrow.dummy, q_facing_degrees(arrow.dx, arrow.dy))
            end
        end
    end)
end

local function fire_q_round(cast)
    if cast.finished or not is_alive(cast.hero) then return cancel_cast(cast.hero, cast) end
    local origin_x, origin_y = jass.GetUnitX(cast.hero), jass.GetUnitY(cast.hero)
    for _, offset in ipairs(cast.offsets) do
        local cosine, sine = math.cos(offset), math.sin(offset)
        fire_q_arrow(cast, origin_x, origin_y,
            cast.baseDx * cosine - cast.baseDy * sine,
            cast.baseDx * sine + cast.baseDy * cosine, offset)
    end
    cast.roundsRemaining = cast.roundsRemaining - 1
    if cast.roundsRemaining <= 0 then
        if cast.timer ~= nil then
            if type(jass.PauseTimer) == "function" then jass.PauseTimer(cast.timer) end
            if type(jass.DestroyTimer) == "function" then jass.DestroyTimer(cast.timer) end
            cast.timer = nil
        end
        if next(cast.arrows) == nil then cancel_cast(cast.hero, cast) end
    end
end

function module.q_pattern(hero)
    local branch = evolution.branch(hero, "H0N0")
    local count = math.max(0, math.min(3, skill_value(hero, Q_RAWCODE, "projectile_count_add")))
    local rounds = 1 + math.max(0, skill_value(hero, Q_RAWCODE, "repeat_count_add"))
    return count, rounds, branch == 1, branch == 2
end

-- 预览与施法共用初始箭路。后续连射仍以各轮开始时的英雄位置发射。
local function q_trajectory(hero, target_x, target_y, level)
    local q_runtime = runtime(Q_RAWCODE)
    local start_x, start_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local dx, dy = (target_x or start_x) - start_x, (target_y or start_y) - start_y
    local length = math.sqrt(dx * dx + dy * dy)
    if length <= 0.01 then
        local facing = type(jass.GetUnitFacing) == "function" and jass.GetUnitFacing(hero) or 0
        local radians = facing * math.pi / 180
        dx, dy, length = math.cos(radians), math.sin(radians), 1
    end
    local extra_arrows, rounds, fan, return_main = module.q_pattern(hero)
    local offsets = {0}
    if extra_arrows >= 1 then table.insert(offsets, math.pi / 6) end
    if extra_arrows >= 2 then table.insert(offsets, -math.pi / 6) end
    if extra_arrows >= 3 then table.insert(offsets, math.pi / 3) end
    if fan then
        table.insert(offsets, FAN_ANGLE)
        table.insert(offsets, -FAN_ANGLE)
    end
    local configured_range = list_value(q_runtime.range, level)
    local range = math.max(1, configured_range > 0 and configured_range or 900)
    return {
        x = start_x, y = start_y, baseDx = dx / length, baseDy = dy / length, offsets = offsets,
        range = range, returnMain = return_main, roundsRemaining = rounds,
        wingWidth = skill_value(hero, Q_RAWCODE, "wing_width"),
        returnWidth = skill_value(hero, Q_RAWCODE, "return_width"),
        damageRadius = math.max(0, math.floor(tonumber(q_runtime.damageRadius) or 100))
            + evolution.area_bonus(hero, Q_RAWCODE),
    }
end

function module.q_aim(hero, x, y, level)
    local path = q_trajectory(hero, x, y, level)
    local lines = {}
    for _, offset in ipairs(path.offsets) do
        local cosine, sine = math.cos(offset), math.sin(offset)
        local dx = path.baseDx * cosine - path.baseDy * sine
        local dy = path.baseDy * cosine + path.baseDx * sine
        local extra = math.abs(offset) == FAN_ANGLE and path.wingWidth or 0
        if offset == 0 and path.returnMain then extra = math.max(extra, path.returnWidth) end
        lines[#lines + 1] = {x=path.x, y=path.y, toX=path.x + dx * path.range,
            toY=path.y + dy * path.range, radius=path.damageRadius + extra}
    end
    return lines
end

local function cast_q(hero)
    local q_runtime = runtime(Q_RAWCODE)
    local level = ability_level(hero, Q_ID)
    if level <= 0 then return end
    local target_x = type(jass.GetSpellTargetX) == "function" and jass.GetSpellTargetX() or nil
    local target_y = type(jass.GetSpellTargetY) == "function" and jass.GetSpellTargetY() or nil
    local cast = q_trajectory(hero, target_x, target_y, level)
    if jass.SetUnitAnimation then jass.SetUnitAnimation(hero, "spell") end
    play_effect("war3mapModel\\jdv_sunrise.mdx", cast.x, cast.y)
    local speed = math.max(1, math.floor(tonumber(q_runtime.projectileSpeed) or 1500))
    cast.hero, cast.detonate = hero, evolution.awakened(hero, "H0N0")
    cast.step = speed * Q_TICK_SECONDS * (1 + skill_value(hero, Q_RAWCODE, "fan_speed") / 100)
    cast.returnStep = speed * Q_TICK_SECONDS * (1 + skill_value(hero, Q_RAWCODE, "return_speed") / 100)
    cast.wingPower, cast.returnPower = skill_value(hero, Q_RAWCODE, "wing_power"), skill_value(hero, Q_RAWCODE, "return_power")
    cast.split, cast.brand = skill_value(hero, Q_RAWCODE, "wing_burst") > 0, skill_value(hero, Q_RAWCODE, "return_brand") > 0
    cast.amount = calculate_damage(hero, q_runtime.damageAttribute, list_value(q_runtime.damageMultiplierTenth, level))
    cast.marked, cast.arrows, cast.hits, cast.hitUnits, cast.bursts = {}, {}, {}, {}, 0
    state_for(hero).casts[cast] = true
    fire_q_round(cast)
    if not cast.finished and cast.roundsRemaining > 0 and type(jass.CreateTimer) == "function" then
        cast.timer = jass.CreateTimer()
        jass.TimerStart(cast.timer, Q_REPEAT_SECONDS, true, function() fire_q_round(cast) end)
    end
end

local function w_attackable(hero, target)
    return is_alive(target) and is_enemy(hero, target) and ability_level(target, INVULNERABLE_ID) == 0
        and not (jass.IsUnitHidden and jass.IsUnitHidden(target))
        and not (jass.IsUnitType and jass.UNIT_TYPE_MAGIC_IMMUNE
            and jass.IsUnitType(target, jass.UNIT_TYPE_MAGIC_IMMUNE))
end

local function distance_squared(unit, x, y)
    local dx, dy = jass.GetUnitX(unit) - x, jass.GetUnitY(unit) - y
    return dx * dx + dy * dy
end

local function w_target(cast, bird, hero_x, hero_y, bird_x, bird_y)
    if w_attackable(cast.hero, bird.target)
        and distance_squared(bird.target, hero_x, hero_y) <= cast.range * cast.range then
        return bird.target
    end
    local nearest, nearest_distance = nil, math.huge
    for _, target in ipairs(sorted_enemies(cast.hero, hero_x, hero_y, cast.range)) do
        local distance = distance_squared(target, bird_x, bird_y)
        if distance < nearest_distance and w_attackable(cast.hero, target) then
            nearest, nearest_distance = target, distance
        end
    end
    return nearest
end

local function launch_w_projectile(cast, bird, target, x, y)
    local facing = q_facing_degrees(jass.GetUnitX(target) - x, jass.GetUnitY(target) - y)
    local height = jass.GetUnitFlyHeight and jass.GetUnitFlyHeight(bird.unit) or 130
    local dummy = jass.CreateUnit(jass.GetOwningPlayer(cast.hero), Q_VISUAL_DUMMY_ID, x, y, facing)
    if dummy and dummy ~= 0 then
        if jass.SetUnitPathing then jass.SetUnitPathing(dummy, false) end
        if jass.SetUnitScale then jass.SetUnitScale(dummy, 0.8, 0.8, 0.8) end
        if jass.SetUnitVertexColor then jass.SetUnitVertexColor(dummy, 255, 197, 91, 255) end
        if jass.UnitAddAbility and jass.UnitRemoveAbility and jass.SetUnitFlyHeight then
            jass.UnitAddAbility(dummy, CROW_FORM_ID)
            jass.UnitRemoveAbility(dummy, CROW_FORM_ID)
            jass.SetUnitFlyHeight(dummy, height, 0)
        end
    else
        dummy = nil
    end
    cast.projectiles[#cast.projectiles + 1] = {
        unit = dummy, target = target, x = x, y = y, height = height,
        expiresAt = cast.elapsed + W_PROJECTILE_LIFETIME,
    }
end

local function tick_w_projectiles(cast)
    for index = #cast.projectiles, 1, -1 do
        local shot = cast.projectiles[index]
        local target = shot.target
        local valid = cast.elapsed < shot.expiresAt and w_attackable(cast.hero, target)
        local x, y, distance
        if valid then
            x, y = jass.GetUnitX(target), jass.GetUnitY(target)
            local dx, dy = x - shot.x, y - shot.y
            distance = math.sqrt(dx * dx + dy * dy)
            if distance > W_PROJECTILE_STEP then
                local fraction = W_PROJECTILE_STEP / distance
                local height = 35 + (jass.GetUnitFlyHeight and jass.GetUnitFlyHeight(target) or 0)
                shot.x, shot.y = shot.x + dx * fraction, shot.y + dy * fraction
                shot.height = shot.height + (height - shot.height) * fraction
                if shot.unit then
                    jass.SetUnitPosition(shot.unit, shot.x, shot.y)
                    if jass.SetUnitFacing then jass.SetUnitFacing(shot.unit, q_facing_degrees(dx, dy)) end
                    if jass.SetUnitFlyHeight then jass.SetUnitFlyHeight(shot.unit, shot.height, 0) end
                end
            end
        end
        if not valid or distance <= W_PROJECTILE_STEP then
            table.remove(cast.projectiles, index)
            if shot.unit then jass.RemoveUnit(shot.unit) end
            if valid and damage_target(cast.hero, target, cast.amount, "skill.A0N2") and not cast.finished then
                play_effect(HIT_MODEL, x, y)
                add_day_mark(cast.hero, target)
            end
            if cast.finished then return end
        end
    end
end

local function tick_w(cast)
    if cast.finished then return end
    cast.elapsed = cast.elapsed + W_TICK_HUNDREDTHS
    local hero = cast.hero
    if not is_alive(hero) then return cancel_cast(hero, cast) end
    tick_w_projectiles(cast)
    if cast.finished then return end
    if cast.elapsed >= cast.duration then
        remove_w_birds(cast)
        if #cast.projectiles == 0 then cancel_cast(hero, cast) end
        return
    end
    local hero_x, hero_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    for _, bird in ipairs(cast.birds) do
        if not is_alive(bird.unit) then return cancel_cast(hero, cast) end
        local angle = bird.angle + cast.elapsed * 2 * math.pi / W_ORBIT_PERIOD
        local x, y = hero_x + math.cos(angle) * W_ORBIT_RADIUS, hero_y + math.sin(angle) * W_ORBIT_RADIUS
        jass.SetUnitPosition(bird.unit, x, y)
        if jass.SetUnitFacing then jass.SetUnitFacing(bird.unit, q_facing_degrees(-math.sin(angle), math.cos(angle))) end
        if cast.elapsed >= bird.nextAttack then
            bird.nextAttack = bird.nextAttack + cast.interval
            local target = w_target(cast, bird, hero_x, hero_y, x, y)
            bird.target = target
            if target then
                local target_x, target_y = jass.GetUnitX(target), jass.GetUnitY(target)
                if jass.SetUnitFacing then jass.SetUnitFacing(bird.unit, q_facing_degrees(target_x - x, target_y - y)) end
                if jass.SetUnitAnimation then jass.SetUnitAnimation(bird.unit, "attack") end
                launch_w_projectile(cast, bird, target, x, y)
            end
        end
    end
end

local function cast_w(hero)
    local w_runtime = runtime(W_RAWCODE)
    local level = ability_level(hero, W_ID)
    if level <= 0 then return end
    local state = state_for(hero)
    cancel_cast(hero, state.sunbirds)
    local cast = {
        hero = hero, birds = {}, projectiles = {}, elapsed = 0, duration = w_runtime.durationHundredths,
        interval = w_runtime.attackIntervalHundredths,
        range = w_runtime.range + skill_value(hero, W_RAWCODE, "range_add"),
        amount = skill_damage.calculate_hundredth(hero, w_runtime.damageAttribute,
            list_value(w_runtime.damageMultiplierHundredth, level),
            common_value(hero, "skill_damage_percent") + skill_value(hero, W_RAWCODE, "damage_percent_add")),
    }
    state.sunbirds, state.casts[cast] = cast, true
    local facing = (jass.GetUnitFacing and jass.GetUnitFacing(hero) or 0) * math.pi / 180
    local hero_x, hero_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    for index = 1, 2 do
        local angle = facing + (index - 1) * math.pi
        local unit = jass.CreateUnit(jass.GetOwningPlayer(hero), W_BIRD_ID,
            hero_x + math.cos(angle) * W_ORBIT_RADIUS, hero_y + math.sin(angle) * W_ORBIT_RADIUS,
            q_facing_degrees(-math.sin(angle), math.cos(angle)))
        if not unit or unit == 0 then return cancel_cast(hero, cast) end
        if jass.SetUnitPathing then jass.SetUnitPathing(unit, false) end
        cast.birds[index] = {unit = unit, angle = angle,
            nextAttack = W_TICK_HUNDREDTHS + (index - 1) * cast.interval / 2}
    end
    if jass.SetUnitAnimation then jass.SetUnitAnimation(hero, "spell") end
    cast.timer = jass.CreateTimer()
    jass.TimerStart(cast.timer, W_TICK_HUNDREDTHS / 100, true, function() tick_w(cast) end)
end

local function cast_r(hero)
    local r_runtime = runtime(R_RAWCODE)
    local level = ability_level(hero, R_ID)
    if level <= 0 then return end
    local x = type(jass.GetSpellTargetX) == "function" and jass.GetSpellTargetX() or jass.GetUnitX(hero)
    local y = type(jass.GetSpellTargetY) == "function" and jass.GetSpellTargetY() or jass.GetUnitY(hero)
    local normal_count = math.max(1, math.floor(tonumber(r_runtime.projectileCount) or 8)
        + skill_value(hero, R_RAWCODE, "projectile_count_add"))
    local duration = math.max(0.10, math.floor(tonumber(r_runtime.durationHundredths) or 200) / 100)
    local cast = {
        hero = hero, marked = {}, index = 1, impacts = {},
        outerRadius = math.max(0, math.floor(tonumber(r_runtime.outerRadius) or 240)),
        normalArea = math.max(0, math.floor(tonumber(r_runtime.normalArea) or 110)),
        finalArea = math.max(0, math.floor(tonumber(r_runtime.finalArea) or 180)),
        normalAmount = calculate_damage(hero, r_runtime.damageAttribute, list_value(r_runtime.damageMultiplierTenth, level)),
        finalAmount = calculate_damage(hero, r_runtime.damageAttribute,
            list_value(r_runtime.finalDamageMultiplierTenth, level), skill_value(hero, R_RAWCODE, "final_damage_percent_add")),
    }
    state_for(hero).casts[cast] = true
    if jass.SetUnitAnimation then jass.SetUnitAnimation(hero, "spell") end
    if jass.AddSpecialEffect then cast.ring = jass.AddSpecialEffect("war3mapModel\\jdv_orbit.mdx", x, y) end
    local interval = duration / (normal_count + 1)
    for index = 1, normal_count + 1 do
        local final = index > normal_count
        local angle = (index - 1) * 2 * math.pi / normal_count
        local radius = final and 0 or cast.outerRadius
        local impact = {x = x + math.cos(angle) * radius, y = y + math.sin(angle) * radius, final = final}
        cast.impacts[index] = impact
        if timer_service and jass.AddSpecialEffect then
            local lead = final and 0.28 or 0.15
            local model = final and R_FINAL_TRAIL_MODEL or R_TRAIL_MODEL
            impact.timer = timer_service.after(math.max(0, index * interval - lead), function()
                impact.timer = nil
                if not cast.finished and is_alive(hero) then
                    impact.trail = jass.AddSpecialEffect(model, impact.x, impact.y)
                end
            end)
        end
    end
    cast.timer = jass.CreateTimer()
    jass.TimerStart(cast.timer, interval, true, function()
        if cast.finished or not is_alive(hero) then return cancel_cast(hero, cast) end
        local impact = cast.impacts[cast.index]
        clear_r_trail(impact)
        local model = impact.final and "war3mapModel\\jdv_eclipse.mdx" or "war3mapModel\\jdv_fall.mdx"
        local area = impact.final and cast.finalArea or cast.normalArea
        local amount = impact.final and cast.finalAmount or cast.normalAmount
        play_effect(model, impact.x, impact.y)
        damage_area_with_mark(hero, impact.x, impact.y, area, amount, cast.marked)
        if impact.final then return cancel_cast(hero, cast) end
        cast.index = cast.index + 1
    end)
end

local function clear_hero_effects(hero, state)
    for cast in pairs(state.casts) do cancel_cast(hero, cast) end
    for target in pairs(state.marks) do clear_mark(hero, target) end
end

local function cleanup_dead_or_expired_marks()
    clock = clock + 0.05
    for hero, state in pairs(hero_states) do
        if not is_alive(hero) then
            clear_hero_effects(hero, state)
        else
            for target, mark in pairs(state.marks) do
                if not is_alive(target) or clock >= (mark.expiresAt or 0) then clear_mark(hero, target) end
            end
        end
    end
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
        local ability = jass.GetSpellAbilityId()
        if ability_level(hero, ability) <= 0 then return end
        if ability == Q_ID then cast_q(hero)
        elseif ability == W_ID then cast_w(hero)
        elseif ability == R_ID then cast_r(hero) end
    end)
    jass.TriggerAddAction(death_trigger, function()
        local dying = type(jass.GetDyingUnit) == "function" and jass.GetDyingUnit() or jass.GetTriggerUnit()
        if dying ~= nil and hero_states[dying] then
            clear_hero_effects(dying, hero_states[dying])
        end
    end)
end

function module.start(hero_results, borrowing)
    if started then return false end
    runtime_scope = lifecycle and lifecycle.acquire("rogue.skills.houyi", function()
        for hero, state in pairs(hero_states) do clear_hero_effects(hero, state) end
        for timer, dummy in pairs(slow_dummies) do
            jass.PauseTimer(timer)
            jass.DestroyTimer(timer)
            jass.RemoveUnit(dummy)
        end
        slow_dummies = {}
        heroes, hero_states, clock = {}, {}, 0
        started, spell_trigger, death_trigger, mark_timer = false, nil, nil, nil
    end) or nil
    started = true
    Q_ID, W_ID, E_ID, R_ID = rawcode_to_integer(Q_RAWCODE), rawcode_to_integer(W_RAWCODE),
        rawcode_to_integer(E_RAWCODE), rawcode_to_integer(R_RAWCODE)
    SLOW_DUMMY_ID = rawcode_to_integer("u0H1")
    Q_SLOW_DUMMY_ID = rawcode_to_integer("u0H4")
    Q_VISUAL_DUMMY_ID = rawcode_to_integer("u0H2")
    W_BIRD_ID = rawcode_to_integer("u0H3")
    CROW_FORM_ID = rawcode_to_integer("Amrf")
    INVULNERABLE_ID = rawcode_to_integer("Avul")
    SUN_BOW_ID = rawcode_to_integer("I0XN")
    for _, result in ipairs(hero_results or {}) do
        if result.unit ~= nil and result.hero and (borrowing or result.hero.rawcode == "H0N0") then
            heroes[result.unit] = result.hero.rawcode
        end
    end
    local on_damage_report = function(report)
        if report.kind == "native" and report.isBasicAttack and heroes[report.source] then
            if report.target and heroes[report.source] == "H0N0" then
                play_effect(HIT_MODEL, jass.GetUnitX(report.target), jass.GetUnitY(report.target))
            end
            if ability_level(report.source, E_ID) > 0 then add_day_mark(report.source, report.target, nil) end
        end
    end
    if events ~= nil and type(events.on) == "function" then
        local token = events.on("combat.damage", on_damage_report, 0)
        if runtime_scope then runtime_scope:own(function() events.off(token) end) end
        local switched = events.on("skill.copy_switched", function(change)
            local hero, code = change.hero, change.from
            local state = hero_states[hero]
            if not state then return end
            if code == E_RAWCODE then
                for target in pairs(state.marks) do clear_mark(hero, target) end
            else
                for cast in pairs(state.casts) do
                    if (code == Q_RAWCODE and cast.arrows) or (code == W_RAWCODE and cast == state.sunbirds)
                        or (code == R_RAWCODE and cast.impacts) then cancel_cast(hero, cast) end
                end
            end
        end)
        if runtime_scope then runtime_scope:own(function() events.off(switched) end) end
    else
        damage_service.subscribe(on_damage_report)
    end
    register_events()
    mark_timer = timer_service and timer_service.every(0.05, cleanup_dead_or_expired_marks, runtime_scope) or nil
    return true
end

function module.stop()
    return lifecycle ~= nil and lifecycle.release("rogue.skills.houyi") or false
end

JiuDou.publish("gameplay.rogue.skills.houyi", module)
return module
