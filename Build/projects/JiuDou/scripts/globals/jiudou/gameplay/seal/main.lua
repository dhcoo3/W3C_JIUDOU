--- 战斗只访问已投影的数值。准备与整备的操作只改变下一场的存档。
local M = {}
local j,core = J.Common,JiuDou.core
local store = JiuDou.module("platform.seal_store")
local archive = JiuDou.module("platform.archive")
local codec = JiuDou.module("platform.archive_codec")
local rules = JiuDou.module("gameplay.seal.rules")
local cultivation = JiuDou.module("gameplay.meta.cultivation")
local prefix = "JD_Bonus6"
local eventRules = JiuDou.module("gameplay.event.rules")
local players, units, game = {}, {}, nil

local function playing(id)
    local p = j.Player(id)
    return j.GetPlayerSlotState(p)==j.PLAYER_SLOT_STATE_PLAYING and j.GetPlayerController(p)==j.MAP_CONTROL_USER
end

local function preset_for(code,branch)
    for i,h in ipairs(JiuDou.gameplay.meta.heroes.list) do
        if h.code==code and (branch==1 or branch==2) then return (i-1)*2+branch end
    end
end

function M.hint(id,code,b)
    local p, index = players[id], preset_for(code,b)
    if not p or not p.record or not index then return "" end
    local s = p.record.s
    local stats = rules.stats(s,index)
    local n = 0
    for i=1,3 do if s.presets[index][i]>0 then n=n+1 end end
    return n==0 and "" or "  "..(rules.sets[stats.pair] or "战印")..n.."件"
end

function M.select(id,hero,code,branch)
    local p, index = players[id],preset_for(code,branch)
    if not p or p.unit~=hero or not index or not game or game.phase~="main" or p.chosen then return end
    p.preset,p.chosen = index,true
    if not p.s then return end
    local stats = rules.stats(p.s,index)
    local base = cultivation.view(id)
    if stats.life>0 and not JiuDou.gameplay.hero.stats.set_permanent(hero,base.totalDamageBp,base.totalLifeBp+stats.life) then
        print("JD_SEAL projection failed player="..id)
        return
    end
    p.stats=stats
end

-- 恢复只放大一次，统计时排除溢出部分。生命、法力的场间回满不经此入口。
function M.restore(unit,amount,kind,missing)
    local p=units[unit]
    if not p or not p.stats or amount<=0 or missing<=0 then return amount end
    local bp=p.stats[kind] or 0
    local extra=math.min(math.max(0,missing-amount),amount*bp/10000)
    p.combat[kind]=p.combat[kind]+extra
    return amount+extra
end

function M.active_set(id)
    local p=players[id]
    if not p or not p.stats then return 0 end
    return p.stats.pair+(p.stats.variant and 3 or 0)
end

function M.damage(owner,source,target)
    local p=units[owner]
    if not p or not p.stats then return 0,0 end
    local bp,_,set=rules.damage(p.stats,source,target)
    return bp,set
end

function M.record(owner,source,target,actual,base,set)
    local p=units[owner]
    if not p or actual<=0 then return end
    local c=p.combat
    if target=="boss" then c[source]=c[source]+actual end
    if set>0 then
        c.hits=c.hits+1
        c.extra=c.extra+math.min(actual,math.floor(base*set/10000+0.5))
    end
end

local function persist(p)
    if p.locked or not p.record or p.s.rev==p.record.s.rev then return end
    local saved=store.save(p.id,p.record,p.s)
    if saved then
        p.record,p.status=saved,"已提交"
    else
        p.locked,p.status,p.message=true,"待核实","存档回执异常，本局停止操作"
    end
    if p.row then p.row.sealStatus=p.status end
end

function M.theme() return game and game.current and game.current.theme or 1 end
function M.theme_name() return game and game.current and game.current.name or "巡界" end

function M.begin(data)
    if not game or game.phase~="main" or data.outcome~="WIN" or data.category~="PVE"
        or data.kills~=9 or not data.runId or data.runId~=game.run then return false end
    local stamp=codec.hero_stamp(data.runId)
    if not stamp then return false end
    local any,hasSeal,hasEvent=false,false,false
    for id=0,11 do
        local p,row=players[id],data.players[id]
        if p and row then
            local receipt=archive.get_receipt(id)
            p.row=row
            -- 名单仅取同步读档和个人主线资格，不让某一端的写入回执影响队伍开战人数。
            local qualified=receipt and receipt.eligible and receipt.mode=="test" and receipt.runId==game.run
                and playing(id) and not row.left and p.chosen and p.preset==preset_for(row.heroCode,row.branch)
            p.sealEligible=qualified and p.s~=nil and p.s.stamp~=stamp or false
            p.eventEligible=qualified and p.periodState~=nil and game.current.enabled
                and p.periodState.stamp~=stamp or false
            p.eligible=p.sealEligible or p.eventEligible
            local denied=receipt and not receipt.eligible and receipt.reason or "未取得挑战资格"
            p.reason=not qualified and denied or not p.s and "战印档不可用"
                or p.s.stamp==stamp and "本场已领取" or "可参加战印挑战"
            if receipt and receipt.heroBookSubmitted then p.event.points=receipt.heroPoints or p.event.points end
            if not qualified then p.event.reason=denied
            elseif p.eventEligible then p.event.reason="可参加巡界挑战"
            elseif p.periodState and p.periodState.stamp==stamp then p.event.reason="本场已领取" end
            hasSeal,hasEvent=hasSeal or p.sealEligible,hasEvent or p.eventEligible
            row.eventReason,row.eventStatus,row.eventCount=p.event.reason,p.event.status,p.event.count
            if p.eligible then
                p.combatAtClear=store.copy(p.combat)
                any=true
            end
        end
    end
    game.bothOpen=hasSeal and hasEvent
    if any then game.stamp,game.stage,game.phase,game.seconds=stamp,data.stage,"prepare",15 end
    return any
end

local function willing(p,kind)
    if not p or not p.eligible or not playing(p.id) then return false end
    if kind=="event" then return p.eventEligible and not p.eventResolved and not p.skipEvent end
    return p.sealEligible and not p.resolved and not p.skip
end

-- 尚未腾位也保留准备时间。只有全员主动放弃或离场才提前结束。
function M.any_willing()
    for _,p in pairs(players) do
        if willing(p,"seal") or willing(p,"event") then return true end
    end
    return false
end

function M.participates(id,kind)
    local p=players[id]
    if not willing(p,kind) then return false end
    if kind=="event" then return true end
    local ok,reason=rules.can_reward(p.s)
    if not ok then p.reason=reason end
    return ok
end

local function votes()
    local left,right=0,0
    for _,p in pairs(players) do
        if p.vote=="seal" and willing(p,"seal") and rules.can_reward(p.s) then left=left+1
        elseif p.vote=="event" and willing(p,"event") then right=right+1 end
    end
    return left,right
end

function M.first()
    local left,right=votes()
    return right>left and "event" or "seal"
end

function M.phase(name,seconds,kind)
    if not game then return end
    if name=="fight" and (game.phase=="prepare" or game.phase=="switch") then
        game.active=kind or "seal"
        for id=0,11 do
            local p=players[id]
            if p then p.entered=M.participates(id,game.active) end
        end
    end
    game.phase,game.seconds,game.kind=name,math.ceil(seconds),kind or (name=="fight" and game.active or nil)
end

local function personal_seed(id,s)
    local seed=game.seed%2147483647
    local text=game.run.."/seal/"..id.."/"..s.wins
    for i=1,#text do seed=(seed*131.0+text:byte(i))%2147483647 end
    return math.floor(seed)
end

local function finish_event(p,won,reason)
    if p.eventResolved or not p.eventEligible then return end
    p.eventResolved=true
    if not playing(p.id) then return end
    local v=p.event
    v.reason=p.skipEvent and "已跳过巡界" or reason or "未获得活动奖励"
    if won and game.phase=="fight" and game.active=="event" and p.entered and not p.skipEvent then
        local result,why=JiuDou.platform.settlement.commit_event(game.run,p.id)
        if result then
            v.awarded,v.count,v.points,v.pointGain=true,result.count,result.points,result.gain
            v.reason,v.status="已击败巡界星君",result.status
            v.bookPending=p.row.receipt and p.row.receipt.eventBookSubmitted==false or false
            if result.tier then v.unlock=({v.title,v.badge,v.aura})[result.tier] end
        else
            v.status,v.reason="未确认",why or "活动存档待核实"
        end
    end
    local row=p.row
    row.eventReason,row.eventStatus,row.eventUnlock=v.reason,v.status,v.unlock
    row.eventCount,row.eventGain,row.eventAwarded=v.count,v.pointGain,v.awarded
    print("JD_EVENT player="..p.id.." period="..v.period.." reason="..v.reason.." status="..v.status)
end

function M.finish(id,won,reason,kind)
    local p=players[id]
    if not game or not p or not p.eligible or
        (game.phase~="fight" and game.phase~="prepare" and game.phase~="switch") then return end
    kind=kind or game.active or "seal"
    if won and (game.phase~="fight" or kind~=game.active) then return end
    if kind=="event" then return finish_event(p,won,reason) end
    if kind~="seal" or not p.sealEligible or p.resolved then return end
    p.resolved=true
    if not playing(id) then return end
    p.reason=p.skip and "已跳过挑战" or reason or "未获得战印"
    if won and game.phase=="fight" and p.entered and not p.skip and p.s.stamp~=game.stamp then
        local accepted,why=JiuDou.platform.settlement.claim_seal(game.run,id)
        if not accepted then
            p.reason,p.row.sealReason=why,why
            return
        end
        local nextState=store.copy(p.s)
        local items,err=rules.reward(nextState,game.stage,personal_seed(id,p.s),p.preset)
        if items then
            p.focusUsed=p.s.focus
            p.lootNew={p.s.counts[items[1].t]==0,p.s.counts[items[2].t]==0}
            nextState.rev,nextState.stamp=p.s.rev+1,game.stamp
            p.loot,p.lootState,p.lootSand=items,store.copy(nextState),rules.sand[rules.band(game.stage)]
            p.s,p.reason=nextState,"铸印尊者已击败"
            p.row.sealLoot=rules.tiers[items[1].q].."、"..rules.tiers[items[2].q]
        else
            p.reason=err
        end
    end
    p.row.sealReason=p.reason
    persist(p)
    -- 必须有本场新掉落且版本头已受理，挑战资格不能替代本人奖励。
    if p.loot and not p.locked and p.record.s.stamp==game.stamp then
        JiuDou.platform.settlement.reward_accepted("seal",game.run,id)
    end
    print("JD_SEAL result player="..id.." reason="..p.reason.." status="..p.status)
end

function M.all_done()
    for id,p in pairs(players) do
        if p.eligible and not p.done and playing(id) then return false end
    end
    return true
end

function M.view(id)
    local p=players[id]
    if not p or not game then return {phase="result",stage=1,seconds=0,preset=1,locked=true,
        status="未参战",eligible=false,reason="未参战",event={enabled=false,name="巡界",activeCount=0,reason="未参战",status="未参战"},combat={hits=0,extra=0}} end
    local left,right=votes()
    local details={}
    for key,value in pairs(p.event) do details[key]=value end
    local kk=JiuDou.platform.kk
    if kk and kk.benefits then details.tickets,details.monthly=kk.benefits(id) end
    return {event=details,bothOpen=game.bothOpen,kind=game.kind,vote=p.vote,sealVotes=left,eventVotes=right,
        sealEligible=p.sealEligible,eventEligible=p.eventEligible,skipEvent=p.skipEvent,
        s=p.s,phase=game.phase,seconds=game.seconds,stage=game.stage,preset=p.preset,
        eligible=p.eligible,reason=p.reason,status=p.status,locked=p.locked,skip=p.skip,done=p.done,
        loot=p.loot,lootState=p.lootState,focusUsed=p.focusUsed or 0,lootNew=p.lootNew,lootSand=p.lootSand,message=p.message,combat=p.combatAtClear or p.combat}
end

-- 发送端不传玩家编号。旧阶段、旧版本及重复包无法更改当前状态。
local function receive(id,text)
    local p=players[id]
    if not game or not p or not p.eligible or p.done or not playing(id)
        or type(text)~="string" or #text>100 then return end
    local run,phase,op,x,y,index,rev=text:match("^([%x%-]+)|(%a+)|([a-zA-Z]+)|(%d+)|(%d+)|([1-8])|(%d+)$")
    if game.run~=run or game.phase~=phase then return end
    if phase=="manage" and op=="done" then p.done=true return end
    if phase~="prepare" and phase~="switch" and phase~="manage" then return end
    x,y,index=tonumber(x),tonumber(y),tonumber(index)
    if phase=="prepare" or phase=="switch" then
        if op=="vote" and phase=="prepare" then
            local kind=x==1 and "seal" or x==2 and "event"
            if kind and willing(p,kind) then p.vote=kind end
            return
        end
        if op=="skip" or op=="skipEvent" or op=="leave" then
            if (phase=="prepare" or game.kind=="seal") and op~="skipEvent" and willing(p,"seal") then
                p.skip,p.reason=true,"已跳过战印"
                if p.vote=="seal" then p.vote=nil end
            end
            if (phase=="prepare" or game.kind=="event") and op~="skip" and willing(p,"event") then
                p.skipEvent,p.event.reason=true,"已跳过巡界"
                if p.vote=="event" then p.vote=nil end
            end
            return
        end
    end
    if phase=="switch" or not p.sealEligible or not p.s or p.locked or tonumber(rev)~=p.s.rev then return end
    if phase=="prepare" then
        local cleanup=#p.s.bag>36 and (op=="batch" or op=="salvage" or op=="unlock" or op=="off")
        if not cleanup and not (op=="prefer" and p.s.wins==0) and not (op=="focus" and x==0) then return end
    end
    local draft=store.copy(p.s)
    local ok,reason=rules.action(draft,index,op,x,y,p.loot)
    if not ok then p.message=reason return end
    draft.rev=p.s.rev+1
    p.s,p.message=draft,"已调整，下局生效"
    if phase=="manage" then persist(p) else p.status="待提交" end
end

function M.send(op,x,y,preset,rev)
    local id=j.GetPlayerId(j.GetLocalPlayer())
    local p=players[id]
    if not game or not p or not game.ready then return false end
    return JiuDou.platform.sync.send_sync_data(prefix,table.concat({game.run,game.phase,op,x or 0,y or 0,
        preset or p.preset,rev or (p.s and p.s.rev) or 0},"|"))
end

local function init_event(p,scope)
    local api=JiuDou.gameplay.event
    local profile=api and api.rules and archive.get_profile(p.id)
    local current=profile and eventRules.current(profile.startTime) or nil
    if current then game.current=current end
    local state=current and eventRules.state(profile.event,current) or nil
    local points=profile and profile.heroes and profile.heroes.points
    local name=current and current.name or "巡界"
    local count=state and state.count
    local active=current and current.enabled and count or 0
    local index=math.ceil(p.preset/2)
    local v={name=name,theme=current and current.theme or 1,period=current and current.period or 0,
        starts=current and current.starts,ends=current and current.ends,enabled=current and current.enabled or false,
        count=count,activeCount=active,points=points and points[index],pointGain=0,awarded=false,
        title=name.."巡使",badge=name.."星徽",aura=name.."星环",
        status=state and "已读回" or "未读回",reason="主线合格通关后可挑战"}
    if not current or not current.enabled then v.reason="本局活动未开启"
    elseif not state then v.reason="活动档保护"
    elseif not points then v.reason="英雄图鉴未读取" end
    p.event,p.periodState=v,points and state or nil
    p.skipEvent,p.eventEligible,p.sealEligible=false,false,false
    if api and api.appearance then api.appearance.attach(scope,p.unit,v) end
end

function M.start(heroes,seed)
    local scope=core.lifecycle.acquire("seal.main",function() players,units,game={},{},nil end)
    if not scope then return end
    local data=JiuDou.gameplay.runMode.match.summary()
    game={run=data.runId,stage=data.stage,seed=seed or 0,phase="main",seconds=0}
    for _,h in ipairs(heroes) do
        local id=h.playerId
        local record=archive.seal_record and archive.seal_record(id)
        local p={id=id,unit=h.unit,record=record,s=record and store.copy(record.s),
            preset=preset_for(h.hero and h.hero.rawcode or h.rawcode,1) or 1,eligible=false,
            status=record and "已读回" or "未读回",reason=record and "主线通关后开放" or "本局战印只读",
            locked=not record,skip=false,done=false,message="",
            combat={hits=0,extra=0,basic=0,skill=0,summon=0,equipment=0,heal=0,mana=0}}
        players[id],units[h.unit]=p,p
        init_event(p,scope)
    end
    local sync=JiuDou.platform.sync
    if game.run and sync and sync.is_available() then
        local trigger=core.resource.trigger(scope,j.CreateTrigger())
        j.TriggerAddAction(trigger,function()
            local sender=sync.get_sync_player()
            if sender~=nil then receive(j.GetPlayerId(sender),sync.get_sync_data()) end
        end)
        game.ready=sync.register_sync_data(trigger,prefix,false)
    end
    local token=core.events.on("combat.heal",function(info)
        if game and game.phase=="fight" and info.source and info.amount>0 then
            local source=units[info.source]
            local id=source and source.id or j.GetPlayerId(j.GetOwningPlayer(info.source))
            JiuDou.gameplay.seal.boss.heal(id,info.target,info.amount)
        end
    end)
    scope:own(function() core.events.off(token) end)
    local panel=JiuDou.gameplay.seal.panel
    if panel then
        local ok,err=pcall(panel.start)
        if not ok then print("JD_SEAL panel "..tostring(err)) end
    end
end

JiuDou.publish("gameplay.seal.main",M)
return M
