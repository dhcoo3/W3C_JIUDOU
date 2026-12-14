-- 本地渲染回归。使用真实 UIKit 布局和命令表，不需要启动 Warcraft。
local base="Build/projects/JiuDou/scripts/globals/jiudou/"
local hero,player={},{}
local count,orders,own=1,{},true
local current
local j={UNIT_STATE_LIFE=1,UNIT_STATE_MAX_LIFE=2,UNIT_STATE_MANA=3,UNIT_STATE_MAX_MANA=4}
function j.GetLocalPlayer() return player end
function j.GetPlayerId() return 0 end
function j.IsUnitSelected(u,p) return own and u==hero and p==player and count>0 end
function j.GetUnitAbilityLevel() return 0 end
function j.GetHeroSkillPoints() return 3 end
function j.GetUnitState(_,which) return ({10500,21000,75,300})[which] end
local detail,changes=true,0
local ids={0x41304e31,0x42305731,0x42304533,0x42304533}
local cooldowns,alpha={},{}
J={Common=j,Japi={
    KKCommandGetCooldownModel=function(b) return b end,
    DzFrameGetAlpha=function(b) return alpha[b] or 230 end,
    DzFrameSetAlpha=function(b,n) alpha[b]=n end,
    EXGetUnitAbility=function(unit,raw) assert(unit==hero) return cooldowns[raw] and raw or 0 end,
    EXGetAbilityState=function(ability,k) assert(k==1) return cooldowns[ability] end,
    DzSimpleFrameFindByName=function(name,id)
        assert(name=="SimpleInfoPanelUnitDetail" and id==0) return 91
    end,
    DzSimpleFrameShow=function(f,show) assert(f==91) detail=show changes=changes+1 end,
    KKSimpleFrameIsVisible=function(f) assert(f==91) return detail end,
    EXGetUnitAbilityByIndex=function(u,i) assert(u==hero) return ids[i+1] or 0 end,
    EXGetAbilityId=function(a) return a end,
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
JiuDou.core.lifecycle={acquire=function(_,fn) stop=fn end}
local agi=240
JiuDou.config.units=dofile("Build/projects/JiuDou/scripts/globals/config/units.lua")
JiuDou.publish("gameplay.hero.stats",{
    get_primary_attribute=function() return "agility" end,
    ATTACK_SPEED_MAX_PERCENT=500,
    get_snapshot=function() return {attack=123456,armor=20,strength=200,agility=agi,intelligence=260,attack_speed_percent=125} end,
})
JiuDou.publish("gameplay.experience.main",{get_snapshot=function() return {level=2,currentExp=50,nextLevelExp=100} end})
local mock=dofile("tools/hud_frames.lua")
-- 使用 xlik 的 TimerAsync，只替换帧队列。回调中断时队列里不会有下一帧。
function Meta(_,methods) return methods end
function oMeta(obj,methods) return setmetatable(obj,{__index=methods}) end
must=assert
math.round=tonumber
string.explode=function(_,id) return {id:match("%d+")} end
local queued
japi.AsyncExecDelay=function(period,_,fn)
    assert(period==4 and queued==nil)
    queued=fn
    return "4.1.1"
end
japi.CancelAsyncExecDelay=function() queued=nil end
class.destroy=function(timer) timer:destruct() end
dofile("Build/library/class/meta/timerAsync.lua")
async={loc=function(fn) fn() end,must=function() end,
    setInterval=function(n,fn) return TimerAsync(true,n,fn) end}
current=function()
    local fn=assert(queued,"bottom HUD timer stopped")
    queued=nil
    fn()
    assert(queued,"bottom HUD timer did not reschedule")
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
dofile(base.."gameplay/hud/bottom.lua")
local function get(k) return assert(mock.frames["jiudou_hud_bottom:"..k],k) end
orders[7]={1095263602,852000}
orders[0],orders[8]={0,851986},{1093684785,852125}
JiuDou.core.events.emit("game.running",{hero_results={{unit=hero,playerId=0,hero={name="后羿",rawcode="H0N0",abilities={"A0N1","A0N2","A0N3","A0N4"}}}}})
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
hover(0.388,0.058,2)
shown("number3","1.96%")
local combat,drawer=UIKit("jiudou_combat"),{}
combat:open_drawer(drawer,function() combat:release_drawer(drawer) end)
hover(0.388,0.058,nil)
hover(0.315,0.0795,nil)
combat:release_drawer(drawer)
hover(0.388,0.058,2)
shown("number3","1.96%")
hover(0.315,0.036,3)
shown("number2","0.80 秒")
hover(0.417,0.0795,4)
shown("number1","+200")
shown("number2","+5000")
shown("number3","+20%")
hover(0.492,0.058,5)
shown("title","主属性")
shown("number1","+480")
shown("number2","+24%")
agi=300
for _=1,4 do current() end
shown("number1","+600")
shown("number2","+30%")
hover(0.45,0.036,6)
shown("number2","+26%")
assert(not get("detail-key3"):isShow())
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
get("buff1").over=true
current()
assert(get("status-tip"):isShow() and get("status-desc").value:find("霜之哀伤") and changes==1)
detail=true
ids={}
for _=1,4 do current() end
assert(not detail and changes==2 and not get("status-tip"):isShow() and not get("buff1"):isShow())
for i=1,13 do
    local key=("B%03d"):format(i)
    ids[i]=string.unpack(">I4",key)
    J.Slk.buff[key]={Buffart="test.blp",Bufftip=key}
end
for _=1,4 do current() end
assert(get("extra"):isShow() and get("extra").value:find("+2",1,true))
get("buff1").over=false
get("buff12").over=true
current()
assert(get("status-desc").value:find("B012") and get("status-desc").value:find("B013"))
cooldowns[q]=3.2
current()
assert(get("cooldown8"):isShow())
orders[8]={1095263602,q}
orders[0],orders[7],orders[11]=nil,{1095263602,1093684788},{0,851975}
current()
assert(alpha[9]==230)
assert(not get("cooldown8"):isShow() and get("frame8").image=="rune-learn")
assert(get("frame0").image=="rune-empty" and get("action7").value:find("九曜坠落"))
assert(get("count7").value:find("1") and get("frame7").image=="rune-learn")
assert(get("action11").value:find("取消") and get("key11").value=="")
orders[8]={q,852125}
current() assert(alpha[9]==85)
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
local normalHover=kit.hovered_stat
kit.hovered_stat=function() error("test hover") end
for i=1,5 do current() assert(hud.is_visible() and not detail and not get("detail"):isShow()) end
assert(failures==2 and hud.get_last_error():find("hud.bottom/hover",1,true))
kit.hovered_stat=normalHover
current() assert(get("detail"):isShow())
local before=changes
stop() assert(not get("stone"):isShow() and detail and changes==before+1 and alpha[9]==230)
assert(queued==nil and not hud.is_visible() and detail)
print("PASS forest HUD refresh recovery, local preview precedence and multi-selection")
print("PASS forest HUD live stat tooltips, gauges, cooldowns, research, cancel, switching selection and teardown")

