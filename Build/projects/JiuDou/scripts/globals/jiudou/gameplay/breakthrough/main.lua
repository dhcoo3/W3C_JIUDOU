--- 25 级解锁的三选一。只在同步操作与 PVE 公共时钟内推进。
local jass = J.Common
local core = JiuDou.core
local xp = JiuDou.module("gameplay.experience.main")
local stats = JiuDou.module("gameplay.hero.stats")
local gold = JiuDou.module("gameplay.gold.main")
local domain = JiuDou.module("gameplay.domain.main")
local field = JiuDou.module("gameplay.adventure.field")
local module = {}
local PRICE, SACRIFICES, TIMEOUT = 1500, 3, 30
local SOURCE = "breakthrough"
local players, heroes, scope = {}, {}, nil
local serial, elapsed = 0, 0

-- 进化分支和觉醒保留原始行为。此处只增加对应技能的实际判定半径。
local signature = {
    H0N0 = {"逐日", "贯日箭", "A0N1", 5, "reward"},
    H0W0 = {"撼山", "筋斗突进", "A0W2", 20, "hit"},
    H0B0 = {"裂土", "践踏反击", "A0B4", 20, "ring"},
    H0E0 = {"霜潮", "冰龙卷", "A0E2", 16, "frostHit"},
}

-- 按确定顺序读取当前佩戴的祝福，选项一旦生成即锁定，换祝福也不会改变已展示的奖励。
local resonance = {
    {"雷霆", "attack_speed_percent", "攻速", 10, "thunderHit", "thunder"},
    {"寒冰", "intelligence", "智力", 30, "frostHit", "ice"},
    {"烈焰", "attack", "攻击", 120, "fire", "fire"},
    {"生命", "health_amplification_percent", "生命增幅", 6, "heal", "life"},
    {"贪婪", "agility", "敏捷", 30, "reward", "greed"},
    {"智慧", "intelligence", "智力", 30, "reward", "wisdom"},
    {"神兵", "armor", "护甲", 50, "hit", "forge"},
    {"暗影", "basic_attack_bonus_percent", "普攻伤害", 10, "wolf", "shadow"},
    {"混沌", "strength", "力量", 30, "ring", "chaos"},
}
local alternatives = {
    {"强体", "strength", "力量", 20, "heal"},
    {"迅捷", "agility", "敏捷", 20, "bolt"},
    {"灵识", "intelligence", "智力", 20, "ice"},
    {"铁壁", "armor", "护甲", 30, "hit"},
    {"血气", "health", "生命", 800, "heal"},
    {"强攻", "attack", "攻击", 100, "fire"},
}

function module.area_bonus(hero, rawcode)
    local state = heroes[hero]
    if state and state.skill and state.skill[3] == rawcode then return state.radius end
    return 0
end

local function stat_card(entry, scale)
    local amount = math.floor(entry[4] * scale)
    local suffix = entry[2]:match("_percent$") and "%" or ""
    return {
        label = entry[1] .. (entry[6] and "共鸣" or ""),
        detail = entry[3] .. "+" .. amount .. suffix,
        key = entry[2], amount = amount, fx = entry[5],
    }
end

local function generate(state, paid)
    local scale = paid and 1.5 or 1
    local skill = state.skill
    local amount = math.floor(10 * scale)
    local first = {label = "淬炼", detail = "主属性+" .. amount, amount = amount,
        key = stats.get_primary_attribute(state.hero), fx = "reward"}
    if skill then
        first.label, first.fx = skill[1], skill[5]
        first.radius = math.floor(skill[4] * scale)
        first.detail = skill[2] .. "半径+" .. first.radius .. "，" .. first.detail
    end
    local equipped = {}
    for _, entry in ipairs(resonance) do
        if domain.has_blessing(state.id, entry[6]) then equipped[#equipped + 1] = entry end
    end
    local second = #equipped > 0 and equipped[core.random.next_integer(state.rng, 1, #equipped)]
        or {"疾风", "attack_speed_percent", "攻速", 8, "bolt"}
    local candidates = {}
    for _, entry in ipairs(alternatives) do
        if entry[2] ~= first.key and entry[2] ~= second[2] then candidates[#candidates + 1] = entry end
    end
    local third = candidates[core.random.next_integer(state.rng, 1, #candidates)]
    state.offer = {paid = paid, deadline = elapsed + TIMEOUT,
        options = {first, stat_card(second, scale), stat_card(third, scale)}}
    state.revision = state.revision + 1
    field.notice((paid and "命运祭献 · 已扣1500金" or "突破 · 第" .. (state.count + 1) .. "次")
        .. "，请选择强化，30秒后自动选「" .. first.label .. "」。", state.id)
end

local function ready(state)
    return state.count < xp.BREAKTHROUGH_LIMIT and state.overflow >= xp.BREAKTHROUGH_THRESHOLDS[state.count + 1]
end

local function choose(state, index, auto)
    local offer = state.offer
    local card = offer.options[index]
    if not card then return false, "强化选项无效" end
    local values = {}
    for key, value in pairs(state.values) do values[key] = value end
    values[card.key] = (values[card.key] or 0) + card.amount
    -- 属性投影失败时撤销来源并保留本次三选一，不能再次扣金币或丢失奖励。
    if not stats.set_source(state.hero, SOURCE, values) then
        if next(state.values) then stats.set_source(state.hero, SOURCE, state.values)
        else stats.clear_source(state.hero, SOURCE) end
        offer.deadline = elapsed + 5
        return false, "强化未能生效，请重试"
    end
    state.values, state.radius = values, state.radius + (card.radius or 0)
    if not offer.paid then
        state.count = state.count + 1
        state.routeCode = (state.routeCode or 0) * 3 + index
    end
    state.route[#state.route + 1] = card.label
    state.offer, state.revision = nil, state.revision + 1
    if field.alive(state.hero) then
        field.effect(field.fx[card.fx], jass.GetUnitX(state.hero), jass.GetUnitY(state.hero))
    end
    local message = (auto and "超时自动选择 · " or "强化生效 · ") .. card.label .. "  " .. card.detail
    field.notice(message, state.id)
    -- 同一笔经验可跨越多档。立即衔接下一档，避免中途短暂显示祭献按钮。
    if ready(state) then generate(state, false) end
    return true, message
end

--- 只从已同步的操作入口调用，不能由本地 UI 直接扣款。
function module.sacrifice(id)
    local state = players[id]
    if not state or not state.overflow then return false, "英雄 25 级解锁" end
    if state.offer or ready(state) then return false, "请先完成待选强化" end
    if state.paid >= SACRIFICES then return false, "本局祭献已用完" end
    if not gold.adjust_sync(id, -PRICE, "命运祭献") then return false, "命运祭献需要1500金币" end
    state.paid = state.paid + 1
    generate(state, true)
    return true, "命运祭献已开启"
end

function module.apply(id, revision, index)
    local state = players[id]
    if not state or revision ~= state.revision then return false, "强化选项已更新" end
    if index ~= 1 and index ~= 2 and index ~= 3 then return false, "强化选项无效" end
    if state.offer then return choose(state, index, false) end
    if index ~= 1 then return false, "请重新选择" end
    return module.sacrifice(id)
end

function module.view(id)
    local state = players[id]
    if not state then return nil end
    local offer = state.offer
    local view = {
        pending = offer ~= nil, revision = state.revision, options = {},
        unlocked = state.overflow ~= nil, count = state.count, paid = offer and offer.paid,
        history = table.concat(state.route, " · "),
    }
    if offer then
        view.title = offer.paid and "祭献 · 高品质" or ("突破 " .. (state.count + 1) .. "/" .. xp.BREAKTHROUGH_LIMIT)
        view.info = math.max(0, math.ceil(offer.deadline - elapsed)) .. "秒后自动选首项"
        for i, card in ipairs(offer.options) do
            view.options[i] = {label = card.label, detail = card.detail}
        end
    else
        view.title = "突破 " .. state.count .. "/" .. xp.BREAKTHROUGH_LIMIT
        view.info = not state.overflow and ("25 级解锁，首档需" .. xp.BREAKTHROUGH_COSTS[1] .. "经验")
            or (state.count == xp.BREAKTHROUGH_LIMIT and "本局突破已满"
            or ("经验 " .. (state.overflow - xp.BREAKTHROUGH_THRESHOLDS[state.count])
                .. "/" .. xp.BREAKTHROUGH_COSTS[state.count + 1]))
        if state.paid < SACRIFICES then
            view.options[1] = {label = "命运祭献", disabled = not state.overflow,
                detail = PRICE .. "金 · 高品质三选一 · 剩" .. (SACRIFICES - state.paid) .. "次"}
        else
            view.info = view.info .. " · 祭献已用完"
        end
    end
    return view
end

function module.tick(_, seconds)
    if not scope or seconds <= elapsed then return end
    elapsed = seconds
    for id = 0, 11 do
        local state = players[id]
        if state then
            local overflow = xp.get_overflow(state.hero)
            if overflow and not state.overflow then
                state.revision = state.revision + 1
                field.notice("突破已解锁，依次需要" .. table.concat(xp.BREAKTHROUGH_COSTS, "、")
                    .. "经验，也可花" .. PRICE .. "金祭献。", id)
            end
            state.overflow = overflow
            if state.offer and elapsed >= state.offer.deadline then choose(state, 1, true) end
            if overflow and not state.offer and ready(state) then generate(state, false) end
        end
    end
end

function module.result(id)
    local state = players[id]
    if not state then return {count = 0, sacrifices = 0, last = "", route = ""} end
    return {count = state.count, routeCode = state.routeCode or 0, sacrifices = state.paid, last = state.route[#state.route] or "",
        route = table.concat(state.route, "、")}
end

function module.summary()
    local result = {}
    for id = 0, 11 do
        local state = players[id]
        if state then
            result[#result + 1] = string.format("%d:%d/%d:%d:%d:%s", id, state.count, state.paid,
                state.overflow or -1, state.offer and 1 or 0, table.concat(state.route, "+"))
        end
    end
    return table.concat(result, ",")
end

local function clear()
    for id = 0, 11 do
        local state = players[id]
        if state and next(state.values) then stats.clear_source(state.hero, SOURCE) end
    end
    players, heroes, scope, elapsed = {}, {}, nil, 0
end

function module.start(selection, results, seed)
    if scope or selection.category ~= "PVE" then return false end
    scope = core.lifecycle.acquire(SOURCE, clear)
    if not scope then return false end
    serial = serial + 1
    for _, result in ipairs(results) do
        local id = result.playerId
        if result.unit and id and id >= 0 and id <= 11 and not players[id] then
            local code = result.hero and result.hero.rawcode or result.rawcode
            -- 每局每人至多 1 次解锁和 8 次开启、结算，共 17 次变更。跨玩家与跨局隔离。
            local state = {id = id, hero = result.unit, skill = signature[code], radius = 0,
                count = 0, paid = 0, route = {}, values = {}, revision = serial * 256 + id * 20,
                rng = core.random.create((tonumber(seed) or 1) + id * 7919 + 173)}
            players[id], heroes[result.unit] = state, state
        end
    end
    return true
end

JiuDou.publish("gameplay.breakthrough.main", module)
return module
