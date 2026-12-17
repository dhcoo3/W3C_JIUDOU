--- 墨子。机枢只持有模型和位置，既不挡路也不进入怪物仇恨、击杀或掉落表。
local jass = J.Common
local config = JiuDou.module("gameplay.rogue.config")
local rogue = JiuDou.module("gameplay.rogue.main")
local evolution = JiuDou.module("gameplay.evolution.main")
local monsters = JiuDou.module("gameplay.monster.config")
local field = JiuDou.module("gameplay.adventure.field")
local disaster = JiuDou.module("gameplay.adventure.disaster")
local damage = JiuDou.module("gameplay.combat.damage")
local formula = JiuDou.module("gameplay.combat.skill_damage")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local core = JiuDou.core
local M = {}
local Q, W, E, R = "A0M1", "A0M2", "A0M3", "A0M4"
local ids, slowDummy, invulnerable = {}
local towerModel = "buildings\\human\\HumanTower\\HumanTower.mdl"
local scope, clock, players, heroes, bolts, dummies

local function value(s, code, key)
    return rogue.get_skill_value(s.hero, code, key)
end

local function region(x, y)
    for id, block in ipairs(monsters.BLOCKS) do
        local r = block.region
        if x >= r.minX and x <= r.maxX and y >= r.minY and y <= r.maxY then return id end
    end
    return 0
end

local function dist(x, y, a, b)
    return (a-x)^2 + (b-y)^2
end

local function beam(x, y, a, b, pulse)
    if x == a and y == b then return end
    local h = jass.AddLightning(pulse and "DRAB" or "FORK", true, x, y, a, b)
    if h and h ~= 0 then
        jass.SetLightningColor(h, 0.26, pulse and 0.86 or 0.68, 0.94, 0.95)
        bolts[#bolts+1] = {handle=h, untilTime=clock+0.3}
    end
end

local function remove_hubs(s)
    for _, h in ipairs(s.hubs) do jass.DestroyEffect(h.model) end
    s.hubs, s.calibrated, s.inked, s.marked = {}, {}, {}, {}
    s.fold, s.discount, s.shorter = nil, 0, 0
    s.nextPulse = clock + 2
end

local function sync_region(s)
    local area = region(jass.GetUnitX(s.hero),jass.GetUnitY(s.hero))
    if area ~= s.area or not field.alive(s.hero) then remove_hubs(s) end
    s.area = area
end

local function hub(x,y)
    local model = jass.AddSpecialEffect(towerModel,x,y)
    JiuDou.platform.effect.set_size(model, 0.45)
    return {x=x,y=y,model=model,fresh=true}
end

local function placeable(s,x,y)
    return s.area ~= 0 and region(x,y) == s.area and not jass.IsTerrainPathable(x,y,jass.PATHING_TYPE_WALKABILITY)
end

local function geometry(s)
    local a,b = s.hubs[1],s.hubs[2]
    if not b then return end
    local d = dist(a.x,a.y,b.x,b.y)
    if d <= 240^2 then return "close" end
    if d >= 300^2 and d <= (700 + value(s,W,"hub_range"))^2 then return "corridor" end
end

local function hit_amount(s,code,level)
    level = level or jass.GetUnitAbilityLevel(s.hero,ids[code])
    local cfg = config.get_skill_runtime("H0M0",code)
    return formula.calculate(s.hero,"primary",cfg.damageMultiplierTenth[level] or 0,
        rogue.get_common_value(s.hero,"skill_damage_percent"))
end

local function deal(s,u,amount,origin)
    if not field.alive(u) then return false end
    -- deal 的返回值表示调用成功，校准与亮墨须等原生伤害回执才能确认命中。
    local pending={target=u,origin=origin}
    s.pendingHit=pending
    damage.deal(s.hero,u,amount,jass.DAMAGE_TYPE_MAGIC,origin)
    s.pendingHit=nil
    return pending.landed==true
end

-- 按在线段上的位置选取；过滤完再依次结算，使击杀回调无法干扰枚举顺序。
local function targets(s,x,y,a,b,width)
    local dx,dy = a-x,b-y
    local length2 = dx*dx+dy*dy
    local result = {}
    local g = jass.CreateGroup()
    jass.GroupEnumUnitsInRange(g,(x+a)/2,(y+b)/2,math.sqrt(length2)/2+width,nil)
    jass.ForGroup(g,function()
        local u = jass.GetEnumUnit()
        local ux,uy = jass.GetUnitX(u),jass.GetUnitY(u)
        if field.alive(u) and jass.IsUnitEnemy(u,jass.GetOwningPlayer(s.hero))
            and not disaster.shielded(u) and jass.GetUnitAbilityLevel(u,invulnerable)==0 and region(ux,uy)==s.area then
            local projection = length2 > 0 and ((ux-x)*dx+(uy-y)*dy)/length2 or 0
            local t = math.max(0,math.min(1,projection))
            local off = dist(ux,uy,x+t*dx,y+t*dy)
            if off <= width^2 then result[#result+1] = {unit=u,t=t,off=off} end
        end
    end)
    jass.DestroyGroup(g)
    table.sort(result,function(i,j)
        if i.t ~= j.t then return i.t < j.t end
        if i.off ~= j.off then return i.off < j.off end
        return jass.GetHandleId(i.unit) < jass.GetHandleId(j.unit)
    end)
    return result
end

local function slow(s,u)
    local dummy=jass.CreateUnit(jass.GetOwningPlayer(s.hero),slowDummy,jass.GetUnitX(u),jass.GetUnitY(u),0)
    if dummy and dummy~=0 then
        jass.IssueTargetOrder(dummy,"cripple",u)
        dummies[#dummies+1]={unit=dummy,untilTime=clock+1.2}
    end
end

local function corridor(s, scale)
    local a,b = s.hubs[1],s.hubs[2]
    beam(a.x,a.y,b.x,b.y,true)
    local amount = hit_amount(s,W)*scale
    for _, row in ipairs(targets(s,a.x,a.y,b.x,b.y,64+value(s,Q,"mo_wire_width"))) do
        deal(s,row.unit,amount,"skill.A0M2")
    end
end

local function direction(s,x,y,a,b)
    local len = math.sqrt(dist(x,y,a,b))
    if len > 0.001 then return (a-x)/len,(b-y)/len end
    local angle=math.rad(jass.GetUnitFacing(s.hero))
    return math.cos(angle),math.sin(angle)
end

local function arrow(s,x,y,a,b,derived)
    local dx,dy = direction(s,x,y,a,b)
    local range = 680 + value(s,Q,"ink_range")
    local amount = hit_amount(s,Q) * (derived and 0.5 or 1)
    local entry,exit,along
    if not derived and s.hubs[2] then
        for i,h in ipairs(s.hubs) do
            local t = (h.x-x)*dx+(h.y-y)*dy
            if t>=0 and t<=range and (not along or t<along) and dist(h.x,h.y,x+t*dx,y+t*dy)<=72^2 then
                entry,exit,along=h,s.hubs[3-i],t
            end
        end
    end
    local seen, widened, marked = {},false,false
    local function segment(ax,ay,bx,by,direct)
        beam(ax,ay,bx,by,false)
        local wideFrom = math.huge
        for _,row in ipairs(targets(s,ax,ay,bx,by,56+80)) do
            local u=row.unit
            if not seen[u] and (widened or row.off<=56^2 or row.t>=wideFrom) then
                local calibrated = direct and (s.calibrated[u] or 0)>clock
                if deal(s,u,amount*(calibrated and 1.5 or 1),derived and "skill.A0M3.echo" or "skill.A0M1") then
                    seen[u]=true
                    if calibrated then s.calibrated[u]=nil end
                    if direct and (s.marked[u] or 0)>clock then
                        s.marked[u],wideFrom=nil,row.t
                    end
                    local duration=value(s,Q,"ink_mark")
                    if direct and not marked and duration>0 then
                        s.inked[u],marked=clock+duration,true
                    end
                end
            end
        end
        widened=widened or wideFrom<math.huge
    end
    if entry then
        segment(x,y,x+dx*along,y+dy*along,true)
        beam(entry.x,entry.y,exit.x,exit.y,true)
        if geometry(s)=="corridor" and evolution.branch(s.hero, "H0M0")==1 then
            local hx,hy=direction(s,entry.x,entry.y,exit.x,exit.y)
            local limit=value(s,Q,"mo_wire_slow")
            if limit>0 and dx*hx+dy*hy>=0.866 then
                for i,row in ipairs(targets(s,entry.x,entry.y,exit.x,exit.y,64+value(s,Q,"mo_wire_width"))) do
                    if i>limit then break end
                    slow(s,row.unit)
                end
            end
        end
        segment(exit.x,exit.y,exit.x+dx*(range-along),exit.y+dy*(range-along),false)
    else
        segment(x,y,x+dx*range,y+dy*range,not derived)
    end
end

local function place(s,x,y)
    if not placeable(s,x,y) then return end
    if #s.hubs==2 then jass.DestroyEffect(table.remove(s.hubs,1).model) end
    s.hubs[#s.hubs+1]=hub(x,y)
    s.nextPulse=clock+2
end

local function move(h,x,y)
    jass.DestroyEffect(h.model)
    h.x,h.y,h.model=x,y,hub(x,y).model
end

-- 只刷新当前等级的施法属性。合拢折扣在下次施法前就生效，可在低蓝时开大。
local function sync_native(s)
    local api = japi
    if not api or not api.YD_GetUnitAbility then return end
    local function set(code,fieldId,v,integer)
        local level=jass.GetUnitAbilityLevel(s.hero,ids[code])
        if level==0 then return end
        local key=code..fieldId
        if s.cached[key]==level..":"..v then return end
        local h=api.YD_GetUnitAbility(s.hero,ids[code])
        if not h or h==0 then return end
        local setter=integer and api.YD_SetAbilityDataInteger or api.YD_SetAbilityDataReal
        setter(h,level,fieldId,v)
        s.cached[key]=level..":"..v
    end
    set(Q,107,680+value(s,Q,"ink_range"))
    set(W,107,600+value(s,W,"hub_range"))
    set(E,107,600+value(s,E,"shift_range"))
    set(E,105,math.max(2,6-s.shorter))
    set(R,104,math.floor(12*(100-s.discount)/100),true)
end

local function shift(s,x,y)
    s.shorter=0
    local hits=targets(s,x,y,x,y,160)
    local any=false
    for _,row in ipairs(hits) do
        local u=row.unit
        local inked=(s.inked[u] or 0)>clock
        if deal(s,u,hit_amount(s,E)*(inked and 1.15 or 1),"skill.A0M3") then
            if inked then s.inked[u]=nil end
            if not any and value(s,E,"shift_mark")>0 then s.marked[u]=clock+value(s,E,"shift_mark") end
            any=true
        end
    end
    field.effect("Abilities\\Spells\\Human\\Thunderclap\\ThunderClapCaster.mdl",x,y)
    if not s.hubs[1] or not placeable(s,x,y) then return end
    local a,b=s.hubs[1],s.hubs[2]
    local secondNear=b and dist(b.x,b.y,x,y)<dist(a.x,a.y,x,y)
    local nearest=secondNear and b or a
    local ox,oy=nearest.x,nearest.y
    local before=geometry(s)
    local folded=s.fold
    if folded and b then
        local farther=secondNear and a or b
        local hx,hy=jass.GetUnitX(s.hero),jass.GetUnitY(s.hero)
        if placeable(s,hx,hy) then
            move(farther,hx,hy)
            arrow(s,hx,hy,folded.x,folded.y,true)
            s.fold=nil
        end
    end
    move(nearest,x,y)
    if ox==x and oy==y then return end
    if evolution.awakened(s.hero, "H0M0") then arrow(s,ox,oy,x,y,true) end
    local after=geometry(s)
    if evolution.branch(s.hero, "H0M0")==1 and after=="corridor" then
        local advance=value(s,Q,"mo_wire_hinge")/10
        s.nextPulse=math.max(clock,s.nextPulse-advance)
        if any and value(s,Q,"mo_wire_side")>0 then corridor(s,0.5) end
    elseif evolution.branch(s.hero, "H0M0")==2 and before~="close" and after=="close" then
        s.discount=value(s,Q,"mo_focus_mana")
    end
end

local function converge_sources(s, area)
    if s.area == area and #s.hubs > 0 then return s.hubs end
    return {{x=jass.GetUnitX(s.hero),y=jass.GetUnitY(s.hero)}}
end

local function converge_width(s)
    return 54 + value(s,R,"beam_width")
end

function M.r_aim(hero,x,y)
    local s=heroes and heroes[hero]
    local area=region(jass.GetUnitX(hero),jass.GetUnitY(hero))
    if not s or region(x,y)~=area then return {} end
    local lines, width={},converge_width(s)
    for _,h in ipairs(converge_sources(s,area)) do
        lines[#lines+1]={x=h.x,y=h.y,toX=x,toY=y,radius=width}
    end
    return lines
end

local function converge(s,x,y)
    local hubs=converge_sources(s,s.area)
    local both, touched = {},{}
    local count=0
    local close=evolution.branch(s.hero, "H0M0")==2 and geometry(s)=="close"
    local power=value(s,W,"hub_power")
    local charged=power>0 and #hubs==2 and (hubs[1].fresh or hubs[2].fresh)
    local spent=false
    local width=converge_width(s)
    for index,h in ipairs(hubs) do
        beam(h.x,h.y,x,y,false)
        local extraRadius=value(s,Q,"mo_focus_time")>0 and 60 or 0
        for _,row in ipairs(targets(s,h.x,h.y,x,y,width+extraRadius)) do
            local u=row.unit
            local calibrated=(s.calibrated[u] or 0)>clock
            local expanded=close and calibrated and dist(x,y,jass.GetUnitX(u),jass.GetUnitY(u))<=(width+extraRadius)^2
            if row.off<=width^2 or expanded then
                local double=index==2 and both[u]
                local bonus=double and ((charged and not spent and power or 0)+(close and calibrated and value(s,Q,"mo_focus_power") or 0)) or 0
                if deal(s,u,hit_amount(s,R)*(1+bonus/100),"skill.A0M4") then
                    if not touched[u] then touched[u],count=true,count+1 end
                    if double then
                        spent=true
                        if close then
                            s.calibrated[u]=clock+3+value(s,Q,"mo_focus_time")
                            if calibrated and value(s,Q,"mo_focus_fold")>0 then s.fold={x=x,y=y} end
                        end
                    elseif index==1 then both[u]=true end
                end
            end
        end
    end
    if spent then
        hubs[1].fresh,hubs[2].fresh=false,false
    end
    if count==1 then s.shorter=value(s,R,"beam_cd") end
    s.discount=0
    -- 下一次施法才恢复原生字段，避免当前动画回调重算刚消耗的蓝耗/冷却。
end

local function cast()
    local s=heroes[jass.GetTriggerUnit()]
    if not s or not field.alive(s.hero) then return end
    local id=jass.GetSpellAbilityId()
    if id~=ids[Q] and id~=ids[W] and id~=ids[E] and id~=ids[R] then return end
    if jass.GetUnitAbilityLevel(s.hero,id)<=0 then return end
    sync_region(s)
    local x,y=jass.GetSpellTargetX(),jass.GetSpellTargetY()
    if region(x,y)~=s.area then return end
    if id==ids[Q] then arrow(s,jass.GetUnitX(s.hero),jass.GetUnitY(s.hero),x,y,false)
    elseif id==ids[W] then place(s,x,y)
    elseif id==ids[E] then shift(s,x,y)
    elseif id==ids[R] then converge(s,x,y) end
end

local function tick()
    clock=clock+0.1
    for i=#bolts,1,-1 do
        if clock>=bolts[i].untilTime then jass.DestroyLightning(table.remove(bolts,i).handle) end
    end
    for i=#dummies,1,-1 do
        if clock>=dummies[i].untilTime then jass.RemoveUnit(table.remove(dummies,i).unit) end
    end
    for _,s in ipairs(players) do
        sync_region(s)
        sync_native(s)
        for _,marks in ipairs({s.calibrated,s.marked,s.inked}) do
            for u,t in pairs(marks) do if t<=clock or not field.alive(u) then marks[u]=nil end end
        end
        if clock>=s.nextPulse and field.alive(s.hero) then
            s.nextPulse=clock+2
            if evolution.branch(s.hero, "H0M0")==1 and geometry(s)=="corridor" then corridor(s,1) end
        end
    end
end

function M.start(results, borrowing)
    if scope then return false end
    for _,code in ipairs({Q,W,E,R}) do ids[code]=projector.rawcode_to_integer(code) end
    slowDummy=projector.rawcode_to_integer("u0H1")
    invulnerable=projector.rawcode_to_integer("Avul")
    clock,players,heroes,bolts,dummies=0,{},{},{},{}
    for _,r in ipairs(results or {}) do
        if r.unit and r.hero and (borrowing or r.hero.rawcode=="H0M0") then
            local s={hero=r.unit,hubs={},calibrated={},inked={},marked={},cached={},shorter=0,discount=0,nextPulse=2}
            players[#players+1],heroes[r.unit]=s,s
        end
    end
    if #players==0 then return false end
    scope=core.lifecycle.acquire("rogue.skills.mozi",function()
        for _,s in ipairs(players) do remove_hubs(s) end
        for _,b in ipairs(bolts) do jass.DestroyLightning(b.handle) end
        for _,d in ipairs(dummies) do jass.RemoveUnit(d.unit) end
        scope=nil
    end)
    local trig=core.resource.trigger(scope,jass.CreateTrigger())
    for _,s in ipairs(players) do
        jass.TriggerRegisterPlayerUnitEvent(trig,jass.GetOwningPlayer(s.hero),jass.EVENT_PLAYER_UNIT_SPELL_EFFECT,nil)
    end
    jass.TriggerAddAction(trig,cast)
    local damageToken=core.events.on("combat.damage",function(report)
        local s=heroes[report.source]
        local hit=s and s.pendingHit
        if hit and report.kind=="native" and report.amount>0
            and report.target==hit.target and report.origin==hit.origin then hit.landed=true end
    end)
    local trainingToken=core.events.on("evolution.training.changed",function(change)
        local s=heroes[change.hero]
        if s then remove_hubs(s) end
    end)
    local switched=core.events.on("skill.copy_switched",function(change)
        local s=heroes[change.hero]
        if not s then return end
        local code=change.from
        if code==W then remove_hubs(s)
        elseif code==E then s.marked,s.shorter,s.fold={},0,nil
        elseif code==Q then s.inked={}
        elseif code==R then s.calibrated,s.discount={},0 end
        if ids[code] or ids[change.to] then
            s.cached={}
            sync_native(s)
        end
    end)
    scope:own(function()
        core.events.off(damageToken)
        core.events.off(trainingToken)
        core.events.off(switched)
    end)
    core.timer.every(0.1,tick,scope)
    return true
end

function M.stop()
    return core.lifecycle.release("rogue.skills.mozi")
end

function M.preview(hero,code,level)
    if code~=Q and code~=W and code~=E and code~=R then return end
    local s=heroes and heroes[hero] or {hero=hero,shorter=0,discount=0}
    local amount=hit_amount(s,code,level)
    if code==Q then
        local result={range=680+value(s,Q,"ink_range"),area=56,damages={{label="直击",value=amount}}}
        if evolution.branch(hero, "H0M0")==2 then
            result.damages[2]={label="校准直击",value=math.floor(amount*1.5)}
        end
        return result
    elseif code==W then
        local corridorSelected=evolution.branch(hero, "H0M0")==1
        return {range=600+value(s,W,"hub_range"),area=corridorSelected and (64+value(s,Q,"mo_wire_width")) or 0,
            damages=corridorSelected and {{label="廊道脉冲",value=amount}} or {}}
    elseif code==E then
        return {range=600+value(s,E,"shift_range"),area=160,cooldown=math.max(2,6-s.shorter),
            damages={{label="落点夹击",value=amount}}}
    end
    return {range=800,area=converge_width(s),mana_cost=math.floor(12*(100-s.discount)/100),
        damages={{label="单束",value=amount},{label="双束交射",value=amount*2}}}
end

JiuDou.publish("gameplay.rogue.skills.mozi",M)
return M
