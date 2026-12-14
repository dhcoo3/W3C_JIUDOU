--- 特殊怪计数 UIKit。
--- 套件不计算数量，只显示外部传入的文本。

local ui = UIKit("jiudou_special_count")
local root, text

local function ensure_text()
    if text ~= nil then
        return text
    end
    root = UIBackdrop("jiudou_special_count:frame", UIGame):texture("UI\\JiuDou\\row.blp")
        :size(0.088, 0.023)
        :relation(UI_ALIGN_RIGHT_TOP, UIGame, UI_ALIGN_RIGHT_TOP, -0.006, -0.035)
    text = UIText("jiudou_special_count:text", root)
        :relation(UI_ALIGN_CENTER, root, UI_ALIGN_CENTER, 0, 0)
        :fontSize(10)
        :textAlign(TEXT_ALIGN_CENTER)
    return text
end

function ui:show()
    ensure_text()
    root:show(true)
    return true
end

function ui:hide()
    if root ~= nil then
        root:show(false)
    end
end

function ui:set_text(value)
    ensure_text():text(value or "")
end

function ui:is_visible()
    return root ~= nil and root:isShow()
end
