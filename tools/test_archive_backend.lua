-- 从仓库根目录执行。只使用模拟 JAPI 和内存，不读取真实账号。
J = {Common = {Player = function(id) return id + 100 end}}
local function load_module(path)
    return dofile("Build/projects/JiuDou/scripts/globals/jiudou/" .. path .. ".lua")
end
load_module("core/00_namespace")
load_module("gameplay/meta/cultivation")
local kk = load_module("platform/kk_adapter")
local memory = load_module("platform/memory_adapter")
local codec = load_module("platform/archive_codec")
local schema = load_module("platform/archive_schema")

local keys, total = {}, 0
local function register(name, mode, index)
    local key = assert(schema.key(name, mode, index))
    assert(#key <= 63 and key:match("^[A-Z0-9]+$") and not keys[key])
    keys[key], total = true, total + 1
    assert(schema.can_write(key) == (key == "JT1PVE" or key == "JT1EQP" or key == "JT1RXP" or key == "JT1ACC" or key == "JT1ACH" or key == "JT1EVT"
        or key == "JT1HERO"
        or mode=="test" and (name=="seal" or name=="bag" and index<=18 or name=="preset" and index<=2)))
    assert(schema.can_read(key) == (schema.can_write(key) or key == "JD1PVE"))
end
for _, mode in ipairs({"test", "live"}) do
    for _, name in ipairs({"progress", "equipment", "relic", "account", "heroBook", "wukong", "houyi", "bull",
        "arthas", "achievement", "seal", "event", "meta"}) do register(name, mode) end
    for i = 1, 38 do register("bag", mode, i) end
    for i = 1, 8 do register("preset", mode, i) end
end
assert(total == 118 and keys.JD1BAG01 and keys.JT1SET08)
assert(not schema.can_read("JT1REL") and not schema.can_write("JT1REL"))
assert(not schema.key("progress", "offline") and not schema.key("bag", "test", 39))
assert(not schema.key("preset", "test", 0) and not schema.key("bag", "test"))

assert(codec.parse_progress("") == 0 and codec.parse_progress("20") == 20)
for _, value in ipairs({"21", "01", "+1", " 1", 2, "0.0", "1a"}) do
    assert(codec.parse_progress(value) == nil)
end
-- 成就只接受本版固定宽度的校验记录。0 仅用于空档，禁止主动清零。
assert(codec.decode_achievements("") == 0 and codec.encode_achievements(0) == "")
for mask = 1, 4095 do
    local raw = assert(codec.encode_achievements(mask))
    assert(#raw == 12 and codec.decode_achievements(raw) == mask)
end
local achievement = codec.encode_achievements(0xabc)
assert(not codec.decode_achievements(nil) and not codec.encode_achievements(nil))
for _, value in ipairs({-1,4096,2.5,"5",false}) do assert(not codec.encode_achievements(value)) end
for _, value in ipairs({1, false, "000", "0", "1abc", achievement:upper(), achievement:sub(1,-2),
    achievement .. "0", "2"..achievement:sub(2), "1abd"..achievement:sub(5), string.rep("a", 64)}) do
    assert(not codec.decode_achievements(value))
end
local run = codec.run_id(1700000000, 12, "PVE:1")
local nextRun = codec.run_id(1700000001, 12, "PVE:1")
local itemRaw={}
for _,kind in ipairs(schema.itemKeys) do
    local count=kind=="equipment" and 35 or 36
    local record=assert(codec.decode_items(kind,""))
    assert(#record.xp==count and not record.stamp and not codec.decode_items(kind,nil))
    record.stamp=codec.hero_stamp(run)
    assert(not codec.encode_items(kind,record))
    for i=0,100 do
        for j=1,count do record.xp[j]=(i+j)%101 end
        local raw=assert(codec.encode_items(kind,record))
        local copy=assert(codec.decode_items(kind,raw))
        assert(#raw==63 and copy.stamp==record.stamp and #copy.xp==count)
        for j=1,count do assert(record.xp[j]==copy.xp[j]) end
    end
    for j=1,count do record.xp[j]=100 end
    local raw=assert(codec.encode_items(kind,record))
    itemRaw[kind]=raw
    for i=1,#raw do
        local other=raw:sub(i,i)=="0" and "1" or "0"
        assert(not codec.decode_items(kind,raw:sub(1,i-1)..other..raw:sub(i+1)))
    end
    assert(not codec.decode_items(kind,raw:sub(2)) and not codec.decode_items(kind,raw.."0"))
    for _,bad in ipairs({101,-1,1.5,"1",false}) do
        record.xp[1]=bad
        assert(not codec.encode_items(kind,record))
    end
    record.xp[1]=1
    record.xp[count+1]=5
    assert(not codec.encode_items(kind,record))
end
assert(not codec.decode_items("equipment",itemRaw.relic) and not codec.decode_items("relic",itemRaw.equipment))
assert(#run == 26 and run ~= nextRun and run == codec.run_id(1700000000, 12, "PVE:1"))
assert(run ~= codec.run_id(1700000000, 13, "PVE:1") and run ~= codec.run_id(1700000000, 12, "PVE:2"))
assert(codec.run_id(nil, 12, 1) == codec.run_id(0, 12, 1))
assert(codec.run_id(nil, 12, "PVE:120") ~= codec.run_id(nil, 12, "PVE:201"))
-- 活动单键。满档后仍应更新场次，跨周按开局时间换期，不重置永久图鉴。
local eventRules = load_module("gameplay/event/rules")
local week = eventRules.current(1700000000)
local before,after = eventRules.current(316799),eventRules.current(316800)
assert(before.period+1==after.period and before.ends==after.starts and after.starts==316800)
assert(eventRules.current(after.starts+9*604800).theme==after.theme)
assert(not eventRules.current(nil) and not eventRules.current(0) and not eventRules.current(1.5))
local blank = codec.decode_event("")
assert(blank.period==0 and blank.count==0 and not blank.stamp and codec.encode_event(blank)=="")
local active = assert(eventRules.state(blank,week))
assert(active.count==0 and active.period==week.period and not eventRules.state(nil,week))
for i=1,10 do
    local token=codec.hero_stamp(codec.run_id(1700000000+i,i,"week"))
    local nextState=assert(eventRules.reward(active,week,token))
    assert(nextState.count==math.min(9,i) and nextState.stamp==token and active.stamp~=token)
    assert(eventRules.tier(nextState.count)==math.floor(math.min(i,9)/3))
    assert(not eventRules.reward(nextState,week,token))
    active=nextState
end
active.hero,active.points=4,5
local eventValue=assert(codec.encode_event(active))
local restored=assert(codec.decode_event(eventValue))
assert(#eventValue==32 and restored.hero==4 and restored.points==5 and restored.period==week.period)
assert(restored.count==9 and restored.stamp==active.stamp)
local newWeek = eventRules.current(week.ends)
local rolled = eventRules.state(restored,newWeek)
assert(rolled.count==0 and not rolled.stamp and rolled.hero==4 and rolled.points==5)
assert(not eventRules.state(rolled,week))
assert(not eventRules.reward(rolled,{enabled=false,period=rolled.period},active.stamp))
assert(not codec.decode_event(nil) and not codec.encode_event(nil))
for _,value in ipairs({"0",eventValue:sub(2),"9"..eventValue:sub(2),eventValue.."1",
    eventValue:sub(1,5).."8"..eventValue:sub(7),1,false}) do
    assert(not codec.decode_event(value))
end
for _,pair in ipairs({{"period",0},{"period",65536},{"count",10},{"stamp","bad"},
    {"hero",5},{"hero",0},{"points",0},{"points",6}}) do
    local copy=codec.decode_event(eventValue)
    copy[pair[1]]=pair[2]
    assert(not codec.encode_event(copy))
end

-- 账号单键只有空串表示成功加载的新档。损坏、伪造经验、非规范数字或错误场次不能覆盖。
local new = assert(codec.decode_account(""))
assert(new.xp == 0 and new.wins == 0 and new.lastRun == nil and not codec.encode_account(new))
local account = assert(codec.encode_account({wins = 1, xp = 60, lastRun = run}))
assert(#account <= 53 and codec.decode_account(account).lastRun == run)
for _, wins in ipairs({1, 16, 17, 18, 2147483647}) do
    local xp = math.min(wins * 60, 1000)
    local raw = assert(codec.encode_account({wins = wins, xp = xp, lastRun = nextRun}))
    local decoded = assert(codec.decode_account(raw))
    assert(#raw <= 53 and decoded.wins == wins and decoded.xp == xp and decoded.lastRun == nextRun)
    assert(not codec.encode_account({wins = wins, xp = xp + 1, lastRun = nextRun}))
end
for _, wins in ipairs({0, -1, 1.25, 2147483648, "1"}) do
    assert(not codec.encode_account({wins = wins, xp = 60, lastRun = run}))
end
for _, id in ipairs({run:upper(), run .. "0", run:sub(2), run:gsub("-", "x"), codec.run_id(nil, 42, "PVE")}) do
    assert(not codec.encode_account({wins = 1, xp = 60, lastRun = id}))
end
for _, raw in ipairs({1, false, "0", " ", "bad", account:sub(2), account .. " ",
    account:gsub("^1:", "2:"), account:gsub(":60:", ":61:"), account:gsub(":60:", ":060:"),
    account:gsub(run:gsub("%-", "%%-"), nextRun), account:sub(1,-2), string.rep("0",64)}) do
    assert(not codec.decode_account(raw))
end
assert(not codec.decode_account(nil))

for _, size in ipairs({1, 62, 63, 64, 126, 127, 99 * 63}) do
    local payload = string.rep("a", size)
    local record = assert(codec.encode(12, payload))
    assert(#record.header <= 63 and #record.chunks == math.ceil(size / 63))
    for _, chunk in ipairs(record.chunks) do assert(#chunk <= 63) end
    local revision, decoded = codec.decode(record)
    assert(revision == 12 and decoded == payload)
end
assert(not codec.encode(0, "a") and not codec.encode(1, string.rep("a", 99 * 63 + 1)))
assert(not codec.encode(1, "中文") and not codec.encode(1, "a\nb"))

local server = {}
local client = memory.new(server)
assert(client:read("A").revision == 0)
local function check(expected, reason, result, detail)
    assert(expected == result and reason == detail, tostring(reason) .. " / " .. tostring(detail))
end
check(false, "no_clear", client:commit("A", run, "seal", 0, "s"))
check(true, 1, client:commit("A", run, "main", 0, "p1"))
check(false, "duplicate", client:commit("A", run, "main", 0, "p2"))
check(false, "conflict", client:commit("A", run, "seal", 0, "s"))
check(true, 2, client:commit("A", run, "seal", 1, "p1s"))
check(false, "rejected", client:commit("A", run, "event", 2, "p1se", "rejected"))
assert(client:read("A").payload == "p1s")
check(nil, "unconfirmed", client:commit("A", run, "event", 2, "p1se", "unconfirmed"))
local reopened = memory.new(server)
assert(reopened:read("A").claims[run] == 7)
check(false, "duplicate", reopened:commit("A", run, "event", 2, "unexpected"))
check(true, 4, reopened:commit("A", nextRun, "main", 3, string.rep("b", 120)))
check(false, "duplicate", reopened:commit("A", run, "main", 4, "late"))
check(true, 1, reopened:commit("B", run, "main", 0, "p1"))
assert(reopened:read("A").revision == 4 and reopened:read("B").revision == 1)
local good = server.A
local function protect(reason, damaged)
    server.A = damaged
    check(nil, reason, client:read("A"))
    check(false, reason, client:commit("A", nextRun, "event", 4, "unexpected"))
    assert(server.A == damaged)
    server.A = good
end
protect("version", {header = good.header:gsub("^1:", "2:"), chunks = good.chunks})
protect("chunk", {header = good.header, chunks = {good.chunks[1]}})
protect("checksum", {header = good.header:gsub("^1:4:", "1:5:"), chunks = good.chunks})
local broken = {table.unpack(good.chunks)}
broken[2] = string.rep("z", 63)
protect("checksum", {header = good.header, chunks = broken})
protect("claims", codec.encode(4, "run:2,|fake"))
check(false, "capacity", client:commit("A", nextRun, "event", 4, string.rep("x", 6237)))
assert(server.A == good)

local test, valid, code, writes, reads = true, true, 0, 0, 0
JiuDou.runtime.japi = {
    RequestExtraBooleanData = function(op, player, key, value)
        if op == 74 then return test end
        assert(player == 101)
        if op == 55 then return valid end
        assert(op == 4 and schema.can_write(key) and #value <= 63)
        writes = writes + 1
        return true
    end,
    RequestExtraIntegerData = function(op, player)
        if op == 11 then return 1700000000 end
        assert(player == 101 and op == 6)
        return code
    end,
    RequestExtraStringData = function(op, player, key)
        assert(op == 5 and player == 101 and schema.can_read(key))
        reads = reads + 1
        return "1"
    end,
}
assert(kk.request("Integer", 11) == 1700000000)
assert(kk.request("String", 5, 101, "JD1PVE") == "1")
assert(not kk.request("Boolean", 4, 101, "JT1PVE", "2"))
for key in pairs(keys) do
    if not schema.can_read(key) then assert(not kk.request("String", 5, 101, key)) end
    if not schema.can_write(key) then assert(not kk.write(1, key, "2")) end
end
assert(not kk.write(1, "JT1PVE", "21") and not kk.write(1, "JT1REL", string.rep("1", 64)))
assert(not kk.write(1, "JT1PVE", "0"))
assert(not kk.write(1, "JT1ACC", "") and not kk.write(1, "JT1ACC", "0000000000000000"))
assert(not kk.write(1, "JT1ACC", account:sub(2)) and not kk.write(1, "JD1ACC", account))
assert(not kk.write(1, "JT1EVT", "") and not kk.write(1,"JT1EVT",eventValue:sub(2)))
assert(not kk.write(1, "JD1EVT", eventValue))
assert(not kk.write(1, "JT1ACH", "") and not kk.write(1, "JT1ACH", "000"))
assert(not kk.write(1, "JT1ACH", achievement:sub(2)) and not kk.write(1, "JD1ACH", achievement))
test = false
assert(not kk.write(1,"JT1EQP",itemRaw.equipment) and not kk.write(1,"JT1RXP",itemRaw.relic))
assert(not kk.write(1, "JT1EVT", eventValue))
assert(not kk.write(1, "JT1ACH", achievement))
assert(not kk.write(1, "JT1ACC", account))
assert(not kk.write(1, "JT1PVE", "2"))
test, valid = true, false
assert(not kk.write(1, "JT1PVE", "2"))
valid, code = true, 10322
assert(not kk.write(1, "JT1PVE", "2"))
code, JDTestLog = 0, true
assert(not kk.write(1, "JT1PVE", "2"))
JDTestLog = nil
assert(writes == 0 and reads == 1)
assert(not kk.write(1, "JT1REL", string.rep("a",16)))
assert(not kk.write(1,"JT1EQP",itemRaw.relic) and not kk.write(1,"JT1RXP",itemRaw.equipment))
assert(kk.write(1, "JT1PVE", "2") and kk.write(1, "JT1EQP",itemRaw.equipment))
assert(kk.write(1, "JT1ACC", account) and writes == 3)
assert(kk.write(1, "JT1ACH", achievement) and writes == 4)
assert(kk.write(1, "JT1EVT", eventValue) and writes == 5)
assert(kk.write(1, "JT1RXP", itemRaw.relic) and writes == 6)
JiuDou.runtime.japi.RequestExtraIntegerData = function() error("api unavailable") end
assert(kk.request("Integer", 11) == nil and not kk.write(1, "JT1PVE", "2"))
print("PASS archive backend: key isolation, KK guards, codec, replay, revision and corruption")
