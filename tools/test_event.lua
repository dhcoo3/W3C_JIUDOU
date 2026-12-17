-- 巡界周期、个人资格与同步操作。真实的跨键回执和补记由 test_archive.lua 覆盖。
local function load_module(name)
    return dofile("Build/projects/JiuDou/scripts/globals/jiudou/"..name..".lua")
end
local seat,away=0,{}
local function identity(i) return i end
J={Common={
    Player=identity,GetPlayerId=identity,GetLocalPlayer=function() return seat end,
    GetPlayerSlotState=function(i) return away[i] and 0 or 1 end,
    GetPlayerController=function() return 1 end,PLAYER_SLOT_STATE_PLAYING=1,MAP_CONTROL_USER=1,
    CreateTrigger=function() return {} end,TriggerAddAction=function(t,f) t.fire=f end,
}}
load_module("core/00_namespace")
load_module("platform/archive_schema")
local codec=load_module("platform/archive_codec")
local rules=load_module("gameplay/event/rules")
local time=1700000000
local current=rules.current(time)
assert(not rules.current(nil) and not rules.current(0))
assert((current.starts+8*3600+3*86400)%(7*86400)==0)
assert(rules.current(current.ends-1).period==current.period)
assert(rules.current(current.ends).period==current.period+1)
assert(rules.current(time+9*7*86400).theme==current.theme)
local s=assert(codec.decode_event(""))
assert(not rules.state(nil,current) and not rules.state({period=current.period+1,count=2},current))
for i=1,11 do
    local stamp=codec.hero_stamp(codec.run_id(time,i,"stars"))
    local nextState=assert(rules.reward(s,current,stamp))
    assert(nextState.count==math.min(9,i) and rules.tier(nextState.count)==math.min(3,math.floor(i/3)))
    nextState.hero,nextState.points=1,5
    local raw=assert(codec.encode_event(nextState))
    s=assert(codec.decode_event(raw))
    assert(not rules.reward(s,current,stamp))
    assert(not codec.decode_event(raw:sub(1,5).."0"..raw:sub(7)))
end
local rollover=rules.state(s,rules.current(current.ends))
assert(rollover.count==0 and not rollover.stamp and rollover.hero==1 and rollover.points==5)
rules.enabled=false
assert(not rules.reward(s,rules.current(time),codec.hero_stamp(codec.run_id(time,20,"stars"))))
rules.enabled=true

-- 0 号只有活动档，1 号只有战印档，2 号两项均可，3 号个人不合格。
local run=codec.run_id(time,99,"test")
local data={runId=run,stage=1,category="PVE",outcome="WIN",kills=9,players={}}
local heroes,awards={},{}
for id=0,3 do
    data.players[id]={heroCode="H0W0",branch=1}
    heroes[id+1]={playerId=id,unit={},rawcode="H0W0"}
end
local function copy(t)
    if type(t)~="table" then return t end
    local result={}
    for k,v in pairs(t) do result[k]=copy(v) end
    return result
end
JiuDou.platform.seal_store={copy=copy}
JiuDou.platform.archive={
    seal_record=function(id) if id==1 or id==2 then return {s={rev=0}} end end,
    get_profile=function(id)
        return {startTime=time,heroes={points={1,0,0,0}},
            event=id~=1 and {period=current.period,count=2} or nil}
    end,
    get_receipt=function(id) return {eligible=id~=3,mode="test",runId=run} end,
}
JiuDou.platform.settlement={
    commit_event=function(r,id)
        assert(r==run and not awards[id])
        awards[id]=true
        return {count=3,tier=1,status="已提交"}
    end,
}
local trigger,msg
JiuDou.platform.sync={
    is_available=function() return true end,
    register_sync_data=function(t) trigger=t return true end,
    get_sync_player=function() return seat end,get_sync_data=function() return msg end,
    send_sync_data=function(_,text) msg=text trigger.fire() return true end,
}
JiuDou.core.lifecycle={acquire=function() return {own=function() end} end}
JiuDou.core.resource={trigger=function(_,t) return t end}
JiuDou.core.events={on=function() end}
JiuDou.publish("gameplay.runMode.match",{summary=function() return data end})
JiuDou.publish("gameplay.meta.heroes",{list={{code="H0W0"}}})
JiuDou.publish("gameplay.meta.cultivation",{view=function() return {} end})
JiuDou.publish("gameplay.seal.rules",{stats=function() return {life=0} end,can_reward=function() return true end})
local main=load_module("gameplay/seal/main")
main.start(heroes,99)
for _,h in ipairs(heroes) do main.select(h.playerId,h.unit,h.rawcode,1) end
main.send("skipEvent")
assert(main.begin(data) and main.view(0).bothOpen)
assert(main.participates(0,"event") and not main.participates(0,"seal"))
assert(main.participates(1,"seal") and not main.participates(1,"event"))
assert(not main.participates(3,"event") and main.first()=="seal")
main.send("vote",2)
assert(main.first()=="event")
seat=1
main.send("vote",1)
assert(main.first()=="seal")
seat=2
main.send("vote",2)
assert(main.first()=="event")
main.send("skipEvent")
assert(main.first()=="seal" and main.participates(2,"seal") and not main.participates(2,"event"))
seat=1
main.send("leave")
assert(main.first()=="event" and not main.participates(1,"seal"))
main.finish(0,true,"提前","event")
assert(not awards[0])
main.phase("fight",75,"event")
main.finish(0,true,"达标","event")
main.finish(0,true,"重复","event")
main.finish(2,true,"误发","event")
local v=main.view(0).event
assert(awards[0] and not awards[2] and v.count==3 and v.activeCount==2 and v.unlock==v.title)
assert(data.players[0].eventAwarded and not data.players[0].eventGain and not data.players[2].eventAwarded)
main.phase("switch",15,"seal")
seat=2
main.send("skip")
assert(not main.participates(2,"seal"))
main.phase("manage",30)
seat=0
main.send("done")
assert(not main.all_done())
away[1],away[2]=true,true
assert(main.all_done())
print("PASS event periods, milestones, vote order, individual skips and eligibility")
