--- 三分钟一次天灾，奇遇和装备选择跟随对局时钟。只有同步事件和逻辑帧写入玩家状态。
local jass, core = J.Common, JiuDou.core
local sync = JiuDou.module("platform.sync")
local rogue = JiuDou.module("gameplay.rogue.state")
local evolution = JiuDou.module("gameplay.evolution.main")
local config = JiuDou.module("gameplay.monster.config")
local field = JiuDou.module("gameplay.adventure.field")
local powers = JiuDou.module("gameplay.adventure.powers")
local relics = JiuDou.module("gameplay.adventure.relics")
local challenge = JiuDou.module("gameplay.adventure.challenge")
local disaster = JiuDou.module("gameplay.adventure.disaster")
local panel = JiuDou.module("gameplay.adventure.panel")
local module = {}
local PREFIX = "JD_Adventure"
local game

-- 和 bonus_tick 使用同一局内时钟。仅供本地 HUD 读取，不创建或刷新状态。
function module.hud_status(hero)
    if not game then return end
    local state = game.byHero[hero]
    local _, stage, remaining = powers.streak_status(state, game.now)
    return state, game.now, stage, remaining
end

local function update_streak_hud(player_id)
    if not game.streakHud then return end
    local viewer = jass.GetPlayerId(jass.GetLocalPlayer())
    if player_id == nil or player_id == viewer then
        game.streakHud:update(powers.streak_status(game.byId[viewer], game.now))
    end
end

--- 只读导航。追宝目标会移动，点击时取存活单位的最新位置。
---@return number|nil, number|nil
function module.get_quest_target()
    local quest = game and game.quest
    if not quest or quest.kind >= 5 then return nil end
    for _, unit in ipairs(quest.units) do
        if field.alive(unit) then return jass.GetUnitX(unit), jass.GetUnitY(unit) end
    end
    return quest.x, quest.y
end

---@param id integer
---@return table
function module.result(id)
    return powers.result(game and game.byId[id])
end

-- 本局拾取者的去重记录，供图鉴只读显示和主线结算冻结。
function module.collected(id)
    local state = game and game.byId[id]
    return state and state.collected
end

---@param id integer
---@return unit|nil
function module.get_boss(id)
    local boss = game and game.bosses[id]
    return boss and boss.unit
end

---@param id integer
---@param unit unit
function module.boss_spawn(id, unit)
    if not game or game.bosses[id] then return end
    game.bosses[id] = {id = id, unit = unit, marks = {}, nextCast = game.now + 4}
    disaster.arrive(game, game.bosses[id])
    game.tier = math.min(9, id + 1)
end

---@param info table
function module.on_kill(info)
    if not game then return end
    if info.kind == "boss" then
        if not game.bosses[info.blockId] then return end
        disaster.victory(game, game.bosses[info.blockId])
        disaster.remove(game, info.blockId)
        for _, player in ipairs(game.players) do powers.unlock(player, info.blockId) end
    end
    if info.kind == "elite" and info.slotId and game.live[info.blockId] then
        game.live[info.blockId][info.slotId] = nil
    end
    local state = game.byId[info.playerId]
    if state then
        if info.kind == "elite" then relics.kill(state, info, game.now) end
        powers.kill(game, state, info)
        challenge.kill(game, info)
        update_streak_hud(info.playerId)
    end
end

---@param player_id integer
-- 下一次在有未收集遗物的区击杀精英时必掉。
function module.grant_relic(player_id)
    local state = game and game.byId[player_id]
    if state then state.pending = state.pending + 1 end
end

-- 由伤害层统一结算，避免触发伤害再次递归触发遗物。
function module.damage_bonus(hero, boss, origin)
    local s=game and game.byHero[hero]
    if not s then return 0 end
    local extra=0
    if boss and s.collected[27] then extra=s.bonds[17] and 10 or 4 end
    if s.collected[29] and (origin=="skill.A0W4" or origin=="skill.A0W2.clone" or origin=="skill.A0E4") then
        extra=extra+12
    end
    return extra
end

local function busy(state)
    local data = rogue.get_by_hero(state.hero)
    return (data and data.currentOffer ~= nil) or evolution.pending(state.id)
end

local function apply(state, action, index)
    if not game or game.frozen or not state or not field.alive(state.hero) then return end
    if jass.GetPlayerSlotState(jass.Player(state.id)) ~= jass.PLAYER_SLOT_STATE_PLAYING then return end
    if action == "s" then
        challenge.sacrifice(game, state)
    elseif action == "c" and state.counter and not game.counter then
        state.counter, game.counter = false, true
        state.revision = state.revision + 1
        field.notice("全队反制就绪 · 下一处危险区生效时消除", nil, 3)
    elseif not busy(state) then
        if action == "p" and index >= 1 and index <= #powers.names then powers.toggle(state, index) end
    end
end

local function register_inputs(scope)
    local chat = core.resource.trigger(scope, jass.CreateTrigger())
    local spell = core.resource.trigger(scope, jass.CreateTrigger())
    local pickup = core.resource.trigger(scope, jass.CreateTrigger())
    for _, state in ipairs(game.players) do
        local owner = jass.Player(state.id)
        jass.TriggerRegisterPlayerChatEvent(chat, owner, "-", false)
        jass.TriggerRegisterPlayerUnitEvent(spell, owner, jass.EVENT_PLAYER_UNIT_SPELL_EFFECT, nil)
        jass.TriggerRegisterPlayerUnitEvent(pickup, owner, jass.EVENT_PLAYER_UNIT_PICKUP_ITEM, nil)
    end
    jass.TriggerAddAction(pickup, function()
        local item=jass.GetManipulatedItem()
        if not game or not game.ground.byItem[item] then return end
        local unit=jass.GetManipulatingUnit()
        local state=game.byId[jass.GetPlayerId(jass.GetOwningPlayer(unit))]
        relics.pickup(game.ground,state,item,game.now)
    end)
    jass.TriggerAddAction(spell, function()
        local hero = jass.GetTriggerUnit()
        local state = game and game.byHero[hero]
        if not state then return end
        local x, y = jass.GetSpellTargetX(), jass.GetSpellTargetY()
        if x == 0 and y == 0 then x, y = jass.GetUnitX(hero), jass.GetUnitY(hero) end
        if not game.frozen then challenge.on_spell(state.id) end
        powers.cast(state, game.now, x, y)
    end)
    jass.TriggerAddAction(chat, function()
        local state = game and game.byId[jass.GetPlayerId(jass.GetTriggerPlayer())]
        local command = jass.GetEventPlayerChatString()
        local action, index = command:match("^%-(p)([1-8])$")
        if command == "-seal" then action = "c" end
        if command == "-altar" then action = "s" end
        if action then apply(state, action, tonumber(index)) end
    end)
    local trigger = core.resource.trigger(scope, jass.CreateTrigger())
    if not sync.register_sync_data(trigger, PREFIX, false) then return false end
    jass.TriggerAddAction(trigger, function()
        local sender = sync.get_sync_player()
        if not game or not sender then return end
        local state = game.byId[jass.GetPlayerId(sender)]
        local data = sync.get_sync_data() or ""
        local token, revision, action, index = data:match("^(.-)|(%d+)|([psc])|([0-8])$")
        if state and token == game.token and tonumber(revision) == state.revision then
            apply(state, action, tonumber(index))
        end
    end)
    return true
end

-- 关闭随机事件、地面掉落和延迟伤害。只在最终退出时撤销永久到局末的遗物效果。
function module.freeze()
    if not game or game.frozen then return end
    game.frozen = true
    challenge.stop(game)
    relics.stop(game.ground)
    for _, player in ipairs(game.players) do
        player.attacks, player.rarePending = {}, nil
        powers.clear_streak(player)
    end
    if game.streakHud then game.streakHud:stop() end
    game.streakHud = nil
    for id = 1, 9 do disaster.remove(game, id) end
    disaster.stop()
    field.cleanup(math.huge)
    panel.stop()
end

function module.bonus_tick(elapsed)
    if not game or not game.frozen or elapsed <= game.now then return end
    game.now = elapsed
    field.set_time(elapsed)
    for _, player in ipairs(game.players) do
        powers.tick(player, elapsed)
    end
    field.cleanup(elapsed)
end

local function stop()
    if not game then return end
    module.freeze()
    for _, player in ipairs(game.players) do powers.stop(player) end
    field.cleanup(math.huge)
    game = nil
end

---@param selection ModeSelection
---@param heroes HeroSelectionResult[]
---@param seed integer
---@return boolean
function module.start(selection, heroes, seed)
    if game or selection.category ~= "PVE" then return false end
    local scope = core.lifecycle.acquire("adventure", stop)
    if not scope then return false end
    game = {
        token = core.lifecycle.get_id() .. "/" .. seed, tier = 1, now = 0,
        players = {}, byId = {}, byHero = {}, bosses = {}, zones = {}, live = {}, ground = relics.ground(), rng = core.random.create(seed + 17171),
    }
    for _, result in ipairs(heroes) do
        local state = {
            id = result.playerId, hero = result.unit, powers = {}, unlocked = {}, relics = {},
            revision = 0,
            attacks = {}, buffs = {}, streak = 0, expires = 0, kills = 0, hits = 0,
            nextReflect = 0, nextArmy = 0, combo = 0,
        }
        relics.init(state, seed, game.ground)
        game.byHero[state.hero], game.byId[state.id] = state, state
        table.insert(game.players, state)
    end
    disaster.start(game)
    challenge.init(game)
    field.set_time(0)
    local forest = JiuDou.gameplay.adventure.forest
    if forest then forest.dress(field) end
    local spawned = core.events.on("pve.elite_spawn", function(info)
        local zone = info.blockId
        game.live[zone] = game.live[zone] or {}
        game.live[zone][info.id] = info.unit
    end)
    local guard = core.events.on("combat.damage", disaster.guard, 110)
    local listener = core.events.on("combat.damage", function(report) powers.damage(game, report) end)
    local death = core.events.on("pve.hero_death", function(info)
        local state = game.byId[info.playerId]
        if state then
            powers.clear_streak(state)
            update_streak_hud(info.playerId)
        end
    end)
    scope:own(function()
        core.events.off(spawned)
        core.events.off(guard)
        core.events.off(listener)
        core.events.off(death)
    end)
    if UIKit then
        local hud = UIKit("jiudou_streak")
        if hud and hud.start then
            local ok, ready = pcall(hud.start, hud, config.SETTINGS.schedulerIntervalSeconds)
            if ok and ready then
                game.streakHud = hud
            elseif not ok then
                print("连杀面板创建失败 " .. tostring(ready))
            end
        end
    end
    local connected = register_inputs(scope)
    local ok, err = pcall(panel.start, function(revision, action, index)
        if not game then return end
        if connected then
            sync.send_sync_data(PREFIX, table.concat({game.token, revision, action, index}, "|"))
        else
            local command = (action=="p" and ("-p"..index) or action=="s" and "-altar" or "-seal")
            field.notice("当前环境请在聊天栏输入 " .. command, jass.GetPlayerId(jass.GetLocalPlayer()))
        end
    end)
    if not ok then print("天灾与遗物界面创建失败 " .. tostring(err)) end
    return true
end

---@param tick integer
---@param elapsed number
function module.tick(tick, elapsed)
    if not game or elapsed <= game.now then return end
    local second = math.floor(elapsed)
    local advance = second > math.floor(game.now)
    game.now = elapsed
    field.set_time(elapsed)
    if advance then
        local interval = config.SETTINGS.bossSpawnIntervalSeconds
        if (second + 20) % interval == 0 and second < 9 * interval then
            local id = math.floor((second + 20) / interval)
            field.notice(disaster.preview(id, powers.names[id]))
        end
        challenge.tick(game)
    end
    disaster.tick(game)
    relics.tick(game.ground, elapsed)
    for _, state in ipairs(game.players) do
        powers.tick(state, elapsed)
    end
    field.cleanup(elapsed)
    update_streak_hud()
    local viewer = game.byId[jass.GetPlayerId(jass.GetLocalPlayer())]
    if viewer then panel.update(viewer, game.quest, busy(viewer) or not field.alive(viewer.hero), elapsed, game.live) end
end

---@param player_id integer
---@return string
function module.describe(player_id)
    local player = game and game.byId[player_id]
    return player and powers.describe(player) or ""
end

---@return string
function module.summary()
    if not game then return "" end
    local list = {game.window, game.rng.state, game.counter and 1 or 0}
    for _, state in ipairs(game.players) do
        list[#list + 1] = table.concat({state.id, state.revision, state.pending, state.kills,
            state.streak, table.concat(state.powers), table.concat(state.relics, "."), relics.summary(state)}, "/")
    end
    list[#list+1] = relics.ground_summary(game.ground)
    local active, peak = field.counts()
    list[#list+1] = "temp=" .. active .. "/" .. peak .. ",zones=" .. #game.zones
    local boss = game.bosses[9]
    if boss then
        list[#list+1] = "final=" .. boss.phase .. (boss.shieldUntil and "/shield" or boss.enraged and "/rage" or "")
    end
    return table.concat(list, ",")
end

JiuDou.publish("gameplay.adventure.main", module)
return module
