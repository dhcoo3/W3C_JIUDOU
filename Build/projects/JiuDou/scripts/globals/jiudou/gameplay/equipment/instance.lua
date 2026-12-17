--- 装备实例和物品栏映射。
--- 装备的随机结果只在掉落或合成同步结果中确定，拾取阶段不重新随机。
local jass = J.Common

local module = {}

---@class EquipmentInstance
---@field uid integer 装备唯一 ID
---@field item item Warcraft 物品句柄
---@field rawcode string 基础物品 Rawcode
---@field templateId string 装备模板 ID
---@field level integer 装备等级
---@field stats table<string, number> 强化前属性，包含固定值和百分比属性
---@field forgeRank integer 强化次数
---@field reforges integer 付费重铸次数
---@field artifact boolean 神器标志
---@field pickedUp boolean|nil 是否曾进入英雄或信使的物品栏
---@field autoSkillId string|nil 自动技能 ID
---@field passiveSkillIds string[] 普通被动 ID
---@field comboSetId string|nil 套装 ID
---@field comboPieceId string|nil 套装部件 ID

---@class EquipmentHeroState
---@field playerId integer 玩家编号
---@field hero unit 英雄句柄
---@field slots table<integer, item|nil> 当前 6 格物品
---@field absorbed EquipmentInstance[] 已吞噬且持续生效的装备
---@field obtained table<integer, boolean> 本局本人和信使获得过的装备

---@class EquipmentInventoryProxy
---@field playerId integer 玩家编号
---@field hero unit 绑定英雄句柄
---@field unit unit 代理物品栏单位句柄

---@type table<item, EquipmentInstance>
local by_item = {}
---@type table<integer, EquipmentInstance>
local by_uid = {}
---@type table<unit, EquipmentHeroState>
local by_hero = {}
---@type table<integer, unit>
local hero_by_player = {}
---@type table<unit, EquipmentInventoryProxy>
local proxy_by_unit = {}
---@type table<integer, unit>
local proxy_by_player = {}
---@type table<integer, unit>
local selected_proxy_by_player = {}
local selection_trigger = nil
local deselection_trigger = nil

local function get_item_in_slot(hero, slot)
    local handle
    if type(jass.UnitItemInSlot) == "function" then
        handle = jass.UnitItemInSlot(hero, slot)
    elseif type(jass.GetUnitItemInSlot) == "function" then
        handle = jass.GetUnitItemInSlot(hero, slot)
    end
    -- 1.27 运行时空槽可能返回整数 0，Lua 会将它视为真值。
    if handle == 0 then return nil end
    return handle
end

local function copy_array(values)
    local result = {}
    for index, value in ipairs(values or {}) do
        result[index] = value
    end
    return result
end

local function get_local_player_id()
    if type(jass.GetLocalPlayer) ~= "function" or type(jass.GetPlayerId) ~= "function" then
        return 0
    end
    return jass.GetPlayerId(jass.GetLocalPlayer())
end

local function get_event_player_id()
    if type(jass.GetTriggerPlayer) ~= "function" or type(jass.GetPlayerId) ~= "function" then
        return nil
    end
    local player_handle = jass.GetTriggerPlayer()
    return player_handle ~= nil and jass.GetPlayerId(player_handle) or nil
end

local function get_event_unit()
    return type(jass.GetTriggerUnit) == "function" and jass.GetTriggerUnit() or nil
end

local function register_selection_tracking()
    if selection_trigger ~= nil and deselection_trigger ~= nil then
        return true
    end
    if type(jass.CreateTrigger) ~= "function" or type(jass.TriggerRegisterPlayerUnitEvent) ~= "function"
        or type(jass.TriggerAddAction) ~= "function" or jass.EVENT_PLAYER_UNIT_SELECTED == nil
        or jass.EVENT_PLAYER_UNIT_DESELECTED == nil or type(jass.Player) ~= "function" then
        return false
    end

    selection_trigger = jass.CreateTrigger()
    deselection_trigger = jass.CreateTrigger()
    for player_id = 0, 15 do
        local player_handle = jass.Player(player_id)
        jass.TriggerRegisterPlayerUnitEvent(selection_trigger, player_handle, jass.EVENT_PLAYER_UNIT_SELECTED, nil)
        jass.TriggerRegisterPlayerUnitEvent(deselection_trigger, player_handle, jass.EVENT_PLAYER_UNIT_DESELECTED, nil)
    end
    jass.TriggerAddAction(selection_trigger, function()
        local player_id = get_event_player_id()
        local unit_handle = get_event_unit()
        local proxy = unit_handle and proxy_by_unit[unit_handle] or nil
        if player_id ~= nil and player_id == get_local_player_id() and proxy ~= nil and proxy.playerId == player_id then
            selected_proxy_by_player[player_id] = unit_handle
        end
    end)
    jass.TriggerAddAction(deselection_trigger, function()
        local player_id = get_event_player_id()
        local unit_handle = get_event_unit()
        if player_id ~= nil and player_id == get_local_player_id() and selected_proxy_by_player[player_id] == unit_handle then
            selected_proxy_by_player[player_id] = nil
        end
    end)
    return true
end

--- 同步协议用减号表示空词条，统一在进入实例时还原为空值。
local function optional_id(value)
    if value == nil or value == "-" or value == "" then return nil end
    return tostring(value)
end

--- 协议中的物品、模板、等级必须指向同一件装备。
---@param rawcode string 物品代码
---@param template_id string 装备模板
---@param level integer 装备等级
---@return boolean
function module.matches_template(rawcode, template_id, level)
    local item = JiuDou.config.items[rawcode]
    return item ~= nil and item.isEquipment == 1 and item.equipLevel == level
        and item.equipmentTemplateId == template_id
end

--- 初始化一个装备实例，不绑定到物品句柄。
---@param data table 同步或生成后的装备数据
---@return EquipmentInstance instance 装备实例
function module.create(data)
    local instance = {
        uid = math.floor(tonumber(data.uid) or 0),
        item = data.item,
        rawcode = tostring(data.rawcode),
        templateId = tostring(data.templateId or ""),
        level = math.floor(tonumber(data.level) or 1),
        forgeRank = 0, reforges = 0, artifact = false,
        stats = {
            attack = math.floor(tonumber(data.stats and data.stats.attack or data.attack) or 0),
            health = math.floor(tonumber(data.stats and data.stats.health or data.health) or 0),
            armor = math.floor(tonumber(data.stats and data.stats.armor or data.armor) or 0),
            basicAttackBonusPercent = math.floor(tonumber(
                data.stats and data.stats.basicAttackBonusPercent or data.basicAttackBonusPercent
            ) or 0),
            healthAmplificationPercent = math.floor(tonumber(
                data.stats and data.stats.healthAmplificationPercent or data.healthAmplificationPercent
            ) or 0),
        },
        autoSkillId = optional_id(data.autoSkillId),
        passiveSkillIds = copy_array(data.passiveSkillIds),
        comboSetId = optional_id(data.comboSetId),
        comboPieceId = optional_id(data.comboPieceId),
    }
    return instance
end

--- 已投入金币的装备不进入合成池，避免快捷键、地面合成消耗它。
function module.is_protected(eq)
    return eq.artifact or (eq.forgeRank or 0) > 0 or (eq.reforges or 0) > 0
end

local artifact_bonuses = {
    WEAPON = {key = "basicAttackBonusPercent", amount = 20, label = "普攻"},
    ARMOR = {key = "healthAmplificationPercent", amount = 10, label = "生命增幅"},
    BOOTS = {key = "attackSpeedPercent", amount = 15, label = "攻速"},
    ACCESSORY = {key = "skillDamagePercent", amount = 15, label = "技能伤害"},
}

function module.artifact_bonus(eq)
    return artifact_bonuses[string.match(eq.templateId or "", "^([A-Z]+)_")]
end

--- 固定属性只依赖同步模板 ID，换手、重铸、赐福后仍按同一模板结算。
--- 强化倍率只影响攻击、生命和护甲。
function module.effective_stats(eq)
    local base = eq.stats
    local rank = eq.forgeRank or 0
    local cfg = JiuDou.config.equipment
    local template = cfg and cfg.templates and cfg.templates[eq.templateId] or {}
    local function boost(x) return x + math.ceil(x * rank * 15 / 100) end
    local values = {
        attack = boost(base.attack), health = boost(base.health), armor = boost(base.armor),
        basicAttackBonusPercent = base.basicAttackBonusPercent or 0,
        healthAmplificationPercent = base.healthAmplificationPercent or 0,
        moveSpeed = template.moveSpeed or 0,
        attackSpeedPercent = template.attackSpeedPercent or 0,
        primaryBonus = template.primaryBonus or 0,
        skillDamagePercent = template.skillDamagePercent or 0,
    }
    local bonus = eq.artifact and module.artifact_bonus(eq)
    if bonus then values[bonus.key] = values[bonus.key] + bonus.amount end
    return values
end

--- 注册玩家英雄。
---@param playerId integer 玩家编号
---@param hero unit 英雄句柄
function module.register_hero(playerId, hero)
    local state = {
        playerId = playerId,
        hero = hero,
        slots = {},
        absorbed = {},
        obtained = {},
    }
    by_hero[hero] = state
    hero_by_player[playerId] = hero
    module.refresh_inventory(hero)
end

---@param hero unit 英雄句柄
---@return EquipmentHeroState|nil state 英雄装备状态
function module.get_hero_state(hero)
    return by_hero[hero]
end

---@param playerId integer 玩家编号
---@return unit|nil hero 玩家英雄
function module.get_hero_by_player(playerId)
    return hero_by_player[playerId]
end

---@param hero unit 英雄句柄
---@return integer|nil playerId 英雄所属玩家编号
function module.get_player_id(hero)
    local state = by_hero[hero]
    return state and state.playerId or nil
end

--- 注册英雄的独立物品栏代理。代理可维护装备实例，但不会参与英雄装备结算。
---@param hero unit 绑定英雄
---@param proxy_unit unit 独立物品栏单位
---@return boolean registered 是否成功登记
function module.register_inventory_proxy(hero, proxy_unit)
    local hero_state = by_hero[hero]
    if hero_state == nil or proxy_unit == nil then
        return false
    end
    local existing = proxy_by_unit[proxy_unit]
    if existing ~= nil and existing.hero ~= hero then
        return false
    end
    local proxy = {
        playerId = hero_state.playerId,
        hero = hero,
        unit = proxy_unit,
    }
    proxy_by_unit[proxy_unit] = proxy
    proxy_by_player[hero_state.playerId] = proxy_unit
    register_selection_tracking()
    return true
end

--- 取得拥有该物品栏单位的英雄。英雄自身会返回自身；未登记单位返回 nil。
---@param unit_handle unit 英雄或独立物品栏单位
---@return unit|nil hero 绑定英雄
function module.get_inventory_owner(unit_handle)
    if by_hero[unit_handle] ~= nil then
        return unit_handle
    end
    local proxy = proxy_by_unit[unit_handle]
    return proxy and proxy.hero or nil
end

function module.record_acquired(carrier, equipment)
    if not equipment then return end
    equipment.pickedUp = true
    local meta = JiuDou.gameplay.meta
    if meta and meta.items then
        meta.items.receive(by_hero[module.get_inventory_owner(carrier)], equipment)
    end
end

---@param unit_handle unit 单位句柄
---@return boolean isProxy 是否为独立物品栏代理
function module.is_inventory_proxy(unit_handle)
    return proxy_by_unit[unit_handle] ~= nil
end

---@param playerId integer 玩家编号
---@return unit|nil proxy 独立物品栏代理
function module.get_inventory_proxy_by_player(playerId)
    return proxy_by_player[playerId]
end

--- 取得本地当前应读取的物品栏；未选中代理时回退到玩家英雄。
---@param playerId integer 玩家编号
---@return unit|nil carrier 英雄或独立物品栏代理
function module.get_active_inventory_carrier(playerId)
    local selected = proxy_by_player[playerId]
    local proxy = selected and proxy_by_unit[selected] or nil
    if proxy ~= nil and proxy.playerId == playerId then
        -- F2 是本地按键，优先直接查询当前选择状态，避免快速切换单位时选择事件尚未抵达。
        if playerId == get_local_player_id() and type(jass.IsUnitSelected) == "function" and type(jass.Player) == "function" then
            local ok, is_selected = pcall(jass.IsUnitSelected, selected, jass.Player(playerId))
            if ok and is_selected then
                return selected
            end
        elseif selected_proxy_by_player[playerId] == selected then
            return selected
        end
    end
    return hero_by_player[playerId]
end

---@param item_handle item 物品句柄
---@return EquipmentInstance|nil instance 装备实例
function module.get_by_item(item_handle)
    return by_item[item_handle]
end

---@param uid integer 装备唯一 ID
---@return EquipmentInstance|nil instance 装备实例
function module.get_by_uid(uid)
    return by_uid[uid]
end

--- 绑定物品句柄和装备实例。
---@param item_handle item 物品句柄
---@param instance EquipmentInstance 装备实例
function module.bind_item(item_handle, instance)
    if item_handle == nil or instance == nil then
        return
    end
    -- 物编 drop=1 会在英雄复活前把装备抛到地面。只关闭死亡掉落，
    -- 保留主动丢弃、信使转移、合成和怪物掉落的原生行为。
    if type(jass.SetItemDropOnDeath) == "function" then
        jass.SetItemDropOnDeath(item_handle, false)
    end
    instance.item = item_handle
    by_item[item_handle] = instance
    if instance.uid > 0 then
        by_uid[instance.uid] = instance
    end
end

--- 删除物品映射，但保留实例对象给调用方做回滚或日志。
---@param item_handle item 物品句柄
---@return EquipmentInstance|nil instance 被删除的实例
function module.unbind_item(item_handle)
    local instance = by_item[item_handle]
    if instance == nil then
        return nil
    end
    by_item[item_handle] = nil
    if instance.uid > 0 and by_uid[instance.uid] == instance then
        by_uid[instance.uid] = nil
    end
    instance.item = nil
    return instance
end

--- 按原生物品栏重新建立英雄的 6 格状态。
---@param hero unit 英雄句柄
---@return item[] items 当前物品栏中的物品
function module.refresh_inventory(hero)
    local state = by_hero[hero]
    if state == nil then
        return {}
    end
    local items = {}
    state.slots = {}
    for slot = 0, 5 do
        local item_handle = get_item_in_slot(hero, slot)
        state.slots[slot] = item_handle
        if item_handle ~= nil then
            table.insert(items, item_handle)
        end
    end
    return items
end

---@param hero unit 英雄句柄
---@param slot integer 0 到 5 的原生物品栏下标
---@return item|nil itemHandle 物品句柄
function module.get_item_in_slot(hero, slot)
    return get_item_in_slot(hero, slot)
end

---@param hero unit 英雄句柄
---@return EquipmentInstance[] instances 当前 6 格中的装备实例
function module.get_equipment_instances(hero)
    module.refresh_inventory(hero)
    local state = by_hero[hero]
    local result = {}
    if state == nil then
        return result
    end
    for slot = 0, 5 do
        local item_handle = state.slots[slot]
        local instance = item_handle and by_item[item_handle] or nil
        if instance ~= nil then
            table.insert(result, instance)
        end
    end
    return result
end

---@param hero unit 英雄句柄
---@return table<integer, EquipmentInstance|nil> slots 0 到 5 的装备实例
function module.get_equipment_slots(hero)
    module.refresh_inventory(hero)
    local state = by_hero[hero]
    local result = {}
    if state == nil then
        return result
    end
    for slot = 0, 5 do
        local item_handle = state.slots[slot]
        result[slot] = item_handle and by_item[item_handle] or nil
    end
    return result
end

--- 战斗计算专用。吞噬的实例仍保留原 UID 供技能冷却使用。
function module.get_effective_equipment(hero)
    local result = module.get_equipment_instances(hero)
    local state = by_hero[hero]
    for _, equipment in ipairs(state and state.absorbed or {}) do
        result[#result + 1] = equipment
    end
    return result
end

function module.retain_absorbed(hero, equipment)
    local state = by_hero[hero]
    state.absorbed[#state.absorbed + 1] = equipment
end

---@return table<integer, EquipmentInstance> all 当前所有实例
function module.get_all()
    return by_uid
end

--- 局内物品映射只在本局有效。选择监听属于代理背包，必须与背包一起释放。
function module.reset()
    if type(jass.DestroyTrigger) == "function" then
        if selection_trigger then jass.DestroyTrigger(selection_trigger) end
        if deselection_trigger then jass.DestroyTrigger(deselection_trigger) end
    end
    selection_trigger, deselection_trigger = nil, nil
    by_item, by_uid, by_hero, hero_by_player = {}, {}, {}, {}
    proxy_by_unit, proxy_by_player, selected_proxy_by_player = {}, {}, {}
end

JiuDou.publish("gameplay.equipment.instance", module)
return module
