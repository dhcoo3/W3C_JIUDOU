--- 战印数值与仓库规则。仅处理调用方持有的个人副本，场次资格、修订号及持久化由上层管理。
--- 百分比均为整数基点，100 基点对应 1%。
---@class JiuDouSealItem
---@field id integer 个人永久掉落序号
---@field t integer 按套系和槽位顺序排列的 1–9 号模板
---@field q integer 品质 1–5
---@field stage integer 来源主线关卡 1–20
---@field lock boolean 是否锁定
---@field a integer 战法，编码为 (种类-1)×5+档位
---@field b integer 猎场，未开放时为 0
---@field c integer 生机，未开放时为 0

---@class JiuDouSealPreset
---@field [integer] integer 槽位的单件编号，0 待首次填充，-1 主动卸空
---@field variant boolean 是否启用三件变体

---@class JiuDouSealState
---@field rev integer 档案修订号
---@field wins integer 已结算的个人战印首领胜场
---@field sand integer 印砂
---@field counts integer[] 九模板已获得数量，最多六枚
---@field pity integer[] 紫橙红连续未获得次数
---@field levels integer[] 天地人强化等级
---@field sets integer[] 本轮三个已开启组的套系编号，未开启为 0
---@field prefer integer 下组偏好，0 为默认顺序
---@field target integer 满星后的首件定向模板
---@field focus integer 满星首件指定战法，0 为未指定
---@field bag JiuDouSealItem[] 前 36 格常规仓库，最后 2 格收件
---@field presets JiuDouSealPreset[] 四英雄各两条专精

local M = {}
M.tiers = {"精良","稀有","史诗","传说","神话"}
M.sets = {"破军","通玄","镇岳"}
M.parts = {"天","地","人"}
M.names = {"天枢","地煞","先锋","天书","地脉","灵引","天门","地垒","守心"}
M.rates = {
    {40,45,14,1,0}, {20,45,28,6,1}, {10,30,40,17,3},
    {0,20,45,28,7}, {0,10,45,33,12},
}
M.sand = {8,10,12,14,16}
M.price = {6,8,10,12,16,20,24,28,36,40}
M.salvage = {2,4,8,16,32}
M.grades = {"D","C","B","A","S"}
M.lines = {a={"强袭","术法","驭灵"}, b={"斩首","破阵","清剿"}, c={"厚土","回春","灵泉"}}
local grades = {
    {70,25,5,0,0}, {35,45,18,2,0}, {10,30,40,18,2},
    {0,10,35,45,10}, {0,0,15,55,30},
}
local tactics = {{50,30,20}, {30,50,20}, {40,40,20}}
local common = {50,25,25}
local starBonus = {[0]=0, 50, 75, 100}
local pityLimit = {3,4,11}

local function integer(n, lo, hi)
    return type(n) == "number" and n >= lo and n <= hi and n % 1 == 0
end

---@return JiuDouSealState
function M.new()
    local state = {
        rev=0, wins=0, sand=0, pity={0,0,0}, levels={0,0,0}, counts={0,0,0,0,0,0,0,0,0},
        sets={0,0,0}, prefer=0, target=1, focus=0, bag={}, presets={},
    }
    for i=1,8 do state.presets[i] = {0,0,0,variant=false} end
    return state
end

---@param t integer 模板
---@return integer 槽位
function M.part(t)
    return (t-1)%3+1
end

---@param t integer 模板
---@return integer 套系
function M.set(t)
    return math.floor((t-1)/3)+1
end

---@param stage integer 实际关卡
---@return integer 掉率档
function M.band(stage)
    return stage <= 5 and 1 or stage <= 10 and 2 or stage <= 15 and 3 or stage < 20 and 4 or 5
end

---@param count integer 模板累计数
---@return integer 星级
function M.star(count)
    return count >= 6 and 3 or count >= 3 and 2 or count > 0 and 1 or 0
end

---@param s JiuDouSealState
---@param item JiuDouSealItem
---@return integer 共享模板星级和槽位强化后的主属性
function M.primary(s,item)
    return starBonus[M.star(s.counts[item.t])] + 10 + item.q*10 + 4*s.levels[M.part(item.t)]
end

---@param pool string 词条池 a、b 或 c
---@param code integer 词条编码
---@return string 名称
---@return string 档位
---@return integer 数值
---@return integer 种类
function M.line(pool,code)
    if not M.lines[pool] or not integer(code,1,15) then return "", "", 0, 0 end
    local kind, grade = math.floor((code-1)/5)+1, (code-1)%5+1
    local value = 5 + grade*5
    if pool == "c" then value = (15 + grade*5) * (kind == 1 and 1 or 5) end
    return M.lines[pool][kind], M.grades[grade], value, kind
end

---@param s JiuDouSealState
---@param id integer 永久编号
---@return JiuDouSealItem|nil, integer|nil
function M.find(s,id)
    if id and id > 0 then
        for i,item in ipairs(s.bag) do
            if item.id == id then return item, i end
        end
    end
end

---@param s JiuDouSealState
---@param id integer 单件编号
---@return integer[] 正在引用单件的预设序号
function M.refs(s,id)
    local refs = {}
    if id and id > 0 then
        for i,p in ipairs(s.presets) do
            if p[1]==id or p[2]==id or p[3]==id then refs[#refs+1]=i end
        end
    end
    return refs
end

---@param item JiuDouSealItem
---@return boolean 是否有 S 级词条
function M.has_s(item)
    return item.a%5 == 0 or (item.b>0 and item.b%5 == 0) or (item.c>0 and item.c%5 == 0)
end

-- 每次调用单独复制轮次状态。跨组时只在第一件确定套系，后续偏好不影响已开始的组。
local function templates(s,draw)
    local sets = {s.sets[1],s.sets[2],s.sets[3]}
    if s.wins >= 27 then
        local second = draw and draw(8) or 0
        if second >= s.target then second = second + 1 end
        return s.target, second, sets
    end
    local function next_template(pos)
        if pos%9 == 0 then sets = {0,0,0} end
        local group = math.floor(pos%9/3)+1
        if pos%3 == 0 then
            for _,n in ipairs({s.prefer,1,2,3}) do
                if n ~= 0 and n ~= sets[1] and n ~= sets[2] and n ~= sets[3] then
                    sets[group] = n
                    break
                end
            end
        end
        return (sets[group]-1)*3 + pos%3 + 1
    end
    local first = next_template(2*s.wins)
    local second = next_template(2*s.wins+1)
    return first, second, sets
end

---@param s JiuDouSealState
---@return integer, integer 预告两个模板编号，0 表示随机
function M.preview(s)
    local first, second = templates(s)
    return first, second
end

---@param s JiuDouSealState
---@return boolean, string|nil
function M.can_reward(s)
    if s.wins >= 536870911 then return false,"战印胜场已达上限" end
    if #s.bag > 36 then return false,"请先腾出两个空格" end
    if s.focus ~= 0 then
        if s.wins < 27 or not integer(s.focus,1,3) then return false,"战法定向无效" end
        if s.sand < 40 then return false,"印砂不足，请取消战法定向" end
    end
    return true
end

-- 独立个人序列只取外部提供的同步种子，不消费怪物、技能等随机序列。
local function random_draw(seed)
    local state = seed % 2147483646 + 1
    return function(n)
        local limit = 2147483646 - 2147483646 % n
        repeat
            state = (state * 48271) % 2147483647
        until state <= limit
        return (state-1) % n + 1
    end
end

local function pick(draw,weights)
    local rolled = draw(100)
    for i,weight in ipairs(weights) do
        rolled = rolled - weight
        if rolled <= 0 then return i end
    end
end

local function roll_line(draw,q,weights,focus)
    local kind = focus and focus > 0 and focus or pick(draw,weights)
    return (kind-1)*5 + pick(draw,grades[q])
end

-- 前两次保护先于常规保底。低关卡不改变尚未解锁的计数，保底按整次挑战结算。
local function qualities(s,band,draw)
    local q = {pick(draw,M.rates[band]), pick(draw,M.rates[band])}
    if s.wins == 0 then
        q[1], q[2] = math.max(q[1],2), math.max(q[2],2)
    elseif s.wins == 1 then
        q[1] = math.max(q[1],3)
    end
    for i=math.min(band,3),1,-1 do
        if s.pity[i] >= pityLimit[i] then
            if math.max(q[1],q[2]) < i+2 then q[1] = i+2 end
            break
        end
    end
    return q
end

---@param s JiuDouSealState
---@param stage integer 实际通关关卡
---@param seed integer 本人本场独立种子
---@param preset integer 实战专精预设
---@return JiuDouSealItem[]|nil, string|nil 两枚战印或拒绝原因
function M.reward(s,stage,seed,preset)
    local ok, reason = M.can_reward(s)
    if not ok then return nil,reason end
    if not integer(stage,1,20) or not integer(preset,1,8) or not integer(seed,-4294967295,4294967295) then
        return nil,"战印结算参数无效"
    end
    local draw, band = random_draw(seed), M.band(stage)
    local balance = s.sand + M.sand[band] - (s.focus ~= 0 and 40 or 0)
    if balance > 68719476735 then return nil,"印砂已达上限" end
    local first, second, sets = templates(s,draw)
    local tiers = qualities(s,band,draw)
    local items = {}
    for i,t in ipairs({first,second}) do
        local q = tiers[i]
        local item = {id=2*s.wins+i, t=t, q=q, stage=stage, lock=q>=4, b=0, c=0}
        item.a = roll_line(draw,q,tactics[M.set(t)],i==1 and s.focus or 0)
        if q>=3 then item.b = roll_line(draw,q,common) end
        if q>=4 then item.c = roll_line(draw,q,common) end
        items[i] = item
    end
    for i=1,math.min(band,3) do
        s.pity[i] = math.max(tiers[1],tiers[2]) >= i+2 and 0 or s.pity[i]+1
    end
    local plan = s.presets[preset]
    for _,item in ipairs(items) do
        s.bag[#s.bag+1] = item
        s.counts[item.t] = math.min(6,s.counts[item.t]+1)
        local slot = M.part(item.t)
        if plan[slot] == 0 then plan[slot] = item.id end
    end
    s.sand = balance
    s.wins, s.sets, s.focus = s.wins+1, sets, 0
    return items
end

---@class JiuDouSealStats
---@field main integer[] 天地人主属性
---@field a integer[] 三种战法未封顶值
---@field b integer[] 三种猎场未封顶值
---@field c integer[] 三种生机未封顶值
---@field pair integer 当前激活套系，0 为未激活
---@field three boolean 是否三件同套
---@field variant boolean 是否实际启用变体
---@field life integer 生命上限加成
---@field heal integer 治疗加成
---@field mana integer 回蓝加成

---@param s JiuDouSealState
---@param preset integer 专精预设
---@param previewItem? JiuDouSealItem 待比较单件，替换同部位后重新计算
---@return JiuDouSealStats
function M.stats(s,preset,previewItem)
    local result = {main={0,0,0}, a={0,0,0}, b={0,0,0}, c={0,0,0}, pair=0}
    local n, plan = {0,0,0}, s.presets[preset]
    for slot=1,3 do
        local item = previewItem and M.part(previewItem.t)==slot and previewItem or M.find(s,plan[slot])
        if item then
            local set = M.set(item.t)
            n[set] = n[set]+1
            if n[set]>=2 then result.pair = set end
            result.main[slot] = M.primary(s,item)
            for _,pool in ipairs({"a","b","c"}) do
                if item[pool] > 0 then
                    local _,_,value,kind = M.line(pool,item[pool])
                    result[pool][kind] = result[pool][kind]+value
                end
            end
        end
    end
    result.three = n[result.pair] == 3
    result.variant = result.three and plan.variant == true
    local setLife = result.pair == 3 and (result.variant and 200 or 300) or 0
    result.life = result.main[2] + math.min(100,result.c[1]) + setLife
    result.heal = math.min(500,result.c[2])
    result.mana = math.min(500,result.c[3])
    return result
end

local sourceIndex = {basic=1,skill=2,summon=3,equipment=3}
local targetIndex = {boss=1,elite=2,normal=3}

---@param stats JiuDouSealStats
---@param source string basic / skill / summon / equipment
---@param target string boss / elite / normal
---@return integer, integer, integer 直伤增幅、溢出词条、套效单项
function M.damage(stats,source,target)
    local a,b = sourceIndex[source],targetIndex[target]
    if not a or not b then return 0,0,0 end
    local set, extra = stats.pair, 0
    if (set==1 and source=="basic") or (set==2 and source=="skill") then
        extra = stats.variant and 200 or 300
    elseif stats.variant and ((set==1 and source=="summon") or (set==2 and source=="equipment")
        or (set==3 and target=="boss" and a<=2)) then
        extra = 100
    end
    local lines = stats.a[a]+stats.b[b]
    return stats.main[b==1 and 1 or 3]+math.min(100,lines)+extra, math.max(0,lines-100), extra
end

---@param s JiuDouSealState
---@param slot integer 天地人槽位
---@param target integer 目标强化等级
---@return integer|nil 总消耗
function M.cost(s,slot,target)
    if not integer(slot,1,3) or not integer(target,s.levels[slot]+1,10) then return nil end
    local cost = 0
    for i=s.levels[slot]+1,target do cost = cost+M.price[i] end
    return cost
end

local function disposable(s,item)
    return not item.lock and #M.refs(s,item.id)==0
end

-- 同模板已有保留件时只分解其余合格重复件。全为候选时保留最高品质、最高档、最早取得的一件。
---@param s JiuDouSealState
---@param compareId integer 正在比较的单件编号，0 表示无
---@param fresh? JiuDouSealItem[] 当次新掉落
---@return JiuDouSealItem[], integer 候选单件和分解总收益
function M.batch(s,compareId,fresh)
    local keep, skip, selected, sand = {}, {}, {}, 0
    for _,item in ipairs(fresh or {}) do skip[item.id] = true end
    for _,item in ipairs(s.bag) do
        local t = item.t
        if item.id == compareId or skip[item.id] or item.q>2 or M.has_s(item) or not disposable(s,item) then
            skip[item.id], keep[t] = true, true
        elseif keep[t] ~= true then
            local old = keep[t]
            if not old or item.q > old.q or (item.q == old.q and (item.a-1)%5 > (old.a-1)%5) then
                keep[t] = item
            end
        end
    end
    for _,item in ipairs(s.bag) do
        if not skip[item.id] and keep[item.t] ~= item then
            selected[#selected+1] = item
            sand = sand + M.salvage[item.q]
        end
    end
    return selected,sand
end

-- 调用方先核对提交版本。规则层重新计算候选，整批检查通过后才移除。
local function salvage(s,items,sand)
    if #items == 0 then return false,"没有可分解的重复件" end
    if s.sand+sand > 68719476735 then return false,"印砂已达上限" end
    local removed, rest = {}, {}
    for _,item in ipairs(items) do
        if not disposable(s,item) then return false,"请先解锁并从所有预设卸下" end
        removed[item.id] = true
    end
    for _,item in ipairs(s.bag) do
        if not removed[item.id] then rest[#rest+1] = item end
    end
    s.sand, s.bag = s.sand+sand, rest
    return true
end

---@param s JiuDouSealState
---@param preset integer 专精预设
---@param op string 操作名，单件操作以永久编号为参数
---@param x integer 单件编号、槽位或新设置
---@param y? integer 强化目标等级
---@param fresh? JiuDouSealItem[] 本次新掉落，仅用于批量保护
---@return boolean, string|nil 是否生效和拒绝原因
function M.action(s,preset,op,x,y,fresh)
    if not integer(preset,1,8) or not integer(x,0,1073741823) then return false,"战印操作参数无效" end
    local plan = s.presets[preset]
    if op == "upgrade" then
        local cost = M.cost(s,x,y)
        if not cost then return false,"强化目标无效" end
        if cost > s.sand then return false,"印砂不足" end
        s.levels[x],s.sand = y,s.sand-cost
    elseif op == "variant" then
        if x>1 or plan.variant == (x==1) then return false,"变体设置未变化" end
        if x==1 and not M.stats(s,preset).three then return false,"需要三件同套" end
        plan.variant = x==1
    elseif op == "off" then
        if x<1 or x>3 or plan[x]<=0 then return false,"该槽位未佩戴战印" end
        plan[x],plan.variant = -1,false
    elseif op == "prefer" then
        if x>3 or x==s.prefer or s.wins>=27 then return false,"下组偏好不可用或未变化" end
        s.prefer = x
    elseif op == "target" then
        if x<1 or x>9 or x==s.target or s.wins<27 then return false,"满星后可更改定向模板" end
        s.target = x
    elseif op == "focus" then
        if x>3 or x==s.focus or s.wins<27 then return false,"满星后可更改战法定向" end
        if x>0 and s.sand<40 then return false,"指定战法需要 40 印砂" end
        s.focus = x
    elseif op == "batch" then
        local items,sand = M.batch(s,x,fresh)
        return salvage(s,items,sand)
    else
        local item = M.find(s,x)
        if not item then return false,"战印不存在" end
        if op == "equip" then
            local part = M.part(item.t)
            if plan[part] == item.id then return false,"已经佩戴" end
            plan[part] = item.id
            if plan.variant and not M.stats(s,preset).three then plan.variant = false end
        elseif op == "lock" or op == "unlock" then
            if item.lock == (op=="lock") then return false,"锁定状态未变化" end
            item.lock = op=="lock"
        elseif op == "salvage" then
            return salvage(s,{item},M.salvage[item.q])
        else
            return false,"未知战印操作"
        end
    end
    return true
end

JiuDou.publish("gameplay.seal.rules",M)
return M
