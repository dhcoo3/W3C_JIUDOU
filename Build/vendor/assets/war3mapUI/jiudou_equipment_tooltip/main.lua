--- 装备 Tooltip UIKit。
--- 只负责 Tooltip 面板和动态文本；装备数据与物品栏监听由外部业务层负责。

local ui = UIKit("jiudou_equipment_tooltip")
local view = nil

local FONT_SIZE = 9
local DEFAULT_WIDTH = 0.220
local DEFAULT_HEIGHT = 0.055
local PADDING_LEFT = 0.010
local PADDING_RIGHT = 0.010
local PADDING_TOP = 0.010
local PADDING_BOTTOM = 0.010

local function strip_color_codes(value)
    local text = tostring(value or "")
    text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = string.gsub(text, "|r", "")
    return text
end

local function visible_width(value)
    return vistring.width(strip_color_codes(value), FONT_SIZE)
end

local function split_plain_line(line, max_width)
    local result = {}
    local text = tostring(line or "")
    local total = mbstring.len(text)
    if total <= 0 then
        table.insert(result, "")
        return result
    end

    local start = 1
    while start <= total do
        local best = 1
        local remaining = total - start + 1
        for count = 1, remaining do
            local candidate = mbstring.sub(text, start, start + count - 1)
            if visible_width(candidate) > max_width then
                break
            end
            best = count
        end
        table.insert(result, mbstring.sub(text, start, start + best - 1))
        start = start + best
    end
    return result
end

local function split_colored_line(line, max_width)
    local text = tostring(line or "")
    local prefix = string.match(text, "^|c%x%x%x%x%x%x%x%x") or ""
    local suffix = string.match(text, "|r$") and "|r" or ""
    local body_start = #prefix + 1
    local body_end = #text - #suffix
    local body = string.sub(text, body_start, body_end)
    local chunks = split_plain_line(body, max_width)
    local result = {}
    for _, chunk in ipairs(chunks) do
        if prefix ~= "" then
            table.insert(result, prefix .. chunk .. "|r")
        else
            table.insert(result, chunk)
        end
    end
    return result
end

local function wrap_text(value, max_width)
    local result = {}
    local text = tostring(value or "")
    text = string.gsub(text, "\r\n", "\n")
    text = string.gsub(text, "\r", "\n")
    for line in string.gmatch(text .. "\n", "(.-)\n") do
        local chunks = split_colored_line(line, max_width)
        for _, chunk in ipairs(chunks) do
            table.insert(result, chunk)
        end
    end
    if #result == 0 then
        table.insert(result, "")
    end
    return result
end

local function ensure_view()
    if view ~= nil then
        return view
    end
    view = {}
    view.root = UIBackdrop("jiudou_equipment_tooltip:root", UIGame, {
            _fdfName = "LK_BACKDROP_TOOLTIP",
        })
        :size(DEFAULT_WIDTH, DEFAULT_HEIGHT)
        :relation(UI_ALIGN_LEFT_TOP, UIGame, UI_ALIGN_LEFT_TOP, 0.020, -0.060)
    view.text = UIText("jiudou_equipment_tooltip:text", view.root)
        :size(DEFAULT_WIDTH - PADDING_LEFT - PADDING_RIGHT, DEFAULT_HEIGHT - PADDING_TOP - PADDING_BOTTOM)
        :relation(UI_ALIGN_LEFT_TOP, view.root, UI_ALIGN_LEFT_TOP, PADDING_LEFT, -PADDING_TOP)
        :fontSize(FONT_SIZE)
        :textAlign(TEXT_ALIGN_LEFT)

    view.root:show(false)
    view.panel_width = DEFAULT_WIDTH
    view.panel_height = DEFAULT_HEIGHT
    return view
end

--- 使用原生 Tooltip 的几何信息定位面板。
---@param x number 屏幕左下角原点的 X 坐标
---@param y number 屏幕左下角原点的 Y 坐标
---@param width number|nil 面板宽度
---@param height number|nil 原生 Tooltip 高度
function ui:set_native_geometry(x, y, width, height)
    local current = ensure_view()
    local panel_width = tonumber(width)
    if panel_width == nil or panel_width <= 0 or panel_width > 0.800 then
        panel_width = DEFAULT_WIDTH
    end
    local panel_x = math.max(0.0, math.min(0.800 - panel_width, tonumber(x) or 0.570))
    local panel_y = math.max(0.0, math.min(0.600, tonumber(y) or 0.190))
    local native_height = tonumber(height)
    if native_height == nil or native_height <= 0 then
        native_height = DEFAULT_HEIGHT
    end
    current.panel_width = panel_width
    current.native_height = native_height
    current.root:size(panel_width, current.panel_height or native_height)
    current.text:size(
        math.max(0.020, panel_width - PADDING_LEFT - PADDING_RIGHT),
        math.max(0.020, (current.panel_height or native_height) - PADDING_TOP - PADDING_BOTTOM)
    )
    current.root:relation(UI_ALIGN_LEFT_TOP, UIGame, UI_ALIGN_LEFT_TOP, panel_x, panel_y - 0.600)
end

function ui:set_text(value)
    local current = ensure_view()
    local content_width = math.max(0.020, (current.panel_width or DEFAULT_WIDTH) - PADDING_LEFT - PADDING_RIGHT)
    local lines = wrap_text(value, content_width)
    local text = table.concat(lines, "|n")
    local content_height = PADDING_TOP + PADDING_BOTTOM + vistring.height(#lines, FONT_SIZE)
    local panel_height = math.max(
        DEFAULT_HEIGHT,
        current.native_height or DEFAULT_HEIGHT,
        content_height
    )
    panel_height = math.min(0.580, panel_height)
    current.panel_height = panel_height
    current.root:size(current.panel_width or DEFAULT_WIDTH, panel_height)
    current.text:size(
        content_width,
        math.max(0.020, panel_height - PADDING_TOP - PADDING_BOTTOM)
    )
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
