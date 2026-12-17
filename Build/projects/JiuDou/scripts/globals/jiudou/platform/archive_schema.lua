--- 逻辑键与物理键分离。登记仅供规划，不能自动获得平台读写权限。
local M = {version = 1, maxLength = 63}
local prefixes = {test = "JT1", live = "JD1"}
local suffixes = {
    progress = "PVE", equipment = "EQP", relic = "RXP", account = "ACC", heroBook = "HERO",
    wukong = "HW", houyi = "HN", bull = "HB", arthas = "HE",
    achievement = "ACH", seal = "SEAL", bag = "BAG", preset = "SET",
    event = "EVT", meta = "META",
}
local counts = {bag = 38, preset = 8}
M.itemKeys = {"equipment", "relic"}

function M.key(name, mode, index)
    local prefix, suffix, count = prefixes[mode], suffixes[name], counts[name]
    if not prefix or not suffix then return nil end
    if count then
        if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > count then return nil end
        return prefix .. suffix .. string.format("%02d", index)
    end
    if index == nil then return prefix .. suffix end
end

-- 编码中的顺序固定，新增英雄只能追加。
M.heroKeys = {"heroBook"} -- 四个旧专精键仅保留名称映射，不再申请读写
function M.hero_index(key)
    for i, name in ipairs(M.heroKeys) do
        if M.key(name, "test") == key then return i end
    end
end

-- 第四阶段双副本仅在自测启用。预留键不自动获得读写权限。
local sealKeys = {JT1SEAL=true}
for i=1,18 do sealKeys[M.key("bag","test",i)]=true end
for i=1,2 do sealKeys[M.key("preset","test",i)]=true end
function M.is_seal(key) return sealKeys[key]==true end

function M.can_write(key)
    return M.is_seal(key) or key == "JT1PVE" or key == "JT1EQP" or key == "JT1RXP" or key == "JT1ACC"
        or key == "JT1ACH" or key == "JT1EVT" or M.hero_index(key) ~= nil
end

function M.can_read(key)
    return M.can_write(key) or key == "JD1PVE"
end

JiuDou.publish("platform.archive_schema", M)
return M
