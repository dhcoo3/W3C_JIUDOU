--- PVE 刷怪业务入口。
--- 负责基于同步种子确定性生成怪物变体、固定节拍复活与区域内 AI。
local jass = J.Common
local config = JiuDou.module("gameplay.monster.config")
local random = JiuDou.module("gameplay.monster.random")
local damage_numbers = JiuDou.module("gameplay.combat.damage_numbers")
local damage = JiuDou.module("gameplay.combat.damage")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local gold = JiuDou.module("gameplay.gold.main")
local experience = JiuDou.module("gameplay.experience.main")
local special_spawn = JiuDou.module("gameplay.monster.special_spawn")
local timeline_service = JiuDou.module("gameplay.monster.timeline")
local initial_queue = JiuDou.module("gameplay.monster.initial_queue")
local chests = JiuDou.module("gameplay.monster.chests")
local cataclysm_ui = JiuDou.module("gameplay.monster.ui.cataclysm")
local special_count_ui = JiuDou.module("gameplay.monster.ui.special_count")
local events = JiuDou.core.events
local disaster = JiuDou.module("gameplay.adventure.disaster")

local module = {}

local NEUTRAL_HOSTILE_PLAYER_ID = 12
local ATTACK_ORDER_ID = 851983
local WALKABLE_PATHING = jass.PATHING_TYPE_WALKABILITY
local NORMAL_SLOT_COUNT = 450
local ELITE_SLOT_COUNT = 27
local INITIAL_SPAWN_BATCH_SIZE = 6
local INITIAL_SPAWN_INTERVAL_SECONDS = 0.04

---@class MonsterSlot
---@field id integer 稳定槽位编号
---@field kind "normal"|"elite"|"boss" 单位类别
---@field blockId integer 所属地图区域
---@field region MonsterRegion 出生区域
---@field rawcode string|nil 当前单位 Rawcode
---@field unit unit|nil 当前单位句柄
---@field random MonsterRandom 槽位独立随机流
---@field affixRandom MonsterRandom 词缀选择专用随机流
---@field generation integer 已创建次数
---@field respawnTick integer|nil 下一次复活的调度 tick
---@field bossSpawnTick integer|nil Boss 固定生成 tick
---@field homeX number|nil 最近出生点 X 坐标
---@field homeY number|nil 最近出生点 Y 坐标
---@field facing number|nil 本次创建使用的朝向，用于跨客户端校验
---@field activeAbilities MonsterActiveAbility[] 自动施放技能
---@field nextAbilityIndex integer 下一次尝试的主动技能下标
---@field nextCastAt table<string, number> 各技能下次可施放的秒数
---@field currentTarget unit|nil 最近攻击目标
---@field eliteAbilityRawcode string|nil 精英本次随机获得的技能，用于跨客户端校验
---@field bossAffix BossAffixConfig|nil Boss 自身携带的天灾词缀
---@field affixId string|nil 本次小怪继承的天灾词缀编号
---@field affixAbilityRawcode string|nil 本次小怪挂载的天灾技能，用于跨客户端校验
---@field affixIndicatorAbilityRawcode string|nil 本次小怪挂载的状态栏图标技能
---@field affixEffect effect|nil 本次小怪的天灾词缀识别特效

local running = false
local timeline = nil
local death_trigger = nil
local scheduler_tick = 0
local pack_notices = {}
local special_peak = 0
local difficulty = nil
local current_army_tier = 1
local refresh_cursor, refreshed = 1, 0
local hero_results = {}
local session_seed_value = nil
local active_player_ids = {}
local special_count = 0
local on_scheduler_tick
local shared_vision_warning_printed = false
local minimap_ping_warning_printed = false
local boss_announcement_warning_printed = false
local boss_affix_effect_warning_printed = false

---@type MonsterSlot[]
local slots = {}
---@type table<unit, MonsterSlot>
local slot_by_unit = {}
---@type MonsterSlot[] 动态特殊怪槽位，按来源槽位/代数/类别/子序号稳定排序
local special_slots = {}
---@type table<unit, MonsterSlot>
local special_slot_by_unit = {}

local function rawcode_to_unit_id(rawcode)
    local first_byte, second_byte, third_byte, fourth_byte = string.byte(rawcode, 1, 4)
    if first_byte == nil or second_byte == nil or third_byte == nil or fourth_byte == nil then
        return nil
    end
    return first_byte * 0x1000000
        + second_byte * 0x10000
        + third_byte * 0x100
        + fourth_byte
end

local function is_alive(unit_handle)
    return unit_handle ~= nil and jass.GetWidgetLife(unit_handle) > 0.405
end

local function is_inside_region(region, x, y)
    return x >= region.minX and x <= region.maxX and y >= region.minY and y <= region.maxY
end

local function squared_distance(x1, y1, x2, y2)
    local dx = x1 - x2
    local dy = y1 - y2
    return dx * dx + dy * dy
end

local function seconds_to_ticks(seconds)
    return math.ceil(seconds / config.SETTINGS.schedulerIntervalSeconds)
end

local function get_random_point(region, rng, accepts)
    local inset = config.SETTINGS.pointInset
    local minimum_x = math.ceil(region.minX + inset)
    local maximum_x = math.floor(region.maxX - inset)
    local minimum_y = math.ceil(region.minY + inset)
    local maximum_y = math.floor(region.maxY - inset)
    if minimum_x > maximum_x or minimum_y > maximum_y then
        error("刷怪区域过小，无法取随机坐标：" .. region.name)
    end

    for _ = 1, config.SETTINGS.randomPointAttempts do
        local x = random.next_integer(rng, minimum_x, maximum_x)
        local y = random.next_integer(rng, minimum_y, maximum_y)
        if not jass.IsTerrainPathable(x, y, WALKABLE_PATHING) and (not accepts or accepts(x, y)) then
            return x, y
        end
    end

    if accepts then return nil end
    print("警告：刷怪区域未找到可行走随机点，回退至中心：" .. region.name)
    return (region.minX + region.maxX) * 0.5, (region.minY + region.maxY) * 0.5
end

local function get_nearby_random_point(region, center_x, center_y, rng)
    local inset = config.SETTINGS.pointInset
    local minimum_x = math.ceil(region.minX + inset)
    local maximum_x = math.floor(region.maxX - inset)
    local minimum_y = math.ceil(region.minY + inset)
    local maximum_y = math.floor(region.maxY - inset)
    local radius = config.SETTINGS.specialMonsterSpawnRadius
    for _ = 1, config.SETTINGS.randomPointAttempts do
        local offset_x = random.next_integer(rng, -math.floor(radius), math.floor(radius))
        local offset_y = random.next_integer(rng, -math.floor(radius), math.floor(radius))
        local x = math.max(minimum_x, math.min(maximum_x, math.floor(center_x + offset_x)))
        local y = math.max(minimum_y, math.min(maximum_y, math.floor(center_y + offset_y)))
        if not jass.IsTerrainPathable(x, y, WALKABLE_PATHING) then
            return x, y
        end
    end
    return get_random_point(region, rng)
end

local function create_unit(rawcode, x, y, facing, object_rawcode)
    return config.create_variant_unit(jass.Player(NEUTRAL_HOSTILE_PLAYER_ID), rawcode, x, y, facing, nil, object_rawcode)
end

--- 将 Boss 当前视野共享给本局所有 PVE 玩家。
--- 该原生接口在 Boss 出生、死亡时各调用一次，不需要位置轮询或迷雾刷新。
---@param boss_unit unit
---@param enabled boolean
local function set_boss_shared_vision(boss_unit, enabled)
    if type(jass.UnitShareVision) ~= "function" then
        if not shared_vision_warning_printed then
            print("Boss 视野共享未启用：当前运行时缺少 UnitShareVision 接口")
            shared_vision_warning_printed = true
        end
        return false
    end
    for _, result in ipairs(hero_results) do
        jass.UnitShareVision(boss_unit, jass.Player(result.playerId), enabled)
    end
    return true
end

--- 在所有玩家的小地图上标出本次 Boss 的位置。
--- 仅在 Boss 出现时调用一次；位置来自确定性 Boss 点中心。
---@param x number
---@param y number
local function ping_boss_minimap(x, y)
    if type(jass.PingMinimap) ~= "function" then
        if not minimap_ping_warning_printed then
            print("Boss 小地图提示未启用：当前运行时缺少 PingMinimap 接口")
            minimap_ping_warning_printed = true
        end
        return false
    end
    jass.PingMinimap(x, y, config.SETTINGS.bossMinimapPingSeconds)
    return true
end

--- 向每个客户端的本地玩家显示 Boss 降临公告。
--- 该函数只使用本地文字界面，不读取或写入任何同步游戏状态。
---@param rawcode string
---@param army_tier integer
---@param tier_advanced boolean
local function announce_boss_arrival(rawcode, army_tier, tier_advanced)
    if type(jass.DisplayTimedTextToPlayer) ~= "function" or type(jass.GetLocalPlayer) ~= "function" then
        if not boss_announcement_warning_printed then
            print("Boss 降临公告未启用：当前运行时缺少 DisplayTimedTextToPlayer 或 GetLocalPlayer 接口")
            boss_announcement_warning_printed = true
        end
        return false
    end
    local boss_name = config.get_unit_name(rawcode) or rawcode
    local tier_names = {"一", "二", "三", "四", "五", "六", "七", "八", "九"}
    local tier_name = tier_names[army_tier] or tostring(army_tier)
    local army_message
    if tier_advanced then
        army_message = string.format(
            "天灾BOSS携带更强力的怪物军团降临大地！后续新生的普通怪与精英怪将提升至【%s阶】，请立即前往击杀！",
            tier_name
        )
    else
        army_message = string.format(
            "天灾BOSS携带更强力的怪物军团降临大地！后续新生的普通怪与精英怪已达到最高【%s阶】，请立即前往击杀！",
            tier_name
        )
    end
    local message = string.format(
        "【%s】·天灾降临！%s",
        boss_name,
        army_message
    )
    jass.DisplayTimedTextToPlayer(
        jass.GetLocalPlayer(),
        0,
        0,
        config.SETTINGS.bossAnnouncementSeconds,
        message
    )
    return true
end

--- 按 Boss 槽位稳定顺序收集当前存活 Boss 的词缀池。
--- 已生成的小怪不会重新读取此池，因此 Boss 死亡只影响后续刷新的单位。
---@return BossAffixConfig[] affixes 当前可继承的词缀
local function collect_alive_boss_affixes()
    local affixes = {}
    for _, boss_slot in ipairs(slots) do
        if boss_slot.kind == "boss" and is_alive(boss_slot.unit) then
            local affix = boss_slot.bossAffix
            if affix == nil then
                error("存活 Boss 缺少天灾词缀：" .. tostring(boss_slot.rawcode))
            end
            table.insert(affixes, affix)
        end
    end
    return affixes
end

--- 销毁一个槽位的天灾词缀识别特效。
--- 特效仅服务显示，绝不参与随机数、调度或其他同步状态。
---@param slot MonsterSlot
local function clear_boss_affix_effect(slot)
    if slot.affixEffect == nil then
        return
    end
    if type(jass.DestroyEffect) == "function" then
        jass.DestroyEffect(slot.affixEffect)
    end
    slot.affixEffect = nil
end

--- 为已继承天灾词缀的小怪添加持续识别特效。
---@param slot MonsterSlot
---@param unit_handle unit
local function add_boss_affix_effect(slot, unit_handle)
    if type(jass.AddSpecialEffectTarget) ~= "function" then
        if not boss_affix_effect_warning_printed then
            print("Boss 词缀特效未启用：当前运行时缺少 AddSpecialEffectTarget 接口")
            boss_affix_effect_warning_printed = true
        end
        return
    end
    local effect_handle = jass.AddSpecialEffectTarget(
        config.SETTINGS.bossAffixEffectModel,
        unit_handle,
        config.SETTINGS.bossAffixEffectAttachment
    )
    if effect_handle == nil then
        if not boss_affix_effect_warning_printed then
            print("Boss 词缀特效创建失败：" .. config.SETTINGS.bossAffixEffectModel)
            boss_affix_effect_warning_printed = true
        end
        return
    end
    slot.affixEffect = effect_handle
end

--- 为新创建的普通怪或精英添加一个来自当前存活 Boss 池的词缀。
--- 词缀随机流独立于位置、精英技能随机流；只有池中至少两项时才消费随机数。
---@param slot MonsterSlot 小怪稳定槽位
---@param unit_handle unit 刚创建的单位
---@param rawcode string 小怪 Rawcode
local function apply_boss_affix(slot, unit_handle, rawcode)
    clear_boss_affix_effect(slot)
    slot.affixId = nil
    slot.affixAbilityRawcode = nil
    slot.affixIndicatorAbilityRawcode = nil
    if slot.kind == "boss" then
        return
    end

    local affixes = collect_alive_boss_affixes()
    if #affixes == 0 then
        return
    end
    local affix = affixes[1]
    if #affixes > 1 then
        local affix_index = random.next_integer(slot.affixRandom, 1, #affixes)
        affix = affixes[affix_index]
    end
    local ability_rawcode, ability_level, refill_life = config.get_boss_affix_ability(
        affix,
        rawcode,
        difficulty
    )
    if ability_rawcode == nil or ability_level == nil then
        error("Boss 词缀技能映射缺失：词缀=" .. tostring(affix.affixId) .. "，单位=" .. rawcode)
    end
    local ability_id = rawcode_to_unit_id(ability_rawcode)
    if ability_id == nil or not jass.UnitAddAbility(unit_handle, ability_id) then
        error("Boss 词缀技能添加失败：词缀=" .. tostring(affix.affixId) .. "，技能=" .. ability_rawcode)
    end
    jass.SetUnitAbilityLevel(unit_handle, ability_id, ability_level)
    if refill_life then
        if type(jass.GetUnitState) ~= "function" or jass.UNIT_STATE_MAX_LIFE == nil then
            error("Boss 生命词缀需要 GetUnitState 与 UNIT_STATE_MAX_LIFE 接口")
        end
        local maximum_life = jass.GetUnitState(unit_handle, jass.UNIT_STATE_MAX_LIFE)
        jass.SetUnitState(unit_handle, jass.UNIT_STATE_LIFE, maximum_life)
    end
    local indicator_rawcode = config.get_boss_affix_indicator(affix)
    local indicator_id = rawcode_to_unit_id(indicator_rawcode or "")
    if indicator_id == nil or not jass.UnitAddAbility(unit_handle, indicator_id) then
        error("Boss 词缀状态栏图标技能添加失败：词缀=" .. tostring(affix.affixId)
            .. "，技能=" .. tostring(indicator_rawcode))
    end
    jass.SetUnitAbilityLevel(unit_handle, indicator_id, 1)
    slot.affixId = affix.affixId
    slot.affixAbilityRawcode = ability_rawcode
    slot.affixIndicatorAbilityRawcode = indicator_rawcode
    add_boss_affix_effect(slot, unit_handle)
end

local function retire(slot)
    local unit = slot.unit
    slot_by_unit[unit] = nil
    gold.unregister_monster(unit)
    experience.unregister_monster(unit)
    if damage.unregister_target then damage.unregister_target(unit) end
    clear_boss_affix_effect(slot)
    jass.RemoveUnit(unit)
    refreshed = refreshed + 1
end

local function apply_trait(unit, trait, elite)
    if trait == "swift" then
        if jass.GetUnitMoveSpeed then jass.SetUnitMoveSpeed(unit, jass.GetUnitMoveSpeed(unit) * 1.20) end
        jass.SetUnitVertexColor(unit, 155, 220, 255, 255)
    elseif trait == "heavy" or elite then
        local base = math.floor(jass.GetUnitState(unit, jass.UNIT_STATE_MAX_LIFE))
        local abilities = JiuDou.config.equipment and JiuDou.config.equipment.statAbilities
        if abilities and projector.apply_life_projection then
            local bonus = elite and config.elite_life(base, current_army_tier, trait == "veteran") - base
                or math.floor(base * 35 / 100)
            local ok = projector.apply_life_projection(unit, abilities, bonus, 0, base)
            local life = math.floor(jass.GetUnitState(unit, jass.UNIT_STATE_MAX_LIFE))
            if not ok or life ~= base + bonus then
                print(string.format("JD_BALANCE v=1 kind=projection_error tick=%d trait=%s target=%d actual=%d",
                    scheduler_tick, trait or "elite", base + bonus, life))
            end
        end
        if not trait then return end
        jass.SetUnitScale(unit, 1.15, 1.15, 1.15)
        jass.SetUnitVertexColor(unit, 255, 192, 112, 255)
    end
end

local function register_unit(slot, unit_handle, rawcode, x, y, facing, active_abilities, elite_ability_rawcode, trait)
    if slot.unit then retire(slot) end
    apply_boss_affix(slot, unit_handle, rawcode)
    if trait or slot.kind == "elite" then apply_trait(unit_handle, trait, slot.kind == "elite") end
    slot.tier, slot.trait, slot.lastAction = current_army_tier, trait, scheduler_tick
    slot.unit = unit_handle
    slot.rawcode = rawcode
    slot.homeX = x
    slot.homeY = y
    slot.facing = facing
    slot.activeAbilities = active_abilities
    slot.nextAbilityIndex = 1
    slot.nextCastAt = {}
    slot.currentTarget = nil
    slot.eliteAbilityRawcode = elite_ability_rawcode
    slot.respawnTick = nil
    slot.generation = slot.generation + 1
    if slot.kind == "special_gold" or slot.kind == "special_experience" then
        special_slot_by_unit[unit_handle] = slot
    else
        slot_by_unit[unit_handle] = slot
    end
    damage_numbers.register_target(unit_handle, slot.kind == "boss", JiuDou.config.units[rawcode].def)
    local max_life = 1
    if type(jass.GetUnitState) == "function" and jass.UNIT_STATE_MAX_LIFE ~= nil then
        max_life = math.max(1, math.floor(tonumber(jass.GetUnitState(unit_handle, jass.UNIT_STATE_MAX_LIFE)) or 1))
    end
    if slot.kind == "special_gold" then
        gold.register_monster(unit_handle, "normal", rawcode, slot.generation, max_life)
    elseif slot.kind == "special_experience" then
        experience.register_monster(
            unit_handle,
            "normal",
            rawcode,
            slot.generation,
            max_life
        )
    else
        gold.register_monster(unit_handle, slot.kind, rawcode, slot.generation, max_life)
        experience.register_monster(unit_handle, slot.kind, rawcode, slot.generation, max_life)
    end
end

local function spawn_normal(slot)
    local tier_units = config.get_tier_units(current_army_tier)
    if tier_units == nil then error("普通怪阶位模板缺失：阶数=" .. tostring(current_army_tier)) end
    local rawcode = tier_units.normalRangedRawcode
    local melee = random.next_integer(slot.random, 1, 100) <= (current_army_tier >= 6 and 65 or config.SETTINGS.normalMeleeChance)
    if melee then
        rawcode = tier_units.normalMeleeRawcode
    end
    local object_rawcode = slot.region[melee and "meleeObject" or "rangedObject"]
    if not object_rawcode then error("区域普通兵物编缺失：区域=" .. tostring(slot.blockId)) end
    rawcode = config.get_variant_rawcode(rawcode, difficulty)
    if rawcode == nil then error("普通怪难度变体缺失：区域=" .. tostring(slot.blockId)) end
    local x, y = slot.homeX, slot.homeY
    if not slot.unit then x, y = get_random_point(slot.region, slot.random) end
    local facing = random.next_integer(slot.random, 0, 359)
    local unit_handle = create_unit(rawcode, x, y, facing, object_rawcode)
    if not unit_handle or unit_handle == 0 then
        if slot.unit then return false end
        error("普通怪创建失败：" .. rawcode)
    end
    -- 普通怪的索敌和回位使用九域边界，避免中立生物的原生索敌和警戒范围抢回命令。
    if type(jass.SetUnitAcquireRange) == "function" then
        jass.SetUnitAcquireRange(unit_handle, 0)
    end
    if type(jass.SetUnitCreepGuard) == "function" then
        jass.SetUnitCreepGuard(unit_handle, false)
    end
    if type(jass.RemoveGuardPosition) == "function" then
        jass.RemoveGuardPosition(unit_handle)
    end
    local trait
    if melee and current_army_tier >= 4 then
        local roll = random.next_integer(slot.rankRandom, 1, 100)
        if roll <= 10 then trait = "swift"
        elseif roll <= 20 and current_army_tier >= 5 then trait = "heavy" end
    end
    register_unit(slot, unit_handle, rawcode, x, y, facing, {}, nil, trait)
    slot.spawnRawcode = object_rawcode
    return true
end

local function spawn_elite(slot)
    local tier_units = config.get_tier_units(current_army_tier)
    if tier_units == nil then error("精英怪阶位模板缺失：阶数=" .. tostring(current_army_tier)) end
    local x, y = slot.homeX, slot.homeY
    if not slot.unit then x, y = get_random_point(slot.region, slot.random) end
    local ability_index = random.next_integer(slot.random, 1, #config.ELITE_ABILITY_RAWCODES)
    local ability_rawcode = config.ELITE_ABILITY_RAWCODES[ability_index]
    local base_rawcode = tier_units.eliteRawcode
    local rawcode = config.get_variant_rawcode(base_rawcode, difficulty)
    if rawcode == nil then error("精英怪难度变体缺失：" .. tostring(base_rawcode)) end
    local facing = random.next_integer(slot.random, 0, 359)
    local unit_handle = create_unit(rawcode, x, y, facing)
    if not unit_handle or unit_handle == 0 then
        if slot.unit then return false end
        error("精英创建失败：" .. rawcode)
    end

    local ability_id = rawcode_to_unit_id(ability_rawcode)
    if ability_id == nil or not jass.UnitAddAbility(unit_handle, ability_id) then
        jass.RemoveUnit(unit_handle)
        if slot.unit then return false end
        error("精英技能添加失败：" .. ability_rawcode)
    end
    jass.SetUnitAbilityLevel(unit_handle, ability_id, 1)

    local active_abilities = {}
    local active_ability = config.get_active_ability(ability_rawcode)
    if active_ability ~= nil then
        table.insert(active_abilities, active_ability)
    end
    local trait
    if current_army_tier >= 7 and random.next_integer(slot.rankRandom, 1, 100) <= (current_army_tier - 5) * 10 then
        trait = "veteran"
        if current_army_tier >= 8 and #config.ELITE_ABILITY_RAWCODES > 1 then
            local index = random.next_integer(slot.rankRandom, 1, #config.ELITE_ABILITY_RAWCODES - 1)
            if index >= ability_index then index = index + 1 end
            local second = config.ELITE_ABILITY_RAWCODES[index]
            local second_id = rawcode_to_unit_id(second)
            if second_id and jass.UnitAddAbility(unit_handle, second_id) then
                jass.SetUnitAbilityLevel(unit_handle, second_id, 1)
                ability_rawcode = ability_rawcode .. "+" .. second
                local active = config.get_active_ability(second)
                if active then active_abilities[#active_abilities + 1] = active end
            end
        end
    end
    register_unit(
        slot,
        unit_handle,
        rawcode,
        x,
        y,
        facing,
        active_abilities,
        ability_rawcode, trait
    )
    events.emit("pve.elite_spawn", {unit = unit_handle, blockId = slot.blockId, id = slot.id})
    return true
end

local function spawn_boss(slot)
    local x = (slot.region.minX + slot.region.maxX) * 0.5
    local y = (slot.region.minY + slot.region.maxY) * 0.5
    local rawcode = config.get_variant_rawcode(slot.rawcode, difficulty)
    if rawcode == nil then error("Boss 难度变体缺失：" .. tostring(slot.rawcode)) end
    local unit_handle = create_unit(rawcode, x, y, 270.0)
    if unit_handle == nil then
        error("Boss 创建失败：" .. rawcode)
    end
    local life = disaster.prepare(slot.blockId, unit_handle, difficulty.variantIndex)
    register_unit(
        slot,
        unit_handle,
        rawcode,
        x,
        y,
        270.0,
        config.get_unit_active_abilities(rawcode),
        nil
    )
    local previous_tier = current_army_tier
    if current_army_tier < config.MAX_MONSTER_TIER then
        current_army_tier = current_army_tier + 1
    end
    set_boss_shared_vision(unit_handle, true)
    ping_boss_minimap(x, y)
    cataclysm_ui.show()
    announce_boss_arrival(rawcode, current_army_tier, current_army_tier > previous_tier)
    events.emit("pve.boss_spawn", {id = slot.blockId, unit = unit_handle, tick = scheduler_tick, life = life})
end

local function special_slot_before(left, right)
    if left.sourceSlotId ~= right.sourceSlotId then return left.sourceSlotId < right.sourceSlotId end
    if left.sourceGeneration ~= right.sourceGeneration then return left.sourceGeneration < right.sourceGeneration end
    if left.branchOrder ~= right.branchOrder then return left.branchOrder < right.branchOrder end
    return left.childIndex < right.childIndex
end

local function new_special_slot(source_slot, special_kind, branch_order, child_index, region)
    local stable_key = (
        source_slot.id * 104729
        + source_slot.generation * 13007
        + branch_order * 997
        + child_index * 31
    ) % 1000000000
    return {
        id = source_slot.id,
        kind = special_kind,
        blockId = source_slot.blockId,
        region = region,
        rawcode = special_kind == "special_gold"
            and config.SPECIAL_GOLD_RAWCODE
            or config.SPECIAL_EXPERIENCE_RAWCODE,
        unit = nil,
        random = random.create(random.derive_seed(session_seed_value, 1000000000 + stable_key)),
        affixRandom = random.create(random.derive_seed(session_seed_value, 2000000000 + stable_key)),
        specialRandom = source_slot.specialRandom,
        generation = 0,
        respawnTick = nil,
        expiresTick = scheduler_tick + seconds_to_ticks(config.SETTINGS.specialMonsterLifetimeSeconds),
        sourceSlotId = source_slot.id,
        sourceGeneration = source_slot.generation,
        branchOrder = branch_order,
        childIndex = child_index,
        homeX = nil,
        homeY = nil,
        facing = nil,
        activeAbilities = {},
        nextAbilityIndex = 1,
        nextCastAt = {},
        currentTarget = nil,
        eliteAbilityRawcode = nil,
        affixId = nil,
        affixAbilityRawcode = nil,
        affixIndicatorAbilityRawcode = nil,
        affixEffect = nil,
    }
end

local function insert_special_slot(slot)
    local insert_index = #special_slots + 1
    for index, existing in ipairs(special_slots) do
        if special_slot_before(slot, existing) then
            insert_index = index
            break
        end
    end
    table.insert(special_slots, insert_index, slot)
end

local update_special_count

local function remove_special_slot(slot, despawn_alive)
    local unit_handle = slot.unit
    if unit_handle ~= nil then
        special_slot_by_unit[unit_handle] = nil
        if damage.unregister_target then damage.unregister_target(unit_handle) end
        clear_boss_affix_effect(slot)
        if despawn_alive and is_alive(unit_handle) then
            gold.unregister_monster(unit_handle)
            experience.unregister_monster(unit_handle)
            if type(jass.RemoveUnit) == "function" then jass.RemoveUnit(unit_handle) end
        end
    end
    slot.unit = nil
    slot.currentTarget = nil
    for index, existing in ipairs(special_slots) do
        if existing == slot then
            table.remove(special_slots, index)
            break
        end
    end
    special_count = math.max(0, special_count - 1)
    update_special_count()
end

update_special_count = function()
    special_count_ui.set_count(special_count)
end

-- 按玩家合并短时间内的召唤，避免大范围清怪刷掉任务和祝福提示。
local function queue_notice(id, kind, count)
    if id == nil then return end
    local notice = pack_notices[id]
    if not notice then
        notice = {due = scheduler_tick + seconds_to_ticks(2), gold = 0, experience = 0}
        pack_notices[id] = notice
    end
    if kind == "full" then notice.full = true
    elseif kind == "experience" then notice.experience = notice.experience + count
    else notice.gold = notice.gold + count end
end

local function flush_notices()
    for id = 0, 11 do
        local notice = pack_notices[id]
        if notice and scheduler_tick >= notice.due then
            pack_notices[id] = nil
            local parts = {}
            if notice.gold > 0 then parts[#parts+1] = "金币恶魔 ×" .. notice.gold end
            if notice.experience > 0 then parts[#parts+1] = "经验恶魔 ×" .. notice.experience end
            if notice.full then parts[#parts+1] = "特殊怪已满" end
            special_spawn.show_to_player(id, table.concat(parts, "　"), 2)
        end
    end
end

local function spawn_special_pack(source_slot, pack, killer_player_id, death_x, death_y, region)
    local rawcode
    local unit_kind
    local child_count
    local branch_order
    if pack == "gold" then
        rawcode, unit_kind, child_count, branch_order = config.SPECIAL_GOLD_RAWCODE, "special_gold", 3, 1
    elseif pack == "gold_elite" then
        rawcode, unit_kind, child_count, branch_order = config.SPECIAL_GOLD_RAWCODE, "special_gold", 5, 3
    else
        rawcode, unit_kind, child_count, branch_order = config.SPECIAL_EXPERIENCE_RAWCODE, "special_experience", 3, 2
    end
    if special_count + child_count > config.SETTINGS.specialMonsterMaxAlive then
        return false
    end

    for child_index = 1, child_count do
        local x, y = get_nearby_random_point(region, death_x, death_y, source_slot.specialRandom)
        local facing = random.next_integer(source_slot.specialRandom, 0, 359)
        local slot = new_special_slot(source_slot, unit_kind, branch_order, child_index, region)
        local variant_rawcode = config.get_variant_rawcode(rawcode, difficulty)
        if variant_rawcode == nil then error("特殊怪难度变体缺失：" .. rawcode) end
        local unit_handle = create_unit(variant_rawcode, x, y, facing)
        if unit_handle == nil then error("特殊怪创建失败：" .. variant_rawcode) end
        register_unit(slot, unit_handle, variant_rawcode, x, y, facing, {}, nil)
        insert_special_slot(slot)
        special_count = special_count + 1
        special_peak = math.max(special_peak, special_count)
    end
    update_special_count()
    queue_notice(killer_player_id, pack, child_count)
    return true
end

local function get_killer_player_id()
    local killer = type(jass.GetKillingUnit) == "function" and jass.GetKillingUnit() or nil
    if killer == nil or type(jass.GetOwningPlayer) ~= "function" or type(jass.GetPlayerId) ~= "function" then
        return nil
    end
    local player_id = jass.GetPlayerId(jass.GetOwningPlayer(killer))
    return active_player_ids[player_id] and player_id or nil
end

local function try_special_summons(source_slot, dying_unit)
    if source_slot.kind ~= "normal" and source_slot.kind ~= "elite" then return end
    local killer_player_id = get_killer_player_id()
    local packs = special_spawn.roll_death(source_slot.kind, killer_player_id, source_slot.specialRandom)
    if #packs == 0 then return end
    local block = config.get_block(source_slot.blockId)
    if block == nil then error("特殊怪出生区域配置缺失：" .. tostring(source_slot.blockId)) end
    local death_x = jass.GetUnitX(dying_unit)
    local death_y = jass.GetUnitY(dying_unit)
    local capacity_blocked = false
    for _, pack in ipairs(packs) do
        if not spawn_special_pack(source_slot, pack, killer_player_id, death_x, death_y, block.region) then
            capacity_blocked = true
        end
    end
    if capacity_blocked then
        queue_notice(killer_player_id, "full")
    end
end

local function new_slot(id, kind, block_id, region, session_seed)
    return {
        id = id,
        kind = kind,
        blockId = block_id,
        region = region,
        rawcode = nil,
        unit = nil,
        random = random.create(random.derive_seed(session_seed, id)),
        affixRandom = random.create(random.derive_seed(session_seed, 10000 + id)),
        specialRandom = random.create(random.derive_seed(session_seed, 20000 + id)),
        rankRandom = random.create(random.derive_seed(session_seed, 30000 + id)),
        generation = 0,
        respawnTick = nil,
        bossSpawnTick = nil,
        homeX = nil,
        homeY = nil,
        facing = nil,
        activeAbilities = {},
        nextAbilityIndex = 1,
        nextCastAt = {},
        currentTarget = nil,
        eliteAbilityRawcode = nil,
        bossAffix = nil,
        affixId = nil,
        affixAbilityRawcode = nil,
        affixIndicatorAbilityRawcode = nil,
    }
end

local function create_slots(session_seed)
    slots = {}
    slot_by_unit = {}
    special_slots = {}
    special_slot_by_unit = {}
    special_count = 0
    local slot_id = 0
    for _, block in ipairs(config.BLOCKS) do
        for _ = 1, config.SETTINGS.normalCountPerBlock do
            slot_id = slot_id + 1
            table.insert(slots, new_slot(slot_id, "normal", block.id, block.region, session_seed))
        end
    end
    for _, point in ipairs(config.ELITE_POINTS) do
        slot_id = slot_id + 1
        local slot = new_slot(slot_id, "elite", point.blockId, point.region, session_seed)
        table.insert(slots, slot)
    end
    for _, point in ipairs(config.BOSS_POINTS) do
        slot_id = slot_id + 1
        local slot = new_slot(slot_id, "boss", point.blockId, point.region, session_seed)
        slot.rawcode = point.bossRawcode
        slot.bossAffix = config.get_boss_affix(slot.rawcode)
        if slot.bossAffix == nil then
            error("Boss 槽位缺少天灾词缀：" .. slot.rawcode)
        end
        slot.bossSpawnTick = seconds_to_ticks(config.SETTINGS.bossSpawnIntervalSeconds * point.id)
        table.insert(slots, slot)
    end
    if slot_id ~= NORMAL_SLOT_COUNT + ELITE_SLOT_COUNT + #config.BOSS_POINTS then
        error("刷怪槽位数量异常")
    end
end

local function on_monster_death()
    if not running then return end
    local dying_unit = jass.GetDyingUnit()
    if chests.on_death(dying_unit, scheduler_tick) then return end
    local special_slot = special_slot_by_unit[dying_unit]
    if special_slot ~= nil then
        events.emit("pve.special_death", {kind = special_slot.kind, playerId = get_killer_player_id(), rawcode = special_slot.rawcode})
        remove_special_slot(special_slot, false)
        return
    end
    local slot = slot_by_unit[dying_unit]
    if slot == nil then
        return
    end
    slot_by_unit[dying_unit] = nil
    if damage.unregister_target then damage.unregister_target(dying_unit) end
    local killer_id = get_killer_player_id()
    try_special_summons(slot, dying_unit)
    clear_boss_affix_effect(slot)
    slot.unit = nil
    slot.currentTarget = nil
    if slot.kind == "boss" then
        set_boss_shared_vision(dying_unit, false)
    elseif slot.kind == "normal" then
        slot.respawnTick = scheduler_tick + seconds_to_ticks(config.SETTINGS.normalRespawnSeconds)
    elseif slot.kind == "elite" then
        slot.respawnTick = scheduler_tick + seconds_to_ticks(config.SETTINGS.eliteRespawnSeconds)
    end
    events.emit("pve.monster_death", {
        kind = slot.kind, blockId = slot.blockId, playerId = killer_id,
        unit = dying_unit, rawcode = slot.rawcode, slotId = slot.id, generation = slot.generation,
        tier = slot.tier, trait = slot.trait, tick = scheduler_tick,
        x = jass.GetUnitX(dying_unit), y = jass.GetUnitY(dying_unit),
    })
end

local function collect_heroes()
    local heroes = {}
    for _, result in ipairs(hero_results) do
        if is_alive(result.unit) then
            table.insert(heroes, result.unit)
        end
    end
    return heroes
end

local function find_target(slot, heroes)
    local unit_x = jass.GetUnitX(slot.unit)
    local unit_y = jass.GetUnitY(slot.unit)
    local closest = nil
    local closest_distance = nil
    for _, hero in ipairs(heroes) do
        local hero_x = jass.GetUnitX(hero)
        local hero_y = jass.GetUnitY(hero)
        if is_inside_region(slot.region, hero_x, hero_y) then
            local distance = squared_distance(unit_x, unit_y, hero_x, hero_y)
            if closest_distance == nil or distance < closest_distance then
                closest = hero
                closest_distance = distance
            end
        end
    end
    return closest, closest_distance or 0
end

local function collect_heroes_by_block()
    local by_block = {}
    -- hero_results 已按玩家编号排序。等距时保留先遍历到的目标。
    for _, result in ipairs(hero_results) do
        local unit = result.unit
        if is_alive(unit)
            and jass.GetPlayerSlotState(jass.Player(result.playerId)) == jass.PLAYER_SLOT_STATE_PLAYING then
            local x, y = jass.GetUnitX(unit), jass.GetUnitY(unit)
            for _, block in ipairs(config.BLOCKS) do
                if is_inside_region(block.region, x, y) then
                    local candidates = by_block[block.id] or {}
                    candidates[#candidates + 1] = {unit = unit, x = x, y = y}
                    by_block[block.id] = candidates
                    break
                end
            end
        end
    end
    return by_block
end

local function update_normal_ai(slot, candidates)
    local unit = slot.unit
    local x, y = jass.GetUnitX(unit), jass.GetUnitY(unit)
    local target, nearest = nil, math.huge
    if candidates then
        for _, hero in ipairs(candidates) do
            local distance = squared_distance(x, y, hero.x, hero.y)
            if distance < nearest then
                target, nearest = hero.unit, distance
            end
        end
    end
    local order = type(jass.GetUnitCurrentOrder) == "function" and jass.GetUnitCurrentOrder(unit)
    if target then
        slot.lastAction = scheduler_tick
        local interrupted = order and order ~= ATTACK_ORDER_ID
        if (slot.currentTarget ~= target or interrupted) and jass.IssueTargetOrder(unit, "attack", target) then
            slot.currentTarget = target
        end
    elseif slot.currentTarget or (order == 0 and squared_distance(x, y, slot.homeX, slot.homeY) > 64 * 64) then
        if jass.IssuePointOrder(unit, "move", slot.homeX, slot.homeY) then
            slot.currentTarget = nil
        end
    end
end

local function try_cast_ability(slot, target, target_distance, elapsed_seconds)
    local ability_count = #slot.activeAbilities
    for offset = 0, ability_count - 1 do
        local index = ((slot.nextAbilityIndex - 1 + offset) % ability_count) + 1
        local ability = slot.activeAbilities[index]
        if elapsed_seconds >= (slot.nextCastAt[ability.rawcode] or 0)
            and target_distance <= ability.range * ability.range then
            local issued = false
            if ability.targetType == "point" then
                issued = jass.IssuePointOrder(slot.unit, ability.order, jass.GetUnitX(target), jass.GetUnitY(target))
            elseif ability.targetType == "unit" then
                issued = jass.IssueTargetOrder(slot.unit, ability.order, target)
            else
                issued = jass.IssueImmediateOrder(slot.unit, ability.order)
            end
            slot.nextAbilityIndex = (index % ability_count) + 1
            if issued then
                slot.nextCastAt[ability.rawcode] = elapsed_seconds + ability.cooldown
                return true
            end
        end
    end
    return false
end

local function update_ai()
    local heroes = collect_heroes()
    local heroes_by_block = collect_heroes_by_block()
    local elapsed_seconds = scheduler_tick * config.SETTINGS.schedulerIntervalSeconds
    for index = 1, NORMAL_SLOT_COUNT do
        local slot = slots[index]
        if is_alive(slot.unit) then
            update_normal_ai(slot, heroes_by_block[slot.blockId])
        end
    end
    for index = NORMAL_SLOT_COUNT + 1, #slots do
        local slot = slots[index]
        if is_alive(slot.unit) then
            local target, target_distance = find_target(slot, heroes)
            if target == nil then
                if slot.currentTarget ~= nil then
                    jass.IssuePointOrder(slot.unit, "move", slot.homeX, slot.homeY)
                    slot.currentTarget = nil
                end
            else
                slot.lastAction = scheduler_tick
                if slot.currentTarget ~= target then
                    jass.IssueTargetOrder(slot.unit, "attack", target)
                    slot.currentTarget = target
                end
                if try_cast_ability(slot, target, target_distance, elapsed_seconds) then
                    slot.currentTarget = nil
                end
            end
        end
    end
    for _, slot in ipairs(special_slots) do
        if is_alive(slot.unit) then
            local target = find_target(slot, heroes)
            if target == nil then
                if slot.currentTarget ~= nil then
                    jass.IssuePointOrder(slot.unit, "move", slot.homeX, slot.homeY)
                    slot.currentTarget = nil
                end
            elseif slot.currentTarget ~= target then
                jass.IssueTargetOrder(slot.unit, "attack", target)
                slot.currentTarget = target
            end
        end
    end
end

-- 只更新脱战的旧兵。检查旧位置及出生点，精英所属区取整块地图而非小出生矩形。
local function refreshable(slot, heroes)
    if not slot.tier or slot.tier > current_army_tier - 2 or slot.currentTarget
        or scheduler_tick - slot.lastAction < seconds_to_ticks(6) or not is_alive(slot.unit) then return false end
    local x, y = jass.GetUnitX(slot.unit), jass.GetUnitY(slot.unit)
    local region = config.BLOCKS[slot.blockId].region
    for _, hero in ipairs(heroes) do
        local hx, hy = jass.GetUnitX(hero), jass.GetUnitY(hero)
        if is_inside_region(region, hx, hy) or squared_distance(x, y, hx, hy) < 1800 * 1800
            or squared_distance(slot.homeX, slot.homeY, hx, hy) < 1800 * 1800 then return false end
    end
    return true
end

local function refresh_old_slots()
    if current_army_tier < 3 then return end
    local heroes = collect_heroes()
    if #heroes == 0 then return end
    local changed = 0
    for _ = 1, 8 do
        local slot = slots[refresh_cursor]
        refresh_cursor = refresh_cursor % (NORMAL_SLOT_COUNT + ELITE_SLOT_COUNT) + 1
        if refreshable(slot, heroes) then
            local spawn = slot.kind == "normal" and spawn_normal or spawn_elite
            if spawn(slot) then changed = changed + 1 end
            if changed >= 2 then break end
        end
    end
end

local function process_special_expirations()
    local index = 1
    while index <= #special_slots do
        local slot = special_slots[index]
        if slot.expiresTick ~= nil and slot.expiresTick <= scheduler_tick then
            remove_special_slot(slot, true)
        else
            index = index + 1
        end
    end
end

local function process_due_spawns()
    process_special_expirations()
    for _, slot in ipairs(slots) do
        if slot.kind == "boss" and slot.bossSpawnTick ~= nil and slot.bossSpawnTick <= scheduler_tick then
            slot.bossSpawnTick = nil
            spawn_boss(slot)
        end
    end
    for _, slot in ipairs(slots) do
        if slot.respawnTick ~= nil and slot.respawnTick <= scheduler_tick then
            if slot.kind == "normal" then
                spawn_normal(slot)
            elseif slot.kind == "elite" then
                spawn_elite(slot)
            end
        end
    end
end

local function start_scheduler()
    if timeline == nil or not timeline:start_scheduler(config.SETTINGS.schedulerIntervalSeconds, on_scheduler_tick) then
        error("PVE 刷怪系统启动失败：无法创建固定调度计时器")
    end
    print(string.format(
        "PVE 刷怪系统已启动：单位属性来自 unit.xlsx 最终变体，难度=%d，模式=%d，普通怪=%d，精英=%d",
        difficulty.level,
        difficulty.modeId,
        NORMAL_SLOT_COUNT,
        ELITE_SLOT_COUNT
    ))
end

local function finish_initial_spawn()
    print("PVE 首波怪物分帧生成完成")
    print("PVE 刷怪状态摘要：" .. module.get_state_summary())
end

local function spawn_initial_slot(slot)
    if slot.kind == "normal" then
        spawn_normal(slot)
    else
        spawn_elite(slot)
    end
end

local function start_initial_spawn()
    local initial_spawn_queue = initial_queue.build(
        slots,
        hero_results,
        NORMAL_SLOT_COUNT + ELITE_SLOT_COUNT
    )
    if timeline == nil or not timeline:start_initial_batches(
        initial_spawn_queue,
        INITIAL_SPAWN_BATCH_SIZE,
        INITIAL_SPAWN_INTERVAL_SECONDS,
        spawn_initial_slot,
        finish_initial_spawn
    ) then
        error("PVE 刷怪系统启动失败：无法创建首波分帧计时器")
    end
    print(string.format(
        "PVE 首波怪物开始分帧生成：共%d只，每批%d只，优先玩家所在区域",
        #initial_spawn_queue,
        INITIAL_SPAWN_BATCH_SIZE
    ))
end

on_scheduler_tick = function()
    scheduler_tick = scheduler_tick + 1
    flush_notices()
    process_due_spawns()
    chests.tick(scheduler_tick)
    if scheduler_tick % seconds_to_ticks(config.SETTINGS.aiIntervalSeconds) == 0 then
        update_ai()
    end
    refresh_old_slots()
    events.emit("pve.tick", {tick = scheduler_tick, elapsed = scheduler_tick * config.SETTINGS.schedulerIntervalSeconds})
end

local function hash_text(value, seed)
    local hash = seed
    for index = 1, #value do
        hash = (hash * 65599 + string.byte(value, index)) % 2147483647
    end
    return hash
end

--- 返回可在多个客户端控制台比对的确定性槽位摘要。
--- 摘要不包含单位句柄、当前位置或目标等会随战斗变化的数据，只包含槽位生成结果与调度状态。
---@return string summary 当前槽位状态摘要
function module.get_state_summary()
    local hash = hash_text(tostring(refresh_cursor), 5381)
    local normal_alive = 0
    local elite_alive = 0
    local boss_alive = 0
    local special_alive = 0
    for _, slot in ipairs(slots) do
        if is_alive(slot.unit) then
            if slot.kind == "normal" then
                normal_alive = normal_alive + 1
            elseif slot.kind == "elite" then
                elite_alive = elite_alive + 1
            else
                boss_alive = boss_alive + 1
            end
        end
        local record = string.format(
            "%d,%s,%d,%s,%.3f,%.3f,%.3f,%s,%s,%s,%s,%d,%d,%d,%d,%d;",
            slot.id,
            slot.kind,
            slot.generation,
            slot.rawcode or "-",
            slot.homeX or 0.0,
            slot.homeY or 0.0,
            slot.facing or 0.0,
            slot.eliteAbilityRawcode or "-",
            slot.affixId or "-",
            slot.affixAbilityRawcode or "-",
            slot.affixIndicatorAbilityRawcode or "-",
            slot.respawnTick or 0,
            slot.bossSpawnTick or 0,
            slot.random.state,
            slot.affixRandom.state,
            slot.specialRandom.state
        )
        hash = hash_text(record, hash)
        hash = hash_text(table.concat({slot.tier or 0, slot.trait or "-", slot.rankRandom.state,
            slot.lastAction or 0, slot.spawnRawcode or "-"}, ","), hash)
    end
    for _, slot in ipairs(special_slots) do
        if is_alive(slot.unit) then special_alive = special_alive + 1 end
        local record = string.format(
            "special,%d,%d,%d,%d,%s,%.3f,%.3f,%s,%s,%d,%d,%d;",
            slot.sourceSlotId,
            slot.sourceGeneration,
            slot.branchOrder,
            slot.childIndex,
            slot.rawcode or "-",
            slot.homeX or 0.0,
            slot.homeY or 0.0,
            slot.affixId or "-",
            slot.affixAbilityRawcode or "-",
            slot.expiresTick or 0,
            slot.random.state,
            slot.affixRandom.state
        )
        hash = hash_text(record, hash)
    end
    return string.format(
        "seed=%d,tick=%d,tier=%d,alive=%d/%d/%d,special=%d/%d,slots=%d+%d,hash=%d,specialPeak=%d",
        session_seed_value or 0,
        scheduler_tick,
        current_army_tier,
        normal_alive,
        elite_alive,
        boss_alive,
        special_alive,
        special_count,
        #slots,
        #special_slots,
        hash, special_peak
    )
end

--- 启动 PVE 的确定性刷怪系统。
---@param selection ModeSelection 已同步的 PVE 模式选择
---@param selections HeroSelectionResult[] 已创建且按玩家编号排序的英雄结果
---@param session_seed integer 随 FINAL 消息同步的本局随机种子
---@return boolean started 是否成功首次启动
function module.start(selection, selections, session_seed)
    if running then
        return false
    end
    local created_difficulty, message = config.create_difficulty(selection)
    if created_difficulty == nil then
        print("PVE 刷怪系统启动失败：" .. tostring(message))
        return false
    end
    if type(session_seed) ~= "number"
        or session_seed ~= math.floor(session_seed)
        or session_seed < 1
        or session_seed > 2147483646 then
        print("PVE 刷怪系统启动失败：随机种子无效")
        return false
    end

    difficulty = created_difficulty
    session_seed_value = math.floor(session_seed)
    hero_results = {}
    active_player_ids = {}
    for _, result in ipairs(selections or {}) do
        if result.unit ~= nil then
            table.insert(hero_results, result)
            active_player_ids[result.playerId] = true
        end
    end
    table.sort(hero_results, function(left, right)
        return left.playerId < right.playerId
    end)

    scheduler_tick = 0
    refresh_cursor, refreshed = 1, 0
    pack_notices = {}
    special_count, special_peak = 0, 0
    current_army_tier = 1
    timeline = timeline_service.create("monster:" .. tostring(session_seed_value))
    if not special_spawn.start(hero_results) then
        print("PVE 刷怪系统启动失败：特殊怪生成概率接口未能启动")
        return false
    end
    create_slots(session_seed)
    special_count_ui.start(config.SETTINGS.specialMonsterMaxAlive)
    update_special_count()
    death_trigger = jass.CreateTrigger()
    local scope = JiuDou.core.lifecycle.acquire("monster.units", function()
        running = false
        chests.stop()
        for _, list in ipairs({slots, special_slots}) do
            for _, slot in ipairs(list) do
                clear_boss_affix_effect(slot)
                if slot.unit ~= nil then jass.RemoveUnit(slot.unit) end
            end
        end
        slots, special_slots, slot_by_unit, special_slot_by_unit = {}, {}, {}, {}
        pack_notices = {}
        special_count = 0
        special_spawn.stop()
        cataclysm_ui.hide()
        special_count_ui.set_count(0)
    end)
    JiuDou.core.resource.trigger(scope, death_trigger)
    local action_listener = events.on("combat.damage", function(report)
        local source, target = slot_by_unit[report.source], slot_by_unit[report.target]
        if source then source.lastAction = scheduler_tick end
        if target then target.lastAction = scheduler_tick end
    end, 90)
    scope:own(function() events.off(action_listener) end)
    jass.TriggerRegisterPlayerUnitEvent(
        death_trigger,
        jass.Player(NEUTRAL_HOSTILE_PLAYER_ID),
        jass.EVENT_PLAYER_UNIT_DEATH,
        nil
    )
    jass.TriggerAddAction(death_trigger, on_monster_death)

    running = true
    chests.start(session_seed_value, jass.Player(NEUTRAL_HOSTILE_PLAYER_ID), get_random_point)
    start_scheduler()
    start_initial_spawn()
    return true
end

-- 与整局清理分开，主线结束后立即停止增援和刷怪计时。
function module.stop_main()
    if not running then return end
    running = false
    if timeline then timeline:stop() end
    JiuDou.core.lifecycle.release("monster.units")
end

-- 只有主线登记的普通怪、精英和首领可获得战印的目标标签。
function module.seal_target(unit)
    local slot=slot_by_unit[unit]
    return slot and slot.kind
end

function module.describe_unit(unit)
    local slot = slot_by_unit[unit] or special_slot_by_unit[unit]
    return slot and slot.rawcode or "other"
end

function module.army_snapshot()
    local result = {tier = current_army_tier, refreshed = refreshed, old = 0, swift = 0, heavy = 0, veteran = 0}
    for _, slot in ipairs(slots) do
        if slot.unit and slot.kind ~= "boss" then
            if slot.tier <= current_army_tier - 2 then result.old = result.old + 1 end
            if slot.trait then result[slot.trait] = result[slot.trait] + 1 end
        end
    end
    return result
end

JiuDou.publish("gameplay.monster.main", module)
return module
