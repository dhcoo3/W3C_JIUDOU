-- 仅在 tools/build_opening_test.lua 创建的单人测试副本中运行。
-- 固定出生坐标。原生学习、施法、走位、购买，正常局保留升级卡片原有超时。
-- 读预警朝向决定闪避。普通 1、正常时钟，不传送、不给物品、不改伤害和生命。
local j,core,api,log=J.Common,JiuDou.core,JiuDou.gameplay,JDTestLog
local hero,token,now,finished,failures=nil,nil,0,false,0
-- 正常局两分支采用相同开局路线，以免首个祝福与进化分支绑定。
local block=QATrial and 1 or QABranch
local route=block==1 and "thunder" or "ice"
local skillPrefix="A0"..QAHero:sub(3,3)
local learned,spells,procs,sales=0,0,0,0
local pendingItem,boxes=nil,0
local capture,evade,firstBoss,fxSeen=nil,nil,nil,{}
-- 沿用与目标栏相同的公开标记，守护者获得共享视野后优先攻击。
local panel=api.domain.panel
local originalStart=panel.start
local domain
panel.start=function(state,request)
    domain=state
    return originalStart(state,request)
end
local function check(ok,msg)
    if not ok then failures=failures+1 end
    log((ok and "PASS " or "FAIL ")..msg)
end
local function id(code)
    local a,b,c,d=code:byte(1,4)
    return ((a*256+b)*256+c)*256+d
end
local function alive(u) return u and j.GetWidgetLife(u)>0.405 end
local function pos(u) return j.GetUnitX(u),j.GetUnitY(u) end
local function d2(x,y) return (x-j.GetUnitX(hero))^2+(y-j.GetUnitY(hero))^2 end
local function gold() return j.GetPlayerState(j.Player(0),j.PLAYER_STATE_RESOURCE_GOLD) end
local function observe(event,owner,fn)
    local t=j.CreateTrigger()
    j.TriggerRegisterPlayerUnitEvent(t,j.Player(owner),event,nil)
    j.TriggerAddAction(t,fn)
end
-- 只读正常时钟。自开局至首次活动、阵亡等候与末次活动至结算都计入最长空窗。
local clock,lastAction,idleStart,idleTicks=0,0,0,0
local activity={hit=0,pickup=0,area=0,move=0}
local function note_gap()
    local ticks=clock-lastAction
    if ticks>idleTicks then idleStart,idleTicks=lastAction,ticks end
end
local function acted(kind)
    note_gap()
    lastAction=clock
    activity[kind]=activity[kind]+1
end
if QATrial then
    local x0,y0,occupied=nil,nil,0
    core.events.on("pve.tick",function(c) clock=c.tick end,1001)
    core.events.on("combat.damage",function(info)
        if not hero or not info.source or j.GetOwningPlayer(info.source)~=j.Player(0)
            or j.GetOwningPlayer(info.target)~=j.Player(12) then return end
        local life=info.availableLife or j.GetWidgetLife(info.target)
        local outer=info.parent
        while outer do
            if outer.target==info.target then life=life-outer.amount end
            outer=outer.parent
        end
        if info.amount>0 and life>0 then acted("hit") end
    end,95)
    observe(j.EVENT_PLAYER_UNIT_PICKUP_ITEM,0,function()
        if hero and j.GetManipulatingUnit()==hero then acted("pickup") end
    end)
    core.events.on("pve.hero_death",function() x0,y0=nil,nil end)
    core.events.on("hero.revived",function() x0,y0=nil,nil end)
    core.events.on("pve.tick",function()
        if not hero or not alive(hero) then x0,y0=nil,nil return end
        local count=api.domain.main.result(0).count
        if count>occupied then occupied=count acted("area") end
        local x,y=pos(hero)
        if not x0 then
            x0,y0=x,y
        elseif (x-x0)^2+(y-y0)^2>=192^2 then
            -- 以最近一次达标位置为基准，不累加原地转身、抖动或复活换区。
            x0,y0=x,y
            acted("move")
        end
    end,-40)
end
api.runMode.dialog.show_root=function(cb) cb({category="PVE",name="普通模式",modeId=1,level=1}) end
core.events.on("game.running",function(data)
    hero=data.hero_results[1].unit
    token=core.lifecycle.get_id().."/"..data.monster_seed
    check(data.hero_results[1].hero.rawcode==QAHero and data.monster_seed==(QATrial or 328732123),"seed "..token.." "..route)
    if QATrial then
        log("JD_TRIAL v=1 hero="..QAHero.." branch="..QABranch.." seed="..data.monster_seed
            .." interval="..api.monster.config.SETTINGS.schedulerIntervalSeconds.." route="..route)
    end
    local field=api.adventure.field
    local old,hold=field.effect,field.hold
    field.effect=function(model,x,y)
        if model==field.fx.thunderHit or model==field.fx.frostHit then
            if capture and model==(block==1 and field.fx.thunderHit or field.fx.frostHit) then procs=procs+1 end
            if not fxSeen[model] or procs==1 then log("FX "..now.." "..model) end
            fxSeen[model]=true
        end
        return old(model,x,y)
    end
    field.hold=function(model,x,y,seconds,angle)
        if angle and not evade then
            evade={x=j.GetUnitX(hero)-420*math.sin(math.rad(angle)),y=j.GetUnitY(hero)+420*math.cos(math.rad(angle)),untilTime=now+1.5}
            log("WARN "..now.." "..angle)
        end
        return hold(model,x,y,seconds,angle)
    end
    observe(j.EVENT_PLAYER_UNIT_SPELL_EFFECT,0,function()
        if j.GetTriggerUnit()==hero and j.GetSpellAbilityId()>=id(skillPrefix.."1") and j.GetSpellAbilityId()<=id(skillPrefix.."4") then
            spells=spells+1
            log("CAST "..now.." "..j.GetSpellAbilityId())
        end
    end)
    observe(j.EVENT_PLAYER_UNIT_SELL_ITEM,15,function()
        if j.GetBuyingUnit()==hero then
            sales=sales+1
            -- 商店已回收箱壳，出售事件的原生句柄此时可能已失效。
            if pendingItem=="I0K1" then boxes=boxes+1 end
            log("SALE "..now.." "..tostring(pendingItem).." gold="..gold())
        end
    end)
    log("NATIVES "..type(j.IssueNeutralImmediateOrderById).." "..type(J.Japi.EXEffectMatRotateZ).." "..type(J.Japi.DzGetFPS))
end)
local function find(owner,x,y,r,typ)
    local g,nearest,dist=j.CreateGroup(),nil,math.huge
    j.GroupEnumUnitsInRange(g,x,y,r,nil)
    j.ForGroup(g,function()
        local u=j.GetEnumUnit()
        if j.GetOwningPlayer(u)==j.Player(owner) and alive(u) and (not typ or j.GetUnitTypeId(u)==typ) then
            local d=d2(pos(u))
            if d<dist then nearest,dist=u,d end
        end
    end)
    j.DestroyGroup(g)
    return nearest,dist
end
local elites={}
core.events.on("pve.elite_spawn",function(e) if e.blockId==block then elites[e.id]=e.unit end end)
local function elite()
    local best,min=nil,math.huge
    for _,u in pairs(elites) do
        if alive(u) then
            local dist=d2(pos(u))
            if dist<min or (dist==min and j.GetHandleId(u)<j.GetHandleId(best)) then
                best,min=u,dist
            end
        end
    end
    return best
end
local skills={1,3,2,1,3,4,1,2,3,2}
local function learn()
    if j.GetHeroSkillPoints(hero)<=0 then return end
    local choices=QATrial and {1,3,2,4} or {skills[learned+1]}
    for _,index in ipairs(choices) do
        local code=skillPrefix..index
        local raw=id(code)
        local before=j.GetUnitAbilityLevel(hero,raw)
        local spec=JiuDou.config.abilities[code]
        if before<spec.levels and j.GetHeroLevel(hero)>=spec.reqLevel+before*spec.levelSkip then
            j.SelectHeroSkill(hero,raw)
            if j.GetUnitAbilityLevel(hero,raw)>before then learned=learned+1 return end
        end
    end
end
local function use_skill(u,late)
    local a,b=pos(u)
    if QAHero=="H0B0" then
        if d2(a,b)>315^2 then return false end
        if now%4==0 and j.IssueImmediateOrder(hero,"stomp") then return true end
        if now%5==1 and j.IssueImmediateOrder(hero,"roar") then return true end
    elseif QAHero=="H0W0" then
        if now%4==0 and d2(a,b)<400^2 and j.IssueImmediateOrder(hero,"fanofknives") then return true end
        if now%6==1 and j.IssuePointOrder(hero,"blink",a,b) then return true end
    else
        local order=QAHero=="H0E0" and "channel" or "shockwave"
        if now%(late and 4 or 3)==0 and j.IssuePointOrder(hero,order,a,b) then return true end
        if now%(late and 6 or 5)==1 and j.IssueTargetOrder(hero,"deathcoil",u) then return true end
        if now%10==2 and j.IssuePointOrder(hero,"carrionswarm",a,b) then return true end
    end
    return false
end
-- 长局复用开局路线，6 分钟起跟随尚未击败的首领。原生商店花费实际金币。
local lastTrade,shopUntil,store,tradeFailures=0,0,nil,0
local prices={}
for _,v in pairs(JiuDou.config.mystery_shop.stock) do
    if v.enabled==1 then prices[v.itemRawcode]=v.price end
end
if QALong then
    local drawer=api.adventure.panel
    local update=drawer.update
    drawer.update=function(p,quest,hidden,...)
        update(p,quest,hidden,...)
        if QATrial and not hidden and p.counter and now%2==0 then
            JiuDou.platform.sync.send_sync_data("JD_Adventure",token.."|"..p.revision.."|c|0")
        end
    end
    core.events.on("pve.boss_spawn",function(e)
        log("BOSS START "..e.id.." "..now.." hp="..math.floor(j.GetUnitState(e.unit,j.UNIT_STATE_MAX_LIFE)))
    end,-10)
    core.events.on("boss.killed",function(e) log("KILL "..e.bossId.." "..now) end)
    core.events.on("hero.revived",function() log("REVIVE "..now) end)
end
local function send_camp(k,rev,index,slot,uid)
    JiuDou.platform.sync.send_sync_data("JD_Camp",table.concat({token,k,rev,index,slot or 0,uid},"|"))
end
local nextTrade,nextChoice=0,0
local function investment()
    if not alive(hero) or now<nextChoice then return end
    local grow,forge,challenge=api.breakthrough.main,api.equipment.forge,api.adventure.challenge
    local event=challenge.view(0)
    if event and event.pending then
        log("EVENT "..now.." "..event.title)
        send_camp(3,event.revision,event.title:find("贪婪") and 2 or 1)
        nextChoice=now+4
        return
    end
    local v=grow.view(0)
    if v.pending then
        send_camp(2,v.revision,1)
        nextChoice=now+2
        return
    end
    if now<nextTrade then return end
    nextTrade=now+12
    if forge.auto_equip(0) then log("AUTO equip "..now) end
    if forge.auto_merge(0) then log("AUTO combine "..now) end
    local gear=api.equipment.instance
    local best,slot,gearCount=nil,nil,0
    local first,second
    for k=0,5 do
        local item=gear.get_item_in_slot(hero,k)
        local eq=item and gear.get_by_item(item)
        if eq then
            gearCount=gearCount+1
            if not best or eq.level>best.level then best,slot=eq,k end
            if k==0 then first=eq elseif k==1 then second=eq end
        end
    end
    if gearCount>=4 and first and second and first.level==second.level
        and api.equipment.transaction.can_merge(first) and api.equipment.transaction.can_merge(second)
        and api.equipment.merge.request_merge() then
        log("MERGE request "..now.." F2")
        return
    end
    if best and now>880 and gold()>1000 then
        local page=forge.view(0,slot)
        local i=best.forgeRank<3 and 1 or (best.level>=4 and not best.artifact and 3 or nil)
        if i and page and not page.options[i].disabled and gold()>=({950,1550,2150,3150})[best.forgeRank+1] then
            log("FORGE request "..now.." "..page.options[i].label)
            send_camp(1,page.revision,i,slot,page.uid)
            return
        end
    end
    if j.GetHeroLevel(hero)>=25 and gold()>=1700 and #v.options>0 then
        log("OFFER request "..now)
        send_camp(2,v.revision,1)
    end
end
local function sustain()
    local state=api.runMode.match.summary()
    local index=1
    while index<9 and state.killed[index] do index=index+1 end
    local boss=api.adventure.main.get_boss(index)
    local region=domain.regions[index]
    local tx,ty=region.x,region.y
    if alive(boss) then tx,ty=pos(boss) end
    local x,y=pos(hero)
    local life=j.GetWidgetLife(hero)/math.max(1,j.GetUnitState(hero,j.UNIT_STATE_MAX_LIFE))
    local mana=j.GetUnitState(hero,j.UNIT_STATE_MANA)
    local empty,red,blue=0,0,0
    for k=0,5 do
        local item=api.equipment.instance.get_item_in_slot(hero,k)
        if not item then
            empty=empty+1
        elseif j.GetItemTypeId(item)==id("I0P1") then
            red=red+1
            if life<0.78 and j.UnitUseItem(hero,item) then return end
        elseif j.GetItemTypeId(item)==id("I0P2") then
            blue=blue+1
            if mana<155 and j.UnitUseItem(hero,item) then return end
        end
    end
    -- 转场先补给。锁定本次目的地，避免穿过商店分界线时来回走。
    local shoppingTime=index*180-now
    if not store and not alive(boss) and empty>0 and now-lastTrade>=24 and shoppingTime>47
        and (gold()>=prices.I0K2 or life<0.64 and gold()>=prices.I0P1 or mana<100 and gold()>=prices.I0P2) then
        local best=math.huge
        for _,s in pairs(JiuDou.config.mystery_shop.shops) do
            local distance=math.sqrt(d2(s.x,s.y))
            local cost=distance+0.45*math.sqrt((tx-s.x)^2+(ty-s.y)^2)
            if s.enabled==1 and distance<math.min(7800,(shoppingTime-38)*210) and cost<best then
                store,best=s,cost
            end
        end
        if store then
            shopUntil=now+math.min(48,shoppingTime-32)
            tradeFailures=0
            log("SHOP "..now.." "..store.shopId.." empty="..empty)
        end
    end
    if store then
        local item
        if life<0.68 and red==0 and gold()>=prices.I0P1 then item="I0P1"
        elseif empty>=2 and gold()>=prices.I0K2 then item=gold()>=prices.I0K3 and "I0K3" or "I0K2"
        elseif mana<155 and blue==0 and gold()>=prices.I0P2 then item="I0P2"
        elseif red==0 and gold()>=prices.I0P1 then item="I0P1"
        elseif empty>2 and blue==0 and gold()>=prices.I0P2 then item="I0P2" end
        if now<shopUntil and item and empty>0 and tradeFailures<4 and alive(hero) then
            if d2(store.x,store.y)>310^2 then j.IssuePointOrder(hero,"move",store.x,store.y) return end
            local shop=find(15,store.x,store.y,260,id(store.unitRawcode))
            pendingItem=item
            if shop and j.IssueNeutralImmediateOrderById(j.Player(0),shop,id(item)) then return end
            tradeFailures=tradeFailures+1
            if tradeFailures<4 then return end
        end
        lastTrade,store=now,nil
    end
    if d2(tx,ty)>900^2 then j.IssuePointOrder(hero,"move",tx,ty) return end
    local u=boss
    if alive(u) and index==9 and j.GetWidgetLife(u)<0.6*j.GetUnitState(u,j.UNIT_STATE_MAX_LIFE) then
        local x0,y0=pos(u)
        local mark=find(12,x0-280,y0,120) or find(12,x0+280,y0,120)
        if mark then u=mark end
    end
    if not alive(u) or j.IsUnitInvulnerable and j.IsUnitInvulnerable(u) then
        u=alive(region.guardian) and region.guardian or find(12,x,y,950)
    end
    if alive(u) then
        if use_skill(u,true) then return end
        j.IssueTargetOrder(hero,"attack",u)
    else
        j.IssuePointOrder(hero,"attack",tx,ty)
    end
end
local function act()
    if not alive(hero) then return end
    local x,y=pos(hero)
    j.SetCameraPosition(x,y)
    learn()
    if evade then
        if now<evade.untilTime then j.IssuePointOrder(hero,"move",evade.x,evade.y) return end
        evade=nil
    end
    if QALong and (firstBoss or QATrial and now>=180) then return sustain() end
    local boss=api.adventure.main.get_boss(1)
    local tx,ty=-6480,5584
    local focus=elite()
    local leader=domain.regions[block].guardian
    if now==1 then panel.track_region(domain.localPlayer,domain.regions[block]) end
    if not capture and not leader and focus then tx,ty=pos(focus) end
    if not capture and (leader or not focus) and block==2 then tx,ty=656,6032 end
    if alive(leader) then tx,ty=pos(leader) end
    if (capture or now>=145) and now<168 and sales<3 and gold()>=(sales==0 and prices.I0K1 or sales==1 and prices.I0P2 or prices.I0P1) then
        tx,ty=-240,6320
        if d2(tx,ty)>360^2 then j.IssuePointOrder(hero,"move",tx,ty) return end
        local shop=find(15,tx,ty,250,id("S0M1"))
        if shop then
            local item=({"I0K1","I0P2","I0P1"})[sales+1]
            pendingItem=item
            local ok=j.IssueNeutralImmediateOrderById(j.Player(0),shop,id(item))
            log("BUY "..now.." "..tostring(ok).." gold="..gold())
            if ok then return end
        end
    elseif firstBoss and now>230 and now<308 and gold()>=100 and sales<5 then
        tx,ty=-240,6320
        if d2(tx,ty)>360^2 then j.IssuePointOrder(hero,"move",tx,ty) return end
        local shop=find(15,tx,ty,250,id("S0M1"))
        pendingItem="I0P2"
        if shop and j.IssueNeutralImmediateOrderById(j.Player(0),shop,id(pendingItem)) then return end
    elseif capture or now>=170 then
        if alive(boss) then tx,ty=pos(boss)
        elseif firstBoss or now>325 then tx,ty=656,6032 end
    end
    for k=0,5 do
        local item=j.UnitItemInSlot(hero,k)
        if item and (j.GetItemTypeId(item)==id("I0P2") or j.GetItemTypeId(item)==id("I0P1")) and j.UnitUseItem(hero,item) then return end
    end
    if d2(tx,ty)>950^2 then j.IssuePointOrder(hero,"move",tx,ty) return end
    local u=find(12,x,y,860)
    if alive(leader) and d2(pos(leader))<860^2 then u=leader end
    if alive(boss) and d2(pos(boss))<860^2 then u=boss end
    if u then
        if use_skill(u,false) then return end
        if u==boss or u==focus then j.IssueTargetOrder(hero,"attack",u) return end
    end
    if not capture and not leader and alive(focus) and now<145 then j.IssueTargetOrder(hero,"attack",focus) return end
    if u then j.IssueTargetOrder(hero,"attack",u) return end
    if firstBoss and now<325 then
        local nearby=find(12,500,5300,1800)
        if nearby then j.IssueTargetOrder(hero,"attack",nearby) return end
    end
    j.IssuePointOrder(hero,"attack",tx,ty)
end
local function step(c)
    now=c.elapsed
    if now%1~=0 then return end
    if not QATrial and now%3==0 then api.rogue.main.debug_timeout(0) end
    if QALong and now>=360 then investment() end
    if api.evolution.main.pending(0) then JiuDou.platform.sync.send_sync_data("JD_Evo",token.."/1|"..QABranch) end
    if not capture and api.domain.main.result(0).count>0 then
        capture=now
        if not QATrial then check(api.domain.main.has_blessing(0,route),"first blessing "..now.." "..api.domain.main.describe(0)) end
    end
    if not firstBoss and api.runMode.match.summary().kills>=1 then firstBoss=now log("BOSS KILL "..now.." "..api.adventure.main.describe(0)) end
    if now%15==0 or now==1 then
        local x,y=pos(hero)
        local fps=J.Japi.DzGetFPS and J.Japi.DzGetFPS() or "na"
        log(string.format("SAMPLE %d lv=%d xp=%d hp=%d x=%d y=%d gold=%d mp=%d skills=%d spells=%d fps=%s %s",now,j.GetHeroLevel(hero),api.experience.main.get_snapshot(hero).totalExp,math.floor(j.GetWidgetLife(hero)),math.floor(x),math.floor(y),gold(),math.floor(j.GetUnitState(hero,j.UNIT_STATE_MANA)),learned,spells,tostring(fps),api.domain.main.summary()))
    end
    if now==360 and not QATrial then
        check(capture and capture>=90 and capture<=120,"90-120s")
        check(procs>0,"route procs "..procs)
        check(spells>0,"casts "..spells)
        check(boxes>0,"equipment box "..boxes.." native sales "..sales)
        check(firstBoss~=nil,"wolf")
        check(api.evolution.main.branch(hero)==QABranch,"evolution")
        check(api.adventure.main.get_boss(2)~=nil,"second boss")
        check(j.GetHeroLevel(hero)>=5 and j.GetHeroLevel(hero)<=8,"level")
        if not QALong then
            finished=true log("END SCENARIO failures="..failures)
            return
        end
    end
    act()
end
core.events.on("pve.tick",function(c)
    if not hero or finished then return end
    local ok,e=pcall(step,c)
    if not ok then finished=true check(false,"runtime "..tostring(e)) log("END SCENARIO failures="..failures) end
end,-25)
core.events.on("procedure.enter",function(ctx)
    if ctx.name~="result" or finished then return end
    finished=true
    local result=api.runMode.match.summary()
    log("RESULT "..result.elapsed.." kills="..result.kills.." "..tostring(result.reason))
    if QATrial then
        -- 失败也是有效样本。只要求倒计时、原生战斗和结算完整。
        check(result.outcome=="WIN" or result.outcome=="WIPE" or result.outcome=="TIMEOUT","natural result")
        note_gap()
        log("JD_TRIAL_END v=1 outcome="..tostring(result.outcome).." spells="..spells.." failures="..failures
            .." ticks="..clock.." maxIdleTicks="..idleTicks.." idleStart="..idleStart
            .." hits="..activity.hit.." pickups="..activity.pickup.." captures="..activity.area.." moves="..activity.move)
    elseif QALong then
        check(result.kills==9 and result.elapsed>=1620 and result.elapsed<=1800,"27-30 min victory")
    else
        check(false,"early end "..now)
    end
    log("END SCENARIO failures="..failures)
end)
