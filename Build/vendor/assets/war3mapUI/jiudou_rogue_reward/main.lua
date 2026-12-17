--- 肉鸽奖励 UIKit。
--- 只负责界面结构、静态皮肤和公开控件方法，不保存奖励业务数据。

local ui = UIKit("jiudou_rogue_reward")

local VIEW_KIT = "jiudou_rogue_reward"
local CARD_COUNT = 3
local view = nil

local combat = UIKit("jiudou_combat")
local palette = combat.colors
local TEXT_GOLD, TEXT_CYAN = palette.gold, palette.cyan
local TEXT_MUTED, TEXT_DISABLED, TEXT_WARNING = palette.muted, palette.disabled, palette.warning

local function key(name)
    return VIEW_KIT .. ":" .. name
end

local function place(control, parent, width, height, offset_x, offset_y)
    control:adaptive(true):size(width, height)
        :relation(UI_ALIGN_CENTER, parent, UI_ALIGN_CENTER, offset_x, offset_y)
    return control
end

local function set_text(control, value, color)
    if control == nil then
        return
    end
    control._kitText = tostring(value or "")
    local text = control._kitText
    if color ~= nil then
        text = string.format("|cff%s%s|r", color, text)
    end
    control:text(text)
end

local function backdrop(name, parent, width, height, offset_x, offset_y, texture)
    local control = UIBackdrop(key(name), parent)
    place(control, parent, width, height, offset_x, offset_y)
    if texture ~= nil then
        control:texture(texture)
    end
    return control
end

local function text(name, parent, width, height, offset_x, offset_y)
    return place(
        UIText(key(name), parent),
        parent,
        width,
        height,
        offset_x,
        offset_y
    )
end

local function invoke(name, ...)
    local callbacks = view and view.callbacks
    local callback = callbacks and callbacks[name]
    if type(callback) == "function" then
        callback(...)
    end
end

local function button(name, parent, width, height, offset_x, offset_y, callback, event_key)
    local control = place(
        UIButton(key(name), parent, {
            _highlightFdfName = false,
            _hasBorder = false,
            _hasMark = false,
        }),
        parent,
        width,
        height,
        offset_x,
        offset_y
    )
    control:onEvent(eventKind.uiLeftClick, event_key or VIEW_KIT, callback)
    return control
end

-- 右侧选择，不遮英雄、左侧路线与底部指令。收起只改变本机显示，倒计时继续。
local function create_card(index)
    local y = 0.066 - (index - 1) * 0.071
    local id = "card" .. index .. ":"
    local parent = view.root
    local card = {
        normal = backdrop(id.."normal", parent, 0.275, 0.065, 0, y, "card-normal"),
        selected = backdrop(id.."selected", parent, 0.275, 0.065, 0, y, "card-selected"),
        iconFrame = backdrop(id.."iconFrame", parent, 0.046, 0.046, -0.108, y, "icon-frame"),
        icon = backdrop(id.."icon", parent, 0.037, 0.037, -0.108, y),
        name = text(id.."name", parent, 0.092, 0.017, -0.029, y+0.014)
            :textAlign(TEXT_ALIGN_LEFT):fontSize(11),
        type = text(id.."type", parent, 0.043, 0.016, 0.044, y+0.014):fontSize(9),
        level = text(id.."level", parent, 0.058, 0.016, 0.096, y+0.014)
            :textAlign(TEXT_ALIGN_RIGHT):fontSize(9),
        description = text(id.."description", parent, 0.200, 0.031, 0.025, y-0.010)
            :textAlign(TEXT_ALIGN_LEFT):fontSize(10),
    }
    card.button = button(id.."button", parent, 0.275, 0.065, 0, y,
        function() invoke("onSelected", index) end, VIEW_KIT .. ":card" .. index)
    card.selected:show(false)
    return card
end

local function present()
    local visible = view.offered and not view.covered
    combat:reserve_score_space(visible and not view.minimized)
    combat:sidebar(view.root, visible and not view.minimized)
    view.pending:show(visible and view.minimized)
end

local function create_view(callbacks)
    view = {callbacks = callbacks or {}, cards = {}, offered = false, minimized = false}
    local root = UIBackdrop(key("root"), UIGame)
        :adaptive(true):texture("panel"):size(0.294, 0.325):relation(UI_ALIGN_RIGHT_TOP, UIGame, UI_ALIGN_RIGHT_TOP, -0.009, -0.061)
    view.root = root
    backdrop("hero:frame", root, 0.044, 0.044, -0.115, 0.131, "icon-frame")
    view.heroPortrait = backdrop("hero:portrait", root, 0.036, 0.036, -0.115, 0.131)
    view.title = text("title", root, 0.069, 0.019, -0.052, 0.140):fontSize(12):textAlign(TEXT_ALIGN_LEFT)
    view.subtitle = text("subtitle", root, 0.052, 0.017, 0.014, 0.140):fontSize(9)
    view.heroName = text("hero:name", root, 0.066, 0.016, -0.054, 0.118):fontSize(9):textAlign(TEXT_ALIGN_LEFT)
    view.heroLevel = text("hero:level", root, 0.078, 0.016, 0.021, 0.118):fontSize(9):textAlign(TEXT_ALIGN_LEFT)
    backdrop("timer:background", root, 0.066, 0.023, 0.103, 0.141, "timer")
    view.timerText = text("timer:text", root, 0.057, 0.018, 0.103, 0.141):fontSize(11)
    view.minimize = button("minimize", root, 0.054, 0.021, 0.103, 0.117, function()
        view.minimized = true
        present()
    end):texture("UI\\JiuDou\\chip.blp"):fontSize(10):text("收起")
    view.pending = button("pending", UIGame, 0.145, 0.034, 0.30, 0.218, function()
        view.minimized = false
        present()
    end):texture("button-refresh"):fontSize(10):show(false)
    for index = 1, CARD_COUNT do view.cards[index] = create_card(index) end
    local function create_action(name, x, callback)
        view[name.."Background"] = backdrop(name..":background", root, 0.134, 0.036, x, -0.134, "button-"..name)
        view[name.."Text"] = text(name..":text", root, 0.120, 0.020, x, -0.134):fontSize(10)
        view[name.."Button"] = button(name..":button", root, 0.134, 0.036, x, -0.134,
            function() invoke(callback) end, VIEW_KIT .. ":" .. name)
    end
    create_action("refresh", -0.070, "onRefresh")
    create_action("confirm", 0.070, "onConfirm")
    combat:on_meta_cover(VIEW_KIT, function(on)
        view.covered = on
        present()
    end)
    return view
end

local function clear_dynamic()
    set_text(view.title, "", TEXT_GOLD)
    set_text(view.subtitle, "", TEXT_MUTED)
    view.heroPortrait:texture(X_UI_NIL)
    set_text(view.heroName, "", TEXT_GOLD)
    set_text(view.heroLevel, "", TEXT_MUTED)
    set_text(view.timerText, "", TEXT_CYAN)
    for _, card in ipairs(view.cards) do
        card.normal:show(true)
        card.selected:show(false)
        card.icon:texture(X_UI_NIL)
        set_text(card.type, "", TEXT_MUTED)
        set_text(card.name, "", TEXT_GOLD)
        set_text(card.level, "", TEXT_MUTED)
        set_text(card.description, "", TEXT_MUTED)
    end
    set_text(view.refreshText, "", TEXT_GOLD)
    set_text(view.confirmText, "", TEXT_GOLD)
    view.refreshButton:alpha(100)
    view.confirmButton:alpha(100)
    view.refreshButton:onEvent(eventKind.uiLeftClick, VIEW_KIT .. ":refresh", nil)
    view.confirmButton:onEvent(eventKind.uiLeftClick, VIEW_KIT .. ":confirm", nil)
end

function ui:show(options)
    options = type(options) == "table" and options or {}
    if view == nil then
        create_view(options)
    else
        view.callbacks = options
        combat:sidebar(view.root, false)
    end
    clear_dynamic()
    view.offered, view.minimized = true, false
    present()
    return true
end

-- 给物品栏浮窗留出奖励实际占用的空间，收起时不占位。
function ui:reward_left()
    local rect = view and view.root:isShow() and view.root:anchor()
    if rect then return rect[1] - rect[3] * 0.5 end
end

function ui:hide()
    if view ~= nil and view.root ~= nil then
        view.offered = false
        present()
    end
end

function ui:set_title(value)
    set_text(view and view.title, value, TEXT_GOLD)
end

function ui:set_subtitle(value)
    set_text(view and view.subtitle, value, TEXT_MUTED)
end

function ui:set_hero_portrait(path)
    if view ~= nil and type(path) == "string" then
        view.heroPortrait:texture(path)
    end
end

function ui:set_hero_name(value)
    set_text(view and view.heroName, value, TEXT_GOLD)
end

function ui:set_hero_level(value)
    set_text(view and view.heroLevel, value, TEXT_MUTED)
end

function ui:set_card_type(slot, value)
    set_text(view and view.cards[slot] and view.cards[slot].type, value, TEXT_MUTED)
end

function ui:set_card_name(slot, value)
    set_text(view and view.cards[slot] and view.cards[slot].name, value, TEXT_GOLD)
end

function ui:set_card_level(slot, value)
    set_text(view and view.cards[slot] and view.cards[slot].level, value, TEXT_CYAN)
end

function ui:set_card_description(slot, value)
    local card = view and view.cards[slot]
    if card then
        local width = vistring.width(tostring(value or ""), 10)
        card.description:fontSize(width > 0.38 and 8 or (width > 0.20 and 9 or 10))
        set_text(card.description, value, palette.body)
    end
end

function ui:set_card_icon(slot, path)
    local card = view and view.cards[slot]
    if card ~= nil and type(path) == "string" then
        card.icon:texture(path)
    end
end

function ui:set_selected(slot)
    if view == nil then
        return
    end
    for index, card in ipairs(view.cards) do
        local selected = index == slot
        card.selected:show(selected)
        card.normal:show(not selected)
        set_text(card.name, card.name._kitText, selected and TEXT_CYAN or TEXT_GOLD)
    end
end

function ui:set_remaining_seconds(value)
    local display = tostring(value or "")
    if view then view.pending:text("待选强化  |cff" .. TEXT_CYAN .. display .. "|r") end
    local number = tonumber(string.match(display, "^%s*(%d+)"))
    set_text(view and view.timerText, display, number ~= nil and number <= 5 and TEXT_WARNING or TEXT_CYAN)
end

local function set_enabled(button_control, text_control, background, enabled, callback, event_key)
    if button_control == nil then
        return
    end
    enabled = enabled == true
    button_control:onEvent(eventKind.uiLeftClick, event_key, enabled and callback or nil)
    button_control:alpha(enabled and 255 or 100)
    set_text(text_control, text_control._kitText or "", enabled and TEXT_GOLD or TEXT_DISABLED)
    if background ~= nil then
        background:alpha(enabled and 255 or 100)
    end
end

function ui:set_refresh_text(value)
    set_text(view and view.refreshText, value, TEXT_GOLD)
end

function ui:set_confirm_text(value)
    set_text(view and view.confirmText, value, TEXT_GOLD)
end

function ui:set_refresh_enabled(enabled)
    set_enabled(
        view and view.refreshButton,
        view and view.refreshText,
        view and view.refreshBackground,
        enabled,
        function() invoke("onRefresh") end,
        VIEW_KIT .. ":refresh"
    )
end

function ui:set_confirm_enabled(enabled)
    set_enabled(
        view and view.confirmButton,
        view and view.confirmText,
        view and view.confirmBackground,
        enabled,
        function() invoke("onConfirm") end,
        VIEW_KIT .. ":confirm"
    )
end

function ui:get_last_error()
    return ""
end
