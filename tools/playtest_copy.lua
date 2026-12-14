-- 仅操作新建的 MPQ 副本，原地图只读。供测试和观察工具复用。
local source,file=...
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local function get(path)
    local f=assert(io.open(path,"rb"))
    local d=f:read("a")
    f:close()
    return d
end
local data=get(source)
assert(data:sub(1,4)=="HM3W" or data:sub(1,3)=="MPQ","map header")
local existing=io.open(file,"rb")
if existing then
    existing:close()
    error("Output already exists, choose another name: "..file)
end
local copy=assert(io.open(file,"wb"))
assert(copy:write(data))
copy:close()
-- Do not compact xlik archives without a full listfile. Unlisted assets would be lost.
local mpq=assert(load((get("Build/vendor/w3x2lni/script/ffi/stormlib.lua"):gsub("stormlib%.SFileCompactArchive%(self.handle, nil, false%)",""))))()
local a=assert(mpq.open({string=function()return file end},false))
local function replace(s,k,t)
    local i,j=s:find(k,1,true)
    assert(i,k)
    return s:sub(1,i-1)..t..s:sub(j+1)
end
local gp="projects\\JiuDou\\scripts\\globals\\jiudou\\gameplay\\"
local function write(key,data)
    if key:match("%.lua$") then assert(load(data,key)) end
    assert(a:save_file(key,data),key)
end
assert(not a:has_file("qa.lua") and not a:has_file("study.lua"),"Expected a clean map")
local core=assert(a:load_file("core.lua"))
return a,get,replace,gp,write,core,mpq
