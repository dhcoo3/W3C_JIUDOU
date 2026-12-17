--- 本地界面。选择和取消留在客户端，确认交给突袭同步入口。
local jass = J.Common
local module = {}
local prefix = "jiudou_rogue_reward:raid_"
local view
local timer, session

local function button(name, parent, anchor, x, y, width, click)
    local item = UIButton(prefix .. name, parent, {_highlightFdfName=false, _hasBorder = false, _hasMark = false})
        :size(width, 0.025):relation(UI_ALIGN_CENTER, parent, anchor, x, y)
        :texture("UI\\JiuDou\\chip.blp"):fontSize(10)
    item:onEvent(eventKind.uiLeftClick, click)
    return item
end

local function make_view()
    local ui = {choices = {}}
    ui.toggle = button("toggle", UIGame, UI_ALIGN_LEFT_BOTTOM, 0.619, 0.180, 0.068, function()
        if session and ui.state and ui.state.canToggle then
            session.send("toggle", ui.state.revision, ui.state.enabled and 0 or 1)
        end
    end):show(false)
    UIKit("jiudou_combat"):shortcut(ui.toggle,"raid")
    ui.hint=UIText(prefix.."hint",ui.toggle):size(0.076,0.016):fontSize(9)
        :relation(UI_ALIGN_BOTTOM,ui.toggle,UI_ALIGN_TOP,0,0):show(false)
    ui.toggle:onEvent(eventKind.uiEnter,"wave",function() ui.hint:show(true) end)
    ui.toggle:onEvent(eventKind.uiLeave,"wave",function() ui.hint:show(false) end)
    ui.box = UIBackdrop(prefix .. "panel", UIGame):texture("UI\\JiuDou\\body.blp")
        :size(0.264, 0.174):relation(UI_ALIGN_CENTER, UIGame, UI_ALIGN_LEFT_BOTTOM, 0.664, 0.290)
        :show(false)
    ui.title = UIText(prefix .. "title", ui.box):size(0.258, 0.023):fontSize(11)
        :relation(UI_ALIGN_CENTER, ui.box, UI_ALIGN_CENTER, 0, 0.067)
    for i = 1, 6 do
        local x = i % 2 == 1 and -0.067 or 0.067
        local y = 0.036 - math.floor((i - 1) / 2) * 0.029
        ui.choices[i] = button("slot" .. i, ui.box, UI_ALIGN_CENTER, x, y, 0.128, function()
            local choice = ui.state and ui.state.choices and ui.state.choices[i]
            if choice and not ui.pending then
                ui.selection = {slot = i - 1, uid = choice.uid, name = choice.name}
            end
        end)
    end
    ui.confirm = button("confirm", ui.box, UI_ALIGN_CENTER, -0.067, -0.060, 0.128, function()
        local selected = ui.selection
        if session and ui.state and selected and not ui.pending then
            ui.pending = session.send("absorb", ui.state.request, selected.slot, selected.uid)
        end
    end):text("确认吞噬")
    ui.cancel = button("cancel", ui.box, UI_ALIGN_CENTER, 0.067, -0.060, 0.128, function()
        if ui.state and not ui.pending then
            ui.dismissed = ui.state.request
            ui.selection = nil
            ui.box:show(false)
        end
    end):text("取消")
    return ui
end

local function update(current)
    local ui = view
    local state = current.read(current.id)
    local shown = state and state.canToggle ~= nil
    UIKit("jiudou_combat"):sidebar(ui.toggle,shown == true)
    ui.state = state
    if shown then
        local label = state.complete and "已通关"
            or (state.enabled and "|cff8ce2aa开启|r" or "关闭")
        ui.toggle:paint_entry(state.enabled,nil,not state.enabled)
        ui.hint:text(string.format("突袭 %s  %d/50", label, state.wave))
    end
    local request = state and state.request
    if request ~= ui.request then
        ui.selection, ui.pending, ui.request = nil, false, request
    end
    local choosing = request ~= nil and request ~= ui.dismissed
    ui.box:show(choosing)
    if not choosing then return end
    for index, choice in ipairs(ui.choices) do
        local data = state.choices[index]
        local color = ui.selection and ui.selection.slot == index - 1 and "|cffffd271" or ""
        choice:text(data and color .. index .. "  " .. data.name .. (color ~= "" and "|r" or "") or index .. "  —")
    end
    ui.title:text(ui.selection and "吞噬「" .. ui.selection.name .. "」" or "选择要吞噬的装备")
    ui.confirm:show(ui.selection ~= nil and not ui.pending)
end

function module.start(read, send)
    if type(async) ~= "table" or type(async.loc) ~= "function" then return end
    local current = {read = read, send = send, id = jass.GetPlayerId(jass.GetLocalPlayer())}
    session = current
    -- UIButton 的鼠标命中区域必须在同步环境注册。
    view = view or make_view()
    async.loc(function()
        if session ~= current then return end
        view.dismissed, view.selection, view.request, view.pending = nil, nil, nil, false
        update(current)
        timer = async.setInterval(6, function()
            if session == current then update(current) end
        end)
    end)
end

function module.stop()
    session = nil
    if timer then class.destroy(timer) end
    timer = nil
    if view then
        UIKit("jiudou_combat"):sidebar(view.toggle,false)
        view.box:show(false)
        view.state = nil
    end
end

JiuDou.publish("gameplay.raid.panel", module)
return module
