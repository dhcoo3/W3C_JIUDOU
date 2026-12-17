-- 对指定独立地图做只读核验，防止漏打模型、载入资源或带入测试入口。
-- 第二个参数为 PowerShell 在当前工作树生成的脚本相对路径清单。
local path,list=...
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local mpq=require("ffi.stormlib")
local a=assert(mpq.open({string=function()return path end},true))
assert(not a:has_file("jd_local_gm.lua") and not a:load_file("core.lua"):find("jd_local_gm",1,true),"GM code in normal map")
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
for _,name in ipairs({"archive","seal","festival"}) do
    for _,state in ipairs({"","-hover","-on"}) do
        local key="war3mapUI\\jiudou_combat\\assets\\"..name..state..".blp"
        local data=verify(key,"Build/vendor/assets/"..key)
        assert(data:sub(1,4)=="BLP1" and string.unpack("<I4",data,13)==128 and string.unpack("<I4",data,17)==128,key)
    end
end
for _,m in ipairs({"jd_warning_arrow","jd_warning_ring","jd_thunder_hit","jd_frost_hit"}) do
    verify("war3mapModel\\"..m..".mdx","Build/vendor/assets/war3mapModel/effect/"..m..".mdx")
end
verify("war3mapTextures\\jd_fx_atlas.blp","Build/vendor/assets/war3mapTextures/jd_fx_atlas.blp")
local sweep_id="jd_wukong_sweep"
local sweep_key="war3mapModel\\"..sweep_id..".mdx"
local sweep=verify(sweep_key,"Build/vendor/assets/war3mapModel/effect/"..sweep_id..".mdx")
assert(sweep:sub(1,8)=="MDLXVERS" and sweep:find("Death\0",1,true) and sweep:find("PRE2",1,true))
for _,suffix in ipairs({".blp","_particle.blp"}) do
    local texture=sweep_id..suffix
    local key="war3mapTextures\\"..texture
    assert(sweep:find(key.."\0",1,true),key.." missing from MDX")
    local data=verify(key,"Build/vendor/assets/war3mapTextures/"..texture)
    assert(data:sub(1,4)=="BLP1" and string.unpack("<I4",data,9)==8,key)
end
local impact_id="jd_wukong_dash_impact"
local impact=verify("war3mapModel\\"..impact_id..".mdx","Build/vendor/assets/war3mapModel/effect/"..impact_id..".mdx")
assert(impact:sub(1,8)=="MDLXVERS" and string.unpack("<I4",impact,13)==800)
assert(impact:find("Birth\0",1,true) and impact:find("PRE2",1,true))
verify("UI\\loading\\LoadingScreen.mdx","Build/projects/JiuDou/assets/ui/loading/LoadingScreen.mdx")
verify("map-loading-forest-v1.blp","Build/projects/JiuDou/assets/ui/loading/map-loading-forest-v1.blp")
verify("war3mapMap.blp","Build/projects/JiuDou/assets/ui/minimap/war3mapMap.blp")
local textures,models,images={},{},{}
local portraits={jdv_moon=true,jdr_flame=true,jdr_chaos=true,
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
    local seen, raid_stone={}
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
            elseif id=="IRDS" then
                assert(fields.unam=="吞噬石" and fields.iabi=="ARDS" and fields.iusa==1,id)
                assert((fields.iper or 0)==0 and (fields.ipow or 0)==0 and (fields.iuse or 0)==0,id)
                raid_stone=true
            end
        end
    end
    for n=1,36 do assert(seen[n],"missing native relic "..n) end
    assert(raid_stone and a:load_file("war3map.w3a"):find("ARDS",1,true),"missing raid stone or use ability")
    print("PASS 36 native right-click relics")
end
local units=assert(a:load_file("war3map.w3u"))
assert(not units:find("jdv_sun.mdx",1,true) and not a:has_file("war3mapModel\\jdv_sun.mdx"),
    "stale Houyi model")
for _,name in ipairs({"jdv_moon.mdx","jdv_shot.mdx","jdv_quill.mdx","jdv_sun.blp"}) do
    local _,count=units:gsub(name:gsub("%.","%%."),"")
    print("Object data",name,count)
    assert(count==(name=="jdv_moon.mdx" and 2 or 1),name)
end
local function count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
assert(count(models)==50 and count(textures)==36 and count(images)==6)
assert(not a:has_file("war3mapModel\\jdr_bull.mdx") and not a:has_file("war3mapModel\\jdr_bull_Portrait.mdx"),
    "stale Bull model")
-- 直接读取物编，逐个核对单位 ID、模型和缩放，避免变体互换后总数仍然正确。
local roster={
    H0N0="houyi",B2M1="flame",B5M1="chaos",B6M1="faceless",B7M1="reaper",B8M1="queen",
    E1M1="ape",E2M1="monk",E4M1="wrath",E5M1="blood",E6M1="dream",E7M1="knight",E8M1="frost",E9M1="abyss",
    G0M1="gold",X0M1="fencer",
}
roster.N1M1,roster.N1R1="guard","archer"
local config=dofile("Build/projects/JiuDou/scripts/globals/config/units.lua")
local regions=dofile("Build/projects/JiuDou/scripts/globals/config/regions.lua")
local unitModels={
    H0M0={path="war3mapModel\\jd_hero_mozi.mdx",scale=0.66,textures=8},
    H0B0={path="war3mapModel\\jd_hero_bull.mdx",scale=0.92,textures=7,
        stock={"Textures\\HeroTaurenChieftain.blp"},replaceable={2}},
    H0C0={path="war3mapModel\\jd_hero_kerrigan.mdx",scale=1,textures=1,replaceable={1}},
    uTrC={path="war3mapModel\\jd_equipment_chest.mdx",scale=0.85,textures=2,noPortrait=true,
        stock={"Textures\\Black32.blp","Textures\\Flare.blp"}},
    u0E2={path="war3mapModel\\jd_arthas_frost_wyrm.mdx",scale=0.7,textures=1,
        stock={"ReplaceableTextures\\Weather\\Clouds8x8.blp"},replaceable={1,2},
        portrait={textures=1,stock={"Textures\\Yellow_Glow.blp","units\\Undead\\FrostWyrm\\starfield.blp",
            "ReplaceableTextures\\Weather\\Clouds8x8.blp"},replaceable={1}}},
}
local regional,checkedModels={},{}
for id=1,9 do
    local row=assert(regions["Map_Block_"..id])
    assert(not regional[row.meleeObject] and not regional[row.rangedObject])
    regional[assert(row.meleeObject)]="melee"
    regional[assert(row.rangedObject)]="ranged"
end
local function check_unit_model(path,unitModel)
    local stem=assert(path:match("^war3mapModel\\(jd_[%w_]+)%.mdx$"),path)
    if checkedModels[stem] then return end
    checkedModels[stem]=true
    for _,suffix in ipairs({"","_Portrait"}) do
        local key="war3mapModel\\"..stem..suffix..".mdx"
        local source="Build/vendor/assets/war3mapModel/unit/"..stem..suffix..".mdx"
        local local_file=io.open(source,"rb")
        if local_file then
            local_file:close()
            local data=verify(key,source)
            assert(data:sub(1,4)=="MDLX",key)
            local pos,custom,stock,replaceable=5,0,{},{}
            local camera=false
            while pos<=#data do
                local tag,size,start=string.unpack("<c4I4",data,pos)
                if tag=="CAMS" then camera=size>0 end
                if tag=="TEXS" then
                    for p=start,start+size-268,268 do
                        local ref=data:sub(p+4,p+263):match("^[^%z]*")
                        if ref:match("^war3mapTextures\\") then
                            verify(ref,"Build/vendor/assets/"..ref:gsub("\\","/"))
                            custom=custom+1
                        elseif ref=="" then
                            local slot=string.unpack("<I4",data,p)
                            replaceable[#replaceable+1]=slot
                        else
                            stock[#stock+1]=ref
                        end
                    end
                end
                pos=start+size
            end
            if unitModel then
                local expected=suffix=="_Portrait" and unitModel.portrait or unitModel
                assert(custom==expected.textures and #stock==#(expected.stock or {})
                    and #replaceable==#(expected.replaceable or {}),key.." textures")
                for i,ref in ipairs(stock) do assert(ref==expected.stock[i],key.." stock texture "..ref) end
                for i,slot in ipairs(replaceable) do assert(slot==expected.replaceable[i],key.." replaceable texture") end
                if suffix=="_Portrait" then assert(camera,key.." portrait camera") end
            end
        else
            assert(suffix~="" and (not unitModel or unitModel.noPortrait),source)
        end
    end
end
local seen,physical={},{}
local version,pos=string.unpack("<I4",units)
assert(version==2,"unsupported war3map.w3u version")
for group=1,2 do
    local total
    total,pos=string.unpack("<I4",units,pos)
    for i=1,total do
        local parent,custom,n
        parent,custom,n,pos=string.unpack("<c4c4I4",units,pos)
        local id=group==1 and parent or custom
        physical[id]=true
        local fields={}
        for j=1,n do
            local key,kind
            key,kind,pos=string.unpack("<c4I4",units,pos)
            local format=kind==3 and "z" or (kind==0 and "<i4" or "<f")
            fields[key],pos=string.unpack(format,units,pos)
            pos=pos+4 -- 字段结束标记
        end
        local row=config[id]
        if regional[id] then
            assert(row and fields.umdl==row.file,id.." regional model")
            if row.file:match("^war3mapModel\\jd_z") then check_unit_model(row.file) end
            if regional[id]=="ranged" then
                assert(fields.ua1w=="missile" and fields.ua1z==900 and fields.umh1==1,id.." native missile")
                assert(fields.ua1m and fields.ua1m:match("^Abilities\\Weapons\\"),id.." native projectile asset")
            end
        end
        local base=row and (row.baseUnitId or id)
        if roster[base] then
            local stem="jdr_"..roster[base]
            assert(models[stem] and row.file=="war3mapModel\\"..stem..".mdx" and fields.umdl==row.file,id)
            assert(fields.usca and math.abs(fields.usca-row.modelScale)<1e-5,id.." scale")
            seen[base]=(seen[base] or 0)+1
        elseif unitModels[id] then
            local unitModel=unitModels[id]
            assert(fields.umdl==unitModel.path,id.." model")
            local scale=fields.usca or (id=="H0C0" and parent=="Hblm" and 1)
            assert(scale and math.abs(scale-unitModel.scale)<1e-5,id.." scale")
            if id~="uTrC" then
                assert(row and row.file==unitModel.path and row.modelScale==unitModel.scale,id.." configured model")
            end
            check_unit_model(unitModel.path,unitModel)
            seen[id]=1
        elseif id=="H0E0" then
            local path=assert(fields.umdl,id.." model path")
            assert(row and path==row.file,id.." model path differs from config")
            local model=verify(path:gsub("%.[Mm][Dd][LlXx]$", "")..".mdx",
                "Build/vendor/assets/war3mapModel/unit/Arthas_v2.mdx")
            assert(model:sub(1,4)=="MDLX" and model:find("CAMS",1,true),id.." model or portrait camera missing")
            seen[id]=1
        elseif id=="uRaB" then
            assert(row and not row.baseUnitId and fields.umdl==config.B1M1.file and fields.unam=="突袭首领",id)
            seen[id]=1
        else
            assert(not (fields.umdl or ""):find("jdr_",1,true),"unexpected replacement "..id)
        end
    end
end
assert(pos==#units+1)
assert(seen.uRaB,"missing native raid boss")
assert(seen.H0E0,"missing Arthas model check")
seen.uRaB=nil
seen.H0E0=nil
for base in pairs(roster) do
    assert(seen[base]==1,base.." physical count")
end
for id in pairs(unitModels) do
    assert(seen[id]==1,id.." physical count")
end
local monsterTemplates={}
for id,row in pairs(config) do
    if row.baseUnitId then
        local template=row.spawnRawcode or id
        assert(physical[template],id.." missing shared object")
        assert(template==id or not physical[id],id.." logical variant leaked into map objects")
        monsterTemplates[template]=true
    end
end
for id in pairs(regional) do
    assert(physical[id],id.." missing regional object")
    monsterTemplates[id]=true
end
assert(count(regional)==18 and count(monsterTemplates)==38,"PVE physical count")
assert(count(checkedModels)==14,"regional and unit external model count")
print("PASS",count(monsterTemplates),"PVE native templates")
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
    "gameplay.meta.cultivation","gameplay.meta.heroes","gameplay.meta.items","gameplay.meta.achievements","gameplay.meta.panel",
    "platform.seal_store","gameplay.seal.rules","gameplay.seal.main","gameplay.seal.boss","gameplay.seal.panel",
    "gameplay.event.rules","gameplay.event.appearance","platform.settlement","platform.eligibility","gameplay.runMode.contribution","gameplay.runMode.result_panel","platform.kk","platform.kk_panel","gameplay.runMode.balance","gameplay.runMode.main",
    "gameplay.rogue.talents","gameplay.adventure.catalog","gameplay.adventure.relics","gameplay.adventure.relic_panel",
    "gameplay.raid.main","gameplay.raid.boss","gameplay.raid.panel"}) do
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

