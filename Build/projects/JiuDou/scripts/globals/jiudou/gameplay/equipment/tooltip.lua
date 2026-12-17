--- 装备物品栏 Tooltip。
--- 优先监听 DzFrameGetItemBarButton(0..5) 返回的原生物品栏按钮，
--- 再回退到默认 Frame 名称；用本地 DzFrame 覆盖原生固定 Tooltip，显示随机装备实例的实际词条。
local jass = J.Common
local config = JiuDou.config.equipment
local combo = JiuDou.module("gameplay.equipment.combo")
local instance = JiuDou.module("gameplay.equipment.instance")
local frame = JiuDou.module("platform.frame")
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local timer_service = JiuDou.core and JiuDou.core.timer

local ui = UIKit("jiudou_equipment_tooltip")

local module = {}

local install_timer = nil
local install_attempts = 0
local installed = false
local warned = false
local runtime_scope = nil

local COLOR = {
    value = "|cff83e4e7",
    heading = "|cfff6d48b",
    active = "|cff99e5b1",
    muted = "|cffb3c8c1",
    reset = "|r",
}
local SET_NAMES = {FLAME_HEART = "烈焰之心", GUARD_WALL = "守护壁垒", HUNTING = "狩猎"}

local function get_local_player_id()
    if type(jass.GetLocalPlayer) ~= "function" then
        return 0
    end
    return jass.GetPlayerId(jass.GetLocalPlayer())
end

local function get_local_hero()
    return instance.get_hero_by_player(get_local_player_id())
end

local function get_local_inventory_carrier()
    return instance.get_active_inventory_carrier(get_local_player_id())
end

--- 生成包含实际随机属性和词条的装备详情。
---@param equipment EquipmentInstance 装备实例
---@param hero unit|nil 当前英雄，用于计算套装件数
---@return string description 详情文本
local function get_config_row(catalog, value)
    if catalog == nil or value == nil then
        return nil
    end
    local id = tostring(value)
    if id == "" or id == "-" then
        return nil
    end
    return catalog[id]
end

function module.build_description(equipment, hero)
    local lines = {}
    local template = config.templates[equipment.templateId]
    local stats = instance.effective_stats(equipment)
    lines[1] = (equipment.artifact and "【神器】" or "") .. tostring(template and template.name or equipment.rawcode)
        .. "    " .. COLOR.active .. equipment.level .. " 级"
        .. ((equipment.forgeRank or 0) > 0 and " +" .. equipment.forgeRank or "") .. COLOR.reset
    if instance.is_protected(equipment) then lines[#lines + 1] = "锻造保护 · 不参与合成，可手动分解" end
    local attributes = {}
    local function add_stat(label, value, suffix)
        if value and value ~= 0 then
            attributes[#attributes+1] = label .. " " .. COLOR.value .. string.format("%+d", value)
                .. (suffix or "") .. COLOR.reset
        end
    end
    add_stat("攻击力", stats.attack)
    add_stat("最大生命", stats.health)
    add_stat("护甲", stats.armor)
    add_stat("普攻加成", stats.basicAttackBonusPercent, "%")
    add_stat("生命增幅", stats.healthAmplificationPercent, "%")
    add_stat("移速", stats.moveSpeed)
    add_stat("攻速", stats.attackSpeedPercent, "%")
    add_stat("主属性", stats.primaryBonus)
    add_stat("技能伤害", stats.skillDamagePercent, "%")
    for i = 1, #attributes, 2 do
        lines[#lines+1] = table.concat(attributes, "    ", i, math.min(i+1, #attributes))
    end
    local function effect(kind, data)
        lines[#lines+1] = ""
        lines[#lines+1] = COLOR.heading .. kind .. "  ·  " .. tostring(data.name) .. COLOR.reset
        lines[#lines+1] = tostring(data.description)
    end
    local auto = get_config_row(config.autoSkills, equipment.autoSkillId)
    if auto ~= nil then
        effect("自动", auto)
    end
    for _, passive_id in ipairs(equipment.passiveSkillIds or {}) do
        local passive = get_config_row(config.passives, passive_id)
        if passive ~= nil then
            effect("被动", passive)
        end
    end
    local combo_piece = get_config_row(config.combos, equipment.comboPieceId)
    local combo_set_id = nil
    if combo_piece ~= nil and equipment.comboSetId ~= nil then
        local candidate = tostring(equipment.comboSetId)
        if candidate ~= "" and candidate ~= "-" then
            combo_set_id = candidate
        end
    end
    if combo_set_id ~= nil then
        local active_count = hero and combo.piece_count(instance.get_effective_equipment(hero), combo_set_id) or 0
        lines[#lines+1] = ""
        lines[#lines+1] = COLOR.heading .. string.format("套装  ·  %s    %d/3", SET_NAMES[combo_set_id] or combo_set_id, active_count) .. COLOR.reset
        local function bonus(needed, description)
            local tint = active_count >= needed and COLOR.active or COLOR.muted
            lines[#lines+1] = tint .. needed .. " 件    " .. tostring(description) .. COLOR.reset
        end
        bonus(2, combo_piece.need2Description)
        bonus(3, combo_piece.need3Description)
    end
    return table.concat(lines, "\n")
end

local function read_slot(slot)
    local camp=JiuDou.gameplay.runMode and JiuDou.gameplay.runMode.workshop
    if camp and camp.over_hammer(slot) then return end
    local carrier = get_local_inventory_carrier()
    local hero = get_local_hero()
    if not carrier or not hero then return end
    local item_handle = instance.get_item_in_slot(carrier, slot)
    local equipment = item_handle and instance.get_by_item(item_handle)
    if equipment then return module.build_description(equipment, hero) end
end

local function install_inventory_hooks()
    if installed then
        return true
    end
    if not frame.is_available() then
        return false
    end
    local found_count = 0
    for slot = 0, 5 do
        local button = frame.get_item_bar_button(slot)
        if button ~= nil then
            if frame.watch_hover(button, ui, function() return read_slot(slot) end) then
                found_count = found_count + 1
            end
        end
    end
    if found_count == 6 then
        installed = true
        print("装备 Tooltip 已接入物品栏焦点检测")
        return true
    end
    if found_count > 0 and not warned then
        warned = true
        print(string.format("装备 Tooltip 只找到 %d/6 个物品栏按钮，等待下一次重试", found_count))
    end
    return false
end

--- 启动物品栏 Tooltip 悬停接入。
---@return boolean started 是否已成功接入
function module.start()
    if ui.prepare then ui:prepare() end
    runtime_scope = lifecycle and lifecycle.acquire("equipment.tooltip", function()
        install_timer, installed = nil, false
        frame.unwatch_hover(ui)
    end) or runtime_scope
    if installed then
        return true
    end
    if install_inventory_hooks() then
        return true
    end
    if install_timer == nil and type(jass.CreateTimer) == "function" then
        install_attempts = 0
        install_timer = timer_service and timer_service.every(1.0, function()
            install_attempts = install_attempts + 1
            if install_inventory_hooks() or install_attempts >= 10 then
                if not installed and install_attempts >= 10 then
                    print("装备 Tooltip 接入失败：未找到原生物品栏按钮，请检查 DzFrameGetItemBarButton 或 InventoryButton_0 至 InventoryButton_5")
                end
                timer_service.cancel(install_timer, runtime_scope)
                install_timer = nil
            end
        end, runtime_scope) or nil
    end
    return false
end

function module.stop()
    return lifecycle ~= nil and lifecycle.release("equipment.tooltip") or false
end

--- 手动隐藏装备 Tooltip。
function module.hide()
    frame.hide_hover(ui)
end

JiuDou.publish("gameplay.equipment.tooltip", module)
return module
