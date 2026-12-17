--- 主线个人战报。只采集同步事件，贡献与击败时在场分别记录，不裁决发奖。
local jass = J.Common
local module = {}
local session
local BOSS_COUNT = 9

-- 护甲、封印和英雄减伤已结算。嵌套回调发生时，外层原生伤害还没有扣血。
function module.effective(report)
    local life = report.availableLife or jass.GetWidgetLife(report.target)
    local parent = report.parent
    while parent do
        if parent.target == report.target then life = life - parent.amount end
        parent = parent.parent
    end
    return math.max(0, math.min(life, report.amount))
end

local function new_player(hero)
    local p = {hero = hero, damage = 0, taken = 0, healing = 0, kills = 0, elites = 0, bosses = {}}
    for id = 1, BOSS_COUNT do
        p.bosses[id] = {damage = 0, taken = 0, healing = 0, touch = 0}
    end
    return p
end

local function owner(game, unit)
    if not unit or unit == 0 then return end
    if game.heroes[unit] then return game.heroes[unit] end
    if jass.GetOwningPlayer and jass.GetPlayerId then
        return game.players[jass.GetPlayerId(jass.GetOwningPlayer(unit))]
    end
end

local function record_damage(game, info)
    if info.amount <= 0 then return end
    local p, key, boss = game.heroes[info.target], "taken", game.bosses[info.source]
    if p then
        if owner(game, info.source) then return end
    else
        p, key, boss = owner(game, info.source), "damage", game.bosses[info.target]
        if not p or owner(game, info.target) then return end
    end
    local amount = module.effective(info)
    if amount <= 0 then return end
    p[key] = p[key] + amount
    if boss then
        local b = p.bosses[boss]
        game.sequence = game.sequence + 1
        b[key], b.touch = b[key] + amount, game.sequence
    end
end

local function record_heal(game, info)
    if info.amount <= 0 then return end
    local p, ally = owner(game, info.source), game.heroes[info.target]
    if not p or not ally or p == ally then return end
    p.healing = p.healing + info.amount
    -- 同时有多只首领时只归给受疗者最近直接交战的存活首领。治疗本身不传递接战关系。
    local recent, last = nil, 0
    for id, b in ipairs(ally.bosses) do
        if b.touch > last and not b.killed then recent, last = id, b.touch end
    end
    if recent then
        local b = p.bosses[recent]
        b.healing = b.healing + info.amount
    end
end

local function record_death(game, info)
    if info.kind == "boss" then
        local id = game.bosses[info.unit]
        if not id or id ~= info.blockId or game.dead[id] then return end
        game.dead[id] = info.unit
        for pid, p in pairs(game.players) do
            local b = p.bosses[id]
            b.killed, b.lastHit = true, info.playerId == pid
            b.present = not jass.GetPlayerSlotState or jass.GetPlayerSlotState(jass.Player(pid)) == jass.PLAYER_SLOT_STATE_PLAYING
            b.alive = jass.GetWidgetLife(p.hero) > 0.405
            if info.x and info.y and jass.GetUnitX and jass.GetUnitY then
                local dx, dy = jass.GetUnitX(p.hero) - info.x, jass.GetUnitY(p.hero) - info.y
                b.nearby = dx * dx + dy * dy <= 1250 * 1250
            end
        end
    end
    local p = game.players[info.playerId]
    if p then
        p.kills = p.kills + 1
        if info.kind == "elite" then p.elites = p.elites + 1 end
    end
end

local function describe_branch(row,hero)
    local api = JiuDou.gameplay
    local evolution = api.evolution and api.evolution.main
    local rogue = api.rogue or {}
    local state = rogue.state and rogue.state.get_by_hero and rogue.state.get_by_hero(hero)
    local config = rogue.config or {}
    row.branch = evolution and evolution.branch and evolution.branch(hero) or (state and state.specialization) or 0
    local path_for = config.path or (rogue.talents and rogue.talents.path)
    local path = path_for and path_for(row.heroCode, row.branch)
    row.specialization = path and path[1] or ""
    return evolution,state,config
end

function module.live(id)
    local p=session and session.players[id]
    if not p then return end
    local row={id=id,hero=p.name,heroCode=p.code,kills=p.kills,damage=p.damage}
    describe_branch(row,p.hero)
    row.spec=row.specialization
    return row
end

local function refresh_board(game,clock)
    local now=math.floor(clock.elapsed)
    if game.second==now then return end
    game.second=now
    local rows={}
    for _,id in ipairs(game.order) do
        local row=module.live(id)
        local identity=game.identities[id]
        if not identity then
            local name,level=JiuDou.platform.kk.hud_identity(id)
            identity={name=name,level=level}
            game.identities[id]=identity
        end
        row.name,row.level=identity.name,identity.level
        local archive=JiuDou.gameplay.meta.cultivation.view(id)
        row.power=archive.available and archive.power or "—"
        rows[#rows+1]=row
    end
    game.board:score_update(rows,jass.GetPlayerId(jass.GetLocalPlayer()))
end

function module.start(heroes, listen)
    local token = {}
    session = {token = token, order={}, identities={}, players = {}, heroes = {}, bosses = {}, dead = {}, sequence = 0}
    for _, result in ipairs(heroes) do
        local p = new_player(result.unit)
        p.name=result.hero and result.hero.name or result.name
        p.code=result.hero and result.hero.rawcode or result.rawcode or ""
        table.insert(session.order,result.playerId)
        session.players[result.playerId], session.heroes[result.unit] = p, p
    end
    -- 事件总线 off 只置 inactive，旧回调不能捕获包含单位句柄的整局数据。
    local function bind(event, callback, priority)
        listen(event, function(info)
            if session and session.token == token then callback(session, info) end
        end, priority)
    end
    bind("pve.boss_spawn", function(game, info)
        if info.id >= 1 and info.id <= BOSS_COUNT then game.bosses[info.unit] = info.id end
    end, 10)
    bind("combat.damage", record_damage, 95)
    bind("combat.heal", record_heal)
    bind("pve.monster_death", record_death, 10)
    -- 补偿伤害可能在死亡回调之后才上报，延至本帧末移除映射。
    bind("pve.tick", function(game)
        for id, unit in pairs(game.dead) do
            game.bosses[unit], game.dead[id] = nil, nil
        end
    end, -60)
    if UIBackdrop and UIButton and UIText and UIKit then
        table.sort(session.order)
        session.board=UIKit("jiudou_combat")
        session.board:score_start()
        bind("pve.tick",refresh_board,-61)
    end
end

-- 监听器随 pve.rules 一同释放。
function module.stop()
    if session and session.board then session.board:score_stop() end
    session = nil
end

local function capture_bosses(row, p)
    for id, b in ipairs(p.bosses) do
        local reasons = {}
        if b.damage > 0 then reasons[#reasons + 1] = "输出" end
        if b.taken > 0 then reasons[#reasons + 1] = "承伤" end
        if b.healing > 0 then reasons[#reasons + 1] = "治疗" end
        if #reasons > 0 then row.bossCount = row.bossCount + 1 end
        row.bossDetails[id] = {
            id = id, damage = b.damage, taken = b.taken, healing = b.healing, participated = #reasons > 0,
            reason = #reasons > 0 and table.concat(reasons, "、") or "无有效贡献",
            killed = b.killed == true, lastHit = b.lastHit == true,
            present = b.present, alive = b.alive, nearby = b.nearby,
        }
    end
end

local function capture_hero(row, hero)
    local api=JiuDou.gameplay
    local evolution,state,config=describe_branch(row,hero)
    row.awakened = evolution and evolution.awakened and evolution.awakened(hero) or false
    for id, level in pairs(state and state.owned or {}) do
        local effect = config.get_effect and config.get_effect(id)
        row.cards[#row.cards + 1] = {id = id, level = level, name = effect and effect.name or id,
            rare = effect and effect.rare == true or false}
    end
    table.sort(row.cards, function(a, b) return a.id < b.id end)
    for _, card in ipairs(row.cards) do
        if card.rare then row.rareCardIds[#row.rareCardIds + 1] = card.id end
    end
    local gear = api.equipment and api.equipment.instance
    for slot = 1, 6 do
        local item = gear and gear.get_item_in_slot and gear.get_item_in_slot(hero, slot - 1)
        local eq = item and gear.get_by_item and gear.get_by_item(item)
        row.equipment[slot] = eq and {
            slot = slot, uid = eq.uid, rawcode = eq.rawcode, templateId = eq.templateId,
            level = eq.level, forgeRank = eq.forgeRank or 0, reforges = eq.reforges or 0,
            artifact = eq.artifact == true, autoSkillId = eq.autoSkillId, comboSetId = eq.comboSetId,
            comboPieceId = eq.comboPieceId, passiveSkillIds = {table.unpack(eq.passiveSkillIds or {})},
        } or {slot = slot, empty = true}
    end
end

local function read_result(feature, id)
    local main = feature and feature.main
    if not main or not main.result then return {} end
    -- 某个玩法初始化中断时，不能把已采集的全局贡献也丢掉。
    local ok, data = pcall(main.result, id)
    if not ok then print("JD_CONTRIBUTION result " .. tostring(data)) end
    return ok and data or {}
end

--- 在战斗作用域销毁前读取。禁止将单位、物品句柄或活动中的状态表带入结算。
function module.snapshot(id, result, elapsed)
    local p = session and session.players[id] or new_player()
    local api = JiuDou.gameplay
    local adventure = read_result(api.adventure, id)
    local domain = read_result(api.domain, id)
    local growth = read_result(api.breakthrough, id)
    result = result or {}
    local row = {
        heroCode = result.hero and result.hero.rawcode or result.rawcode or "", elapsed = elapsed or 0,
        damage = p.damage, taken = p.taken, healing = p.healing, kills = p.kills, elites = p.elites,
        bossDetails = {}, bossCount = 0, cards = {}, rareCardIds = {}, equipment = {},
        pickups = adventure.pickups or 0, relic18At = adventure.relic18At,
        powers = adventure.powerIds or {}, duplicateRelics = adventure.duplicateRelics or 0,
        blessings = domain.blessingIds or {}, blessingKeys = domain.blessingKeys or {}, routeIds = domain.routeIds or {},
        sealSet = api.seal and api.seal.main and api.seal.main.active_set(id) or 0,
        breakthroughRoute = growth.routeCode or 0, breakthroughs = growth.count or 0, sacrifices = growth.sacrifices or 0, growthRoute = growth.route or "",
    }
    capture_bosses(row, p)
    row.branch, row.specialization, row.awakened = 0, "", false
    if result.unit or p.hero then capture_hero(row, result.unit or p.hero) end
    return row
end

JiuDou.publish("gameplay.runMode.contribution", module)
return module
