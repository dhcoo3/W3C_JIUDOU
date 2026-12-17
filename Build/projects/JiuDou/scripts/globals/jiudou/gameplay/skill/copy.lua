--- 局内复制。每个键位独立保存原生技能、复制技能、等级及冷却。
local j, core = J.Common, JiuDou.core
local sync = JiuDou.module("platform.sync")
local domain = JiuDou.module("gameplay.domain.main")
local kills = JiuDou.module("gameplay.gold.monster_rewards")
local arthas = JiuDou.module("gameplay.rogue.skills.arthas")
local panel = JiuDou.module("gameplay.skill.copy_panel")
local M = {}
local CHANNEL = "JD_SkillCopy"
local round, serial = nil, 0

local function present(player)
    return player and j.GetPlayerSlotState(player.owner) == j.PLAYER_SLOT_STATE_PLAYING
end

local function alive(player)
    return j.GetOwningPlayer(player.hero) == player.owner
        and j.GetUnitState(player.hero, j.UNIT_STATE_LIFE) > 0.405
end

local function id(code)
    return J.C2I(code)
end

local function level(hero, code)
    return j.GetUnitAbilityLevel(hero, id(code))
end

local function native_cooldown(hero, code, remaining)
    local api = JiuDou.runtime.japi
    local handle = api.EXGetUnitAbility and api.EXGetUnitAbility(hero, id(code))
    if not handle or handle == 0 then return 0 end
    if remaining then
        if api.EXSetAbilityState then api.EXSetAbilityState(handle, 1, remaining) end
        return
    end
    return api.EXGetAbilityState and math.max(0, api.EXGetAbilityState(handle, 1) or 0) or 0
end

local function physical_code(hero, code)
    return code == "A0E4" and level(hero, "R0E4") > 0 and "R0E4" or code
end

local function project(hero, code, rank)
    if rank == 0 then return level(hero, code) == 0 end
    if level(hero, code) == 0 and not j.UnitAddAbility(hero, id(code)) then return false end
    if level(hero, code) ~= rank then j.SetUnitAbilityLevel(hero, id(code), rank) end
    return level(hero, code) == rank
end

local function remove(hero, code)
    if level(hero, code) > 0 then j.UnitRemoveAbility(hero, id(code)) end
    return level(hero, code) == 0
end

function M.slot(hero, index)
    local player = round and round.byHero[hero]
    local slot = player and player.slots[index]
    if slot then return slot.equipped and slot.copy or slot.native, slot.equipped end
end

local function switch(player, slot)
    local hero = player.hero
    local equipping = not slot.equipped
    local from = equipping and slot.native or slot.copy
    local to = equipping and slot.copy or slot.native
    local from_code = physical_code(hero, from)
    local from_rank = level(hero, from_code)
    local to_rank = equipping and slot.rank or slot.nativeRank
    local remaining = native_cooldown(hero, from_code)
    local ready = equipping and slot.copyReady or slot.nativeReady
    if from == "A0E4" then remaining = math.max(remaining, arthas.remaining_cooldown(hero, id(from))) end

    j.SetPlayerAbilityAvailable(player.owner, id(slot.native), not equipping)
    if not remove(hero, from_code) or not project(hero, to, to_rank) then
        remove(hero, to)
        j.SetPlayerAbilityAvailable(player.owner, id(slot.native), equipping)
        project(hero, from_code, from_rank)
        if from_rank > 0 then native_cooldown(hero, from_code, remaining) end
        return false
    end
    if to_rank > 0 then native_cooldown(hero, to, math.max(0, (ready or 0) - round.now)) end

    local from_ready = round.now + remaining
    if equipping then
        slot.nativeRank, slot.nativeReady = from_rank, from_ready
    else
        slot.copyReady = from_ready
    end
    slot.equipped = equipping
    core.events.emit("skill.copy_switched", {hero = hero, from = from, to = to, equipped = equipping})
    return true
end

local function price(rank)
    return 50 + (rank - 1) * 25
end

local function validate(player, slot, action, donor)
    if not present(player) or not alive(player) then return nil, "复活后可操作" end
    if action == "L" then
        if slot.copy then return nil, "此键已学习" end
        if donor == player or not present(donor) then return nil, "队友已离场" end
        local code = donor.slots[slot.index].native
        if code == slot.native then return nil, "与原技能相同" end
        if kills.kills(player.id) < price(1) then return nil, "杀敌不足" end
        return price(1)
    end
    if not slot.copy then return nil, "先学习技能" end
    if action == "U" then
        local cost = price(slot.rank + 1)
        if slot.rank >= JiuDou.config.abilities[slot.copy].levels then return nil, "已满级" end
        if kills.kills(player.id) < cost then return nil, "杀敌不足" end
        return cost
    end
    if player.casting then return nil, "施法中" end
    local remaining = domain.combat_remaining(player.id)
    if remaining > 0 then return nil, "脱战 " .. math.ceil(remaining) .. " 秒" end
    return 0
end

local function receive()
    local sender = sync.get_sync_player()
    if not round or round.frozen or not sender then return end
    local player = round.players[j.GetPlayerId(sender)]
    local token, action, index, revision, source, sequence = (sync.get_sync_data() or ""):match(
        "^(%d+)|([LUS])|([1-4])|(%d+)|(%d+)|(%d+)$")
    local slot = player and player.slots[tonumber(index)]
    if not slot or token ~= round.token or tonumber(sequence) <= player.lastRequest then return end
    player.lastRequest = tonumber(sequence)
    if tonumber(revision) ~= slot.revision then return end
    local donor = round.players[tonumber(source)]
    local cost, reason = validate(player, slot, action, donor)
    if not cost then
        j.DisplayTimedTextToPlayer(player.owner, 0, 0, 3, reason)
        return
    end
    if action == "L" then
        local chosen = donor.slots[slot.index].native
        if not kills.spend_kills(player.id, cost) then return end
        slot.copy, slot.rank, slot.donor = chosen, 1, donor.name
    elseif action == "U" then
        local next_rank = slot.rank + 1
        if slot.equipped then
            local code = physical_code(player.hero, slot.copy)
            local remaining = native_cooldown(player.hero, code)
            if not project(player.hero, code, next_rank) then
                project(player.hero, code, slot.rank)
                j.DisplayTimedTextToPlayer(player.owner, 0, 0, 3, "技能升级失败")
                return
            end
            native_cooldown(player.hero, code, remaining)
        end
        if not kills.spend_kills(player.id, cost) then return end
        slot.rank = next_rank
        if slot.equipped then
            core.events.emit("skill.copy_upgraded", {hero = player.hero, code = slot.copy, rank = next_rank})
        end
    elseif not switch(player, slot) then
        j.DisplayTimedTextToPlayer(player.owner, 0, 0, 3, "技能替换失败")
        return
    end
    slot.revision = slot.revision + 1
    panel.refresh()
end

function M.request(action, index, revision, donor)
    if round and not round.frozen then
        round.localRequest = round.localRequest + 1
        sync.send_sync_data(CHANNEL, table.concat({round.token, action, index, revision, donor or 0, round.localRequest}, "|"))
    end
end

function M.view(player_id)
    local player = round and not round.frozen and round.players[player_id]
    if not present(player) then return end
    local view = {kills = kills.kills(player_id), learned = 0, slots = {}, donors = {}}
    for _, slot in ipairs(player.slots) do
        if slot.copy then view.learned = view.learned + 1 end
        local _, swap_reason = validate(player, slot, "S")
        local _, upgrade_reason = validate(player, slot, "U")
        view.slots[slot.index] = {
            code = slot.copy, native = slot.native, rank = slot.rank,
            donor = slot.donor, equipped = slot.equipped, revision = slot.revision,
            max = slot.copy and JiuDou.config.abilities[slot.copy].levels,
            swap = swap_reason, upgrade = upgrade_reason, price = price(slot.rank + 1),
        }
    end
    for _, donor in ipairs(round.order) do
        if donor ~= player and present(donor) then
            local row = {id = donor.id, name = donor.name, slots = {}}
            for _, slot in ipairs(player.slots) do
                local _, reason = validate(player, slot, "L", donor)
                row.slots[slot.index] = {code = donor.slots[slot.index].native, reason = reason, revision = slot.revision}
            end
            view.donors[#view.donors + 1] = row
        end
    end
    return view
end

function M.freeze()
    if not round then return end
    round.frozen = true
    panel.stop()
end

function M.start(heroes)
    if round or #heroes < 2 or not j.SetPlayerAbilityAvailable then return end
    local scope = core.lifecycle.acquire("skill.copy", function()
        panel.stop()
        for _, player in ipairs(round.order) do
            for _, slot in ipairs(player.slots) do
                if slot.equipped then j.SetPlayerAbilityAvailable(player.owner, id(slot.native), true) end
            end
        end
        round = nil
    end)
    if not scope then return end
    serial = serial + 1
    round = {token = tostring(serial), now = 0, order = {}, players = {}, byHero = {}, localRequest = 0}
    for _, result in ipairs(heroes) do
        local player = {hero = result.unit, id = result.playerId, name = result.hero.name,
            owner = j.Player(result.playerId), slots = {}, lastRequest = 0}
        for index, code in ipairs(result.hero.abilities) do
            player.slots[index] = {index = index, native = code, revision = 0, rank = 0}
        end
        round.order[#round.order + 1] = player
        round.players[player.id], round.byHero[player.hero] = player, player
    end
    table.sort(round.order, function(a,b) return a.id < b.id end)
    local trigger = core.resource.trigger(scope, j.CreateTrigger())
    if not sync.register_sync_data(trigger, CHANNEL, false) then
        core.lifecycle.release("skill.copy")
        return
    end
    j.TriggerAddAction(trigger, receive)
    local function watch(event, callback)
        local handle = core.resource.trigger(scope, j.CreateTrigger())
        for _, player in ipairs(round.order) do j.TriggerRegisterUnitEvent(handle, player.hero, event) end
        j.TriggerAddAction(handle, function() callback(round.byHero[j.GetTriggerUnit()]) end)
    end
    watch(j.EVENT_UNIT_SPELL_CHANNEL, function(player) player.casting = true end)
    watch(j.EVENT_UNIT_SPELL_ENDCAST, function(player) player.casting = nil end)
    watch(j.EVENT_UNIT_DEATH, function(player) player.casting = nil end)
    local tick = core.events.on("pve.tick", function(clock)
        round.now = clock.elapsed
        panel.refresh()
    end, -30)
    scope:own(function() core.events.off(tick) end)
    panel.start(M)
end

JiuDou.publish("gameplay.skill.copy", M)
return M
