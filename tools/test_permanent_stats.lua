-- 真实英雄属性、临时 AIlf 投影和统一伤害事件。只模拟魔兽原生调用。
local root = "Build/projects/JiuDou/scripts/globals/"
local function game(path) return dofile(root .. "jiudou/gameplay/" .. path .. ".lua") end
local function noop() end
local hero = {id=1, max=10000, life=5000, levels={}}
local ally = {id=2, max=10000, life=10000, levels={}}
local target, boss, clone = {id=3}, {id=4}, {id=5}
local abilities, triggers, writes = {}, {}, 0
local source, victim, amount
local j = {
    UNIT_STATE_LIFE="life", UNIT_STATE_MAX_LIFE="max", EVENT_UNIT_DAMAGED=1, EVENT_PLAYER_UNIT_ATTACKED=2,
    GetUnitState=function(u,k) return u[k] end, SetUnitState=function(u,k,v) u[k]=v end,
    GetUnitAbilityLevel=function(u,id) return u.levels[id] or 0 end,
    UnitAddAbility=function(u,id) u.levels[id]=1 return true end,
    SetUnitAbilityLevel=function(u,id,n)
        assert(abilities[id].DataA[n])
        writes=writes+1
        u.levels[id]=n
        return n
    end,
    UnitRemoveAbility=function(u,id)
        assert(abilities[id]._parent=="AIlf")
        u.max=u.max-abilities[id].DataA[u.levels[id]]
        u.levels[id]=nil
        return true
    end,
    GetHandleId=function(u) return u.id end, Player=function(i) return i end,
    CreateTrigger=function() local t={} triggers[#triggers+1]=t return t end,
    TriggerAddAction=function(t,fn) t.fire=fn end,
    TriggerRegisterPlayerUnitEvent=noop, TriggerRegisterUnitEvent=noop,
    GetTriggerUnit=function() return victim end, GetAttacker=function() return source end,
    GetEventDamageSource=function() return source end, GetEventDamage=function() return amount end,
}
local function hit(attacker, unit, n, mark)
    local a,b,c=source,victim,amount
    source,victim,amount=attacker,unit,n
    if mark then triggers[2].fire() end
    triggers[1].fire()
    unit.life=math.max(0,unit.life-amount)
    source,victim,amount=a,b,c
end
function j.UnitDamageTarget(u,t,n) hit(u,t,n,false) end
J={Common=j}
dofile(root.."jiudou/core/00_namespace.lua")
for _, name in ipairs({"units","abilities","equipment","attributes"}) do dofile(root.."config/"..name..".lua") end
game("hero/attribute/schema")
game("hero/attribute/source_store")
local projector=game("hero/attribute/native_projector")
for code,def in pairs(JiuDou.config.abilities) do abilities[projector.rawcode_to_integer(code)]=def end
local stats=game("hero/stats")
assert(not stats.set_permanent(hero,20,30))
assert(stats.register_hero(hero,"STR","H0B0") and stats.register_hero(ally,"AGI","H0N0"))
-- 从真实修行模块读取开局档案，检查两位英雄、两种来源和全部档位的投影。
local cultivation = game("meta/cultivation")
game("meta/heroes")
game("meta/achievements")
local catalog = game("adventure/catalog")
local book = catalog.decode("ffffffffffffffff")
local profiles = {[0]={mode="test",account={wins=17,xp=1000}},[1]={mode="offline"}}
JiuDou.platform.archive={
    get_profile=function(id) return profiles[id] end,
    relics=function(id) if id==0 then return book end end,
}
local heroes={{unit=hero,playerId=0},{unit=ally,playerId=1}}
local full=cultivation.view(0)
assert(full.collectionScore==1060 and full.power==700 and full.totalDamageBp==300 and full.totalLifeBp==400)
assert(full.need==0 and full.progress==100 and full.maxLevel==10)
cultivation.apply(heroes)
cultivation.apply(heroes)
assert(hero.max==10400 and hero.life==5200 and stats.get_permanent_damage_bp(hero)==300)
assert(ally.max==10000 and stats.get_permanent_damage_bp(ally)==0)
-- 第五阶段沿用同一永久层。把开局快照投影两次，不应额外叠加。
profiles[0].heroes={points={5,5,5,5}}
profiles[0].achievements=4095-32
local live=cultivation.view(0)
assert(live.achievementCount==11 and live.achievementDamageBp==150 and live.achievementLifeBp==200)
assert(live.power==1250 and live.totalDamageBp==550 and live.totalLifeBp==700)
cultivation.apply(heroes)
cultivation.apply(heroes)
assert(hero.max==10700 and stats.get_permanent_damage_bp(hero)==550)
profiles[0].achievements=4095
cultivation.apply(heroes)
assert(cultivation.view(0).power==1300 and stats.get_permanent_damage_bp(hero)==600 and hero.max==10700)
assert(ally.max==10000 and stats.get_permanent_damage_bp(ally)==0)
profiles[0].achievements,profiles[0].heroes=nil,nil
cultivation.apply(heroes)
assert(hero.max==10400 and stats.get_permanent_damage_bp(hero)==300)
for count=0,36 do
    local group=math.min(28,count)
    local dmg,hp=cultivation.collection_bonus({count=count,groups=group})
    local wantD,wantH=0,0
    for _,t in ipairs({4,8,12,20,28}) do if group>=t then wantD=wantD+20 end end
    for _,t in ipairs({6,12,18,24,36}) do if count>=t then wantH=wantH+20 end end
    assert(dmg==wantD and hp==wantH)
end
book=nil
profiles[0].account={wins=2,xp=120}
cultivation.apply(heroes)
assert(hero.max==10030 and hero.life==5015 and ally.max==10000)
assert(stats.get_permanent_damage_bp(hero)==20 and stats.get_permanent_damage_bp(ally)==0)
local n=writes
assert(stats.set_permanent(hero,20,30) and stats.refresh(hero) and writes==n)
assert(not stats.set_permanent(hero,-1,20) and not stats.set_permanent(hero,0,0.5))
assert(hero.max==10030 and stats.get_permanent_damage_bp(hero)==20)
-- 复活后原生上限重置，刷新只补实际差额；局内来源重算时上限在整数公式后乘一次。
hero.max,hero.life=10000,10000
assert(stats.refresh(hero) and hero.max==10030 and hero.life==10030)
assert(stats.set_source(hero,"equip",{health=2000,health_amplification_percent=50}))
assert(hero.max==18054 and stats.get_snapshot(hero).health==18054)
assert(stats.get_health_debug(hero).desiredLife==18054 and stats.get_health_debug(hero).permanentLifeBp==30)
assert(stats.set_permanent(hero,300,400) and hero.max==18720)
assert(stats.set_permanent(hero,9999,9999) and hero.max==20340 and stats.get_permanent_damage_bp(hero)==1200)
assert(stats.set_permanent(hero,0,0) and hero.max==18000 and stats.clear_source(hero,"equip"))
assert(hero.max==10000 and stats.set_permanent(hero,20,30))

local internal=0
JiuDou.publish("gameplay.evolution.main",{boss_damage_percent=function() return 20 end})
JiuDou.publish("gameplay.adventure.main",{damage_bonus=function() return internal,internal end})
j.BlzSetEventDamage = function(value) amount = value return true end
local timers = {}
JiuDou.core.timer = {every = function(interval, fn) timers[interval] = fn end}
j.UNIT_STATE_MANA, j.UNIT_STATE_MAX_MANA = "mana", "maxMana"
game("combat/recovery")
local damage=game("combat/damage")
assert(damage.start({{unit=hero},{unit=ally}}))
damage.register_attack_source(clone,hero)
assert(damage.register_target(target) and damage.register_target(boss,true))
local nested, reserved, bonuses=false,nil,0
damage.subscribe(function(report)
    if report.synthetic then
        bonuses=bonuses+1
        return
    end
    report.reservedLife=reserved
    if nested then
        nested=false
        assert(damage.deal(hero,target,10000,nil,"skill.A0N1"))
    end
end)
local function expect(u,t,origin,expected)
    t.life=100000
    bonuses=0
    if origin=="attack" then hit(u,t,10000,true)
    else assert(damage.deal(u,t,10000,nil,origin)) end
    assert(t.life==100000-expected,"unexpected "..tostring(origin)..": "..(100000-t.life))
    assert(bonuses<=1)
end
for _,origin in ipairs({"attack","skill.A0W1","skill.A0N1","skill.A0E1","skill.A0B4","skill.A0W4",
    "skill.A0E4","equipment.ES01"}) do expect(hero,target,origin,10020) end
expect(ally,target,"attack",10000)
expect(clone,target,"attack",10020)
for _,origin in ipairs({"skill.A0E2","skill.A0N3","skill.A0N1.burst","skill.A0B4.echo","blessing.shadow",
    "zone.1","reflect","unknown"}) do expect(hero,target,origin,10000) end
nested=true
expect(hero,target,"attack",20020)
assert(stats.set_source(hero,"bonus",{basic_attack_bonus_percent=50}))
internal=10
-- 10000 × 1.5 × (1 + 20% + 10%) × 1.1 = 21450，永久 +42.9 取整为 43。
expect(hero,boss,"attack",21493)
assert(bonuses==1)
reserved=99990
expect(hero,boss,"attack",10010)
reserved=math.huge
expect(hero,boss,"attack",10000)
print("PASS permanent stats: basis points, native HP, revive, isolation, direct sources, no retrigger, shield")

internal, reserved = 0, nil
assert(stats.set_permanent(hero, 0, 0) and stats.clear_source(hero, "bonus"))
assert(stats.set_source(hero, "equipment", {strength=10, agility=8, intelligence=6, primary_total=999}))
assert(stats.get_snapshot(hero).primary_total == 24 and stats.get_source(hero,"equipment").primary_total == nil)
assert(stats.clear_source(hero,"equipment") and stats.get_snapshot(hero).primary_total == 0)

assert(stats.set_source(ally,"dodge",{dodge_percent=100}))
ally.life=1
hit(target,ally,1000,true)
assert(ally.life==1, "lethal enemy attack must miss")
assert(stats.set_source(hero,"gm",{hit_percent=100, basic_crit_percent=100, basic_crit_damage_percent=20,
    lifesteal_percent=50, armor_penetration=1000, mana_regen=6}))
ally.life, hero.life = 100, 100
hit(hero, ally, 100, true)
assert(ally.life==0 and hero.life==150, "overkill cannot heal")
target.life=10000
j.ConvertUnitState = function(id) assert(id==0x20) return "armor" end
JiuDou.runtime.japi.GetUnitState = function(unit, field) return unit[field] end
target.armor=1000
hit(hero,target,100,true)
assert(target.life==9660 and hero.life==320, "170% critical with full penetration and 50% lifesteal")
assert(damage.deal(hero,target,100,nil,"skill.A0W1") and target.life==9460 and hero.life==320)
assert(stats.set_source(hero,"skill",{skill_crit_percent=100}))
assert(damage.deal(hero,target,100,nil,"equipment.ES01") and target.life==9160)
assert(damage.deal(hero,target,100,nil,"reflect") and target.life==9060)
hit(ally,target,100,true)
assert(target.life==8960 and target.armor==1000, "penetration is per attacker")
target.armor=-10
hit(hero,target,100,true)
assert(target.life==8790)
hero.mana,hero.maxMana=96,100
timers[1]()
assert(hero.mana==100)
hero.mana,hero.life=40,0
timers[1]()
assert(hero.mana==40)
hero.life=100
assert(stats.clear_source(hero,"gm") and stats.clear_source(hero,"skill"))
assert(stats.get_stat(hero,"hit_percent")==100 and stats.get_stat(hero,"basic_crit_damage_percent")==150)
timers[1]()
assert(hero.mana==40)
print("PASS expanded attributes: aggregate, lethal dodge, separate crits, armor, actual healing and mana")

-- 减伤在实际受击目标上汇总；普攻补偿、吸血和统计共享减伤后的数值。
assert(stats.clear_source(ally, "dodge"))
assert(stats.set_source(ally, "shield", {damage_reduction_percent=15}))
assert(stats.set_source(ally, "training.gm.attributes", {damage_reduction_percent=10}))
assert(stats.get_snapshot(ally).damage_reduction_percent == 25)
ally.life, hero.life = 2000, 100
hit(target, ally, 100, true)
assert(ally.life == 1925)
assert(damage.deal(target, ally, 100, nil, "skill.A0W1") and ally.life == 1850)
assert(damage.deal(target, ally, 100, nil, "reflect") and ally.life == 1775)
assert(stats.set_source(hero, "offense", {basic_crit_percent=100,basic_attack_bonus_percent=100,lifesteal_percent=50}))
hit(hero, ally, 100, true)
assert(ally.life == 1551 and hero.life == 212) -- floor(150 × 75%) × 2 = 224
assert(stats.set_source(ally, "shield", {damage_reduction_percent=120}))
assert(stats.get_stat(ally, "damage_reduction_percent") == 100)
ally.life=1
hit(hero, ally, 100, true)
assert(ally.life == 1 and hero.life == 212)
assert(stats.clear_source(ally, "shield") and stats.get_stat(ally, "damage_reduction_percent") == 10)
assert(stats.set_source(ally, "shield", {damage_reduction_percent=-30}))
assert(stats.get_stat(ally, "damage_reduction_percent") == 0)
assert(stats.clear_source(hero, "offense") and stats.clear_source(ally, "training.gm.attributes") and stats.clear_source(ally, "shield"))
print("PASS damage reduction: attack, skill, reflected damage, compensation, healing, stacking and caps")

-- 同一只怪只由其所属的死亡通道分发。奖励不读取本地玩家，也不改实际战绩。
dofile(root.."jiudou/core/20_event_bus.lua")
local resources, cleanups = {}, {}
j.PLAYER_STATE_RESOURCE_LUMBER="wood"
j.GetPlayerState=function(pid,key) assert(key=="wood") return resources[pid] end
j.SetPlayerState=function(pid,key,n) assert(key=="wood") resources[pid]=n end
JiuDou.core.lifecycle = {acquire=function(_,stop)
    cleanups[#cleanups+1]=stop
    return {own=function(_,fn) cleanups[#cleanups+1]=fn end}
end}
local rewards=game("gold/monster_rewards")
rewards.start(heroes)
assert(stats.set_source(hero,"rewards",{kill_bonus_percent=20,lumber_drop_bonus_percent=20}))
local bus=JiuDou.core.events
for i=1,5 do bus.emit("pve.monster_death",{playerId=0,rawcode="N1M1"}) end
assert(resources[0]==6 and rewards.kills(0)==6 and rewards.kills(1)==0)
bus.emit("pve.monster_death",{playerId=1,rawcode="E1M1"})
bus.emit("pve.monster_death",{playerId=1,rawcode="B1M1"})
bus.emit("pve.special_death",{playerId=1,rawcode="G0M1"})
bus.emit("pve.monster_death",{rawcode="B1M1"})
assert(resources[1]==13 and rewards.kills(1)==3)
for i=#cleanups,1,-1 do cleanups[i]() end
rewards.start(heroes)
assert(resources[0]==0 and rewards.kills(0)==0)
bus.emit("training.dummy_death",{playerId=0,rawcode="N1M1"})
assert(resources[0]==1 and rewards.kills(0)==1)
print("PASS monster rewards: per-player remainder, normal/elite/boss/special, no owner and restart")
