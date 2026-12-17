-- 根目录执行 Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_match.lua
-- 使用实际流程、生命周期、选将和对局模块。模拟 JASS 事件，不能代替双机和屏幕实测。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function load_module(path) return dofile(root .. path .. ".lua") end
local function noop() end
local function identity(x) return x end
local function yes() return true end
local users, local_id, dead, leaver = {[0] = true}, 0
local leave_trigger, sync_trigger, sender, input, outgoing, timer, archive_trigger
local revived, cameras, dialogs, pauses, occupied, created = 0, {}, {}, 0, 0, 0
local function destroy(handle)
    assert(not handle.destroyed, "重复销毁")
    handle.destroyed = true
end

local j = {
    Player = identity, GetPlayerId = identity, PLAYER_SLOT_STATE_PLAYING = 1, MAP_CONTROL_USER = 1,
    GetLocalPlayer = function() return local_id end, GetPlayerController = function() return 1 end,
    GetPlayerSlotState = function(id) return users[id] and 1 or 0 end,
    CreateTrigger = function() return {} end, DestroyTrigger = destroy,
    TriggerAddAction = function(t, fn) t.fire = fn end,
    EVENT_PLAYER_LEAVE = "leave", EVENT_UNIT_DEATH = "death",
    TriggerRegisterPlayerEvent = function(t, id, event)
        assert(event == "leave")
        leave_trigger = t
    end,
    TriggerRegisterUnitEvent = function(t, u, event)
        assert(event == "death")
        u.trigger = t
    end,
    GetDyingUnit = function() return dead end, GetTriggerPlayer = function() return leaver end,
    GetHeroLevel = function(hero) return hero.level end, GetWidgetLife = function(u) return u.life end,
    KillUnit = function(u)
        u.life, dead = 0, u
        if u.trigger and not u.trigger.destroyed then u.trigger.fire() end
    end,
    ReviveHero = function(u, x, y)
        assert(x == u.spawnX and y == u.spawnY)
        if u.failed then return false end
        revived = revived + 1
        u.x, u.y, u.life = x, y, 500
        return true
    end,
    GetUnitX = function(u) return u.x end, GetUnitY = function(u) return u.y end,
    SetCameraPosition = function(x, y) cameras[#cameras + 1] = {x, y} end,
    ClearSelection = noop, SelectUnit = function(u) assert(u.id == local_id) end,
    DisplayTimedTextToPlayer = noop, ClearTextMessages = noop,
    DialogCreate = function() return {} end, DialogDestroy = destroy,
    DialogSetMessage = function(d, text) d.text = text end,
    DialogAddQuitButton = function(d, score, caption)
        assert(not score and caption == "退出游戏")
        d.quit = true
    end,
    DialogDisplay = function(id, d, visible)
        assert(users[id] and d.quit and visible and not dialogs[id])
        local lines = 0
        local plain = d.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        for line in plain:gmatch("[^|]+") do
            if lines > 0 then line = line:sub(2) end
            local width = 0
            for _, code in utf8.codes(line) do width = width + (code < 128 and 1 or 2) end
            assert(width <= 30, "4:3 弹窗行过长 " .. line)
            lines = lines + 1
        end
        assert(lines <= 10)
        dialogs[id] = d
    end,
    PauseGame = function(on) assert(on) pauses = pauses + 1 end,
    CreateTimer = function() return {} end, PauseTimer = noop, DestroyTimer = destroy,
    TimerStart = function(t, _, _, callback) t.fire = callback timer = t end,
    CreateUnit = function(id) created = created + 1 return {id = id} end,
}
J = {Common = j}
for _, path in ipairs({"00_namespace", "10_log", "20_event_bus", "30_resource", "40_random", "50_fsm",
    "60_procedure", "70_timer", "85_lifecycle", "99_bootstrap"}) do
    load_module("core/" .. path)
end
local core, publish = JiuDou.core, JiuDou.publish
local proc = core.procedure
core.log.error = function(fmt, ...) error(string.format(fmt, ...)) end
publish("platform.sync", {
    is_available = yes,
    register_sync_data = function(t, prefix)
        if prefix == "JD_PVE_Progress1" then archive_trigger = t else sync_trigger = t end
        return true
    end,
    get_sync_player = function() return sender end, get_sync_data = function() return input end,
    send_sync_data = function(_, data) outgoing = data return true end,
})
local choose_mode
publish("gameplay.runMode.main", {start = noop})
publish("gameplay.runMode.dialog", {close = noop, show_root = function(fn) choose_mode = fn end})
publish("gameplay.hero.stats", {refresh = function(u) assert(u.life > 0 and u.level == 25 and u.item) end})
publish("gameplay.rogue.ui.popup", {hide = noop})
publish("gameplay.domain.main", {result = function()
    return {count = occupied, route = "1→9→2→8→3→7→4→6→5", blessings = "雷霆、暗影、寒冰"}
end})
publish("gameplay.evolution.main", {describe = function(id)
    return id == 0 and "穿云追日 / 九日凌空" or "分身 / 觉醒"
end})
load_module("gameplay/adventure/catalog")
local powers = load_module("gameplay/adventure/powers")
publish("gameplay.adventure.main", {result = function()
    return powers.result({powers = {1, 2, 3}, relics = {1, 2}})
end})
local config = load_module("gameplay/runMode/config")
local selection = assert(config.decode("PVE|1|1"))
assert(not config.decode("PVE|1|1.5"))
assert(config.decode("TRAINING|" .. config.MODE_ID.TRAINING_SOLO .. "|0").level == nil)
local match = load_module("gameplay/runMode/match")
assert(JiuDou.bootstrap.start())

local function leave(id)
    assert(not leave_trigger.destroyed and users[id])
    leaver, users[id] = id, nil
    leave_trigger.fire()
end

local function reset(count, local_player)
    users, local_id, occupied = {[0] = true}, local_player or 0, 0
    if count == 2 then users[1] = true end
    if proc.current() ~= "mode_select" then assert(proc.change("mode_select")) end
    for _, dialog in pairs(dialogs) do assert(dialog.destroyed) end
    cameras, dialogs, pauses = {}, {}, 0
end

local function start(count, local_player)
    reset(count, local_player)
    assert(proc.change("hero_select", selection))
    core.lifecycle.begin("regression")
    assert(proc.change("prepare", {selection = selection}))
    local roster = {}
    for id = 0, count - 1 do
        local x, y = id * 250 + 15, 19
        roster[id + 1] = {
            unit = {life = 500, id = id, level = 25, item = true, x = x, y = y, spawnX = x, spawnY = y},
            hero = {name = id == 0 and "后羿" or "孙悟空"}, positionX = x, positionY = y, playerId = id,
        }
    end
    assert(match.start(selection, roster, 328732114))
    assert(proc.change("running"))
    assert(#cameras == 1 and cameras[1][1] == roster[local_id + 1].positionX)
    return roster[1].unit, roster[2] and roster[2].unit
end

local function check(reason)
    local data = match.summary()
    assert(match.is_finished() and data.reason:find(reason) and pauses == 1)
    assert(proc.current() == "result" and not core.lifecycle.is_active() and leave_trigger.destroyed)
    for id in pairs(users) do
        assert(dialogs[id] and dialogs[id].text:find(reason) and not dialogs[id].destroyed)
    end
    local elapsed, before = data.elapsed, revived
    -- 模拟仍在到达的 30 秒调度回调，结算后不得再改变时间、计数或复活英雄。
    for tick = 7201, 7320 do
        match.tick(tick, tick / 4)
        assert(not match.boss_killed(1, 0))
    end
    match.abort("重复结算")
    assert(data.elapsed == elapsed and revived == before and pauses == 1 and data.reason:find(reason))
    return data
end

local function exhaust(hero)
    local before = revived
    dead = {} -- 分身的死亡回调
    hero.trigger.fire()
    assert(not match.respawn_at(hero.id))
    j.KillUnit(hero)
    j.KillUnit(hero)
    assert(match.respawn_at(hero.id) == 10 and not match.is_spectating(hero.id))
    match.tick(39, 9.75)
    assert(not match.is_finished() and revived == before)
    match.tick(40, 10)
    assert(revived == before + 1 and hero.life == 500 and not match.respawn_at(hero.id))
    j.KillUnit(hero)
    match.tick(40, 20)
    assert(revived == before + 1 and match.summary().elapsed == 10)
    match.tick(80, 20)
    assert(revived == before + 2)
    j.KillUnit(hero)
    assert(match.is_spectating(hero.id) and not match.respawn_at(hero.id))
end

local hero = start(1)
match.tick(7199, 1799.75)
assert(not match.is_finished())
j.KillUnit(hero)
match.tick(7200, 1800)
assert(check("时间耗尽").players[0].deaths == 1 and hero.trigger.destroyed)
assert(not dialogs[0].text:find("◆"))
hero = start(1)
exhaust(hero)
match.tick(7200, 1800)
assert(check("全队阵亡").players[0].deaths == 3)
hero = start(1)
hero.failed = true
j.KillUnit(hero)
match.tick(40, 10)
check("复活失败")

-- 沙盒复现：零占领、满能力、双遗物与羁绊。同一帧胜利优先于团灭与超时。
hero = start(1)
assert(not match.boss_killed(0) and not match.boss_killed(2.1) and not match.boss_killed(10))
assert(match.boss_killed(9, 0) and not match.boss_killed(9, 0))
exhaust(hero)
for id = 1, 8 do assert(match.boss_killed(id, 0)) end
match.tick(7200, 1800)
assert(check("天灾尽灭").kills == 9 and dialogs[0].text:find("占领 0/9"))
assert(dialogs[0].text:find("|cffffd271◆  天灾尽灭，挑战胜利  ◆|r", 1, true))
assert(dialogs[0].text:find("|n能力 狼影追猎、熔岩烙印|n     胜利战旗|n遗物 雷霆核心、双生魔镜|n羁绊 二次闪电"))

-- 模拟带高品质强化的完整战报、弹窗前的胜利装饰与近距离首领震感。
publish("gameplay.breakthrough.main", {result = function()
    return {count = 5, sacrifices = 3, last = "雷霆共鸣"}
end})
local banner, noise, camera_x = nil, 0, 0
local function frame()
    local f = {}
    function f:relation() return self end
    function f:size() return self end
    function f:fontSize() return self end
    function f:texture(value) self.skin = value return self end
    function f:show(v) self.visible = v return self end
    function f:text(t) self.content = t return self end
    return f
end
class = {destroy = destroy}
UIBackdrop = function()
    assert((not banner or banner.destroyed) and pauses == 0)
    banner = frame()
    return banner
end
UIText = function(_, root)
    assert(root == banner)
    local label = frame()
    root[#root + 1] = label
    return label
end
j.CameraSetTargetNoise = function(value) noise = value end
j.GetCameraTargetPositionX = function() return camera_x end
j.GetCameraTargetPositionY = function() return 0 end
-- 同一组事件分别以两名本地玩家重放。只有本地镜头不同，结算快照与文本均一致。
local function replay(local_player)
    local host, ally = start(2, local_player)
    local function impact(x) core.events.emit("pve.monster_death", {kind = "boss", x = x, y = 0}) end
    camera_x = 2000
    impact(0)
    assert(noise == 0)
    timer.fire()
    impact(2000)
    assert(noise == 0)
    timer.fire()
    camera_x = 0
    impact(100)
    assert(noise > 0 and noise <= 2 and #cameras == 1)
    timer.fire()
    assert(noise == 0)
    occupied = 9
    exhaust(host)
    match.tick(81, 20.25)
    assert(not match.is_finished() and cameras[#cameras][1] == ally.x)
    local count = #cameras
    j.KillUnit(ally)
    match.tick(82, 20.5)
    assert(not match.is_finished() and #cameras == count)
    match.tick(121, 30.25)
    assert(#cameras == count + 1 and not match.respawn_at(1))
    impact(150)
    assert(noise == (local_player == 0 and 0 or 1.5))
    for id = 1, 9 do assert(match.boss_killed(id, 1)) end
    match.tick(6650, 1662.5)
    local result = check("挑战胜利")
    assert(noise == 0 and timer.destroyed and banner.visible)
    assert(banner.skin == "UI\\JiuDou\\notice.blp")
    assert(banner[1].content:find("凯 旋") and select(2, banner[2].content:gsub("◆", "")) == 9)
    assert(dialogs[0].text:find("突破 5次  祭献 3次  雷霆共鸣"))
    assert(dialogs[0].text:find("胜利战旗  羁绊 二次闪电"))
    assert(result.players[0].deaths == 3 and result.players[1].deaths == 1)
    assert(dialogs[0].text:find("27:42") and dialogs[0].text:find("路线 1→9→2→8→3→7→4→6→5"))
    assert(dialogs[1].text:find("占领 9/9") and dialogs[1].text:find("孙悟空"))
    return dialogs[0].text .. dialogs[1].text
end
assert(replay(0) == replay(1))
UIBackdrop, UIText, class = nil, nil, nil

local host, ally = start(2)
assert(banner.destroyed)
exhaust(host)
j.KillUnit(ally)
leave(1)
match.tick(81, 20.25)
assert(check("全队阵亡").players[1].left and not dialogs[1])
host, ally = start(2)
leave(1)
assert(ally.life == 0 and not match.respawn_at(1))
match.tick(1, 0.25)
assert(not match.is_finished())
match.abort("战斗准备失败，本局中止")
assert(check("战斗准备失败").players[1].deaths == 0)
start(1)
local long_name = string.rep("中", 18) .. "English"
match.abort(long_name)
assert(dialogs[0].text:find(string.rep("中", 14) .. "…") and match.summary().reason == long_name)
start(2, 1)
leave(0)
assert(check("房主离开").players[0].left and not dialogs[0])

-- 真实模式选择与选将。模式只接受房主的同步消息，预热回调晚到时不可重入。
UIKit = function() return setmetatable({show = yes}, {__index = function() return noop end}) end
japi = {AssetsImage = identity}
for _, name in ipairs({"regions", "units", "abilities", "roguelike"}) do
    dofile("Build/projects/JiuDou/scripts/globals/config/" .. name .. ".lua")
end
for _, name in ipairs({"config", "hero_pool", "ability_catalog"}) do
    load_module("gameplay/selectHero/data/" .. name)
end
local pick = load_module("gameplay/selectHero/main")
local function receive(id, message)
    sender, input = id, message
    assert(not sync_trigger.destroyed)
    sync_trigger.fire()
end

local preload
load_module("gameplay/adventure/catalog")
load_module("gameplay/meta/cultivation")
load_module("gameplay/meta/heroes")
load_module("gameplay/meta/achievements")
load_module("platform/archive_schema")
load_module("platform/archive_codec")
load_module("platform/kk_adapter")
load_module("platform/eligibility")
load_module("platform/settlement")
local archive = load_module("platform/archive")
-- 完整结算顺序：主线通关后，战斗作用域销毁和暂停之前，每个通关账号只提交一次。
reset(1)
local submissions, progress, awarded = 0, "", 0
JiuDou.runtime.japi = {
    RequestExtraBooleanData = function(code, id, key, value)
        if code == 4 then
            if key=="JT1ACH" then
                assert(id==0 and match.phase()=="MAIN_CLEARED" and pauses==0)
                assert(JiuDou.gameplay.meta.achievements.has(JiuDou.platform.archive_codec.decode_achievements(value),1))
                return true
            end
            if key=="JT1ACC" then
                assert(id==0 and match.phase()=="MAIN_CLEARED" and pauses==0)
                assert(JiuDou.platform.archive_codec.decode_account(value).xp==60)
                awarded=awarded+1
                return true
            end
            assert(id == 0 and key == "JT1PVE" and value == "1")
            assert(proc.current() == "running" and core.lifecycle.is_active() and pauses == 0)
            assert(match.phase()=="MAIN_CLEARED" and not match.is_finished())
            submissions, progress = submissions + 1, value
        end
        return true
    end,
    RequestExtraIntegerData = function(code) return code==11 and 1700000000 or 0 end,
    RequestExtraStringData = function() return progress end,
}
archive.prepare(proc.scope(), noop)
assert(archive.limit() == 1 and not archive.select(2) and archive.select(1))
local cleared=0
local token=core.events.on("pve.main_cleared",function(data)
    cleared=cleared+1
    assert(data.players[0].receipt.progressSubmitted and match.phase()=="MAIN_CLEARED")
    match.abort("重入")
    assert(not match.boss_killed(9,0))
end)
start(1)
assert(match.phase()=="RUNNING")
for id=1,9 do assert(match.boss_killed(id, 0)) end
match.tick(6720, 1680)
match.abort("重复结算")
core.events.off(token)
assert(cleared==1 and match.phase()=="RESULT")
assert(awarded == 1 and dialogs[0].text:find("修行经验",1,true))
assert(submissions == 1 and pauses == 1 and match.summary().outcome == "WIN")
assert(dialogs[0].text:find("进度已提交") and match.summary().stage == 1)
JiuDou.runtime.japi = {}
local function receive_progress()
    local progress = archive_trigger
    timer.fire()
    local data = outgoing
    assert(data == "offline,0=x,1=x")
    for id = 0, 1 do
        sender, input = id, data
        progress.fire()
    end
end
publish("gameplay.rogue.main", {preload = function(callback) preload = callback return true end})
load_module("gameplay/runMode/main")
reset(2)
timer.fire()
receive_progress()
choose_mode(selection)
assert(outgoing == "PVE|1|1" and proc.current() == "mode_select")
receive(1, outgoing)
assert(proc.current() == "mode_select")
receive(0, outgoing)
assert(proc.current() == "hero_select" and sync_trigger.destroyed)
leave(0)
preload()
check("房主离开")
-- 选将已完成但准备帧未启动，此时中止必须销毁分帧计时器及生命周期。
load_module("gameplay/runMode/main")
reset(2)
timer.fire()
receive_progress()
choose_mode(selection)
receive(0, outgoing)
local original_start = pick.start
pick.start = function(mode, finish) finish(mode, {}, 15) return true end
preload()
pick.start = original_start
assert(proc.current() == "prepare" and core.lifecycle.is_active() and not timer.destroyed)
leave(0)
assert(timer.destroyed)
timer.fire()
check("房主离开")

publish("gameplay.runMode.main", {start = noop})

reset(2)
assert(proc.change("hero_select", selection))
assert(pick.start(selection, noop))
receive(0, outgoing)
leave(0)
check("房主离开")
assert(timer.destroyed and sync_trigger.destroyed)

-- 另一名玩家在房主确认后、自己确认前离开，FINAL 只创建留下的英雄。
reset(2)
assert(proc.change("hero_select", selection))
local finished
assert(pick.start(selection, function(_, heroes) finished = heroes end))
local session, raw = outgoing:match("INIT|(%d+)|0:(....)")
assert(session and raw)
receive(0, outgoing)
receive(0, "PICK|" .. session .. "|0|" .. raw)
assert(not finished)
leave(1)
assert(outgoing:match("^FINAL") and not finished)
receive(0, outgoing)
assert(finished and #finished == 1 and finished[1].playerId == 0 and created == 1)
assert(sync_trigger.destroyed and timer.destroyed)

-- 训练场有进化菜单但不能启动 PVE 时间线。正常切换阶段后准备计时器同样必须释放。
for _, name in ipairs({"combat.damage", "experience.main", "hero.ui.attributes", "hero.ui.attribute_tooltip",
    "combat.damage_numbers", "skill.tooltip", "skill.mobility", "training.main", "gold.monster_rewards", "hud.kill_counter"}) do
    publish("gameplay." .. name, {start = yes})
end
local training_started = false
JiuDou.gameplay.rogue.main.start = yes
JiuDou.gameplay.hero.stats.register_hero = yes
JiuDou.gameplay.evolution.main.start = function(mode, heroes, seed)
    assert(mode.category == "TRAINING" and heroes == finished and seed == 19)
    training_started = true
    return true
end
pick.start = function(mode, finish) finish(mode, finished, 19) return true end
load_module("gameplay/runMode/main")
reset(1)
timer.fire()
choose_mode(assert(config.decode("TRAINING|" .. config.MODE_ID.TRAINING_SOLO .. "|0")))
preload()
for i = 1, 30 do
    if timer.destroyed then break end
    timer.fire()
end
assert(training_started and timer.destroyed and proc.current() == "running")
assert(proc.context().data.hero_results == finished and proc.context().data.monster_seed == 19)
assert(not match.summary().seed and not match.is_finished())
print("Match OK: victory/timeout/wipe, quit, 4:3 text, revive, spectator, 2 local perspectives, selection, leave, cleanup")

-- 独立 GM 地图通过同一选将入口发放免费次数，点刷新仍走候选同步流程。
publish("gameplay.runMode.main", {start = noop})
local chat_trigger, chat, refresh_text, selection_ui
j.TriggerRegisterPlayerChatEvent = function(t, id)
    assert(id == 0)
    chat_trigger = t
end
j.GetEventPlayerChatString = function() return chat end
UIKit = function()
    return setmetatable({
        show = function(_, callbacks) selection_ui = callbacks return true end,
        set_refresh_text = function(_, text) refresh_text = text end,
    }, {__index = function() return noop end})
end
local gm_picker
dofile("tools/gm/inject.lua")(function(name)
    local file = assert(io.open(root .. "gameplay/" .. name .. ".lua", "rb"))
    local content = file:read("a")
    file:close()
    return content
end, function(name, content)
    if name == "selectHero/main" then gm_picker = assert(load(content, name))() end
end)
local archive_mode = "offline"
archive.snapshot = function() return archive_mode end
LK_DEBUG = true
local function send_chat(text, id)
    chat, leaver = text, id or 0
    assert(chat_trigger and not chat_trigger.destroyed)
    chat_trigger.fire()
end
for _, mode in ipairs({selection, assert(config.decode("TRAINING|1|0"))}) do
    reset(1)
    assert(proc.change("hero_select", mode) and gm_picker.start(mode, noop))
    assert(refresh_text == "免费刷新（1）")
    send_chat("-gm refresh", 1)
    send_chat("-gm refresh 99")
    archive_mode = "test"
    send_chat("-gm refresh")
    assert(refresh_text == "免费刷新（1）")
    archive_mode = "offline"
    outgoing = nil
    send_chat("-GM refresh")
    assert(refresh_text == "免费刷新（100）" and outgoing == nil)
    send_chat("-刷新英雄")
    assert(refresh_text == "免费刷新（199）")
    selection_ui.onRefresh()
    assert(outgoing:find("^REFRESH_REQUEST|"))
    receive(0, outgoing)
    assert(outgoing:find("^REFRESH|"))
    receive(0, outgoing)
    assert(refresh_text == "免费刷新（198）")
    assert(gm_picker.stop() and chat_trigger.destroyed)
end
print("PASS GM hero selection: free refresh +99, cumulative, normal consumption, and offline guard")
