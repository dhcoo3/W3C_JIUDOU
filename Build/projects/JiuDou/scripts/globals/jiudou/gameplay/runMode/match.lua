--- PVE 对局。以刷怪调度的同步时间推进复活和胜负，死亡事件只记录事实。
local jass = J.Common
local core = JiuDou.core
local module = {}
local HOST = 0
local BOSS_COUNT = 9
local TIME_LIMIT = 1800
local LIVES = 2
local RESPAWN_SECONDS = 10
local VICTORY = "天灾尽灭，挑战胜利"

---@class PveParticipant
---@field result HeroSelectionResult 选将时创建的英雄及出生点
---@field deaths integer 本局死亡次数
---@field left boolean 已离场
---@field dead boolean 处于死亡或观战状态
---@field respawnAt number|nil 待复活的对局秒数
---@field watching integer|nil 最近定位的队友

---@class PveResultRow
---@field name string 英雄名称
---@field level integer 结算等级
---@field deaths integer 本局死亡次数
---@field left boolean 结算前已离场
---@field occupied integer 已占领区域总数
---@field build string[] 个人路线、专精和遗物说明

---@class PveMatchSummary
---@field kills integer 全队已击杀的不同 Boss 数
---@field killed table<integer,boolean> 按 Boss 编号查询
---@field elapsed number 战斗秒数
---@field limit integer 对局时限
---@field seed integer|nil 对局种子
---@field reason string|nil 终局原因
---@field outcome string|nil WIN / WIPE / TIMEOUT / ABORT
---@field phase string PREPARE / RUNNING / MAIN_CLEARED / SEAL_PREPARE / SEAL_FIGHT / CHALLENGE_SWITCH / EVENT_FIGHT / SEAL_MANAGE / RESULT
---@field runId string|nil
---@field stage integer|nil 第 1 至 20 关
---@field players table<integer,PveResultRow>|nil 结算时按玩家编号保存的个人记录

local function new_summary()
    return { phase = "PREPARE", kills = 0, killed = {}, elapsed = 0, limit = TIME_LIMIT }
end

---@type PveMatchSummary
local summary = new_summary()
---@type PveParticipant[]
local participants = {}
local active = false
local last_tick = 0
local host_left = false

local function participant_of(player_id)
    for _, participant in ipairs(participants) do
        if participant.result.playerId == player_id then return participant end
    end
end

--- 仅供界面展示当前主线阵亡数，结算判定使用已冻结的个人战报。
---@param player_id integer
---@return integer|nil
function module.deaths(player_id)
    local participant = participant_of(player_id)
    return participant and participant.deaths
end

--- 使用对局计时，供目标栏显示剩余复活时间。
---@param player_id integer
---@return number|nil
function module.respawn_at(player_id)
    local participant = participant_of(player_id)
    return participant and participant.respawnAt
end

---@param player_id integer
---@return boolean
function module.is_spectating(player_id)
    local p = participant_of(player_id)
    return p ~= nil and p.dead and not p.left and not p.respawnAt
end

--- 供目标界面和同步摘要只读使用，复用同一局的进度表。
---@return PveMatchSummary
function module.summary()
    return summary
end

---@return boolean
function module.phase()
    return summary.phase
end

function module.is_finished()
    return summary.phase == "RESULT"
end

local function notify(player_id, message, seconds)
    jass.DisplayTimedTextToPlayer(jass.Player(player_id), 0, 0, seconds, message)
end

-- 早期中止时部分功能可能尚未启动。缺少某项战报不影响结算和退出。
local function read_result(name, method, player_id)
    local feature = JiuDou.gameplay[name]
    local getter = feature and feature.main and feature.main[method]
    if not getter then return end
    local ok, value = pcall(getter, player_id)
    if ok then return value end
    print("结算信息读取失败 " .. name .. " " .. tostring(value))
end

local function capture_build(player_id)
    local lines = {}
    local function add(label, value)
        if type(value) == "string" and value ~= "" then lines[#lines + 1] = label .. " " .. value end
    end
    local territory = read_result("domain", "result", player_id) or {}
    local adventure = read_result("adventure", "result", player_id) or {}
    if (territory.count or 0) > 0 then
        add("路线", territory.route)
        add("祝福", territory.blessings)
    end
    add("专精", read_result("evolution", "describe", player_id))
    -- 满槽时三个名称横排会碰到 4:3 弹窗的金边，单独换行而不截断能力名。
    local pair, third = (adventure.powers or ""):match("^(.-、.-)、(.+)$")
    add("能力", pair or adventure.powers)
    -- 三能力、双遗物羁绊、突破均已取得时也只用十行，给退出按钮留出空间。
    local growth = read_result("breakthrough", "result", player_id)
    local has_growth = growth and (growth.count > 0 or growth.sacrifices > 0)
    local shared = third and has_growth and (territory.count or 0) > 0 and (adventure.bonds or "") ~= ""
    if third then add("    ", third .. (shared and ("  羁绊 " .. adventure.bonds) or "")) end
    add("遗物", adventure.relics)
    if not shared then add("羁绊", adventure.bonds) end
    if has_growth then
        add("突破", growth.count .. "次  祭献 " .. growth.sacrifices .. "次  " .. (growth.last or ""))
    end
    return lines, territory.count or 0, adventure.catalog
end

local function snapshot()
    local rows = {}
    for _, participant in ipairs(participants) do
        local result = participant.result
        local id = result.playerId
        local build, occupied, catalog = capture_build(id)
        local items = JiuDou.gameplay.meta and JiuDou.gameplay.meta.items
        rows[id] = {
            name = result.hero.name,
            level = jass.GetHeroLevel(result.unit),
            deaths = participant.deaths,
            left = participant.left,
            occupied = occupied,
            catalog = catalog,
            equipmentSeen = items and items.snapshot(id,"equipment") or {},
            relicSeen = items and items.snapshot(id,"relic") or {},
            build = build,
        }
        local stats = JiuDou.gameplay.runMode.contribution
        if stats then
            local ok, details = pcall(stats.snapshot, id, result, summary.elapsed)
            if ok and details then
                for key, value in pairs(details) do rows[id][key] = value end
            elseif not ok then
                print("JD_CONTRIBUTION snapshot " .. tostring(details))
            end
        end
        local adventure = JiuDou.gameplay.adventure
        local book = adventure and adventure.catalog and adventure.catalog.decode(catalog)
        if book then rows[id].relicCount, rows[id].bondCount = book.count, book.groups end
    end
    return rows
end

-- 原生弹窗按最长行居中。按每行 15 个全角字留边，兼顾 4:3。
-- 按 UTF-8 字符截断，不依赖 1.27 运行时是否提供 utf8 库。
local function fit_line(text)
    local width, cutoff = 0, 0
    for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        width = width + (#char == 1 and 1 or 2)
        if width > 30 then return text:sub(1, cutoff) .. "…" end
        if width <= 28 then cutoff = cutoff + #char end
    end
    return text
end

-- 结算前战斗作用域已被清空，静态九印和标题随 result 流程销毁，不依赖暂停后的计时器。
local function victory_banner(scope)
    if not UIBackdrop or not UIText or not class or not class.destroy then return end
    local key = "jiudou_rogue_reward:victory"
    local root = UIBackdrop(key, UIGame)
    scope:add(root, class.destroy)
    root:texture("UI\\JiuDou\\notice.blp"):relation(UI_ALIGN_TOP, UIGame, UI_ALIGN_TOP, 0, -0.060):size(0.258, 0.056)
    UIText(key .. "_title", root):relation(UI_ALIGN_TOP, root, UI_ALIGN_TOP, 0, -0.010)
        :size(0.247, 0.022):fontSize(13):text("|cfff6d48b九 斗 凯 旋|r")
    UIText(key .. "_seals", root):relation(UI_ALIGN_TOP, root, UI_ALIGN_TOP, 0, -0.029)
        :size(0.247, 0.019):fontSize(10):text("|cffe7ad54◆ ◆ ◆ ◆|r  |cff83e4e7◆|r  |cffe7ad54◆ ◆ ◆ ◆|r")
    root:show(true)
end

local function display_result(data)
    local elapsed = math.floor(data.elapsed)
    local heading = string.format("%02d:%02d   天灾 %d/%d",
        math.floor(elapsed / 60), elapsed % 60, data.kills, BOSS_COUNT)
    local scope = core.procedure.scope()
    if type(jass.ClearTextMessages) == "function" then jass.ClearTextMessages() end
    local won = data.reason == VICTORY
    if won then
        local ok, message = pcall(victory_banner, scope)
        if not ok then print("胜利装饰载入失败 " .. tostring(message)) end
    end
    local panel = JiuDou.gameplay.runMode.result_panel
    if panel then
        local ok, shown = pcall(panel.show, data, scope)
        if ok and shown then return end
        if not ok then print("JD_RESULT panel " .. tostring(shown)) end
    end
    -- 所有客户端按同样的顺序创建句柄。原生退出按钮仅让点击者退出。
    for id = 0, 11 do
        local player = jass.Player(id)
        if not (id == HOST and host_left) and jass.GetPlayerSlotState(player) == jass.PLAYER_SLOT_STATE_PLAYING
            and jass.GetPlayerController(player) == jass.MAP_CONTROL_USER then
            local lines = { data.reason }
            local row = data.players[id]
            if row then
                -- 复用胜利标题，满构筑在 4:3 下仍保留退出按钮空间。
                if row.archive then lines[1] = "第" .. data.stage .. "关胜利  " .. row.archive end
                lines[#lines + 1] = heading .. "   占领 " .. row.occupied .. "/9"
                lines[#lines + 1] = string.format("%s  %d 级   阵亡 %d 次", row.name, row.level, row.deaths)
                local r = row.receipt
                if r and r.accountStatus then
                    lines[#lines + 1] = r.accountSubmitted and
                        (r.xpGain > 0 and ("修行经验 +" .. r.xpGain .. "，下局核验") or "修行满级，通关 +1")
                        or r.accountStatus
                end
                if r and (r.equipmentGain or r.relicGain) then
                    local function gain(kind)
                        if not r[kind.."Gain"] then return "—" end
                        return r[kind.."Submitted"] and "+"..r[kind.."Gain"] or "未确认"
                    end
                    lines[#lines + 1] = "熟练度  装备 "..gain("equipment").."  遗物 "..gain("relic")
                end
                for _, detail in ipairs(row.build) do
                    if not r or not r.accountStatus or #lines < 9 then lines[#lines + 1] = detail end
                end
            elseif data.seed then
                lines[#lines + 1] = heading
            end
            for i, line in ipairs(lines) do lines[i] = fit_line(line) end
            if won then lines[1] = "|cffffd271◆  " .. lines[1] .. "  ◆|r" end
            local dialog = jass.DialogCreate()
            scope:add(dialog, jass.DialogDestroy)
            jass.DialogSetMessage(dialog, table.concat(lines, "|n"))
            jass.DialogAddQuitButton(dialog, false, "退出游戏", 0)
            jass.DialogDisplay(player, dialog, true)
        end
    end
end

-- 加赛期间不销毁 session。只有整备结束或不具备资格时进入原生结算。
local function enter_result()
    summary.phase = "RESULT"
    local ok, message = core.procedure.change("result", summary)
    if not ok then
        core.lifecycle.finish()
        print("PVE 结算流程切换失败 " .. tostring(message))
        return
    end
    print(string.format("PVE 结算 %s，耗时 %d 秒，Boss %d/%d",
        summary.reason, math.floor(summary.elapsed), summary.kills, BOSS_COUNT))
    local shown, err = pcall(display_result, summary)
    if not shown then print("JD_RESULT display " .. tostring(err)) end
    -- 冻结未被 Lua 托管的原生单位、投射物和持续效果，保留退出按钮。
    jass.PauseGame(true)
end

local function finish(reason, outcome)
    if summary.reason then return end
    active = false
    summary.reason = reason
    summary.outcome = outcome or "ABORT"
    summary.phase = summary.outcome == "WIN" and "MAIN_CLEARED" or "RESULT"
    summary.players = snapshot()
    -- 在清理英雄、装备和领域之前冻结快照。旧战报监听只运行一次。
    core.events.emit("pve.finish", summary)
    if core.procedure.current() == "hero_select" then
        JiuDou.gameplay.selectHero.main.stop()
    end
    JiuDou.gameplay.runMode.dialog.close()
    JiuDou.gameplay.rogue.ui.popup.hide()
    local archive = JiuDou.platform.archive
    if archive then
        local ok, err = pcall(archive.settle, summary)
        if not ok then print("JD_SETTLE error " .. tostring(err)) end
    end
    if summary.phase == "MAIN_CLEARED" then
        core.events.emit("pve.main_cleared", summary)
    end
    if JiuDou.platform.kk then
        local reported, err = pcall(JiuDou.platform.kk.finish, summary)
        if not reported then print("JD_KK finish " .. tostring(err)) end
    end
    local seal = JiuDou.gameplay.seal
    if summary.phase == "MAIN_CLEARED" and seal and seal.boss and seal.main then
        local ok, started = pcall(seal.boss.start, summary, participants, enter_result)
        if ok and started then return end
        if not ok then
            print("JD_SEAL 加赛初始化失败，保留主线成绩 " .. tostring(started))
            core.lifecycle.release("seal.boss")
        end
    end
    enter_result()
end

--- 准备阶段启动失败或房主离场时，允许其他玩家安全退出。
---@param reason string 原因
function module.abort(reason)
    finish(reason or "本局中止")
end

--- 真英雄按创建时的单位句柄登记，分身或召唤物阵亡不消耗机会。
local function on_death()
    if not active then return end
    local hero = jass.GetDyingUnit()
    for _, participant in ipairs(participants) do
        local result = participant.result
        if result.unit == hero and not participant.dead and not participant.left then
            participant.dead = true
            participant.deaths = participant.deaths + 1
            core.events.emit("pve.hero_death", { playerId = result.playerId, deaths = participant.deaths })
            if participant.deaths <= LIVES then
                participant.respawnAt = summary.elapsed + RESPAWN_SECONDS
                notify(result.playerId, string.format("阵亡，%d 秒后在出生区复活。剩余 %d 次。",
                    RESPAWN_SECONDS, LIVES - participant.deaths), RESPAWN_SECONDS)
            else
                notify(result.playerId, "复活机会已用完，进入观战。", 6)
            end
            return
        end
    end
end

--- 本地镜头跟随自己选出的英雄，避免停留在地图初始镜头或其他玩家出生点。
local function focus_hero(result)
    if jass.GetLocalPlayer() == jass.Player(result.playerId) then
        local hero = result.unit
        jass.SetCameraPosition(jass.GetUnitX(hero), jass.GetUnitY(hero))
        jass.ClearSelection()
        jass.SelectUnit(hero, true)
    end
end

local function respawn(participant)
    local result = participant.result
    local hero = result.unit
    participant.respawnAt = nil
    -- 保留原句柄及所有以句柄为键的成长记录。
    if not jass.ReviveHero(hero, result.positionX, result.positionY, true)
        and jass.GetWidgetLife(hero) <= 0.405 then
        module.abort("英雄复活失败，本局中止")
        return
    end
    participant.dead = false
    JiuDou.gameplay.hero.stats.refresh(hero)
    core.events.emit("hero.revived", { playerId = result.playerId, unit = hero })
    focus_hero(result)
end

local function leave_combat(participant)
    if participant.left then return end
    participant.left = true
    participant.respawnAt = nil
    if not participant.dead then
        jass.KillUnit(participant.result.unit)
    end
end

local function on_leave()
    local id = jass.GetPlayerId(jass.GetTriggerPlayer())
    if summary.outcome == "WIN" then
        -- 判胜后即使房主离开，其他玩家仍可完成挑战。冻结的主线快照不再修改。
        if id == HOST then host_left = true end
        local p = participant_of(id)
        if p then leave_combat(p) end
        return
    end
    if id == HOST then
        host_left = true
        local host = participant_of(HOST)
        if host then host.left = true end
        module.abort("房主离开，本局中止")
    elseif core.procedure.current() == "hero_select" then
        JiuDou.gameplay.selectHero.main.player_left(id)
    else
        local participant = participant_of(id)
        if participant then leave_combat(participant) end
    end
end

local function watch_leave(scope)
    local trigger = core.resource.trigger(scope, jass.CreateTrigger())
    for id = 0, 11 do
        jass.TriggerRegisterPlayerEvent(trigger, jass.Player(id), jass.EVENT_PLAYER_LEAVE)
    end
    jass.TriggerAddAction(trigger, on_leave)
end

-- 只有英雄和镜头都靠近首领时才出现一次轻微震感。镜头坐标不参加同步逻辑，
-- 所有客户端创建同样的计时器。提前结算时立即复位，不移动镜头或改变选择。
local function watch_impact(scope)
    if not core.timer or not jass.CameraSetTargetNoise or not jass.GetCameraTargetPositionX
        or not jass.GetCameraTargetPositionY then return end
    local shaking, waiting = false, false
    local function reset()
        if shaking then jass.CameraSetTargetNoise(0, 0) end
        shaking, waiting = false, false
    end
    local function close(x, y, info, radius)
        local dx, dy = x - info.x, y - info.y
        return dx * dx + dy * dy <= radius * radius
    end
    local listener = core.events.on("pve.monster_death", function(info)
        if waiting or info.kind ~= "boss" or not info.x or not info.y then return end
        waiting = true
        local participant = participant_of(jass.GetPlayerId(jass.GetLocalPlayer()))
        if participant and not participant.dead and not participant.left then
            local hero = participant.result.unit
            if close(jass.GetUnitX(hero), jass.GetUnitY(hero), info, 1250)
                and close(jass.GetCameraTargetPositionX(), jass.GetCameraTargetPositionY(), info, 900) then
                shaking = true
                jass.CameraSetTargetNoise(1.5, 32)
            end
        end
        core.timer.after(0.16, reset, scope)
    end)
    scope:own(function()
        core.events.off(listener)
        reset()
    end)
end

-- 选将和战斗初始化之间也可能离场，各阶段退出时销毁对应监听。
core.events.on("procedure.enter", function(context)
    if context.name == "mode_select" then
        participants = {}
        summary = new_summary()
        host_left = false
        watch_leave(context.scope)
    elseif context.name == "hero_select" and context.data.category == "PVE" then
        watch_leave(context.scope)
    elseif context.name == "prepare" and context.data.selection.category == "PVE" then
        watch_leave(context.scope)
    end
end)

--- 启动 PVE 战斗，复活、胜负和怪物生成共用同一时间轴。
---@param selection ModeSelection
---@param hero_results HeroSelectionResult[]
---@param seed integer
---@return boolean
function module.start(selection, hero_results, seed)
    if active or host_left or selection.category ~= "PVE" or #hero_results == 0 then return false end
    local config = JiuDou.gameplay.runMode.config
    local stage = config and config.stage(selection)
    if JiuDou.platform.archive and not JiuDou.platform.archive.authorized(stage) then return false end
    local scope = core.lifecycle.acquire("runMode.match", function()
        participants = {}
        active = false
    end)
    if scope == nil then return false end
    summary = new_summary()
    summary.seed = seed
    summary.modeId, summary.level = selection.modeId, selection.level
    summary.stage, summary.category, summary.phase = stage, selection.category, "RUNNING"
    local archive = JiuDou.platform.archive
    if archive then
        summary.runId = archive.begin_run(seed, core.lifecycle.get_id(), hero_results)
        if not summary.runId then core.lifecycle.release("runMode.match") return false end
    end
    last_tick = 0
    participants = {}
    local trigger = core.resource.trigger(scope, jass.CreateTrigger())
    jass.TriggerAddAction(trigger, on_death)
    for _, result in ipairs(hero_results) do
        local participant = { result = result, deaths = 0, dead = false, left = false }
        participants[#participants + 1] = participant
        jass.TriggerRegisterUnitEvent(trigger, result.unit, jass.EVENT_UNIT_DEATH)
        if jass.GetPlayerSlotState(jass.Player(result.playerId)) ~= jass.PLAYER_SLOT_STATE_PLAYING then
            leave_combat(participant)
        else
            focus_hero(result)
        end
    end
    watch_leave(scope)
    watch_impact(scope)
    active = true
    return true
end

--- 首次击杀才生效。本帧奖励和死亡事件完成后，由 tick 决定比赛结果。
---@param boss_id integer 1 至 9 的固定出生编号
---@param killer_player_id integer|nil 最后一击归属
---@return boolean counted
function module.boss_killed(boss_id, killer_player_id)
    if not active or type(boss_id) ~= "number" or boss_id % 1 ~= 0
        or boss_id < 1 or boss_id > BOSS_COUNT or summary.killed[boss_id] then
        return false
    end
    summary.killed[boss_id] = true
    summary.kills = summary.kills + 1
    core.events.emit("boss.killed", { bossId = boss_id, killerPlayerId = killer_player_id, kills = summary.kills })
    return true
end

-- 队友首次存活或当前目标离场/阵亡时定位一次，随后允许自由移动镜头。
local function update_spectators()
    local ally
    for _, entry in ipairs(participants) do
        if not entry.left and not entry.dead then
            ally = entry.result
            break
        end
    end
    for _, entry in ipairs(participants) do
        if entry.dead and not entry.left and not entry.respawnAt then
            local current = participant_of(entry.watching)
            if not current or current.left or current.dead then
                entry.watching = ally and ally.playerId
                if ally and jass.GetLocalPlayer() == jass.Player(entry.result.playerId) then
                    jass.SetCameraPosition(jass.GetUnitX(ally.unit), jass.GetUnitY(ally.unit))
                    jass.ClearSelection()
                end
            end
        end
    end
end

--- 每个逻辑帧只处理一次。胜利优先于团灭，团灭优先于超时。
---@param tick integer 刷怪调度帧号
---@param elapsed_seconds number 自刷怪调度启动以来的秒数
function module.tick(tick, elapsed_seconds)
    if not active or tick <= last_tick then return end
    last_tick = tick
    summary.elapsed = elapsed_seconds
    if summary.kills == BOSS_COUNT then
        finish(VICTORY, "WIN")
        return
    end
    local can_fight, spectating = false, false
    for _, participant in ipairs(participants) do
        if not participant.left and (not participant.dead or participant.respawnAt) then
            can_fight = true
            if participant.respawnAt and participant.respawnAt <= elapsed_seconds then
                respawn(participant)
                if not active then return end
            end
        elseif not participant.left then
            spectating = true
        end
    end
    if not can_fight then
        finish("全队阵亡，挑战失败", "WIPE")
    elseif elapsed_seconds >= TIME_LIMIT then
        finish("时间耗尽，挑战失败", "TIMEOUT")
    elseif spectating then
        update_spectators()
    end
end

JiuDou.publish("gameplay.runMode.match", module)
return module
