--- 主线个人资格。只读结算快照和开局档案，不调用平台也不更改角色。
local M = {}

local function decide(data, row, profile)
    if not row or not profile.started then return false, "未参战" end
    if row.left or not profile.playing then return false, "提前离场" end
    if data.outcome ~= "WIN" then return false, "主线未通关" end
    if data.category ~= "PVE" or not profile.runId or data.runId ~= profile.runId
        or not profile.selected or data.stage ~= profile.selected then return false, "场次不符" end
    if data.kills ~= 9 or type(data.killed) ~= "table" then return false, "主线未完成" end
    for i = 1, 9 do
        if data.killed[i] ~= true then return false, "主线未完成" end
    end
    if profile.disabled then return false, "测试禁存" end
    if profile.mode == "offline" then return false, "离线练习" end
    if (profile.mode ~= "test" and profile.mode ~= "live") or profile.cleared == nil then
        return false, "读档异常"
    end
    if data.stage > profile.cleared + 1 then return false, "跳关陪练" end
    if data.stage == profile.cleared + 1 then return true, "合格首通", true end
    return true, "合格重打", false
end

function M.evaluate(data, id, profile)
    local row = data.players and data.players[id]
    local eligible, reason, advance = decide(data, row, profile)
    local count = row and row.bossCount
    return {
        eligible = eligible, reason = reason, advance = advance == true,
        bossCount = count, observation = not count and "未采集"
            or (count < 2 and "参与不足两场，仅记录" or "参与达标"),
    }
end

JiuDou.publish("platform.eligibility", M)
return M
