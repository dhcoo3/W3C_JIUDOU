-- 同步复制、杀敌计价、原生投影、复活，以及跨局请求去重。
local root = "Build/projects/JiuDou/scripts/globals/"
local function load(relative) return dofile(root .. "jiudou/" .. relative .. ".lua") end
local sender, packet, receive, local_player, project_failure = nil, nil, nil, 0, nil
local owners, triggers, combat = {}, {}, {}
for id = 0, 9 do owners[id] = {id=id, playing=true, available={}} end
J = {C2I=function(code) return code end, Common={
    PLAYER_SLOT_STATE_PLAYING = true, UNIT_STATE_LIFE = "life",
    EVENT_UNIT_SPELL_CHANNEL = "channel", EVENT_UNIT_SPELL_ENDCAST = "end", EVENT_UNIT_DEATH = "death",
    Player=function(id) return owners[id] end,
    GetLocalPlayer=function() return owners[local_player] end,
    GetPlayerId=function(player) return player.id end,
    GetPlayerSlotState=function(player) return player.playing end,
    GetOwningPlayer=function(hero) return hero.owner end,
    GetUnitState=function(hero,key) return hero[key] end,
    GetUnitAbilityLevel=function(hero,code) return hero.skills[code] or 0 end,
    SetUnitAbilityLevel=function(hero,code,rank) hero.skills[code]=rank end,
    UnitRemoveAbility=function(hero,code) hero.skills[code],hero.remaining[code]=nil,nil; return true end,
    UnitAddAbility=function(hero,code)
        if code == project_failure then return false end
        hero.skills[code]=1
        return true
    end,
    SetPlayerAbilityAvailable=function(player,code,available) player.available[code]=available end,
    DisplayTimedTextToPlayer=function() end,
    CreateTrigger=function() return {} end,
    TriggerAddAction=function(trigger,action) trigger.action=action end,
    TriggerRegisterUnitEvent=function(trigger,_,event) triggers[event]=trigger end,
    SetPlayerState=function() end,
}}
J.Japi = {
    EXGetUnitAbility=function(hero,code) return hero.skills[code] and {hero=hero,code=code} end,
    EXGetAbilityState=function(handle) return handle.hero.remaining[handle.code] or 0 end,
    EXSetAbilityState=function(handle,_,seconds) handle.hero.remaining[handle.code]=seconds end,
}
J.Common.GetTriggerUnit=function() return J.testHero end
load("core/00_namespace")
local publish=JiuDou.publish
local core=JiuDou.core
core.resource={trigger=function(_,trigger) return trigger end}
local disposals, listeners = {}, {}
core.lifecycle={
    acquire=function(key,stop)
        disposals[key]=stop
        return {own=function() end}
    end,
    release=function(key) disposals[key](); disposals[key]=nil end,
}
core.events={
    on=function(name,callback) listeners[name]=callback end,
    off=function() end,
    emit=function(name,data) if listeners[name] then listeners[name](data) end end,
}
publish("platform.sync", {
    get_sync_player=function() return sender end, get_sync_data=function() return packet end,
    register_sync_data=function(trigger) receive=trigger; return true end,
    send_sync_data=function(_,data) sender,packet=owners[local_player],data; receive.action() end,
})
publish("gameplay.skill.copy_panel", {start=function() end, stop=function() end, refresh=function() end})
publish("gameplay.domain.main", {combat_remaining=function(id) return combat[id] or 0 end})
publish("gameplay.rogue.skills.arthas", {remaining_cooldown=function() return 0 end})
publish("gameplay.hero.stats", {get_stat=function() return 0 end})
JiuDou.config.units={monster={lumberReward=0}}
dofile(root .. "config/abilities.lua")
local kills=load("gameplay/gold/monster_rewards")
local copy=load("gameplay/skill/copy")
local heroes={}
for index,key in ipairs({"N","W","E","L","Z","C","M","B","W","L"}) do
    local id=index-1
    local player_hero={owner=owners[id],life=100,skills={},remaining={}}
    local abilities={}
    for slot=1,4 do abilities[slot]="A0"..key..slot end
    heroes[index]={playerId=id,unit=player_hero,hero={name="Hero"..id,abilities=abilities}}
end
local hero=heroes[1].unit
local function earn(player,count)
    for _=1,count do core.events.emit("pve.monster_death",{playerId=player,rawcode="monster"}) end
end
local function act(action,slot,donor)
    copy.request(action,slot,copy.view(local_player).slots[slot].revision,donor)
end
local function tick(now) core.events.emit("pve.tick",{elapsed=now}) end
local function view() return copy.view(0) end

kills.start(heroes)
copy.start(heroes)
assert(#view().donors==9 and view().learned==0)
assert(view().donors[1].slots[1].reason=="杀敌不足")
local_player=1
earn(1,50)
act("L",1,0)
assert(copy.view(1).slots[1].code=="A0N1" and kills.kills(1)==0)
local_player=0
earn(0,49)
act("L",1,1)
local rejected=packet
earn(0,1)
packet=rejected; receive.action()
assert(view().learned==0 and kills.kills(0)==50)
act("L",1,1)
local accepted=packet
assert(view().slots[1].rank==1 and kills.kills(0)==0 and not hero.skills.A0W1)
packet=accepted; receive.action()
assert(view().learned==1 and view().slots[1].revision==1)
earn(0,225)
act("L",1,2)
act("U",1)
act("U",1)
act("U",1)
assert(view().slots[1].rank==3 and view().slots[1].code=="A0W1" and kills.kills(0)==50)
owners[1].playing=false
assert(#view().donors==8)
act("L",2,1)
assert(kills.kills(0)==50 and view().learned==1)

-- 脱战、原生投影失败回滚、两边冷却独立计时。
hero.skills.A0N1,hero.remaining.A0N1=2,10
combat[0]=1.2
act("S",1)
assert(view().slots[1].swap=="脱战 2 秒" and hero.skills.A0N1==2)
combat[0]=0
J.testHero=hero
triggers.channel.action()
act("S",1)
assert(view().slots[1].swap=="施法中")
triggers["end"].action()
project_failure="A0W1"
act("S",1)
assert(copy.slot(hero,1)=="A0N1" and hero.skills.A0N1==2 and hero.remaining.A0N1==10)
project_failure=nil
act("S",1)
assert(copy.slot(hero,1)=="A0W1" and hero.skills.A0W1==3 and not hero.skills.A0N1)
assert(owners[0].available.A0N1==false and kills.kills(0)==50)
hero.remaining.A0W1=9
tick(4)
act("S",1)
assert(copy.slot(hero,1)=="A0N1" and hero.remaining.A0N1==6 and hero.skills.A0N1==2)
tick(7)
act("S",1)
assert(copy.slot(hero,1)=="A0W1" and hero.remaining.A0W1==6)
hero.life=0
act("S",1)
assert(copy.slot(hero,1)=="A0W1" and view().slots[1].swap=="复活后可操作")
hero.life=100
act("S",1)
assert(copy.slot(hero,1)=="A0N1")

earn(0,100)
act("L",2,2); act("L",3,3); act("L",4,4)
assert(view().learned==4 and kills.kills(0)==0)
for slot=2,4 do act("S",slot) end
assert(hero.skills.A0E2==1 and hero.skills.A0L3==1 and hero.skills.A0Z4==1)
copy.freeze()
assert(not view() and copy.slot(hero,4)=="A0Z4")
core.lifecycle.release("skill.copy")
core.lifecycle.release("gold.monster_rewards")
kills.start(heroes)
copy.start(heroes)
sender,packet=owners[0],accepted
receive.action()
assert(view().learned==0 and kills.kills(0)==0 and not copy.view(1))
print("PASS: copy currency, source slots, replay, rollback, cooldown, revive, freeze and new round")
