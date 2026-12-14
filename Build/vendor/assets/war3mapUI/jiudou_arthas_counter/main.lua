--- 阿尔萨斯技能计数 UIKit。
--- 套件只显示外部传入的堆叠文本，不查找技能或英雄数据。

local ui = UIKit("jiudou_arthas_counter")
local root, text

local function ensure_text()
    if text ~= nil then
        return text
    end
    root = UIBackdrop("jiudou_arthas_counter:frame", UIGame):texture("UI\\JiuDou\\chip.blp")
        :size(0.036, 0.017)
        :relation(UI_ALIGN_RIGHT_BOTTOM, UIGame, UI_ALIGN_RIGHT_BOTTOM, -0.155, 0.082)
    text = UIText("jiudou_arthas_counter:text", root)
        :relation(UI_ALIGN_CENTER, root, UI_ALIGN_CENTER, 0, 0)
        :fontSize(9)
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