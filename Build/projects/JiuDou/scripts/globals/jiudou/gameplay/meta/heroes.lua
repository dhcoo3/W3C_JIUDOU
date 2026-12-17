--- 四个英雄按固定顺序存入 JT1HERO。新英雄只能追加，调整编码时须兼容旧槽位。
local M = {AWARD=10, PER_LEVEL=100, MAX_LEVEL=10, POWER=5}
M.MAX_XP = M.PER_LEVEL * M.MAX_LEVEL
M.list = {
    {code="H0W0", name="孙悟空", stat="attack_speed_percent", label="攻击速度", step=1},
    {code="H0N0", name="后羿", stat="basic_attack_bonus_percent", label="普攻伤害", step=1},
    {code="H0B0", name="牛魔王", stat="health_amplification_percent", label="生命增幅", step=1},
    {code="H0E0", name="阿尔萨斯", stat="skill_damage_percent", label="技能伤害", step=1},
}
local codec = JiuDou.module("platform.archive_codec")

local function index_of(code)
    for i, hero in ipairs(M.list) do if hero.code == code then return i end end
end

function M.progress(xp)
    local level = math.min(M.MAX_LEVEL, math.floor(xp / M.PER_LEVEL))
    local current = level == M.MAX_LEVEL and M.PER_LEVEL or xp % M.PER_LEVEL
    return level, current, math.ceil((M.PER_LEVEL - current) / M.AWARD)
end

function M.bonus(xp)
    local stats, levels = {}, 0
    for i, hero in ipairs(M.list) do
        local level = M.progress(xp[i])
        levels = levels + level
        stats[hero.stat] = (stats[hero.stat] or 0) + level * hero.step
    end
    return stats, levels
end

-- 只使用主线个人合格记录。开局档始终只读，所有加成下局重新读取后生效。
function M.preview(profile, data, row, r)
    local i = index_of(row.heroCode)
    local stamp = codec.hero_stamp(data.runId)
    local xp = profile and profile.xp
    r.heroBookStatus = "熟练度档已保护"
    if not i or not stamp or not xp then return end
    local hero = M.list[i]
    if xp.stamp == stamp then
        r.heroBookStatus = "本场熟练度已记录"
    elseif xp[i] >= M.MAX_XP then
        r.heroBookStatus = hero.name .. " 熟练度已满级"
    else
        local nextXP = {stamp=stamp}
        for k in ipairs(M.list) do nextXP[k] = xp[k] end
        nextXP[i] = math.min(M.MAX_XP, xp[i] + M.AWARD)
        local raw = codec.encode_hero(1,nextXP)
        if not raw then return end
        r.heroName, r.heroGain, r.heroXP = hero.name, nextXP[i]-xp[i], nextXP[i]
        r.heroLevelBefore = M.progress(xp[i])
        r.heroLevel = M.progress(nextXP[i])
        r.heroBookStatus = "熟练度待提交"
        return raw
    end
end

function M.hint(id, code)
    local archive = JiuDou.platform.archive
    local i = index_of(code)
    local h = i and archive and archive.hero_profile and archive.hero_profile(id)
    if not h or not h.xp then return "" end
    local level, current, left = M.progress(h.xp[i])
    return "熟练度 Lv." .. level .. "  " .. (left == 0 and "已满级" or current .. "/" .. M.PER_LEVEL)
end

JiuDou.publish("gameplay.meta.heroes", M)
return M
