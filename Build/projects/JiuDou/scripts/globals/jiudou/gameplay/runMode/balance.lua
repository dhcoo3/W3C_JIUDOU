--- 只读平衡采样。独立于双机“PVE 对照”，不参与随机、伤害、奖励或胜负裁决。
local jass = J.Common
local module = {}

local function keys(t)
    local result = {}
    for k in pairs(t) do result[#result + 1] = k end
    table.sort(result)
    return result
end

local function encode(t)
    local result = {}
    for _, key in ipairs(keys(t)) do
        result[#result + 1] = key .. ":" .. math.floor(t[key] + 0.5)
    end
    return table.concat(result, ",")
end

local function record(kind, tick, fields)
    local line = {"JD_BALANCE", "v=1", "kind=" .. kind, "tick=" .. tick}
    for _, key in ipairs(keys(fields)) do
        local value = tostring(fields[key]):gsub("%s+", "_")
        line[#line + 1] = key .. "=" .. (value == "" and "-" or value)
    end
    print(table.concat(line, " "))
end

local function add(t, key, amount)
    t[key] = (t[key] or 0) + amount
end

-- 与个人战报共用过量伤害截断规则。
local contribution = JiuDou.module("gameplay.runMode.contribution")

local function equipment(gear, hero)
    local slots = {}
    for i = 0, 5 do
        local item = gear.get_item_in_slot(hero, i)
        local v = item and gear.get_by_item(item)
        slots[i + 1] = v and table.concat({v.uid, v.level, v.forgeRank or 0, v.artifact and 1 or 0}, ".") or "0"
    end
    return table.concat(slots, "/")
end

local function snapshot(p, tick)
    local api, id, hero = JiuDou.gameplay, p.id, p.hero
    local xp = api.experience.main.get_snapshot(hero)
    local stats = api.hero.stats.get_snapshot and api.hero.stats.get_snapshot(hero) or {}
    local adv, area = api.adventure.main.result(id), api.domain.main.result(id)
    local growth = api.breakthrough.main.result(id)
    local rogue = api.rogue.state.get_by_hero(hero)
    local common = api.rogue.main and api.rogue.main.get_common_value
    local spell = (stats.skill_damage_percent or 0) + (common and common(hero, "skill_damage_percent") or 0)
    local projection = api.hero.stats.get_projection_debug and api.hero.stats.get_projection_debug(hero)
    if projection then
        local fields = {pid = id}
        for _, key in ipairs({"health", "attack", "armor"}) do
            local v = projection[key]
            fields[key] = table.concat({v.requested, v.applied, v.actual, v.limited and 1 or 0}, "/")
        end
        record("projection", tick, fields)
    end
    local elapsed = math.max(1, tick - p.since)
    record("player", tick, {
        pid = id, hero = p.code, lv = xp.level, xp = xp.totalExp, gold = api.gold.main.get(id),
        overflow = api.experience.main.get_overflow(hero) or 0, life = math.floor(jass.GetWidgetLife(hero)),
        mana = jass.UNIT_STATE_MANA and math.floor(jass.GetUnitState(hero, jass.UNIT_STATE_MANA)),
        hp = math.floor(jass.GetUnitState(hero, jass.UNIT_STATE_MAX_LIFE)), attack = stats.attack or 0,
        armor = stats.armor or 0, str = stats.strength or 0, agi = stats.agility or 0, int = stats.intelligence or 0,
        as = stats.attack_speed_percent or 0, basic = stats.basic_attack_bonus_percent or 0,
        spell = spell, branch = api.evolution.main.branch(hero),
        awake = api.evolution.main.awakened(hero) and 1 or 0,
        breakthroughs = growth.count, sacrifices = growth.sacrifices,
        deaths = p.deaths, kills = p.kills, elites = p.elites, bosses = p.bosses, captured = area.count,
        normal = p.kills - p.elites - p.bosses, specialGold = p.special_gold, specialXp = p.special_experience,
        damage = math.floor(p.damage), taken = math.floor(p.taken), healing = math.floor(p.healing),
        overheal = math.floor(p.overheal), income = p.income, spent = p.spent,
        window = elapsed, dps = math.floor((p.damage - p.lastDamage) * 4 / elapsed),
        bossDps = math.floor((p.bossDamage - p.lastBoss) * 4 / elapsed),
    })
    record("build", tick, {
        pid = id, gear = equipment(api.equipment.instance, hero), cards = encode(rogue and rogue.owned or {}),
        blessings = area.blessings, route = area.route, powers = adv.powers, relics = adv.relics,
        bonds = adv.bonds, growth = growth.route,
    })
    record("sources", tick, {
        pid = id, gold = encode(p.gold), damage = encode(p.bySource), hits = encode(p.hits),
        heal = encode(p.heals), heals = encode(p.healCount),
    })
    p.since, p.lastDamage, p.lastBoss = tick, p.damage, p.bossDamage
end

local function boss_end(b, tick, status)
    local total = b.first and tick - b.first or 0
    local shield = b.shield + (b.shieldAt and b.first and tick - math.max(b.shieldAt, b.first) or 0)
    local active = math.max(0, total - shield)
    record("boss_end", tick, {
        id = b.id, status = status, spawn = b.spawn, first = b.first or -1,
        delay = b.first and b.first - b.spawn or -1, fight = total, shield = shield, active = active,
        dps = active > 0 and math.floor(b.damage * 4 / active) or 0, damage = math.floor(b.damage),
        remaining = status == "kill" and 0 or math.max(0, math.floor(jass.GetWidgetLife(b.unit))),
        shares = encode(b.shares), sources = encode(b.bySource), phase = b.phase, casts = b.casts, deaths = b.deaths,
    })
end

function module.start(selection, heroes, seed, listen)
    local players, owners, bosses, enemies = {}, {}, {}, {}
    local tick, sampled = 0, -1
    for _, v in ipairs(heroes) do
        local p = {
            id = v.playerId, hero = v.unit, code = v.hero.rawcode, deaths = 0, kills = 0, elites = 0, bosses = 0,
            special_gold = 0, special_experience = 0,
            damage = 0, bossDamage = 0, taken = 0, healing = 0, overheal = 0, income = 0, spent = 0,
            since = 0, lastDamage = 0, lastBoss = 0, gold = {}, bySource = {}, hits = {}, heals = {}, healCount = {},
        }
        players[p.id], owners[p.hero] = p, p
    end
    record("start", 0, {seed = seed, players = #heroes, mode = selection.modeId, level = selection.level})
    local function sample()
        if sampled == tick then return end
        sampled = tick
        record("army", tick, JiuDou.gameplay.monster.main.army_snapshot())
        for _, id in ipairs(keys(players)) do snapshot(players[id], tick) end
    end
    listen("pve.tick", function(c) tick = c.tick end, 1000)
    listen("pve.gold", function(info)
        local p = players[info.playerId]
        if not p then return end
        if info.delta > 0 then p.income = p.income + info.delta else p.spent = p.spent - info.delta end
        add(p.gold, info.reason or "other", info.delta)
    end)
    listen("combat.heal", function(info)
        local p, key = owners[info.target], info.origin or "fixed"
        if not p then return end
        p.healing = p.healing + info.amount
        p.overheal = p.overheal + math.max(0, info.requested - info.amount)
        add(p.heals, key, info.amount)
        add(p.healCount, key, 1)
    end)
    listen("combat.damage", function(info)
        local target, source = owners[info.target], owners[info.source]
        local amount = contribution.effective(info)
        if amount <= 0 then return end
        if target then
            target.taken = target.taken + amount
            target.lastHit, target.lastOrigin = tick, info.origin
            return
        end
        local p = source or players[jass.GetPlayerId(jass.GetOwningPlayer(info.source))]
        if not p then return end
        local key = info.origin or (not source and "summon") or (info.synthetic and "bonus")
            or (info.isBasicAttack and "attack") or "skill"
        p.damage = p.damage + amount
        add(p.bySource, key, amount)
        add(p.hits, key, 1)
        local b = enemies[info.target]
        if b then
            if not b.first then
                b.first = math.max(tick, b.spawn)
                record("boss_first", b.first, {id = b.id, pid = p.id})
            end
            b.damage = b.damage + amount
            add(b.shares, p.id, amount)
            add(b.bySource, key, amount)
            p.bossDamage = p.bossDamage + amount
        end
    end, 95)
    listen("pve.hero_death", function(info)
        local p = players[info.playerId]
        if p then p.deaths = info.deaths end
        for _, b in pairs(bosses) do
            if b.first and not b.dead then b.deaths = b.deaths + 1 end
        end
        local killer = jass.GetKillingUnit and jass.GetKillingUnit()
        record("death", tick, {pid = info.playerId, deaths = info.deaths,
            killer = JiuDou.gameplay.monster.main.describe_unit(killer),
            origin = p and p.lastHit == tick and p.lastOrigin or "native"})
    end)
    listen("pve.boss_spawn", function(info)
        local life = info.life or {}
        local b = {
            id = info.id, unit = info.unit, spawn = info.tick, phase = 1,
            shield = 0, damage = 0, shares = {}, bySource = {}, casts = 0, deaths = 0,
        }
        bosses[b.id], enemies[b.unit] = b, b
        record("boss_start", b.spawn, {
            id = b.id, base = life.base, target = life.target, contract = life.contract and 1 or 0,
            actual = life.actual or math.floor(jass.GetUnitState(info.unit, jass.UNIT_STATE_MAX_LIFE)),
        })
    end, 10)
    listen("pve.boss_action", function(info)
        local b = bosses[info.id]
        if not b then return end
        if info.action == "shield" then b.shieldAt = info.tick
        elseif info.action == "expired" or info.action == "broken" then
            if b.shieldAt and b.first then b.shield = b.shield + info.tick - math.max(b.first, b.shieldAt) end
            b.shieldAt = nil
        elseif info.action == "phase" then b.phase = info.value
        elseif info.action == "cast" then b.casts = b.casts + 1 end
        record("boss_action", info.tick, {id = info.id, action = info.action, value = info.value})
    end)
    listen("pve.special_death", function(info)
        local p = players[info.playerId]
        if p then add(p, info.kind, 1) end
    end)
    listen("pve.monster_death", function(info)
        local p = players[info.playerId]
        if p then
            p.kills = p.kills + 1
            if info.kind == "elite" then p.elites = p.elites + 1 end
            if info.kind == "boss" then p.bosses = p.bosses + 1 end
        end
        local b = enemies[info.unit]
        if b then b.dead = info.tick end
    end, 10)
    -- 普攻补偿可能先触发死亡再上报伤害，故在该逻辑帧末统一输出。
    local function close(finished)
        for id = 1, 9 do
            local b = bosses[id]
            if b and (b.dead or finished) then
                boss_end(b, b.dead or tick, b.dead and "kill" or "unfinished")
                bosses[id], enemies[b.unit] = nil, nil
            end
        end
    end
    listen("pve.tick", function()
        close(false)
        if tick % 720 == 0 then sample() end
    end, -60)
    listen("pve.finish", function(info)
        close(true)
        sample()
        record("finish", tick, {kills = info.kills, reason = info.reason, seed = seed, outcome = info.outcome})
    end)
end

JiuDou.publish("gameplay.runMode.balance", module)
return module
