--- KK 1.0.1 作者自测。服务端库存与地图通关记录分开，房间栏位仅显示已读回进度。
local j, M = J.Common, {}
local settings = {
    ticket = "JDHERO0001", month = "JDMONTH001", monthRefresh = 1, room = "JDCLEAR",
}
M.settings = settings
local heroes = {H0W0="JDWUKONG", H0N0="JDHOUYI", H0B0="JDBULL", H0E0="JDARTHAS"}
local results = {WIN="JDWIN", WIPE="JDWIPE", TIMEOUT="JDTIME"}
local state, hooks = {}, {}

local function call(name, ...)
    local api = JiuDou.runtime.japi or {}
    local fn = api[name]
    if type(fn) ~= "function" then return nil, false end
    local ok, result = pcall(fn, ...)
    if not ok then
        print("JD_KK error " .. name .. " " .. tostring(result))
        return nil, false
    end
    return result, true
end

local function request(kind, code, id, key, value, amount)
    return call("RequestExtra" .. kind .. "Data", code, j.Player(id), key, value, false, amount or 0, 0, 0)
end

-- 仅供本地战况显示，不用于存档主键或游戏判定。
function M.hud_identity(id)
    local player=j.Player(id)
    local name=call("DzAPI_Map_GetPlayerUserName",player)
    if type(name)~="string" or name=="" then name=request("String",81,id) end
    if type(name)~="string" or name=="" then name=j.GetPlayerName(player) end
    local level=call("DzAPI_Map_GetMapLevel",player)
    if not level then level=request("Integer",3,id) end
    level=tonumber(level)
    return name,level and level>0 and level or "—"
end


local function allowed()
    if not state.test or not state.pve or state.ended or rawget(_G, "JDTestLog") or rawget(_G, "QABranch") then
        return false
    end
    local env, _, qualified = JiuDou.platform.archive.snapshot(state.id)
    return env == "test" and qualified and j.GetPlayerSlotState(j.Player(state.id)) == j.PLAYER_SLOT_STATE_PLAYING
end

M.active = allowed

local function update()
    local panel = JiuDou.platform.kkPanel
    if state.test and panel then
        local ok, err = pcall(panel.update, state)
        if not ok and not state.uiError then print("JD_KK panel " .. tostring(err)) state.uiError=true end
    end
end

-- 背包不可用与未持有分开。任一接口缺少可靠结果时只保留基础免费次数。
function M.inventory(id)
    if not allowed() then return nil end
    if request("Boolean", 77, id) ~= true then return nil end
    local month = call("DzAPI_Map_HasMallItem", j.Player(id), settings.month)
    local count = request("Integer", 41, id, settings.ticket)
    if type(month) ~= "boolean" or type(count) ~= "number" or count < 0 or count%1 ~= 0 then return nil end
    return {bonus = month and settings.monthRefresh or 0, count=count, month=month}
end

-- 只供本机界面展示选将后的库存，不能用于参与资格、奖励或不同步的单位操作。
function M.benefits(id)
    if id~=state.id or not state.test or not state.loaded then return nil,nil end
    return state.count,state.month
end

function M.selection(id, free, count, status)
    if id ~= state.id or not state.test then return end
    state.free, state.count = free, count
    state.spend = status or state.spend
    update()
end

-- 只在用券者本机、已确认的选将序号上执行一次。未知结果不重试。
function M.consume(id, session, seq)
    if id ~= state.id or not allowed() or state.blocked or state.session ~= session
        or seq <= state.lastDebit then return "unknown" end
    state.lastDebit = seq
    local bag = M.inventory(id)
    if not bag then state.blocked = true return "unknown" end
    if bag.count < 1 then return "empty" end
    -- xlik DZ_Map_ConsumeMallItem 丢弃返回值，这里直接保留 KK 的布尔回执。
    local result = request("Boolean", 42, id, settings.ticket, nil, 1)
    local status = result == true and "ok" or (result == false and "empty" or "unknown")
    if status == "unknown" then state.blocked = true end
    print("JD_KK ticket player="..id.." seq="..seq.." before="..bag.count.." result="..status)
    return status
end

function M.begin_selection(session)
    state.session = session
end

local function event(key)
    if not key or not allowed() or state.seen[key] then return end
    state.seen[key] = true
    local _, invoked = request("Boolean", 34, state.id, key, "", 1)
    state.events[#state.events+1] = key .. (invoked and "" or "!")
    print("JD_KK event player="..state.id.." key="..key.." called="..tostring(invoked))
    update()
end

local function room()
    if state.cleared == nil then return end
    local _, ok = call("DzAPI_Map_Stat_SetStat", j.Player(state.id), settings.room, tostring(state.cleared))
    if not ok and type(JiuDou.runtime.japi.DzAPI_Map_Stat_SetStat) ~= "function" then
        _, ok = request("Integer", 7, state.id, settings.room, tostring(state.cleared))
    end
    state.room = ok and ("已调用 "..state.cleared) or "调用失败"
    print("JD_KK room player="..state.id.." "..state.room)
end

function M.init()
    local bus = JiuDou.core.events
    for _, hook in ipairs(hooks) do bus.off(hook) end
    hooks = {}
    local id = j.GetPlayerId(j.GetLocalPlayer())
    local env, cleared = JiuDou.platform.archive.snapshot(id)
    state = {id=id, test=env=="test", cleared=cleared, events={}, seen={}, lastDebit=0}
    if not state.test then return end
    local function listen(name, fn)
        hooks[#hooks+1] = bus.on(name, fn)
    end
    listen("mode.selected", function(info)
        state.pve = info.category == "PVE"
        if not allowed() then return end
        local bag = M.inventory(id)
        state.loaded = bag ~= nil
        if bag then state.count, state.month = bag.count, bag.month end
        room()
        event("JDMODE")
    end)
    listen("hero.selection_completed", function(info)
        for _, row in ipairs(info.hero_results or {}) do
            if row.playerId == id and row.hero then event(heroes[row.hero.rawcode]) end
        end
    end)
    listen("game.running", function() event("JDSTART") end)
    listen("rogue.applied", function(info) if info.playerId == id then event("JDROGUE") end end)
    listen("pve.gold", function(info)
        if info.playerId == id and (info.delta or 0)<0 and (info.reason or ""):match("^shop%.") then event("JDSHOP") end
    end)
    listen("boss.killed", function(info) if info.kills == 1 then event("JDBOSS") end end)
    update()
end

-- 在通关档提交之后、PauseGame 之前上报，独立于统计接口 34，不中断原结算。
function M.finish(summary)
    if not allowed() then return end
    local row = summary.players and summary.players[state.id]
    local key = results[summary.outcome]
    if not row or row.left or not key or (summary.outcome=="WIN" and summary.kills~=9) then
        state.ended = true
        return
    end
    event(key)
    state.ended = true
    state.archive = row.archive or "进度保持"
    local won = summary.outcome=="WIN"
    local _, invoked = request("Integer", 69, state.id, "GameResultNoEnd", won and "1" or "0")
    state.result = (won and "胜利" or "失败") .. (invoked and " · 已调用" or " · 调用失败")
    print("JD_KK result player="..state.id.." "..state.result.." "..state.archive)
    update()
end

JiuDou.publish("platform.kk", M)
return M
