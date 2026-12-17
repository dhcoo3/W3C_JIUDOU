-- 从仓库根目录用 w3x2lni-lua.exe 运行。加载正式 HUD 代码，模拟不同屏幕与点击顺序。
local path = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function noop() end
local function yes() return true end
local function zero() return 0 end
J = {Common={GetPlayerId=zero,GetLocalPlayer=zero,CreateTrigger=zero,TriggerAddAction=noop}}
dofile(path.."core/00_namespace.lua")
local publish = JiuDou.publish
local stop
local sealClose,sealTick
JiuDou.core.lifecycle={get_id=zero,acquire=function(name,fn)
    if name=="seal.panel" then return {own=function(_,release) sealClose=release end} end
    stop=fn
    return {}
end}
JiuDou.core.timer={every=function(_,fn) sealTick=fn end}
JiuDou.core.resource={trigger=noop}
local sent,selected,items
publish("platform.sync",{register_sync_data=yes,send_sync_data=function(prefix,msg) sent=msg end})
publish("platform.frame",{single_selection=function() return selected end})
publish("gameplay.equipment.tooltip",{hide=noop})
publish("gameplay.equipment.instance",{
    get_item_in_slot=function(_,i) return items[i] end,
    get_by_item=function(h) if h>0 then return {item=h,uid=h} end end,
})
publish("gameplay.adventure.field",{alive=yes})
publish("gameplay.evolution.main",{pending=noop})
publish("gameplay.rogue.state",{get_by_hero=noop,get_by_player_id=function() return {} end})
local function page()
    local data={title="测试",info="",revision=1, options={}}
    for i=1,6 do data.options[i]={label=tostring(i)} end
    return data
end
local growth=page()
growth.history,growth.count="",0
publish("gameplay.breakthrough.main",{view=function() return growth end})
publish("gameplay.adventure.challenge",{view=page})
publish("gameplay.equipment.forge",{view=function(_,slot)
    local p=page()
    p.uid=items[slot]
    p.options[6]=nil
    return p
end})
dofile(path.."gameplay/seal/rules.lua")
publish("gameplay.seal.main",{view=function()
    return {phase="main",event={enabled=false,theme=1},preset=1,stage=1}
end})
local seal=dofile(path.."gameplay/seal/panel.lua")
dofile(path.."gameplay/adventure/catalog.lua")
publish("gameplay.adventure.relics",{chance=25,pity=4,target=noop})
publish("gameplay.adventure.powers",{names={"狼影追猎","熔岩烙印","胜利战旗","破甲追击","军团援军","复苏脉冲","幽冥落锤","极寒冰爆"},hints={"1","2","3","4","5","6","7","8"},result=function() return {relics="",bonds=""} end})
dofile(path.."gameplay/adventure/relic_panel.lua")
local adventure=dofile(path.."gameplay/adventure/panel.lua")
local camp=dofile(path.."gameplay/runMode/workshop.lua")
local function area(r) return r.left+r.width, r.top+r.height end
for _,wh in ipairs({{1024,768},{1920,1080},{2804,1474}}) do
    selected,items=true,{[0]=1,2,3,4,5,6}
    local mock=dofile("tools/hud_frames.lua")
    mock.scale=4/3*wh[2]/wh[1]
    local controls=mock.frames
    local function control(name) return assert(controls["jiudou_rogue_reward:"..name],name) end
    local rewardEdge,reserved
    UIKit("jiudou_hud_bottom").reserve_inventory_panel=function(_,left) reserved=left end
    UIKit("jiudou_rogue_reward").reward_left=function() return rewardEdge end
    local combat=UIKit("jiudou_combat")
    do
        local refresh, drawer
        publish("gameplay.domain.panel", {drawer_open=function() return drawer end})
        japi.AsyncRefresh=function(_,fn) refresh=fn end
        dofile("Build/vendor/assets/war3mapUI/jiudou_streak/main.lua")
        local streak=UIKit("jiudou_streak")
        local function element(name) return assert(controls["jiudou_streak:"..name],name) end
        assert(streak:start(0.25) and not element("root"):isShow())
        local early={id=10,attackSpeed=30}
        local final={id=200,attackSpeed=150}
        streak:update(10,early,5,5)
        local two_digit_suffix=element("suffix").left
        assert(element("title").image=="title-10" and element("root"):isShow())
        assert(element("attack").value:find("攻击速度") and element("value").value:find("+30%%"))
        streak:update(200,final,1.25,5)
        assert(element("digit-1").image=="digit-2" and element("digit-3").image=="digit-0")
        assert(element("suffix").left>two_digit_suffix and element("digit-3"):isShow())
        assert(element("fill").image=="fill-low" and element("fill").width<element("track").width*0.3)
        assert(element("title").top>=0.153 and element("plate").top>element("digit-1").top+element("digit-1").height)
        drawer=true
        refresh()
        assert(not element("root"):isShow())
        drawer=false
        refresh()
        assert(element("root"):isShow())
        local cover={}
        combat:open_drawer(cover,noop,true)
        assert(not element("root"):isShow())
        combat:release_drawer(cover)
        assert(element("root"):isShow())
        streak:update()
        assert(not element("root"):isShow())
        streak:stop()
        assert(not refresh and not element("root"):isShow())
    end
    local attr=UIKit("jiudou_hero_attributes")
    local function toggleAttributes()
        if attr:is_visible() then attr:hide() else attr:show() end
    end
    attr:show({onToggle=toggleAttributes})
    attr:set_button_text("属性")
    attr:set_content("")
    attr:set_content("主属性|n总属性合计：640|n|n战斗属性|n减伤：25%|n命中：100%|n闪避：5%|n普攻暴击率：15%|n破甲：25|n|n成长属性|n等级：1|n|n经济属性|n杀敌加成：+20%")
    local combat_labels = controls["jiudou_hero_attributes:group2:labels"]
    assert(combat_labels.value == "减伤|n命中|n闪避|n普攻暴击率|n破甲")
    assert(controls["jiudou_hero_attributes:group2:values"].value == "25%|n100%|n5%|n15%|n25")
    assert(not controls["jiudou_hero_attributes:group5:title"])
    local root = controls["jiudou_hero_attributes:root"]
    assert(combat_labels.top + combat_labels.height <= root.top + root.height)
    assert(controls["jiudou_hero_attributes:group4:values"].value == "+20%")
    local combatDefinitions = {}
    for _,def in pairs(dofile("Build/projects/JiuDou/scripts/globals/config/attributes.lua").attributes) do
        if def.group == "战斗属性" then combatDefinitions[#combatDefinitions+1] = def end
    end
    table.sort(combatDefinitions, function(a,b) return a.displayOrder < b.displayOrder end)
    local rows = {}
    for i,def in ipairs(combatDefinitions) do rows[i] = def.name .. "：0" .. (def.displayFormat == "percent" and "%" or "") end
    attr:set_content("主属性|n|n战斗属性|n" .. table.concat(rows, "|n"))
    assert(#rows >= 22 and combat_labels.value:find("生命增幅|n力量增幅|n敏捷增幅|n智力增幅|n技能增伤|n最终伤害",1,true))
    assert(combat_labels.value:find("减伤|n冷却缩减",1,true))
    assert(vistring.height(#rows,11) <= combat_labels.height)
    assert(combat_labels.top + combat_labels.height <= root.top + root.height)
    attr:hide()
    assert(not controls["jiudou_special_count:frame"])
    local domain=combat:shortcut(UIButton("testdomain",UIGame),"domain")
    local raid=combat:shortcut(UIButton("testraid",UIGame),"raid")
    local applied
    adventure.start(function(rev,act,id) applied=rev..act..id end)
    local roster={}
    for i=1,9 do
        roster[i]={id=i,name="玩家"..i,level=i,power=4567,hero="孙悟空",spec="如意横扫",kills=i,damage=1286000}
    end
    combat:score_start()
    local function score(name) return assert(controls["jiudou_combat:score_"..name]) end
    combat:score_update(roster,2)
    assert(score("local2"):isShow() and not score("local1"):isShow() and score("4_7").value:find("128.6万"))
    score("next").click()
    assert(score("1_1").value:find("玩家5"))
    score("next").click()
    assert(not score("2_1"):isShow() and score("1_1").value:find("玩家9"))
    score("toggle").click()
    assert(not score("1_1"):isShow() and not score("next"):isShow())
    score("toggle").click()
    score("prev").click()
    assert(score("1_1").value:find("玩家5"))
    combat:score_update({roster[1]},1)
    assert(not score("next"):isShow() and score("local1"):isShow())
    combat:reserve_score_space(true)
    assert(not score("board"):isShow())
    combat:reserve_score_space(false)
    assert(score("1_1"):isShow())
    combat:score_stop()
    assert(camp.start({},{{playerId=0,unit={}}},123))
    seal.start()
    local drop={id=1,expires=50}
    local ground={version=1,list={drop},first={[drop.id]=drop}}
    local p={revision=1,pending=0,powers={},unlocked={},relics={2},bonds={},essence=0,
        ground=ground,drops=ground.first,collected={[2]=true},misses={0}}
    local function tick()
        adventure.update(p,nil,false,32,{})
        camp.tick(64,32)
        sealTick()
    end
    growth.pending,growth.unlocked=false,false
    camp.tick(4,1)
    assert(control("camp_hammer0"):isShow() and not control("camp_tab2"):isShow())
    tick()
    local book,forge,progress,event=control("relic_open"),control("camp_hammer0"),control("camp_tab2"),control("camp_tab3")
    local stats=controls["jiudou_hero_attributes:toggle"]
    local title=control("adventure_title")
    assert(not progress:isShow())
    camp.open(2)
    tick()
    assert(not control("camp_growth"):isShow())
    growth.unlocked=true
    tick()
    assert(progress:isShow() and progress.left>0.475 and area(progress)<0.514)
    assert(stats.left>0.26 and area(stats)<0.300 and stats.top>0.48)
    assert(event.top<0.055 and area(event)<0.54)
    local row={raid,domain,title,book}
    for i,f in ipairs(row) do
        assert(f:isShow() and f.top==book.top and area(f)<0.80)
        if i>1 then assert(f.left>area(row[i-1])) end
    end
    assert(controls["jiudou_combat:dock_raid_icon"].image=="jd-raid-off")
    raid:paint_entry(true)
    assert(controls["jiudou_combat:dock_raid_icon"].image=="jd-raid")
    title.click()
    for i=1,8 do
        local b=control("adventure_row"..i)
        assert(b:isShow() and control("adventure_lock"..i):isShow())
        b.click()
        assert(not control("adventure_apply"):isShow())
        control("adventure_apply").click()
        assert(not applied)
    end
    p.unlocked,p.powers,p.revision={true,true,true,true},{1,2,3},2
    tick()
    control("adventure_row4").click()
    assert(control("adventure_status").value:find("狼影追猎") and control("adventure_halo1"):isShow())
    control("adventure_apply").click()
    assert(applied=="2p4")
    control("adventure_row2").click()
    assert(control("adventure_apply").value=="卸下")
    control("adventure_close").click()
    assert(not controls["jiudou_rogue_reward:camp_tab1"] and not controls["jiudou_rogue_reward:camp_slot0"])
    for i=0,5 do
        local h=control("camp_hammer"..i)
        local x,y=0.53175+(i%2)*0.040,0.504+math.floor(i/2)*0.038
        assert(h:isShow() and h.left>x and h.top>y and area(h)<x+0.018 and h.top+h.height<y+0.018)
    end
    local body,catalog=control("camp_body"),control("relic_body")
    book.click()
    tick()
    assert(catalog:isShow() and controls["jiudou_combat:dock_relic_label"].value:find("遗物") and control("relic_title").value:find("1 / 36"))
    local scale=0.70
    assert(catalog.width==0.516*scale and catalog.height==0.354*scale)
    local centered=catalog.left
    local panel=control("relic_rewardPanel")
    assert(not panel:isShow() and catalog.top+catalog.height<0.438)
    for i=1,36 do
        local entry=control("relic_entry"..i)
        assert(entry:isShow() and entry.left>=centered and area(entry)<control("relic_detail").left)
        assert(entry.top+entry.height<catalog.top+catalog.height)
        for k=1,i-1 do
            local other=control("relic_entry"..k)
            assert(area(other)<=entry.left or area(entry)<=other.left or
                other.top+other.height<=entry.top or entry.top+entry.height<=other.top)
        end
    end
    control("relic_rewards").click()
    tick()
    panel:relation(panel.point,panel.relative,panel.anchor,panel.x,panel.y)
    local function check_fit(id,font)
        font=font*scale
        local frame=control("relic_"..id)
        if not frame:isShow() then return end
        local lines=0
        for line in (frame.value.."|n"):gmatch("(.-)|n") do
            lines=lines+math.ceil(vistring.width(line,font)*mock.scale/frame.width)
        end
        assert(vistring.height(lines,font)<=frame.height+0.001,id..": "..frame.value)
    end
    for i=1,36 do
        control("relic_entry"..i).click()
        check_fit("name"..i,8)
        check_fit("effect",9)
        check_fit("status",9)
        for page=1,math.ceil(#JiuDou.gameplay.adventure.catalog.related[i]/2) do
            for slot=1,2 do
                check_fit("group"..slot,9)
                check_fit("members"..slot,8)
                check_fit("bonus"..slot,8)
            end
            if control("relic_next"):isShow() then control("relic_next").click() end
        end
    end
    for i=1,8 do check_fit("reward"..i,9) end
    assert(panel:isShow() and catalog.left>0 and catalog.left<centered)
    assert(area(catalog)<panel.left and area(panel)<0.8 and math.abs(catalog.left+area(panel)-0.8)<0.0001)
    control("relic_rewards").click()
    assert(not panel:isShow() and catalog.left==centered)
    growth.pending=true
    tick()
    assert(catalog:isShow() and not body:isShow() and controls["jiudou_combat:dock_growth_glow"]:isShow())
    for _,button in ipairs({event,progress}) do
        button.click()
        tick()
        local body=button==progress and control("camp_growth") or body
        assert(not catalog:isShow() and body:isShow() and body.left>0 and body.top>=0.14)
        assert(body.top+body.height<stats.top)
    end
    local festival=assert(controls["jiudou_combat:seal_festival"])
    local archive=assert(controls["jiudou_combat:seal_body"])
    event.click()
    tick()
    assert(body:isShow())
    festival.click()
    tick()
    assert(archive:isShow() and not body:isShow() and not catalog:isShow())
    event.click()
    tick()
    assert(body:isShow() and not archive:isShow())
    book.click()
    tick()
    assert(catalog:isShow() and not body:isShow())
    forge.click()
    tick()
    assert(body:isShow() and body.top+body.height<forge.top and body.top>0.10)
    assert(math.abs(body.left+body.width/2-0.552)<1e-6)
    rewardEdge=0.8-0.303*mock.scale
    tick()
    assert(area(body)<rewardEdge and body.left>0.2 and math.abs(reserved-body.left)<1e-6)
    rewardEdge=nil
    tick()
    assert(math.abs(body.left+body.width/2-0.552)<1e-6)
    assert(control("camp_row5").image=="camp-salvage" and not control("camp_row6"):isShow())
    control("camp_hammer5").click()
    tick()
    control("camp_row4").click()
    assert(sent:match("|1|1|4|5|6$"))
    items[5]=17
    sent=nil
    control("camp_row5").click()
    assert(not sent and not body:isShow() and reserved==nil)
    items[5],items[2]=nil,-1
    tick()
    assert(not control("camp_hammer5"):isShow() and not control("camp_hammer2"):isShow())
    forge.click()
    tick()
    selected=false
    tick()
    assert(not body:isShow() and not forge:isShow())
    selected=true
    tick()
    forge.click()
    tick()
    assert(body:isShow())
    stats.click()
    assert(attr:is_visible() and not body:isShow())
    title.click()
    tick()
    assert(not attr:is_visible() and control("adventure_body"):isShow())
    book.click()
    tick()
    assert(catalog:isShow() and not control("adventure_body"):isShow())
    control("relic_close").click()
    tick()
    assert(not catalog:isShow() and not combat:drawer_open())
    for _,pair in ipairs({{book,catalog},{title,control("adventure_body")},{event,body},{progress,control("camp_growth")},{forge,body}}) do
        local entry,panel=table.unpack(pair)
        for tabs=1,2 do
            entry.click()
            tick()
            assert(panel:isShow())
            toggleAttributes()
            if tabs==2 then toggleAttributes() end
            tick()
            assert(not panel:isShow() and attr:is_visible()==(tabs==1))
            entry.click()
            tick()
            assert(panel:isShow() and not attr:is_visible())
            entry.click()
            tick()
            assert(not panel:isShow() and not combat:drawer_open())
        end
    end
    dofile("Build/vendor/assets/war3mapUI/jiudou_rogue_reward/main.lua")
    local cards=UIKit("jiudou_rogue_reward")
    cards:show({})
    cards:set_selected(2)
    festival.click()
    cards:set_remaining_seconds("7 秒")
    assert(not control("root"):isShow() and not control("pending"):isShow())
    festival.click()
    assert(control("card2:selected"):isShow() and control("timer:text").value:find("7 秒"))
    control("minimize").click()
    festival.click()
    assert(not control("pending"):isShow())
    festival.click()
    assert(control("pending"):isShow() and not control("root"):isShow())
    festival.click()
    cards:hide()
    festival.click()
    assert(not control("root"):isShow() and not control("pending"):isShow())
    festival.click()
    cards:show({})
    assert(not control("root"):isShow())
    cards:hide()
    festival.click()
    adventure.stop()
    sealClose()
    stop()
    print("PASS HUD",wh[1],wh[2],"seven icons, altar, scoreboard, growth gate, six hammers, relic grid, auto-open guard, drawer handoff")
end

-- 资源条上的原生按钮会截获鼠标事件。模拟实际 1.27 客户端的食物槽坐标。
local mouse_x, mouse_y, tick_hover, kill_event, cleanup, native_tip = 0, 0, nil, nil, nil, true
local nodes = {}
local function node(name) nodes[name] = nodes[name] or {}; return nodes[name] end
publish("platform.frame", {
    find_by_name=node, get_game_ui=function() return node("game") end,
    create=function(_,name) return node(name) end,
    set_size=noop, set_point=noop, set_texture=noop, set_alpha=noop,
    set_visible=function(f,visible) f.visible=visible end, set_text=function(f,text) f.text=text end,
    suspend_native_tooltip=function() native_tip=false end, release_native_tooltip=function() native_tip=true end,
    destroy=noop,
})
publish("gameplay.gold.monster_rewards",{kills=function() return 7 end})
JiuDou.core.lifecycle.acquire=function(_,fn) cleanup=fn; return {own=noop} end
JiuDou.core.events={on=function(_,fn) kill_event=fn; return {} end, off=noop}
JiuDou.core.timer={after=noop}
async={loc=function(fn) fn() end,setInterval=function(_,fn) tick_hover=fn; return {} end}
japi.MouseRX=function() return mouse_x end
japi.MouseRY=function() return mouse_y end
local hud=dofile(path.."gameplay/hud/kill_counter.lua")
hud.start()
local value,tip=nodes.JiuDouKillValue,nodes.JiuDouKillTip
assert(value.text=="7" and not tip.visible)
kill_event({playerId=1,kills=100}); assert(value.text=="7")
kill_event({playerId=0,kills=8}); assert(value.text=="8")
mouse_x,mouse_y=0.681,0.591
tick_hover()
assert(tip.visible and not native_tip)
mouse_x=0.620
tick_hover()
assert(not tip.visible and native_tip)
cleanup()
print("PASS local kill counter and native tooltip ownership")
