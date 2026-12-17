-- 跨局串联六阶段。只替代 War3 原生接口和 KK 存储，实际模块负责封包、受理、读回及属性计算。
local function import(name)
    return dofile("Build/projects/JiuDou/scripts/globals/jiudou/"..name..".lua")
end
local function identity(i) return i end
local db,time,writes={},1700000000,0
local trigger,packet,summary,blocked
J={Common={
    Player=identity,GetPlayerId=identity,GetLocalPlayer=function() return 0 end,
    GetPlayerSlotState=function(i) return i==0 and 1 or 0 end,PLAYER_SLOT_STATE_PLAYING=1,
    GetPlayerController=function() return 1 end,MAP_CONTROL_USER=1,
    CreateTrigger=function() return {} end,TriggerAddAction=function(t,f) t.fire=f end,
}}
import("core/00_namespace")
JiuDou.runtime.japi={
    RequestExtraBooleanData=function(op,id,key,value)
        if op==74 or op==55 then return true end
        assert(op==4 and id==0 and key:sub(1,3)=="JT1" and #value<=63)
        if blocked==key then return false end
        db[key],writes=value,writes+1
        return true
    end,
    RequestExtraStringData=function(op,id,key)
        assert(op==5 and id==0)
        return db[key] or ""
    end,
    RequestExtraIntegerData=function(op) if op==11 then return time end assert(op==6) return 0 end,
}
JiuDou.platform.sync={
    is_available=function() return true end,
    register_sync_data=function(t) trigger=t return true end,
    get_sync_player=function() return 0 end,get_sync_data=function() return packet end,
    send_sync_data=function(_,text) packet=text trigger.fire() return true end,
}
JiuDou.core.lifecycle={acquire=function(_,cleanup) cleanup() return {own=function() end} end}
JiuDou.core.resource={trigger=function(_,t) return t end}
JiuDou.core.events={on=function() end}
JiuDou.publish("gameplay.runMode.match",{summary=function() return summary end})
JiuDou.publish("gameplay.hero.stats",{set_source=function(unit,key,values)
    unit[key]=values
    return true
end,set_permanent=function(unit,dmg,hp)
    unit.dmg,unit.hp=dmg,hp
    return true
end})
local catalog=import("gameplay/adventure/catalog")
import("gameplay/meta/items")
local meta=import("gameplay/meta/cultivation")
local heroes=import("gameplay/meta/heroes")
local achievements=import("gameplay/meta/achievements")
local seals=import("gameplay/seal/rules")
local event=import("gameplay/event/rules")
import("platform/archive_schema")
local codec=import("platform/archive_codec")
import("platform/kk_adapter")
import("platform/seal_store")
import("platform/eligibility")
import("platform/settlement")
local archive=import("platform/archive")
local main=import("gameplay/seal/main")

local function begin(index,branch)
    time=time+1
    local ready=false
    archive.prepare({},function() ready=true end)
    assert(ready and archive.select(1))
    local unit={dmg=0,hp=0}
    local code=heroes.list[index].code
    local roster={{playerId=0,unit=unit,rawcode=code}}
    local row={heroCode=code,branch=branch,deaths=1,bossCount=9,occupied=3,
        equipmentSeen={[1]=true,[6]=true},relicSeen={[1]=true,[2]=true},
        catalog=catalog.encode({[1]=true,[2]=true},{[1]=true}),powers={1,2,3}}
    summary={category="PVE",stage=1,elapsed=360,runId=assert(archive.begin_run(9,"meta",roster)),
        players={[0]=row},outcome="WIN",kills=9,killed={true,true,true,true,true,true,true,true,true}}
    meta.apply(roster)
    main.start(roster,9)
    main.select(0,unit,code,branch)
    local v=meta.view(0)
    local state=main.view(0).s
    local projected=seals.stats(state,(index-1)*2+branch)
    assert(unit.dmg==v.totalDamageBp and unit.hp==v.totalLifeBp+projected.life)
    assert(main.damage(unit,"basic","boss")==seals.damage(projected,"basic","boss"))
    return row,unit,v
end

local function clear(row,unit,first)
    local before=meta.view(0)
    local damage,life=unit.dmg,unit.hp
    assert(archive.settle(summary) and not archive.settle(summary))
    assert(main.begin(summary) and row.receipt.eligible)
    local second=first=="event" and "seal" or "event"
    for n,kind in ipairs({first,second}) do
        if n==2 then main.phase("switch",15,kind) end
        assert(main.participates(0,kind))
        main.phase("fight",75,kind)
        main.finish(0,true,"合格",kind)
        local checkpoint=writes
        main.finish(0,true,"重复",kind)
        assert(checkpoint==writes)
    end
    main.phase("manage",30)
    assert(meta.view(0).power==before.power and unit.dmg==damage and unit.hp==life)
    return row.receipt
end

-- 未通关和离场都不准发奖，空档不写零。
for _,reason in ipairs({"partial","left","forbidden"}) do
    local row=begin(1,1)
    if reason=="partial" then summary.kills=8
    elseif reason=="left" then row.left=true
    else archive.disqualify() end
    assert(archive.settle(summary) and not row.receipt.eligible and not main.begin(summary))
    assert(not next(db))
end

local row,unit,v=begin(1,1)
assert(v.power==0 and main.view(0).event.count==0)
local r=clear(row,unit,"event")
assert(r.eventAccepted and r.sealAccepted and r.heroXP==10 and r.eventCount==1)
assert(achievements.has(r.achievementAfter,6) and r.achievementSubmitted)
assert(main.active_set(0)==0 and main.view(0).s.wins==1)
main.send("upgrade",1,1,1)
assert(main.view(0).s.levels[1]==1 and main.view(0).s.sand==2)
row,unit,v=begin(1,1)
assert(v.wins==1 and v.xp==60 and v.equipmentCount==2 and v.relicCount==2 and v.collectionPower==0)
assert(v.heroes.xp[1]==10)
assert(v.achievementCount==5 and v.achievementPower==150 and v.totalDamageBp==0 and v.totalLifeBp==0)
assert(main.active_set(0)==1 and main.view(0).s.levels[1]==1)
r=clear(row,unit,"seal")
assert(r.eventCount==2 and r.heroXP==20 and r.achievementAdded==0)
row,unit,v=begin(1,2)
assert(v.level==1 and v.xp==120 and v.heroes.xp[1]==20 and main.active_set(0)==0)
assert(v.collectionPower==4 and unit["meta.collection"].attack==2 and unit["meta.collection"].intelligence==1)
r=clear(row,unit,"event")
assert(r.heroXP==30 and not r.eventGain and row.eventUnlock)
assert(main.view(0).event.activeCount==2)

-- 另一英雄、关卡重打、活动满档。外观按开局值启用，战力不跨英雄重复加点。
for i=4,10 do
    row,unit,v=begin(2,1)
    assert(v.wins==i-1 and v.heroes.xp[1]==30)
    assert(main.view(0).event.activeCount==math.min(9,i-1))
    r=clear(row,unit,i%2==0 and "seal" or "event")
    assert(r.eventCount==math.min(i,9) and r.heroXP==10*(i-3))
    assert((row.eventUnlock~=nil)==(i==6 or i==9))
end
time=event.current(time).ends
row,unit,v=begin(3,1)
assert(v.collectionPower==20 and v.equipment.xp[1]==10 and v.relic.xp[2]==10 and not db.JT1REL)
assert(v.wins==10 and v.heroes.xp[2]==70 and v.heroes.xp[3]==0)
assert(main.view(0).event.activeCount==0 and achievements.has(v.achievements,6))
-- 战印版本头拒收，已提交的活动进度保留。下一局按旧战印版本读回。
blocked="JT1SEAL"
r=clear(row,unit,"seal")
assert(not r.sealAccepted and r.eventAccepted and r.eventCount==1)
blocked=nil
row,unit,v=begin(3,1)
assert(main.view(0).s.wins==10 and v.wins==11 and v.heroes.xp[3]==10)
assert(codec.decode_event(db.JT1EVT).count==1 and db.JT1PVE=="1")
print("PASS six-stage progression, 11 victories, both reward orders, projection and independent recovery")
