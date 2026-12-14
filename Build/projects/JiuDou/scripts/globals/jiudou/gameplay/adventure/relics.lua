--- 全局共享地面遗物。最后一击决定掉落判定，拾取者独自获得遗物。
local jass = J.Common
local powers = JiuDou.module("gameplay.adventure.powers")
local field = JiuDou.module("gameplay.adventure.field")
local monsters = JiuDou.module("gameplay.monster.config")
local random = JiuDou.core.random
local module = {chance = 25, pity = 4, lifetime = 60}
module.pools = JiuDou.module("gameplay.adventure.catalog.pools")
module.region = JiuDou.module("gameplay.adventure.catalog.region")

-- 同名遗物允许同时存在。list 按掉落顺序排列，first 索引每种最早过期的一份。
function module.ground()
    return {list={},first={},byItem={},version=0}
end

function module.init(state, seed, ground)
    state.ground, state.drops = ground, ground.first
    state.collected, state.misses, state.streams = {}, {}, {}
    state.duplicateRelics, state.pickups, state.relic18At = 0, 0, nil
    state.proc = random.create(seed+941+state.id*97)
    state.bonds,state.bonus={},{}
    local archive=JiuDou.platform.archive
    -- 已入档标记供遗物面板使用。永久属性由 meta.cultivation 在开局统一投影。
    state.saved = archive and archive.relics and archive.relics(state.id)
    state.pending = 0 -- 奇遇和祝福奖励的精英必掉次数
    for region = 1, #module.pools do
        state.misses[region] = 0
        state.streams[region] = random.create(seed + 22937 + state.id * 131 + region * 997)
    end
end

local function remove(ground,drop)
    -- 先撤掉所有权映射，避免原生移除物品引发的回调重复结算。
    ground.byItem[drop.item]=nil
    for i,d in ipairs(ground.list) do
        if d==drop then table.remove(ground.list,i) break end
    end
    if ground.first[drop.id]==drop then
        ground.first[drop.id]=nil
        for _,d in ipairs(ground.list) do
            if d.id==drop.id then ground.first[d.id]=d break end
        end
    end
    ground.version=ground.version+1
    if drop.label then jass.DestroyTextTag(drop.label) end
    jass.RemoveItem(drop.item)
end

function module.stop(ground)
    while #ground.list>0 do remove(ground,ground.list[#ground.list]) end
end

-- 原生右键命令由 War3 执行寻路和拾取，只有拾取事件可以领取，路过和取消移动均无效。
function module.pickup(ground,state,item,now)
    local drop=ground.byItem[item]
    if not drop or not state or state.ground~=ground then return false end
    if now>=drop.expires then remove(ground,drop) return false end
    if jass.GetPlayerSlotState(jass.Player(state.id))~=jass.PLAYER_SLOT_STATE_PLAYING then return false end
    remove(ground,drop)
    state.pickups = state.pickups + 1
    if not powers.collect(state,drop.id) then
        state.duplicateRelics = state.duplicateRelics + 1
        field.notice("已拥有 "..powers.relics[drop.id][1].." · 重复遗物已消失",state.id,2)
    elseif #state.relics == 18 then
        state.relic18At = now
    end
    return true
end

-- 原生物品 IR01..IR36 与图鉴编号一致。
local function item_type(id)
    return 0x49523030+math.floor(id/10)*256+id%10
end

function module.kill(state, info, now)
    local zone = info.blockId
    if info.kind ~= "elite" or not module.pools[zone] then return end
    local pool = {}
    for _, id in ipairs(module.pools[zone]) do
        if not state.collected[id] and not state.drops[id] then pool[#pool+1] = id end
    end
    -- 保留缺件优先。没有可补的缺件时正常判定整区池，保留额外必掉次数。
    local hasMissing = #pool>0
    if not hasMissing then pool=module.pools[zone] end
    local rng = state.streams[zone]
    local pity=state.misses[zone]+1>=module.pity
    local guaranteed=not pity and hasMissing and state.pending>0
    if not pity and not guaranteed and random.next_integer(rng,1,100)>module.chance then
        state.misses[zone]=state.misses[zone]+1
        return
    end
    local id=pool[random.next_integer(rng,1,#pool)]
    local item=jass.CreateItem(item_type(id),info.x,info.y)
    if not item or item==0 then
        print("JD_RELIC 创建失败 id="..id)
        return
    end
    if guaranteed then state.pending=state.pending-1 end
    state.misses[zone]=0
    jass.SetItemInvulnerable(item,true)
    local x,y=jass.GetItemX(item),jass.GetItemY(item)
    local ground=state.ground
    local drop={id=id,item=item,x=x,y=y,expires=now+module.lifetime}
    ground.list[#ground.list+1]=drop
    ground.byItem[item]=drop
    ground.first[id]=ground.first[id] or drop
    ground.version=ground.version+1
    local name = powers.relics[id][1]
    if jass.CreateTextTag and jass.SetTextTagPos and jass.SetTextTagVisibility then
        local label = jass.CreateTextTag()
        if label and label ~= 0 then
            drop.label = label
            jass.SetTextTagText(label, "|cffffd271" .. name .. "|r", 0.021)
            jass.SetTextTagPos(label, x, y, 64)
            jass.SetTextTagVisibility(label, true)
        end
    end
    field.notice(zone .. "区掉落 " .. name .. " · 右键拾取，保留 " .. module.lifetime .. " 秒", nil, 3)
    return id
end

-- 逻辑帧只处理过期，绝不根据英雄距离领取。
function module.tick(ground,now)
    while ground.list[1] and now>=ground.list[1].expires do
        remove(ground,ground.list[1])
    end
end

function module.ground_summary(ground)
    local rows={}
    for i,d in ipairs(ground.list) do
        rows[i]=d.id.."@"..d.expires..","..d.x..","..d.y
    end
    return "ground="..table.concat(rows,";")
end

-- 本地追踪只读。地面遗物优先，区内精英存活时选最近者，否则指向最近的固定刷新点。
function module.target(state, id, live)
    local drop = state.drops[id]
    if drop then return drop.x, drop.y, "拾取" end
    local region = module.region[id]
    local hx, hy = jass.GetUnitX(state.hero), jass.GetUnitY(state.hero)
    local x, y, distance, label
    local function consider(px, py, title)
        local d = (hx-px)^2 + (hy-py)^2
        if not distance or d < distance then x,y,distance,label = px,py,d,title end
    end
    for _, unit in pairs(live[region] or {}) do
        if field.alive(unit) then consider(jass.GetUnitX(unit), jass.GetUnitY(unit), "精英") end
    end
    if not x then
        for _, point in ipairs(monsters.ELITE_POINTS) do
            if point.blockId == region then
                local r = point.region
                consider((r.minX+r.maxX)/2, (r.minY+r.maxY)/2, "刷新点")
            end
        end
    end
    return x, y, label
end

function module.summary(state)
    local ids, rolls = {}, {}
    for id = 1, #powers.relics do
        if state.collected[id] then ids[#ids+1] = id end
    end
    for i, rng in ipairs(state.streams) do rolls[i] = rng.state .. "." .. state.misses[i] end
    return table.concat(ids, ".") .. ":" .. table.concat(rolls, ".") .. ":" .. state.proc.state
end

JiuDou.publish("gameplay.adventure.relics", module)
return module
