-- 离线验证个人存档。使用真实 UIKit 与修行计算，模拟本地帧和开局快照。
local path = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function load(name) return dofile(path .. name .. ".lua") end
local seat = 1
J = {Common = {GetLocalPlayer = function() return seat end, GetPlayerId = function(p) return p end}}
load("core/00_namespace")
local core = JiuDou.core
core.log = {error = function(fmt, ...) error(string.format(fmt, ...)) end}
load("core/20_event_bus")
load("core/30_resource")
load("core/85_lifecycle")
local hero, pending = {}, false
local source, reads, collected
local summary = {stage = 2, kills = 0}
JiuDou.publish("gameplay.runMode.match", {summary = function() return summary end})
JiuDou.publish("gameplay.rogue.state", {get_by_player_id = function(id) assert(id == seat) return hero end})
JiuDou.publish("gameplay.evolution.main", {pending = function(id) assert(id == seat) return pending end})
JiuDou.platform.archive = {
    get_profile = function(id) assert(id == seat) reads = reads + 1 return source end,
}
local cultivation = load("gameplay/meta/cultivation")
load("gameplay/rogue/talents")
load("gameplay/meta/heroes")
local achievements = load("gameplay/meta/achievements")
load("gameplay/domain/blessings")
load("gameplay/adventure/catalog")
load("../config/items")
local items=load("gameplay/meta/items")
JiuDou.gameplay.adventure.main={collected=function(id) assert(id==seat) return collected end}
local panel = load("gameplay/meta/panel")
panel.start() -- 无原生 UI 的测试环境不应启动
local function tick() core.events.emit("pve.tick", {}) end
local function run(size, test)
    local mock = dofile("tools/hud_frames.lua")
    japi.AssetsUI=function(_,path) return path end
    japi.AssetsImage=function(path) return path end
    mock.scale = 4 / 3 * size[2] / size[1]
    local prefix = "jiudou_combat:archive_"
    local function get(key) return assert(mock.frames[prefix .. key], key) end
    local count, destroyed = 0, 0
    local create = UIBackdrop
    UIBackdrop = function(...)
        local frame = create(...)
        count = count + 1
        function frame:fontSize(n) self.font = n return self end
        function frame:isInside(x,y)
            return self:isShow() and x>self.left and x<self.left+self.width and y>self.top and y<self.top+self.height
        end
        return frame
    end
    UIText, UIButton = UIBackdrop, UIBackdrop
    class.destroy = function(o) assert(o == get("root")) destroyed = destroyed + 1 end
    local combat = UIKit("jiudou_combat")
    local function broadcast(name,layer)
        local f=get(name)
        local event={rx=f.left+f.width/2,ry=f.top+f.height/2}
        f.click(event)
        get(layer).click(event)
    end
    local function check_bounds()
        for key, frame in pairs(mock.frames) do
            if frame.value and frame:isShow() then
                assert(frame.left >= 0 and frame.left + frame.width <= 0.8, key)
                assert(frame.top > 0.075 and frame.top + frame.height < 0.427, key)
                assert(vistring.width(frame.value, frame.font) <= frame.width + 0.001, key .. " overflow " .. frame.value)
            end
        end
    end
    reads, summary.kills, pending = 0, 0, true
    source = {mode = test.mode or "test", cleared = test.cleared, canSaveAccount = not test.disabled}
    source.achievements = test.mask
    if test.wins then source.account = {xp = cultivation.xp_for_wins(test.wins), wins = test.wins} end
    if test.full then
        source.heroes = {xp={1000,1000,1000,1000}}
    elseif test.mixed then source.heroes={xp={330,200,1000,0}}
    end
    collected={}
    if test.full or test.mixed or test.partial then
        for _,kind in ipairs({"equipment","relic"}) do
            if not test.partial or kind=="relic" then
                local xp={}
                for i=1,#items[kind] do xp[i]=test.full and 100 or (i==1 and 1 or 0) end
                source[kind]={xp=xp}
            end
        end
    end
    core.lifecycle.begin("meta")
    panel.start()
    local n, toggle, body = count, get("open"), get("body")
    assert(toggle:isShow() and not body:isShow() and toggle.image=="archive")
    for _,key in ipairs({"open","dismiss","bookDismiss","achDismiss"}) do
        assert(get(key).opts._highlightFdfName==false,key)
    end
    assert(toggle.left>0.042 and toggle.top>=0.023 and toggle.top+toggle.height<0.075)
    assert(math.abs(toggle.width/mock.scale-toggle.height)<0.00001)
    toggle.enter()
    assert(toggle.image=="archive-hover")
    toggle.click()
    toggle.leave()
    assert(body:isShow() and toggle.image=="archive-on")
    toggle.click()
    assert(not body:isShow() and toggle.image=="archive")
    pending = false
    tick()
    local dismissed = false
    combat:open_drawer({}, function() dismissed = true end)
    toggle.click()
    assert(dismissed and body:isShow() and get("page1"):isShow())
    assert(get("target").value:find(test.reason, 1, true), get("target").value)
    assert(get("power").value:find("   " .. test.power .. "|r", 1, true))
    if test.progress then
        assert(get("fill"):isShow() == (test.progress > 0))
        if test.progress > 0 then assert(math.abs(get("fill").width - 0.306 * test.progress / 100) < 1e-6) end
    else
        assert(not get("fill"):isShow() and get("xp").value:find("不可用"))
    end
    summary.kills = 8
    tick()
    assert(get("stage").value:find("8 / 9", 1, true))
    for i = 1, 5 do
        get("tab" .. i).click()
        for k = 1, 5 do assert(get("page" .. k):isShow() == (k == i)) end
        if i == 3 then
            local totals=get("bookPower").value
            for group,kind in ipairs({"equipment","relic"}) do
                get("bookTab"..group).click()
                local order = items.order(kind)
                for page=1,3 do
                    assert(get("bookPage").value:find(page.." / 3",1,true))
                    for slot=1,12 do
                        local index=order[(page-1)*12+slot]
                        assert(get("item"..slot):isShow()==(index~=nil))
                        if index then
                            local def=items[kind][index]
                            get("item"..slot).click()
                            assert(get("itemTitle").value:find(def.name,1,true))
                            assert(get("itemSource").value:find(def.source,1,true))
                            assert(get("itemIcon"..slot).image==def.icon and def.icon~=nil)
                            assert(get("itemPer").value:find(achievements.format(def.stat,1),1,true))
                            local popup=get("itemDetail")
                            assert(popup:isShow() and popup.left+popup.width<get("bookTotals").left)
                            assert(popup.top>get("bookTab1").top+get("bookTab1").height and
                                popup.top+popup.height<get("bookPrev").top)
                            local icon=get("item"..slot)
                            assert(popup.left+popup.width<icon.left or icon.left+icon.width<popup.left)
                            if not source[kind] then assert(get("itemXP").value=="未读取")
                            elseif test.full then
                                assert(get("itemXP").value:find("已满级") and get("itemRank"..slot).value:find("50"))
                            elseif index==1 then
                                assert(get("itemXP").value=="1 / 2" and get("itemNeed").value:find("1 局"))
                                assert(math.abs(get("itemFill").width-0.060)<1e-6)
                                if kind=="relic" then
                                    assert(not get("itemMark1"):isShow())
                                    collected[1]=true
                                    tick()
                                    assert(get("itemMark1"):isShow() and get("itemStatus").value:find("本局已获得"))
                                end
                            else assert(get("itemXP").value=="0 / 2" and not get("itemFill"):isShow()) end
                            assert(get("bookPower").value==totals)
                            check_bounds()
                        end
                    end
                    get("bookNext").click()
                    assert(not get("itemDetail"):isShow())
                end
                get("bookPrev").click()
                assert(get("bookPage").value:find("3 / 3",1,true))
            end
            broadcast("item1","bookDismiss")
            assert(get("itemDetail"):isShow())
            local title=get("itemTitle").value
            broadcast("item3","bookDismiss")
            assert(get("itemTitle").value==title and get("itemDetail"):isShow())
            get("bookDismiss").click()
            assert(not get("itemDetail"):isShow())
            if test.full then
                assert(totals:find("+3550",1,true))
                for n,expected in ipairs({1650,1750,50,50,50}) do
                    assert(get("bookBonus"..n).value:find("+"..expected,1,true))
                end
            end
        elseif i == 2 then
            for index, h in ipairs(JiuDou.gameplay.meta.heroes.list) do
                get("hero" .. index).click()
                assert(get("heroTitle").value:find(h.name))
                assert(get("detail"):isShow() and get("portrait"..index).image:find(h.code:lower()))
                assert(get("detail").left+get("detail").width<get("totals").left)
                assert(get("detail").top>=get("hero"..index).top+get("hero"..index).height)
                assert(get("detail").top+get("detail").height<get("score").top)
                if test.full then
                    assert(get("heroXP").value:find("已满级") and get("total"..index).value:find("+10%",1,true))
                    assert(get("heroTotal").value:find("+200",1,true))
                elseif test.mixed then
                    assert(get("levels").value:find("15 / 40",1,true))
                    if index==1 then
                        assert(get("heroXP").value=="30 / 100" and get("need").value:find("7 次"))
                        assert(math.abs(get("heroFill").width-0.166*0.3)<1e-6)
                    elseif index==4 then assert(not get("heroFill"):isShow()) end
                else assert(get("heroXP").value=="未读取") end
                check_bounds()
            end
            get("dismiss").click()
            assert(not get("detail"):isShow())
        elseif i == 4 then
            assert(get("sealOpen").click)
        elseif i == 5 then
            local stats,countAch,score=achievements.bonus(test.mask)
            if test.mask then
                assert(get("achCount").value:find(countAch .. " / 12", 1, true))
                assert(get("value53").value:find("+"..score,1,true))
                assert(get("achPower").value:find("+"..score,1,true))
            else
                assert(get("achCount").value:find("未读取"))
                assert(get("achRule").value:find("不提交"))
            end
            for index,def in ipairs(achievements.list) do
                get("achCell"..index).click()
                assert(get("achTitle").value:find(def.name,1,true))
                assert(get("achGoal").value:find(def.condition,1,true))
                assert(get("achEffect").value:find(achievements.format(def.stat,def.value),1,true))
                local status=get("achProgress").value
                if achievements.has(test.mask,index) then assert(status:find("已达成"))
                elseif not test.mask then assert(status:find("未读取"))
                elseif index==6 then assert(status:find("0/2王",1,true)) end
                local popup=get("achDetail")
                assert(popup:isShow() and popup.left+popup.width<get("achTotals").left)
                assert(popup.top+popup.height<get("achRule").top)
                check_bounds()
            end
            if test.mask==4095 then
                for page=1,2 do
                    for k=1,6 do
                        local def=achievements.list[(page-1)*6+k]
                        assert(get("achStat"..k).value:find(achievements.format(def.stat,stats[def.stat]),1,true))
                    end
                    check_bounds()
                    get("achNext").click()
                end
                get("achPrev").click()
                assert(get("achPage").value:find("2 / 2",1,true))
            end
            if test.mask==0 then
                summary.players={[seat]={occupied=3,deaths=1,powers={1,2,3},bondCount=1}}
                for index,want in pairs({[10]="3/3域",[11]="1阵亡",[3]="1/1组",[4]="3/3项"}) do
                    get("achCell"..index).click()
                    assert(get("achProgress").value:find(want,1,true))
                end
                get("achCell6").click()
                summary.players[seat].receipt={eventAccepted=true}
                tick()
                assert(get("achProgress").value:find("1/2王",1,true))
                summary.players[seat].receipt.sealAccepted=true
                tick()
                assert(get("achProgress").value:find("2/2王",1,true))
                assert(get("achCount").value:find("0 / 12",1,true))
                summary.players=nil
            end
            broadcast("achCell7","achDismiss")
            assert(get("achDetail"):isShow() and get("achTitle").value:find("五关立足"))
            get("achDismiss").click()
            assert(not get("achDetail"):isShow())
        end
        check_bounds()
    end
    combat:open_drawer({}, function() end)
    assert(not body:isShow())
    toggle.click()
    assert(body:isShow())
    hero.currentOffer = {}
    tick()
    assert(toggle:isShow() and body:isShow() and combat:drawer_open())
    hero.currentOffer = nil
    tick()
    get("close").click()
    assert(not body:isShow() and not combat:drawer_open())
    toggle.click()
    assert(count == n and reads == 1)
    core.events.emit("pve.finish",{outcome="WIN"})
    assert(toggle:isShow() and not body:isShow() and not combat:drawer_open())
    tick()
    toggle.click()
    assert(toggle:isShow() and body:isShow() and combat:drawer_open())
    core.lifecycle.finish()
    summary.kills = 9
    tick()
    assert(not get("root"):isShow() and not combat:drawer_open() and destroyed == 1)
    assert(get("stage").value:find("8 / 9", 1, true))
    return n
end

for _, size in ipairs({{1024, 768}, {1920, 1080}, {2804, 1474}}) do
    local n
    for _, test in ipairs({
        {wins=0, cleared=1, mask=0, power=0, progress=0, reason="60 修行经验"},
        {wins=2, cleared=2, power=50, progress=20, reason="60 修行经验",partial=true},
        {wins=16, cleared=16, power=450, progress=60, reason="40 修行经验"},
        {wins=5, cleared=5, mask=65, power=200, progress=0, reason="60 修行经验"},
        {wins=1,mixed=true,cleared=1,power=75,progress=60,reason="合格通关"},
        {wins=20000, full=true, cleared=20, mask=4063, power=4600, progress=100, reason="已满级"},
        {wins=20000, full=true, cleared=20, mask=4095, power=4650, progress=100, reason="已满级"},
        {wins=3, cleared=0, power=50, progress=80, reason="跳关陪练"},
        {wins=1, cleared=1, power=0, progress=60, disabled=true, reason="不提交修行"},
        {cleared=1, power=0, reason="修行读档异常"},
        {mode="offline", power=0, reason="练习对局"},
        {mode="live", cleared=20, power=0, reason="正式服"},
        {mode="error", power=0, reason="关卡读档异常"},
    }) do
        local frames = run(size, test)
        assert(not n or n == frames, "档案差异导致 UI 数量变化")
        n = frames
    end
    print("PASS meta panel", size[1], size[2], "account, catalog, achievements, read-only tabs, drawer, cleanup")
end
