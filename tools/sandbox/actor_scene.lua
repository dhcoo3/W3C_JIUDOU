-- 仅供独立单人沙盒副本。保留实际角色、普攻、技能和首领预警逻辑。
local j,core,api=J.Common,JiuDou.core,JiuDou.gameplay
local field=api.adventure.field
local hero,wolf,finished,timer,group,clock
local q=((65*256+48)*256+78)*256+49
local x,y=-210,4580
local function note(kind)
    JDTestLog(("ACTOR %s t=%.3f"):format(kind,j.TimerGetElapsed(timer)))
end
local function cue(label)
    JDTestLog("VISUAL "..label)
    note(label)
end
local function clear_scene()
    j.GroupEnumUnitsInRange(group,x,y,1150,nil)
    j.ForGroup(group,function()
        local u=j.GetEnumUnit()
        if u~=hero and u~=wolf and j.IsUnitEnemy(u,j.Player(0)) and not j.IsUnitHidden(u) then
            j.PauseUnit(u,true)
            j.ShowUnit(u,false)
        end
    end)
    j.GroupClear(group)
end
local function observe(owner,event,fn)
    local tr=j.CreateTrigger()
    j.TriggerRegisterPlayerUnitEvent(tr,owner,event,nil)
    j.TriggerAddAction(tr,fn)
end
local function start(data)
    hero=data.hero_results[1].unit
    timer=j.CreateTimer()
    j.TimerStart(timer,60,false,function() end)
    group=j.CreateGroup()
    j.SetUnitInvulnerable(hero,true)
    j.SetUnitPosition(hero,x-425,y)
    j.SetUnitFacing(hero,0)
    j.SelectHeroSkill(hero,q)
    j.SetUnitAcquireRange(hero,0)
    j.SetCameraPosition(x,y-65)
    if j.SetCameraField and j.CAMERA_FIELD_TARGET_DISTANCE then
        j.SetCameraField(j.CAMERA_FIELD_TARGET_DISTANCE,1030,0)
        j.SetCameraField(j.CAMERA_FIELD_ANGLE_OF_ATTACK,321,0)
    end
    clear_scene()
    observe(j.Player(0),j.EVENT_PLAYER_UNIT_SPELL_EFFECT,function()
        if j.GetTriggerUnit()==hero and j.GetSpellAbilityId()==q then note("Q_EFFECT") end
    end)
    local tick=api.adventure.disaster.tick
    api.adventure.disaster.tick=function(state) clock=state return tick(state) end
    cue("HERO_MOVE")
    note("Q_LEVEL_"..j.GetUnitAbilityLevel(hero,q))
    note("MOVE_"..tostring(j.IssuePointOrder(hero,"move",x-180,y)))
end
local function route(t)
    -- Leave the actual arrows and Q carriers alone during the skill window.
    if t<4 or t>=6 then clear_scene() end
    if t==1.5 then
        wolf=assert(field.spawn("B1M1",x+235,y,25))
        j.SetUnitFacing(wolf,180)
        -- During the target test prevent neutral AI fleeing the invulnerable hero.
        -- Unpause before measuring locomotion and before registering the boss.
        j.PauseUnit(wolf,true)
        observe(j.GetOwningPlayer(wolf),j.EVENT_PLAYER_UNIT_ATTACKED,function()
            if j.GetTriggerUnit()==wolf and j.GetAttacker()==hero then note("ATTACK_START") end
        end)
        cue("HERO_ATTACK")
        note("ATTACK_"..tostring(j.IssueTargetOrder(hero,"attack",wolf)))
    elseif t==4 then
        cue("HERO_Q")
        note("Q_ORDER_"..tostring(j.IssuePointOrder(hero,"shockwave",j.GetUnitX(wolf),j.GetUnitY(wolf))))
    elseif t==6 then
        j.IssueImmediateOrder(hero,"stop")
        j.SetUnitInvulnerable(wolf,true)
        j.PauseUnit(wolf,false)
        j.SetUnitPosition(wolf,x+180,y-110)
        cue("WOLF_MOVE")
        note("MOVE_X_"..math.floor(j.GetUnitX(wolf)))
        note("WALK_"..tostring(j.IssuePointOrder(wolf,"move",x-105,y-110)))
    elseif t>6 and t<7.5 then
        note(("STRIDE x=%d y=%d"):format(math.floor(j.GetUnitX(wolf)),math.floor(j.GetUnitY(wolf))))
    elseif t==7.5 then
        note("MOVED_X_"..math.floor(j.GetUnitX(wolf)))
        j.SetUnitPosition(wolf,x+235,y)
        j.IssueImmediateOrder(wolf,"stop")
        j.SetUnitFacing(wolf,180)
        api.adventure.main.boss_spawn(1,wolf)
        note("BOSS_SPAWN")
    elseif t==10.5 then
        cue("WOLF_CHARGE")
    elseif t==15 then
        assert(clock and clock.bosses[1],"wolf not registered")
        cue("ACTOR_DONE")
        finished=true
        j.DestroyGroup(group)
        j.PauseTimer(timer)
        j.DestroyTimer(timer)
    end
    if t>=11 and t<=14 and clock then
        local active=false
        for _,zone in ipairs(clock.zones) do
            if zone.source==wolf and zone.dx then active=true end
        end
        note(("ZONE_%s x=%d y=%d"):format(tostring(active),math.floor(j.GetUnitX(wolf)),math.floor(j.GetUnitY(wolf))))
    end
end
local function guard(fn,arg)
    if finished then return end
    local ok,err=pcall(fn,arg)
    if not ok then finished=true JDTestLog("VISUAL FAIL "..tostring(err)) end
end
api.runMode.dialog.show_root=function(cb) cb({category="PVE",name="普通模式",modeId=1,level=1}) end
core.events.on("game.running",function(data) guard(start,data) end)
core.events.on("pve.tick",function(state) if hero then guard(route,state.elapsed) end end,-25)
