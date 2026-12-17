-- 通过模块真实 start、原生伤害/指令/施法回调和同一计时器运行；不启动客户端。
local callbacks,triggers,delays,world,hits,heals={},{},{},{},{},{}
local visuals,storm_handles,arcs,auras={},{},{},{}
local steps=0
local serial,unit,orderId,orderUnit,spell,enum=0
local spellTarget,pointX,wallX
local j={}
J={Common=j}
japi={Z=function() return 0 end,
    YD_SetEffectXY=function(effect,x,y) effect.x,effect.y=x,y end,
    YD_SetEffectZ=function(effect,z) effect.z=z end}
local mods={}
local scope={own=function(_,fn) delays[#delays+1]=fn end}
local tick,cleanup
JiuDou={module=function(k) return assert(mods[k],k) end,publish=function() end,
    platform={effect={set_size=function(effect,size) effect.size=size end}},
    gameplay={adventure={disaster={shielded=function(u) return u.shield end}},
        monster={main={seal_target=function(u) return u.kind end}}},
    core={lifecycle={acquire=function(_,fn) cleanup=fn; return scope end,
        release=function() for _,fn in ipairs(delays) do fn() end; cleanup(); return true end},
        resource={trigger=function() end},timer={every=function(_,fn) tick=fn end},
        events={on=function(k,fn) callbacks[k]=fn; return k end,off=function(k) callbacks[k]=nil end}},
    runtime={japi={GetUnitState=function(u) return u.range end,SetUnitState=function(u,_,r) u.range=r end,
        EXGetUnitAbility=function(u) return u end,EXGetAbilityState=function(u) return u.cd end,
        EXSetAbilityState=function(u,_,x) u.cd=x end}}}
mods["gameplay.rogue.config"]={get_skill_runtime=function() return {powerPercent={100,120,140}} end}
mods["gameplay.rogue.state"]={get_by_hero=function(u) return u.build end}
mods["gameplay.evolution.main"]={branch=function(u) return u.branch end,awakened=function(u) return u.awake end}
mods["gameplay.hero.stats"]={get_primary_attribute=function() return "agility" end,
    get_primary_value=function() return 100 end,
    get_stat=function(u) return u.cooldownReduction end,
    get_skill_damage_bonus_percent=function(u) return u.equipmentBonus or 0 end}
mods["gameplay.combat.skill_damage"]=dofile("Build/projects/JiuDou/scripts/globals/jiudou/gameplay/combat/skill_damage.lua")
mods["gameplay.combat.damage"]={deal=function(source,target,amount,_,origin)
    if not target.shield and not target.miss then
        hits[#hits+1]={target=target,amount=amount,origin=origin,at=steps}
        callbacks["combat.damage"]({source=source,target=target,amount=amount,origin=origin,kind="native"})
        target.hp=target.hp-amount
    end
end}
mods["gameplay.combat.recovery"]={apply_fixed=function(_,v) heals[#heals+1]=v end}
mods["gameplay.adventure.field"]={alive=function(u) return u and u.hp>0 end,
    effect=function(model,x) visuals[#visuals+1]={model=model,x=x,at=steps} end}
mods["gameplay.monster.config"]={BLOCKS={{region={minX=-2000,maxX=999,minY=-999,maxY=999}},
    {region={minX=1000,maxX=2000,minY=-999,maxY=999}}}}
mods["gameplay.hero.attribute.native_projector"]={rawcode_to_integer=function(x) return x end}
mods["gameplay.skill.cooldown"]=dofile("Build/projects/JiuDou/scripts/globals/jiudou/gameplay/skill/cooldown.lua")
for _,e in ipairs({"ISSUED_TARGET_ORDER","ISSUED_POINT_ORDER","ISSUED_ORDER","SPELL_EFFECT","DEATH"}) do
    j["EVENT_UNIT_"..e]=e
end
j.UNIT_STATE_LIFE="hp"
j.UNIT_STATE_MANA="mana"
j.GetUnitState=function(u,k) return u[k] end
j.SetUnitState=function(u,k,value) u[k]=value end
j.GetUnitX=function(u) return u.x end
j.GetUnitY=function() return 0 end
j.GetUnitFlyHeight=function() return 0 end
j.AddLightningEx=function(code,_,x,y,z,tx,ty,tz)
    local arc={code=code,x=x,y=y,z=z,tx=tx,ty=ty,tz=tz,at=steps}
    arcs[#arcs+1]=arc
    return arc
end
j.MoveLightningEx=function(arc,_,_,_,_,tx,ty,tz)
    assert(not arc.destroyed and tz < arc.tz)
    arc.tx,arc.ty,arc.tz=tx,ty,tz
    if tz==34 then arc.landedAt=steps end
end
j.SetLightningColor=function(arc,r,g,b,a)
    arc.initialAlpha=arc.initialAlpha or a
    arc.r,arc.g,arc.b,arc.alpha=r,g,b,a
end
j.DestroyLightning=function(arc)
    assert(not arc.destroyed)
    arc.destroyed=true
end
j.GetHandleId=function(u) return u.id end
j.GetUnitAbilityLevel=function(u,k) return u.abilities[k] or 0 end
j.IsUnitType=function() return false end
j.IsUnitEnemy=function(u) return not u.hero end
j.GetOwningPlayer=function() return 0 end
j.CreateGroup=function() return {} end
j.GroupEnumUnitsInRange=function(g,x,_,r) for _,u in ipairs(world) do if math.abs(u.x-x)<=r then g[#g+1]=u end end end
j.ForGroup=function(g,f) for _,u in ipairs(g) do enum=u; f() end end
j.GetEnumUnit=function() return enum end
j.DestroyGroup=function() end
j.CreateTrigger=function() return {} end
j.TriggerRegisterUnitEvent=function(t,_,e) triggers[e]=t end
j.TriggerAddAction=function(t,f) t.fire=f end
j.GetTriggerUnit=function() return unit end
j.GetIssuedOrderId=function() return orderId end
j.GetOrderTargetUnit=function() return orderUnit end
j.GetSpellAbilityId=function() return spell end
j.GetSpellTargetUnit=function() return spellTarget end
j.GetSpellTargetX=function() return pointX end
j.GetSpellTargetY=function() return 0 end
j.IsUnitPaused=function() return false end
j.IsTerrainPathable=function(x) return wallX and x>=wallX end
j.SetUnitX=function(u,x) u.x=x end
j.SetUnitY=function() end
j.SetUnitFacing=function() end
j.GetUnitMoveSpeed=function(u) return u.speed or 300 end
j.SetUnitMoveSpeed=function(u,speed) u.speed=speed end
j.OrderId=function(s) return s end
j.AddSpecialEffectTarget=function() return 1 end
j.AddSpecialEffect=function(model,x)
    local handle={model=model,x=x}
    local list=model==[[war3mapModel\jd_leigong_aura.mdx]] and auras or storm_handles
    list[#list+1]=handle
    return handle
end
j.DestroyEffect=function(handle)
    if type(handle)=="table" then
        assert(not handle.destroyed)
        handle.destroyed=true
    end
end
j.ConvertUnitState=function(s) return s end
local mod=dofile("Build/projects/JiuDou/scripts/globals/jiudou/gameplay/rogue/skills/trio.lua")
local function enemy(x,kind)
    serial=serial+1
    local u={x=x,id=serial,hp=100000,kind=kind,abilities={}}
    world[#world+1]=u
    return u
end
local function start(key,branch,awake,borrowed)
    world,hits,heals,triggers,delays={},{},{},{},{}
    visuals,storm_handles,arcs,auras,steps={},{},{},{},0
    local u={hero=true,x=0,hp=10000,mana=320,id=1,range=600,cd=12,abilities={},branch=branch,awake=awake,
        build={skills={},common={}}}
    if borrowed then
        for _, code in ipairs(borrowed) do u.abilities[code]=1 end
    else
        for i=1,4 do local a="A0"..key..i;u.abilities[a]=1;u.build.skills[a]={} end
    end
    assert(mod.start({{unit=u,playerId=0,hero={rawcode="H0"..key.."0"}}},borrowed~=nil))
    return u
end
local function attack(u,target)
    callbacks["combat.basic_hit"]({source=u,target=target,amount=10,kind="native",isBasicAttack=true})
end
local function cast(u,ability,target)
    spellTarget,pointX=target,type(target)=="number" and target or nil
    unit,spell=u,ability; triggers.SPELL_EFFECT.fire()
end
local function aim(u,target)
    unit,orderId,orderUnit=u,"attack",target; triggers.ISSUED_TARGET_ORDER.fire()
end
local function advance(n) for _=1,n do steps=steps+1; tick() end end
local function count(origin,target,v)
    local n=0
    for _,hit in ipairs(hits) do if hit.origin=="skill."..origin and (not target or hit.target==target)
        and (not v or hit.amount==v) then n=n+1 end end
    return n
end

local hero=start("Z",nil,false)
local pushed=enemy(240)
local elite_target=enemy(425,"elite")
local marked_neighbor=enemy(455)
local near_caster=enemy(100,"elite")
cast(hero,"A0Z1",420)
advance(10)
assert(count("A0Z1",elite_target,22)==2 and #heals==1 and heals[1]==40)
assert(elite_target.speed==210)
cast(hero,"A0Z3",420)
assert(hero.x==0 and pushed.x==420 and elite_target.x==425)
assert(count("A0Z3",pushed,45)==1 and count("A0Z3",pushed,80)==1)
cast(hero,"A0Z4")
assert(count("A0Z4",near_caster,200)==1)
advance(4); assert(count("A0Z4.proc",elite_target,40)==0)
advance(1); assert(count("A0Z4.proc",elite_target,40)==1 and count("A0Z4.proc",marked_neighbor,40)==1)
advance(12); assert(count("A0Z4.proc",elite_target,40)==2 and count("A0Z4.proc",marked_neighbor,40)==2)
advance(33)
assert(count("A0Z1",elite_target,24)==4 and count("A0Z1",elite_target,22)==4)
assert(count("A0Z1.proc",elite_target,8)>=2)
assert(elite_target.speed==210)
advance(25); assert(elite_target.speed==300)
assert(mod.stop())
hero=start("Z",nil,false)
local wallTarget=enemy(100)
wallX=150
cast(hero,"A0Z3",450)
assert(hero.x==0 and wallTarget.x>=100 and wallTarget.x<wallX)
assert(count("A0Z3",wallTarget,45)==1 and count("A0Z3",wallTarget,80)==0)
wallX=nil
assert(mod.stop())
hero=start("Z",2,true)
local nearby=enemy(8)
hero.build.skills.A0Z1.z_recast=2
cast(hero,"A0Z4");advance(1);assert(hero.cd==10)
advance(19); assert(count("A0Z4.proc",nearby,100)==1)
hero.cd,hero.cooldownReduction=12,20
cast(hero,"A0Z4");advance(1);assert(hero.cd==8)
hero.equipmentBonus=20
hero.build.common.skill_damage_percent=10
local info=mod.preview(hero,"A0Z4",2)
assert(info.damages[1].value==312 and info.area==250 and info.cooldown==10)
hero.abilities.A0Z4=2
cast(hero,"A0Z4");assert(count("A0Z4",nearby,312)==1)
assert(mod.stop())

hero=start("L",1,true)
local boss=enemy(20,"boss");local elite=enemy(30,"elite");local seal=enemy(60)
local fourth=enemy(110);local fifth=enemy(260)
boss.shield=true;aim(hero,seal);advance(40)
assert(#hits==0 and hero.mana==315)
assert(#auras==1 and auras[1].size==2 and auras[1].z==96)
assert(#arcs==3 and arcs[1].code=="CLPB" and arcs[1].z==610 and arcs[1].tz>34)
assert(arcs[1].initialAlpha==1 and arcs[2].initialAlpha==0.78 and arcs[2].z==arcs[1].z)
seal.x=67;advance(2);assert(#hits==0)
advance(1)
assert(arcs[1].landedAt==43 and arcs[1].tx==seal.x and hits[1].at==arcs[1].landedAt)
assert(count("A0L1",seal,100)==1 and count("A0L1",boss)==0 and #arcs==6)
advance(1);assert(count("A0L1.proc")==0)
advance(1);assert(arcs[6].landedAt==45 and count("A0L1.proc",nil,50)==3 and hits[#hits].at==45)
advance(2);assert(count("A0L2")==0)
advance(1);assert(count("A0L2",fifth,40)==1 and arcs[7].code=="AFOD" and arcs[7].r>arcs[7].b)
assert(hero.mana==315 and mod.preview(hero,"A0L1",1).mana_cost==5)
cast(hero,"A0L4");advance(12);assert(count("A0L4",seal,75)==1 and count("A0L4.proc",seal,150)==1)
assert(mod.stop() and auras[1].destroyed)

hero=start("L",1,false)
local basic_target=enemy(350)
attack(hero,basic_target)
assert(#arcs==0 and #hits==0)
advance(1)
hero.x=35
advance(1)
assert(#auras==1 and auras[1].x==35 and auras[1].z==96)
hero.abilities.A0L1=0
advance(1)
assert(auras[1].destroyed)
hero.abilities.A0L1=1
advance(1);assert(#auras==2 and not auras[2].destroyed and mod.stop())

hero=start("L",1,false)
local mana_target=enemy(60)
hero.mana=4;advance(40)
assert(hero.mana==4 and count("A0L1")==0 and count("A0L2")==0 and #visuals==0)
hero.mana=5;mana_target.x=601;advance(40)
assert(hero.mana==5 and count("A0L1")==0 and #auras==1 and not auras[1].destroyed)
mana_target.x=60;local mana_side=enemy(80);advance(40)
assert(hero.mana==0 and #hits==0)
advance(5)
assert(hero.mana==0 and count("A0L1",mana_target)==1 and count("A0L1.proc",mana_side)==1)
advance(3);assert(hero.mana==0 and count("A0L2",mana_side)==1 and mod.stop())

hero=start("L",1,false)
hero.build.skills.A0L2.tail_speed=15
local quick=enemy(55)
local last=enemy(280)
enemy(95);enemy(155)
aim(hero,quick)
advance(44);assert(count("A0L2")==0)
advance(1);assert(count("A0L1.proc")==3 and count("A0L2",last)==1 and mod.stop())

hero=start("L",1,false)
local vanished=enemy(40)
local survivor=enemy(70)
aim(hero,vanished);advance(40)
vanished.hp=0;advance(8)
assert(count("A0L1")==0 and count("A0L1.proc",survivor)==0 and count("A0L2")==0 and mod.stop())

hero=start("L",2,true)
boss=enemy(510,"boss");elite=enemy(50,"elite");hero.x=520
local across=enemy(1005);elite.hp=0
hero.build.skills.A0L1.l_solo=1
advance(40);advance(8)
assert(count("A0L1",boss,150)==1 and count("A0L1.proc",boss,50)==1 and count("A0L3.proc",boss,40)==1)
assert(count("A0L2",boss,40)==1 and count("A0L1",across)==0)
cast(hero,"A0L4");advance(12);assert(count("A0L4.proc",boss,150)==1)
assert(mod.stop())
hero=start("L",1,false)
boss=enemy(40,"boss");local marked=enemy(95,"elite")
aim(hero,boss);cast(hero,"A0L3",marked)
assert(count("A0L3",marked,40)==1)
cast(hero,"A0L4");advance(43)
assert(count("A0L4",marked,75)==3 and count("A0L1",marked,100)==1)
marked.shield=true;cast(hero,"A0L3",marked);cast(hero,"A0L4")
assert(count("A0L4",boss,75)==1 and count("A0L3",marked)==1 and count("A0L3.proc",marked)==1)
marked.shield=false;advance(41)
assert(count("A0L1",boss,100)==1)
assert(mod.stop())

hero=start("L",1,false)
hero.abilities.A0L1=0
hero.build.skills.A0L4.storm_add=3
hero.x=120
local anchor=enemy(740)
local side=enemy(780)
local late=enemy(781)
local spare=enemy(-540)
for _,x in ipairs({130,150,170}) do enemy(x) end
for x=190,204 do enemy(x) end
aim(hero,anchor);cast(hero,"A0L4")
local preview=mod.preview(hero,"A0L4",1)
assert(preview.area==660 and preview.range==0)
assert(#storm_handles==1 and storm_handles[1].x==120 and arcs[1].x==42)
assert(count("A0L4",anchor,75)==1 and count("A0L4.proc",nil,25)==19)
assert(count("A0L4.proc",side)==1 and count("A0L4.proc",late)==0 and count("A0L4.proc",spare)==0)
advance(19);assert(count("A0L4",anchor)==1)
advance(1);assert(count("A0L4",anchor,76)==1 and count("A0L4.proc",nil,25)==38)
hero.x=200;side.x=781;late.x=-530
advance(20);assert(count("A0L4.proc",side)==2 and count("A0L4.proc",late)==1)
advance(20)
local total, timestamps=0,{}
for _,report in ipairs(hits) do
    if report.target==anchor and report.origin=="skill.A0L4" then
        total=total+report.amount
        timestamps[#timestamps+1]=report.at
    end
end
assert(total==303 and table.concat(timestamps,",")=="0,20,40,60")
assert(count("A0L4.proc",nil,25)==76 and count("A0L4.proc",late)==2)
advance(11);assert(not storm_handles[1].destroyed)
advance(1);assert(storm_handles[1].destroyed and mod.stop())

hero=start("L",1,true)
hero.abilities.A0L1=0
boss=enemy(65,"boss");side=enemy(95)
aim(hero,boss);cast(hero,"A0L4")
boss.x=661
advance(20);assert(count("A0L4",boss)==1 and count("A0L4.proc",boss,150)==0)
boss.x=77
advance(20);assert(count("A0L4",boss)==2)
boss.hp=0
advance(20);assert(count("A0L4",boss)==2 and count("A0L4.proc",side,25)==4)
local centered, final={},nil
for _,arc in ipairs(arcs) do
    if arc.code=="CLPB" and arc.initialAlpha==1 then
        assert(arc.x==-78 and arc.r>arc.g and arc.b>arc.g)
        if arc.z==715 then final=arc.at
        else centered[#centered+1]=arc.at end
    end
end
assert(table.concat(centered,",")=="0,20,40" and final==60 and mod.stop())

hero=start("L",1,false)
hero.abilities.A0L1=0
hero.x=-20
cast(hero,"A0L4")
assert(#storm_handles==1 and storm_handles[1].x==-20 and #hits==0)
local entrant=enemy(640)
advance(20)
assert(count("A0L4.proc",entrant,25)==1 and mod.stop())

for _,bonus in ipairs({0,5,10,15}) do
    hero=start("L",1,false)
    hero.abilities.A0L1=0
    hero.build.skills.A0L4.storm_targets=bonus
    local main=enemy(500)
    local others={}
    for i=1,36 do others[i]=enemy(i*11) end
    aim(hero,main);cast(hero,"A0L4")
    local cap=20+bonus
    assert(#hits==cap and count("A0L4",main,75)==1 and count("A0L4.proc",nil,25)==cap-1)
    assert(count("A0L4.proc",others[cap-1],25)==1 and count("A0L4.proc",others[cap])==0)
    assert(mod.preview(hero,"A0L4",1).description:find(tostring(cap),1,true))
    others[1].x=530  -- 序列中的第一批伤害后改变单位位置，下一批落雷仍应使用命中坐标。
    others[8].x=531
    advance(7)
    local points={}
    for _,arc in ipairs(arcs) do
        if arc.z==430 then
            assert(arc.landedAt<=7)
            points[arc.tx]=(points[arc.tx] or 0)+1
        end
    end
    local impact_count=0
    for _,layers in pairs(points) do assert(layers==2); impact_count=impact_count+1 end
    assert(impact_count==cap and points[500] and points[11] and points[88] and not points[531])
    main.x=661
    advance(13)
    assert(#hits==cap*2 and count("A0L4",main)==1 and count("A0L4.proc",nil,25)==cap*2-1)
    main.x=500;main.hp=0
    advance(20);assert(#hits==cap*3 and count("A0L4",main)==1)
    assert(mod.stop())
end

hero=start("L",1,false)
hero.abilities.A0L1=0
anchor=enemy(65)
for i=1,18 do enemy(i*14) end
aim(hero,anchor)
cast(hero,"A0L4")
local initial_visual_count=#visuals
hero.x=1010
advance(4)
assert(#visuals==initial_visual_count and storm_handles[1].destroyed)
hero.x=0
cast(hero,"A0L4");advance(5);cast(hero,"A0L4")
assert(storm_handles[2].destroyed and not storm_handles[3].destroyed)
advance(15);assert(count("A0L4",anchor)==3)
hero.x=1010
advance(1);assert(storm_handles[3].destroyed)
hero.x=0
advance(50);assert(count("A0L4",anchor)==3)
cast(hero,"A0L4");unit=hero;hero.hp=0;triggers.DEATH.fire()
assert(storm_handles[4].destroyed)
hero.hp=1000;advance(60);assert(count("A0L4",anchor)==4)
cast(hero,"A0L4");assert(mod.stop() and storm_handles[5].destroyed)

hero=start("C",1,true)
boss=enemy(70,"boss");nearby=enemy(120,"normal")
for _=1,3 do attack(hero,boss) end
assert(count("A0C1",boss,195)==1 and count("A0C4")==0)
hero.cd=8;hero.build.skills.A0C4.siege_cd=2
cast(hero,"A0C4",boss);advance(1)
assert(count("A0C4",boss,200)==1 and hero.cd==6)
attack(hero,boss);attack(hero,nearby);attack(hero,boss)
assert(count("A0C2",nil,18)==2 and count("A0C1",boss,115)==1 and count("A0C4")==1)
advance(12);assert(count("A0C4.proc",boss,75)==1)
attack(hero,nearby);cast(hero,"A0C3",boss);attack(hero,boss)
assert(count("A0C3",boss,60)==1 and count("A0C1",boss,195)==2 and count("A0C4")==1)
boss.shield=true;cast(hero,"A0C4",boss);assert(count("A0C4")==1)
assert(mod.stop())
hero=start("C",2,false)
nearby=enemy(50);boss=enemy(100,"boss")
hero.abilities.A0C2=0
nearby.hp=5;attack(hero,nearby);nearby.hp=0;attack(hero,boss)
assert(count("A0C2",boss,30)==1)
hero.build.skills.A0C1.c_range=75;advance(5);assert(hero.range==675)
assert(mod.stop() and hero.range==600)
hero=start("M",0,false,{"A0C1","A0C2","A0Z3","A0L4"})
boss=enemy(160,"boss")
for _=1,3 do attack(hero,boss) end
assert(count("A0C1",boss,115)==1)
cast(hero,"A0Z3",300)
advance(1)
assert(hero.x==0 and boss.x==160 and count("A0Z3",boss,45)==1)
hero.abilities.A0Z3=0
callbacks["skill.copy_switched"]({hero=hero,from="A0Z3",to="A0M3"})
local stopped=hero.x
advance(3)
assert(hero.x==stopped and count("A0Z3",boss,80)==0)
cast(hero,"A0L4")
assert(count("A0L4",boss,75)==1 and not storm_handles[1].destroyed)
hero.abilities.A0L4=0
callbacks["skill.copy_switched"]({hero=hero,from="A0L4",to="A0M4"})
advance(80)
assert(count("A0L4",boss)==1 and storm_handles[1].destroyed and mod.stop())
print("three hero skill scenarios passed")
