--- 经验奖励纯计算逻辑。
--- 所有输入和输出均为整数，便于单元测试与跨客户端复核。
local module = {}

-- PVE 前六分钟。累计经验100、710分别是当前表的2级与6级起点。
-- 只对超前增长降速，第一轮强化和落后玩家仍拿全额。末段平滑恢复到原表奖励。
local OPENING_SECONDS = 360
local RESTORE_SECONDS = 45
local FULL_START_XP = 100
local FULL_END_XP = 710
local AHEAD_RANGE_XP = 180
local MIN_REWARD_PERCENT = 25
local PACING_INTERVAL = 180
-- 每三分钟一个锚点，取目标区间上沿的下一级起点。
local PACING_LEVELS = {9, 12, 15, 18, 22, 25}

local function integer(value, fallback)
    value = tonumber(value)
    if value == nil then return fallback or 0 end
    return math.floor(value)
end

local function non_negative(value)
    return math.max(0, integer(value, 0))
end

function module.base_reward(units, rawcode)
    local unit = units and units[rawcode]
    if type(unit) ~= "table" then return 0 end
    return non_negative(unit.expReward)
end

-- 三次平滑插值，两个端点斜率均为零，跨过阈值时不会突然跳变。
local function smooth(value)
    if value <= 0 then return 0 end
    if value >= 1 then return 1 end
    return value * value * (3 - 2 * value)
end

--- 计算 PVE 开局本次击杀的经验池。只影响新增奖励，不修改已有经验或限制等级。
--- 由房主在伤害分配及个人加成前调用。同一批贡献者用最低累计经验保护追赶者。
---@param pool integer 物编原始经验
---@param elapsed_seconds number 本局战斗时钟秒数
---@param total_exp integer 参与本次分配的最低累计经验
---@return integer adjusted 调整后的经验池
function module.opening_pool(pool, elapsed_seconds, total_exp)
    pool = non_negative(pool)
    local seconds = math.max(0, elapsed_seconds)
    if pool == 0 or seconds >= OPENING_SECONDS then return pool end
    local full = FULL_START_XP + (FULL_END_XP - FULL_START_XP) * seconds / OPENING_SECONDS
    local ahead = smooth((total_exp - full) / AHEAD_RANGE_XP)
    local strength = smooth((OPENING_SECONDS - seconds) / RESTORE_SECONDS)
    local percent = 100 - (100 - MIN_REWARD_PERCENT) * ahead * strength
    return math.max(1, math.floor(pool * percent / 100 + 0.5))
end

--- 按升级表预计算阈值和相应的一整级宽度，不额外维护经验常量。
function module.pacing_curve(levels)
    local points, xp, level = {}, 0, 1
    for i, target in ipairs(PACING_LEVELS) do
        local width
        while level < target do
            local entry = levels[tostring(level)] or levels[level]
            width = non_negative(entry and entry.requiredExp)
            if width <= 0 then return nil end
            xp, level = xp + width, level + 1
        end
        points[i] = {xp = xp, width = width}
    end
    return points
end

--- 普通1完整曲线。6–21分平滑衔接，阈值和超前一级所需经验都按战斗时钟线性插值。
function module.monster_pool(pool, seconds, total_exp, curve)
    -- 曲线末点即满级经验。提前满级也从下一笔完整领取突破经验。
    if curve and total_exp >= curve[#curve].xp then return non_negative(pool) end
    if seconds <= OPENING_SECONDS then return module.opening_pool(pool, seconds, total_exp) end
    pool = non_negative(pool)
    local finish = OPENING_SECONDS + (#PACING_LEVELS - 1) * PACING_INTERVAL
    if not curve or pool == 0 or seconds >= finish then return pool end
    local position = (seconds - OPENING_SECONDS) / PACING_INTERVAL
    local left = math.floor(position)
    local a, b, t = curve[left + 1], curve[left + 2], position - left
    local full = a.xp + (b.xp - a.xp) * t
    local width = a.width + (b.width - a.width) * t
    local ahead = smooth((total_exp - full) / width)
    local strength = smooth(math.min(seconds - OPENING_SECONDS, finish - seconds) / RESTORE_SECONDS)
    local percent = 100 - (100 - MIN_REWARD_PERCENT) * ahead * strength
    return math.max(1, math.floor(pool * percent / 100 + 0.5))
end

-- 全关共享前六分钟。第二关起只在 6–9 分钟混合两种奖励，九分钟后恢复原表。
function module.stage_pool(pool, seconds, total_exp, curve, stage)
    if stage == 1 then return module.monster_pool(pool, seconds, total_exp, curve) end
    local finish = OPENING_SECONDS + PACING_INTERVAL
    if seconds >= finish then return non_negative(pool) end
    local paced = module.monster_pool(pool, seconds, total_exp, curve)
    if seconds <= OPENING_SECONDS then return paced end
    return math.floor(pool + (paced - pool) * (finish - seconds) / PACING_INTERVAL + 0.5)
end

function module.apply_bonus(amount, bonus_percent, max_bonus_percent)
    amount = non_negative(amount)
    bonus_percent = math.min(non_negative(bonus_percent), non_negative(max_bonus_percent))
    return math.floor(amount * (100 + bonus_percent) / 100)
end

--- 按有效伤害分配经验池；余数归有效伤害最高者，伤害相同时按玩家编号排序。
---@param pool integer 经验池
---@param contributions table<integer, integer> 玩家编号到有效伤害
---@return table<integer, integer> awards 玩家编号到未应用个人加成的经验
function module.split_by_damage(pool, contributions)
    pool = non_negative(pool)
    local total_damage = 0
    local sorted = {}
    for player_id, damage in pairs(contributions or {}) do
        player_id = integer(player_id, -1)
        damage = non_negative(damage)
        if player_id >= 0 and damage > 0 then
            total_damage = total_damage + damage
            table.insert(sorted, {playerId = player_id, damage = damage})
        end
    end

    if total_damage <= 0 or #sorted == 0 then return {} end
    table.sort(sorted, function(left, right)
        if left.damage ~= right.damage then return left.damage > right.damage end
        return left.playerId < right.playerId
    end)

    local awards = {}
    local assigned = 0
    for _, entry in ipairs(sorted) do
        local share = math.floor(pool * entry.damage / total_damage)
        awards[entry.playerId] = share
        assigned = assigned + share
    end
    awards[sorted[1].playerId] = awards[sorted[1].playerId] + pool - assigned
    return awards
end

JiuDou.publish("gameplay.experience.formula", module)
return module
