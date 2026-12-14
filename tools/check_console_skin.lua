-- 从仓库根目录执行。未给地图时检查源 BLP，给出地图时同时检查归档路径、映射和逐字节一致性。
local path = ...
local source = "Build/projects/JiuDou/assets/ui/console/"
local function read(file)
    local f = assert(io.open(file, "rb"))
    local data = f:read("a")
    f:close()
    return data
end

local archive
if path then
    package.path = "Build/vendor/w3x2lni/script/?.lua;" .. package.path
    package.cpath = "Build/vendor/w3x2lni/bin/?.dll;" .. package.cpath
    archive = assert(require("ffi.stormlib").open({string = function() return path end}, true))
end

local stem = "UI\\Console\\Human\\HumanUITile"
local bindings = {
    ConsoleTexture01 = stem .. "01",
    ConsoleTexture02 = stem .. "02",
    ConsoleTexture03 = stem .. "03",
    ConsoleTexture04 = stem .. "04",
    ConsoleInventoryCoverTexture = stem .. "-InventoryCover.blp",
    TimeOfDayIndicator = "UI\\Console\\Human\\HumanUI-TimeIndicator.mdl",
    UpperMenuButtonTexture = "UI\\Widgets\\Console\\Human\\human-console-buttonstates2.blp",
}
local skin = archive and assert(archive:load_file("war3mapSkin.txt"), "missing war3mapSkin.txt")
    or read("Build/projects/JiuDou/w3x/map/war3mapSkin.txt")
local section, found = nil, {}
for line in skin:gmatch("[^\r\n]+") do
    section = line:match("^%[(.+)%]") or section
    local key, value = line:match("^([^=]+)=(.+)$")
    if section == "CustomSkin" and key then found[key] = value end
end
for key, value in pairs(bindings) do assert(found[key] == value, "bad console binding: " .. key) end

local function texture(key, w, h)
    local data = read(source .. key:match("[^\\]+$"))
    if archive then assert(archive:load_file(key) == data, "missing or different: " .. key) end
    local sig, compression, alpha, width, height = string.unpack("<c4I4I4I4I4", data)
    -- 检查仍以 1600×512 的原生 UV 坐标描述，高清贴图每个方向扩大两倍。
    assert(sig == "BLP1" and compression == 1 and alpha == 8 and width == 2*w and height == 2*h, key)
    local offset, levels = 1180, 0
    repeat
        local n = 2 * width * height
        assert(string.unpack("<I4", data, 29 + levels*4) == offset, key .. " mip offset")
        assert(string.unpack("<I4", data, 93 + levels*4) == n, key .. " mip length")
        levels, offset = levels+1, offset+n
        if width == 1 and height == 1 then break end
        width, height = math.max(1, width // 2), math.max(1, height // 2)
    until levels == 16
    assert(offset == #data and width == 1 and height == 1, key .. " incomplete mip chain")
    print("PASS", key, w*2, h*2, levels .. " mips")
    return function(x,y)
        assert(x >= 0 and x < w and y >= 0 and y < h, key)
        local index = 1181 + (2*y+1)*(2*w) + 2*x+1
        return data:byte(index + 4*w*h), data:byte(159 + 4*data:byte(index))
    end
end

local tiles = {}
for i = 1, 4 do
    tiles[i] = texture(stem .. "0" .. i .. ".blp", i == 4 and 64 or 512, 512)
end
local function pixel(x, y) return tiles[1 + x//512](x%512, y) end
local function alpha(x, y) return (pixel(x, y)) end
local clock = texture(stem .. "-TimeIndicatorFrame.blp", 256, 128)
local buttons = texture(bindings.UpperMenuButtonTexture, 256, 256)
local cover = texture(bindings.ConsoleInventoryCoverTexture, 256, 512)
assert(clock(126,45) == 0 and clock(126,82) > 127 and clock(126,110) == 0)
assert(cover(160,360) > 127 and cover(160,140) == 0)
for i = 0, 3 do assert(buttons(85,i*64+22) > 127) end
for x = 0, 1599 do
    assert(alpha(x,150) == 0, "opaque arena")
    assert(alpha(x,22) > 127 or (x >= 686 and x < 918), "top seam " .. x)
end
for y = 227, 490 do
    for x = 26, 289 do assert(alpha(x,y) == 0, "minimap") end
end
for _, y in ipairs({370,466,496}) do assert(alpha(505,y) == 0, "portrait or bars") end
assert(alpha(800,355) == 0 and alpha(800,250) > 127, "unit stats")
-- 从原生物品位中心向四边检查。铜框是实色，单测透明度无法发现错位。
for row = 0, 2 do
    for col = 0, 1 do
        local x, y = 1063+80*col, 320+76*row
        for _, dir in ipairs({{1,0},{-1,0},{0,1},{0,-1}}) do
            local edge
            for d = 0, 37 do
                local opacity, red = pixel(x+d*dir[1], y+d*dir[2])
                if opacity > 127 and red > 62 then edge = d break end
            end
            assert(edge and edge >= 32 and edge <= 36, "inventory border at slot "..(2*row+col+1))
        end
    end
end
for row = 0, 2 do
    for col = 0, 3 do
        for x = 1240+87*col, 1305+87*col do
            for y = 252+87*row, 316+87*row do assert(alpha(x,y) == 0, "command slot") end
        end
    end
end
if archive then archive:close() end
print("PASS native console: bindings, BLP1, clock, menus, map, portrait, stats, 6 inventory slots, 12 commands")
