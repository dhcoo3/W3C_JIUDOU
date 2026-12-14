-- 三个英雄的沙盒流程回归，独立测试时钟以 8 倍推进。首领分阶段压血并强制结算。
-- 仅验证真实客户端中的流程和事件，不统计为自然胜率或正常节奏。
local j,core,api,log=J.Common,JiuDou.core,JiuDou.gameplay,JDTestLog
local hero,token,game,previous,finished,failed
local adv=api.adventure
local timeline=api.monster.timeline
local create=timeline.create
timeline.create=function(...)
    local obj=create(...)
    local scheduler=obj.start_scheduler
    obj.start_scheduler=function(self,interval,step) return scheduler(self,interval/8,step) end
    return obj
end
api.runMode.dialog.show_root=function(cb) cb({category="PVE",name="普通模式",modeId=1,level=1}) end
local tick=adv.disaster.tick
adv.disaster.tick=function(g) game=g return tick(g) end
core.events.on("game.running",function(data)
    hero=data.hero_results[1].unit
    assert(data.hero_results[1].hero.rawcode==QAHero)
    token=core.lifecycle.get_id().."/"..data.monster_seed
    j.SetUnitInvulnerable(hero,true)
    j.PauseUnit(hero,true)
    log("QA controlled x8 "..QAHero)
end)
local function send(k,r,i)
    JiuDou.platform.sync.send_sync_data("JD_Camp",table.concat({token,k,r,i,0},"|"))
end
local function step(now)
    if now%1~=0 then return end
    if now==5 then api.gold.main.adjust_sync(0,6500,"QA") end
    if now%20==0 and now<=1200 then api.experience.main.grant(0,350) end
    if now%4==0 then api.rogue.main.debug_timeout(0) end
    if now%3==0 then
        if api.evolution.main.pending(0) then JiuDou.platform.sync.send_sync_data("JD_Evo",token.."/1|"..QABranch) end
        local b=api.breakthrough.main.view(0)
        if b.pending then send(2,b.revision,1) end
        local event=adv.challenge.view(0)
        if event.pending then
            log("EVENT "..now.." "..event.title)
            send(3,event.revision,1)
        end
    end
    local id=math.floor(now/180)
    local age=now-id*180
    local boss=game.bosses[id]
    if not boss then return end
    local u=boss.unit
    if age==0 then
        log("BOSS "..id.." hp="..math.floor(j.GetUnitState(u,j.UNIT_STATE_MAX_LIFE)))
        j.SetUnitPosition(hero,j.GetUnitX(u)+270,j.GetUnitY(u))
        j.SetCameraPosition(j.GetUnitX(u),j.GetUnitY(u))
    end
    if id<9 then
        if age==20 then j.KillUnit(u) end
        return
    end
    if age==12 or age==32 or age==56 then
        local share=({[12]=0.68,[32]=0.48,[56]=0.28})[age]
        j.SetWidgetLife(u,j.GetUnitState(u,j.UNIT_STATE_MAX_LIFE)*share)
    elseif age==35 or age==39 then
        assert(boss.shieldUntil and #boss.marks==2,"seals")
        j.KillUnit(boss.marks[age==35 and 1 or 2].unit)
    elseif age==42 then
        assert(game.players[1].counter and not boss.shieldUntil,"counter")
        log("PASS counter")
    elseif age==70 then
        assert(boss.phase==3 and boss.enraged,"rage")
        assert(api.breakthrough.main.result(0).count==5,"growth")
        assert(api.evolution.main.awakened(hero) and api.evolution.main.branch(hero)==QABranch,"evolution")
        log("PASS phase3 rage, branch, awake, growth")
    elseif age==84 then j.KillUnit(u) end
    if previous~=boss.phase then previous=boss.phase log("SCENE Phase"..previous) end
end
core.events.on("pve.tick",function(clock)
    if not hero or finished or failed then return end
    local ok,err=pcall(step,clock.elapsed)
    if not ok then failed=true log("FAIL runtime "..tostring(err)) log("END SCENARIO failures=1") end
end,-25)
core.events.on("procedure.enter",function(ctx)
    if ctx.name~="result" or finished then return end
    finished=true
    local result=api.runMode.match.summary()
    log("RESULT "..result.elapsed.." kills="..result.kills.." "..tostring(result.reason))
    log("END SCENARIO failures="..((not failed and result.kills==9 and previous==3) and 0 or 1))
end)
