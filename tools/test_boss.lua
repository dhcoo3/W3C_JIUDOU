-- 真实物编配置、AIlf 数位投影、受伤事件、预警调度。只替换魔兽原生调用。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function noop() end
local function identity(v) return v end
local function yes() return true end
local function handle(u) return u.id end
local function get(u,k) return u[k] end
local function set(u,k,v) u[k]=v end
local hero = {id=1,x=0,y=0,life=100,max=100}
local second = {id=2,x=450,y=0,life=100,max=100}
local attacker = hero
local triggers, serial, target, amount = {}, 2
local j = {
    UNIT_STATE_MAX_LIFE="max", UNIT_STATE_LIFE="life", EVENT_UNIT_DAMAGED=1, EVENT_PLAYER_UNIT_ATTACKED=2,
    GetUnitState=get, SetUnitState=set, GetHandleId=handle, Player=identity, GetPlayerId=identity,
    GetLocalPlayer=function() return 0 end, DisplayTimedTextToPlayer=noop,
    GetUnitX=function(u) return u.x end, GetUnitY=function(u) return u.y end,
    SetUnitInvulnerable=function(u,on) u.shield=on end,
    PauseUnit=noop, SetUnitScale=noop, SetUnitVertexColor=noop,
    AddSpecialEffect=noop, AddSpecialEffectTarget=noop, RemoveUnit=noop,
    CreateUnit=function(_,_,x,y)
        serial=serial+1
        return {id=serial,x=x,y=y,life=100,max=100}
    end,
    CreateTrigger=function() triggers[#triggers+1]={} return triggers[#triggers] end,
    TriggerAddAction=function(t,fn) t.run=fn end,
    TriggerRegisterUnitEvent=noop, TriggerRegisterPlayerUnitEvent=noop,
    GetEventDamageSource=function() return attacker end, GetAttacker=function() return attacker end,
    GetEventDamage=function() return amount end, GetTriggerUnit=function() return target end,
    UnitAddAbility=yes, UnitRemoveAbility=yes,
}
J={Common=j,Japi={EXSetEventDamage=function(v) amount=v return true end}}
dofile(root.."core/00_namespace.lua")
dofile(root.."core/20_event_bus.lua")
local units = dofile(root.."../config/units.lua")
local abilities = dofile(root.."../config/equipment.lua").statAbilities
local projector = dofile(root.."gameplay/hero/attribute/native_projector.lua")
local places = {}
for i,code in ipairs(abilities.healthIncrease) do
    places[projector.rawcode_to_integer(code)] = 10^(i-1)
end
function j.SetUnitAbilityLevel(u,ability,level)
    u.max = u.max + assert(places[ability]) * (level-1)
    return level
end
JiuDou.publish("gameplay.monster.config", {
    get_variant_rawcode=identity,
    create_variant_unit=function(owner,raw,x,y,facing)
        return j.CreateUnit(owner,projector.rawcode_to_integer(raw),x,y,facing)
    end,
    get_tier_units=function() return {normalMeleeRawcode="n000"} end,
})
JiuDou.publish("gameplay.hero.stats", {get_basic_attack_bonus_percent=function() return 200 end})
local awakened = false
JiuDou.publish("gameplay.evolution.main", {boss_damage_percent=function(owner)
    assert(owner==hero)
    return awakened and 20 or 0
end})
local damage = dofile(root.."gameplay/combat/damage.lua")
local field = dofile(root.."gameplay/adventure/field.lua")
local disaster = dofile(root.."gameplay/adventure/disaster.lua")
assert(damage.start({{unit=hero}}))
JiuDou.core.events.on("combat.damage",disaster.guard,110)
local function hit(unit,value,basic)
    local priorTarget,priorAmount=target,amount
    target,amount=unit,value
    if basic then triggers[2].run() end
    triggers[1].run()
    unit.life=math.max(0,unit.life-amount)
    target,amount=priorTarget,priorAmount
    return unit.life
end

local function start(duo)
    local g={now=0,players={{id=0,hero=hero,powers={}}},bosses={},zones={},tier=9}
    if duo then g.players[2]={id=1,hero=second,powers={}} end
    disaster.start(g)
    field.set_time(0)
    return g
end
local function spawn(g,id)
    local u=j.CreateUnit(nil,nil,0,-400)
    u.max=units["B"..id.."M1"].HP
    u.life=u.max
    local boss={id=id,unit=u,nextCast=4,marks={}}
    disaster.prepare(id,u,1)
    disaster.prepare(id,u,1) -- 重复通知不叠加
    g.bosses[id]=boss
    assert(damage.register_target(u,true))
    disaster.arrive(g,boss)
    return boss
end
local function tick(g,t)
    g.now=t
    field.set_time(t)
    disaster.tick(g)
    field.cleanup(t)
end
local function finish(g)
    for id=1,9 do disaster.remove(g,id) end
    field.cleanup(math.huge)
    disaster.stop()
    assert(#g.zones==0 and field.counts()==0 and not disaster.set_contract(9))
end

assert(not disaster.set_contract(1))
local g=start(false)
for id,health in ipairs({18000,32400,55040,99000,157320,207900,300960,427140,726000}) do
    local unit=spawn(g,id).unit
    assert(unit.max==health and unit.life==health,"生命不匹配 "..id)
    assert(not disaster.set_contract(id))
    if id<9 then
        assert(hit(unit,100,true)==health-300)
        awakened = true
        assert(hit(unit,100,true)==health-660, "普攻补偿和首领增伤应相乘")
        assert(hit(unit,100)==health-780, "技能增伤只生效一次")
        attacker = j.CreateUnit(nil,nil,0,0)
        assert(damage.register_attack_source(attacker,hero))
        assert(hit(unit,100,true)==health-1140, "召唤物应继承英雄对首领增伤")
        attacker = hero
        local other = j.CreateUnit(nil,nil,0,0)
        assert(damage.register_target(other))
        assert(hit(other,50)==50, "非首领不能获得觉醒增伤")
        assert(damage.unregister_target(unit) and damage.register_target(unit))
        assert(hit(unit,100)==health-1240, "重新登记的非首领不得沿用首领标记")
        awakened = false
        disaster.remove(g,id)
        assert(not disaster.set_contract(id))
    end
end
local b=g.bosses[9]
local u=b.unit
awakened = true
assert(hit(u,150000,true)==508200,"普攻加成越过了 70%")
assert(hit(u,999999)==508200,"同帧连击跳过阶段")
tick(g,0.25)
assert(b.phase==2 and not u.shield)
tick(g,4)
assert(g.zones[1].kind==1 and g.zones[2].kind==8)
tick(g,11)
assert(g.zones[#g.zones-1].kind==7 and g.zones[#g.zones].kind==8)
-- 普攻事件内部引爆日印，内层伤害不能耗掉外层原生攻击将扣的 40k。
local token=JiuDou.core.events.on("combat.damage",function(report)
    if report.isBasicAttack and report.kind=="native" then
        assert(hit(u,999999)==403000)
    end
end)
assert(hit(u,40000,true)==363000)
JiuDou.core.events.off(token)
tick(g,11.25)
assert(u.shield and #b.marks==2 and b.shieldUntil==23.25)
for _,mark in ipairs(b.marks) do assert(mark.unit.life==14520 and mark.unit.max==14520) end
assert(hit(u,999999)==363000)
for _,mark in ipairs(b.marks) do mark.unit.life=0 end
tick(g,11.50)
assert(g.players[1].counter and not u.shield)
assert(hit(u,999999)==217800)
tick(g,11.75)
assert(b.phase==3 and b.rageAt==23.75)
tick(g,12.75)
local left,right=g.zones[#g.zones-1],g.zones[#g.zones]
assert(left.kind==2 and right.kind==2 and left.x==-180 and right.x==180)
tick(g,23.75)
assert(b.enraged and g.zones[#g.zones].kind==7 and b.nextCast==28.25)
assert(hit(u,999999)==0,"狂暴后应允许立即击杀")
disaster.victory(g,b)
finish(g)

g=start(true)
assert(not disaster.set_contract(0) and not disaster.set_contract(10))
assert(disaster.set_contract(7) and not disaster.set_contract(7))
b=spawn(g,7)
assert(b.contract and b.unit.max==300960*1.7*1.25)
tick(g,4)
assert(g.zones[1].x==hero.x and b.nextCast==11.5)
tick(g,11.5)
assert(g.zones[1].x==second.x)
finish(g)
g=start(true)
b=spawn(g,7)
assert(not b.contract and b.unit.life==300960*1.7)
finish(g)
print("PASS: 9 HP projections, basic bonus, burst milestones, seals, rage, duo rotation, contract reset")
