-- 由 check_opening_package.lua 传入已打开的地图。直接验证最终物编，避免只测面板。
local map = ...
local data = assert(map:load_file("war3map.w3a"))
local pos = 1
local function read(fmt)
    local v
    v, pos = string.unpack("<" .. fmt, data, pos)
    return v
end
assert(read("I4") == 2, "unsupported war3map.w3a version")
local spells = {}
for group = 1, 2 do
    for i = 1, read("I4") do
        local parent, id = read("c4"), read("c4")
        if group == 1 then id = parent end
        local spell = {parent = parent}
        spells[id] = spell
        for j = 1, read("I4") do
            local key, kind, level = read("c4"), read("I4"), read("I4")
            read("I4") -- Data 列号
            spell[key] = spell[key] or {}
            spell[key][level] = read(kind == 3 and "z" or (kind == 0 and "i4" or "f"))
            read("c4")
        end
    end
end
assert(pos == #data + 1)

-- xlik 会省略与原版 Units\AbilityData.slk 相同的字段。只为对应父技能补回首级值。
local defaults = {
    AIsx = {Isx1 = 0.15}, Afbk = {fbk1 = 20, fbk2 = 1, fbk3 = 4, fbk4 = 1},
    AEsh = {Esh2 = 0.5},
}
local function check(id, parent, field, expected, level)
    local spell = assert(spells[id], id)
    assert(spell.parent == parent, id .. " parent")
    level = level or 1
    local value = spell[field] and spell[field][level]
    if value == nil and level == 1 and defaults[parent] then value = defaults[parent][field] end
    assert(value and math.abs(value - expected) < 1e-6,
        ("%s.%s[%d] expected %g, got %s"):format(id, field, level, expected, tostring(value)))
    return value
end

local root = "Build/projects/JiuDou/scripts/globals/config/"
local groups = dofile(root .. "equipment.lua").statAbilities
local affix = dofile(root .. "boss_affixes.lua").affixes
local slow = dofile(root .. "roguelike.lua").skillRuntime.H0N0.A0N3.slowPercent
for sign, codes in pairs({[1] = groups.attackSpeedPositive, [-1] = groups.attackSpeedNegative}) do
    assert(#codes == 3)
    for digit, code in ipairs(codes) do
        for n = 0, 9 do
            check(code, "AIsx", "Isx1", sign * n * 10 ^ (digit - 1) / 100, n + 1)
        end
    end
end
assert(not spells.ET00 and not spells.ETN0, "obsolete fractional speed abilities")
local banner = check(affix.B3.globalAbilities, "AIsx", "Isx1", affix.B3.baseValue / 100)
local delta = check(groups.attackSpeedPositive[1], "AIsx", "Isx1", 0.04, 5)
print(("PASS AIsx 60 levels, 104%% interval %.6fs at 1s base, B3 +%.2f%%"):format(
    1 / (1 + delta), banner * 100))

local burn = affix.B9
for _, key in ipairs({"fbk1", "fbk3"}) do check(burn.globalAbilities, "Afbk", key, burn.baseValue) end
for _, key in ipairs({"fbk2", "fbk4"}) do check(burn.globalAbilities, "Afbk", key, burn.secondaryValue / 100) end
check("A9S7", "Afbk", "fbk2", 0.20)
check("A6B2", "AEsh", "Esh2", 0.40)
check("A9B2", "AEsh", "Esh2", 0.50)
check("R0H1", "ACcr", "Cri1", slow / 100)
check("R0H1", "ACcr", "Cri2", 0)
check("R0H1", "ACcr", "Cri3", 0)
-- 遗物继承智力书拾取行为，禁止原生额外加智力。
check("ARL0","AIim","Iint",0)
-- 猛击几率本身使用百分数。
check(affix.B7.globalAbilities, "AIbx", "Hbh1", affix.B7.baseValue)
check("A9S3", "ACbh", "Hbh1", 18)
print("PASS feedback ratios, Shadow Strike, Houyi movement slow and bash chances")
