--- 先按个人资格预览，再把有变化的字段各提交一次。回执不当作下局已读回的值。
local M = {}
local archive = JiuDou.module("platform.archive")
local eligibility = JiuDou.module("platform.eligibility")
local catalog = JiuDou.module("gameplay.adventure.catalog")
local schema = JiuDou.module("platform.archive_schema")
local adapter = JiuDou.module("platform.kk_adapter")
local cultivation = JiuDou.module("gameplay.meta.cultivation")
local codec = JiuDou.module("platform.archive_codec")
local achievements = JiuDou.module("gameplay.meta.achievements")
local receipts, resultRows = {}, {}

function M.reset()
    receipts, resultRows = {}, {}
end

function M.get_receipt(id)
    if not receipts[id] then return nil end
    local copy = {}
    for k, v in pairs(receipts[id]) do copy[k] = v end
    return copy
end

-- 主线和加赛都相对同一开局档计算累计变化，变更只能增加已解锁位。
local function achievement_delta(r, mask)
    local old = r.achievementBefore
    if old == nil or mask == nil then
        r.achievementStatus = "成就档保护"
        return
    end
    local names = {}
    for i, def in ipairs(achievements.list) do
        if achievements.has(old, i) and not achievements.has(mask, i) then
            r.achievementStatus = "成就档保护"
            return
        end
        if achievements.has(mask, i) and not achievements.has(old, i) then names[#names+1] = def.name end
    end
    local oldD, oldL = achievements.bonus(old)
    local newD, newL, count = achievements.bonus(mask)
    r.achievementAdded, r.achievementNames = #names, table.concat(names, "、")
    r.achievementDamageGain, r.achievementLifeGain = newD - oldD, newL - oldL
    r.achievementAfter, r.achievementCount = mask, count
    if #names == 0 then r.achievementStatus = "成就无新增" return end
    local raw = codec.encode_achievements(mask)
    r.achievementStatus = raw and "成就待提交" or "成就档保护"
    return raw
end

local function preview_achievements(profile, row, r)
    r.achievementBefore = profile.achievements
    if profile.achievements == nil or not codec.hero_stamp(r.runId) then
        r.achievementStatus = "成就档保护"
        return
    end
    -- 修行档异常只跳过累计胜场条件，不能从最高通关数猜测胜场。
    local wins = r.winsAfter or (profile.account and profile.account.wins)
    local mask = achievements.preview(profile.achievements, r.after, wins, row)
    return achievement_delta(r, mask)
end

function M.preview(data, id)
    local profile = archive.get_profile(id)
    local r = eligibility.evaluate(data, id, profile)
    r.runId, r.mode, r.before, r.after = data.runId, profile.mode, profile.cleared, profile.cleared
    r.progressStatus, r.bookStatus = "未提交", "图鉴未提交"
    if not r.eligible then
        r.progressStatus = r.reason
        return r
    end
    if r.mode == "live" then
        r.progressStatus, r.bookStatus = "正式档只读", "图鉴未开放"
        return r
    end
    r.after = r.advance and data.stage or r.before
    r.progressStatus = r.advance and "进度待提交" or "进度保持"
    local account = cultivation.preview(profile, data.runId, r)
    local encoded = account and codec.encode_account(account)
    if account and not encoded then r.accountStatus = "修行编码失败" end
    local row = data.players[id]
    local key, hero, points
    if row.heroCode and row.heroCode ~= "" then
        key, hero, points = JiuDou.gameplay.meta.heroes.preview(profile.heroes, data, row, r)
    end
    local flags = preview_achievements(profile, row, r)
    local old = catalog.decode(profile.book)
    local merged = old and catalog.merge(profile.book, row.catalog)
    if not merged then
        r.bookStatus = "图鉴已保护"
        return r, nil, encoded, key, hero, points, flags
    end
    local book = catalog.decode(merged)
    r.addedItems, r.addedBonds = book.count - old.count, book.groups - old.groups
    if merged == profile.book then
        r.bookStatus = "图鉴无新增"
        return r, nil, encoded, key, hero, points, flags
    end
    r.bookStatus = "图鉴待提交"
    return r, merged, encoded, key, hero, points, flags
end

local function submit(id, field, value)
    local key = schema.key(field, "test")
    local ok, accepted = pcall(adapter.write, id, key, value)
    local confirmed = ok and accepted == true
    print("JD_ARCHIVE submit player=" .. id .. " key=" .. key .. " accepted=" .. tostring(confirmed))
    return confirmed
end

local function submit_achievements(id, r, flags)
    if not flags then return end
    r.achievementSubmitted = submit(id, "achievement", flags)
    r.achievementStatus = r.achievementSubmitted and "成就已提交" or "成就未确认"
end

function M.commit_main(data)
    if not archive.claim_main(data) then return false end
    for id = 0, 11 do
        local row = data.players[id]
        if row then
            local r, merged, account, key, hero, points, flags = M.preview(data, id)
            if r.eligible and r.mode == "test" then
                if r.advance then
                    r.progressSubmitted = submit(id, "progress", tostring(r.after))
                    r.progressStatus = r.progressSubmitted and "进度已提交" or "提交未确认"
                end
                if account then
                    r.accountSubmitted = submit(id, "account", account)
                    r.accountStatus = r.accountSubmitted and "修行已提交" or "修行未确认"
                end
                if merged then
                    r.bookSubmitted = submit(id, "relic", merged)
                    r.bookStatus = r.bookSubmitted and "图鉴已提交" or "图鉴未确认"
                end
                if hero then
                    r.heroSubmitted = submit(id, key, hero)
                    r.heroStatus = r.heroSubmitted and (r.doubleMastery and "双专精达成" or "专精胜场+1") or "战绩未确认"
                end
                if points then
                    r.heroBookSubmitted = submit(id, "heroBook", points)
                    local text = r.heroBookRepair and "星点已补记" or ("星点+1 " .. r.heroPoints .. "/5")
                    r.heroBookStatus = r.heroBookSubmitted and text or "星点未确认"
                end
                submit_achievements(id, r, flags)
            end
            receipts[id], resultRows[id] = r, row
            row.receipt = M.get_receipt(id)
            if data.outcome == "WIN" then
                row.archive, row.bookStatus = r.progressStatus, r.bookStatus
            end
            print("JD_SETTLE run=" .. data.runId .. " player=" .. id .. " reason=" .. r.reason
                .. " account=" .. (r.accountStatus or "-") .. " hero=" .. (r.heroStatus or "-") .. " stars=" .. (r.heroBookStatus or "-")
                .. " achievement=" .. (r.achievementStatus or "-") .. " new=" .. (r.achievementAdded or 0)
                .. " bosses=" .. tostring(r.bossCount) .. " observation=" .. r.observation)
        end
    end
    return true
end

-- 加赛资格来自主线内部回执。个人贡献在首领战裁决，拒绝从客户端提供胜利快照。
function M.claim_seal(run,id)
    local r=receipts[id]
    if not r or r.mode~="test" or not r.eligible or r.runId~=run then return false,"主线资格不符" end
    if r.sealClaimed then return false,"已处理本次战印挑战" end
    local profile=archive.get_profile(id)
    if not profile.playing or profile.disabled or profile.runId~=run then return false,"已离场或禁存" end
    r.sealClaimed=true
    return true
end

-- 只依据本人的存档受理结果合并双王资格，保留本局主线已提交的成就并集。
function M.reward_accepted(kind, run, id)
    local r = receipts[id]
    if not r or not r.eligible or r.mode ~= "test" or r.runId ~= run then return false end
    local profile = archive.get_profile(id)
    if profile.disabled or not profile.playing or profile.runId ~= run then return false end
    if kind == "seal" and r.sealClaimed and not r.sealAccepted then
        r.sealAccepted = true
    elseif kind == "event" and r.eventSubmitted and not r.eventAccepted then
        r.eventAccepted = true
    else
        return false
    end
    if r.sealAccepted and r.eventAccepted and r.achievementAfter ~= nil and r.achievementSubmitted ~= false then
        local mask = achievements.dual(r.achievementAfter)
        if mask and mask ~= r.achievementAfter then
            -- 追加成就单独取回执。第二次提交失败不能抹去主线已经受理的成就。
            local candidate=M.get_receipt(id)
            submit_achievements(id,candidate,achievement_delta(candidate,mask))
            r.dualSubmitted=candidate.achievementSubmitted==true
            if r.dualSubmitted then
                for key,value in pairs(candidate) do r[key]=value end
            end
        end
    end
    resultRows[id].receipt = M.get_receipt(id)
    return true
end

-- 由巡界战裁决后进入。先提交周期记录及图鉴目标，受理后再把目标镜像到 JT1HERO。
-- 两次调用都不修改开局战力。未确认的活动档不重试、不发双王成就。
function M.commit_event(run,id)
    local r,row=receipts[id],resultRows[id]
    if not r or not row or r.mode~="test" or not r.eligible or r.runId~=run or row.left then
        return nil,"主线资格不符"
    end
    if r.eventClaimed then return nil,"本场巡界已处理" end
    local profile=archive.get_profile(id)
    if not profile.playing or profile.disabled or profile.runId~=run then return nil,"离场或禁存" end
    local rules=JiuDou.gameplay.event.rules
    local current=rules.current(profile.startTime)
    local before=rules.state(profile.event,current)
    if not current or not current.enabled or not before then return nil,"活动未开启或存档保护" end
    local stamp=codec.hero_stamp(run)
    local after,err=rules.reward(before,current,stamp)
    if not after then return nil,err end
    local points=profile.heroes and profile.heroes.points
    local hero=r.heroIndex
    if not hero then return nil,"主线英雄或专精未确认" end
    if not points or r.heroBookSubmitted==false or r.progressSubmitted==false then
        return nil,"主线或图鉴回执待核实"
    end
    local prior=points[hero]
    if r.heroBookSubmitted and r.heroPoints then prior=math.max(prior,r.heroPoints) end
    if prior<5 and not r.heroBookSubmitted and points.stamp~=stamp then return nil,"主线星点未提交" end
    local goal=math.min(5,prior+1)
    after.hero,after.points=hero,goal
    local raw=codec.encode_event(after)
    local merged={points[1],points[2],points[3],points[4],stamp=stamp}
    merged[hero]=goal
    local book=codec.encode_hero(1,merged)
    if not raw or not book then return nil,"活动编码异常" end
    r.eventClaimed=true
    r.eventSubmitted=submit(id,"event",raw)
    if not r.eventSubmitted then
        row.receipt=M.get_receipt(id)
        return nil,"活动提交未确认"
    end
    r.eventPeriod,r.eventCount,r.eventPoints=current.period,after.count,goal
    r.eventGain=goal-prior
    if r.eventGain>0 then r.eventBookSubmitted=submit(id,"heroBook",book) end
    local status=r.eventBookSubmitted==false and "已提交，图鉴待补记" or "已提交"
    local tier=rules.tier(after.count)
    M.reward_accepted("event",run,id)
    return {count=after.count,points=goal,gain=r.eventGain,status=status,
        tier=tier>rules.tier(before.count) and tier or nil}
end

-- 旧的通用挑战入口不接受写入。
function M.commit_challenge(kind, snapshot)
    return false, "挑战未开放"
end

JiuDou.publish("platform.settlement", M)
return M
