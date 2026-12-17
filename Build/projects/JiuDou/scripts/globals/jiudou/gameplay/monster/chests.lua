--- 每区独立的宝箱槽位，随主线确定性时钟推进。
local jass = J.Common
local config = JiuDou.module("gameplay.monster.config")
local random = JiuDou.module("gameplay.monster.random")
local events = JiuDou.core.events

local module = {}
local CHEST_ID = 0x75547243 -- uTrC
local COUNT_PER_BLOCK, RESPAWN_SECONDS = 10, 10
local MIN_SPACING_SQUARED = 220 ^ 2
local blocks, by_unit = {}, {}
local owner, sample_point, interval, respawn_ticks

local function far_enough(x, y, slot)
    return not slot.x or (x - slot.x) ^ 2 + (y - slot.y) ^ 2 >= MIN_SPACING_SQUARED
end

function module.tick(tick)
    for _, block in ipairs(blocks) do
        for _, slot in ipairs(block.slots) do
            if slot.due and slot.due <= tick then
                if slot.corpse then
                    jass.RemoveUnit(slot.corpse)
                    slot.corpse = nil
                end
                local x, y = sample_point(block.region, slot.random, function(px, py)
                    if not far_enough(px, py, slot) then return false end
                    for _, other in ipairs(block.slots) do
                        if other.unit and not far_enough(px, py, other) then return false end
                    end
                    return true
                end)
                if x then
                    local unit = jass.CreateUnit(owner, CHEST_ID, x, y, 270)
                    if unit and unit ~= 0 then
                        slot.unit, slot.x, slot.y, slot.due = unit, x, y, nil
                        by_unit[unit] = slot
                    end
                end
            end
        end
    end
end

function module.on_death(unit, tick)
    local slot = by_unit[unit]
    if not slot then return false end
    by_unit[unit] = nil
    slot.unit, slot.corpse, slot.due = nil, unit, tick + respawn_ticks
    events.emit("pve.chest_death", {
        blockId = slot.blockId, elapsed = tick * interval,
        x = jass.GetUnitX(unit), y = jass.GetUnitY(unit),
    })
    return true
end

function module.start(seed, player, point_picker)
    owner, sample_point = player, point_picker
    interval = config.SETTINGS.schedulerIntervalSeconds
    respawn_ticks = math.ceil(RESPAWN_SECONDS / interval)
    for _, block in ipairs(config.BLOCKS) do
        local slots = {}
        for index = 1, COUNT_PER_BLOCK do
            local salt = 40000 + (block.id - 1) * COUNT_PER_BLOCK + index
            slots[index] = {blockId = block.id, due = 0, random = random.create(random.derive_seed(seed, salt))}
        end
        blocks[#blocks + 1] = {region = block.region, slots = slots}
    end
    module.tick(0)
end

function module.stop()
    for _, block in ipairs(blocks) do
        for _, slot in ipairs(block.slots) do
            local unit = slot.unit or slot.corpse
            if unit then jass.RemoveUnit(unit) end
        end
    end
    blocks, by_unit = {}, {}
    owner, sample_point = nil, nil
end

JiuDou.publish("gameplay.monster.chests", module)
return module
