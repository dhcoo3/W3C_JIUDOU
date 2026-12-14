--- 离线协议测试。调用方持有 server 表以模拟重开地图，不接入真实玩家或 KK。
local M = {}
local codec = JiuDou.module("platform.archive_codec")
local phases = {main = 1, seal = 2, event = 4}

function M.new(server)
    return setmetatable({server = server or {}}, {__index = M})
end

local function valid_id(id)
    return type(id) == "string" and #id <= 32 and id:match("^[%w_-]+$")
end

-- 领取记录按场次排序，保证完全相同的状态得到相同的字节序列。
local function encode(state)
    local ledger = {}
    for id, flags in pairs(state.claims) do
        ledger[#ledger + 1] = id .. ":" .. flags .. ","
    end
    table.sort(ledger)
    return codec.encode(state.revision, table.concat(ledger) .. "|" .. state.payload)
end

local function decode(record)
    local revision, text = codec.decode(record)
    if not revision then return nil, text end
    local ledger, payload = text:match("^([^|]+)|(.*)$")
    if not ledger then return nil, "claims" end
    local claims, index = {}, 1
    while index <= #ledger do
        local id, flags, nextIndex = ledger:match("^([%w_-]+):([1357]),()", index)
        if not valid_id(id) or claims[id] then return nil, "claims" end
        claims[id], index = tonumber(flags), nextIndex
    end
    return {revision = revision, claims = claims, payload = payload}
end

function M:read(account)
    if not valid_id(account) then return nil, "account" end
    local record = self.server[account]
    if record == nil then return {revision = 0, claims = {}, payload = ""} end
    return decode(record)
end

-- 先校验整份旧档，再检查幂等与修订号；各阶段共享同一份个人快照。
function M:commit(account, runId, phase, expectedRevision, payload, simulate)
    local bit = phases[phase]
    if not bit or not valid_id(runId) or type(payload) ~= "string" then return false, "input" end
    local state, reason = self:read(account)
    if not state then return false, reason end
    local flags = state.claims[runId] or 0
    if math.floor(flags / bit) % 2 == 1 then return false, "duplicate" end
    if phase ~= "main" and flags == 0 then return false, "no_clear" end
    if state.revision ~= expectedRevision then return false, "conflict" end
    state.claims[runId] = flags + bit
    state.revision, state.payload = state.revision + 1, payload
    local record, err = encode(state)
    if not record then return false, err end
    local verified, failure = decode(record)
    if not verified then return false, failure end
    if simulate == "rejected" then return false, "rejected" end
    -- 内存中可一次替换，不能据此推断 KK 多个 Key 写入的原子性。
    self.server[account] = record
    if simulate == "unconfirmed" then return nil, "unconfirmed" end
    return true, verified.revision
end

JiuDou.publish("platform.memory_adapter", M)
return M
