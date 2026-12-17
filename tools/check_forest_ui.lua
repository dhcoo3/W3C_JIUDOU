-- 从仓库根目录执行，参数为 -t! 生成的地图。只读检查贴图、原生映射和 UIKit 装载。
local path = assert(..., "pass the path of the test map")
package.path = "Build/vendor/w3x2lni/script/?.lua;" .. package.path
package.cpath = "Build/vendor/w3x2lni/bin/?.dll;" .. package.cpath
local map = assert(require("ffi.stormlib").open({string = function() return path end}, true))
local function same(key, source)
    local f = assert(io.open(source, "rb"))
    local data = f:read("a")
    f:close()
    assert(map:load_file(key) == data, "missing or outdated: " .. key)
    return data
end

-- 编辑器生成的小地图是单层 JPEG BLP，不适用下方调色板 UI 的格式检查。
local minimap = same("war3mapMap.blp", "Build/projects/JiuDou/assets/ui/minimap/war3mapMap.blp")
local tag, encoding, _, width, height = string.unpack("<c4I4I4I4I4", minimap)
local offset = string.unpack("<I4", minimap, 29)
local size = string.unpack("<I4", minimap, 93)
assert(tag == "BLP1" and encoding == 0 and width == 256 and height == 256, "bad minimap")
assert(minimap:sub(161,162) == "\255\216" and size > 0 and offset + size <= #minimap, "incomplete minimap")
print("PASS native minimap", width, height)

-- 选将卡和原生英雄栏使用不同的头像，必须同时核对物编中的自定义资源。
local units = assert(map:load_file("war3map.w3u"))
local seen = {}
for asset in units:gmatch("war3map[%w_%.\\]+") do
    if not seen[asset] then
        assert(map:has_file(asset), "missing unit asset: " .. asset)
        seen[asset] = true
    end
end
for _, name in ipairs({"jdv_sun", "jdv_moon", "jdv_shot"}) do
    local stem = "war3mapModel\\" .. name
    if seen[stem .. ".mdx"] then
        local function check_model(file)
            local model = assert(map:load_file(file), file)
            assert(model:sub(1,8) == "MDLXVERS", file)
            for tex in model:gmatch("war3mapTextures\\[%w_%-]+%.blp") do
                assert(map:has_file(tex), "missing model texture: " .. tex)
            end
        end
        check_model(stem .. ".mdx")
        if name ~= "jdv_shot" then check_model(stem .. "_Portrait.mdx") end
    end
end
print("PASS unit assets, portraits and model textures")

local count = 0
local function texture(key, source, size)
    local data = same(key, source)
    local tag, compression, alpha, w, h = string.unpack("<c4I4I4I4I4", data)
    assert(tag == "BLP1" and compression == 1 and alpha == (size and 0 or 8), key)
    if size then assert(w == size and h == size, key .. " HD dimensions") end
    assert(w > 0 and h > 0 and (w & (w-1)) == 0 and (h & (h-1)) == 0, key)
    local offset = 1180
    for i = 0, 15 do
        local length = w*h*(alpha == 8 and 2 or 1)
        assert(string.unpack("<I4", data, 29+i*4) == offset, key .. " mip offset")
        assert(string.unpack("<I4", data, 93+i*4) == length, key .. " mip length")
        offset = offset + length
        if w == 1 and h == 1 then break end
        w, h = math.max(1, w//2), math.max(1, h//2)
    end
    assert(offset == #data and w == 1 and h == 1, key)
    count = count + 1
end

-- 打包会排序并重写换行符。按 CustomSkin 段的键值核验。
local skin = assert(map:load_file("war3mapSkin.txt"))
local section, actual = nil, {}
for line in skin:gmatch("[^\r\n]+") do
    section = line:match("^%[(.+)%]") or section
    local key, value = line:match("^([^=]+)=(.+)$")
    if section == "CustomSkin" and key then actual[key] = value end
end
for line in io.lines("Build/projects/JiuDou/w3x/map/war3mapSkin.txt") do
    local key, value = line:match("^([^=]+)=(.+)$")
    if key then assert(actual[key] == value, "bad CustomSkin mapping: " .. key) end
end
local shared = {}
for _, name in ipairs({"active","body","button","chip","disabled","edge","hover","hp-grid","menu",
        "notice","pressed","row","row-on","slot","track","trim"}) do
    local file = name .. ".blp"
    texture("UI\\JiuDou\\" .. file, "Build/projects/JiuDou/assets/ui/forest/" .. file)
    shared[file] = true
end
-- 头顶血条和左上角生命条共用 Small，不能替换公共文件，否则蓝条也会分格。
assert(actual.SimpleHpBarConsoleSmall == "UI\\JiuDou\\hp-grid.blp")
assert(actual.SimpleManaBarConsoleSmall ~= actual.SimpleHpBarConsoleSmall)
local grid = assert(map:load_file(actual.SimpleHpBarConsoleSmall))
local width, height = string.unpack("<I4I4", grid, 13)
assert(width == 256 and height == 32)
local row = string.unpack("<I4", grid, 29) + width * (height // 2)
local divisions, dark = 0, false
for x = 1, width do
    local shade = grid:byte(row + x)
    local separator = grid:byte(157 + 4 * shade) < 100
    if separator and not dark then divisions = divisions + 1 end
    dark = separator
end
assert(divisions == 7, "expected eight health segments")
print("PASS segmented health bar: 8 cells")
local bindings = 0
for key, file in skin:gmatch("([%w]+)=UI\\JiuDou\\([%w%-]+%.blp)") do
    assert(shared[file], key .. " missing texture")
    bindings = bindings + 1
end
assert(bindings >= 25, "native menu bindings missing")
for _, key in ipairs({"ToolTipBackground", "ToolTipBorder", "UnitTipBackground"}) do
    assert(actual[key] == nil, "world tooltips must keep the native skin: " .. key)
end
print("PASS shared textures", count, "native skin bindings", bindings)

local assets = {
    combat = {
        "jd-altar","jd-aqua","jd-army","jd-army-off","jd-ascend",
        "jd-attributes","jd-aura","jd-banner","jd-banner-off","jd-board",
        "jd-card","jd-domain","jd-event","jd-frost","jd-frost-off",
        "jd-green","jd-growth","jd-hammer","jd-hammer-off","jd-heal",
        "jd-heal-off","jd-lava","jd-lava-off","jd-line","jd-lock",
        "jd-lotus","jd-raid","jd-raid-off","jd-relic","jd-shade",
        "jd-spear","jd-spear-off","jd-storm","jd-wolf","jd-wolf-off",
    },
    select_hero = {"panel-v4","card-normal-v2","card-selected-v3","timer-v2",
        "skill-detail-v2","button-refresh","button-confirm"},
    rogue_reward = {"relic-current","relic-linked","relic-rim","camp-hammer","camp-hammer-on","camp-salvage","panel","card-normal","card-selected","timer","icon-frame","button-refresh","button-confirm"},
    cataclysm = {"cataclysm-title-v1"}, hud_bottom = {"forest-bottom-strip","hero-stone",
        "stat-card","status-ready","status-harm","status-shade","status-rim","status-gem","status-card",
        "gauge","life","mana","xp","rune","rune-key","rune-learn","rune-plus","rune-lock","rune-empty"},
    hero_attributes = {"panel"}, hero_attribute_tooltip = {"panel"}, equipment_tooltip = {"panel"},
}
local core = assert(map:load_file("core.lua"))
local setting = assert(map:load_file("engine\\drive\\setting.lua"))
local kits, loaded = 0, {}
for line in io.lines("Build/projects/JiuDou/assets/ui.lua") do
    local id = line:match('assets_ui%("jiudou_(.-)"%)')
    if id then
        local kit = "jiudou_" .. id
        local function script(name)
            local key = "vendor\\assets\\war3mapUI\\" .. kit .. "\\" .. name .. ".lua"
            assert(load(same(key, "Build/" .. key), key))
            assert(core:find("war3mapUI." .. kit .. "." .. name:gsub("\\","."), 1, true), key)
        end
        script("main")
        if id == "select_hero" then script("scripts\\controls") script("scripts\\view") end
        for _, name in ipairs(assets[id] or {}) do
            local key = "war3mapUI\\" .. kit .. "\\assets\\" .. name .. ".blp"
            texture(key, "Build/vendor/assets/" .. key)
            assert(setting:find(key:gsub("\\","\\\\"),1,true), key .. " missing alias")
        end
        if id == "rogue_reward" then
            local icons = {}
            for i=1,36 do
                local key = "war3mapUI\\"..kit..string.format("\\assets\\relic-%02d.blp",i)
                texture(key, "Build/vendor/assets/" .. key, 256)
                assert(setting:find(key:gsub("\\","\\\\"),1,true), key .. " missing alias")
                local data = map:load_file(key)
                assert(not icons[data], key .. " duplicate")
                icons[data] = true
            end
            print("PASS 36 unique relic icons, 256x256 BLP1, all mip levels")
        end
        loaded[id] = true
        kits = kits + 1
        print("PASS",kit,#(assets[id] or {}))
    end
end
for _,id in ipairs({"select_hero","combat","rogue_reward","hud_bottom","cataclysm","hero_attributes",
    "hero_attribute_tooltip","equipment_tooltip","skill_tooltip"}) do
    assert(loaded[id], "missing kit: "..id)
end
assert(not loaded.special_count and not loaded.arthas_counter and count >= 34, "legacy counter or incomplete UI kit")
local function image(file, size)
    local key = "war3mapImage\\selectHero\\" .. file .. ".blp"
    texture(key, "Build/vendor/assets/" .. key, size)
    if size <= 512 then
        local dis = "DIS" .. key:match("[^\\]+$")
        texture("ReplaceableTextures\\CommandButtonsDisabled\\" .. dis,
            "Build/projects/JiuDou/assets/ui/disabled/" .. dis, size)
    end
end
for id in ("wnbe"):gmatch(".") do
    image("portraits\\h0"..id.."0", 1024)
    for i=1,4 do image("skills\\a0"..id..i, 256) end
end
image("portraits\\jdv_sun", 512)
texture("map-loading-forest-v1.blp", "Build/projects/JiuDou/assets/ui/loading/map-loading-forest-v1.blp", 1024)
map:close()
print("PASS UI kits", kits, "BLP1 and mip chains", count, "5 portraits, 16 skill icons, 17 disabled, loading screen")

