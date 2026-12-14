--- 巡界星君。使用 KK 开局秒数锁定整场周次，跨周结算也归开局当期。
local M = {}
M.enabled = true
M.themes = {"雷霆","寒冰","烈焰","贪婪","智慧","生命","神兵","暗影","混沌"}
M.tiers = {3,6,9}

local WEEK = 7*86400
-- Unix 纪元起点为北京时间周四 08:00。第一期从此前的周一 00:00 起算。
local OFFSET = 3*86400+8*3600
local function integer(n,lo,hi)
    return type(n)=="number" and n%1==0 and n>=lo and n<=hi
end

function M.current(startTime)
    if not integer(startTime,1,4294967295) then return nil end
    local index = math.floor((startTime+OFFSET)/WEEK)
    local theme = index%#M.themes+1
    local starts = index*WEEK-OFFSET
    return {period=index+1,theme=theme,name=M.themes[theme],starts=starts,ends=starts+WEEK,enabled=M.enabled}
end

function M.tier(count)
    if not integer(count,0,9) then return 0 end
    for i=#M.tiers,1,-1 do
        if count>=M.tiers[i] then return i end
    end
    return 0
end

-- 不写零覆盖历史记录。旧期的图鉴目标仍有效，换期仅影响活动次数、外观与场次标记。
function M.state(raw,current)
    if type(current)~="table" or not integer(current.period,1,65535)
        or type(raw)~="table" or not integer(raw.period,0,current.period)
        or not integer(raw.count,0,9) or (raw.period==0 and raw.count~=0) then return nil end
    local same = raw.period==current.period
    return {period=current.period,count=same and raw.count or 0,stamp=same and raw.stamp or nil,
        hero=raw.hero or 0,points=raw.points or 0}
end

-- 仅由已核验主线和个人挑战资格的结算调用。返回候选，原快照不变。
function M.reward(s,current,stamp)
    if not current or not current.enabled then return nil,"活动未开启" end
    local state = M.state(s,current)
    if not state then return nil,"活动档保护" end
    if type(stamp)~="string" or #stamp~=16 or stamp:find("[^a-zA-Z0-9_%-]")
        or stamp:match("^00000[0-9a-f]") then return nil,"场次异常" end
    if state.stamp==stamp then return nil,"本场活动已记录" end
    return {period=current.period,count=math.min(9,state.count+1),stamp=stamp,hero=0,points=0}
end

JiuDou.publish("gameplay.event.rules",M)
return M
