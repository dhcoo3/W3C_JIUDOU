--- PVE 战斗与奖励飘字。KK 客户端使用 B 版贴图，旧客户端使用原生文字。
local jass = J.Common
local damage_service = JiuDou.module("gameplay.combat.damage")
local events = JiuDou.core and JiuDou.core.events
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local timer_service = JiuDou.core and JiuDou.core.timer

local module = {}

local POOL_CAPACITY = 64
local UPDATE_INTERVAL_SECONDS = 0.05
local TEXT_HEIGHT = 0.021
local TEXT_HEIGHT_OFFSET = 130.0
local TEXT_VELOCITY_Y = 0.0355
local RESOURCE_WINDOW = 0.50
local CRIT_POP_DURATION = 0.15
local NORMAL = {size=TEXT_HEIGHT, duration=0.65, fade=0.33, speed=TEXT_VELOCITY_Y}
local CRITICAL = {size=TEXT_HEIGHT*1.4, duration=0.90, fade=0.52, speed=0.085}
local RECOVERY = {size=TEXT_HEIGHT, duration=0.90, fade=0.55, speed=TEXT_VELOCITY_Y}
local RESOURCE = {size=0.018, duration=0.80, fade=0.48, speed=0.028}
local BASIC_COLOR, BASIC_CRIT_COLOR = {255,228,152}, {255,151,45}
local SKILL_COLOR, SKILL_CRIT_COLOR = {103,181,255}, {168,241,255}
local HEAL_COLOR, WHITE = {80,255,100}, {255,255,255}
local HORIZONTAL_OFFSETS = {-36.0, 36.0, 0.0, -24.0, 24.0, -12.0, 12.0}
-- 一格代表对应单位的 0.1。上限用实际数值比较，超过 9999 个单位就进位。
local COMPACT_UNITS = {
    {suffix = "K", step = 100, limit = 9999000},
    {suffix = "M", step = 100000, limit = 9999000000},
    {suffix = "B", step = 100000000, limit = 9999000000000},
    {suffix = "T", step = 100000000000, limit = 9999000000000000},
    {suffix = "Qa", step = 100000000000000, limit = 9999e15},
    {suffix = "Qi", step = 100000000000000000, limit = 9999e18},
}

local function format_amount(amount)
    if amount <= 9999 then return tostring(math.floor(amount + 0.5)) end
    for _, unit in ipairs(COMPACT_UNITS) do
        if amount <= unit.limit then
            local tenths = amount // unit.step
            if amount % unit.step >= unit.step // 2 then tenths = tenths + 1 end
            return string.format("%d.%d%s", tenths // 10, tenths % 10, unit.suffix)
        end
    end
    return string.format("%.1e", amount)
end

local function native_reward_text(parts)
    local text = {}
    if parts.gold then text[#text + 1] = "|cffffd75c金币 " .. parts.gold .. "|r" end
    if parts.lumber then text[#text + 1] = "|cff74dbc3木材 " .. parts.lumber .. "|r" end
    if parts.kills then text[#text + 1] = "|cffd2afff杀敌 " .. parts.kills .. "|r" end
    return table.concat(text, "  ")
end

---@class DamageNumberEntry
---@field tag texttag 原生文本标签
---@field fadeAt number 本次开始淡出的时间
---@field expiresAt number 本次显示的结束时间
---@field active boolean 当前是否正在显示
---@field color integer[] 文字颜色
---@field startAt number 开始时间
---@field popText string|nil 暴击弹跳阶段的文本

local started = false
local warned_unavailable = false
local elapsed_seconds = 0.0
local next_pool_index = 1
local display_sequence = 0
local update_timer = nil
local combat_capacity = POOL_CAPACITY
local rewards, reward_order = {}, {}
local tracked_heroes = {}
local last_hero_life = {}
local pending_heal_fraction = {}
local tracked_recovery_targets = {}
local last_recovery_life = {}
local pending_recovery_fraction = {}
local first_damage_logged = false
local event_tokens = {}
---@type DamageNumberEntry[]
local pool = {}
local runtime_scope = nil
local renderer = nil

local function has_required_api()
    return type(jass.CreateTextTag) == "function"
        and type(jass.DestroyTextTag) == "function"
        and type(jass.GetLocalPlayer) == "function"
        and type(jass.SetTextTagText) == "function"
        and type(jass.SetTextTagPos) == "function"
        and type(jass.SetTextTagColor) == "function"
        and type(jass.SetTextTagVelocity) == "function"
        and type(jass.SetTextTagVisibility) == "function"
        and type(jass.SetTextTagSuspended) == "function"
        and type(jass.SetTextTagPermanent) == "function"
        and type(jass.SetTextTagAge) == "function"
        and type(jass.GetUnitX) == "function"
        and type(jass.GetUnitY) == "function"
        and type(jass.GetHandleId) == "function"
        and type(jass.GetOwningPlayer) == "function"
        and type(jass.IsUnitEnemy) == "function"
        and type(jass.CreateTimer) == "function"
        and type(jass.TimerStart) == "function"
end

local function hide_entry(index, entry)
    if not entry.active then
        return
    end

    if entry.styled then
        renderer.hide(index)
        entry.styled = false
    else
        jass.SetTextTagVisibility(entry.tag, false)
        jass.SetTextTagSuspended(entry.tag, true)
    end
    entry.active, entry.native = false, false
end

local function create_pool()
    for pool_index = 1, POOL_CAPACITY do
        local tag = jass.CreateTextTag()
        if tag == nil then
            return false
        end

        jass.SetTextTagPermanent(tag, true)
        jass.SetTextTagVisibility(tag, false)
        jass.SetTextTagSuspended(tag, true)
        pool[pool_index] = {
            tag = tag,
            fadeAt = 0.0,
            expiresAt = 0.0,
            active = false,
            color = WHITE,
        }
    end
    return true
end

local function is_enemy_target(source, target)
    if target == nil or type(jass.IsUnitEnemy) ~= "function" or type(jass.GetOwningPlayer) ~= "function" then
        return false
    end

    return jass.IsUnitEnemy(target, jass.GetOwningPlayer(source))
end

local function show_text(value, x, y, color, height, style, kind, reward)
    local index
    local visible = true
    if reward then
        -- 两个资源位置交替显示，密集伤害也不会挤掉刚到账的收益。
        index = reward.slot + reward.next
        reward.next = 1 - reward.next
        visible = jass.GetLocalPlayer() == reward.player
    else
        index = next_pool_index
        next_pool_index = next_pool_index % combat_capacity + 1
        display_sequence = display_sequence % #HORIZONTAL_OFFSETS + 1
        x = x + HORIZONTAL_OFFSETS[display_sequence]
    end
    local entry = pool[index]
    if entry.styled then renderer.hide(index) end
    entry.styled = visible and renderer and renderer.show(index, x, y, height, value, kind)
    if entry.styled then
        if entry.native then
            jass.SetTextTagVisibility(entry.tag, false)
            jass.SetTextTagSuspended(entry.tag, true)
        end
    else
        local text = reward and native_reward_text(value) or value
        jass.SetTextTagText(entry.tag, text, style.size)
        jass.SetTextTagPos(entry.tag, x, y, height)
        jass.SetTextTagColor(entry.tag, color[1], color[2], color[3], 255)
        jass.SetTextTagVelocity(entry.tag, 0, style.speed)
        jass.SetTextTagAge(entry.tag, 0)
        jass.SetTextTagSuspended(entry.tag, false)
        jass.SetTextTagVisibility(entry.tag, visible)
    end
    entry.native = not entry.styled
    entry.color = color
    entry.style = style
    entry.popText = not entry.styled and style == CRITICAL and value or nil
    entry.startAt = elapsed_seconds
    entry.fadeAt = elapsed_seconds + style.fade
    entry.expiresAt = elapsed_seconds + style.duration
    entry.active = true
end

local function on_hit(hit)
    if not is_enemy_target(hit.owner, hit.target) then return end
    local critical = hit.isCritical
    local kind = hit.isBasicAttack and "basic" or "skill"
    local color = hit.isBasicAttack and BASIC_COLOR or SKILL_COLOR
    if critical then
        kind = kind .. "_critical"
        color = hit.isBasicAttack and BASIC_CRIT_COLOR or SKILL_CRIT_COLOR
    end
    local text = format_amount(hit.amount)
    show_text(text, jass.GetUnitX(hit.target), jass.GetUnitY(hit.target), color,
        TEXT_HEIGHT_OFFSET, critical and CRITICAL or NORMAL, kind)
    if not first_damage_logged then
        first_damage_logged = true
        print("伤害飘字已捕获首个英雄伤害事件")
    end
end

local function add_reward(player_id, gold, lumber, kills)
    local r = rewards[player_id]
    if not r or (gold <= 0 and lumber <= 0 and kills <= 0) then return end
    r.gold, r.lumber, r.kills = r.gold + gold, r.lumber + lumber, r.kills + kills
    r.due = r.due or (elapsed_seconds + RESOURCE_WINDOW)
end

local function flush_rewards()
    for _,r in ipairs(reward_order) do
        if r.due and elapsed_seconds + 0.000001 >= r.due then
            local parts = {
                gold = r.gold > 0 and "+" .. format_amount(r.gold) or nil,
                lumber = r.lumber > 0 and "+" .. format_amount(r.lumber) or nil,
                kills = r.kills > 0 and "+" .. format_amount(r.kills) or nil,
            }
            show_text(parts, jass.GetUnitX(r.hero), jass.GetUnitY(r.hero),
                WHITE, TEXT_HEIGHT_OFFSET + 55, RESOURCE, nil, r)
            r.gold, r.lumber, r.kills, r.due = 0, 0, 0, nil
        end
    end
end

local function show_healing(hero, amount)
    show_text(format_amount(amount), jass.GetUnitX(hero), jass.GetUnitY(hero),
        HEAL_COLOR, TEXT_HEIGHT_OFFSET, RECOVERY, "heal")
end

--- 轮询英雄当前生命值，统一捕获药水、吸血、持续恢复以及其他原生/脚本恢复。
--- 只有当前生命实际增加时才显示；初始化和掉血不会产生恢复飘字。
local function sample_hero_recovery()
    if type(jass.GetUnitState) ~= "function" or jass.UNIT_STATE_LIFE == nil then
        return
    end

    for hero_id, hero in pairs(tracked_heroes) do
        local current = math.max(0.0, tonumber(jass.GetUnitState(hero, jass.UNIT_STATE_LIFE)) or 0.0)
        local previous = last_hero_life[hero_id]
        if previous ~= nil then
            local delta = current - previous
            if delta > 0.0001 and current > 0.405 then
                local total = delta + (pending_heal_fraction[hero_id] or 0.0)
                local amount = math.floor(total + 0.0001)
                pending_heal_fraction[hero_id] = total - amount
                if amount > 0 then
                    show_healing(hero, amount)
                end
            elseif delta < -0.0001 then
                pending_heal_fraction[hero_id] = 0.0
            end
        end
        last_hero_life[hero_id] = current
    end
end

local function sample_recovery_targets()
    if type(jass.GetUnitState) ~= "function" or jass.UNIT_STATE_LIFE == nil then
        return
    end

    for target_id, target in pairs(tracked_recovery_targets) do
        local current = math.max(0.0, tonumber(jass.GetUnitState(target, jass.UNIT_STATE_LIFE)) or 0.0)
        local previous = last_recovery_life[target_id]
        if previous ~= nil then
            local delta = current - previous
            if delta > 0.0001 and current > 0.405 then
                local total = delta + (pending_recovery_fraction[target_id] or 0.0)
                local amount = math.floor(total + 0.0001)
                pending_recovery_fraction[target_id] = total - amount
                if amount > 0 then
                    show_healing(target, amount)
                end
            elseif delta < -0.0001 then
                pending_recovery_fraction[target_id] = 0.0
            end
        end
        last_recovery_life[target_id] = current
    end
end

local function update_pool()
    elapsed_seconds = elapsed_seconds + UPDATE_INTERVAL_SECONDS
    flush_rewards()
    sample_hero_recovery()
    sample_recovery_targets()
    for index, entry in ipairs(pool) do
        if entry.active then
            if not entry.styled and entry.popText then
                local progress = math.min(1, (elapsed_seconds - entry.startAt) / CRIT_POP_DURATION)
                jass.SetTextTagText(entry.tag, entry.popText, TEXT_HEIGHT * (1.4 - 0.25 * progress))
                jass.SetTextTagVelocity(entry.tag, 0, CRITICAL.speed + (TEXT_VELOCITY_Y - CRITICAL.speed) * progress)
                if progress == 1 then entry.popText = nil end
            end
            if elapsed_seconds >= entry.expiresAt then
                hide_entry(index, entry)
            else
                local alpha
                if elapsed_seconds >= entry.fadeAt then
                    local progress = (elapsed_seconds - entry.fadeAt) / (entry.expiresAt - entry.fadeAt)
                    alpha = math.max(0, math.floor(255 * (1.0 - progress)))
                end
                if entry.styled then
                    local age = elapsed_seconds - entry.startAt
                    local rise = age * entry.style.speed
                    if entry.style == CRITICAL then
                        local pop = math.min(age / CRIT_POP_DURATION, 1)
                        rise = age * TEXT_VELOCITY_Y + 0.013 * pop * (2 - pop)
                    end
                    renderer.update(index, rise, alpha)
                elseif alpha then
                    jass.SetTextTagColor(entry.tag, entry.color[1], entry.color[2], entry.color[3], alpha)
                end
            end
        end
    end
end

--- 为新生成的敌方单位注册受伤事件。
--- Warcraft III 1.27 仅支持指定单位的 EVENT_UNIT_DAMAGED，不能注册全局玩家受伤事件。
---@param target unit 敌方单位句柄
---@return boolean registered 是否成功注册或已注册
function module.register_target(target, is_boss, armor)
    return damage_service.register_target(target, is_boss, armor)
end

--- Register a unit for recovery floating text. Initial life is recorded to avoid spawn noise.
---@param target unit unit handle
---@return boolean registered whether registration succeeded
function module.register_recovery_target(target)
    if not started or target == nil or type(jass.GetHandleId) ~= "function"
        or type(jass.GetUnitState) ~= "function" or jass.UNIT_STATE_LIFE == nil then
        return false
    end
    local target_id = jass.GetHandleId(target)
    if target_id == nil then return false end
    tracked_recovery_targets[target_id] = target
    last_recovery_life[target_id] = math.max(0.0,
        tonumber(jass.GetUnitState(target, jass.UNIT_STATE_LIFE)) or 0.0)
    pending_recovery_fraction[target_id] = 0.0
    return true
end

---@param target unit unit handle
---@return boolean unregistered whether the target was registered
function module.unregister_recovery_target(target)
    if target == nil or type(jass.GetHandleId) ~= "function" then return false end
    local target_id = jass.GetHandleId(target)
    if target_id == nil or tracked_recovery_targets[target_id] == nil then return false end
    tracked_recovery_targets[target_id] = nil
    last_recovery_life[target_id] = nil
    pending_recovery_fraction[target_id] = nil
    return true
end

--- 全客户端同步分配标签，只对获得收益的玩家显示资源飘字。
function module.start(hero_results)
    if started then
        return false
    end
    if not has_required_api() or not events then
        if not warned_unavailable then
            warned_unavailable = true
            print("伤害飘字未启动：当前运行时缺少 texttag 或单位受伤事件接口")
        end
        return false
    end

    local hero_count = 0
    for _, result in ipairs(hero_results or {}) do
        if result.unit ~= nil then
            local hero_id = jass.GetHandleId(result.unit)
            local player = jass.GetOwningPlayer(result.unit)
            local id = result.playerId or jass.GetPlayerId(player)
            local reward = {hero=result.unit, player=player, slot=POOL_CAPACITY - 2 * #reward_order - 1,
                next=0, gold=0, lumber=0, kills=0}
            rewards[id] = reward
            reward_order[#reward_order+1] = reward
            tracked_heroes[hero_id] = result.unit
            if type(jass.GetUnitState) == "function" and jass.UNIT_STATE_LIFE ~= nil then
                last_hero_life[hero_id] = math.max(0.0,
                    tonumber(jass.GetUnitState(result.unit, jass.UNIT_STATE_LIFE)) or 0.0)
            end
            hero_count = hero_count + 1
        end
    end
    combat_capacity = POOL_CAPACITY - 2 * hero_count
    if hero_count == 0 then
        return false
    end
    runtime_scope = lifecycle and lifecycle.acquire("combat.damage_numbers", function()
        for _,token in ipairs(event_tokens) do events.off(token) end
        if renderer then renderer.destroy() end
        for _,entry in ipairs(pool) do jass.DestroyTextTag(entry.tag) end
        event_tokens = {}
        started, update_timer, renderer = false, nil, nil
        elapsed_seconds, next_pool_index, display_sequence = 0.0, 1, 0
        tracked_heroes, last_hero_life, pool = {}, {}, {}
        tracked_recovery_targets, last_recovery_life, pending_recovery_fraction = {}, {}, {}
        rewards, reward_order = {}, {}
    end) or nil
    if not create_pool() or not damage_service.start(hero_results) then
        module.stop()
        print("伤害飘字未启动：对象池或受伤事件创建失败")
        return false
    end
    local custom = JiuDou.platform and JiuDou.platform.combat_text
    renderer = custom and custom.create()
    event_tokens = {
        events.on("combat.hit_resolved", on_hit),
        events.on("pve.gold", function(info)
            if info.delta > 0 then add_reward(info.playerId, info.delta, 0, 0) end
        end),
        events.on("economy.kills_changed", function(info)
            add_reward(info.playerId, 0, info.lumberDelta or 0, info.killDelta or 0)
        end),
    }

    update_timer = timer_service and timer_service.every(UPDATE_INTERVAL_SECONDS, update_pool, runtime_scope) or nil
    if update_timer == nil then
        module.stop()
        print("伤害飘字未启动：对象池计时器创建失败")
        return false
    end
    started = true
    print(string.format("伤害飘字已启动：英雄=%d，对象池=%d", hero_count, POOL_CAPACITY))
    return true
end

function module.stop()
    return lifecycle ~= nil and lifecycle.release("combat.damage_numbers") or false
end

JiuDou.publish("gameplay.combat.damage_numbers", module)
return module
