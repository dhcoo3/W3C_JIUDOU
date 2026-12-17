-- 在仓库根目录执行 .\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_drop.lua
-- 高阶掉落只在实际创建后标记，使用正式战场时钟与清理路径。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function load(path) return dofile(root .. path .. ".lua") end
local function noop() end
local count, peak, created = 0, 0, 0
local latest
local j = {
    CreateTrigger = function() return {} end, DestroyTrigger = noop, TriggerAddAction = noop,
    TriggerRegisterPlayerUnitEvent = noop, Player = function(id) return id end,
    CreateItem = function(_, x, y)
        created = created + 1
        return {x = x + 16, y = y}
    end,
    RemoveItem = function(item)
        assert(not item.removed and not item.owned)
        item.removed = true
    end,
    GetItemX = function(item) return item.x end, GetItemY = function(item) return item.y end,
    IsItemOwned = function(item) return item.owned end,
    AddSpecialEffect = function(model, x, y)
        assert(x == 36 and y == 70)
        latest = {model = model}
        count = count + 1
        peak = math.max(peak, count)
        return latest
    end,
    DestroyEffect = function(fx)
        assert(not fx.dead)
        fx.dead = true
        count = count - 1
    end,
}
J = {Common = j}
load("core/00_namespace")
local core = JiuDou.core
core.log = {error = function(fmt, ...) error(string.format(fmt, ...)) end}
for _, name in ipairs({"20_event_bus", "30_resource", "85_lifecycle"}) do load("core/" .. name) end
for _, name in ipairs({"items", "equipment", "units"}) do load("../config/" .. name) end
local field = load("gameplay/adventure/field")
local instance = load("gameplay/equipment/instance")
local random = load("gameplay/monster/random")
local generator = load("gameplay/equipment/generator")
local drop = load("gameplay/equipment/drop")
local function receive(uid, tier)
    drop.handle_result({"DROP_RESULT", "3", "DROP_N1M1", tostring(uid), "I0W" .. tier,
        "WEAPON_" .. tier, tostring(tier), "1", "0", "0", "0", "0", "-", "-", "-", "-", "20", "70"})
    return instance.get_by_uid(uid)
end
local function tick(t)
    field.set_time(t)
    field.cleanup(t)
    core.events.emit("pve.tick", {elapsed = t})
end
core.lifecycle.begin("drops")
assert(drop.start(noop, true))
tick(0)
for level = 1, 3 do assert(receive(level, level) and count == 0) end
assert(not receive(6, 6) and created == 3)
local four = receive(4, 4)
assert(four and latest.model == field.fx.reward and count == 1)
assert(receive(4, 4) == four and created == 4 and count == 1)
assert(receive(5, 5) and latest.model == field.fx.mark and count == 2)
tick(2)
assert(count == 1)
tick(4)
assert(count == 0)
local pickup = receive(7, 5)
local merge = receive(8, 4)
pickup.item.owned = true
assert(instance.unbind_item(merge.item) == merge)
tick(4.25)
assert(count == 0)
for uid = 10, 25 do assert(receive(uid, 5)) end
assert(count == 8 and peak == 8)
local newest = latest
assert(receive(26, 4) and latest == newest and count == 8 and not newest.dead)
assert(core.lifecycle.finish() and count == 0)
field.cleanup(math.huge)
local _, listeners = core.events.emit("pve.tick", {})
assert(listeners == 0)
core.lifecycle.begin("drops2")
assert(drop.start(noop, true))
tick(0)
assert(receive(27, 4) and count == 1)
field.cleanup(math.huge)
assert(count == 0 and core.lifecycle.finish() and count == 0)
drop.handle_result({"DROP_RESULT", "3", "DROP_N1M1", "900", "I0W5",
    "BOOTS_5", "5", "1", "0", "0", "0", "0", "-", "-", "-", "-", "20", "70"})
assert(not instance.get_by_uid(900))

-- 仅改变是否命中掉落概率，仍由真正的模板生成器生成并编码。
local is_host, packets, rules = false, {}, {}
local generate = generator.create_drop
generator.roll_percent = function() return true end
generator.create_drop = function(rule, uid, serial)
    rules[#rules + 1] = rule
    return generate(rule, uid, serial)
end
drop.set_host_checker(function() return is_host end)
local function emit(kind, code)
    core.events.emit("pve.monster_death", {kind = kind, rawcode = code, x = 20, y = 70})
end
for _, compare in ipairs({false, true, false}) do
    core.lifecycle.begin("pool")
    assert(drop.start(function(packet) packets[#packets+1] = packet end, true, compare or nil))
    is_host = false
    local before = #packets
    emit("normal", "N7M1")
    is_host = true
    for _, kind in ipairs({"normal", "seal", "reinforcement", "special_gold", "special_experience"}) do
        emit(kind, "N7M1")
    end
    assert(#packets == before)
    for _, row in ipairs({{"elite","E6M1"}, {"elite","E9M1",3,4}, {"boss","B7M1"}}) do
        local unit = assert(JiuDou.config.units[row[2]])
        local previous = #packets
        emit(row[1], row[2])
        assert(#packets == previous + unit.maxDrops and #packets == #rules)
        local rule = rules[#rules]
        assert(rule.levelMin == (compare and row[3] or unit.dropLevelMin))
        assert(rule.levelMax == (compare and row[4] or unit.dropLevelMax))
        assert(rule.chance == unit.dropChancePercent)
        assert(packets[#packets]:find("|20|70", 1, true))
    end
    assert(core.lifecycle.finish())
    local _, remaining = core.events.emit("pve.monster_death", {})
    assert(remaining == 0)
end
print("Drop OK: normal monsters excluded, elite and boss host authority, tier 7 QA comparison")
print("Drop OK: tier 4/5, position, duplicate UID, pickup, merge, expiry, cap and both shutdown orders")

-- 枚举全部百分位验证切换边界，并让后续回归使用正式装备生成逻辑。
local next_integer, create_instance = random.next_integer, generator.create_instance
local percentile
random.next_integer = function(_, min, max) assert(min == 1 and max == 100) return percentile end
generator.create_instance = function(level) return level end
for _, row in ipairs({{719.75, 65, 35, 0, 0}, {720, 30, 25, 45, 0},
    {1259.75, 30, 25, 45, 0}, {1260, 10, 15, 65, 10}}) do
    local counts = {0, 0, 0, 0}
    for roll = 1, 100 do
        percentile = roll
        local level = assert(generator.create_chest_drop(row[1], 20000001))
        counts[level] = counts[level] + 1
    end
    for i = 1, 4 do assert(counts[i] == row[i+1]) end
end
random.next_integer, generator.create_instance = next_integer, create_instance

local loot_created, chest_rolls = 0, {}
local function loot(block, elapsed)
    tick(elapsed)
    local before = created
    core.events.emit("pve.chest_death", {blockId = block, elapsed = elapsed, x = 20, y = 70})
    assert(created == before + 1)
    loot_created = loot_created + 1
    local eq = assert(instance.get_by_uid(20000000 + loot_created))
    chest_rolls[#chest_rolls+1] = eq.rawcode
    return eq, eq.item
end
core.lifecycle.begin("chest-loot")
assert(drop.start(function() error("宝箱不需要房主发包") end, true))
is_host = false
local other, other_item = loot(2, 3)
local picked_eq, picked_item = loot(1, 4)
instance.record_acquired(nil, picked_eq)
local entries, first_lowest = {}, nil
for i = 1, 10 do
    local eq, item = loot(1, 5)
    entries[i] = {eq = eq, item = item}
    if not first_lowest or eq.level < first_lowest.eq.level then first_lowest = entries[i] end
end
local newest_eq, newest_item = loot(1, 6)
assert(first_lowest.item.removed and not instance.get_by_uid(first_lowest.eq.uid))
for _, entry in ipairs(entries) do assert((entry.item.removed == true) == (entry == first_lowest)) end
assert(not other_item.removed and not picked_item.removed and not newest_item.removed)
tick(92.75)
assert(instance.get_by_uid(other.uid) == other)
tick(93)
assert(other_item.removed and not instance.get_by_item(other_item))
tick(96)
assert(newest_item.removed and not instance.get_by_uid(newest_eq.uid))
assert(not picked_item.removed and instance.get_by_item(picked_item) == picked_eq)
local late, late_item
for _ = 1, 10 do
    local eq, item = loot(3, 1260)
    if eq.level >= 3 then late, late_item = eq, item end
end
assert(late)
tick(1350)
assert(instance.get_by_uid(late.uid) == late)
assert(core.lifecycle.finish() and late_item.removed and not picked_item.removed)
local previous_rolls = table.concat(chest_rolls, "/")
instance.reset()
core.lifecycle.begin("chest-loot-next")
assert(not drop.start(noop, false))
is_host, loot_created, chest_rolls = true, 0, {}
loot(2, 3)
instance.record_acquired(nil, loot(1, 4))
for _ = 1, 10 do loot(1, 5) end
loot(1, 6)
for _ = 1, 10 do loot(3, 1260) end
assert(table.concat(chest_rolls, "/") == previous_rolls)
assert(core.lifecycle.finish())
print("Chest loot OK: guaranteed equipment, exact rank boundaries, non-host, block cap, expiry and pickup retention")
