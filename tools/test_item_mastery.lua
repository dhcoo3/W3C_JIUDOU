-- 真实物品表、原生拾取事件、异步背包写入、信使代理、合成提交和回滚。
local root = "Build/projects/JiuDou/scripts/globals/"
local function game(name) return dofile(root.."jiudou/gameplay/"..name..".lua") end
local callbacks, carrier, item = {}
local failInsert = false
local function noop() end
local function raw(code) return string.unpack(">I4", code) end
local j = {
    Player=function(id) return id end, CreateTrigger=noop, TriggerRegisterPlayerUnitEvent=noop,
    TriggerAddAction=noop, CreateTimer=noop, TimerStart=function(_,_,_,f) callbacks[#callbacks+1]=f end,
    GetManipulatingUnit=function() return carrier end, GetManipulatedItem=function() return item end,
    GetItemTypeId=function(obj) return obj.id end, CreateItem=function(id) return {id=id} end,
    UnitItemInSlot=function(u,k) return u[k] or 0 end, GetUnitX=noop, GetUnitY=noop, RemoveItem=noop,
    UnitRemoveItem=function(u,i)
        for k=0,5 do if u[k]==i then u[k]=nil break end end
    end,
    UnitAddItem=function(u,i)
        if failInsert then failInsert=false return false end
        for k=0,5 do if not u[k] then u[k]=i return true end end
        return false
    end,
}
J={Common=j}
dofile(root.."jiudou/core/00_namespace.lua")
dofile(root.."config/items.lua")
local book=game("meta/items")
local catalog=game("adventure/catalog")
local function full(kind,count,at,hp)
    local xp,sorted={},{}
    local list=book[kind]
    assert(#list==count and #book.order(kind)==count)
    for i,index in ipairs(book.order(kind)) do
        assert(not sorted[index])
        sorted[index]=true
        local entry=assert(list[index])
        assert(entry.icon:find(".blp",1,true) and entry.name~="" and entry.source~="")
        if kind=="relic" then
            assert(catalog.region[index]==math.ceil(i/4) and entry.name==catalog.items[index][1])
        else
            assert(index==i and entry.name==JiuDou.config.items[entry.rawcode].Name)
        end
        xp[i]=100
    end
    local stats,levels,items=book.bonus(kind,xp)
    assert(levels==50*count and items==count and stats.attack==at and stats.health==hp)
    return stats
end
full("equipment",35,750,1000)
local totals=full("relic",36,900,750)
assert(totals.strength==50 and totals.agility==50 and totals.intelligence==50)
assert(book.relic[2].stat=="intelligence" and book.relic[4].stat=="agility" and book.relic[5].stat=="strength")
assert(book.POWER==1 and book.STEP==1 and book.AWARD==1 and book.MAX_XP==100)
for _,test in ipairs({{0,0,0,2},{1,0,1,1},{2,1,0,2},{99,49,1,1},{100,50,2,0},{101,50,2,0}}) do
    local level,current,left=book.level(test[1])
    assert(level==test[2] and current==test[3] and left==test[4])
end
local stats,levels,count=book.bonus("equipment",{1,2,0})
assert(count==2 and levels==1 and stats.attack==1)
print("PASS 35 equipment, 36 relics in 9 areas, 3550 levels, five fixed stats and mastery boundaries")

local store=game("equipment/instance")
local pickup=game("equipment/pickup")
local tx=game("equipment/transaction")
local grant=game("equipment/main")
JiuDou.publish("gameplay.equipment.stats",{refresh=noop})
JiuDou.publish("gameplay.equipment.auto_skill",{refresh_hero=noop})
local uid=0
local function make(code)
    local def=assert(JiuDou.config.items[code])
    uid=uid+1
    return store.create({rawcode=code,level=def.equipLevel,templateId=def.equipmentTemplateId,uid=uid})
end
local function ground(code)
    local eq=make(code)
    store.bind_item(j.CreateItem(raw(code)),eq)
    return eq
end
local function flush()
    while #callbacks>0 do table.remove(callbacks,1)() end
end
local function take(u,eq)
    carrier,item=u,eq.item
    pickup.handle_pickup() -- 先派发事件，稍后原生格位才出现装备。
    assert(j.UnitAddItem(u,item))
end
local function drop(u,eq)
    carrier,item=u,eq.item
    pickup.handle_drop()
    j.UnitRemoveItem(u,item)
end
local hero,bird,peer={},{},{}
hero[3]=ground("I0A1").item
local changes=0
pickup.start({{playerId=0,unit=hero},{playerId=1,unit=peer}},false,function(_,_,reason)
    if reason~="initial" then changes=changes+1 end
end)
assert(pickup.register_inventory_proxy(hero,bird))
local mine=book.seen(0,"equipment")
local theirs=book.seen(1,"equipment")
assert(mine[6] and not next(theirs))
local sword=ground("I0W1")
assert(not mine[1])
take(bird,sword)
assert(not mine[1] and book.snapshot(0,"equipment")[1])
flush()
assert(changes==0 and mine[1] and not next(theirs))
drop(bird,sword)
take(peer,sword)
flush()
assert(mine[1] and theirs[1])
drop(peer,sword)
flush()
take(hero,sword)
flush()
local shield=ground("I0H1")
take(bird,shield)
flush()
assert(mine[26] and not theirs[26])
local nextTier=make("I0W2")
failInsert=true
assert(not tx.combine(hero,0,sword.uid,bird,0,shield.uid,nextTier))
assert(not mine[2] and hero[0]==sword.item and bird[0]==shield.item)
assert(tx.combine(hero,0,sword.uid,bird,0,shield.uid,nextTier))
assert(mine[1] and mine[2] and mine[26])
for i=1,10 do
    local other=ground("I0W1")
    take(bird,other)
    drop(bird,other)
    flush()
end
local frozen=book.snapshot(0,"equipment")
local n=0
for _ in pairs(frozen) do n=n+1 end
assert(n==4 and frozen[6] and frozen[1] and frozen[2] and frozen[26])
failInsert=true
local created,added=grant.add_instance_to_hero(hero,make("I0T4"),0,0)
assert(created and not added and not mine[19])
created,added=grant.add_instance_to_hero(hero,make("I0T4"),0,0)
assert(created and added and mine[19] and not frozen[19])
store.reset()
assert(not next(book.seen(0,"equipment")))
print("PASS player/courier inventory confirmation, transfers, failed grant, repeated acquisition, merge rollback and frozen results")
