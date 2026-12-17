local root = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(root .. "jiudou/" .. path .. ".lua") end
local function game(path) return load("gameplay/" .. path) end
local function raw(code)
    local a, b, c, d = code:byte(1, 4)
    return ((a * 256 + b) * 256 + c) * 256 + d
end
local function noop() end
local function yes() return true end

local units, ground, effects, resources, attack, active
local read, send, packet, sender, dying, killer, manipulated, manipulating
local actions, players, event_player, blocked, fail_stone, refreshes, pulse_hits
local j = {
    PLAYER_SLOT_STATE_PLAYING = 1, PLAYER_STATE_RESOURCE_LUMBER = 1,
    UNIT_STATE_LIFE = 1, UNIT_STATE_MAX_LIFE = 2, PATHING_TYPE_WALKABILITY = 1,
    EVENT_PLAYER_UNIT_DEATH = "death", EVENT_PLAYER_UNIT_PICKUP_ITEM = "pick",
    EVENT_PLAYER_UNIT_USE_ITEM = "use", EVENT_PLAYER_LEAVE = "leave",
    Player = function(id) return id end,
    GetPlayerId = function(id) return id end,
    GetPlayerSlotState = function(id) return players[id] end,
    GetOwningPlayer = function(unit) return unit.owner end,
    GetPlayerState = function(id) return resources[id] end,
    SetPlayerState = function(id, _, amount) resources[id] = amount end,
    CreateTrigger = function() return {} end,
    TriggerRegisterPlayerUnitEvent = function(trigger, _, event) actions[event] = trigger end,
    TriggerRegisterPlayerEvent = function(trigger, _, event) actions[event] = trigger end,
    TriggerAddAction = function(trigger, fn) trigger.run = fn end,
    DestroyTrigger = function(trigger) trigger.run = nil end,
    GetTriggerPlayer = function() return event_player end,
    GetDyingUnit = function() return dying end,
    GetKillingUnit = function() return killer end,
    GetManipulatedItem = function() return manipulated end,
    GetManipulatingUnit = function() return manipulating end,
    GetUnitX = function(unit) return unit.x end,
    GetUnitY = function(unit) return unit.y end,
    GetUnitState = function(unit, kind) return kind == 1 and unit.life or unit.hp end,
    GetUnitMoveSpeed = function(unit) return unit.speed end,
    SetUnitMoveSpeed = function(unit, speed) unit.speed = speed end,
    GetRectMinX = function() return -3000 end,
    GetRectMaxX = function() return 3000 end,
    GetRectMinY = function() return -3000 end,
    GetRectMaxY = function() return 3000 end,
    IsTerrainPathable = function(x, y)
        if type(blocked) == "function" then return blocked(x, y) end
        return blocked
    end,
    SetUnitPosition = function(unit, x, y)
        assert(x >= -3000 and x <= 3000 and y >= -3000 and y <= 3000 and not J.Common.IsTerrainPathable(x, y))
        unit.x, unit.y, unit.moves = x, y, (unit.moves or 0) + 1
    end,
    SetUnitCreepGuard = function(unit, enabled) unit.guardDisabled = not enabled end,
    RemoveGuardPosition = function(unit) unit.guardRemoved = true end,
    IssueTargetOrder = function(unit, _, target)
        if unit.rejectOrder then unit.rejectOrder = nil return false end
        unit.target = target
        return true
    end,
    SetItemInvulnerable = noop, SetItemDropOnDeath = noop, SetItemPlayer = noop,
    GetItemTypeId = function(item) return item.id end,
    UnitItemInSlot = function(unit, slot) return unit.slots[slot] end,
    SetItemPosition = function(item, x, y) item.x, item.y = x, y end,
    UnitRemoveItem = function(unit, item)
        for slot = 0, 5 do
            if unit.slots[slot] == item then unit.slots[slot] = nil end
        end
    end,
    RemoveItem = function(item) item.removed = true end,
    RemoveUnit = function(unit) unit.removed = true end,
    CreateItem = function(id, x, y)
        if fail_stone then return nil end
        local item = {id = id, x = x, y = y}
        ground[#ground + 1] = item
        return item
    end,
    CreateUnit = function(owner, id, x, y)
        local row = assert(units[id])
        local unit = {id = id, owner = owner, x = x, y = y, life = row.HP, hp = row.HP, speed = 300,
            attack = row.dmgplus1}
        active[#active + 1] = unit
        return unit
    end,
}
J = {Common = j, GetPlayableMapRect = function() return {} end}
load("core/00_namespace")
JiuDou.core.log = {error = function(message, ...) error(string.format(message, ...)) end}
for _, name in ipairs({"20_event_bus", "30_resource", "85_lifecycle"}) do load("core/" .. name) end
for _, name in ipairs({"units", "items", "equipment", "regions", "abilities", "buffs", "boss_affixes"}) do
    dofile(root .. "config/" .. name .. ".lua")
end
local api, core = JiuDou, JiuDou.core
units = {}
for code, row in pairs(api.config.units) do
    if not row.spawnRawcode then units[raw(code)] = row end
end

api.publish("platform.sync", {
    register_sync_data = function(trigger, prefix) actions[prefix] = trigger return true end,
    send_sync_data = function(prefix, text) packet = text actions[prefix].run() return true end,
    get_sync_data = function() return packet end,
    get_sync_player = function() return sender end,
})
game("runMode/config")
game("monster/config")
local function distance_sq(x, y, a, b) return (x - a)^2 + (y - b)^2 end
api.publish("gameplay.adventure.field", {
    alive = function(unit) return unit.life > 0.405 end,
    near = function(unit, x, y, radius) return distance_sq(unit.x, unit.y, x, y) <= radius^2 end,
    fx = {warningRing = "ring", warningArrow = "arrow", hit = "hit", wolfDust = "dust", thunderHit = "bolt"},
    charge_outline = function(points, radius, windup)
        assert(#points == 6 and radius == 145 and (windup == 1 or windup == 1.5))
        for i = 2, #points do
            assert(math.abs(distance_sq(points[i][1],points[i][2],points[i-1][1],points[i-1][2])-175^2)<0.001)
        end
        local fx = {model = "outline"}
        effects[#effects + 1] = fx
        return {fx}
    end,
    hold = function(model)
        local fx = {model = model}
        effects[#effects + 1] = fx
        return fx
    end,
    release = function(fx) fx.released = true end,
    effect = noop, notice = noop,
})
api.publish("gameplay.combat.damage", {
    register_target = function(unit) attack[unit] = true end,
    unregister_target = function(unit) attack[unit] = nil end,
    deal = function(_, hero, value, _, origin) pulse_hits[#pulse_hits + 1] = {hero, value, origin} end,
})
api.publish("gameplay.hero.attribute.native_projector", {
    rawcode_to_integer = raw,
    apply_initial_signed_projection = function(unit, positive, _, bonus)
        if positive[1]=="ED00" then unit.attack=unit.attack+bonus
        else unit.armor=units[unit.id].def+bonus/10 end
        return true
    end,
    apply_life_projection = function(unit, _, delta, _, base)
        unit.hp, unit.life = base + delta, base + delta
        return true
    end,
})
api.publish("gameplay.hero.stats", {get_stat = function() return 0 end})
api.publish("gameplay.equipment.stats", {refresh = function() refreshes = refreshes + 1 end})
api.publish("gameplay.equipment.auto_skill", {refresh_hero = noop})
api.publish("gameplay.raid.panel", {start = function(a, b) read, send = a, b end, stop = noop})

local inventory = game("equipment/instance")
game("equipment/transaction")
local rewards = game("gold/monster_rewards")
game("raid/boss")
local raid = game("raid/main")

local function scenario(mode, level, expected_hp, expected_boss)
    blocked, fail_stone, refreshes = false, false, 0
    actions, players, resources = {}, {[0] = 1, [1] = 1}, {}
    ground, active, attack, effects, pulse_hits = {}, {}, {}, {}, {}
    local hero = {owner = 0, hp = 1000, life = 1000, x = 0, y = 0, slots = {}}
    local ally = {owner = 1, hp = 1000, life = 1000, x = 2000, y = 2000, slots = {}}
    local heroes = {{playerId = 0, unit = hero}, {playerId = 1, unit = ally}}
    local now = 0
    local function tick(step)
        now = now + step
        core.events.emit("pve.tick", {elapsed = now, tick = 4 * now})
    end
    local function toggle(enabled, id)
        sender = id or 0
        assert(send("toggle", read(sender).revision, enabled and 1 or 0))
    end
    local function kill(unit)
        dying, killer = unit, ally
        unit.life = 0
        actions.death.run()
    end
    local function use(item)
        manipulated, manipulating = item, hero
        actions.use.run()
        assert(read(0).request)
    end

    inventory.reset()
    inventory.register_hero(0, hero)
    inventory.register_hero(1, ally)
    assert(core.lifecycle.begin(mode))
    rewards.start(heroes)
    assert(raid.start({modeId = mode, level = level}, heroes))
    tick(1)
    assert(#active == 0 and read(0).wave == 0)
    toggle(true)
    blocked = true
    tick(0.25)
    assert(#active == 0)
    blocked = false
    tick(2)
    assert(#active == 20 and read(1).wave == 0)

    for wave = 1, 50 do
        local boss = wave % 5 == 0 and active[21] or nil
        assert(read(0).wave == wave)
        assert(#active == (boss and 21 or 20))
        local ranged, swift = 0, 0
        for _, unit in ipairs(active) do
            assert(unit.owner == 12 and unit.target == hero and attack[unit])
            if units[unit.id].baseUnitId == "N1R1" then ranged = ranged + 1 end
            if unit.speed == 375 then swift = swift + 1 end
        end
        assert(ranged == (wave <= 10 and 4 or 6))
        assert(swift == 2 * math.max(0, math.floor((wave - 1) / 10) - 1))
        if wave == 50 then
            assert(active[1].hp == expected_hp and boss.hp == expected_boss)
            assert(active[1].attack * 3 == boss.attack)
        elseif wave == 5 or wave == 10 or wave == 15 then
            hero.x, hero.y = boss.x, boss.y
            tick(mode == 2 and 6 or 8)
            local count = #pulse_hits
            tick(0.75)
            assert(#pulse_hits == count)
            tick(mode == 2 and 0.25 or 0.75)
            local expected = (mode == 2 and {[5] = 140, [10] = 160, [15] = 70}
                or {[5] = 100, [10] = 120, [15] = 50})[wave]
            assert(pulse_hits[count + 1][2] == expected)
            if wave == 15 then
                tick(1)
                tick(1)
                assert(#pulse_hits == count + 3)
            end
            hero.x, hero.y = 0, 0
        elseif wave == 20 then
            hero.x, hero.y = boss.x, boss.y
            boss.life = boss.hp * 0.24
            local count = #effects
            tick(mode == 2 and 3.75 or 5.75)
            assert(#effects == count)
            tick(0.25)
            assert(#effects == count + 1)
            local warning = effects[#effects]
            local hits = #pulse_hits
            local health = boss.life
            hero.x, hero.y = 2800, 2300
            tick(0.25)
            assert(warning.released and boss.moves == 1 and boss.target == hero and boss.life == health)
            assert(distance_sq(hero.x, hero.y, boss.x, boss.y) <= 780^2 + 0.01 and attack[boss])
            tick(1.5)
            assert(#pulse_hits == hits)
            hero.x, hero.y = 0, 0
        end
        if wave == 1 then
            local nearby, far = active[1], active[2]
            hero.x, hero.y, hero.life = 2800, 2300, 0
            nearby.x, nearby.y = hero.x - 1600, hero.y
            tick(0.25)
            assert(not far.moves)
            hero.life = hero.hp
            blocked = true
            tick(0.25)
            assert(not far.moves)

            -- 只有一处合法落点时先移动一只，其余等待下一次扫描。
            local angle = 20.2 * math.pi / 15
            local x, y = hero.x + 625 * math.cos(angle), hero.y + 625 * math.sin(angle)
            blocked = function(px, py) return distance_sq(px, py, x, y) > 0.001 end
            far.target, far.rejectOrder = nil, true
            tick(0.25)
            assert(far.moves == 1 and not far.target and not active[3].moves)
            blocked = false
            tick(0.25)
            assert(not nearby.moves and far.moves == 1 and #active == 20 and read(0).wave == 1)
            for index = 2, #active do
                local unit = active[index]
                assert(unit.moves == 1 and unit.target == hero and attack[unit] and unit.guardDisabled and unit.guardRemoved)
                assert(distance_sq(unit.x, unit.y, hero.x, hero.y) <= 780^2 + 0.01)
            end

            toggle(false)
            hero.x, hero.y = 0, 0
            tick(2)
            assert(#active == 20 and not read(0).enabled and far.moves == 1)
        end
        fail_stone = wave == 5
        for _, unit in ipairs(active) do kill(unit) end
        kill(active[1]) -- 同一死亡只能结算一次
        active = {}
        if wave == 1 then
            tick(5)
            assert(#active == 0 and read(0).wave == 1)
            hero.life = 0
            toggle(true)
            tick(2)
            assert(#active == 0)
            hero.life = hero.hp
        elseif wave == 5 then
            assert(#ground == 0)
            fail_stone = false
            tick(0.25)
            local stone = assert(ground[1])
            for slot = 0, 5 do hero.slots[slot] = {} end
            tick(0.25)
            assert(not stone.removed) -- 满包时原生不会触发拾取
            hero.slots = {}
            ally.slots[0] = stone
            manipulated, manipulating = stone, ally
            actions.pick.run()
            assert(not ally.slots[0] and not stone.removed)
            hero.slots[5] = stone

            local row = assert(api.config.items.I0W1)
            local item = {id = raw(row.rawcode)}
            local gear = {item = item, uid = 4242, rawcode = row.rawcode, templateId = row.equipmentTemplateId, level = 1}
            inventory.bind_item(item, gear)
            hero.slots[0] = item
            use(stone)
            use(stone) -- 再次点击石头，前一次确认失效
            local request = read(0).request
            assert(send("absorb", request - 1, 0, gear.uid))
            assert(hero.slots[0] == item and hero.slots[5] == stone)
            hero.slots[0], hero.slots[1] = nil, item
            assert(send("absorb", request, 0, gear.uid))
            assert(hero.slots[1] == item and hero.slots[5] == stone)
            use(stone)
            local good = read(0).request
            assert(send("absorb", good, 1, gear.uid))
            assert(send("absorb", good, 1, gear.uid))
            assert(item.removed and stone.removed and refreshes == 1)
            assert(inventory.get_by_uid(gear.uid) == nil and #inventory.get_equipment_instances(hero) == 0)
            hero.life = 0
            tick(0.25)
            hero.life = hero.hp
            assert(inventory.get_effective_equipment(hero)[1] == gear)
        end
        tick(2)
    end

    assert(read(0).complete and #active == 0)
    assert(resources[0] == 1200 and rewards.kills(0) == 1010 and #ground == 10)
    assert(resources[1] == 0 and rewards.kills(1) == 0)
    toggle(true)
    tick(5)
    assert(#active == 0)
    toggle(true, 1)
    tick(0.25)
    assert(#active == 20 and read(1).wave == 1)
    ally.x, ally.y = -2400, -2400
    tick(0.25)
    for _, unit in ipairs(active) do
        assert(unit.moves == 1 and unit.target == ally)
        assert(distance_sq(unit.x, unit.y, ally.x, ally.y) <= 780^2 + 0.01)
    end
    event_player = 1
    actions.leave.run()
    assert(not read(1) and not next(attack))
    core.events.emit("pve.finish", {})
    assert(not read(0))
    for _, stone in ipairs(ground) do assert(stone.removed) end
    for _, marker in ipairs(effects) do assert(marker.released) end
    assert(core.lifecycle.finish())
end

assert(api.config.units.uRaB and api.config.items.IRDS, "run the config generator before testing raid")
for _, row in pairs(api.config.units) do
    if row.baseUnitId and row.baseUnitId:match("^N[1-9][MR]1$") then assert(row.lumberReward == 0) end
end
scenario(1, 1, 3357, 53712)
scenario(2, 1, 9292, 167256)
scenario(2, 10, 13473, 242514)
print("PASS: three raid difficulties, 50 waves each, pursuit, boss warnings and rewards, pause, ownership, absorption and cleanup")
