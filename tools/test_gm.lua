-- 在内存中加载与 GM 包完全相同的脚本，使用真实聊天回调、档案计算、战印指令及面板。
local path="Build/projects/JiuDou/scripts/globals/jiudou/"
local function source(name)
    local f=assert(io.open(path.."gameplay/"..name..".lua","rb"))
    local data=f:read("a") f:close() return data
end
local patched={}
dofile("tools/gm/inject.lua")(source,function(name,s) patched[name]=assert(load(s,name)) end)
local function include(name) return dofile(path..name..".lua") end
local function noop() end
local function zero() return 0 end
local mode,humans,chat,sender,trigger,packet,receiver,message="offline",1,"",0
local j={
    Player=function(p) return p end,GetPlayerId=function(p) return p end,GetLocalPlayer=zero,
    PLAYER_SLOT_STATE_PLAYING=1,MAP_CONTROL_USER=1,GetPlayerSlotState=function(i) return i<humans and 1 or 0 end,
    GetPlayerController=function() return 1 end,GetTriggerPlayer=function() return sender end,
    GetEventPlayerChatString=function() return chat end,CreateTrigger=function() return {} end,
    TriggerAddAction=function(t,f) t.fire=f end,TriggerRegisterPlayerChatEvent=function(t) trigger=t end,
    DisplayTimedTextToPlayer=function(_,_,_,_,text) message=text end,RemoveItem=noop,GetUnitX=zero,GetUnitY=zero,
}
J={Common=j}
LK_DEBUG=true
include("core/00_namespace")
local core,api,platform=JiuDou.core,JiuDou.gameplay,JiuDou.platform
core.log={error=function(fmt,...) error(string.format(fmt,...)) end}
include("core/20_event_bus") include("core/30_resource") include("core/85_lifecycle")
core.timer={every=noop}
local mock=dofile("tools/hud_frames.lua")
japi.AssetsUI=function(_,key) return key end
japi.AssetsImage=function(key) return key end
local function frame(key) return assert(mock.frames["jiudou_combat:"..key],key) end
local hero={unit={},playerId=0,rawcode="H0N0"}
local run={stage=1,kills=0,runId="1234-1234-abcd",phase="RUNNING",category="PVE"}
local s={hero=hero.unit,id=0,attacks={},relics={},collected={},bonds={},bonus={},revision=0,pickups=0}
local sources,damage,life={},0,0
api.hero={stats={
    set_source=function(_,key,v) sources[key]=v return true end,
    clear_source=function(_,key) sources[key]=nil return true end,
    get_source=function(_,key) return sources[key] end,
    get_permanent_damage_bp=function() return damage end,
    set_permanent=function(_,d,h) damage,life=d,h return true end,
}}
api.runMode={match={summary=function() return run end}}
api.rogue={state={get_by_player_id=function() return hero end}}
platform.kk,platform.kk_adapter={},{}
platform.sync={is_available=function() return true end,register_sync_data=function(t) receiver=t return true end,
    get_sync_player=zero,get_sync_data=function() return packet end,
    send_sync_data=function(_,data) packet=data receiver.fire() return true end}
local disqualified=false
platform.archive={get_profile=function() return {mode=mode} end,snapshot=function() return mode end,
    disqualify=function() disqualified=true end}
include("../config/items")
for _,name in ipairs({"domain/blessings","rogue/talents","adventure/catalog","adventure/powers","adventure/relics",
    "meta/heroes","meta/items","meta/achievements","meta/cultivation","seal/rules","event/rules"}) do include("gameplay/"..name) end
include("platform/seal_store")
api.adventure.field={fx={},notice=noop,effect=noop}
api.adventure.main={localState=function() return s end,collected=function() return s.collected end}
local active
api.event.appearance={attach=function(scope,unit,v) active=v.activeCount scope:own(function() active=nil end) end}
local seal=patched["seal/main"]()
local panel=patched["meta/panel"]()
patched["seal/panel"]()
core.lifecycle.begin("gm")
seal.start({hero},1)
panel.start()
dofile("tools/gm/runtime.lua")
local data={selection={category="PVE"},hero_results={hero}}
local function start() core.events.emit("game.running",data) end
for _,m in ipairs({"test","live","error"}) do mode=m start() assert(not trigger) end
mode="offline" humans=2 start() assert(not trigger)
humans=1 LK_DEBUG=false start() assert(not trigger)
LK_DEBUG=true run.category="TRAINING" start() assert(not trigger)
run.category="PVE" start() assert(trigger)
local function send(text) chat=text trigger.fire() end
local function v() return api.meta.cultivation.view(0) end
local function bag() return seal.view(0).s end
send("-gm refresh")
assert(message:find("选将界面",1,true) and not disqualified)
sender=1 send("-gm") sender=0 send("-gm all")
assert(not disqualified and v().power==0)
send("-开启GM")
assert(disqualified and frame("localTest"):isShow() and v().power==0)
frame("archive_open").click()
frame("archive_tab2").click()
send("-gm hero 1 5")
assert(v().power==25 and frame("archive_page2"):isShow() and sources["meta.mastery"].attack_speed_percent==5)
send("-gm hero 5 7") send("-gm hero 1 11") send("-gm account -1")
assert(v().power==25)
send("-gm account 5")
assert(v().level==5 and damage==100 and life==150)
seal.select(0,hero.unit,"H0N0",2)
send("-全部拉满") send("-gm all")
assert(v().power==4650 and frame("archive_power").value:find("4650") and v().achievementCount==12)
assert(v().heroLevels==40 and v().collectionPower==3550 and v().achievementPower==400)
assert(#s.relics==0 and active==9 and #bag().bag==9 and seal.active_set(0)==1 and life>300)
assert(bag().levels[1]==10 and bag().counts[9]==6 and bag().bag[9].q==5)
local current=seal.view(0).preset
local function action(op,x,y) assert(seal.send(op,x,y,current,bag().rev)) end
action("equip",4)
assert(bag().presets[current][1]==4)
action("equip",5) action("equip",6)
assert(seal.active_set(0)==2)
send("-混合战印")
assert(#bag().bag==36 and bag().levels[2]==0)
local initial=life
action("upgrade",2,1)
assert(life==initial+4 and bag().sand==9994)
receiver.fire()
assert(bag().sand==9994)
action("salvage",10)
assert(#bag().bag==36)
action("unlock",10) action("salvage",10)
assert(#bag().bag==35)
send("-印砂 55") assert(bag().sand==55)
send("-gm seal clear")
assert(#bag().bag==0 and life==300 and seal.active_set(0)==0)
send("-gm event 3") assert(active==3)
send("-gm event 0") assert(not active)
send("-gm reset")
assert(not next(sources) and damage==0 and life==0 and v().power==0)
send("-全遗物图鉴")
assert(v().collectionPower==1800 and #s.relics==0)
local ground=api.adventure.relics.ground()
s.ground=ground
local function take(id)
    local drop={item={},id=id,expires=50}
    ground.list[1]=drop ground.byItem[drop.item]=drop
    assert(api.adventure.relics.pickup(ground,s,drop.item,1))
end
take(1)
send("-全遗物") send("-gm relic")
assert(#s.relics==36 and #s.bonds==28 and not s.rarePending and s.pickups==1)
take(2)
assert(#s.relics==36 and s.pickups==2)
send("-gm relic clear")
assert(#s.relics==2 and s.collected[1] and s.collected[2] and not s.collected[3])
send("-gm all") send("-gm relic") send("-gm off")
assert(v().power==0 and not bag() and #s.relics==2 and not active and not frame("localTest"):isShow())
assert(not sources["meta.collection"] and sources["relic.collection"] and damage==0 and life==0)
send("-gm all") assert(v().power==0 and disqualified)
assert(platform.kk_adapter.write()==false and platform.kk.consume()=="unknown")
core.lifecycle.finish()
assert(not seal.localEdit and not panel.localRefresh)
print("PASS offline GM guards, commands, resets, archive power, seal edits, natural relics, UI and cleanup")
