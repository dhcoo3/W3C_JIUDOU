--- 账号成就。索引对应 JT1ACH 中从低到高的 12 位，已有索引不能重排。
local M = {}
M.list = {
    {name="初破九王", condition="通过普通 1", stat="attack", value=20, power=25, metric="stage", goal=1},
    {name="普通登顶", condition="通过普通 10", stat="basic_attack_bonus_percent", value=2, power=25, metric="stage", goal=10},
    {name="双宝共鸣", condition="本人激活任一遗物组合", stat="skill_crit_damage_percent", value=5, power=25, metric="bonds", goal=1},
    {name="借力天灾", condition="装备 3 项天灾能力", stat="skill_damage_percent", value=2, power=25, metric="powers", goal=3},
    {name="困难登顶", condition="通过困难 10", stat="attack_speed_percent", value=3, power=50, metric="stage", goal=20},
    {name="双王尽破", condition="本人同局获双王奖励", stat="damage_reduction_percent", value=1, power=50, metric="dual", goal=2},
    {name="五关立足", condition="通过普通 5", stat="basic_crit_percent", value=1, power=25, metric="stage", goal=5},
    {name="困难过半", condition="通过困难 5", stat="health_amplification_percent", value=2, power=25, metric="stage", goal=15},
    {name="五战告捷", condition="累计合格通关 5 次", stat="health", value=200, power=25, metric="wins", goal=5},
    {name="三域在握", condition="全队占领至少 3 域", stat="moveSpeed", value=5, power=25, metric="domains", goal=3},
    {name="全身而退", condition="本人主线零阵亡", stat="armor", value=5, power=50, metric="survive", goal=0},
    {name="九域归一", condition="全队占满 9 域", stat="basic_crit_damage_percent", value=5, power=50, metric="domains", goal=9},
}

local bit, nextBit = {}, 1
for i=1,#M.list do bit[i],nextBit = nextBit,nextBit*2 end

local function valid(n,maximum)
    return type(n)=="number" and n>=0 and n<=maximum and n%1==0
end

function M.has(mask,index)
    local b=bit[index]
    return b~=nil and valid(mask,nextBit-1) and math.floor(mask/b)%2==1
end

local labels = {
    attack="攻击", health="生命", strength="力量", agility="敏捷", intelligence="智力",
    armor="护甲", moveSpeed="移动速度", basic_attack_bonus_percent="普攻伤害",
    skill_crit_damage_percent="技能暴击伤害", skill_damage_percent="技能伤害",
    attack_speed_percent="攻击速度", damage_reduction_percent="伤害减免",
    basic_crit_percent="普攻暴击率", health_amplification_percent="生命增幅",
    basic_crit_damage_percent="普攻暴击伤害",
}

function M.format(stat,value)
    return labels[stat].." +"..value..(stat:match("_percent$") and "%" or "")
end

function M.bonus(mask)
    local stats,count,power={},0,0
    for i,def in ipairs(M.list) do
        if M.has(mask,i) then
            count=count+1
            power=power+def.power
            stats[def.stat]=(stats[def.stat] or 0)+def.value
        end
    end
    return stats,count,power
end

-- 能力可主动卸下，只计入结算时已装备的不同天灾，排除空槽和重复编号。
local function power_count(powers)
    if type(powers)~="table" then return nil end
    local seen,total={},0
    for slot=1,3 do
        local id=powers[slot]
        if valid(id,8) and id>0 and not seen[id] then
            seen[id],total=true,total+1
        end
    end
    return total
end

-- 只读取个人当局位图，跨局合并后的图鉴不能用来判定双宝共鸣。
local function bond_count(row)
    if row.catalog~=nil then
        local adventure=JiuDou.gameplay.adventure
        local catalog=adventure and adventure.catalog
        if catalog and catalog.decode then
            local book=catalog.decode(row.catalog)
            return book and book.groups
        end
    end
    if valid(row.bondCount,28) then return row.bondCount end
end

--- 调用方已核验主线胜利和个人资格。关卡、累计胜场传入本局结算后的值。
--- 仅里程碑可从旧关卡进度补记，胜场必须取真实的修行记录。
function M.preview(mask,cleared,wins,row)
    if not valid(mask,nextBit-1) then return nil,{} end
    if type(row)~="table" or row.left then return mask,{} end
    local values={
        stage=valid(cleared,20) and cleared or nil,
        wins=valid(wins,2147483647) and wins or nil,
        domains=valid(row.occupied,9) and row.occupied or nil,
        bonds=bond_count(row), powers=power_count(row.powers), survive=row.deaths,
    }
    local added={}
    for i,def in ipairs(M.list) do
        local n=values[def.metric]
        if type(n)=="number" and not M.has(mask,i) then
            local achieved
            if def.metric=="survive" then achieved=n==0 else achieved=n>=def.goal end
            if achieved then
                mask=mask+bit[i]
                added[#added+1]=i
            end
        end
    end
    return mask,added
end

--- 仅由结算层在同账号同场的两笔有效加赛资格均已确认后调用。
function M.dual(mask)
    if not valid(mask,nextBit-1) then return nil,{} end
    if M.has(mask,6) then return mask,{} end
    return mask+bit[6],{6}
end

-- 以下为个人界面只读预览。主线结束后只展示冻结时的值，加赛死亡不覆盖主线记录。
local function current(id,metric,summary)
    local row=summary and summary.players and summary.players[id]
    if row then
        if metric=="survive" then return row.deaths end
        if metric=="domains" then return row.occupied end
        if metric=="powers" then return power_count(row.powers) end
        if metric=="bonds" then return bond_count(row) end
        return nil
    end
    local game=JiuDou.gameplay
    if metric=="survive" then
        local match=game.runMode and game.runMode.match
        if match and match.deaths then return match.deaths(id) end
    elseif metric=="domains" then
        local domain=game.domain and game.domain.main
        if domain and domain.result then
            local data=domain.result(id)
            return data and data.count
        end
    elseif metric=="powers" or metric=="bonds" then
        local adventure=game.adventure and game.adventure.main
        if adventure and adventure.result then
            local data=adventure.result(id)
            if not data then return nil end
            if metric=="powers" then return power_count(data.powerIds) end
            return bond_count(data)
        end
    end
end

local units={stage="关",wins="胜",domains="域",powers="项",bonds="组"}
function M.progress(id,index,cleared,wins,summary)
    local def=M.list[index]
    if not def then return "—" end
    local metric,n=def.metric
    if metric=="dual" then
        local row=summary and summary.players and summary.players[id]
        local r=row and row.receipt
        local completed=(r and r.sealAccepted and 1 or 0)+(r and r.eventAccepted and 1 or 0)
        return completed.."/2王"
    end
    if metric=="stage" then n=cleared
    elseif metric=="wins" then n=wins
    else n=current(id,metric,summary) end
    if type(n)~="number" then return "未读取" end
    if metric=="survive" then return n.."阵亡" end
    if metric=="stage" and n>=def.goal then return "待合格通关" end
    return math.min(n,def.goal).."/"..def.goal..units[metric]
end

JiuDou.publish("gameplay.meta.achievements",M)
return M
