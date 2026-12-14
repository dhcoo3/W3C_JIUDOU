--- 右上天灾栏和左侧遗物入口。开关仅影响本地显示，操作绑定渲染时的序号。
local powers = JiuDou.module("gameplay.adventure.powers")
local catalog = JiuDou.module("gameplay.adventure.relic_panel")
local panel = {}
local view
local KIT = "jiudou_rogue_reward:adventure_"

local function button(parent, name, y, w, h, click)
    local control = UIButton(KIT .. name, parent, {_hasBorder = false, _hasMark = false})
        :size(w, h):relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0, -y)
        :texture("UI\\JiuDou\\row.blp"):fontSize(9)
    control:onEvent(eventKind.uiLeftClick, click)
    return control
end

---@param send fun(revision:integer, action:string, index:integer)
function panel.start(send)
    if not UIBackdrop or not UIButton then return end
    local root = UIBackdrop(KIT .. "root", UIGame)
        :relation(UI_ALIGN_RIGHT_TOP, UIGame, UI_ALIGN_RIGHT_TOP, -0.006, -0.035)
        :size(0.215, 0.023):show(false)
    local ui = {root = root, rows = {}, open = false}
    local combat = UIKit("jiudou_combat")
    function ui.close()
        combat:release_drawer(ui)
        ui.open, ui.browsing, ui.cache = false, false, nil
        ui.body:show(false)
        ui.inventoryBar:show(false)
        ui.catalog:show(false)
        ui.book:texture("UI\\JiuDou\\chip.blp")
    end
    function ui.toggle(book)
        local wasOpen = book and ui.browsing or not book and ui.open
        ui.close()
        if not wasOpen then
            combat:open_drawer(ui, ui.close)
            ui.browsing, ui.open = book, not book
        end
    end
    ui.header = button(root, "title", 0, 0.121, 0.023, function()
        ui.toggle(false)
    end):texture("UI\\JiuDou\\notice.blp"):fontSize(10)
    ui.special = button(root, "special", 0.028, 0.215, 0.026, function()
        if ui.action then send(ui.revision, ui.action, 0) end
    end):texture("UI\\JiuDou\\row-on.blp"):show(false)
    ui.body = UIBackdrop(KIT .. "body", root)
        :size(0.215, 0.30):relation(UI_ALIGN_LEFT_TOP, root, UI_ALIGN_LEFT_TOP, 0, -0.056)
        :texture("UI\\JiuDou\\body.blp"):show(false)
    ui.inventoryBar = UIBackdrop(KIT .. "inventoryBar", root):texture("UI\\JiuDou\\row.blp")
        :size(0.215, 0.024):relation(UI_ALIGN_LEFT_TOP, root, UI_ALIGN_LEFT_TOP, 0, -0.028)
    ui.inventory = UIText(KIT .. "inventory", ui.inventoryBar)
        :size(0.193, 0.021):relation(UI_ALIGN_CENTER, ui.inventoryBar, UI_ALIGN_CENTER, 0, 0):fontSize(8)
    for i = 1, 8 do
        ui.rows[i] = button(ui.body, "row" .. i, (i - 1) * 0.036, 0.205, 0.035, function()
            send(ui.revision, "p", i)
        end)
    end
    catalog.start(ui, send)
    view = ui
end

---@param player table
---@param quest table|nil
---@param hidden boolean
function panel.update(player, quest, hidden, now, live)
    local ui = view
    if not ui then return end
    local sacrifice = quest and not quest.bounty and quest.kind == 2
    local action = sacrifice and "s" or (player.counter and "c" or nil)
    local show = not hidden
    if hidden and (ui.open or ui.browsing) then ui.close() end
    local extra = catalog.update(ui, player, now, live, hidden)
    local key = (show and "1" or "0") .. (action or "") .. player.revision .. "/" .. extra
    if ui.cache == key then return end
    ui.cache = key
    UIKit("jiudou_combat"):sidebar(ui.root, not not show)
    if not show then return end
    ui.action, ui.revision = action, player.revision
    catalog.render(ui)
    ui.special:show(action ~= nil)
    ui.inventoryBar:show(ui.open and not action and #player.relics > 0)
    local build = powers.result(player)
    ui.inventory:text(build.relics .. (build.bonds ~= "" and " · |cfff6d48b" .. build.bonds .. "|r" or ""))
    if action then ui.special:text(sacrifice and "献祭当前生命 20%  ·  -altar" or "反制下次天灾  ·  -seal") end
    local hint = ui.open and (#player.powers == 3 and "替换最早" or "收起") or "展开"
    ui.header:text("|cfff6d48b天灾  " .. #player.powers .. "/3|r    " .. hint)
    ui.body:show(ui.open)
    if not ui.open then return end
    local offset = (action or #player.relics > 0) and 0.056 or 0.028
    ui.body:relation(UI_ALIGN_LEFT_TOP, ui.root, UI_ALIGN_LEFT_TOP, 0, -offset)
    local count = 0
    for i, row in ipairs(ui.rows) do
        local text, equippedHere
        if player.unlocked[i] then
            local prefix = "|cff83e4e7装备  |r"
            for slot, equipped in ipairs(player.powers) do
                if equipped == i then
                    equippedHere = true
                    prefix = "|cff99e5b1卸下 " .. slot .. " |r"
                end
            end
            text = prefix .. powers.names[i] .. "  |cffb3c8c1-p" .. i .. "|r|n" .. powers.hints[i]
        end
        row:show(text ~= nil)
        if text then
            row:texture(equippedHere and "UI\\JiuDou\\row-on.blp" or "UI\\JiuDou\\row.blp")
                :relation(UI_ALIGN_LEFT_TOP, ui.body, UI_ALIGN_LEFT_TOP, 0.005, -0.005 - count * 0.036):text(text)
            count = count + 1
        end
    end
    ui.body:size(0.215, 0.010 + 0.036 * math.max(1, count))
end

function panel.stop()
    if view then
        UIKit("jiudou_combat"):release_drawer(view)
        UIKit("jiudou_combat"):sidebar(view.root, false)
        class.destroy(view.root)
    end
    view = nil
end

JiuDou.publish("gameplay.adventure.panel", panel)
return panel
