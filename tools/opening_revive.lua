-- 独立的复活回归副本。在沙盒内给测试英雄发 300 金并触发一次阵亡，
-- 通过原生商店购买装备，比较同一物品句柄、格位和实例。不能用作正常对局证据。
local j, core, api = J.Common, JiuDou.core, JiuDou.gameplay
local hero, box, uid, original, slot, killed, revived, done
local function raw(s)
    local a,b,c,d=s:byte(1,4)
    return ((a*256+b)*256+c)*256+d
end
api.runMode.dialog.show_root = function(cb)
    cb({category="PVE",name="普通模式",modeId=1,level=1})
end
core.events.on("game.running", function(data)
    hero=data.hero_results[1].unit
    JDTestLog("native SetItemDropOnDeath "..type(j.SetItemDropOnDeath))
end)
core.events.on("hero.revived", function(e)
    if e.unit==hero and killed then revived=true end
end)
local function buy()
    local location=JiuDou.config.mystery_shop.shops.SHOP_2
    local x,y=location.x,location.y
    if (j.GetUnitX(hero)-x)^2+(j.GetUnitY(hero)-y)^2>325^2 then
        j.IssuePointOrder(hero,"move",x,y)
        return
    end
    local shop,group=nil,j.CreateGroup()
    j.GroupEnumUnitsInRange(group,x,y,250,nil)
    j.ForGroup(group,function()
        local u=j.GetEnumUnit()
        if j.GetUnitTypeId(u)==raw(location.unitRawcode) then shop=u end
    end)
    j.DestroyGroup(group)
    if not shop then return end
    local before=api.gold.main.get(0)
    if j.IssueNeutralImmediateOrderById(j.Player(0),shop,raw("I0K1")) then
        box=true
        JDTestLog("BUY I0K1 gold="..before.." -> "..api.gold.main.get(0))
    end
end
local function step(t)
    local gear=api.equipment.instance
    if t>55 then error("timeout") end
    if t==1 then
        assert(api.gold.main.add(0,300,"test"))
    elseif not box then
        buy()
    elseif not killed then
        for i=0,5 do
            local item=gear.get_item_in_slot(hero,i)
            local instance=item and gear.get_by_item(item)
            if instance then
                original,slot,uid,killed=item,i,instance.uid,t
                JDTestLog("BEFORE t="..t.." uid="..uid.." slot="..slot)
                j.KillUnit(hero)
                return
            end
        end
    elseif revived then
        local item=gear.get_item_in_slot(hero,slot)
        assert(t-killed>=10 and j.GetWidgetLife(hero)>0.405,"revive time")
        assert(item==original and gear.get_by_item(item).uid==uid,"lost original item")
        assert(gear.get_by_uid(uid).item==item,"UID binding")
        JDTestLog("PASS REVIVED t="..t.." uid="..uid.." slot="..slot)
        done=true
        JDTestLog("END SCENARIO failures=0")
    end
end
core.events.on("pve.tick",function(clock)
    if done or not hero or clock.elapsed%1~=0 then return end
    local ok,err=pcall(step,clock.elapsed)
    if not ok then
        done=true
        JDTestLog("FAIL runtime "..tostring(err))
        JDTestLog("END SCENARIO failures=1")
    end
end,-125)
