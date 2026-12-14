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
load("gameplay/monster/random")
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
    for _, kind in ipairs({"seal", "reinforcement", "special_gold", "special_experience"}) do
        emit(kind, "N7M1")
    end
    assert(#packets == before)
    for _, row in ipairs({{"normal","N6M1"}, {"normal","N7M1",2,2},
        {"elite","E9M1",3,4}, {"boss","B7M1"}}) do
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
print("Drop OK: registered deaths only, host authority, tier 7 QA comparison, lifecycle reset")
print("Drop OK: tier 4/5, position, duplicate UID, pickup, merge, expiry, cap and both shutdown orders")
