--- 战斗界面共用文字样式和右侧显示区域。只处理本地可见性，计时与选项仍由玩法层维护。
local ui = UIKit("jiudou_combat")
ui.colors = {
    gold = "F6D48B", cyan = "83E4E7", body = "E4EAE5", muted = "B3C8C1",
    disabled = "91A59F", warning = "FFAD72", active = "99E5B1",
}
local sides, current, view = {}, nil, nil

-- 与原生控制台使用同一套 0.8 × 0.6 坐标，所有两字入口的外框和点击区域一致。
local entries = {
    festival = {0.0285, 0.398},
    seal = {0.0285, 0.370}, archive = {0.0285, 0.342}, relic = {0.0285, 0.314}, event = {0.0285, 0.286},
    growth = {0.0285, 0.258}, domain = {0.0285, 0.230},
    attributes = {0.159, 0.174},
}
function ui:shortcut(button, name)
    local pos = entries[name]
    return button:size(0.045, 0.021):fontSize(10):texture("UI\\JiuDou\\chip.blp")
        :relation(UI_ALIGN_CENTER, UIGame, UI_ALIGN_LEFT_BOTTOM, pos[1], pos[2])
end

-- 抽屉只切换本地显示。换页时立即撤下上一个面板，避免残留可点击的旧选项。
local owner, dismiss
function ui:open_drawer(key, close)
    if owner and owner ~= key then dismiss() end
    owner, dismiss = key, close
end

function ui:release_drawer(key)
    if owner == key then owner, dismiss = nil, nil end
end

function ui:drawer_open()
    return owner ~= nil
end

local bossBar
function ui:bind_boss_bar(bar)
    bossBar = bar
    if bar then bar:show(not UIKit("jiudou_cataclysm"):is_visible()) end
end

function ui:show_boss_bar(visible)
    if bossBar then bossBar:show(visible) end
end

function ui:sidebar(root, visible)
    sides[root] = visible and true or nil
    root:show(visible and current == nil or false)
end

-- 以 |n 和换行符为硬换行。逐个读取 UTF-8 字符，不在颜色标签中断行。
local function wrap(value, width, font)
    local result = {}
    for line in (value:gsub("\r\n?", "\n"):gsub("|n", "\n") .. "\n"):gmatch("(.-)\n") do
        local parts, span, active, i = {}, 0, "", 1
        while i <= #line do
            local token = line:match("^|c%x%x%x%x%x%x%x%x", i) or line:match("^|r", i)
            if token then
                active = token == "|r" and "" or token
            else
                token = line:match("^.[\128-\191]*", i)
                local size = vistring.width(token, font)
                if span > 0 and span + size > width then
                    result[#result+1] = table.concat(parts) .. (active ~= "" and "|r" or "")
                    parts, span = {active}, 0
                end
                span = span + size
            end
            parts[#parts+1] = token
            i = i + #token
        end
        result[#result+1] = table.concat(parts) .. (active ~= "" and "|r" or "")
    end
    return result
end

-- 固定右下角，向上增长，避开指令栏。复用同一组 Frame，快速跨栏时旧悬停不能关闭新提示。
local WIDTH = 0.310
local function prepare()
    if view then return end
    local root = UIBackdrop("jiudou_equipment_tooltip:detail", UIGame):texture("panel")
        :adaptive(true):size(WIDTH, 0.1):relation(UI_ALIGN_RIGHT_BOTTOM, UIGame, UI_ALIGN_RIGHT_BOTTOM, -0.009, 0.177)
        :show(false)
    view = {root = root}
    view.title = UIText("jiudou_combat:title", root):adaptive(true):size(0.222, 0.020)
        :relation(UI_ALIGN_LEFT_TOP, root, UI_ALIGN_LEFT_TOP, 0.013, -0.010)
        :fontSize(12):textAlign(TEXT_ALIGN_LEFT)
    view.tag = UIText("jiudou_combat:tag", root):adaptive(true):size(0.044, 0.020)
        :relation(UI_ALIGN_RIGHT_TOP, root, UI_ALIGN_RIGHT_TOP, -0.013, -0.010)
        :fontSize(9):textAlign(TEXT_ALIGN_RIGHT)
    view.body = UIText("jiudou_combat:body", root):adaptive(true)
        :relation(UI_ALIGN_LEFT_TOP, root, UI_ALIGN_LEFT_TOP, 0.013, -0.034)
        :textAlign(TEXT_ALIGN_LEFT)
    view.notes = UIText("jiudou_combat:notes", root):adaptive(true):textAlign(TEXT_ALIGN_LEFT)
    view.columns = {}
    for i=1,4 do
        view.columns[i] = UIText("jiudou_combat:col" .. i, root):adaptive(true)
            :textAlign(i == 1 and TEXT_ALIGN_LEFT or TEXT_ALIGN_CENTER)
    end
end

local function render(text, tag, layout)
    local title, body = text:gsub("|n", "\n"):match("^([^\n]*)\n*(.*)$")
    local rows = layout and layout.rows
    -- 1.27 的蓝耗和学习条件独立于提示底框，固定在原生命令栏上方。
    -- 原生栏按屏幕宽度拉伸，UIKit 按高度缩放，宽屏下需要反算最小宽度。
    local width = rows and math.max(WIDTH, japi.UIDisAdaptive(0.230)) or WIDTH
    local bottom = rows and 0.150 or 0.177
    view.root:relation(UI_ALIGN_RIGHT_BOTTOM, UIGame, UI_ALIGN_RIGHT_BOTTOM, -0.009, bottom)
    if rows and #rows[1] > #view.columns then layout, rows = nil, nil end
    local intro, notes, font, first, middle, last
    for size = 11, 8, -1 do
        font = size
        intro = wrap(layout and layout.intro or body, width - 0.034, size)
        notes = layout and layout.notes ~= "" and wrap(layout.notes, width - 0.034, size) or {}
        first = vistring.height(#intro, size) + 0.005
        middle = rows and vistring.height(#rows, size) + 0.008 or 0
        last = #notes > 0 and vistring.height(#notes, size) + 0.005 or 0
        if first + middle + last <= 0.335 then break end
    end
    view.root:size(width, math.min(0.335, first + middle + last) + 0.046)
    view.title:text("|cff" .. ui.colors.gold .. title .. "|r")
    view.tag:text("|cff" .. ui.colors.cyan .. tag .. "|r")
    view.body:size(width - 0.026, first):fontSize(font):text("|cff" .. ui.colors.body .. table.concat(intro, "|n") .. "|r")
    for index, column in ipairs(view.columns) do
        local visible = rows and index <= #rows[1]
        column:show(not not visible)
        if visible then
            local values = {}
            for _, row in ipairs(rows) do values[#values+1] = row[index] end
            local w = (width - 0.026 - 0.080) / (#rows[1] - 1)
            local x = index == 1 and 0 or 0.080 + (index-2) * w
            column:size(index == 1 and 0.080 or w, middle)
                :relation(UI_ALIGN_LEFT_TOP, view.root, UI_ALIGN_LEFT_TOP, 0.013+x, -0.034-first)
                :fontSize(font):text(table.concat(values, "|n"))
        end
    end
    view.notes:show(last > 0)
    if last > 0 then
        view.notes:size(width - 0.026, last):fontSize(font)
            :relation(UI_ALIGN_LEFT_TOP, view.root, UI_ALIGN_LEFT_TOP, 0.013, -0.034-first-middle)
            :text(table.concat(notes, "|n"))
    end
end

function ui:bind_tip(kit, tag)
    local text, layout = "", nil
    function kit:prepare() prepare() end
    function kit:set_text(value, data)
        text, layout = tostring(value or ""), data
        if current == kit then render(text, tag, layout) end
    end
    function kit:show()
        prepare()
        if current ~= kit then
            current = kit
            for side in pairs(sides) do side:show(false) end
            render(text, tag, layout)
        end
        view.root:show(true)
        return true
    end
    function kit:hide()
        if current ~= kit then return end
        current = nil
        view.root:show(false)
        for side in pairs(sides) do side:show(true) end
    end
    function kit:is_visible() return current == kit end
end
