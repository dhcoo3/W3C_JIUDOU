-- 双王加赛离线联测。真实战斗时钟、战印发放、伤害服务、血线投影、同步指令，模拟原生句柄与存档写入。
local root="Build/projects/JiuDou/scripts/globals/jiudou/"
local function load_module(name) return dofile(root..name..".lua") end
local function id(x) return x end
local function noop() end
local function yes() return true end
local function one() return 1 end
local function move(u,x,y) u.x,u.y=x,y end
local owner,target,amount,boss,zone,seat,step,serial
local entries,heroes,summary,paid,ended,units,fx,revives
local j={
    Player=id,GetPlayerId=id,GetLocalPlayer=function() return seat end,GetOwningPlayer=function(u) return u.owner end,
    GetPlayerController=one,MAP_CONTROL_USER=1,PLAYER_SLOT_STATE_PLAYING=1,
    GetPlayerSlotState=function(i) return entries[i+1].left and 0 or 1 end,
    CreateTrigger=function() return {} end,TriggerAddAction=function(t,f) t.fire=f end,
    TriggerRegisterPlayerUnitEvent=noop,TriggerRegisterUnitEvent=function(t,u) u.damage=t.fire end,
    DestroyTrigger=noop,EVENT_PLAYER_UNIT_ATTACKED=1,EVENT_UNIT_DAMAGED=2,
    GetTriggerUnit=function() return target end,GetEventDamage=function() return amount end,
    GetEventDamageSource=function() return owner end,GetHandleId=function(u) return u.serial end,
    GetUnitX=function(u) return u.x end,GetUnitY=function(u) return u.y end,SetUnitPosition=move,
    GetUnitState=function(u,k) return u[k] end,SetUnitState=function(u,k,v) u[k]=v end,
    UNIT_STATE_LIFE="life",UNIT_STATE_MAX_LIFE="max",UNIT_STATE_MANA="mana",UNIT_STATE_MAX_MANA="maxMana",
    SetUnitInvulnerable=function(u,v) u.shield=v end,PauseUnit=function(u,v) u.paused=v end,
    ReviveHero=function(u,x,y) move(u,x,y) u.life=u.max revives=revives+1 return true end,
    SetUnitPathing=noop,UnitAddAbility=yes,UnitRemoveAbility=yes,UnitShareVision=noop,
    IssueImmediateOrder=noop,SetCameraPosition=noop,ClearSelection=noop,SelectUnit=noop,
    SetUnitVertexColor=noop,SetUnitFacing=noop,SetUnitAnimation=noop,DisplayTimedTextToPlayer=noop,
    AddSpecialEffect=function(model,x,y)
        if model:find("MassTeleportTarget",1,true) then zone={x=x,y=y} end
        local f={} fx[f]=true return f
    end,
    DestroyEffect=function(f) assert(fx[f]) fx[f]=nil end,
}
function j.UnitDamageTarget(u,v,n)
    if v.shield then return end
    local a,b,c=owner,target,amount
    owner,target,amount=u,v,n
    v.damage()
    v.life=math.max(0,v.life-amount)
    owner,target,amount=a,b,c
end
function j.CreateUnit(player,raw,x,y)
    serial=serial+1
    local u={serial=serial,owner=player,life=10000,max=10000,maxMana=100,x=x,y=y}
    if player==12 then boss=u end
    if player>=12 then units[u]=true end
    return u
end
function j.RemoveUnit(u)
    assert(units[u])
    units[u]=nil
    if u==boss then boss=nil end
end
J={Common=j,Japi={EXSetEventDamage=function(v) amount=v return true end,EXGetEventDamageData=one}}
load_module("core/00_namespace")
load_module("core/20_event_bus")
load_module("core/30_resource")
load_module("core/85_lifecycle")
local life,events=JiuDou.core.lifecycle,JiuDou.core.events
local abilities=load_module("../config/equipment").statAbilities
for _, name in ipairs({"units","regions","abilities","buffs","boss_affixes"}) do
    load_module("../config/"..name)
end
local projector=load_module("gameplay/hero/attribute/native_projector")
local places={}
for i,code in ipairs(abilities.healthIncrease) do places[projector.rawcode_to_integer(code)]=10^(i-1) end
function j.SetUnitAbilityLevel(u,ability,level)
    u.max=u.max+assert(places[ability])*(level-1)
    return level
end
JiuDou.core.timer={every=function(_,callback) step=callback return {} end}
load_module("gameplay/runMode/config")
load_module("gameplay/monster/config")
JiuDou.publish("gameplay.hero.stats",{refresh=noop,get_basic_attack_bonus_percent=function() return 0 end})
JiuDou.publish("gameplay.evolution.main",{boss_damage_percent=function() return 0 end})
local damage=load_module("gameplay/combat/damage")
local field=load_module("gameplay/adventure/field")
JiuDou.publish("gameplay.adventure.main",{bonus_tick=function(t) field.set_time(t) field.cleanup(t) end})
JiuDou.publish("gameplay.domain.main",{bonus_tick=noop})
JiuDou.publish("gameplay.runMode.match",{summary=function() return summary end})
JiuDou.publish("gameplay.meta.heroes",{list={{code="H0W0"}}})
JiuDou.publish("gameplay.meta.cultivation",{view=function() return {} end})
load_module("platform/archive_schema")
local codec=load_module("platform/archive_codec")
local store=load_module("platform/seal_store")
local seal=load_module("gameplay/seal/rules")
load_module("gameplay/event/rules")
local main=load_module("gameplay/seal/main")
local fight=load_module("gameplay/seal/boss")
local trigger,msg
JiuDou.platform.sync={
    is_available=yes,register_sync_data=function(t) trigger=t return true end,
    get_sync_player=function() return seat end,get_sync_data=function() return msg end,
    send_sync_data=function(_,text) msg=text trigger.fire() return true end,
}
JiuDou.platform.archive={
    seal_record=function() return {s=seal.new()} end,
    get_profile=function() return {startTime=1700000000,event={period=0,count=0},heroes={points={0,0,0,0}}} end,
    get_receipt=function() return {eligible=true,mode="test",runId=summary.runId} end,
}
store.save=function(_,_,s) return {s=store.copy(s)} end
JiuDou.platform.settlement={
    claim_seal=yes,
    reward_accepted=function(kind,run,i)
        assert(kind=="seal" and run==summary.runId and not paid.seal[i])
        paid.seal[i]=true
    end,
    commit_event=function(run,i)
        assert(run==summary.runId and not paid.event[i])
        paid.event[i]=true
        return {count=1,gain=1,points=2,status="已提交"}
    end,
}
local function start(n)
    life.begin("bonus")
    entries,heroes,ended,units,fx,revives,serial,seat={},{},0,{},{},0,0,0
    paid={seal={},event={}}
    summary={category="PVE",runId=codec.run_id(1700000000,777,"bonus"),stage=1,modeId=1,level=1,
        outcome="WIN",kills=9,players={},elapsed=1799}
    for i=0,n-1 do
        local u=j.CreateUnit(i,nil,0,0)
        heroes[i+1]={unit=u,playerId=i,rawcode="H0W0"}
        entries[i+1]={result=heroes[i+1]}
        summary.players[i]={heroCode="H0W0",branch=1}
    end
    assert(damage.start(heroes))
    main.start(heroes,777)
    for _,h in ipairs(heroes) do main.select(h.playerId,h.unit,h.rawcode,1) end
    assert(fight.start(summary,entries,function() ended=ended+1 end))
    assert(summary.phase=="SEAL_PREPARE" and not fight.start(summary,entries,noop))
end
local function tick(n,phase)
    for i=1,n do step() end
    if phase then assert(summary.phase==phase,summary.phase.." expected "..phase) end
end
local function hit(i,v) j.UnitDamageTarget(heroes[i+1].unit,boss,v) end
local function finish()
    assert(not next(units) and not next(fx) and ended==0 and summary.phase=="SEAL_MANAGE")
    for i=1,#heroes do seat=i-1 main.send("done") end
    tick(2,"RESULT")
    assert(ended==1 and summary.elapsed==1799 and summary.kills==9)
    life.finish()
end
local function seal_kill()
    for index,floor in ipairs({70,35}) do
        hit(0,boss.max)
        assert(boss.life==boss.max*floor/100)
        tick(1,"SEAL_FIGHT")
        assert(boss.shield)
        move(heroes[1].unit,index==1 and -880 or 40,0)
        tick(10,"SEAL_FIGHT")
        assert(not boss.shield)
    end
    hit(0,boss.max)
    tick(1)
end

-- 默认先打战印，换场清贡献。连续入圈触发易伤，失误者不获机制贡献。
start(3)
tick(150,"SEAL_FIGHT")
assert(boss.max==1134000 and fight.is_boss(boss))
for i=1,10 do events.emit("combat.heal",{source=heroes[2].unit,target=heroes[1].unit,amount=100}) end
events.emit("combat.heal",{source=heroes[3].unit,target=heroes[3].unit,amount=5000})
seal_kill()
assert(paid.seal[0] and paid.seal[1] and not paid.seal[2],"exactly 10% effective healing")
tick(150,"EVENT_FIGHT")
tick(40)
move(heroes[3].unit,zone.x,zone.y)
tick(30)
move(heroes[3].unit,zone.x,zone.y)
tick(25)
assert(fight.multiplier(boss)==1.25)
hit(0,100)
assert(boss.life==boss.max-125)
tick(40)
assert(fight.multiplier(boss)==1)
hit(0,boss.max)
tick(1)
assert(paid.event[0] and not paid.event[1] and paid.event[2])
finish()

-- 先打活动，队友只参加战印。战印换场前允许另一人跳过。
start(2)
main.send("vote",2)
seat=1
main.send("skipEvent")
tick(150,"EVENT_FIGHT")
assert(boss.max==420000 and heroes[2].unit.paused)
hit(1,boss.max)
assert(boss.life==boss.max)
hit(0,boss.max)
tick(1,"CHALLENGE_SWITCH")
assert(paid.event[0] and not paid.event[1])
seat=0
main.send("skip")
tick(150,"SEAL_FIGHT")
assert(boss.max==420000 and heroes[1].unit.paused and not heroes[2].unit.paused)
heroes[2].unit.life=0
tick(1)
assert(not next(paid.seal))
finish()

-- 首战团灭可复活，阵亡后已经达标者仍发个人奖励。离场者不发。
start(3)
tick(150,"SEAL_FIGHT")
for _,h in ipairs(heroes) do h.unit.life=0 end
tick(1,"CHALLENGE_SWITCH")
assert(revives==3 and not next(paid.seal))
tick(150,"EVENT_FIGHT")
hit(1,boss.max/100)
heroes[2].unit.life=0
hit(2,boss.max/100)
entries[3].left=true
hit(0,boss.max)
tick(1)
assert(paid.event[0] and paid.event[1] and not paid.event[2])
finish()

-- 两场依次超时，到第 180 秒结清两场，不占用整备时间。
start(1)
tick(150,"SEAL_FIGHT")
for i=1,750 do heroes[1].unit.life=10000 step() end
assert(summary.phase=="CHALLENGE_SWITCH")
tick(150,"EVENT_FIGHT")
for i=1,750 do heroes[1].unit.life=10000 step() end
assert(not next(paid.seal) and not next(paid.event))
assert(main.view(0).reason:find("超时") and main.view(0).event.reason:find("超时"))
finish()

-- 每个人都只想打活动时，准备结束立即开战，不空等下一场换场。
start(1)
main.send("skip")
tick(150,"EVENT_FIGHT")
hit(0,boss.max)
tick(1)
assert(paid.event[0] and not paid.seal[0])
finish()

start(1)
main.send("leave")
tick(10)
assert(not next(paid.seal) and not next(paid.event))
finish()
print("PASS bonus boss lifecycle, phase caps, vote order, healing, zones, skips, revive and leave")
