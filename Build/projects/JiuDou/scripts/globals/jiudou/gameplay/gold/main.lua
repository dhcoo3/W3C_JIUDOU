--- PVE 原生金币系统。
--- 金币账户使用 Warcraft III 原生 PLAYER_STATE_RESOURCE_GOLD；Lua 只保存击杀结算状态。
local jass = J.Common
local config = JiuDou.config.gold
local units = JiuDou.config.units
local monster_config = JiuDou.module("gameplay.monster.config")
local formula = JiuDou.module("gameplay.gold.formula")
local sync = JiuDou.module("gameplay.gold.sync")
local damage_numbers = JiuDou.module("gameplay.combat.damage_numbers")
local damage_service = JiuDou.module("gameplay.combat.damage")
local events = JiuDou.core and JiuDou.core.events

local module = {}
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local resource_api = JiuDou.core and JiuDou.core.resource
local runtime_scope = nil

local HOST_PLAYER_ID = 0
local MAX_PLAYER_ID = 11
local NEUTRAL_HOSTILE_PLAYER_ID = 12
local GOLD_STATE = jass.PLAYER_STATE_RESOURCE_GOLD

local started = false
local sync_available = false
local difficulty_mode_id = 1
local difficulty_level = 1
local death_trigger = nil
local next_event_id = 0
local last_applied_event_id = 0
local active_players = {}
local hero_players = {}
local gold_bonus_by_player = {}
local gold_bonus_listeners = {}
local monster_by_unit = {}

local function is_integer(value)
    return type(value) == "number" and value == math.floor(value)
end

local function valid_player_id(player_id)
    return is_integer(player_id) and player_id >= 0 and player_id <= MAX_PLAYER_ID
end

local function clamp_gold(value)
    local maximum = math.max(0, math.floor(tonumber(config.settings.maxGold) or 2147483647))
    return math.max(0, math.min(maximum, math.floor(tonumber(value) or 0)))
end

local function get_player(player_id)
    if not valid_player_id(player_id) or type(jass.Player) ~= "function" then
        return nil
    end
    return jass.Player(player_id)
end

local function get_native_gold(player_id)
    local player = get_player(player_id)
    if player == nil or type(jass.GetPlayerState) ~= "function" or GOLD_STATE == nil then
        return 0
    end
    return clamp_gold(jass.GetPlayerState(player, GOLD_STATE))
end

local function set_native_gold(player_id, amount)
    local player = get_player(player_id)
    if player == nil or type(jass.SetPlayerState) ~= "function" or GOLD_STATE == nil then
        return false
    end
    jass.SetPlayerState(player, GOLD_STATE, clamp_gold(amount))
    return true
end

local function get_handle_id(handle)
    if handle == nil or type(jass.GetHandleId) ~= "function" then return nil end
    return jass.GetHandleId(handle)
end

local function get_unit_player_id(unit_handle)
    local handle_id = get_handle_id(unit_handle)
    if handle_id ~= nil and hero_players[handle_id] ~= nil then
        return hero_players[handle_id]
    end
    if unit_handle == nil or type(jass.GetOwningPlayer) ~= "function" or type(jass.GetPlayerId) ~= "function" then
        return nil
    end
    local owner = jass.GetOwningPlayer(unit_handle)
    if owner == nil then return nil end
    local player_id = jass.GetPlayerId(owner)
    if active_players[player_id] then return player_id end
    return nil
end

local function get_bonus(player_id)
    local maximum = math.max(0, math.floor(tonumber(config.settings.maxGoldDropBonusPercent) or 999))
    return math.max(0, math.min(maximum, math.floor(tonumber(gold_bonus_by_player[player_id]) or 0)))
end

local function notify_gold_bonus_changed(player_id)
    local bonus = get_bonus(player_id)
    for _, listener in ipairs(gold_bonus_listeners) do
        pcall(listener, player_id, bonus)
    end
end

local function parse_integer(value)
    local number = tonumber(value)
    if number == nil or number ~= math.floor(number) then return nil end
    return number
end

-- 只记录已写入的余额差，避免把待回执、重复包或超出上限的奖励计作收入。
local function change_balance(player_id, current, balance, reason)
    if not set_native_gold(player_id, balance) then return false end
    if events and events.emit then
        local delta = get_native_gold(player_id) - current
        if delta ~= 0 then
            events.emit("pve.gold", {playerId = player_id, delta = delta, reason = reason or "adjust"})
        end
    end
    return true
end

local function apply_sync_balance(event_id, player_id, amount, spending, x, y, reason)
    if event_id <= last_applied_event_id or not valid_player_id(player_id) or amount < 0 then
        return false
    end
    -- 交易和原生商店可在发送、接收之间扣费。收到回执后以本帧余额为准。
    local current = get_native_gold(player_id)
    local new_balance = current + (spending and -amount or amount)
    if new_balance < 0 then return false end
    last_applied_event_id = event_id
    local applied = change_balance(player_id, current, new_balance, reason)
    if applied and x ~= nil and y ~= nil then
        damage_numbers.show_gold(x, y, amount)
    end
    return applied
end

local function on_sync_message(message, sender_id)
    local parts = sync.split(message or "", "|")
    if (parts[1] ~= "GOLD_AWARD" and parts[1] ~= "GOLD_SPEND") or parts[2] ~= tostring(sync.get_version()) then
        return
    end
    if sender_id ~= HOST_PLAYER_ID then
        return
    end
    local event_id = parse_integer(parts[3])
    local player_id = parse_integer(parts[4])
    local amount = parse_integer(parts[5])
    local new_balance = parse_integer(parts[6])
    if event_id == nil or player_id == nil or not active_players[player_id] or amount == nil or new_balance == nil
        or event_id <= 0 or amount < 0 or new_balance < 0 then
        return
    end
    apply_sync_balance(event_id, player_id, amount, parts[1] == "GOLD_SPEND",
        tonumber(parts[7]), tonumber(parts[8]), parts[9] or parts[1])
end

local function broadcast_balance(kind, player_id, amount, new_balance, x, y, reason)
    next_event_id = next_event_id + 1
    local message = table.concat({
        kind,
        tostring(sync.get_version()),
        tostring(next_event_id),
        tostring(player_id),
        tostring(amount),
        tostring(new_balance),
        x ~= nil and tostring(math.floor(x)) or "-",
        y ~= nil and tostring(math.floor(y)) or "-",
        tostring(reason or kind):gsub("[|\r\n]", "_"):sub(1, 60),
    }, "|")
    return sync.broadcast(message)
end

local function on_damage_report(report)
    if type(report) ~= "table" then return end
    local target = report.target
    local info = monster_by_unit[target]
    if info == nil or (info.kind ~= "elite" and info.kind ~= "boss") then return end

    local source = report.source
    local player_id = get_unit_player_id(source)
    local damage = math.floor(tonumber(report.amount) or 0)
    if player_id == nil or damage <= 0 then return end

    local remaining = math.max(0, info.maxLife - info.recordedDamage)
    local effective_damage = math.min(damage, remaining)
    if effective_damage <= 0 then return end
    info.contributions[player_id] = (info.contributions[player_id] or 0) + effective_damage
    info.recordedDamage = info.recordedDamage + effective_damage
end

local function issue_award(player_id, raw_amount, kind, x, y, reason)
    if not valid_player_id(player_id) or raw_amount <= 0 then return false end
    local amount = formula.apply_bonus(raw_amount, get_bonus(player_id), config.settings.maxGoldDropBonusPercent)
    if amount <= 0 then return false end
    local current = get_native_gold(player_id)
    local new_balance = clamp_gold(current + amount)
    local actual_amount = new_balance - current
    if actual_amount <= 0 then return false end
    return broadcast_balance(kind or "GOLD_AWARD", player_id, actual_amount, new_balance, x, y, reason)
end

local function settle_monster(info, dying_unit)
    if not sync.is_host() then return end
    local pool = formula.base_reward(units, info.rawcode)
    if pool <= 0 then return end

    local x = type(jass.GetUnitX) == "function" and jass.GetUnitX(dying_unit) or nil
    local y = type(jass.GetUnitY) == "function" and jass.GetUnitY(dying_unit) or nil
    local awards = {}
    if info.kind == "normal" then
        local killer = type(jass.GetKillingUnit) == "function" and jass.GetKillingUnit() or nil
        local killer_id = get_unit_player_id(killer)
        if killer_id ~= nil then awards[killer_id] = pool end
    else
        awards = formula.split_by_damage(pool, info.contributions)
        if next(awards) == nil then
            local killer = type(jass.GetKillingUnit) == "function" and jass.GetKillingUnit() or nil
            local killer_id = get_unit_player_id(killer)
            if killer_id ~= nil then awards[killer_id] = pool end
        end
    end

    local kind = units[info.rawcode].baseUnitId == "G0M1" and "special_gold" or info.kind
    for player_id, amount in pairs(awards) do
        issue_award(player_id, amount, "GOLD_AWARD", x, y, "monster." .. kind)
    end
end

local function on_unit_death()
    local dying_unit = type(jass.GetDyingUnit) == "function" and jass.GetDyingUnit() or nil
    local info = monster_by_unit[dying_unit]
    if info == nil or info.settled then return end
    info.settled = true
    monster_by_unit[dying_unit] = nil
    settle_monster(info, dying_unit)
end

--- 注册新生成的怪物；奖励直接读取该单位难度变体的 goldRep。
---@param unit_handle unit 怪物句柄
---@param kind string normal、elite 或 boss
---@param rawcode string 最终难度变体 Rawcode
---@param generation integer 当前槽位生成代
---@param max_life integer 当前 unit.xlsx 变体物编的最大生命
function module.register_monster(unit_handle, kind, rawcode, generation, max_life)
    if not started or unit_handle == nil or type(rawcode) ~= "string" then return false end
    local info = {
        kind = kind,
        rawcode = rawcode,
        generation = math.max(1, math.floor(tonumber(generation) or 1)),
        maxLife = math.max(1, math.floor(tonumber(max_life) or 1)),
        recordedDamage = 0,
        contributions = {},
        settled = false,
    }
    monster_by_unit[unit_handle] = info
    return true
end

--- 清理自然到期移除的怪物注册信息；不会结算金币。
---@param unit_handle unit 怪物句柄
---@return boolean removed 是否存在并已移除
function module.unregister_monster(unit_handle)
    if unit_handle == nil or monster_by_unit[unit_handle] == nil then return false end
    monster_by_unit[unit_handle] = nil
    return true
end

function module.get(player_id)
    return get_native_gold(player_id)
end

--- 仅在所有客户端共同执行的同步回调中调用。失败时不改变余额。
function module.adjust_sync(player_id, delta, reason)
    if not started or not active_players[player_id] or not is_integer(delta) or delta == 0 then return false end
    local current = get_native_gold(player_id)
    local balance = current + delta
    if clamp_gold(balance) ~= balance then return false end
    return change_balance(player_id, current, balance, reason)
end

function module.get_local()
    return module.get(sync.get_local_player_id())
end

function module.get_gold_bonus(player_id)
    return get_bonus(player_id)
end

--- 订阅金币掉落加成变化；监听器只用于本地显示刷新。
---@param listener fun(playerId:integer, newBonusPercent:integer)
---@return boolean added
function module.subscribe_gold_bonus(listener)
    if type(listener) ~= "function" then return false end
    table.insert(gold_bonus_listeners, listener)
    return true
end

--- 增加玩家的金币掉落加成属性；不修改原生金币余额。
function module.add_gold_bonus(player_id, percent)
    if not valid_player_id(player_id) or not is_integer(percent) then return false end
    local next_bonus = math.max(0, get_bonus(player_id) + percent)
    gold_bonus_by_player[player_id] = next_bonus
    notify_gold_bonus_changed(player_id)
    return true
end

--- 房主向指定玩家发放金币；未来商店、任务奖励等系统可复用。
function module.add(player_id, amount, reason)
    if not started or not sync.is_host() or not valid_player_id(player_id) or not is_integer(amount) or amount <= 0 then
        return false
    end
    return issue_award(player_id, amount, "GOLD_AWARD", nil, nil, reason)
end

--- 房主尝试扣除原生金币；未来神秘商店可复用。
function module.try_spend(player_id, amount, reason)
    if not started or not sync.is_host() or not valid_player_id(player_id) or not is_integer(amount) or amount <= 0 then
        return false
    end
    local current = get_native_gold(player_id)
    if current < amount then return false end
    return broadcast_balance("GOLD_SPEND", player_id, amount, current - amount, nil, nil, reason)
end

function module.start(selection, hero_results)
    if started then return false end
    runtime_scope = lifecycle and lifecycle.acquire("gold.main", function()
        started, sync_available, death_trigger = false, false, nil
        sync.stop()
        active_players, hero_players, gold_bonus_by_player = {}, {}, {}
    end) or nil
    local difficulty, message = monster_config.create_difficulty(selection)
    if difficulty == nil then
        print("金币系统启动失败：" .. tostring(message))
        return false
    end

    hero_results = hero_results or {}
    local active_count = 0
    for _, result in ipairs(hero_results) do
        local player_id = result.playerId
        if valid_player_id(player_id) and result.unit ~= nil and not active_players[player_id] then
            active_players[player_id] = true
            active_count = active_count + 1
            local handle_id = get_handle_id(result.unit)
            if handle_id ~= nil then hero_players[handle_id] = player_id end
        end
    end
    if active_count <= 0 then
        print("金币系统启动失败：没有有效玩家英雄")
        return false
    end

    sync_available = sync.start(on_sync_message)
    if not sync_available and active_count > 1 then
        print("金币系统已禁用：多人模式缺少同步接口")
        return false
    end

    difficulty_mode_id = difficulty.modeId
    difficulty_level = difficulty.level
    for player_id in pairs(active_players) do
        set_native_gold(player_id, config.settings.initialGold)
        gold_bonus_by_player[player_id] = 0
        notify_gold_bonus_changed(player_id)
    end

    if type(jass.CreateTrigger) ~= "function" or type(jass.TriggerAddAction) ~= "function" then
        print("金币系统启动失败：缺少触发器接口")
        return false
    end
    death_trigger = jass.CreateTrigger()
    if death_trigger == nil then
        print("金币系统启动失败：触发器创建失败")
        return false
    end
    if runtime_scope ~= nil then resource_api.trigger(runtime_scope, death_trigger) end
    if type(jass.TriggerRegisterPlayerUnitEvent) ~= "function" then
        print("金币系统启动失败：缺少单位死亡事件接口")
        return false
    end
    jass.TriggerRegisterPlayerUnitEvent(death_trigger, jass.Player(NEUTRAL_HOSTILE_PLAYER_ID), jass.EVENT_PLAYER_UNIT_DEATH, nil)
    jass.TriggerAddAction(death_trigger, on_unit_death)
    if events ~= nil and type(events.on) == "function" then
        local listener = events.on("combat.damage", on_damage_report, 0)
        if runtime_scope then runtime_scope:own(function() events.off(listener) end) end
    else
        damage_service.subscribe(on_damage_report)
    end
    started = true
    print(string.format("金币系统已启动：奖励读取 unit.xlsx 最终变体，模式=%d，难度=%d，玩家=%d", difficulty_mode_id, difficulty_level, active_count))
    return true
end

function module.stop()
    sync.stop()
    return lifecycle ~= nil and lifecycle.release("gold.main") or false
end

function module.is_started()
    return started
end

JiuDou.publish("gameplay.gold.main", module)
return module
