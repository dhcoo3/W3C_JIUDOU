--- 叠在原生瞄准上的本地轨迹。施法目标、走位、耗蓝和冷却由原生命令处理。
local jass, core = J.Common, JiuDou.core
local frame = JiuDou.module("platform.frame")
local field = JiuDou.module("gameplay.adventure.field")
local houyi = JiuDou.module("gameplay.rogue.skills.houyi")
local mozi = JiuDou.module("gameplay.rogue.skills.mozi")
local arthas = JiuDou.module("gameplay.rogue.skills.arthas")
local trio = JiuDou.module("gameplay.rogue.skills.trio")
local hud = UIKit("jiudou_hud_bottom")
local module = {}
local quote_key = "jiudou.skill.aim"
local stroke_model = "war3mapModel\\jd_aim_edge.mdx"
local stroke_length, ground_offset = 128, 9
local side_segments, circle_segments, max_lanes = 5, 48, 6
local lane_segments = 2 * (side_segments + 1)
local active, hooked
local spells = {
    A0N1 = {code="A0N1", slot=8, key=81, lines=function(...) return houyi.q_aim(...) end,
        strokes=max_lanes*lane_segments},
    A0M4 = {code="A0M4", slot=11, key=82, lines=function(...) return mozi.r_aim(...) end,
        crossing=true, strokes=2*lane_segments+circle_segments},
    A0E2 = {code="A0E2", slot=9, key=87, radius=function(hero) return arthas.w_aim_radius(hero) end,
        strokes=circle_segments},
    A0Z4 = {code="A0Z4", slot=11, radius=function(hero) return trio.nezha_r_aim_radius(hero) end,
        strokes=circle_segments},
}

local function hide_effect(s, mark)
    if not mark.visible then return end
    if s.api.DzSetEffectVisible then s.api.DzSetEffectVisible(mark.handle, false)
    else
        s.api.DzSetEffectVertexAlpha(mark.handle, 0)
        mark.alpha = 0
    end
    mark.visible = false
end

local function trim(s, count)
    for i = count+1, s.visible do hide_effect(s, s.strokes[i]) end
    s.visible = count
end

local function stroke(s, index, ax, ay, bx, by, alpha)
    local mark = s.strokes[index]
    local api, handle = s.api, mark.handle
    if mark.ax ~= ax or mark.ay ~= ay or mark.bx ~= bx or mark.by ~= by then
        local az, bz = japi.Z(ax, ay), japi.Z(bx, by)
        local dx, dy, rise = bx-ax, by-ay, bz-az
        local distance = math.sqrt(dx*dx+dy*dy)
        local length = math.sqrt(distance*distance+rise*rise)
        api.EXEffectMatReset(handle)
        api.EXEffectMatScale(handle, (length+2)/stroke_length, 1, 1)
        if rise ~= 0 then api.EXEffectMatRotateY(handle, -math.deg(math.atan(rise, distance))) end
        local angle = math.deg(math.atan(dy, dx))
        if angle ~= 0 then api.EXEffectMatRotateZ(handle, angle) end
        api.DzSetEffectPos(handle, (ax+bx)/2, (ay+by)/2, (az+bz)/2 + ground_offset)
        mark.ax, mark.ay, mark.bx, mark.by = ax, ay, bx, by
    end
    if mark.alpha ~= alpha then
        api.DzSetEffectVertexAlpha(handle, alpha)
        mark.alpha = alpha
    end
    if not mark.visible then
        if api.DzSetEffectVisible then api.DzSetEffectVisible(handle, true) end
        mark.visible = true
    end
    return index+1
end

local function circle(s, index, x, y, radius, alpha)
    if not radius or radius <= 0 then return index end
    local ax, ay = x+radius, y
    for i = 1, circle_segments do
        local angle = i*2*math.pi/circle_segments
        local bx, by = x+radius*math.cos(angle), y+radius*math.sin(angle)
        index = stroke(s, index, ax, ay, bx, by, alpha)
        ax, ay = bx, by
    end
    return index
end

local function lane(s, index, line, alpha)
    local dx, dy = line.toX-line.x, line.toY-line.y
    local distance = math.sqrt(dx*dx+dy*dy)
    if distance <= 1 or line.radius <= 0 then return index end
    local nx, ny = -dy*line.radius/distance, dx*line.radius/distance
    for side = -1, 1, 2 do
        local x, y = line.x+nx*side, line.y+ny*side
        for part = 0, side_segments-1 do
            local a, b = part/side_segments, (part+1)/side_segments
            index = stroke(s, index, x+dx*a, y+dy*a, x+dx*b, y+dy*b, alpha)
        end
    end
    index = stroke(s, index, line.x-nx, line.y-ny, line.x+nx, line.y+ny, alpha)
    return stroke(s, index, line.toX-nx, line.toY-ny, line.toX+nx, line.toY+ny, alpha)
end

local function render(s)
    -- 1.27 的原生 UI 命中也可能包含鼠标下的单位提示，仍要预览该地面落点。
    local rx, ry = japi.MouseRX(), japi.MouseRY()
    if not rx or not ry or not japi.InWindow(rx, ry) or ry <= .15 or ry >= .575 then return trim(s, 0) end
    local x, y = frame.mouse_terrain_position()
    if not x or not y then return trim(s, 0) end
    local level = jass.GetUnitAbilityLevel(s.hero, s.id)
    if level < 1 then return trim(s, 0) end
    local range = JiuDou.config.abilities[s.spell.code].Rng
    range = type(range) == "table" and range[level] or range
    local out_of_range = (x - jass.GetUnitX(s.hero))^2 + (y - jass.GetUnitY(s.hero))^2 > range^2
    local alpha, index = out_of_range and 100 or 221, 1
    if s.spell.radius then
        index = circle(s, index, x, y, s.spell.radius(s.hero), alpha)
    else
        local lines = s.spell.lines(s.hero, x, y, level)
        for _, line in ipairs(lines) do index = lane(s, index, line, alpha) end
        if s.spell.crossing and #lines == 2 then
            index = circle(s, index, x, y, lines[1].radius, alpha)
        end
    end
    trim(s, index-1)
end

local function equipped(s, slot)
    local copy = JiuDou.gameplay.skill and JiuDou.gameplay.skill.copy
    local code = copy and copy.slot(s.hero, slot - 7)
    return spells[code or s.abilities[slot - 7]]
end

local function eligible(s)
    return s.spell and equipped(s,s.spell.slot) == s.spell
        and field.alive(s.hero) and frame.single_selection(s.hero, s.player)
        and jass.GetUnitAbilityLevel(s.hero, s.id) > 0
end

local function targeting(s)
    if not s.cancel then return false end
    local _, order = frame.command_binding(s.cancel)
    -- 851979 是选目标的取消，851975 是技能学习的取消。
    return order == 851979
end

local function end_quote()
    cursor.quoteOver(quote_key)
end

local function consider(s, spell)
    if not spell or not spell.key then return end
    if s.spell ~= spell then end_quote() end
    s.spell, s.id = spell, J.C2I(spell.code)
    if eligible(s) then s.pending = 4 end
end

local function on_native_target()
    local s = active
    if not s or not s.hero then return end
    local id = s.api.DzGetOnTargetAbilId()
    async.loc(function()
        if active ~= s then return end
        for slot = 8, 11 do
            local spell = equipped(s,slot)
            if spell and spell.key and id == J.C2I(spell.code) then
                consider(s,spell)
                return
            end
        end
        s.pending = nil
        end_quote()
    end)
end

local function effect(scope, api, model)
    local handle = jass.AddSpecialEffect(model, 0, 0)
    if not handle or handle == 0 then return end
    core.resource.effect(scope, handle)
    if api.DzSetEffectVisible then api.DzSetEffectVisible(handle, false)
    else api.DzSetEffectVertexAlpha(handle, 0) end
    return {handle=handle, visible=false}
end

local function start(data)
    local api = JiuDou.runtime.japi
    if not api.DzSetEffectPos or not api.DzSetEffectVertexAlpha
        or not api.EXEffectMatReset or not api.EXEffectMatRotateY or not api.EXEffectMatRotateZ
        or not api.EXEffectMatScale then return end
    local s = {api=api, strokes={}, visible=0, player=jass.GetLocalPlayer()}
    local needed, player_id = 0, jass.GetPlayerId(s.player)
    local slots = {[8]=81,[9]=87,[11]=82}
    for _, result in ipairs(data.hero_results) do
        for _,code in ipairs(result.hero.abilities or {}) do
            local spell = spells[code]
            if spell then needed = math.max(needed, spell.strokes) end
        end
        if result.playerId == player_id then s.abilities, s.hero = result.hero.abilities, result.unit end
    end
    if needed == 0 then return end
    local scope = core.lifecycle.acquire("skill.aim_preview", function()
        if active == s then active = nil end
        async.loc(function()
            class.destroy(s.sampler)
            if s.hero then
                for _,key in pairs(slots) do keyboard.onPress(key, quote_key, nil) end
                mouse.onLeftClick(quote_key, nil)
                mouse.onLeftRelease(quote_key, nil)
            end
            if not active then end_quote() end
        end)
    end)
    if not scope then return end
    -- 所有客户端以相同顺序创建句柄，瞄准期间仅移动、显示或隐藏本机特效。
    for i = 1, needed do
        s.strokes[i] = effect(scope, api, stroke_model)
        if not s.strokes[i] then return end
    end
    s.cancel = frame.get_command_bar_button(2, 3)
    active = s
    if not hooked and api.DzRegisterOnTargetLocal and api.DzGetOnTargetAbilId then
        api.DzRegisterOnTargetLocal(on_native_target)
        hooked = true
    end
    if not s.hero then return end
    async.loc(function()
        if active ~= s then return end
        local target_age = 0
        local function consider_slot(slot)
            -- 异步输入可能紧跟在引擎换页后才送达。已持续的其他技能瞄准不接受新候选。
            if active == s and target_age <= 1 then consider(s,equipped(s,slot)) end
        end
        local function consider_button(evt)
            for slot in pairs(slots) do
                if hud:is_over_command(slot, evt.rx, evt.ry) then consider_slot(slot) return end
            end
        end
        for slot,key in pairs(slots) do keyboard.onPress(key, quote_key, function() consider_slot(slot) end) end
        mouse.onLeftClick(quote_key, consider_button)
        mouse.onLeftRelease(quote_key, consider_button)
        s.sampler = async.setInterval(2, function()
            if active ~= s then return end
            local selecting = targeting(s)
            target_age = selecting and math.min(2,target_age+1) or 0
            if s.pending then
                if selecting then
                    s.pending = nil
                    if not s.aiming then cursor.quote(quote_key) end
                else
                    s.pending = s.pending > 1 and s.pending - 1 or nil
                end
            end
            if s.aiming then
                if selecting and eligible(s) then render(s) else end_quote() end
                return
            end
            local spell = equipped(s,11)
            if spell == spells.A0Z4 and not selecting and s.cancel
                and hud:is_over_command(11, japi.MouseRX(), japi.MouseRY())
                and frame.command_binding(s.cancel) == J.C2I(spell.code)
                and frame.single_selection(s.hero,s.player) and field.alive(s.hero) then
                local radius = spell.radius(s.hero)
                if radius then trim(s,circle(s,1,jass.GetUnitX(s.hero),jass.GetUnitY(s.hero),radius,221)-1) end
            else
                trim(s,0)
            end
        end)
    end)
end

cursor.setQuote(quote_key,{
    start=function()
        local s = active
        if not s or not eligible(s) then return false end
        s.aiming = true
    end,
    refresh=function()
        if active and active.aiming and targeting(active) and eligible(active) then render(active) end
    end,
    over=function()
        local s = active
        if not s then return end
        s.aiming = false
        trim(s, 0)
    end,
})

function module.is_visible()
    return active ~= nil and active.visible > 0
end

function module.is_aiming()
    return active and active.aiming or false
end

core.events.on("game.running", start)
JiuDou.publish("gameplay.skill.aim_preview", module)
return module
