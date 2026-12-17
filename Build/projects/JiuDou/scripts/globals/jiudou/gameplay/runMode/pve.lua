local monster = JiuDou.module("gameplay.monster.main")
local match = JiuDou.module("gameplay.runMode.match")
local domain = JiuDou.module("gameplay.domain.main")
local evolution = JiuDou.module("gameplay.evolution.main")
local adventure = JiuDou.module("gameplay.adventure.main")
local balance = JiuDou.module("gameplay.runMode.balance")
local events, lifecycle = JiuDou.core.events, JiuDou.core.lifecycle
local module = {}

-- 只读原生格位，不因记录摘要刷新或重排装备缓存。
local function player_summary(heroes)
    local api = JiuDou.gameplay
    local gear = api.equipment and api.equipment.instance
    if not gear or not gear.get_item_in_slot then return "" end
    local records = {}
    for _, result in ipairs(heroes) do
        local hero, id = result.unit, result.playerId
        local xp = api.experience.main.get_snapshot(hero)
        local slots = {}
        for slot = 0, 5 do
            local item = gear.get_item_in_slot(hero, slot)
            local entry = item and gear.get_by_item(item)
            slots[slot+1] = entry and entry.uid or 0
        end
        records[#records+1] = string.format("P%d Lv%d exp=%d gold=%d uid=%s", id, xp.level,
            xp.totalExp, api.gold.main.get(id), table.concat(slots, "/"))
    end
    return table.concat(records, " ")
end

--- 所有玩法共享刷怪时间线。先结算本帧的战斗，再由对局模块裁决胜负。
---@param selection ModeSelection
---@param heroes HeroSelectionResult[]
---@param seed integer
---@return boolean
function module.start(selection, heroes, seed)
    if not match.start(selection, heroes, seed) then return false end
    local api = JiuDou.gameplay
    local scope = lifecycle.acquire("pve.rules")
    local function listen(name, callback, priority)
        local listener = events.on(name, callback, priority)
        scope:own(function() events.off(listener) end)
    end
    listen("pve.boss_spawn", function(info)
        adventure.boss_spawn(info.id, info.unit)
    end)
    listen("pve.monster_death", function(info)
        if info.kind == "boss" then
            match.boss_killed(info.blockId, info.playerId)
        elseif info.playerId ~= nil then
            domain.on_kill(info.kind, info.blockId, info.playerId, info.x, info.y)
        end
        adventure.on_kill(info)
    end)
    listen("pve.tick", function(clock)
        domain.tick(clock.tick, clock.elapsed, match.summary())
    end)
    listen("pve.tick", function(clock)
        evolution.tick(clock.tick, clock.elapsed, match.summary())
    end)
    listen("pve.tick", function(clock)
        adventure.tick(clock.tick, clock.elapsed, match.summary())
        api.equipment.forge.tick(clock.tick, clock.elapsed)
        api.breakthrough.main.tick(clock.tick, clock.elapsed)
        api.runMode.workshop.tick(clock.tick, clock.elapsed)
    end)
    listen("pve.tick", function(clock)
        match.tick(clock.tick, clock.elapsed)
    end, -100)
    listen("pve.tick", function(clock)
        if clock.tick % 720 == 0 then
            print("PVE 对照 " .. monster.get_state_summary() .. " 九域 " .. domain.summary()
                .. " 专精 " .. evolution.summary() .. " 天灾 " .. adventure.summary()
                .. " 突破 " .. api.breakthrough.main.summary() .. " 锻造 " .. api.equipment.forge.summary()
                .. " 奇遇 " .. api.adventure.challenge.summary() .. " " .. player_summary(heroes))
        end
    end, -50)
    api.meta.cultivation.apply(heroes)
    if api.seal and api.seal.main then api.seal.main.start(heroes,seed) end
    if not domain.start(selection, heroes, seed) then return false end
    local copy = api.skill and api.skill.copy
    if copy then copy.start(heroes) end
    if not evolution.start(selection, heroes, seed) then return false end
    if not adventure.start(selection, heroes, seed) then return false end
    if not api.equipment.forge.start(selection, heroes, seed) then return false end
    if not api.breakthrough.main.start(selection, heroes, seed) then return false end
    if not api.runMode.workshop.start(selection, heroes, seed) then return false end
    local contribution = api.runMode.contribution
    contribution.start(heroes, listen)
    scope:own(contribution.stop)
    balance.start(selection, heroes, seed, listen)
    listen("pve.finish", function(data)
        if copy then copy.freeze() end
        monster.stop_main()
        if data and data.outcome == "WIN" and api.seal and api.seal.boss then
            -- 主线时钟在此停止。保留装备、已激活遗物、祝福与专精的战斗回调。
            lifecycle.release("runMode.workshop")
            api.rogue.main.freeze_rewards()
            adventure.freeze()
            domain.freeze()
        else
            lifecycle.release("adventure")
        end
    end, -100)
    if api.meta.panel then
        local ok, err = pcall(api.meta.panel.start)
        if not ok then print("JD_META panel " .. tostring(err)) end
    end
    if not monster.start(selection, heroes, seed) then return false end
    if api.raid and api.raid.main and not api.raid.main.start(selection, heroes) then
        print("突袭系统未能启动")
    end
    return true
end

JiuDou.publish("gameplay.runMode.pve", module)
return module
