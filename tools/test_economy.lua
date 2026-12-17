-- 仓库根目录执行 .\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_economy.lua
-- 两位玩家共享实际装备、商店、信使和升级模块。模拟原生物品栏、施法、商店成交、同步通道、
-- 属性投影和弹窗，不能验证客户端间时延、商店原生库存扣费或实际技能演出。
local root = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(root .. "jiudou/" .. path .. ".lua") end
local function noop() end
local function yes() return true end
local function zero() return 0 end
local function identity(x) return x end
local function raw(code)
    local a, b, c, d = code:byte(1, 4)
    return ((a * 256 + b) * 256 + c) * 256 + d
end

local units, items, events, channels, packets = {}, {}, {}, {}, {}
local sender, message, carrier, item, sold, buyer, shop, selected, enum, failCreate, failSlot
local timers, levelup, countdown, popup = {}, nil, nil, nil
local unbound, original_print = {}, print
function print(text, ...)
    if tostring(text):find("拾取到未绑定的装备道具", 1, true) then
        unbound[#unbound + 1] = text
        return
    end
    original_print(text, ...)
end
local function deliver(prefix, from, payload)
    sender, message = from, payload
    channels[prefix].action()
end
local function replay(packet, from)
    deliver(packet.prefix, from, packet.message)
end
local function event(kind) events[kind].action() end
local function flush()
    while #timers > 0 do table.remove(timers, 1)() end
end
local j = {
    Player = identity, GetLocalPlayer = zero, GetPlayerId = identity, IsUnitSelected = function(u) return u == selected end,
    CreateTrigger = function() return {} end, TriggerAddAction = function(t, fn) t.action = fn end,
    TriggerRegisterPlayerUnitEvent = function(t, _, kind) events[kind] = t end,
    DestroyTrigger = noop, SetUnitInvulnerable = noop, AddItemToStock = noop, UnitShareVision = noop,
    GetHeroLevel = function(u) return u.level end, GetOwningPlayer = function(u) return u.owner end,
    GetUnitX = function(u) return u.x end, GetUnitY = function(u) return u.y end,
    GetUnitState = function() return 100 end, SetUnitState = noop, GetTriggerUnit = function() return carrier end,
    GetManipulatingUnit = function() return carrier end, GetManipulatedItem = function() return item end,
    GetBuyingUnit = function() return buyer end, GetSoldItem = function() return sold end, GetSellingUnit = function() return shop end,
    GetSpellAbilityId = function() return raw("A9T5") end, GetSpellTargetX = zero, GetSpellTargetY = zero,
    GetItemTypeId = function(i) return (i == 0 or i.removed) and 0 or i.id end,
    GetItemX = function(i) return i.x end, GetItemY = function(i) return i.y end,
    UnitItemInSlot = function(u, slot) return u.slots[slot] or 0 end, GetEnumItem = function() return enum end,
    CreateTimer = yes, DestroyTimer = noop, TimerStart = function(_, _, _, fn) timers[#timers + 1] = fn end,
    Rect = yes, RemoveRect = noop,
}
for kind in ("SELECTED DESELECTED PICKUP_ITEM DROP_ITEM DEATH SPELL_EFFECT SELL_ITEM USE_ITEM"):gmatch("%S+") do
    j["EVENT_PLAYER_UNIT_" .. kind] = kind
end
function j.CreateUnit(owner, id, x, y)
    local u = {owner = owner, id = id, x = x, y = y, level = 1, slots = {}, stats = {}}
    units[#units + 1] = u
    if owner == 15 then shop = u end
    return u
end
function j.SetItemDropOnDeath(handle, enabled)
    assert(handle.id and not handle.removed)
    handle.dropOnDeath = enabled
end
function j.CreateItem(id, x, y)
    if failCreate then
        failCreate = failCreate - 1
        if failCreate == 0 then failCreate = nil return nil end
    end
    local i = {id = id, x = x, y = y}
    items[#items + 1] = i
    return i
end
function j.UnitRemoveItem(u, i)
    for k = 0, 5 do if u.slots[k] == i then u.slots[k] = nil end end
    i.owner = nil
end
function j.RemoveItem(i)
    assert(i and not i.removed)
    if i.owner then j.UnitRemoveItem(i.owner, i) end
    i.removed = true
end
function j.UnitAddItem(u, i)
    if failSlot then failSlot = false return false end
    for k = 0, 5 do
        if not u.slots[k] then
            i.owner, u.slots[k] = u, i
            return true
        end
    end
    return false
end
function j.UnitAddItemToSlotById(u, id, k)
    if failSlot then failSlot = false return false end
    if u.slots[k] then return false end
    u.slots[k] = j.CreateItem(id, u.x, u.y)
    u.slots[k].owner = u
    return true
end
function j.EnumItemsInRect(_, _, fn)
    for _, i in ipairs(items) do
        if not i.removed and not i.owner then enum = i fn() end
    end
end
J, japi = {Common = j}, {AssetsImage = identity}
load("core/00_namespace")
local core = JiuDou.core
core.log = {error = function(fmt, ...) error(string.format(fmt, ...)) end}
for _, name in ipairs({"20_event_bus", "30_resource", "40_random", "85_lifecycle"}) do load("core/" .. name) end
for _, name in ipairs({"items", "equipment", "mystery_shop", "units", "abilities", "roguelike"}) do
    dofile(root .. "config/" .. name .. ".lua")
end
local function mock(path, object) JiuDou.publish("gameplay." .. path, object) end
JiuDou.publish("platform.input", {is_available = yes, register_key = yes})
JiuDou.publish("platform.sync", {
    is_available = yes, register_sync_data = function(t, prefix) channels[prefix] = t return true end,
    get_sync_player = function() return sender end, get_sync_data = function() return message end,
    send_sync_data = function(prefix, data)
        packets[#packets + 1] = {prefix = prefix, message = data}
        return true
    end,
})
mock("hero.stats", {get_primary_attribute = function() return "agility" end,
    set_source = function(u, key, values) u.stats[key] = values return true end})
mock("equipment.tooltip", {start = noop})
mock("equipment.auto_skill", {start = noop, refresh_hero = noop})
mock("rogue.runtime", {create = function() return {
    register_level_events = function(_, _, fn) levelup = fn return true end,
    start_countdown = function(_, _, fn) countdown = fn return true end,
    stop = noop,
} end})
mock("rogue.ui.popup", setmetatable({show = function(callbacks) popup = callbacks return true end},
    {__index = function() return noop end}))
for _, name in ipairs({"debug", "skills.arthas", "skills.wukong", "skills.houyi", "skills.hero_damage", "skills.trio", "skills.mozi"}) do
    mock("rogue." .. name, {start = noop})
end
for _, name in ipairs({"selectHero/data/hero_pool", "rogue/skills/trial_paths", "monster/random", "equipment/instance", "equipment/generator", "equipment/passive",
        "equipment/combo", "equipment/stats", "equipment/sync", "equipment/drop", "equipment/pickup",
        "equipment/transaction", "equipment/merge", "equipment/main", "courier/fusion_protocol", "courier/main",
        "mysteryShop/box_result", "mysteryShop/sync", "mysteryShop/main", "rogue/talents", "rogue/config", "rogue/attribute",
        "rogue/state", "rogue/pool", "rogue/sync", "rogue/main"}) do load("gameplay/" .. name) end

local api = JiuDou.gameplay
local gear, store, rogue = api.equipment.main, api.equipment.instance, api.rogue.main
local a, b = j.CreateUnit(0, 1, 1000, 1000), j.CreateUnit(1, 2, -1000, 1000)
local heroes = {{playerId = 0, unit = a, hero = {rawcode = "H0N0"}},
    {playerId = 1, unit = b, hero = {rawcode = "H0N0"}}}
local seed = 328732114
core.lifecycle.begin(seed)
assert(gear.start(heroes, seed))
assert(api.mysteryShop.main.start(heroes))
assert(rogue.start(heroes, seed))
local bird = api.courier.main.get_by_player(0)
assert(bird and store.get_inventory_owner(bird) == a)
assert(#unbound == 0, "原生空槽返回 0 时不应报警")
assert(store.get_item_in_slot(a, 0) == nil and store.get_item_in_slot(bird, 5) == nil)
-- 普通消耗品和箱壳不参与装备绑定。未绑定的实际装备仍应拒绝且记录类型。
carrier = a
for _, code in ipairs({"I0P1", "I0K1"}) do
    item = j.CreateItem(raw(code), a.x, a.y)
    event("PICKUP_ITEM")
    assert(not store.get_by_item(item) and #unbound == 0)
    j.RemoveItem(item)
end
item = j.CreateItem(raw("I0W1"), a.x, a.y)
event("PICKUP_ITEM")
assert(#unbound == 1 and unbound[1]:find("I0W1", 1, true) and not store.get_by_item(item))
j.RemoveItem(item)

local function grant(unit, level)
    local data = assert(gear.create_instance(level))
    local ok, added, instance = gear.add_instance_to_hero(unit, data, unit.x, unit.y)
    assert(ok and added and store.get_by_uid(data.uid) == instance)
    return instance
end
local function transfer(from, to, instance)
    carrier, item = from, instance.item
    event("DROP_ITEM")
    j.UnitRemoveItem(from, item)
    carrier = to
    event("PICKUP_ITEM")
    assert(j.UnitAddItem(to, item))
    flush()
    assert(store.get_by_uid(instance.uid) == instance and store.get_by_item(item) == instance)
end
local first = grant(a, 1)
local applied = a.stats.equipment
assert(applied.health + applied.attack + applied.armor > 0)
transfer(a, bird, first)
assert(a.stats.equipment.health + a.stats.equipment.attack + a.stats.equipment.armor == 0)
transfer(bird, b, first)
for key, value in pairs(applied) do assert(b.stats.equipment[key] == value) end
transfer(b, bird, first)
local second = grant(a, 1)
transfer(a, bird, second)
assert(not gear.add_instance_to_hero(b, first, b.x, b.y))
print("Equipment transfer OK")

local failures = {}
local function check(ok, reason)
    if not ok then failures[#failures + 1] = reason end
end
do
    local one = {comboSetId="FLAME_HEART",comboPieceId="FLAME_1"}
    local two = {comboSetId="FLAME_HEART",comboPieceId="FLAME_2"}
    local sets = api.equipment.combo
    check(sets.piece_count({one,one}, "FLAME_HEART") == 1, "同部件只显示一件")
    check(#sets.get_active_sets({one,one}) == 0, "未激活套装不发放效果")
    check(sets.piece_count({one,two}, "FLAME_HEART") == 2, "套装显示与结算一致")
    check(sets.get_active_sets({one,two})[1].count == 2, "两件套结算")
end
-- F2 来源是信使而非英雄。拒绝冒用其他玩家的请求和重复回声，槽写入失败恢复材料。
selected = bird
local equipmentPrefix = api.equipment.sync.get_prefix()
local request = "MERGE_REQUEST|3|900|0|C|" .. first.uid .. "|" .. second.uid
local before = #packets
deliver(equipmentPrefix, 1, request)
deliver(equipmentPrefix, nil, request)
deliver(equipmentPrefix, 0, request .. "|extra")
assert(#packets == before and first.item and second.item)
failSlot = true
assert(gear.request_merge())
assert(store.get_by_item(bird.slots[0]) == first and store.get_by_item(bird.slots[1]) == second)
assert(gear.request_merge())
local result = store.get_by_item(bird.slots[0])
assert(result.level == 2 and not bird.slots[1] and not first.item and not second.item)
before = #packets
replay(packets[before - 1], 0)
replay(packets[before], 0)
assert(#packets == before and store.get_by_uid(result.uid) == result)
assert(a.stats.equipment.attack == 0 and b.stats.equipment.attack == 0)
print("Inventory merge, rollback and duplicate replies OK")

-- 6 个一级装备连锁合成一件二级与一件三级。第二个输出创建失败时全批不得丢失或复制。
local function ground()
    local list = {}
    for _, entry in ipairs(items) do
        if not entry.owner and not entry.removed and entry.x * entry.x + entry.y * entry.y <= 300 * 300 then
            list[#list + 1] = assert(store.get_by_item(entry))
        end
    end
    return list
end
local function materials(n)
    local source = {}
    for i = 1, n do
        local data = gear.create_instance(1)
        local handle = j.CreateItem(raw(data.rawcode), 0, 0)
        store.bind_item(handle, data)
        source[i] = data
    end
    return source
end
carrier = bird
local source = materials(6)
failCreate = 2
event("SPELL_EFFECT")
local intact = #ground() == 6
for _, original in ipairs(source) do intact = intact and store.get_by_uid(original.uid) == original end
check(intact, "信使合成中途失败时丢失材料")
if intact then
    before = #packets
    event("SPELL_EFFECT")
    local outputs = ground()
    assert(#outputs == 2 and outputs[1].level + outputs[2].level == 5)
    for i = before + 1, #packets do replay(packets[i], 0) end
    assert(#ground() == 2 and store.get_by_uid(outputs[1].uid) == outputs[1])
    -- 模拟响应抵达前材料已被玩家收入信使背包，以及漏掉材料分片。
    local protocol = api.courier.fusion_protocol
    local extra = materials(2)
    local function batch(id, player, uids)
        local output = gear.create_instance(2)
        deliver(equipmentPrefix, player, protocol.encode_begin(id, 0, 1))
        deliver(equipmentPrefix, player, protocol.encode_materials(id, uids, 220)[1])
        deliver(equipmentPrefix, player, protocol.encode_output(id, 1, output, 0, 0))
        deliver(equipmentPrefix, player, protocol.encode_end(id))
        return store.get_by_uid(output.uid)
    end
    local pair = {extra[1].uid, extra[2].uid}
    assert(not batch(500, 1, pair))
    assert(j.UnitAddItem(bird, extra[1].item))
    assert(not batch(501, 0, pair))
    j.UnitRemoveItem(bird, extra[1].item)
    assert(not batch(501, 0, pair))
    assert(not batch(503, 0, {pair[1], pair[1]}))
    check(not batch(502, 0, {extra[1].uid}), "信使材料分片缺少时仍生成了结果")
    assert(extra[1].item and extra[2].item)
    -- 再加64件一级材料，覆盖跨分片广播和混合等级连锁，不跳过最大等级。
    materials(64)
    before = #packets
    event("SPELL_EFFECT")
    local fragments, weight = 0, 0
    for i = before + 1, #packets do
        if packets[i].message:find("BIRD_FUSION_MATERIALS", 1, true) then
            fragments = fragments + 1
            assert(#packets[i].message <= 220)
        end
    end
    for _, entry in ipairs(ground()) do weight = weight + 2 ^ (entry.level - 1) end
    assert(fragments >= 2 and weight == 72)
    print("Courier chain and atomic rollback OK")
end

-- 真正走 SELL_ITEM，重复原生回调和广播回声不能重复开箱。满背包时结果保留在地面。
local purchases = {}
core.events.on("pve.gold", function(e) purchases[#purchases + 1] = e end)
for code, potion in pairs(JiuDou.config.mystery_shop.consumableByRawcode) do
    buyer, sold = potion.kind == "health" and bird or b, j.CreateItem(raw(code), b.x, b.y)
    local old = #purchases
    event("SELL_ITEM")
    event("SELL_ITEM")
    assert(#purchases == old + 1 and purchases[#purchases].reason == "shop." .. potion.kind)
    assert(purchases[#purchases].playerId == buyer.owner)
    assert(purchases[#purchases].delta == -potion.price and not sold.removed)
    j.RemoveItem(sold)
end
local function buy(level)
    local code
    for rawcode, boxLevel in pairs(JiuDou.config.mystery_shop.boxByRawcode) do
        if boxLevel == level then code = rawcode break end
    end
    buyer, sold = b, j.CreateItem(raw(assert(code)), b.x, b.y)
    local old = #purchases
    local prior = #packets
    event("SELL_ITEM")
    event("SELL_ITEM")
    assert(sold.removed and #packets == prior + 1)
    assert(#purchases == old + 1 and purchases[#purchases].reason == "shop.box" .. level)
    assert(purchases[#purchases].delta == -JiuDou.config.items[code].goldcost)
    -- 实机 SELL_ITEM 先消耗箱壳，随后仍可能收到该已移除句柄的拾取事件。
    carrier, item = buyer, sold
    assert(j.GetItemTypeId(item) == 0)
    event("PICKUP_ITEM")
    assert(#unbound == 1)
    local packet = packets[#packets]
    local parts = api.mysteryShop.sync.split(packet.message, "|")
    local output = assert(store.get_by_uid(tonumber(parts[5])))
    assert(output.level == level and output.item and output.item.x == b.x)
    assert(output.item.dropOnDeath == false and sold.dropOnDeath == nil)
    if output.item.owner == buyer then
        item = output.item
        event("PICKUP_ITEM")
        flush()
        assert(store.get_by_item(item) == output and #unbound == 1)
    end
    local itemCount = #items
    replay(packet, 0)
    parts[3], parts[5] = "4001", "8004001"
    deliver(packet.prefix, 1, table.concat(parts, "|"))
    deliver(packet.prefix, nil, table.concat(parts, "|"))
    assert(#items == itemCount)
    if not output.item.owner then
        parts[8] = level == 1 and "2" or "1"
        deliver(packet.prefix, 0, table.concat(parts, "|"))
        check(#items == itemCount, "商店模板与等级不符仍开箱")
    end
    return output
end
for i = 1, 6 do assert(buy((i - 1) % 3 + 1).item.owner == b) end
local spilled = buy(1)
assert(not spilled.item.owner and not spilled.item.removed)
check(not spilled.autoSkillId and not spilled.comboSetId, "空词条被解码成字符串")
print("Mystery shop sales and full inventory OK")

-- 同一英雄连续跨过多个奖励等级，旧版选择、伪造请求、刷新重放不得额外发奖。
local state = api.rogue.state.get_by_hero(a)
state.talentPending = true
a.level = 8
levelup(a)
levelup(a)
assert(not state.currentOffer and state.pendingRewards == 3)
state.specialization, state.talentPending = 2, false
rogue.resume_rewards(state)
assert(state.currentOffer and state.offerSerial == 1 and state.pendingRewards == 2)
local initial = state.currentOffer
local chosenPath = false
for _,id in ipairs(initial.choices) do
    local card = api.rogue.config.get_effect(id)
    if card.branch then assert(card.branch==2) chosenPath = true end
end
assert(chosenPath)
local function pick(player, offer, effect)
    deliver("JiuDouRogue", player, table.concat({"PICK_REQUEST", 1, seed, 0, offer.serial, offer.revision, effect}, "|"))
end
pick(1, initial, initial.choices[1])
pick(0, initial, "invalid")
assert(state.currentOffer == initial)
assert(rogue.grant_refresh_count(0, 1))
local grantPacket = packets[#packets]
popup.onRefresh()
pick(0, initial, initial.choices[1])
popup.onRefresh()
assert(state.currentOffer.revision == 2 and state.bonusRefreshCount == 0)
replay(grantPacket, 0)
check(state.bonusRefreshCount == 0, "已消费的额外刷新被旧消息重复发放")
assert(rogue.grant_refresh_count(0, 1) and state.bonusRefreshCount == 1)
popup.onRefresh()
assert(state.currentOffer.revision == 3 and state.bonusRefreshCount == 0)
local oldPopup = popup
popup.onSelected(1)
popup.onConfirm()
assert(state.currentOffer and state.offerSerial == 2 and state.pendingRewards == 1)
oldPopup.onConfirm()
assert(state.offerSerial == 2)
a.level = 25
levelup(a)
local duration = JiuDou.config.roguelike.settings.durationSeconds
for _ = 1, duration * 8 do countdown() end
local total = 0
for _, count in pairs(state.owned) do total = total + count end
assert(total == 8 and state.offerSerial == 8 and state.pendingRewards == 0 and not state.currentOffer)
assert(not api.rogue.state.get_by_hero(b).currentOffer)
j.DisplayTimedTextToPlayer=noop
local stB = api.rogue.state.get_by_hero(b)
stB.specialization=1
assert(rogue.grant_specialized(1) and stB.owned.T_wing_burst==1 and stB.skills.A0N1.wing_burst==1)
assert(rogue.grant_specialized(1) and stB.currentOffer)
assert(not rogue.grant_specialized(1))
for _=1,duration do countdown() end
assert(not stB.currentOffer)
-- 锻造与信使事务。双人独立余额及真实装备实例，原生动作允许注入失败。
do
    local balances, disabled, notices = {[0] = 0, [1] = 10000}, false, {}
    j.GetWidgetLife = function(unit) return unit.hp or 100 end
    j.PLAYER_SLOT_STATE_PLAYING = 1
    j.GetPlayerSlotState = function(id) return id == 0 and disabled and 0 or 1 end
    j.DisplayTimedTextToPlayer = function(id, _, _, _, text) notices[id] = text end
    mock("gold.main", {adjust_sync = function(id, delta)
        if balances[id] + delta < 0 or balances[id] + delta > 100000 then return false end
        balances[id] = balances[id] + delta
        return true
    end})
    local forge = load("gameplay/equipment/forge")
    assert(forge.start({}, heroes, seed))
    local function clear(unit)
        for slot = 0, 5 do
            local handle = unit.slots[slot]
            if handle then store.unbind_item(handle) j.RemoveItem(handle) end
        end
    end
    local function click(index, slot)
        slot = slot or 0
        local v = forge.view(0, slot)
        return v and forge.apply(0, v.revision, index, slot, v.uid)
    end
    clear(a)
    clear(bird)
    local chosen = grant(a, 4)
    local uid, handle = chosen.uid, chosen.item
    local other = grant(a, 4)
    assert(notices[0]:find("可合成") and notices[0]:find("较"))
    local page = forge.view(0, 0)
    assert(not forge.apply(1, page.revision, 1, 0, uid) and balances[1] == 10000)
    assert(not forge.apply(0, page.revision, 1, 1, uid))
    assert(not click(1) and chosen.forgeRank == 0 and balances[0] == 0)
    balances[0] = 10000
    assert(not forge.apply(0, page.revision, 1, 0, uid))
    local original = api.hero.stats.set_source
    api.hero.stats.set_source = function() return false end
    assert(not click(1) and balances[0] == 10000 and chosen.forgeRank == 0)
    api.hero.stats.set_source = original
    local before = forge.view(0, 0).revision
    assert(click(1) and balances[0] == 9200 and chosen.forgeRank == 1)
    assert(not forge.apply(0, before, 1, 0, uid) and balances[0] == 9200)
    assert(not api.equipment.transaction.validate_merge_materials(a, uid, other.uid))
    assert(not click(6))
    assert(#page.options==5 and page.options[4].label=="传送到信使" and page.options[5].label=="分解")
    local current=forge.view(0,0)
    assert(not forge.apply(0,current.revision,5,0) and not forge.apply(0,current.revision,5,0,other.uid))
    assert(chosen.item==handle and balances[0]==9200)
    -- 前一次强化在无特效环境成功，再接真实战场收放逻辑检查短时特效与失败路径。
    local field = load("gameplay/adventure/field")
    local fx = {}
    j.AddSpecialEffect = function(model, x, y)
        assert(x == a.x and y == a.y)
        fx[model] = (fx[model] or 0) + 1
        return model
    end
    j.DestroyEffect = function(model) fx[model] = fx[model] - 1 end
    field.set_time(10)
    local active, set, passive = chosen.autoSkillId, chosen.comboSetId, chosen.passiveSkillIds
    assert(click(2) and balances[0] == 8700 and chosen.reforges == 1)
    assert(chosen.forgeRank == 1 and chosen.autoSkillId == active and chosen.comboSetId == set)
    assert(chosen.passiveSkillIds[#passive] ~= passive[#passive] and chosen.item == handle)
    assert(not click(3))
    assert(click(1) and click(1) and not click(1) and balances[0] == 5300)
    local previous_stats = a.stats.equipment
    assert(click(3) and not click(3) and balances[0] == 2300)
    assert(fx[field.fx.thunderHit] == 1 and fx[field.fx.reward] == 4)
    field.cleanup(10.5)
    assert(fx[field.fx.thunderHit] == 1 and fx[field.fx.reward] == 1)
    field.cleanup(11.5)
    assert(fx[field.fx.thunderHit] == 0 and fx[field.fx.reward] == 0)
    for category, bonus in pairs({WEAPON = {"basic_attack_bonus_percent",20},
        ARMOR = {"health_amplification_percent",10}, BOOTS = {"attack_speed_percent",15},
        ACCESSORY = {"skill_damage_percent",15}}) do
        local gain = chosen.templateId:find(category .. "_", 1, true) and bonus[2] or 0
        assert(a.stats.equipment[bonus[1]] == previous_stats[bonus[1]] + gain)
    end
    assert(chosen.artifact and chosen.item == handle and store.get_by_uid(uid) == chosen)
    disabled = true
    assert(not forge.view(0, 0) and not forge.auto_equip(0))
    disabled = false
    a.hp = 0
    assert(not forge.view(0, 0))
    a.hp = 100
    -- 跳过确认仍需校验精确实例，换格、重放、返金失败都不能误删。
    for i = 1, 4 do grant(a, 1) end
    assert(notices[0]:find("满包"))
    local stale = forge.view(0, 1)
    a.slots[1], a.slots[2] = a.slots[2], a.slots[1]
    assert(not forge.apply(0, stale.revision, 5, 1, stale.uid) and other.item)
    balances[0] = 100000
    assert(not click(5, 2) and other.item)
    balances[0] = 2300
    local sale=forge.view(0, 2)
    assert(click(5, 2) and not other.item and balances[0] == 2360)
    assert(not forge.apply(0,sale.revision,5,2,sale.uid) and balances[0]==2360)
    assert(not forge.view(0,2))
    assert(chosen.artifact and not store.get_by_uid(other.uid))
    assert(click(4) and bird.slots[0]==handle and not a.slots[0] and chosen.artifact)
    transfer(bird,a,chosen)
    assert(chosen.item==handle and chosen.forgeRank==3 and chosen.reforges==1)
    assert(click(5) and not chosen.item and balances[0]==2420 and not store.get_by_uid(uid))
    -- 已强化、重铸但未铸神器的装备也能独立分解。
    clear(a)
    local enhanced=grant(a,4)
    assert(click(1) and click(5) and not enhanced.item and balances[0]==1680)
    local rerolled=grant(a,4)
    assert(click(2) and click(5) and not rerolled.item and balances[0]==1240)
    local first=grant(a,3)
    local second=grant(a,3)
    assert(click(4,1) and bird.slots[0]==second.item)
    local oldA, oldBird = first.item, second.item
    failSlot=true
    assert(not click(4) and oldA.owner==a and oldBird.owner==bird and not bird.slots[1])
    assert(click(4) and bird.slots[1]==oldA and bird.slots[0]==oldBird and not a.slots[0])
    assert(forge.auto_merge(0) and store.get_by_item(bird.slots[0]).level==4)
    assert(forge.auto_equip(0) and store.get_by_item(a.slots[0]).level==4)
    for i=1,6 do
        local item=grant(a,1)
        assert(click(4,1) and bird.slots[i-1]==item.item)
    end
    local full=forge.view(0,0)
    local kept=a.slots[0]
    assert(full.options[4].disabled and full.options[4].detail=="信使背包已满")
    assert(not click(4) and a.slots[0]==kept and kept.owner==a)
    assert(forge.summary()~="")
    print("Forge OK: costs, stale UI, protection, salvage, cross-bag rollback, artifact and auto actions")
end
-- 使用本局固定种子通过真实售卖事件开箱，检查三个可售等级的全部模板。
for level = 1, 3 do
    local seen, count = {}, 0
    for purchase = 1, 128 do
        local reward = buy(level)
        assert(store.matches_template(reward.rawcode, reward.templateId, level))
        if not seen[reward.templateId] then
            seen[reward.templateId] = true
            count = count + 1
        end
        if count == 7 then break end
    end
    assert(count == 7, "商店装备箱未覆盖全部同级模板：" .. level)
end
assert(core.lifecycle.finish())
assert(api.equipment.forge.summary() == "")
assert(not next(store.get_all()) and not store.get_hero_by_player(0) and not store.get_inventory_owner(bird))
assert(#failures == 0, table.concat(failures, " / "))
assert(#unbound == 1)
print = original_print
print("Economy smoke OK: transfer, merge, courier, shop, 8 offers and replay guards")
