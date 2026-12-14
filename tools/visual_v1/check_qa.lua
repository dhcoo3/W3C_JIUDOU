-- 独立副本只读检查，并驱动副本中提取的 QA 时钟脚本。
local folder="outputs/JiuDou-Visual-V1/JiuDou-Visual-V1"
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local mpq=require("ffi.stormlib")
local function open(name) return assert(mpq.open({string=function() return name end},true)) end
local main,qa=open(folder..".w3x"),open(folder.."-Quicklook.w3x")
local src=assert(qa:load_file("qa.lua"))
local archive="projects\\JiuDou\\scripts\\globals\\jiudou\\platform\\archive.lua"
assert(not main:has_file("qa.lua") and not main:load_file("core.lua"):find("QAHero"))
assert(qa:load_file("core.lua"):find('QAHero="H0N0"',1,true))
assert(src:find("archive.settle=function() end",1,true))
assert(main:load_file(archive)==qa:load_file(archive) and qa:load_file(archive):find("local WRITE_PRODUCTION = false",1,true))
for _,k in ipairs({"war3map.w3u","war3map.w3e","war3map.shd","war3map.wpm","war3map.w3a","war3map.w3r"}) do
    assert(assert(main:load_file(k))==assert(qa:load_file(k)),k)
end
for i=1,4 do assert(main:load_file("war3map.w3a"):find("a0n"..i..".blp",1,true)) end
local verified=0
for path in (assert(main:load_file("(listfile)")).."\n"):gmatch("[^\r\n]+") do
    local key=path:lower()
    if key=="war3mapmap.blp" or key:find("jdv_",1,true) or key:find("war3mapimage\\selecthero\\",1,true) then
        assert(assert(main:load_file(path))==qa:load_file(path),path)
        verified=verified+1
    end
end
assert(verified>=48,"incomplete Visual package")
print("PASS same models, UI, atlas and minimap",verified)
main:close()
qa:close()
print("PASS base vs quicklook, write guards, ability icons, terrain, unit and skill objects")
-- Reuse the full warning harness for handle accounting and actual hazard timelines.
dofile("tools/test_warnings.lua")
local j,api=J.Common,JiuDou.gameplay
local a,events=api.adventure,{}
local hero={id=0,x=0,y=0,life=100,max=100}
local player={hero=hero,id=0,powers={}}
local g={now=0,tier=1,players={player},bosses={},zones={}}
local hits,finished,awakened={},{},false
JiuDou.core.events={on=function(name,fn) events[name]=fn end,emit=function() end}
JiuDou.core.lifecycle={get_id=function() return 1 end}
JiuDou.platform.archive={settle=function()error("archive")end}
JiuDou.platform.sync={send_sync_data=function(key,s) assert(key=="JD_Evo" and s=="1/47/1|1") end}
api.runMode={dialog={}}
api.evolution={main={tick=function(_,t) awakened=t>=1080 end,awakened=function()return awakened end}}
a.main={boss_spawn=function(id,unit)
    local boss={id=id,unit=unit,nextCast=g.now+4,marks={}}
    g.bosses[id]=boss
    a.disaster.arrive(g,boss)
end}
local function noop() end
j.SetUnitFacing,j.SetCameraPosition,j.SetUnitAcquireRange,j.SetUnitMoveSpeed=noop,noop,noop,noop
j.SetUnitAnimationByIndex=noop
j.SetUnitPosition=function(u,x,y) u.x,u.y=x,y end
function JDTestLog(text)
    assert(not text:find("FAIL"),text)
    print(text)
    if text:find("演示结束") then finished[1]=true end
end
assert(load(src))()
JiuDou.platform.archive.settle()
events["game.running"]({hero_results={{unit=hero}},monster_seed=47})
local old=a.field.effect
a.field.effect=function(model,...)
    hits[model]=(hits[model] or 0)+1
    return old(model,...)
end
for i=1,170 do
    g.now=i*.25
    a.field.set_time(g.now)
    a.disaster.tick(g)
    a.field.cleanup(g.now)
    events["pve.tick"]({elapsed=g.now})
end
assert(hits[a.field.fx.wolfSpirit]==2 and hits[a.field.fx.bossBolt]==1 and hits[a.field.fx.bossRime]==3)
assert(awakened and finished[1] and not next(g.bosses) and #g.zones==0 and a.field.counts()==0)
print("PASS 41s scripted QA, actual disaster scheduler, mocked evolution and unit API")
