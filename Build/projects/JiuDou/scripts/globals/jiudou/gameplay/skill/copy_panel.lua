--- 左侧复制入口。面板显示本地玩家的同步状态，点击只发送请求。
local j = J.Common
local hero_pool = JiuDou.module("gameplay.selectHero.data.hero_pool")
local M = {}
local view
local prefix = "jiudou_rogue_reward:copy_"
local keys = {"Q", "W", "E", "R"}
local panelWidth, panelHeight = 0.526, 0.352
local inset, contentWidth = 0.012, 0.502
local firstSkill, columnWidth = 0.087, 0.102
local rowTop, rowHeight, rowStep = 0.061, 0.050, 0.055
local surface, row, edge = "copy-surface", "copy-row", "copy-edge"
local active, hover = "copy-action", "copy-hover"

local function place(control, parent, x, y, width, height)
    return control:size(width, height):relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, x, -y)
end

local function text(parent, name, x, y, width, size, height)
    return place(UIText(prefix .. name, parent), parent, x, y, width, height or 0.018):fontSize(size or 9)
end

local function back(parent, name, x, y, width, height, texture)
    return place(UIBackdrop(prefix .. name, parent), parent, x, y, width, height):texture(texture)
end

local function label(control, caption, disabled)
    control.enabled = not disabled
    control:text((disabled and "|cff94aaa8" or "|cfff5ead0") .. caption .. "|r")
    control:texture(disabled and row or (control.hovered and hover or active))
end

local function button(parent, name, x, y, width, callback, caption)
    local control = place(UIButton(prefix .. name, parent,
        {_highlightFdfName=false, _hasBorder=false, _hasMark=false}), parent, x, y, width, 0.019)
        :fontSize(9)
    label(control, caption or "", not caption)
    control:onEvent(eventKind.uiEnter, function()
        control.hovered = true
        if control.enabled then control:texture(hover) end
    end)
    control:onEvent(eventKind.uiLeave, function()
        control.hovered = false
        if control.enabled then control:texture(active) end
    end)
    control:onEvent(eventKind.uiLeftClick, function()
        if control.enabled then callback() end
    end)
    return control
end

local function show_skill(cell, code)
    local ability = code and JiuDou.config.abilities[code]
    cell.icon:texture(ability and hero_pool.image("skills", code) or surface)
    cell.name:text(ability and ("|cffe5ece8" .. ability.Name .. "|r") or "|cff94aaa8未学习|r")
end

local function fit_roster(ui, count, paged)
    local rows = math.max(1, math.min(3, count))
    local trim = (3 - rows) * rowStep + (paged and 0 or 0.024)
    if ui.trim == trim then return end
    ui.trim = trim
    local height = panelHeight - trim
    ui.panel:size(panelWidth, height)
    ui.surface:size(panelWidth - 0.0024, height - 0.0024)
    ui.owned_rule:relation(UI_ALIGN_LEFT_TOP, ui.panel, UI_ALIGN_LEFT_TOP, inset, -(0.252 - trim))
    ui.owned:relation(UI_ALIGN_LEFT_TOP, ui.panel, UI_ALIGN_LEFT_TOP, inset, -(0.257 - trim))
    ui.page_text:show(paged)
end

function M.refresh()
    local ui = view
    if not ui or not ui.open then return end
    local data = ui.model.view(ui.player)
    if not data then return end
    local pages = math.max(1, math.ceil(#data.donors / 3))
    ui.page = math.min(ui.page, pages)
    fit_roster(ui, #data.donors, pages > 1)
    ui.summary:text(string.format("|cffadc0bd可用杀敌|r  |cfff6d48b%d|r     |cffadc0bd已学习|r  %d / 4",
        data.kills, data.learned))
    ui.page_text:text(string.format("|cffadc0bd第 %d / %d 页|r", ui.page, pages))
    ui.previous:show(ui.page > 1)
    ui.following:show(ui.page < pages)
    ui.empty:show(#data.donors == 0)
    for index, line in ipairs(ui.donors) do
        local donor = data.donors[(ui.page - 1) * 3 + index]
        line.root:show(donor ~= nil)
        if donor then
            line.name:text("|cffe9ede8" .. donor.name .. "|r")
            line.player:text("|cffadc0bd玩家 " .. (donor.id + 1) .. "|r")
            for slot, cell in ipairs(line.cells) do
                local skill = donor.slots[slot]
                show_skill(cell, skill.code)
                local caption = skill.reason == "杀敌不足" and "50  杀敌不足" or skill.reason or "学习 50"
                label(cell.learn, caption, skill.reason)
                cell.choice = not skill.reason and {id=donor.id, revision=skill.revision} or nil
            end
        end
    end
    for index, cell in ipairs(ui.slots) do
        local slot = data.slots[index]
        cell.current = slot
        show_skill(cell, slot.code)
        cell.rank:text(slot.code and string.format("|cfff6d48bLv.%d / %d|r", slot.rank, slot.max) or "")
        local equip = slot.equipped and "|cff9cdeb7已装备|r" or "|cffadc0bd待替换|r"
        cell.owner:text(slot.donor and (slot.donor .. "  " .. equip) or "")
        cell.swap:show(slot.code ~= nil)
        cell.upgrade:show(slot.code ~= nil)
        label(cell.swap, slot.equipped and "换回" or "替换", slot.swap)
        local upgrade = slot.upgrade == "已满级" and slot.upgrade or ("升级 " .. slot.price)
        label(cell.upgrade, upgrade, slot.upgrade)
        local reason = slot.swap or (slot.upgrade == "杀敌不足" and slot.upgrade)
        cell.reason:text(slot.code and reason and ("|cffe7b885" .. reason .. "|r") or "")
    end
end

function M.start(model)
    if view or not UIBackdrop or not UIButton or not UIText then return end
    local ui = {model = model, page = 1, donors = {}, slots = {}, player = j.GetPlayerId(j.GetLocalPlayer())}
    local combat = UIKit("jiudou_combat")
    ui.root = UIBackdrop(prefix .. "entry", UIGame)
    ui.root:size(0.001, 0.001):relation(UI_ALIGN_LEFT_BOTTOM, UIGame, UI_ALIGN_LEFT_BOTTOM, 0, 0)
    -- 子帧继承自适应比例，横向偏移与宽度一起按视口高度换算。
    ui.panel = UIBackdrop(prefix .. "panel", UIGame):adaptive(true):size(panelWidth, panelHeight):texture(edge)
        :relation(UI_ALIGN_CENTER, UIGame, UI_ALIGN_CENTER, 0, 0.035):show(false)
    ui.surface = back(ui.panel, "surface", 0.0012, 0.0012, panelWidth - 0.0024, panelHeight - 0.0024, surface)
    function ui.close()
        ui.open = false
        ui.panel:show(false)
        combat:release_drawer(ui)
    end
    local entry = UIButton(prefix .. "entryButton", ui.root, {_hasBorder=false, _hasMark=false})
    combat:shortcut(entry, "copy"):text("复制")
    entry:onEvent(eventKind.uiLeftClick, function()
        if ui.open then ui.close() return end
        combat:open_drawer(ui, ui.close)
        ui.open = true
        ui.panel:show(true)
        M.refresh()
    end)
    text(ui.panel, "title", 0.015, 0.011, 0.105, 14, 0.021):textAlign(TEXT_ALIGN_LEFT)
        :text("|cfff6d48b复制|r")
    ui.summary = text(ui.panel, "summary", 0.142, 0.014, 0.279, 10)
    button(ui.panel, "close", panelWidth - 0.055, 0.013, 0.040, ui.close, "关闭")
    back(ui.panel, "headerRule", inset, 0.039, contentWidth, 0.0011, edge)
    text(ui.panel, "donorHeading", inset + 0.009, 0.042, 0.072, 9):textAlign(TEXT_ALIGN_LEFT)
        :text("|cffadc0bd队友|r")
    for slot, key in ipairs(keys) do
        local x = inset + firstSkill + (slot - 1) * columnWidth
        text(ui.panel, "key" .. key, x, 0.042, 0.093, 10):text("|cfff6d48b" .. key .. "|r")
    end
    for index = 1, 3 do
        local line = {cells = {}}
        line.root = back(ui.panel, "donor" .. index, inset, rowTop + (index - 1) * rowStep,
            contentWidth, rowHeight, row)
        line.name = text(line.root, "donorName" .. index, 0.009, 0.007, 0.071, 10):textAlign(TEXT_ALIGN_LEFT)
        line.player = text(line.root, "donorPlayer" .. index, 0.009, 0.025, 0.071, 8):textAlign(TEXT_ALIGN_LEFT)
        for slot = 1, 4 do
            local x, name = firstSkill + (slot - 1) * columnWidth, "donor" .. index .. "skill" .. slot
            local cell = {}
            cell.icon = back(line.root, name .. "icon", x, 0.010, 0.030, 0.030, surface)
            cell.name = text(line.root, name .. "name", x + 0.034, 0.004, 0.066, 9):textAlign(TEXT_ALIGN_LEFT)
            cell.learn = button(line.root, name .. "learn", x + 0.034, 0.024, 0.061, function()
                local choice = cell.choice
                if choice then model.request("L", slot, choice.revision, choice.id) end
            end)
            line.cells[slot] = cell
        end
        ui.donors[index] = line
    end
    ui.empty = text(ui.panel, "empty", inset, 0.076, contentWidth):text("当前没有可作为来源的队友")
    ui.page_text = text(ui.panel, "page", 0.396, 0.227, 0.055, 8)
    ui.previous = button(ui.panel, "previous", 0.342, 0.226, 0.052, function()
        ui.page = ui.page - 1
        M.refresh()
    end, "上一页")
    ui.following = button(ui.panel, "following", 0.453, 0.226, 0.052, function()
        ui.page = ui.page + 1
        M.refresh()
    end, "下一页")
    ui.owned_rule = back(ui.panel, "ownedRule", inset, 0.252, contentWidth, 0.0011, edge)
    local owned = back(ui.panel, "owned", inset, 0.257, contentWidth, 0.083, row)
    ui.owned = owned
    text(owned, "ownedTitle", 0.009, 0.011, 0.073, 10):textAlign(TEXT_ALIGN_LEFT)
        :text("|cfff6d48b已复制技能|r")
    for slot, key in ipairs(keys) do
        local x, name = firstSkill + (slot - 1) * columnWidth, "owned" .. key
        local cell = {}
        cell.icon = back(owned, name .. "icon", x, 0.005, 0.030, 0.030, surface)
        cell.name = text(owned, name .. "name", x + 0.034, 0.003, 0.066, 9):textAlign(TEXT_ALIGN_LEFT)
        cell.rank = text(owned, name .. "rank", x + 0.034, 0.019, 0.063, 8):textAlign(TEXT_ALIGN_LEFT)
        cell.owner = text(owned, name .. "owner", x, 0.034, 0.097, 8, 0.013)
        cell.reason = text(owned, name .. "reason", x, 0.068, 0.097, 7, 0.013)
        cell.swap = button(owned, name .. "swap", x, 0.048, 0.046, function()
            local current = cell.current
            if current and not current.swap then model.request("S", slot, current.revision) end
        end)
        cell.upgrade = button(owned, name .. "upgrade", x + 0.049, 0.048, 0.047, function()
            local current = cell.current
            if current and not current.upgrade then model.request("U", slot, current.revision) end
        end)
        ui.slots[slot] = cell
    end
    combat:sidebar(ui.root, model.view(ui.player) ~= nil)
    view = ui
end

function M.stop()
    if not view then return end
    view.close()
    UIKit("jiudou_combat"):sidebar(view.root, false)
    view.root:show(false)
    view = nil
end

JiuDou.publish("gameplay.skill.copy_panel", M)
return M
