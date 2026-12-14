-- An optional display-only pass. Append staging cues only to the private QA copy.
local file=...
assert(file:match("^%.codex_tmp/visual%-sandbox/%x+/in/Visual%.w3x$"))
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
-- Same non-compacting writer as tools/playtest_copy.lua. Keep unlisted MPQ entries intact.
local f=assert(io.open("Build/vendor/w3x2lni/script/ffi/stormlib.lua","rb"))
local mpq=assert(load((f:read("a"):gsub("stormlib%.SFileCompactArchive%(self.handle, nil, false%)",""))))()
f:close()
local a=assert(mpq.open({string=function()return file end},false))
local src=assert(a:load_file("qa.lua"))
assert(src:find("archive.settle=function() end",1,true) and not src:find("FX_SAMPLE",1,true))
local extra=[[
-- FX_SAMPLE: directly play imported assets in a clearing, independent of damage logic.
do
    local samples={"bolt","rime","sunrise","trace","burst","eclipse","ascend","return","spirit"}
    local x,y=-50,4260
    core.events.on("pve.tick",function(clock)
        local t=clock.elapsed
        if not hero or t<1 or t>=37 then return end
        local index=math.floor((t-1)/4)+1
        local age=(t-1)%4
        if age==0 then
            j.SetCameraPosition(x,y)
            JDTestLog("FX_SAMPLE "..samples[index].." t="..t)
        end
        if age==0.5 or age==1.5 or age==2.5 then
            field.effect("war3mapModel\\jdv_"..samples[index]..".mdx",x,y)
        end
    end,-30)
end
]]
local payload=src.."\n"..extra
assert(load(payload))
assert(a:save_file("qa.lua",payload))
a:close()
local read=assert(mpq.open({string=function()return file end},true))
assert(read:load_file("qa.lua")==payload)
read:close()
print("PASS private display-only effect probe")
