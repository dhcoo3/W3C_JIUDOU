--- 英雄属性 Tooltip UIKit。
--- 只负责 Tooltip 面板结构和文本显示；原生属性控件的查找由业务适配层负责。

local ui = UIKit("jiudou_hero_attribute_tooltip")
local view = nil

local function ensure_view()
    if view ~= nil then
        return view
    end
    view = {}
    view.root = UIBackdrop("jiudou_hero_attribute_tooltip:root", UIGame)
        :adaptive(true):size(0.306, 0.320)
        :relation(UI_ALIGN_CENTER, UIGame, UI_ALIGN_CENTER, 0.0, 0.0)
        :texture("panel")
    view.text = UIText("jiudou_hero_attribute_tooltip:text", view.root)
        :size(0.256, 0.270)
        :relation(UI_ALIGN_CENTER, view.root, UI_ALIGN_CENTER, 0.0, 0.0)
        :fontSize(10)
        :textAlign(TEXT_ALIGN_LEFT)
    view.root:show(false)
    return view
end

function ui:set_text(value, height)
    local current = ensure_view()
    local text = tostring(value or ""):gsub("\r?\n", "|n")
    local lines = 1
    for _ in string.gmatch(text, "|n") do
        lines = lines + 1
    end
    local panel_height = math.max(0.120, math.min(0.480, tonumber(height) or (0.040 + lines * 0.020)))
    current.root:size(0.306, panel_height)
    current.text:size(0.256, math.max(0.020, panel_height - 0.050))
    current.text:text(text)
end

function ui:show()
    ensure_view().root:show(true)
    return true
end

function ui:hide()
    if view ~= nil then
        view.root:show(false)
    end
end

function ui:is_visible()
    return view ~= nil and view.root:isShow()
end