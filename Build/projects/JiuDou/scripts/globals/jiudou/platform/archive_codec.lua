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
-- 记录图鉴应达到的目标值，重读时只补差，不重复发放增量。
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

-- 字段名、宽度、上限。突破用三进制的 1/2/3 表达最多五次实际选项。
local columns = {
    {"wins",6,2147483647}, {"stage",1,20}, {"ticks",3,7200}, {"deaths",1,63},
    -- 稀有卡占最低位，套效编号占高位。第三阶段的 0/1 仍原样解码。
    {"rare",1,13}, {"bond",1,28}, {"first",1,9}, {"second",1,9}, {"route",2,363},
}

function M.encode_hero(index, record)
    if not schema.heroKeys[index] or type(record) ~= "table" or type(record.stamp) ~= "string"
        or #record.stamp ~= 16 or record.stamp:find("[^%w_%-]") or record.stamp:sub(1,5) == "00000"
        and alphabet:find(record.stamp:sub(6,6),1,true) <= 16 then return nil end
    local body = "1" .. index .. record.stamp
    local active = false
    if index == 1 then
        for i = 1, 4 do
            local p = record[i]
            if type(p) ~= "number" or p % 1 ~= 0 or p < 0 or p > 5 then return nil end
            body = body .. digits(p,1)
            active = active or p > 0
        end
    else
        for branch = 1, 2 do
            local row = record[branch]
            if type(row) ~= "table" then return nil end
            for _, col in ipairs(columns) do
                local n = row[col[1]] or 0
                if type(n) ~= "number" or n % 1 ~= 0 or n < 0 or n > col[3]
                    or (row.wins == 0 and n ~= 0) then return nil end
                body = body .. digits(n,col[2])
            end
            if not row.wins or (row.wins > 0 and (not row.stage or row.stage == 0)) then return nil end
            active = active or row.wins > 0
        end
    end
    if active then return body .. checksum(body) end
end

function M.decode_hero(index, raw)
    if not schema.heroKeys[index] then return nil end
    if raw == "" then
        if index == 1 then return {0,0,0,0} end
        return {{wins=0,stage=0},{wins=0,stage=0}}
    end
    if type(raw) ~= "string" or #raw ~= (index == 1 and 30 or 60)
        or raw:find("[^0-9a-zA-Z_%-]") then return nil end
    local record, pos = {stamp=raw:sub(3,18)}, 19
    local function read(width)
        local value = 0
        for i = 1, width do
            value = value * 64 + alphabet:find(raw:sub(pos,pos),1,true) - 1
            pos = pos + 1
        end
        return value
    end
    if index == 1 then
        for i = 1, 4 do record[i] = read(1) end
    else
        for i = 1, 2 do
            record[i] = {}
            for _, col in ipairs(columns) do record[i][col[1]] = read(col[2]) end
        end
    end
    if M.encode_hero(index, record) == raw then return record end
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
