--- 使用客户端 ResourceBar.fdf 的原生食物槽锚点，显示本地玩家的同步杀敌数。
local frame = JiuDou.module("platform.frame")
local rewards = JiuDou.module("gameplay.gold.monster_rewards")
local module = {}
local scope, supply, button, value, tip, background
local local_id, hover_timer
local hovering = false
-- ResourceBar.fdf：资源栏右上对齐，宽 0.33828125，食物槽距左沿 0.17265625。
local SLOT_LEFT = 0.8 - 0.33828125 + 0.17265625
local SLOT_WIDTH = 0.074

local function update_hover()
    if not tip then return end
    local x, y = japi.MouseRX(), japi.MouseRY()
    local inside = x ~= nil and y ~= nil and x >= SLOT_LEFT and x <= SLOT_LEFT + SLOT_WIDTH
        and y >= 0.5782 and y <= 0.6
    if inside == hovering then return end
    hovering = inside
    if inside then frame.suspend_native_tooltip(module) else frame.release_native_tooltip(module) end
    frame.set_visible(tip, inside)
end

local function install()
    if value then return end
    supply = frame.find_by_name("ResourceBarSupplyText", 0)
    local bar = frame.find_by_name("ResourceBarFrame", 0)
    if not supply or not bar then return end
    local root = frame.get_game_ui()
    button = frame.create("BUTTON", "JiuDouKillHit", root, "", 0)
    -- 1.27 在资源更新时会重绘原生 FontString；用资源槽内的小底图挡住重绘的数字。
    background = frame.create("BACKDROP", "JiuDouKillBackground", button, "", 0)
    value = frame.create("TEXT", "JiuDouKillValue", button, "", 0)
    tip = frame.create("TEXT", "JiuDouKillTip", root, "", 0)
    if not (button and background and value and tip) then
        frame.destroy(value)
        frame.destroy(background)
        frame.destroy(tip)
        frame.destroy(button)
        button, value, tip, background = nil, nil, nil, nil
        return
    end
    frame.set_size(button, SLOT_WIDTH, 0.019)
    frame.set_point(button, 0, bar, 0, 0.17265, -0.001)
    frame.set_size(background, 0.053, 0.014)
    frame.set_point(background, 5, button, 5, 0.001, 0)
    frame.set_texture(background, "UI\\JiuDou\\body.blp")
    frame.set_point(value, 5, button, 5, 0, 0)
    frame.set_point(tip, 2, button, 8, 0, -0.003)
    frame.set_text(tip, "|cffffd271杀敌|r")
    frame.set_visible(tip, false)
    -- 原生资源栏截获鼠标焦点。使用本地渲染坐标识别图标和数字上的悬停。
    frame.set_text(value, tostring(rewards.kills(local_id)))
    frame.set_alpha(supply, 0)
end

function module.start()
    if scope then return end
    local_id = J.Common.GetPlayerId(J.Common.GetLocalPlayer())
    local core = JiuDou.core
    scope = core.lifecycle.acquire("hud.kill_counter", function()
        if hover_timer then class.destroy(hover_timer) end
        hover_timer, hovering = nil, false
        frame.release_native_tooltip(module)
        if supply then frame.set_alpha(supply, 255) end
        frame.destroy(tip)
        frame.destroy(value)
        frame.destroy(background)
        frame.destroy(button)
        supply, button, value, tip, background, scope = nil, nil, nil, nil, nil, nil
    end)
    local token = core.events.on("economy.kills_changed", function(info)
        if value and info.playerId == local_id then frame.set_text(value, tostring(info.kills)) end
    end)
    scope:own(function() core.events.off(token) end)
    install()
    local active_scope = scope
    async.loc(function()
        if scope == active_scope then hover_timer = async.setInterval(3, update_hover) end
    end)
    -- 客户端重建资源栏时，原生文字可能稍后才出现。
    core.timer.after(1, install, scope)
    core.timer.after(3, install, scope)
end

JiuDou.publish("gameplay.hud.kill_counter", module)
return module
