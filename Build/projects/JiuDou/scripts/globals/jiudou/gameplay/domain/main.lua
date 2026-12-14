--- 九域共用占领状态。只有刷怪系统已核销的普通怪和精英死亡才会推进占领。
local jass = J.Common
local core = JiuDou.core
local sync = JiuDou.module("platform.sync")
local monsters = JiuDou.module("gameplay.monster.config")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local blessings = JiuDou.module("gameplay.domain.blessings")
local panel = JiuDou.module("gameplay.domain.panel")
local adventure = JiuDou.module("gameplay.adventure.main")
local recovery = JiuDou.module("gameplay.combat.recovery")
local module = {}

local PREFIX = "JD_DOMAIN"
local GOAL = 100
local session

function module.relic_effect(hero,x,y,ice)
    if session then blessings.relic(session,hero,x,y,ice) end
end

---@class DomainRegion
---@field id integer 怪物所属区
---@field key string 本局分配的祝福
---@field progress integer 占领进度
---@field captured boolean 已击败守护者
---@field guardian unit|nil 存活守护者
---@field challenge boolean|nil 是否已发起混沌挑战
---@field mark effect|nil 守护者头顶定位标识
---@field elites table<integer,unit> 本区精英，按常驻刷怪槽编号替换
---@field x number 路标 X
---@field y number 路标 Y

---@class DomainPlayer
---@field id integer 玩家编号
---@field hero unit 参战英雄
---@field houyi boolean 后羿显示普攻、技能两条开局路线
---@field slots integer[] 已装备的区域编号
---@field active table<string,boolean> 当前祝福
---@field revision integer 操作状态版本
---@field combatUntil number 下次允许更换的对局秒数
---@field spawn integer 出生区域编号
---@field attackCount integer 雷霆普攻计数
---@field critCount integer 暗影普攻计数
---@field iceCount integer 寒冰技能命中计数
---@field pending table[] 延迟处理的附加伤害
---@field burn table<unit,number> 灼烧标记到期时间
---@field canForge boolean|nil 当前能否重铸
---@field forgeEarned boolean|nil 本局是否已获得过重铸资格
---@field wisdomUsed boolean|nil 本局是否已领取智慧奖励
---@field lastBlessing integer|nil 最后装备的区域编号
---@field showUntil number|nil 本次装备说明在目标栏保留至第几秒

---@class DomainSession
---@field token string 对局识别码
---@field regions DomainRegion[] 按区域编号索引
---@field players DomainPlayer[] 玩家列表
---@field byId table<integer,DomainPlayer> 按玩家编号索引
---@field byHero table<unit,DomainPlayer> 按英雄索引
---@field localPlayer DomainPlayer|nil 本地面板访问者
---@field route integer[] 解锁区域顺序
---@field seconds number 已经过的对局秒数
---@field goal integer 占领所需进度
---@field objective string 奇遇目标
---@field transients table[] 临时效果与施法单位

local function tell(player, message, seconds)
    jass.DisplayTimedTextToPlayer(jass.Player(player.id), 0, 0, seconds or 5, "|cffffd375九域|r  " .. message)
end

local function distribute(seed)
    local stream = core.random.create(seed + 7013)
    local keys = {"thunder", "ice", "fire", "greed", "wisdom", "life", "forge", "shadow", "chaos"}
    for i = #keys, 2, -1 do
        local other = core.random.next_integer(stream, 1, i)
        keys[i], keys[other] = keys[other], keys[i]
    end
    local regions = {}
    for id, key in ipairs(keys) do
        -- 九个 Boss 点均位于相通的步行区域；部分地图区块的几何中心是不可行走地形。
        local point = monsters.BOSS_POINTS[id].region
        regions[id] = {
            id = id, key = key, progress = 0, captured = false, elites = {},
            x = (point.minX + point.maxX) / 2, y = (point.minY + point.maxY) / 2,
        }
    end
    return regions
end

local function equip(player, region, index)
    local old = session.regions[player.slots[index]]
    if old then
        player.active[old.key] = nil
        blessings.remove(player, old.key)
    end
    player.slots[index] = region.id
    player.active[region.key] = true
    player.revision = player.revision + 1
    player.lastBlessing = region.id
    player.showUntil = session.seconds + (index == 1 and not old and 10 or 6)
    blessings.activate(player, region.key)
    local info = blessings.info[region.key]
    local action = old and "已换入" or (index == 1 and "首个祝福" or "第二祝福")
    local message = action .. " · |cffffd375" .. info.name .. "生效|r  " .. info.description
    if not old and session.difficulty.variantIndex == 1 then
        message = message .. "|n" .. region.id .. "区已平定，远处普通怪不再主动赶来。"
    end
    tell(player, message, 7)
end

-- 普通 1 单人开荒。阶段由区域进度和首次占领驱动，换槽和跨区不会重复发放。
local function resupply(player, percent)
    local hero = player.hero
    if jass.GetUnitState(hero, jass.UNIT_STATE_LIFE) <= 0.405 then return end
    recovery.apply_percent(hero, percent)
    local cap = jass.GetUnitState(hero, jass.UNIT_STATE_MAX_MANA)
    if cap and cap > 0 then
        local mana = jass.GetUnitState(hero, jass.UNIT_STATE_MANA)
        local seal = JiuDou.gameplay.seal
        local gain = cap * percent / 100
        if seal and seal.main then gain = seal.main.restore(hero, gain, "mana", cap - mana) end
        jass.SetUnitState(hero, jass.UNIT_STATE_MANA, math.min(cap, mana + gain))
    end
end

local function capture(region)
    region.captured = true
    table.insert(session.route, region.id)
    local name = blessings.info[region.key].name
    for _, player in ipairs(session.players) do
        if session.soloOpening and #session.route == 1 then
            resupply(player, 50)
        end
        if #player.slots < 2 then
            equip(player, region, #player.slots + 1)
        else
            tell(player, name .. "已解锁，点左上「九域」选择替换。")
        end
    end
end

--- 供普通难度的远距离索敌判断使用，未开始或已结算时不保留上局占领。
---@param id integer
---@return boolean
function module.is_captured(id)
    local zone = session and session.regions[id]
    return zone ~= nil and zone.captured == true
end

local function release_guardian(region)
    if region.mark then
        jass.DestroyEffect(region.mark)
        region.mark = nil
    end
    region.guardian = nil
end

local function on_guardian_death()
    if not session or session.frozen then return end
    local dead = jass.GetDyingUnit()
    if not dead then return end
    blessings.on_death(session, dead)
    for _, region in ipairs(session.regions) do
        if region.guardian == dead then
            release_guardian(region)
            if region.challenge then
                for _, player in ipairs(session.players) do
                    adventure.grant_relic(player.id)
                    tell(player, "混沌挑战成功，下次精英必掉遗物。")
                end
            else
                capture(region)
            end
            return
        end
    end
end

local function summon(region, challenge)
    local tier = math.min(9, 1 + math.floor(session.seconds / monsters.SETTINGS.bossSpawnIntervalSeconds))
    local template = monsters.get_tier_units(tier).eliteRawcode
    if challenge then
        template = monsters.BOSS_POINTS[region.id].bossRawcode
    end
    local rawcode = monsters.get_variant_rawcode(template, session.difficulty)
    local guardian = jass.CreateUnit(jass.Player(12), projector.rawcode_to_integer(rawcode), region.x, region.y, 270)
    if guardian == nil then
        print("九域守护者创建失败，区域=" .. tostring(region.id))
        return false
    end
    region.guardian = guardian
    region.challenge = challenge
    region.mark = jass.AddSpecialEffectTarget("Abilities\\Spells\\Other\\TalkToMe\\TalkToMe.mdl", guardian, "overhead")
    jass.SetUnitScale(guardian, 1.5, 1.5, 1.5)
    JiuDou.gameplay.combat.damage.register_target(guardian)
    for _, player in ipairs(session.players) do
        jass.UnitShareVision(guardian, jass.Player(player.id), true)
        local target = challenge and "混沌挑战" or "守护者"
        tell(player, string.format("%d区%s现身 · 点左上区域定位，击败后获得%s。", region.id, target,
            challenge and "精英遗物必掉" or blessings.info[region.key].name))
    end
    return true
end

--- 统一校验同步操作。只允许发送玩家变更自己的槽位和发起一次性挑战。
local function apply_request(player, index, block, uid)
    if not session or session.frozen then return end
    local region = session.regions[block]
    if not region or not region.captured then return end
    if jass.GetPlayerSlotState and jass.GetPlayerSlotState(jass.Player(player.id)) ~= jass.PLAYER_SLOT_STATE_PLAYING then
        return
    end
    if jass.GetWidgetLife(player.hero) <= 0.405 then
        tell(player, "请在复活后操作。")
        return
    end
    if session.seconds < player.combatUntil then
        tell(player, "脱离战斗 3 秒后可操作。")
        return
    end
    if index == 1 or index == 2 then
        if not player.active[region.key] and player.slots[index] then
            equip(player, region, index)
        end
    elseif index == 0 and player.active[region.key] then
        if region.key == "chaos" and not region.challenge then
            if summon(region, true) then player.revision = player.revision + 1 end
        elseif region.key == "forge" and player.canForge then
            if blessings.reforge(player, uid) then
                player.revision = player.revision + 1
                tell(player, "已将英雄第一格装备的基础属性重铸到本级上限。")
            else
                tell(player, "请将需要重铸的装备放到英雄第一格。")
            end
        end
    end
end

local function request(slot, block)
    local player = session.localPlayer
    local uid = slot == 0 and blessings.first_uid(player) or 0
    if session.synced then
        -- 局号与版本限制旧点击，重铸额外核对玩家点击时看见的装备实例。
        local payload = string.format("%s|%d|%d|%d|%d", session.token, player.revision, slot, block, uid)
        if sync.send_sync_data(PREFIX, payload) then return end
    elseif #session.players == 1 then
        apply_request(player, slot, block, uid)
        return
    end
    tell(player, "面板同步不可用，请输入 -d" .. slot .. block .. " 操作。")
end

--- 原生聊天事件已由游戏同步，可在扩展面板不可用时操作。定位仅影响发送者。
local function register_chat(scope)
    if type(jass.TriggerRegisterPlayerChatEvent) ~= "function" then return end
    local trigger = core.resource.trigger(scope, jass.CreateTrigger())
    for _, player in ipairs(session.players) do
        jass.TriggerRegisterPlayerChatEvent(trigger, jass.Player(player.id), "-d", false)
    end
    jass.TriggerAddAction(trigger, function()
        local player = session.byId[jass.GetPlayerId(jass.GetTriggerPlayer())]
        if not player then return end
        local command = jass.GetEventPlayerChatString()
        if command == "-d" then
            local labels = {}
            for id, region in ipairs(session.regions) do
                labels[id] = id .. blessings.info[region.key].name .. (region.captured and "已占" or region.progress)
            end
            tell(player, table.concat(labels, "  ") .. "|n-d5 定位5区，-d15 装入槽1，-d05 重铸或挑战")
            return
        end
        local slot, block = command:match("^%-d([012]?)([1-9])$")
        if not block then return end
        local region = session.regions[tonumber(block)]
        if slot ~= "" then
            apply_request(player, tonumber(slot), region.id, blessings.first_uid(player))
        elseif session.localPlayer == player then
            panel.track_region(player, region)
            tell(player, blessings.info[region.key].description)
        end
    end)
end

function module.freeze()
    if not session or session.frozen then return end
    session.frozen = true
    for _, region in ipairs(session.regions) do
        if region.guardian then
            JiuDou.gameplay.combat.damage.unregister_target(region.guardian)
            jass.RemoveUnit(region.guardian)
            release_guardian(region)
        end
    end
    blessings.stop(session)
    panel.stop()
end

function module.bonus_tick(elapsed)
    if not session or not session.frozen then return end
    session.seconds = elapsed
    blessings.tick(session)
end

local function stop()
    if session and session.frozen then blessings.stop(session) else module.freeze() end
    session = nil
end

---@param selection ModeSelection
---@param hero_results HeroSelectionResult[]
---@param seed integer 对局种子
---@return boolean
function module.start(selection, hero_results, seed)
    if session or not core.lifecycle.is_active() then return false end
    local difficulty = monsters.create_difficulty(selection)
    if not difficulty then return false end
    seed = math.floor(tonumber(seed) or 1)
    session = {
        token = core.lifecycle.get_id() .. "/" .. seed, difficulty = difficulty, regions = distribute(seed), route = {},
        soloOpening = difficulty.variantIndex == 1 and #hero_results == 1,
        byId = {}, byHero = {}, players = {}, seconds = 0, objective = "", goal = GOAL,
    }
    local scope = core.lifecycle.acquire("domain", stop)
    -- 怪物跨区移动后仍按出生区记录。不遍历全图，复活时同一槽覆盖旧句柄。
    local eliteListener = core.events.on("pve.elite_spawn", function(info)
        local region = session.regions[info.blockId]
        if region and info.id and not region.captured then
            region.elites[info.id] = info.unit
        end
    end)
    scope:own(function() core.events.off(eliteListener) end)
    for _, result in ipairs(hero_results) do
        local player = {
            id = result.playerId, hero = result.unit, slots = {}, active = {},
            houyi = (result.hero and result.hero.rawcode or result.rawcode) == "H0N0",
            revision = 0, combatUntil = 0, spawn = result.blockId,
        }
        table.insert(session.players, player)
        session.byId[player.id] = player
        session.byHero[player.hero] = player
    end
    local trigger = core.resource.trigger(scope, jass.CreateTrigger())
    jass.TriggerRegisterPlayerUnitEvent(trigger, jass.Player(12), jass.EVENT_PLAYER_UNIT_DEATH, nil)
    jass.TriggerAddAction(trigger, on_guardian_death)
    local actions = core.resource.trigger(scope, jass.CreateTrigger())
    session.synced = sync.register_sync_data(actions, PREFIX, false)
    if session.synced then
        jass.TriggerAddAction(actions, function()
            local sender = sync.get_sync_player()
            local player = sender and session.byId[jass.GetPlayerId(sender)]
            local data = sync.get_sync_data() or ""
            local token, revision, index, block, uid = data:match("^(.-)|(%d+)|([012])|([1-9])|(%d+)$")
            if player and token == session.token and tonumber(revision) == player.revision then
                apply_request(player, tonumber(index), tonumber(block), tonumber(uid))
            end
        end)
    end
    blessings.start(session, scope)
    session.localPlayer = session.byId[jass.GetPlayerId(jass.GetLocalPlayer())]
    register_chat(scope)
    -- 有面板时由追踪栏给出短指引，避免同一信息再横穿战场。
    if panel.start(session, request) then return true end
    for _, player in ipairs(session.players) do
        local home = session.regions[player.spawn]
        if home then
            local reward = blessings.info[home.key]
            local route = player.houyi and "点雷霆走普攻，点寒冰走技能" or "点下行可换路线"
            local hint = session.soloOpening and "50获补给，100挑战守护者" or "满100挑战守护者"
            tell(player, string.format("当前%d区 · %s · %s。%s。|n点区域找精英 +10，%s。",
                home.id, reward.name, reward.benefit, route, hint), 9)
        end
    end
    return true
end

--- 死亡去重由 monster.main 的 slot_by_unit 核销完成；仅按出生区推进。
---@param kind string
---@param block_id integer
---@param killer_id integer|nil
---@param x number
---@param y number
function module.on_kill(kind, block_id, killer_id, x, y)
    if not session or (kind ~= "normal" and kind ~= "elite") then return end
    local region = session.regions[block_id]
    local player = session.byId[killer_id]
    if not player or not region then return end
    blessings.on_kill(player, kind)
    if region.captured or region.guardian then return end
    region.progress = math.min(GOAL, region.progress + (kind == "elite" and 10 or 1))
    if session.soloOpening and #session.route == 0 and not session.supplied and region.progress >= 50 then
        session.supplied = true
        region.progress = math.min(GOAL, region.progress + 20)
        resupply(player, 40)
        tell(player, "先锋补给 · " .. region.id .. "区进度 +20，恢复40%生命与法力。首占再恢复50%。", 5)
    end
    if region.progress == GOAL then summon(region, false) end
end

---@param tick integer
---@param elapsed_seconds number
---@param match_summary table
function module.tick(tick, elapsed_seconds, match_summary)
    if not session then return end
    session.seconds = elapsed_seconds
    blessings.tick(session)
    if tick % 2 == 0 then panel.update(match_summary) end
end

---@param text string|nil 当前奇遇或悬赏提示
function module.set_objective(text)
    if session then session.objective = text or "" end
end

---@param player_id integer
---@param key string
---@return boolean
function module.has_blessing(player_id, key)
    local player = session and session.byId[player_id]
    return player ~= nil and player.active[key] == true
end

---@param player_id integer
function module.on_bounty(player_id)
    if module.has_blessing(player_id, "greed") then
        JiuDou.gameplay.gold.main.add(player_id, 100, "domain.bounty")
        tell(session.byId[player_id], "贪婪祝福 · 额外获得 100 金币")
    end
end

--- 结算前复制显示值，避免结果面板依赖已清理的对局和单位句柄。
---@param player_id integer
---@return table
function module.result(player_id)
    if not session or #session.route == 0 then
        return {count = 0, route = "尚未占领", blessings = "无", routeIds = {}, blessingIds = {}, blessingKeys = {}}
    end
    local slots, keys = {}, {}
    local player = session.byId[player_id]
    for _, id in ipairs(player and player.slots or {}) do
        local key = session.regions[id].key
        table.insert(keys, key)
        table.insert(slots, blessings.info[key].name)
    end
    return {
        count = #session.route, route = table.concat(session.route, "→"),
        routeIds = {table.unpack(session.route)}, blessingIds = {table.unpack(player and player.slots or {})},
        blessingKeys = keys,
        blessings = #slots == 0 and "无" or table.concat(slots, "、"),
    }
end

---@param player_id integer
---@return string 供单行结算记录和日志使用
function module.describe(player_id)
    local result = module.result(player_id)
    if result.count == 0 then return "尚未占领区域" end
    return "路线 " .. result.route .. "  " .. result.blessings
end

---@return string 可对照的确定性区域摘要
function module.summary()
    if not session then return "" end
    local fields = {table.concat(session.route, "-")}
    for _, region in ipairs(session.regions) do
        local status = region.guardian and "g" or (region.captured and "c" or "")
        table.insert(fields, region.key .. region.progress .. status)
    end
    for _, player in ipairs(session.players) do
        table.insert(fields, player.id .. "=" .. table.concat(player.slots, "-"))
    end
    return table.concat(fields, ",")
end

JiuDou.publish("gameplay.domain.main", module)
return module
