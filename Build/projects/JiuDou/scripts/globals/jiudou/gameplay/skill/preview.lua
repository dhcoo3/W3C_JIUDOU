--- 技能 Tooltip 的运行时预览数据层。
---
--- 这里统一读取当前英雄、技能公式和肉鸽状态，UI 层只负责排版与着色。
--- 伤害计算必须复用 gameplay.combat.skill_damage，不能从静态说明文本反推。
local jass = J.Common
local abilities = JiuDou.config.abilities or {}
local roguelike_data = JiuDou.config.roguelike or {}
local rogue = JiuDou.module("gameplay.rogue.main")
local rogue_config = JiuDou.module("gameplay.rogue.config")
local rogue_state = JiuDou.module("gameplay.rogue.state")
local skill_damage = JiuDou.module("gameplay.combat.skill_damage")
local evolution = JiuDou.module("gameplay.evolution.main")
local houyi = JiuDou.module("gameplay.rogue.skills.houyi")
local bull = JiuDou.module("gameplay.rogue.skills.hero_damage")
local cooldown = JiuDou.module("gameplay.skill.cooldown")

local module = {}

local REDUCTION_KEYS = {
    mana = {"skill_mana_cost_reduction_percent", "mana_cost_reduction_percent"},
}

local DAMAGE_SPECS = {
    {
        label = "伤害",
        attribute_key = "damageAttribute",
        tenth_key = "damageMultiplierTenth",
        hundredth_key = "damageMultiplierHundredth",
    },
    {
        label = "每跳伤害",
        attribute_key = "damageAttribute",
        hundredth_key = "tickDamageMultiplierHundredth",
    },
    {
        label = "额外伤害",
        attribute_key = "procDamageAttribute",
        tenth_key = "procDamageMultiplierTenth",
        hundredth_key = "procDamageMultiplierHundredth",
        bonus_key = "proc_damage_percent_add",
    },
    {
        label = "冰箭伤害",
        attribute_key = "boltDamageAttribute",
        tenth_key = "boltDamageMultiplierTenth",
        hundredth_key = "boltDamageMultiplierHundredth",
    },
    {
        label = "召唤物每次攻击",
        attribute_key = "summonDamageAttribute",
        tenth_key = "summonDamageMultiplierTenth",
        hundredth_key = "summonDamageMultiplierHundredth",
    },
    {
        label = "终箭伤害",
        attribute_key = "damageAttribute",
        tenth_key = "finalDamageMultiplierTenth",
        hundredth_key = "finalDamageMultiplierHundredth",
        bonus_key = "final_damage_percent_add",
    },
}

local function integer(value, fallback)
    local number = tonumber(value)
    if number == nil then
        return fallback
    end
    return math.floor(number)
end

local function nonnegative_integer(value, fallback)
    return math.max(0, integer(value, fallback or 0))
end

local function list_value(value, level)
    if type(value) ~= "table" then
        return tonumber(value)
    end
    if #value == 0 then
        return nil
    end
    return tonumber(value[level] or value[#value])
end

local function description_value(value, level)
    if type(value) == "table" then
        return value[level] or value[#value] or ""
    end
    return value or ""
end

local function ability_level(hero, rawcode)
    if hero == nil or type(jass.GetUnitAbilityLevel) ~= "function" then
        return 0
    end
    if type(rawcode) ~= "string" or #rawcode ~= 4 then
        return 0
    end
    local a, b, c, d = string.byte(rawcode, 1, 4)
    local ability_id = a * 0x1000000 + b * 0x10000 + c * 0x100 + d
    return nonnegative_integer(jass.GetUnitAbilityLevel(hero, ability_id), 0)
end

local function find_runtime(rawcode)
    for hero_rawcode, by_skill in pairs(roguelike_data.skillRuntime or {}) do
        local runtime = by_skill and by_skill[rawcode]
        if runtime ~= nil then
            return hero_rawcode, runtime
        end
    end
    return nil, nil
end

local function safe_rogue_skill_value(hero, rawcode, key)
    if type(rogue.get_skill_value) ~= "function" then
        return 0
    end
    local ok, value = pcall(rogue.get_skill_value, hero, rawcode, key)
    return ok and nonnegative_integer(value, 0) or 0
end

local function safe_rogue_common_value(hero, key)
    if type(rogue.get_common_value) ~= "function" then
        return 0
    end
    local ok, value = pcall(rogue.get_common_value, hero, key)
    return ok and nonnegative_integer(value, 0) or 0
end

local function get_reduction_percent(hero, rawcode, kind)
    local reduction = 0
    for _, key in ipairs(REDUCTION_KEYS[kind] or {}) do
        reduction = math.max(reduction, safe_rogue_skill_value(hero, rawcode, key))
        reduction = math.max(reduction, safe_rogue_common_value(hero, key))
    end
    return math.min(100, reduction)
end

local function apply_percent_reduction(base, reduction, decimals)
    base = math.max(0, tonumber(base) or 0)
    reduction = math.min(100, math.max(0, tonumber(reduction) or 0))
    local scaled = base * (100 - reduction) / 100
    local factor = 10 ^ (decimals or 0)
    return math.max(0, math.floor(scaled * factor + 0.5) / factor)
end

--- 主动冷却与施法结算共用同一缩减比例。被动触发间隔按原值显示。
---@param hero unit
---@param rawcode string
---@param base number
---@return number cooldown
function module.calculate_effective_cooldown(hero, rawcode, base)
    return cooldown.supports(rawcode) and cooldown.seconds(hero, base) or base
end

--- 统一计算有效蓝耗，未来蓝耗减少属性只需写入统一修正键。
---@param hero unit
---@param rawcode string
---@param base number
---@return integer mana_cost
function module.calculate_effective_mana_cost(hero, rawcode, base)
    return math.floor(apply_percent_reduction(base, get_reduction_percent(hero, rawcode, "mana")))
end

local function common_damage_bonus(hero)
    return safe_rogue_common_value(hero, "skill_damage_percent")
end

local function calculate_component(hero, rawcode, runtime, spec, level)
    local attribute_key = spec.attribute_key
    local attribute = runtime[attribute_key]
    if attribute == nil and spec.tenth_key == "finalDamageMultiplierTenth" then
        attribute = runtime.damageAttribute
    end
    if type(attribute) ~= "string" then
        return nil
    end

    local multiplier_hundredth = spec.hundredth_key and list_value(runtime[spec.hundredth_key], level) or nil
    local multiplier_tenth = spec.tenth_key and list_value(runtime[spec.tenth_key], level) or nil
    if multiplier_hundredth == nil and multiplier_tenth == nil then
        return nil
    end

    local bonus = common_damage_bonus(hero)
    if rawcode == "A0N3" and spec.bonus_key == "proc_damage_percent_add" then
        bonus = bonus + houyi.mark_bonus(hero)
    elseif rawcode == "A0N2" and spec.hundredth_key == "damageMultiplierHundredth" then
        bonus = bonus + safe_rogue_skill_value(hero, rawcode, "damage_percent_add")
    elseif spec.bonus_key ~= nil then
        bonus = bonus + safe_rogue_skill_value(hero, rawcode, spec.bonus_key)
    end

    local value
    if multiplier_hundredth ~= nil then
        value = skill_damage.calculate_hundredth(hero, attribute, multiplier_hundredth, bonus)
    else
        value = skill_damage.calculate(hero, attribute, multiplier_tenth, bonus)
    end
    local key
    if rawcode == "A0W2" then key = "slam_power"
    elseif rawcode == "A0B4" then key = "rift_power"
    elseif rawcode == "A0E2" then key = spec.tenth_key == "boltDamageMultiplierTenth" and "bolt_power" or "storm_power"
    end
    if key then value = math.floor(value * (100 + safe_rogue_skill_value(hero, rawcode, key)) / 100) end
    if rawcode == "A0W4" then
        value = skill_damage.apply_percent_bonus(value, safe_rogue_skill_value(hero, "A0W2", "clone_power"))
    end
    local label = spec.label
    if rawcode == "A0N1" then label = "每箭每程"
    elseif rawcode == "A0N2" then label = "金乌每击"
    elseif rawcode == "A0E4" then label = "食尸鬼每击"
    elseif rawcode == "A0B4" then label = "普通反击"
    elseif rawcode == "A0E2" and spec.tenth_key == "boltDamageMultiplierTenth" then
        local fires = evolution.branch(hero, "H0E0") == 2 or safe_rogue_skill_value(hero, rawcode, "expiry_bolt_count_add") > 0
        if evolution.awakened(hero, "H0E0") then
            label = fires and "单支冰箭 / 单次冰爆" or "单次冰爆"
        elseif not fires then
            return nil
        end
    end
    return {
        label = label,
        value = nonnegative_integer(value, 0),
    }
end

local function build_damages(hero, rawcode, runtime, level)
    local damages = {}
    local seen = {}
    for _, spec in ipairs(DAMAGE_SPECS) do
        local component = calculate_component(hero, rawcode, runtime, spec, level)
        if component ~= nil and not seen[component.label] then
            table.insert(damages, component)
            seen[component.label] = true
        end
    end
    if rawcode == "A0N1" and damages[1] then
        local wing = evolution.branch(hero, "H0N0") == 1
        local bonus = safe_rogue_skill_value(hero, rawcode, wing and "wing_power" or "return_power")
        if bonus > 0 then
            damages[1].label = "基础箭"
            table.insert(damages, {label = wing and "扇射侧箭" or "主箭回程",
                value = math.floor(damages[1].value * (100 + bonus) / 100)})
        end
    elseif rawcode == "A0E4" and safe_rogue_skill_value(hero, rawcode, "frost_wyrm_count_add") > 0 then
        local amount = skill_damage.calculate_hundredth(hero, runtime.frostWyrmDamageAttribute or "primary",
            runtime.frostWyrmDamageMultiplierHundredth, common_damage_bonus(hero))
        table.insert(damages, {label = "冰霜巨龙每击", value = amount})
    elseif rawcode == "A0B4" and evolution.branch(hero, "H0B0") == 2 and damages[1] then
        local heavy = 200 + safe_rogue_skill_value(hero, rawcode, "heavy_power")
        table.insert(damages, {label = "蓄势反击", value = math.floor(damages[1].value * heavy / 100)})
    elseif rawcode == "A0W2" and (evolution.branch(hero, "H0W0") == 2 or evolution.awakened(hero, "H0W0")) then
        local r = rogue_config.get_skill_runtime("H0W0", "A0W4")
        local amount = skill_damage.calculate(hero, r.summonDamageAttribute, r.summonDamageMultiplierTenth,
            common_damage_bonus(hero))
        local bonus = safe_rogue_skill_value(hero, rawcode, "clone_power")
        table.insert(damages, {label = "分身每击", value = math.floor(amount * (100 + bonus) / 100)})
    end
    if rawcode == "A0B1" or rawcode == "A0B4" then
        local echo = bull.echo_amount(hero, rawcode)
        if echo > 0 then
            table.insert(damages, {label = rawcode == "A0B1" and "落点余震" or "反击震荡", value = echo})
        end
    end
    return damages
end

local function metric_value(runtime, ability, runtime_key, ability_key, level)
    if runtime[runtime_key] ~= nil then
        return list_value(runtime[runtime_key], level)
    end
    return list_value(ability[ability_key], level)
end

local function build_range(hero, rawcode, runtime, ability, level)
    local distance
    local area
    if runtime.range ~= nil then
        distance = list_value(runtime.range, level)
    elseif runtime.area == nil then
        distance = list_value(ability.Rng, level)
    end
    if runtime.area ~= nil then
        area = list_value(runtime.area, level)
    else
        area = list_value(ability.Area, level)
    end

    if distance ~= nil then
        distance = nonnegative_integer(distance, 0)
        distance = distance + safe_rogue_skill_value(hero, rawcode, "range_add")
    end
    if area ~= nil then
        area = nonnegative_integer(area, 0)
        area = area + safe_rogue_skill_value(hero, rawcode, "area_add")
    end
    if rawcode == "A0N1" then area = runtime.damageRadius
    elseif rawcode == "A0N2" then area = nil
    elseif rawcode == "A0N3" then
        local _, radius = houyi.mark_bonus(hero)
        area = radius
    elseif rawcode == "A0B4" then area = runtime.procArea + safe_rogue_skill_value(hero, rawcode, "proc_radius_add")
    elseif rawcode == "A0B1" or rawcode == "A0B2" then distance = nil
    elseif rawcode == "A0E3" then
        area = runtime.procRadius + safe_rogue_skill_value(hero, rawcode, "proc_radius_add")
    end
    if rawcode == "A0W2" and distance then distance = distance + safe_rogue_skill_value(hero, rawcode, "slam_range") end
    if rawcode == "A0B4" and area then
        area = area + safe_rogue_skill_value(hero, rawcode, "rift_width")
        if bull.status(hero) then area = area + safe_rogue_skill_value(hero, rawcode, "heavy_width") end
    elseif rawcode == "A0E2" and area then area = area + safe_rogue_skill_value(hero, rawcode, "storm_width") end
    if area then area = area + evolution.area_bonus(hero, rawcode) end
    return distance, area
end

-- 原生说明是静态值。按本局选项描述实际命中规则，避免回穿仍显示只能命中一次。
local function describe_skill(hero, rawcode, runtime, level, fallback)
    local function bonus(key) return safe_rogue_skill_value(hero, rawcode, key) end
    if rawcode == "A0N1" then
        local extra, rounds, fan, returns = houyi.q_pattern(hero)
        local hit = returns and "主箭去回各命中一次，侧箭各命中一次。" or "每支箭对同一目标最多命中一次。"
        local marks = ability_level(hero, "A0N3") > 0 and "本次施法每个目标只结算一次日痕。" or "学习金乌灼痕后可附加日痕。"
        local slow = string.format("直接命中使敌人移动速度降低 %d%%，持续 %g 秒。", runtime.slowPercent,
            runtime.slowDurationHundredths / 100)
        return string.format("每轮 %d 支箭，共 %d 轮。", 1 + extra + (fan and 2 or 0), rounds) .. hit .. slow .. marks
    elseif rawcode == "A0N2" then
        local marks = ability_level(hero, "A0N3") > 0 and "每次命中附加一层日痕。" or "学习金乌灼痕后，每次命中附加一层日痕。"
        return string.format("召唤 2 只金乌绕身飞行 %g 秒。每只每 %g 秒向附近敌人发射一枚金羽，命中后造成伤害。",
            runtime.durationHundredths / 100, runtime.attackIntervalHundredths / 100) .. marks
    elseif rawcode == "A0N3" then
        return string.format("普攻与技能叠加日痕，持续 %d 秒。满 %d 层引爆，目标减速 %d%%。",
            runtime.duration, runtime.maxStacks, runtime.slowPercent)
    elseif rawcode == "A0N4" then
        return string.format("外圈落下 %d 支箭，最后一支落在中心，爆炸半径 %d。",
            runtime.projectileCount + bonus("projectile_count_add"), runtime.finalArea)
    elseif rawcode == "A0W1" then
        return string.format("横扫周围最多 %d 名敌人。", runtime.targetCount + bonus("target_count_add"))
    elseif rawcode == "A0W2" then
        return "突进至可行走的落点，对周围敌人造成伤害。"
    elseif rawcode == "A0W3" then
        return string.format("普攻命中叠加战意，最多 %d 层。本技能基础暴击率 %d%%，每层增加 %d 个百分点，持续 %d 秒。暴击时附加伤害。",
            runtime.maxStacks, list_value(runtime.critChance, level),
            list_value(runtime.critPerStack, level) + bonus("crit_per_stack_add"),
            runtime.duration + bonus("duration_add"))
    elseif rawcode == "A0W4" then
        return string.format("击杀时有 %d%% 概率召出 %d 名猴兵，持续 %d 秒。",
            list_value(runtime.chance, level), runtime.summonCount + bonus("summon_count_add"),
            runtime.summonDuration + bonus("summon_duration_add"))
    elseif rawcode == "A0B1" then
        local text = "震击身边敌人并短暂眩晕。"
        if bonus("area_add") > 0 then
            text = text .. string.format("眩晕半径仍为 %d。", abilities.A0B1.Area[level])
        end
        if bonus("echo_multiplier_tenth") > 0 then text = text .. "0.5 秒后在落点追加余震。" end
        if evolution.awakened(hero, "H0B0") then
            local _, hits = bull.status(hero)
            text = text .. string.format("冲撞蓄力 %d/%d，最远 %d，每名敌人只命中一次。",
                hits, evolution.CHARGE_HITS, evolution.CHARGE_RANGE)
        end
        return text
    elseif rawcode == "A0B2" then
        local _, duration, reduction = bull.roar(level, hero)
        local amount = bull.heal_amount(hero, rawcode)
        return "令附近野怪转向攻击自己。" .. (amount > 0 and string.format("恢复 %d 生命。", amount) or "")
            .. (bull.can_mitigate()
            and string.format("自身减伤 %d%%，持续 %d 秒。", reduction, duration)
            or "当前平台不支持额外减伤。")
    elseif rawcode == "A0B3" then
        local reduction, percent = bull.endurance(level)
        local amount, basic = bull.heal_amount(hero, rawcode), bonus("low_basic_percent")
        return string.format("生命低于一半时，每秒恢复 %d%% 最大生命。", percent)
            .. (amount > 0 and string.format("每秒额外恢复 %d 生命。", amount) or "")
            .. (basic > 0 and string.format("普攻加成增加 %d%%。", basic) or "")
            .. (bull.can_mitigate() and string.format("额外减伤 %d%%，与怒吼合计上限 %d%%。", reduction, bull.REDUCTION_CAP)
                or "当前平台不支持额外减伤。")
    elseif rawcode == "A0B4" then
        local next_hit = evolution.branch(hero, "H0B0") == 2 and bull.status(hero) and "下次命中触发蓄势。" or ""
        return "遭到攻击时践踏周围敌人。" .. next_hit
            .. (bonus("echo_multiplier_tenth") > 0 and "命中后 0.5 秒追加震荡。" or "")
    elseif rawcode == "A0E1" then
        return "对自身施放恢复生命，对敌人施放造成伤害。"
    elseif rawcode == "A0E2" then
        local casts = 1 + bonus("extra_tornado_count_add")
        local ticks = math.floor((runtime.durationHundredths + 100 * bonus("storm_time")) / runtime.tickIntervalHundredths)
        local bolts = bonus("expiry_bolt_count_add")
        return string.format("召出 %d 道龙卷，每道每 %g 秒伤害一次，共 %d 次。", casts,
            runtime.tickIntervalHundredths / 100, ticks) .. (bolts > 0 and "每道消散时散射 " .. bolts .. " 支冰箭。" or "")
    elseif rawcode == "A0E3" then
        return string.format("累积 %d 层后，下一次攻击对目标与周围敌人造成额外伤害。", runtime.maxStacks)
    elseif rawcode == "R0E4" then
        return "献祭最近的一只食尸鬼并回复生命，最后一只消失后恢复召唤技能。"
    elseif rawcode == "A0E4" then
        local army = string.format("%d 只食尸鬼", list_value(runtime.summonCount, level) + bonus("summon_count_add"))
        local frost_wyrms = bonus("frost_wyrm_count_add")
        if frost_wyrms > 0 then army = army .. string.format("和 %d 只冰霜巨龙", frost_wyrms) end
        return string.format("召唤 %s，持续 %d 秒。再次施放献祭最近的一只食尸鬼并回复生命。",
            army, list_value(runtime.summonDuration, level))
    end
    return fallback
end

local function build_rogue_effects(hero, hero_rawcode, rawcode)
    local state = type(rogue_state.get_by_hero) == "function" and rogue_state.get_by_hero(hero) or nil
    local result = {}
    if state == nil or type(state.owned) ~= "table" then
        return result
    end
    for _, effect_id in ipairs(rogue_config.get_skill_ids(hero_rawcode, state.specialization) or {}) do
        local effect = rogue_config.get_effect(effect_id)
        local level = nonnegative_integer(state.owned[effect_id], 0)
        if effect ~= nil and effect.skill == rawcode and level > 0 then
            local value = list_value(effect.values, level) or 0
            if value ~= 0 then
                table.insert(result, {
                    effect_id = effect_id,
                    name = effect.name or effect_id,
                    level = level,
                    description = effect.description or "",
                    value = value,
                    effect = effect,
                })
            end
        end
    end
    return result
end

--- 构建当前英雄当前状态下的技能完整预览。
---@param hero unit 当前英雄
---@param rawcode string 技能 Rawcode
---@return table|nil snapshot 技能 Tooltip 快照
function module.build(hero, rawcode)
    if rawcode == "A0E4" and ability_level(hero, rawcode) == 0 and ability_level(hero, "R0E4") > 0 then
        rawcode = "R0E4"
    end
    local ability = abilities[rawcode]
    if hero == nil or ability == nil or type(rawcode) ~= "string" then
        return nil
    end

    local hero_rawcode, runtime = find_runtime(rawcode)
    local state = rogue_state.get_by_hero(hero)
    hero_rawcode = hero_rawcode or (state and state.heroRawcode)
    runtime = runtime or {}
    local max_level = nonnegative_integer(ability.levels, 0)
    if max_level <= 0 then
        max_level = 1
    end
    local current_level = math.min(max_level, ability_level(hero, rawcode))
    local levels = {}
    local skills = JiuDou.gameplay and JiuDou.gameplay.rogue and JiuDou.gameplay.rogue.skills
    local provider
    if skills and hero_rawcode == "H0M0" then
        provider = skills.mozi
    elseif skills and (hero_rawcode == "H0Z0" or hero_rawcode == "H0L0" or hero_rawcode == "H0C0") then
        provider = skills.trio
    end
    local description

    for level = 1, max_level do
        local base_cooldown = runtime.procCooldown or metric_value(runtime, ability, "cooldown", "Cool", level)
        local base_mana = metric_value(runtime, ability, "manaCost", "Cost", level)
        local distance, area = build_range(hero, rawcode, runtime, ability, level)
        local entry = {
            level = level,
            damages = build_damages(hero, rawcode, runtime, level),
            cooldown = base_cooldown,
            mana_cost = base_mana ~= nil
                and module.calculate_effective_mana_cost(hero, rawcode, base_mana) or nil,
            range = distance,
            area = area,
        }
        if provider and provider.preview then
            local actual = provider.preview(hero, rawcode, level)
            if actual then
                for _, key in ipairs({"damages", "range", "area", "cooldown", "mana_cost"}) do
                    if actual[key] ~= nil then entry[key] = actual[key] end
                end
                if level == math.max(1, current_level) then description = actual.description end
            end
        end
        if entry.cooldown ~= nil then
            entry.cooldown = module.calculate_effective_cooldown(hero, rawcode, entry.cooldown)
        end
        table.insert(levels, entry)
    end

    return {
        rawcode = rawcode,
        hero_rawcode = hero_rawcode,
        name = ability.Name or rawcode,
        current_level = current_level,
        max_level = max_level,
        description = description or describe_skill(hero, rawcode, runtime, math.max(1, current_level),
            description_value(ability.SelectUbertip or ability.Ubertip or ability.Tip, math.max(1, current_level))),
        evolution = evolution.describe(jass.GetPlayerId(jass.GetOwningPlayer(hero)), rawcode),
        levels = levels,
        rogue_effects = build_rogue_effects(hero, hero_rawcode, rawcode),
    }
end

JiuDou.publish("gameplay.skill.preview", module)
return module
