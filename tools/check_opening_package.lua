-- 对指定独立地图做只读核验，防止漏打模型、载入资源或带入测试入口。
-- 第二个参数为 PowerShell 在当前工作树生成的脚本相对路径清单。
local path,list=...
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local mpq=require("ffi.stormlib")
local a=assert(mpq.open({string=function()return path end},true))
assert(not a:has_file("qa.lua") and not a:has_file("study.lua"), "Test instrumentation in base map")
local function verify(key,source)
    local data=assert(a:load_file(key),key)
    local f=assert(io.open(source,"rb"),source)
    local expected=f:read("a")
    f:close()
    assert(data==expected,key.." mismatch")
    if not key:match("%.lua$") then print("PASS",key,#data) end
    return data
end
for _,m in ipairs({"jd_warning_arrow","jd_warning_ring","jd_thunder_hit","jd_frost_hit"}) do
    verify("war3mapModel\\"..m..".mdx","Build/vendor/assets/war3mapModel/effect/"..m..".mdx")
end
verify("war3mapTextures\\jd_fx_atlas.blp","Build/vendor/assets/war3mapTextures/jd_fx_atlas.blp")
verify("UI\\loading\\LoadingScreen.mdx","Build/projects/JiuDou/assets/ui/loading/LoadingScreen.mdx")
verify("map-loading-forest-v1.blp","Build/projects/JiuDou/assets/ui/loading/map-loading-forest-v1.blp")
verify("war3mapMap.blp","Build/projects/JiuDou/assets/ui/minimap/war3mapMap.blp")
local textures,models,images={},{},{}
local portraits={jdv_moon=true,jdr_bull=true,jdr_flame=true,jdr_chaos=true,
    jdr_queen=true,jdr_frost=true,jdr_archer=true}
for line in io.lines("Build/projects/JiuDou/assets/Model.lua") do
    local kind,name=line:match('assets_model%("(%w+)/(jd[vr]_%w+)"')
    if name then
        local function check(stem)
            local key="war3mapModel\\"..stem..".mdx"
            local data=verify(key,"Build/vendor/assets/war3mapModel/"..kind.."/"..stem..".mdx")
            assert(data:sub(1,8)=="MDLXVERS" and string.unpack("<I4",data,13)==800)
            for tex in data:gmatch("war3mapTextures\\([%w_%-]+%.blp)") do
                if not textures[tex] then
                    local t="war3mapTextures\\"..tex
                    local blp=verify(t,"Build/vendor/assets/war3mapTextures/"..tex)
                    assert(blp:sub(1,4)=="BLP1")
                    if tex=="jdv_flare.blp" or tex=="jdv_prism.blp" then
                        assert(string.unpack("<I4",blp,9)==8 and string.unpack("<I4",blp,21)==3,
                            "V1 effects require a separate alpha plane: "..tex)
                    end
                    textures[tex]=true
                end
            end
            models[stem]=true
        end
        check(name)
        if portraits[name] then check(name.."_Portrait") end
    end
end
for _,p in ipairs({"portraits/h0n0","portraits/jdv_sun","skills/a0n1","skills/a0n2","skills/a0n3","skills/a0n4"}) do
    local path="war3mapImage/selectHero/"..p..".blp"
    verify(path:gsub("/","\\"),"Build/vendor/assets/"..path)
    images[p]=true
end
for _,ext in ipairs({"w3e","shd","wpm","w3r","doo"}) do
    local key="war3map."..ext
    verify(key,"Build/projects/JiuDou/w3x/map/"..key)
end
-- 原生地面遗物需要独立句柄，验包时同时核对数据编号、名称和右键提示。
do
    local items=assert(a:load_file("war3map.w3t"))
    local data=dofile("Build/projects/JiuDou/scripts/globals/config/items.lua")
    local catalog=assert(loadfile("Build/projects/JiuDou/scripts/globals/jiudou/gameplay/adventure/catalog.lua","t",
        setmetatable({JiuDou={publish=function() end}},{__index=_G})))()
    local pos=1
    local function read(fmt)
        local value
        value,pos=string.unpack("<"..fmt,items,pos)
        return value
    end
    assert(read("I4")==2)
    local seen={}
    for group=1,2 do
        for i=1,read("I4") do
            local parent,id=read("c4"),read("c4")
            local fields={}
            for j=1,read("I4") do
                local key,kind=read("c4"),read("I4")
                fields[key]=read(kind==3 and "z" or kind==0 and "i4" or "f")
                read("c4")
            end
            if id:match("^IR%d%d$") then
                local n=tonumber(id:sub(3))
                local row=assert(catalog.items[n],id)
                assert(not seen[n] and parent=="tint" and fields.iabi=="ARL0",id)
                assert(fields.unam==row[1] and fields.ides==row[2] and fields.utub:find("右键拾取",1,true),id)
                assert(data[id].powerup==1 and data[id].isEquipment==0 and data[id].perishable==1,id)
                seen[n]=true
            end
        end
    end
    for n=1,36 do assert(seen[n],"missing native relic "..n) end
    print("PASS 36 native right-click relics")
end
local units=assert(a:load_file("war3map.w3u"))
assert(not units:find("jdv_sun.mdx",1,true) and not a:has_file("war3mapModel\\jdv_sun.mdx"),
    "stale Houyi model")
for _,name in ipairs({"jdv_moon.mdx","jdv_shot.mdx","jdv_quill.mdx","jdv_sun.blp"}) do
    local _,count=units:gsub(name:gsub("%.","%%."),"")
    print("Object data",name,count)
    assert(count==(name=="jdv_moon.mdx" and 20 or 1),name)
end
local function count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
assert(count(models)==27+25 and count(textures)==10+27 and count(images)==6)
-- 直接读取物编，逐个核对单位 ID、模型和缩放，避免变体互换后总数仍然正确。
local roster={
    H0N0="houyi",H0B0="bull",B2M1="flame",B5M1="chaos",B6M1="faceless",B7M1="reaper",B8M1="queen",
    E1M1="ape",E2M1="monk",E4M1="wrath",E5M1="blood",E6M1="dream",E7M1="knight",E8M1="frost",E9M1="abyss",
    G0M1="gold",X0M1="fencer",
}
for tier=1,9 do
    roster["N"..tier.."M1"]="guard"
    roster["N"..tier.."R1"]="archer"
end
local config=dofile("Build/projects/JiuDou/scripts/globals/config/units.lua")
local seen={}
local version,pos=string.unpack("<I4",units)
assert(version==2,"unsupported war3map.w3u version")
for group=1,2 do
    local total
    total,pos=string.unpack("<I4",units,pos)
    for i=1,total do
        local parent,custom,n
        parent,custom,n,pos=string.unpack("<c4c4I4",units,pos)
        local id=group==1 and parent or custom
        local fields={}
        for j=1,n do
            local key,kind
            key,kind,pos=string.unpack("<c4I4",units,pos)
            local format=kind==3 and "z" or (kind==0 and "<i4" or "<f")
            fields[key],pos=string.unpack(format,units,pos)
            pos=pos+4 -- 字段结束标记
        end
        local row=config[id]
        local base=row and (row.baseUnitId or id)
        if roster[base] then
            local stem="jdr_"..roster[base]
            assert(models[stem] and row.file=="war3mapModel\\"..stem..".mdx" and fields.umdl==row.file,id)
            assert(fields.usca and math.abs(fields.usca-row.modelScale)<1e-5,id.." scale")
            seen[base]=(seen[base] or 0)+1
        else
            assert(not (fields.umdl or ""):find("jdr_",1,true),"unexpected replacement "..id)
        end
    end
end
assert(pos==#units+1)
for base in pairs(roster) do
    assert(seen[base]==(base:sub(1,1)=="H" and 1 or 20),base.." variant count")
end
print("PASS unit models and scale",count(seen),"base units")
assert(loadfile("tools/check_percentage_fields.lua"))(a)
assert(a:load_file("core.lua"):find("gameplay.adventure.forest",1,true))
print("PASS visual",count(models),count(textures),count(images))
local w3i=assert(a:load_file("war3map.w3i"))
assert(w3i:lower():find("ui\\loading\\loadingscreen.mdx",1,true),"custom loading path not set")
assert(#assert(a:load_file("fonts.ttf"))>0,"missing bundled font")
print("PASS W3I references custom loading model, bundled font present")
local n=0
for k in io.lines(list) do
    if k:match("%.lua$") then
        verify(k,"Build/"..k)
        assert(load(a:load_file(k),k))
        n=n+1
    end
end
assert(n>0,"no scripts listed")
print("PASS scripts",n,"no QA module")
local core=assert(a:load_file("core.lua"))
for _,module in ipairs({"platform.archive","platform.archive_codec","platform.archive_schema","platform.kk_adapter",
    "gameplay.meta.cultivation","gameplay.meta.heroes","gameplay.meta.achievements","gameplay.meta.panel",
    "platform.seal_store","gameplay.seal.rules","gameplay.seal.main","gameplay.seal.boss","gameplay.seal.panel",
    "gameplay.event.rules","gameplay.event.appearance","platform.settlement","platform.eligibility","gameplay.runMode.contribution","gameplay.runMode.result_panel","platform.kk","platform.kk_panel","gameplay.runMode.balance","gameplay.runMode.main",
    "gameplay.rogue.talents","gameplay.adventure.catalog","gameplay.adventure.relics","gameplay.adventure.relic_panel"}) do
    assert(core:find("scripts.globals.jiudou."..module..'"',1,true),"not loaded: "..module)
end
local archive=assert(a:load_file("projects\\JiuDou\\scripts\\globals\\jiudou\\platform\\archive.lua"))
assert(archive:find("local WRITE_PRODUCTION = false",1,true),"candidate must not write live progress")
for i=1,4 do
    local icon="war3mapImage\\selectHero\\skills\\a0b"..i..".blp"
    assert(a:has_file(icon),icon)
end
print("PASS D modules, production guard, bull icons")
local prefix="vendor\\assets\\war3mapUI\\"
for _,script in ipairs({"controls","view"}) do
    local name=prefix.."jiudou_select_hero\\scripts\\"..script..".lua"
    assert(load(verify(name,"Build/"..name),name))
end
for _,image in ipairs({"active","body"}) do assert(a:has_file("UI\\JiuDou\\"..image..".blp")) end
for _,kit in ipairs({"jiudou_select_hero","jiudou_combat","jiudou_rogue_reward","jiudou_equipment_tooltip","jiudou_skill_tooltip"}) do
    local key=prefix..kit.."\\main.lua"
    assert(load(verify(key,"Build/"..key),key))
    assert(core:find("war3mapUI."..kit..".main",1,true),"not loaded: "..kit)
    print("PASS UI",kit)
end
a:close()

