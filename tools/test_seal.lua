-- 离线回归。用内存模拟 KK 自测键，覆盖战印快照、掉落与结算流程。
local function load_module(name)
    return dofile("Build/projects/JiuDou/scripts/globals/jiudou/"..name..".lua")
end
local db,fail,writes={},nil,0
local function identity(id) return id end
J={Common={Player=identity, GetPlayerId=identity, GetLocalPlayer=function() return 0 end,
    GetPlayerSlotState=function() return 1 end, GetPlayerController=function() return 1 end,
    PLAYER_SLOT_STATE_PLAYING=1,MAP_CONTROL_USER=1,CreateTrigger=function() return {} end,
    TriggerAddAction=function(t,f) t.fire=f end}}
load_module("core/00_namespace")
local rules=load_module("gameplay/seal/rules")
load_module("platform/archive_schema")
local codec=load_module("platform/archive_codec")
load_module("platform/kk_adapter")
local store=load_module("platform/seal_store")
JiuDou.runtime.japi={
    RequestExtraIntegerData=function(op) if op==6 then return 0 end end,
    RequestExtraStringData=function(op,id,key)
        assert(op==5 and id==0)
        return db[key] or ""
    end,
    RequestExtraBooleanData=function(op,id,key,value)
        if op==74 or op==55 then return true end
        assert(op==4 and id==0 and #value<=63 and key:sub(1,3)=="JT1")
        writes=writes+1
        if key==fail then return false end
        db[key]=value
        return true
    end,
}
local record=assert(store.read(0))
local s=store.copy(record.s)
local function award(n,stage)
    local items=assert(rules.reward(s,stage or 1,n*317,1))
    assert(#items==2)
    s.stamp=codec.hero_stamp(codec.run_id(1700000000+n,n,"seal"))
    s.rev=s.rev+1
    return items
end
local function commit()
    record=assert(store.save(0,record,s))
    local loaded=assert(store.read(0))
    assert(loaded.s.rev==s.rev and loaded.s.stamp==s.stamp and #loaded.s.bag==#s.bag)
    assert(loaded.s.sand==s.sand and loaded.s.wins==s.wins)
    s=store.copy(loaded.s)
end
local one=award(1)
assert(one[1].t==1 and one[2].t==2 and one[1].q>=2 and one[2].q>=2)
assert(s.sand==8 and rules.stats(s,1).pair==1 and rules.stats(s,2).pair==0)
commit()
assert(not rules.action(s,1,"salvage",1,0))
assert(rules.action(s,1,"upgrade",1,1) and s.sand==2)
s.rev=s.rev+1
fail="JT1SEAL"
assert(not store.save(0,record,s))
assert(store.read(0).s.sand==8 and store.read(0).s.levels[1]==0)
fail=nil
commit()
local two=award(2)
assert(two[1].t==3 and two[1].q>=3 and two[2].t==4)
assert(rules.action(s,1,"variant",1,0))
assert(rules.action(s,8,"equip",1,0))
assert(rules.action(s,1,"off",1,0) and not s.presets[1].variant)
assert(not rules.action(s,2,"salvage",1,0))
commit()
assert(s.presets[1][1]==-1 and s.presets[8][1]==1)
for i=3,19 do
    award(i,20)
    if i==5 or i==14 then
        for _,count in ipairs(s.counts) do assert(rules.star(count)>=(i==5 and 1 or 2)) end
    end
end
commit()
assert(#s.bag==38 and not rules.can_reward(s))
assert(not rules.reward(s,20,777,2))
for i=20,27 do
    for n=1,2 do
        local item=s.bag[#s.bag]
        if item.lock then assert(rules.action(s,2,"unlock",item.id,0)) end
        assert(rules.action(s,2,"salvage",item.id,0))
    end
    award(i,20)
end
for _,count in ipairs(s.counts) do assert(count==6) end
commit()
for n=1,4 do
    local item=s.bag[#s.bag]
    if item.lock then assert(rules.action(s,2,"unlock",item.id,0)) end
    assert(rules.action(s,2,"salvage",item.id,0))
end
assert(rules.action(s,1,"target",9,0) and rules.action(s,1,"focus",3,0))
local before=s.sand
s.pity[3]=11
local items=award(28,1)
assert(items[1].t==9 and items[2].t~=9 and items[1].a>10 and s.focus==0)
assert(s.sand==before-40+8 and s.pity[3]==11)
items=award(29,11)
assert(math.max(items[1].q,items[2].q)==5 and s.pity[3]==0)
commit()
local head=db.JT1SEAL
db.JT1SEAL="invalid"
assert(not store.read(0))
db.JT1SEAL=head
local damaged=store.copy(s)
damaged.rev=s.rev+1
damaged.presets[8][1]=999999
assert(not store.save(0,record,damaged))
local cap={a={90,0,0},b={90,0,0},main={200,200,200},pair=1}
local bp,over,pair=rules.damage(cap,"basic","boss")
assert(bp==600 and over==80 and pair==300)
cap.variant=true
assert(rules.damage(cap,"basic","boss")==500 and rules.damage(cap,"summon","normal")==300)
assert(rules.damage(cap,"basic","building")==0)
print("PASS seal rules and snapshot",writes)

-- 模拟同步操作，拒绝提前养成、迟到包和重复发奖。
db={}
local run=codec.run_id(1700000100,789,"stage4")
local row={heroCode="H0W0",branch=1}
local data={runId=run,stage=1,outcome="WIN",kills=9,category="PVE",players={[0]=row}}
local t,msg
JiuDou.platform.archive={
    seal_record=function() return store.read(0) end,
    get_receipt=function() return {runId=run,eligible=true,mode="test"} end,
}
local sealReceipts = 0
JiuDou.platform.settlement={
    claim_seal=function(r,id) return r==run and id==0 end,
    reward_accepted=function(kind,r,id)
        assert(kind=="seal" and r==run and id==0 and store.read(id).s.wins==1)
        sealReceipts=sealReceipts+1
    end,
}
JiuDou.platform.sync={
    is_available=function() return true end,
    register_sync_data=function(trigger) t=trigger return true end,
    send_sync_data=function(_,payload) msg=payload t.fire() return true end,
    get_sync_player=function() return 0 end,get_sync_data=function() return msg end,
}
JiuDou.core.lifecycle={acquire=function() return {own=function() end} end}
JiuDou.core.events={on=function() end}
JiuDou.core.resource={trigger=function(_,v) return v end}
JiuDou.publish("gameplay.runMode.match",{summary=function() return data end})
JiuDou.publish("gameplay.meta.heroes",{list={{code="H0W0"}}})
JiuDou.publish("gameplay.meta.cultivation",{view=function() return {totalDamageBp=0,totalLifeBp=0} end})
local main=load_module("gameplay/seal/main")
local unit={}
main.start({{playerId=0,unit=unit,rawcode="H0W0"}},789)
main.select(0,unit,"H0W0",1)
main.send("prefer",3,0,1,0)
assert(main.view(0).s.prefer==0 and main.begin(data))
main.phase("prepare",15)
main.send("prefer",2,0,1,0)
assert(main.view(0).s.prefer==2 and main.participates(0))
main.phase("fight",75)
main.finish(0,true,"合格")
main.finish(0,true,"合格")
main.phase("manage",30)
local v=main.view(0)
assert(sealReceipts==1 and v.s.wins==1 and #v.s.bag==2 and v.loot[1].t==4)
main.send("upgrade",1,1,1,v.s.rev)
t.fire()
assert(store.read(0).s.sand==2)
main.send("done",0,0,1,main.view(0).s.rev)
assert(main.all_done() and main.damage(unit,"basic","boss")==0)
print("PASS seal lifecycle")
