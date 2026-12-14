-- 独立渲染压力场景。改变测试副本的特殊怪判定，使用正常刷怪槽和特效清理。
-- 读取 xlik 每次异步刷新自增的帧计数，不覆盖框架的刷新回调。
local j,core,api=J.Common,JiuDou.core,JiuDou.gameplay
local hero,done,previous,clock,peak
local x,y=-1100,5600
api.runMode.dialog.show_root=function(cb)
    cb({category="PVE",name="普通模式",modeId=1,level=1})
end
core.events.on("game.running",function(data)
    hero=data.hero_results[1].unit
    j.SetUnitInvulnerable(hero,true)
    j.PauseUnit(hero,true)
    j.SetCameraPosition(x,y)
end)
local function fill()
    local group,normal=j.CreateGroup(),{}
    local config=api.monster.config
    local tier=config.get_tier_units(1)
    local function raw(code)
        local a,b,c,d=config.get_variant_rawcode(code):byte(1,4)
        return ((a*256+b)*256+c)*256+d
    end
    local melee,ranged=raw(tier.normalMeleeRawcode),raw(tier.normalRangedRawcode)
    j.GroupEnumUnitsInRange(group,0,0,13000,nil)
    j.ForGroup(group,function()
        local unit=j.GetEnumUnit()
        local id=j.GetUnitTypeId(unit)
        if (id==melee or id==ranged) and j.GetWidgetLife(unit)>0.405 then
            normal[#normal+1]=unit
        end
    end)
    j.DestroyGroup(group)
    local function distance(u) return (j.GetUnitX(u)-x)^2+(j.GetUnitY(u)-y)^2 end
    table.sort(normal,function(a,b)
        if distance(a)==distance(b) then return j.GetHandleId(a)<j.GetHandleId(b) end
        return distance(a)<distance(b)
    end)
    assert(#normal>=50,"no wave")
    local spawn=api.monster.special_spawn
    local roll=spawn.roll_death
    spawn.roll_death=function() return {"gold","experience"} end
    for i=1,50 do j.KillUnit(normal[i]) end
    spawn.roll_death=roll
end
local function sample(t)
    if t==5 then fill() end
    if t>=8 and t<=21 then
        local field=api.adventure.field
        field.hold(field.fx.warningRing,x,y,0.75)
        for i=-3,2 do field.hold(field.fx.warningArrow,x+i*175,y,0.75,0) end
        field.effect(field.fx.bossBolt,x-240,y)
        field.effect(field.fx.bossRime,x+240,y)
    end
    local frames=japi.AsyncInc()
    local time=os.clock()
    local count=previous and frames-previous or 0
    local elapsed=clock and time-clock or 0
    local summary=api.monster.main.get_state_summary()
    if summary:find("special=300/300",1,true) then peak=true end
    JDTestLog(string.format("SAMPLE %d frames=%d seconds=%.3f native=%s %s",
        t,count,elapsed,tostring(J.Japi.DzGetFPS()),summary))
    previous,clock=frames,time
    if t>=28 then
        assert(peak and summary:find("special=0/0",1,true),"capacity or expiry")
        done=true
        JDTestLog("PASS 300 special units and expiry")
        JDTestLog("END SCENARIO failures=0")
    end
end
core.events.on("pve.tick",function(c)
    if done or not hero or c.elapsed%1~=0 then return end
    local ok,err=pcall(sample,c.elapsed)
    if not ok then
        done=true
        JDTestLog("FAIL runtime "..tostring(err))
        JDTestLog("END SCENARIO failures=1")
    end
end,-25)
