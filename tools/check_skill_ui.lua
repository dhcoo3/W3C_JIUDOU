-- 从仓库根目录运行，参数为 xlik -l! 或 -t! 打出的地图。检查最终物编，不能只看 Lua 源。
local path = assert(..., "pass the path of a built map")
package.path = "Build/vendor/w3x2lni/script/?.lua;" .. package.path
package.cpath = "Build/vendor/w3x2lni/bin/?.dll;" .. package.cpath
local map = assert(require("ffi.stormlib").open({string = function() return path end}, true))
local data = assert(map:load_file("war3map.w3a"))
local abilities = dofile("Build/projects/JiuDou/scripts/globals/config/abilities.lua")
local units = dofile("Build/projects/JiuDou/scripts/globals/config/units.lua")
local wanted = {}
for _, unit in pairs(units) do
    if unit.Primary and unit.Primary ~= "" then
        for id in (unit.heroAbilList or ""):gmatch("%w%w%w%w") do
            wanted[id] = assert(abilities[id], id)
        end
    end
end

-- w2l 会省略与父技能默认值相同的字段。父技能只定义一级文字时，二级以后可省略。
local parents, parent = {}, nil
for line in io.lines("Build/vendor/w3x2lni/data/zhCN-1.24.4/prebuilt/Custom/ability.ini") do
    parent = line:match("^%[(....)%]") or parent
    local values = line:match('^tip={(.*)}') or line:match('^ubertip={(.*)}')
    if parent and values then
        local _, separators = values:gsub('","', '')
        parents[parent] = math.max(parents[parent] or 0, separators + 1)
    end
end

local pos, checked = 1, 0
local function read(fmt)
    local value
    value, pos = string.unpack("<" .. fmt, data, pos)
    return value
end
assert(read("I4") == 2, "unexpected w3a version")
for group = 1, 2 do
    for i = 1, read("I4") do
        local base, id = read("c4"), read("c4")
        local fields = {}
        for j = 1, read("I4") do
            local key, kind, level = read("c4"), read("I4"), read("I4")
            pos = pos + 4 -- 数据指针
            fields[key .. level] = read(kind == 3 and "z" or "I4")
            pos = pos + 4 -- 结束标记
        end
        local skill = wanted[id]
        if skill then
            if id == "A0W1" or id == "A0W2" then
                assert(base == "ANcl", id .. " cast shell")
                assert(fields.acat0 == "" and fields.atat0 == "" and fields.aeat0 == "", id .. " native cast art")
                local order = id == "A0W1" and "fanofknives" or "blink"
                for level = 1, skill.levels do
                    assert(fields["Ncl6" .. level] == order, id .. " native order " .. level)
                end
            end
            local icon = skill.Art or "war3mapImage\\selectHero\\skills\\" .. id:lower() .. ".blp"
            if icon:lower():match("^replaceabletextures") then
                -- 与父技能相同的图标可被 w2l 省略。其余显式字段须与原生图标相符。
                assert((not fields.aart0 or fields.aart0 == icon) and (not fields.arar0 or fields.arar0 == icon), id .. " native icon")
            else
                assert(fields.aart0 == icon and fields.arar0 == icon and map:has_file(icon), id .. " icon")
                assert(map:has_file("ReplaceableTextures\\CommandButtonsDisabled\\DIS" .. id:lower() .. ".blp"), id)
            end
            assert(fields.aret0 == "" and fields.arut0 == "", id .. " research text")
            local required = assert(parents[base], base)
            for level = 1, skill.levels do
                for _, key in ipairs({"atp1", "aub1"}) do
                    local text = fields[key .. level]
                    assert(text == "" or (level > required and text == nil), id .. " " .. key .. " level " .. level)
                end
            end
            wanted[id], checked = nil, checked + 1
        end
    end
end
assert(checked >= 16 and not next(wanted), "missing hero skill " .. tostring(next(wanted)))
map:close()
print("PASS native cast and research tooltips, icons and disabled icons", checked)
