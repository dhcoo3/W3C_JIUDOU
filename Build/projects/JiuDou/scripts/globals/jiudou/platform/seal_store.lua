--- 战印是一个版本化快照。仅写变化页的另一份副本，最后切换 JT1SEAL。
local M = {}
local schema = JiuDou.module("platform.archive_schema")
local adapter = JiuDou.module("platform.kk_adapter")
local rules = JiuDou.module("gameplay.seal.rules")
local alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
local digits = {}
for i=1,64 do digits[alphabet:sub(i,i)] = i-1 end

local function number(n, width, limit)
    assert(type(n)=="number" and n >= 0 and n%1==0 and n <= (limit or 64^width-1))
    local raw = ""
    for i=1,width do
        local index = n%64 + 1
        raw = alphabet:sub(index,index) .. raw
        n = math.floor(n/64)
    end
    return raw
end

local function reader(raw)
    local pos = 0
    return function(width)
        local n = 0
        for i=1,width do
            pos = pos+1
            n = n*64 + assert(digits[raw:sub(pos,pos)])
        end
        return n
    end
end

local function checksum(raw)
    local a,b = 17,31
    for i=1,#raw do
        a = (a*131.0 + raw:byte(i))%2147483647
        b = (b*257.0 + raw:byte(i))%2147483629
    end
    return number(a,6)..number(b,6)
end

-- 1 账号，2 八套预设，3 至 10 每页最多五枚。预设引用快照中的位置，解码后还原永久编号。
local function pages_for(s)
    assert(#s.bag<=38 and #s.presets==8 and #s.counts==9)
    local body = number(s.wins,5,536870911)..number(s.sand,6)
    local total = 0
    for i=1,3 do
        body = body..number(s.pity[i],1,({3,4,11})[i])..number(s.levels[i],1,10)..number(s.sets[i],1,3)
    end
    for i=1,9 do
        body = body..number(s.counts[i],1,6)
        total = total+s.counts[i]
    end
    assert(total == math.min(s.wins*2,54))
    assert(s.target>=1 and (s.wins==0 or (s.stamp and #s.stamp==16)))
    body = body..number(s.prefer,1,3)..number(s.target,1,9)..number(s.focus,1,3)..(s.stamp or "")
    local pages, positions = {body, ""}, {[0]=0,[-1]=39}
    for i,item in ipairs(s.bag) do
        local page = 3+math.floor((i-1)/5)
        assert(item.id>=1 and not positions[item.id] and item.id<=s.wins*2)
        assert(item.t>=1 and item.t<=9 and s.counts[item.t]>0 and item.stage>=1 and item.q>=1)
        assert(item.a>0 and (item.b>0)==(item.q>=3) and (item.c>0)==(item.q>=4))
        positions[item.id] = i
        pages[page] = (pages[page] or "") .. number(item.id,5) .. number(item.t+(item.lock and 16 or 0),1)
            .. number(item.q,1,5)..number(item.a,1,15)..number(item.b,1,15)..number(item.c,1,15)..number(item.stage,1,20)
    end
    for _,p in ipairs(s.presets) do
        for slot=1,3 do
            local index = assert(positions[p[slot]])
            if index>0 and index<39 then assert((s.bag[index].t-1)%3+1 == slot) end
            pages[2] = pages[2] .. number(index,1)
        end
        pages[2] = pages[2] .. (p.variant and "1" or "0")
    end
    return pages
end

local function decode(pages,rev,count)
    local s = rules.new()
    local read = reader(pages[1])
    s.rev, s.wins, s.sand = rev, read(5), read(6)
    for i=1,3 do s.pity[i],s.levels[i],s.sets[i] = read(1),read(1),read(1) end
    for i=1,9 do s.counts[i]=read(1) end
    s.prefer,s.target,s.focus = read(1),read(1),read(1)
    s.stamp = pages[1]:sub(33)
    if s.stamp=="" then s.stamp=nil end
    for i=1,count do
        if (i-1)%5==0 then read=reader(pages[3+math.floor((i-1)/5)]) end
        local id, tag, q, a, b, c, stage = read(5),read(1),read(1),read(1),read(1),read(1),read(1)
        s.bag[i]={id=id,t=tag%16,lock=tag>=16,q=q,a=a,b=b,c=c,stage=stage}
    end
    read = reader(pages[2])
    for _,p in ipairs(s.presets) do
        for slot=1,3 do
            local index = read(1)
            p[slot] = index==0 and 0 or index==39 and -1 or s.bag[index].id
        end
        p.variant = read(1)==1
    end
    local canonical = pages_for(s)
    for i,v in ipairs(pages) do assert(canonical[i]==v) end
    return s
end

local function page_key(i, bank)
    if i==2 then return schema.key("preset","test",1+bank) end
    return schema.key("bag","test",i==1 and 17+bank or (i-3)*2+1+bank)
end

local function bank(mask,i) return math.floor(mask/2^(i-1))%2 end

local function header(rev,mask,count,pages)
    local prefix = "1"..number(rev,5)..number(mask,2,1023)..number(count,1,38)
    return prefix..checksum(prefix..table.concat(pages,":"))
end

function M.valid(key,value)
    if type(value)~="string" or not value:match("^[a-zA-Z0-9_%-]+$") then return false end
    if key=="JT1SEAL" then return #value==21 and value:sub(1,1)=="1" end
    if key:sub(4,6)=="SET" then return #value==32 end
    if tonumber(key:sub(-2))>=17 then return #value==48 or #value==32 end
    return #value<=55 and #value%11==0
end

local function load_snapshot(player)
    local function fetch(key)
        local raw = adapter.request("String",5,player,key)
        assert(adapter.request("Integer",6,player)==0 and type(raw)=="string")
        return raw
    end
    local raw = fetch("JT1SEAL")
    if raw=="" then return {head="0", mask=0, pages={}, s=rules.new()} end
    assert(M.valid("JT1SEAL",raw))
    local read = reader(raw:sub(2))
    local rev,mask,count = read(5),read(2),read(1)
    assert(rev>0 and count<=38 and mask<=1023)
    local pages = {}
    for i=1,2+math.ceil(count/5) do
        local key = page_key(i,bank(mask,i))
        pages[i] = fetch(key)
        assert(M.valid(key,pages[i]))
    end
    assert(header(rev,mask,count,pages)==raw)
    return {head=raw, mask=mask, pages=pages, s=decode(pages,rev,count)}
end

function M.read(player)
    local ok,record = pcall(load_snapshot,player)
    if ok then return record end
end

function M.copy(value)
    if type(value)~="table" then return value end
    local result = {}
    for k,v in pairs(value) do result[k]=M.copy(v) end
    return result
end

-- 先验证完整候选，再写非活动页。提交失败时禁止继续使用回执不明的资产。
local function commit(id,record,s)
    assert(s.rev>record.s.rev)
    local pages, mask, changes = pages_for(s),record.mask,{}
    for i,v in ipairs(pages) do
        if record.pages[i]~=v then
            local active = bank(mask,i)
            mask = mask+(1-2*active)*2^(i-1)
            changes[#changes+1]={page_key(i,1-active),v}
        end
    end
    local head = header(s.rev,mask,#s.bag,pages)
    for _,change in ipairs(changes) do assert(adapter.write(id,change[1],change[2])) end
    assert(adapter.write(id,"JT1SEAL",head))
    return {head=head,mask=mask,pages=pages,s=M.copy(s)}
end

function M.save(id,record,s)
    local ok,result = pcall(commit,id,record,s)
    if ok then return result end
    print("JD_SEAL pending player="..id.." revision="..s.rev)
end

JiuDou.publish("platform.seal_store",M)
return M
