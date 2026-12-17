--- 装备背包事务。
--- 合成结果必须经过“校验材料 → 暂存原件 → 写入结果 → 提交或归还”的单一入口。
local jass = J.Common
local config = JiuDou.config.items
local instance = JiuDou.module("gameplay.equipment.instance")

local module = {}

local function rawcode_to_id(rawcode)
    local a, b, c, d = string.byte(rawcode or "", 1, 4)
    if a == nil or b == nil or c == nil or d == nil then
        return nil
    end
    return a * 0x1000000 + b * 0x10000 + c * 0x100 + d
end


-- 原生入包同步触发拾取事件，事务完成后由调用方一次性重算属性。
local busy = false
function module.busy() return busy end

local function run(operation, ...)
    if busy then return false, "正在整理物品" end
    busy = true
    local ok, success, reason = pcall(operation, ...)
    busy = false
    if not ok then error(success) end
    return success, reason
end

function module.can_merge(eq)
    local row = eq and config[eq.rawcode]
    return row ~= nil and row.isEquipment == 1 and row.mergeable == 1
        and eq.level >= 1 and eq.level < 5 and not instance.is_protected(eq)
end

local function checked(unit, slot, uid)
    local item = instance.get_item_in_slot(unit, slot)
    local eq = item and instance.get_by_item(item)
    if eq and eq.item == item and eq.uid == uid and instance.get_by_uid(uid) == eq
        and jass.GetItemTypeId(item) == rawcode_to_id(eq.rawcode)
        and instance.matches_template(eq.rawcode, eq.templateId, eq.level) then return eq end
end

local function validate(a, at, uid, b, bt, other)
    if not a or not b or not instance.get_inventory_owner(a)
        or instance.get_inventory_owner(a) ~= instance.get_inventory_owner(b) then
        return nil, nil, "找不到同一玩家的物品栏"
    end
    local first, second = checked(a, at, uid), checked(b, bt, other)
    if not first or not second or first == second then return nil, nil, "合成材料已变化" end
    if first.level ~= second.level or first.level >= 5 then
        return nil, nil, "需要两件同级且低于5级的装备"
    end
    if not module.can_merge(first) or not module.can_merge(second) then
        return nil, nil, "锻造装备受保护，或材料不可合成"
    end
    return first, second
end

function module.validate_merge_materials(carrier, first_uid, second_uid)
    return validate(carrier, 0, first_uid, carrier, 1, second_uid)
end

local function put_back(unit, item)
    -- 极端情况下原物品仍在此单位脚下，保留原句柄和全部绑定。
    if not jass.UnitAddItem(unit, item) and jass.SetItemPosition then
        jass.SetItemPosition(item, jass.GetUnitX(unit), jass.GetUnitY(unit))
    end
end

local function consume(item)
    instance.unbind_item(item)
    jass.RemoveItem(item)
end

local function combine(a, at, uid, b, bt, other, result)
    local first, second = validate(a, at, uid, b, bt, other)
    if not first or not result or result.uid <= 0 or instance.get_by_uid(result.uid)
        or result.level ~= first.level + 1
        or not instance.matches_template(result.rawcode, result.templateId, result.level) then
        return false, "本地材料状态不一致"
    end
    -- 1.27 中 UnitAddItemToSlotById 在刚移出的格位可能失败。先创建未绑定成品，
    -- 原生入包后核实确实拿到了同一句柄，再消耗原件。背包有空洞时允许原生自动选格。
    local id = rawcode_to_id(result.rawcode)
    local output = jass.CreateItem(id, jass.GetUnitX(a), jass.GetUnitY(a))
    if not output or output == 0 then return false, "成品创建失败，材料保留" end
    local original = first.item
    jass.UnitRemoveItem(a, original)
    if instance.get_item_in_slot(a, at) then
        jass.RemoveItem(output)
        return false, "材料无法移出"
    end
    jass.UnitAddItem(a, output)
    local inserted = false
    for slot = 0, 5 do
        if instance.get_item_in_slot(a, slot) == output then inserted = true break end
    end
    if not inserted or jass.GetItemTypeId(output) ~= id then
        jass.RemoveItem(output)
        put_back(a, original)
        instance.refresh_inventory(a)
        return false, "成品无法入包，材料保留"
    end
    instance.bind_item(output, result)
    consume(original)
    jass.UnitRemoveItem(b, second.item)
    consume(second.item)
    instance.refresh_inventory(a)
    if b ~= a then instance.refresh_inventory(b) end
    -- busy 时屏蔽原生拾取回调。提交后记录两份材料和已核实入包的成品。
    instance.record_acquired(a, first)
    instance.record_acquired(b, second)
    instance.record_acquired(a, result)
    return true
end

function module.combine(...)
    return run(combine, ...)
end

function module.apply_merge_result(carrier, first_uid, second_uid, result)
    return module.combine(carrier, 0, first_uid, carrier, 1, second_uid, result)
end

-- 空格以原生第一个空位为准，非装备和未登记道具均不参与交换。
local function exchange(a, at, uid, b, bt, other)
    if not a or not b or a == b or not instance.get_inventory_owner(a)
        or instance.get_inventory_owner(a) ~= instance.get_inventory_owner(b) then return false, "背包无效" end
    local first = checked(a, at, uid)
    local second = checked(b, bt, other)
    if not first or (other and not second) or (not other and instance.get_item_in_slot(b, bt)) then
        return false, "所选装备已变化"
    end
    jass.UnitRemoveItem(a, first.item)
    if instance.get_item_in_slot(a, at) then return false, "装备无法移出" end
    if second then jass.UnitRemoveItem(b, second.item) end
    if not instance.get_item_in_slot(b, bt) and jass.UnitAddItem(b, first.item) then
        if not second or jass.UnitAddItem(a, second.item) then return true end
        jass.UnitRemoveItem(b, first.item)
    end
    put_back(a, first.item)
    if second and not instance.get_item_in_slot(b, bt) then put_back(b, second.item) end
    return false, "换装失败，原装备保留"
end

function module.exchange(...)
    return run(exchange, ...)
end

local function absorb(hero, stone_slot, stone, slot, uid)
    local equipment = checked(hero, slot, uid)
    if instance.get_inventory_owner(hero) ~= hero or not equipment or not stone
        or instance.get_item_in_slot(hero, stone_slot) ~= stone or stone == equipment.item then
        return false, "所选物品已变化"
    end
    local item = equipment.item
    jass.UnitRemoveItem(hero, item)
    if instance.get_item_in_slot(hero, slot) == item then return false, "装备无法移出" end
    jass.UnitRemoveItem(hero, stone)
    if instance.get_item_in_slot(hero, stone_slot) == stone then
        put_back(hero, item)
        instance.refresh_inventory(hero)
        return false, "吞噬石无法移出"
    end
    consume(item)
    jass.RemoveItem(stone)
    instance.retain_absorbed(hero, equipment)
    instance.refresh_inventory(hero)
    return true
end

function module.absorb(...)
    return run(absorb, ...)
end

JiuDou.publish("gameplay.equipment.transaction", module)
return module
