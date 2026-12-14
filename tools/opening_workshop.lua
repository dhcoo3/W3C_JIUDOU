-- 只在单人 QA 副本中运行。捕获真实按钮回调并按场景调用，不模拟输入。
local j, core, api = J.Common, JiuDou.core, JiuDou.gameplay
local skill, gear = UIKit("jiudou_skill_tooltip"), UIKit("jiudou_equipment_tooltip")
local hero, done, clicks = nil, false, {}
local makeButton = UIButton
UIButton = function(key, ...)
    local control = makeButton(key, ...)
    local name = key:match("^jiudou_rogue_reward:(.*)")
    if name then
        local bind = control.onEvent
        control.onEvent = function(self, kind, ...)
            if kind == eventKind.uiLeftClick then clicks[name] = select(-1, ...) end
            return bind(self, kind, ...)
        end
    end
    return control
end
local function click(name)
    assert(clicks[name], "no action " .. name)()
end
api.runMode.dialog.show_root = function(cb)
    cb({category="PVE",name="普通模式",modeId=1,level=1})
end
core.events.on("game.running", function(data)
    hero = data.hero_results[1].unit
    j.SetUnitInvulnerable(hero, true)
    j.PauseUnit(hero, true)
    j.SelectHeroSkill(hero, ((65*256+48)*256+78)*256+49)
end)


-- 可控测试给予独立素材。按实际按钮回调发出同步操作，拒绝重放。
local gearApi,forge=api.equipment.instance,api.equipment.forge

local call=forge.apply
forge.apply=function(...)
    local ok,reason=call(...)
    JDTestLog("ACTION "..tostring(ok).." "..tostring(reason))
    return ok,reason
end
local function piece(k)
    local h=gearApi.get_item_in_slot(hero,k)
    return h and gearApi.get_by_item(h)
end
local function add(level)
    local obj=assert(api.equipment.main.create_instance(level))
    local ok,added=api.equipment.main.add_instance_to_hero(hero,obj,j.GetUnitX(hero),j.GetUnitY(hero))
    assert(ok and added,"inventory creation")
end
local function scene(name) JDTestLog("SCENE "..name) end
local function press(n) click("camp_row"..n) end
local function step(t)
    if t==2 then
        assert(api.gold.main.adjust_sync(0,10000,"QA"))
        add(4) add(1) add(1)
    elseif t==13 then click("camp_hammer0")
    elseif t==14 then
        assert(piece(0).level==4)
        scene("Forge")
    elseif t==16 then press(1) press(1)
    elseif t==18 then
        assert(piece(0).forgeRank==1 and api.gold.main.get(0)==9200,"stale packet")
        JDTestLog("PASS double-click debited once")
        press(2)
    elseif t==20 then
        assert(piece(0).reforges==1,"reforge")
        press(1)
    elseif t==22 then press(1)
    elseif t==24 then press(3)
    elseif t==25 then
        assert(piece(0).artifact and api.gold.main.get(0)==2300,"artifact")
        JDTestLog("PASS artifact remaining=2300")
        scene("Artifact")
    elseif t==27 then click("camp_hammer1")
    elseif t==28 then
        scene("Transfer")
        press(4)
    elseif t==30 then
        local bird=gearApi.get_inventory_proxy_by_player(0)
        assert(not piece(1) and gearApi.get_item_in_slot(bird,0),"courier transfer")
        JDTestLog("PASS courier transfer")
        click("camp_hammer0")
    elseif t==31 then press(5) press(5)
    elseif t==33 then
        assert(not piece(0) and piece(2) and api.gold.main.get(0)==2360,"artifact salvage")
        JDTestLog("PASS one-click artifact salvage")
        assert(api.experience.main.grant(0,20000))
    elseif t>=34 and t<56 then
        api.rogue.main.debug_timeout(0)
        if t==36 then api.runMode.workshop.open(2) end
        if t==37 then scene("Growth") end
        if t>=39 and t%2==1 and api.breakthrough.main.view(0).pending then press(1) end
        if t==50 then
            assert(api.breakthrough.main.result(0).count==5,"5 breakthroughs")
            JDTestLog("PASS five breakthroughs")
            press(1)
        end
    elseif t==56 then
        assert(api.breakthrough.main.result(0).sacrifices==1,"sacrifice")
        JDTestLog("PASS sacrifice")
        api.runMode.workshop.open(3)
    elseif t==57 then scene("Event")
    elseif t==59 then
        done=true
        JDTestLog("END SCENARIO failures=0")
    end
end
core.events.on("pve.tick",function(c)
    if done or not hero or c.elapsed%1~=0 then return end
    local ok,err=pcall(step,c.elapsed)
    if not ok then
        done=true
        JDTestLog("FAIL runtime "..tostring(err))
        JDTestLog("END SCENARIO failures=1")
    end
end,-25)
