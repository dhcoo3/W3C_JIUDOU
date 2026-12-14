-- Stage only the non-saving copy created by verify_visual.ps1. Preserve the QA bootstrap.
local path=...
assert(path:match("^%.codex_tmp/visual%-sandbox/%x+/in/Visual%.w3x$"))
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local function read(p)
    local f=assert(io.open(p,"rb"))
    local bytes=f:read("a")
    f:close()
    return bytes
end
-- Keep unlisted files, as in effect_probe.lua.
local lib=read("Build/vendor/w3x2lni/script/ffi/stormlib.lua")
local mpq=assert(load((lib:gsub("stormlib%.SFileCompactArchive%(self.handle, nil, false%)",""))))()
local function open(ro) return assert(mpq.open({string=function() return path end},ro)) end
local a=open(false)
local src=assert(a:load_file("qa.lua"))
local prefix=assert(src:match("^(.-)local j,core,api=J%.Common,JiuDou%.core,JiuDou%.gameplay"))
assert(prefix:find("archive.settle=function() end",1,true))
assert(src:find("evo.awakened",1,true) and not src:find("FX_SAMPLE",1,true))
local payload=prefix..read("tools/sandbox/actor_scene.lua")
assert(load(payload))
assert(a:save_file("qa.lua",payload))
a:close()
local b=open(true)
assert(b:load_file("qa.lua")==payload)
b:close()
print("PASS private non-saving actor scene")
