--- 英雄属性领域的统一字段与数值规范。
--- 此模块只处理 Lua 数据，不接触 Warcraft 句柄或原生投影。
local module = {}

module.ids = {
    "strength",
    "agility",
    "intelligence",
    "attack",
    "health",
    "armor",
    "moveSpeed",
    "attack_speed_percent",
    "basic_attack_bonus_percent",
    "skill_damage_percent",
    "health_amplification_percent",
    "hit_percent",
    "dodge_percent",
    "basic_crit_percent",
    "skill_crit_percent",
    "basic_crit_damage_percent",
    "skill_crit_damage_percent",
    "mana_regen",
    "lifesteal_percent",
    "armor_penetration",
    "damage_reduction_percent",
    "cooldown_reduction_percent",
    "strength_amplification_percent",
    "agility_amplification_percent",
    "intelligence_amplification_percent",
    "final_damage_percent",
    "lumber_drop_bonus_percent",
    "kill_bonus_percent",
}

--- 创建一份完整的零值属性表。
---@return table<string, integer> values
function module.empty()
    local values = {}
    for _, id in ipairs(module.ids) do values[id] = 0 end
    return values
end

--- 仅保留项目支持的属性字段，并将所有值规范为整数。
---@param values table<string, number>|nil
---@return table<string, integer> normalized
function module.normalize(values)
    values = type(values) == "table" and values or {}
    local normalized = module.empty()
    for _, attribute_id in ipairs(module.ids) do
        normalized[attribute_id] = math.floor(tonumber(values[attribute_id]) or 0)
    end
    return normalized
end

--- 返回属性数据的独立副本，避免调用者修改内部状态。
---@param values table<string, number>|nil
---@return table<string, integer> copied
function module.copy(values)
    return module.normalize(values)
end

JiuDou.publish("gameplay.hero.attribute.schema", module)
return module
