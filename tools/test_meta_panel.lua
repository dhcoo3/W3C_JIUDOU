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
local source, book, reads
local summary = {stage = 2, kills = 0}
JiuDou.publish("gameplay.runMode.match", {summary = function() return summary end})
JiuDou.publish("gameplay.rogue.state", {get_by_player_id = function(id) assert(id == seat) return hero end})
JiuDou.publish("gameplay.evolution.main", {pending = function(id) assert(id == seat) return pending end})
JiuDou.platform.archive = {
    get_profile = function(id) assert(id == seat) reads = reads + 1 return source end,
    relics = function(id) assert(id == seat) return book end,
}
local cultivation = load("gameplay/meta/cultivation")
load("gameplay/rogue/talents")
load("gameplay/meta/heroes")
local achievements = load("gameplay/meta/achievements")
load("gameplay/domain/blessings")
load("gameplay/adventure/catalog")
local panel = load("gameplay/meta/panel")
panel.start() -- 无原生 UI 的测试环境不应启动
local function tick() core.events.emit("pve.tick", {}) end
local function run(size, test)
    local mock = dofile("tools/hud_frames.lua")
    mock.scale = 4 / 3 * size[2] / size[1]
    local prefix = "jiudou_combat:archive_"
    local function get(key) return assert(mock.frames[prefix .. key], key) end
    local count, destroyed = 0, 0
    local create = UIBackdrop
    UIBackdrop = function(...)
        local frame = create(...)
        count = count + 1
        function frame:fontSize(n) self.font = n return self end
        return frame
    end
    UIText, UIButton = UIBackdrop, UIBackdrop
    class.destroy = function(o) assert(o == get("root")) destroyed = destroyed + 1 end
    local combat = UIKit("jiudou_combat")
    local relic = combat:shortcut(UIButton("relic", UIGame), "relic")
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
        local best = {stage=20,wins=88,ticks=7199,deaths=3,rare=1,bond=12,first=5,second=7,route=363}
        source.heroes = {points={5,5,5,5},{best,best},{best,best},{best,best},{best,best}}
    end
    book = test.book
    core.lifecycle.begin("meta")
    panel.start()
    local n, toggle, body = count, get("open"), get("body")
    assert(not toggle:isShow() and not body:isShow())
    pending = false
    tick()
    assert(toggle:isShow() and toggle.value == "存档")
    assert(toggle.left == relic.left and toggle.top + toggle.height < relic.top)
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
            assert(get("collection").value:find(book and tostring(book.power) or "未读取"))
            if book and book.count == 36 then assert(get("itemsStat").value:find("+1.00%", 1, true)) end
        elseif i == 2 then
            for index, h in ipairs(JiuDou.gameplay.meta.heroes.list) do
                get("hero" .. index).click()
                assert(get("heroTitle").value:find(h.name))
                if test.full then
                    assert(get("heroTitle").value:find("双专精"))
                    assert(get("heroRecord2").value:find("29:59.75",1,true))
                    assert(get("heroBuild1").value:find("智慧/神兵"))
                end
                assert(get("heroRecord1").value:find(JiuDou.gameplay.rogue.talents.path(h.code,1)[1]))
                check_bounds()
            end
        elseif i == 4 then
            assert(get("sealOpen").click)
        elseif i == 5 then
            local damage, life, countAch = achievements.bonus(test.mask)
            if test.mask then
                assert(get("achCount").value:find(countAch .. " / 12", 1, true))
                assert(get("value52").value:find(string.format("+%.2f%%", damage/100), 1, true))
                assert(get("value53").value:find(string.format("+%.2f%%", life/100), 1, true))
            else
                assert(get("achCount").value:find("未读取"))
                assert(get("achRule").value:find("不提交"))
            end
            for group=1,2 do
                get("achTab"..group).click()
                for k=1,6 do
                    local index=(group-1)*6+k
                    assert(get("achName"..k).value:find(achievements.list[index].name,1,true))
                    assert(get("achGoal"..k).value:find(achievements.list[index].condition,1,true))
                    local status=get("achProgress"..k).value
                    if achievements.has(test.mask,index) then assert(status:find("已点亮"))
                    elseif not test.mask then assert(status:find("未读取"))
                    elseif index==6 then assert(status:find("0/2王",1,true)) end
                end
                check_bounds()
            end
            if test.mask==0 then
                summary.players={[seat]={occupied=3,deaths=1,powers={1,2,3},bondCount=1}}
                tick()
                assert(get("achProgress4").value:find("3/3域",1,true))
                assert(get("achProgress5").value:find("1阵亡",1,true))
                get("achTab1").click()
                assert(get("achProgress3").value:find("1/1组",1,true))
                assert(get("achProgress4").value:find("3/3项",1,true))
                summary.players[seat].receipt={eventAccepted=true}
                get("achTab1").click()
                assert(get("achProgress6").value:find("1/2王",1,true))
                summary.players[seat].receipt.sealAccepted=true
                get("achTab1").click()
                assert(get("achProgress6").value:find("2/2王",1,true))
                assert(get("achCount").value:find("0 / 12",1,true))
                summary.players=nil
            end
        end
        check_bounds()
    end
    combat:open_drawer({}, function() end)
    assert(not body:isShow())
    toggle.click()
    assert(body:isShow())
    hero.currentOffer = {}
    tick()
    assert(not toggle:isShow() and not body:isShow() and not combat:drawer_open())
    hero.currentOffer = nil
    tick()
    toggle.click()
    get("close").click()
    assert(not body:isShow() and not combat:drawer_open())
    toggle.click()
    assert(count == n and reads == 1)
    core.events.emit("pve.finish",{outcome="WIN"})
    assert(not toggle:isShow() and not body:isShow() and not combat:drawer_open())
    tick()
    toggle.click()
    assert(not toggle:isShow() and not body:isShow() and not combat:drawer_open())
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
        {wins=2, cleared=2, power=90, progress=20, reason="60 修行经验", book={count=6,groups=4,power=160}},
        {wins=16, cleared=16, power=450, progress=60, reason="40 修行经验"},
        {wins=5, cleared=5, mask=65, power=200, progress=0, reason="60 修行经验"},
        {wins=20000, full=true, cleared=20, mask=4063, power=1250, progress=100, reason="已满级", book={count=36,groups=28,power=1060}},
        {wins=20000, full=true, cleared=20, mask=4095, power=1300, progress=100, reason="已满级", book={count=36,groups=28,power=1060}},
        {wins=3, cleared=0, power=50, progress=80, reason="跳关陪练"},
        {wins=1, cleared=1, power=0, progress=60, disabled=true, reason="不提交修行"},
        {cleared=1, power=20, reason="修行读档异常", book={count=6,groups=0,power=60}},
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
