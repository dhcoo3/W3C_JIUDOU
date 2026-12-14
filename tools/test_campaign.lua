-- 原生金币回执、共享奇遇与操作过期。只模拟原生接口，不启动游戏。
local root="Build/projects/JiuDou/scripts/globals/jiudou/"
local function noop() end
local function identity(i) return i end
local money,listener,pending,owner={},nil,{},0
local j={
    Player=identity, GetPlayerId=identity, GetLocalPlayer=function() return 0 end,
    GetPlayerSlotState=function() return 1 end, PLAYER_SLOT_STATE_PLAYING=1,
    GetPlayerState=function(id) return money[id] end, SetPlayerState=function(id,_,n) money[id]=n end,
    PLAYER_STATE_RESOURCE_GOLD=1, CreateTrigger=function() return {} end, DestroyTrigger=noop,
    TriggerAddAction=function(t,action) t.action=action end, TriggerRegisterPlayerUnitEvent=noop,
    GetUnitX=function() return 0 end, GetUnitY=function() return 0 end,
    IsTerrainPathable=function() return false end,
}
J={Common=j}
dofile(root.."core/00_namespace.lua")
dofile(root.."core/20_event_bus.lua")
dofile(root.."core/40_random.lua")
local ledger = {}
JiuDou.core.events.on("pve.gold", function(e) ledger[#ledger+1] = e end)
local publish=JiuDou.publish
local japi={is_available=function() return true end,register_sync_data=function(t) listener=t return true end,
    get_sync_player=function() return owner end, get_sync_data=function() return pending[1] end,
    send_sync_data=function(_,msg) pending[#pending+1]=msg end}
publish("platform.sync",japi)
publish("gameplay.monster.config",{create_difficulty=function() return {modeId=1,level=1} end})
publish("gameplay.combat.damage",{subscribe=noop})
publish("gameplay.gold.formula",{apply_bonus=identity})
JiuDou.config.gold={settings={maxGold=20000,initialGold=1500}}
dofile(root.."gameplay/gold/sync.lua")
local gold=dofile(root.."gameplay/gold/main.lua")
assert(gold.start({},{{playerId=0,unit={}},{playerId=1,unit={}}}))
assert(gold.add(0,350,"adventure.trial") and gold.add(0,50))
assert(#ledger == 0 and gold.get(0)==1500 and gold.adjust_sync(0,-800,"forge"))
owner=nil listener.action() assert(gold.get(0)==700 and #ledger==1)
owner=1 listener.action() assert(gold.get(0)==700)
owner=0 listener.action() listener.action()
assert(gold.get(0)==1050)
table.remove(pending,1)
listener.action()
assert(gold.get(0)==1100 and not gold.adjust_sync(0,-1101) and not gold.adjust_sync(3,200))
assert(#ledger==3 and ledger[1].delta==-800 and ledger[1].reason=="forge")
assert(ledger[2].delta==350 and ledger[2].reason=="adventure.trial" and ledger[3].delta==50)
table.remove(pending,1)
assert(gold.try_spend(0,100,"merchant") and gold.get(0)==1100)
listener.action() listener.action()
assert(gold.get(0)==1000 and #ledger==4 and ledger[4].delta==-100 and ledger[4].reason=="merchant")
table.remove(pending,1)
assert(gold.adjust_sync(0,100,"refund") and gold.get(0)==1100)
print("PASS delayed award, concurrent spend, duplicate replay, sender, insufficient funds")
local contracts={}
publish("gameplay.domain.main",{set_objective=noop})
publish("gameplay.adventure.field",{notice=noop,alive=function(h) return h~=nil end})
publish("gameplay.adventure.disaster",{set_contract=function(id) contracts[id]=true return true end})
local c=dofile(root.."gameplay/adventure/challenge.lua")
local function start(seed)
    local p,q={id=0,hero={},pending=0},{id=1,hero={},pending=0}
    local game={now=0,rng=JiuDou.core.random.create(seed),players={p,q},byId={[0]=p,[1]=q}}
    c.init(game)
    return game,p,q
end
local seen={}
for seed=1,120 do
    local g=start(seed)
    local picked={}
    assert(#g.draws==5)
    for i,id in ipairs(g.draws) do
        assert(not picked[id] and g.windows[i]%180>50 and g.windows[i]%180<120)
        picked[id],seen[id]=true,true
    end
    c.stop(g)
end
for _,id in ipairs({1,2,4,5,6,7}) do assert(seen[id]) end
local g,a,b=start(107)
g.draws={6,5,7,5,6}
local function open(i) g.now=g.windows[i] c.tick(g) end
open(1)
local rev=c.view(0).revision
assert(c.apply(0,rev,1) and a.pending==1 and gold.get(0)==500)
assert(not c.apply(0,rev,1) and not c.apply(0,c.view(0).revision,1))
open(2)
local target=g.quest.target
assert(c.apply(0,c.view(0).revision,1) and not contracts[target])
assert(c.apply(1,c.view(1).revision,1) and contracts[target])
for i=1,2 do c.kill(g,{kind="boss",blockId=target,playerId=0}) end
assert(a.pending==3 and b.pending==2)
open(3)
for id=0,1 do assert(c.apply(id,c.view(id).revision,1)) end
c.on_spell(0)
for i=1,9 do for id=0,1 do c.kill(g,{kind="normal",playerId=id}) end end
assert(a.pending==3 and b.pending==3 and #pending==1)
open(4)
local nextId=g.quest.target
assert(c.apply(1,c.view(1).revision,2) and not contracts[nextId] and not g.quest)
open(5)
assert(not c.apply(0,c.view(0).revision,1) and gold.get(0)==500)
g.now=g.now+31 c.tick(g)
assert(not c.apply(1,c.view(1).revision,1))
c.stop(g)
assert(c.summary()=="-" and not c.view(0))
print("PASS 120 seeds, 5 distinct events, unanimous contract, decline, merchant, trial, timeout, cleanup")
