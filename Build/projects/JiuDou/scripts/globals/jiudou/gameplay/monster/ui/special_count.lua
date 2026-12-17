-- 仅保留刷怪模块的计数接口。
local module = {}
local started = false
local count = 0
local max_count = 300

function module.start(limit)
    if started then
        return false
    end
    max_count = math.max(1, math.floor(tonumber(limit) or max_count))
    started = true
    module.set_count(0)
    return true
end

function module.set_count(value)
    count = math.max(0, math.min(max_count, math.floor(tonumber(value) or 0)))
end

function module.get_count()
    return count
end

JiuDou.publish("gameplay.monster.ui.special_count", module)
return module