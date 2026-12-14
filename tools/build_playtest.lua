-- 观察副本保留正常载入、模式、选将、时钟和所有玩家操作。禁用内测控制台。
local map,mode,dest=...
assert(mode=="blind" or mode=="coop","Expected blind or coop")
assert(dest and dest:match("%.w3x$"),"Choose a new .w3x path")
local a,get,replace,gp,write,core,mpq=assert(loadfile("tools/playtest_copy.lua"))(map,dest)
local function edit(path,match,value)
    write(path,replace(assert(a:load_file(path)),match,value))
end
local function insert(path,match,extra)
    edit(gp..path,match,match.."\n    "..extra)
end
if mode=="blind" then
    insert("selectHero\\main.lua","local candidates = draw_candidates(nil)",
        '    if not contains_rawcode(candidates,"H0N0") then candidates[1]="H0N0" end')
    insert("domain\\panel.lua","function module.ping_region(player, region)",
        'JDStudy.record("PING",region.id,region.key,region.guardian and "guardian" or "region")')
    insert("domain\\main.lua","region.guardian = guardian",'JDStudy.record("GUARDIAN",region.id)')
    insert("domain\\main.lua","region.captured = true",'JDStudy.record("CAPTURE",region.id,region.key)')
    insert("rogue\\main.lua","state.owned[effect_id] = new_level",'JDStudy.record("UPGRADE",effect_id,new_level)')
    insert("evolution\\main.lua","state.branch = choice",'JDStudy.record("BRANCH",choice)')
    insert("runMode\\match.lua","participant.deaths = participant.deaths + 1",
        '        JDStudy.record("DEATH",participant.deaths)')
    insert("runMode\\match.lua","summary.reason = reason",'JDStudy.stop(reason)')
else
    -- 提取与现有每 720 帧摘要完全相同的表达式，避免额外读写玩法状态。
    local path=gp.."runMode\\pve.lua"
    local code=assert(a:load_file(path))
    local expr=assert(code:match('print%("PVE 对照 " %.%. (monster%.get_state_summary%(%)%s+.-player_summary%(heroes%))%)'))
    edit(path,"local scope = lifecycle.acquire(\"pve.rules\")",
        'local scope = lifecycle.acquire("pve.rules")\n    JDStudy.snapshot=function() return '..expr..' end')
    insert("runMode\\match.lua","summary.reason = reason",'JDStudy.snap("result")')
    insert("monster\\main.lua",'print("PVE 刷怪状态摘要：" .. module.get_state_summary())','JDStudy.snap("first")')
end
edit("engine\\drive\\debug.lua","['console'] = true","['console'] = false")
write("study.lua","local mode="..string.format("%q",mode).."\n"..get("tools/playtest_observer.lua"))
write("core.lua",replace(core,'require("projects.start")','require("study")\nrequire("projects.start")'))
a:close()
local b=assert(mpq.open({string=function() return dest end},true))
assert(not b:has_file("qa.lua") and b:has_file("study.lua"))
for _,key in ipairs({"war3map.w3i","war3map.j","UI\\loading\\LoadingScreen.mdx"}) do
    assert(b:has_file(key),key)
end
b:close()
print("PASS",mode,dest)
