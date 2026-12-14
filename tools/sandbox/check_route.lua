-- Read only. Reject normal and unrelated packages before a guest can launch them.
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local path=...
local a=assert(require("ffi.stormlib").open({string=function()return path end},true))
local core=assert(a:load_file("core.lua"))
local qa=assert(a:load_file("qa.lua"),"Expected an isolated Visual test copy")
assert(core:find('QAHero="H0N0"',1,true) and core:find('BOOT Visual',1,true),"Unexpected QA route")
assert(qa:find("archive.settle=function() end",1,true),"Missing QA settlement guard")
local archive=assert(a:load_file("projects\\JiuDou\\scripts\\globals\\jiudou\\platform\\archive.lua"))
assert(archive:find("local WRITE_PRODUCTION = false",1,true),"Production guard missing")
assert(qa:find("VISUAL ",1,true) and qa:find("evo.awakened",1,true),"Wrong scenario")
a:close()
print("PASS isolated Visual QA, production writes and settlement disabled")
