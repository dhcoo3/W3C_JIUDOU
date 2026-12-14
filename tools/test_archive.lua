-- 本地模拟 KK 各账号独立的服务器存档与同步通道，不访问网络。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function load_module(path) return dofile(root .. path .. ".lua") end
local active, db, failures, ai, writes, timers, trigger, packet, seat, payload, sent
local test, accepted = true, true
local function id(v) return v end
local j = {
    Player=id, GetPlayerId=id, GetLocalPlayer=function() return 0 end,
    GetPlayerController=function() return 1 end, MAP_CONTROL_USER=1, PLAYER_SLOT_STATE_PLAYING=1,
    GetPlayerSlotState=function(i) return active[i] and 1 or 0 end,
    CreateTrigger=function() return {} end, TriggerAddAction=function(t,f) t.fire=f end,
}
J = {Common=j}
load_module("core/00_namespace")
JiuDou.core.timer={after=function(seconds,callback) timers[seconds]=callback end}
JiuDou.core.resource={trigger=function(_,t) return t end}
JiuDou.platform.sync={
    is_available=function() return true end,
    register_sync_data=function(t,p) trigger=t packet=p return true end,
    get_sync_data=function() return payload end, get_sync_player=function() return seat end,
    send_sync_data=function(p,text) assert(p==packet) sent[#sent+1]=text return true end,
}
local heroStore, rejectHero, eventRaw, rejectEvent
local books,changes={},0
local accounts, accountWrites, rejectAccount, startTime = {}, 0, false, 1700000000
local api={
    RequestExtraIntegerData=function(code,i)
        if code==11 then return startTime end
        assert(code==6) return failures[i] or 0
    end,
    RequestExtraStringData=function(code,i,key)
        if code==93 then return "" end
        if code==5 and key=="JT1EVT" then return eventRaw end
        if code==5 and key:sub(1,4)=="JT1H" then
            if heroStore then return heroStore[key] or "" end
            return nil
        end
        if code==5 and key=="JT1ACH" then return nil end
        if code==5 and key=="JT1ACC" then return accounts[active[i]] or "" end
        if code==5 and key=="JT1REL" then return books[active[i]] or "" end
        assert(code==5 and key==(test and "JT1PVE" or "JD1PVE") and not failures[i])
        local value=db[active[i]]
        if value=="exception" then error("read") end
        if value==false then return nil end
        return value or ""
    end,
    RequestExtraBooleanData=function(code,i,key,value)
        if code==74 then return test end
        if code==55 then return not ai[i] end
        if key=="JT1EVT" then
            assert(test and code==4 and i==0 and not ai[i])
            if rejectEvent then return false end
            eventRaw=value
            return true
        end
        if key and key:sub(1,4)=="JT1H" then
            assert(code==4 and test and heroStore and i==0 and not ai[i])
            if key==rejectHero then return false end
            heroStore[key]=value
            return true
        end
        if key=="JT1ACC" then
            assert(code==4 and test and not failures[i] and not ai[i])
            accountWrites=accountWrites+1
            if rejectAccount then return false end
            if accepted then accounts[active[i]]=value end
            return accepted
        end
        if key=="JT1REL" then
            assert(code==4 and test and not failures[i] and not ai[i])
            changes=changes+1
            if accepted then books[active[i]]=value end
            return accepted
        end
        assert(code==4 and key=="JT1PVE" and not failures[i] and not ai[i])
        writes[#writes+1]={id=active[i],stage=value}
        if accepted then db[active[i]]=value end
        return accepted
    end,
}
local catalog=load_module("gameplay/adventure/catalog")
load_module("gameplay/meta/cultivation")
load_module("gameplay/meta/achievements")
load_module("gameplay/event/rules")
local heroesModule=load_module("gameplay/meta/heroes")
load_module("platform/archive_schema")
load_module("platform/archive_codec")
load_module("platform/kk_adapter")
load_module("platform/eligibility")
load_module("platform/settlement")
local archive=load_module("platform/archive")
local cfg=load_module("gameplay/runMode/config")
local function reset(users,store)
    active,db,failures,ai,writes=users or {[0]="A"},store or {},{},{},{}
    accounts,accountWrites,rejectAccount,startTime={},0,false,1700000000
    test,accepted=true,true
    JiuDou.runtime.japi=api
end
local function receive(i,text)
    seat,payload=i,text
    trigger.fire()
end
local function prepare(action)
    local callbacks=0
    timers,sent={},{}
    archive.prepare({},function() callbacks=callbacks+1 end)
    if timers[0.1] then
        assert(archive.limit()==0 and not archive.select(1))
        timers[0.1]()
        receive(11,"untrusted")
        assert(callbacks==0)
        for i=0,10 do
            if active[i] and not (action=="timeout" and i==1) then
                for _,part in ipairs(sent) do
                    local text = part
                    if i==1 and action=="mismatch" then text="live,0=20" end
                    if i==1 and action=="bookMismatch" then text=part:sub(1,-2).."1" end
                    receive(i,text)
                end
                receive(i,"duplicate")
            end
        end
        timers[5]()
    end
    assert(callbacks==1)
    return archive.limit()
end
local function settle(stage,opts)
    opts=opts or {}
    assert(archive.select(stage) and not archive.select(stage))
    local data={category="PVE",outcome=opts.outcome or "WIN",stage=opts.stage or stage,
        kills=opts.kills or 9,players={},killed={}}
    for i=1,data.kills do data.killed[i]=i~=opts.missing end
    local heroes={}
    for i in pairs(active) do
        if opts.absent~=i then heroes[#heroes+1]={playerId=i} end
        data.elapsed=opts.elapsed or 100
        data.players[i]={left=opts.left==i,deaths=opts.deaths or 3,heroCode=opts.hero,branch=opts.branch,
            blessingKeys={"ice","chaos"},rareCardIds=opts.rare,breakthroughRoute=opts.route,catalog=opts.catalog,bossCount=opts.count or 0}
    end
    data.runId=assert(archive.begin_run(813,"test",heroes))
    assert(data.runId==archive.get_profile(0).runId and not archive.begin_run(813,"test",heroes))
    if opts.wrongRun then data.runId="stale" end
    local before=#writes
    local preview=JiuDou.platform.settlement.preview(data,0)
    assert(#writes==before)
    local committed=archive.settle(data)
    if committed then
        assert(archive.get_receipt(0).reason==preview.reason)
        assert(archive.snapshot(0)==preview.mode)
    end
    assert(not archive.settle(data))
    return data
end
for n=1,20 do
    local message="PVE|"..(n<=10 and 1 or 2).."|"..((n-1)%10+1)
    local choice=assert(cfg.decode(message))
    assert(cfg.stage(choice)==n and cfg.encode(choice)==message)
end
assert(not cfg.stage({category="PVE",modeId=2,level=11}))
reset()
for i=1,20 do
    assert(prepare()==i and not archive.select(i+1) and not archive.select(0))
    settle(i)
    assert(db.A==tostring(i) and #writes==i)
end
assert(prepare()==20 and not archive.select(21))
settle(20)
assert(#writes==20)
reset({[0]="A","B","C","D","E","F"},{A="10",B="2",C="10",D="15",E="10",F="10"})
ai[5]=true
assert(prepare()==11)
settle(11,{left=4})
assert(#writes==2 and db.A=="11" and db.B=="2" and db.C=="11" and db.D=="15" and db.E=="10" and db.F=="10")
active[0],active[1]=active[1],active[0]
assert(prepare()==3 and not archive.select(11))
settle(2)
assert(#writes==2 and db.B=="2")
for _,bad in ipairs({"21","1.5","-1","0x10","2 ","00","exception",false}) do
    reset(nil,{A=bad})
    assert(prepare()==1 and archive.status(0):find("失败"))
    settle(1)
    assert(#writes==0)
end
reset({[0]="A","B"},{A="10",B="10"})
failures[1]=1190
assert(prepare()==11)
settle(11)
assert(#writes==1 and db.B=="10")
reset(nil,{A="16"})
failures[0]=1190
assert(prepare()==1)
settle(1)
assert(#writes==0 and db.A=="16")
for _,action in ipairs({"mismatch","timeout"}) do
    reset({[0]="A","B"},{A="9"})
    assert(prepare(action)==1)
    settle(1)
    assert(#writes==0)
end
for _,opts in ipairs({{outcome="ABORT"},{outcome="WIPE"},{outcome="TIMEOUT"},{kills=8},{stage=2},{wrongRun=true},{missing=8},{absent=0}}) do
    reset()
    prepare()
    settle(1,opts)
    assert(#writes==0)
end
reset()
accepted=false
prepare()
assert(settle(1).players[0].archive:find("未确认") and not db.A and #writes==1)
reset()
prepare()
archive.disqualify()
settle(1)
assert(#writes==0)
reset(nil,{A="10"})
test=false
assert(prepare()==11 and archive.status(0):find("只读"))
settle(11)
assert(#writes==0)
reset()
JiuDou.runtime.japi={}
assert(prepare()==20 and archive.status(0):find("离线练习"))
settle(20)
assert(#writes==0)
-- KKWE 本地空壳与正式服务异常不能混淆。
reset()
test,ai[0]=false,true
assert(prepare()==20 and archive.status(0):find("离线练习"))
failures[0]=1190
assert(prepare()==1 and archive.status(0):find("失败"))
reset()
assert(prepare()==1)
failures[0]=1190
settle(1)
assert(#writes==0)
reset()
assert(prepare()==1)
JDTestLog=function() end
settle(1)
assert(#writes==0)
JDTestLog=nil
-- 只有留在场上的胜利玩家可提交图鉴，跨局拥有两个组件不等于已在一局激活。
reset({[0]="A","B"},{A="1",B="1"})
local one=catalog.encode({[1]=true},{})
local two=catalog.encode({[2]=true},{})
local pair=catalog.encode({[1]=true,[2]=true},{[1]=true})
-- 同队的首通、跳关、重打、离开和未入局资格互不影响。贡献仅作观察。
reset({[0]="A","B","C","D","E"},{A="3",B="1",C="8",D="3",E="3"})
prepare()
local group=settle(4,{catalog=pair,left=3,absent=4})
assert(#writes==1 and db.A=="4" and books.A==pair and books.C==pair and changes==2)
assert(not books.B and not books.D and not books.E)
assert(accountWrites==2 and accounts.A and accounts.C and not accounts.B and not accounts.D and not accounts.E)
local r=archive.get_receipt(0)
assert(r.reason=="合格首通" and r.before==3 and r.after==4 and r.bossCount==0 and r.eligible)
assert(r.addedItems==2 and r.addedBonds==1 and r.bookSubmitted and r.progressSubmitted)
assert(archive.get_profile(0).cleared==3 and archive.relics(0).count==0)
assert(archive.get_receipt(1).reason=="跳关陪练" and archive.get_receipt(2).reason=="合格重打")
assert(archive.get_receipt(3).reason=="提前离场" and archive.get_receipt(4).reason=="未参战")
r.reason="dirty"
group.players[0].receipt.reason="dirty"
assert(archive.get_receipt(0).reason=="合格首通")
assert(not JiuDou.platform.settlement.commit_challenge("seal",group))
assert(not JiuDou.platform.settlement.commit_challenge("event",group))
-- 仅第二席的图鉴读回不一致，保护其旧图鉴，保留双方进度。
reset({[0]="A","B"})
books,changes={},0
prepare("bookMismatch")
assert(not archive.get_receipt(0))
settle(1,{catalog=one})
assert(#writes==2 and changes==1 and books.A==one and not books.B)
assert(archive.get_receipt(1).bookStatus=="图鉴已保护")
-- 同一玩家的进度提交异常，图鉴仍单独提交且不重复写。
reset()
books,changes={},0
prepare()
local original=api.RequestExtraBooleanData
api.RequestExtraBooleanData=function(code,id,key,...)
    if code==4 and key=="JT1PVE" then error("cloud") end
    return original(code,id,key,...)
end
settle(1,{catalog=pair})
assert(archive.get_receipt(0).progressSubmitted==false and archive.get_receipt(0).bookSubmitted)
assert(not db.A and books.A==pair and changes==1)
api.RequestExtraBooleanData=original
reset({[0]="A","B"},{A="1",B="1"})
books,changes={},0
for _,reason in ipairs({"WIPE","TIMEOUT","ABORT"}) do
    prepare()
    settle(1,{outcome=reason,catalog=one})
end
assert(changes==0)
prepare()
settle(1,{left=1,catalog=one})
assert(changes==1 and not books.B and #writes==0)
prepare()
settle(1,{left=1,catalog=two})
prepare()
assert(archive.relics(0).count==2 and archive.relics(0).groups==0)
settle(1,{left=1,catalog=pair})
prepare()
assert(archive.relics(0).power==45)
settle(1,{left=1,catalog=pair})
assert(changes==3)
books.A="invalid"
prepare()
assert(not archive.relics(0))
settle(1,{catalog=pair,left=1})
assert(books.A=="invalid" and changes==3)
books.A=nil
prepare()
archive.disqualify()
settle(1,{catalog=pair})
assert(changes==3)
print("PASS relic journal: win only, left, union, same-match bond, dirty data, disqualification")
-- 真实存档→个人结算→再次准备。每轮均调用两次 settle，确保重入无额外写入。
local cultivation = JiuDou.gameplay.meta.cultivation
local codec = JiuDou.platform.archive_codec
reset()
books = {}
for win = 1,18 do
    startTime = startTime + 1800
    prepare()
    local before = cultivation.view(0)
    assert(before.available and before.wins==win-1 and before.xp==math.min(1000,(win-1)*60))
    local data=settle(1,{catalog=pair})
    local rec=data.players[0].receipt
    assert(rec.accountSubmitted and rec.winsAfter==win and rec.levelBefore==before.level)
    assert(rec.xpGain==(win<=16 and 60 or win==17 and 40 or 0))
    assert(cultivation.view(0).xp==before.xp and accountWrites==win)
    assert(codec.decode_account(accounts.A).lastRun==data.runId)
end
assert(#writes==1 and db.A=="1")
prepare()
assert(cultivation.view(0).level==10 and cultivation.view(0).wins==18)
assert(settle(1).players[0].receipt.accountStatus=="本场修行已记录" and accountWrites==18)
for _,opts in ipairs({{left=0},{outcome="WIPE"},{outcome="TIMEOUT"},{outcome="ABORT"},{missing=9},{absent=0}}) do
    startTime=startTime+1
    prepare()
    settle(1,opts)
    assert(accountWrites==18)
end
reset()
books={}
rejectAccount=true
prepare()
local rec=settle(1,{catalog=pair}).players[0].receipt
assert(rec.accountSubmitted==false and rec.progressSubmitted and rec.bookSubmitted and not accounts.A)
accounts.A="damaged"
prepare()
rec=settle(2,{catalog=pair}).players[0].receipt
assert(rec.accountStatus=="修行档已保护" and rec.progressSubmitted and accounts.A=="damaged" and accountWrites==1)
reset()
books.A="invalid"
prepare()
rec=settle(1,{catalog=one}).players[0].receipt
assert(rec.accountSubmitted and rec.bookStatus=="图鉴已保护")
startTime=0
prepare()
rec=settle(1).players[0].receipt
assert(not rec.accountSubmitted and rec.accountStatus:find("场次异常") and accountWrites==1)
reset()
test=false
prepare()
settle(1)
assert(not cultivation.view(0).available and accountWrites==0)
reset()
prepare()
archive.disqualify()
settle(1)
assert(accountWrites==0)
print("PASS JT1ACC: grouped rewards, 18 clears, reload, cap, duplicate run, invalid data, partial failure, no timestamp")

-- 四英雄主线奖励、独立保护、跨局读回、同一场次重试及代表构筑。
reset({[0]="A"},{A="10"})
heroStore,books={},{}
local function play(stage,branch,elapsed,deaths,opts)
    opts=opts or {}
    opts.hero,opts.branch,opts.elapsed,opts.deaths=opts.hero or "H0W0",branch,elapsed,deaths
    if not opts.retry then startTime=startTime+1 end
    prepare()
    settle(stage,opts)
    return archive.get_receipt(0)
end
local function history()
    prepare()
    return archive.hero_profile(0)
end
for _,opts in ipairs({{left=0},{outcome="WIPE"},{kills=8},{absent=0}}) do
    play(3,1,30,1,opts)
    assert(not next(heroStore))
end
local first=play(3,1,125.25,1,{catalog=pair,route=363,rare={"T_wing_burst"}})
assert(first.heroSubmitted and first.heroBookSubmitted and first.heroPoints==1)
assert(archive.hero_profile(0).points[1]==0)
local h=history()
assert(h.points[1]==1 and h[1][1].ticks==501 and h[1][1].first==2 and h[1][1].second==9)
assert(h[1][1].rare==1 and h[1][1].route==363 and h[1][1].bond==1)
assert(#heroStore.JT1HW==60 and #heroStore.JT1HERO==30)
assert(not JiuDou.platform.archive_codec.decode_hero(3,heroStore.JT1HW))
assert(not play(3,1,100,0,{retry=true}).heroSubmitted and history().points[1]==1)
play(3,1,99.5,3)
play(3,1,120,0)
play(2,1,40,0)
h=history()
assert(h[1][1].wins==4 and h[1][1].ticks==398 and h[1][1].deaths==0 and h[1][1].route==0)
assert(play(3,2,112,2).doubleMastery)
assert(not play(4,1,151,3).heroBookSubmitted)
h=history()
assert(h.points[1]==5 and h[1][1].stage==4 and h[1][1].deaths==3 and h[1][2].wins==1)
heroStore.JT1HN="broken"
local other=play(5,1,50,1,{hero="H0N0"})
assert(not other.heroSubmitted and other.heroBookSubmitted and heroStore.JT1HN=="broken")
rejectHero="JT1HERO"
other=play(5,2,200,0,{hero="H0B0"})
assert(other.heroSubmitted and other.heroBookSubmitted==false and history().points[3]==0)
rejectHero=nil
heroStore.JT1HERO="invalid"
other=play(4,2,200,0,{hero="H0E0"})
assert(other.heroSubmitted and not other.heroBookSubmitted and not history().points)
assert(heroStore.JT1HERO=="invalid" and history()[4][2].stage==4)
local dmg,life=heroesModule.bonus({1,2,3,4})
assert(dmg==40 and life==20)
dmg,life=heroesModule.bonus({5,5,5,5})
assert(dmg==100 and life==100)
print("PASS hero archives: hero records, stars, best runs, duplicates, isolated keys")
-- 活动提交后图鉴回执中断，跨周也能补记，且不得在图鉴回写时加第二次。
do
    reset()
    heroStore,books,eventRaw={},{}, ""
    prepare()
    local data=settle(1,{hero="H0W0",branch=1})
    rejectHero="JT1HERO"
    local settlement=JiuDou.platform.settlement
    local reward=assert(settlement.commit_event(data.runId,0))
    assert(reward.count==1 and reward.points==2 and reward.gain==1)
    assert(archive.get_receipt(0).eventBookSubmitted==false)
    assert(not settlement.commit_event(data.runId,0))
    assert(JiuDou.platform.archive_codec.decode_hero(1,heroStore.JT1HERO)[1]==1)
    rejectHero=nil
    startTime=startTime+7*86400
    prepare()
    assert(archive.hero_profile(0).points[1]==2 and archive.hero_profile(0).repair)
    data=settle(1,{hero="H0N0",branch=2})
    rejectEvent=true
    local saved=eventRaw
    assert(not settlement.commit_event(data.runId,0) and eventRaw==saved)
    assert(not archive.get_receipt(0).eventAccepted)
    rejectEvent=false
    startTime=startTime+1
    prepare()
    local savedBook=archive.hero_profile(0)
    assert(savedBook.points[1]==2 and savedBook.points[2]==1 and not savedBook.repair)
    data=settle(1,{hero="H0N0",branch=1})
    reward=assert(settlement.commit_event(data.runId,0))
    assert(reward.count==1 and reward.points==3 and reward.gain==1)
    -- 个人英雄以主线结算时的合法专精为准，公共战报在换场后即使被修改也不能改变奖励。
    startTime=startTime+1
    prepare()
    data=settle(1,{hero="H0N0",branch=2})
    data.players[0].heroCode="H0W0"
    data.players[0].receipt.heroIndex=1
    reward=assert(settlement.commit_event(data.runId,0))
    local targets=assert(codec.decode_event(eventRaw))
    assert(targets.hero==2 and targets.points==5 and reward.gain==1,"event target must use the frozen main hero")
    local mirror=assert(codec.decode_hero(1,heroStore.JT1HERO))
    assert(mirror[1]==2 and mirror[2]==5 and mirror[3]==0 and mirror[4]==0)
    -- 满星重打不转给其他英雄，不重复写英雄图鉴。更换专精仍是同一英雄。
    startTime=startTime+1
    prepare()
    data=settle(1,{hero="H0N0",branch=1})
    local full=heroStore.JT1HERO
    reward=assert(settlement.commit_event(data.runId,0))
    assert(reward.gain==0 and reward.count==3 and reward.tier==1 and heroStore.JT1HERO==full)
    local sameRun,previous=data.runId,eventRaw
    prepare()
    data=settle(1,{hero="H0N0",branch=1})
    assert(data.runId==sameRun and not settlement.commit_event(data.runId,0) and eventRaw==previous)
    startTime=startTime+1
    prepare()
    data=settle(1,{hero="H0N0",branch=0})
    assert(not settlement.commit_event(data.runId,0) and eventRaw==previous)
    heroStore,eventRaw=nil,nil
end
-- 用真实菜单驱动普通、困难两组按钮并验证房主权限。
local dialog = load_module("gameplay/runMode/dialog")
local current, actor, clicked, chosen
j.DialogCreate=function() current={buttons={}} return current end
j.DialogSetMessage=function(d,text) d.text=text end
j.DialogAddButton=function(d,label) d.buttons[#d.buttons+1]=label return label end
j.DialogDisplay=function(_,d,show) if show then current=d end end
j.DialogDestroy=function() end
j.DestroyTrigger=function() end
j.TriggerRegisterDialogEvent=function(t,d) d.trigger=t end
j.GetTriggerPlayer=function() return actor end
j.GetClickedButton=function() return clicked end
local function click(index,player)
    actor,clicked=player or 0,assert(current.buttons[index])
    current.trigger.fire()
end
for _,n in ipairs({0,9,10,19,20}) do
    reset(nil,{A=tostring(n)})
    local limit=prepare()
    dialog.show_root(function(choice) chosen=choice end)
    click(1,1)
    assert(current.buttons[1]=="PVE")
    click(1)
    assert(#current.buttons==(limit>10 and 3 or 2))
    click(limit>10 and 2 or 1)
    assert(#current.buttons==(limit-1)%10+2)
    click(#current.buttons-1)
    assert(cfg.stage(chosen)==limit and archive.select(limit))
    assert(archive.authorized(limit) and not archive.authorized(limit-1))
end
print("Archive OK: 20 sequential clears, menus, replay, accounts, invalid/missing data, sync, loss, team spectators, offline and production guard")
