-- D06–D07：用正式模板、属性、伤害公式和事件总线检查结算，替换原生投影和战斗句柄。
local root = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(root .. "jiudou/" .. path .. ".lua") end
local function game(path) return load("gameplay/" .. path) end
local function noop() end
local function yes() return true end
local function identity(x) return x end
local function empty() return {} end
local hero, mage, foe = {slots = {}}, {slots = {}}, {}
local results = {{unit = hero, playerId = 0}, {unit = mage, playerId = 1}}
local events, killer, tick, content = {}
local jass = {
    GetWidgetLife = function() return 100 end,
    GetUnitMoveSpeed = function() return 300 end,
    SetUnitMoveSpeed = function(u, v) u.speed = v end,
    UnitItemInSlot = function(u, i) return u.slots[i] end,
    GetLocalPlayer = function() return 0 end, Player = identity, GetPlayerId = identity,
    IsUnitEnemy = yes, GetOwningPlayer = identity,
    EVENT_PLAYER_UNIT_DEATH = 1, EVENT_PLAYER_UNIT_ATTACKED = 2,
    CreateTrigger = empty, DestroyTrigger = noop,
    TriggerRegisterPlayerUnitEvent = function(t, _, event) events[event] = t end,
    TriggerAddAction = function(t, cb) t.run = cb end,
    GetDyingUnit = function() return foe end, GetKillingUnit = function() return killer end,
}
J = {Common = jass}
UIKit = function()
    return {show = yes, hide = noop, set_title = noop, set_button_text = noop,
        set_content = function(_, text) content = text end}
end
load("core/00_namespace")
local core, publish = JiuDou.core, JiuDou.publish
core.log = {error = function(fmt, ...) error(string.format(fmt, ...)) end}
for _, name in ipairs({"20_event_bus", "30_resource", "85_lifecycle"}) do load("core/" .. name) end
for _, name in ipairs({"equipment", "items", "units", "attributes"}) do
    dofile(root .. "config/" .. name .. ".lua")
end
local cfg = JiuDou.config.equipment
core.lifecycle.begin("balance")
core.timer = {every = function(interval, cb) assert(interval == 0.25) tick = cb return {} end}
publish("platform.input", {is_available = yes, register_key = yes})
publish("gameplay.hero.attribute.native_projector", {
    ensure_stat_abilities = yes, get_max_projected_value = function() return 999999 end,
    apply_signed_projection = yes, apply_life_projection = yes,
    get_digit_levels = empty, get_ability_levels = empty,
})
publish("gameplay.rogue.state", {get_by_hero = function() return {common = {skill_damage_percent = 7}} end})
publish("gameplay.gold.main", {get_gold_bonus = function() return 0 end, subscribe_gold_bonus = noop})
publish("gameplay.experience.main", {get_snapshot = empty, subscribe = noop})
publish("gameplay.monster.special_spawn", {get_chances = empty, subscribe = noop})
game("hero/attribute/schema")
game("hero/attribute/source_store")
local stats = game("hero/stats")
local skill = game("combat/skill_damage")
game("monster/random")
local store = game("equipment/instance")
local generator = game("equipment/generator")
game("equipment/passive")
game("equipment/combo")
local equipment = game("equipment/stats")
local tooltip = game("equipment/tooltip")
local panel = game("hero/ui/attributes")
for _, row in ipairs(results) do
    store.register_hero(row.playerId, row.unit)
    assert(stats.register_hero(row.unit, row.unit == hero and "AGI" or "INT"))
    assert(stats.set_source(row.unit, "base", {strength = 100, agility = 100, intelligence = 100}))
end
local uid = 0
local function gear(category, level)
    uid = uid + 1
    local eq = assert(generator.create_instance(level, category .. "_" .. level, "ALL", uid))
    assert(store.matches_template(eq.rawcode, eq.templateId, eq.level))
    eq.autoSkillId, eq.comboSetId, eq.comboPieceId, eq.passiveSkillIds = nil, nil, nil, {}
    store.bind_item({}, eq)
    return eq
end
local artifacts = {
    WEAPON = {"basicAttackBonusPercent",20}, ARMOR = {"healthAmplificationPercent",10},
    BOOTS = {"attackSpeedPercent",15}, ACCESSORY = {"skillDamagePercent",15},
}
local speed, primary, percent = {5,9,14,20,26}, {5,10,18,30,45}, {2,4,6,9,12}
for category, bonus in pairs(artifacts) do
    for i = 1,5 do
        local eq = gear(category, i)
        local before = store.effective_stats(eq)
        assert(before.moveSpeed == (category == "BOOTS" and speed[i] or 0))
        assert(before.attackSpeedPercent == (category == "BOOTS" and percent[i] or 0))
        assert(before.primaryBonus == (category == "ACCESSORY" and primary[i] or 0))
        assert(before.skillDamagePercent == (category == "ACCESSORY" and percent[i] or 0))
        eq.forgeRank = 3
        local upgraded = store.effective_stats(eq)
        for key, value in pairs(before) do
            local boosted = key == "attack" or key == "armor" or key == "health"
            assert(upgraded[key] == value + (boosted and math.ceil(value * 45 / 100) or 0))
        end
        if i >= 4 then
            eq.artifact = true
            local result = store.effective_stats(eq)
            for key, value in pairs(upgraded) do
                assert(result[key] == value + (key == bonus[1] and bonus[2] or 0))
            end
        end
    end
end

-- 与配置表独立的平衡基准。逐件走生成、物品栏和英雄属性来源。
local expansion = {
    WEAPON_CLAW = {code = "Q", artifact = "WEAPON",
        attack = {{21,35},{49,77},{105,161},{224,336},{490,700}}},
    ARMOR_SHIELD = {code = "H", artifact = "ARMOR",
        health = {{180,300},{420,660},{900,1380},{1920,2880},{4200,6000}},
        armor = {{14,20},{34,47},{68,95},{135,189},{270,378}}},
    ACCESSORY_FAN = {code = "F", artifact = "ACCESSORY",
        attack = {{15,25},{35,55},{75,115},{160,240},{350,500}}},
}
for series, expected in pairs(expansion) do
    for level = 1, 5 do
        local eq = gear(series, level)
        local template = assert(cfg.templates[eq.templateId])
        assert(eq.rawcode == "I0" .. expected.code .. level and template.level == level)
        hero.slots[0] = eq.item
        assert(equipment.refresh(hero))
        local applied = stats.get_source(hero, "equipment")
        for attribute, stem in pairs({attack = "baseAttack", health = "baseHealth", armor = "baseArmor"}) do
            local bounds = expected[attribute] and expected[attribute][level] or {0,0}
            assert(template[stem .. "Min"] == bounds[1] and template[stem .. "Max"] == bounds[2], eq.templateId)
            assert(applied[attribute] == eq.stats[attribute] and applied[attribute] >= bounds[1]
                and applied[attribute] <= bounds[2], eq.templateId)
        end
        assert(applied.attack_speed_percent == (series == "WEAPON_CLAW" and percent[level] or 0))
        assert(applied.skill_damage_percent == (series == "ACCESSORY_FAN" and percent[level] or 0))
        if level >= 4 then
            eq.forgeRank = 3
            local upgraded = store.effective_stats(eq)
            eq.artifact = true
            local bonus = artifacts[expected.artifact]
            assert(store.effective_stats(eq)[bonus[1]] == upgraded[bonus[1]] + bonus[2])
        end
        hero.slots[0] = nil
        assert(equipment.refresh(hero))
        for _, value in pairs(stats.get_source(hero, "equipment")) do assert(value == 0) end
    end
end

generator.configure(13579)
for level = 1, 5 do
    local dropped, merged = {}, {}
    local rule = {levelMin = level, levelMax = level, poolId = "ALL"}
    for serial = 1, 128 do
        local drop = assert(generator.create_drop(rule, serial, serial))
        assert(drop.level == level and store.matches_template(drop.rawcode, drop.templateId, level))
        dropped[drop.templateId] = true
        if level > 1 then
            local merge = assert(generator.create_merge(level - 1, serial, serial))
            assert(merge.level == level and store.matches_template(merge.rawcode, merge.templateId, level))
            merged[merge.templateId] = true
        end
    end
    local count = 0
    for id, template in pairs(cfg.templates) do
        if template.level == level then
            assert(template.poolId == "ALL" and template.weight == 100)
            assert(dropped[id] and (level == 1 or merged[id]), id)
            count = count + 1
        end
    end
    assert(count == 7)
end

local boots, trinket = gear("BOOTS",5), gear("ACCESSORY",5)
boots.artifact, trinket.artifact = true, true
hero.slots[0], hero.slots[1] = boots.item, trinket.item
assert(equipment.refresh(hero) and panel.start(results))
local snapshot = stats.get_snapshot(hero)
assert(snapshot.agility == 145 and snapshot.intelligence == 100 and hero.speed == 326)
assert(snapshot.attack_speed_percent == 127 and snapshot.skill_damage_percent == 37)
assert(skill.get_percent_bonus(hero, 7) == 44 and skill.calculate(hero, "primary", 10, 7) == 208)
local name = JiuDou.config.attributes.attributes.skill_damage_percent.name
assert(content:find(name .. "：|cff83e4e7+44%|r", 1, true))
assert(select(2, content:gsub(name, "")) == 1)
local detail = tooltip.build_description(trinket, hero)
assert(detail:find("主属性") and detail:find("技能伤害") and detail:find("+27%",1,true))
hero.slots, mage.slots[0] = {}, trinket.item
assert(equipment.refresh(hero) and equipment.refresh(mage))
assert(hero.speed == 300 and stats.get_primary_value(hero) == 100 and skill.get_percent_bonus(hero,7) == 17)
assert(stats.get_primary_value(mage) == 145 and skill.get_percent_bonus(mage,7) == 48)
assert(content:find(name .. "：|cff83e4e7+17%|r",1,true))
print("PASS: 35 templates, drop and merge pools, forge, artifacts, transfer, tooltip, HUD and skill damage")

local hits, heals = {}, {}
publish("gameplay.combat.damage", {deal = function(source, target, amount, _, origin)
    assert(source == hero and target == foe and amount > 0)
    hits[origin] = (hits[origin] or 0) + 1
    return true
end})
publish("gameplay.combat.recovery", {apply_percent = function(u, amount, origin)
    assert(amount > 0)
    heals[u] = heals[u] or {}
    heals[u][origin] = (heals[u][origin] or 0) + 1
end})
assert(cfg.autoSkills.AUTO_THUNDER_PROC.eventType == "on_attack_hit")
assert(cfg.passives.PASSIVE_ATTACK_PROC.eventType == "on_attack_hit")
assert(cfg.autoSkills.AUTO_EXECUTION.internalCooldown == 4 and cfg.passives.PASSIVE_KILL_HEAL.internalCooldown == 1)
generator.roll_percent = yes
local auto = game("equipment/auto_skill")
assert(auto.start(results) and not events[jass.EVENT_PLAYER_UNIT_ATTACKED])
local weapon = gear("WEAPON",5)
weapon.autoSkillId, weapon.passiveSkillIds = "AUTO_THUNDER_PROC", {"PASSIVE_ATTACK_PROC"}
hero.slots[0] = weapon.item
local function hit(kind, amount, basic, synthetic, parent)
    core.events.emit("combat.damage", {source = hero, target = foe, amount = amount, kind = kind,
        isBasicAttack = basic, synthetic = synthetic, parent = parent})
end
hit("basic_attack_bonus",10,true,true)
hit("native",0,true)
hit("native",10,false)
hit("native",10,true,false,{})
assert(not next(hits))
hit("native",10,true)
assert(hits["equipment.PASSIVE_ATTACK_PROC"] == 1 and hits["equipment.AUTO_THUNDER_PROC"] == 1)
do
    local transaction = game("equipment/transaction")
    local rawcode = weapon.rawcode
    local a,b,c,d = rawcode:byte(1,4)
    weapon.item.id = ((a * 256 + b) * 256 + c) * 256 + d
    jass.GetItemTypeId = function(item) return item.id end
    jass.UnitRemoveItem = function(unit, item)
        for slot = 0, 5 do if unit.slots[slot] == item then unit.slots[slot] = nil end end
    end
    jass.RemoveItem = function(item) item.removed = true end

    local stone = {}
    hero.slots[1] = stone
    weapon.forgeRank, weapon.artifact = 3, true
    local companion = gear("ARMOR",5)
    weapon.comboSetId, weapon.comboPieceId = "FLAME_HEART", "FLAME_1"
    companion.comboSetId, companion.comboPieceId = "FLAME_HEART", "FLAME_2"
    hero.slots[2] = companion.item
    assert(equipment.refresh(hero))
    local expected = stats.get_source(hero, "equipment")
    local _, remaining = auto.cooldown_view(hero, "auto", weapon.uid, weapon.autoSkillId, "on_attack_hit")
    assert(remaining > 0)
    assert(transaction.absorb(hero, 1, stone, 0, weapon.uid))
    assert(stone.removed and equipment.refresh(hero))
    assert(#store.get_equipment_instances(hero) == 1 and store.get_effective_equipment(hero)[2] == weapon)
    assert(JiuDou.gameplay.equipment.combo.piece_count(store.get_effective_equipment(hero), "FLAME_HEART") == 2)
    for key, value in pairs(expected) do
        assert(stats.get_source(hero, "equipment")[key] == value)
    end
    hit("native",10,true)
    assert(hits["equipment.PASSIVE_ATTACK_PROC"] == 2 and hits["equipment.AUTO_THUNDER_PROC"] == 1)
    for _ = 1, math.ceil(remaining * 4) do tick() end
    hit("native",10,true)
    assert(hits["equipment.PASSIVE_ATTACK_PROC"] == 3 and hits["equipment.AUTO_THUNDER_PROC"] == 2)
end
local function equip_heals(u)
    u.slots = {}
    for k = 0,1 do
        local eq = gear("ARMOR",5)
        eq.autoSkillId, eq.passiveSkillIds = "AUTO_EXECUTION", {"PASSIVE_KILL_HEAL"}
        u.slots[k] = eq.item
    end
    auto.refresh_hero(u)
end
local function kill(u, passive, active)
    killer = u
    events[jass.EVENT_PLAYER_UNIT_DEATH].run()
    assert(heals[u]["equipment.PASSIVE_KILL_HEAL"] == passive and heals[u]["equipment.AUTO_EXECUTION"] == active)
end
equip_heals(hero)
kill(hero,1,1)
equip_heals(hero)
kill(hero,1,1)
equip_heals(mage)
kill(mage,1,1)
for _ = 1,3 do tick() end
kill(hero,1,1)
tick()
kill(hero,2,1)
for _ = 1,12 do tick() end
kill(hero,3,2)
assert(core.lifecycle.finish())
local _, listeners = core.events.emit("combat.damage", {})
assert(listeners == 0)
print("PASS: native hit only, no compensation recursion, cooldown by hero and skill across duplicate items and swaps")
