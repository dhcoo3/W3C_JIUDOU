--- 突袭首领的预警与判定跟随突袭波次，使用现有天灾特效。
local jass = J.Common
local field = JiuDou.module("gameplay.adventure.field")
local damage = JiuDou.module("gameplay.combat.damage")
local module = {}

local fixed_cast = {[5] = 1, [25] = 1, [10] = 2, [30] = 2, [15] = 3, [35] = 3}
local effects = {
    {hit = "hit", origin = "raid.stomp", radius = 260, normal = 10, hard = 14},
    {hit = "wolfDust", origin = "raid.charge", radius = 145, normal = 12, hard = 16},
    {hit = "thunderHit", origin = "raid.strike", radius = 260, normal = 5, hard = 7},
}

function module.clear(boss)
    if not boss or not boss.zone then return end
    for _, marker in ipairs(boss.zone.markers) do field.release(marker) end
    boss.zone = nil
end

local function warn(boss, kind, target, hard, now)
    local source_x, source_y = jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit)
    local x, y = jass.GetUnitX(target), jass.GetUnitY(target)
    local windup = hard and 1 or 1.5
    local zone = {kind = kind, due = now + windup, pulses = kind == 3 and 3 or 1, markers = {}, points = {}}
    if kind == 2 then
        local dx, dy = x - source_x, y - source_y
        if dx == 0 and dy == 0 then dx = 1 end
        local length = math.sqrt(dx * dx + dy * dy)
        for step = -3, 2 do
            local px, py = x + step * dx / length * 175, y + step * dy / length * 175
            zone.points[#zone.points + 1] = {px, py}
        end
        local outline = field.charge_outline(zone.points, effects[kind].radius, windup)
        if outline then
            zone.markers = outline
        else
            local angle = math.deg(math.atan(dy, dx))
            for _, point in ipairs(zone.points) do
                zone.markers[#zone.markers + 1] = field.hold(field.fx.warningArrow, point[1], point[2], windup, angle)
            end
        end
    else
        if kind == 1 then x, y = source_x, source_y end
        zone.points[1] = {x, y}
        zone.markers[1] = field.hold(field.fx.warningRing, x, y, windup + zone.pulses - 1)
    end
    boss.zone = zone
end

local function pulse(boss, players, hard, now)
    local zone = boss.zone
    local effect = effects[zone.kind]
    local percent = hard and effect.hard or effect.normal
    for _, point in ipairs(zone.points) do field.effect(field.fx[effect.hit], point[1], point[2]) end
    for _, state in ipairs(players) do
        local hero = state.hero
        if not state.left and field.alive(hero) then
            for _, point in ipairs(zone.points) do
                if field.near(hero, point[1], point[2], effect.radius) then
                    local life = jass.GetUnitState(hero, jass.UNIT_STATE_MAX_LIFE)
                    damage.deal(boss.unit, hero, math.floor(life * percent / 100), nil, effect.origin)
                    break
                end
            end
        end
        if not boss.zone then return end
    end
    zone.pulses = zone.pulses - 1
    zone.due = now + 1
    if zone.pulses == 0 then module.clear(boss) end
end

local function target_for(boss, owner, players)
    local x, y = jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit)
    if field.alive(owner) and field.near(owner, x, y, 1200) then return owner end
    for _, state in ipairs(players) do
        if not state.left and field.alive(state.hero) and field.near(state.hero, x, y, 1200) then
            return state.hero
        end
    end
end

function module.tick(boss, owner, players, hard, now)
    if boss.zone then
        if now >= boss.zone.due then pulse(boss, players, hard, now) end
        return
    end
    local kind = fixed_cast[boss.wave]
    local interval = hard and 6 or 8
    if not kind then
        local threshold = boss.wave >= 45 and 0.5 or 0.25
        if jass.GetUnitState(boss.unit, jass.UNIT_STATE_LIFE) < boss.life * threshold then
            interval = interval - 2
        end
    end
    if now < boss.castAt + interval then return end
    local target = target_for(boss, owner, players)
    if not target then return end
    kind = kind or (boss.casts % #effects + 1)
    warn(boss, kind, target, hard, now)
    boss.casts = boss.casts + 1
    boss.castAt = now
end

JiuDou.publish("gameplay.raid.boss", module)
return module
