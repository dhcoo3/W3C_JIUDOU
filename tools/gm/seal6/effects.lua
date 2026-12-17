-- The six-piece mechanics use the real synchronized combat service.
local M={}
local j,core,G=J.Common,JiuDou.core,JiuDou.gameplay
local byHero={}
local function life(unit) return j.GetUnitState(unit,j.UNIT_STATE_LIFE) end
local function cap(unit) return j.GetUnitState(unit,j.UNIT_STATE_MAX_LIFE) end
local function alive(unit) return unit and life(unit)>0.405 end

function M.bind(ctx,scope)
    local p=ctx.player
    local state={player=p,scope=scope,clock=0,casts={},spent=0,stacks=0,points=0}
    byHero[p.unit]=state
    local function clear()
        state.hits,state.skills,state.crits=0,0,0
        state.ward,state.blood=0,0
        state.castSeen,state.critSeen={},{}
        state.generation=(state.generation or 0)+1
    end
    state.clear=clear
    clear()
    core.timer.every(0.1,function()
        state.clock=state.clock+1
        local active=alive(p.unit)
        if not active and state.alive then clear() end
        state.alive=active
        if state.clock>=(state.wardEnd or 0) then state.ward=0 end
        if state.clock>=(state.bloodEnd or 0) then state.blood=0 end
    end,scope)
    local token=core.events.on("pve.monster_death",function(info)
        if state.effect~=6 or info.playerId~=ctx.id or not alive(p.unit) then return end
        local row=JiuDou.config.units[info.rawcode]
        if not row or (row.lumberReward or 0)<=0 then return end
        if info.kind=="normal" and state.stacks<2 then
            state.points=state.points+1
            if state.points>=50 then state.stacks,state.points=state.stacks+1,0 end
        elseif info.kind=="elite" and j.GetKillingUnit()==p.unit and state.stacks>0 and state.spent<10 then
            state.stacks,state.spent=state.stacks-1,state.spent+1
            local owner=j.Player(p.id)
            local key=j.PLAYER_STATE_RESOURCE_LUMBER
            j.SetPlayerState(owner,key,j.GetPlayerState(owner,key)+10)
            j.DisplayTimedTextToPlayer(owner,0,0,2,"|cffffd078聚财 +10 木材|r")
        end
    end)
    scope:own(function() core.events.off(token) byHero[p.unit]=nil end)
end

function M.equip(hero,effect)
    local state=byHero[hero]
    if state and state.effect~=effect then
        state.clear()
        state.effect=effect
    end
end

function M.beginCast(hero,rawcode)
    local state=byHero[hero]
    if not state then return end
    state.casts[rawcode]=(state.casts[rawcode] or 0)+1
end

local function enemies(hero,source,x,y,radius)
    local result={}
    local group=j.CreateGroup()
    j.GroupEnumUnitsInRange(group,x,y,radius,nil)
    local owner=j.GetOwningPlayer(hero)
    j.ForGroup(group,function()
        local target=j.GetEnumUnit()
        if target~=0 and alive(target) and j.IsUnitEnemy(target,owner) then
            local dx,dy=j.GetUnitX(target)-x,j.GetUnitY(target)-y
            result[#result+1]={unit=target,primary=source==target,dist=dx*dx+dy*dy,id=j.GetHandleId(target)}
        end
    end)
    j.DestroyGroup(group)
    table.sort(result,function(a,b)
        if a.primary~=b.primary then return a.primary end
        if a.dist~=b.dist then return a.dist<b.dist end
        return a.id<b.id
    end)
    return result
end

local function follow(state,original,radius,maximum,amount,keep)
    local hero=state.player.unit
    local x,y=j.GetUnitX(original),j.GetUnitY(original)
    local stage,generation=state.effect,state.generation
    core.timer.after(0.01,function()
        if state.effect~=stage or state.generation~=generation or not alive(hero) then return end
        local targets=enemies(hero,original,x,y,radius)
        if #targets==0 then if keep then state.hits=4 end return end
        local used=0
        for i=1,math.min(#targets,maximum) do
            if G.combat.damage.deal(hero,targets[i].unit,amount,j.DAMAGE_TYPE_UNIVERSAL,"seal6.follow") then
                used=used+1
                state.player.combat.hits=state.player.combat.hits+1
                state.player.combat.extra=state.player.combat.extra+amount
            end
        end
        if used>0 then
            local owner=j.GetOwningPlayer(hero)
            j.DisplayTimedTextToPlayer(owner,0,0,1.7,"|cffffd078"..({"追日","回响","","引雷"})[stage].."|r")
        end
    end,state.scope)
end

function M.attack(hero,report,noncrit)
    local state=byHero[hero]
    if not state or not state.effect or report.source~=hero or not alive(hero) then return end
    local effect=state.effect
    local basic=report.isBasicAttack
    local origin=report.origin or ""
    local spell=origin:match("^skill%.(A0%u%d)$") or origin=="skill.A0W2.origin" and "A0W2"
    local spellId=spell and J.Common.FourCC and J.Common.FourCC(spell)
    if spell and not spellId then
        local a,b,c,d=spell:byte(1,4)
        spellId=((a*256+b)*256+c)*256+d
    end
    local serial=spellId and state.casts[spellId]
    if effect==1 and basic then
        state.hits=state.hits+1
        if state.hits>=5 then
            state.hits=0
            follow(state,report.target,450,1,math.floor(noncrit*1.5),true)
        end
    elseif effect==2 and serial and state.clock>=(state.ready2 or 0) and state.castSeen[spellId]~=serial then
        state.castSeen[spellId]=serial
        state.skills=state.skills+1
        if state.skills>=3 then
            state.skills,state.ready2=0,state.clock+20
            follow(state,report.target,350,5,math.floor(noncrit*0.6))
        end
    elseif effect==4 and report.seal6Crit and state.clock>=(state.ready4 or 0) then
        if not basic then
            if not serial or state.critSeen[spellId]==serial then return end
            state.critSeen[spellId]=serial
        end
        state.crits=state.crits+1
        if state.crits>=4 then
            state.crits,state.ready4=0,state.clock+15
            follow(state,report.target,400,3,math.floor(noncrit*0.8))
        end
    end
end

function M.incoming(target,amount)
    local state=byHero[target]
    if not state or not state.effect then return amount end
    for _,key in ipairs({"blood","ward"}) do
        local spent=math.min(amount,state[key])
        state[key],amount=state[key]-spent,amount-spent
    end
    if state.effect==3 and state.clock>=(state.ready3 or 0) then
        local before,maximum=life(target),cap(target)
        local after=before-amount
        if before>maximum/2 and after>0.405 and after<=maximum/2 then
            state.ward,state.wardEnd,state.ready3=math.floor(maximum*0.15),state.clock+50,state.clock+200
            j.DisplayTimedTextToPlayer(j.GetOwningPlayer(target),0,0,2,"|cffffd078磐石护盾|r")
        end
    end
    return amount
end

function M.steal(hero,requested)
    local state=byHero[hero]
    if state and state.effect==5 then
        local maximum=cap(hero)
        local spare=math.max(0,requested-math.max(0,maximum-life(hero)))
        if spare>=2 then
            state.blood=math.min(math.floor(maximum/10),state.blood+math.floor(spare/2))
            state.bloodEnd=state.clock+60
        end
    end
end

return M
