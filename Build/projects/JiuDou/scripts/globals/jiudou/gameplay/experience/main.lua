--- PVE 英雄经验系统。
--- 负责自定义英雄等级、怪物经验结算、经验加成与多人同步。
local jass = J.Common
local config = JiuDou.config.experience
local units = JiuDou.config.units
local monster_config = JiuDou.module("gameplay.monster.config")
local formula = JiuDou.module("gameplay.experience.formula")
local sync = JiuDou.module("gameplay.experience.sync")
local damage_service = JiuDou.module("gameplay.combat.damage")
local hero_stats = JiuDou.module("gameplay.hero.stats")
local events = JiuDou.core and JiuDou.core.events

local module = {}
module.BREAKTHROUGH_LEVEL = 25
module.BREAKTHROUGH_COSTS = {1000, 1200, 1500, 1800, 2200}
module.BREAKTHROUGH_LIMIT = #module.BREAKTHROUGH_COSTS
module.BREAKTHROUGH_THRESHOLDS = {[0] = 0}
for i, cost in ipairs(module.BREAKTHROUGH_COSTS) do
    module.BREAKTHROUGH_THRESHOLDS[i] = module.BREAKTHROUGH_THRESHOLDS[i - 1] + cost
end
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local resource_api = JiuDou.core and JiuDou.core.resource
local runtime_scope = nil

local HOST_PLAYER_ID = 0
local MAX_PLAYER_ID = 11
local NEUTRAL_HOSTILE_PLAYER_ID = 12

local started = false
local sync_available = false
local death_trigger = nil
local next_event_id = 0
local last_applied_event_id = 0
local difficulty_mode_id = 1
local difficulty_level = 1
local pacing_elapsed, pacing_stage
local pacing_curve = formula.pacing_curve(config.levels or {})
local breakthrough_xp, overflow_limit, xp_limit = 0, 0, 0
local session_serial, multiplayer = 0, false
local states_by_player = {}
local states_by_hero = {}
local hero_players = {}
local active_players = {}
local monster_by_unit = {}
local listeners = {}

local function is_integer(value)
    return type(value) == "number" and value == math.floor(value)
end

local function valid_player_id(player_id)
    return is_integer(player_id) and player_id >= 0 and player_id <= MAX_PLAYER_ID
end

local function parse_integer(value)
    local number = tonumber(value)
    if number == nil or number ~= math.floor(number) then return nil end
    return number
end

local function get_player(player_id)
    if not valid_player_id(player_id) or type(jass.Player) ~= "function" then return nil end
    return jass.Player(player_id)
end

local function get_handle_id(handle)
    if handle == nil or type(jass.GetHandleId) ~= "function" then return nil end
    return jass.GetHandleId(handle)
end

local function get_player_id_from_unit(unit_handle)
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
    return active_players[player_id] and player_id or nil
end

local function level_config(level)
    local levels = config.levels or {}
    return levels[tostring(level)] or levels[level]
end

local function max_level()
    return math.max(1, math.floor(tonumber(config.settings and config.settings.maxLevel) or 25))
end

local function required_exp(level)
    local entry = level_config(level)
    return math.max(0, math.floor(tonumber(entry and entry.requiredExp) or 0))
end

local function calculate_progress(total_exp)
    local remaining = math.max(0, math.floor(tonumber(total_exp) or 0))
    local maximum = max_level()
    for level = 1, maximum - 1 do
        local required = required_exp(level)
        if remaining < required then
            return level, remaining, required
        end
        remaining = remaining - required
    end
    return maximum, 0, 0
end

local function copy_state(state)
    if state == nil then
        return { level = 1, maxLevel = max_level(), totalExp = 0, currentExp = 0, nextLevelExp = required_exp(1), bonusPercent = 0 }
    end
    return {
        level = state.level,
        maxLevel = max_level(),
        totalExp = state.totalExp,
        currentExp = state.currentExp,
        nextLevelExp = state.nextLevelExp,
        bonusPercent = state.bonusPercent,
    }
end

local function notify(player_id)
    local state = states_by_player[player_id]
    if state == nil then return end
    local snapshot = copy_state(state)
    for _, listener in ipairs(listeners) do
        pcall(listener, state.hero, snapshot)
    end
end

local function set_native_xp_handicap(player_id)
    local player = get_player(player_id)
    if player ~= nil and type(jass.SetPlayerHandicapXP) == "function" then
        jass.SetPlayerHandicapXP(player, 0.0)
        return true
    end
    return false
end

local function set_native_level(state, previous_level, next_level)
    local hero = state.hero
    if hero == nil or type(jass.SetHeroLevel) ~= "function" then return false end
    if next_level <= previous_level then return true end
    local can_read_points = type(jass.GetHeroLevel) == "function" and type(jass.GetHeroSkillPoints) == "function"
    for level = previous_level + 1, next_level do
        local native_level = can_read_points and jass.GetHeroLevel(hero)
        local points_before = can_read_points and jass.GetHeroSkillPoints(hero)
        jass.SetHeroLevel(hero, level, false)
        -- 原生技能学满后，引擎会截掉新增技能点。差额由通用被动的余额保留。
        if points_before and native_level < level and jass.GetHeroLevel(hero) == level then
            local missing = points_before + 1 - jass.GetHeroSkillPoints(hero)
            if missing > 0 then state.extraSkillPoints = state.extraSkillPoints + missing end
        end
    end
    return true
end

local function refresh_state(state, total_exp, force_level)
    local previous_level = state.level
    local level, current_exp, next_level_exp = calculate_progress(total_exp)
    state.totalExp = math.max(0, math.floor(tonumber(total_exp) or 0))
    state.level = force_level or level
    state.currentExp = current_exp
    state.nextLevelExp = next_level_exp
    if state.level > previous_level then
        set_native_level(state, previous_level, state.level)
        hero_stats.refresh(state.hero)
    end
end

local function get_bonus(state)
    local maximum = math.max(0, math.floor(tonumber(config.settings and config.settings.maxExpBonusPercent) or 100))
    return math.max(0, math.min(maximum, math.floor(tonumber(state and state.bonusPercent) or 0)))
end

local function apply_state(event_id, player_id, total_exp, bonus_percent)
    if event_id <= last_applied_event_id or not valid_player_id(player_id) then return false end
    local state = states_by_player[player_id]
    if state == nil then return false end
    last_applied_event_id = event_id
    state.bonusPercent = math.max(0, math.min(
        math.floor(tonumber(config.settings and config.settings.maxExpBonusPercent) or 100),
        math.floor(tonumber(bonus_percent) or 0)
    ))
    refresh_state(state, total_exp)
    notify(player_id)
    return true
end

local function on_sync_message(message, sender_id, local_preview)
    local parts = sync.split(message or "", "|")
    if parts[1] ~= "STATE" or parts[2] ~= tostring(sync.get_version()) then return end
    if sender_id ~= HOST_PLAYER_ID or parts[7] ~= tostring(session_serial) then return end
    local event_id = parse_integer(parts[3])
    local player_id = parse_integer(parts[4])
    local total_exp = parse_integer(parts[5])
    local bonus_percent = parse_integer(parts[6])
    if event_id == nil or player_id == nil or total_exp == nil or bonus_percent == nil
        or event_id <= 0 or total_exp < 0 or bonus_percent < 0 then
        return
    end
    -- 房主发送时会预先刷新。同一广播回到全部客户端后，才允许消费溢出经验。
    -- 房主可能已预先收到下一笔，回执去重必须独立于原有的经验状态序号。
    local state = states_by_player[player_id]
    if state and overflow_limit > 0 and (not multiplayer or not local_preview)
        and event_id > state.confirmedEvent then
        state.confirmedEvent = event_id
        if total_exp >= breakthrough_xp then
            state.overflow = math.min(overflow_limit, total_exp - breakthrough_xp)
        end
    end
    apply_state(event_id, player_id, total_exp, bonus_percent)
end

local function broadcast_state(player_id)
    local state = states_by_player[player_id]
    if state == nil then return false end
    next_event_id = next_event_id + 1
    local message = table.concat({
        "STATE",
        tostring(sync.get_version()),
        tostring(next_event_id),
        tostring(player_id),
        tostring(state.totalExp),
        tostring(get_bonus(state)),
        tostring(session_serial),
    }, "|")
    return sync.broadcast(message)
end

local broadcast_state_after_update

local function can_gain(state)
    return state and state.totalExp < xp_limit
end

local function award_player(player_id, raw_amount)
    local state = states_by_player[player_id]
    if not can_gain(state) or raw_amount <= 0 then return false end
    local amount = formula.apply_bonus(
        raw_amount,
        get_bonus(state),
        config.settings and config.settings.maxExpBonusPercent or 100
    )
    if amount <= 0 then return false end
    local next_total = state.totalExp + amount
    return broadcast_state_after_update(player_id, next_total)
end

broadcast_state_after_update = function(player_id, total_exp)
    local state = states_by_player[player_id]
    if state == nil then return false end
    refresh_state(state, math.min(total_exp, xp_limit))
    return broadcast_state(player_id)
end

local function settle_monster(info)
    if not sync.is_host() then return end
    local pool = formula.base_reward(units, info.rawcode)
    if pool <= 0 then return end

    local awards
    if info.kind ~= "normal" and next(info.contributions) then
        -- 到达 25 级的队员保留原始份额，低于 25 级的队员继续用原有节奏调节。
        if pacing_elapsed then
            local lowest, capped = math.huge, false
            for player_id in pairs(info.contributions) do
                local state = states_by_player[player_id]
                if state then
                    lowest = math.min(lowest, state.totalExp)
                    if state.totalExp >= breakthrough_xp then capped = true end
                end
            end
            if capped and lowest < breakthrough_xp then
                awards = formula.split_by_damage(pool, info.contributions)
                for id, share in pairs(awards) do
                    local state = states_by_player[id]
                    if state and state.totalExp < breakthrough_xp then
                        awards[id] = formula.stage_pool(share, pacing_elapsed, lowest, pacing_curve, pacing_stage)
                    end
                end
            else
                pool = formula.stage_pool(pool, pacing_elapsed, lowest, pacing_curve, pacing_stage)
            end
        end
        awards = awards or formula.split_by_damage(pool, info.contributions)
    end
    if not awards or not next(awards) then
        -- 普通怪和缺少伤害记录的怪仍按最后一击发给所属玩家。
        local killer = type(jass.GetKillingUnit) == "function" and jass.GetKillingUnit() or nil
        local killer_id = get_player_id_from_unit(killer)
        if killer_id == nil then return end
        if pacing_elapsed then
            pool = formula.stage_pool(pool, pacing_elapsed, states_by_player[killer_id].totalExp, pacing_curve, pacing_stage)
        end
        awards = {[killer_id] = pool}
    end

    for player_id, amount in pairs(awards) do
        award_player(player_id, amount)
    end
end

local function on_damage_report(report)
    if type(report) ~= "table" then return end
    local target = report.target
    local info = monster_by_unit[target]
    if info == nil or (info.kind ~= "elite" and info.kind ~= "boss") then return end
    local source = report.source
    local player_id = get_player_id_from_unit(source)
    local damage = math.floor(tonumber(report.amount) or 0)
    if player_id == nil or damage <= 0 then return end
    local remaining = math.max(0, info.maxLife - info.recordedDamage)
    local effective_damage = math.min(damage, remaining)
    if effective_damage <= 0 then return end
    info.contributions[player_id] = (info.contributions[player_id] or 0) + effective_damage
    info.recordedDamage = info.recordedDamage + effective_damage
end

local function on_unit_death()
    local dying_unit = type(jass.GetDyingUnit) == "function" and jass.GetDyingUnit() or nil
    local info = monster_by_unit[dying_unit]
    if info == nil or info.settled then return end
    info.settled = true
    monster_by_unit[dying_unit] = nil
    settle_monster(info)
end

---@param unit_handle unit 怪物句柄
---@param kind string normal、elite 或 boss
---@param rawcode string 怪物 Rawcode
---@param generation integer 当前刷怪代数
---@param max_life integer 当前 unit.xlsx 变体物编的最大生命
---@return boolean registered 是否注册成功
function module.register_monster(unit_handle, kind, rawcode, generation, max_life)
    if not started or unit_handle == nil or type(rawcode) ~= "string" then return false end
    local row = units[rawcode]
    if not row or type(row.expReward) ~= "number" or row.expReward < 0 then
        print("经验系统拒绝注册无效怪物经验：" .. rawcode)
        return false
    end
    monster_by_unit[unit_handle] = {
        kind = kind,
        rawcode = rawcode,
        generation = math.max(1, math.floor(tonumber(generation) or 1)),
        maxLife = math.max(1, math.floor(tonumber(max_life) or 1)),
        recordedDamage = 0,
        contributions = {},
        settled = false,
    }
    return true
end

--- 清理自然到期移除的怪物注册信息；不会结算经验。
---@param unit_handle unit 怪物句柄
---@return boolean removed 是否存在并已移除
function module.unregister_monster(unit_handle)
    if unit_handle == nil or monster_by_unit[unit_handle] == nil then return false end
    monster_by_unit[unit_handle] = nil
    return true
end

function module.get_snapshot(hero)
    return copy_state(states_by_hero[hero])
end

--- 返回当前可用于通用被动的额外技能点数。
---@param hero unit 英雄句柄
---@return integer points 剩余点数
function module.get_extra_skill_points(hero)
    local state = states_by_hero[hero]
    return state and state.extraSkillPoints or 0
end

--- 由通用被动的同步学习事件扣除或退回一点额外技能点。
---@param hero unit 英雄句柄
---@param delta integer 扣点为 -1，退回为 1
---@return boolean changed 是否已变更余额
function module.modify_extra_skill_points(hero, delta)
    local state = states_by_hero[hero]
    if not state or (delta ~= -1 and delta ~= 1) or state.extraSkillPoints + delta < 0 then return false end
    state.extraSkillPoints = state.extraSkillPoints + delta
    return true
end

--- 返回同步确认的累计突破经验。25 级前或非 PVE 返回 nil。
function module.get_overflow(hero)
    local state = states_by_hero[hero]
    return state and state.overflow
end

---训练 GM 使用的精确经验发放；不经过经验加成公式。
---@param player_id integer
---@param amount integer
---@return boolean granted
function module.grant(player_id, amount)
    if not started or not sync.is_host() or not valid_player_id(player_id)
        or not is_integer(amount) or amount < 1 then
        return false
    end
    local state = states_by_player[player_id]
    if not can_gain(state) then return false end
    return broadcast_state_after_update(player_id, state.totalExp + amount)
end



function module.get_exp_bonus(player_id)
    return get_bonus(states_by_player[player_id])
end

function module.set_bonus_source(player_id, source_id, percent)
    if not started or not sync.is_host() or not valid_player_id(player_id)
        or type(source_id) ~= "string" or source_id == "" then return false end
    local state = states_by_player[player_id]
    if state == nil then return false end
    state.sources[source_id] = math.max(0, math.floor(tonumber(percent) or 0))
    local total = math.max(0, math.floor(tonumber(config.settings and config.settings.initialExpBonusPercent) or 0))
    for _, value in pairs(state.sources) do total = total + value end
    state.bonusPercent = math.min(
        math.max(0, math.floor(tonumber(config.settings and config.settings.maxExpBonusPercent) or 100)),
        total
    )
    return broadcast_state(player_id)
end

function module.clear_bonus_source(player_id, source_id)
    return module.set_bonus_source(player_id, source_id, 0)
end

---@param listener fun(hero:unit, snapshot:table)
---@return boolean added 是否添加成功
function module.subscribe(listener)
    if type(listener) ~= "function" then return false end
    table.insert(listeners, listener)
    return true
end

---@param selection ModeSelection PVE 模式选择
---@param hero_results HeroSelectionResult[] 已创建英雄
---@return boolean started_now 是否启动成功
function module.start(selection, hero_results)
    if started then return false end
    runtime_scope = lifecycle and lifecycle.acquire("experience.main", function()
        started, sync_available, death_trigger = false, false, nil
        pacing_elapsed, monster_by_unit = nil, {}
        states_by_player, states_by_hero, hero_players, active_players = {}, {}, {}, {}
        sync.stop()
    end) or nil
    local difficulty, message
    if type(selection) == "table" and selection.category == "TRAINING" then
        difficulty = monster_config.create_training_difficulty()
    else
        difficulty, message = monster_config.create_difficulty(selection)
    end
    if difficulty == nil then
        print("经验系统启动失败：" .. tostring(message))
        return false
    end
    states_by_player = {}
    states_by_hero = {}
    hero_players = {}
    active_players = {}
    session_serial = session_serial + 1
    multiplayer = #(hero_results or {}) > 1
    breakthrough_xp, xp_limit = 0, 0
    for level = 1, max_level() - 1 do
        local required = required_exp(level)
        xp_limit = xp_limit + required
        if level < module.BREAKTHROUGH_LEVEL then breakthrough_xp = breakthrough_xp + required end
    end
    overflow_limit = selection.category == "PVE" and module.BREAKTHROUGH_THRESHOLDS[module.BREAKTHROUGH_LIMIT] or 0
    xp_limit = math.max(xp_limit, breakthrough_xp + overflow_limit)
    for _, result in ipairs(hero_results or {}) do
        local player_id = result.playerId
        if valid_player_id(player_id) and result.unit ~= nil and states_by_player[player_id] == nil then
            active_players[player_id] = true
            local handle_id = get_handle_id(result.unit)
            if handle_id ~= nil then hero_players[handle_id] = player_id end
            local initial_bonus = math.max(0, math.floor(tonumber(config.settings and config.settings.initialExpBonusPercent) or 0))
            local state = {
                playerId = player_id,
                hero = result.unit,
                totalExp = 0,
                level = 1,
                extraSkillPoints = 0,
                currentExp = 0,
                nextLevelExp = required_exp(1),
                bonusPercent = initial_bonus,
                confirmedEvent = 0,
                sources = {},
            }
            states_by_player[player_id] = state
            states_by_hero[result.unit] = state
            set_native_xp_handicap(player_id)
            if type(jass.SetHeroXP) == "function" then jass.SetHeroXP(result.unit, 0) end
        end
    end
    if next(states_by_player) == nil then
        print("经验系统启动失败：没有有效玩家英雄")
        return false
    end
    difficulty_mode_id = difficulty.modeId
    difficulty_level = difficulty.level
    sync_available = sync.start(on_sync_message)
    if not sync_available and #(hero_results or {}) > 1 then
        print("经验系统已禁用：多人模式缺少同步接口")
        return false
    end
    if type(jass.CreateTrigger) ~= "function" or type(jass.TriggerAddAction) ~= "function"
        or type(jass.TriggerRegisterPlayerUnitEvent) ~= "function" then
        print("经验系统启动失败：缺少触发器接口")
        return false
    end
    death_trigger = jass.CreateTrigger()
    if death_trigger == nil then
        print("经验系统启动失败：触发器创建失败")
        return false
    end
    if runtime_scope ~= nil then resource_api.trigger(runtime_scope, death_trigger) end
    jass.TriggerRegisterPlayerUnitEvent(
        death_trigger,
        jass.Player(NEUTRAL_HOSTILE_PLAYER_ID),
        jass.EVENT_PLAYER_UNIT_DEATH,
        nil
    )
    jass.TriggerAddAction(death_trigger, on_unit_death)
    if events ~= nil and type(events.on) == "function" then
        local damage_token = events.on("combat.damage", on_damage_report, 0)
        if runtime_scope then runtime_scope:own(function() events.off(damage_token) end) end
        if selection.category == "PVE" then
            pacing_stage = (difficulty_mode_id - 1) * 10 + difficulty_level
            pacing_elapsed = 0
            local clock_token = events.on("pve.tick", function(clock)
                pacing_elapsed = clock.elapsed
            end, 100)
            if runtime_scope then runtime_scope:own(function() events.off(clock_token) end) end
        end
    else
        damage_service.subscribe(on_damage_report)
    end
    started = true
    print(string.format("经验系统已启动：英雄等级=%d，经验读取 unit.xlsx 最终变体，模式=%d，难度=%d，玩家=%d", max_level(), difficulty_mode_id, difficulty_level, #hero_results))
    return true
end

function module.stop()
    return lifecycle ~= nil and lifecycle.release("experience.main") or false
end

function module.is_started() return started end

JiuDou.publish("gameplay.experience.main", module)
return module
