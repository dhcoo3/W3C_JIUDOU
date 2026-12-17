-- 使用真实战印面板、模板掉落规则和 UIKit，模拟本地英雄与同步指令。
local function load(name) return dofile("Build/projects/JiuDou/scripts/globals/jiudou/"..name..".lua") end
local seat=1
J={Common={GetLocalPlayer=function() return seat end,GetPlayerId=function(i) return i end}}
load("core/00_namespace")
local core=JiuDou.core
core.log={error=function(fmt,...) error(string.format(fmt,...)) end}
load("core/20_event_bus")
load("core/30_resource")
load("core/85_lifecycle")
load("gameplay/rogue/talents")
load("gameplay/meta/heroes")
local rules=load("gameplay/seal/rules")
local tick,hero,v,sent
core.timer={every=function(_,fn) tick=fn end}
JiuDou.publish("gameplay.rogue.state",{get_by_player_id=function(id) assert(id==seat) return hero end})
JiuDou.publish("gameplay.evolution.main",{pending=function() return false end})
JiuDou.publish("gameplay.seal.main",{
    view=function(id) assert(id==seat) return v end,
    send=function(op,x,y,preset,rev)
        assert(rev==(v.s and v.s.rev or 0))
        sent[#sent+1]={op,x,y,preset}
        return true
    end,
})
local panel=load("gameplay/seal/panel")

local function run(size,hasSeal)
    local mock=dofile("tools/hud_frames.lua")
    mock.scale=4/3*size[2]/size[1]
    local prefix="jiudou_combat:seal_"
    local function frame(key) return assert(mock.frames[prefix..key],key) end
    local create,count,destroyed=UIBackdrop,0,0
    UIBackdrop=function(...)
        local f=create(...)
        count=count+1
        function f:fontSize(n) self.font=n return self end
        return f
    end
    UIButton,UIText=UIBackdrop,UIBackdrop
    class.destroy=function(o) assert(o==frame("root") or o==frame("badge")) destroyed=destroyed+1 end
    local function bounds()
        local buttons={}
        for key,f in pairs(mock.frames) do
            if f.value and f:isShow() then
                assert(f.left>=0 and f.left+f.width<=0.8 and f.top>=0.075 and f.top+f.height<=0.47,key)
                for line in (f.value.."|n"):gmatch("(.-)|n") do
                    assert(vistring.width(line,f.font)<=f.width+0.001,key.." overflow "..line)
                end
                if f.click then
                    for _,b in ipairs(buttons) do
                        assert(f.left+f.width<b.left+0.0001 or b.left+b.width<f.left+0.0001
                            or f.top+f.height<b.top+0.0001 or b.top+b.height<f.top+0.0001,f.value.." + "..b.value)
                    end
                    buttons[#buttons+1]=f
                end
            end
        end
    end
    local function find(text,button)
        for _,f in pairs(mock.frames) do
            if f:isShow() and f.value and f.value:find(text,1,true) and (not button or f.click) then return f end
        end
    end
    local function click(text)
        assert(find(text,true),"missing button "..text).click()
        bounds()
    end
    local function checkGrid(occupied)
        local total,empty=0,0
        for _,f in pairs(mock.frames) do
            if f.click and f:isShow() and f.height==0.035 then
                total=total+1
                if f.value:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")=="" then
                    empty=empty+1
                    f.click()
                end
            end
        end
        assert(total==9 and empty==9-occupied,"warehouse placeholders")
        bounds()
    end
    local function phase(name,seconds,kind)
        v.phase,v.seconds,v.kind=name,seconds,kind
        tick()
        bounds()
    end
    local e={enabled=true,count=8,activeCount=8,period=2999,name="雷霆",theme=1,
        points=3,title="雷霆巡使",badge="雷霆星徽",aura="雷霆星环",tickets=13,monthly=true,
        reason="主线合格通关后可挑战",status="已读回"}
    hero,sent={},{}
    v={s=hasSeal and rules.new() or nil,phase="main",stage=20,preset=1,event=e,
        locked=not hasSeal,eligible=false,reason="可参加战印挑战",status="已读回"}
    core.lifecycle.begin("seal")
    panel.start()
    local n=count
    local combat=UIKit("jiudou_combat")
    assert(frame("festival").top==frame("open").top)
    assert(frame("festival").left>frame("open").left+frame("open").width)
    assert(frame("festival").image=="festival" and frame("open").image=="seal")
    assert(frame("badge"):isShow() and not frame("body"):isShow())
    frame("festival").click()
    assert(combat:drawer_open())
    assert(find("13 张") and find("免费刷新 +1") and find("本期讨伐") and find("还差 1 次"))
    bounds()
    click("双王加赛")
    assert(not find("投票先打",true))
    e.count=9
    tick()
    assert(find("本期已满") and not find("图鉴 +1"))
    e.count=8
    tick()
    assert(find("本期讨伐 +1"))
    assert(not find("战印配装",true) and not find("印砂 0   仓库") and not find("未读到个人战印档"))
    frame("open").click()
    assert(not find("双王加赛",true) and not find("巡界活动",true))
    checkGrid(0)
    assert(find("参战达标可获") and find("主属性  首领直伤"))
    if not hasSeal then
        assert(find("未读取档案") and find("—  →  —") and not find("印砂 0"))
        click("地印   —")
        assert(find("主属性  生命上限"))
        click("下局佩戴")
        click("批量分解")
        click("强化")
        click("偏好与定向")
        assert(find("首件 · —") and not find("0星"))
        click("战印配装")
        click("部位")
        v.s=rules.new()
        tick()
        assert(find("印砂 0") and not find("未读取档案"))
        click("部位")
        assert(rules.reward(v.s,20,1,1))
        tick()
        checkGrid(2)
        click("部位")
        checkGrid(1)
        click("天枢")
        v.s=nil
        tick()
        checkGrid(0)
        assert(find("未读取档案") and not find("天枢"))
    else
        assert(find("印砂 0") and not find("未读取档案"))
    end
    for _,tab in ipairs({"战印预告","偏好与定向","战印配装","战印战果"}) do click(tab) end
    frame("festival").click()
    assert(#sent==0)
    hero.currentOffer=true
    tick()
    assert(frame("root"):isShow() and combat:drawer_open())
    assert(frame("festival").image=="festival-on")
    frame("open").click()
    assert(frame("open").image=="seal-on" and frame("festival").image=="festival")
    frame("open").click()
    assert(not combat:drawer_open())
    hero.currentOffer=nil
    v.eligible,v.sealEligible,v.eventEligible,v.bothOpen=true,hasSeal,true,hasSeal
    phase("prepare",15)
    assert(find("跳过巡界",true) and frame("festival").image=="festival-on")
    frame("open").click()
    click("返回双王加赛")
    assert(frame("festival").image=="festival-on" and find("跳过巡界",true))
    if hasSeal then
        click("通玄")
        assert(sent[1][1]=="prefer")
        local names=0
        for _,f in pairs(mock.frames) do
            if f.click and f:isShow() and f.value and f.value:find("投票先打") then
                f.click()
                names=names+1
                assert(sent[#sent][1]=="vote" and sent[#sent][2]==(f.left<0.4 and 1 or 2))
            end
        end
        assert(names==2)
    else
        assert(not find("投票先打",true) and find("单场准备"))
    end
    local before=#sent
    click("跳过巡界")
    click("取消")
    assert(#sent==before)
    click("跳过巡界")
    click("确认跳过巡界")
    assert(sent[#sent][1]=="skipEvent")
    click("个人结束加赛")
    click("确认结束")
    assert(sent[#sent][1]=="leave")
    phase("fight",75,"event")
    assert(not combat:drawer_open() and frame("badge"):isShow())
    local countBefore=#sent
    frame("open").click()
    tick()
    assert(find("加赛 · 仅查看") and frame("body"):isShow())
    frame("festival").click()
    click("双王加赛")
    assert(not find("投票先打",true) and not find("跳过巡界",true) and #sent==countBefore)
    e.awarded,e.count,e.unlock=true,9,e.aura
    e.status,e.reason="已提交","已击败巡界星君"
    if hasSeal then
        phase("switch",15,"seal")
        click("放弃下一场")
        click("确认放弃")
        assert(sent[#sent][1]=="skip")
        phase("fight",75,"seal")
        v.loot=assert(rules.reward(v.s,20,1,1))
        v.s.rev=1
    end
    phase("manage",30)
    assert(frame("open").image=="seal-on" and find("首领直伤占比") and not find("巡界活动",true))
    frame("festival").click()
    assert(not find("图鉴待补记") and find("新获 雷霆星环"))
    assert(find("下局展示"))
    if hasSeal then
        frame("open").click()
        click("战印战果")
        click("天枢")
        assert(find("查看全部"))
        click("查看全部")
        click("返回")
        click("强化"..rules.parts[rules.part(v.loot[1].t)])
        v.s.rev=v.s.rev+1
        tick()
        assert(not find("确认强化") and find("请重新确认"))
        click("强化"..rules.parts[rules.part(v.loot[1].t)])
        click("确认强化")
        assert(sent[#sent][1]=="upgrade")
        click("偏好与定向")
        click("战印配装")
        for i=2,19 do assert(rules.reward(v.s,20,i,1)) end
        v.s.rev=3
        tick()
        checkGrid(9)
        v.s.bag[38].id=1073741822
        v.s.bag[38].lock=true
        v.s.presets[2][rules.part(v.s.bag[38].t)]=v.s.bag[38].id
        v.s.rev=4
        tick()
        bounds()
        click("…41822")
        assert(find("1073741822") and find("锁 用"))
        click("下一页")
        click("上一页")
        click("批量分解")
        if find("确认批量分解",true) then click("取消") end
    end
    click("结束整备")
    assert(sent[#sent][1]=="done" and count==n)
    phase("result",0)
    assert(not frame("badge"):isShow() and not frame("root"):isShow() and not combat:drawer_open())
    core.lifecycle.finish()
    assert(destroyed==2)
    return count
end
for _,size in ipairs({{1024,768},{1920,1080},{2804,1474}}) do
    assert(run(size,true)==run(size,false))
    print("PASS seal panel",size[1],size[2],"vote, skips, awards, gear, protected saves, cleanup")
end

