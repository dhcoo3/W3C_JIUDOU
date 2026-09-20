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


local NATIVE_TOOLTIP_NAMES = {
    "ItemTip",
    "SimpleItemTip",
    "ItemTipFrame",
}

local hide_timer = nil
local native_hide_timer = nil
local install_timer = nil
local install_attempts = 0
local installed = false
local warned = false
local native_tooltip_hidden = false
local hover_callbacks = {}
local runtime_scope = nil
local hover_token = 0
local native_position_warned = false

local COLOR = {
    random_stat = "|cFFFFFFFF",
    auto_skill = "|cFFFFFF00",
    passive = "|cFFFFA500",
    combo = "|cFF00FF00",
    reset = "|r",
}

-- 原生 Tooltip 在鼠标移入后需要一帧完成定位。
local NATIVE_POSITION_DELAY = 0.03
local DEFAULT_TOOLTIP_GEOMETRY = {
    x = 0.570,
    y = 0.190,
    width = 0.220,
    height = 0.055,
}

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

local function get_native_tooltip_targets()
    local targets = {}
    local direct = frame.get_tooltip()
    if direct ~= nil then
        table.insert(targets, direct)
    end
    for _, name in ipairs(NATIVE_TOOLTIP_NAMES) do
        local found = frame.find_by_name(name, 0)
        if found ~= nil then
            table.insert(targets, found)
        end
    end
    return targets
end

local function find_native_tooltip()
    local targets = get_native_tooltip_targets()
    return targets[1]
end

local function set_native_tooltip_hidden(hidden)
    -- 隐藏状态下每次都重新设置，防止 Warcraft 原生 Tooltip 被悬停逻辑重新显示。
    if not hidden and native_tooltip_hidden == false then
        return
    end
    for _, target in ipairs(get_native_tooltip_targets()) do
        frame.set_visible(target, not hidden)
    end
    native_tooltip_hidden = hidden
end

local function ensure_frames()
    return true
end

local function stop_hide_timer()
    if hide_timer == nil then
        return
    end
    if timer_service ~= nil then timer_service.cancel(hide_timer, runtime_scope) end
    hide_timer = nil
end

local function stop_native_hide_timer()
    if native_hide_timer == nil then
        return
    end
    if timer_service ~= nil then timer_service.cancel(native_hide_timer, runtime_scope) end
    native_hide_timer = nil
end


local function start_native_hide_timer()
    stop_native_hide_timer()
    if timer_service == nil then
        return
    end
    native_hide_timer = timer_service.every(0.05, function()
        if native_tooltip_hidden then
            set_native_tooltip_hidden(true)
        end
    end, runtime_scope)
end

local function hide_current()
    hover_token = hover_token + 1
    stop_hide_timer()
    stop_native_hide_timer()
    ui:hide()
    set_native_tooltip_hidden(false)
end

local function warn_native_position(message)
    if native_position_warned then
        return
    end
    native_position_warned = true
    print("装备 Tooltip 原生位置读取失败：" .. tostring(message) .. "，回退到固定位置")
end

local function sync_native_position()
    local geometry = type(frame.get_tooltip_geometry) == "function"
        and frame.get_tooltip_geometry()
        or nil
    if geometry == nil then
        warn_native_position("原生 Tooltip 几何信息不可用")
        ui:set_native_geometry(
            DEFAULT_TOOLTIP_GEOMETRY.x,
            DEFAULT_TOOLTIP_GEOMETRY.y,
            DEFAULT_TOOLTIP_GEOMETRY.width,
            DEFAULT_TOOLTIP_GEOMETRY.height
        )
        return false
    end
    ui:set_native_geometry(geometry.x, geometry.y, geometry.width, geometry.height)
    return true
end

local function show_text(text, duration)
    if not ensure_frames() then
        return false
    end
    stop_hide_timer()
    sync_native_position()
    ui:set_text(text)
    set_native_tooltip_hidden(true)
    start_native_hide_timer()
    if not ui:show() then
        stop_native_hide_timer()
        set_native_tooltip_hidden(false)
        return false
    end
    if duration ~= nil and duration > 0 then
        hide_timer = timer_service and timer_service.after(duration, hide_current, runtime_scope) or nil
    end
    return true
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
    local stats = equipment.stats or {}
    table.insert(lines, "【" .. tostring(template and template.name or equipment.rawcode) .. "】")
    table.insert(lines, string.format("%d级装备", equipment.level))
    local function add_flat_stat(label, value)
        value = value or 0
        if value ~= 0 then
            table.insert(lines, COLOR.random_stat .. string.format("%s %+d", label, value) .. COLOR.reset)
        end
    end
    add_flat_stat("攻击力", stats.attack)
    add_flat_stat("最大生命", stats.health)
    add_flat_stat("护甲", stats.armor)
    if (stats.basicAttackBonusPercent or 0) ~= 0 then
        table.insert(lines, COLOR.random_stat .. string.format("普攻加成 %+d%%", stats.basicAttackBonusPercent) .. COLOR.reset)
    end
    if (stats.healthAmplificationPercent or 0) ~= 0 then
        table.insert(lines, COLOR.random_stat .. string.format("生命增幅 %+d%%", stats.healthAmplificationPercent) .. COLOR.reset)
    end

    local auto = get_config_row(config.autoSkills, equipment.autoSkillId)
    if auto ~= nil then
        table.insert(lines, COLOR.auto_skill .. "自动·" .. tostring(auto.name) .. COLOR.reset)
        table.insert(lines, COLOR.auto_skill .. "  " .. tostring(auto.description) .. COLOR.reset)
    end
    for _, passive_id in ipairs(equipment.passiveSkillIds or {}) do
        local passive = get_config_row(config.passives, passive_id)
        if passive ~= nil then
            table.insert(lines, COLOR.passive .. "被动·" .. tostring(passive.name) .. COLOR.reset)
            table.insert(lines, COLOR.passive .. "  " .. tostring(passive.description) .. COLOR.reset)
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
        local active_count = 0
        if hero ~= nil then
            for _, active in ipairs(combo.get_active_sets(instance.get_equipment_instances(hero))) do
                if active.setId == combo_set_id then
                    active_count = active.count
                    break
                end
            end
        end
        table.insert(lines, COLOR.combo .. string.format("组合·%s（当前：%d/3）", combo_set_id, active_count) .. COLOR.reset)
        table.insert(lines, COLOR.combo .. "  2件：" .. tostring(combo_piece.need2Description) .. COLOR.reset)
        table.insert(lines, COLOR.combo .. "  3件：" .. tostring(combo_piece.need3Description) .. COLOR.reset)
    end
    return table.concat(lines, "\n")
end

local function show_slot(slot)
    local carrier = get_local_inventory_carrier()
    local hero = get_local_hero()
    if carrier == nil or hero == nil then
        hide_current()
        return
    end
    local item_handle = instance.get_item_in_slot(carrier, slot)
    local equipment = item_handle and instance.get_by_item(item_handle) or nil
    if equipment == nil then
        hide_current()
        return
    end
    -- 先等待原生 Tooltip 完成定位；位置和宽度读取后，由 show_text 统一隐藏原生提示框。
    hover_token = hover_token + 1
    local token = hover_token
    local description = module.build_description(equipment, hero)
    local function render()
        if token ~= hover_token then
            return
        end
        show_text(description, nil)
    end
    if timer_service ~= nil then
        timer_service.after(NATIVE_POSITION_DELAY, render, runtime_scope)
    else
        render()
    end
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
            local slot_index = slot
            local enter_callback = function()
                show_slot(slot_index)
            end
            local leave_callback = function()
                hide_current()
            end
            local enter_bound = frame.on_mouse_enter(button, enter_callback)
            local leave_bound = frame.on_mouse_leave(button, leave_callback)
            if enter_bound and leave_bound then
                hover_callbacks[slot] = {enter = enter_callback, leave = leave_callback}
                found_count = found_count + 1
            end
        end
    end
    if found_count == 6 then
        installed = true
        print("装备 Tooltip 已接入物品栏悬停事件")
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
    runtime_scope = lifecycle and lifecycle.acquire("equipment.tooltip", function()
        stop_native_hide_timer()
        hide_timer, native_hide_timer, install_timer, installed = nil, nil, nil, false
        hover_callbacks = {}
        native_position_warned = false
        hide_current()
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
    hide_current()
end

JiuDou.publish("gameplay.equipment.tooltip", module)
return module
