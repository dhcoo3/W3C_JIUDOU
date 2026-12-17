-- 从真实配置读取 AIlf、AItg、AId1 数值，模拟原生增减与读回。
local root = "Build/projects/JiuDou/scripts/globals/"
local function gameplay(path) return dofile(root .. "jiudou/gameplay/" .. path .. ".lua") end
local hero = {max = 116000, life = 29000, level = 25, levels = {}}
local definitions, failAt, faultAt, writes = {}, nil, nil, 0
local j = {
    UNIT_STATE_LIFE = "life", UNIT_STATE_MAX_LIFE = "max",
    GetUnitState = function(u, field) return u[field] end,
    SetUnitState = function(u, field, value) assert(field == "life") u[field] = value end,
    GetUnitAbilityLevel = function(u, id) return u.levels[id] or 0 end,
    GetHeroLevel = function(u) return u.level end,
}
function j.UnitAddAbility(u, id)
    assert(definitions[id] and not u.levels[id])
    u.levels[id] = 1
    return true
end
function j.SetUnitAbilityLevel(u, id, level)
    assert(u.levels[id] and definitions[id].DataA[level])
    writes = writes + 1
    if writes == failAt then return 0 end
    u.levels[id] = writes == faultAt and 1 or level
    return level
end
function j.UnitRemoveAbility(u, id)
    local def = definitions[id]
    assert(def._parent == "AIlf")
    u.max = u.max - def.DataA[u.levels[id]]
    u.levels[id] = nil
    return true
end
J = {Common = j}
dofile(root .. "jiudou/core/00_namespace.lua")
for _, file in ipairs({"units", "abilities", "equipment", "attributes", "roguelike"}) do
    dofile(root .. "config/" .. file .. ".lua")
end
local projector = gameplay("hero/attribute/native_projector")
for code, def in pairs(JiuDou.config.abilities) do
    definitions[projector.rawcode_to_integer(code)] = def
end
local a = JiuDou.config.equipment.statAbilities
local function life(value, success, expected)
    assert(projector.apply_life_projection(hero, a, value - 116000, 0, 116000) == success)
    assert(hero.max == expected and hero.life == expected / 4)
    assert(not next(hero.levels), "temporary life ability leak")
end
failAt = writes + 2
life(13972200, false, 116000)
faultAt = writes + 2
life(13972200, false, 116000)
life(13972200, true, 13972200)
local completed = writes
life(13972200, true, 13972200)
assert(writes == completed)
failAt = writes + 2
life(116000, false, 13972200)
life(116000, true, 116000)
life(17465250, true, 17465250)
life(116000, true, 116000)
print("PASS: segmented hit points, retries, rollback after partial writes and mismatched readback")

local function projected(group)
    local value = 0
    for _, code in ipairs(group) do
        local id = projector.rawcode_to_integer(code)
        value = value + definitions[id].DataA[assert(hero.levels[id])]
    end
    return value
end
assert(#a.attack == 5 and #a.attackDecrease == 5 and #a.armor == 5 and #a.armorDecrease == 5)
for _, pair in ipairs({{a.attack, a.attackDecrease, 1}, {a.armor, a.armorDecrease, 10},
        {a.attackSpeedPositive, a.attackSpeedNegative, 100}}) do
    local pos, neg, scale = table.unpack(pair)
    local max = projector.get_max_projected_value(pos)
    local prev = 0
    for _, value in ipairs({1, math.min(9999, max), max, -max, -math.min(1562, max), 0}) do
        assert(projector.apply_signed_projection(hero, pos, neg, value, prev))
        assert(math.abs((projected(pos) + projected(neg)) * scale - value) < 0.001)
        prev = value
    end
    assert(not projector.apply_signed_projection(hero, pos, neg, max + 1, prev))
end
faultAt = writes + 1
assert(not projector.apply_signed_projection(hero, a.attack, a.attackDecrease, 20000, 0))
gameplay("hero/attribute/schema")
gameplay("hero/attribute/source_store")
local stats = gameplay("hero/stats")
assert(stats.register_hero(hero, "STR", "H0B0"))
local base = stats.get_snapshot(hero)
-- 用实际装载的等级回读 AIsx，不能只验证面板或按同一换算公式反推。
local function check_speed(percent)
    local delta = projected(a.attackSpeedPositive) + projected(a.attackSpeedNegative)
    assert(math.abs(delta - (percent - 100) / 100) < 1e-6, "AIsx ratio at " .. percent)
    assert(stats.get_snapshot(hero).attack_speed_percent == percent)
    local debug = stats.get_attack_speed_debug(hero)
    assert(debug.targetPercent == percent and debug.desiredProjectionTenth == (percent - 100) * 10)
    assert(math.abs(debug.expectedAttackIntervalSeconds - debug.baseAttackCooldown / (1 + delta)) < 0.00051)
end
check_speed(100)
for _, bonus in ipairs({4, 9, 10, 15, 99, 100, 127, 399, 400, 999, -20, -99, -120, 4}) do
    assert(stats.set_source(hero, "boots", {attack_speed_percent = bonus}))
    check_speed(math.max(1, math.min(500, 100 + bonus)))
end
assert(stats.set_source(hero, "buff", {attack_speed_percent = 15}))
check_speed(119)
assert(stats.clear_source(hero, "boots"))
check_speed(115)
assert(stats.clear_source(hero, "buff"))
check_speed(100)
print("PASS: attack speed, 104% = +0.04 native, stacking, removal, debuffs and limits")
assert(stats.set_source(hero, "test", {attack = 12876, armor = 3150, attack_speed_percent = 999}))
local status = stats.get_projection_debug(hero)
assert(status.attack.actual == 12876 + base.attack and status.armor.actual == 3150 + base.armor)
assert(status.attack.actual == status.attack.applied and status.armor.requested == status.armor.applied)
assert(not status.attack.limited and not status.armor.limited and stats.get_snapshot(hero).attack_speed_percent == 500)
assert(stats.set_source(hero, "test", {attack = 100000, armor = 10000}))
status = stats.get_projection_debug(hero)
assert(status.attack.limited and status.attack.requested == base.attack + 100000)
assert(status.armor.limited and status.armor.requested == base.armor + 10000)
assert(status.attack.actual == base.attack + 99999 and status.armor.actual == base.armor + 9999.9)
assert(status.attack.actual == stats.get_snapshot(hero).attack and math.floor(status.armor.actual) == stats.get_snapshot(hero).armor)
assert(stats.clear_source(hero, "test") and not stats.is_projection_limited(hero, "armor"))
print("PASS: signed attack, armor, attack speed and projection diagnostics")

local roster = gameplay("selectHero/data/hero_pool")
local config, pool = gameplay("rogue/config"), gameplay("rogue/pool")
local ok, errors = config.validate()
assert(ok, table.concat(errors, "; "))
local attribute = gameplay("rogue/attribute")
local state = {hero = hero, owned = {}, playerId = 0}
assert(#roster.get_all() == 8)
for _, definition in ipairs(roster.get_all()) do
    local code = definition.rawcode
    state.heroRawcode = code
    local seen = {}
    for seed = 1, 128 do
        local cards = assert(pool.draw(state, 23571 * seed, seed, 0))
        local common = 0
        assert(#cards == 3 and cards[1] ~= cards[2] and cards[2] ~= cards[3] and cards[1] ~= cards[3])
        for _, id in ipairs(cards) do
            local effect = config.get_effect(id)
            if effect.type == "Common" then common = common + 1
            else assert(effect.hero == code) seen[id] = true end
        end
        assert(common == 1)
    end
    for _, id in ipairs(config.get_skill_ids(code)) do assert(seen[id], id) end
end
local expected = {
    {100, 800, 50, 2, 4, 15},
    {220, 1700, 100, 4, 8, 30},
    {360, 2700, 150, 6, 12, 45},
}
local damage = gameplay("combat/skill_damage")
for rank, row in ipairs(expected) do
    for _, id in ipairs(config.get_common_ids()) do state.owned[id] = rank end
    assert(attribute.rebuild(state) and attribute.refresh(state))
    local source = stats.get_source(hero, "rogue")
    assert(source.attack == row[1] and source.health == row[2] and source.armor == row[3])
    assert(source.strength == 24 * row[4] and source.agility == 24 * row[4] and source.intelligence == 24 * row[5])
    assert(state.common.skill_damage_percent == row[6])
    assert(stats.set_source(hero, "accessory", {skill_damage_percent = 15}))
    local bonus = math.floor(source.intelligence / 10) + 15 + row[6]
    assert(damage.calculate(hero, "primary", 10, state.common.skill_damage_percent)
        == math.floor(source.strength * (100 + bonus) / 100))
    assert(stats.get_projection_debug(hero).health.actual == stats.get_snapshot(hero).health)
end
hero.level = 1
assert(attribute.refresh(state))
assert(stats.get_source(hero, "rogue").strength == 0)
print("PASS: eight pools, 1024 rolls, eight common cards, growth and single skill bonus application")
