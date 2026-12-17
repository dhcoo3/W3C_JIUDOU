-- Offline only. Drive the real menu handlers and sync callbacks with fake local KK inventories.
local root = "Build/projects/JiuDou/scripts/globals/"
local function load(name) return dofile(root.."jiudou/"..name..".lua") end
local function noop() end
local function id(x) return x end
local seat, players, mode, qualified, loaded, online = 0,1,"test",true,true,false
local wallet, attempts, debit, events, rooms, results, callbacks, timer, trig, wire, sender, payload
local j = {
    Player=id, GetPlayerId=id, GetLocalPlayer=function() return seat end,
    GetPlayerSlotState=function(i) return i<players and 1 or 0 end,
    PLAYER_SLOT_STATE_PLAYING=1, MAP_CONTROL_USER=1, GetPlayerController=function() return 1 end,
    CreateTimer=function() return {} end, TimerStart=function(_,_,_,fn) timer=fn end, PauseTimer=noop, DestroyTimer=noop,
    CreateTrigger=function() return {} end, TriggerAddAction=function(t,f) t.fire=f end, DestroyTrigger=noop,
    GetRandomInt=function(a) return a end,
}
J={Common=j}
load("core/00_namespace")
load("core/20_event_bus")
local bus=JiuDou.core.events
JiuDou.platform.archive={snapshot=function(i) return mode,i+2,qualified end}
JiuDou.platform.sync={
    is_available=function() return online end,
    get_sync_player=function() return sender end, get_sync_data=function() return payload end,
    register_sync_data=function(t) trig=t return true end,
    send_sync_data=function(_,text) wire[#wire+1]=text return true end,
}
local function receive(i,msg) sender,payload=i,msg trig.fire() end
local function msg(kind)
    local x=table.remove(wire,1)
    assert(x and x:match("^"..kind.."|"),kind.." expected, got "..tostring(x))
    return x
end
local api={
    DzAPI_Map_HasMallItem=function(i,k) assert(k=="JDMONTH001") return wallet[i].month end,
    DzAPI_Map_Stat_SetStat=function(i,k,v) rooms[#rooms+1]={i,k,v} end,
    RequestExtraIntegerData=function(code,i,key,v)
        if code==41 then assert(key=="JDHERO0001") return wallet[i].count end
        if code==69 then results[#results+1]={i,key,v} return 0 end
        error("unknown integer")
    end,
    RequestExtraBooleanData=function(code,i,key,v,_,qty)
        if code==77 then return loaded end
        if code==34 then assert(i==seat and v=="" and qty==1) events[key]=(events[key] or 0)+1 return false end
        if code==42 then
            attempts=attempts+1
            assert(key=="JDHERO0001" and i==seat and qty==1)
            if debit=="error" then error("network") end
            if debit~=true then return debit end
            assert(wallet[i].count>=1)
            wallet[i].count=wallet[i].count-1
            return true
        end
    end,
}
JiuDou.runtime.japi=api
local view={show=function(_,cb) callbacks=cb return true end}
setmetatable(view,{__index=function(t,k) return function(_,value) rawset(t,k.."_v",value) end end})
UIKit=function() return view end
japi={AssetsImage=id}
for _,name in ipairs({"regions","units","abilities","roguelike"}) do dofile(root.."config/"..name..".lua") end
for _,name in ipairs({"config","hero_pool","ability_catalog"}) do load("gameplay/selectHero/data/"..name) end
local selectHero = load("gameplay/selectHero/main")
local kk=load("platform/kk")
load("platform/kk_panel")
local pve={category="PVE"}
local function reset()
    selectHero.stop()
    debit,mode,qualified,loaded,seat,players,online=true,"test",true,true,0,1,false
    wallet={[0]={month=true,count=2},[1]={month=false,count=3}}
    attempts,events,rooms,results,wire=0,{},{},{},{}
end
local function start(selection)
    kk.init()
    bus.emit("mode.selected",selection or pve)
    assert(selectHero.start(selection or pve,noop))
end
local function free() callbacks.onRefresh() end
local function confirm() callbacks.onConfirm() end
local function label(value) assert(view.set_refresh_text_v:find(value,1,true),view.set_refresh_text_v) end
reset() start()
assert(rooms[1][2]=="JDCLEAR" and rooms[1][3]=="2")
label("免费刷新（2）") free() label("免费刷新（1）") free() label("使用刷新券（2）")
free() assert(view.set_confirm_text_v=="确认用券" and view.set_ticket_prompt_v) free() assert(attempts==0 and not view.set_ticket_prompt_v)
free() confirm() confirm() label("使用刷新券（1）")
assert(attempts==1 and wallet[0].count==1)
free() confirm() label("无可用刷新") assert(wallet[0].count==0 and attempts==2)
free() assert(attempts==2)
for _,failure in ipairs({"error",false}) do
    reset() wallet[0].month=false debit=failure start()
    label("免费刷新（1）") free() free() confirm() free() confirm()
    assert(attempts==1 and wallet[0].count==2 and view.set_refresh_enabled_v==false)
end
reset() loaded=false start() free() free() confirm()
assert(attempts==0 and view.set_subtitle_v:find("异常"))
reset() wallet[0].count=0 start() free() free() free() assert(attempts==0)
reset() start() free() free() free()
for i=1,17 do timer() end
assert(view.set_confirm_text_v~="确认用券" and not view.set_refresh_enabled_v) confirm() assert(attempts==0)
-- Host request and echoes, including a repeated prepared message and acknowledgement.
reset() online=true wallet[0].month=false start()
free() free()
local ask=msg("REFRESH_REQUEST")
receive(0,ask) receive(0,ask)
local paid=msg("REFRESH")
receive(0,paid) receive(0,paid) label("使用刷新券（2）")
free() confirm() confirm()
ask=msg("REFRESH_REQUEST")
receive(1,ask) assert(#wire==0)
receive(0,ask) receive(0,ask)
paid=msg("REFRESH")
receive(0,paid) receive(0,paid)
local ack=msg("RECEIPT")
receive(1,ack) label("刷新中")
receive(0,ack) receive(0,ack)
assert(#wire==0 and attempts==1 and wallet[0].count==1)
label("使用刷新券（1）")
-- Confirmed before cutoff. Only the outstanding receipt may finish in the grace window.
free() confirm()
receive(0,msg("REFRESH_REQUEST")) receive(0,msg("REFRESH"))
local delayed=msg("RECEIPT")
for i=1,20 do timer() end
assert(view.set_remaining_seconds_v=="同步中")
receive(0,delayed) receive(0,delayed)
assert(attempts==2 and wallet[0].count==0)
label("无可用刷新")
-- Two actual client perspectives. The owner alone is allowed to debit.
reset() online=true players=2 start()
local init=msg("INIT")
local sid=init:match("INIT|(%d+)")
receive(0,init)
receive(1,"REFRESH_REQUEST|"..sid.."|1|1|free")
local first=msg("REFRESH")
receive(0,first)
receive(1,"REFRESH_REQUEST|"..sid.."|1|2|ticket")
local second=msg("REFRESH")
receive(0,second)
assert(attempts==0 and wallet[0].count==2)
selectHero.stop() seat=1 start() receive(0,init)
free() msg("REFRESH_REQUEST") receive(0,first)
free() confirm() msg("REFRESH_REQUEST") receive(0,second) receive(0,second)
ack=msg("RECEIPT") receive(1,ack)
assert(attempts==1 and wallet[1].count==2 and wallet[0].count==2)
selectHero.player_left(1) free() confirm() assert(attempts==1)
-- Simulate all reporting points and duplicate callbacks.
local all={}
for i,code in ipairs({"H0W0","H0N0","H0B0","H0E0"}) do
    reset() start()
    local outcome=({"WIN","WIPE","TIMEOUT","WIN"})[i]
    for n=1,2 do
        bus.emit("hero.selection_completed",{hero_results={{playerId=0,hero={rawcode=code}}}})
        bus.emit("game.running",{})
        bus.emit("pve.gold",{playerId=0,delta=5,reason="shop.a"})
        bus.emit("pve.gold",{playerId=1,delta=-5,reason="shop.a"})
        if n==1 then assert(not events.JDSHOP) end
        bus.emit("pve.gold",{playerId=0,delta=-5,reason="shop.box1"})
        bus.emit("rogue.applied",{playerId=0})
        bus.emit("boss.killed",{kills=1})
    end
    for n=1,2 do kk.finish({outcome=outcome,kills=9,players={[0]={}}}) end
    assert(#results==1 and results[1][2]=="GameResultNoEnd" and results[1][3]==(outcome=="WIN" and "1" or "0"))
    for key,count in pairs(events) do assert(count==1) all[key]=true end
end
for _,key in ipairs({"JDMODE","JDWUKONG","JDHOUYI","JDBULL","JDARTHAS","JDSTART","JDROGUE","JDSHOP","JDBOSS","JDWIN","JDWIPE","JDTIME"}) do assert(all[key],key) end
for _,env in ipairs({"live","offline","error","training","qa","debug"}) do
    reset()
    if env=="qa" then QABranch=true elseif env=="debug" then qualified=false elseif env~="training" then mode=env end
    start(env=="training" and {category="TRAINING"} or pve)
    free() free() confirm()
    bus.emit("game.running",{})
    kk.finish({outcome="WIN",kills=9,players={[0]={}}})
    assert(not next(events) and #rooms==0 and attempts==0 and #results==0)
    QABranch=nil
end
reset() start() kk.finish({outcome="ABORT",players={[0]={}}}) assert(#results==0)
print("KK OK: monthly, free, cancel, tickets, timeout, duplicate sync, owner only, 12 keys, room, results, live guards")

-- GM 副本从普通的三张候选开始，点名必须产生相应的真实选将结果。
selectHero.stop()
load("core/30_resource")
local patched
dofile("tools/gm/inject.lua")(function(name)
    local f=assert(io.open(root.."jiudou/gameplay/"..name..".lua","rb"))
    local s=f:read("a")
    f:close()
    return s
end,function(name,s) if name=="selectHero/main" then patched=s end end)
selectHero=assert(_G.load(patched))()
local chatTrigger, chatText
j.TriggerRegisterPlayerChatEvent=function(t,player,prefix)
    assert(player==0 and prefix=="-pick ")
    chatTrigger=t
end
j.GetEventPlayerChatString=function() return chatText end
j.DisplayTimedTextToPlayer=noop
j.CreateUnit=function(_,code) return string.pack(">I4",code) end
LK_DEBUG=true
for i,code in ipairs({"H0Z0","H0L0","H0C0","H0M0"}) do
    reset()
    mode="offline"
    local created
    assert(selectHero.start(pve,function(_,result) created=result end))
    chatText="-pick 9"
    chatTrigger.fire()
    assert(not created)
    chatText="-pick "..i
    chatTrigger.fire()
    assert(created and #created==1 and created[1].hero.rawcode==code and created[1].unit==code)
end
print("PASS four offline GM picks through normal hero creation")
