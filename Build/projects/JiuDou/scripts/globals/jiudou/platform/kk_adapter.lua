--- KK 请求边界。任何通用请求都不能触发写入，写入仅允许已接入的自测键。
local M = {}
local schema = JiuDou.module("platform.archive_schema")
local codec = JiuDou.module("platform.archive_codec")

local function invoke(kind, code, player, key, value)
    local api = JiuDou.runtime.japi
    local fn = api and api["RequestExtra" .. kind .. "Data"]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, code, player, key, value, false, 0, 0, 0)
    if ok then return result end
end

function M.request(kind, code, player, key, value)
    if (kind == "String" and (code == 93 or (code == 5 and schema.can_read(key))))
        or (kind == "Boolean" and (code == 55 or code == 74))
        or (kind == "Integer" and (code == 6 or code == 11)) then
        return invoke(kind, code, player, key, value)
    end
end

function M.write(id, key, value)
    if rawget(_G, "JDTestLog") or rawget(_G, "QABranch") then return false end
    if type(id) ~= "number" or id % 1 ~= 0 or id < 0 or id > 11
        or not schema.can_write(key) or type(value) ~= "string"
        or #value == 0 or #value > schema.maxLength then return false end
    if schema.is_seal(key) then
        if not JiuDou.platform.seal_store or not JiuDou.platform.seal_store.valid(key,value) then return false end
    elseif key == "JT1PVE" then
        if (codec.parse_progress(value) or 0) < 1 then return false end
    elseif key == "JT1ACC" then
        if not codec.decode_account(value) then return false end
    elseif key == "JT1EVT" then
        if not codec.decode_event(value) then return false end
    elseif key == "JT1ACH" then
        if (codec.decode_achievements(value) or 0) == 0 then return false end
    elseif schema.hero_index(key) then
        if value:sub(1,2)~="21" or not codec.decode_hero(schema.hero_index(key), value) then return false end
    elseif key == "JT1EQP" or key == "JT1RXP" then
        if not codec.decode_items(key == "JT1EQP" and "equipment" or "relic", value) then return false end
    else
        return false
    end
    local player = J.Common.Player(id)
    if player == nil or M.request("Boolean", 74) ~= true
        or M.request("Boolean", 55, player) ~= true
        or M.request("Integer", 6, player) ~= 0 then return false end
    return invoke("Boolean", 4, player, key, value)
end

JiuDou.publish("platform.kk_adapter", M)
return M
