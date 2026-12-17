-- The six-slot schema lives only in the offline GM package until the KK codec is migrated.
local M = JiuDou.gameplay.seal.rules
local C = require("jd_seal6_config")
local display = require("jd_seal6_attributes")
local legacyAction = M.action
M.parts, M.sets, M.attributes, M.mains = C.parts, C.sets, C.stats, C.mains
M.capacity, M.maxLevel = 72, 100
M.names = {}
for _, group in ipairs(C.names) do
    for _, name in ipairs(group) do M.names[#M.names+1] = name end
end
M.lineCount = {1,1,2,2,3}
local bands = {
    {40,45,14,1,0}, {20,45,28,6,1}, {10,30,40,17,3},
    {0,20,45,30,5}, {0,10,45,35,10},
}
M.rates = bands
local grades = {
    {70,25,5,0,0}, {35,45,18,2,0}, {10,30,40,18,2},
    {0,10,35,45,10}, {0,0,15,55,30},
}
local thresholds = {3,4,11}
local bonus = {[0]=0,0,5,10}

-- Keep at least one copy of each template. Six-slot rolls store the grade in rolls[1].
function M.batch(s,compareId,fresh)
    local keep,protected,selected,sand={},{},{},0
    for _,item in ipairs(fresh or {}) do protected[item.id]=true end
    for _,item in ipairs(s.bag) do
        local t=item.t
        if item.id==compareId or protected[item.id] or item.q>2 or item.lock
            or M.has_s(item) or #M.refs(s,item.id)>0 then
            protected[item.id],keep[t]=true,true
        elseif keep[t]~=true then
            local old=keep[t]
            local grade=(item.rolls[1]-1)%5
            if not old or item.q>old.q or (item.q==old.q and grade>(old.rolls[1]-1)%5) then
                keep[t]=item
            end
        end
    end
    for _,item in ipairs(s.bag) do
        if not protected[item.id] and keep[item.t]~=item then
            selected[#selected+1]=item
            sand=sand+M.salvage[item.q]
        end
    end
    return selected,sand
end

local function integer(n, lo, hi)
    return type(n)=="number" and n%1==0 and n>=lo and n<=hi
end

function M.part(t) return (t-1)%6+1 end
function M.set(t) return math.floor((t-1)/6)+1 end

function M.new()
    local state = {rev=0,wins=0,sand=0,pity={0,0,0},levels={0,0,0,0,0,0},
        prefer=1,target=0,focus=0,counts={},bag={},presets={}}
    for i=1,36 do state.counts[i]=0 end
    for i=1,8 do state.presets[i]={0,0,0,0,0,0} end
    return state
end

function M.value(key, amount)
    return tostring(amount)..(C.stats[key][2] and "%" or "")
end

function M.primary(s,item,level)
    local slot=M.part(item.t)
    local p=5+5*item.q+bonus[M.star(s.counts[item.t])]+math.floor((level or s.levels[slot])/5)
    if slot==1 then return p end
    if slot==2 then return p*5 end
    if slot==3 then return math.floor(p/6) end
    if slot==6 then return math.floor(p/2) end
    return math.floor(p/10)
end

function M.pool(slot) return C.pools[slot] end

function M.affix(item,code)
    local pool=C.pools[M.part(item.t)]
    local index=math.floor((code-1)/5)+1
    local grade=(code-1)%5+1
    local key=pool[index]
    if not key then return end
    return key,C.stats[key][3][grade],M.grades[grade]
end

function M.refs(s,id)
    local refs={}
    for index,preset in ipairs(s.presets) do
        for slot=1,6 do
            if preset[slot]==id then refs[#refs+1]=index break end
        end
    end
    return refs
end

function M.has_s(item)
    for _,code in ipairs(item.rolls) do if code%5==0 then return true end end
    return false
end

function M.cost(s,slot,target)
    if not integer(slot,1,6) or not integer(target,s.levels[slot]+1,M.maxLevel) then return end
    local total=0
    for level=s.levels[slot]+1,target do
        total=total+(level<=20 and 1 or level<=80 and 2 or 3)
    end
    return total
end

function M.stats(s,preset,preview)
    local result={attrs={},counts={0,0,0,0,0,0},bonus={},pair=0,rank=0,life=0,heal=0,mana=0}
    local function add(key,n)
        result.attrs[key]=(result.attrs[key] or 0)+n
    end
    for slot=1,6 do
        local item=preview and M.part(preview.t)==slot and preview or M.find(s,s.presets[preset][slot])
        if item then
            local set=M.set(item.t)
            result.counts[set]=result.counts[set]+1
            local value=M.primary(s,item)
            if slot==3 then
                add("strength",value) add("agility",value) add("intelligence",value)
            else
                add(M.mains[slot],value)
            end
            for _,code in ipairs(item.rolls) do
                local key,n=M.affix(item,code)
                if key then add(key,n) end
            end
        end
    end
    for set,count in ipairs(result.counts) do
        if count>=2 and count>result.rank then result.pair,result.rank=set,count end
        for tier=1,math.floor(count/2) do
            local buff=C.setsBonus[set][tier]
            local label={}
            if tier==3 then
                label[1]=buff
                result.effect=set
            else
                local keys={}
                for key in pairs(buff) do keys[#keys+1]=key end
                table.sort(keys)
                for _,key in ipairs(keys) do
                    add(key,buff[key])
                    label[#label+1]=display.label(key).." +"..M.value(key,buff[key])
                end
            end
            result.bonus[#result.bonus+1]={set=set,tier=tier*2,text=table.concat(label,"  ")}
        end
    end
    return result
end
-- The common hero stat source supplies damage and life. Disable the three-slot legacy modifiers.
function M.damage() return 0,0,0 end

function M.set_description(set,tier)
    if tier==6 then return C.setsBonus[set][3].." · "..C.effects[set] end
    local parts={}
    for key,v in pairs(C.setsBonus[set][tier/2]) do parts[#parts+1]=display.label(key).." +"..M.value(key,v) end
    table.sort(parts)
    return table.concat(parts,"  ")
end

local function choose_first(s)
    if s.wins<3 then return (s.prefer-1)*6+2*s.wins+1 end
    if s.target>0 then return s.target end
    local first=(s.prefer-1)*6+1
    for t=first+1,(s.prefer-1)*6+6 do
        if s.counts[t]<s.counts[first] then first=t end
    end
    return first
end

function M.preview(s)
    local first=choose_first(s)
    return first,s.wins<3 and first+1 or 0
end

function M.can_reward(s)
    if s.wins>=536870911 then return false,"战印胜场已达上限" end
    if #s.bag>M.capacity then return false,"请先腾出两个空格" end
    return true
end

local function random(seed)
    local state=seed%2147483646+1
    return function(n)
        local limit=2147483646-2147483646%n
        repeat state=(state*48271)%2147483647 until state<=limit
        return (state-1)%n+1
    end
end

local function roll(draw,weights)
    local n=draw(100)
    for i,w in ipairs(weights) do
        n=n-w
        if n<=0 then return i end
    end
end

function M.reward(s,stage,seed,preset)
    local ok,reason=M.can_reward(s)
    if not ok then return nil,reason end
    if not integer(stage,1,20) or not integer(preset,1,8) or not integer(seed,-4294967295,4294967295) then
        return nil,"战印结算参数无效"
    end
    local draw,band=random(seed),M.band(stage)
    local first,second=M.preview(s)
    if second==0 then
        local choices={}
        for t=1,36 do if t~=first and s.counts[t]==0 then choices[#choices+1]=t end end
        if #choices==0 then for t=1,36 do if t~=first then choices[#choices+1]=t end end end
        second=choices[draw(#choices)]
    end
    local q={roll(draw,bands[band]),roll(draw,bands[band])}
    if s.wins==0 then q[1],q[2]=math.max(q[1],2),math.max(q[2],2)
    elseif s.wins==1 then q[1]=math.max(q[1],3) end
    local unlocked=stage>=11 and 3 or stage>=6 and 2 or 1
    for i=unlocked,1,-1 do
        if s.pity[i]>=thresholds[i] then
            if math.max(q[1],q[2])<i+2 then q[1]=i+2 end
            break
        end
    end
    local focus=s.wins>=3 and s.sand>=40 and s.focus or 0
    if not integer(focus,0,#C.pools[M.part(first)]) then focus=0 end
    local sum=s.sand+M.sand[band]-(focus>0 and 40 or 0)
    if sum>68719476735 then return nil,"印砂已达上限" end
    local items={}
    for n,t in ipairs({first,second}) do
        local slot,set=M.part(t),M.set(t)
        local count=#C.pools[slot]
        local preferred=C.favored[set][slot]
        local firstRoll
        if n==1 and focus>0 then firstRoll=focus
        else
            local pick=draw(count+1)
            firstRoll=pick>count and preferred or pick
        end
        local available,rolls={},{}
        for i=1,count do if i~=firstRoll then available[#available+1]=i end end
        for i=1,M.lineCount[q[n]] do
            local index=i==1 and firstRoll or table.remove(available,draw(#available))
            rolls[i]=(index-1)*5+roll(draw,grades[q[n]])
        end
        local item={id=2*s.wins+n,t=t,q=q[n],stage=stage,lock=q[n]>=4,rolls=rolls}
        items[n],s.bag[#s.bag+1]=item,item
        s.counts[t]=math.min(s.counts[t]+1,6)
        if s.presets[preset][slot]==0 then s.presets[preset][slot]=item.id end
    end
    for i=1,unlocked do s.pity[i]=math.max(q[1],q[2])>=i+2 and 0 or s.pity[i]+1 end
    s.sand,s.wins,s.focus=sum,s.wins+1,0
    return items
end

function M.action(s,preset,op,x,y,fresh)
    if not integer(preset,1,8) or not integer(x,0,1073741823) then return false,"战印参数无效" end
    if op=="upgrade" then
        if not integer(x,1,6) or not M.find(s,s.presets[preset][x]) then return false,"请先装备此部位的战印" end
        local cost=M.cost(s,x,y)
        if not cost then return false,"强化目标无效" end
        if cost>s.sand then return false,"印砂不足" end
        s.levels[x],s.sand=y,s.sand-cost
    elseif op=="off" then
        if not integer(x,1,6) or s.presets[preset][x]<=0 then return false,"该槽位未佩戴战印" end
        s.presets[preset][x]=-1
    elseif op=="prefer" then
        if not integer(x,1,6) or x==s.prefer or (s.wins>0 and s.wins<3) then return false,"首套已确定或尚未变化" end
        s.prefer=x
    elseif op=="target" then
        if s.wins<3 or not integer(x,0,36) or x==s.target then return false,"首件定向尚未开放或设置未变化" end
        s.target,s.focus=x,0
    elseif op=="focus" then
        local first=choose_first(s)
        if s.wins<3 or not integer(x,0,#C.pools[M.part(first)]) or x==s.focus then return false,"词条定向不可用" end
        if x>0 and s.sand<40 then return false,"印砂不足" end
        s.focus=x
    elseif op=="variant" then
        return false,"套装按 2 / 4 / 6 件激活"
    else
        return legacyAction(s,preset,op,x,y,fresh)
    end
    return true
end

function M.fixture(kind)
    local s=M.new()
    if kind=="clear" then return s end
    local mixed=kind=="mix"
    s.sand,s.wins,s.target=10000,108,1
    local qualities={5,3,2,5,1,4, 2,4,1,3,5,2, 3,1,5,2,4,3,
        1,2,4,5,3,5, 4,3,2,1,5,3, 2,5,3,4,1,2}
    local demos={{2},{3},{4,3},{5,4},{5,4,3}}
    for slot=1,6 do s.levels[slot]=mixed and 10 or 100 end
    for t=1,36 do
        s.counts[t]=6
        local q=mixed and qualities[t] or 5
        local rolls={}
        for k,grade in ipairs(demos[q]) do rolls[k]=(C.demo[t][k]-1)*5+(mixed and grade or 5) end
        s.bag[t]={id=t,t=t,q=q,stage=20,lock=q>=4,rolls=rolls}
    end
    if mixed then
        -- Extra, unlocked duplicates provide material for salvage and pagination checks.
        for i=1,6 do s.bag[36+i]={id=36+i,t=i,q=1,stage=1,lock=false,rolls={1}} end
    end
    for _,preset in ipairs(s.presets) do
        for slot=1,6 do preset[slot]=slot end
        if mixed then preset[5],preset[6]=17,24 end
    end
    return s
end
