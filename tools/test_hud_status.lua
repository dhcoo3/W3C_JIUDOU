-- 从仓库根目录运行。真实装备调度和计时，物品栏、击杀、计时回调由测试控制。
local root="Build/projects/JiuDou/scripts/globals/"
local function loadgame(name) return dofile(root.."jiudou/gameplay/"..name..".lua") end
local hero,other={},{}
local function noop() end
local interval,death
J={Common={
    UnitItemInSlot=function(u,i) return u[i] or 0 end,
    GetWidgetLife=function() return 100 end,
    GetKillingUnit=function() return hero end,GetDyingUnit=function() return other end,
    CreateTrigger=function() return {} end,Player=function(i) return i end,
    TriggerRegisterPlayerUnitEvent=noop,TriggerAddAction=function(_,fn) death=fn end,
}}
dofile(root.."jiudou/core/00_namespace.lua")
for _,c in ipairs({"items","abilities","equipment","buffs"}) do dofile(root.."config/"..c..".lua") end
local core,publish=JiuDou.core,JiuDou.publish
core.lifecycle={acquire=function() return {own=noop} end}
core.resource={trigger=noop}
core.events={on=noop}
core.timer={every=function(t,fn) assert(t==0.25) interval=fn end}
local rolls,heals=0,0
publish("gameplay.equipment.generator",{roll_percent=function() rolls=rolls+1 return true end})
publish("gameplay.combat.recovery",{apply_percent=function() heals=heals+1 end})
local store=loadgame("equipment/instance")
local auto=loadgame("equipment/auto_skill")
loadgame("equipment/passive")
local catalog=loadgame("adventure/catalog")
local hud=loadgame("hud/status")
local function view(code,buffs)
    local rows=hud.snapshot(hero,code or "H0N0",buffs or {},function(i,err) error(i..": "..err) end)
    local byKey={}
    for i,row in ipairs(rows) do
        assert(not byKey[row.key] and row.art and row.art~="")
        assert(i==1 or rows[i-1].priority<=row.priority)
        byKey[row.key]=row
    end
    return byKey,#rows
end
local function equip(slot,uid,skill,passives)
    local eq=store.create({uid=uid,rawcode="I0W3",level=3,templateId="WEAPON_3",
        autoSkillId=skill,passiveSkillIds=passives})
    hero[slot]={}
    store.bind_item(hero[slot],eq)
    return eq
end
store.register_hero(0,hero)
assert(auto.start({{unit=hero}}))
equip(0,1,"AUTO_RECOVERY",{"PASSIVE_REGEN"})
interval()
local first=view()
assert(first["auto:1"].cooldown==10 and first["passive:1:PASSIVE_REGEN"].cooldown==6)
equip(1,2,"AUTO_RECOVERY",{"PASSIVE_REGEN"})
equip(2,3,"AUTO_EXECUTION",{"PASSIVE_KILL_HEAL"})
equip(3,4,"AUTO_EXECUTION",{"PASSIVE_KILL_HEAL"})
interval()
death()
assert(heals==6)
local before,slots=rolls,store.get_hero_state(hero).slots
local items,n=view()
assert(n==6 and items["auto:1"].cooldown==9.75 and items["auto:2"].cooldown==10)
local shared=items["auto:AUTO_EXECUTION"]
assert(shared.cooldown==4 and shared.source:find("3 格") and shared.source:find("4 格"))
assert(items["passive:PASSIVE_KILL_HEAL"].cooldown==1)
assert(#hud.snapshot(other,"H0N0",{})==0)
hero[0],hero[2]=nil,nil
assert(not view()["auto:1"] and not view()["auto:AUTO_EXECUTION"].source:find("3 格"))
assert(rolls==before and store.get_hero_state(hero).slots==slots)
for i=1,16 do interval() end
assert(view()["auto:AUTO_EXECUTION"].cooldown==0)
for i=0,5 do hero[i]=nil end
local counts={0,0}
local hidden=0
for index,map in ipairs({JiuDou.config.equipment.autoSkills,JiuDou.config.equipment.passives}) do
    for id,row in pairs(map) do
        local eq=equip(0,55,index==1 and id or nil,index==2 and {id} or {})
        local data=hud.snapshot(hero,"H0N0",{})
        if row.eventType=="none" then
            assert(#data==0,id)
            hidden=hidden+1
        else
            assert(#data==1 and data[1].name==row.name and data[1].art==JiuDou.config.items[eq.rawcode].Art)
            counts[index]=counts[index]+1
        end
    end
end
assert(counts[1]==4 and counts[2]==3 and hidden==5)
equip(0,56,"AUTO_RECOVERY",{"PASSIVE_ATTACK","PASSIVE_REGEN"})
local mixed,mixedCount=view()
assert(mixedCount==2 and mixed["auto:56"] and mixed["passive:56:PASSIVE_REGEN"])
hero[0]=nil
local p={hits=7,combo=2,kills=17,buffs={},tally={thorn=3,crystal=1},collected={},bonds={},nextReflect=11.7}
local clock, streakDeadline, streak = 10, 0, nil
publish("gameplay.adventure.main",{hud_status=function(u)
    if u~=hero then return end
    if clock<streakDeadline then return p,clock,streak,streakDeadline-clock end
    return p,clock
end})
for i=1,36 do p.collected[i]=true end
local visible={}
local function checkRelics(expected)
    local rows,n=view()
    assert(n==expected,n)
    for id in ipairs(catalog.items) do
        assert((rows["relic:"..id]~=nil)==(visible[id]==true),id)
    end
    return rows
end
for _,id in ipairs({1,2,3,4,5,6,19,20,23,25,30,31,32,33,34}) do visible[id]=true end
assert(checkRelics(15)["relic:33"].limit==8)
p.bonds[14],p.bonds[17],p.bonds[22],p.bonds[28]=true,true,true,true
checkRelics(15)
p.bonds[5]=true
visible[9]=true
assert(checkRelics(16)["relic:9"].ready==false)
for i=1,28 do p.bonds[i]=true end
for _,id in ipairs({7,11,13,15,17,18,29}) do visible[id]=true end
assert(checkRelics(23)["relic:15"].ready==false)
streakDeadline = 15
streak = {title="横扫九域", attackSpeed=150}
p.charged,p.mountain,p.frostReady=true,true,true
local r,total=view()
assert(total==24 and r["adventure.fury"].duration==5)
assert(r["adventure.fury"].name=="横扫九域" and r["adventure.fury"].description=="攻击速度 +150%")
for id in pairs(visible) do
    local row=assert(r["relic:"..id])
    assert(row.art:find(string.format("relic-%02d.blp",id),1,true))
    for _,k in ipairs(catalog.related[id]) do assert(row.description:find(catalog.bonds[k][1],1,true)) end
end
assert(r["relic:33"].limit==5 and r["relic:33"].progress==3)
assert(r["relic:23"].limit==4 and r["relic:30"].limit==3)
assert(r["relic:1"].progress==3 and r["relic:5"].progress==7)
assert(r["relic:9"].ready and r["relic:17"].ready and r["relic:15"].ready)
assert(math.abs(r["relic:6"].cooldown-1.7)<0.001)
clock=19
assert(not view()["adventure.fury"] and view()["relic:6"].cooldown==0)
p.collected={}
for _,pair in ipairs({{"arthas","H0E0","B0E3"},{"wukong","H0W0","B0W1"}}) do
    publish("gameplay.rogue.skills."..pair[1],{stack_view=function() return 5,5,2.1,15 end})
    local by,num=view(pair[2],{{code=pair[3],art="backup"}})
    local effect=by[pair[3]]
    assert(num==1 and effect.ready and effect.duration==2.1 and effect.stacks==5)
    if pair[1]=="wukong" then
        assert(effect.procChance==15 and effect.readyText=="战意已满")
    else
        assert(effect.procChance==nil and effect.readyText==nil)
    end
end
publish("gameplay.rogue.skills.hero_damage",{hud_status=function() return 4,15,10,10,true,5 end,
    can_mitigate=function() return true end,remaining_proc_cooldown=function() return 0 end})
local bull=view("H0B0")
assert(bull.charge.ready and bull.heavy.ready and bull.B0B1.duration==4 and bull.B0B2)
print("PASS 5 static gear passives hidden, 7 gear triggers, 36 relics (15 base + 8 combo indicators), timed buffs and hero indicators")
