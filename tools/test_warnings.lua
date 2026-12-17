-- 用实际的预警调度和命中计算检查冲锋轮廓、圆环边界、反制与取消。
local root="Build/projects/JiuDou/scripts/globals/jiudou/"
local function noop() end
local active, hits, angles = 0,0,0
local tags, serial, wave, last, viewer = 0, 0, {}, nil, 0
local messages, failAt = {}, nil
local j={UNIT_STATE_LIFE="life",UNIT_STATE_MAX_LIFE="max",
    GetUnitX=function(u)return u.x end, GetUnitY=function(u)return u.y end,
    GetUnitState=function(u,k)return u[k] end,
    GetLocalPlayer=function() return viewer end, GetPlayerId=function(id) return id end,
    DisplayTimedTextToPlayer=function(_,_,_,_,text) messages[#messages+1]=text end,
    SetUnitInvulnerable=function(u,on) u.shield=on end,
    Player=function(id) return id end, GetHandleId=function(u) return u.id end,
    PauseUnit=function(u,on) u.paused=on end, SetUnitScale=noop,
    SetUnitVertexColor=function(u,r,g,b) u.tint={r,g,b} end,
    IssuePointOrder=function(u,order) assert(order=="attack") wave[#wave+1]=u end,
    RemoveUnit=function(u) assert(not u.removed) u.life=0 u.removed=true end,
    CreateTextTag=function() tags=tags+1 return {} end,
    SetTextTagText=function(tag,text) tag.text=text end,
    SetTextTagPosUnit=noop, SetTextTagPos=noop,
    DestroyTextTag=function(tag) assert(not tag.dead) tag.dead=true tags=tags-1 end}
function j.CreateUnit(_,_,x,y)
    serial=serial+1
    if serial==failAt then return 0 end
    return {id=serial,x=x,y=y,life=100,max=100}
end
function j.AddSpecialEffect(model,x,y)
    assert(model and x and y)
    last=model
    active=active+1
    return {model=model,x=x,y=y}
end
function j.AddSpecialEffectTarget(model,unit)
    return j.AddSpecialEffect(model,unit.x,unit.y)
end
function j.DestroyEffect(fx)
    assert(not fx.dead)
    fx.dead=true
    active=active-1
end
J={Common=j,Japi={EXEffectMatRotateZ=function(fx,deg) fx.angle=deg angles=angles+1 end}}
dofile(root.."core/00_namespace.lua")
dofile(root.."platform/effect.lua")
JiuDou.publish("gameplay.combat.damage",{deal=function(_,_,amount) hits=hits+amount end,register_target=noop})
local affixes=dofile(root.."../config/boss_affixes.lua").affixes
dofile(root.."../config/units.lua")
local ordered={}
for i=1,9 do ordered[i]=affixes["B"..i] end
JiuDou.publish("gameplay.monster.config",{
    BOSS_AFFIXES=ordered,
    get_variant_rawcode=function(rawcode) return rawcode end,
    create_variant_unit=function(owner, rawcode, x, y, facing)
        local a,b,c,d=rawcode:byte(1,4)
        return j.CreateUnit(owner,((a*256+b)*256+c)*256+d,x,y,facing)
    end,
    get_tier_units=function() return {normalMeleeRawcode="n000"} end,
})
local field=dofile(root.."gameplay/adventure/field.lua")
local disaster=dofile(root.."gameplay/adventure/disaster.lua")
local hero={x=0,y=0,life=100,max=100}
local function tick(g,t)
    g.now=t
    field.set_time(t)
    disaster.tick(g)
    field.cleanup(t)
end
local function scenario(id)
    hero.x,hero.y,hits,messages,wave=0,0,0,{},{}
    local boss={id=id,unit={x=0,y=-500,life=100,max=100},nextCast=0,marks={}}
    local remote={id=1,hero={x=9000,y=9000,life=100,max=100},powers={}}
    return {now=0,tier=1,players={{id=0,hero=hero,powers={}}, remote},bosses={[id]=boss},zones={}}
end
local function cast(id)
    local g=scenario(id)
    tick(g,0)
    return g
end
local g=cast(1)
assert(active==6 and angles==6)
assert(#messages==1 and messages[1]:find("向左或右躲"))
for i,marker in ipairs(g.zones[1].markers) do
    local m=marker.handle
    assert(m.angle==90 and m.model==field.fx.warningArrow and m.x==0 and m.y==(i-4)*175)
end
tick(g,1.5)
assert(hits==0 and active==6)
hero.x=145
tick(g,1.75)
assert(hits==12 and active==0)
g=cast(1)
hero.x=146
tick(g,1.75)
assert(hits==0 and active==0)
g=cast(2)
hero.x=260
tick(g,1.75)
assert(hits==5 and active==1)
hero.x=261
tick(g,2.75)
tick(g,3.75)
assert(hits==5 and active==0)
g=cast(8)
g.counter=true
tick(g,1.75)
assert(hits==0 and not g.counter and active==0)
g=cast(1)
disaster.remove(g,1)
assert(#g.zones==0 and active==0)
g=cast(2)
g.bosses[2].unit.life=0
tick(g,0.25)
field.cleanup(math.huge)
assert(active==0 and #g.zones==0)
print("Warning markers: rotation, boundary, timing, dispel, death and cleanup OK")

local function finish(game,id)
    disaster.remove(game,id)
    field.cleanup(math.huge)
    assert(tags==0 and active==0 and field.counts()==0 and #game.zones==0,"leak after boss "..id)
end

-- 所有登场标签应在施法前撤回，夺取不再重复发全屏消息。
for id=1,9 do
    g=scenario(id)
    local boss=g.bosses[id]
    local hint=disaster.preview(id,id<9 and "奖励" or nil)
    assert(hint:find(ordered[id].name,1,true) and hint:find(id<9 and "奖励" or "反制"))
    boss.nextCast=4
    disaster.arrive(g,boss)
    assert(tags==1 and boss.label.text and #messages==0)
    tick(g,3)
    assert(tags==0)
    disaster.victory(g,boss)
    assert(#messages==0)
    finish(g,id)
end
viewer=1
g=cast(1)
assert(#messages==0 and active==6, "远处玩家不显示近战警告，同步区域仍须创建")
viewer=0
finish(g,1)
g=scenario(1)
g.bosses[1].unit.x=-500
tick(g,0)
assert(messages[1]:find("左上或右下"))
finish(g,1)

for _,case in ipairs({{2,"熔岩",field.fx.fire,5,3},{7,"落锤",field.fx.bossBolt,18,1},{8,"霜袭",field.fx.bossRime,5,3}}) do
    local id,name,model,amount,count=table.unpack(case)
    g=cast(id)
    local zone=g.zones[1]
    assert(zone.label.text:find(name) and zone.label.text:find("1.75",1,true))
    for pulse=1,count do
        tick(g,0.75+pulse)
        assert(hits==amount*pulse and last==model)
        assert(tags==(pulse<count and 1 or 0))
    end
    finish(g,id)
end
for _,id in ipairs({3,6}) do
    g=cast(id)
    local mark=g.bosses[id].marks[1]
    assert(mark.unit.paused and mark.label.text:find("6秒"))
    assert(mark.unit.tint[3]==(id==3 and 45 or 255))
    tick(g,5)
    assert(mark.label.text:find("1秒"))
    mark.unit.life=0
    tick(g,5.25)
    assert(tags==0 and mark.removed)
    tick(g,6)
    assert(#wave==0)
    finish(g,id)
    g=cast(id)
    tick(g,6)
    assert(#wave==(id==3 and 3 or 2) and tags==0)
    finish(g,id)
end
g=cast(4)
assert(g.bosses[4].unit.shield and active==1)
tick(g,2)
assert(g.bosses[4].label.text:find("1秒"))
tick(g,3)
assert(not g.bosses[4].unit.shield and active==0 and tags==0)
finish(g,4)
g=cast(5)
assert(#wave==3 and wave[1].x>0 and wave[1].y>g.bosses[5].unit.y)
finish(g,5)

-- 一次反制只消除一处危险区，不能吞掉第二轮霜袭。
g=cast(9)
assert(#g.zones==2 and active==7 and tags==2)
assert(g.zones[1].label.text:find("1. 冲锋 1.75秒",1,true))
assert(g.zones[2].label.text:find("2. 霜袭 3秒",1,true))
assert(messages[1]:find("向左躲") and messages[1]:find("霜圈"))
g.counter=true
tick(g,1.75)
assert(not g.counter and #g.zones==1 and active==1 and hits==0)
for t=3,5 do tick(g,t) end
assert(hits==15 and tags==0)
finish(g,9)

local function seals()
    local game=scenario(9)
    local boss=game.bosses[9]
    boss.unit.life,boss.nextCast=50,math.huge
    tick(game,0)
    return game,boss
end
local boss
g,boss=seals()
assert(boss.unit.shield and #boss.marks==2 and tags==2)
boss.marks[1].unit.life=0
tick(g,1)
assert(tags==1 and boss.marks[2].label.text:find("仅剩右封印"))
boss.marks[2].unit.life=0
tick(g,2)
assert(not boss.unit.shield and g.players[1].counter and g.players[2].counter)
assert(active==0 and tags==0)
g.players[1].counter=false
tick(g,3)
assert(not g.players[1].counter)
finish(g,9)
g,boss=seals()
boss.marks[2].unit.life=0
tick(g,11)
assert(boss.marks[1].label.text:find("仅剩左封印"))
tick(g,12)
assert(not boss.unit.shield and not g.players[1].counter and tags==0)
finish(g,9)
failAt=serial+2
g,boss=seals()
assert(not boss.unit.shield and #boss.marks==0 and field.counts()==0)
finish(g,9)
g,boss=seals()
finish(g,9)
g=scenario(9)
g.bosses[2]={unit={life=100}}
disaster.victory(g,g.bosses[9])
assert(messages[1]:find("2 区") and #messages==1)
finish(g,9)
print("PASS: 9 arrivals, directional and local cues, marks, shield windows, two seals and failed spawn")

g=scenario(9)
g.bosses[9].phase,g.bosses[9].enraged=3,true
tick(g,0)
for index,spec in ipairs({{1.75,"熔岩"},{2.25,"熔岩"},{3.25,"落锤"}}) do
    local zone=g.zones[index]
    assert(zone.sequence==index and zone.due==spec[1])
    assert(zone.markers[1].handle.model==field.fx.warningRing)
    assert(zone.label.text:find(index..". "..spec[2],1,true))
end
finish(g,9)

-- 轮廓模型的中心、缩放和转向由真实渲染入口计算。还原线段端点检查边界。
japi={Z=function() return 0 end}
J.Japi.EXEffectMatScale=function(fx,x) fx.length=x*128-4 end
J.Japi.EXEffectMatRotateY=function(fx,angle) fx.pitch=angle end
J.Japi.DzSetEffectPos=function(fx,x,y,z) fx.x,fx.y,fx.z=x,y,z end
local function edges(markers, visit)
    for _, marker in ipairs(markers) do
        local m=marker.handle
        assert(m.model=="war3mapModel\\jdv_warning_edge.mdx" and m.z==12)
        local angle=math.rad(m.angle)
        local dx,dy=m.length*math.cos(angle)/2,m.length*math.sin(angle)/2
        visit(m.x-dx,m.y-dy)
        visit(m.x+dx,m.y+dy)
    end
end
local function extrema(value,limit) return math.abs(value-limit)<0.0001 end
g=cast(1)
local line=g.zones[1]
assert(#line.markers>6)
local front,back=false,false
edges(line.markers,function(x,y)
    local nearest=math.huge
    for _,point in ipairs(line.points) do
        nearest=math.min(nearest,math.sqrt((point[1]-x)^2+(point[2]-y)^2))
    end
    assert(extrema(nearest,line.radius),"outline endpoint off the union boundary")
    front=front or extrema(y,350+145)
    back=back or extrema(y,-525-145)
end)
assert(front and back)
g.counter=true
tick(g,1.75)
assert(active==0 and #g.zones==0)
finish(g,1)
field.set_time(0)
local fan=assert(field.sector_outline(0,0,math.pi/2,math.pi/4,650,1.5))
local left,right,tip=false,false,false
edges(fan,function(x,y)
    assert(y>=-0.0001 and y+0.0001>=math.abs(x))
    assert(extrema(math.sqrt(x*x+y*y),650) or extrema(math.abs(x),y))
    left=left or x<0 and extrema(-x,y)
    right=right or x>0 and extrema(x,y)
    tip=tip or extrema(y,650)
end)
assert(left and right and tip)
field.cleanup(1.49)
assert(active==#fan)
field.cleanup(1.5)
assert(active==0)
japi.Z=function(x,y) return x/10+y/5 end
field.set_time(0)
fan=assert(field.sector_outline(0,0,0,math.pi/4,650,1.5))
local slope=fan[1].handle
assert(slope.pitch and extrema(slope.z,japi.Z(slope.x,slope.y)+12))
field.cleanup(math.huge)
assert(active==0)
print("PASS: union boundary, fan sides and arc, terrain pitch, ordered combos and marker cleanup")

dofile(root.."gameplay/adventure/forest.lua")
for session=1,2 do
    field.set_time(0)
    JiuDou.gameplay.adventure.forest.dress(field)
    assert(active==62 and field.counts()==0)
    field.cleanup(1800)
    assert(active==62)
    field.cleanup(math.huge)
    assert(active==0)
end
print("PASS: two forest sessions, 62 non-unit decorations, clean shutdown")
