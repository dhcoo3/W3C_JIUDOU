-- Keep the real dialogs on screen long enough for guest frames. Only the private
-- QA copy is writable. All six Visual phases and the normal asset paths are retained.
local file=...
assert(file:match("^%.codex_tmp/visual%-sandbox/%x+/in/Visual%.w3x$"))
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
-- xlik does not list every MPQ entry. Do not compact a partially listed map.
local f=assert(io.open("Build/vendor/w3x2lni/script/ffi/stormlib.lua","rb"))
local mpq=assert(load((f:read("a"):gsub("stormlib%.SFileCompactArchive%(self.handle, nil, false%)",""))))()
f:close()
local function open(readonly)
    return assert(mpq.open({string=function()return file end},readonly))
end
local function replace(src, needle, value)
    local i,j=src:find(needle,1,true)
    assert(i and not src:find(needle,j+1,true), "Expected one QA hook: "..needle)
    return src:sub(1,i-1)..value..src:sub(j+1)
end
local a=open(false)
local key="projects\\JiuDou\\scripts\\globals\\jiudou\\gameplay\\selectHero\\main.lua"
local qa=assert(a:load_file("qa.lua"))
assert(qa:find("archive.settle=function() end",1,true) and not qa:find("UI_SAMPLE",1,true))
qa=replace(qa,'api.runMode.dialog.show_root=function(cb) cb({category="PVE",name="普通模式",modeId=1,level=1}) end',[[
local dialog=api.runMode.dialog
local display=dialog.show_root
dialog.show_root=function(cb)
    JDTestLog("UI_SAMPLE mode")
    local visible=true
    local function hide()
        if visible then visible=false dialog.close() end
    end
    -- A single-player native dialog can pause the simulation clock. The frame
    -- clock can dismiss it, but only the simulation timer starts gameplay.
    japi.AsyncExecDelay(200,nil,hide)
    core.timer.after(4,function()
        hide()
        cb({category="PVE",name="普通模式",modeId=1,level=1})
    end)
    display(function() end)
end
core.events.on("game.running",function()
    local attributes=JiuDou.module("gameplay.hero.ui.attributes")
    core.timer.after(0.20,function()
        assert(attributes.toggle())
        JDTestLog("UI_SAMPLE attributes")
    end)
    core.timer.after(3.50,function()
        assert(attributes.toggle())
        JDTestLog("UI_SAMPLE battle")
    end)
end)
]])
local selectHero=replace(assert(a:load_file(key)),
    "JiuDou.core.timer.after(0.25,function() send_pick(0,QAHero) end)",
    'JDTestLog("UI_SAMPLE select")\n    JiuDou.core.timer.after(6,function() send_pick(0,QAHero) end)')
assert(load(qa))
assert(load(selectHero))
assert(a:save_file("qa.lua",qa))
assert(a:save_file(key,selectHero))
a:close()
local b=open(true)
assert(b:load_file("qa.lua")==qa and b:load_file(key)==selectHero)
b:close()
print("PASS isolated UI probe: mode, selection, attributes, battle")
