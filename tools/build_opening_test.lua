-- Run from the project root. Read a clean xlik -t! package and create a separate QA copy.
-- Never open the source for writing. The test bypasses the loading screen and hero/mode dialogs.
local source,case,suffix,comparison=...
-- 普通 1 正常局。四名英雄、两个分支、三个种子的全部参数由 summarize_balance.py --matrix 列出。
local trialHero,trialBranch,trialSeed=case:match("^Balance(H0[NWBE]0)B([12])S(%d+)$")
assert(comparison==nil or comparison=="late-drops" and trialHero,"late-drops requires a Balance case")
if trialHero then
    assert(({["328732123"]=true,["107"]=true,["109"]=true})[trialSeed],"Unknown trial seed")
end
local visual=case=="Visual"
local routes={Visual=1,ThunderRun=1,FrostRun=2,ReviveRun=0,LoadRun=3,UiRun=4,Endurance=1,
    Monkey1=1,Monkey2=2,Bull1=1,Bull2=2,Ice1=1,Ice2=2,Disaster=0,Workshop=0,RunMonkey=1,RunBull=1,RunIce=2}
local scene=({Monkey="H0W0",Bull="H0B0",Ice="H0E0",Disaster="H0N0"})[case:match("^%a+")]
local branch=assert(tonumber(trialBranch) or routes[case],"Unknown test scenario")
local workshop=case=="Workshop"
local roster=({RunMonkey="H0W0",RunBull="H0B0",RunIce="H0E0"})[case]
local endurance=case=="Endurance" or trialHero~=nil
if suffix then
    assert(suffix:match("^[a-zA-Z0-9]+$") and #suffix<=16,"Use a short alphanumeric run ID")
    case=case..suffix
end
if comparison then case=case.."LateDrops" end
local hero=trialHero or scene or roster or "H0N0"
local file=".codex_tmp/opening-tests/"..case..".w3x"
local a,get,replace,gp,write,core,mpq=assert(loadfile("tools/playtest_copy.lua"))(source,file)
if comparison then
    local path=gp.."runMode\\main.lua"
    write(path,replace(assert(a:load_file(path)),"equipment.start(hero_results, monster_seed)",
        "equipment.start(hero_results, monster_seed, true)"))
end
local selectpath=gp.."selectHero\\main.lua"
local selectsrc=assert(a:load_file(selectpath))
selectsrc=replace(selectsrc,"local candidates = draw_candidates(nil)",[[local candidates = draw_candidates(nil)
        if not contains_rawcode(candidates,QAHero) then candidates[1]=QAHero end]])
selectsrc=replace(selectsrc,"start_timer(current_session)",[[start_timer(current_session)
    JiuDou.core.timer.after(0.25,function() send_pick(0,QAHero) end)]])
selectsrc=replace(selectsrc,"local monster_seed = random_integer(1, 2147483646)","local monster_seed = "..(trialSeed or "328732123"))
selectsrc=replace(selectsrc,"local block_index = random_integer(1, #config.SPAWN_BLOCKS)","local block_index = 2")
selectsrc=replace(selectsrc,"positionX = random_integer(minimum_x, maximum_x)","positionX = -1650")
selectsrc=replace(selectsrc,"positionY = random_integer(minimum_y, maximum_y)","positionY = 5650")
write(selectpath,selectsrc)
local debugPath="engine\\drive\\debug.lua"
write(debugPath,replace(a:load_file(debugPath),"['console'] = true","['console'] = false"))
local logger=[[
function JDTestLog(value)
    local f=io.open("Logs\\Run]]..case..[[.txt","a")
    if f then f:write(tostring(value),"\n") f:close() end
end
function print(...)
    local parts={}
    for i=1,select("#",...) do parts[i]=tostring(select(i,...)) end
    JDTestLog(table.concat(parts," "))
end
JDTestLog("BOOT ]]..case..[[")
JDTestLog("JD_DROPS ]]..(comparison or "default")..[[")
]]
core=replace(core,'require("engine.drive.debug")','require("engine.drive.debug")'.."\n"..logger)
core=replace(core,'require("projects.start")',string.format('QAHero=%q; QABranch=%s\nrequire("qa")\nrequire("projects.start")',hero,branch))
write("core.lua",core)
local bot=visual and "opening_visual" or workshop and "opening_workshop" or roster and "opening_roster" or scene and "opening_mechanics" or ({[0]="opening_revive",[3]="opening_load",[4]="opening_ui"})[branch] or "opening_bot"
local prefix="if JiuDou.platform.archive then JiuDou.platform.archive.settle=function() end end\n"
    .."local QALong="..tostring(endurance).."\nlocal QATrial="..(trialSeed or "nil").."\n"
write("qa.lua",prefix..get("tools/"..bot..".lua"))
local w3i=a:load_file("war3map.w3i")
if w3i:find("LoadingScreen",1,true) then
    write("war3map.w3i",replace(w3i,"ui\\loading\\LoadingScreen.mdx",""))
end
print(file,hero,branch,a:number_of_files())
a:close()
local b=assert(mpq.open({string=function()return file end},true))
for _,k in ipairs({"qa.lua","core.lua",selectpath,"war3map.j","war3map.w3i"}) do assert(b:has_file(k),k) end
b:close()
