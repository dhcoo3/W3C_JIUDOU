--- 先按个人资格预览，再把有变化的字段各提交一次。回执不当作下局已读回的值。
local M = {}
local archive = JiuDou.module("platform.archive")
local eligibility = JiuDou.module("platform.eligibility")
local items = JiuDou.module("gameplay.meta.items")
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
    for k, v in pairs(receipts[id]) do
        if type(v)=="table" then
            copy[k]={}
            for stat,n in pairs(v) do copy[k][stat]=n end
        else copy[k]=v end
    end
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
    local before, _, oldPower = achievements.bonus(old)
    local after, count, newPower = achievements.bonus(mask)
    r.achievementAdded, r.achievementNames = #names, table.concat(names, "、")
    r.achievementGains, r.achievementPowerGain = {}, newPower-oldPower
    for stat,n in pairs(after) do
        local delta=n-(before[stat] or 0)
        if delta>0 then r.achievementGains[stat]=delta end
    end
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

-- 只用主线终点冻结的去重记录。装备和遗物各自持有场次标记，独立保护及提交。
local itemLabels={equipment="装备",relic="遗物"}
local function preview_items(kind, profile, row, r)
    local old,seen=profile[kind],row[kind.."Seen"]
    local label,status=itemLabels[kind],kind.."Status"
    local stamp=codec.hero_stamp(r.runId)
    r[status]=label.."档已保护"
    if not old or not stamp or type(seen)~="table" then return nil end
    if old.stamp==stamp then
        r[status]=label.."本场已记录"
        return nil
    end
    local nextRecord={xp={},stamp=stamp}
    local gain,levels=0,0
    for i,xp in ipairs(old.xp) do
        local value=xp
        if seen[i]==true then
            value=math.min(items.MAX_XP,xp+items.AWARD)
            gain=gain+value-xp
            levels=levels+items.level(value)-items.level(xp)
        end
        nextRecord.xp[i]=value
    end
    if gain==0 then r[status]=label.."无新增" return nil end
    local raw=codec.encode_items(kind,nextRecord)
    if not raw then return nil end
    r[kind.."Gain"],r[kind.."Upgrades"]=gain,levels
    r[status]=label.."待提交"
    return raw
end

function M.preview(data, id)
    local profile = archive.get_profile(id)
    local r = eligibility.evaluate(data, id, profile)
    r.runId, r.mode, r.before, r.after = data.runId, profile.mode, profile.cleared, profile.cleared
    r.progressStatus = "未提交"
    if not r.eligible then
        r.progressStatus = r.reason
        return r
    end
    if r.mode == "live" then
        r.progressStatus = "正式档只读"
        return r
    end
    r.after = r.advance and data.stage or r.before
    r.progressStatus = r.advance and "进度待提交" or "进度保持"
    local account = cultivation.preview(profile, data.runId, r)
    local encoded = account and codec.encode_account(account)
    if account and not encoded then r.accountStatus = "修行编码失败" end
    local row = data.players[id]
    local mastery
    if row.heroCode and row.heroCode ~= "" then
        mastery = JiuDou.gameplay.meta.heroes.preview(profile.heroes, data, row, r)
    end
    local flags = preview_achievements(profile, row, r)
    local records={}
    for _,kind in ipairs(schema.itemKeys) do records[kind]=preview_items(kind,profile,row,r) end
    return r, records, encoded, mastery, flags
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
            local r, records, account, mastery, flags = M.preview(data, id)
            if r.eligible and r.mode == "test" then
                if r.advance then
                    r.progressSubmitted = submit(id, "progress", tostring(r.after))
                    r.progressStatus = r.progressSubmitted and "进度已提交" or "提交未确认"
                end
                if account then
                    r.accountSubmitted = submit(id, "account", account)
                    r.accountStatus = r.accountSubmitted and "修行已提交" or "修行未确认"
                end
                for _,kind in ipairs(schema.itemKeys) do
                    if records[kind] then
                        local ok=submit(id,kind,records[kind])
                        r[kind.."Submitted"]=ok
                        r[kind.."Status"]=itemLabels[kind]..(ok and
                            ("熟练度 +"..r[kind.."Gain"].." · "..r[kind.."Upgrades"].."件升级") or "提交未确认")
                    end
                end
                if mastery then
                    r.heroBookSubmitted = submit(id, "heroBook", mastery)
                    local up = r.heroLevel > r.heroLevelBefore and ("  升至 Lv."..r.heroLevel) or ""
                    r.heroBookStatus = r.heroBookSubmitted and (r.heroName.." 熟练度 +"..r.heroGain..up)
                        or "熟练度提交未确认"
                end
                submit_achievements(id, r, flags)
            end
            receipts[id], resultRows[id] = r, row
            row.receipt = M.get_receipt(id)
            if data.outcome == "WIN" then
                row.archive = r.progressStatus
            end
            print("JD_SETTLE run=" .. data.runId .. " player=" .. id .. " reason=" .. r.reason
                .. " account=" .. (r.accountStatus or "-") .. " mastery=" .. (r.heroBookStatus or "-")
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

-- 巡界独立结算周期次数和外观，不依赖熟练度回执。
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
    if r.progressSubmitted==false then return nil,"主线进度待核实" end
    -- 只有旧档未完成迁移时保留历史目标，避免巡界先于熟练度成功落盘时丢失补记。
    local xp=profile.heroes and profile.heroes.xp
    if not xp or xp.legacy then
        after.hero,after.points=before.hero,before.points
    end
    local raw=codec.encode_event(after)
    if not raw then return nil,"活动编码异常" end
    r.eventClaimed=true
    r.eventSubmitted=submit(id,"event",raw)
    if not r.eventSubmitted then
        row.receipt=M.get_receipt(id)
        return nil,"活动提交未确认"
    end
    r.eventPeriod,r.eventCount=current.period,after.count
    local tier=rules.tier(after.count)
    M.reward_accepted("event",run,id)
    return {count=after.count,status="已提交",
        tier=tier>rules.tier(before.count) and tier or nil}
end

-- 旧的通用挑战入口不接受写入。
function M.commit_challenge(kind, snapshot)
    return false, "挑战未开放"
end

JiuDou.publish("platform.settlement", M)
return M
