--- 英雄属性面板 UIKit。
--- 套件只负责面板结构、静态皮肤和动态文本控件。

local ui = UIKit("jiudou_hero_attributes")
local view = nil

local function invoke(name, ...)
    local callback = view and view.callbacks and view.callbacks[name]
    if type(callback) == "function" then
        callback(...)
    end
end

-- 按数据顺序为主属性、战斗、成长、经济预留位置。面板下沿留出原生指令栏。
local function section(index, x, y, height)
    local key = "jiudou_hero_attributes:group" .. index
    local root = view.root
    local bar = UIBackdrop(key, root):texture("UI\\JiuDou\\row.blp")
        :size(0.171, 0.024):relation(UI_ALIGN_CENTER, root, UI_ALIGN_CENTER, x, y)
    local function column(name, align)
        return UIText(key .. name, root):size(0.158, height)
            :relation(UI_ALIGN_TOP, bar, UI_ALIGN_BOTTOM, 0, -0.004)
            :textAlign(align):fontSize(11)
    end
    return {
        title = UIText(key .. ":title", bar):fontSize(11)
            :relation(UI_ALIGN_CENTER, bar, UI_ALIGN_CENTER, 0, 0),
        labels = column(":labels", TEXT_ALIGN_LEFT),
        values = column(":values", TEXT_ALIGN_RIGHT),
    }
end

local function ensure_view(callbacks)
    if view ~= nil then
        if callbacks ~= nil then
            view.callbacks = callbacks
        end
        return view
    end

    view = {
        callbacks = callbacks or {},
    }
    view.root = UIBackdrop("jiudou_hero_attributes:root", UIGame)
        :adaptive(true):size(0.399, 0.374)
        :relation(UI_ALIGN_CENTER, UIGame, UI_ALIGN_CENTER, 0.0, 0.040)
        :texture("panel")
    view.title = UIText("jiudou_hero_attributes:title", view.root)
        :size(0.230, 0.030)
        :relation(UI_ALIGN_CENTER, view.root, UI_ALIGN_CENTER, 0, 0.156)
        :fontSize(14)
    view.groups = {
        section(1, 0.092, 0.123, 0.051),
        section(2, -0.092, 0.123, 0.246),
        section(3, 0.092, 0.040, 0.038),
        section(4, 0.092, -0.030, 0.111),
    }
    view.button = UIButton("jiudou_hero_attributes:toggle", UIGame, {
        _highlightFdfName = false,
        _hasBorder = false,
        _hasMark = false,
    })
    UIKit("jiudou_combat"):shortcut(view.button, "attributes")
    view.button:onEvent(eventKind.uiLeftClick, "jiudou_hero_attributes:toggle", function()
        invoke("onToggle")
    end)
    view.root:show(false)
    return view
end

function ui:show(options)
    options = type(options) == "table" and options or nil
    ensure_view(options)
    UIKit("jiudou_combat"):open_drawer(view, function() ui:hide() end)
    view.button:texture("UI\\JiuDou\\active.blp")
    view.root:show(true)
    return true
end

function ui:hide()
    if view ~= nil then
        UIKit("jiudou_combat"):release_drawer(view)
        view.button:texture("UI\\JiuDou\\chip.blp")
        view.root:show(false)
    end
end

function ui:is_visible()
    return view ~= nil and view.root:isShow()
end

function ui:set_title(value)
    ensure_view().title:text("|cffF6D48B" .. tostring(value or "") .. "|r")
end

function ui:set_content(value)
    local current = ensure_view()
    local text = tostring(value or "")
    if text == current.content then return end
    current.content = text
    -- 展示层沿用原有空行分组、全角冒号分隔的文本接口，保留数值和成长色标。
    local blocks = {}
    for block in (text:gsub("|n", "\n") .. "\n\n"):gmatch("(.-)\n\n") do
        blocks[#blocks+1] = block
    end
    for index, group in ipairs(current.groups) do
        local title, labels, values, size = nil, {}, {}, 11
        for line in (blocks[index] or ""):gmatch("[^\n]+") do
            if not title then
                title = line
            else
                local label, number = line:match("^(.-)：(.*)$")
                label, number = label or line, number or ""
                local plain = number:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                if index == 4 and label:find("召唤", 1, true) then
                    -- 经济类带多个概率的说明占两行。
                    label, number = label .. "|n ", " |n" .. number
                else
                    plain = label .. "  " .. plain
                end
                while size > 8 and vistring.width(plain, size) > 0.152 do size = size - 1 end
                labels[#labels+1], values[#values+1] = label, number
            end
        end
        group.title:text(title or "")
        group.labels:fontSize(size):text(table.concat(labels, "|n"))
        group.values:fontSize(size):text(table.concat(values, "|n"))
    end
end

function ui:set_button_text(value)
    ensure_view().button:text("|cffF6D48B" .. tostring(value or "") .. "|r")
end

function ui:get_last_error()
    return ""
end
