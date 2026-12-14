--- 装备属性来源适配层。
--- 实际属性写入由 hero.stats 聚合，避免装备与肉鸽互相覆盖。
local hero_stats = JiuDou.module("gameplay.hero.stats")
local instance = JiuDou.module("gameplay.equipment.instance")
local passive = JiuDou.module("gameplay.equipment.passive")
local combo = JiuDou.module("gameplay.equipment.combo")

local module = {}

local function get_bonus(hero)
    local equipments = instance.get_equipment_instances(hero)
    local passive_bonus = passive.get_stat_bonus(equipments)
    local combo_bonus = combo.get_stat_bonus(equipments)
    local total = {
        attack = passive_bonus.attack + combo_bonus.attack,
        health = passive_bonus.health + combo_bonus.health,
        armor = passive_bonus.armor + combo_bonus.armor,
        basic_attack_bonus_percent = passive_bonus.basicAttackBonusPercent + combo_bonus.basicAttackBonusPercent,
        health_amplification_percent = passive_bonus.healthAmplificationPercent + combo_bonus.healthAmplificationPercent,
        moveSpeed = 0,
        attack_speed_percent = 0,
        skill_damage_percent = 0,
    }
    for _, equipment in ipairs(equipments) do
        local values = instance.effective_stats(equipment)
        total.attack = total.attack + values.attack
        total.health = total.health + values.health
        total.armor = total.armor + values.armor
        total.moveSpeed = total.moveSpeed + values.moveSpeed
        total.attack_speed_percent = total.attack_speed_percent + values.attackSpeedPercent
        total.skill_damage_percent = total.skill_damage_percent + values.skillDamagePercent
        if values.primaryBonus > 0 then
            local primary = hero_stats.get_primary_attribute(hero)
            total[primary] = (total[primary] or 0) + values.primaryBonus
        end
        total.basic_attack_bonus_percent = total.basic_attack_bonus_percent
            + (values.basicAttackBonusPercent or 0)
        total.health_amplification_percent = total.health_amplification_percent
            + (values.healthAmplificationPercent or 0)
    end
    return total
end

function module.preload(on_completed)
    return hero_stats.preload(on_completed)
end

function module.refresh(hero)
    if hero == nil then return false end
    return hero_stats.set_source(hero, "equipment", get_bonus(hero))
end

function module.apply_instance(hero, instance_data)
    return module.refresh(hero)
end

function module.remove_instance(hero, instance_data)
    return module.refresh(hero)
end

JiuDou.publish("gameplay.equipment.stats", module)
return module
