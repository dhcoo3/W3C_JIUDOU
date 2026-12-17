-- 通过 UI 请求和同步接收端分别验证。两个玩家的包可以交错、重复或迟到。
local base="Build/projects/JiuDou/scripts/globals/jiudou/"
local p1,p2={id=0},{id=1}
local h1,h2={owner=p1,points=1,life=100},{owner=p2,points=5,life=100}
local player,selected=p1,h1
local sender,payload,receive,stop
local wire={}
local j={UNIT_STATE_LIFE=1}
function j.GetLocalPlayer() return player end
function j.GetPlayerId(p) return p.id end
function j.GetOwningPlayer(u) return u.owner end
function j.GetHeroSkillPoints(u) return u.points end
function j.GetUnitState(u,state) assert(state==j.UNIT_STATE_LIFE) return u.life end
function j.UnitModifySkillPoints(u,amount)
    assert(u.points+amount>=0)
    u.points=u.points+amount
    return true
end
function j.CreateTrigger() return {} end
function j.TriggerAddAction(_,fn) receive=fn end
J={Common=j}
dofile(base.."core/00_namespace.lua")
dofile(base.."core/20_event_bus.lua")
JiuDou.core.lifecycle={get_id=function() return 7 end,acquire=function(_,fn) stop=fn return {} end}
JiuDou.core.resource={trigger=function(_,t) return t end}
JiuDou.publish("platform.frame",{single_selection=function(u,p) return u==selected and p==player end})
JiuDou.publish("platform.sync",{
    register_sync_data=function(_,channel) return channel=="JD_Passive" end,
    send_sync_data=function(_,data) wire[#wire+1]=data return true end,
    get_sync_player=function() return sender end,get_sync_data=function() return payload end,
})
local extra_points = {}
JiuDou.publish("gameplay.experience.main", {
    get_extra_skill_points = function(u) return extra_points[u] or 0 end,
    modify_extra_skill_points = function(u, delta)
        local new = (extra_points[u] or 0) + delta
        if new < 0 then return false end
        extra_points[u] = new
        return true
    end,
})
dofile(base.."gameplay/hero/attribute/schema.lua")
local store=dofile(base.."gameplay/hero/attribute/source_store.lua")
local fail=false
JiuDou.publish("gameplay.hero.stats",{
    get_source=store.get,clear_source=store.clear,
    set_source=function(u,id,v)
        store.set(u,id,v)
        if fail then fail=false return false end
        return true
    end,
})
local skills=dofile(base.."gameplay/skill/common_passives.lua")
local function start(seed)
    JiuDou.core.events.emit("game.running",{monster_seed=seed,
        hero_results={{unit=h1,playerId=0},{unit=h2,playerId=1}}})
end
local function deliver(p,data)
    sender,payload=p,data
    receive()
end
local function buy(u,index)
    assert(skills.request(u,index))
    deliver(player,wire[#wire])
end
start(111)
assert(h1.points==1 and skills.level(h1,1)==0)
assert(not skills.request(h2,1))
store.set(h1,"relic",{agility_amplification_percent=8,skill_crit_percent=13})
buy(h1,1)
local first=wire[1]
deliver(p1,first)
assert(h1.points==0 and skills.level(h1,1)==1 and store.sum(h1).agility_amplification_percent==9)
assert(not skills.request(h1,2))
-- 两个点击都在有点时发出，但第一笔花完最后一点，第二笔到达时应被拒绝。
h1.points=1
assert(skills.request(h1,1) and skills.request(h1,2))
deliver(p1,wire[#wire-1])
deliver(p1,wire[#wire])
assert(h1.points==0 and skills.level(h1,2)==0)
h1.points=7
buy(h1,1)
assert(skills.level(h1,1)==3 and store.sum(h1).agility_amplification_percent==11)
local begin=#wire+1
for _=1,3 do assert(skills.request(h1,4)) end
for i=begin,#wire do deliver(p1,wire[i]) end
assert(skills.level(h1,4)==3 and h1.points==3)
assert(store.sum(h1).basic_crit_percent==3 and store.sum(h1).skill_crit_percent==16)
buy(h1,2)
buy(h1,3)
assert(store.sum(h1).strength_amplification_percent==1 and store.sum(h1).intelligence_amplification_percent==1)
fail=true
buy(h1,4)
assert(h1.points==1 and skills.level(h1,4)==3 and store.sum(h1).skill_crit_percent==16)
h1.life=0
assert(not skills.request(h1,1))
deliver(p1,"7/111|20|1")
h1.life=100
assert(skills.level(h1,1)==3 and h1.points==1)
skills=dofile(base.."gameplay/skill/common_passives.lua")
assert(skills.level(h1,4)==3)
player,selected=p2,h2
assert(not skills.request(h1,1))
deliver(p2,"7/110|1|1")
deliver(p2,"7/111|1|5")
deliver({id=2},"7/111|1|2")
assert(h2.points==5 and skills.level(h2,1)==0)
fail=true
buy(h2,1)
assert(h2.points==5 and skills.level(h2,1)==0)
buy(h2,2)
assert(h2.points==4 and skills.level(h2,2)==1 and skills.level(h1,2)==1)
h2.points=30
for _=1,25 do buy(h2,4) end
assert(not skills.request(h2,4))
deliver(p2,"7/111|100|4")
assert(h2.points==5 and skills.level(h2,4)==25 and store.sum(h2).skill_crit_percent==25)
player,selected=p1,h1
extra_points[h1]=5
assert(skills.points(h1)==6 and h1.points==1)
fail=true
buy(h1,1)
assert(extra_points[h1]==5 and h1.points==1 and skills.level(h1,1)==3)
for i=1,4 do buy(h1,i) end
assert(extra_points[h1]==1 and h1.points==1 and skills.points(h1)==2)
buy(h1,3)
assert(extra_points[h1]==0 and h1.points==1)
buy(h1,3)
assert(skills.points(h1)==0 and not skills.request(h1,3))
h1.points=1
stop()
assert(not skills.request(h2,4) and skills.level(h2,4)==0)
assert(store.sum(h1).agility_amplification_percent==8 and store.sum(h2).skill_crit_percent==0)
start(222)
deliver(p1,first)
assert(h1.points==1 and skills.level(h1,1)==0)
print("PASS first point, mixed stat sources, rapid requests, shared crit, failure refund, revival, two owners, cap, round replay")
