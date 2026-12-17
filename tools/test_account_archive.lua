-- 模拟账号档读回和多人同步。仅运行本地 Lua，不读写真实 KK 数据。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function load_module(name) return dofile(root .. name .. ".lua") end
local function id(v) return v end
local count, localId, stamp, test = 1, 0, 1700000000, true
local code, db, attempts = {}, {}, {}
local heroStore, achievements, eventStore = {}, {}, {}
local items = {JT1EQP={},JT1RXP={}}
local sender, payload, sent, trigger, timers, callbacks
J = {Common = {
    Player = id, GetPlayerId = id, GetLocalPlayer = function() return localId end,
    GetPlayerSlotState = function(i) return i < count and 1 or 0 end,
    GetPlayerController = function() return 1 end, MAP_CONTROL_USER = 1, PLAYER_SLOT_STATE_PLAYING = 1,
    CreateTrigger = function() return {} end, TriggerAddAction = function(t,f) t.fire = f end,
}}
load_module("core/00_namespace")
load_module("gameplay/adventure/catalog")
load_module("gameplay/meta/cultivation")
load_module("gameplay/meta/heroes")
load_module("platform/archive_schema")
local codec = load_module("platform/archive_codec")
load_module("platform/kk_adapter")
load_module("platform/eligibility")
load_module("platform/settlement")
local archive = load_module("platform/archive")
JiuDou.core.resource = {trigger = function(_,t) return t end}
JiuDou.core.timer = {after = function(s,fn) timers[s] = fn end}
JiuDou.platform.sync = {
    is_available = function() return true end,
    register_sync_data = function(t,k) trigger = t assert(k == "JD_PVE_Progress1") return true end,
    send_sync_data = function(k,v)
        assert(k == "JD_PVE_Progress1" and #v <= 200)
        sent[#sent+1] = v
    end,
    get_sync_player = function() return sender end,
    get_sync_data = function() return payload end,
}
JiuDou.runtime.japi = {
    RequestExtraBooleanData = function(n)
        if n == 74 then return test end
        return n == 55
    end,
    RequestExtraIntegerData = function(n,i)
        if n == 11 then return stamp end
        if n == 6 then return code[i] or 0 end
    end,
    RequestExtraStringData = function(n,i,key)
        attempts[key] = (attempts[key] or 0) + 1
        assert(n == 5)
        if key == "JT1PVE" or key == "JD1PVE" then return "10" end
        if items[key] then return items[key][i] or "" end
        if key == "JT1EVT" then
            if eventStore[i] == "loadError" then code[i] = 1 return "" end
            if eventStore[i] == "exception" then error("event read error") end
            return eventStore[i]
        end
        if key == "JT1ACH" then
            if achievements[i] == "loadError" then code[i] = 1 return "" end
            if achievements[i] == "exception" then error("unavailable") end
            return achievements[i]
        end
        if key:sub(1,4) == "JT1H" then return heroStore[key] end
        if key == "JT1ACC" then
            if db[i] == "loadError" then code[i] = 2 return "" end
            if db[i] == "exception" then error("read failed") end
            return db[i]
        end
    end,
}

local function prepare()
    callbacks, sent, timers, attempts, code = 0, {}, {}, {}, {}
    archive.prepare({}, function() callbacks = callbacks + 1 end)
    if count > 1 then
        assert(callbacks == 0 and archive.limit() == 0)
        timers[0.10]()
    else
        assert(callbacks == 1)
    end
    return sent
end

local function receive(i,text)
    sender, payload = i, text
    trigger.fire()
end

-- 新档、损坏、请求异常和缺失开局时间分别处理。
local profile = archive.get_profile
db[0] = ""
prepare()
assert(profile(0).canSaveAccount and profile(0).account.wins == 0 and attempts.JT1ACC == 1)
assert(not attempts.JT1REL and attempts.JT1EQP==1 and attempts.JT1RXP==1)
assert(profile(0).equipment.xp[35]==0 and profile(0).relic.xp[36]==0)
profile(0).equipment.xp[35]=100
assert(profile(0).equipment.xp[35]==0)
profile(0).account.wins = 999
assert(profile(0).account.wins == 0)
for _, raw in ipairs({"bad", "loadError", "exception", false, 1}) do
    db[0] = raw
    prepare()
    assert(not profile(0).account and not profile(0).canSaveAccount and archive.limit() == 11)
    assert(profile(0).relic.xp[36] == 0)
end
db[0] = nil
prepare()
assert(not profile(0).account)
local run = codec.run_id(stamp, 100, "main")
db[0] = assert(codec.encode_account({wins = 3, xp = 180, lastRun = run}))
stamp = 0
prepare()
assert(profile(0).account.wins == 3 and not profile(0).canSaveAccount)
test = false
prepare()
assert(not attempts.JT1EQP and not attempts.JT1RXP and not profile(0).equipment and not profile(0).relic)
assert(not attempts.JT1ACC and not attempts.JD1ACC and not profile(0).account and archive.limit() == 11)
assert(not attempts.JT1ACH and not attempts.JD1ACH and profile(0).achievements == nil)
assert(not attempts.JT1EVT and not attempts.JD1EVT and profile(0).event == nil)
test, stamp = true, 1700000000

eventStore[0] = ""
prepare()
assert(profile(0).startTime==stamp and profile(0).event.period==0 and attempts.JT1EVT==1)
profile(0).event.count=9
assert(profile(0).event.count==0)
for _,raw in ipairs({"bad","loadError","exception",false,1}) do
    eventStore[0] = raw
    prepare()
    assert(not profile(0).event and profile(0).account.wins==3 and archive.limit()==11)
end
eventStore[0] = nil

-- 新档、坏档和只影响本键的读取异常。
achievements[0] = ""
prepare()
assert(profile(0).achievements == 0 and attempts.JT1ACH == 1)
for _,raw in ipairs({"bad","loadError","exception",false,1}) do
    achievements[0] = raw
    prepare()
    assert(profile(0).achievements == nil and profile(0).account.wins == 3 and profile(0).relic)
end
achievements[0] = nil

-- 两端对其中一名玩家的账号认知不同，双方仅保护该席位的账号档。
count, db[1] = 2, ""
local packet = prepare()[1]
assert(#sent == 1)
db[1], localId = db[0], 1
local other = prepare()[1]
assert(packet ~= other and #sent == 1)
for i = 0, 1 do
    localId, db[1] = i, i == 0 and "" or db[0]
    prepare()
    receive(0,packet)
    receive(1,other)
    assert(callbacks == 1 and archive.limit() == 11)
    assert(profile(0).account.xp == 180 and not profile(1).account)
    assert(profile(0).relic and profile(1).relic)
end

-- 空账号段不允许覆盖账号档，图鉴独立同步。
localId = 0
prepare()
receive(0,sent[1])
receive(1,(sent[1]:gsub("|[^|]*|", "||")))
assert(callbacks == 1 and not profile(0).account and not profile(1).account)
assert(profile(0).relic and profile(1).relic)

-- 12 名玩家、满长度账号记录、倒序、重复、丢包、超长包及越权席位。
count = 12
for i = 0, count-1 do
    db[i] = assert(codec.encode_account({wins = 2147483647-i, xp = 1000, lastRun = run}))
    assert(#db[i] == 53)
end
for _, missing in ipairs({0, 3, 1}) do
    local all = prepare()
    assert(#all == 7)
    receive(12,"invalid")
    receive(0,string.rep("x",201))
    for i = 0, count-1 do
        for part = #all, 1, -1 do
            if i ~= 1 or part ~= missing then
                receive(i,all[part])
                receive(i,all[part])
            end
        end
    end
    assert(callbacks == (missing == 0 and 1 or 0))
    timers[5]()
    if missing ~= 0 then receive(1,all[missing]) end
    assert(callbacks == 1)
    if missing == 1 then
        assert(archive.limit() == 1 and profile(0).mode == "error")
    else
        assert(archive.limit() == 11)
        for i = 0, count-1 do
            local p = profile(i)
            if missing == 3 and (i == 2 or i == 3) then
                assert(not p.account and not profile(i).relic)
            else
                assert(p.canSaveAccount and p.account.wins == 2147483647-i and profile(i).relic)
            end
        end
    end
end

-- 有的客户端读回空档，发送单包；有的读回完整记录，发送多段。两端判定一致。
count = 3
for i=0,2 do achievements[i]="" end
local full = prepare()
assert(#full == 3)
local old = db[2]
db[2] = ""
local small = prepare()
assert(#small == 1)
for i = 0, 1 do
    localId, db[2] = i, i == 0 and old or ""
    prepare()
    receive(1,small[1])
    for _, packetPart in ipairs(full) do receive(0,packetPart) receive(2,packetPart) end
    assert(callbacks == 1 and profile(0).account and profile(1).account and not profile(2).account)
    assert(profile(2).relic)
end
print("PASS cultivation sync: old keys, protected reads, independent accounts, 12 players, segmented and mixed packets")

-- 12 席熟练度，同步包倒序、重发、乱序缺包与单项冲突。
count, localId = 12, 0
achievements={}
local tag = codec.hero_stamp(run)
heroStore.JT1HERO=assert(codec.encode_hero(1,{1000,330,100,0,stamp=tag}))
for _,drop in ipairs({false,true}) do
    local all=prepare()
    assert(#all==7 or #all==25)
    local skip=#all==7 and 3 or 5
    for senderId=0,11 do
        for n=#all,1,-1 do
            if senderId~=1 or not drop or n~=skip then
                local part=all[n]
                if senderId==1 and n==2 then
                    part=part:gsub(heroStore.JT1HERO:sub(1,-9):gsub("([^%w])","%%%1"), "-",1)
                end
                receive(senderId,part)
                receive(senderId,part)
            end
        end
    end
    timers[5]()
    assert(callbacks==1 and profile(0).account and profile(0).relic and not profile(0).heroes.xp)
    local affected=#all==7 and 2 or 1
    if drop then assert(not profile(affected).heroes and not profile(affected).account)
    else assert(profile(affected).heroes.xp[2]==330) end
    assert(profile(11).heroes.xp[1]==1000)
end
assert(not attempts.JT1HW and not attempts.JT1HN and not attempts.JT1HB and not attempts.JT1HE)
print("PASS mastery sync: segmented, duplicate, incomplete, isolated mismatch")

-- 最大账号、战印版本头、全部英雄档与成就共用两段。仅首席成就不同，第二席缺一段。
JiuDou.platform.seal_store = {
    read = function() return {head=string.rep("1",21)} end,
    copy = function(record) return {head=record.head} end,
}
for i=0,11 do achievements[i] = codec.encode_achievements(4095-i) end
local packed = prepare()
assert(#packed==25)
for senderId=0,11 do
    for n=#packed,1,-1 do
        local part=packed[n]
        if senderId==1 and n==2 then part=part:gsub(";fff|", ";000|") end
        if senderId~=1 or n~=5 then receive(senderId,part) end
    end
end
timers[5]()
assert(callbacks==1 and profile(0).achievements==nil and profile(1).achievements==nil)
assert(profile(0).account and profile(0).heroes.xp and profile(0).relic and archive.seal_record(0))
assert(not profile(1).account and not archive.seal_record(1))
for i=2,11 do assert(profile(i).achievements==4095-i) end

-- 一端读到完整熟练度档，另一端只读到账号与成就。混合分包时成就不依赖英雄和战印。
count, localId = 2, 0
local large = prepare()
assert(#large>1, "mix: "..#large)
local completeHeroes, completeSeal = heroStore, JiuDou.platform.seal_store
heroStore, JiuDou.platform.seal_store = {}, nil
local compact = prepare()
assert(#compact==1)
for i=0,1 do
    localId = i
    heroStore = i==0 and completeHeroes or {}
    JiuDou.platform.seal_store = i==0 and completeSeal or nil
    prepare()
    receive(1,compact[1])
    for _,part in ipairs(large) do receive(0,part) end
    assert(callbacks==1 and profile(0).achievements==4095 and profile(1).achievements==4094)
    assert(profile(0).account and not archive.seal_record(0) and not profile(0).heroes.xp)
end

db[0],db[1]="",""
-- 单包旧客户端缺成就字段。仅缺失席位的成就保护，空档不会被当作缺失。
achievements[1] = nil
local oldPacket = prepare()[1]
achievements[1] = ""
local emptyPacket = prepare()[1]
assert(oldPacket~=emptyPacket)
receive(0,oldPacket)
receive(1,emptyPacket)
assert(callbacks==1 and profile(1).achievements==nil and profile(0).achievements==4095)
assert(profile(1).account and profile(1).relic)
print("PASS achievement sync: empty, invalid, mixed packets and protected slots")

-- 每个满档席位的活动正文均在第一段。首席丢失一致性，次席的整个附加段超时。
count, localId = 12,0
heroStore,JiuDou.platform.seal_store=completeHeroes,completeSeal
for i=0,11 do
    db[i]=codec.encode_account({wins=2147483647-i,xp=1000,lastRun=run})
    achievements[i]=codec.encode_achievements(4095-i)
    eventStore[i]=codec.encode_event({period=2800,count=9,stamp=tag,hero=1,points=5})
    for _,kind in ipairs({"equipment","relic"}) do
        local record=codec.decode_items(kind,"")
        record.stamp=tag
        for n=1,#record.xp do record.xp[n]=100-i end
        items[kind=="equipment" and "JT1EQP" or "JT1RXP"][i]=codec.encode_items(kind,record)
    end
end
local activePackets=prepare()
assert(#activePackets==25)
for senderId=0,11 do
    for n=#activePackets,1,-1 do
        local part=activePackets[n]
        if senderId==2 and n==2 then part=part:gsub(";10af0915",";10af0815") end
        if senderId==2 and n==7 then part=part:sub(1,-2).."!" end
        if senderId==2 and n==8 then part=part:gsub("|E","|!") end
        if senderId~=2 or n~=5 then receive(senderId,part) end
    end
end
timers[5]()
assert(callbacks==1 and not profile(0).event and not profile(1).event)
assert(profile(0).achievements==4095 and profile(0).heroes.xp and profile(0).account and archive.seal_record(0))
assert(profile(11).event.points==5 and profile(11).event.stamp==tag)
assert(profile(0).equipment.xp[35]==100 and profile(0).relic.xp[36]==100)
assert(not profile(1).equipment and not profile(1).relic)
assert(profile(2).equipment.xp[35]==98 and not profile(2).relic and profile(2).event)
assert(not profile(3).equipment and profile(3).relic.xp[36]==97 and profile(3).account)
assert(profile(11).equipment.xp[35]==89 and profile(11).relic.xp[36]==89)
items={JT1EQP={},JT1RXP={}}
count,heroStore,JiuDou.platform.seal_store=2,{},nil
db[0],db[1],eventStore[0],eventStore[1]="","","",nil
local absent=prepare()[1]
eventStore[1]=""
local empty=prepare()[1]
assert(empty~=absent and #sent==1)
receive(0,absent)
receive(1,empty)
assert(callbacks==1 and profile(0).event.count==0 and not profile(1).event)
assert(profile(1).achievements==4094 and profile(1).account)
print("PASS event sync: full records, mismatch, empty, damaged, timeout")
