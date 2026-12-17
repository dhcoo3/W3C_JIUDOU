-- 用真实的遗物佩戴、伤害调度、连杀与属性来源逻辑验证三组成对效果。
-- 原生单位、屏幕提示与伤害落点在本测试中用记录器替代。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function noop() end
local hero, enemy = {owner=0}, {owner=12}
local second_hero = {owner=1}
J = {Common={
    GetUnitX=function() return 0 end, GetUnitY=function() return 0 end,
    GetPlayerId=function(id) return id end, GetOwningPlayer=function(u) return u.owner end,
    Player=function(id) return id end, SetUnitVertexColor=noop, IssuePointOrder=noop,
}}
dofile(root .. "core/00_namespace.lua")
dofile(root .. "core/40_random.lua")
local sources, hits, heals = {}, {}, 0
local other_sources, streak_writes, streak_effects = {}, 0, {}
local notices, army = {}, 0
JiuDou.publish("gameplay.monster.config", {get_tier_units=function() return {normalMeleeRawcode="n000"} end})
JiuDou.publish("gameplay.hero.stats", {
    set_source=function(u,key,value)
        assert(u==hero or u==second_hero)
        local target = u == hero and sources or other_sources
        target[key] = value
        if key == "adventure.fury" then streak_writes = streak_writes + 1 end
    end,
    clear_source=function(u,key)
        assert(u==hero or u==second_hero)
        local target = u == hero and sources or other_sources
        target[key] = nil
    end,
})
JiuDou.publish("gameplay.adventure.field", {
    alive=function(u) return not u.dead end,
    notice=function(text,id) if id==0 then notices[#notices+1]=text end end,
    effect=function(art) if art then streak_effects[art]=(streak_effects[art] or 0)+1 end end,
    fx={bolt="bolt",hit="hit",wolf="wolf",fire="fire",ice="ice",ring="ring",reward="reward",thunderHit="thunder"},
    spawn=function(_,_,_,expiry,owner)
        assert(owner==0 and expiry==11)
        army=army+1
        return {}
    end,
    remove=function(unit) assert(unit) army=army-1 end,
    heal=function(u) assert(u==hero) heals=heals+1 end,
    burst=function(u,x,y,r,limit,scale,model)
        assert(u==hero and limit<=6)
        hits[#hits+1]={model=model,scale=scale}
    end,
})
dofile(root .. "gameplay/adventure/catalog.lua")
local powers=dofile(root .. "gameplay/adventure/powers.lua")
for pair,name in ipairs({"二次闪电","穿云追击","岩甲反击"}) do
    local first=pair*2-1
    local state={id=0,hero=hero,unlocked={},powers={},relics={},attacks={},buffs={},revision=0,
        collected={},hits=0,combo=0,kills=0,
        streak=0,expires=0,nextArmy=0,nextReflect=0}
    local game={byHero={[hero]=state},players={state},now=1}
    assert(powers.collect(state,first))
    assert(powers.collect(state,first+1))
    local revision=state.revision
    assert(not powers.collect(state,first+1))
    assert(state.revision==revision and powers.result(state).bonds==name)
    local report={source=hero,target=enemy,isBasicAttack=true,synthetic=true}
    powers.damage(game,report)
    assert(next(state.attacks)==nil and state.hits==0)
    report.synthetic=false
    hits, heals={}, 0
    for i=1,4 do powers.damage(game,report) end
    powers.damage(game,{target=hero,source=enemy})
    powers.tick(state,1)
    powers.tick(state,2)
    if pair==1 then
        assert(#hits==2 and hits[1].model=="bolt" and hits[2].model=="bolt")
    elseif pair==2 then
        assert(#hits==2 and hits[1].model=="wolf" and hits[2].scale==7)
    else
        assert(#hits==1 and hits[1].scale==18 and heals==1)
    end
    assert(powers.collect(state,7))
    assert(powers.result(state).bonds==name and #state.relics==3)
    assert(sources["relic.collection"])
    for i=1,100 do powers.kill(game,state,{kind="normal",x=0,y=0}) end
    assert(sources["adventure.fury"].attack_speed_percent==120)
    game.now=10
    powers.tick(state,10)
    powers.kill(game,state,{kind="normal",x=0,y=0})
    assert(state.streak==1 and not sources["adventure.fury"])
    powers.stop(state)
    assert(next(sources)==nil)
    print("PASS "..name.." / persistent / duplicate / streak / cleanup")
end

do
    local function participant(id, unit)
        return {id=id, hero=unit, streak=0, expires=0, kills=0, buffs={}, powers={}, relics={}, attacks={}}
    end
    local first, second = participant(0, hero), participant(1, second_hero)
    local match = {now=0, players={first, second}}
    local info = {kind="normal", x=0, y=0}
    local stages = {[10]=30, [30]=60, [50]=90, [100]=120, [200]=150}
    local attack_speed = 0
    streak_writes, streak_effects = 0, {}
    for count=1,201 do
        powers.kill(match, first, info)
        attack_speed = stages[count] or attack_speed
        local kills, stage, time, window = powers.streak_status(first, match.now)
        assert(kills==count and stage.attackSpeed==attack_speed and time==5 and window==5)
        assert((sources["adventure.fury"] and sources["adventure.fury"].attack_speed_percent or 0)==attack_speed)
        assert(not other_sources["adventure.fury"] and second.streak==0)
    end
    assert(streak_writes==5 and streak_effects.ring==3 and streak_effects.reward==3 and streak_effects.thunder==3)
    for _=1,10 do powers.kill(match, second, info) end
    assert(other_sources["adventure.fury"].attack_speed_percent==30)
    match.now = 4.75
    powers.kill(match, first, info)
    local kills, stage, time = powers.streak_status(first, match.now)
    assert(kills==202 and stage.id==200 and time==5)
    powers.tick(second, 5)
    assert(second.streak==0 and not other_sources["adventure.fury"] and sources["adventure.fury"])
    hero.dead = true
    powers.kill(match, first, info)
    assert(first.streak==0 and first.kills==203 and not sources["adventure.fury"])
    hero.dead = nil
    match.frozen = true
    powers.kill(match, first, info)
    assert(first.streak==0 and first.kills==204)
end

-- 八种可夺取天灾都要发放触发提示。第九只的双封印走单独的反制充能。
local state={id=0,hero=hero,unlocked={},powers={},relics={},attacks={},buffs={},revision=0,
    hits=0,combo=0,kills=0,streak=0,expires=0,nextArmy=0,nextReflect=0}
local game={byHero={[hero]=state},players={state},tier=1,now=1}
notices={}
for id=1,9 do
    powers.unlock(state,id)
    powers.unlock(state,id)
    if id<=8 then
        assert(#notices==id and state.revision==id)
        assert(notices[id]:find(powers.names[id],1,true))
        assert(notices[id]:find(powers.hints[id],1,true))
        assert(notices[id]:find(id<=3 and "已装备" or "-p"..id,1,true))
    end
end
assert(#notices==8 and table.concat(state.powers)=="123" and not state.unlocked[9])
powers.toggle(state,4)
assert(table.concat(state.powers)=="234")
powers.toggle(state,4)
assert(table.concat(state.powers)=="23")

local function equip(ids)
    state.powers,state.attacks,state.hits,state.combo={}, {},0,0
    hits,heals={},0
    for _,id in ipairs(ids) do powers.toggle(state,id) end
end
equip({1,4,8})
local attack={source=hero,target=enemy,isBasicAttack=true}
for _=1,2 do powers.damage(game,attack) end
assert(not next(state.attacks))
powers.damage(game,attack)
powers.tick(state,1)
assert(#hits==3 and hits[1].model=="wolf" and hits[2].model=="hit" and hits[3].model=="ice")
equip({2,7})
powers.cast(state,1,0,0)
powers.tick(state,1)
assert(#hits==1 and hits[1].model=="fire")
powers.tick(state,2)
powers.tick(state,3)
assert(#hits==4 and hits[3].model=="hit" and hits[4].model=="fire")
equip({3,5,6})
for _=1,19 do powers.kill(game,state,{kind="normal",x=0,y=0}) end
assert(army==0 and heals==0 and sources["adventure.fury"].attack_speed_percent==30 and not sources["adventure.banner"])
powers.kill(game,state,{kind="elite",x=0,y=0})
assert(army==1 and heals==1 and sources["adventure.banner"].attack_speed_percent==25)
powers.tick(state,9)
powers.stop(state)
assert(not next(sources) and army == 0)
print("PASS: 8 boss rewards, trigger hints, slot replacement, activation and expiry")

assert(powers.relics[2][3].intelligence==10 and powers.relics[4][3].agility==10)
equip({2,7,1})
powers.cast(state,1,0,0)
powers.toggle(state,4) -- 满槽顶掉熔岩，落锤继续
assert(not state.attacks.fire and state.attacks.hammer)
powers.toggle(state,7)
assert(not state.attacks.hammer)
state.collected={}
assert(powers.collect(state,3) and powers.collect(state,4))
for i=1,3 do powers.damage(game,attack) end
assert(state.attacks.hunt.scale == 24 and state.attacks.splash.scale == 7)
powers.toggle(state,1)
assert(state.attacks.hunt.scale == 8 and state.attacks.pierce)
powers.stop(state)
assert(not next(sources) and not next(state.attacks))

equip({3})
state.relics = {}
local other = {id=1, hero=hero, powers={3}, unlocked={[3]=true}, relics={}, buffs={}, attacks={},
    revision=0, hits=0, combo=0, kills=0, streak=0, expires=0}
game.players = {state,other}
powers.kill(game,state,{kind="elite",x=0,y=0})
game.now = 2
powers.kill(game,other,{kind="elite",x=0,y=0})
powers.toggle(other,3)
assert(state.buffs["adventure.banner"] == 9 and other.buffs["adventure.banner"] == 9)
powers.toggle(state,3)
assert(not next(sources) and not next(other.buffs) and not next(state.buffs))
print("PASS: power/relic cancellation, shared hits, stacking, cooldown and banner ownership")
