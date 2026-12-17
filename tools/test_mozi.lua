-- 在项目 Lua 解释器中驱动正式施法事件，模拟两个区域、目标、原生 CD/蓝耗和可回收的句柄。
local root="Build/projects/JiuDou/scripts/globals/"
local j={}
J={Common=j}
dofile(root.."jiudou/core/00_namespace.lua")
dofile(root.."jiudou/gameplay/hero/attribute/native_projector.lua")
local id=JiuDou.gameplay.hero.attribute.native_projector.rawcode_to_integer
local hero={x=0,y=0,alive=true,id=1}
local enemy={x=350,y=0,alive=true,id=2}
local other={x=900,y=0,alive=true,id=3}
local shielded={x=340,y=0,alive=true,id=4,shield=true}
local units={enemy,other,shielded}
local reports,cards,models,native={},{},{},{}
local route,awake,registered,timer,cleanup,aim,enum=1,false
local blocked=false
local listeners={}
j.GetUnitX=function(u) return u.x end
j.GetUnitY=function(u) return u.y end
j.GetHandleId=function(u) return u.id end
j.GetUnitFacing=function() return 0 end
j.GetUnitAbilityLevel=function(u) return u==hero and 1 or 0 end
j.GetOwningPlayer=function() return 0 end
j.IsUnitEnemy=function(u) return u~=hero end
j.GetTriggerUnit=function() return hero end
j.GetSpellAbilityId=function() return aim.id end
j.GetSpellTargetX=function() return aim.x end
j.GetSpellTargetY=function() return aim.y end
j.IsTerrainPathable=function() return blocked end
j.CreateGroup=function() return {} end
j.GroupEnumUnitsInRange=function(g,x,y,r)
    for _,u in ipairs(units) do if (u.x-x)^2+(u.y-y)^2<=r*r then g[#g+1]=u end end
end
j.ForGroup=function(g,fn) for _,u in ipairs(g) do enum=u; fn() end end
j.GetEnumUnit=function() return enum end
j.DestroyGroup=function() end
j.AddLightning=function() return {} end
j.DestroyLightning=function() end
j.SetLightningColor=function() end
j.CreateUnit=function() return {} end
j.IssueTargetOrder=function() end
j.RemoveUnit=function() end
j.AddSpecialEffect=function(_,x,y)
    local h={x=x,y=y}; models[#models+1]=h; return h
end
j.DestroyEffect=function(h) assert(not h.dead); h.dead=true end
j.CreateTrigger=function() return {} end
j.TriggerRegisterPlayerUnitEvent=function() end
j.TriggerAddAction=function(_,cb) registered=cb end
japi={YD_GetUnitAbility=function(_,raw) return raw end}
local function set(h,_,field,value) native[h..":"..field]=value end
japi.YD_SetAbilityDataReal,japi.YD_SetAbilityDataInteger=set,set
JiuDou.core.lifecycle={
    acquire=function(_,cb) cleanup=cb;return {own=function() end} end,
    release=function() cleanup();return true end,
}
JiuDou.core.events={on=function(key,callback) listeners[key]=callback;return key end,off=function() end}
JiuDou.core.resource={trigger=function(_,t) return t end}
JiuDou.core.timer={every=function(_,fn) timer=fn end}
JiuDou.platform.effect={set_size=function() end}
JiuDou.publish("gameplay.rogue.main",{
    get_skill_value=function(_,code,key) return cards[code..key] or 0 end,
    get_common_value=function() return 0 end,
})
JiuDou.publish("gameplay.combat.skill_damage",{calculate=function(_,_,v) return v*10 end})
JiuDou.publish("gameplay.combat.damage",{deal=function(_,u,n,_,o)
    reports[#reports+1]={u=u,n=math.floor(n),o=o}
    listeners["combat.damage"]({source=hero,target=u,kind="native",amount=u.immune and 0 or n,origin=o})
    return true
end})
local scales={A0M1=10,A0M2=6,A0M3=11,A0M4=13}
JiuDou.publish("gameplay.rogue.config",{get_skill_runtime=function(_,code)
    return {damageMultiplierTenth={scales[code]}}
end})
JiuDou.publish("gameplay.evolution.main",{branch=function() return route end,awakened=function() return awake end})
JiuDou.publish("gameplay.adventure.field",{alive=function(u) return u.alive end,effect=function() end})
JiuDou.publish("gameplay.adventure.disaster",{shielded=function(u) return u.shield end})
JiuDou.publish("gameplay.monster.config",{BLOCKS={
    {region={minX=-800,maxX=1200,minY=-1000,maxY=1000}},
    {region={minX=1300,maxX=2200,minY=-1000,maxY=1000}},
}})
local mozi=dofile(root.."jiudou/gameplay/rogue/skills/mozi.lua")
local function start()
    assert(mozi.start({{unit=hero,hero={rawcode="H0M0"}}}))
end
local function cast(n,x,y)
    reports={};aim={id=id("A0M"..n),x=x,y=y};registered()
    for _,r in ipairs(reports) do assert(r.u~=shielded,"护盾目标参与技能命中") end
end
local function count(u,origin,amount)
    local n=0
    for _,r in ipairs(reports) do
        if r.u==u and r.o==origin and (not amount or r.n==amount) then n=n+1 end
    end
    return n
end
local function ticks(n) for _=1,n do timer() end end
local function live()
    local n=0;for _,model in ipairs(models) do if not model.dead then n=n+1 end end;return n
end
start()
local original_aim=mozi.r_aim(hero,350,0)
assert(#original_aim==1 and original_aim[1].x==hero.x and original_aim[1].radius==54)
cast(4,350,0);assert(count(enemy,"skill.A0M4")==1,"无枢时应由本体单射")
cast(2,100,0);cast(4,350,0);assert(count(enemy,"skill.A0M4")==1,"单枢单射")
cast(2,560,0);assert(live()==2)
local hub_aim=mozi.r_aim(hero,350,0)
assert(#hub_aim==2 and hub_aim[1].x==100 and hub_aim[2].x==560 and hub_aim[2].toX==350)
assert(#mozi.r_aim(hero,1400,0)==0)
ticks(21);assert(count(enemy,"skill.A0M2",60)==1,"连廊应穿过目标")
cast(1,100,0);assert(count(other,"skill.A0M1")==1 and count(enemy,"skill.A0M1")==0,"墨矢从远枢继续")
blocked=true;cast(2,200,0);assert(live()==2 and not models[1].dead,"不可走落点替换了旧枢");blocked=false
cards.A0M1mo_wire_side=1
cast(3,370,0);assert(count(enemy,"skill.A0M3")==1 and count(enemy,"skill.A0M2",30)==0,"距离小于300不得通电")
cast(3,455,0);assert(count(enemy,"skill.A0M2",30)==1,"校尺侧门半伤脉冲")
cast(2,620,0);assert(models[1].dead and live()==2,"第三枢应替换最老一座")
cast(2,100,0);cast(2,500,0)
local crowd={}
for i=1,20 do
    local u={x=140+((i-1)%5)*65,y=-45+math.floor((i-1)/5)*30,alive=true,id=100+i}
    crowd[#crowd+1]=u
    units[#units+1]=u
end
reports={}
ticks(21)
for _,u in ipairs(crowd) do assert(count(u,"skill.A0M2",60)==1,"单次廊道应各命中一只小怪一次") end
units={enemy,other,shielded}
hero.x=1400; ticks(1);assert(live()==0,"跨区应销毁机枢")
mozi.stop()

hero.x=0;route=2;start();cards.A0M4beam_cd=2
cards.A0M1mo_focus_mana=30;cards.A0M2hub_power=20
cast(2,100,0);cast(2,480,0);cast(3,315,0);ticks(1)
assert(native[id("A0M4")..":104"]==8,"合枢后下一次R应即时减蓝")
cast(4,350,0)
assert(count(enemy,"skill.A0M4",130)==1 and count(enemy,"skill.A0M4",156)==1,"合枢双束与单次双矩奖励")
ticks(1);assert(native[id("A0M3")..":105"]==4 and native[id("A0M4")..":104"]==12)
cast(1,100,0);assert(count(enemy,"skill.A0M1",100)==1,"中继箭不能吃校准")
cast(2,-300,300);cast(2,-320,320) -- 排除路径上的近枢，令墨矢直击校准目标。
cast(1,350,0);assert(count(enemy,"skill.A0M1",150)==1,"碰撞直击消费双束校准")
cast(1,350,0);assert(count(enemy,"skill.A0M1",100)==1,"校准只消耗一次")
enemy.immune=true;cast(4,350,0);enemy.immune=false
cast(1,350,0);assert(count(enemy,"skill.A0M1",100)==1,"免伤未回执不得校准")
assert(mozi.preview(hero,"A0M3",1).range==600)
awake=true;cast(2,40,0);cast(2,140,0);cast(3,150,0)
assert(count(enemy,"skill.A0M3.echo",50)==1,"觉醒补矢命中一次，不再中继")
hero.alive=false;ticks(1);assert(live()==0,"死亡应清枢");mozi.stop()
print("Mozi OK: manual placement, relay, move, pulse, double beam, cards, cooldown, mana, region and death")
