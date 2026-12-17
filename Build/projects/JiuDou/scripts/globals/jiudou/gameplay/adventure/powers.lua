--- 各玩家独立的天灾槽、遗物和连杀。额外打击在调度帧执行，避免在受伤回调中递归结算。
local jass = J.Common
local field = JiuDou.module("gameplay.adventure.field")
local stats = JiuDou.module("gameplay.hero.stats")
local config = JiuDou.module("gameplay.monster.config")
local powers = {}
powers.names = {"狼影追猎", "熔岩烙印", "胜利战旗", "破甲追击", "军团援军", "复苏脉冲", "幽冥落锤", "极寒冰爆"}
powers.hints = {
    "连击同一目标3次，狼影扑击", "施法后留下3秒熔岩", "击杀精英，队友获战旗加速",
    "连击3次后每击追加穿刺", "每20连杀召来援军", "击杀精英恢复全队生命",
    "施法后延迟落锤", "每3次普攻引发范围冰爆",
}
local catalog = JiuDou.module("gameplay.adventure.catalog")
local rogue = JiuDou.module("gameplay.rogue.main")
local random = JiuDou.core.random
powers.relics = JiuDou.module("gameplay.adventure.catalog.items")

---@param state table
---@param id integer
---@return integer|nil
local function index_of(state, id)
    for index, value in ipairs(state) do
        if value == id then return index end
    end
end

local function has(state, id)
    return index_of(state.powers, id) ~= nil
end

local function owns(state, id)
    if state.collected then return state.collected[id] end
    return index_of(state.relics, id) ~= nil
end

local function linked(s, id)
    return s.bonds and s.bonds[id]
end

-- 结算摘要限制宽度；云档只保存本局真正激活过的组合。
function powers.result(state)
    if not state then return {powers="",relics="",bonds=""} end
    local names, items, groups, seen, bonds = {}, {}, {}, {}, {}
    for _,id in ipairs(state.powers) do names[#names+1]=powers.names[id] end
    for _,id in ipairs(state.relics) do
        items[#items+1]=catalog.items[id][1]
        seen[id]=true
    end
    for id,info in ipairs(catalog.bonds) do
        if catalog.complete(seen,id) then groups[#groups+1]=info[1] bonds[id]=true end
    end
    return {powers=table.concat(names,"、"), powerIds={table.unpack(state.powers)}, duplicateRelics=state.duplicateRelics or 0,
        pickups=state.pickups or 0, relic18At=state.relic18At,
        relics=#items<=2 and table.concat(items,"、") or #items.."/36",
        bonds=#groups<=1 and table.concat(groups) or #groups.."组", catalog=catalog.encode(seen,bonds)}
end

function powers.inventory(state)
    local result=powers.result(state)
    return result.relics .. (result.bonds~="" and " / 羁绊·"..result.bonds or "")
end

---@param state table
---@return string
function powers.describe(state)
    local names = {}
    for _, id in ipairs(state.powers) do names[#names + 1] = powers.names[id] end
    if #state.relics > 0 then names[#names + 1] = powers.inventory(state) end
    return table.concat(names, " / ")
end

---@param state table
---@param id integer
function powers.unlock(state, id)
    if not powers.names[id] or state.unlocked[id] then return end
    state.unlocked[id] = true
    state.revision = state.revision + 1
    local message = "解锁 " .. powers.names[id] .. " · " .. powers.hints[id]
    if #state.powers < 3 then
        table.insert(state.powers, id)
        message = message .. "（已装备）"
    else
        message = message .. "（点右下天灾或输入 -p" .. id .. " 替换）"
    end
    field.notice(message, state.id)
end

-- 狼影与猎手共用一个追击。换装仅扣除当次排队时实际拥有的部分。
local function cancel_hunt(state, key)
    local hunt = state.attacks.hunt
    if not hunt then return end
    hunt[key] = 0
    hunt.scale = hunt.wolf + hunt.hunter
    if hunt.scale == 0 then state.attacks.hunt = nil end
end

-- 战旗不叠加，撤下一个玩家的旗帜后保留其他玩家仍有效的时长。
local function cancel_banner(state)
    for _, ally in ipairs(state.bannerTargets or {}) do
        local remaining = nil
        if ally.banners then
            ally.banners[state.id] = nil
            for _, expires in pairs(ally.banners) do remaining = math.max(remaining or 0, expires) end
        end
        if ally.buffs["adventure.banner"] and not remaining then
            stats.clear_source(ally.hero, "adventure.banner")
        end
        ally.buffs["adventure.banner"] = remaining
    end
    state.bannerTargets = nil
end

local function cancel_power(state, id)
    if id == 1 then cancel_hunt(state, "wolf")
    elseif id == 2 then state.attacks.fire = nil
    elseif id == 3 then cancel_banner(state)
    elseif id == 4 then state.attacks.pierce = nil
    elseif id == 5 and state.army then
        field.remove(state.army)
        state.army = nil
    elseif id == 7 then state.attacks.hammer = nil
    elseif id == 8 then state.attacks.ice = nil end
end

--- 选中已装备能力即卸下，满槽替换最早装备的一项。已开始的冷却不因重装重置。
---@param state table
---@param id integer
function powers.toggle(state, id)
    if not state.unlocked[id] then return end
    local slot = index_of(state.powers, id)
    if slot then
        cancel_power(state, table.remove(state.powers, slot))
    else
        if #state.powers == 3 then cancel_power(state, table.remove(state.powers, 1)) end
        table.insert(state.powers, id)
    end
    state.revision = state.revision + 1
end

-- 单件和组合只在第一次获得时激活，集中投影一次，避免多次重建英雄属性。
local function add(s, values)
    for key,value in pairs(values or {}) do s.bonus[key]=(s.bonus[key] or 0)+value end
end

function powers.collect(s,id)
    local item=catalog.items[id]
    if not item or s.collected[id] then return false end
    s.bonus,s.bonds=s.bonus or {},s.bonds or {}
    s.collected[id]=true
    s.relics[#s.relics+1]=id
    s.revision=s.revision+1
    add(s,item[3])
    local unlocked={}
    for _,k in ipairs(catalog.related[id]) do
        if not s.bonds[k] and catalog.complete(s.collected,k) then
            local row=catalog.bonds[k]
            s.bonds[k]=true
            add(s,row[4])
            unlocked[#unlocked+1]=row[1]
        end
    end
    local n=#s.relics
    for _,m in ipairs(catalog.milestones) do
        if n==m[1] then
            add(s,m[3])
            if n==6 then rogue.grant_refresh_count(s.id,1)
            elseif n==12 then rogue.grant_offer(s.id)
            elseif n==18 then s.rarePending=true end
            field.notice("遗物收集 "..n.." · "..m[2],s.id)
        end
    end
    stats.set_source(s.hero,"relic.collection",s.bonus)
    field.notice("遗物 "..n.."/36 · "..item[1]..(#unlocked>0 and "  激活 "..table.concat(unlocked,"、") or ""),s.id)
    field.effect(field.fx.reward,jass.GetUnitX(s.hero),jass.GetUnitY(s.hero))
    return true
end

local function every(s,key,n)
    s.tally=s.tally or {}
    s.tally[key]=((s.tally[key] or 0)+1)%n
    return s.tally[key]==0
end

local function buff(state, name, values, expires)
    stats.set_source(state.hero, name, values)
    state.buffs[name] = expires
end

local STREAK_WINDOW = 5
local STREAK_SOURCE = "adventure.fury"
local starting_stage = {id = 0, title = "连杀中", attackSpeed = 0}
local streak_stages = {
    [10] = {id = 10, title = "初露锋芒", attackSpeed = 30, ring = true},
    [30] = {id = 30, title = "势不可挡", attackSpeed = 60, ring = true},
    [50] = {id = 50, title = "锋芒毕露", attackSpeed = 90, bursts = 1},
    [100] = {id = 100, title = "狂热", attackSpeed = 120, ring = true, bursts = 2},
    [200] = {id = 200, title = "横扫九域", attackSpeed = 150, bursts = 3, thunder = true},
}

function powers.streak_status(state, now)
    if not state or state.streak <= 0 or now >= state.expires then return end
    return state.streak, state.streakStage or starting_stage, state.expires - now, STREAK_WINDOW
end

function powers.clear_streak(state)
    state.streak, state.expires = 0, 0
    if state.streakStage then
        state.streakStage = nil
        stats.clear_source(state.hero, STREAK_SOURCE)
    end
end

local function advance_streak(game, state, info)
    if game.frozen or not field.alive(state.hero) then
        powers.clear_streak(state)
        return 0
    end
    if game.now >= state.expires then powers.clear_streak(state) end
    local count = state.streak + 1
    state.streak, state.expires = count, game.now + STREAK_WINDOW
    local stage = streak_stages[count]
    if not stage then return count end
    state.streakStage = stage
    stats.set_source(state.hero, STREAK_SOURCE, {attack_speed_percent = stage.attackSpeed})
    field.notice(string.format("%d 连杀　%s · 攻速 +%d%%", count, stage.title, stage.attackSpeed), state.id)
    if stage.ring then field.effect(field.fx.ring, info.x, info.y) end
    local bursts = stage.bursts or 0
    for i = 1, bursts do
        local angle = 2 * math.pi * i / bursts
        field.effect(stage.thunder and field.fx.thunderHit or field.fx.reward,
            info.x + math.cos(angle) * 96, info.y + math.sin(angle) * 96)
    end
    return count
end

---@param game table
---@param state table
---@param info table
function powers.kill(game, state, info)
    state.kills = state.kills + 1
    local streak = advance_streak(game, state, info)
    if owns(state,23) and every(state,"lava",linked(state,15) and 4 or 6) then
        state.attacks.lava={due=game.now,x=info.x,y=info.y,model=field.fx.fire,radius=linked(state,15) and 360 or 240,scale=7,count=1}
    end
    if linked(state,7) and every(state,"spring",8) then field.heal(state.hero, 12, "bond.spring") end
    if owns(state, 5) and state.kills % 10 == 0 then field.heal(state.hero, 6, "relic.seed") end
    if streak > 0 and has(state, 5) and streak % 20 == 0 and game.now >= state.nextArmy then
        state.nextArmy = game.now + 12
        local unit = field.spawn(config.get_tier_units(game.tier).normalMeleeRawcode,
            info.x, info.y, game.now + 10, jass.Player(state.id))
        if unit then
            state.army = unit
            jass.SetUnitVertexColor(unit, 120, 200, 255, 210)
            jass.IssuePointOrder(unit, "attack", jass.GetUnitX(state.hero), jass.GetUnitY(state.hero))
        end
    end
    if info.kind == "elite" then
        for _, ally in ipairs(game.players) do
            if has(state, 3) then
                state.bannerTargets = game.players
                ally.banners = ally.banners or {}
                ally.banners[state.id] = game.now + 8
                buff(ally, "adventure.banner", {attack_speed_percent = 25}, game.now + 8)
            end
            if has(state, 6) then field.heal(ally.hero, 12, "power.pulse", state.hero) end
        end
        if has(state, 3) then field.effect(field.fx.reward, info.x, info.y) end
    end
end

--- 同类被动每个逻辑帧最多排入一次。
local function schedule(state, name, now, x, y, model, radius, scale, delay, count)
    if state.attacks[name] then return end
    state.attacks[name] = {
        due = now + (delay or 0), x = x, y = y, model = model, radius = radius,
        scale = scale, count = count or 1,
    }
    return state.attacks[name]
end

---@param game table
---@param report table
function powers.damage(game, report)
    if report.synthetic or (report.amount and report.amount <= 0) then return end
    local defender = game.byHero[report.target]
    if defender and linked(defender,8) then defender.mountain=true end
    if defender and owns(defender,33) and game.now >= (defender.thornAt or 0)
        and every(defender,"thorn",linked(defender,20) and 5 or 8) then
        defender.thornAt=game.now+2
        schedule(defender,"thorn",game.now,jass.GetUnitX(defender.hero),jass.GetUnitY(defender.hero),field.fx.hit,320,9)
        if linked(defender,26) then field.heal(defender.hero,5,"bond.thorn") end
    end
    if defender and owns(defender, 6) and game.now >= defender.nextReflect then
        defender.nextReflect = game.now + 3
        local hero = defender.hero
        schedule(defender, "reflect", game.now, jass.GetUnitX(hero), jass.GetUnitY(hero),
            field.fx.hit, 350, owns(defender, 5) and 18 or 6)
        if owns(defender, 5) then field.heal(hero, 5, "bond.reflect") end
    end
    local state = game.byHero[report.source]
    if not state or jass.GetPlayerId(jass.GetOwningPlayer(report.target)) ~= 12 then return end
    if report.origin=="skill.A0W4" or report.origin=="skill.A0W2.clone" or report.origin=="skill.A0E4" then
        local x,y=jass.GetUnitX(report.target),jass.GetUnitY(report.target)
        if owns(state,30) and every(state,"beast",linked(state,18) and 3 or 5) then
            schedule(state,"beast",game.now,x,y,field.fx.hit,240,linked(state,18) and 10 or 5)
        end
        if owns(state,32) and every(state,"nest",8) then field.heal(state.hero,4,"relic.nest") end
        if linked(state,25) and every(state,"beastBolt",4) then schedule(state,"beastBolt",game.now,x,y,field.fx.bolt,240,7) end
    end
    if not report.isBasicAttack then return end
    local same = state.last == report.target
    state.last = report.target
    state.hits = state.hits + 1
    state.combo = same and state.combo + 1 or 1
    local x, y = jass.GetUnitX(report.target), jass.GetUnitY(report.target)
    if linked(state,5) and state.frostReady then
        if schedule(state,"frost",game.now,x,y,field.fx.ice,310,14) then state.frostReady=false end
    end
    if linked(state,6) and state.combo%5==0 then schedule(state,"quake",game.now,x,y,field.fx.hit,210,26) end
    if linked(state,9) and every(state,"charge",4) then state.charged=true end
    if owns(state,19) and every(state,"shock",6) then schedule(state,"shock",game.now,x,y,field.fx.hit,250,7) end
    if owns(state,20) and every(state,"arrow",5) then
        schedule(state,"arrow",game.now,x,y,field.fx.hit,linked(state,13) and 350 or 80,9)
        if linked(state,27) then schedule(state,"split",game.now,x,y,field.fx.ring,245,5) end
    end
    if state.combo % 3 == 0 and (has(state, 1) or owns(state, 3)) then
        local wolf, hunter = has(state, 1) and 16 or 0, owns(state, 3) and 8 or 0
        local hit = schedule(state, "hunt", game.now, x, y, field.fx.wolf, 230, wolf + hunter)
        if hit then hit.wolf, hit.hunter = wolf, hunter end
    end
    if has(state, 4) and state.combo >= 3 then
        schedule(state, "pierce", game.now, x, y, field.fx.hit, 140, 8)
    end
    if has(state, 8) and state.hits % 3 == 0 then
        schedule(state, "ice", game.now, x, y, field.fx.ice, 285, 11)
    end
    if owns(state,1) and state.hits%4==0 then
        local double=linked(state,1)
        local hit=schedule(state,"bolt",game.now,x,y,field.fx.bolt,340,9,0,double and 2 or 1)
        if hit then hit.double=double end
    end
    if linked(state,11) and random.next_integer(state.proc,1,100)<=15 then
        schedule(state,"wind",game.now,x,y,field.fx.bolt,260,7)
    end
    if owns(state, 4) then
        schedule(state, "splash", game.now, x, y, field.fx.hit, 200, owns(state, 3) and 7 or 3)
    end
end

---@param state table
---@param now number
---@param x number
---@param y number
function powers.cast(state, now, x, y)
    if linked(state,4) and every(state,"burn",3) then schedule(state,"burn",now,x,y,field.fx.fire,280,10,0,3) end
    if linked(state,5) then state.frostReady=true end
    if state.mountain and schedule(state,"mountain",now,jass.GetUnitX(state.hero),jass.GetUnitY(state.hero),field.fx.hit,420,18) then
        state.mountain=false
    end
    if state.charged and schedule(state,"charged",now,x,y,field.fx.bolt,320,14,0,2) then state.charged=false end
    if owns(state,25) and every(state,"crystal",4) then
        schedule(state,"crystal",now,x,y,field.fx.ice,300,8,0,linked(state,16) and 2 or 1)
    end
    if owns(state,31) and every(state,"spirit",4) then
        schedule(state,"spirit",now,x,y,field.fx.wolf,275,11)
        if linked(state,19) then field.heal(state.hero,6,"bond.spirit") end
    end
    if owns(state,34) and every(state,"arcane",5) then
        schedule(state,"arcane",now,x,y,field.fx.ring,280,9,0,linked(state,21) and 3 or 1)
    end
    if #state.relics>=24 and every(state,"ancient",4) then schedule(state,"ancient",now,x,y,field.fx.thunderHit,380,12,0,3) end
    if has(state, 2) then schedule(state, "fire", now, x, y, field.fx.fire, 260, 7, 0, 3) end
    if has(state, 7) then schedule(state, "hammer", now, x, y, field.fx.hit, 320, 25, 1) end
    if owns(state, 2) then schedule(state, "echo", now, x, y, field.fx.ring, 275, 9, 0.5) end
end

local attack_order = {"reflect", "hunt", "pierce", "ice", "bolt", "splash", "fire", "hammer", "echo",
    "frost","quake","burn","mountain","charged","shock","arrow","split","wind","lava","crystal",
    "thorn","beast","beastBolt","spirit","arcane","ancient","storm"}
local BANNER_SOURCE = "adventure.banner"

local function attack_origin(name, attack)
    if name == "hunt" then
        if attack.wolf == 0 then return "relic.hunt" end
        return attack.hunter > 0 and "power.hunt+relic.hunt" or "power.hunt"
    elseif name == "bolt" then return attack.double and "bond.bolt" or "relic.bolt"
    elseif name == "splash" then return attack.scale == 7 and "bond.splash" or "relic.splash"
    elseif name == "reflect" then return attack.scale == 18 and "bond.reflect" or "relic.reflect"
    elseif name == "echo" then return "relic.echo" end
    if name=="pierce" or name=="fire" or name=="ice" or name=="hammer" then return "power."..name end
    return "relic." .. name
end

function powers.stop(state)
    cancel_banner(state)
    cancel_power(state, 5)
    stats.clear_source(state.hero, "relic.collection")
    powers.clear_streak(state)
    if state.buffs[BANNER_SOURCE] then stats.clear_source(state.hero, BANNER_SOURCE) end
    state.attacks, state.buffs, state.banners = {}, {}, nil
end

---@param state table
---@param now number
function powers.tick(state, now)
    if state.streak > 0 and (now >= state.expires or not field.alive(state.hero)) then
        powers.clear_streak(state)
    end
    if state.buffs[BANNER_SOURCE] and now >= state.buffs[BANNER_SOURCE] then
        stats.clear_source(state.hero, BANNER_SOURCE)
        state.buffs[BANNER_SOURCE], state.banners = nil, nil
    end
    if state.rarePending and rogue.grant_specialized(state.id) then state.rarePending=nil end
    for _, name in ipairs(attack_order) do
        local attack = state.attacks[name]
        if attack and now >= attack.due then
            attack.count = attack.count - 1
            attack.due = now + 1
            if attack.count == 0 then state.attacks[name] = nil end
            if name=="bolt" or name=="wind" then
                if linked(state,12) and every(state,"storm",10) then
                    schedule(state,"storm",now,attack.x,attack.y,field.fx.thunderHit,460,12,0,4)
                end
                if name=="bolt" and linked(state,10) and random.next_integer(state.proc,1,100)<=40 then
                    JiuDou.gameplay.domain.main.relic_effect(state.hero,attack.x,attack.y,false)
                end
                if name=="bolt" and linked(state,23) and now>=(state.frostAt or 0) then
                    state.frostAt=now+3
                    JiuDou.gameplay.domain.main.relic_effect(state.hero,attack.x,attack.y,true)
                end
            elseif name=="crystal" then
                if linked(state,16) then JiuDou.gameplay.domain.main.relic_effect(state.hero,attack.x,attack.y,true) end
                if linked(state,24) then field.burst(state.hero,attack.x,attack.y,300,6,6,field.fx.fire,nil,"bond.shatter") end
            end
            field.burst(state.hero, attack.x, attack.y, attack.radius, 6, attack.scale,
                attack.model, nil, attack_origin(name, attack))
        end
    end
end

JiuDou.publish("gameplay.adventure.powers", powers)
return powers
