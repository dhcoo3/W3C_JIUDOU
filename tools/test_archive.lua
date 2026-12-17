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
local heroStore, rejectHero, eventRaw, rejectEvent, perPlayer
local books,equipment,changes,eqChanges,rejectItems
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
            assert(key=="JT1HERO")
            if perPlayer then return perPlayer[i] or "" end
            if heroStore then return heroStore[key] or "" end
            return nil
        end
        if code==5 and key=="JT1ACH" then return nil end
        if code==5 and key=="JT1ACC" then return accounts[active[i]] or "" end
        if code==5 and key=="JT1RXP" then return books[active[i]] or "" end
        if code==5 and key=="JT1EQP" then return equipment[active[i]] or "" end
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
            assert(code==4 and test and key=="JT1HERO" and not ai[i])
            if perPlayer then perPlayer[i]=value return true end
            assert(heroStore and i==0)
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
        if key=="JT1RXP" then
            assert(code==4 and test and not failures[i] and not ai[i])
            changes=changes+1
            if rejectItems==key then return false end
            if accepted then books[active[i]]=value end
            return accepted
        end
        if key=="JT1EQP" then
            assert(code==4 and test and not failures[i] and not ai[i])
            eqChanges=eqChanges+1
            if rejectItems==key then return false end
            if accepted then equipment[active[i]]=value end
            return accepted
        end
        assert(code==4 and key=="JT1PVE" and not failures[i] and not ai[i])
        writes[#writes+1]={id=active[i],stage=value}
        if accepted then db[active[i]]=value end
        return accepted
    end,
}
load_module("gameplay/adventure/catalog")
load_module("gameplay/meta/items")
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
    books,equipment,changes,eqChanges,rejectItems={},{},0,0,nil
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
        data.players[i]={left=opts.left==i,deaths=opts.deaths or 3,heroCode=opts.roster and opts.roster[i] or opts.hero,branch=opts.branch,
            equipmentSeen=opts.gearBySeat and opts.gearBySeat[i] or opts.equipment or {},
            relicSeen=opts.relicBySeat and opts.relicBySeat[i] or opts.relic or {},bossCount=opts.count or 0}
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
local one,pair={[1]=true},{[1]=true,[2]=true}
-- 同队的首通、跳关、重打、离开和未入局资格互不影响。贡献仅作观察。
reset({[0]="A","B","C","D","E"},{A="3",B="1",C="8",D="3",E="3"})
prepare()
local group=settle(4,{relic=pair,equipment=one,left=3,absent=4})
assert(#writes==1 and db.A=="4" and books.A and books.C and changes==2)
assert(equipment.A and equipment.C and eqChanges==2)
assert(not books.B and not books.D and not books.E)
assert(accountWrites==2 and accounts.A and accounts.C and not accounts.B and not accounts.D and not accounts.E)
local r=archive.get_receipt(0)
assert(r.reason=="合格首通" and r.before==3 and r.after==4 and r.bossCount==0 and r.eligible)
assert(r.relicGain==2 and r.equipmentGain==1 and r.relicSubmitted and r.progressSubmitted)
assert(archive.get_profile(0).cleared==3 and archive.get_profile(0).relic.xp[1]==0)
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
settle(1,{relic=one,equipment=one})
assert(#writes==2 and changes==1 and books.A and not books.B)
assert(archive.get_receipt(1).relicStatus=="遗物档已保护" and eqChanges==2)
-- 同一玩家的进度提交异常，图鉴仍单独提交且不重复写。
reset()
books,changes={},0
prepare()
local original=api.RequestExtraBooleanData
api.RequestExtraBooleanData=function(code,id,key,...)
    if code==4 and key=="JT1PVE" then error("cloud") end
    return original(code,id,key,...)
end
settle(1,{relic=pair})
assert(archive.get_receipt(0).progressSubmitted==false and archive.get_receipt(0).relicSubmitted)
assert(not db.A and books.A and changes==1)
api.RequestExtraBooleanData=original
reset({[0]="A","B"},{A="1",B="1"})
books,changes={},0
for _,reason in ipairs({"WIPE","TIMEOUT","ABORT"}) do
    prepare()
    settle(1,{outcome=reason,relic=one,equipment=pair})
end
assert(changes==0 and eqChanges==0)
prepare()
settle(1,{left=1,relic=one})
assert(changes==1 and not books.B and #writes==0)
prepare()
settle(1,{left=1,relic=pair})
assert(changes==1 and archive.get_receipt(0).relicStatus=="遗物本场已记录")
startTime=startTime+1
prepare()
assert(archive.get_profile(0).relic.xp[1]==1 and archive.get_profile(0).relic.xp[2]==0)
settle(1,{left=1,relic=pair})
assert(archive.get_receipt(0).relicUpgrades==1)
startTime=startTime+1
prepare()
assert(archive.get_profile(0).relic.xp[1]==2 and archive.get_profile(0).relic.xp[2]==1)
settle(1,{left=1,relic=pair})
assert(changes==3)
books.A="invalid"
prepare()
assert(not archive.get_profile(0).relic)
settle(1,{relic=pair,left=1,equipment=pair})
assert(eqChanges==1)
assert(books.A=="invalid" and changes==3)
books.A=nil
prepare()
archive.disqualify()
settle(1,{relic=pair})
assert(changes==3)
reset()
rejectItems="JT1EQP"
prepare()
local pending=settle(1,{relic=one,equipment=pair}).players[0].receipt
assert(pending.relicSubmitted and pending.equipmentStatus:find("未确认") and books.A and not equipment.A)
reset({[0]="A","B"})
eventRaw=""
prepare()
local duo=settle(1,{gearBySeat={[0]=pair,[1]={[35]=true}},relicBySeat={[0]=one,[1]={[36]=true}}})
assert(JiuDou.platform.settlement.commit_event(duo.runId,0))
assert(eqChanges==2 and changes==2)
eventRaw=nil
prepare()
local firstSeat,secondSeat=archive.get_profile(0),archive.get_profile(1)
assert(firstSeat.equipment.xp[1]==1 and firstSeat.equipment.xp[35]==0 and firstSeat.relic.xp[36]==0)
assert(secondSeat.equipment.xp[35]==1 and secondSeat.equipment.xp[1]==0 and secondSeat.relic.xp[36]==1)
assert(firstSeat.relic.xp[1]==1 and secondSeat.relic.xp[1]==0)
reset()
local allGear,allRelics={},{}
for i=1,36 do
    if i<36 then allGear[i]=true end
    allRelics[i]=true
end
for n=1,101 do
    startTime=startTime+1
    prepare()
    local before=JiuDou.gameplay.meta.cultivation.view(0)
    assert(before.collectionPower==71*math.floor((n-1)/2))
    local info=settle(1,{relic=allRelics,equipment=allGear}).players[0].receipt
    if n<=100 then
        assert(info.equipmentGain==35 and info.relicGain==36)
        assert(info.equipmentUpgrades==(n%2==0 and 35 or 0) and info.relicUpgrades==(n%2==0 and 36 or 0))
    else
        assert(not info.relicSubmitted and not info.equipmentSubmitted and eqChanges==100 and changes==100)
        local s=before.collectionStats
        assert(s.attack==1650 and s.health==1750 and s.strength==50 and s.agility==50 and s.intelligence==50)
    end
end
print("PASS item mastery: independent records, protected reads, replay, 100 clears, 3550 power, cap")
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
    local data=settle(1,{relic=pair})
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
local rec=settle(1,{relic=pair}).players[0].receipt
assert(rec.accountSubmitted==false and rec.progressSubmitted and rec.relicSubmitted and not accounts.A)
accounts.A="damaged"
prepare()
rec=settle(2,{relic=pair}).players[0].receipt
assert(rec.accountStatus=="修行档已保护" and rec.progressSubmitted and accounts.A=="damaged" and accountWrites==1)
reset()
books.A="invalid"
prepare()
rec=settle(1,{relic=one}).players[0].receipt
assert(rec.accountSubmitted and rec.relicStatus=="遗物档已保护")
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
local first=play(3,1,125.25,1,{relic=pair})
assert(first.heroBookSubmitted and first.heroGain==10 and first.heroXP==10)
assert(archive.hero_profile(0).xp[1]==0 and history().xp[1]==10)
assert(#heroStore.JT1HERO==34 and not codec.decode_hero(2,heroStore.JT1HERO))
assert(not play(3,1,100,0,{retry=true}).heroBookSubmitted and history().xp[1]==10)
for n=2,100 do
    local got=play(3,n%2+1,100,1)
    assert(got.heroXP==n*10 and got.heroLevel==math.floor(n/10))
    if n%10==0 then assert(got.heroBookStatus:find("升至 Lv."..math.floor(n/10),1,true)) end
    local level,progress,left=heroesModule.progress(got.heroXP)
    assert(level==math.floor(n/10) and progress==(n==100 and 100 or n*10%100))
    if n==33 then assert(left==7 and level==3 and progress==30) end
    if n==100 then assert(left==0) end
end
local cap=heroStore.JT1HERO
assert(not play(4,1,151,3).heroBookSubmitted and heroStore.JT1HERO==cap)
assert(heroesModule.hint(0,"H0W0"):find("已满级"))
assert(play(4,2,120,0,{hero="H0N0"}).heroXP==10)
assert(history().xp[2]==10 and history().xp[1]==1000)
assert(not codec.encode_hero(1,{0,0,0,1001,stamp=history().xp.stamp}))
assert(not codec.decode_hero(1,cap:sub(1,-2).."!"))
heroesModule.list[5]={code="QA"}
assert(codec.decode_hero(1,cap)[5]==0)
heroesModule.list[5]=nil
local settlement=JiuDou.platform.settlement
eventRaw=""
rejectHero="JT1HERO"
local failed=play(4,2,120,0,{hero="H0B0"})
assert(failed.heroBookSubmitted==false and failed.heroBookStatus:find("未确认"))
assert(settlement.commit_event(failed.runId,0).count==1 and not settlement.commit_event(failed.runId,0))
assert(history().xp[3]==0)
rejectHero=nil
heroStore.JT1HERO="invalid"
local bad=play(4,2,120,0,{hero="H0E0"})
assert(not bad.heroBookSubmitted and not history().xp and heroStore.JT1HERO=="invalid")
-- 独立构造 v1 已签校验旧包，巡界已记目标但图鉴尚未镜像。
local tag=codec.hero_stamp(codec.run_id(startTime,9,"old"))
local body="11"..tag.."1025"
local a,b=1,0
for k=1,#body do a=(a+body:byte(k))%65521 b=(b+a)%65521 end
heroStore.JT1HERO=body..string.format("%04x%04x",b,a)
eventRaw="broken"
local oldBook=heroStore.JT1HERO
assert(not play(4,1,120,0).heroBookSubmitted and heroStore.JT1HERO==oldBook)
local period=JiuDou.gameplay.event.rules.current(startTime).period
eventRaw=codec.encode_event({period=period,count=2,hero=1,points=3,stamp=tag})
startTime=startTime+7*86400
assert(history().xp[1]==30 and history().xp[4]==50)
local rec2=play(4,2,120,0,{hero="H0N0"})
local saved=heroStore.JT1HERO
assert(saved:sub(1,2)=="21" and rec2.heroXP==10)
assert(settlement.commit_event(rec2.runId,0).count==1 and saved==heroStore.JT1HERO)
assert(history().xp[1]==30 and history().xp[2]==10 and history().xp[3]==20)
eventRaw=codec.encode_event({period=period,count=3,hero=1,points=5,stamp=tag})
assert(history().xp[1]==30)
rejectEvent=true
local nextRun=play(4,1,120,1,{hero="H0N0"})
assert(not settlement.commit_event(nextRun.runId,0) and not archive.get_receipt(0).eventAccepted)
rejectEvent=false
assert(history().xp[2]==20)
heroStore,eventRaw=nil,nil
reset({[0]="A",[1]="B"},{A="3",B="3"})
perPlayer={}
prepare()
settle(3,{roster={[0]="H0B0",[1]="H0E0"}})
assert(codec.decode_hero(1,perPlayer[0])[3]==10 and codec.decode_hero(1,perPlayer[0])[4]==0)
assert(codec.decode_hero(1,perPlayer[1])[4]==10 and codec.decode_hero(1,perPlayer[1])[3]==0)
perPlayer=nil
print("PASS mastery: 100 clears, replay, roster isolation, branch switch, cap, v1 recovery and independent event")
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
