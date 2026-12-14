--- 全英雄共用的传送与鼠标位移。鼠标坐标只由施法英雄的拥有者发送。
local jass, core = J.Common, JiuDou.core
local frame = JiuDou.module("platform.frame")
local effect = JiuDou.module("platform.effect")
local sync = JiuDou.module("platform.sync")
local module = {}
local PREFIX = "JD_Dash"
local MIN_DISTANCE, MAX_DISTANCE = 300, 1000
local DASH_TICK, DASH_STEP = 1 / 64, 25
local DASH_DUST = "war3mapModel\\jdv_dust.mdx"
local BLINK_OUT = "Abilities\\Spells\\NightElf\\Blink\\BlinkCaster.mdl"
local BLINK_IN = "Abilities\\Spells\\NightElf\\Blink\\BlinkTarget.mdl"

local function flash(model, x, y)
    jass.DestroyEffect(jass.AddSpecialEffect(model, x, y))
end

local function notice(hero, message)
    jass.DisplayTimedTextToPlayer(jass.GetOwningPlayer(hero), 0, 0, 2, message)
end

local function nearest_portal(portals, x, y)
    local closest, best
    for _, portal in ipairs(portals) do
        if jass.GetDestructableLife(portal) > 0.405 then
            local dx, dy = jass.GetDestructableX(portal) - x, jass.GetDestructableY(portal) - y
            local distance = dx * dx + dy * dy
            if not best or distance < best then closest, best = portal, distance end
        end
    end
    return closest
end

local function teleport(hero, portal)
    flash(BLINK_OUT, jass.GetUnitX(hero), jass.GetUnitY(hero))
    jass.SetUnitPosition(hero, jass.GetDestructableX(portal), jass.GetDestructableY(portal))
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    flash(BLINK_IN, x, y)
    if jass.GetLocalPlayer() == jass.GetOwningPlayer(hero) then jass.PanCameraToTimed(x, y, 0) end
end

local function mana_cost(hero)
    return jass.GetUnitState(hero, jass.UNIT_STATE_MAX_MANA) * 0.1
end

local function afterimage(hero, x, y, angle, scope)
    local unit = J.Slk.unit[J.I2C(jass.GetUnitTypeId(hero))]
    local model = unit and unit.file
    if not model or model == "" then return end
    if not model:lower():match("%.md[lx]$") then model = model .. ".mdx" end
    local ghost = jass.AddSpecialEffect(model, x, y)
    if not ghost or ghost == 0 then return end
    core.resource.effect(scope, ghost)
    effect.set_alpha(ghost, 75)
    effect.rotate_z(ghost, angle)
    effect.set_size(ghost, tonumber(unit.modelScale) or 1)
    core.timer.after(0.16, function()
        scope:detach(ghost)
        effect.set_alpha(ghost, 0)
        jass.DestroyEffect(ghost)
    end, scope)
end

local function walkable(bounds, x, y)
    return x >= bounds.left and x <= bounds.right and y >= bounds.bottom and y <= bounds.top
        and not jass.IsTerrainPathable(x, y, jass.PATHING_TYPE_WALKABILITY)
end

local function dash(state, x, y, bounds, scope)
    if state.motion then return end
    local hero = state.hero
    local mana = jass.GetUnitState(hero, jass.UNIT_STATE_MANA)
    local cost = mana_cost(hero)
    if mana < cost then return notice(hero, "魔法不足，残影步需要最大魔法值的 10%。") end
    local ox, oy = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local dx, dy = x - ox, y - oy
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 1 then
        local angle = math.rad(jass.GetUnitFacing(hero))
        dx, dy = math.cos(angle), math.sin(angle)
    else
        dx, dy = dx / length, dy / length
    end
    local distance = math.max(MIN_DISTANCE, math.min(length, MAX_DISTANCE))
    for probe = DASH_STEP, MIN_DISTANCE, DASH_STEP do
        if not walkable(bounds, ox + dx * probe, oy + dy * probe) then
            return notice(hero, "前方可通行距离不足 300。")
        end
    end

    local motion = scope:child("残影步")
    state.motion = motion
    motion:own(function()
        state.motion = nil
        if jass.GetUnitState(hero, jass.UNIT_STATE_LIFE) > 0.405 and jass.GetUnitCurrentOrder(hero) == 0 then
            jass.SetUnitAnimation(hero, "stand")
        end
    end)
    local function finish()
        scope:detach(motion)
        motion:clear()
    end
    local angle = math.deg(math.atan(dy, dx))
    jass.SetUnitState(hero, jass.UNIT_STATE_MANA, mana - cost)
    jass.IssueImmediateOrder(hero, "stop")
    jass.SetUnitFacing(hero, angle)
    jass.SetUnitAnimation(hero, "walk")
    flash(DASH_DUST, ox, oy)
    local travelled, images = 0, 0
    core.timer.every(DASH_TICK, function()
        local last_x, last_y = ox + dx * travelled, oy + dy * travelled
        -- 英雄死亡、暂停或被其他技能移走时，交还位置控制。
        if jass.GetUnitState(hero, jass.UNIT_STATE_LIFE) <= 0.405 or jass.IsUnitPaused(hero)
            or (jass.GetUnitX(hero) - last_x)^2 + (jass.GetUnitY(hero) - last_y)^2 > DASH_STEP^2 then
            return finish()
        end
        local step = math.min(travelled + DASH_STEP, distance)
        local next_x, next_y = ox + dx * step, oy + dy * step
        if not walkable(bounds, next_x, next_y) then return finish() end
        if images < 3 and travelled >= distance * images / 3 then
            afterimage(hero, last_x, last_y, angle, scope)
            images = images + 1
        end
        jass.SetUnitX(hero, next_x)
        jass.SetUnitY(hero, next_y)
        travelled = step
        if travelled == distance then finish() end
    end, motion)
end

function module.start(results)
    local scope = core.lifecycle.acquire("gameplay.skill.mobility")
    local teleport_id, dash_id, portal_id = J.C2I("A0TP"), J.C2I("A0DG"), J.C2I("OTsp")
    local world = jass.GetWorldBounds()
    local bounds = {left = jass.GetRectMinX(world), right = jass.GetRectMaxX(world),
        bottom = jass.GetRectMinY(world), top = jass.GetRectMaxY(world)}
    local portals = {}
    jass.EnumDestructablesInRect(world, nil, function()
        local dest = jass.GetEnumDestructable()
        if jass.GetDestructableTypeId(dest) == portal_id then portals[#portals + 1] = dest end
    end)
    jass.RemoveRect(world)
    table.sort(portals, function(a, b) return jass.GetHandleId(a) < jass.GetHandleId(b) end)

    local by_owner, sequence = {}, 0
    local receive = core.resource.trigger(scope, jass.CreateTrigger())
    local cast = core.resource.trigger(scope, jass.CreateTrigger())
    local channel = core.resource.trigger(scope, jass.CreateTrigger())
    local synced = sync.register_sync_data(receive, PREFIX, false)
    for _, result in ipairs(results) do
        local hero = result.unit
        local owner = jass.GetOwningPlayer(hero)
        by_owner[owner] = {hero = hero}
        jass.UnitAddAbility(hero, teleport_id)
        jass.UnitAddAbility(hero, dash_id)
        jass.TriggerRegisterUnitEvent(cast, hero, jass.EVENT_UNIT_SPELL_EFFECT)
        jass.TriggerRegisterUnitEvent(channel, hero, jass.EVENT_UNIT_SPELL_CHANNEL)
    end
    jass.TriggerAddAction(channel, function()
        local hero, id = jass.GetTriggerUnit(), jass.GetSpellAbilityId()
        local state = by_owner[jass.GetOwningPlayer(hero)]
        if id == dash_id then
            state.dashBlocked = jass.GetUnitState(hero, jass.UNIT_STATE_MANA) < mana_cost(hero)
            if state.dashBlocked then
                jass.IssueImmediateOrder(hero, "stop")
                notice(hero, "魔法不足，残影步需要最大魔法值的 10%。")
            end
        elseif id == teleport_id and state.teleportCooling then
            jass.IssueImmediateOrder(hero, "stop")
        elseif id == teleport_id and not nearest_portal(portals, jass.GetSpellTargetX(), jass.GetSpellTargetY()) then
            jass.IssueImmediateOrder(hero, "stop")
            notice(hero, "地图上没有可用的传送门。")
        end
    end)
    jass.TriggerAddAction(cast, function()
        local hero, id = jass.GetTriggerUnit(), jass.GetSpellAbilityId()
        local owner = jass.GetOwningPlayer(hero)
        local state = by_owner[owner]
        if id == teleport_id then
            if state.teleportCooling then return end
            local portal = nearest_portal(portals, jass.GetSpellTargetX(), jass.GetSpellTargetY())
            if not portal then return end
            local cooldown = JiuDou.config.abilities.A0TP.Cool
            state.teleportCooling = true
            core.timer.after(cooldown, function() state.teleportCooling = false end, scope)
            -- 等当前施法结算完毕再移动，否则 SetUnitPosition 会打断原生冷却。
            core.timer.after(0, function()
                if jass.GetUnitState(hero, jass.UNIT_STATE_LIFE) > 0.405 then teleport(hero, portal) end
                japi.YD_SetAbilityState(japi.YD_GetUnitAbility(hero, teleport_id), 1, cooldown)
            end, scope)
        elseif id == dash_id then
            if state.dashBlocked or state.motion then return end
            -- 选将器只允许单人在缺少同步扩展时开局。
            if not synced then
                local x, y = frame.mouse_terrain_position()
                if #results == 1 and x and y then dash(state, x, y, bounds, scope)
                else notice(hero, "无法读取鼠标位置。") end
                return
            end
            sequence = sequence + 1
            local ticket = sequence
            state.pending = ticket
            core.timer.after(1.5, function()
                if state.pending == ticket then state.pending = nil end
            end, scope)
            if jass.GetLocalPlayer() == owner then
                local x, y = frame.mouse_terrain_position()
                if x and y then
                    sync.send_sync_data(PREFIX, string.format("%d|%d|%d", ticket, math.floor(x + 0.5), math.floor(y + 0.5)))
                else
                    notice(hero, "无法读取鼠标位置。")
                end
            end
        end
    end)
    jass.TriggerAddAction(receive, function()
        local state = by_owner[sync.get_sync_player()]
        local ticket, x, y = (sync.get_sync_data() or ""):match("^(%d+)|(-?%d+)|(-?%d+)$")
        if not state or not ticket or state.pending ~= tonumber(ticket) then return end
        state.pending = nil
        if jass.GetUnitState(state.hero, jass.UNIT_STATE_LIFE) > 0.405 then
            dash(state, tonumber(x), tonumber(y), bounds, scope)
        end
    end)
end

JiuDou.publish("gameplay.skill.mobility", module)
return module
