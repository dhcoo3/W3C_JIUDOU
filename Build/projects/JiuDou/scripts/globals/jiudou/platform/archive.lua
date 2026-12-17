--- D12 账号进度。KK 自测、正式环境分别使用独立键。候选包仅允许自测服提交。
local j = J.Common
local M = {}
local WRITE_PRODUCTION = false
local schema = JiuDou.module("platform.archive_schema")
local codec = JiuDou.module("platform.archive_codec")
local adapter = JiuDou.module("platform.kk_adapter")
local settlement = JiuDou.module("platform.settlement")
local prefix = "JD_PVE_Progress1"
local state, selected, settled, disqualified, runId, roster

local function request(...)
    return adapter.request(...)
end

local function human(id)
    local p = j.Player(id)
    return j.GetPlayerSlotState(p) == j.PLAYER_SLOT_STATE_PLAYING
        and j.GetPlayerController(p) == j.MAP_CONTROL_USER
end

local function detect()
    local api = JiuDou.runtime.japi or {}
    local has = type(api.RequestExtraBooleanData) == "function"
    if not has and not WRITE_PRODUCTION and type(api.RequestExtraIntegerData) ~= "function"
        and type(api.RequestExtraStringData) ~= "function" then return "offline" end
    local test = request("Boolean", 74)
    if test == true then return "test" end
    if test ~= false then return "error" end
    local host = j.Player(0)
    -- 本地 KKWE 可能注入空壳函数。账号信号或非零错误码存在时，绝不放宽为练习。
    if request("Boolean", 55, host) == false and not WRITE_PRODUCTION then
        local guid = request("String", 93, host)
        if (guid == nil or guid == "") and request("Integer", 6, host) == 0 then
            return "offline"
        end
    end
    return "live"
end

local function read_all(ids)
    local mode = detect()
    local result, parts = {mode = mode, cleared = {}, equipment = {}, relic = {}, accounts = {}, heroes = {}, seals = {}, achievements = {}, events = {}}, {mode}
    if mode == "test" or mode == "live" then
        local stamp = request("Integer", 11)
        if type(stamp) == "number" and stamp >= 1 and stamp <= 4294967295 and stamp % 1 == 0 then
            result.startTime = math.floor(stamp)
            parts[1] = mode .. "@" .. result.startTime
        end
    end
    for _, id in ipairs(ids) do
        local player, key = j.Player(id), schema.key("progress", mode)
        if key and request("Boolean", 55, player) == true and request("Integer", 6, player) == 0 then
            local raw = request("String", 5, player, key)
            if request("Integer", 6, player) == 0 then result.cleared[id] = codec.parse_progress(raw) end
        end
        parts[#parts + 1] = id .. "=" .. tostring(result.cleared[id] or "x")
        if mode == "test" and result.cleared[id] ~= nil then
            for _,kind in ipairs(schema.itemKeys) do
                local value = request("String", 5, player, schema.key(kind, mode))
                if request("Integer", 6, player) == 0 and codec.decode_items(kind, value) then
                    result[kind][id] = value
                end
            end
            local account = request("String", 5, player, schema.key("account", mode))
            if request("Integer", 6, player) == 0 and codec.decode_account(account) then
                result.accounts[id] = account
            end
            local store = JiuDou.platform.seal_store
            if store then result.seals[id] = store.read(player) end
            local records = {}
            result.heroes[id] = records
            for i, name in ipairs(schema.heroKeys) do
                local value = request("String", 5, player, schema.key(name, mode))
                if request("Integer", 6, player) == 0 and codec.decode_hero(i, value) then
                    records[i] = value
                end
            end
            local achievements = request("String", 5, player, schema.key("achievement", mode))
            if request("Integer", 6, player) == 0 then
                result.achievements[id] = codec.decode_achievements(achievements)
            end
            local event = request("String", 5, player, schema.key("event", mode))
            if request("Integer", 6, player) == 0 and codec.decode_event(event) then
                result.events[id] = event
            end
        end
    end
    return result, table.concat(parts, ",")
end

-- 空档与读取失败的同步值必须不同。战印以已核验所有分片的完整版本头为准。
local function token(raw)
    return raw == "" and "0" or raw or "-"
end

-- 英雄与活动记录均已通过完整编码校验，省略可从正文唯一推导的末八位校验字符。
local function checked_token(raw)
    if raw == nil or raw == "" then return token(raw) end
    return raw:sub(1, -9)
end

local function account_token(snapshot, id)
    local fields = {token(snapshot.accounts[id])}
    local records = snapshot.heroes[id] or {}
    local seal, mask = snapshot.seals[id], snapshot.achievements[id]
    local event = snapshot.events[id]
    if next(records) or seal or mask ~= nil or event ~= nil then
        for i = 1, #schema.heroKeys do fields[i+1] = checked_token(records[i]) end
    end
    if seal or mask ~= nil or event ~= nil then fields[#fields+1] = seal and seal.head or "-" end
    -- 仅同步已校验的十二位原值；000 表示新档，缺字段表示不可用。
    if mask ~= nil or event ~= nil then fields[#fields+1] = mask ~= nil and string.format("%03x", mask) or "-" end
    if event ~= nil then fields[#fields+1] = checked_token(event) end
    return table.concat(fields, ";")
end

local function optional_fields(snapshot, ids, first, last)
    local accounts, books = {}, {}
    for index = first, last do
        local id = ids[index]
        accounts[#accounts+1] = account_token(snapshot, id)
        books[#books+1] = token(snapshot.equipment[id]) .. ";" .. token(snapshot.relic[id])
    end
    return table.concat(accounts, ",") .. "|" .. table.concat(books, ",")
end

local MAX_PACKET = 200
local function packets(snapshot, ids, encoded)
    if snapshot.mode ~= "test" then return {encoded} end
    local packet = encoded .. "|" .. optional_fields(snapshot, ids, 1, #ids)
    if #packet <= MAX_PACKET then return {packet} end
    -- 先按两席一包发送，超过上限时切为每席两段。
    local count = 1 + math.ceil(#ids / 2)
    local chunks = {"#1/" .. count .. "#" .. encoded}
    for first = 1, #ids, 2 do
        chunks[#chunks+1] = "#" .. (#chunks + 1) .. "/" .. count .. "#"
            .. optional_fields(snapshot, ids, first, math.min(first + 1, #ids))
    end
    for _, chunk in ipairs(chunks) do
        if #chunk > MAX_PACKET then
            count = 1 + 2 * #ids
            chunks = {"#1/" .. count .. "#" .. encoded}
            for i = 1, #ids do
                local fields = optional_fields(snapshot, ids, i, i)
                chunks[2*i] = "#" .. (2*i) .. "/" .. count .. "#" .. fields:sub(1,188)
                chunks[2*i+1] = "#" .. (2*i+1) .. "/" .. count .. "#" .. fields:sub(189)
            end
            break
        end
    end
    return chunks
end

local function compare_fields(snapshot, ids, first, last, fields, badAccounts, badFields)
    local accounts, books = fields:match("^([^|]*)|(.*)$")
    if not accounts then accounts, books = "", "" end
    local tokens, pairsBySeat = {}, {}
    for token in (accounts .. ","):gmatch("([^,]*),") do tokens[#tokens+1] = token end
    for pair in (books .. ","):gmatch("([^,]*),") do pairsBySeat[#pairsBySeat+1] = pair end
    for index = first, last do
        local id = ids[index]
        local values = {}
        local group = #tokens == last-first+1 and tokens[index-first+1] or ""
        for value in (group .. ";"):gmatch("([^;]*);") do values[#values+1] = value end
        if values[1] ~= token(snapshot.accounts[id]) then badAccounts[id] = true end
        local records = snapshot.heroes[id] or {}
        for i = 1, #schema.heroKeys do
            if (values[i+1] or "-") ~= checked_token(records[i]) then
                badFields[id] = badFields[id] or {}
                badFields[id][i] = true
            end
        end
        local seal = snapshot.seals[id]
        if seal and values[#schema.heroKeys+2] ~= seal.head then
            badFields[id] = badFields[id] or {}
            badFields[id].seal = true
        end
        local mask = snapshot.achievements[id]
        if mask ~= nil and values[#schema.heroKeys+3] ~= string.format("%03x", mask) then
            badFields[id] = badFields[id] or {}
            badFields[id].achievement = true
        end
        local event = snapshot.events[id]
        if event ~= nil and values[#schema.heroKeys+4] ~= checked_token(event) then
            badFields[id] = badFields[id] or {}
            badFields[id].event = true
        end
        local pair = #pairsBySeat == last-first+1 and pairsBySeat[index-first+1] or ""
        local eq,rel = pair:match("^([^;]*);([^;]*)$")
        if eq ~= token(snapshot.equipment[id]) then
            badFields[id] = badFields[id] or {}
            badFields[id].equipment = true
        end
        if rel ~= token(snapshot.relic[id]) then
            badFields[id] = badFields[id] or {}
            badFields[id].relic = true
        end
    end
end

function M.limit()
    if not state then return 0 end
    if state.mode == "offline" then return 20 end
    return math.min(20, (state.cleared[0] or 0) + 1)
end

function M.status(id)
    if not state then return "读取进度中" end
    if state.mode == "offline" then return "离线练习 · 自由选关，不存档" end
    if state.cleared[id] == nil then return "读档失败 · 保护旧档" end
    local label = state.mode == "test" and "KK自测" or (WRITE_PRODUCTION and "KK" or "KK只读")
    return label .. " · 已过 " .. state.cleared[id] .. "/20 关"
end

-- 选关前只同步各端读取到的完整、有序快照。既不接受房主自报上限，也不按到达顺序拼进度。
function M.prepare(scope, callback)
    state, selected, settled, disqualified = nil, nil, false, false
    runId, roster = nil, {}
    settlement.reset()
    local ids, waiting = {}, {}
    for id = 0, 11 do
        if human(id) then ids[#ids + 1], waiting[id] = id, true end
    end
    local snapshot, encoded = read_all(ids)
    local badAccounts, badFields = {}, {}
    local done, remaining, consensus = false, #ids, nil
    local function finish(ok)
        if done then return end
        done = true
        state = ok and snapshot or {mode = "error", cleared = {}, equipment = {}, relic = {}, accounts = {}, heroes = {}, seals = {}, achievements = {}, events = {}}
        for _, id in ipairs(ids) do
            if badFields[id] and badFields[id].equipment then state.equipment[id] = nil end
            if badFields[id] and badFields[id].relic then state.relic[id] = nil end
            if badAccounts[id] then state.accounts[id] = nil end
            if badFields[id] and badFields[id].seal then state.seals[id] = nil end
            if badFields[id] and badFields[id].achievement then state.achievements[id] = nil end
            if badFields[id] and badFields[id].event then state.events[id] = nil end
            if state.heroes[id] then
                for i in pairs(badFields[id] or {}) do state.heroes[id][i] = nil end
            end
            roster[id] = false
        end
        print("JD_ARCHIVE mode=" .. state.mode .. " limit=" .. M.limit()
            .. " snapshot=" .. (ok and encoded or "rejected"))
        callback()
    end
    if #ids < 2 then finish(#ids == 1 and ids[1] == 0) return end
    local sync = JiuDou.platform.sync
    if not sync.is_available() then finish(false) return end
    local trigger = JiuDou.core.resource.trigger(scope, j.CreateTrigger())
    local inbox, maxParts = {}, 1 + math.ceil(#ids / 2)
    j.TriggerAddAction(trigger, function()
        if done then return end
        local sender = sync.get_sync_player()
        if sender == nil then return end
        local id = j.GetPlayerId(sender)
        if not waiting[id] then return end
        local data = sync.get_sync_data()
        if type(data) ~= "string" or #data > MAX_PACKET then return end
        local part, total, fields = data:match("^#(%d%d?)/(%d%d?)#(.*)$")
        if part then
            part, total = tonumber(part), tonumber(total)
            if (total ~= maxParts and total ~= 1 + 2 * #ids) or part < 1 or part > total then return end
        else
            part, total = 1, 1
        end
        local box = inbox[id] or {total = total, received = 0}
        if box.total ~= total or box[part] then return end
        inbox[id] = box
        box[part], box.received = fields or data, box.received + 1
        if part == 1 then
            local progress, optional = data:match("^([^|]+)|(.*)$")
            -- 仅由各端收到的同步包决定完成时机；本地读档差异不能提前触发回调。
            progress = fields or progress or data
            if consensus and progress ~= consensus then finish(false) return end
            consensus = progress
            if total == 1 and snapshot.mode == "test" then
                compare_fields(snapshot, ids, 1, #ids, optional or "", badAccounts, badFields)
            end
        elseif total == 1 + 2 * #ids then
            local i = math.floor(part / 2)
            if box[2*i] and box[2*i+1] then
                compare_fields(snapshot, ids, i, i, box[2*i] .. box[2*i+1], badAccounts, badFields)
            end
        else
            local first = 2 * part - 3
            compare_fields(snapshot, ids, first, math.min(first+1, #ids), fields, badAccounts, badFields)
        end
        if box.received == total then
            waiting[id], remaining = nil, remaining - 1
            if remaining == 0 then finish(consensus == encoded) end
        end
    end)
    if not sync.register_sync_data(trigger, prefix, false) then finish(false) return end
    JiuDou.core.timer.after(5, function()
        if done then return end
        -- 缺关卡段整局保护；缺附加段仅保护对应席位。
        for id in pairs(waiting) do
            local box = inbox[id]
            if not box or not box[1] then finish(false) return end
            for i, pid in ipairs(ids) do
                local complete
                if box.total == 1 + 2 * #ids then
                    complete = box[2*i] and box[2*i+1]
                else
                    complete = box[1 + math.ceil(i / 2)]
                end
                if not complete then
                    badAccounts[pid], snapshot.heroes[pid], snapshot.seals[pid] = true, nil, nil
                    snapshot.equipment[pid], snapshot.relic[pid] = nil, nil
                    snapshot.achievements[pid], snapshot.events[pid] = nil, nil
                end
            end
        end
        finish(consensus == encoded)
    end, scope)
    JiuDou.core.timer.after(0.10, function()
        if not done and waiting[j.GetPlayerId(j.GetLocalPlayer())] then
            for _, packet in ipairs(packets(snapshot, ids, encoded)) do sync.send_sync_data(prefix, packet) end
        end
    end, scope)
end

function M.select(stage)
    if selected or type(stage) ~= "number" or stage % 1 ~= 0 or stage < 1 or stage > M.limit() then
        return false
    end
    selected = stage
    print("JD_ARCHIVE selected=" .. stage)
    return true
end

function M.authorized(stage)
    return selected ~= nil and stage == selected and stage <= M.limit() and not settled
end

function M.disqualify()
    disqualified = true
end

-- 只暴露已经过多端一致性检查的快照，不把本局提交当作服务器读回。
function M.snapshot(id)
    return state and state.mode or "error", state and state.cleared[id], not disqualified
end

-- 同步选关和选将均已完成。入局名单此后不再追加。
function M.begin_run(seed, session, heroes)
    if not selected or settled or runId then return nil end
    runId = codec.run_id(state.startTime, seed, session)
    for _, hero in ipairs(heroes) do
        local id = hero.playerId
        if roster[id] == false and human(id) then roster[id] = true end
    end
    return runId
end

-- 每次返回独立副本，结算预览不能改变开局投影。
function M.seal_record(id)
    if state and state.mode=="test" and state.seals[id] then
        return JiuDou.platform.seal_store.copy(state.seals[id])
    end
end

function M.hero_profile(id)
    local raw = state and state.mode == "test" and state.heroes[id]
    if not raw then return nil end
    local xp = codec.decode_hero(1,raw[1])
    -- 旧巡界档可能比旧图鉴先落盘。只在迁移前取目标较大值，v2 永远忽略旧目标。
    if xp and xp.legacy then
        local event = codec.decode_event(state.events[id])
        if not event and raw[1]~="" then
            -- 已有旧星点时无法排除巡界待补记，先保护旧值，待读取正常再升级。
            return {}
        end
        if event and event.hero>0 then
            local api=JiuDou.gameplay.event
            local current=api and api.rules and api.rules.current(state.startTime)
            if current and event.period<=current.period then
                xp[event.hero]=math.max(xp[event.hero],event.points*10)
            end
        end
    end
    return {xp=xp}
end

function M.get_profile(id)
    local account = state and state.mode == "test" and codec.decode_account(state.accounts[id]) or nil
    return {
        achievements = state and state.achievements[id],
        startTime = state and state.startTime, event = state and codec.decode_event(state.events[id]),
        heroes = M.hero_profile(id), account = account, canSaveAccount = account ~= nil and state.startTime ~= nil,
        mode = state and state.mode or "error", selected = selected, runId = runId,
        cleared = state and state.cleared[id],
        equipment = state and codec.decode_items("equipment", state.equipment[id]),
        relic = state and codec.decode_items("relic", state.relic[id]),
        started = roster and roster[id] == true, playing = human(id),
        disabled = disqualified or not not (rawget(_G, "JDTestLog") or rawget(_G, "QABranch")),
    }
end

-- 只消费当前场次。提交过程中再入、迟到的上一场回调都不能重复发奖。
function M.claim_main(summary)
    if not runId or settled or not summary or summary.runId ~= runId
        or summary.stage ~= selected or type(summary.players) ~= "table" then return false end
    settled = true
    return true
end

function M.settle(summary)
    return settlement.commit_main(summary)
end

function M.get_receipt(id)
    return settlement.get_receipt(id)
end

JiuDou.publish("platform.archive", M)
return M
