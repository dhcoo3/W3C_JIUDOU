--- 英雄键保存两条专精的纪录。图鉴单独累计，和专精胜场独立保护。
local M = {}
local schema = JiuDou.module("platform.archive_schema")
local codec = JiuDou.module("platform.archive_codec")
local catalog = JiuDou.module("gameplay.adventure.catalog")
local talents = JiuDou.module("gameplay.rogue.talents")
M.list = {
    {code="H0W0", name="孙悟空"}, {code="H0N0", name="后羿"},
    {code="H0B0", name="牛魔王"}, {code="H0E0", name="阿尔萨斯"},
}
local blessings = {"thunder","ice","fire","greed","wisdom","life","forge","shadow","chaos"}

local function index_of(code)
    for i, hero in ipairs(M.list) do if hero.code == code then return i end end
end

function M.stars(p)
    return p >= 5 and 3 or p >= 3 and 2 or p >= 1 and 1 or 0
end

function M.bonus(points)
    local damage, life = 0, 0
    for _, p in ipairs(points) do
        local stars = M.stars(p)
        if stars >= 1 then damage = damage + 10 end
        if stars >= 2 then life = life + 10 end
        if stars >= 3 then damage, life = damage + 15, life + 15 end
    end
    return damage, life
end

local function blessing_id(key)
    for i, name in ipairs(blessings) do if key == name then return i end end
    return 0
end

local function snapshot(data, row, ticks)
    local book = catalog.decode(row.catalog)
    local bond = 0
    -- 多组同时激活时保留所需件数最多的组合，同件数按固定索引取首个。
    for i, entry in ipairs(catalog.bonds) do
        if book and book.bonds[i] and (bond == 0 or #entry[2] > #catalog.bonds[bond][2]) then bond = i end
    end
    local slots = row.blessingKeys or {}
    return {
        stage = data.stage, ticks = ticks, deaths = row.deaths,
        rare = (row.rareCardIds and #row.rareCardIds > 0 and 1 or 0) + 2*(row.sealSet or 0), bond = bond,
        first = blessing_id(slots[1]), second = blessing_id(slots[2]), route = row.breakthroughRoute or 0,
    }
end

-- 只在合格主线胜利后调用。预览只构造新表，绝不修改本局的快照。
function M.preview(profile, data, row, r)
    local i, b = index_of(row.heroCode), row.branch
    local stamp = codec.hero_stamp(data.runId)
    if not i or (b ~= 1 and b ~= 2) or not stamp or not profile then
        r.heroStatus, r.heroBookStatus = "战绩未提交", "星点未提交"
        return
    end
    -- 巡界奖励必须沿用本次主线已确认的英雄，不能在加赛后重新解析可变的战报。
    r.heroIndex = i
    local record, points = profile[i], profile.points
    local key, value, book = schema.heroKeys[i+1]
    r.heroStatus, r.heroBookStatus = "战绩保护", "星点保护"
    if record and record.stamp == stamp then
        r.heroStatus = "战绩已记"
    elseif record and record[b].wins < 2147483647 and type(data.elapsed) == "number"
        and type(row.deaths) == "number" then
        local old = record[b]
        local ticks = math.floor(data.elapsed * 4 + 0.5)
        local best = {}
        for k, v in pairs(old) do best[k] = v end
        if data.stage > old.stage or (data.stage == old.stage and ticks < old.ticks) then
            best = snapshot(data, row, ticks)
        end
        if data.stage == old.stage then best.deaths = math.min(old.deaths, row.deaths) end
        best.wins = old.wins + 1
        local nextRecord = {record[1], record[2], stamp=stamp}
        nextRecord[b] = best
        value = codec.encode_hero(i+1, nextRecord)
        if value then
            r.heroStatus, r.heroWins, r.heroBest = "战绩待提交", best.wins, best.stage
            r.doubleMastery = old.wins == 0 and record[3-b].wins > 0
        end
    end
    if points and points.stamp == stamp then
        r.heroBookStatus = "星点已记"
    elseif points and points[i] == 5 then
        r.heroBookStatus = "图鉴满星"
    elseif points then
        local nextPoints = {points[1], points[2], points[3], points[4], stamp=stamp}
        nextPoints[i] = points[i] + 1
        book = codec.encode_hero(1, nextPoints)
        if book then
            r.heroBookStatus, r.heroPoints = "星点待提交", nextPoints[i]
            r.heroStars = M.stars(nextPoints[i])
        end
    end
    -- 当前英雄已经满星时也要把上次中断的其他英雄图鉴目标合并回主档。
    if points and profile.repair and not book and points.stamp~=stamp then
        book=codec.encode_hero(1,{points[1],points[2],points[3],points[4],stamp=stamp})
        r.heroBookRepair=book~=nil
    end
    return key, value, book
end

-- 选将和专精选择只展示本地玩家的开局纪录。
function M.hint(id, code, branch)
    local archive = JiuDou.platform.archive
    local i = index_of(code)
    local h = i and archive and archive.hero_profile and archive.hero_profile(id)
    if not h then return "" end
    local record = h[i]
    if branch then
        if not record then return "" end
        local row = record[branch]
        return row.wins == 0 and "未通关" or row.wins .. "胜 · 最高" .. row.stage .. "关"
    end
    local text = {}
    if h.points then text[1] = "图鉴 " .. M.stars(h.points[i]) .. " 星" end
    if record then
        for b = 1, 2 do
            local stage = record[b].stage
            text[#text+1] = talents.path(code,b)[1] .. (stage > 0 and " " .. stage .. "关" or " 未通关")
        end
    end
    return table.concat(text, "   ")
end

function M.build_text(code, b, row)
    local path = talents.path(code,b)
    local names = {}
    for _, id in ipairs({row.first, row.second}) do
        if id > 0 then names[#names+1] = JiuDou.gameplay.domain.blessings.info[blessings[id]].name end
    end
    local route, n = "", row.route
    while n > 0 do
        route = ({"一","二","三"})[(n-1)%3+1] .. route
        n = math.floor((n-1)/3)
    end
    local set = ({"破军","通玄","镇岳","并肩","御器","反攻"})[math.floor(row.rare/2)]
    return (set and (set .. " · ") or "") .. (row.rare%2 == 1 and path.rareName or "无稀有") .. " · "
        .. (row.bond > 0 and catalog.bonds[row.bond][1] or "无组合") .. " · "
        .. (#names > 0 and table.concat(names,"/") or "无祝福") .. " · "
        .. (route ~= "" and "突破" .. route or "未突破")
end

JiuDou.publish("gameplay.meta.heroes", M)
return M
