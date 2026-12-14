-- Build a pair of isolated candidate maps from pinned V1 packages.
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local function bytes(path)
    local f=assert(io.open(path,'rb'))
    local data=f:read('a');f:close();return data
end
local lib=bytes("Build/vendor/w3x2lni/script/ffi/stormlib.lua")
local mpq=assert(load((lib:gsub("stormlib%.SFileCompactArchive%(self.handle, nil, false%)",""))))()
local function open(file,ro)return assert(mpq.open({string=function()return file end},ro))end
local out="outputs/JiuDou-Visual-V2/"
local replace={}
for _,stem in ipairs({"jdv_sun","jdv_moon"}) do
    for _,tail in ipairs({".mdx","_Portrait.mdx","_body.blp","_trim.blp"}) do
        local k=stem..tail
        local folder=k:match("%.mdx$") and "war3mapModel" or "war3mapTextures"
        local bin=bytes(out.."Build/vendor/assets/"..folder.."New/"..k)
        replace[folder.."\\"..k]=bin
    end
end
local verify_only = (...)=="--verify"
for _,suffix in ipairs({".w3x","-Quicklook.w3x"})do
    local path="outputs/JiuDou-Visual-V1/JiuDou-Visual-V1"..suffix
    local dest=out.."JiuDou-Visual-V2"..suffix
    if not verify_only then
        local file=assert(io.open(dest,"wb"));assert(file:write(bytes(path)));file:close()
        local a=open(dest,false)
        for key,data in pairs(replace)do
            assert(a:has_file(key),key)
            assert(a:save_file(key,data),key)
        end
        a:close()
    end
    local src,verified=open(path,true),open(dest,true)
    local changed,unchanged=0,0
    for key in (assert(src:load_file("(listfile)")).."\n"):gmatch("[^\r\n]+")do
        local data=assert(verified:load_file(key),key)
        if replace[key] then
            assert(data==replace[key],key)
            local before=assert(src:load_file(key),key)
            local dir,leaf=key:match("^([%w_]+)\\(.+)$")
            assert(before==bytes("Build/vendor/assets/"..dir.."New/"..leaf),"Unexpected V1 preview bytes: "..key)
            assert(data~=before,"No visual change: "..key)
            if key:find(".mdx",1,true)then
                assert(data:sub(1,8)=="MDLXVERS" and string.unpack("<I4",data,13)==800)
                for tex in data:gmatch("war3mapTextures\\(jdv_[%w_]+%.blp)")do
                    local p="war3mapTextures\\"..tex
                    assert(assert(verified:load_file(p))==assert(replace[p]),tex)
                end
            end
            changed=changed+1
        else
            assert(src:load_file(key)==data,key)
            unchanged=unchanged+1
        end
    end
    assert(changed==8 and unchanged==(suffix==".w3x" and 424 or 425),"list incomplete")
    assert(not verified:has_file("study.lua"))
    assert(verified:has_file("qa.lua")==(suffix~=".w3x"))
    local u=assert(verified:load_file("war3map.w3u"))
    assert(select(2,u:gsub("jdv_sun%.mdx",""))==1 and select(2,u:gsub("jdv_moon%.mdx",""))==20)
    print("PASS",dest,changed,"checked replacements,",unchanged,"identical other listed entries, 1 + 20 references")
    verified:close();src:close()
end
