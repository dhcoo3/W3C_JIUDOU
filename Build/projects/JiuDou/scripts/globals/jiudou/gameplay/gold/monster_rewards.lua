--- 局内木材与杀敌奖励。死亡事件在各客户端同步，资源余额不参与本地 UI 分支。
local jass = J.Common
local stats = JiuDou.module("gameplay.hero.stats")
local core = JiuDou.core
local module = {}
local accounts = {}
local scope

function module.kills(player_id)
    local account = accounts[player_id]
    return account and account.kills or 0
end

function module.spend_kills(player_id, amount)
    local account = accounts[player_id]
    if not account or math.type(amount) ~= "integer" or amount <= 0 or account.kills < amount then
        return false
    end
    account.kills = account.kills - amount
    core.events.emit("economy.kills_changed", {playerId = player_id, kills = account.kills,
        killDelta = -amount, lumberDelta = 0})
    return true
end

local function reward(base, bonus, remainder)
    local hundredths = base * math.max(0, 100 + bonus) + remainder
    return math.floor(hundredths / 100), hundredths % 100
end

local function settle(info, base_lumber)
    local account = accounts[info.playerId]
    if not account then return end
    local lumber, kills
    lumber, account.lumberRemainder = reward(base_lumber,
        stats.get_stat(account.hero, "lumber_drop_bonus_percent") or 0, account.lumberRemainder)
    kills, account.killRemainder = reward(1,
        stats.get_stat(account.hero, "kill_bonus_percent") or 0, account.killRemainder)
    if lumber > 0 then
        local key = jass.PLAYER_STATE_RESOURCE_LUMBER
        local before = jass.GetPlayerState(account.player, key)
        jass.SetPlayerState(account.player, key, before + lumber)
        lumber = math.max(0, jass.GetPlayerState(account.player, key) - before)
    end
    account.kills = account.kills + kills
    core.events.emit("economy.kills_changed", {playerId = info.playerId, kills = account.kills,
        killDelta = kills, lumberDelta = lumber})
end

function module.start(heroes)
    if scope then return end
    scope = core.lifecycle.acquire("gold.monster_rewards", function() accounts, scope = {}, nil end)
    for _, result in ipairs(heroes) do
        local player = jass.Player(result.playerId)
        accounts[result.playerId] = {player = player, hero = result.unit, kills = 0, lumberRemainder = 0, killRemainder = 0}
        jass.SetPlayerState(player, jass.PLAYER_STATE_RESOURCE_LUMBER, 0)
    end
    for _, event in ipairs({"pve.monster_death", "pve.special_death", "training.dummy_death"}) do
        local token = core.events.on(event, function(info)
            local row = JiuDou.config.units[info.rawcode]
            if row then settle(info, info.lumberReward or row.lumberReward or 0) end
        end)
        scope:own(function() core.events.off(token) end)
    end
    local token = core.events.on("raid.monster_death", function(info)
        settle(info, info.boss and 20 or 1)
    end)
    scope:own(function() core.events.off(token) end)
end

JiuDou.publish("gameplay.gold.monster_rewards", module)
return module
