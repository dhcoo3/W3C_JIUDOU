-- 只用于独立 QA 地图。强制时间点、锁定站位，验证原生特效句柄与首领状态。
local j,core,api,log=J.Common,JiuDou.core,JiuDou.gameplay,JDTestLog
local evo,field,disaster=api.evolution.main,api.adventure.field,api.adventure.disaster
local hero,token,game,done,fx=nil,nil,nil,false,0
local function finish()
    done=true
    log("END SCENARIO failures=0")
end
api.runMode.dialog.show_root=function(cb) cb({category="PVE",name="普通模式",modeId=1,level=1}) end
core.events.on("game.running",function(data)
    hero=data.hero_results[1].unit
    token=core.lifecycle.get_id().."/"..data.monster_seed.."/1"
    j.SetUnitInvulnerable(hero,true)
    j.PauseUnit(hero,true)
    j.PanCameraToTimed(j.GetUnitX(hero),j.GetUnitY(hero),0)
    local hold,tick=field.hold,disaster.tick
    field.hold=function(...)
        local effect=hold(...)
        if effect and effect.handle and effect.handle~=0 then fx=fx+1 end
        return effect
    end
    disaster.tick=function(state) game=state return tick(state) end
    log("QA forced hero="..QAHero.." branch="..QABranch)
end)
local function evolution(now)
    if now==2 then
        assert(evo.pending(0),"offer")
    elseif now==4 then
        fx=0
        JiuDou.platform.sync.send_sync_data("JD_Evo",token.."|"..QABranch)
    elseif now==5 then
        assert(evo.branch(hero)==QABranch and fx>=2,"evolution effects "..fx)
        log("PASS branch fx="..fx)
    elseif now==7 then
        fx=0
        evo.tick(4320,1080,{kills=0})
        log("SCENE Awake")
    elseif now==8 then
        assert(evo.awakened(hero) and fx>=3,"awakening effects "..fx)
        log("PASS awake fx="..fx)
        finish()
    end
end
local unit
local function encounter(now)
    if now<2 then return end
    local id,age=math.floor((now-2)/11)+1,(now-2)%11
    if id>9 then finish() return end
    if age>10.5 then return end
    if age==0 then
        fx=0
        unit=assert(field.spawn("B"..id.."M1",j.GetUnitX(hero)+340,j.GetUnitY(hero)+190,now+15))
        j.PauseUnit(unit,true)
        api.adventure.main.boss_spawn(id,unit)
    end
    local boss=assert(game.bosses[id],"missing boss")
    if age==4.25 then
        assert(boss.nextCast>now,"cast "..id)
        if id==1 or id==9 then assert(fx>=6 and #game.zones>0,"charge") end
        if id==2 or id==7 or id==8 then assert(fx>=1 and #game.zones>0,"zone") end
        if id==3 or id==6 then assert(#boss.marks==1 and boss.markDeadline,"mark") end
        if id==4 then assert(boss.shieldUntil,"shield") end
        log("SCENE Boss"..id)
        log("PASS cast "..id.." fx="..fx.." zones="..#game.zones.." marks="..#boss.marks)
    elseif id==9 and age==6 then
        j.SetWidgetLife(unit,j.GetUnitState(unit,j.UNIT_STATE_MAX_LIFE)*0.4)
    elseif id==9 and age==6.5 then
        assert(#boss.marks==2 and boss.shieldUntil,"seals")
        log("SCENE Seals")
    elseif id==9 and age==8 then
        j.KillUnit(boss.marks[1].unit)
    elseif id==9 and age==8.5 then
        assert(boss.oneSeal,"one seal")
        log("SCENE Remaining")
    elseif id==9 and age==9.5 then
        j.KillUnit(boss.marks[2].unit)
    elseif age==10.5 then
        if id==9 then
            assert(not boss.shieldUntil and game.players[1].counter,"counter")
            log("PASS two seals -> remaining -> counter")
        end
        disaster.remove(game,id)
        field.remove(unit)
    end
end
core.events.on("pve.tick",function(clock)
    if done or not hero then return end
    local ok,err=pcall(QABranch==0 and encounter or evolution,clock.elapsed)
    if not ok then
        done=true
        log("FAIL runtime "..tostring(err))
        log("END SCENARIO failures=1")
    end
end,-25)
