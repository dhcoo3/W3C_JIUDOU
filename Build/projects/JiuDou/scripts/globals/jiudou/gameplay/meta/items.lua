--- 图鉴槽位是存档协议的一部分。装备按系列和阶数固定排列，遗物沿用原编号。
--- 界面可调整展示顺序，不能改变已使用的槽位。
local M = {AWARD=1, PER_LEVEL=2, MAX_LEVEL=50, POWER=1, STEP=1, equipment={}}
M.MAX_XP = M.PER_LEVEL * M.MAX_LEVEL
local series = {
    {"W","武器","attack"}, {"A","护甲","health"}, {"B","鞋子","health"},
    {"T","饰品","health"}, {"Q","拳刃","attack"}, {"H","盾牌","health"}, {"F","法扇","attack"},
}
local order = {equipment={}, relic={}}
local byCode = {}
for _, group in ipairs(series) do
    for tier=1,5 do
        local code = "I0"..group[1]..tier
        local def = JiuDou.config.items and JiuDou.config.items[code]
        local index = #M.equipment+1
        byCode[code],order.equipment[index] = index,index
        M.equipment[index] = {
            rawcode=code, name=def and def.Name or code, icon=def and def.Art,
            stat=group[3], source=group[2].." "..tier.."阶 · "..(tier==1 and "拾取" or "拾取或合成"),
        }
    end
end

-- xlik 自动加载脚本。首次读取时再解析局内遗物表，名称和地区与掉落池共用一份配置。
local areaStat = {"attack","attack","health","attack","health","attack","health","health","attack"}
local special = {[2]="intelligence", [4]="agility", [5]="strength"}
local function relic_list()
    local catalog = JiuDou.gameplay.adventure.catalog
    local list = {}
    for area,pool in ipairs(catalog.pools) do
        for _,id in ipairs(pool) do
            order.relic[#order.relic+1] = id
            list[id] = {
                name=catalog.items[id][1], stat=special[id] or areaStat[area],
                source=catalog.areas[area].."区精英怪",
                icon=string.format("war3mapUI\\jiudou_rogue_reward\\assets\\relic-%02d.blp",id),
            }
        end
    end
    M.relic = list
    return list
end
setmetatable(M,{__index=function(_,key) if key=="relic" then return relic_list() end end})

function M.order(kind)
    if kind=="relic" and #order.relic==0 then relic_list() end
    return order[kind]
end

function M.level(xp)
    xp = math.max(0,math.min(M.MAX_XP,xp or 0))
    local level = math.floor(xp/M.PER_LEVEL)
    local progress = level == M.MAX_LEVEL and M.PER_LEVEL or xp % M.PER_LEVEL
    return level,progress,math.ceil((M.PER_LEVEL-progress)/M.AWARD)
end

function M.bonus(kind,xp)
    local stats,levels,count = {},0,0
    for i,entry in ipairs(M[kind]) do
        local n = xp and xp[i] or 0
        local level = M.level(n)
        if n>0 then count=count+1 end
        levels=levels+level
        stats[entry.stat]=(stats[entry.stat] or 0)+level*M.STEP
    end
    return stats,levels,count
end

-- 只在原生入包成功、初始背包扫描或合成已提交时调用。装备丢弃后仍保留本局记录。
function M.receive(state,equipment)
    local idx = equipment and byCode[equipment.rawcode]
    if state and idx then state.obtained[idx]=true end
end

-- 局内只读视图，直接使用装备和遗物各自随本局重建的状态。
local empty = {}
function M.seen(id,kind)
    local game = JiuDou.gameplay
    if kind=="equipment" then
        local store=game.equipment and game.equipment.instance
        local hero=store and store.get_hero_by_player and store.get_hero_by_player(id)
        local state=hero and store.get_hero_state(hero)
        return state and state.obtained or empty
    end
    local adventure=game.adventure and game.adventure.main
    return adventure and adventure.collected and adventure.collected(id) or empty
end

-- 主线结束时复制后冻结，不能把后续加赛中的变化带进结算。
function M.snapshot(id,kind)
    local result={}
    for index,obtained in pairs(M.seen(id,kind)) do
        if obtained then result[index]=true end
    end
    if kind=="equipment" then
        -- 原生拾取事件有时早于槽位更新。补读最后一帧刚入包、尚未跑延时回调的装备。
        local store=JiuDou.gameplay.equipment and JiuDou.gameplay.equipment.instance
        local function scan(unit)
            if not unit then return end
            for slot=0,5 do
                local item=store.get_item_in_slot(unit,slot)
                local eq=item and store.get_by_item(item)
                local idx=eq and byCode[eq.rawcode]
                if idx then result[idx]=true end
            end
        end
        if store and store.get_hero_by_player then
            scan(store.get_hero_by_player(id))
            scan(store.get_inventory_proxy_by_player(id))
        end
    end
    return result
end

JiuDou.publish("gameplay.meta.items",M)
return M
