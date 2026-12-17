-- 由 runmap.bat gm 调用。先校验副本，原始联测包不写入。
local source="Build/.tmp/_test/JiuDou/pack.w3x"
local target=(...) or "outputs/JiuDou-GM/JiuDou-GM.w3x"
local temp=".codex_tmp/gm/local-"..os.time()..".w3x"
local a,get,replace,gp,write,core,mpq=assert(loadfile("tools/playtest_copy.lua"))(source,temp)
assert(not a:has_file("jd_local_gm.lua") and not core:find("jd_local_gm",1,true))
assert(a:load_file("engine\\drive\\debug.lua"):find("LK_DEBUG = true",1,true),"Expected an xlik test package")
local function path(name) return gp..name:gsub("/","\\")..".lua" end
local expected, order={}, {}
local function read(name)
    local key=path(name)
    return expected[key] or assert(a:load_file(key),key)
end
local function stage(key,data)
    if expected[key]==nil then order[#order+1]=key end
    expected[key]=data
end
local function save(key,text)
    assert(load(text,key))
    stage(key,text)
end
dofile("tools/gm/inject.lua")(read,function(name,text) save(path(name),text) end)
-- A hover event can already be queued when the offline GM panels are rebuilt.
local buttonKey="library\\class\\ui\\button.lua"
local button=assert(a:load_file(buttonKey)):gsub("\r\n","\n")
local function guardHighlight(value)
    local call="self._highlight:show("..value..")"
    local updated,count=button:gsub("%s+"..call:gsub("([%.%(%)])","%%%1"),
        "\n            if self._highlight then "..call.." end",1)
    assert(count==1,"GM highlight guard: "..value)
    button=updated
end
guardHighlight("false")
guardHighlight("true")
save(buttonKey,button)
local six=dofile("tools/gm/seal6/package.lua")
six.install(get, read, function(name,data)
    local key=name:match("%.lua$") and name or path(name)
    save(key,data)
end,stage)
save("jd_local_gm.lua",six.runtime(get("tools/gm/runtime.lua")))
save("core.lua",replace(core,'require("projects.start")','require("jd_seal6_rules")\nrequire("jd_local_gm")\nrequire("projects.start")'))

-- 先统计最终新增项，再扩容。两个阶段改写同一 Lua 文件只占原来的条目。
local new_files=0
for _,key in ipairs(order) do
    if not a:has_file(key) then new_files=new_files+1 end
end
local required=a:number_of_files()+new_files
local reserved,err=a:ensure_file_capacity(required)
if not reserved then
    a:close()
    error(string.format("GM MPQ 需要 %d 个条目，扩容失败 (StormLib: %s)",required,tostring(err)),0)
end
for _,key in ipairs(order) do write(key,expected[key]) end
a:close()
local function check(file)
    local b=assert(mpq.open({string=function()return file end},true))
    for key,text in pairs(expected) do assert(b:load_file(key)==text,key) end
    assert(not b:has_file("qa.lua") and b:has_file("war3map.j"))
    b:close()
end
check(temp)
local data=get(temp)
local out=assert(io.open(target,"wb"))
assert(out:write(data))
assert(out:close())
check(target)
print("PASS offline GM package: "..target)
