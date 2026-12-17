--- 英雄技能展示数据层。
--- 负责把自动生成的技能配置转换为选将界面可直接展示的资料。
local abilities = JiuDou.config.abilities
local roguelike = JiuDou.config.roguelike

local module = {}


---@class HeroAbilityView
---@field rawcode string 技能 Rawcode
---@field name string 技能名称
---@field description string 技能文字说明
---@field damage string 伤害或效果说明
---@field range string 技能范围说明
---@field cooldown string 冷却时间说明

--- 仅保存无法从通用对象字段可靠推断的界面语义。
---@class HeroAbilityPresentation
---@field damage string 伤害或玩法效果文案
---@field range string 范围或目标方式文案
---@field cooldown string 冷却或被动文案
---@type table<string, HeroAbilityPresentation>
local presentation_by_rawcode = {
    A0Z1 = {damage="双轮往返，落点持续伤害并点火", range="点地 550，落点半径 180"},
    A0Z2 = {damage="双轮伤敌或绫击引爆回血", range="自身", cooldown="每 3 秒至多一次"},
    A0Z3 = {damage="直线击退杂兵，打中落地双轮即爆", range="长 650，宽 170，爆炸半径 220"},
    A0Z4 = {damage="自身爆轮，点火敌人连爆两轮", range="爆轮半径 250，引爆距离 650"},
    A0L1 = {damage="主雷连跳邻敌", range="索敌 600，跳距 220", cooldown="每 2 秒，每次耗魔 5"},
    A0L2 = {damage="追击最后一个中雷目标", range="沿用本轮落雷", cooldown="命中后 0.4 秒"},
    A0L3 = {damage="宣雷标记 4 秒，主动震击并引导主雷", range="单敌 600，杂兵溅射 140"},
    A0L4 = {damage="落雷 4 轮，每轮最多 20 敌", range="以施法时自身位置为圆心，半径 660"},
    A0C1 = {damage="每三枪追加重弹", range="普攻目标", cooldown="每第三枪"},
    A0C2 = {damage="强化重弹后的两枪", range="普攻目标", cooldown="随重弹触发"},
    A0C3 = {damage="点射锁靶 4 秒，推进一枪并强化同靶重弹", range="单敌 600"},
    A0C4 = {damage="主动发射单体破城弹", range="单敌 700"},
    A0M2 = {damage="布置机枢，至多两座"},
    A0W1 = {range = "325", cooldown = "9 / 8 / 7 秒"},
    A0W2 = {damage = "由 Lua 结算", range = "突进 700；落点 250", cooldown = "16 / 14 / 12 秒"},
    A0W3 = {damage = "无直接伤害", range = "自身", cooldown = "被动"},
    A0W4 = {damage = "召唤伤害由 Lua 结算", range = "自身", cooldown = "被动"},
    A0N1 = {range = "900；飞行扫掠半径 100", cooldown = "12 / 11 / 10 秒"},
    A0N2 = {range = "以自身为中心，索敌半径 750", cooldown = "9 / 8 / 7 秒"},
    A0N3 = {damage = "日痕爆发由 Lua 结算", range = "日痕爆发范围 180", cooldown = "被动"},
    A0N4 = {damage = "普通箭与第九箭伤害由 Lua 结算", range = "落点半径 360", cooldown = "70 / 60 / 50 秒"},
    A0B1 = {range = "250", cooldown = "10 / 9 / 8 秒"},
    A0B2 = {damage = "无直接伤害", range = "350", cooldown = "18 / 16 / 14 秒"},
    A0B3 = {damage = "无直接伤害", range = "自身", cooldown = "被动"},
    A0B4 = {damage = "反击伤害由 Lua 结算", range = "自身", cooldown = "被动"},
    A0E1 = {damage = "按主属性结算；自身施放时恢复生命", range = "单体；肉鸽可弹射", cooldown = "8 / 7 / 6 秒"},
    A0E2 = {damage = "冰龙卷每 0.5 秒结算；冰箭由 Lua 结算", range = "区域 300；施法距离 700", cooldown = "14 / 12 / 10 秒"},
    A0E3 = {damage = "满 5 层后强化下一次普攻", range = "以受击目标为中心溅射", cooldown = "被动"},
    A0E4 = {damage = "食尸鬼伤害与献祭治疗由 Lua 结算", range = "区域召唤；再次按 R 献祭", cooldown = "35 / 30 秒；耗魔 120 / 150"},
}

local ATTRIBUTE_LABELS = {strength = "力量", agility = "敏捷", intelligence = "智力", attack = "攻击力"}

local function format_multiplier(value)
    value = math.max(0, math.floor(tonumber(value) or 0))
    local whole, fraction = math.floor(value / 10), value % 10
    return fraction == 0 and tostring(whole) or (tostring(whole) .. "." .. tostring(fraction))
end

local function format_formula(attribute, multipliers, prefix)
    local label = ATTRIBUTE_LABELS[attribute] or "主属性"
    local values = {}
    for level, multiplier in ipairs(multipliers or {}) do
        table.insert(values, tostring(level) .. "级 " .. format_multiplier(multiplier) .. "×" .. label)
    end
    return (prefix or "伤害") .. "：" .. table.concat(values, " / ")
end

local function formula_damage(rawcode)
    for _, by_skill in pairs(roguelike.skillRuntime or {}) do
        local runtime = by_skill[rawcode]
        if runtime ~= nil then
            if runtime.damageAttribute and runtime.damageMultiplierTenth then
                return format_formula(runtime.damageAttribute, runtime.damageMultiplierTenth)
            end
            if runtime.procDamageAttribute and runtime.procDamageMultiplierTenth then
                return format_formula(runtime.procDamageAttribute, runtime.procDamageMultiplierTenth, "额外伤害")
            end
            if runtime.summonDamageAttribute and runtime.summonDamageMultiplierTenth then
                return "猴兵每次攻击：" .. format_multiplier(runtime.summonDamageMultiplierTenth)
                    .. "×" .. (ATTRIBUTE_LABELS[runtime.summonDamageAttribute] or "主属性")
            end
            if runtime.summonDamageAttribute and runtime.summonDamageMultiplierHundredth then
                return "食尸鬼每次攻击：" .. string.format("%g", runtime.summonDamageMultiplierHundredth / 100)
                    .. "×" .. (ATTRIBUTE_LABELS[runtime.summonDamageAttribute] or "主属性")
            end
        end
    end
    return nil
end

---@type table<string, HeroAbilityView>
local ability_by_rawcode = {}

local function format_values(value)
    if type(value) == "table" then
        local values = {}
        for _, entry in ipairs(value) do
            table.insert(values, tostring(entry))
        end
        return table.concat(values, " / ")
    end
    if value == nil then
        return "无"
    end
    return tostring(value)
end

local function format_description(value)
    if type(value) == "table" then
        return tostring(value[1] or value[#value] or "")
    end
    return tostring(value or "")
end

local function format_default_range(ability)
    if ability.Rng == nil and ability.Area == nil then
        return "无"
    end
    if ability.Rng == nil then
        return "范围 " .. format_values(ability.Area)
    end
    if ability.Area == nil then
        return "距离 " .. format_values(ability.Rng)
    end
    return "距离 " .. format_values(ability.Rng) .. "；范围 " .. format_values(ability.Area)
end

local function format_default_cooldown(ability)
    if ability.Cool == nil then
        return "无"
    end
    if type(ability.Cool) == "number" and ability.Cool == 0 then
        return "被动"
    end
    if type(ability.Cool) == "table" then
        local has_cooldown = false
        for _, cooldown in ipairs(ability.Cool) do
            if cooldown ~= 0 then
                has_cooldown = true
                break
            end
        end
        if not has_cooldown then
            return "被动"
        end
    end
    return format_values(ability.Cool) .. " 秒"
end

local function build_ability(rawcode)
    local ability = abilities[rawcode]
    if ability == nil then
        return nil
    end

    local presentation = presentation_by_rawcode[rawcode] or {}
    return {
        rawcode = rawcode,
        name = ability.Name or rawcode,
        description = format_description(ability.SelectUbertip or ability.Ubertip),
        damage = formula_damage(rawcode) or presentation.damage or format_values(ability.DataA),
        range = presentation.range or format_default_range(ability),
        cooldown = presentation.cooldown or format_default_cooldown(ability),
    }
end

--- 获取技能展示数据。
---@param rawcode string 技能 Rawcode
---@return HeroAbilityView|nil ability 技能展示数据；不存在时为空
function module.get(rawcode)
    if ability_by_rawcode[rawcode] == nil then
        ability_by_rawcode[rawcode] = build_ability(rawcode)
    end
    return ability_by_rawcode[rawcode]
end

JiuDou.publish("gameplay.selectHero.data.ability_catalog", module)
return module
