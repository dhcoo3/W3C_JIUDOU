--- 奇遇与天灾共用的战场操作。只登记本模块创建的临时单位。
local jass = J.Common
local config = JiuDou.module("gameplay.monster.config")
local damage = JiuDou.module("gameplay.combat.damage")
local skill = JiuDou.module("gameplay.combat.skill_damage")
local recovery = JiuDou.module("gameplay.combat.recovery")
local rogue = JiuDou.module("gameplay.rogue.main")
local field = {}
local temporary = {}
local current, peak = 0, 0
local active_fx, clock = {}, nil

function field.counts()
    return current, peak
end

field.fx = {
    warningRing = "war3mapModel\\jdv_zone.mdx",
    warningArrow = "war3mapModel\\jdv_lane.mdx",
    bossBolt = "war3mapModel\\jdv_bolt.mdx",
    bossRime = "war3mapModel\\jdv_rime.mdx",
    wolfSpirit = "war3mapModel\\jdv_spirit.mdx",
    wolfDust = "war3mapModel\\jdv_dust.mdx",
    moonHowl = "war3mapModel\\jdv_howl.mdx",
    thunderHit = "war3mapModel\\jd_thunder_hit.mdx",
    frostHit = "war3mapModel\\jd_frost_hit.mdx",
    fire = "Abilities\\Spells\\Other\\Doom\\DoomDeath.mdl",
    ice = "Abilities\\Spells\\Undead\\FrostNova\\FrostNovaTarget.mdl",
    bolt = "Abilities\\Spells\\Other\\Monsoon\\MonsoonBoltTarget.mdl",
    heal = "Abilities\\Spells\\Human\\HolyBolt\\HolyBoltSpecialArt.mdl",
    hit = "Abilities\\Spells\\Orc\\WarStomp\\WarStompCaster.mdl",
    mark = "Abilities\\Spells\\Other\\TalkToMe\\TalkToMe.mdl",
    ring = "Abilities\\Spells\\Other\\HowlOfTerror\\HowlCaster.mdl",
    wolf = "Abilities\\Spells\\Orc\\FeralSpirit\\feralspiritdone.mdl",
    reward = "Abilities\\Spells\\Items\\AIem\\AIemTarget.mdl",
}

---@param unit unit|nil
---@return boolean
function field.alive(unit)
    return unit ~= nil and unit ~= 0 and jass.GetUnitState(unit, jass.UNIT_STATE_LIFE) > 0.405
end

---@param unit unit
---@param x number
---@param y number
---@param radius number
---@return boolean
function field.near(unit, x, y, radius)
    local dx, dy = jass.GetUnitX(unit) - x, jass.GetUnitY(unit) - y
    return dx * dx + dy * dy <= radius * radius
end

---@param model string
---@param x number
---@param y number
---@param angle number|nil
function field.effect(model, x, y, angle)
    local handle = jass.AddSpecialEffect(model, x, y)
    if not handle or handle == 0 then return end
    if angle and JiuDou.platform.effect and JiuDou.platform.effect.rotate_z then
        JiuDou.platform.effect.rotate_z(handle, angle)
    end
    jass.DestroyEffect(handle)
end

-- 持续特效只依赖对局时钟。预警在取消、击杀和反制时也能提前收回。
function field.set_time(seconds)
    clock = seconds
end

function field.hold(model, x, y, duration, angle)
    if not clock or duration <= 0 then return field.effect(model, x, y) end
    local handle = jass.AddSpecialEffect(model, x, y)
    if not handle or handle == 0 then return end
    local fx = {handle = handle, expires = clock + duration}
    active_fx[#active_fx + 1] = fx
    if angle and JiuDou.platform.effect and JiuDou.platform.effect.rotate_z then
        JiuDou.platform.effect.rotate_z(handle, angle)
    end
    return fx
end

function field.release(fx)
    if fx and fx.handle then
        jass.DestroyEffect(fx.handle)
        fx.handle = nil
    end
end

local function hold_outline(duration, trace)
    local api = JiuDou.runtime.japi
    if not clock or not (japi and japi.Z and api.DzSetEffectPos and api.EXEffectMatScale
        and api.EXEffectMatRotateY and api.EXEffectMatRotateZ) then return end
    local pieces, failed = {}, false
    trace(function(ax, ay, bx, by)
        if failed then return end
        local dx, dy = bx - ax, by - ay
        local ground_length = math.sqrt(dx * dx + dy * dy)
        if ground_length < 0.01 then return end
        local x, y = (ax + bx) / 2, (ay + by) / 2
        local fx = field.hold("war3mapModel\\jdv_warning_edge.mdx", x, y, duration)
        if not fx then failed = true return end
        pieces[#pieces + 1] = fx
        local az, bz = japi.Z(ax, ay), japi.Z(bx, by)
        local rise = bz - az
        local length = math.sqrt(ground_length * ground_length + rise * rise)
        api.EXEffectMatScale(fx.handle, (length + 4) / 128, 1, 1)
        if rise ~= 0 then api.EXEffectMatRotateY(fx.handle, -math.deg(math.atan(rise, ground_length))) end
        api.EXEffectMatRotateZ(fx.handle, math.deg(math.atan(dy, dx)))
        api.DzSetEffectPos(fx.handle, x, y, (az + bz) / 2 + 12)
    end)
    if failed then
        for _, fx in ipairs(pieces) do field.release(fx) end
        return
    end
    return pieces
end

local function trace_arc(segment, x, y, radius, first, last)
    local count = math.max(1, math.ceil(math.abs(last - first) / (math.pi / 16)))
    local ax, ay = x + radius * math.cos(first), y + radius * math.sin(first)
    for i = 1, count do
        local angle = first + (last - first) * i / count
        local bx, by = x + radius * math.cos(angle), y + radius * math.sin(angle)
        segment(ax, ay, bx, by)
        ax, ay = bx, by
    end
end

-- 等距圆串的外边界在相邻两个判定圆的交点处接合。
function field.charge_outline(points, radius, duration)
    local dx, dy = points[2][1] - points[1][1], points[2][2] - points[1][2]
    local heading = math.atan(dy, dx)
    local joint = math.acos(math.min(1, math.sqrt(dx * dx + dy * dy) / (2 * radius)))
    return hold_outline(duration, function(segment)
        for i, point in ipairs(points) do
            local left = i == 1 and math.pi or math.pi - joint
            local right = i == #points and 0 or joint
            trace_arc(segment, point[1], point[2], radius, heading + right, heading + left)
            trace_arc(segment, point[1], point[2], radius, heading - left, heading - right)
        end
    end)
end

function field.sector_outline(x, y, heading, half_angle, radius, duration)
    return hold_outline(duration, function(segment)
        trace_arc(segment, x, y, radius, heading - half_angle, heading + half_angle)
        for side = -1, 1, 2 do
            local angle = heading + side * half_angle
            local dx, dy = radius * math.cos(angle), radius * math.sin(angle)
            local count = math.ceil(radius / 100)
            for i = 1, count do
                segment(x + dx * (i - 1) / count, y + dy * (i - 1) / count,
                    x + dx * i / count, y + dy * i / count)
            end
        end
    end)
end

---@param text string
---@param player_id integer|nil
---@param seconds number|nil
function field.notice(text, player_id, seconds)
    local viewer = jass.GetLocalPlayer()
    if player_id == nil or player_id == jass.GetPlayerId(viewer) then
        jass.DisplayTimedTextToPlayer(viewer, 0, 0, seconds or 5, "|cffffce65九斗　|r" .. text)
    end
end

--- 只选中立敌对单位，按距离和句柄稳定排序。先完成枚举再造成伤害，允许死亡回调重入。
---@param hero unit
---@param x number
---@param y number
---@param radius number
---@param limit integer
---@param multiplier integer 主属性十倍定点倍率
---@param model string
---@param exclude unit|nil
---@param origin string|nil
function field.burst(hero, x, y, radius, limit, multiplier, model, exclude, origin)
    if not field.alive(hero) then return end
    local units = {}
    local group = jass.CreateGroup()
    jass.GroupEnumUnitsInRange(group, x, y, radius, nil)
    jass.ForGroup(group, function()
        local unit = jass.GetEnumUnit()
        if unit ~= exclude and jass.GetPlayerId(jass.GetOwningPlayer(unit)) == 12 and field.alive(unit) then
            local dx, dy = jass.GetUnitX(unit) - x, jass.GetUnitY(unit) - y
            units[#units + 1] = {unit = unit, distance = dx * dx + dy * dy}
        end
    end)
    jass.DestroyGroup(group)
    table.sort(units, function(a, b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        return jass.GetHandleId(a.unit) < jass.GetHandleId(b.unit)
    end)
    local bonus = rogue.get_common_value(hero, "skill_damage_percent")
    local amount = skill.calculate(hero, "primary", multiplier, bonus)
    field.effect(model, x, y)
    for index = 1, math.min(limit, #units) do
        local target = units[index].unit
        if field.alive(target) then
            damage.deal(hero, target, amount, nil, origin)
        end
    end
end

---@param hero unit
---@param multiplier integer
---@param origin string|nil
---@param source unit|nil
function field.heal(hero, multiplier, origin, source)
    if field.alive(hero) and recovery.apply_fixed(hero, recovery.calculate_fixed(hero, multiplier), origin, source or hero) then
        field.effect(field.fx.heal, jass.GetUnitX(hero), jass.GetUnitY(hero))
    end
end

--- 临时挑战目标使用当前难度变体，独立于常驻刷怪槽和掉落表。
---@param rawcode string
---@param x number
---@param y number
---@param expires number
---@param owner player|nil
---@return unit|nil
function field.spawn(rawcode, x, y, expires, owner)
    local variant = config.get_variant_rawcode(rawcode)
    if not variant then return nil end
    local unit = config.create_variant_unit(owner or jass.Player(12), variant, x, y, 270)
    if not unit or unit == 0 then return nil end
    temporary[unit] = expires
    current = current + 1
    peak = math.max(peak, current)
    local row = JiuDou.config.units[variant]
    damage.register_target(unit, nil, row and row.def)
    return unit
end

---@param unit unit|nil
function field.remove(unit)
    if unit and temporary[unit] then
        temporary[unit] = nil
        current = current - 1
        if damage.unregister_target then damage.unregister_target(unit) end
        jass.RemoveUnit(unit)
    end
end

---@param now number
function field.cleanup(now)
    for i = #active_fx, 1, -1 do
        local fx = active_fx[i]
        if not fx.handle or now >= fx.expires then
            field.release(fx)
            table.remove(active_fx, i)
        end
    end
    if now == math.huge then clock = nil end
    local due = {}
    for unit, expires in pairs(temporary) do
        if now >= expires or not field.alive(unit) then due[#due + 1] = unit end
    end
    table.sort(due, function(a, b) return jass.GetHandleId(a) < jass.GetHandleId(b) end)
    for _, unit in ipairs(due) do field.remove(unit) end
    if now == math.huge then peak = 0 end
end

JiuDou.publish("gameplay.adventure.field", field)
return field
