--- 账号修行只用开局同步的存档。显示与英雄投影共用同一套整数基点规则。
local M = {}
local AWARD, PER_LEVEL, MAX_LEVEL = 60, 100, 10
M.PER_LEVEL, M.DAMAGE_BP, M.LIFE_BP = PER_LEVEL, 20, 30

function M.xp_for_wins(wins)
    return math.min(MAX_LEVEL * PER_LEVEL, wins * AWARD)
end

local function level(xp)
    return math.min(MAX_LEVEL, math.floor(xp / PER_LEVEL))
end

-- 只使用开局同步快照。两类图鉴分别校验，可用的一类独立生效。
local function collection(profile)
    local stats, power, counts = {}, 0, {}
    for _,kind in ipairs({"equipment","relic"}) do
        local record = profile[kind]
        if record then
            local bonus, levels, count = JiuDou.gameplay.meta.items.bonus(kind, record.xp)
            for key,value in pairs(bonus) do stats[key] = (stats[key] or 0) + value end
            counts[kind] = count
            power = power + levels * JiuDou.gameplay.meta.items.POWER
        end
    end
    return stats,power,counts
end

function M.describe(profile)
    local account = profile.account
    local xp = account and account.xp or 0
    local lv = level(xp)
    local progress = lv == MAX_LEVEL and PER_LEVEL or xp % PER_LEVEL
    local damage, life = lv * M.DAMAGE_BP, lv * M.LIFE_BP
    local collectionStats, collectionPower, counts = collection(profile)
    local xpBook = profile.heroes and profile.heroes.xp
    local heroStats, heroLevels, heroPower = {}, 0, 0
    if xpBook then
        local heroes = JiuDou.gameplay.meta.heroes
        heroStats, heroLevels = heroes.bonus(xpBook)
        heroPower = heroLevels * heroes.POWER
    end
    local achStats, count, achPower = {}, 0, 0
    if profile.achievements ~= nil then
        achStats, count, achPower = JiuDou.gameplay.meta.achievements.bonus(profile.achievements)
    end
    return {
        level = lv, maxLevel = MAX_LEVEL, xp = xp, wins = account and account.wins or 0,
        progress = progress, need = PER_LEVEL - progress, award = AWARD,
        damageBp = damage, lifeBp = life,
        heroes = profile.heroes, heroStats = heroStats, heroLevels = heroLevels, heroPower = heroPower,
        achievements = profile.achievements, achievementCount = count,
        achievementStats = achStats, achievementPower = achPower,
        equipment = profile.equipment, relic = profile.relic,
        equipmentCount = counts.equipment, relicCount = counts.relic,
        collectionStats = collectionStats, collectionPower = collectionPower,
        totalDamageBp = damage, totalLifeBp = life,
        power = damage + life + heroPower + collectionPower + achPower,
        mode = profile.mode, available = account ~= nil, cleared = profile.cleared,
        canSaveAccount = profile.canSaveAccount == true and not profile.disabled and account ~= nil,
    }
end

function M.view(id)
    local archive = JiuDou.platform.archive
    if not archive then return M.describe({mode = "offline"}) end
    return M.describe(archive.get_profile(id))
end

local function project(stats, hero, key, active, values)
    if active then
        if not stats.set_source(hero.unit, key, values) then
            print("JD_META projection failed source=" .. key .. " player=" .. hero.playerId)
        end
    elseif stats.get_source and stats.get_source(hero.unit, key) then
        stats.clear_source(hero.unit, key)
    end
end

function M.apply(heroes)
    local stats = JiuDou.gameplay.hero.stats
    for _, hero in ipairs(heroes) do
        local v = M.view(hero.playerId)
        project(stats, hero, "meta.mastery", v.heroPower > 0, v.heroStats)
        project(stats, hero, "meta.collection", v.collectionPower > 0, v.collectionStats)
        project(stats, hero, "meta.achievement", v.achievementCount > 0, v.achievementStats)
        if (v.totalDamageBp + v.totalLifeBp > 0 or stats.get_permanent_damage_bp and stats.get_permanent_damage_bp(hero.unit) > 0)
            and not stats.set_permanent(hero.unit, v.totalDamageBp, v.totalLifeBp) then
            print("JD_META projection failed player=" .. hero.playerId)
        end
    end
end

-- 仅在通过主线资格检查后预览。满级后仍记录真实通关数，不向旧档追补历史经验。
function M.preview(profile, runId, receipt)
    local old = profile.account
    if not old then receipt.accountStatus = "修行档已保护" return end
    if not profile.canSaveAccount or not runId then receipt.accountStatus = "场次异常，修行未提交" return end
    if old.lastRun == runId then receipt.accountStatus = "本场修行已记录" return end
    if old.wins >= 2147483647 then receipt.accountStatus = "修行次数已达上限" return end
    local wins = old.wins + 1
    local xp = M.xp_for_wins(wins)
    receipt.xpGain, receipt.xpAfter = xp - old.xp, xp
    receipt.levelBefore, receipt.levelAfter = level(old.xp), level(xp)
    receipt.winsAfter, receipt.accountStatus = wins, "修行待提交"
    return {xp = xp, wins = wins, lastRun = runId}
end

JiuDou.publish("gameplay.meta.cultivation", M)
return M
