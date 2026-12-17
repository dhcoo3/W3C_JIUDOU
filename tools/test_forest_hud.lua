-- 本地渲染回归。使用真实 UIKit 布局和命令表，不需要启动 Warcraft。
local base="Build/projects/JiuDou/scripts/globals/jiudou/"
local hero,player={},{}
local ghoul,wyrm,monkey={},{},{}
local summonViews={}
local count,orders,own=1,{},true
local current
local j={UNIT_STATE_LIFE=1,UNIT_STATE_MAX_LIFE=2,UNIT_STATE_MANA=3,UNIT_STATE_MAX_MANA=4}
function j.GetLocalPlayer() return player end
function j.GetPlayerId() return 0 end
function j.IsUnitSelected(u,p) return own and u==hero and p==player and count>0 end
local nativeLevels,points={},3
function j.GetUnitAbilityLevel(_,raw) return nativeLevels[raw] or 0 end
function j.GetHeroSkillPoints() return points end
function j.GetUnitState(unit,which)
    if summonViews[unit] then return ({375,500,0,0})[which] end
    return ({10500,21000,75,300})[which]
end
function j.ConvertUnitState(state) return state end
function j.GetUnitMoveSpeed() return 315 end
local detail,changes,handle=true,0,91
local parked=false
local ids={0x41304e31,0x42305731,0x42304533,0x42304533}
local cooldowns,alpha={},{}
local hidden,clicked={},nil
J={Common=j,Japi={
    KKCommandGetCooldownModel=function(b) return b end,
    DzFrameGetAlpha=function(b) return alpha[b] or 230 end,
    DzFrameSetAlpha=function(b,n) alpha[b]=n end,
    EXGetUnitAbility=function(unit,raw) assert(unit==hero) return cooldowns[raw] and raw or 0 end,
    EXGetAbilityState=function(ability,k) assert(k==1) return cooldowns[ability] end,
    DzFrameGetTooltip=function() return 92 end,
    DzFrameClearAllPoints=function(f) assert(f==92 or f<=12) end,
    DzFrameSetAbsolutePoint=function(f,anchor,x,y)
        if f==92 then parked=x<0 and y<0 return end
        assert(anchor==4)
        if x<0 and y<0 then
            assert(not hidden[f])
            hidden[f]=true
        else
            local cx,cy=UIKit("jiudou_hud_bottom").command_center(f-1)
            assert(hidden[f] and x==cx and y==cy)
            hidden[f]=nil
        end
    end,
    DzSimpleFrameFindByName=function(name,id)
        assert(name=="SimpleInfoPanelUnitDetail" and id==0) return handle
    end,
    DzSimpleFrameShow=function(f,show)
        if f<=12 then hidden[f]=not show return end
        if f==92 then return end assert(f==handle) detail=show changes=changes+1
    end,
    KKSimpleFrameIsVisible=function(f)
        if f<=12 then return orders[f-1]~=nil and not hidden[f] end
        assert(f==handle) return detail
    end,
    KKCommandButtonClick=function(f,which) assert(which==1) clicked=f end,
    EXGetUnitAbilityByIndex=function(u,i)
        if u==hero then return ids[i+1] or 0 end
        if u==ghoul and i==0 then return 0x42305731 end
        return 0
    end,
    EXGetAbilityId=function(a) return a end,
    GetUnitState=function(u,state)
        assert(summonViews[u])
        return ({[0x20]=21.5,[0x16]=125})[state]
    end,
    DzGetLocalSelectUnitCount=function() return count end,
    DzFrameGetCommandBarButton=function(row,col) return row*4+col+1 end,
    KKCommandButtonGetAbilityId=function(b) return (orders[b-1] or {})[1] or 0 end,
    KKCommandButtonGetOrderId=function(b) return (orders[b-1] or {})[2] or 0 end,
}}
dofile(base.."core/00_namespace.lua")
dofile(base.."core/20_event_bus.lua")
dofile(base.."platform/frame.lua")
JiuDou.config.abilities=dofile("Build/projects/JiuDou/scripts/globals/config/abilities.lua")
JiuDou.config.buffs=dofile("Build/projects/JiuDou/scripts/globals/config/buffs.lua")
J.Slk={buff={B0W1={Buffart="roar.blp"}}}
local stop
JiuDou.core.lifecycle={}
local agi,speed,level,attack=240,125,2,123456
local agi_before,agi_amp=240,0
JiuDou.config.units=dofile("Build/projects/JiuDou/scripts/globals/config/units.lua")
local function summonView(unit)
    local snapshot=summonViews[unit]
    if snapshot then
        local result={}
        for key,value in pairs(snapshot) do result[key]=value end
        return result
    end
end
JiuDou.publish("gameplay.rogue.skills.arthas",{
    summon_view=function(unit) if unit==ghoul or unit==wyrm then return summonView(unit) end end,
})
JiuDou.publish("gameplay.rogue.skills.wukong",{
    summon_view=function(unit) if unit==monkey then return summonView(unit) end end,
})
JiuDou.publish("gameplay.hero.stats",{
    get_primary_attribute=function() return "agility" end,
    ATTACK_SPEED_MAX_PERCENT=500,
    get_snapshot=function()
        return {
            attack=attack,armor=20,strength=200,agility=agi,intelligence=260,attack_speed_percent=speed,
            strength_before_amplification=160,strength_amplification_percent=25,
            agility_before_amplification=agi_before,agility_amplification_percent=agi_amp,
            intelligence_before_amplification=325,intelligence_amplification_percent=-20,
            attack_from_attributes=200+2*agi+260, final_damage_percent=12, permanent_damage_bp=125,
            damage_reduction_percent=17,dodge_percent=8,health=21000,health_amplification_percent=30,
            lifesteal_percent=9,
        }
    end,
})
local extra_points = 0
JiuDou.publish("gameplay.experience.main",{
    get_snapshot=function() return {level=level,currentExp=50,nextLevelExp=level==25 and 0 or 100} end,
    get_extra_skill_points=function() return extra_points end,
})
local mock=dofile("tools/hud_frames.lua")
-- 模拟游戏时钟和异步帧队列。清掉某帧的所有任务后，下个周期仍要恢复。
local pulse,scope,queued=nil,{},{}
JiuDou.core.lifecycle.acquire=function(_,fn) stop=fn return scope end
JiuDou.core.timer={every=function(interval,fn,owner)
    assert(owner==scope and interval==0.05)
    pulse=fn
end}
async={loc=function(fn) queued[#queued+1]=fn end}
local function flush()
    local pending=queued
    queued={}
    for _,fn in ipairs(pending) do fn() end
end
current=function()
    pulse()
    flush()
end
local mx,my=0,0
japi.MouseRX=function() return mx end
japi.MouseRY=function() return my end
local backdrop=UIBackdrop
UIBackdrop=function(...)
    local o=backdrop(...)
    function o:isInside() return self.over and self:isShow() end
    return o
end
UI_ALIGN_LEFT,UI_ALIGN_RIGHT={0,0.5},{1,0.5}
dofile("Build/vendor/assets/war3mapUI/jiudou_hud_bottom/main.lua")
dofile(base.."gameplay/hud/status.lua")
local passives=dofile(base.."gameplay/skill/common_passives.lua")
local localClick
passives.request=function(u,i) assert(u==hero) localClick=i end
JiuDou.core.resource={trigger=function(_,trigger) return trigger end}
j.CreateTrigger=function() return {} end
j.TriggerAddAction=function() end
JiuDou.core.lifecycle.get_id=function() return 1 end
JiuDou.publish("platform.sync",{register_sync_data=function() return true end})
dofile(base.."gameplay/hud/bottom.lua")
local function get(k) return assert(mock.frames["jiudou_hud_bottom:"..k],k) end
orders[7]={1095263602,852000}
orders[0],orders[8]={0,851986},{1093684785,852125}
JiuDou.core.events.emit("game.running",{monster_seed=1,hero_results={{unit=hero,playerId=0,hero={name="后羿",rawcode="H0N0",abilities={"A0N1","A0N2","A0N3","A0N4"}}}}})
flush()
assert(get("stone"):isShow() and get("name").value:find("后羿"))
assert(get("value1").value:find("12.35万",1,true) and get("value3").value:find("125%%"))
assert(get("value5").value:find("82efd3") and get("xp-text").value:find("50 / 100"))
assert(math.abs(get("life-fill").width-0.0395)<0.0002 and get("mana-text").value:find("75 / 300"))
assert(get("count7").value:find("3") and get("frame7").image=="rune-plus")
assert(get("key8").value:find("Q") and get("frame11").image=="rune-lock")
assert(not detail and changes==1)
assert(get("buff1").image:find("a0e3") and get("buff2").image=="roar.blp" and not get("buff3"):isShow())
local function hover(x,y,index)
    mx,my=x,y
    current()
    assert(get("detail"):isShow()==(index~=nil))
    if index then
        local names={"攻击","护甲","攻速","力量","敏捷","智力"}
        assert(get("detail-title").value:find(names[index]))
    end
end
local function shown(k,val)
    local row=get("detail-"..k)
    assert(row:isShow() and row.value:find(val,1,true),row.value)
end
hover(0.315,0.0795,1)
shown("value","123456 – 123462")
shown("number1","28 – 34")
shown("number2","+123428")
shown("number3","600")
shown("key4","三维换算攻击")
shown("number4","+940")
shown("key6","局内最终伤害增幅")
shown("number6","+12%")
shown("key7","局外直伤增幅")
shown("number7","+1.25%")
shown("number10","9%")
local attack_card_height=get("detail").height
assert(get("detail").top+attack_card_height<0.6)
hover(0.388,0.058,2)
shown("number3","1.96%")
shown("number4","17%")
shown("number5","8%")
shown("number6","21000")
shown("key7","生命增幅合计")
shown("number7","+30%")
assert(get("detail").height<attack_card_height and not get("detail-number10"):isShow())
local combat,drawer=UIKit("jiudou_combat"),{}
combat:open_drawer(drawer,function() combat:release_drawer(drawer) end)
hover(0.388,0.058,nil)
hover(0.315,0.0795,nil)
combat:release_drawer(drawer)
hover(0.388,0.058,2)
shown("number3","1.96%")
hover(0.315,0.022,3)
shown("number2","0.80 秒")
hover(0.417,0.0795,4)
shown("number1","160")
shown("number2","+25% / +40 点")
shown("number3","+200")
shown("number4","+5000")
shown("number5","+20%")
hover(0.492,0.058,5)
shown("title","主属性")
shown("key1","增幅前敏捷")
shown("number1","240")
shown("key2","敏捷增幅")
shown("number2","0% / 0 点")
shown("number3","+480")
shown("number4","+24%")
agi_before,agi_amp,agi=450,10,495
for _=1,4 do current() end
assert(get("value5").value:find("495",1,true))
shown("value","495")
shown("number1","450")
shown("number2","+10% / +45 点")
shown("number3","+990")
shown("number4","+49%")
agi_amp,agi=0,450
current()
assert(get("value5").value:find("450",1,true))
shown("value","450")
shown("number2","0% / 0 点")
shown("number4","+45%")
hover(0.45,0.022,6)
shown("number1","325")
shown("number2","-20% / -65 点")
shown("number4","+26%")
assert(not get("detail-key5"):isShow())
hover(0.45,0.10,nil)
hover(0.45,0.009,nil)
hover(0.53,0.04,nil)
hover(0.29,0.04,nil)
local q,tp=0x41304e31,0x41305450
orders[5]={tp,852122}
assert(not get("cooldown8"):isShow())
cooldowns[q],cooldowns[tp]=11.91,30
current()
assert(get("cooldown8"):isShow() and get("remaining8").value:find("12.0",1,true))
assert(get("cooldown5"):isShow() and get("remaining5").value:find("30.0",1,true))
assert(alpha[9]==85 and alpha[6]==85)
cooldowns[q],cooldowns[tp]=4.23,0
current()
assert(get("remaining8").value:find("4.3",1,true) and not get("cooldown5"):isShow())
assert(alpha[6]==230)
cooldowns[q]=9.80000019
current()
assert(get("remaining8").value:find("9.8",1,true))
cooldowns[q]=0.001
current()
assert(get("remaining8").value:find("0.1",1,true))
cooldowns[q]=0
current()
assert(not get("cooldown8"):isShow())
mx,my=0.217,0.153
get("buff1").over=true
current()
assert(get("status-tip"):isShow() and get("status-desc").value:find("霜之哀伤") and changes==1)
detail=true
ids={}
for _=1,4 do current() end
assert(not detail and changes==2 and not get("status-tip"):isShow() and not get("buff1"):isShow())
assert(not get("status"):isShow())
get("buff1").over=false
for _,n in ipairs({1,16,17,32,37}) do
    for i=1,n do
        local key=("B%03d"):format(i)
        ids[i]=string.unpack(">I4",key)
        J.Slk.buff[key]={Buffart="test.blp",Bufftip=key}
    end
    for _=1,4 do current() end
    for i=1,32 do
        local f=get("buff"..i)
        assert(f:isShow()==(i<=n))
        assert(f.left>0.206 and f.left+f.width<0.512 and f.top+f.height<0.46)
        if i==17 then assert(f.top+f.height<get("buff1").top) end
        if i%16~=1 then assert(f.left>get("buff"..(i-1)).left+f.width) end
    end
end
assert(not mock.frames["jiudou_hud_bottom:extra"] and not mock.frames["jiudou_hud_bottom:status-title"])
get("buff32").over=true
current()
assert(get("status-desc").value:find("B032") and not get("status-desc").value:find("B033"))
get("buff32").over=false
-- 检查两排图标在三种视口的像素边界、数字及同格复用。
local statusKit=UIKit("jiudou_hud_bottom")
for _,wh in ipairs({{1024,768},{1920,1080},{2804,1474}}) do
    local sx,sy=wh[1]/0.8,wh[2]/0.6
    local function pixel(v) return math.floor(v+0.5) end
    for i=1,32 do
        local f=get("rim"..i)
        assert(pixel(f.left*sx)>=pixel(0.206*sx) and pixel((f.left+f.width)*sx)<pixel(0.512*sx))
        if i%16~=1 then
            local previous=get("rim"..(i-1))
            assert(pixel(f.left*sx)>=pixel((previous.left+previous.width)*sx))
        end
        if i>16 then assert(pixel((f.top+f.height)*sy)<pixel(get("rim"..(i-16)).top*sy)) end
        assert(pixel((get("detail").top+get("detail").height)*sy)<pixel(f.top*sy))
        assert(pixel((f.top+f.height)*sy)<pixel(0.46*sy))
    end
    for _,s in ipairs({"7/10","10.0","3/5","1.7"}) do
        local font=#s>3 and 6.5 or 8.6
        assert(vistring.width(s,font)*sy<=get("timer1").width*sx)
    end
end
local testRows={
    {art="ice",name="战意",duration=2.21,stacks=4,limit=5,procChance=15,readyText="战意已满"},
    {art="heal",name="回春",cooldown=0.01},
    {art="seed",name="复苏",progress=7,limit=10},
    {art="charged",name="强化",ready=true},
    {art="slow",name="冰缓",debuff=true},
}
statusKit:statuses(testRows,error)
assert(get("stack1"):isShow() and get("stack1").value:find("4",1,true))
assert(get("timer1").value:find("2.3",1,true) and get("timer1").value:find("ffa65a"))
assert(get("timer2").value:find("0.1",1,true) and get("shade2"):isShow())
assert(get("timer3").value:find("7/10",1,true))
assert(get("rim4").image=="status-ready" and get("rim5").image=="status-harm")
get("buff1").over=true
statusKit:status_hover()
assert(get("status-desc").value:find("4 / 5"))
assert(get("status-desc").value:find("下次普攻触发率    15%",1,true))
testRows[1].duration,testRows[1].stacks,testRows[1].procChance,testRows[1].ready=1.1,5,33,true
statusKit:statuses(testRows,error)
statusKit:status_hover()
assert(get("status-desc").value:find("1.1 秒",1,true))
assert(get("status-desc").value:find("下次普攻触发率    33%",1,true) and get("status-desc").value:find("战意已满",1,true))
get("buff1").over=false
statusKit:statuses({testRows[4]},error)
assert(not get("stack1"):isShow() and not get("timer1"):isShow() and not get("buff2"):isShow())
local failSlot=get("buff2")
local texture,broken=failSlot.texture,false
failSlot.texture=function() error("bad texture") end
testRows[2].art="failed"
statusKit:statuses(testRows,function(k) broken=k=="slot2" end)
assert(broken and not failSlot:isShow() and get("buff3"):isShow() and get("stone"):isShow())
failSlot.texture=texture
statusKit:statuses(testRows,error)
assert(failSlot:isShow())
print("PASS two-row geometry at 1024x768, 1920x1080, 2804x1474, stacked timer, reuse, per-icon recovery")
cooldowns[q]=3.2
current()
assert(get("cooldown8"):isShow())
orders[8]={1095263602,q}
orders[0],orders[7],orders[11]=nil,{1095263602,1093684788},{0,851975}
current()
assert(alpha[9]==230)
assert(not get("cooldown8"):isShow() and hidden[9] and hidden[8] and hidden[12])
for i=0,11 do assert(not get("frame"..i):isShow()) end
assert(get("study-name11").value:find("九曜坠落") and get("study-key11").value:find("R"))
assert(get("learn-row"):isShow() and get("learn-entry").value:find("收起"))
get("study11").click()
assert(not clicked,"R below required level")
level=4
current()
get("study11").click()
assert(clicked==8,"R forwarded to native research")
get("learn-entry").click()
assert(clicked==12,"close forwards native cancel")
level=2
for i=1,4 do
    local button,native=get("learn"..i),get("frame"..(i-1))
    assert(button:isShow() and not native:isShow())
    assert(get("learn-rim"..i).image=="rune")
    assert(button.left==native.left and button.top==native.top)
    assert(button.width==native.width and button.height==native.height)
end
-- 四个入口的创建先后不能改变被动说明的层级，也不能留有可点击区域。
local dock={}
for i,name in ipairs({"raid","domain","storm","relic"}) do
    dock[i]=combat:shortcut(UIButton("test:"..name,UIGame),name)
end
local function check_dock(visible)
    for i,b in ipairs(dock) do
        local x=0.6365+(i-1)*0.0444
        assert(b:isShow()==visible and b:isInside(x,0.181)==visible,"dock "..i)
    end
end
combat:sidebar(dock[1],true)
check_dock(true)
for i=1,4 do
    mx,my=0.6365+(i-1)*0.0444,0.1115
    current()
    combat:sidebar(dock[1],true) -- 突袭定时刷新
    assert(get("learn-tip"):isShow())
    check_dock(false)
end
mx,my=0.7697,0.159
current()
assert(not get("learn-tip"):isShow())
check_dock(true)
mx,my=0.7697,0.1115
current()
assert(parked and get("learn-tip"):isShow() and get("learn-desc").value:find("普攻和技能暴击率各"))
assert(get("learn-desc").value:find("消耗 1 技能点"))
get("learn4").click()
assert(localClick==4)
check_dock(false)
orders[0],orders[7],orders[11]={0,851986},{1095263602,852000},nil
orders[8]={q,852125}
get("study8").click()
assert(clicked==12,"stale click cannot cast a skill")
current() assert(alpha[9]==85)
assert(not hidden[8] and not hidden[9])
assert(not get("learn-row"):isShow() and not get("learn-entry"):isShow())
check_dock(true)
assert(get("frame0"):isShow() and get("action0").value:find("移动") and not parked)
for _,code in ipairs({"A0N1","A0N2","A0N3","A0N4"}) do
    nativeLevels[string.unpack(">I4",code)]=JiuDou.config.abilities[code].levels
end
current()
assert(get("learn-entry"):isShow())
get("learn-entry").click()
current()
assert(get("learn-row"):isShow() and not get("frame0"):isShow())
assert(hidden[1] and hidden[9])
for i=8,11 do
    assert(get("study"..i):isShow() and get("study-shade"..i):isShow())
    get("study"..i).click()
end
assert(clicked==12)
get("learn3").click()
assert(localClick==3)
points=0
current()
assert(get("learn-desc").value:find("技能点不足"))
extra_points=11
current()
assert(get("learn-desc").value:find("消耗 1 技能点") and get("learn-entry").value:find("11 点"))
extra_points=0
check_dock(false)
combat:sidebar(dock[1],false)
get("learn-entry").click()
current()
assert(not get("learn-row"):isShow() and get("frame0"):isShow())
assert(not hidden[1] and not hidden[9])
assert(not dock[1]:isShow() and dock[2]:isShow())
combat:sidebar(dock[1],true)
check_dock(true)
-- 原生指令在恢复后须回到装饰格中心，包括反复打开与关闭。
for _=1,2 do
    get("learn-entry").click()
    current()
    current()
    for i=1,12 do assert(hidden[i]) end
    get("learn-entry").click()
    current()
    assert(not next(hidden))
end
nativeLevels,points={},3
hover(0.387,0.058,2)
count=0 current() assert(not get("stone"):isShow() and not get("detail"):isShow())
assert(not get("status-tip"):isShow() and changes==2 and alpha[9]==230)
count=2 current() assert(not get("stone"):isShow() and not detail and changes==2)
count,own=1,false
current() assert(not get("stone"):isShow() and detail and changes==3)
own=true current() assert(get("stone"):isShow() and not detail and changes==4)
own=false current() assert(detail and changes==5)
own=true current() assert(not detail and changes==6)
local hud=JiuDou.module("gameplay.hud.bottom")
local kit=UIKit("jiudou_hud_bottom")
assert(hud.get_last_error()=="")
-- 选中物品再切回英雄，在第一次绘制中抛错。
count=0 current()
local original=kit.hero
local failures=0
JiuDou.core.log={error=function(msg) failures=failures+1 end}
kit.hero=function() error("test snapshot") end
count=1
for _=1,3 do current() end
assert(failures==1 and hud.get_last_error():find("test snapshot",1,true))
assert(detail and not hud.is_visible())
kit.hero=original
current()
assert(hud.is_visible() and not detail and get("cooldown8"):isShow())
-- 预览窗口与 IsUnitSelected 暂时不一致时，底栏跟随本地显示的单位。
local leader=hero
J.Japi.DzGetSelectedLeaderUnit=function() return leader end
own=false current() assert(hud.is_visible() and not detail)
own,leader=true,{} current() assert(not hud.is_visible() and detail)
leader,count=hero,2 current() assert(not hud.is_visible())
count=0 current() assert(not hud.is_visible())
count=1 current() assert(hud.is_visible() and not detail)
J.Japi.DzGetSelectedLeaderUnit=function() error("unsupported") end
current() assert(hud.is_visible() and not detail)
kit:reserve_inventory_panel(0.374)
assert(get("detail").left+get("detail").width<0.374 and get("status-tip").x<0.26)
kit:reserve_inventory_panel(nil)
assert(get("detail").x==0.404 and get("status-tip").x==0.404)
assert(get("detail").y>=0.19 and get("status-tip").y>=0.19)
local normalHover=kit.hovered_stat
kit.hovered_stat=function() error("test hover") end
for i=1,5 do current() assert(hud.is_visible() and not detail and not get("detail"):isShow()) end
assert(failures==2 and hud.get_last_error():find("hud.bottom/hover",1,true))
kit.hovered_stat=normalHover
current() assert(get("detail"):isShow())
-- TAB 占用抽屉时丢帧、升级、原生详情重新显示。下一次采样须同时恢复。
combat:open_drawer(drawer,function() combat:release_drawer(drawer) end)
level,speed,attack=18,102,3619
current()
assert(parked and not get("detail"):isShow() and get("level").value:find("18级"))
assert(get("value3").value:find("102%%") and get("value1").value:find("3619"))
pulse()
queued={}
-- 按控制台的 HOT 顺序重载，不能依赖重新发出 game.running。
local stone,title,bar=get("stone"),get("name"),get("status")
for i=1,2 do
    dofile(base.."gameplay/hud/bottom.lua")
    dofile("Build/vendor/assets/war3mapUI/jiudou_hud_bottom/main.lua")
    dofile(base.."platform/frame.lua")
    assert(kit:is_visible() and stone==get("stone") and title==get("name") and bar==get("status"))
end
level,speed,attack=25,116,4692
detail=true
current()
assert(failures==2 and parked and not detail and get("level").value:find("25级") and get("xp-text").value:find("已满级"))
assert(get("value3").value:find("116%%") and get("value1").value:find("4692"))
handle=93
current()
assert(not detail)
local check=J.Japi.KKSimpleFrameIsVisible
J.Japi.KKSimpleFrameIsVisible=nil
detail=true
current()
assert(not detail)
J.Japi.KKSimpleFrameIsVisible=check
combat:release_drawer(drawer)
hover(0.35,0.022,3)
shown("value","116%")
hover(0.53,0.04,nil)
assert(not parked)
hover(0.315,0.072,1)
assert(parked)
own=false current() assert(detail and not parked)
own=true current() assert(not detail and parked)
print("PASS HOT reload twice, dropped frame, level 18 to 25, TAB 102% to 116%, native detail replacement, shared tooltip release")
summonViews[ghoul]={rawcode="u0E1",damage=1234,duration=10,remaining=9.2,triggerInterval=1.5}
summonViews[wyrm]={rawcode="u0E2",damage=2468,duration=10,remaining=5,triggerInterval=3}
summonViews[monkey]={rawcode="u0W1",damage=357,duration=15,remaining=8}
leader=ghoul
J.Japi.DzGetSelectedLeaderUnit=function() return leader end
current()
assert(not detail and get("name").value:find("天灾食尸鬼") and get("value1").value:find("1234"))
assert(get("xp-text").value:find("10 秒") and get("life-text").value:find("375 / 500"))
assert(get("value2").value:find("21.5",1,true) and not get("mana"):isShow())
assert(not get("level"):isShow() and not get("frame8"):isShow())
assert(get("value4").value:find("125") and get("value5").value:find("315") and get("value6").value:find("1.50",1,true))
assert(get("buff1").image=="roar.blp" and not get("buff2"):isShow())
shown("title","每击伤害")
shown("number2","1")
summonViews[ghoul].damage,summonViews[ghoul].remaining=1357,6.9
current()
assert(get("value1").value:find("1357") and get("xp-text").value:find("7 秒"))
mx,my=0.45,0.022
leader=wyrm current()
assert(get("name").value:find("冰霜巨龙") and not get("buff1"):isShow())
shown("value","3.00 秒")
shown("number1","脚本伤害最短间隔")
local readArmor=J.Japi.GetUnitState
J.Japi.GetUnitState=nil
leader=monkey current()
assert(get("name").value:find("猴兵") and get("value2").value:find("2"))
assert(get("value4").value:find("100") and get("value6").value:find("每次命中"))
shown("number1","普通攻击命中时触发")
J.Japi.GetUnitState=readArmor
count=2 current() assert(not hud.is_visible())
count=1 current() assert(hud.is_visible())
summonViews[monkey]=nil
current() assert(not hud.is_visible() and detail and not parked)
leader=hero current()
assert(get("name").value:find("后羿") and get("label4"):isShow() and get("level"):isShow())
assert(get("mana"):isShow() and get("frame8"):isShow() and not detail)
print("PASS summon HUD damage, timer, native commands, buffs, selection and native fallback")
local before=changes
pulse()
stop() assert(not get("stone"):isShow() and detail and changes==before+1 and alpha[9]==230)
flush()
assert(not parked and not hud.is_visible() and detail)
print("PASS forest HUD refresh recovery, local preview precedence and multi-selection")
print("PASS forest HUD live stat tooltips, gauges, cooldowns, research, cancel, switching selection and teardown")

