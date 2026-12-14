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

local function reward(base, bonus, remainder)
    local hundredths = base * math.max(0, 100 + bonus) + remainder
    return math.floor(hundredths / 100), hundredths % 100
end

local function settle(info)
    local account = accounts[info.playerId]
    local row = JiuDou.config.units[info.rawcode]
    if not account or not row then return end
    local lumber, kills
    lumber, account.lumberRemainder = reward(row.lumberReward or 0,
        stats.get_stat(account.hero, "lumber_drop_bonus_percent") or 0, account.lumberRemainder)
    kills, account.killRemainder = reward(1,
        stats.get_stat(account.hero, "kill_bonus_percent") or 0, account.killRemainder)
    if lumber > 0 then
        local key = jass.PLAYER_STATE_RESOURCE_LUMBER
        jass.SetPlayerState(account.player, key, jass.GetPlayerState(account.player, key) + lumber)
    end
    account.kills = account.kills + kills
    core.events.emit("economy.kills_changed", {playerId = info.playerId, kills = account.kills})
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
        local token = core.events.on(event, settle)
        scope:own(function() core.events.off(token) end)
    end
end

JiuDou.publish("gameplay.gold.monster_rewards", module)
return module
