-- 仅由独立副本加载。单人观察演出，禁用存档结算。
local j,core,api=J.Common,JiuDou.core,JiuDou.gameplay
local adventure,evo=api.adventure,api.evolution.main
local field,disaster=adventure.field,adventure.disaster
local hero,token,game,unit,finished
local function cue(text)
    JDTestLog("VISUAL "..text)
    j.DisplayTimedTextToPlayer(j.Player(0),0,0,3,"|cffffce84九斗 · 画质样板  |r"..text)
end
api.runMode.dialog.show_root=function(cb) cb({category="PVE",name="普通模式",modeId=1,level=1}) end
core.events.on("game.running",function(data)
    hero=data.hero_results[1].unit
    token=core.lifecycle.get_id().."/"..data.monster_seed.."/1"
    j.SetUnitInvulnerable(hero,true)
    j.SetUnitPosition(hero,-450,4580)
    j.SetCameraPosition(-200,4580)
    j.SetUnitFacing(hero,0)
    local tick=disaster.tick
    disaster.tick=function(state) game=state return tick(state) end
    cue("单人观察  ·  无存档  ·  可自由移动")
end)
local function show(now)
    local id=({1,7,8})[math.floor((now-2)/11)+1]
    if id then
        local age=(now-2)%11
        if age==0 then
            cue(({[1]="啸月狼王",[7]="幽冥落锤",[8]="极寒霜袭"})[id])
            unit=assert(field.spawn("B"..id.."M1",j.GetUnitX(hero)+485,j.GetUnitY(hero)+95,now+11))
            j.SetUnitInvulnerable(unit,true)
            j.SetUnitAcquireRange(unit,0)
            j.SetUnitMoveSpeed(unit,0)
            j.SetUnitFacing(unit,190)
            adventure.main.boss_spawn(id,unit)
        elseif age==9 and id==1 then
            local boss=game.bosses[id]
            if boss then disaster.victory(game,boss) end
            j.SetUnitAnimationByIndex(unit,9)
        elseif age==10.5 then
            disaster.remove(game,id)
            field.remove(unit)
        end
    elseif now==35 then
        assert(evo.branch(hero)==1,"opening specialization")
    elseif now==38 then
        cue("觉醒 · 九日凌空")
        evo.tick(4320,1080,{kills=0})
    elseif now==41 then
        assert(evo.awakened(hero),"awakening")
        finished=true
        cue("演示结束  ·  可退出本局")
    end
end
core.events.on("pve.tick",function(clock)
    if not hero or finished then return end
    local ok,err=pcall(show,clock.elapsed)
    if not ok then finished=true cue("FAIL "..tostring(err)) end
end,-25)
