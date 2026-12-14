--- 顶部首领、左上目标与九域抽屉。只读本地视图状态及已同步的数据，定位不发送同步消息。
local jass = J.Common
local monsters = JiuDou.module("gameplay.monster.config")
local blessings = JiuDou.module("gameplay.domain.blessings")
local adventure = JiuDou.module("gameplay.adventure.main")
local field = JiuDou.module("gameplay.adventure.field")
local match = JiuDou.module("gameplay.runMode.match")
local cards = JiuDou.module("gameplay.rogue.state")
local evolution = JiuDou.module("gameplay.evolution.main")
local module = {}
local view
local KIT = "jiudou_rogue_reward:domain_"
local BACKGROUND = "UI\\JiuDou\\row.blp"
local OPENING_SECONDS = 30
local ROUTES = {
    {key = "thunder", label = "普攻连锁", color = "|cfff6d48b"},
    {key = "ice", label = "技能减速", color = "|cff83e4e7"},
}

local function current_region(player)
    local x, y = jass.GetUnitX(player.hero), jass.GetUnitY(player.hero)
    for id, block in ipairs(monsters.BLOCKS) do
        local r = block.region
        if x >= r.minX and x <= r.maxX and y >= r.minY and y <= r.maxY then return id end
    end
    -- 桥和入口可能在两个区块之间，保持上一个有效区，避免提示跳回出生地。
    return view.current or player.spawn or 1
end

local function ping(region, unit)
    local x, y = region.x, region.y
    if field.alive(unit) then x, y = jass.GetUnitX(unit), jass.GetUnitY(unit) end
    jass.PingMinimap(x, y, 4)
end

--- 只读本地追踪。优先当前守护者、其次该区最近的存活精英，最后才指向可达入口。
---@param player DomainPlayer
---@param region DomainRegion
function module.ping_region(player, region)
    local target = region.guardian
    if not target and not region.captured then
        local x, y = jass.GetUnitX(player.hero), jass.GetUnitY(player.hero)
        local best, slot = math.huge, math.huge
        for id, unit in pairs(region.elites) do
            if field.alive(unit) then
                local dx, dy = jass.GetUnitX(unit) - x, jass.GetUnitY(unit) - y
                local distance = dx * dx + dy * dy
                if distance < best or (distance == best and id < slot) then
                    best, slot, target = distance, id, unit
                end
            end
        end
    end
    ping(region, target)
end

--- 按九宫格相邻距离、已有进度和区域编号给出可重复的推荐。守护者已现身时优先收尾。
local function recommend(origin)
    local best, bestScore
    for id, region in ipairs(view.state.regions) do
        if id ~= origin and not region.captured then
            local distance = math.abs((id - 1) % 3 - (origin - 1) % 3)
                + math.abs(math.floor((id - 1) / 3) - math.floor((origin - 1) / 3))
            local score = (region.guardian and 1000 or 0) - distance * 200 + region.progress
            if region.key == "thunder" or region.key == "ice" then score = score + 0.5 end
            if not best or score > bestScore then best, bestScore = region, score end
        end
    end
    return best
end

local function time_left(seconds)
    local value = math.max(0, math.ceil(seconds))
    return string.format("%02d:%02d", math.floor(value / 60), value % 60)
end

local function button(parent, name, x, y, w, h, click)
    local item = UIButton(KIT .. name, parent, {_hasBorder = false, _hasMark = false})
        :size(w, h):relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, x, -y)
        :texture(w < 0.110 and "UI\\JiuDou\\chip.blp" or BACKGROUND):fontSize(10)
    item:onEvent(eventKind.uiLeftClick, function()
        if view and view.state.localPlayer then
            view.hideAt = view.state.seconds + 12
            click()
        end
    end)
    return item
end

local function label(parent, name, y)
    return UIText(KIT .. name, parent):size(0.208, 0.018)
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0.007, -y):fontSize(9)
end

local function status(region)
    if region.guardian then return region.challenge and "挑战中" or "守护者" end
    if region.captured then return "|cff99e5b1已占领|r" end
    return "|cff83e4e7" .. region.progress .. "/" .. view.state.goal .. "|r"
end

local function selected()
    return view.state.regions[view.tracked or view.current]
end

local function active_name(player, index)
    local region = view.state.regions[player.slots[index]]
    return region and blessings.info[region.key].name or "空"
end

local function action_text(player, region)
    if not region.captured then
        return region.guardian and "击败守护者，全队解锁祝福" or "普通 +1  精英 +10  满100召唤守护者"
    end
    if view.state.seconds < player.combatUntil and
        (not player.active[region.key] or region.key == "forge" or region.key == "chaos") then
        return "脱战 " .. math.ceil(player.combatUntil - view.state.seconds) .. " 秒后可操作"
    end
    if not player.active[region.key] then return "点击下方要替换的祝福" end
    if region.key == "chaos" then
        if region.guardian then return "挑战进行中，点击混沌区定位" end
        return region.challenge and "本局挑战已完成" or "发起混沌挑战 · 全队仅一次"
    elseif region.key == "forge" then
        if player.canForge then return "重铸英雄第一格装备 · 本局仅一次" end
        return player.forgeEarned and "本局已重铸" or "再击杀一名精英，开启重铸"
    elseif region.key == "wisdom" and player.wisdomUsed then return "本局智慧奖励已领取"
    elseif region.key == "life" and (player.shieldReady or 0) > view.state.seconds then
        return "生命护盾冷却 " .. time_left(player.shieldReady - view.state.seconds)
    end
    return "已生效 · 选择其他已占领区域可替换"
end

local function update_grid(player, region)
    for id, zone in ipairs(view.state.regions) do
        local color = id == region.id and "|cfff6d48b" or (id == view.current and "|cff83e4e7" or "|cfff5eedb")
        view.grid[id]:texture(id == region.id and "UI\\JiuDou\\active.blp" or "UI\\JiuDou\\chip.blp")
        view.grid[id]:text(color .. (id == region.id and "› " or "") .. id .. " " .. blessings.info[zone.key].name .. "|r|n" .. status(zone))
    end
    view.description:text("|cffe4eae5" .. blessings.info[region.key].description .. "|r")
    local can_apply = view.state.seconds >= player.combatUntil and player.active[region.key] and ((region.key == "chaos" and not region.challenge)
        or (region.key == "forge" and player.canForge))
    view.action:texture(can_apply and "UI\\JiuDou\\row-on.blp" or X_UI_NIL)
    view.action:text((can_apply and "|cfff6d48b" or "|cffd5dee8") .. action_text(player, region) .. "|r")
    for index = 1, 2 do
        local verb = region.captured and not player.active[region.key] and "替换 " or "祝福" .. index .. "  "
        view.slots[index]:text(verb .. active_name(player, index))
    end
end

local function busy(player)
    local data = cards.get_by_hero(player.hero)
    return (data and data.currentOffer ~= nil) or evolution.pending(player.id)
end

--- 路线按钮、九宫格和原生 -dN 共用同一局部追踪，不改写占领、出生和祝福分配。
---@param player DomainPlayer 本地玩家
---@param region DomainRegion 要追踪的区域
function module.track_region(player, region)
    module.ping_region(player, region)
    if not view or not view.ready or view.state.localPlayer ~= player then return end
    view.tracked = region.id
    view.wasCaptured = region.captured
    module.update(view.summary)
end

local function ping_boss(id)
    ping(view.state.regions[id], adventure.get_boss(id))
end

--- 第一行固定当前或手动选中的区，第二行可以点选另一条路线。
local function follow_goal()
    if view.goalKind == "route" then
        module.track_region(view.state.localPlayer, view.state.regions[view.nextId])
    elseif view.goalKind == "quest" then
        local x, y = adventure.get_quest_target()
        if x and y then
            jass.PingMinimap(x, y, 4)
        elseif JiuDou.gameplay.runMode.workshop then
            JiuDou.gameplay.runMode.workshop.open(3)
        end
    elseif view.goalKind == "boss" then
        ping_boss(view.nextId)
    elseif view.goalKind == "area" then
        module.ping_region(view.state.localPlayer, selected())
    end
end

local function goal_text(player, region, summary)
    local state = view.state
    if not field.alive(player.hero) then
        local deadline = match.respawn_at(player.id)
        if deadline then return "阵亡 · " .. time_left(deadline - state.seconds) .. " 后回出生区复活" end
        return match.is_spectating(player.id) and "复活已用尽 · 正在观战" or "英雄阵亡"
    end
    local finalId = #state.regions
    local finalDue = finalId * monsters.SETTINGS.bossSpawnIntervalSeconds
    if state.seconds >= finalDue - 20 and not summary.killed[finalId] then
        return "决战 9区 · 半血击破两枚封印", "boss", finalId
    end
    if state.seconds >= finalDue - monsters.SETTINGS.bossSpawnIntervalSeconds and summary.kills < finalId then
        local missed = {}
        for id = 1, finalId - 1 do
            if not summary.killed[id] then missed[#missed + 1] = id end
        end
        if #missed > 0 then return "补杀 " .. table.concat(missed, "、") .. "区", "boss", missed[1] end
        return "前往 9 区准备决战", "boss", finalId
    end
    if player.showUntil and state.seconds < player.showUntil then
        local info = blessings.info[state.regions[player.lastBlessing].key]
        return "|cff99e5b1" .. info.name .. "生效|r  " .. info.description
    end
    if region.guardian then
        return region.challenge and "击败混沌守护者 · 全队精英必掉" or "击败守护者 · 全队解锁" .. blessings.info[region.key].name,
            "area"
    end
    local untilWolf = monsters.SETTINGS.bossSpawnIntervalSeconds - state.seconds
    if not summary.killed[1] and math.abs(untilWolf) <= 20 then
        return "1区狼王  ·  横移躲冲锋", "boss", 1
    end
    if state.objective and state.objective ~= "" then return state.objective, "quest" end
    if #player.slots == 1 and untilWolf > 0 and not summary.killed[1] and not view.tracked then
        -- 夺得第一次祝福后给出实战用法和可点击的下一个目标，不强制转场。
        local key = state.regions[player.slots[1]].key
        local advice = key == "thunder" and "连续普攻放电" or (key == "ice" and "聚怪施法减速" or "准备躲开冲锋")
        return advice .. "  ·  去1区迎战狼王", "boss", 1
    end
    local nextRegion = recommend(view.current)
    if nextRegion and nextRegion.id == region.id then nextRegion = recommend(region.id) end
    if nextRegion then
        local info = blessings.info[nextRegion.key]
        if nextRegion.guardian then return "去" .. nextRegion.id .. "区击败守护者 · 得" .. info.name, "route", nextRegion.id end
        local prefix = region.captured and "下一站  " or "精英+10  ·  "
        return prefix .. nextRegion.id .. "区" .. info.name .. " · " .. info.benefit, "route", nextRegion.id
    end
    if not region.captured then return "精英+10  ·  满100挑战守护者", "area" end
    return "九域已占领 · 点击追踪首领", "boss", view.bossId
end

--- 只在开局借用目标行，其他英雄仍显示附近的推荐区。按钮按本局随机分配查找真实位置。
local function update_opening(player, region)
    local state = view.state
    local visible = player.houyi and state.seconds < OPENING_SECONDS and #player.slots == 0
        and not region.guardian and state.objective == "" and field.alive(player.hero)
    view.goal:show(not visible)
    for _, route in ipairs(ROUTES) do
        local option = view.opening[route.key]
        option.button:show(visible)
        if visible then
            local prefix = view.tracked == option.region.id and "追" or ""
            local text = prefix .. option.region.id .. "区" .. blessings.info[route.key].name
            option.button:texture(view.tracked == option.region.id and "UI\\JiuDou\\row-on.blp" or BACKGROUND)
            option.button:text(route.color .. text .. "|r " .. route.label)
        end
    end
end

local function close_drawer()
    UIKit("jiudou_combat"):release_drawer(view)
    view.drawer:show(false)
    view.toggle:texture("UI\\JiuDou\\chip.blp"):text("|cfff6d48b九域|r")
end

---@param summary PveMatchSummary 对局时间与首领进度
function module.update(summary)
    if not view or not view.ready or not view.state.localPlayer then return end
    local state = view.state
    local player = state.localPlayer
    view.summary = summary
    view.current = current_region(player)
    local region = selected()
    if view.tracked and region.captured and not view.wasCaptured then
        view.tracked = nil
        region = selected()
    end
    local id = 1
    while id < 9 and summary.killed[id] do id = id + 1 end
    view.bossId = id
    local interval = monsters.SETTINGS.bossSpawnIntervalSeconds
    local remaining = id * interval - state.seconds
    local location = id == 1 and "1区狼王" or "第" .. id .. "区"
    local boss = remaining > 0 and (location .. " " .. time_left(remaining))
        or ((remaining <= -interval and "漏杀 " or "追击 ") .. id .. "区")
    if summary.kills == 9 then boss = "全数击败" end
    view.boss:text(string.format("|cfff6d48b首领 %d/9|r    |cffb3c8c1%s|r    %s", summary.kills,
        time_left((summary.limit or 1800) - state.seconds), boss))
    local info = blessings.info[region.key]
    local prefix = view.tracked and "追" or ""
    local reward = region.guardian and "定位" or info.benefit
    view.tracker:text(string.format("|cfff6d48b%s%d区%s|r  %s  %s", prefix, region.id, info.name, status(region), reward))
    local goal, kind, nextId = goal_text(player, region, summary)
    view.goalKind, view.nextId = kind, nextId
    local urgent = not field.alive(player.hero) or kind == "boss" and remaining <= 20
    if kind == "quest" then goal = "限时  ·  " .. goal end
    local tint = urgent and "|cffffad72" or (kind == "quest" and "|cff83e4e7" or "|cffe4eae5")
    local size = 10
    while size > 8 and vistring.width(goal, size) > 0.173 do size = size - 1 end
    view.goal:fontSize(size):text(tint .. goal .. "|r")
    update_opening(player, region)
    if view.drawer:isShow() then
        if busy(player) or not field.alive(player.hero) or state.seconds >= view.hideAt or player.revision ~= view.openRevision then
            close_drawer()
        else
            update_grid(player, region)
        end
    end
    view.hint:show(state.seconds < 12 and not view.drawer:isShow() and field.alive(player.hero)
        and not region.guardian and #player.slots == 0 and state.objective == "")
end

local function build(state, request)
    local root = UIBackdrop(KIT .. "root", UIGame)
    view = {state = state, root = root, grid = {}, slots = {}, hideAt = 0}
    local combat = UIKit("jiudou_combat")
    root:texture(X_UI_NIL):size(0.196, 0.051):relation(UI_ALIGN_LEFT_TOP, UIGame, UI_ALIGN_LEFT_TOP, 0.006, -0.079)
    -- 左上追踪栏与战印抽屉边缘重叠。单独分组，不联动隐藏首领条或九域快捷键。
    local track = UIBackdrop(KIT .. "track", root):texture("UI\\JiuDou\\track.blp")
        :size(0.196, 0.051):relation(UI_ALIGN_LEFT_TOP, root, UI_ALIGN_LEFT_TOP, 0, 0):show(true)
    view.track = track
    local bar = UIBackdrop(KIT .. "bossBar", root):adaptive(true):size(0.184, 0.022)
        :relation(UI_ALIGN_TOP, UIGame, UI_ALIGN_TOP, 0, -0.050):texture(BACKGROUND):alpha(215)
    view.boss = button(bar, "boss", 0, 0, 0.184, 0.022, function() ping_boss(view.bossId) end):texture(X_UI_NIL)
    combat:bind_boss_bar(bar)
    view.tracker = button(track, "tracker", 0.005, 0.003, 0.186, 0.021, function()
        module.ping_region(state.localPlayer, selected())
    end):texture(X_UI_NIL):fontSize(10)
    view.toggle = button(root, "toggle", 0, 0, 0.045, 0.021, function()
        if busy(state.localPlayer) or not field.alive(state.localPlayer.hero) then return end
        if view.drawer:isShow() then
            close_drawer()
        else
            combat:open_drawer(view, close_drawer)
            view.openRevision = state.localPlayer.revision
            view.drawer:show(true)
            view.toggle:texture("UI\\JiuDou\\active.blp"):text("|cff83e4e7收起|r")
        end
        module.update(view.summary)
    end):text("|cfff6d48b九域|r")
    combat:shortcut(view.toggle, "domain")
    view.goal = button(track, "objective", 0.005, 0.025, 0.186, 0.022, follow_goal)
    -- 统一创建两枚按钮，避免不同英雄或观战视角改变框架分配顺序。
    view.opening = {}
    for index, option in ipairs(ROUTES) do
        local route = {}
        for _, region in ipairs(state.regions) do
            if region.key == option.key then route.region = region break end
        end
        route.button = button(track, option.key, 0.005 + (index - 1) * 0.095, 0.025, 0.091, 0.022, function()
            module.track_region(state.localPlayer, route.region)
        end):texture(BACKGROUND):fontSize(9):show(false)
        view.opening[option.key] = route
    end
    local drawer = UIBackdrop(KIT .. "drawer", root):texture("UI\\JiuDou\\body.blp"):size(0.222, 0.204)
        :relation(UI_ALIGN_LEFT_BOTTOM, UIGame, UI_ALIGN_LEFT_BOTTOM, 0.057, 0.191):show(false)
    view.hint = UIBackdrop(KIT .. "hint", track):size(0.196, 0.021)
        :relation(UI_ALIGN_LEFT_TOP, root, UI_ALIGN_LEFT_BOTTOM, 0, -0.002):texture(BACKGROUND)
    local bonus = state.soloOpening and "  ·  50 补给" or ""
    label(view.hint, "hintText", 0.001):size(0.182, 0.018):fontSize(8)
        :text("|cffb3c8c1点区域找精英 +10" .. bonus .. "  ·  100 守护者|r")
    view.drawer = drawer
    button(drawer, "follow", 0.005, 0.004, 0.212, 0.020, function()
        view.tracked = nil
        module.update(view.summary)
        module.ping_region(state.localPlayer, selected())
    end):texture(X_UI_NIL):text("|cff83e4e7定位当前区域|r")
    for id = 1, 9 do
        local x, y = (id - 1) % 3, math.floor((id - 1) / 3)
        view.grid[id] = button(drawer, "grid" .. id, 0.005 + 0.072 * x, 0.027 + 0.034 * y, 0.068, 0.031,
            function() module.track_region(state.localPlayer, state.regions[id]) end)
    end
    view.description = label(drawer, "description", 0.129)
    view.action = button(drawer, "action", 0.005, 0.147, 0.212, 0.022, function()
        local region = selected()
        if region.captured and (region.key == "chaos" or region.key == "forge") then request(0, region.id) end
    end)
    for index = 1, 2 do
        view.slots[index] = button(drawer, "slot" .. index, 0.005 + 0.108 * (index - 1), 0.172, 0.104, 0.026,
            function()
                local region = selected()
                if region.captured and not state.localPlayer.active[region.key] then request(index, region.id) end
            end)
    end
    root:show(state.localPlayer ~= nil)
    view.ready = true
    module.update({kills = 0, killed = {}})
end

---@param state DomainSession
---@param request fun(index:integer,block:integer)
function module.start(state, request)
    if not UIBackdrop or not UIButton or not UIText then return end
    local ok, message = pcall(build, state, request)
    if not ok then
        print("九域面板初始化失败：" .. tostring(message))
        module.stop()
    end
    return ok
end

function module.cover_tracker(covered)
    if view and view.track then view.track:show(not covered) end
end

function module.drawer_open()
    return view and view.drawer and view.drawer:isShow() or false
end

function module.stop()
    if view then
        local combat = UIKit("jiudou_combat")
        combat:release_drawer(view)
        combat:bind_boss_bar(nil)
        class.destroy(view.root)
    end
    view = nil
end

JiuDou.publish("gameplay.domain.panel", module)
return module
