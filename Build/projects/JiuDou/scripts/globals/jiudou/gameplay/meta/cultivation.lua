--- 账号修行只用开局同步的存档。显示与英雄投影共用同一套整数基点规则。
local M = {}
local AWARD, PER_LEVEL, MAX_LEVEL = 60, 100, 10
local ITEM_STEPS = {6, 12, 18, 24, 36}
local BOND_STEPS = {4, 8, 12, 20, 28}

M.ITEM_STEPS, M.BOND_STEPS, M.PER_LEVEL = ITEM_STEPS, BOND_STEPS, PER_LEVEL
M.DAMAGE_BP, M.LIFE_BP, M.STEP_BP = 20, 30, 20

function M.xp_for_wins(wins)
    return math.min(MAX_LEVEL * PER_LEVEL, wins * AWARD)
end

local function level(xp)
    return math.min(MAX_LEVEL, math.floor(xp / PER_LEVEL))
end

local function tiers(value, steps)
    local total = 0
    for _, threshold in ipairs(steps) do
        if value < threshold then break end
        total = total + M.STEP_BP
    end
    return total
end

function M.collection_bonus(book)
    return tiers(book.groups, BOND_STEPS), tiers(book.count, ITEM_STEPS)
end

-- 收藏分只用于展示，永久战力只统计实际生效的直伤和生命基点。
function M.describe(profile, book)
    local account = profile.account
    local xp = account and account.xp or 0
    local lv = level(xp)
    local progress = lv == MAX_LEVEL and PER_LEVEL or xp % PER_LEVEL
    local damage, life = lv * M.DAMAGE_BP, lv * M.LIFE_BP
    local relicDamage, relicLife = 0, 0
    if book then relicDamage, relicLife = M.collection_bonus(book) end
    local points = profile.heroes and profile.heroes.points
    local heroDamage, heroLife = 0, 0
    if points then heroDamage, heroLife = JiuDou.gameplay.meta.heroes.bonus(points) end
    -- 只取开局各端一致的成就位图，与修行、两类图鉴共用永久层。
    local achDamage, achLife, count = 0, 0, 0
    if profile.achievements ~= nil then
        achDamage, achLife, count = JiuDou.gameplay.meta.achievements.bonus(profile.achievements)
    end
    local totalDamage = math.min(1200, damage + relicDamage + heroDamage + achDamage)
    local totalLife = math.min(1300, life + relicLife + heroLife + achLife)
    return {
        level = lv, maxLevel = MAX_LEVEL, xp = xp, wins = account and account.wins or 0,
        progress = progress, need = PER_LEVEL - progress, award = AWARD,
        damageBp = damage, lifeBp = life, relicDamageBp = relicDamage, relicLifeBp = relicLife,
        heroes = profile.heroes, heroDamageBp = heroDamage, heroLifeBp = heroLife,
        achievements = profile.achievements, achievementCount = count,
        achievementDamageBp = achDamage, achievementLifeBp = achLife,
        totalDamageBp = totalDamage, totalLifeBp = totalLife, power = totalDamage + totalLife,
        collectionScore = book and book.power or 0, itemCount = book and book.count or 0,
        bondCount = book and book.groups or 0, mode = profile.mode, available = account ~= nil,
        bookAvailable = book ~= nil, cleared = profile.cleared,
        canSaveAccount = profile.canSaveAccount == true and not profile.disabled and account ~= nil,
    }
end

function M.view(id)
    local archive = JiuDou.platform.archive
    if not archive then return M.describe({mode = "offline"}) end
    return M.describe(archive.get_profile(id), archive.relics(id))
end

function M.apply(heroes)
    for _, hero in ipairs(heroes) do
        local v = M.view(hero.playerId)
        if v.power > 0 and not JiuDou.gameplay.hero.stats.set_permanent(hero.unit, v.totalDamageBp, v.totalLifeBp) then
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
