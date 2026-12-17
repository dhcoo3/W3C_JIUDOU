--- 单局限时事件与悬赏。独立随机序列，团队共享一个目标，奖励按玩家分别结算。
local jass = J.Common
local random = JiuDou.core.random
local config = JiuDou.module("gameplay.monster.config")
local field = JiuDou.module("gameplay.adventure.field")
local domain = JiuDou.module("gameplay.domain.main")
local rogue = JiuDou.module("gameplay.rogue.main")
local gold = JiuDou.module("gameplay.gold.main")
local challenge = {}
local minutes = {7.5, 10.5, 16.5, 19.5, 22.5}
local active
local extra = {
    [5] = {"贪婪契约", "全员同意后，下位首领强化", "签约", "击败后每人获两次精英必掉"},
    [6] = {"旅商来访", "限购一次 · 精英必掉遗物", "购买  600 金", "下次击杀有未收集遗物的精英必掉"},
    [7] = {"命运试炼", "不施法击杀 8 个敌人", "接受试炼", "限时完成获精英必掉和 300 金"},
}
local function eligible(player)
    return jass.GetPlayerSlotState(jass.Player(player.id)) == jass.PLAYER_SLOT_STATE_PLAYING
end
local labels = {"追宝·击败金色逃兵", "祭坛·靠近后点献祭", "守卫·击败紫色精英", "裂隙·清除援军"}
local bounties = {"悬赏·猎杀精英", "悬赏·连杀", "悬赏·区域清剿"}

---@param game table
function challenge.init(game)
    active = game
    game.windows, game.prizes = {}, {}
    -- 每局抽取两类场地奇遇，再将契约、旅商与试炼混排。避开首领和开局教学。
    local pool = {1, 2, 4}
    game.draws = {5, 6, 7}
    for _ = 1, 2 do
        table.insert(game.draws, table.remove(pool, random.next_integer(game.rng, 1, #pool)))
    end
    for i = #game.draws, 2, -1 do
        local j = random.next_integer(game.rng, 1, i)
        game.draws[i], game.draws[j] = game.draws[j], game.draws[i]
    end
    for _, state in ipairs(game.players) do state.eventRev = 0 end
    for i, minute in ipairs(minutes) do
        game.windows[i] = minute * 60 + random.next_integer(game.rng, -15, 10)
    end
    game.window = 1
    game.nextBounty = 55
end

local function finish(game, success)
    local quest = game.quest
    game.quest = nil
    for _, state in ipairs(game.players) do state.eventRev = state.eventRev + 1 end
    if quest.marker then jass.DestroyEffect(quest.marker) end
    for _, unit in ipairs(quest.units) do field.remove(unit) end
    domain.set_objective("")
    game.nextBounty = game.now + random.next_integer(game.rng, 45, 75)
    if success then
        for _, state in ipairs(game.players) do
            if quest.bounty then
                gold.add(state.id, 75, "adventure.bounty")
                domain.on_bounty(state.id)
            elseif quest.kind == 1 then
                gold.add(state.id, 200, "adventure.treasure")
            elseif quest.kind == 4 then
                JiuDou.gameplay.adventure.main.grant_relic(state.id)
            else
                rogue.grant_refresh_count(state.id, 1)
            end
        end
        local rewards = {"金币 +200", "强化刷新 +1", "强化刷新 +1", "精英遗物必掉 +1"}
        field.notice("完成 " .. quest.label .. "　" .. (quest.bounty and "金币 +75" or rewards[quest.kind]))
    end
end

local function choose_anchor(game)
    local candidates = {}
    for _, player in ipairs(game.players) do
        if field.alive(player.hero) then candidates[#candidates + 1] = player.hero end
    end
    return candidates[random.next_integer(game.rng, 1, #candidates)]
end

local function open_event(game, kind)
    local anchor = choose_anchor(game)
    if not anchor then return end
    local x, y = jass.GetUnitX(anchor), jass.GetUnitY(anchor)
    for index = 0, 7 do
        local angle = index * math.pi / 4
        local tx, ty = x + 450 * math.cos(angle), y + 450 * math.sin(angle)
        if not jass.IsTerrainPathable(tx, ty, jass.PATHING_TYPE_WALKABILITY) then
            x, y = tx, ty
            break
        end
    end
    local spec = extra[kind]
    local quest = {kind = kind, label = spec and spec[1] or labels[kind], x = x, y = y,
        untilTime = game.now + 30, units = {}, decisions = {}, progress = {}}
    for _, state in ipairs(game.players) do state.eventRev = state.eventRev + 1 end
    game.quest = quest
    if spec then
        quest.target = math.floor(game.now / 180) + 1
        field.notice("限时 30 秒 · " .. spec[1] .. "　点顶部奇遇查看")
        return
    elseif kind == 2 then
        quest.marker = jass.AddSpecialEffect("Abilities\\Spells\\Human\\MassTeleport\\MassTeleportTarget.mdl", x, y)
        field.notice("靠近祭坛后点右侧献祭，消耗当前生命的20%，全队获得一次强化刷新。")
    else
        local tier = config.get_tier_units(game.tier)
        local rawcode = kind == 3 and tier.eliteRawcode or tier.normalMeleeRawcode
        for i = 1, (kind == 4 and 9 or 1) do
            local unit = field.spawn(rawcode, x + i * 45, y, quest.untilTime + 1)
            if unit then
                table.insert(quest.units, unit)
                jass.SetUnitScale(unit, 1.5, 1.5, 1.5)
                jass.SetUnitVertexColor(unit, 255, kind == 1 and 210 or 60, kind == 1 and 30 or 255, 255)
                if kind == 1 then jass.SetUnitMoveSpeed(unit, 255) end
            end
        end
        if #quest.units == 0 then finish(game, false) return end
    end
    jass.PingMinimapEx(x, y, 5, 255, 195, 40, true)
    field.notice("限时奇遇　" .. quest.label .. " · 30秒")
end

---@param game table
---@param player table
function challenge.sacrifice(game, player)
    local quest = game.quest
    if not quest or quest.bounty or quest.kind ~= 2 or quest.decisions[player.id] or not field.alive(player.hero) then return end
    if not field.near(player.hero, quest.x, quest.y, 350) then
        field.notice("请靠近祭坛后再献祭", player.id)
        return
    end
    local hero = player.hero
    local life = jass.GetUnitState(hero, jass.UNIT_STATE_LIFE)
    jass.SetUnitState(hero, jass.UNIT_STATE_LIFE, math.max(1, life - math.floor(life / 5)))
    finish(game, true)
end

---@param game table
---@param info table
function challenge.kill(game, info)
    local quest = game.quest
    if info.kind == "boss" and game.prizes[info.blockId] then
        game.prizes[info.blockId] = nil
        for _, player in ipairs(game.players) do
            if eligible(player) then player.pending = player.pending + 2 end
        end
        field.notice("贪婪契约达成 · 每人获得两次精英必掉")
    end
    if not quest or not game.byId[info.playerId] then return end
    local id = info.playerId
    if not quest.bounty and quest.kind == 7 and quest.decisions[id] == "accepted" then
        local n = quest.progress[id] + 1
        quest.progress[id] = n
        if n >= 8 then
            quest.decisions[id] = "won"
            game.byId[id].pending = game.byId[id].pending + 1
            gold.add(id, 300, "adventure.trial")
            field.notice("试炼达成 · 精英遗物必掉 +1，金币 +300", id)
        end
    end
    if not quest.bounty then return end
    if quest.kind == 1 and info.kind ~= "elite" then return end
    if quest.kind == 3 and info.blockId ~= quest.block then return end
    if quest.kind == 2 then
        if game.now > quest.last + 5 then quest.count = 0 end
        quest.last = game.now
    end
    quest.count = quest.count + 1
    if quest.count >= quest.goal then finish(game, true) end
end

local function open_bounty(game)
    local hero = choose_anchor(game)
    if not hero then return end
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    local block = 1
    for _, entry in ipairs(config.BLOCKS) do
        local region = entry.region
        if x >= region.minX and x <= region.maxX and y >= region.minY and y <= region.maxY then
            block = entry.id
            break
        end
    end
    local kind = random.next_integer(game.rng, 1, 3)
    local label = bounties[kind]
    local region = config.get_block(block).region
    if kind == 3 then label = label .. block .. "区" end
    game.quest = {
        bounty = true, kind = kind, label = label, units = {}, block = block, count = 0,
        x = (region.minX + region.maxX) / 2, y = (region.minY + region.maxY) / 2,
        goal = ({2, 15, 20})[kind], last = game.now, untilTime = game.now + 30,
    }
    field.notice(label .. " · 30秒内完成，全队每人 +75 金币")
end

---@param game table
function challenge.tick(game)
    local now = game.now
    local due = game.windows[game.window]
    if due and now >= due then
        if game.quest then finish(game, false) end
        local kind = game.draws[game.window]
        game.window = game.window + 1
        open_event(game, kind)
    elseif not game.quest and now < 1410 and now >= game.nextBounty and (not due or due > now + 30)
        and now % 180 < 130 and now % 180 > 15 then
        open_bounty(game)
    end
    local quest = game.quest
    if not quest then return end
    if not quest.bounty and quest.kind ~= 2 and not extra[quest.kind] then
        local alive = 0
        for _, unit in ipairs(quest.units) do
            if field.alive(unit) then alive = alive + 1 end
        end
        if alive == 0 then finish(game, true) return end
        if quest.kind == 1 and now % 3 == 0 then
            local angle = random.next_integer(game.rng, 0, 11) * math.pi / 6
            jass.IssuePointOrder(quest.units[1], "move", quest.x + 540 * math.cos(angle), quest.y + 540 * math.sin(angle))
        end
    end
    if now >= quest.untilTime then finish(game, false) return end
    if quest.bounty and quest.kind == 2 and now > quest.last + 5 then quest.count = 0 end
    local progress = quest.bounty and (" " .. quest.count .. "/" .. quest.goal) or ""
    domain.set_objective(quest.label .. progress .. " " .. math.ceil(quest.untilTime - now) .. "秒")
end

---@param game table
function challenge.on_spell(id)
    local quest = active and active.quest
    if quest and quest.kind == 7 and quest.decisions[id] == "accepted" then
        quest.decisions[id] = "failed"
        field.notice("施法中断试炼", id)
    end
end

local status = {accepted="已接受", failed="试炼中断", won="挑战完成", passed="已放弃", bought="已兑换"}
local rewards = {"击败逃兵 · 全队 +200 金","献祭当前生命 20% · 全队刷新 +1",
                 "击败精英 · 全队刷新 +1","击败援军 · 全队精英必掉 +1"}
function challenge.view(id)
    local game, q = active, active and active.quest
    local p = game and game.byId[id]
    if not p then return end
    local view = {title="奇遇", options={}, revision=p.eventRev}
    if not q or q.bounty then
        local due = game.windows[game.window]
        view.info = due and ("下次奇遇 · " .. math.ceil(due - game.now) .. " 秒") or "本局奇遇已结束"
        return view
    end
    local spec, decision = extra[q.kind], q.decisions[id]
    view.title = q.label .. "  " .. math.ceil(q.untilTime-game.now) .. "秒"
    view.info = spec and spec[2] or rewards[q.kind]
    if decision then
        view.info = status[decision] .. (q.kind == 7 and ("  " .. (q.progress[id] or 0) .. "/8") or "")
    elseif spec or q.kind == 2 then
        view.pending = true
        view.options = {
            {label=spec and spec[3] or "靠近后献祭", detail=spec and spec[4] or "需要距离祭坛 350 以内"},
            {label="放弃本次",detail="不消耗资源"},
        }
    else
        view.info = rewards[q.kind]
    end
    return view
end

function challenge.apply(id, rev, index)
    local game, q = active, active and active.quest
    local p = game and game.byId[id]
    if not p or not eligible(p) or not q or q.bounty or not field.alive(p.hero)
        or p.eventRev ~= rev or q.decisions[id] or (index ~= 1 and index ~= 2)
        or (not extra[q.kind] and q.kind ~= 2) then return false end
    if index == 2 then
        q.decisions[id] = "passed"
        if q.kind == 5 then finish(game, false) field.notice("队伍未签订契约") end
    elseif q.kind == 2 then
        challenge.sacrifice(game,p)
        return game.quest == nil
    elseif q.kind == 5 then
        q.decisions[id] = "accepted"
        for _, other in ipairs(game.players) do
            if eligible(other) and not q.decisions[other.id] then
                p.eventRev = p.eventRev + 1
                return true, "等待队友同意"
            end
        end
        local ok = JiuDou.gameplay.adventure.disaster.set_contract(q.target)
        if ok then game.prizes[q.target] = true end
        finish(game,false)
        if ok then field.notice("贪婪契约 · 第 " .. q.target .. " 位首领强化") end
        return not not ok
    elseif q.kind == 6 then
        if p.collected then
            local missing = 0
            for i=1,#JiuDou.gameplay.adventure.powers.relics do
                if not p.collected[i] and not p.drops[i] then missing = missing + 1 end
            end
            if missing <= p.pending then return false,"没有需要额外必掉的遗物" end
        end
        if not gold.adjust_sync(id,-600,"adventure.merchant") then return false,"金币不足" end
        q.decisions[id], p.pending = "bought", p.pending+1
    else
        q.decisions[id],q.progress[id] = "accepted",0
    end
    p.eventRev = p.eventRev+1
    return true
end

function challenge.summary()
    if not active then return "-" end
    local q = active.quest
    local fields = {tostring(active.window), q and ((q.bounty and "b" or "q") .. q.kind) or "-"}
    for i = 1,9 do if active.prizes[i] then fields[#fields+1] = "c"..i end end
    for _,p in ipairs(active.players) do
        local action = q and q.decisions and q.decisions[p.id] or "-"
        fields[#fields+1] = table.concat({p.id,p.eventRev,action,
            q and q.progress and q.progress[p.id] or 0}, "/")
    end
    return table.concat(fields,",")
end

function challenge.stop(game)
    active = nil
    if game.quest then finish(game, false) end
end

JiuDou.publish("gameplay.adventure.challenge", challenge)
return challenge
