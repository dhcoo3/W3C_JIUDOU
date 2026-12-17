-- 学习菜单发送选择；所有客户端在同一条同步事件中扣技能点并刷新属性。
local j, core = J.Common, JiuDou.core
local sync = JiuDou.module("platform.sync")
local stats = JiuDou.module("gameplay.hero.stats")
local experience = JiuDou.module("gameplay.experience.main")
local frame = JiuDou.module("platform.frame")
local previous = JiuDou.gameplay.skill and JiuDou.gameplay.skill.common_passives
local runtime = previous and previous.runtime or {}
local module = {
    runtime = runtime,
    max_level = 25,
    definitions = {
        {name="敏捷增幅", field="agility_amplification_percent", icon="BTNBootsOfSpeed"},
        {name="力量增幅", field="strength_amplification_percent", icon="BTNGauntletsOfOgrePower"},
        {name="智力增幅", field="intelligence_amplification_percent", icon="BTNMantleOfIntelligence"},
        {name="暴击率", field="basic_crit_percent", second="skill_crit_percent", icon="BTNCriticalStrike"},
    },
}
local channel, source = "JD_Passive", "skill.common_passives"

function module.level(unit, index)
    local state = runtime.round and runtime.round.heroes[unit]
    return state and state.ranks[index] or 0
end

--- 查询通用被动可使用的点数，含原生余额与升级时保留的额外点数。
---@param unit unit 英雄句柄
---@return integer points 可用点数
function module.points(unit)
    return j.GetHeroSkillPoints(unit) + experience.get_extra_skill_points(unit)
end

local function eligible(unit, index)
    return module.definitions[index] and j.GetUnitState(unit,j.UNIT_STATE_LIFE)>0.405
        and module.points(unit)>0 and module.level(unit,index)<module.max_level
end

function module.request(unit, index)
    local round = runtime.round
    local player = j.GetLocalPlayer()
    if not round or round.players[j.GetPlayerId(player)]~=unit or j.GetOwningPlayer(unit)~=player
        or not frame.single_selection(unit,player) or not eligible(unit,index) then return false end
    round.serial = round.serial+1
    return sync.send_sync_data(channel,round.token.."|"..round.serial.."|"..index)
end

local function receive()
    local round = runtime.round
    local sender = sync.get_sync_player()
    if not sender or not round then return end
    local unit = round.players[j.GetPlayerId(sender)]
    if not unit or j.GetOwningPlayer(unit)~=sender then return end
    local token, serial, index = (sync.get_sync_data() or ""):match("^(.-)|(%d+)|([1-4])$")
    if token~=round.token then return end
    local state = round.heroes[unit]
    serial, index = tonumber(serial), tonumber(index)
    if serial<=state.last then return end
    state.last = serial
    if not eligible(unit,index) then return end
    local def, level = module.definitions[index], module.level(unit,index)+1
    local values = stats.get_source(unit,source)
    values[def.field] = level
    if def.second then values[def.second] = level end
    local used_extra_point = experience.modify_extra_skill_points(unit, -1)
    if not used_extra_point and not j.UnitModifySkillPoints(unit,-1) then return end
    local ok, changed = pcall(stats.set_source,unit,source,values)
    if ok and changed then
        state.ranks[index] = level
        return
    end
    if used_extra_point then experience.modify_extra_skill_points(unit, 1)
    else j.UnitModifySkillPoints(unit,1) end
    values[def.field] = level-1
    if def.second then values[def.second] = level-1 end
    if next(state.ranks) then stats.set_source(unit,source,values)
    else stats.clear_source(unit,source) end
end

local function stop()
    local round = runtime.round
    runtime.round=nil
    if round then
        for unit,state in pairs(round.heroes) do
            if next(state.ranks) then stats.clear_source(unit,source) end
        end
    end
end

runtime.receive=receive
if runtime.start then core.events.off(runtime.start) end
runtime.start=core.events.on("game.running",function(data)
    local scope = core.lifecycle.acquire("skill.common_passives",stop)
    if not scope then return end
    local trigger = core.resource.trigger(scope,j.CreateTrigger())
    if not sync.register_sync_data(trigger,channel,false) then return end
    local round = {token=core.lifecycle.get_id().."/"..data.monster_seed,players={},heroes={},serial=0}
    runtime.round=round
    for _,result in ipairs(data.hero_results) do
        round.players[result.playerId] = result.unit
        round.heroes[result.unit] = {ranks={},last=0}
    end
    j.TriggerAddAction(trigger,function() runtime.receive() end)
end)

JiuDou.publish("gameplay.skill.common_passives",module)
return module
