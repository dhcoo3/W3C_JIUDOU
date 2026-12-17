--- PVE 专精与觉醒。固定选项由所有客户端共用，玩家操作经同步事件或原生聊天事件确认。
local jass = J.Common
local lifecycle = JiuDou.core.lifecycle
local resource = JiuDou.core.resource
local timer = JiuDou.core.timer
local sync = JiuDou.module("platform.sync")
local rogue_state = JiuDou.module("gameplay.rogue.state")
local field = JiuDou.module("gameplay.adventure.field")
local houyi = JiuDou.module("gameplay.rogue.skills.houyi")

local module = {}
-- 战斗与预览读取相同参数，防止范围、阈值或分身数量随版本漂移。
module.AREA_BONUS = 150
module.CLONE_SECONDS, module.CLONE_COUNT, module.STRIKE_LIMIT = 5, 2, 3
module.CHARGE_HITS, module.CHARGE_RANGE = 5, 384
module.ICE_ARROWS, module.ICE_BURSTS = 3, 3
local PREFIX = "JD_Evo"
local AWAKEN_AT = 1080
local CHOICE_TIME = 20

--- 每项包含专精技能、觉醒触发技能、两种分支和觉醒说明。伤害沿用英雄原有技能倍率。
local profiles = {
    H0Z0 = {
        ability="A0Z1", active="A0Z4", name="风火双轮",
        {"闹海", "落点半径 +70，双轮和落点多打两名敌人"}, {"降魔", "集中落点伤害，强化点火爆发"},
        awaken="三昧余焰", effect="主动爆轮一秒后在自身位置再爆一次，造成半伤",
    },
    H0L0 = {
        ability="A0L1", active="A0L4", name="天公落雷",
        {"行雷布雨", "落雷多跳两名不同的敌人"}, {"独尊天罚", "第一道主雷获得额外伤害"},
        awaken="九天震霆", effect="主动轰雷后追加一道重雷，打王追原目标，打群追原落点",
    },
    H0C0 = {
        ability="A0C1", active="A0C4", name="第三枪",
        {"定点破甲", "同靶三枪获得更重的破甲弹"}, {"游猎快枪", "重弹命中或该枪直接击杀后强化两枪"},
        awaken="破阵尾弹", effect="主动破城弹命中精英或首领，若目标仍存活，0.6 秒后再向它补一发尾弹",
    },
    H0M0 = {
        ability="A0M1", active="A0M3", name="墨家机枢",
        {"连廊", "分别立枢，让连线脉冲扫过怪群"}, {"合枢", "两束交射校准目标，再用墨矢引爆"},
        awaken="移枢留矢", effect="搬枢后旧位置补射一矢",
    },
    H0N0 = {
        ability = "A0N1", active = "A0N1", name = "贯日箭",
        {"万箭齐发", "扇射清场，左右各加一箭"},
        {"穿云追日", "瞄准直线，主箭原路回穿"},
        awaken = "九日凌空", effect = "先普攻挂日痕，再用贯日箭引爆",
    },
    H0W0 = {
        ability = "A0W2", active = "A0W2", name = "筋斗突进",
        {"震地", "冲入敌群，落点半径 +" .. module.AREA_BONUS},
        {"追影", string.format("落地召唤%d个分身，持续%d秒", module.CLONE_COUNT, module.CLONE_SECONDS)},
        awaken = "齐天大圣", effect = "突进带动分身合击，最多" .. module.STRIKE_LIMIT .. "次",
    },
    H0B0 = {
        ability = "A0B4", active = "A0B1", name = "蛮牛践踏",
        {"地裂", "迎击群怪，反击半径 +" .. module.AREA_BONUS},
        {"蓄势", "普通践踏命中，下次反击双倍"},
        bossBonus = 20, awaken = "混世魔王", effect = "受击" .. module.CHARGE_HITS .. "次后，裂地重锤向前冲撞沿途敌人",
    },
    H0E0 = {
        ability = "A0E2", active = "A0E2", name = "冰龙卷",
        {"极寒领域", "覆盖敌群，龙卷半径 +" .. module.AREA_BONUS},
        {"冰箭追猎", "主龙卷消散时追加" .. module.ICE_ARROWS .. "支追击冰箭"},
        bossBonus = 20, awaken = "霜寒君主", effect = "主龙卷首次命中，在敌群间引发最多" .. module.ICE_BURSTS .. "次冰爆",
    },
}

---@class EvolutionState
---@field id integer 玩家编号
---@field hero unit 真实英雄
---@field profile table 英雄对应的专精配置
---@field branch integer 已选分支，0 为未选择
---@field remaining number 可用选择时间，升级选择期间暂停
---@field offered boolean 是否已开放专精
---@field awakened boolean 是否已觉醒
---@field demo table|nil 当前分支或觉醒演示独占的计时器与特效

---@type table<integer, EvolutionState>
local players = {}
---@type table<unit, EvolutionState>
local heroes = {}
local session, panel, heading, minimized
local collapsed = false
local last_elapsed = 0
local training = false
local session_serial = 0

local function notify(state, text)
    jass.DisplayTimedTextToPlayer(jass.Player(state.id), 0, 0, 6, text)
end

--- 当前处于待选择状态，供其他奖励面板让位。
---@param player_id integer
---@return boolean
function module.pending(player_id)
    local state = players[player_id]
    return state ~= nil and state.offered and state.branch == 0
end

--- 返回专精分支。训练场与未专精英雄使用原技能。
---@param hero unit
---@return integer
function module.branch(hero, family)
    local state = heroes[hero]
    return state and (not family or state.code == family) and state.branch or 0
end

---@param hero unit
---@return boolean
function module.awakened(hero, family)
    local state = heroes[hero]
    return state ~= nil and (not family or state.code == family) and state.awakened
end

function module.boss_damage_percent(hero)
    local state = heroes[hero]
    return state and state.awakened and state.profile.bossBonus or 0
end

local function breakthrough_radius(hero, rawcode)
    local group = JiuDou.gameplay.breakthrough
    return group and group.main and group.main.area_bonus(hero, rawcode) or 0
end

function module.area_bonus(hero, rawcode)
    local extra = breakthrough_radius(hero, rawcode)
    local state = heroes[hero]
    if state and state.branch == 1 and state.profile.ability == rawcode
        and (rawcode == "A0W2" or rawcode == "A0B4" or rawcode == "A0E2") then
        return module.AREA_BONUS + extra
    end
    return extra
end

--- 指定技能时返回 Tooltip 补充文本，省略技能时返回结算摘要。
---@param player_id integer
---@param ability string|nil
---@return string
function module.describe(player_id, ability)
    local state = players[player_id]
    if not state then return "" end
    local profile = state.profile
    local selected = profile[state.branch]
    local lines = {}
    if selected and (not ability or ability == profile.ability) then
        lines[#lines + 1] = ability and (selected[1] .. " · " .. selected[2]) or selected[1]
    end
    if state.awakened and (not ability or ability == profile.active) then
        lines[#lines + 1] = ability and (profile.awaken .. " · " .. profile.effect) or profile.awaken
        if ability == "A0N1" then
            local amount, area = houyi.burst_preview(state.hero)
            lines[#lines + 1] = amount and string.format("每个日痕目标引爆一次，半径 %d，伤害 %d", area, amount)
                or "需先学习金乌灼痕"
        end
    end
    local radius = ability and breakthrough_radius(state.hero, ability) or 0
    if radius > 0 then lines[#lines + 1] = "突破 · 命中半径 +" .. radius end
    return table.concat(lines, ability and "|n" or " / ")
end

local function leveling(state)
    local rogue = rogue_state.get_by_hero(state.hero)
    return rogue and rogue.currentOffer ~= nil
end

local choiceVisible, covered = false, false
local function present()
    panel:show(choiceVisible and not covered and not collapsed)
    minimized:show(choiceVisible and not covered and collapsed)
end

local function visible(state, show)
    if not panel or jass.GetLocalPlayer() ~= jass.Player(state.id) then return end
    choiceVisible = show
    present()
    if show then
        local seconds = math.ceil(state.remaining)
        heading:text("|cfff6d48b天赋专精 · " .. state.profile.name .. "|r    |cff83e4e7" .. seconds .. " 秒|r后默认左侧")
        minimized:text("选择专精  " .. seconds .. " 秒")
    end
end

local function reveal(model, x, y, duration)
    if not training and field.hold then
        field.hold(model, x, y, duration)
    else
        field.effect(model, x, y)
    end
end

local function clear_demo(state)
    if state.demo then
        state.demo:clear()
        state.demo = nil
    end
end

--- 只在切换分支或首次觉醒时示意动作。固定英雄当时的朝向，不触发施法、选敌或伤害。
--- 正式局复用战场特效池，训练场没有刷怪时钟，由演示作用域持有原生句柄。
local function demonstrate(state, awakened)
    clear_demo(state)
    local hero, profile = state.hero, state.profile
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local angle = (jass.GetUnitFacing and jass.GetUnitFacing(hero) or 0) * math.pi / 180
    local dx, dy = math.cos(angle), math.sin(angle)
    local scope = resource.scope("evolution.demo")
    state.demo = scope
    local function flash(model, forward, side)
        local px, py = x + dx * forward - dy * side, y + dy * forward + dx * side
        local fx
        if not training then
            fx = field.hold(model, px, py, 0.45)
        elseif timer and jass.AddSpecialEffect then
            fx = {handle = jass.AddSpecialEffect(model, px, py)}
        else
            field.effect(model, px, py)
        end
        if fx then scope:own(function() field.release(fx) end) end
    end
    local function phase(delay, draw)
        if not timer or delay == 0 then draw() return end
        timer.after(delay, function()
            if state.demo ~= scope then return end
            if not field.alive(hero) then clear_demo(state) return end
            draw()
        end, scope)
    end

    if profile == profiles.H0W0 then
        if awakened then
            -- 三侧金光合向突进落点。
            for side = -1, 1 do flash(field.fx.reward, side == 0 and -90 or 50, side * 165) end
            phase(0.24, function() flash(field.fx.hit, 225, 0) end)
        elseif state.branch == 1 then
            flash(field.fx.hit, 185, 0)
            phase(0.18, function() flash(field.fx.ring, 185, 0) end)
        else
            -- 两侧镜像向前跃出，只展示光迹，不生成分身。
            for side = -1, 1, 2 do flash(field.fx.reward, 40, side * 95) end
            phase(0.18, function()
                for side = -1, 1, 2 do flash(field.fx.reward, 220, side * 140) end
            end)
        end
    elseif profile == profiles.H0B0 then
        if awakened then
            for i = 1, 3 do
                phase((i - 1) * 0.14, function() flash(field.fx.hit, module.CHARGE_RANGE * i / 3, 0) end)
            end
        elseif state.branch == 1 then
            flash(field.fx.hit, 0, 0)
            phase(0.18, function()
                for side = -1, 1, 2 do
                    flash(field.fx.hit, side * 230, 0)
                    flash(field.fx.hit, 0, side * 230)
                end
            end)
        else
            flash(field.fx.reward, 0, 0)
            phase(0.24, function() flash(field.fx.hit, 0, 0) end)
        end
    elseif profile == profiles.H0E0 then
        if awakened then
            for i = 1, module.ICE_BURSTS do
                phase((i - 1) * 0.14, function() flash(field.fx.ice, 120 * i, i % 2 == 1 and -95 or 95) end)
            end
        elseif state.branch == 1 then
            flash(field.fx.ice, 145, 0)
            phase(0.18, function()
                for side = -1, 1, 2 do flash(field.fx.frostHit, 145, side * 205) end
            end)
        else
            for i = 1, module.ICE_ARROWS do
                phase((i - 1) * 0.12, function() flash(field.fx.frostHit, 130 * i, 0) end)
            end
        end
    end
    if timer then
        timer.after(0.78, function() clear_demo(state) end, scope)
    end
end

-- 专精瞬间展示扇面或直线，不创建单位，也不提前结算命中。
local function branch_feedback(state)
    if state.profile ~= profiles.H0N0 then
        demonstrate(state, false)
        return
    end
    local hero = state.hero
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local angle = (jass.GetUnitFacing and jass.GetUnitFacing(hero) or 0) * math.pi / 180
    local dx, dy = math.cos(angle), math.sin(angle)
    if state.branch == 1 then
        for side = -1, 1 do
            reveal(field.fx.reward, x + 100 * dx - side * 90 * dy, y + 100 * dy + side * 90 * dx, 0.4)
        end
    else
        for i = 0, 2 do
            reveal(field.fx.heal, x + i * 100 * dx, y + i * 100 * dy, 0.4)
        end
    end
end

local function set_specialization(state, choice)
    state.branch = choice
    local seal = JiuDou.gameplay.seal
    if not training and seal and seal.main then seal.main.select(state.id,state.hero,state.code,choice) end
    local data = rogue_state.get_by_hero(state.hero)
    if data then
        data.talentPending, data.specialization = false, choice
        local rogue = JiuDou.gameplay.rogue.main
        if rogue and rogue.resume_rewards then rogue.resume_rewards(data) end
    end
end

local function select_branch(player_id, choice)
    local state = players[player_id]
    if not module.pending(player_id) or (choice ~= 1 and choice ~= 2) then return end
    if jass.GetPlayerSlotState(jass.Player(player_id)) ~= jass.PLAYER_SLOT_STATE_PLAYING
        or jass.GetUnitState(state.hero, jass.UNIT_STATE_LIFE) <= 0.405 or leveling(state) then return end
    set_specialization(state, choice)
    branch_feedback(state)
    notify(state, "|cffffd271天赋专精|r  " .. module.describe(player_id, state.profile.ability))
    visible(state, false)
end

local awaken

-- 仅由训练场注册的原生聊天事件进入，既不改正式局也不接受其他玩家编号。
local function train(state, command)
    if not state then return end
    if command == "-ea" then
        if state.awakened then
            clear_demo(state)
            state.awakened = false
        else
            awaken(state)
        end
    elseif command == "-e0" then
        clear_demo(state)
        set_specialization(state, 0)
        state.awakened = false
    elseif command == "-e1" or command == "-e2" then
        set_specialization(state, tonumber(command:sub(-1)))
        branch_feedback(state)
    else
        return
    end
    JiuDou.core.events.emit("evolution.training.changed", {hero = state.hero})
    if command == "-ea" then
        -- 开启时觉醒入口已经解释触发手法，不重复挤占消息区。
        if not state.awakened then notify(state, "训练场 · 已关闭觉醒") end
    elseif command == "-e0" then
        notify(state, "训练场 · 已恢复原始技能")
    else
        local branch = state.profile[state.branch]
        notify(state, "训练场 · " .. branch[1] .. "  " .. branch[2])
    end
end

local function register_choice(scope)
    local chat = resource.trigger(scope, jass.CreateTrigger())
    for id = 0, 9 do
        if players[id] then
            jass.TriggerRegisterPlayerChatEvent(chat, jass.Player(id), "-e1", true)
            jass.TriggerRegisterPlayerChatEvent(chat, jass.Player(id), "-e2", true)
            if training then
                jass.TriggerRegisterPlayerChatEvent(chat, jass.Player(id), "-e0", true)
                jass.TriggerRegisterPlayerChatEvent(chat, jass.Player(id), "-ea", true)
                notify(players[id], "训练场  -e1 / -e2 切换分支，-ea 开关觉醒，-e0 恢复原技能")
            end
        end
    end
    jass.TriggerAddAction(chat, function()
        local command = jass.GetEventPlayerChatString()
        local id = jass.GetPlayerId(jass.GetTriggerPlayer())
        if training then return train(players[id], command) end
        select_branch(id, tonumber(command:match("^%-e([12])$")))
    end)
    if training then return false end

    local trigger = resource.trigger(scope, jass.CreateTrigger())
    if not sync.register_sync_data(trigger, PREFIX, false) then return false end
    jass.TriggerAddAction(trigger, function()
        local sender = sync.get_sync_player()
        local data = sync.get_sync_data()
        if not sender or not data then return end
        local token, choice = data:match("^(.-)|([12])$")
        if token == session then
            -- 归属由实际发送人确定，客户端不能为其他玩家指定分支。
            select_branch(jass.GetPlayerId(sender), tonumber(choice))
        end
    end)
    return true
end

--- 所有客户端建立相同数量的界面节点。局部显示只控制文本与可见性。
local function build_panel()
    if not UIBackdrop or not UIButton or not UIText then return end
    -- 4:3 可用宽度 0.8。中栏占 0.25 至 0.55，避开左右两栏及顶部资源条。
    panel = UIBackdrop("jiudou_rogue_reward:evolution", UIGame)
        :texture("UI\\JiuDou\\track.blp"):size(0.300, 0.122):relation(UI_ALIGN_TOP, UIGame, UI_ALIGN_TOP, 0, -0.098):show(false)
    heading = UIText("jiudou_rogue_reward:evolution_title", panel)
        :size(0.239, 0.017):relation(UI_ALIGN_TOP, panel, UI_ALIGN_TOP, -0.019, -0.005):fontSize(9)
    local state = players[jass.GetPlayerId(jass.GetLocalPlayer())]
    local function toggle()
        if state and module.pending(state.id) then
            collapsed = not collapsed
            visible(state, true)
        end
    end
    local collapse = UIButton("jiudou_rogue_reward:evolution_collapse", panel)
        :size(0.039, 0.017):relation(UI_ALIGN_RIGHT_TOP, panel, UI_ALIGN_RIGHT_TOP, -0.004, -0.004)
        :texture("UI\\JiuDou\\chip.blp"):fontSize(9):text("收起")
    collapse:onEvent(eventKind.uiLeftClick, toggle)
    minimized = UIButton("jiudou_rogue_reward:evolution_min", UIGame)
        :size(0.097, 0.020):relation(UI_ALIGN_TOP, UIGame, UI_ALIGN_TOP, 0, -0.098)
        :texture("UI\\JiuDou\\row-on.blp"):fontSize(9):show(false)
    minimized:onEvent(eventKind.uiLeftClick, toggle)
    if UIKit then
        UIKit("jiudou_combat"):on_meta_cover("evolution", function(on)
            covered = on
            present()
        end)
    end
    for index = 1, 2 do
        local option = state and state.profile[index]
        local button = UIButton("jiudou_rogue_reward:evolution_" .. index, panel)
            :size(0.144, 0.090):relation(UI_ALIGN_TOP, panel, UI_ALIGN_TOP, (index - 1.5) * 0.148, -0.025)
            :texture("UI\\JiuDou\\chip.blp"):fontSize(9)
        if option then
            local path = JiuDou.gameplay.rogue.talents.path(state.code, index)
            local record = ""
            local seal = JiuDou.gameplay.seal
            if not training and seal and seal.main then record=record..seal.main.hint(state.id,state.code,index) end
            button:text("|cfff6d48b" .. option[1] .. "|r  |cff83e4e7-e" .. index .. "|r|n"
                .. option[2] .. "|n|cff83e4e7" .. path[3] .. "|r"
                .. (path.rareName and "|n稀有 · " .. path.rareName or "")
                .. (record ~= "" and "|n|cfff6d48b" .. record .. "|r" or ""))
        end
        button:onEvent(eventKind.uiLeftClick, function()
            if session and state and module.pending(state.id) then
                sync.send_sync_data(PREFIX, session .. "|" .. index)
            end
        end)
    end
end

local function clear_panel()
    if panel and UIKit then UIKit("jiudou_combat"):on_meta_cover("evolution", nil) end
    choiceVisible, covered = false, false
    if panel then class.destroy(panel) end
    if minimized then class.destroy(minimized) end
    panel, heading, minimized, collapsed = nil, nil, nil, false
end

local function stop()
    for id = 0, 9 do
        if players[id] then clear_demo(players[id]) end
    end
    clear_panel()
    session, training = nil, false
    players, heroes = {}, {}
    last_elapsed = 0
end

local update_choice

--- 在玩家已完成选将后注册一次。原生聊天命令也支持缺少扩展 UI 的单人环境。
---@param selection ModeSelection
---@param hero_results HeroSelectionResult[]
---@param seed integer
---@return boolean
function module.start(selection, hero_results, seed)
    if session or (selection.category ~= "PVE" and selection.category ~= "TRAINING") then return false end
    local scope = lifecycle.acquire("evolution", stop)
    if not scope then return false end
    training = selection.category == "TRAINING"
    session_serial = session_serial + 1
    session = lifecycle.get_id() .. "/" .. tostring(seed) .. "/" .. session_serial
    for _, result in ipairs(hero_results) do
        local profile = result.hero and profiles[result.hero.rawcode]
        if profile and result.unit then
            local state = {
                id = result.playerId, hero = result.unit, profile = profile, branch = 0,
                code = result.hero.rawcode, offered = false, remaining = CHOICE_TIME, awakened = false,
            }
            players[state.id], heroes[state.hero] = state, state
            local data = rogue_state.get_by_hero(state.hero)
            if data then data.talentPending, data.specialization = not training, 0 end
        end
    end
    if register_choice(scope) then
        local ok, message = pcall(build_panel)
        if not ok then
            print("天赋专精面板初始化失败，可使用 -e1 或 -e2：" .. tostring(message))
            clear_panel()
        end
    end
    if not training then
        for id = 0, 9 do
            local state = players[id]
            if state and field.alive(state.hero) then update_choice(state, 0) end
        end
    end
    return true
end

awaken = function(state)
    state.awakened = true
    local profile = state.profile
    local bonus = profile.bossBonus and ("，对首领伤害 +" .. profile.bossBonus .. "%") or ""
    notify(state, "|cffffd271觉醒 · " .. profile.awaken .. "|r  " .. profile.effect .. bonus)
    local hero = state.hero
    local model = profile == profiles.H0N0 and "war3mapModel\\jdv_ascend.mdx"
        or "Abilities\\Spells\\Other\\Levelup\\LevelupCaster.mdl"
    local effect = jass.AddSpecialEffectTarget(model, hero, "origin")
    if effect then jass.DestroyEffect(effect) end
    if profile == profiles.H0N0 then
        if jass.SetUnitAnimation then jass.SetUnitAnimation(hero, "spell") end
        local armor = jass.AddSpecialEffectTarget("war3mapModel\\jdv_spark.mdx", hero, "chest")
        if armor then jass.DestroyEffect(armor) end
        local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
        -- 九盏日光只在首次觉醒出现，后续施法用单次命中反馈。
        for i = 0, 8 do
            local angle = i * math.pi * 2 / 9
            local sx, sy = x + 165 * math.cos(angle), y + 165 * math.sin(angle)
            reveal(field.fx.reward, sx, sy, 0.6)
        end
    else
        demonstrate(state, true)
    end
    if japi and japi.YD_GetUnitAbility and japi.YD_SetAbilityState then
        local ability = japi.YD_GetUnitAbility(hero, profile.active)
        if ability and ability ~= 0 then japi.YD_SetAbilityState(ability, 1, 0) end
    end
end

update_choice = function(state, elapsed)
    local busy = leveling(state)
    local profile = state.profile
    if not state.offered then
        state.offered = true
        notify(state, "天赋专精 · " .. profile.name .. "  -e1 " .. profile[1][1] .. " / -e2 " .. profile[2][1]
            .. "，决定升级卡池，" .. CHOICE_TIME .. " 秒后默认左侧")
    elseif not busy then
        state.remaining = state.remaining - elapsed
        if state.remaining <= 0 then
            select_branch(state.id, 1)
            return
        end
    end
    visible(state, not busy)
end

--- 跟随刷怪时钟，不额外创建决定进度的本地计时器。
---@param tick integer
---@param elapsed_seconds number
---@param summary table 已击杀的不同 Boss 数量
function module.tick(tick, elapsed_seconds, summary)
    if not session or training or elapsed_seconds <= last_elapsed then return end
    local elapsed = elapsed_seconds - last_elapsed
    last_elapsed = elapsed_seconds
    for id = 0, 9 do
        local state = players[id]
        if state and jass.GetPlayerSlotState(jass.Player(id)) == jass.PLAYER_SLOT_STATE_PLAYING then
            local alive = jass.GetUnitState(state.hero, jass.UNIT_STATE_LIFE) > 0.405
            if state.branch == 0 then
                if alive then
                    update_choice(state, elapsed)
                else
                    visible(state, false)
                end
            end
            if not state.awakened and alive and (summary.kills >= 5 or elapsed_seconds >= AWAKEN_AT) then
                awaken(state)
            end
        end
    end
end

--- 固定玩家编号顺序，供联机对比。
---@return string
function module.summary()
    local entries = {}
    for id = 0, 9 do
        local state = players[id]
        if state then
            entries[#entries + 1] = string.format("%d:%d:%d", id, state.branch, state.awakened and 1 or 0)
        end
    end
    return table.concat(entries, ",")
end

JiuDou.publish("gameplay.evolution.main", module)
return module
