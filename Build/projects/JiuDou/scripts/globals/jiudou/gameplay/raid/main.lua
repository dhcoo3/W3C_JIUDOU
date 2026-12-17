--- 每人独立的突袭进度。只订阅主线时钟，怪物不会登记进主线掉落和经验服务。
local jass, core = J.Common, JiuDou.core
local sync = JiuDou.module("platform.sync")
local monsters = JiuDou.module("gameplay.monster.config")
local field = JiuDou.module("gameplay.adventure.field")
local damage = JiuDou.module("gameplay.combat.damage")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local inventory = JiuDou.module("gameplay.equipment.instance")
local transaction = JiuDou.module("gameplay.equipment.transaction")
local stats = JiuDou.module("gameplay.equipment.stats")
local auto = JiuDou.module("gameplay.equipment.auto_skill")
local boss_rules = JiuDou.module("gameplay.raid.boss")
local panel = JiuDou.module("gameplay.raid.panel")
local module = {}

local PREFIX, SCOPE = "JD_Raid", "raid"
local LAST_WAVE, MONSTERS_PER_WAVE, WAVE_DELAY = 50, 20, 2
local PURSUIT_DISTANCE = 1600
local STONE, BOSS = "IRDS", "uRaB"
local STONE_ID = projector.rawcode_to_integer(STONE)
local DIFFICULTIES = {
    {health = 1.052, attack = 1.030, bossLife = 16},
    {health = 1.059, attack = 1.034, bossLife = 18},
}
local game

local function playing(state)
    return state and not state.left
        and jass.GetPlayerSlotState(jass.Player(state.id)) == jass.PLAYER_SLOT_STATE_PLAYING
end

local function stone_slot(hero, item)
    for slot = 0, 5 do
        if inventory.get_item_in_slot(hero, slot) == item then return slot end
    end
end

local function notice(state, text)
    field.notice(text, state.id, 3)
end

local function remove_stone(stone)
    if stone.item then
        game.stones[stone.item] = nil
        jass.RemoveItem(stone.item)
        stone.item = nil
    end
    stone.used = true
end

local function place_stone(stone)
    local item = jass.CreateItem(STONE_ID, stone.x, stone.y)
    if not item or item == 0 then return end
    stone.item = item
    game.stones[item] = stone
    jass.SetItemInvulnerable(item, true)
    jass.SetItemDropOnDeath(item, false)
    jass.SetItemPlayer(item, jass.Player(stone.owner.id), false)
end

local function dead()
    local unit = jass.GetDyingUnit()
    local mob = game.units[unit]
    if not mob then return end
    game.units[unit] = nil
    mob.unit = nil
    damage.unregister_target(unit)
    game.corpses[#game.corpses + 1] = {unit = unit, due = game.now + 1}
    local state = mob.owner
    state.remaining = state.remaining - 1
    if mob == state.boss then
        boss_rules.clear(mob)
        state.boss = nil
        local stone = {owner = state, x = jass.GetUnitX(unit), y = jass.GetUnitY(unit)}
        state.stones[mob.wave] = stone
        place_stone(stone)
        notice(state, "突袭首领已击倒 · 吞噬石")
    end
    local killer = jass.GetKillingUnit()
    if killer and playing(game.byId[jass.GetPlayerId(jass.GetOwningPlayer(killer))]) then
        core.events.emit("raid.monster_death", {playerId = state.id, boss = mob.wave ~= nil})
    end
    if state.remaining == 0 then
        state.mobs = {}
        state.nextWave = game.now + WAVE_DELAY
        if state.wave == LAST_WAVE then
            state.enabled, state.complete = false, true
            state.revision = state.revision + 1
            notice(state, "突袭已通关 · 50/50")
        end
    end
end

local function clear_mobs(state)
    boss_rules.clear(state.boss)
    for _, mob in ipairs(state.mobs) do
        local unit = mob.unit
        if unit then
            game.units[unit] = nil
            damage.unregister_target(unit)
            jass.RemoveUnit(unit)
        end
    end
    state.mobs, state.boss, state.remaining = {}, nil, 0
end

local function clear_player(state)
    state.enabled, state.left, state.request = false, true, nil
    clear_mobs(state)
    for wave = 5, LAST_WAVE, 5 do
        local stone = state.stones[wave]
        if stone then remove_stone(stone) end
    end
end

local function cleanup()
    if not game then return end
    for _, state in ipairs(game.players) do clear_player(state) end
    for _, corpse in ipairs(game.corpses) do jass.RemoveUnit(corpse.unit) end
    game = nil
    panel.stop()
end

local function spawn_points(x, y, count, wave)
    local bounds, points = game.bounds, {}
    for _, radius in ipairs({625, 460, 780, 345}) do
        for i = 0, 29 do
            local angle = (i + wave % 5 / 5) * math.pi / 15
            local px, py = x + radius * math.cos(angle), y + radius * math.sin(angle)
            if px >= bounds[1] and px <= bounds[2] and py >= bounds[3] and py <= bounds[4]
                and not jass.IsTerrainPathable(px, py, jass.PATHING_TYPE_WALKABILITY) then
                points[#points + 1] = {x = px, y = py, facing = math.deg(angle) + 180}
                if #points == count then return points end
            end
        end
    end
    return points
end

local function spawn_mob(state, row, point, wave, swift, boss)
    local life = math.ceil(row.HP * game.curve.health ^ (wave - 1))
    local attack = math.ceil(row.dmgplus1 * game.curve.attack ^ (wave - 1))
    local template = boss and game.bossTemplate or row
    if boss then
        life, attack = game.curve.bossLife * life, 3 * attack
    end
    local unit = monsters.create_variant_unit(jass.Player(12), template.rawcode, point.x, point.y, point.facing,
        {HP = life, dmgplus1 = attack})
    if not unit or unit == 0 then return false end
    if swift then
        jass.SetUnitMoveSpeed(unit, jass.GetUnitMoveSpeed(unit) * 1.25)
    end
    damage.register_target(unit, nil, template.def)
    local mob = {unit = unit, owner = state}
    if boss then
        mob.wave, mob.life, mob.casts, mob.castAt = wave, life, 0, game.now
        state.boss = mob
    end
    state.mobs[#state.mobs + 1] = mob
    game.units[unit] = mob
    return true
end

local function next_wave(state)
    local wave = state.wave + 1
    local boss = wave % 5 == 0
    local count = MONSTERS_PER_WAVE + (boss and 1 or 0)
    local points = spawn_points(jass.GetUnitX(state.hero), jass.GetUnitY(state.hero), count, wave)
    if #points < count then return false end
    local tier = math.floor((wave - 1) / 10)
    local ranged = tier == 0 and 4 or 6
    local swift = math.max(0, tier - 1) * 2
    local melee = MONSTERS_PER_WAVE - ranged - swift
    for index, point in ipairs(points) do
        local is_boss = index > MONSTERS_PER_WAVE
        local is_swift = index > melee + ranged and not is_boss
        local row = index > melee and index <= melee + ranged and game.ranged or game.melee
        if not spawn_mob(state, row, point, wave, is_swift, is_boss) then
            clear_mobs(state)
            return false
        end
    end
    state.wave, state.remaining = wave, count
    for _, mob in ipairs(state.mobs) do
        jass.IssueTargetOrder(mob.unit, "attack", state.hero)
    end
    return true
end

local function pursue(state)
    local hero = state.hero
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local distant
    for _, mob in ipairs(state.mobs) do
        local unit = mob.unit
        if unit and not field.near(unit, x, y, PURSUIT_DISTANCE) and field.alive(unit) then
            distant = distant or {}
            distant[#distant + 1] = mob
        elseif unit and mob.resumeAttack then
            mob.resumeAttack = not jass.IssueTargetOrder(unit, "attack", hero)
        end
    end
    if not distant then return end

    local points = spawn_points(x, y, #distant, state.wave)
    for index, point in ipairs(points) do
        local mob = distant[index]
        local unit = mob.unit
        jass.SetUnitPosition(unit, point.x, point.y)
        -- 传送后的追击由突袭控制，清除中立怪的原生回营位置。
        if jass.SetUnitCreepGuard then jass.SetUnitCreepGuard(unit, false) end
        if jass.RemoveGuardPosition then jass.RemoveGuardPosition(unit) end
        if mob == state.boss then boss_rules.clear(mob) end
        mob.resumeAttack = not jass.IssueTargetOrder(unit, "attack", hero)
    end
end

local function tick(clock)
    game.now = clock.elapsed
    for i = #game.corpses, 1, -1 do
        local corpse = game.corpses[i]
        if corpse.due <= game.now then
            jass.RemoveUnit(corpse.unit)
            table.remove(game.corpses, i)
        end
    end
    for _, state in ipairs(game.players) do
        if playing(state) then
            local alive = field.alive(state.hero)
            if not alive then state.request = nil end
            if state.enabled and alive then
                if state.remaining > 0 then
                    pursue(state)
                elseif game.now >= state.nextWave and not next_wave(state) then
                    state.nextWave = game.now + WAVE_DELAY
                end
            end
            if state.boss then boss_rules.tick(state.boss, state.hero, game.players, game.hard, game.now) end
            for wave = 5, state.wave, 5 do
                local stone = state.stones[wave]
                if stone and not stone.item and not stone.used then place_stone(stone) end
            end
        elseif not state.left then
            clear_player(state)
        end
    end
end

local function pickup()
    local item = jass.GetManipulatedItem()
    local stone = game.stones[item]
    if not stone then return end
    local unit = jass.GetManipulatingUnit()
    if unit == stone.owner.hero then return end
    jass.UnitRemoveItem(unit, item)
    jass.SetItemPosition(item, stone.x, stone.y)
end

local function use()
    local item = jass.GetManipulatedItem()
    local stone = game.stones[item]
    if not stone then return end
    local state = stone.owner
    if jass.GetManipulatingUnit() ~= state.hero or not playing(state) or not field.alive(state.hero) then return end
    local slot = stone_slot(state.hero, item)
    if slot == nil then return end
    state.requestNumber = state.requestNumber + 1
    state.request = {id = state.requestNumber, stone = stone, slot = slot}
end

local function handle_input(state, payload)
    if not playing(state) then return end
    local session, revision, enabled = payload:match("^([^|]+)|toggle|(%d+)|([01])$")
    if session then
        if session == game.token and tonumber(revision) == state.revision and not state.complete then
            state.enabled = enabled == "1"
            state.revision = state.revision + 1
        end
        return
    end
    local request, slot, uid
    session, request, slot, uid = payload:match("^([^|]+)|absorb|(%d+)|([0-5])|(%d+)$")
    if session ~= game.token or not state.request or state.request.id ~= tonumber(request) then return end
    local action = state.request
    state.request = nil
    local stone = action.stone
    if not field.alive(state.hero) or game.stones[stone.item] ~= stone
        or inventory.get_item_in_slot(state.hero, action.slot) ~= stone.item then
        notice(state, "吞噬石位置已变化")
        return
    end
    local item = stone.item
    local ok, reason = transaction.absorb(state.hero, action.slot, item, tonumber(slot), tonumber(uid))
    if not ok then notice(state, reason) return end
    game.stones[item], stone.item, stone.used = nil, nil, true
    stats.refresh(state.hero)
    auto.refresh_hero(state.hero)
    notice(state, "装备已吞噬 · 本局持续生效")
end

local function view(id)
    local state = game and game.byId[id]
    if not state or state.left then return end
    local data = {
        wave = state.wave, complete = state.complete, canToggle = not state.complete,
        enabled = state.enabled, revision = state.revision,
    }
    local request = state.request
    if not request or not field.alive(state.hero) then return data end
    data.request, data.choices = request.id, {}
    for slot = 0, 5 do
        local item = inventory.get_item_in_slot(state.hero, slot)
        local equipment = item and inventory.get_by_item(item)
        if equipment then
            local row = JiuDou.config.items[equipment.rawcode]
            data.choices[slot + 1] = {uid = equipment.uid, name = row and row.Name or equipment.rawcode}
        end
    end
    return data
end

local function send(action, ...)
    return game and sync.send_sync_data(PREFIX, table.concat({game.token, action, ...}, "|"))
end

local function listen(scope, name, callback, priority)
    local token = core.events.on(name, callback, priority)
    scope:own(function() core.events.off(token) end)
end

function module.start(selection, heroes)
    if game then return true end
    local melee = JiuDou.config.units[monsters.get_variant_rawcode("N1M1", selection)]
    local ranged = JiuDou.config.units[monsters.get_variant_rawcode("N1R1", selection)]
    if not (melee and ranged and JiuDou.config.units[BOSS] and JiuDou.config.items[STONE]) then return false end
    local scope = core.lifecycle.acquire(SCOPE, cleanup)
    if not scope then return false end
    local function trigger()
        return core.resource.trigger(scope, jass.CreateTrigger())
    end
    local input = trigger()
    if not sync.register_sync_data(input, PREFIX, false) then
        core.lifecycle.release(SCOPE)
        return false
    end
    local rect = (J.GetPlayableMapRect or jass.GetPlayableMapRect or jass.GetWorldBounds)()
    game = {
        players = {}, byId = {}, units = {}, stones = {}, corpses = {},
        melee = melee, ranged = ranged, bossTemplate = JiuDou.config.units[BOSS],
        hard = selection.modeId == 2, curve = DIFFICULTIES[selection.modeId],
        now = 0, token = core.lifecycle.get_id(),
        bounds = {jass.GetRectMinX(rect), jass.GetRectMaxX(rect), jass.GetRectMinY(rect), jass.GetRectMaxY(rect)},
    }
    local death, pick, using, leave = trigger(), trigger(), trigger(), trigger()
    jass.TriggerRegisterPlayerUnitEvent(death, jass.Player(12), jass.EVENT_PLAYER_UNIT_DEATH, nil)
    for _, result in ipairs(heroes) do
        local state = {
            id = result.playerId, hero = result.unit, wave = 0, nextWave = 0,
            remaining = 0, revision = 0, requestNumber = 0, mobs = {}, stones = {},
        }
        game.players[#game.players + 1] = state
        game.byId[state.id] = state
        local player = jass.Player(state.id)
        jass.TriggerRegisterPlayerUnitEvent(pick, player, jass.EVENT_PLAYER_UNIT_PICKUP_ITEM, nil)
        jass.TriggerRegisterPlayerUnitEvent(using, player, jass.EVENT_PLAYER_UNIT_USE_ITEM, nil)
        jass.TriggerRegisterPlayerEvent(leave, player, jass.EVENT_PLAYER_LEAVE)
    end
    jass.TriggerAddAction(death, dead)
    jass.TriggerAddAction(pick, pickup)
    jass.TriggerAddAction(using, use)
    jass.TriggerAddAction(leave, function()
        local player = game.byId[jass.GetPlayerId(jass.GetTriggerPlayer())]
        if player and not player.left then clear_player(player) end
    end)
    jass.TriggerAddAction(input, function()
        local sender = sync.get_sync_player()
        if sender then handle_input(game.byId[jass.GetPlayerId(sender)], sync.get_sync_data() or "") end
    end)
    listen(scope, "pve.tick", tick, -40)
    listen(scope, "pve.finish", function() core.lifecycle.release(SCOPE) end, 20)
    panel.start(view, send)
    return true
end

JiuDou.publish("gameplay.raid.main", module)
return module
