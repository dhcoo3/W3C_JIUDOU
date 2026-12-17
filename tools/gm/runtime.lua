-- 仅由独立 GM 副本在 projects.start 之前加载，绝不向平台提交。
local j,api,core,platform=J.Common,JiuDou.gameplay,JiuDou.core,JiuDou.platform
local archive,seal,rules=platform.archive,api.seal.main,api.seal.rules
local meta,stats=api.meta,api.hero.stats
local copy=platform.seal_store.copy
local function noop() end
platform.kk.init,platform.kk.finish=noop,noop
platform.kk.consume=function() return "unknown" end
platform.kk_adapter.write=function() return false end
archive.settle=noop

local function permitted(id)
    if LK_DEBUG~=true or archive.snapshot(id)~="offline" then return false end
    local summary=api.runMode.match.summary()
    if not summary or summary.phase~="RUNNING" or summary.category~="PVE" then return false end
    local count=0
    for i=0,11 do
        local p=j.Player(i)
        if j.GetPlayerSlotState(p)==j.PLAYER_SLOT_STATE_PLAYING and j.GetPlayerController(p)==j.MAP_CONTROL_USER then
            if id~=i then return false end
            count=count+1
        end
    end
    return count==1
end

local function say(id,text)
    j.DisplayTimedTextToPlayer(j.Player(id),0,0,8,"|cffffd271[GM]|r "..text)
end

local function fill(list,n)
    local t={}
    for i=1,#list do t[i]=n end
    return t
end

local function profile()
    return {mode="gm",disabled=true,account={wins=0,xp=0},achievements=0,
        heroes={xp=fill(meta.heroes.list,0)},equipment={xp=fill(meta.items.equipment,0)},
        relic={xp=fill(meta.items.relic,0)}}
end

local function warehouse(kind)
    local s=rules.new()
    if kind=="clear" then return s end
    local mixed=kind=="mix"
    s.wins,s.sand,s.stamp=mixed and 18 or 27,10000,"0000000000000000"
    s.levels=mixed and {0,0,0} or {10,10,10}
    s.counts=fill(rules.names,mixed and 4 or 6)
    for i=1,mixed and 36 or 9 do
        local t=(i-1)%9+1
        local q=mixed and (i-1)%5+1 or 5
        local function line(k)
            local grade=mixed and math.min(5,q-1+(i+k)%2+1) or 5
            return ((rules.set(t)-1+k)%3)*5+grade
        end
        s.bag[i]={id=i,t=t,q=q,stage=20,lock=q>=4,a=line(0),b=q>=3 and line(1) or 0,c=q>=4 and line(2) or 0}
    end
    for i,plan in ipairs(s.presets) do
        local start=mixed and ((i-1)%3)*3 or 0
        for slot=1,3 do plan[slot]=start+slot end
    end
    return s
end

-- 只组合数值、持有列表和羁绊，不调用拾取的抽卡、刷新、提示和特效。
local function fullRelics()
    local catalog=api.adventure.catalog
    local data={relics={},collected={},bonds={},bonus={}}
    local function add(values)
        for k,n in pairs(values or {}) do data.bonus[k]=(data.bonus[k] or 0)+n end
    end
    for i,item in ipairs(catalog.items) do
        data.relics[i],data.collected[i]=i,true
        add(item[3])
    end
    for i,bond in ipairs(catalog.bonds) do
        if catalog.complete(data.collected,i) then data.bonds[i]=true add(bond[4]) end
    end
    for _,m in ipairs(catalog.milestones) do if #data.relics>=m[1] then add(m[3]) end end
    return data
end

local function swap(s,t)
    for _,key in ipairs({"relics","collected","bonds","bonus"}) do s[key],t[key]=t[key],s[key] end
end

local function projectRelics(s)
    s.revision=s.revision+1
    if next(s.bonus) then stats.set_source(s.hero,"relic.collection",s.bonus)
    else stats.clear_source(s.hero,"relic.collection") end
end

local function relics(ctx,on)
    local s=ctx.adventure
    if on and not ctx.natural then
        ctx.natural=fullRelics()
        swap(s,ctx.natural)
    elseif not on and ctx.natural then
        swap(s,ctx.natural)
        ctx.natural=nil
        -- 清掉尚未命中的模拟追击，保留天灾的攻击和已拾取遗物。
        for name,hit in pairs(s.attacks) do
            if name=="hunt" and hit.wolf and hit.wolf>0 then
                if not s.collected[3] then hit.hunter,hit.scale=0,hit.wolf end
            elseif name~="fire" and name~="hammer" and name~="pierce" and name~="ice" then
                s.attacks[name]=nil
            end
        end
        if not s.bonds[5] then s.frostReady=nil end
        if not s.bonds[8] then s.mountain=nil end
        if not s.bonds[9] then s.charged=nil end
        s.tally={}
    else return end
    projectRelics(s)
end

local function observePickups(ctx,scope)
    local mod=api.adventure.relics
    local kill,pickup=mod.kill,mod.pickup
    -- 模拟全收集时，精英掉落和右键拾取仍按真实背包计算。
    local function natural(s,fn,refresh,...)
        if s~=ctx.adventure or not ctx.natural then return fn(...) end
        swap(s,ctx.natural)
        local ok,value=pcall(fn,...)
        swap(s,ctx.natural)
        if refresh then projectRelics(s) end
        if not ok then error(value) end
        return value
    end
    mod.kill=function(s,...) return natural(s,kill,false,s,...) end
    mod.pickup=function(ground,s,...) return natural(s,pickup,true,ground,s,...) end
    scope:own(function() mod.kill,mod.pickup=kill,pickup end)
end

local function eventCount(ctx,count)
    core.lifecycle.release("localGM.appearance")
    local p=ctx.player
    if count==nil then p.event=ctx.originalEvent return end
    local current=api.event.rules.current(1700000000)
    local name=current.name
    p.event={enabled=true,name=name,theme=current.theme,period=current.period,activeCount=count,count=count,
        status="仅本局",reason="GM 外观预览",title=name.."巡使",badge=name.."星徽",aura=name.."星环"}
    if count>=3 then api.event.appearance.attach(core.lifecycle.acquire("localGM.appearance"),p.unit,p.event) end
end

local function projectSeal(ctx)
    local p=ctx.player
    local v=meta.cultivation.view(ctx.id)
    p.stats=p.chosen and p.s and rules.stats(p.s,p.preset) or nil
    if not stats.set_permanent(p.unit,v.totalDamageBp,v.totalLifeBp+(p.stats and p.stats.life or 0)) then
        say(ctx.id,"属性刷新失败，请核对英雄状态")
    end
end

local function replaceSeal(ctx,s)
    ctx.rev=ctx.rev+1
    local p=ctx.player
    if s then s.rev=ctx.rev end
    p.s,p.record,p.locked=s,s and {s=s} or nil,not s
    p.status,p.message=s and "模拟档" or "未读回",""
    p.reason=s and "当前专精配装即时生效，其他预设仅供试配" or "本局战印只读"
end

local function edit(ctx,id,op,x,y,preset,rev)
    local p=ctx.player
    if not ctx.enabled or id~=ctx.id or not permitted(id) or not p.s or p.s.rev~=rev then return end
    local draft=copy(p.s)
    local ok,why=rules.action(draft,preset,op,x,y,{})
    if ok then
        replaceSeal(ctx,draft)
        projectSeal(ctx)
        p.message="已更新模拟配装，仅当前专精参与战斗"
    else p.message=why end
    api.seal.panel.localRefresh(false)
end
local aliases={
    ["-开启gm"]="gm",["-gm帮助"]="help",["-全部拉满"]="all",["-重置gm"]="reset",
    ["-关闭gm"]="off",["-gm状态"]="status",["-满修行"]="account",["-全英雄熟练"]="hero",
    ["-全成就"]="achievement",["-全装备图鉴"]="equipment",["-全遗物图鉴"]="relicbook",
    ["-满活动"]="event",["-全战印"]="seal",["-混合战印"]="seal mix",["-印砂"]="sand",
    ["-清空战印"]="seal clear",["-全遗物"]="relic",["-清空模拟遗物"]="relic clear",
    ["-刷新英雄"]="refresh",
}
local help="-gm all / account [等级] / hero [编号] [等级] / achievement|n-gm equipment [等级] / relicbook [等级] / event [次数]|n-gm seal [mix/clear] / sand 数量 / relic [clear]|n-gm status / reset / off|n选将时输入 -gm refresh 增加 99 次免费刷新"
local function parse(text)
    local words={}
    for w in text:lower():gmatch("%S+") do words[#words+1]=w end
    local first=table.remove(words,1)
    if first=="-gm" then
        if not words[1] then return "gm" end
    elseif aliases[first] then
        local op,arg=aliases[first]:match("^(%a+)%s*(%a*)$")
        if arg~="" then table.insert(words,1,arg) end
        table.insert(words,1,op)
    else return end
    return words[1],words[2],words[3],words[4]
end

local function number(word,limit,default)
    if word==nil then return default end
    local n=word:match("^%d+$") and tonumber(word)
    if n and n<=limit then return math.floor(n) end
end

local function status(ctx)
    local v=meta.cultivation.view(ctx.id)
    local s=ctx.player.s
    return ("常驻战力 %d · 修行 %d · 英雄总等级 %d · 图鉴 %d · 成就 %d|n战印 %d 件 · 印砂 %d · 活动 %d/9 · 局内遗物 %d/36")
        :format(v.power,v.level,v.heroLevels,v.collectionPower,v.achievementCount,
            s and #s.bag or 0,s and s.sand or 0,ctx.player.event.count or 0,#ctx.adventure.relics)
end

local function execute(ctx,text)
    local id=ctx.id
    local op,a,b,extra=parse(text)
    if not op or not permitted(id) then return end
    if op=="help" then say(id,help) return end
    if op=="refresh" then say(id,"请在确认英雄前的选将界面输入 -gm refresh") return end
    if op=="gm" then
        if not ctx.enabled then
            archive.disqualify()
            ctx.enabled=true
            ctx.data=profile()
            replaceSeal(ctx,rules.new())
            eventCount(ctx,0)
            ctx.flag:show(true)
            api.meta.panel.localRefresh()
            api.seal.panel.localRefresh(true)
        end
        say(id,"已开启，仅本局生效。输入 -gm help 查看命令")
        return
    end
    if not ctx.enabled then say(id,"先输入 -gm 开启本地测试") return end
    local function invalid(usage) say(id,"参数无效，请输入 "..(usage or "-gm help")) end
    if extra or (b and op~="hero") then return invalid() end
    if op=="status" and not a then say(id,status(ctx)) return end
    local d=ctx.data
    local all=op=="all" and not a
    local refresh,resetBag=false,false
    if (op=="reset" or op=="off") and not a then
        relics(ctx,false)
        ctx.enabled=op=="reset"
        ctx.data=ctx.enabled and profile() or nil
        replaceSeal(ctx,ctx.enabled and rules.new() or nil)
        eventCount(ctx,ctx.enabled and 0 or nil)
        ctx.flag:show(ctx.enabled)
        refresh,resetBag=true,true
    elseif op=="relic" and (not a or a=="clear") then
        relics(ctx,not a)
    elseif op=="sand" then
        local amount=number(a,1073741823)
        if not amount then return invalid("-gm sand 0~1073741823") end
        local s=copy(ctx.player.s)
        s.sand=amount
        replaceSeal(ctx,s)
    elseif op=="seal" and (not a or a=="mix" or a=="clear") then
        replaceSeal(ctx,warehouse(a))
        resetBag=true
    elseif op=="event" then
        local n=number(a,9,9)
        if not n then return invalid("-gm event 0~9") end
        eventCount(ctx,n)
    elseif all or op=="account" or op=="hero" or op=="equipment" or op=="relicbook"
        or op=="achievement" and not a then
        local heroes,items=meta.heroes,meta.items
        if all or op=="account" then
            local limit=meta.cultivation.describe({}).maxLevel
            local lv=number(a,limit,limit)
            if not lv then return invalid("-gm account 0~"..limit) end
            local xp=lv*meta.cultivation.PER_LEVEL
            d.account={xp=xp,wins=math.ceil(xp/meta.cultivation.xp_for_wins(1))}
        end
        if all or op=="hero" then
            local index=number(a,#heroes.list)
            local lv=number(b or a,heroes.MAX_LEVEL,heroes.MAX_LEVEL)
            if not lv or b and (not index or index<1) then return invalid("-gm hero [编号 1~4] 等级 0~10") end
            for i in ipairs(heroes.list) do
                if not b or i==index then d.heroes.xp[i]=lv*heroes.PER_LEVEL end
            end
        end
        if all or op=="equipment" or op=="relicbook" then
            local lv=number(a,items.MAX_LEVEL,items.MAX_LEVEL)
            if not lv then return invalid("-gm "..op.." 0~"..items.MAX_LEVEL) end
            if all or op=="equipment" then d.equipment.xp=fill(items.equipment,lv*items.PER_LEVEL) end
            if all or op=="relicbook" then d.relic.xp=fill(items.relic,lv*items.PER_LEVEL) end
        end
        if all or op=="achievement" then d.achievements=math.floor(2^#meta.achievements.list)-1 end
        if all then replaceSeal(ctx,warehouse()) eventCount(ctx,9) resetBag=true end
        refresh=true
    else return invalid() end
    if refresh then
        meta.cultivation.apply({ctx.hero})
        api.meta.panel.localRefresh()
    end
    projectSeal(ctx)
    api.seal.panel.localRefresh(resetBag)
    say(id,ctx.enabled and status(ctx) or "已关闭，模拟数据已清除")
end

local function start(data)
    if not data or not data.selection or data.selection.category~="PVE" or #data.hero_results~=1 then return end
    local h=data.hero_results[1]
    local id=h.playerId
    if not permitted(id) then return end
    local p=seal.localPlayer(id)
    local s=api.adventure.main.localState(id)
    if not p or not s or p.unit~=h.unit or s.hero~=h.unit then return end
    local scope=core.lifecycle.acquire("localGM")
    if not scope then return end
    local ctx={id=id,player=p,adventure=s,originalEvent=p.event,hero=h,rev=0}
    local base,view=meta.cultivation.view,seal.view
    meta.cultivation.view=function(who)
        if who==id and ctx.enabled then return meta.cultivation.describe(ctx.data) end
        return base(who)
    end
    seal.view=function(who)
        local v=view(who)
        if who==id and ctx.enabled and v.phase=="main" then v.immediate=true end
        return v
    end
    seal.localEdit=function(...) edit(ctx,...) end
    observePickups(ctx,scope)
    ctx.flag=UIBackdrop("jiudou_combat:localTest",UIGame):size(0.124,0.026)
        :texture("UI\\JiuDou\\row.blp"):relation(UI_ALIGN_LEFT_TOP,UIGame,UI_ALIGN_LEFT_TOP,0.179,-0.033):show(false)
    UIText("jiudou_combat:localTestLabel",ctx.flag):size(0.118,0.021):fontSize(9)
        :relation(UI_ALIGN_CENTER,ctx.flag,UI_ALIGN_CENTER,0,0):text("|cffffad72GM 测试模式 · 本局不存档|r")
    local trigger=core.resource.trigger(scope,j.CreateTrigger())
    j.TriggerRegisterPlayerChatEvent(trigger,j.Player(id),"-",false)
    j.TriggerAddAction(trigger,function()
        if j.GetTriggerPlayer()==j.Player(id) then execute(ctx,j.GetEventPlayerChatString() or "") end
    end)
    scope:own(function()
        meta.cultivation.view,seal.view,seal.localEdit=base,view,nil
        class.destroy(ctx.flag)
    end)
    say(id,"离线单人版 · 输入 -gm 开启测试")
end
core.events.on("game.running",start)
