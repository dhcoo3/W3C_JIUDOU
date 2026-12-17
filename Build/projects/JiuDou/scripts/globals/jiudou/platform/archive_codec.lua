--- 原通关协议保持不变。分块协议只供离线预演，不能套用到现有 KK 键。
local M = {}
local schema = JiuDou.module("platform.archive_schema")
local cultivation = JiuDou.module("gameplay.meta.cultivation")

function M.parse_progress(text)
    if text == "" then return 0 end -- 调用方先检查平台加载状态
    if type(text) ~= "string" or not text:match("^%d%d?$") then return nil end
    local n = tonumber(text)
    if n <= 20 and tostring(n) == text then return n end
end

-- Adler-32 检测错块和损坏，不承担鉴权。分开格式化两个 16 位整数。
local function checksum(text)
    local a, b = 1, 0
    for i = 1, #text do
        a = (a + text:byte(i)) % 65521
        b = (b + a) % 65521
    end
    return string.format("%04x%04x", b, a)
end

-- JT1ACH 的十二个成就按固定编号占位。空档只接受 KK 成功读回的空串。
function M.encode_achievements(mask)
    if type(mask) ~= "number" or mask % 1 ~= 0 or mask < 0 or mask > 4095 then return nil end
    if mask == 0 then return "" end
    local body = string.format("1%03x", mask)
    return body .. checksum(body)
end

function M.decode_achievements(raw)
    if raw == "" then return 0 end
    if type(raw) ~= "string" or #raw ~= 12 or not raw:match("^1%x+$") then return nil end
    local mask = tonumber(raw:sub(2,4), 16)
    if M.encode_achievements(mask) == raw then return mask end
end

-- 只使用同步输入。离线缺少 KK 开局时间时使用固定 0，禁止取本机时间或随机数。
local function hex32(n)
    n = math.floor(tonumber(n) or 0)
    return string.format("%04x%04x", math.floor(n / 65536) % 65536, n % 65536)
end

function M.run_id(startTime, seed, session)
    local label = hex32(session)
    if type(session) == "string" then
        local a, b = 1, 1
        for i = 1, #session do
            a = (a * 131 + session:byte(i)) % 65521
            b = (b * 257 + session:byte(i)) % 65519
        end
        label = string.format("%04x%04x", a, b)
    end
    return hex32(startTime) .. "-" .. hex32(seed) .. "-" .. label
end

-- 6 位一字符，完整保留场次的 96 位。字母表不包含同步包分隔符。
local alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
local function digits(value, width)
    local s = ""
    for i = 1, width do
        local n = value % 64 + 1
        s = alphabet:sub(n, n) .. s
        value = math.floor(value / 64)
    end
    return s
end

function M.hero_stamp(run)
    if type(run) ~= "string" or #run ~= 26 or run:sub(1,8) == "00000000"
        or not run:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%x%x%x%x%-%x%x%x%x%x%x%x%x$") then return end
    local stamp = run:gsub("-", ""):gsub("%x%x%x", function(part) return digits(tonumber(part,16), 2) end)
    return stamp
end

-- JT1EVT 的 3、6、9 档外观由当期次数确定，满档后仍更新完整场次标记。
-- 旧版图鉴目标字段只供迁移，不再增加。
local function in_range(n,lo,hi)
    return type(n)=="number" and n%1==0 and n>=lo and n<=hi
end

function M.encode_event(s)
    if type(s)~="table" then return nil end
    local hero,points = s.hero,s.points
    if hero==nil then hero=0 end
    if points==nil then points=0 end
    if s.period==0 and s.count==0 and s.stamp==nil and hero==0 and points==0 then return "" end
    if not in_range(s.period,1,65535) or not in_range(s.count,1,9)
        or not in_range(hero,0,4) or not in_range(points,0,5) or (hero==0)~=(points==0)
        or type(s.stamp)~="string" or #s.stamp~=16 or s.stamp:find("[^a-zA-Z0-9_%-]")
        or (s.stamp:sub(1,5)=="00000" and alphabet:find(s.stamp:sub(6,6),1,true)<=16) then return nil end
    local body = string.format("1%04x%d%d%d",s.period,s.count,hero,points)..s.stamp
    return body..checksum(body)
end

function M.decode_event(raw)
    if raw=="" then return {period=0,count=0,hero=0,points=0} end
    if type(raw)~="string" or #raw~=32 or raw:sub(1,1)~="1" then return nil end
    local s = {period=tonumber(raw:sub(2,5),16), count=tonumber(raw:sub(6,6)),
        hero=tonumber(raw:sub(7,7)),points=tonumber(raw:sub(8,8)),stamp=raw:sub(9,24)}
    if M.encode_event(s)==raw then return s end
end

local function valid_stamp(stamp)
    return type(stamp)=="string" and #stamp==16 and not stamp:find("[^a-zA-Z0-9_%-]")
        and (stamp:sub(1,5)~="00000" or alphabet:find(stamp:sub(6,6),1,true)>16)
end

-- 图鉴 v1：类别版本 1 字符 + 场次 16 + 36 个七位值 42 + 校验 4 = 63。
-- 槽位固定，装备第 36 项须为零。每次只缓存最多 12 位，兼容 32 位环境。
local itemCount = {equipment=35, relic=36}
local itemVersion = {equipment="E", relic="R"}
local function item_check(body)
    -- 24 位校验仅用于检测损坏。中间值不超过双精度可精确表示的整数范围。
    local hash=0
    for i=1,#body do hash=(hash*131+body:byte(i))%16777216 end
    return digits(hash,4)
end

function M.encode_items(kind, record)
    local count=itemCount[kind]
    if not count or type(record)~="table" or type(record.xp)~="table"
        or not valid_stamp(record.stamp) then return nil end
    for index in pairs(record.xp) do
        if not in_range(index,1,count) then return nil end
    end
    local body,active=itemVersion[kind]..record.stamp,false
    local value,bits=0,0
    for i=1,36 do
        local xp=record.xp[i]
        if i>count then xp=0 end
        if not in_range(xp,0,100) then return nil end
        active=active or xp>0
        value,bits=value*128+xp,bits+7
        while bits>=6 do
            bits=bits-6
            local divisor=2^bits
            body=body..digits(math.floor(value/divisor),1)
            value=value%divisor
        end
    end
    if active then return body..item_check(body) end
end

function M.decode_items(kind,raw)
    local count=itemCount[kind]
    if not count or type(raw)~="string" then return nil end
    local record={xp={}}
    if raw=="" then
        for i=1,count do record.xp[i]=0 end
        return record
    end
    if #raw~=63 or raw:sub(1,1)~=itemVersion[kind] or raw:find("[^a-zA-Z0-9_%-]")
        or item_check(raw:sub(1,59))~=raw:sub(60) then return nil end
    record.stamp=raw:sub(2,17)
    if not valid_stamp(record.stamp) then return nil end
    local pos,active,value,bits=18,false,0,0
    for i=1,36 do
        while bits<7 do
            value=value*64+alphabet:find(raw:sub(pos,pos),1,true)-1
            pos,bits=pos+1,bits+6
        end
        bits=bits-7
        local divisor=2^bits
        local xp=math.floor(value/divisor)
        value=value%divisor
        if xp>100 or (i>count and xp~=0) then return nil end
        if i<=count then record.xp[i]=xp end
        active=active or xp>0
    end
    if active then return record end
end

-- JT1HERO v2：版本、类别、场次、每英雄两位六十四进制熟练度、校验。
-- v1 的四个一位星点只允许读取，按固定历史比例换算。
local mastery = JiuDou.module("gameplay.meta.heroes")
function M.encode_hero(index, record)
    if index~=1 or type(record)~="table" or not valid_stamp(record.stamp) then return nil end
    local body, active = "21"..record.stamp, false
    for i in ipairs(mastery.list) do
        local xp=record[i]
        if not in_range(xp,0,math.min(mastery.MAX_XP,4095)) then return nil end
        body=body..digits(xp,2)
        active=active or xp>0
    end
    if active and #body+8<=schema.maxLength then return body..checksum(body) end
end

function M.decode_hero(index, raw)
    if index~=1 or type(raw)~="string" then return nil end
    local record={}
    for i in ipairs(mastery.list) do record[i]=0 end
    if raw=="" then record.legacy=true return record end
    local legacy=raw:sub(1,2)=="11"
    -- v2 后续追加槽位时，已校验的旧四人档只为新英雄补零。
    local count=legacy and 4 or (#raw-26)/2
    if (legacy and #raw~=30) or (not legacy and raw:sub(1,2)~="21")
        or not in_range(count,4,#mastery.list) or #raw>schema.maxLength
        or raw:find("[^%w_%-]") or checksum(raw:sub(1,-9))~=raw:sub(-8) then return nil end
    record.stamp=raw:sub(3,18)
    if not valid_stamp(record.stamp) then return nil end
    local pos, active=19,false
    for i=1,count do
        local value=0
        for k=1,legacy and 1 or 2 do
            value=value*64+alphabet:find(raw:sub(pos,pos),1,true)-1
            pos=pos+1
        end
        if value>(legacy and 5 or mastery.MAX_XP) then return nil end
        record[i]=legacy and value*10 or value
        active=active or value>0
    end
    record.legacy=legacy
    if active then return record end
end

-- JT1ACC 为单键快照，版本 1 固定格式。校验覆盖经验、通关次数和最近一次领取场次。
-- 未通关过的玩家只接收 KK 明确返回的空串，不向服务器提交零值初始化。
function M.encode_account(account)
    if type(account) ~= "table" then return nil end
    local xp, wins, run = account.xp, account.wins, account.lastRun
    if type(wins) ~= "number" or wins < 1 or wins > 2147483647 or wins % 1 ~= 0
        or xp ~= cultivation.xp_for_wins(wins) or type(run) ~= "string" or #run ~= 26
        or not run:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%x%x%x%x%-%x%x%x%x%x%x%x%x$")
        or run ~= run:lower() or run:sub(1, 8) == "00000000" then return nil end
    local body = string.format("1:%d:%d:%s", xp, wins, run)
    return body .. ":" .. checksum(body)
end

function M.decode_account(raw)
    if raw == "" then return {xp = 0, wins = 0} end
    if type(raw) ~= "string" or #raw > schema.maxLength then return nil end
    local xp, wins, run = raw:match("^1:(%d+):(%d+):([%x%-]+):%x+$")
    if not xp then return nil end
    local account = {xp = tonumber(xp), wins = tonumber(wins), lastRun = run}
    -- 重新编码同时校验版本、校验码、经验曲线、数值范围及十进制规范。
    if M.encode_account(account) == raw then return account end
end

local function prefix(revision, count)
    return table.concat({schema.version, revision, count}, ":") .. ":"
end

function M.encode(revision, payload)
    if type(revision) ~= "number" or revision % 1 ~= 0 or revision < 1 or revision > 2147483647 then
        return nil, "revision"
    end
    if type(payload) ~= "string" or not payload:match("^[ -~]+$") then return nil, "payload" end
    local width = schema.maxLength
    if #payload > 99 * width then return nil, "capacity" end
    local chunks = {}
    for i = 1, #payload, width do
        chunks[#chunks + 1] = payload:sub(i, i + width - 1)
    end
    local head = prefix(math.floor(revision), #chunks)
    return {header = head .. checksum(head .. payload), chunks = chunks}
end

function M.decode(record)
    if type(record) ~= "table" or type(record.header) ~= "string" or #record.header > schema.maxLength
        or type(record.chunks) ~= "table" then return nil, "header" end
    local version, rev, size, hash = record.header:match("^(%d+):(%d+):(%d+):(%x+)$")
    if not version then return nil, "header" end
    if version ~= tostring(schema.version) then return nil, "version" end
    local revision, count = tonumber(rev), tonumber(size)
    if revision < 1 or revision > 2147483647 or count < 1 or count > 99 then return nil, "header" end
    for index in pairs(record.chunks) do
        if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > count then
            return nil, "chunk"
        end
    end
    for i = 1, count do
        local chunk = record.chunks[i]
        if type(chunk) ~= "string" or #chunk > schema.maxLength or not chunk:match("^[ -~]+$")
            or (i < count and #chunk ~= schema.maxLength) then return nil, "chunk" end
    end
    local payload = table.concat(record.chunks)
    local head = prefix(revision, count)
    if head .. hash ~= record.header or checksum(head .. payload) ~= hash then return nil, "checksum" end
    return revision, payload
end

JiuDou.publish("platform.archive_codec", M)
return M
