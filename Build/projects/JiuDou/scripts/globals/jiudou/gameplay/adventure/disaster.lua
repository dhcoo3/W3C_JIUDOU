--- 天灾预警、危险区和决战封印。由同一刷怪时钟推进，临时目标独立于 Boss 计数。
local jass = J.Common
local field = JiuDou.module("gameplay.adventure.field")
local damage = JiuDou.module("gameplay.combat.damage")
local config = JiuDou.module("gameplay.monster.config")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local disaster = {}
local current
-- 只在出生时计算，战斗中不随 DPS 变化。
-- 前八位按变体生命的万分比。终王单独按连续关号成长，避免重复套用变体倍率。
local lifeBps = {22500, 27000, 34400, 49500, 65550, 74250, 94050, 118650}
local sealDuration = 12

-- 百分点均用整数，只在末尾取整。1.0 避免 32 位 Lua 乘积溢出，最大中间值仍小于 2^53。
function disaster.target_life(id, base, players, contract, stage)
    local team = 100 + 70 * math.max(0, players - 1)
    local solo = id == 9 and (726000 + 57420 * (stage - 1)) or 1.0 * base * lifeBps[id] / 10000
    return math.floor(1.0 * solo * team * (contract and 125 or 100) / 10000)
end

local function record(game, boss, kind, value)
    local events = JiuDou.core and JiuDou.core.events
    if events then
        events.emit("pve.boss_action", {
            id = boss.id, tick = math.floor(game.now * 4), action = kind, value = value,
        })
    end
end

function disaster.start(game)
    current = game
    game.contracts, game.spawned = {}, {}
end

function disaster.stop()
    current = nil
end

function disaster.shielded(unit)
    for _, boss in pairs(current and current.bosses or {}) do
        if boss.unit == unit then return boss.shieldUntil ~= nil end
    end
    return false
end

---@param id integer
---@return boolean
function disaster.set_contract(id)
    if not current or (id ~= 9 and not lifeBps[id]) or current.spawned[id] or current.contracts[id] then return false end
    current.contracts[id] = true
    return true
end

-- 出生后、登记金币和经验分摊血量之前执行一次。
function disaster.prepare(id, unit, stage)
    if not current or current.spawned[id] then return end
    current.spawned[id] = true
    local abilities = JiuDou.config.equipment and JiuDou.config.equipment.statAbilities
    if not abilities or not projector.apply_life_projection then return end
    local base = math.floor(jass.GetUnitState(unit, jass.UNIT_STATE_MAX_LIFE))
    local target = disaster.target_life(id, base, #current.players, current.contracts[id], stage)
    -- 1.27 沿用英雄的临时 AIlf 数位技能，不直接写 MAX_LIFE，也不修改单位模板。
    local ok = projector.apply_life_projection(unit, abilities, target - base, 0, base)
    local actual = math.floor(jass.GetUnitState(unit, jass.UNIT_STATE_MAX_LIFE))
    if not ok or actual ~= target then
        print(string.format("首领 %d 生命投影未达目标 %d，实际 %d", id, target,
            actual))
    end
    return {base = base, target = target, actual = actual, contract = current.contracts[id] == true}
end

local tactics = {
    {"wolf", "横移躲开直线冲锋"},
    {"fire", "火圈三跳，移到圈外"},
    {"ring", "6 秒拆红旗，阻止增援"},
    {"hit", "岩甲无敌 3 秒，等盾消失"},
    {"wolf", "从首领右上方拦截援军"},
    {"heal", "6 秒破紫印，阻止复苏"},
    {"thunderHit", "落锤前离开圆圈"},
    {"frostHit", "走出霜圈，等三跳结束"},
    {"ring", "一阶段 · 先躲冲锋再避霜圈"},
}
local CIRCLE = {
    [2] = {"熔岩", "|cffff813b", "fire"},
    [7] = {"落锤", "|cffdf9fff", "bossBolt"},
    [8] = {"霜袭", "|cff77e7ff", "bossRime"},
}
local CHARGE_CUE = {"冲锋", "|cffffa340"}

-- 施法提示不覆盖远处玩家的任务信息。只在最后一步显示文字时判断本地玩家。
local function nearby(game, boss, text, target)
    local x, y = jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit)
    for _, player in ipairs(game.players) do
        local hero = player.hero
        if field.alive(hero) and (field.near(hero, x, y, 1150)
            or (target and field.near(hero, jass.GetUnitX(target), jass.GetUnitY(target), 750))) then
            field.notice(text, player.id, 3)
        end
    end
end

-- 标签跟随对应目标或危险区释放，失败时不影响技能结算。
local function label(owner, text, unit)
    if not owner.label then
        local position = jass.SetTextTagPos
        if unit then position = jass.SetTextTagPosUnit end
        if not position or not jass.CreateTextTag or not jass.SetTextTagText or not jass.DestroyTextTag then return end
        local tag = jass.CreateTextTag()
        if not tag or tag == 0 then return end
        owner.label = tag
        if not unit then position(tag, owner.x, owner.labelY or owner.y, owner.sequence and 145 or 94) end
    end
    if owner.text ~= text then
        if unit then jass.SetTextTagPosUnit(owner.label, unit, 155) end
        owner.text = text
        jass.SetTextTagText(owner.label, text, unit and 0.022 or 0.019)
    end
end

local function clear_label(owner)
    if owner.label then jass.DestroyTextTag(owner.label) end
    owner.label, owner.text = nil, nil
end

function disaster.preview(id, reward)
    local affix = config.BOSS_AFFIXES[id]
    local prefix = current and current.contracts[id] and "契约·" or ""
    return string.format("20 秒后 · %d 区%s%s　|cffffd271%s|r", id, prefix, affix.name,
        reward and "可夺取" .. reward or "破盾获得反制")
end

function disaster.arrive(game, boss)
    local tactic = tactics[boss.id]
    local unit = boss.unit
    boss.phase = 1
    boss.contract = game.contracts and game.contracts[boss.id]
    if boss.id == 1 then
        if jass.SetUnitAnimationByIndex then jass.SetUnitAnimationByIndex(unit, 8) end
        field.effect(field.fx.moonHowl, jass.GetUnitX(unit), jass.GetUnitY(unit))
        field.effect(field.fx.wolfSpirit, jass.GetUnitX(unit), jass.GetUnitY(unit))
    else
        field.effect(field.fx[tactic[1]], jass.GetUnitX(unit), jass.GetUnitY(unit))
    end
    local prefix = boss.contract and "契约强化 · " or ""
    label(boss, "|cffffd271" .. prefix .. tactic[2] .. "|r", unit)
    boss.introUntil = game.now + 3
end

function disaster.victory(game, boss)
    local unit = boss.unit
    local x, y = jass.GetUnitX(unit), jass.GetUnitY(unit)
    field.effect(boss.id == 1 and field.fx.moonHowl or field.fx.hit, x, y)
    field.effect(boss.id == 1 and field.fx.wolfDust or field.fx.reward, x, y)
    if boss.id == 9 then
        for _, side in ipairs({-1, 1}) do field.effect(field.fx.thunderHit, x + 220 * side, y) end
        for id = 1, 8 do
            if game.bosses[id] and field.alive(game.bosses[id].unit) then
                field.notice("混沌已破，前往 " .. id .. " 区清除剩余天灾。")
                break
            end
        end
        return
    end
    for _, player in ipairs(game.players) do
        if field.alive(player.hero) then
            local model = #player.powers < 3 and field.fx[tactics[boss.id][1]] or field.fx.reward
            field.effect(model, jass.GetUnitX(player.hero), jass.GetUnitY(player.hero))
        end
    end
end

local function release_shield(boss)
    if boss.shieldUntil then
        if field.alive(boss.unit) then jass.SetUnitInvulnerable(boss.unit, false) end
        boss.shieldUntil = nil
        if boss.shieldFx and boss.shieldFx ~= 0 then jass.DestroyEffect(boss.shieldFx) end
        boss.shieldFx = nil
    end
end

local function shield(boss, until_time)
    boss.shieldUntil = until_time
    jass.SetUnitInvulnerable(boss.unit, true)
    boss.shieldFx = jass.AddSpecialEffectTarget("Abilities\\Spells\\Human\\DivineShield\\DivineShieldTarget.mdl", boss.unit, "origin")
end

local function mark_target(game, x, y, duration, name, purple, sealLife)
    local unit = field.spawn(config.get_tier_units(game.tier).normalMeleeRawcode, x, y, game.now + duration)
    if not unit then return nil end
    if sealLife then
        local base = math.floor(jass.GetUnitState(unit, jass.UNIT_STATE_MAX_LIFE))
        local abilities = JiuDou.config.equipment and JiuDou.config.equipment.statAbilities
        if sealLife > base and (not abilities or not projector.apply_life_projection
            or not projector.apply_life_projection(unit, abilities, sealLife - base, 0, base)
            or math.floor(jass.GetUnitState(unit, jass.UNIT_STATE_MAX_LIFE)) ~= sealLife) then
            field.remove(unit)
            return nil
        end
    end
    jass.PauseUnit(unit, true)
    jass.SetUnitScale(unit, 1.6, 1.6, 1.6)
    jass.SetUnitVertexColor(unit, purple and 195 or 255, 65, purple and 255 or 45, 255)
    local mark = {unit = unit, title = (purple and "|cffe495ff" or "|cffff9955") .. name}
    label(mark, mark.title .. " " .. (duration - 1) .. "秒|r", unit)
    return mark
end

local function remove_mark(mark)
    if mark and not mark.removed then
        mark.removed = true
        clear_label(mark)
        field.remove(mark.unit)
    end
end

local function clear_marks(boss)
    for _, mark in ipairs(boss.marks) do remove_mark(mark) end
    boss.marks = {}
end

local function update_mark(mark, remaining)
    if mark.removed then return false end
    if not field.alive(mark.unit) then
        remove_mark(mark)
        return false
    end
    label(mark, mark.title .. " " .. math.max(0, math.ceil(remaining)) .. "秒|r", mark.unit)
    return true
end

-- 仅对跨越下一个节点的伤害保留该节点生命，下一逻辑帧即切换。
-- 不在伤害事件中创建单位或切换无敌，以免重入；普攻直接扣血的部分也共享同一预算。
function disaster.guard(report)
    local boss = current and current.bosses[9]
    if not boss or report.target ~= boss.unit or boss.phase == 3 or report.kind ~= "native" then return end
    local percent = boss.phase == 1 and 70 or (not boss.sealsStarted and 50 or 30)
    local threshold = math.floor(jass.GetUnitState(boss.unit, jass.UNIT_STATE_MAX_LIFE) * percent / 100)
    -- 外层受伤事件尚未扣除原生伤害。嵌套命中须保留外层已占用的生命。
    local parent = report.parent
    while parent and parent.target ~= boss.unit do parent = parent.parent end
    if parent and parent.reservedLife then threshold = parent.reservedLife end
    local budget = math.max(0, jass.GetUnitState(boss.unit, jass.UNIT_STATE_LIFE) - threshold)
    if boss.shieldUntil then budget = 0 end
    local raw = report.adjustedAmount or jass.GetEventDamage()
    report.reservedLife = threshold + math.min(budget, raw)
    if boss.shieldUntil then report.reservedLife = math.huge end
    if raw <= budget then return end
    local api = JiuDou.runtime.japi
    local setter = api.EXSetEventDamage or jass.BlzSetEventDamage or (japi and japi.YD_SetEventDamage)
    if type(setter) == "function" then
        local ok, result = pcall(setter, budget)
        if ok and result ~= false then
            report.amount = math.floor(budget + 0.5)
            if budget == 0 then return true end
            return
        end
    end
    if not boss.warned then
        boss.warned = true
        print("当前环境无法修正原生伤害，终局阶段仅按剩余生命触发")
    end
end

local function update_final(game, boss)
    local life = math.floor(jass.GetUnitState(boss.unit, jass.UNIT_STATE_LIFE))
    local maximum = jass.GetUnitState(boss.unit, jass.UNIT_STATE_MAX_LIFE)
    if (boss.phase or 1) == 1 and life <= math.floor(maximum * 70 / 100) then
        boss.phase, boss.introUntil = 2, game.now + 3
        record(game, boss, "phase", 2)
        field.effect(field.fx.ice, jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit))
        label(boss, "|cff77e7ff二阶段 · 冰雷交替，半血拆双印|r", boss.unit)
    end
    if not boss.sealsStarted and life <= maximum / 2 then
        boss.sealsStarted = true
        clear_label(boss)
        boss.introUntil = nil
        local x, y = jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit)
        local sealLife = math.floor(maximum * 2 / 100)
        for _, offset in ipairs({-280, 280}) do
            local seal = mark_target(game, x + offset, y, sealDuration + 1,
                offset < 0 and "左封印" or "右封印", false, sealLife)
            if seal then table.insert(boss.marks, seal) end
        end
        if #boss.marks == 2 then
            shield(boss, game.now + sealDuration)
            record(game, boss, "shield", sealLife)
            nearby(game, boss, sealDuration .. " 秒内击破左右封印，获得反制")
        else
            record(game, boss, "seal_failed", #boss.marks)
            clear_marks(boss)
        end
    elseif boss.shieldUntil then
        local remaining = boss.shieldUntil - game.now
        local left = update_mark(boss.marks[1], remaining)
        local right = update_mark(boss.marks[2], remaining)
        local broken = not left and not right
        if left ~= right and not boss.oneSeal and remaining > 0 then
            boss.oneSeal = true
            record(game, boss, "seal_left", 1)
            local mark = boss.marks[left and 1 or 2]
            mark.title = left and "|cffffd271仅剩左封印" or "|cffffd271仅剩右封印"
            update_mark(mark, remaining)
            field.effect(field.fx.reward, jass.GetUnitX(mark.unit), jass.GetUnitY(mark.unit))
        end
        if broken or game.now >= boss.shieldUntil then
            record(game, boss, broken and "broken" or "expired")
            release_shield(boss)
            clear_marks(boss)
            if broken then
                for _, player in ipairs(game.players) do player.counter = true end
                field.effect(field.fx.heal, jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit))
                field.notice("破盾成功 · 点反制或输入 -seal 抵消下一处危险区")
            else
                nearby(game, boss, "护盾超时消失，未获得反制")
            end
        end
    end
    if boss.phase == 2 and not boss.shieldUntil and life <= math.floor(maximum * 30 / 100) then
        boss.phase, boss.introUntil, boss.rageAt = 3, nil, game.now + 12
        record(game, boss, "phase", 3)
        boss.nextCast = math.min(boss.nextCast, game.now + 1)
        field.effect(field.fx.fire, jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit))
        nearby(game, boss, "三阶段 · 上下撤出双火圈，12 秒后狂暴")
    end
    if boss.phase == 3 and not boss.enraged then
        local remaining = math.ceil(boss.rageAt - game.now)
        if remaining > 0 then
            label(boss, "|cffff813b三阶段 · 狂暴倒计时 " .. remaining .. "秒|r", boss.unit)
        else
            boss.enraged, boss.introUntil = true, game.now + 3
            record(game, boss, "rage")
            boss.nextCast = math.min(boss.nextCast, game.now + 1)
            label(boss, "|cffff5544狂暴 · 火圈后追加落锤|r", boss.unit)
            field.effect(field.fx.thunderHit, jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit))
        end
    end
end

local function reinforcement(game, boss, count)
    local x, y = jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit)
    local rawcode = config.get_tier_units(game.tier).normalMeleeRawcode
    for index = 1, count do
        local unit = field.spawn(rawcode, x + 85 * index, y + 140, game.now + 12)
        if unit then
            jass.SetUnitVertexColor(unit, 255, 168, 92, 255)
            jass.IssuePointOrder(unit, "attack", x, y)
        end
    end
end

local function clear_warning(zone)
    clear_label(zone)
    for _, fx in ipairs(zone.markers) do field.release(fx) end
    zone.markers = {}
end

local function warning_label(zone, now)
    local cue = CIRCLE[zone.kind]
    if zone.kind == 1 and zone.sequence then cue = CHARGE_CUE end
    if not cue or zone.pulses <= 0 then return end
    local remaining = math.ceil(math.max(0, zone.due - now) * 4) / 4
    local hits = zone.pulses > 1 and " ×" .. zone.pulses or ""
    local order = zone.sequence and (zone.sequence .. ". ") or ""
    local color = zone.sequence and "|cffffdc9e" or cue[2]
    label(zone, string.format("%s%s%s %g秒%s|r", color, order, cue[1], remaining, hits))
end

local function sidestep(dx, dy, frost_on_right)
    if math.abs(dy) > 2 * math.abs(dx) then return frost_on_right and "向左躲" or "向左或右躲" end
    if math.abs(dx) > 2 * math.abs(dy) then return "向上或下躲" end
    if frost_on_right then return dx * dy > 0 and "向左上躲" or "向左下躲" end
    return dx * dy > 0 and "向左上或右下躲" or "向右上或左下躲"
end

local function warn_area(game, boss, x, y, kind, delay, sequence)
    local zone = {due = game.now + delay, id = boss.id, source = boss.unit, kind = kind, x = x, y = y, radius = 260, pulses = 1}
    zone.sequence = sequence
    if kind == 1 and sequence then zone.labelY = y - 95 end
    if sequence == 3 then zone.labelY = y + 120 end
    record(game, boss, "warning", kind)
    if kind == 2 or kind == 8 then zone.pulses = 3 end
    zone.markers = {}
    if kind == 1 then
        local dx, dy = x - jass.GetUnitX(boss.unit), y - jass.GetUnitY(boss.unit)
        if dx == 0 and dy == 0 then dx = 1 end
        local distance = math.sqrt(dx * dx + dy * dy)
        zone.dx, zone.dy, zone.radius = dx / distance * 175, dy / distance * 175, 145
        local angle = math.deg(math.atan(dy, dx))
        zone.angle = angle
        if boss.id == 1 and jass.SetUnitAnimationByIndex then jass.SetUnitAnimationByIndex(boss.unit, 6) end
        zone.points = {}
        for index = -3, 2 do
            zone.points[#zone.points + 1] = {x + index * zone.dx, y + index * zone.dy}
        end
        local outline = field.charge_outline(zone.points, zone.radius, delay)
        if outline then
            zone.markers = outline
        else
            for _, point in ipairs(zone.points) do
                zone.markers[#zone.markers + 1] = field.hold(field.fx.warningArrow, point[1], point[2], delay, angle)
            end
        end
    else
        zone.markers[1] = field.hold(field.fx.warningRing, x, y, delay + zone.pulses - 1)
    end
    warning_label(zone, game.now)
    table.insert(game.zones, zone)
    return zone
end

local function hits(zone, hero)
    if not zone.dx then return field.near(hero, zone.x, zone.y, zone.radius) end
    for _, point in ipairs(zone.points) do
        if field.near(hero, point[1], point[2], zone.radius) then return true end
    end
    return false
end

local function pulse(game, zone)
    if game.counter then
        game.counter = false
        record(game, zone, "counter", zone.kind)
        field.effect(field.fx.heal, zone.x, zone.y)
        local name = zone.dx and "冲锋" or CIRCLE[zone.kind][1]
        field.notice("天灾反制成功 · 已消除" .. name, nil, 2)
        zone.pulses = 0
        return
    end
    local model = zone.dx and field.fx.wolfDust or field.fx[CIRCLE[zone.kind][3]]
    if zone.dx then
        if zone.id == 1 and jass.SetUnitAnimationByIndex then jass.SetUnitAnimationByIndex(zone.source, 7) end
        -- 狼影沿六个判定点的中线运动，不移动首领本体。
        field.effect(field.fx.wolfSpirit, zone.x - zone.dx / 2, zone.y - zone.dy / 2, zone.angle)
        for _, point in ipairs(zone.points) do
            field.effect(model, point[1], point[2], zone.angle)
        end
    else
        field.effect(model, zone.x, zone.y)
    end
    local percent = ({[1] = 12, [2] = 5, [7] = 18, [8] = 5})[zone.kind]
    for _, player in ipairs(game.players) do
        if field.alive(player.hero) and hits(zone, player.hero) then
            local life = jass.GetUnitState(player.hero, jass.UNIT_STATE_MAX_LIFE)
            damage.deal(zone.source, player.hero, math.floor(life * percent / 100), nil, "zone." .. zone.kind)
        end
    end
    zone.pulses = zone.pulses - 1
    zone.due = game.now + 1
end

local function cast(game, boss, target)
    local id = boss.id
    record(game, boss, "cast", boss.phase)
    local x, y = jass.GetUnitX(target), jass.GetUnitY(target)
    if id == 3 or id == 6 then
        local mark = mark_target(game, x + 125, y, 7, id == 3 and "叛军战旗" or "复苏印记", id == 6)
        if mark then
            boss.marks = {mark}
            boss.markDeadline = game.now + 6
            nearby(game, boss, id == 3 and "拆红旗，阻止 3 名援军" or "破紫印，阻止 2 名援军", target)
        end
    elseif id == 4 then
        shield(boss, game.now + 3)
        record(game, boss, "shield", 0)
        label(boss, "|cffffd271岩甲无敌 3秒|r", boss.unit)
    elseif id == 5 then
        reinforcement(game, boss, 3)
        field.effect(field.fx.ring, jass.GetUnitX(boss.unit) + 170, jass.GetUnitY(boss.unit) + 140)
        nearby(game, boss, "拦截首领右上方的橙色援军", target)
    elseif id == 9 and boss.phase == 3 then
        -- 沿东西方向封路，保留南北两条退路。落锤固定在原目标点，不在读条中追踪。
        warn_area(game, boss, x - 180, y, 2, 1.75, 1)
        warn_area(game, boss, x + 180, y, 2, 2.25, 2)
        if boss.enraged then warn_area(game, boss, x, y, 7, 3.25, 3) end
    elseif id == 9 and boss.phase == 2 and boss.hammerNext then
        boss.hammerNext = false
        warn_area(game, boss, x, y, 7, 1.75, 1)
        warn_area(game, boss, x, y + 230, 8, 3, 2)
        nearby(game, boss, "冰雷 · 向下离开落锤和霜圈", target)
    elseif id == 1 or id == 9 then
        local line = warn_area(game, boss, x, y, 1, 1.75, id == 9 and 1 or nil)
        local text = "冲锋 · " .. sidestep(line.dx, line.dy, id == 9)
        if id == 9 then
            if boss.phase == 2 then boss.hammerNext = true end
            warn_area(game, boss, x + 180, y, 8, 3, 2)
            text = text .. "，再避开右侧霜圈"
        end
        nearby(game, boss, text, target)
    else
        warn_area(game, boss, x, y, id, 1.75)
        nearby(game, boss, tactics[id][2], target)
    end
end

local function interval(boss)
    local seconds = 13
    if boss.id == 9 then
        seconds = boss.enraged and 4.5 or (boss.phase == 3 and 6 or 7)
    elseif boss.id >= 7 then
        seconds = 9
    end
    -- 契约缩短两轮施法的间隔，不压缩预警和破印的反应时间。
    return boss.contract and math.max(4.5, seconds - 1.5) or seconds
end

---@param game table
function disaster.tick(game)
    for id = 1, 9 do
        local boss = game.bosses[id]
        if boss and field.alive(boss.unit) then
            if boss.introUntil and game.now >= boss.introUntil then
                clear_label(boss)
                boss.introUntil = nil
            end
            if id == 9 then
                update_final(game, boss)
            elseif boss.shieldUntil then
                local remaining = math.ceil(boss.shieldUntil - game.now)
                if remaining <= 0 then
                    record(game, boss, "expired")
                    release_shield(boss)
                    clear_label(boss)
                    field.effect(field.fx.hit, jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit))
                    nearby(game, boss, "岩甲已散，集中攻击")
                else
                    label(boss, "|cffffd271岩甲无敌 " .. remaining .. "秒|r", boss.unit)
                end
            end
            if boss.markDeadline then
                local remaining = boss.markDeadline - game.now
                local active = update_mark(boss.marks[1], remaining)
                if not active or remaining <= 0 then
                    if active then
                        reinforcement(game, boss, id == 3 and 3 or 2)
                        nearby(game, boss, "援军从首领右上方入场")
                    else
                        field.effect(field.fx.reward, jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit))
                    end
                    clear_marks(boss)
                    boss.markDeadline = nil
                end
            end
            if game.now >= boss.nextCast then
                for offset = 1, #game.players do
                    local index = ((boss.targetIndex or 0) + offset - 1) % #game.players + 1
                    local hero = game.players[index].hero
                    if field.alive(hero) and field.near(hero, jass.GetUnitX(boss.unit), jass.GetUnitY(boss.unit), 1150) then
                        boss.targetIndex = index
                        boss.nextCast = game.now + interval(boss)
                        cast(game, boss, hero)
                        break
                    end
                end
            end
        elseif boss then
            clear_label(boss)
            clear_marks(boss)
            release_shield(boss)
        end
    end
    for index = #game.zones, 1, -1 do
        local zone = game.zones[index]
        if not field.alive(zone.source) then
            clear_warning(zone)
            table.remove(game.zones, index)
        elseif game.now >= zone.due then
            pulse(game, zone)
            if zone.pulses == 0 then
                clear_warning(zone)
                table.remove(game.zones, index)
            end
        end
        if zone.pulses > 0 and game.zones[index] == zone then warning_label(zone, game.now) end
    end
end

---@param game table
---@param id integer
function disaster.remove(game, id)
    local boss = game.bosses[id]
    if not boss then return end
    for i = #game.zones, 1, -1 do
        if game.zones[i].source == boss.unit then
            clear_warning(game.zones[i])
            table.remove(game.zones, i)
        end
    end
    clear_label(boss)
    clear_marks(boss)
    release_shield(boss)
    game.bosses[id] = nil
end

JiuDou.publish("gameplay.adventure.disaster", disaster)
return disaster
