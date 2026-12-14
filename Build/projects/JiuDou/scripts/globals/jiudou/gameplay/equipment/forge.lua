--- 锻造台。view 仅读取原生库存，所有写操作必须来自同步命令或同步时钟。
local jass = J.Common
local cfg = JiuDou.config.equipment
local store = JiuDou.module("gameplay.equipment.instance")
local transaction = JiuDou.module("gameplay.equipment.transaction")
local generator = JiuDou.module("gameplay.equipment.generator")
local stats = JiuDou.module("gameplay.equipment.stats")
local skills = JiuDou.module("gameplay.equipment.auto_skill")
local gold = JiuDou.module("gameplay.gold.main")
local module = {}
local players, now, seed = {}, 0, 0

local function valid_slot(slot)
    return type(slot) == "number" and slot >= 0 and slot <= 5 and slot == math.floor(slot)
end

local function owned(unit, id)
    return unit and unit ~= 0 and jass.GetPlayerId(jass.GetOwningPlayer(unit)) == id
        and jass.GetWidgetLife(unit) > 0.405
end

local function name(eq)
    if not eq then return "空格" end
    return (eq.artifact and "神器·" or "") .. cfg.templates[eq.templateId].name
        .. (eq.forgeRank > 0 and "+" .. eq.forgeRank or "")
end

local function mix(h, n) return (h * 131 + n) % 2147483647 end

-- 版本覆盖双方六格、锻造状态和基础三维。不得使用本地选中单位、句柄地址或本地时钟。
local function inventory(id, slot)
    local p = players[id]
    if not p or not valid_slot(slot) or store.get_hero_by_player(id) ~= p.hero
        or jass.GetPlayerSlotState(jass.Player(id)) ~= jass.PLAYER_SLOT_STATE_PLAYING
        or not owned(p.hero, id) then return nil end
    local bird = store.get_inventory_proxy_by_player(id)
    if not owned(bird, id) or store.get_inventory_owner(bird) ~= p.hero then bird = nil end
    local v = {p = p, bird = bird, hero = {}, bag = {}, slot = slot}
    local h = mix(mix(seed, id), slot)
    local function scan(unit, list, prefix)
        for k = 0, 5 do
            local item = store.get_item_in_slot(unit, k)
            local eq = item and store.get_by_item(item)
            local raw = item and jass.GetItemTypeId(item) or 0
            if eq then
                local a,b,c,d = string.byte(eq.rawcode, 1, 4)
                if not d or ((a*256+b)*256+c)*256+d ~= raw or eq.item ~= item
                    or store.get_by_uid(eq.uid) ~= eq or not store.matches_template(eq.rawcode, eq.templateId, eq.level)
                    then eq = nil end
            end
            list[k] = {unit = unit, slot = k, item = item, eq = eq, label = prefix .. (k + 1)}
            h = mix(h, raw)
            if eq then
                h = mix(mix(mix(h, eq.uid), eq.forgeRank), eq.reforges)
                h = mix(mix(mix(h, eq.stats.attack), eq.stats.health), eq.stats.armor)
                h = mix(h, eq.artifact and 1 or 0)
            end
        end
    end
    scan(p.hero, v.hero, "英雄")
    if bird then scan(bird, v.bag, "信使") end
    v.selected = v.hero[slot]
    v.fingerprint = h
    v.revision = mix(h, p.serial) + 1
    return v
end

local function advance(p)
    p.serial = p.serial + 1
end

local function option(label, detail)
    return {label = label, detail = detail}
end

-- 同步生成预览。重铸只换末条被动，其他被动、套装、自动技能和强化段均保留。
local function reforge(eq)
    local row, level = cfg.templates[eq.templateId], cfg.levels["LEVEL_" .. eq.level]
    local function cap(n) return math.ceil(n * level.statMultiplierPercent / 100) end
    local nextStats = {
        attack = cap(row.baseAttackMax), health = cap(row.baseHealthMax), armor = cap(row.baseArmorMax),
        basicAttackBonusPercent = eq.stats.basicAttackBonusPercent,
        healthAmplificationPercent = eq.stats.healthAmplificationPercent,
    }
    local passives, present, pool = {}, {}, {}
    for i, key in ipairs(eq.passiveSkillIds) do passives[i], present[key] = key, true end
    if level.passiveMax > 0 then
        for key, entry in pairs(cfg.passives) do
            if not present[key] and entry.weight > 0 then pool[#pool + 1] = key end
        end
    end
    local detail = "三维满值"
    if #pool > 0 then
        table.sort(pool)
        local key = pool[1 + mix(mix(seed, eq.uid), eq.reforges) % #pool]
        local old = cfg.passives[passives[#passives]]
        passives[math.max(1, #passives)] = key
        detail = detail .. " " .. (old and old.name or "无") .. "→" .. cfg.passives[key].name
    elseif eq.stats.attack == nextStats.attack and eq.stats.health == nextStats.health
        and eq.stats.armor == nextStats.armor then return nil, "属性已满，无可替换词条" end
    return {stats = nextStats, passiveSkillIds = passives, reforges = eq.reforges + 1}, detail
end

local function quote(eq, index)
    if not eq then return nil, "先选英雄装备" end
    if index == 1 then
        if eq.forgeRank >= 3 then return nil, "已达强化上限" end
        local rank = eq.forgeRank + 1
        return {forgeRank = rank}, "强化至+" .. rank .. " 基础三维+" .. rank*15 .. "%", 200 + 600 * rank
    elseif index == 2 then
        local changes, detail = reforge(eq)
        return changes, detail, changes and (500 + 200 * eq.reforges)
    end
    if eq.artifact then return nil, "已是神器" end
    if eq.level < 4 or eq.forgeRank < 3 then return nil, "需要4或5级装备强化至+3" end
    local bonus = store.artifact_bonus(eq)
    if not bonus then return nil, "此装备无法铸神器" end
    return {artifact = true}, bonus.label .. "+" .. bonus.amount .. "%", 3000
end

-- 只在扣费和属性写入都成功后播放，战场统一回收短时特效。
local function celebrate(hero, index)
    local adventure = JiuDou.gameplay.adventure
    local field = adventure and adventure.field
    if not field or not field.hold or not field.fx or not jass.AddSpecialEffect or not jass.DestroyEffect then return end
    local x, y = jass.GetUnitX(hero), jass.GetUnitY(hero)
    if index == 3 then
        field.hold(field.fx.thunderHit, x, y, 0.8)
        field.hold(field.fx.reward, x, y, 1.5)
    else
        field.hold(field.fx.reward, x, y, 0.5)
    end
end

local function upgrade(v, index)
    local eq, p = v.selected.eq, v.p
    local changes, detail, cost = quote(eq, index)
    if not changes then return false, detail end
    if not gold.adjust_sync(p.id, -cost, "forge") then return false, "金币不足，需" .. cost end
    local old = {}
    for key, value in pairs(changes) do old[key], eq[key] = eq[key], value end
    local ok, refreshed = pcall(stats.refresh, p.hero)
    if not ok or not refreshed then
        for key, value in pairs(old) do eq[key] = value end
        assert(gold.adjust_sync(p.id, cost, "forge_refund"), "锻造退款失败")
        stats.refresh(p.hero)
        return false, "属性写入失败，已退款"
    end
    skills.refresh_hero(p.hero)
    celebrate(p.hero, index)
    return true, name(eq) .. " " .. detail .. " -" .. cost .. "金"
end

local function refresh(p)
    stats.refresh(p.hero)
    skills.refresh_hero(p.hero)
end

-- 托管合成只消耗信使背包中的未锻造材料。
local function pair(v)
    local seen = {}
    for i = 0, 5 do
        local entry = v.bag[i]
        if entry and transaction.can_merge(entry.eq) then
            local level = entry.eq.level
            if seen[level] then return seen[level], entry end
            seen[level] = entry
        end
    end
end

local function merge(v)
    local a, b = pair(v)
    if not a then return false, "需要两件同级、低于5级且未锻造的装备" end
    local p = v.p
    local uid = 14000000 + p.id * 100000 + p.merges + 1
    if p.merges >= 99999 or store.get_by_uid(uid) then return false, "合成编号冲突" end
    local result = generator.create_merge(a.eq.level, uid, uid)
    if not result then return false, "缺少成品模板" end
    local ok, reason = transaction.combine(a.unit, a.slot, a.eq.uid, b.unit, b.slot, b.eq.uid, result)
    if not ok then return false, reason end
    p.merges = p.merges + 1
    return true, a.label .. " 合成" .. result.level .. "级 " .. name(result)
end

-- 先填空格，满包只换下更低级的普通件。自动技能、套装及锻造装备不会被自动卸下。
local function best_swap(v)
    local best, target
    for i = 0, 5 do
        local entry = v.bag[i]
        if entry and entry.eq and (not best or entry.eq.level > best.eq.level) then best = entry end
    end
    if not best then return nil end
    for i = 0, 5 do
        local entry, eq = v.hero[i], v.hero[i].eq
        if not entry.item then return best, entry end
        if eq and not store.is_protected(eq) and not eq.comboSetId and not eq.autoSkillId
            and eq.level < best.eq.level and (not target or eq.level < target.eq.level) then target = entry end
    end
    if target then return best, target end
end

local function swap(p, a, b)
    if not a or not b or not a.eq or (b.item and not b.eq) then return false, "所选格没有可转移的装备" end
    local ok, reason = transaction.exchange(a.unit, a.slot, a.eq.uid, b.unit, b.slot, b.eq and b.eq.uid)
    refresh(p)
    return ok, ok and ("转移 " .. name(a.eq) .. (b.eq and " ⇄ " .. name(b.eq) or "")) or reason
end

local function free_slot(v)
    if not v.bird then return nil, "信使不可用" end
    for k=0,5 do
        if not v.bag[k].item then return v.bag[k] end
    end
    return nil, "信使背包已满"
end

-- 主动分解允许神器和已锻造装备，合成及托管仍按保护规则筛选。
local function salvage(v)
    local p, eq = v.p, v.selected.eq
    local value = 15 * eq.level
    if not gold.adjust_sync(p.id, value, "salvage") then return false, "金币无法入账，装备已保留" end
    local item = eq.item
    store.unbind_item(item)
    jass.RemoveItem(item)
    refresh(p)
    return true, "已分解 " .. name(eq) .. " +" .. value .. "金"
end

function module.view(id, slot)
    local v = inventory(id, slot)
    local eq = v and v.selected.eq
    if not eq then return nil end
    local st = store.effective_stats(eq)
    local options = {}
    for i, label in ipairs({"强化", "重铸", "铸神器"}) do
        local changes, detail, cost = quote(eq, i)
        options[i] = option(label .. (cost and " · " .. cost .. "金" or ""), detail)
        options[i].disabled = not changes
    end
    local target, reason = free_slot(v)
    options[4] = option("传送到信使", target and ("放入信使第" .. (target.slot+1) .. "格") or reason)
    options[4].disabled = not target
    options[5] = option("分解", "立即移除 · 返还" .. (15 * eq.level) .. "金")
    return {
        title = "第" .. (slot+1) .. "格 · " .. name(eq),
        info = eq.level .. "级  ·  攻 " .. st.attack
            .. "  命 " .. st.health .. "  甲 " .. st.armor,
        options = options, revision = v.revision, uid = eq.uid,
    }
end

function module.apply(id, revision, index, slot, uid)
    local v = inventory(id, slot)
    if not v or revision ~= v.revision or not v.selected.eq or v.selected.eq.uid ~= uid then
        return false, "背包已变化，请重新选择"
    end
    if type(index) ~= "number" or index ~= math.floor(index) or index < 1 or index > 5 then
        return false, "无效操作"
    end
    advance(v.p)
    if index <= 3 then return upgrade(v, index) end
    if index == 4 then
        local target, reason = free_slot(v)
        if not target then return false, reason end
        local ok, msg = swap(v.p, v.selected, target)
        return ok, ok and ("已传送到信使 · " .. name(v.selected.eq)) or msg
    end
    return salvage(v)
end

--- 托管调用不依赖玩家界面状态，缺少目标时也不打断人工操作。
function module.auto_equip(id)
    local v = inventory(id, 0)
    if not v then return false, "无法换装" end
    local a,b = best_swap(v)
    if not a then return false, "无可提升装备" end
    advance(v.p)
    return swap(v.p,a,b)
end

function module.auto_merge(id)
    local v = inventory(id, 0)
    if not v or not pair(v) then return false, "信使材料不足" end
    advance(v.p)
    return merge(v)
end

function module.feedback(hero, eq, reason)
    if not eq or not jass.DisplayTimedTextToPlayer then return end
    local id = store.get_player_id(hero)
    local p = players[id]
    if not p or (p.lastUid == eq.uid and now < p.nextHint) then return end
    local other, same, free = nil, false, 0
    for i = 0, 5 do
        local item = store.get_item_in_slot(hero, i)
        if not item then free = free + 1 end
        local current = item and store.get_by_item(item)
        if current and current ~= eq then
            if not other or current.level < other.level then other = current end
            if current.level == eq.level and transaction.can_merge(current) and transaction.can_merge(eq) then
                same = true
            end
        end
    end
    local msg = (reason == "merge" and "合成 " or "拾取 ") .. eq.level .. "级 " .. name(eq)
    if other then
        local x,y = store.effective_stats(eq), store.effective_stats(other)
        msg = msg .. string.format(" 较%s 攻%+d 命%+d 甲%+d", name(other),
            x.attack-y.attack, x.health-y.health, x.armor-y.armor)
    end
    if same then msg = msg .. " · 可合成" end
    if free == 0 then msg = msg .. " · 满包，点装备右下角的小锤转移或分解" end
    p.lastUid, p.nextHint = eq.uid, now + 1
    jass.DisplayTimedTextToPlayer(jass.Player(id), 0, 0, 3, msg)
end

function module.start(selection, heroes, session_seed)
    if next(players) then return false end
    now, seed = 0, session_seed
    for _, row in ipairs(heroes) do
        players[row.playerId] = {id = row.playerId, hero = row.unit, serial = 0, merges = 0}
    end
    JiuDou.core.lifecycle.acquire("equipment.forge", function() players, now, seed = {}, 0, 0 end)
    return true
end

function module.tick(tick, elapsed)
    now = elapsed
end

function module.summary()
    local result = {}
    for id = 0, 11 do
        local p = players[id]
        if p then
            local v = inventory(id, 0)
            result[#result + 1] = table.concat({id, p.serial, p.merges, v and v.fingerprint or 0}, "/")
        end
    end
    return table.concat(result, ",")
end

JiuDou.publish("gameplay.equipment.forge", module)
return module
