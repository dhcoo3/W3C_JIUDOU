--- 精英和首领使用房主掉落结果，宝箱使用同步死亡事件和对局种子直接生成。
local jass = J.Common
local units = JiuDou.config.units
local generator = JiuDou.module("gameplay.equipment.generator")
local instance = JiuDou.module("gameplay.equipment.instance")
local field = JiuDou.module("gameplay.adventure.field")

local module = {}
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local events = JiuDou.core.events
local runtime_scope = nil
local late_comparison = false
local sync_broadcast = nil
local enabled = true
local drop_sequence = 0
local processed_uids = {}
local marks = {}
local MAX_MARKS = 8
local chest_sequence = 0
local chest_loot = {}
local MAX_CHEST_LOOT_PER_BLOCK, LOW_CHEST_LOOT_SECONDS = 10, 90

local function remove_chest_loot(index)
    local entry = table.remove(chest_loot, index)
    instance.unbind_item(entry.item)
    jass.RemoveItem(entry.item)
end

local function clean_chest_loot(elapsed, all)
    for i = #chest_loot, 1, -1 do
        local entry = chest_loot[i]
        if instance.get_by_item(entry.item) ~= entry.equipment then
            table.remove(chest_loot, i)
        elseif jass.GetItemTypeId and jass.GetItemTypeId(entry.item) == 0 then
            instance.unbind_item(entry.item)
            table.remove(chest_loot, i)
        elseif entry.equipment.pickedUp or (jass.IsItemOwned and jass.IsItemOwned(entry.item)) then
            table.remove(chest_loot, i)
        elseif all or (entry.expires and elapsed >= entry.expires) then
            remove_chest_loot(i)
        end
    end
end

-- 只标记已同步且实际落地的高阶装备。战场时钟负责到期，拾取或合成时提前回收。
local function clear_marks(all)
    for i = #marks, 1, -1 do
        local mark = marks[i]
        if all or not mark.fx.handle or not instance.get_by_item(mark.item)
            or (jass.IsItemOwned and jass.IsItemOwned(mark.item)) then
            field.release(mark.fx)
            table.remove(marks, i)
        end
    end
end

local function highlight(item, level)
    if level < 4 or not runtime_scope or not JiuDou.core.events or not jass.GetItemX or not jass.GetItemY
        or not jass.AddSpecialEffect or not jass.DestroyEffect then return end
    local x, y = jass.GetItemX(item), jass.GetItemY(item)
    if #marks >= MAX_MARKS then
        -- 大量掉落时优先保留五阶光标。
        local replace = 1
        for i, old in ipairs(marks) do
            if old.level == 4 then replace = i break end
        end
        if marks[replace].level > level then return end
        field.release(table.remove(marks, replace).fx)
    end
    if level == 5 then field.effect(field.fx.reward, x, y) end
    local fx = field.hold(level == 5 and field.fx.mark or field.fx.reward, x, y, level == 5 and 4 or 2)
    if fx then marks[#marks + 1] = {item = item, fx = fx, level = level} end
end

local function rawcode_to_id(rawcode)
    local a, b, c, d = string.byte(rawcode or "", 1, 4)
    if a == nil or b == nil or c == nil or d == nil then
        return nil
    end
    return a * 0x1000000 + b * 0x10000 + c * 0x100 + d
end

local function integer(value, fallback)
    if type(value) == "table" then value = value[1] end
    local number = tonumber(value)
    if number == nil then return fallback or 0 end
    return math.floor(number)
end

local function find_rule(unit_rawcode, kind)
    local unit = units[unit_rawcode]
    if type(unit) ~= "table" then return nil, nil end
    local chance = integer(unit.dropChancePercent, 0)
    if chance <= 0 then return nil, nil end
    local rule = {
        poolId = unit.poolId,
        levelMin = integer(unit.dropLevelMin, 0),
        levelMax = integer(unit.dropLevelMax, 0),
        chance = chance,
        maxDrops = integer(unit.maxDrops, 1),
    }
    if type(rule.poolId) ~= "string" or rule.poolId == ""
        or rule.levelMin < 1 or rule.levelMax < rule.levelMin or rule.maxDrops < 1 then
        return nil, nil
    end
    -- 独立 QA 对照只抬高后期精英的保底阶数。
    if late_comparison and kind == "elite" and integer(unit.tier, 0) >= 7 then
        rule.levelMin, rule.levelMax = 3, 4
    end
    return rule, "DROP_" .. unit_rawcode
end

local function join_passives(passives)
    if passives == nil or #passives == 0 then
        return "-"
    end
    return table.concat(passives, ",")
end

local function encode_result(drop_id, equipment, x, y)
    return table.concat({
        "DROP_RESULT", "3", drop_id, tostring(equipment.uid), equipment.rawcode,
        equipment.templateId or "-", tostring(equipment.level),
        tostring(equipment.stats.attack), tostring(equipment.stats.health), tostring(equipment.stats.armor),
        tostring(equipment.stats.basicAttackBonusPercent or 0), tostring(equipment.stats.healthAmplificationPercent or 0),
        equipment.autoSkillId or "-", join_passives(equipment.passiveSkillIds),
        equipment.comboSetId or "-", equipment.comboPieceId or "-",
        tostring(math.floor(x)), tostring(math.floor(y)),
    }, "|")
end

local function place_equipment(equipment, x, y)
    local item_id = rawcode_to_id(equipment.rawcode)
    if item_id == nil or type(jass.CreateItem) ~= "function" then
        print("装备掉落创建失败：物品 Rawcode 无效")
        return nil
    end
    local item = jass.CreateItem(item_id, x, y)
    if not item or item == 0 then
        print("装备掉落创建失败：CreateItem 返回空")
        return nil
    end
    instance.bind_item(item, equipment)
    return item
end

local function create_result(parts)
    if #parts ~= 18 or parts[2] ~= "3" then
        print("装备掉落结果字段数量错误")
        return
    end
    local uid = tonumber(parts[4])
    local level = tonumber(parts[7])
    if uid == nil or level == nil or processed_uids[uid] or instance.get_by_uid(uid) ~= nil then
        return
    end
    if level < 1 or level > 5 or not instance.matches_template(parts[5], parts[6], level) then
        return
    end
    local passive_ids = {}
    if parts[14] ~= "-" and parts[14] ~= "" then
        for passive_id in string.gmatch(parts[14], "[^,]+") do
            table.insert(passive_ids, passive_id)
        end
    end
    local equipment = instance.create({
        uid = uid,
        rawcode = parts[5],
        templateId = parts[6] == "-" and "" or parts[6],
        level = level,
        stats = {
            attack = tonumber(parts[8]) or 0,
            health = tonumber(parts[9]) or 0,
            armor = tonumber(parts[10]) or 0,
            basicAttackBonusPercent = tonumber(parts[11]) or 0,
            healthAmplificationPercent = tonumber(parts[12]) or 0,
        },
        autoSkillId = parts[13] == "-" and nil or parts[13],
        passiveSkillIds = passive_ids,
        comboSetId = parts[15] == "-" and nil or parts[15],
        comboPieceId = parts[16] == "-" and nil or parts[16],
    })
    local item = place_equipment(equipment, tonumber(parts[17]) or 0, tonumber(parts[18]) or 0)
    if not item then return end
    processed_uids[uid] = true
    highlight(item, level)
end

local function on_chest_death(info)
    chest_sequence = chest_sequence + 1
    -- 所有客户端在同一死亡事件中创建道具，拾取和地面回收使用同一局内顺序。
    local equipment = generator.create_chest_drop(info.elapsed, 20000000 + chest_sequence)
    if not equipment then
        print("宝箱装备生成失败：缺少掉落模板")
        return
    end
    local item = place_equipment(equipment, info.x, info.y)
    if not item then return end
    clean_chest_loot(info.elapsed, false)
    local count, oldest_lowest = 0, nil
    for i, entry in ipairs(chest_loot) do
        if entry.blockId == info.blockId then
            count = count + 1
            if not oldest_lowest or entry.equipment.level < chest_loot[oldest_lowest].equipment.level then
                oldest_lowest = i
            end
        end
    end
    if count >= MAX_CHEST_LOOT_PER_BLOCK then remove_chest_loot(oldest_lowest) end
    chest_loot[#chest_loot + 1] = {
        blockId = info.blockId, item = item, equipment = equipment,
        expires = equipment.level <= 2 and info.elapsed + LOW_CHEST_LOOT_SECONDS or nil,
    }
    clear_marks(false)
    highlight(item, equipment.level)
end

-- 只接收怪物槽位确认的死亡。临时封印、援军即使复用怪物物编也不会进入掉落池。
local function on_death(info)
    if not enabled or not module.is_host() then
        return
    end
    if info.kind ~= "elite" and info.kind ~= "boss" then return end
    local rule, drop_id = find_rule(info.rawcode, info.kind)
    if rule == nil then
        return
    end
    drop_sequence = drop_sequence + 1
    if not generator.roll_percent(drop_sequence, rule.chance) then
        return
    end
    local drop_count = math.max(1, math.floor(tonumber(rule.maxDrops) or 1))
    for _ = 1, drop_count do
        local uid = drop_sequence * 10 + _
        local equipment = generator.create_drop(rule, uid, drop_sequence * 100 + _)
        if equipment ~= nil and sync_broadcast then
            sync_broadcast(encode_result(drop_id, equipment, info.x, info.y))
        end
    end
end

--- 启动怪物死亡掉落监听。
---@param broadcast fun(message:string) 同步广播函数
---@param allow boolean 是否启用装备掉落
---@param compare_late boolean|nil 仅 QA 显式传 true，默认使用配置表
function module.start(broadcast, allow, compare_late)
    if runtime_scope then return enabled end
    runtime_scope = lifecycle and lifecycle.acquire("equipment.drop", function()
        clean_chest_loot(0, true)
        clear_marks(true)
        runtime_scope = nil
        sync_broadcast, enabled, late_comparison = nil, false, false
        drop_sequence, processed_uids, chest_sequence, chest_loot = 0, {}, 0, {}
    end) or nil
    if not runtime_scope then return false end
    sync_broadcast = broadcast
    enabled = allow ~= false
    late_comparison = compare_late == true
    local death_token = enabled and events.on("pve.monster_death", on_death)
    local chest_token = events.on("pve.chest_death", on_chest_death)
    local tick_token = events.on("pve.tick", function(clock)
        clean_chest_loot(clock.elapsed, false)
        clear_marks(false)
    end)
    runtime_scope:own(function()
        if death_token then events.off(death_token) end
        events.off(chest_token)
        events.off(tick_token)
    end)
    return enabled
end

function module.stop()
    return lifecycle ~= nil and lifecycle.release("equipment.drop") or false
end

---@param host_check fun():boolean 判断本地是否为房主
function module.set_host_checker(host_check)
    module.is_host = host_check
end

module.is_host = function()
    return true
end

module.handle_result = create_result

JiuDou.publish("gameplay.equipment.drop", module)
return module
