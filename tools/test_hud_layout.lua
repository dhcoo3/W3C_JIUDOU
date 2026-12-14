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
publish("gameplay.adventure.powers",{result=function() return {relics="",bonds=""} end})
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
    attr:hide()
    UIKit("jiudou_special_count"):set_text("特殊怪 300/300")
    local domain=combat:shortcut(UIButton("testdomain",UIGame),"domain"):text("九域")
    adventure.start(noop)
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
    growth.pending=false
    camp.tick(4,1)
    assert(control("camp_hammer0"):isShow() and not control("camp_tab2"):isShow())
    tick()
    local book,forge,progress,event=control("relic_open"),control("camp_hammer0"),control("camp_tab2"),control("camp_tab3")
    local stats=controls["jiudou_hero_attributes:toggle"]
    local column={book,event,progress,domain,stats}
    for i,f in ipairs(column) do
        assert(f:isShow() and f.width==0.045 and f.height==0.021)
        local text=f.value:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
        assert(text==({"遗物","奇遇","突破","九域","属性"})[i])
        if i>1 and i<=4 then assert(f.left==book.left and f.top>column[i-1].top+f.height) end
    end
    local title,counter=control("adventure_title"),controls["jiudou_special_count:frame"]
    assert(title.top==counter.top and area(title)<counter.left and area(counter)<0.8)
    assert(stats.left>0.13 and area(stats)<0.19 and stats.top+stats.height<0.438)
    assert(not controls["jiudou_rogue_reward:camp_tab1"] and not controls["jiudou_rogue_reward:camp_slot0"])
    for i=0,5 do
        local h=control("camp_hammer"..i)
        local x,y=0.53175+(i%2)*0.040,0.504+math.floor(i/2)*0.038
        assert(h:isShow() and h.left>x and h.top>y and area(h)<x+0.018 and h.top+h.height<y+0.018)
    end
    local body,catalog=control("camp_body"),control("relic_body")
    book.click()
    tick()
    assert(catalog:isShow() and book.value=="遗物" and control("relic_title").value:find("1/36"))
    assert(control("relic_shortcut").value:find("定位掉落 1"))
    control("relic_track").click()
    tick()
    assert(book.value=="遗物" and control("relic_hint").value:find("追踪"))
    for i=2,3 do
        control("relic_tab"..i).click()
        tick()
        assert(control("relic_page"..i):isShow() and book.value=="遗物")
    end
    growth.pending=true
    tick()
    assert(catalog:isShow() and not body:isShow() and progress.image:find("active"))
    for _,button in ipairs({event,progress}) do
        button.click()
        tick()
        assert(not catalog:isShow() and body:isShow() and body.left>area(book) and body.top>=0.15)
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
    for _,pair in ipairs({{book,catalog},{title,control("adventure_body")},{event,body},{progress,body},{forge,body}}) do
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
    adventure.stop()
    sealClose()
    stop()
    print("PASS HUD",wh[1],wh[2],"six hammers, counters, tracking, auto-open guard, drawer handoff")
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
