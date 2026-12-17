-- 离线成就回归。使用真实结算、资格、编解码器和修行计算，模拟平台回执。
local function load_module(name)
    return dofile("Build/projects/JiuDou/scripts/globals/jiudou/" .. name .. ".lua")
end
J={Common={}}
load_module("core/00_namespace")
local catalog=load_module("gameplay/adventure/catalog")
local cultivation=load_module("gameplay/meta/cultivation")
local rules=load_module("gameplay/meta/achievements")
load_module("gameplay/meta/heroes")
load_module("gameplay/event/rules")
local schema=load_module("platform/archive_schema")
local codec=load_module("platform/archive_codec")
load_module("platform/eligibility")
local settlement=load_module("platform/settlement")

local sample=catalog.encode({[1]=true,[2]=true},{[1]=true})
local row={deaths=0,occupied=9,catalog=sample,powers={1,4,8}}
local all,added=rules.preview(0,20,5,row)
assert(all==4095-32 and #added==11 and not rules.has(all,6))
local stats,n,power=rules.bonus(all)
assert(n==11 and power==350 and not stats.damage_reduction_percent)
local same,none=rules.preview(all,20,100,row)
assert(same==all and #none==0)
local full=rules.dual(all)
assert(full==4095 and rules.dual(full)==4095)
local a,count,total=rules.bonus(full)
assert(total==400 and count==12)
local expected={attack=20,basic_attack_bonus_percent=2,skill_crit_damage_percent=5,skill_damage_percent=2,
    attack_speed_percent=3,damage_reduction_percent=1,basic_crit_percent=1,health_amplification_percent=2,
    health=200,moveSpeed=5,armor=5,basic_crit_damage_percent=5}
for stat,value in pairs(expected) do assert(a[stat]==value and rules.format(stat,value):find("+"..value,1,true)) end
local invalid=rules.preview(0,0,nil,{catalog="broken",bondCount=5,powers={1,1,8}})
assert(invalid==0)
assert(rules.preview(0,0,4,{deaths=1,occupied=2,powers={2,3}})==0)
assert(rules.preview(0,0,5,{deaths=1,occupied=3})==256+512)

local profiles,results,claimed,db,fail,writes={},{},false,{},{},{}
local fixture={}
function fixture.get_profile(id) return profiles[id] end
function fixture.claim_main(data)
    if claimed or not profiles[0] or profiles[0].runId~=data.runId then return false end
    claimed=true
    return true
end
JiuDou.publish("platform.archive",fixture)
JiuDou.publish("platform.kk_adapter",{write=function(id,key,value)
    assert(schema.can_write(key) and key:sub(1,3)=="JT1" and #value<=63)
    if key=="JT1ACH" then
        writes[id]=(writes[id] or 0)+1
        if fail[id] then return false end
        db[id]=assert(codec.decode_achievements(value))
    end
    return true
end})
local serial=0
local function begin(stage)
    serial=serial+1
    claimed,profiles,results,writes,fail=false,{},{},{},{}
    settlement.reset()
    local run=codec.run_id(1700000000+serial,171,"session")
    local data={stage=stage,category="PVE",outcome="WIN",runId=run,players=results,kills=9,killed={}}
    for i=1,9 do data.killed[i]=true end
    for id=0,1 do
        profiles[id]={mode="test",runId=run,started=true,playing=true,selected=stage,
            startTime=1700000000+serial,event={period=0,count=0},heroes={xp={0,0,0,0}},
            cleared=stage-1,achievements=db[id] or 0,account={wins=0,xp=0},canSaveAccount=true}
        results[id]={heroCode="H0W0",branch=1,deaths=1,occupied=0,catalog="",powers={}}
    end
    return data
end
local function commit(data)
    local preview=settlement.preview(data,0)
    assert(not writes[0] and settlement.commit_main(data) and not settlement.commit_main(data))
    assert(preview.eligible==results[0].receipt.eligible)
    return results[0].receipt
end

-- 同队不同个人状态。胜利当局即使读回前台回执，也不立即改变已投影的战力。
local data=begin(1)
results[0].deaths,results[0].catalog,results[0].powers=0,sample,{8,2,1}
results[0].occupied,results[1].occupied=3,3
local r=commit(data)
assert(r.achievementSubmitted and r.achievementAdded==5 and writes[0]==1)
assert(r.achievementGains.attack==20 and r.achievementGains.armor==5 and r.achievementGains.moveSpeed==5)
assert(r.achievementNames:find("初破九王") and r.achievementNames:find("全身而退"))
assert(db[0]==1+4+8+512+1024 and db[1]==1+512)
assert(cultivation.describe(profiles[0]).achievementCount==0)

-- 只有各自领取成功的同场组合才能点亮双王，奖项回调次序可以颠倒。
local run=data.runId
assert(not settlement.reward_accepted("event",run,0))
assert(not settlement.reward_accepted("seal",run,0))
assert(settlement.claim_seal(run,0) and settlement.reward_accepted("seal",run,0))
assert(not settlement.reward_accepted("seal",run,0))
assert(settlement.commit_event(run,1))
assert(not rules.has(db[0],6) and not rules.has(db[1],6))
assert(not settlement.commit_event("old",0))
assert(settlement.commit_event(run,0) and rules.has(db[0],6))
assert(not settlement.commit_event(run,0) and writes[0]==2)
assert(results[0].receipt.achievementAdded==6 and results[0].receipt.achievementGains.damage_reduction_percent==1)
assert(settlement.claim_seal(run,1) and settlement.reward_accepted("seal",run,1))
assert(rules.has(db[1],6) and rules.has(db[1],10))
local stale=run
data=begin(1)
profiles[0].cleared=1
assert(cultivation.describe(profiles[0]).achievementCount==6)
r=commit(data)
assert(r.achievementAdded==0 and not writes[0] and not settlement.commit_event(stale,0))

-- 旧账号只从最高关推导五个里程碑，不以关卡数猜胜场和构筑。
db={}
data=begin(1)
profiles[0].cleared,profiles[0].account,profiles[0].book=20,nil,"invalid"
r=commit(data)
assert(db[0]==1+2+16+64+128 and r.achievementAdded==5)
assert(not rules.has(db[0],9) and not rules.has(db[0],3))
data=begin(1)
profiles[0].cleared=20
profiles[0].account={wins=4,xp=240}
r=commit(data)
assert(r.achievementAdded==1 and r.achievementNames=="五战告捷")
data=begin(1)
profiles[0].achievements=nil
r=commit(data)
assert(not writes[0] and r.progressSubmitted and r.accountSubmitted and r.achievementStatus=="成就档保护")

-- 单键回执异常不得覆盖主线已提交的候选，下一场依实际读回重新计算。
db={}
data=begin(1)
fail[0]=true
r=commit(data)
assert(r.achievementSubmitted==false and r.achievementStatus=="成就未确认" and not db[0])
assert(settlement.claim_seal(data.runId,0) and settlement.reward_accepted("seal",data.runId,0))
assert(settlement.commit_event(data.runId,0) and writes[0]==1)
data=begin(1)
assert(commit(data).achievementSubmitted and db[0]==1)
db={}
data=begin(1)
r=commit(data)
assert(r.achievementSubmitted and r.achievementAdded==1)
fail[0]=true
assert(settlement.commit_event(data.runId,0))
assert(settlement.claim_seal(data.runId,0) and settlement.reward_accepted("seal",data.runId,0))
r=settlement.get_receipt(0)
assert(r.dualSubmitted==false and r.achievementSubmitted and r.achievementAdded==1 and db[0]==1)
for _,reason in ipairs({"left","missing","timeout","skip","disabled","offline","live","unstarted"}) do
    db={}
    data=begin(2)
    if reason=="left" then results[0].left=true
    elseif reason=="missing" then data.killed[8]=false
    elseif reason=="timeout" then data.outcome="TIMEOUT"
    elseif reason=="skip" then profiles[0].cleared=0
    elseif reason=="disabled" then profiles[0].disabled=true
    elseif reason=="unstarted" then profiles[0].started=false
    else profiles[0].mode=reason end
    commit(data)
    assert(not writes[0] and not db[0],reason)
end
print("PASS achievements: twelve goals, reward ownership, migration, replay, protected records")
