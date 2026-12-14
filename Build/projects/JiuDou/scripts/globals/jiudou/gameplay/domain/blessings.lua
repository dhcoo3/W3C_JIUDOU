--- 九域祝福。战斗回调仅积累标记，追加伤害由对局时钟处理，避免触发器递归。
local jass = J.Common
local core = JiuDou.core
local field = JiuDou.module("gameplay.adventure.field")
local adventure = JiuDou.module("gameplay.adventure.main")
local rogue = JiuDou.module("gameplay.rogue.main")
local damage = JiuDou.module("gameplay.combat.damage")
local skill = JiuDou.module("gameplay.combat.skill_damage")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local experience = JiuDou.module("gameplay.experience.main")
local items = JiuDou.module("gameplay.equipment.instance")
local module = {}

module.info = {
    thunder = {name = "雷霆", benefit = "连锁闪电", description = "每5次普攻放电，连锁至多4人"},
    ice = {name = "寒冰", benefit = "范围减速", description = "技能命中3次减速，冷却2秒"},
    fire = {name = "烈焰", benefit = "击杀火圈", description = "命中标记，目标阵亡留下火圈"},
    greed = {name = "贪婪", benefit = "悬赏加金", description = "完成悬赏额外获得100金币"},
    wisdom = {name = "智慧", benefit = "额外刷新", description = "下次升级多1刷新，满级精英必掉"},
    life = {name = "生命", benefit = "濒危无敌", description = "低于35%血无敌2秒，冷却45秒"},
    forge = {name = "神兵", benefit = "装备重铸", description = "首杀精英后点九域重铸装备"},
    shadow = {name = "暗影", benefit = "暴击引爆", description = "每4次普攻暴击标记，施法引爆"},
    chaos = {name = "混沌", benefit = "挑战遗物", description = "点九域挑战强敌，全队精英必掉"},
}

local function first_item(player)
    local item = items.get_item_in_slot(player.hero, 0)
    if item then return items.get_by_item(item) end
end

---@param player DomainPlayer
---@return integer
function module.first_uid(player)
    local item = first_item(player)
    return item and item.uid or 0
end

--- 重铸只改变实例基础三维，保留同一 UID 及被动、套装和技能。
---@param player DomainPlayer
---@param uid integer
---@return boolean
function module.reforge(player, uid)
    local item = first_item(player)
    if not player.canForge or not item or item.uid ~= uid then return false end
    local config = JiuDou.config.equipment
    local template = config.templates[item.templateId]
    local level = config.levels["LEVEL_" .. tostring(item.level)]
    if not template or not level then return false end
    local function maximum(value)
        return math.floor((value * level.statMultiplierPercent + 99) / 100)
    end
    item.stats.attack = maximum(template.baseAttackMax)
    item.stats.health = maximum(template.baseHealthMax)
    item.stats.armor = maximum(template.baseArmorMax)
    JiuDou.gameplay.equipment.stats.refresh(player.hero)
    player.canForge = false
    return true
end

---@param player DomainPlayer
---@param kind string
function module.on_kill(player, kind)
    if kind == "elite" and player.active.forge and not player.forgeEarned then
        player.forgeEarned, player.canForge = true, true
        field.notice("神兵 · 将装备放在英雄第一格，脱战后点「九域」重铸。", player.id)
    end
end

local function end_shield(player)
    if not player.shieldUntil then return end
    jass.UnitRemoveAbility(player.hero, projector.rawcode_to_integer("Avul"))
    if player.shieldFX then jass.DestroyEffect(player.shieldFX) end
    player.shieldUntil, player.shieldFX = nil, nil
end

local function shield(player, now)
    if player.shieldUntil then
        if now >= player.shieldUntil or not field.alive(player.hero) then end_shield(player) end
        return
    end
    if now < (player.shieldReady or 0) or not field.alive(player.hero) then return end
    local hp = jass.GetUnitState(player.hero, jass.UNIT_STATE_LIFE)
    if hp >= 0.35 * jass.GetUnitState(player.hero, jass.UNIT_STATE_MAX_LIFE) then return end
    local ability = projector.rawcode_to_integer("Avul")
    if jass.GetUnitAbilityLevel(player.hero, ability) == 0 and jass.UnitAddAbility(player.hero, ability) then
        player.shieldUntil, player.shieldReady = now + 2, now + 45
        player.shieldFX = jass.AddSpecialEffectTarget("Abilities\\Spells\\Human\\DivineShield\\DivineShieldTarget.mdl",
            player.hero, "origin")
    end
end

local function wisdom(player)
    if player.wisdomUsed then return end
    local snapshot = experience.get_snapshot(player.hero)
    if snapshot.level >= snapshot.maxLevel then
        player.wisdomUsed = true
        adventure.grant_relic(player.id)
        field.notice("智慧 · 已满级，下次精英必掉遗物。", player.id)
    elseif snapshot.level > player.wisdomLevel then
        player.wisdomUsed = true
        rogue.grant_refresh_count(player.id, 1)
        field.notice("智慧 · 获得1次额外刷新。", player.id)
    end
end

local function unmark(player)
    if player.shadowFX then jass.DestroyEffect(player.shadowFX) end
    player.shadowFX, player.shadowUnit = nil, nil
end

local function enqueue(player, key, target, amount)
    player.pending[#player.pending + 1] = {
        key = key, unit = target, amount = amount, x = jass.GetUnitX(target), y = jass.GetUnitY(target),
    }
end

local function record(session, report)
    if session.applying or report.synthetic or report.amount <= 0 then return end
    local defender = session.byHero[report.target]
    local player = session.byHero[report.source]
    local now = session.seconds
    if defender then defender.combatUntil = now + 3 end
    if not player or jass.GetPlayerId(jass.GetOwningPlayer(report.target)) ~= 12 then return end
    player.combatUntil = now + 3
    local target = report.target
    if player.active.fire then
        player.burn[target] = now + 4
    end
    if report.isBasicAttack then
        if player.active.thunder then
            player.attackCount = (player.attackCount + 1) % 5
            if player.attackCount == 0 then enqueue(player, "thunder", target) end
        end
        if player.active.shadow then
            player.critCount = (player.critCount + 1) % 4
            if player.critCount == 0 then
                unmark(player)
                player.shadowUnit = target
                player.shadowFX = jass.AddSpecialEffectTarget("Abilities\\Spells\\Undead\\Curse\\CurseTarget.mdl",
                    target, "overhead")
                enqueue(player, "shadow", target, report.amount)
            end
        end
    elseif player.active.ice and now >= (player.iceReady or 0) then
        player.iceCount = (player.iceCount + 1) % 3
        if player.iceCount == 0 then
            player.iceReady = now + 2
            enqueue(player, "ice", target)
        end
    end
end

--- 怪物死亡时核对原单位的标记，绝不按击杀位置推测归属。
---@param session table
---@param unit unit
function module.on_death(session, unit)
    for _, player in ipairs(session.players) do
        if unit == player.shadowUnit then unmark(player) end
        local expires = player.burn[unit]
        player.burn[unit] = nil
        if expires and expires >= session.seconds and session.seconds >= (player.fireReady or 0) then
            player.fireReady = session.seconds + 2
            enqueue(player, "fire", unit)
        end
    end
end

local function targets(x, y, radius)
    local list = {}
    local group = jass.CreateGroup()
    jass.GroupEnumUnitsInRange(group, x, y, radius, nil)
    jass.ForGroup(group, function()
        local unit = jass.GetEnumUnit()
        if jass.GetPlayerId(jass.GetOwningPlayer(unit)) == 12 and field.alive(unit) then
            local dx, dy = jass.GetUnitX(unit) - x, jass.GetUnitY(unit) - y
            list[#list + 1] = {unit = unit, distance = dx * dx + dy * dy}
        end
    end)
    jass.DestroyGroup(group)
    table.sort(list, function(a, b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        return jass.GetHandleId(a.unit) < jass.GetHandleId(b.unit)
    end)
    return list
end

local function chain(session, player, hit)
    local units = targets(hit.x, hit.y, 540)
    local x, y = jass.GetUnitX(player.hero), jass.GetUnitY(player.hero)
    local amount = skill.calculate(player.hero, "primary", 12, rogue.get_common_value(player.hero, "skill_damage_percent"))
    field.effect(field.fx.thunderHit, hit.x, hit.y)
    for i = 1, math.min(hit.relic and 3 or 4, #units) do
        local unit = units[i].unit
        local tx, ty = jass.GetUnitX(unit), jass.GetUnitY(unit)
        local bolt = jass.AddLightning and jass.AddLightning("CLPB", true, x, y, tx, ty)
        if bolt then
            table.insert(session.transients, {bolt = bolt, expires = session.seconds + 0.25})
        end
        damage.deal(player.hero, unit, amount, nil, hit.relic and "bond.chain" or "blessing.thunder")
        x, y = tx, ty
    end
end

local function frost(session, player, hit)
    local units = targets(hit.x, hit.y, 375)
    field.effect(field.fx.frostHit, hit.x, hit.y)
    -- 沿用后羿已有的原生减速施法单位，避免直接覆写怪物移速和现有词缀。
    local rawcode = projector.rawcode_to_integer("u0H1")
    for i = 1, math.min(6, #units) do
        local unit = units[i].unit
        local dummy = jass.CreateUnit(jass.GetOwningPlayer(player.hero), rawcode,
            jass.GetUnitX(unit), jass.GetUnitY(unit), 0)
        if dummy then
            jass.IssueTargetOrder(dummy, "cripple", unit)
            table.insert(session.transients, {dummy = dummy, expires = session.seconds + 1.2})
        end
    end
end

function module.relic(session, hero, x, y, ice)
    local fn=ice and frost or chain
    fn(session,{hero=hero},{x=x,y=y,relic=true})
end

local function cleanup(session, now)
    for i = #session.transients, 1, -1 do
        local transient = session.transients[i]
        if now >= transient.expires then
            if transient.dummy then jass.RemoveUnit(transient.dummy) end
            if transient.bolt then jass.DestroyLightning(transient.bolt) end
            table.remove(session.transients, i)
        end
    end
end

local function process(session, player)
    local pending = player.pending
    player.pending = {}
    if not field.alive(player.hero) then
        unmark(player)
        player.ring = nil
        return
    end
    for _, hit in ipairs(pending) do
        if player.active[hit.key] then
            if hit.key == "thunder" then chain(session, player, hit)
            elseif hit.key == "ice" then frost(session, player, hit)
            elseif hit.key == "fire" then
                player.ring = {x = hit.x, y = hit.y, nextPulse = session.seconds, pulses = 3}
            elseif hit.key == "shadow" and field.alive(hit.unit) then
                if hit.amount then
                    damage.deal(player.hero, hit.unit, hit.amount, nil, "blessing.shadow")
                else
                    field.burst(player.hero, hit.x, hit.y, 325, 8, 25, field.fx.hit, nil, "blessing.shadow")
                end
            end
        end
    end
    local ring = player.ring
    if ring and session.seconds >= ring.nextPulse then
        field.burst(player.hero, ring.x, ring.y, 325, 8, 7, field.fx.fire, nil, "blessing.fire")
        ring.nextPulse, ring.pulses = session.seconds + 0.75, ring.pulses - 1
        if ring.pulses == 0 then player.ring = nil end
    end
end

---@param session DomainSession
function module.tick(session)
    cleanup(session, session.seconds)
    for _, player in ipairs(session.players) do
        if player.active.wisdom then wisdom(player) end
        if player.active.life then shield(player, session.seconds) end
        for unit, expires in pairs(player.burn) do
            if session.seconds > expires then player.burn[unit] = nil end
        end
        if #player.pending > 0 or player.ring or player.shadowUnit then
            session.applying = true
            process(session, player)
            session.applying = false
        end
    end
end

---@param player DomainPlayer
---@param key string
function module.activate(player, key)
    if key == "wisdom" then player.wisdomLevel = experience.get_snapshot(player.hero).level end
    local model = ({thunder = field.fx.thunderHit, ice = field.fx.frostHit, fire = field.fx.fire})[key]
    field.effect(model or field.fx.reward, jass.GetUnitX(player.hero), jass.GetUnitY(player.hero))
end

---@param player DomainPlayer
---@param key string
function module.remove(player, key)
    -- 换出再换入不能补发上一个祝福的排队攻击，也不能刷新冰、火或无敌的冷却。
    for index = #player.pending, 1, -1 do
        if player.pending[index].key == key then table.remove(player.pending, index) end
    end
    if key == "shadow" then
        unmark(player)
        player.critCount = 0
    elseif key == "ice" then player.iceCount = 0
    elseif key == "thunder" then player.attackCount = 0
    elseif key == "life" then end_shield(player)
    elseif key == "fire" then player.burn, player.ring = {}, nil end
end

---@param session table
---@param scope table
function module.start(session, scope)
    session.transients = {}
    local cast = core.resource.trigger(scope, jass.CreateTrigger())
    for _, player in ipairs(session.players) do
        player.attackCount, player.iceCount, player.critCount = 0, 0, 0
        player.pending, player.burn = {}, {}
        damage.register_target(player.hero)
        jass.TriggerRegisterPlayerUnitEvent(cast, jass.Player(player.id), jass.EVENT_PLAYER_UNIT_SPELL_EFFECT, nil)
    end
    jass.TriggerAddAction(cast, function()
        local player = session.byHero[jass.GetTriggerUnit()]
        if player and player.shadowUnit then
            enqueue(player, "shadow", player.shadowUnit)
            unmark(player)
        end
    end)
    local token = core.events.on("combat.damage", function(report) record(session, report) end)
    scope:own(function() core.events.off(token) end)
end

---@param session table
function module.stop(session)
    cleanup(session, math.huge)
    for _, player in ipairs(session.players) do
        end_shield(player)
        unmark(player)
        player.pending, player.burn, player.ring = {}, {}, nil
    end
end

JiuDou.publish("gameplay.domain.blessings", module)
return module
