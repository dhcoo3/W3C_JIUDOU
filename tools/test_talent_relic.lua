-- Offline test of the card pools, elite drops, local tracking and synchronized equip requests.
local root = "Build/projects/JiuDou/scripts/globals/"
local function loadgame(name) return dofile(root.."jiudou/gameplay/"..name..".lua") end
local function noop() end
local function identity(v) return v end
local marks, labels, hero, enemy = 0, 0, {x=0,y=0}, {x=300,y=50,owner=12}
local j = {GetUnitX=function(u) return u.x end, GetUnitY=function(u) return u.y end,
    Player=identity,GetPlayerId=identity,GetOwningPlayer=function(u) return u.owner end,
    GetLocalPlayer=function() return 0 end,
    PLAYER_SLOT_STATE_PLAYING=1,GetPlayerSlotState=function(id) return id==9 and 0 or 1 end,
    CreateItem=function(typeId,x,y)
        marks=marks+1
        return {code=string.pack(">I4",typeId),x=x,y=y}
    end,
    SetItemInvulnerable=function(i,b) assert(b) end,GetItemX=function(i) return i.x end,GetItemY=function(i) return i.y end,
    RemoveItem=function(i) assert(not i.gone) i.gone=true marks=marks-1 end,
    CreateTextTag=function() labels=labels+1 return {} end,SetTextTagText=noop,SetTextTagPos=noop,
    SetTextTagVisibility=function(label,visible) assert(visible) label.public=true end,
    DestroyTextTag=function(label) assert(label.public and not label.gone) label.gone=true labels=labels-1 end,
    PingMinimap=function() error("relic tracker must not ping") end,
    PingMinimapEx=function() error("relic tracker must not ping") end}
J = {Common=j}
dofile(root.."jiudou/core/00_namespace.lua")
dofile(root.."jiudou/core/40_random.lua")
dofile(root.."config/roguelike.lua")
local talents, config, pool = loadgame("rogue/talents"), loadgame("rogue/config"), loadgame("rogue/pool")
local sources = {}
JiuDou.publish("gameplay.hero.stats", {
    set_source=function(_,key,value) sources[key]=value end,
    clear_source=function(_,key) sources[key]=nil end,
})
local attributes = loadgame("rogue/attribute")
local count = 0
for code, routes in pairs(talents.paths) do
    for branch,path in ipairs(routes) do
        local state = {playerId=1,heroRawcode=code,specialization=branch,talentPending=true,owned={}}
        assert(not pool.draw(state,1,1,0))
        state.talentPending=false
        local seen = {}
        for seed=1,256 do
            local roll = pool.draw(state,seed*513,seed,0)
            local again = pool.draw(state,seed*513,seed,0)
            assert(table.concat(roll,",")==table.concat(again,","))
            local reroll = pool.draw(state,seed*513,seed,1,roll)
            assert(pool.signature(roll)~=pool.signature(reroll))
            for _,choices in ipairs({roll,reroll}) do
                local kinds = {}
                for _,id in ipairs(choices) do
                    local c=config.get_effect(id)
                    if c.type=="Skill" then assert(c.hero==code) end
                    if c.branch then assert(c.branch==branch) end
                    kinds[c.branch and "route" or c.type]=true
                    seen[id]=true
                end
                assert(kinds.route and kinds.Common and kinds.Skill)
            end
        end
        for _,id in ipairs(path.ids) do
            local card=config.get_effect(id)
            assert(seen[id] and not config.format_description(card,1):find("{"))
            state.owned[id]=card.maxLevel
            count=count+1
        end
        attributes.rebuild(state)
        for _,id in ipairs(path.ids) do
            local card=config.get_effect(id)
            assert(state.skills[card.skill][card.modifierKey]==card.values[card.maxLevel])
        end
        for _,id in ipairs(pool.draw(state,532,7,1)) do assert(not config.get_effect(id).branch) end
    end
end
assert(count==32)
print("PASS 8 paths, 32 upgrades, 4096 offers including rerolls, caps and pending gate")

local points = {}
for n=1,9 do points[n] = {blockId=n,region={minX=700,maxX=900,minY=80,maxY=100}} end
JiuDou.publish("gameplay.monster.config",{ELITE_POINTS=points})
local heals, hits = 0,0
JiuDou.publish("gameplay.adventure.field",{
    notice=noop, effect=noop, fx={mark="mark",fire="fire",ice="ice",hit="shock",bolt="bolt"},
    alive=function(u) return not u.dead end,
    near=function(u,x,y,r) return (u.x-x)^2+(u.y-y)^2<=r*r end,
    hold=function() marks=marks+1 return {} end, release=function(t) assert(not t.gone) t.gone=true marks=marks-1 end,
    burst=function() hits=hits+1 end,heal=function() heals=heals+1 end,
})
local refresh,offer,rare,chain,chill=0,0,0,0,0
JiuDou.publish("gameplay.rogue.main",{
    grant_refresh_count=function() refresh=refresh+1 end,grant_offer=function() offer=offer+1 end,
    grant_specialized=function() rare=rare+1 return true end})
JiuDou.publish("gameplay.domain.main",{relic_effect=function(_,_,_,ice)
    if ice then chill=chill+1 else chain=chain+1 end
end})
local catalog=loadgame("adventure/catalog")
local powers, drops = loadgame("adventure/powers"),loadgame("adventure/relics")
local function player(ground,id,unit)
    local p={hero=unit or hero,id=id or 0,revision=0,relics={},powers={},unlocked={},attacks={},buffs={},
        hits=0,combo=0,streak=0,kills=0,expires=0,nextReflect=0}
    drops.init(p,49291,ground or drops.ground())
    return p
end
local p=player()
local death={kind="normal",blockId=1,x=600,y=65}
assert(not drops.kill(p,death,0))
death.kind="elite"
local all={}
for i,ids in ipairs(drops.pools) do
    death.blockId=i
    for turn=1,4 do
        local id
        for k=1,drops.pity do
            id=drops.kill(p,death,0)
            if id then break end
        end
        assert(id and not all[id] and drops.region[id]==i)
        all[id]=true
    end
end
assert(marks==36)
drops.tick(p.ground,1)
assert(#p.relics==0)
hero.x,hero.dead=600,true
drops.tick(p.ground,2)
assert(marks==36)
hero.dead=false
drops.tick(p.ground,3)
assert(marks==36 and #p.relics==0,"站在掉落处不能自动拾取")
for id=1,36 do
    local native=p.drops[id].item
    assert(native.code==string.format("IR%02d",id))
    assert(drops.pickup(p.ground,p,native,3))
end
assert(marks==0 and #p.relics==36 and #catalog.bonds==28)
for id=1,36 do assert(p.collected[id] and not powers.collect(p,id)) end
for id=1,28 do assert(p.bonds[id]) end
assert(powers.result(p).catalog=="ffffffffffffffff")
assert(catalog.decode(powers.result(p).catalog).power==1060)
assert(refresh==1 and offer==1 and p.rarePending)
assert(sources["relic.collection"].skill_damage_percent>=25)
p.pending=1
p.misses[death.blockId]=3
local duplicate=assert(drops.kill(p,death,4))
assert(p.drops[duplicate] and p.pending==1 and marks==1 and labels==1)
local revision,bonus=p.revision,sources["relic.collection"]
drops.tick(p.ground,4.25)
assert(marks==1 and drops.pickup(p.ground,p,p.drops[duplicate].item,4.25))
assert(marks==0 and labels==0 and #p.relics==36 and p.revision==revision)
assert(powers.result(p).pickups==37 and powers.result(p).relic18At==3 and p.duplicateRelics==1)
assert(not p.essence and not sources["relic.essence"] and sources["relic.collection"]==bonus)
assert(not powers.result(p).relics:find("精华"))
local game={byHero={[hero]=p},players={p}}
local seen={}
for t=1,128 do
    game.now=t
    powers.cast(p,t,10,20)
    powers.kill(game,p,{kind="normal",x=10,y=20})
    powers.damage(game,{source=enemy,target=hero})
    powers.damage(game,{source=hero,target=enemy,isBasicAttack=true})
    powers.damage(game,{source=hero,target=enemy,origin="skill.A0E4"})
    for key in pairs(p.attacks) do seen[key]=true end
    powers.tick(p,t)
end
assert(chain>0 and chill>0 and rare==1)
for _,key in ipairs({"bolt","splash","hunt","reflect","burn","frost","quake","mountain","charged","storm","wind",
    "arcane","spirit","lava","split","arrow","shock","crystal","beast","beastBolt","thorn","ancient"}) do assert(seen[key],key) end
powers.stop(p)
assert(not next(sources))
print("PASS 36 drops, 28 simultaneous combos, 8 milestones, duplicate removal, chain / chill / summons")

for first=7,17,2 do
    local s=player()
    local game={now=1,byHero={[hero]=s},players={s}}
    for _,id in ipairs({first,first+1}) do powers.collect(s,id) end
    local name=catalog.bonds[math.ceil(first/2)][1]
    assert(powers.result(s).bonds==name)
    local before=hits+heals
    local function cast() powers.cast(s,1,10,20) end
    local function attack() powers.damage(game,{source=hero,target=enemy,isBasicAttack=true}) end
    if first==7 then cast() cast() cast()
    elseif first==9 then cast() attack()
    elseif first==11 then for _=1,5 do attack() end
    elseif first==13 then for _=1,8 do powers.kill(game,s,{kind="normal"}) end
    elseif first==15 then powers.damage(game,{target=hero,source=enemy}) cast()
    elseif first==17 then for _=1,4 do attack() end cast() end
    powers.tick(s,1)
    assert(hits+heals==before+1,name)
    assert(powers.collect(s,36))
    assert(s.bonds[math.ceil(first/2)])
    powers.tick(s,3)
    powers.stop(s)
end
print("PASS independent proc counters, kill and cast triggers")

-- 全队同一份掉落。击杀者、拾取者可以不同。只有原生拾取事件能结算。
do
    local floor=drops.ground()
    local a=player(floor,0,{x=400,y=0})
    local b=player(floor,1,{x=30,y=0})
    local left=player(floor,9,{x=0,y=0})
    local kill={kind="elite",blockId=1,x=0,y=0}
    a.misses[1],b.misses[1],b.pending=3,2,1
    local stream=b.streams[1].state
    local item=assert(drops.kill(a,kill,1))
    assert(a.misses[1]==0 and b.misses[1]==2 and b.pending==1 and stream==b.streams[1].state)
    assert(a.drops[item]==b.drops[item] and b.drops[item] and labels==1)
    a.hero.x=0
    drops.tick(floor,1.25)
    local handle=a.drops[item].item
    assert(marks==1 and not a.collected[item] and not b.collected[item])
    assert(not drops.pickup(floor,left,handle,1.25))
    assert(not drops.pickup(floor,a,{},1.25))
    assert(drops.pickup(floor,b,handle,1.25))
    assert(not drops.pickup(floor,a,handle,1.25))
    assert(not a.collected[item] and b.collected[item] and not left.collected[item])
    assert(not a.drops[item] and not b.drops[item] and marks==0 and labels==0)
    assert(catalog.decode(powers.result(b).catalog).items[item] and not catalog.decode(powers.result(a).catalog).items[item])
    for _,v in ipairs(drops.pools[1]) do if v~=item then powers.collect(a,v) end end
    a.pending=1
    a.hero.x=90
    assert(drops.kill(a,kill,2)==item)
    assert(drops.pickup(floor,b,b.drops[item].item,2.25))
    assert(a.pending==0 and not a.collected[item] and #b.relics==1 and marks==0)
    a.hero.x=-30
    a.misses[1]=3
    assert(drops.kill(a,kill,3)==item)
    assert(drops.pickup(floor,a,a.drops[item].item,3.25))
    assert(a.collected[item] and #a.relics==4 and #b.relics==1 and not next(floor.list))
    -- 同名物件可同时落地，先拿走一件不能清空其余副本。
    local first
    for k=1,5 do
        a.misses[1]=3
        kill.x=k*600
        local v=assert(drops.kill(a,kill,4+k))
        for _,d in ipairs(floor.list) do
            if d.id==v and d.x~=kill.x then first=d break end
        end
        if first then break end
    end
    assert(first and floor.first[first.id]==first)
    local n=#floor.list
    a.hero.x=first.x
    assert(drops.pickup(floor,a,first.item,10))
    assert(#floor.list==n-1 and labels==n-1 and floor.first[first.id].x==kill.x)
    drops.stop(floor)
    assert(marks==0 and labels==0 and not next(floor.first) and not next(floor.list))
    powers.stop(a) powers.stop(b) powers.stop(left)
    print("PASS shared drops, killer pity, public labels, no walkover, native pickup once, leavers, duplicates, parallel copies, archive ownership")
end

-- 从按钮进入真实图鉴，检验页面切换、组合补齐与本地定位。
local controls, sent = {}, {}
local function node(key)
    local c={}
    for _,key in ipairs({"relation","texture","fontSize","size","show"}) do c[key]=function(self) return self end end
    function c:onEvent(_,fn) self.click=fn end
    function c:text(t) self.value=t return self end
    controls[key]=c
    return c
end
UIBackdrop, UIButton, UIText, UIGame, eventKind, class = node,node,node,{}, {}, {destroy=noop}
local uiKit={}
function UIKit() return uiKit end
dofile("Build/vendor/assets/war3mapUI/jiudou_combat/main.lua")
loadgame("adventure/relic_panel")
local panel=loadgame("adventure/panel")
panel.start(function(...) sent={...} end)
p=player()
p.pending=1
hero.x,hero.y=0,0
death.blockId=1
local live={[1]={[451]=enemy}}
local function update(now) panel.update(p,nil,false,now,live) end
local function c(id) return assert(controls["jiudou_rogue_reward:relic_"..id]) end
update(0)
c("open").click()
update(0)
assert(c("detail").value:find("二次闪电"))
c("mate").click()
update(0)
assert(c("effect").value:find("双生魔镜"))
for _,k in ipairs({10,11,12,23,25,1}) do
    c("pagination").click()
    update(0)
    assert(c("effect").value:find(catalog.bonds[k][3],1,true))
end
c("tab1").click()
update(0)
local id=drops.kill(p,death,1)
assert(id and p.pending==0)
drops.tick(p.ground,62)
assert(marks==0 and not p.collected[id])
p.pending=1
id=drops.kill(p,death,63)
for i,v in ipairs(catalog.pools[1]) do if v==id then c("entry"..i).click() end end
update(63)
c("track").click()
update(63)
assert(c("hint").value:find("拾取 东 604"))
drops.tick(p.ground,124)
update(124)
assert(c("hint").value:find("精英 东 304"))
enemy.dead=true
update(130)
assert(c("hint").value:find("刷新点 东 805"))
p.pending=1
for _,other in ipairs(catalog.pools[1]) do if other~=id then powers.collect(p,other) end end
assert(drops.kill(p,death,131)==id)
update(131)
assert(c("hint").value:find("拾取 东 604"))
hero.x=600
drops.tick(p.ground,132)
assert(not p.collected[id] and marks==1)
assert(drops.pickup(p.ground,p,p.drops[id].item,132))
update(132)
update(160)
assert(labels==0 and marks==0 and p.collected[id] and #sent==0)
assert(#p.relics==4 and p.bonds[10] and p.bonds[11])
c("tab2").click()
update(161)
for page=1,4 do
    for k=1,7 do
        c("group"..k).click()
        update(161)
        assert(c("effect").value:find(catalog.bonds[(page-1)*7+k][3],1,true))
    end
    c("pageTurn2").click()
    update(161)
end
c("group2").click()
update(162)
c("chase").click()
update(162)
assert(c("hint").value:find("猎手印记"))
powers.collect(p,3)
update(163)
assert(c("hint").value:find("穿云箭袋"))
powers.collect(p,4)
update(164)
assert(c("chase").value=="组合已激活" and c("cancel").value=="未追踪")
c("tab3").click()
update(165)
assert(c("reward2").value:find("已达成") and #sent==0)
panel.stop()
powers.stop(p)
assert(not next(sources))
print("PASS catalog, tracking ground/live/fallback, expiry, pickup, linked follow, progress and local-only UI")
