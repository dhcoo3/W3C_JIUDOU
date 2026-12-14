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
local Q_VISUAL_DUMMY_ID = nil
local SUN_BOW_ID = nil
local Q_TICK_SECONDS = 0.03
local Q_REPEAT_SECONDS = 0.15
local FAN_ANGLE = math.pi / 12
local HIT_MODEL = "war3mapModel\\jdv_spark.mdx"
local TURN_MODEL = "war3mapModel\\jdv_return.mdx"
local NORMAL_ARROW_MODEL = "war3mapModel\\jdv_trace.mdx"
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

local function play_arrow(path, from_x, from_y, to_x, to_y)
    local dx, dy = to_x - from_x, to_y - from_y
    local length = math.sqrt(dx * dx + dy * dy)
    local steps = math.min(6, math.ceil(length / 176))
    local angle = math.deg(math.atan(dy, dx))
    for i = 1, steps do
        local fraction = (i - 0.5) / steps
        field.effect(path, from_x + fraction * dx, from_y + fraction * dy, angle)
    end
    play_effect(HIT_MODEL, to_x, to_y)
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

local function apply_native_slow(hero, target)
    if SLOW_DUMMY_ID == nil or type(jass.CreateUnit) ~= "function" or not is_alive(target) then return end
    local dummy = jass.CreateUnit(jass.GetOwningPlayer(hero), SLOW_DUMMY_ID, jass.GetUnitX(target), jass.GetUnitY(target), 0)
    if dummy == nil then return end
    if type(jass.IssueTargetOrder) == "function" then jass.IssueTargetOrder(dummy, "cripple", target) end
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
    apply_native_slow(hero, target)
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
    if arrow.dummy ~= nil and type(jass.RemoveUnit) == "function" then jass.RemoveUnit(arrow.dummy) end
    if arrow.timer ~= nil then
        if type(jass.PauseTimer) == "function" then jass.PauseTimer(arrow.timer) end
        if type(jass.DestroyTimer) == "function" then jass.DestroyTimer(arrow.timer) end
        arrow.timer = nil
    end
end

local function cancel_cast(hero, cast)
    if cast == nil or cast.finished then return end
    cast.finished = true
    destroy_effect(cast.ring)
    cast.ring = nil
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
    state_for(hero).casts[cast] = nil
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
    local branch = evolution.branch(hero)
    local count = math.max(0, math.min(3, skill_value(hero, Q_RAWCODE, "projectile_count_add")))
    local rounds = 1 + math.max(0, skill_value(hero, Q_RAWCODE, "repeat_count_add"))
    return count, rounds, branch == 1, branch == 2
end

local function cast_q(hero)
    local q_runtime = runtime(Q_RAWCODE)
    local level = ability_level(hero, Q_ID)
    if level <= 0 then return end
    local start_x, start_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    if jass.SetUnitAnimation then jass.SetUnitAnimation(hero, "spell") end
    play_effect("war3mapModel\\jdv_sunrise.mdx", start_x, start_y)
    local target_x = type(jass.GetSpellTargetX) == "function" and jass.GetSpellTargetX() or start_x
    local target_y = type(jass.GetSpellTargetY) == "function" and jass.GetSpellTargetY() or start_y
    local dx, dy = target_x - start_x, target_y - start_y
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
    local speed = math.max(1, math.floor(tonumber(q_runtime.projectileSpeed) or 1500))
    local cast = {
        hero = hero, baseDx = dx / length, baseDy = dy / length, offsets = offsets,
        returnMain = return_main, detonate = evolution.awakened(hero),
        range = range, step = speed * Q_TICK_SECONDS * (1 + skill_value(hero, Q_RAWCODE, "fan_speed") / 100),
        returnStep = speed * Q_TICK_SECONDS * (1 + skill_value(hero, Q_RAWCODE, "return_speed") / 100),
        wingWidth = skill_value(hero, Q_RAWCODE, "wing_width"), wingPower = skill_value(hero, Q_RAWCODE, "wing_power"),
        returnWidth = skill_value(hero, Q_RAWCODE, "return_width"), returnPower = skill_value(hero, Q_RAWCODE, "return_power"),
        split = skill_value(hero, Q_RAWCODE, "wing_burst") > 0, brand = skill_value(hero, Q_RAWCODE, "return_brand") > 0,
        damageRadius = math.max(0, math.floor(tonumber(q_runtime.damageRadius) or 100))
            + evolution.area_bonus(hero, Q_RAWCODE),
        amount = calculate_damage(hero, q_runtime.damageAttribute, list_value(q_runtime.damageMultiplierTenth, level)),
        marked = {}, arrows = {}, roundsRemaining = rounds,
        hits = {}, hitUnits = {}, bursts = 0,
    }
    state_for(hero).casts[cast] = true
    fire_q_round(cast)
    if not cast.finished and cast.roundsRemaining > 0 and type(jass.CreateTimer) == "function" then
        cast.timer = jass.CreateTimer()
        jass.TimerStart(cast.timer, Q_REPEAT_SECONDS, true, function() fire_q_round(cast) end)
    end
end

local function next_bounce_target(hero, source, range, hit_targets)
    for _, target in ipairs(sorted_enemies(hero, jass.GetUnitX(source), jass.GetUnitY(source), range)) do
        if not hit_targets[handle_id(target)] then return target end
    end
    return nil
end

local function fire_w_arrow(cast)
    local hero = cast.hero
    local target = cast.target
    if not is_alive(target) or not is_enemy(hero, target) then
        target = sorted_enemies(hero, jass.GetUnitX(hero), jass.GetUnitY(hero), cast.range)[1]
    end
    if target == nil then return end
    local hit_targets = {}
    local from_x, from_y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local bounce = 0
    while target ~= nil and bounce <= cast.bounceCount do
        local to_x, to_y = jass.GetUnitX(target), jass.GetUnitY(target)
        play_arrow(NORMAL_ARROW_MODEL, from_x, from_y, to_x, to_y)
        damage_target(hero, target, cast.amount, "skill.A0N2")
        add_day_mark(hero, target, cast.marked)
        hit_targets[handle_id(target)] = true
        from_x, from_y = to_x, to_y
        target = next_bounce_target(hero, target, cast.bounceRange, hit_targets)
        bounce = bounce + 1
    end
end

local function cast_w(hero)
    local w_runtime = runtime(W_RAWCODE)
    local level = ability_level(hero, W_ID)
    local target = type(jass.GetSpellTargetUnit) == "function" and jass.GetSpellTargetUnit() or nil
    if level <= 0 or target == nil then return end
    local cast = {
        hero = hero, target = target, marked = {},
        remaining = math.max(1, math.floor(tonumber(w_runtime.projectileCount) or 3)
            + skill_value(hero, W_RAWCODE, "projectile_count_add")),
        range = math.max(1, math.floor(tonumber(w_runtime.range) or 750)),
        bounceRange = math.max(1, math.floor(tonumber(w_runtime.bounceRange) or 350)),
        bounceCount = math.max(0, math.floor(tonumber(w_runtime.bounceCount) or 1)
            + skill_value(hero, W_RAWCODE, "bounce_count_add")),
        amount = calculate_damage(hero, w_runtime.damageAttribute, list_value(w_runtime.damageMultiplierTenth, level)),
    }
    state_for(hero).casts[cast] = true
    local interval = math.max(0.01, math.floor(tonumber(w_runtime.projectileIntervalHundredths) or 18) / 100)
    local function next_arrow()
        if cast.finished or not is_alive(hero) then return cancel_cast(hero, cast) end
        fire_w_arrow(cast)
        cast.remaining = cast.remaining - 1
        if cast.remaining <= 0 then cancel_cast(hero, cast) end
    end
    cast.timer = jass.CreateTimer()
    next_arrow()
    if not cast.finished then jass.TimerStart(cast.timer, interval, true, next_arrow) end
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
        hero = hero, x = x, y = y, marked = {}, index = 1, normalCount = normal_count,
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
    cast.timer = jass.CreateTimer()
    jass.TimerStart(cast.timer, interval, true, function()
        if cast.finished or not is_alive(hero) then return cancel_cast(hero, cast) end
        if cast.index <= cast.normalCount then
            local angle = (cast.index - 1) * 2 * math.pi / cast.normalCount
            local impact_x = cast.x + math.cos(angle) * cast.outerRadius
            local impact_y = cast.y + math.sin(angle) * cast.outerRadius
            play_effect("war3mapModel\\jdv_fall.mdx", impact_x, impact_y)
            damage_area_with_mark(hero, impact_x, impact_y, cast.normalArea, cast.normalAmount, cast.marked)
            cast.index = cast.index + 1
            return
        end
        play_effect("war3mapModel\\jdv_eclipse.mdx", cast.x, cast.y)
        damage_area_with_mark(hero, cast.x, cast.y, cast.finalArea, cast.finalAmount, cast.marked)
        cancel_cast(hero, cast)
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
        if ability == Q_ID then cast_q(hero)
        elseif ability == W_ID then cast_w(hero)
        elseif ability == R_ID then cast_r(hero) end
    end)
    jass.TriggerAddAction(death_trigger, function()
        local dying = type(jass.GetDyingUnit) == "function" and jass.GetDyingUnit() or jass.GetTriggerUnit()
        if dying ~= nil and heroes[dying] then
            clear_hero_effects(dying, state_for(dying))
        end
    end)
end

function module.start(hero_results)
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
    Q_VISUAL_DUMMY_ID = rawcode_to_integer("u0H2")
    SUN_BOW_ID = rawcode_to_integer("I0XN")
    for _, result in ipairs(hero_results or {}) do
        if result.unit ~= nil and result.hero and result.hero.rawcode == "H0N0" then
            heroes[result.unit] = true
            state_for(result.unit)
        end
    end
    local on_damage_report = function(report)
        if report.kind == "native" and report.isBasicAttack and heroes[report.source] then
            if report.target then play_effect(HIT_MODEL, jass.GetUnitX(report.target), jass.GetUnitY(report.target)) end
            add_day_mark(report.source, report.target, nil)
        end
    end
    if events ~= nil and type(events.on) == "function" then
        local token = events.on("combat.damage", on_damage_report, 0)
        if runtime_scope then runtime_scope:own(function() events.off(token) end) end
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
