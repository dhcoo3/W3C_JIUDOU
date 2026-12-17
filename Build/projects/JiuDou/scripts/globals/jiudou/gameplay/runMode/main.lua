--- Mode selection and staged PVE startup.
local jass = J.Common
local config = JiuDou.module("gameplay.runMode.config")
local dialog = JiuDou.module("gameplay.runMode.dialog")
local sync = JiuDou.module("platform.sync")
local archive = JiuDou.module("platform.archive")
local select_hero = JiuDou.module("gameplay.selectHero.main")
local pve = JiuDou.module("gameplay.runMode.pve")
local equipment = JiuDou.module("gameplay.equipment.main")
local rogue = JiuDou.module("gameplay.rogue.main")
local gold = JiuDou.module("gameplay.gold.main")
local experience = JiuDou.module("gameplay.experience.main")
local mystery_shop = JiuDou.module("gameplay.mysteryShop.main")
local damage_numbers = JiuDou.module("gameplay.combat.damage_numbers")
local damage_service = JiuDou.module("gameplay.combat.damage")
local hero_stats = JiuDou.module("gameplay.hero.stats")
local attribute_ui = JiuDou.module("gameplay.hero.ui.attributes")
local attribute_tooltip = JiuDou.module("gameplay.hero.ui.attribute_tooltip")
local skill_tooltip = JiuDou.module("gameplay.skill.tooltip")
local mobility = JiuDou.module("gameplay.skill.mobility")
local training = JiuDou.module("gameplay.training.main")
local evolution = JiuDou.module("gameplay.evolution.main")
local match = JiuDou.module("gameplay.runMode.match")

local M = {}
local SYNC_PREFIX = "JiuDouMode"
local procedure = JiuDou.core and JiuDou.core.procedure
local events = JiuDou.core and JiuDou.core.events
local timer_service = JiuDou.core and JiuDou.core.timer
local lifecycle = JiuDou.core and JiuDou.core.lifecycle

local started = false
local startup_scheduled = false
local sync_available = false
local selection_applied = false
local pve_startup_timer = nil
local pve_startup_tasks = nil
local pve_startup_index = 1

local function change_phase(name, data)
    if procedure == nil or type(procedure.change) ~= "function" then
        return true
    end
    local ok, message = procedure.change(name, data)
    if not ok then
        print("流程阶段切换失败：" .. tostring(name) .. "：" .. tostring(message))
        return false
    end
    return true
end

local function current_scope()
    if procedure ~= nil and type(procedure.scope) == "function" then
        return procedure.scope()
    end
    return nil
end

local function show_local_status(message)
    print(message)
    if type(jass.DisplayTimedTextToPlayer) == "function"
        and type(jass.GetLocalPlayer) == "function" then
        jass.DisplayTimedTextToPlayer(jass.GetLocalPlayer(), 0, 0, 3.0, message)
    end
end

local function finish_pve_startup(selection, hero_results, monster_seed)
    local elapsed = 0
    if pve_startup_timer ~= nil and type(jass.TimerGetElapsed) == "function" then
        elapsed = math.max(0, tonumber(jass.TimerGetElapsed(pve_startup_timer)) or 0)
    end
    if pve_startup_timer ~= nil then
        local scope = current_scope()
        if scope ~= nil then scope:detach(pve_startup_timer) end
        if timer_service ~= nil and type(timer_service.cancel) == "function" then
            timer_service.cancel(pve_startup_timer)
        else
            jass.PauseTimer(pve_startup_timer)
            jass.DestroyTimer(pve_startup_timer)
        end
        pve_startup_timer = nil
    end
    print(string.format("PVE 分帧初始化完成：步骤=%d，耗时=%.2f 秒", #(pve_startup_tasks or {}), elapsed))
    pve_startup_tasks = nil
    pve_startup_index = 1
    show_local_status("游戏准备完成")
    change_phase("running", {
        selection = selection,
        hero_results = hero_results,
        monster_seed = monster_seed,
    })
    if events ~= nil then
        events.emit("game.running", {
            selection = selection,
            hero_results = hero_results,
            monster_seed = monster_seed,
        })
    end
end

local function start_pve_staged(selection, hero_results, monster_seed)
    hero_results = hero_results or {}
    local tasks = {}
    table.insert(tasks, function() mobility.start(hero_results) end)
    table.insert(tasks, function()
        JiuDou.module("gameplay.gold.monster_rewards").start(hero_results)
        JiuDou.module("gameplay.hud.kill_counter").start()
    end)
    for _, result in ipairs(hero_results) do
        table.insert(tasks, function()
            if not hero_stats.register_hero(
                result.unit,
                result.hero and result.hero.primary,
                result.hero and result.hero.rawcode
            ) then
                print("英雄统一属性注册失败：player=" .. tostring(result.playerId))
            end
        end)
    end
    table.insert(tasks, function()
        if not damage_service.start(hero_results) then
            print("统一伤害事件服务未启动：普通攻击加成与伤害统计将不可用")
        end
    end)
    table.insert(tasks, function()
        if not experience.start(selection, hero_results) then
            print("经验系统未能启动或已经启动")
        end
    end)
    table.insert(tasks, function()
        if not attribute_ui.start(hero_results) then
            print("属性面板未启动或当前客户端无本地英雄：" .. attribute_ui.get_last_error())
        end
    end)
    table.insert(tasks, function()
        if not attribute_tooltip.start(hero_results) then
            print("英雄属性 Tooltip 未启动或当前客户端无本地英雄")
        end
    end)
    table.insert(tasks, function()
        if not damage_numbers.start(hero_results) then
            print("伤害飘字未启动或已经启动")
        end
    end)
    table.insert(tasks, function()
        if selection.category == config.CATEGORY_PVE and not gold.start(selection, hero_results) then
            print("金币系统未能启动或已经启动")
        end
    end)
    table.insert(tasks, function()
        if selection.category == config.CATEGORY_PVE and not equipment.start(hero_results, monster_seed) then
            print("装备系统未能启动或已经启动")
        end
    end)
    table.insert(tasks, function()
        if selection.category == config.CATEGORY_PVE and not mystery_shop.start(hero_results) then
            print("神秘商店未能启动或已经启动")
        end
    end)
    table.insert(tasks, function()
        if not rogue.start(hero_results, monster_seed, selection.category == config.CATEGORY_PVE and #hero_results > 1) then
            print("肉鸽系统未能启动或已经启动")
        end
    end)
    table.insert(tasks, function()
        if not skill_tooltip.start(hero_results) then
            print("技能 Tooltip 未启动或当前客户端无本地英雄")
        end
    end)
    table.insert(tasks, function()
        if selection.category == config.CATEGORY_TRAINING then
            if not training.start(hero_results) then print("训练场或 GM 面板未能启动") end
            if not evolution.start(selection, hero_results, monster_seed) then print("训练场专精未能启动") end
        end
    end)
    -- 英雄侧服务和奖励队列就绪后再启动刷怪。
    table.insert(tasks, function()
        if selection.category == config.CATEGORY_PVE then
            local ok, success = pcall(pve.start, selection, hero_results, monster_seed)
            if not ok or not success then
                print("PVE 初始化中止：" .. tostring(success))
                match.abort("战斗准备失败，本局中止")
                return false
            end
        end
    end)

    pve_startup_tasks = tasks
    pve_startup_index = 1
    -- 中止和正常切入 running 都会释放准备阶段，避免保留任务闭包和已销毁的计时器。
    current_scope():own(function()
        pve_startup_tasks, pve_startup_timer = nil, nil
    end)
    show_local_status("英雄属性初始化中")
    local function step()
        if procedure.current() ~= "prepare" then return end
        local task = pve_startup_tasks and pve_startup_tasks[pve_startup_index]
        if task == nil then
            finish_pve_startup(selection, hero_results, monster_seed)
            return
        end
        if task() == false then return end
        pve_startup_index = pve_startup_index + 1
        if pve_startup_tasks[pve_startup_index] == nil then
            finish_pve_startup(selection, hero_results, monster_seed)
        end
    end

    if timer_service ~= nil and type(timer_service.every) == "function" then
        pve_startup_timer = timer_service.every(0.03, step, current_scope())
    end
    if pve_startup_timer == nil
        and type(jass.CreateTimer) == "function"
        and type(jass.TimerStart) == "function" then
        pve_startup_timer = JiuDou.core.resource.timer(current_scope(), jass.CreateTimer())
        jass.TimerStart(pve_startup_timer, 0.03, true, step)
    elseif pve_startup_timer == nil then
        while pve_startup_tasks ~= nil do step() end
    end
end

local function start_game_mode(selection, hero_results, monster_seed)
    if started or match.is_finished() then return end
    if selection.category == config.CATEGORY_PVE and not archive.authorized(config.stage(selection)) then
        match.abort("关卡校验失败，本局中止")
        return
    end
    started = true
    print(string.format(
        "游戏模式已确定：category=%s, mode=%s, level=%s",
        selection.category,
        selection.name,
        tostring(selection.level or "无")
    ))

    if selection.category == config.CATEGORY_PVE or selection.category == config.CATEGORY_TRAINING then
        if lifecycle ~= nil then
            lifecycle.begin(string.lower(selection.category) .. ":" .. tostring(monster_seed or 0))
        end
        print(string.format("%s 英雄选择完成：%d 名玩家已创建英雄", selection.name, #(hero_results or {})))
        change_phase("prepare", {
            selection = selection,
            hero_results = hero_results,
            monster_seed = monster_seed,
        })
        if events ~= nil then
            events.emit("hero.selection_completed", {
                selection = selection,
                hero_results = hero_results,
                monster_seed = monster_seed,
            })
        end
        start_pve_staged(selection, hero_results, monster_seed)
        return
    end
    -- PVP initialization is intentionally unchanged until its mode is implemented.
    change_phase("running", { selection = selection })
end

local function apply_selection(selection)
    local valid, message = config.validate(selection)
    if not valid then
        print("模式选择无效：" .. tostring(message))
        return
    end
    if selection_applied or procedure.current() ~= "mode_select" then return end
    if selection.category == config.CATEGORY_PVE and not archive.select(config.stage(selection)) then
        print("拒绝未解锁的 PVE 关卡")
        return
    end

    selection_applied = true
    dialog.close()
    if selection.category == config.CATEGORY_PVE or selection.category == config.CATEGORY_TRAINING then
        change_phase("hero_select", selection)
        if events ~= nil then
            events.emit("mode.selected", selection)
        end
        local stage = config.stage(selection)
        show_local_status((stage and ("第 " .. stage .. " 关 · ") or "") .. "属性系统准备中")
        if not rogue.preload(function()
            if procedure.current() ~= "hero_select" then return end
            show_local_status("属性系统准备完成，进入英雄选择")
            local ok, started_or_error = pcall(select_hero.start, selection, start_game_mode)
            if not ok then
                print("选将流程异常：" .. tostring(started_or_error))
            end
            if (not ok or not started_or_error) and procedure.current() == "hero_select" then
                match.abort("英雄选择失败，本局中止")
            end
        end) then
            match.abort("属性准备失败，本局中止")
        end
        return
    end
    start_game_mode(selection, nil)
end

local function register_sync()
    if not sync.is_available() then
        print("警告：未找到 1.27 同步扩展，当前仅支持单机模式选择测试")
        return false
    end

    local sync_trigger = jass.CreateTrigger()
    jass.TriggerAddAction(sync_trigger, function()
        if sync.get_sync_player() ~= jass.Player(0) then return end
        local selection, message = config.decode(sync.get_sync_data())
        if selection == nil then
            print("收到无效的模式同步数据：" .. tostring(message))
            return
        end
        apply_selection(selection)
    end)
    if not sync.register_sync_data(sync_trigger, SYNC_PREFIX, false) then
        jass.DestroyTrigger(sync_trigger)
        print("警告：同步事件注册失败，当前仅支持单机模式选择测试")
        return false
    end
    JiuDou.core.resource.trigger(current_scope(), sync_trigger)
    return true
end

local function on_selection(selection)
    local data, message = config.encode(selection)
    if data == nil then
        print("模式选择编码失败：" .. tostring(message))
        return
    end
    -- 单机沿用即时切换。联机只有房主发送一次，所有客户端在同一同步事件里切换阶段。
    local multiplayer = false
    for id = 1, 11 do
        local player = jass.Player(id)
        if jass.GetPlayerSlotState(player) == jass.PLAYER_SLOT_STATE_PLAYING
            and jass.GetPlayerController(player) == jass.MAP_CONTROL_USER then
            multiplayer = true
            break
        end
    end
    if multiplayer and not sync_available then
        match.abort("同步不可用，无法开始多人游戏")
    elseif not multiplayer then
        apply_selection(selection)
    elseif jass.GetLocalPlayer() == jass.Player(0) then
        sync.send_sync_data(SYNC_PREFIX, data)
    end
end

function M.start()
    if started or startup_scheduled then return false end
    startup_scheduled = true
    local function start_mode_selection()
        if procedure.current() ~= "mode_select" then return end
        local ok, message = pcall(function()
            sync_available = register_sync()
            archive.prepare(current_scope(), function()
                if procedure.current() ~= "mode_select" then return end
                show_local_status(archive.status(jass.GetPlayerId(jass.GetLocalPlayer())))
                local kk = JiuDou.platform.kk
                if kk then
                    local ready, err = pcall(kk.init)
                    if not ready then print("JD_KK init " .. tostring(err)) end
                end
                dialog.show_root(on_selection)
            end)
        end)
        if not ok then
            print("模式选择启动失败：" .. tostring(message))
            match.abort("模式选择失败，本局中止")
        end
    end

    if timer_service ~= nil and type(timer_service.after) == "function" then
        timer_service.after(0.10, start_mode_selection, current_scope())
    else
        local startup_timer = jass.CreateTimer()
        jass.TimerStart(startup_timer, 0.10, false, function()
            jass.DestroyTimer(startup_timer)
            start_mode_selection()
        end)
    end
    return true
end

JiuDou = JiuDou or {}
JiuDou.gameplay = JiuDou.gameplay or {}
JiuDou.gameplay.runMode = JiuDou.gameplay.runMode or {}
JiuDou.gameplay.runMode.main = M
