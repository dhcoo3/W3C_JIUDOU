-- 在仓库根目录执行 Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_evolution.lua
-- 使用真实英雄处理器、技能数据、伤害公式、事件总线、同步适配层、计时器和预览。
-- 仅模拟 Warcraft 原生函数、英雄属性和 UI。无法用此测试验证实际联机、模型和碰撞。
local root = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(root .. "jiudou/" .. path .. ".lua") end
local function gameplay(path) return load("gameplay/" .. path) end
local function noop() end
local function box() return {} end
local function identity(x) return x end
local function one() return 1 end
local function zero() return 0 end
local function uid(s) return string.unpack(">I4", s) end
local function unit(id, x, y)
    return {id = id, x = x or 0, y = y or 0, alive = true, damage = 0, hits = 0}
end

local heroes, results = {}, {}
for i, code in ipairs({"H0N0", "H0W0", "H0B0", "H0E0"}) do
    heroes[i] = unit(i - 1)
    results[i] = {playerId = i - 1, unit = heroes[i], hero = {rawcode = code}}
end
local houyi, monkey, bull, arthas = table.unpack(heroes)
local timers, triggers, buttons, summons, errors = {}, {}, {}, {}, {}
local arrows, visuals, flashes = {}, {}, {}
local enemies, enum, actor, spell, sender, message, sync_trigger, attacker
local source, event_damage, cooldowns, serial, now = nil, 0, 0, 100, 0
local target_x, target_y, level, primary, bow = 0, 0, 1, 100, false
local function ui(key)
    local frame = {
        relation = identity, texture = identity, fontSize = identity, text = identity,
        size = function(f, width) f.width = width return f end,
        show = function(f, on) f.visible = on return f end,
        onEvent = function(f, _, fn) f.click = fn end,
    }
    buttons[key] = frame
    return frame
end
UIBackdrop, UIText, UIButton = ui, ui, ui
eventKind, class = {}, {destroy = function(object) object.destroyed = true end}
local frame_timers, command, tip = {}, {}, {}
function tip:set_native_geometry(x, y, width, height)
    assert(x >= 0 and x + width <= 0.8 and y <= 0.6 and y - height >= 0)
end
function tip:set_text(text) self.text = text end
function tip:show() self.visible = true self.shows = (self.shows or 0)+1 return true end
function tip:hide() self.visible = false self.hides = (self.hides or 0)+1 end
function UIKit(name) return name == "jiudou_skill_tooltip" and tip or {} end
local function schedule_frame(callback, repeating)
    local ticket = {fn = callback, repeating = repeating}
    frame_timers[#frame_timers + 1] = ticket
    return ticket
end
async = {
    loc = function(fn) fn() end,
    setTimeout = function(_, fn) return schedule_frame(fn, false) end,
    setInterval = function(_, fn) return schedule_frame(fn, true) end,
}
local function render()
    for i = 1, #frame_timers do
        local ticket = frame_timers[i]
        if not ticket.destroyed then
            ticket.fn()
            if not ticket.repeating then ticket.destroyed = true end
        end
    end
end

local function fire(kind, who, code, x, y)
    local previous = actor
    actor, spell, target_x, target_y = who, code and uid(code), x or 0, y or 0
    for _, t in ipairs(triggers) do
        if not t.dead and t.kind == kind and (not t.units or t.units[who]) then t.fn() end
    end
    actor = previous
end

local function deal(from, target, damage)
    local old_source, old_damage = source, event_damage
    source, event_damage = from, damage
    target.damage, target.hits = target.damage + damage, target.hits + 1
    fire("damage", target)
    local applied = event_damage
    source, event_damage = old_source, old_damage
    return applied
end

local function land_attack(from, target)
    local previous = attacker
    attacker = from
    fire("attack", target)
    deal(from, target, 1)
    attacker = previous
end

local function advance(seconds)
    local stop = now + seconds
    while true do
        local next_timer
        for _, timer in ipairs(timers) do
            if not timer.dead and timer.due <= stop and (not next_timer or timer.due < next_timer.due) then
                next_timer = timer
            end
        end
        if not next_timer then break end
        now = next_timer.due
        next_timer.due = now + next_timer.interval
        next_timer.fn()
    end
    now = stop
    assert(#errors == 0, errors[1])
end

local j = {
    SetUnitAnimation = function(u, name) u.animation = name end,
    GetHandleId = function(u) return u.id end,
    UNIT_STATE_MAX_LIFE = "max", UNIT_STATE_LIFE = "life",
    GetUnitState = function(u, field) return u.alive and (u[field] or 100) or 0 end,
    SetUnitState = function(u, field, value) u[field] = value end,
    IssueTargetOrder = function(u, order, target) u.order, u.target = order, target end,
    GetUnitAbilityLevel = function(u, id)
        if id == uid("R0E4") then return u.sacrifice and 1 or 0 end
        if id == uid("A0E4") and u.sacrifice then return 0 end
        return u.skills and u.skills[id] or level
    end,
    GetUnitX = function(u) return u.x end, GetUnitY = function(u) return u.y end,
    GetSpellTargetX = function() return target_x end, GetSpellTargetY = function() return target_y end,
    Player = identity, GetPlayerId = identity, GetLocalPlayer = zero,
    GetOwningPlayer = function(u) return u.id end, GetUnitFacing = zero,
    GetPlayerSlotState = one, PLAYER_SLOT_STATE_PLAYING = 1,
    IsUnitEnemy = function(t, owner) return t.id ~= owner end, DisplayTimedTextToPlayer = noop,
    SetUnitPosition = function(u, x, y) u.x, u.y = x, y end, IsTerrainPathable = function() return false end,
    GetTriggerUnit = function() return actor end, GetSpellAbilityId = function() return spell end,
    GetAttacker = function() return attacker end, GetTriggerPlayer = function() return sender end,
    GetEventPlayerChatString = function() return message end,
    EVENT_PLAYER_UNIT_ATTACKED = "attack", EVENT_PLAYER_UNIT_DEATH = "death",
    EVENT_PLAYER_UNIT_SPELL_EFFECT = "cast", EVENT_UNIT_DAMAGED = "damage",
    GetEventDamageSource = function() return source end, GetEventDamage = function() return event_damage end,
    UnitDamageTarget = deal, GetItemTypeId = identity,
    UnitItemInSlot = function(_, slot) if bow and slot == 0 then return uid("I0XN") end end,
    CreateTrigger = function()
        local t = {}
        triggers[#triggers + 1] = t
        return t
    end,
    DestroyTrigger = function(t) t.dead = true end,
    TriggerRegisterPlayerUnitEvent = function(t, _, kind) t.kind = kind end,
    TriggerRegisterPlayerChatEvent = function(t) t.kind = "chat" end,
    TriggerRegisterUnitEvent = function(t, u, kind)
        t.kind, t.units = kind, t.units or {}
        t.units[u] = true
    end,
    TriggerAddAction = function(t, fn) t.fn = fn end,
    AddSpecialEffectTarget = function(model, x, y)
        local effect = {model = model, x = x, y = y, startedAt = now}
        visuals[#visuals + 1] = effect
        return effect
    end,
    DestroyEffect = function(effect) effect.destroyed = true end,
    SetUnitScale = function(u, scale) u.scale = scale end,
    SetUnitVertexColor = function(u, r, g, b) u.tint = {r, g, b} end,
    SetUnitFacing = function(u, angle) u.facing = angle end,
    CreateTimer = box, PauseTimer = noop, DestroyTimer = function(t) t.dead = true end,
    TimerStart = function(t, delay, repeating, fn)
        t.due, t.interval, t.fn = now + delay, repeating and delay or math.huge, fn
        timers[#timers + 1] = t
    end,
    CreateUnit = function(owner, code, x, y)
        serial = serial + 1
        local u = unit(serial, x, y)
        if code == uid("u0W1") then
            assert(owner == monkey.id)
            summons[#summons + 1] = u
        elseif code == uid("u0H2") then
            arrows[#arrows + 1] = u
        end
        return u
    end,
    RemoveUnit = function(u) u.alive = false end, IssuePointOrder = noop,
    CreateGroup = box, DestroyGroup = noop, GetEnumUnit = function() return enum end,
    GroupEnumUnitsInRange = function(group, x, y, radius)
        for _, target in ipairs(enemies) do
            if (target.x - x)^2 + (target.y - y)^2 <= radius^2 then group[#group + 1] = target end
        end
    end,
    ForGroup = function(group, fn) for _, target in ipairs(group) do enum = target fn() end end,
}
j.AddSpecialEffect = j.AddSpecialEffectTarget
J = {Common = j, Japi = {
    DzSyncData = function(_, payload) message, sender = payload, 0 sync_trigger.fn() end,
    DzGetTriggerSyncData = function() return message end, DzGetTriggerSyncPlayer = function() return sender end,
    DzTriggerRegisterSyncData = function(t) sync_trigger = t end,
}}
japi = {
    YD_GetUnitAbility = one,
    YD_SetAbilityState = function(_, key, value)
        assert(key == 1 and value == 0)
        cooldowns = cooldowns + 1
    end,
}
load("core/00_namespace")
JiuDou.core.log = {error = function(fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end}
for _, path in ipairs({"20_event_bus", "30_resource", "70_timer", "85_lifecycle"}) do load("core/" .. path) end
load("platform/sync")
dofile(root .. "config/abilities.lua")
dofile(root .. "config/roguelike.lua")
JiuDou.publish("gameplay.hero.stats", {
    get_stat = function(u, key)
        if key == "damage_reduction_percent" then return u.damageReduction end
    end,
    get_primary_attribute = function() return "agility" end, get_primary_value = function() return primary end,
    get_skill_damage_bonus_percent = zero, get_basic_attack_bonus_percent = zero,
    set_source = function(u, key, values)
        assert(key == "rogue.bull.low")
        u.lowBonus = values.basic_attack_bonus_percent
    end,
    clear_source = function(u, key)
        assert(key == "rogue.bull.low")
        u.lowBonus = nil
    end,
})
JiuDou.publish("platform.effect", {is_available = function() return false end})
local native_tip, other_command = {x = 0.78, y = 0.15, moves = 0}, {}
local frames = load("platform/frame")
local dz = JiuDou.runtime.japi
dz.DzFrameGetTooltip = function() return native_tip end
dz.DzFrameGetPointX = function(t) return t.x end
dz.DzFrameGetPointY = function(t) return t.y end
dz.DzFrameClearAllPoints = noop
dz.DzFrameSetAbsolutePoint = function(t, point, x, y)
    assert(point == frames.POINT_BOTTOMRIGHT)
    t.x, t.y, t.moves = x, y, t.moves + 1
end
dz.DzFrameShow = function(t, value)
    assert(not value, "must not force-show the previous native tooltip")
    t.visible = value
end
frames.is_available = one
local plus, ultimate, second = {}, {}, {}
frames.get_command_bar_button = function(row, column)
    if row == 1 and column == 3 then return plus end
    if row == 2 and column == 3 then return ultimate end
    if row == 2 and column == 1 then return second end
    if row == 2 and column == 0 then return command end
    if row == 2 and column == 2 then return other_command end
end
frames.on_mouse_enter = function(button, fn) button.enter = fn return true end
frames.on_mouse_leave = function(button, fn) button.leave = fn return true end
gameplay("combat/skill_damage")
gameplay("combat/recovery")
local damage = gameplay("combat/damage")
gameplay("rogue/talents")
gameplay("rogue/config")
local state = gameplay("rogue/state")
gameplay("rogue/main")
local lifecycle = JiuDou.core.lifecycle
-- 记录演出调用，同时使用战场模块实际的持续特效登记与到期清理。
local field = gameplay("adventure/field")
local function track_effect(show)
    return function(model, x, y, duration)
        local effect = show(model, x, y, duration)
        flashes[#flashes + 1] = {model = model, x = x, y = y, duration = duration, effect = effect}
        return effect
    end
end
field.effect, field.hold = track_effect(field.effect), track_effect(field.hold)
local evolution = gameplay("evolution/main")
local preview, tooltip = gameplay("skill/preview"), gameplay("skill/tooltip")
local handlers = {}
for _, name in ipairs({"houyi", "hero_damage", "wukong", "arthas"}) do
    handlers[#handlers + 1] = gameplay("rogue/skills/" .. name)
end

local function begin(mode)
    lifecycle.begin("session")
    if mode ~= "TRAINING" then field.set_time(0) end
    for _, result in ipairs(results) do state.create(result) end
    assert(damage.start(results))
    for _, handler in ipairs(handlers) do assert(handler.start(results, 18)) end
    assert(evolution.start({category = mode or "PVE"}, results, 18))
end
local function finish()
    lifecycle.finish()
    field.cleanup(math.huge)
    state.reset()
    assert(evolution.summary() == "")
    assert(#errors == 0, errors[1])
    for _, timer in ipairs(timers) do assert(timer.dead, "timer leak") end
    for _, trigger in ipairs(triggers) do assert(trigger.dead, "trigger leak") end
    for _, summon in ipairs(summons) do assert(not summon.alive, "summon leak") end
    for _, arrow in ipairs(arrows) do assert(not arrow.alive, "arrow carrier leak") end
    for _, visual in ipairs(visuals) do assert(visual.destroyed, "target effect leak") end
    render()
    for _, timer in ipairs(frame_timers) do assert(timer.destroyed, "UI timer leak") end
end
local function tick(seconds, kills) evolution.tick(seconds, seconds, {kills = kills or 0}) end
local function chat(id, suffix)
    sender, message = id, "-e" .. suffix
    fire("chat")
end
local function reset(...)
    enemies = {...}
    for _, target in ipairs(enemies) do
        target.damage, target.hits = 0, 0
        damage.register_target(target)
    end
end
local function first(hero, skill) return preview.build(hero, skill).levels[1] end

-- 正式对局 B 路线，覆盖升级暂停、过期包、重复点击、防串号、阵亡和未学习。
begin()
assert(evolution.pending(0) and state.get_by_hero(houyi).talentPending)
chat(0, "a")
assert(evolution.branch(houyi) == 0 and not evolution.awakened(houyi))
level = 0
state.get_by_hero(monkey).currentOffer = {}
arthas.alive = false
tick(1)
assert(evolution.pending(0) and evolution.pending(3))
chat(1, 1)
assert(evolution.pending(1))
houyi.alive = false
chat(0, 1)
assert(evolution.pending(0))
houyi.alive = true
local panel = "jiudou_rogue_reward:evolution"
assert(buttons[panel].width <= 0.30)
buttons[panel .. "_collapse"].click()
assert(buttons[panel .. "_min"].visible and not buttons[panel].visible)
buttons[panel .. "_min"].click()
assert(evolution.pending(0) and buttons[panel].visible)
sender, message = 0, "stale/18|1"
sync_trigger.fn()
assert(evolution.pending(0))
buttons[panel .. "_2"].click()
chat(0, 1)
assert(evolution.branch(houyi) == 2 and not buttons[panel].visible)
assert(#flashes == 3 and flashes[1].y == flashes[3].y and flashes[1].x ~= flashes[3].x)
flashes = {}
chat(2, 2)
tick(2)
assert(evolution.pending(1))
arthas.alive = true
state.get_by_hero(monkey).currentOffer = nil
tick(3)
chat(3, 2)
chat(1, 2)
assert(evolution.summary() == "0:2:0,1:2:0,2:2:0,3:2:0")
-- 蓄势先蓄力再震地，冰箭三次直追，追影从两侧向前跃进。不产生实际分身和弹道。
assert(#flashes == 4 and flashes[1].model == field.fx.reward and flashes[2].model == field.fx.frostHit)
assert(flashes[3].y < 0 and flashes[4].y > 0)
advance(0.30)
local frost, shadows, impact = {}, {}, 0
for _, cue in ipairs(flashes) do
    if cue.model == field.fx.frostHit then frost[#frost + 1] = cue.x end
    if cue.model == field.fx.reward and cue.y ~= 0 then shadows[#shadows + 1] = cue end
    if cue.model == field.fx.hit then impact = impact + 1 end
end
assert(#frost == 3 and frost[1] < frost[2] and frost[2] < frost[3])
assert(#shadows == 4 and shadows[3].x > shadows[1].x and shadows[3].y == -shadows[4].y)
assert(impact == 1 and #summons == 0 and #arrows == 0)
level = 1
results[1].hero.abilities = {"A0N1", "A0N2", "A0N3", "A0N4"}
assert(tooltip.start(results))
local timer_count = #timers
local focus = command
dz.DzGetMouseFocus = function() return focus end
render() -- 不依赖 Enter 就能打开
assert(native_tip.x < 0 and native_tip.y < 0)
for i = 1, 60 do
    native_tip.visible = true -- 引擎反复刷新，脚本不应逐帧与它争抢可见性
    render()
    assert(native_tip.visible and native_tip.x < 0 and native_tip.y < 0 and native_tip.moves == 1)
end
assert(tip.visible and tip.text:find("穿云追日") and not tip.text:find("九日凌空"))
-- 技能栏重绘时同一按钮可能连续移出、移入。提示和原生锚点都不能来回切换。
local shows, hides = tip.shows, tip.hides
for i=1,60 do
    command.leave()
    assert(tip.visible and native_tip.x < 0, "skill tooltip blinked on transient leave")
    command.enter()
    command.enter()
    render()
    assert(tip.visible and tip.shows==shows and tip.hides==hides and native_tip.moves==1)
end
focus = nil
command.leave()
render()
assert(tip.visible and tip.hides==hides and native_tip.moves==1)
focus = command
assert(#timers == timer_count, "hover allocated a synchronized timer")
local line, near = unit(90, 500), unit(91, 100)
reset(line)
houyi.animation = nil
fire("cast", houyi, "A0N1", 900)
assert(houyi.animation == "spell", "Houyi Q animation")
local pursuit = arrows[#arrows]
assert(pursuit.scale > 1 and pursuit.tint[3] > pursuit.tint[1])
advance(0.63)
assert(pursuit.alive and math.abs(pursuit.facing) == 180 and pursuit.scale > 1.3)
advance(0.67)
assert(not pursuit.alive)
assert(line.hits == 2 and line.damage == 160)
bull.alive = false
flashes = {}
houyi.animation = nil
tick(370, 5)
assert(houyi.animation == "spell", "Houyi awakening animation")
assert(evolution.awakened(houyi) and not evolution.awakened(bull))
assert(#flashes == 13 and flashes[13].model == field.fx.ice)
bull.alive = true
tick(371, 5)
tick(372, 5)
assert(cooldowns == 4 and evolution.awakened(bull))
assert(#flashes == 14 and flashes[14].model == field.fx.hit)
for i = 1, 9 do assert(flashes[i].model == field.fx.reward and flashes[i].duration == 0.6) end
advance(0.30)
assert(#flashes == 19 and #summons == 0 and line.damage == 160)
local trail, bursts = {}, {}
for i = 10, #flashes do
    local cue = flashes[i]
    if cue.model == field.fx.ice then bursts[#bursts + 1] = cue.y end
    if cue.model == field.fx.hit then trail[cue.x] = true end
end
assert(#bursts == 3 and bursts[1] < 0 and bursts[2] > 0 and bursts[3] < 0)
assert(trail[128] and trail[256] and trail[384] and trail[225])
field.cleanup(0.5)
assert(flashes[1].effect.handle)
for i = 10, #flashes do assert(not flashes[i].effect.handle) end
field.cleanup(0.6)
assert(not flashes[1].effect.handle)
for i=1,8 do render() end
assert(tip.text:find("九日凌空"))
focus = nil
render()
assert(tip.visible)
render()
assert(native_tip.x == 0.78 and native_tip.y == 0.15 and not native_tip.visible and native_tip.moves == 2)
native_tip.visible = true -- 移到地面物品后不再压制原生提示
render()
assert(not tip.visible and native_tip.visible)
native_tip = nil
dz.DzGetMouseFocus = nil -- 旧客户端继续使用事件线索
command.enter()
other_command.enter()
command.leave() -- 前一个按钮的迟到事件不能关闭新按钮
native_tip = {visible = true, moves = 0}
render()
assert(tip.visible and native_tip.x < 0)
other_command.leave()
render()
render()
assert(not tip.visible and native_tip.x == 0.79 and native_tip.y == 0.16)
-- 同一计时器驱动技能和装备。面板之间直接交接，普通物品交还原生提示。
local inventory, item, ordinary = {}, {}, {}
function inventory:set_text(text) self.text = text end
function inventory:show() tip.visible = false self.visible = true return true end
function inventory:hide() self.visible = false end
local count = #frame_timers
frames.watch_hover(item, inventory, function() return "装备" end)
frames.watch_hover(ordinary, inventory, function() return nil end)
assert(#frame_timers == count)
focus = command
dz.DzGetMouseFocus = function() return focus end
render()
assert(tip.visible and native_tip.moves == 3)
focus = item
render()
command.leave()
assert(inventory.visible and inventory.text == "装备" and not tip.visible and native_tip.moves == 3)
focus = ordinary
render()
assert(not inventory.visible and native_tip.x == 0.79 and native_tip.moves == 4)
frames.unwatch_hover(inventory)
dz.DzGetMouseFocus = nil
-- 快速掠过不应弹出，自绘框出现前的重复进入也不能让首帧一直排到队尾。
shows = tip.shows
command.enter()
command.leave()
render()
assert(not tip.visible and tip.shows==shows)
command.enter()
command.enter()
command.enter()
render()
assert(tip.visible and tip.shows==shows+1)
command.leave()
other_command.enter()
render()
assert(tip.visible and tip.text:find("金乌") and native_tip.x < 0)
other_command.leave()
render()
render()
assert(not tip.visible and native_tip.x == 0.79)
-- 1.27 的焦点可能是图标或其他非空子控件，按钮本身仍有进入、离开事件。
local child = {}
focus = child
dz.DzGetMouseFocus = function() return focus end
command.enter()
render()
assert(tip.visible and tip.text:find("九日凌空") and native_tip.x < 0,
    "unregistered nonzero focus discarded a real command enter")
local shown, moved = tip.shows, native_tip.moves
focus = command
render()
focus = child
for i=1,60 do
    command.leave()
    render()
    command.enter()
    render()
    assert(tip.visible and tip.shows == shown and native_tip.moves == moved)
end
focus = other_command
render()
assert(tip.text:find("金乌") and tip.shows == shown)
focus = child
render()
render()
assert(not tip.visible and native_tip.x == 0.79, "previous button remained active after switching")
dz.DzGetMouseFocus = nil

-- 真实命令栏中加号和学习 R 共用中排，取消和施放 R 共用底排。
do
    local binding = {}
    dz.KKCommandButtonGetAbilityId = function(b) return binding[b][1] end
    dz.KKCommandButtonGetOrderId = function(b) return binding[b][2] end
    binding[plus] = {uid("AHer"),852000}
    binding[ultimate] = {0,0}
    plus.enter()
    render()
    assert(not tip.visible, "learn menu must keep its original tooltip")
    binding[plus] = {uid("AHer"),uid("A0N4")}
    binding[ultimate] = {0,851975}
    for i=1,8 do render() end
    assert(tip.visible and tip.text:find("射日") and tip.text:find("英雄等级") and tip.text:find("7级"))
    ultimate.enter()
    plus.leave()
    render()
    assert(not tip.visible, "cancel button was mistaken for R")
    binding[ultimate] = {uid("A0N4"),852125}
    for i=1,8 do render() end
    assert(tip.visible and tip.text:find("射日") and not tip.text:find("英雄等级"))
    binding[command] = {uid("AHer"),uid("A0N1")}
    command.enter()
    ultimate.leave()
    render()
    assert(tip.visible and tip.text:find("英雄等级") and tip.text:find("4级"))
    command.leave()
    render()
    render()
    assert(not tip.visible)
    dz.KKCommandButtonGetAbilityId, dz.KKCommandButtonGetOrderId = nil, nil
end
print("PASS: cast, research, ultimate, cancel, 60 native refreshes, 60 hover bursts, nonzero child focus, focus-only, short dropouts, fallback, slot transition and owner handoff")
fire("cast", houyi, "A0N1", 900)
advance(1.3)
assert(line.hits == 5 and line.damage == 380)
-- 普攻三层只引爆一次，爆炸的原生伤害回调不会再次叠层。
local marked = unit(96, 100)
reset(marked)
attacker = houyi
for _ = 1, 3 do
    fire("attack", marked)
    deal(houyi, marked, 1)
end
attacker = nil
assert(marked.hits == 4 and marked.damage == 63)
assert(tooltip.build_description(houyi, "A0N1"):find("主箭去回", 1, true))
assert(evolution.describe(0, "A0N1"):find("|n") and evolution.describe(0, "A0N2") == "")
reset(line)
fire("cast", monkey, "A0W2", 500)
assert(#summons == 2 and line.hits == 3 and line.damage == 120)
land_attack(summons[1], line)
assert(line.hits == 5 and line.damage == 151)
assert(first(monkey, "A0W2").damages[2].value == 30)
reset(near)
land_attack(near, bull)
land_attack(near, bull)
assert(near.damage == 100)
advance(3.25)
land_attack(near, bull)
assert(near.damage == 300 and first(bull, "A0B4").damages[2].value == 200)
for _ = 1, 5 do deal(near, bull, 1) end
reset(near, line)
fire("cast", bull, "A0B1")
assert(bull.x == 384 and near.hits == 1 and line.hits == 1)
fire("cast", bull, "A0B1")
assert(bull.x == 384)
reset(near, line)
fire("cast", arthas, "A0E2")
assert(near.damage == 38)
advance(4.0)
assert(near.damage == 168 and line.damage == 90)
finish()
print("PASS: branch B, sync, late learning, revival, 5 bosses, all awakenings")

-- 正式对局 A 路线，覆盖超时默认、技能边界、装备、18 分钟保底和施法中途清理。
begin()
tick(19)
assert(evolution.pending(0))
flashes = {}
tick(20)
assert(evolution.summary() == "0:1:0,1:1:0,2:1:0,3:1:0")
assert(#flashes == 6 and flashes[1].x == flashes[3].x and flashes[1].y ~= flashes[3].y)
assert(flashes[4].model == field.fx.hit and flashes[4].x == monkey.x + 185)
assert(flashes[5].model == field.fx.hit and flashes[5].x == bull.x)
assert(flashes[6].model == field.fx.ice)
advance(0.30)
assert(#flashes == 13 and flashes[7].model == field.fx.ring)
for i = 8, 11 do assert(flashes[i].model == field.fx.hit) end
assert(flashes[12].model == field.fx.frostHit and flashes[12].y == -flashes[13].y)
assert(flashes[12].x == flashes[13].x)
local side1, side2 = unit(93, 500, 134), unit(94, 500, -134)
reset(line, side1, side2)
flashes = {}
fire("cast", houyi, "A0N1", 900)
assert(arrows[#arrows].tint[1] > arrows[#arrows].tint[3])
advance(0.7)
assert(line.hits == 1 and side1.hits == 1 and side2.hits == 1)
assert(#flashes == 3)
local far = unit(95, 375)
reset(far)
fire("cast", arthas, "A0E2")
assert(far.hits == 1 and first(arthas, "A0E2").area == 450)
bull.x = 0
land_attack(near, bull)
assert(far.hits == 2 and first(bull, "A0B4").area == 400)
fire("cast", monkey, "A0W2")
assert(far.hits == 3 and first(monkey, "A0W2").area == 400)
tick(1080)
assert(cooldowns == 8 and evolution.awakened(arthas))
local third = unit(97, 200)
reset(near, third, far)
fire("cast", arthas, "A0E2")
assert(near.damage == 68)
bow = true
local marks = first(houyi, "A0N3")
assert(marks.area == 270 and marks.damages[1].value == 78)
assert(tooltip.build_description(houyi, "A0N1"):find("半径 270，伤害 78", 1, true))
bow = false
assert(first(houyi, "A0N3").area == 180)
primary = 200
assert(first(houyi, "A0N1").damages[1].value == 160)
primary = 100
fire("cast", houyi, "A0N1", 900)
finish()
print("PASS: branch A, 18 min, equipment and interrupted cast cleanup")

-- B05：原版箭不改颜色，射程和飞行段的边界与 Tooltip 一致。
begin()
local edge = unit(200, 472.5, 99)
local outside = unit(201, 472.5, 101)
local tip_edge = unit(202, 1000, 0)
local beyond = unit(203, 1001, 0)
reset(edge, outside, tip_edge, beyond)
local original = first(houyi, "A0N1")
assert(original.range == 900 and original.area == 100 and original.damages[1].value == 80)
fire("cast", houyi, "A0N1", 900)
assert(not arrows[#arrows].tint)
advance(0.7)
assert(edge.hits == 1 and tip_edge.hits == 1 and outside.hits == 0 and beyond.hits == 0)
tick(1)
chat(0, 2)
tick(305, 5)
advance(0.8) -- 先播完三名队友的觉醒示意，再单独统计后羿的施法特效。
-- 三轮往返依次命中同一群目标。每人只爆一次，每人都承受其他目标的爆炸。
local crowd = {}
for index = 1, 20 do crowd[index] = unit(300 + index, 500 + index) end
reset(table.unpack(crowd))
attacker = houyi
for _, target in ipairs(crowd) do
    fire("attack", target)
    deal(houyi, target, 1)
end
attacker = nil
state.get_by_hero(houyi).skills.A0N1 = {repeat_count_add = 2}
flashes = {}
fire("cast", houyi, "A0N1", 900)
advance(1.6)
for _, target in ipairs(crowd) do
    assert(target.damage == 1 + 6 * 80 + #crowd * 60, target.damage)
end
local bursts, turns = 0, 0
for _, flash in ipairs(flashes) do
    if flash.duration == 0.45 then bursts = bursts + 1 end
    if flash.duration == 0.30 then turns = turns + 1 end
end
assert(bursts == 2 and turns == 1 and #flashes <= 6)
-- 英雄死亡需回收尚未折返的箭与尚未开始的连发。
reset(line)
fire("cast", houyi, "A0N1", 900)
houyi.alive = false
fire("death", houyi)
advance(1.6)
assert(line.damage == 0)
houyi.alive = true
finish()
print("PASS: Houyi radius, multi-round arrow, 20 detonation targets, capped effects and death cleanup")

begin()
reset(line, edge)
local function count_fx(name, alive_only)
    local count = 0
    for _, v in ipairs(visuals) do
        if v.model == "war3mapModel\\jdv_" .. name .. ".mdx" and (not alive_only or not v.destroyed) then
            count = count + 1
        end
    end
    return count
end
j.GetSpellTargetUnit = function() return line end
fire("cast", houyi, "A0N2")
advance(0.1)
assert(count_fx("trace") > 0)
houyi.animation = nil
fire("cast", houyi, "A0N4", 500)
assert(houyi.animation == "spell", "Houyi R animation")
fire("cast", houyi, "A0N4", 500)
assert(count_fx("orbit", true) == 2)
houyi.alive = false
fire("death", houyi)
assert(count_fx("orbit", true) == 0)
houyi.alive = true
fire("cast", houyi, "A0N4", 500)
advance(3)
assert(count_fx("orbit", true) == 0 and count_fx("fall") == 8 and count_fx("eclipse") == 1)
fire("cast", houyi, "A0N4", 500)
j.GetSpellTargetUnit = nil
finish()
print("PASS: Houyi W, overlapping R, death, revival, 8+1 impacts and exit cleanup")

-- 无 JAPI 仍可通过原生聊天选分支，正式局不能开启训练命令。
JiuDou.runtime.japi = {}
begin()
tick(1)
chat(0, 2)
chat(0, 0)
chat(0, "a")
assert(evolution.branch(houyi) == 2 and not evolution.awakened(houyi))
finish()
begin("TRAINING")
tick(1800, 9)
assert(not evolution.pending(0) and not evolution.awakened(houyi))
local hostile, distant = unit(12, 80), unit(13, 420)
reset(hostile, near, distant)
bull.x, bull.life, bull.max = 0, 400, 1000
fire("cast", bull, "A0B2")
assert(hostile.order == "attack" and hostile.target == bull and not near.order and not distant.order)
assert(deal(hostile, bull, 100) == 100 and bull.life == 400, "no native setter must not heal")
JiuDou.runtime.japi.EXSetEventDamage = function(amount) event_damage = amount return true end
assert(deal(hostile, bull, 100) == 78)
advance(1.01)
assert(bull.life == 410)
bull.life = 500
assert(deal(hostile, bull, 100) == 90)
advance(4.1)
assert(bull.life == 500 and deal(hostile, bull, 100) == 100)
bull.skills = {[uid("A0B2")] = 3, [uid("A0B3")] = 2}
bull.life = 400
assert(deal(hostile, bull, 100) == 80)
fire("cast", bull, "A0B2")
fire("cast", bull, "A0B2")
assert(deal(hostile, bull, 100) == 60)
advance(1.01)
assert(bull.life == 420)
bull.alive = false
advance(1.01)
assert(bull.life == 420)
bull.alive = true
print("PASS: bull taunt, low-health regeneration, mitigation cap, expiry and no-JAPI fallback")
for index, code in ipairs({"N", "W", "B", "E"}) do
    local hero, id = heroes[index], index - 1
    for _, suffix in ipairs({0, 1, 2, "a", 0}) do
        chat(id, suffix)
        assert(evolution.branch(hero) == (suffix == "a" and 2 or suffix))
        assert(evolution.awakened(hero) == (suffix == "a"))
        for slot = 1, 4 do
            local rawcode = "A0" .. code .. slot
            local snapshot = preview.build(hero, rawcode)
            assert(snapshot and #snapshot.levels == snapshot.max_level)
            local text, layout = tooltip.build_description(hero, rawcode)
            assert(#layout.rows[1] <= 4)
            for _, row in ipairs(layout.rows) do
                assert(#row == #snapshot.levels + 1, "skill preview column mismatch " .. rawcode)
            end
            assert(text:find(snapshot.name, 1, true) and not text:find("<A0") and not text:find("Lua"))
        end
    end
end
arthas.sacrifice = true
assert(preview.build(arthas, "A0E4").rawcode == "R0E4")
-- 训练场没有战场时钟。旋转90度后，三段冰箭应沿正Y方向出现，切换/重置清理旧句柄。
local hit_count, summon_count, arrow_count = hostile.hits, #summons, #arrows
bull.life = bull.max -- 隔离低血量被动每秒施加的治疗特效。
j.GetUnitFacing = function() return 90 end
local offset = #visuals
chat(3, 2)
advance(0.3)
assert(#visuals == offset + 3)
for index = 1, 3 do
    local cue = visuals[offset + index]
    assert(not cue.destroyed and cue.model == field.fx.frostHit)
    assert(math.abs(cue.x - arthas.x) < 0.001 and cue.y == arthas.y + index * 130)
    if index > 1 then assert(cue.startedAt > visuals[offset + index - 1].startedAt) end
end
chat(3, 1)
for i = 1, 3 do assert(visuals[offset + i].destroyed) end
chat(3, 0)
assert(visuals[#visuals].destroyed)
local reset_count = #visuals
advance(0.8)
assert(#visuals == reset_count, "reset must cancel delayed feedback")
chat(2, "a")
advance(0.8)
assert(visuals[#visuals].destroyed)
chat(1, 2)
monkey.alive = false
advance(0.3)
assert(visuals[#visuals].destroyed)
monkey.alive = true
assert(hostile.hits == hit_count and #summons == summon_count and #arrows == arrow_count)
chat(1, "a") -- 尚有合击演示在途，结算仍须清干净。
finish()
print("PASS: B07 previews, facing, no damage or summons, reset, death and interrupted cleanup")
print("PASS: native chat fallback, training toggles, 16 original skill previews and sacrifice")

begin("TRAINING")
local bullState = state.get_by_hero(bull)
local ids = JiuDou.config.roguelike.skillIdsByHero.H0B0
assert(#ids == 8)
for _, id in ipairs(ids) do bullState.owned[id] = 3 end
bullState.owned.R_C_SKILL_DAMAGE = 3
assert(gameplay("rogue/attribute").rebuild(bullState))
bull.x, bull.y, bull.skills, bull.life, bull.max = 0, 0, nil, 100, 1000
local fringe, edge = unit(31, 350), unit(32, 395)
reset(fringe, edge)
local q, r = first(bull, "A0B1"), first(bull, "A0B4")
assert(q.area == 400 and r.area == 370 and q.damages[2].value == 87 and r.damages[2].value == 87)
for i = 1, 4 do assert(#preview.build(bull, "A0B" .. i).rogue_effects == 2) end
fire("cast", bull, "A0B1")
assert(fringe.damage == q.damages[1].value and edge.damage == fringe.damage)
advance(0.25)
assert(fringe.hits == 1 and bull.lowBonus == 30)
advance(0.25)
assert(fringe.damage == q.damages[1].value + 87 and edge.damage == fringe.damage)
reset(fringe, edge)
land_attack(near, bull)
land_attack(near, bull)
assert(fringe.damage == r.damages[1].value and edge.hits == 0)
advance(0.5)
assert(fringe.damage == r.damages[1].value + 87 and edge.hits == 0)
assert(bull.life == 140 and preview.build(bull, "A0B3").description:find("30%%"))
fire("cast", bull, "A0B2")
assert(bull.life == 290 and preview.build(bull, "A0B2").description:find("8 秒", 1, true))
bull.life = 500
advance(5.5)
assert(not bull.lowBonus and deal(hostile, bull, 100) == 90)
bull.damageReduction = 25
assert(deal(hostile, bull, 100) == 68, "bull skill reduces the remaining 75 damage")
bull.damageReduction = nil
advance(2.5)
assert(deal(hostile, bull, 100) == 100)
bull.life = 100
advance(0.25)
assert(bull.lowBonus == 30)
finish()
assert(not bull.lowBonus)
print("PASS: eight bull cards, shared skill bonus, echo timing, radius, cooldown, healing and low-health cleanup")

-- 将每条路线的单级卡写进真实属性表，验证只有选到时才改变战斗。
local function specialize(branch)
    level,primary,bow=1,100,false
    for _,u in ipairs(heroes) do u.x,u.y,u.skills,u.alive,u.life,u.max=0,0,nil,true,900,1000 end
    begin()
    for _,res in ipairs(results) do
        chat(res.playerId,branch)
        local s=state.get_by_hero(res.unit)
        assert(s.specialization==branch and not s.talentPending)
        local path=JiuDou.gameplay.rogue.talents.path(s.heroRawcode,branch)
        s.owned[path.ids[4]]=1
        assert(JiuDou.gameplay.rogue.attribute.rebuild(s))
        assert(#preview.build(res.unit,path[2]).rogue_effects==1)
    end
end
specialize(1)
reset(side1)
fire("cast",houyi,"A0N1",900)
advance(0.75)
assert(side1.damage==120 and side1.hits==2,"fan split: "..side1.damage)
reset(near)
fire("cast",monkey,"A0W2",140)
assert(near.hits==2 and near.damage==90,"slam double: "..near.damage)
reset(near)
land_attack(near, bull)
advance(1.05)
assert(near.hits==3 and near.damage==170,"rift aftershock: "..near.damage)
reset(near)
fire("cast",arthas,"A0E2",100)
local pulse=near.damage
advance(1.12)
assert(near.hits==4 and near.damage==pulse*5,"storm: "..near.damage)
finish()
specialize(2)
reset(line)
fire("cast",houyi,"A0N1",900)
advance(1.35)
assert(line.hits==3 and line.damage==200,"return brand: "..line.damage)
reset(line)
fire("cast",monkey,"A0W2",500)
assert(line.hits==3 and line.damage==120,"pre-awakening assist: "..line.damage)
reset(near)
land_attack(near, bull)
fire("cast",bull,"A0B2")
land_attack(near, bull)
assert(near.damage==300,"primed counter: "..near.damage)
reset(near)
fire("cast",arthas,"A0E2",0)
advance(0.40)
assert(near.hits==4,"opening volley: "..near.hits)
finish()
print("PASS: eight unique talent mechanics, real skill events and cleanup")
