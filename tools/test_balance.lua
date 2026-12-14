-- 使用真实事件总线和恢复、伤害服务。断言采样不会反写数值或把缺失首伤视为已击杀。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function noop() end
local hero = {id=1,owner=0,life=85,max=100}
local boss = {id=2,owner=12,life=1000,max=1000}
local missed = {id=3,owner=12,life=800,max=800}
local triggers, damageSource, damageTarget, amount = {}
local j = {
    GetUnitState=function(u,k) return u[k] end, SetUnitState=function(u,k,v) u[k]=v end,
    GetWidgetLife=function(u) return u.life end, GetOwningPlayer=function(u) return u.owner end,
    GetHandleId=function(u) return u.id end, GetPlayerId=function(id) return id end, Player=function(id) return id end,
    UNIT_STATE_MAX_LIFE="max", UNIT_STATE_LIFE="life", EVENT_UNIT_DAMAGED=1, EVENT_PLAYER_UNIT_ATTACKED=2,
    CreateTrigger=function() local t={} triggers[#triggers+1]=t return t end,
    TriggerAddAction=function(t,f) t.run=f end, TriggerRegisterPlayerUnitEvent=noop,
    GetEventDamageSource=function() return damageSource end,
    GetEventDamage=function() return amount end, GetTriggerUnit=function() return damageTarget end,
    GetAttacker=function() return hero end, GetKillingUnit=function() return boss end,
    TriggerRegisterUnitEvent=function(_,u) u.registered=(u.registered or 0)+1 end,
    UnitDamageTarget=function(source,target,value)
        damageSource, damageTarget, amount = source,target,value
        triggers[1].run()
        target.life=math.max(0,target.life-amount)
    end,
}
J={Common=j}
dofile(root.."core/00_namespace.lua")
JiuDou.core.log={error=function(fmt,...) error(string.format(fmt,...)) end}
dofile(root.."core/20_event_bus.lua")
local events = JiuDou.core.events
local function mock(key,t) JiuDou.publish("gameplay."..key,t) end
mock("hero.stats", {get_basic_attack_bonus_percent=function() return 100 end})
mock("gold.main", {get=function() return 350 end})
mock("monster.main", {army_snapshot=function() return {tier=2} end, describe_unit=function() return "B1M1" end})
mock("equipment.instance",{get_item_in_slot=noop})
mock("experience.main",{get_snapshot=function() return {level=6,totalExp=1200} end,get_overflow=noop})
mock("evolution.main",{branch=function() return 1 end,awakened=noop})
mock("rogue.state",{get_by_hero=function() return {owned={z=1,a=2}} end})
for _,name in ipairs({"adventure","domain","breakthrough"}) do
    mock(name..".main",{result=function() return {} end})
end
local damage = dofile(root.."gameplay/combat/damage.lua")
local recovery = dofile(root.."gameplay/combat/recovery.lua")
dofile(root.."gameplay/runMode/contribution.lua")
local balance = dofile(root.."gameplay/runMode/balance.lua")
local party={{unit=hero, playerId=0, hero={rawcode="H0N0"}}}
assert(damage.start(party))
assert(damage.register_target(boss) and damage.register_target(boss) and boss.registered==1)
assert(damage.unregister_target(boss) and damage.register_target(boss) and boss.registered==2)
assert(damage.register_target(hero))
local output, originalPrint={},print
print=function(s) output[#output+1]=s end
balance.start({level=1,modeId=1},party,107,events.on)
local function tick(n) events.emit("pve.tick",{tick=n,elapsed=n/4}) end
local function action(name,n,value)
    events.emit("pve.boss_action",{id=1,action=name,value=value,tick=n})
end
events.emit("pve.boss_spawn",{id=1,tick=720,unit=boss,life={base=500,target=1000,actual=1000}})
tick(720)
tick(732)
assert(damage.deal(hero,boss,600,nil,"skill.A0N1"))
action("shield",740)
action("expired",752)
tick(756)
damageTarget=boss
triggers[2].run()
j.UnitDamageTarget(hero,boss,300)
assert(boss.life==0)
events.emit("pve.monster_death",{kind="boss",blockId=1,unit=boss,tick=756,playerId=0})
tick(757)
assert(recovery.apply_fixed(hero,20,"skill.A0B3"))
assert(not recovery.apply_percent(hero,10))
assert(damage.deal(boss,hero,140,nil,"zone.1"))
events.emit("pve.hero_death",{playerId=0,deaths=1})
events.emit("pve.gold",{playerId=0,delta=500,reason="monster.boss"})
events.emit("pve.gold",{playerId=0,delta=-150,reason="shop.mana"})
events.emit("pve.special_death",{playerId=0,kind="special_gold"})
events.emit("pve.boss_spawn",{id=2,tick=1440,unit=missed})
tick(1440)
events.emit("pve.finish",{kills=1,reason="时间耗尽",outcome="TIMEOUT"})
print=originalPrint
local function check(kind,t,...)
    local prefix="JD_BALANCE v=1 kind="..kind.." tick="..t.." "
    for _,line in ipairs(output) do
        if line:sub(1,#prefix)==prefix then
            for _,part in ipairs({...}) do assert((line.." "):find(" "..part.." ",1,true),line.." missing "..part) end
            return
        end
    end
    error("missing "..prefix)
end
check("boss_end",756,"damage=1000","fight=24","active=12","shield=12","delay=12","status=kill","shares=0:1000")
check("boss_end",1440,"first=-1","remaining=800","status=unfinished")
check("player",1440,"income=500","spent=150","specialGold=1","taken=100","damage=1000","healing=15","overheal=15","deaths=1")
check("build",1440,"cards=a:2,z:1")
check("sources",1440,"damage=attack:300,bonus:100,skill.A0N1:600","gold=monster.boss:500,shop.mana:-150")
check("death",757,"killer=B1M1","origin=zone.1")
check("finish",1440,"outcome=TIMEOUT")
assert(loadfile("tools/build_opening_test.lua"))

-- 在不打开地图的情况下驱动 QA 脚本的实际空窗监听器，复活换区不能当作主动移动。
events.clear()
local testLog, occupied = {}, 0
JDTestLog = function(text) testLog[#testLog+1]=text end
QATrial, QABranch, QAHero, QALong = 107, 1, "H0N0", true
J.Japi = {}
JiuDou.config.mystery_shop = {stock={}}
JiuDou.core.lifecycle = {get_id=function() return "solo" end}
mock("domain.panel", {start=noop})
mock("domain.main", {result=function() return {count=occupied} end})
mock("adventure.panel", {update=noop})
mock("adventure.field", {effect=noop, hold=noop})
mock("runMode.dialog", {})
mock("runMode.match", {summary=function() return {outcome="WIPE", elapsed=181, reason="WIPE", kills=0} end})
mock("monster.config", {SETTINGS={schedulerIntervalSeconds=0.25}})
hero.life,hero.x,hero.y=100,0,0
j.GetUnitX=function(u) return u.x end
j.GetUnitY=function(u) return u.y end
j.GetManipulatingUnit=function() return hero end
local pickup
j.EVENT_PLAYER_UNIT_PICKUP_ITEM=44
j.TriggerRegisterPlayerUnitEvent=function(t,_,id)
    if id==44 then pickup=t end
end
dofile("tools/opening_bot.lua")
events.emit("game.running",{hero_results=party,monster_seed=107})
tick(1)
hero.x=191
tick(359)
hero.x=192
tick(361)
events.emit("combat.damage",{source=hero,target=missed,amount=50})
pickup.run()
events.emit("pve.hero_death",{playerId=0})
hero.x=9000
tick(719)
occupied=1
tick(721)
tick(725)
events.emit("procedure.enter",{name="result"})
local last=testLog[#testLog-1]
assert(last:find("maxIdleTicks=361 idleStart=0 hits=1 pickups=1 captures=1 moves=1",1,true),last)
assert(testLog[#testLog]=="END SCENARIO failures=0")
print("PASS balance telemetry: sources, damage caps, overheal, shields, missed fights, expenses, QA idle gaps and revives")
