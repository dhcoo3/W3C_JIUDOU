--- 哪吒、雷公、铜须。主动技能由原生施法事件启动。
local j = J.Common
local config = JiuDou.module("gameplay.rogue.config")
local rogue = JiuDou.module("gameplay.rogue.state")
local evolution = JiuDou.module("gameplay.evolution.main")
local scale = JiuDou.module("gameplay.combat.skill_damage")
local damage = JiuDou.module("gameplay.combat.damage")
local recovery = JiuDou.module("gameplay.combat.recovery")
local field = JiuDou.module("gameplay.adventure.field")
local monsters = JiuDou.module("gameplay.monster.config")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local cooldown = JiuDou.module("gameplay.skill.cooldown")
local module = {}
local scope, now = nil, 0
local members, order = {}, {}
local clock_step = 0.05
local families = {"Z", "L", "C"}
local empty = {}
local native = {
    fire = [[Abilities\Spells\Other\Incinerate\FireLordDeathExplode.mdl]],
    shot = [[Abilities\Spells\Other\Incinerate\IncinerateBuff.mdl]],
    focus = [[Abilities\Spells\NightElf\FaerieFire\FaerieFireTarget.mdl]],
}
local thunder_fx = {
    aura = [[war3mapModel\jd_leigong_aura.mdx]],
    rune = [[war3mapModel\jd_leigong_rune.mdx]],
    runeHit = [[war3mapModel\jd_leigong_rune_hit.mdx]],
    stormField = [[war3mapModel\jd_leigong_storm_field.mdx]],
    impact = [[Abilities\Weapons\Bolt\BoltImpact.mdl]],
}
local nezha_fx = {
    wind = [[war3mapModel\jd_nezha_airwheel.mdx]],
    fire = [[war3mapModel\jd_nezha_firewheel.mdx]],
    ground = [[war3mapModel\jd_nezha_wind.mdx]],
    funnel = [[war3mapModel\jd_nezha_funnel.mdx]],
    pillar = [[war3mapModel\jd_nezha_flame_pillar.mdx]],
    silk = [[war3mapModel\jd_nezha_damask.mdx]],
    silk_hit = [[war3mapModel\jd_nezha_silk_hit.mdx]],
    r_wave = [[war3mapModel\jd_nezha_r_wave.mdx]],
    r_pulse = [[war3mapModel\jd_nezha_r_pulse.mdx]],
    mark = [[Abilities\Spells\Other\Incinerate\IncinerateBuff.mdl]],
    heal = [[Abilities\Spells\NightElf\Rejuvenation\RejuvenationTarget.mdl]],
}
local wheel_values, burn_values, floor_values = {22,28,34}, {8,10,12}, {24,30,36}
local silk_values, collision_values, ignition_values = {45,55,65}, {80,100,120}, {40,50}
local wind_slow = {}
local blue = {code="CLPB", r=0.26, g=0.70, b=1, core=true}
local blueBranch = {code="CLSB", r=0.32, g=0.78, b=1}
local red = {code="AFOD", r=1, g=0.28, b=0.24, core=true}
local redBranch = {code="AFOD", r=1, g=0.40, b=0.32}
local violet = {code="CLPB", r=0.89, g=0.22, b=1, core=true}
local violetBranch = {code="CLSB", r=0.85, g=0.20, b=1, core=true}
local fall_ticks, jump_ticks, bolt_ticks = 3, 2, 8
local thunder_aura_scale, thunder_aura_height = 2, 96
local lightning_range, lightning_mana = 600, 5
local storm_waves, storm_interval, storm_radius = 4, 1, 660
local storm_target_limit, storm_impact_batch = 20, 7
local storm_visual_tail = 0.6
local invul

local function block(x,y)
    for i,b in ipairs(monsters.BLOCKS) do
        local r = b.region
        if x >= r.minX and x <= r.maxX and y >= r.minY and y <= r.maxY then return i end
    end
    return 0
end

local function kind(unit)
    local gp = JiuDou.gameplay
    if gp.seal and gp.seal.boss and gp.seal.boss.is_boss(unit) then return "boss" end
    local monster = gp.monster and gp.monster.main
    return monster and monster.seal_target(unit)
end

local function valid(s, target)
    if not field.alive(target) or not j.IsUnitEnemy(target, j.GetOwningPlayer(s.hero)) then return false end
    if j.GetUnitAbilityLevel(target, invul) > 0 or j.IsUnitType(target, j.UNIT_TYPE_MAGIC_IMMUNE) then return false end
    local gp = JiuDou.gameplay
    local disaster = gp.adventure and gp.adventure.disaster
    if disaster and disaster.shielded and disaster.shielded(target) then return false end
    local boss = gp.seal and gp.seal.boss
    if boss and boss.is_boss(target) and boss.cap(target,1,s.player) <= 0 then return false end
    return block(j.GetUnitX(s.hero),j.GetUnitY(s.hero)) == block(j.GetUnitX(target),j.GetUnitY(target))
end

-- 同距离用句柄定序；取样先于扣血，死亡回调不会扰动枚举。
local function targets(s, x, y, radius, skip)
    local found = {}
    local group = j.CreateGroup()
    j.GroupEnumUnitsInRange(group, x, y, radius, nil)
    j.ForGroup(group, function()
        local u = j.GetEnumUnit()
        if not (skip and skip[u]) and valid(s, u) then
            local dx,dy = j.GetUnitX(u)-x, j.GetUnitY(u)-y
            found[#found+1] = {u=u, distance=dx*dx+dy*dy}
        end
    end)
    j.DestroyGroup(group)
    table.sort(found,function(a,b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        return j.GetHandleId(a.u) < j.GetHandleId(b.u)
    end)
    return found
end

local function level(s, slot)
    if s.previewSlot == slot then return s.previewLevel end
    return j.GetUnitAbilityLevel(s.hero, s.abilityIds[slot])
end

local function card(s, slot, key)
    local copy = JiuDou.gameplay.skill and JiuDou.gameplay.skill.copy
    local active = copy and copy.slot(s.hero, slot)
    if active and active ~= s.skills[slot] then return 0 end
    local build = rogue.get_by_hero(s.hero)
    local values = build and build.skills[s.skills[slot]]
    return values and values[key] or 0
end

local function power(s, slot)
    local data = config.get_skill_runtime(s.code,s.skills[slot])
    local p = data and data.powerPercent
    return p and p[math.max(1,level(s,slot))] or 100
end

local function active_setting(s, key, fallback)
    local data = config.get_skill_runtime(s.code, s.skills[3])
    return data and data[key] or fallback
end

local function amount(s,slot,hundredths,percent)
    local build = rogue.get_by_hero(s.hero)
    local common = build and build.common.skill_damage_percent or 0
    local multiplier = math.floor(hundredths * power(s,slot) / 100 + 0.5)
    return scale.calculate_hundredth(s.hero, "primary", multiplier, common + (percent or 0))
end

local function fixed_amount(s,hundredths)
    local build = rogue.get_by_hero(s.hero)
    return scale.calculate_hundredth(s.hero,"primary",hundredths,
        build and build.common.skill_damage_percent or 0)
end

-- 仅采信这一次 UnitDamageTarget 的原生受伤回执；免伤或闪避不会误触回血和追击。
local function hit(s,slot,target,value,derived)
    if value <= 0 or not valid(s,target) then return false end
    local check = {target=target,origin="skill."..s.skills[slot]..(derived and ".proc" or "")}
    s.check = check
    damage.deal(s.hero,target,value,nil,check.origin)
    s.check = nil
    return check.landed == true
end

local function next_job(s,slot,delay,callback)
    s.jobs[#s.jobs+1] = {at=now+math.max(1, math.floor(delay / clock_step + 0.5)), run=callback, slot=slot}
end

local function destroy_arc(arc)
    for _,handle in ipairs(arc.handles) do j.DestroyLightning(handle) end
end

local function tint_arc(arc, alpha)
    local style = arc.style
    for i,handle in ipairs(arc.handles) do
        j.SetLightningColor(handle,style.r,style.g,style.b,i==1 and alpha or alpha*0.78)
    end
end

local function clear_bolts(s, slot)
    for index=#s.bolts,1,-1 do
        local arc = s.bolts[index]
        if slot == nil or arc.slot == slot then
            destroy_arc(arc)
            table.remove(s.bolts,index)
        end
    end
end

local function start_arc(s, slot, style, x, y, z, tx, ty, tz, flash, flight, target)
    local fall = j.MoveLightningEx and (flight or fall_ticks) or 0
    local head = fall>0 and 0.14 or 1
    local hx,hy,hz = x+(tx-x)*head,y+(ty-y)*head,z+(tz-z)*head
    local handle = j.AddLightningEx(style.code,true,x,y,z,hx,hy,hz)
    if not handle or handle == 0 then return end
    local handles = {handle}
    -- 沿同一条线叠一层，让原生贴图的半透明亮芯更实。
    if style.core then
        local core = j.AddLightningEx(style.code,true,x,y,z,hx,hy,hz)
        if core and core ~= 0 then handles[2] = core end
    end
    local arc = {handles=handles, slot=slot, style=style, started=now,
        x=x, y=y, z=z, tx=tx, ty=ty, tz=tz, fall=fall, flash=flash, target=target}
    tint_arc(arc,1)
    s.bolts[#s.bolts+1] = arc
    if flash and fall==0 then field.effect(thunder_fx.impact,tx,ty) end
end

local function falling_bolt(s, slot, style, x, y, height, dx, dy, flash, flight, target)
    local z = japi.Z(x, y)
    start_arc(s,slot,style,x+dx,y+dy,z+height,x,y,z+34,flash,flight,target)
end

local function update_bolts(s)
    for index=#s.bolts,1,-1 do
        local arc = s.bolts[index]
        local age = now - arc.started
        if age >= bolt_ticks or arc.target and age<=arc.fall and not valid(s,arc.target) then
            destroy_arc(arc)
            table.remove(s.bolts,index)
        elseif age <= arc.fall then
            if arc.target then
                arc.tx,arc.ty = j.GetUnitX(arc.target),j.GetUnitY(arc.target)
                arc.tz = japi.Z(arc.tx,arc.ty)+34
            end
            local fraction = (age / arc.fall)^1.45
            local x = arc.x+(arc.tx-arc.x)*fraction
            local y = arc.y+(arc.ty-arc.y)*fraction
            local z = arc.z+(arc.tz-arc.z)*fraction
            for _,handle in ipairs(arc.handles) do
                j.MoveLightningEx(handle,true,arc.x,arc.y,arc.z,x,y,z)
            end
            if arc.flash and age == arc.fall then field.effect(thunder_fx.impact,arc.tx,arc.ty) end
        elseif age == bolt_ticks - 1 then
            tint_arc(arc,0.82)
        end
    end
end

local function follow_thunder_aura(s)
    local x,y = j.GetUnitX(s.hero),j.GetUnitY(s.hero)
    if not s.ring then
        local ring = j.AddSpecialEffect(thunder_fx.aura,x,y)
        if not ring or ring == 0 then return end
        s.ring = ring
        JiuDou.platform.effect.set_size(ring,thunder_aura_scale)
    end
    -- 保留模型的自转，独立跟随单位躯干，避免跟随脚底或攻击动画的骨骼倾斜。
    japi.YD_SetEffectXY(s.ring,x,y)
    japi.YD_SetEffectZ(s.ring,japi.Z(x,y)+j.GetUnitFlyHeight(s.hero)+thunder_aura_height)
end

local function clear_focus(s)
    if s.focusFx then j.DestroyEffect(s.focusFx) end
    s.focusFx, s.focus, s.focusUntil = nil, nil, 0
end

local function mark_focus(s, target)
    clear_focus(s)
    if not valid(s, target) then return end
    s.focus, s.focusUntil = target, now + math.ceil(active_setting(s,"markSeconds",4)/clock_step)
    if s.key == "L" then
        s.focusFx = j.AddSpecialEffectTarget(thunder_fx.rune, target, "origin")
    else
        s.focusFx = j.AddSpecialEffectTarget(native.focus, target, "overhead")
    end
end

local function fire_shape(s)
    local radius,limit=180+card(s,1,"radius_add"),8+card(s,1,"target_add")
    if evolution.branch(s.hero,s.code)==1 then
        radius=radius+70+card(s,1,"z_wide")
        limit=limit+2+card(s,1,"z_count")
    end
    return radius,limit
end

function module.nezha_r_aim_radius(hero)
    local state=members[hero] and members[hero].Z
    return state and 250+card(state,4,"blast_radius")
end

local function fire_healing(s)
    return math.floor(scale.get_attribute_value(s.hero,"primary")*(40+card(s,2,"heal_add"))*power(s,2)/10000)
end

local function fire_hit(s,slot,u,value,heal)
    if not hit(s,slot,u,value) then return false end
    if field.alive(u) then
        local mark=s.ignited[u]
        if not mark then
            mark={fx=j.AddSpecialEffectTarget(nezha_fx.mark,u,"overhead")}
            s.ignited[u]=mark
        end
        mark.ends=now+80
    end
    if heal and level(s,2)>0 and now>=s.healAt then
        recovery.apply_fixed(s.hero,fire_healing(s),"skill.A0Z2",s.hero)
        s.healAt=now+math.ceil((3-card(s,2,"heal_cd")/100)/clock_step)
        field.effect(nezha_fx.heal,j.GetUnitX(s.hero),j.GetUnitY(s.hero))
    end
    return true
end

local function remove_ignition(s,u)
    local mark=s.ignited[u]
    if mark.fx then j.DestroyEffect(mark.fx) end
    s.ignited[u]=nil
end

local function fire_effect(model,x,y,size)
    local fx=j.AddSpecialEffect(model,x,y)
    if not fx or fx==0 then return end
    JiuDou.platform.effect.set_size(fx,size)
    return fx
end

local function burst_effect(s,model,x,y,size,alpha,lifetime)
    local fx=fire_effect(model,x,y,size)
    if fx then
        local set_alpha=JiuDou.platform.effect.set_alpha
        if set_alpha then set_alpha(fx,alpha) end
        s.fireEffects[#s.fireEffects+1]={fx=fx,ends=now+lifetime}
    end
end

local function hide_wind_effect(fx)
    if not fx then return end
    local set_alpha=JiuDou.platform.effect.set_alpha
    if set_alpha then set_alpha(fx,0) end
    japi.YD_SetEffectZ(fx,-2048)
    j.DestroyEffect(fx)
end

local function hide_wheel_landing(wheel)
    hide_wind_effect(wheel.marker)
    hide_wind_effect(wheel.funnel)
    hide_wind_effect(wheel.pillar)
    wheel.marker,wheel.funnel,wheel.pillar=nil,nil,nil
end

local function clear_wheels(s)
    local wheel=s.wheel
    if not wheel then return end
    hide_wheel_landing(wheel)
    for _,arm in ipairs(wheel.arms) do if arm.fx then j.DestroyEffect(arm.fx) end end
    s.wheel=nil
end

local function clear_fire(s)
    clear_wheels(s)
    for u in pairs(s.ignited or empty) do remove_ignition(s,u) end
    for _,fx in ipairs(s.fireEffects or empty) do j.DestroyEffect(fx.fx) end
    s.ignited,s.burns,s.fireEffects={},{},{}
    s.fireRegion=block(j.GetUnitX(s.hero),j.GetUnitY(s.hero))
end

local function slow_wind(u)
    if not j.GetUnitMoveSpeed or not field.alive(u) then return end
    local speed=j.GetUnitMoveSpeed(u)
    local slow=wind_slow[u]
    if not slow or slow.applied~=speed then
        slow={base=speed}
        wind_slow[u]=slow
        j.SetUnitMoveSpeed(u,0.7*speed)
        slow.applied=j.GetUnitMoveSpeed(u)
    end
    slow.ends=now+25
end

local function expire_wind(clear)
    for u,slow in pairs(wind_slow) do
        if clear or slow.ends<=now or not field.alive(u) then
            if field.alive(u) and j.GetUnitMoveSpeed(u)==slow.applied then j.SetUnitMoveSpeed(u,slow.base) end
            wind_slow[u]=nil
        end
    end
end

local function cast_wheels(s,x,y)
    clear_wheels(s)
    local hx,hy=j.GetUnitX(s.hero),j.GetUnitY(s.hero)
    local dx,dy=x-hx,y-hy
    local dist=math.sqrt(dx*dx+dy*dy)
    local nx,ny=0,1
    if dist>0 then nx,ny=-dy/dist,dx/dist end
    if dist>550 then dx,dy=dx*550/dist,dy*550/dist end
    local q=level(s,1)
    local radius,limit=fire_shape(s)
    s.wheel={sx=hx,sy=hy,x=hx+dx,y=hy+dy,dx=dx,dy=dy,nx=nx,ny=ny,at=now,
        bow=math.min(128,dist*0.31),radius=radius,limit=limit,
        hit=fixed_amount(s,wheel_values[q]),burn=fixed_amount(s,burn_values[q]),
        floor=fixed_amount(s,floor_values[q]),arms={
            {side=1,fx=fire_effect(nezha_fx.wind,hx,hy,1),seen={},hits=0},
            {side=-1,fx=fire_effect(nezha_fx.fire,hx,hy,1),seen={},hits=0},
        }}
end

local function wheel_hit(s,wheel,arm,x,y)
    if arm.hits>=wheel.limit then return end
    local list=targets(s,x,y,60,arm.seen)
    for i=1,math.min(wheel.limit-arm.hits,#list) do
        local u=list[i].u
        arm.seen[u],arm.hits=true,arm.hits+1
        if fire_hit(s,1,u,wheel.hit,true) then
            if arm.side==1 then
                slow_wind(u)
            elseif field.alive(u) then
                local burn=s.burns[u] or {next=now+20}
                burn.ends,burn.damage=now+40,wheel.burn
                s.burns[u]=burn
            end
        end
    end
end

local function wheel_floor(s,wheel)
    local list=targets(s,wheel.x,wheel.y,wheel.radius)
    local count,last=0,nil
    for i=1,math.min(wheel.limit,#list) do
        local u=list[i].u
        local extra=i==1 and evolution.branch(s.hero,s.code)==2 and fixed_amount(s,card(s,1,"z_focus")) or 0
        if fire_hit(s,1,u,wheel.floor+extra,true) then count,last=count+1,u end
    end
    if count>=3 and card(s,1,"z_spill")>0 then hit(s,1,last,math.floor(wheel.floor/2),true) end
end

local function place_wheel_fx(wheel,arm,x,y,t,returning,landed)
    if not arm.fx then return end
    -- Only the display separates the wheels at the landing point.
    if landed then
        x,y=x+wheel.nx*arm.side*36,y+wheel.ny*arm.side*36
    end
    japi.YD_SetEffectXY(arm.fx,x,y)
    japi.YD_SetEffectZ(arm.fx,japi.Z(x,y)+34+(arm.side==1 and 8 or 0))
    if not japi.YD_EffectMatRotateZ then return end
    local slope=math.pi*math.cos(math.pi*t)*wheel.bow*arm.side
    local vx,vy=wheel.dx+wheel.nx*slope,wheel.dy+wheel.ny*slope
    if returning then vx,vy=-vx,-vy end
    local heading=math.deg(math.atan(vy,vx))
    japi.YD_EffectMatRotateZ(arm.fx,heading-(arm.heading or 0))
    arm.heading=heading
end

local function tick_wheels(s)
    local wheel=s.wheel
    if not wheel then return end
    local age=now-wheel.at
    if age<=10 or age>50 then
        local t=age<=10 and age/10 or 1-(age-50)/10
        for _,arm in ipairs(wheel.arms) do
            local side=math.sin(math.pi*t)*wheel.bow*arm.side
            local x,y=wheel.sx+wheel.dx*t+wheel.nx*side,wheel.sy+wheel.dy*t+wheel.ny*side
            place_wheel_fx(wheel,arm,x,y,t,age>50,age==10)
            wheel_hit(s,wheel,arm,x,y)
        end
        if t<=0 then clear_wheels(s) end
    end
    if age==10 then
        wheel.onGround=true
        wheel.marker=fire_effect(nezha_fx.ground,wheel.x,wheel.y,wheel.radius/205)
        -- The columns share the marker, with an offset to keep both silhouettes visible.
        local offset_x,offset_y=wheel.nx*58-wheel.ny*76,wheel.ny*58+wheel.nx*76
        wheel.funnel=fire_effect(nezha_fx.funnel,wheel.x+offset_x,wheel.y+offset_y,1)
        wheel.pillar=fire_effect(nezha_fx.pillar,wheel.x-offset_x,wheel.y-offset_y,0.88)
        if wheel.pillar and JiuDou.platform.effect.set_alpha then
            JiuDou.platform.effect.set_alpha(wheel.pillar,205)
        end
    elseif age>=20 and age<=50 and age%10==0 then
        wheel_floor(s,wheel)
        if age==50 then
            wheel.onGround=false
            hide_wheel_landing(wheel)
            for _,arm in ipairs(wheel.arms) do arm.seen,arm.hits={},0 end
        end
    end
end

local function push_enemy(u,dx,dy,region,distance_limit)
    local x,y=j.GetUnitX(u),j.GetUnitY(u)
    local distance=0
    while distance<distance_limit do
        distance=math.min(distance+20,distance_limit)
        local tx,ty=x+dx*distance,y+dy*distance
        if block(tx,ty)~=region or j.IsTerrainPathable(tx,ty,j.PATHING_TYPE_WALKABILITY) then break end
        j.SetUnitX(u,tx)
        j.SetUnitY(u,ty)
    end
end

local function cast_silk(s,x,y)
    local hx,hy=j.GetUnitX(s.hero),j.GetUnitY(s.hero)
    local dx,dy=x-hx,y-hy
    local distance=math.sqrt(dx*dx+dy*dy)
    if distance<1 then return end
    dx,dy=dx/distance,dy/distance
    local reach,half=650,85
    local silk=fire_effect(nezha_fx.silk,hx,hy,1)
    if silk then
        japi.YD_SetEffectZ(silk,japi.Z(hx,hy))
        local rotate=JiuDou.platform.effect.rotate_z
        if rotate then rotate(silk,math.deg(math.atan(dy,dx))) end
        s.fireEffects[#s.fireEffects+1]={fx=silk,ends=now+10}
    end
    local n,q=0,level(s,3)
    local value=fixed_amount(s,silk_values[q]+card(s,3,"ignite_add"))
    for _,row in ipairs(targets(s,hx+dx*reach/2,hy+dy*reach/2,reach/2+half)) do
        local u=row.u
        local ux,uy=j.GetUnitX(u)-hx,j.GetUnitY(u)-hy
        local along=ux*dx+uy*dy
        if along>=0 and along<=reach and math.abs(ux*dy-uy*dx)<=half then
            n=n+1
            if fire_hit(s,3,u,value,false) and valid(s,u) then
                local tag=kind(u)
                if tag~="boss" and tag~="elite" and not j.IsUnitType(u,j.UNIT_TYPE_HERO)
                    and not j.IsUnitType(u,j.UNIT_TYPE_STRUCTURE) then
                    push_enemy(u,dx,dy,s.fireRegion,active_setting(s,"pushDistance",180))
                end
            end
            if n==8 then break end
        end
    end
    local wheel=s.wheel
    if not wheel or not wheel.onGround then return end
    local ux,uy=wheel.x-hx,wheel.y-hy
    local along=ux*dx+uy*dy
    if along<0 or along>reach or math.abs(ux*dy-uy*dx)>half then return end
    burst_effect(s,nezha_fx.silk_hit,wheel.x,wheel.y,1,230,8)
    value=fixed_amount(s,collision_values[q]+card(s,3,"ignite_blast"))
    local list=targets(s,wheel.x,wheel.y,220)
    for i=1,math.min(8,#list) do fire_hit(s,3,list[i].u,value,true) end
end

local function center_blast(s,value,echo)
    local x,y=j.GetUnitX(s.hero),j.GetUnitY(s.hero)
    burst_effect(s,nezha_fx.r_wave,x,y,(250+card(s,4,"blast_radius"))/246,echo and 152 or 225,8)
    local list=targets(s,x,y,250+card(s,4,"blast_radius"))
    for i=1,math.min(8,#list) do hit(s,4,list[i].u,value,echo) end
end

local function ignition_pulse(s,centers,value)
    local hit_once={}
    for _,center in ipairs(centers) do
        local x,y=j.GetUnitX(center.u),j.GetUnitY(center.u)
        if block(x,y)~=s.fireRegion or (j.GetUnitTypeId and j.GetUnitTypeId(center.u)==0) then
            x,y=center.x,center.y
        end
        center.x,center.y=x,y
        burst_effect(s,nezha_fx.r_pulse,x,y,1,175,8)
        for _,row in ipairs(targets(s,x,y,180,hit_once)) do
            hit_once[row.u]=true
            hit(s,4,row.u,value,true)
        end
    end
end

local function cast_fire_r(s)
    local x,y=j.GetUnitX(s.hero),j.GetUnitY(s.hero)
    local centers={}
    for _,row in ipairs(targets(s,x,y,650)) do
        local u=row.u
        local mark=s.ignited[u]
        if mark and mark.ends>now then
            centers[#centers+1]={u=u,x=j.GetUnitX(u),y=j.GetUnitY(u)}
            remove_ignition(s,u)
            if #centers==8 then break end
        end
    end
    local value=amount(s,4,200+card(s,4,"blast_add"))
    center_blast(s,value,false)
    if #centers>0 then
        local ignition=ignition_values[level(s,4)]
        if evolution.branch(s.hero,s.code)==2 and card(s,1,"z_brand")>0 then ignition=ignition+10 end
        local extra=fixed_amount(s,ignition)
        for _,delay in ipairs({0.25,0.85}) do
            next_job(s,4,delay,function() ignition_pulse(s,centers,extra) end)
        end
    end
    if evolution.awakened(s.hero,s.code) then
        next_job(s,4,1,function() center_blast(s,math.floor(value/2),true) end)
    end
end

local function tick_fire(s)
    if block(j.GetUnitX(s.hero),j.GetUnitY(s.hero))~=s.fireRegion then
        clear_fire(s)
        s.jobs={}
    end
    for u,mark in pairs(s.ignited) do
        if mark.ends<=now or not field.alive(u) then remove_ignition(s,u) end
    end
    local due={}
    for u,burn in pairs(s.burns) do
        if burn.ends<now or not field.alive(u) then s.burns[u]=nil
        elseif burn.next<=now then due[#due+1]=u end
    end
    table.sort(due,function(a,b) return j.GetHandleId(a)<j.GetHandleId(b) end)
    for _,u in ipairs(due) do
        local burn=s.burns[u]
        burn.next=now+20
        hit(s,1,u,burn.damage,true)
    end
    for i=#s.fireEffects,1,-1 do
        local fx=s.fireEffects[i]
        if fx.ends<=now then
            j.DestroyEffect(fx.fx)
            table.remove(s.fireEffects,i)
        end
    end
    tick_wheels(s)
end

local function lightning_target(s,x,y,radius)
    local limit=radius*radius
    if s.focus and now<s.focusUntil and valid(s,s.focus) then
        local dx,dy=j.GetUnitX(s.focus)-x,j.GetUnitY(s.focus)-y
        if dx*dx+dy*dy<=limit then return s.focus end
    end
    local list=targets(s,x,y,radius)
    local boss,elite,first
    for _,v in ipairs(list) do
        if v.distance>limit then break end
        if v.u==s.target then return v.u end
        first=first or v.u
        local tag=kind(v.u)
        if tag=="boss" and not boss then boss=v.u end
        if tag=="elite" and not elite then elite=v.u end
    end
    return boss or elite or first
end

local function q_arc(s,target,is_jump)
    local x,y = j.GetUnitX(target),j.GetUnitY(target)
    if is_jump then
        falling_bolt(s,1,blueBranch,x,y,460,49,88,true,jump_ticks,target)
    else
        falling_bolt(s,1,blue,x,y,610,-55,78,true,fall_ticks,target)
        falling_bolt(s,1,blueBranch,x,y,490,106,42,false,fall_ticks,target)
    end
end

local function tail_bolt(s,target)
    if not valid(s,target) then return end
    local x,y = j.GetUnitX(target),j.GetUnitY(target)
    if not hit(s,2,target,amount(s,2,40+card(s,2,"tail_add"))) then return end
    falling_bolt(s,2,red,x,y,570,-52,88,true)
    falling_bolt(s,2,redBranch,x,y,500,107,53,false)
end

local function q_contact(s,ticks,callback)
    if j.MoveLightningEx then next_job(s,1,ticks*clock_step,callback)
    else callback() end
end

local function drum(s, target, x, y, tag, derived)
    if target ~= s.focus then field.effect(thunder_fx.runeHit,x,y) end
    if tag=="boss" or tag=="elite" then
        hit(s,3,target,amount(s,3,40+card(s,3,"elite_add")),derived)
    else
        local value=amount(s,3,20)
        local landed=hit(s,3,target,value,derived)
        local around=targets(s,x,y,140+card(s,3,"shock_radius"),{[target]=true})
        for i=1,math.min(landed and 2 or 3,#around) do hit(s,3,around[i].u,value,true) end
    end
end

local function clear_storm(s)
    local storm = s.storm
    if not storm then return end
    s.storm = nil
    clear_bolts(s,4)
    if storm.fx and storm.fx~=0 then
        local api = JiuDou.runtime and JiuDou.runtime.japi
        if api and api.DzSetEffectVisible then api.DzSetEffectVisible(storm.fx,false) end
        j.DestroyEffect(storm.fx)
    end
end

local function in_storm(storm, target)
    local dx,dy = j.GetUnitX(target)-storm.x,j.GetUnitY(target)-storm.y
    return dx*dx+dy*dy<=storm_radius^2
end

local function wave_damage(total, wave)
    return math.floor(total*wave/storm_waves)-math.floor(total*(wave-1)/storm_waves)
end

local function storm_hit(s, target, value, derived, impacts)
    local x,y = j.GetUnitX(target),j.GetUnitY(target)
    if hit(s,4,target,value,derived) then impacts[#impacts+1]={x=x,y=y} end
end

local function storm_impacts(s, storm, impacts)
    for first=1,#impacts,storm_impact_batch do
        if s.storm~=storm then return end
        local last=math.min(first+storm_impact_batch-1,#impacts)
        local function show()
            if s.storm~=storm then return end
            for i=first,last do
                local point=impacts[i]
                local dx = (i%3-1)*40
                falling_bolt(s,4,violetBranch,point.x,point.y,430,dx,60,true)
            end
        end
        if first==1 then show()
        else next_job(s,4,clock_step*((first-1)//storm_impact_batch),show) end
    end
end

local function storm_wave(s, storm, wave)
    if s.storm~=storm then return end
    local height = wave==storm_waves and 715 or 610
    falling_bolt(s,4,violet,storm.x,storm.y,height,-78,103,true)
    falling_bolt(s,4,violetBranch,storm.x,storm.y,height-85,120,62,false)
    falling_bolt(s,4,violetBranch,storm.x,storm.y,height-150,-124,-36,false)
    local other = targets(s,storm.x,storm.y,storm_radius,storm.primary and {[storm.primary]=true})
    local impacts, available = {}, storm.targetLimit
    if valid(s,storm.primary) and in_storm(storm,storm.primary) then
        storm_hit(s,storm.primary,wave_damage(storm.primaryDamage,wave),false,impacts)
        available=available-1
    end
    local value = wave_damage(storm.sideDamage,wave)
    for i=1,math.min(available,#other) do
        local entry = other[i]
        if s.storm~=storm or entry.distance>storm_radius^2 then break end
        storm_hit(s,entry.u,value,true,impacts)
    end
    -- 伤害同帧结算，落雷保留命中时的位置并分批亮起。
    storm_impacts(s,storm,impacts)
end

local function storm_awakened(s, storm)
    if s.storm~=storm then return end
    local impacts={}
    if storm.boss then
        if valid(s,storm.primary) and in_storm(storm,storm.primary) then
            storm_hit(s,storm.primary,storm.awakenedDamage,true,impacts)
        end
    else
        local nearby = targets(s,storm.x,storm.y,storm_radius)
        for i=1,math.min(4,#nearby) do
            if s.storm~=storm or nearby[i].distance>storm_radius^2 then break end
            storm_hit(s,nearby[i].u,storm.awakenedDamage,true,impacts)
        end
    end
    storm_impacts(s,storm,impacts)
end

local function start_storm(s)
    clear_storm(s)
    local x,y = j.GetUnitX(s.hero),j.GetUnitY(s.hero)
    local target = lightning_target(s,x,y,storm_radius)
    local storm = {x=x,y=y,region=block(x,y),primary=target,boss=target and kind(target)=="boss",
        primaryDamage=amount(s,4,300+card(s,4,"storm_add")),sideDamage=amount(s,4,100),
        targetLimit=storm_target_limit+card(s,4,"storm_targets"),fx=j.AddSpecialEffect(thunder_fx.stormField,x,y)}
    s.storm = storm
    for wave=2,storm_waves do
        next_job(s,4,(wave-1)*storm_interval,function() storm_wave(s,storm,wave) end)
    end
    if evolution.awakened(s.hero, s.code) then
        storm.awakenedDamage=amount(s,4,150)
        next_job(s,4,0.6,function() storm_awakened(s,storm) end)
    end
    next_job(s,4,(storm_waves-1)*storm_interval+storm_visual_tail,function()
        if s.storm==storm then clear_storm(s) end
    end)
    storm_wave(s,storm,1)
end

local function lightning(s)
    local mana = j.GetUnitState(s.hero,j.UNIT_STATE_MANA)
    if mana<lightning_mana then return end
    local target = lightning_target(s,j.GetUnitX(s.hero),j.GetUnitY(s.hero),lightning_range)
    if not target then return end
    j.SetUnitState(s.hero,j.UNIT_STATE_MANA,mana-lightning_mana)
    local launched = now
    local region = block(j.GetUnitX(s.hero),j.GetUnitY(s.hero))
    local branch = evolution.branch(s.hero, s.code)
    local main = 100 + card(s,1,"main_add")
    if branch==2 then main=main+50+card(s,1,"l_focus") end
    local main_damage = amount(s,1,main)
    local jump = amount(s,1,50+card(s,1,"l_jump"))
    local span = 220 + card(s,1,"jump_range") + card(s,1,"l_span")
    local tail_delay = level(s,2)>0 and 0.4-card(s,2,"tail_speed")/100
    local function still_casting()
        return field.alive(s.hero) and level(s,1)>0 and block(j.GetUnitX(s.hero),j.GetUnitY(s.hero))==region
    end
    q_arc(s,target,false)
    q_contact(s,fall_ticks,function()
        if not still_casting() or not valid(s,target) then return end
        local x,y = j.GetUnitX(target),j.GetUnitY(target)
        local tag = kind(target)
        if not hit(s,1,target,main_damage) then return end
        if level(s,3)>0 then drum(s,target,x,y,tag,true) end

        local seen,jumps = {[target]=true},{}
        for _=1,branch==1 and 3 or 1 do
            local nearby = targets(s,x,y,span,seen)
            if #nearby==0 then break end
            local u=nearby[1].u
            x,y=j.GetUnitX(u),j.GetUnitY(u)
            seen[u]=true
            jumps[#jumps+1]=u
            q_arc(s,u,true)
        end
        local function finish()
            if not still_casting() then return end
            local last,count = target,1
            for _,u in ipairs(jumps) do
                if not hit(s,1,u,jump,true) then break end
                last,count=u,count+1
            end
            if count>=3 and card(s,1,"l_fork")>0 then hit(s,1,last,math.floor(jump/2),true) end
            if count==1 and card(s,1,"l_solo")>0 then hit(s,1,target,amount(s,1,50),true) end
            if tail_delay and level(s,2)>0 then
                -- 连跳最多用到疾响的最早追击帧，W 始终从 Q 起手计时。
                local remaining = launched+math.floor(tail_delay/clock_step+0.5)-now
                if remaining>0 then next_job(s,2,remaining*clock_step,function() tail_bolt(s,last) end)
                else tail_bolt(s,last) end
            end
        end
        if #jumps>0 then q_contact(s,jump_ticks,finish)
        else finish() end
    end)
end

local function gunshot(s,report)
    if level(s,1)==0 then return end
    local target=report.target
    local branch=evolution.branch(s.hero, s.code)
    local locked=branch==1
    local mobile=branch==2
    local fatal=j.GetUnitState(target,j.UNIT_STATE_LIFE)<=report.amount
    s.shots=s.shots+1
    if s.shots==1 then s.sameTarget=target
    elseif target~=s.sameTarget then s.sameTarget=nil end
    if s.shots<3 then
        if s.boosts>0 then
            s.boosts=s.boosts-1
            local bonus=mobile and (30+card(s,1,"c_fast")) or 18
            hit(s,2,target,amount(s,2,bonus+card(s,2,"rapid_add"),card(s,2,"rapid_percent")))
            if card(s,1,"c_flash")>0 then
                local near=targets(s,j.GetUnitX(target),j.GetUnitY(target),200,{[target]=true})
                if near[1] then hit(s,2,near[1].u,amount(s,2,40)) end
            end
        end
        if mobile and fatal then s.boosts=2 end
        return
    end
    local marked = s.focus==target and now<s.focusUntil
    local same = s.sameTarget==target or marked
    s.shots,s.sameTarget=0,nil
    if fatal then
        if mobile then s.boosts=2 end
        return
    end
    local value=amount(s,1,115+card(s,1,"heavy_add"),card(s,1,"heavy_percent")+card(s,1,"c_lead"))
    local tag=kind(target)
    if same and (locked or level(s,3)>0) then
        local bonus=(locked and 80+card(s,1,"c_same") or 55)+card(s,3,"same_add")
        if (tag=="boss" or tag=="elite") and card(s,1,"c_pierce")>0 then bonus=bonus+50 end
        value=value+amount(s,3,bonus,card(s,3,"same_percent"))
    end
    field.effect(native.shot,j.GetUnitX(target),j.GetUnitY(target))
    if not hit(s,1,target,value) then return end
    if marked then clear_focus(s) end
    if mobile or level(s,2)>0 then s.boosts=2 end
end

local function aim_shot(s,target)
    if not hit(s,3,target,amount(s,3,active_setting(s,"shotMultiplierHundredth",60))) then return end
    field.effect(native.shot,j.GetUnitX(target),j.GetUnitY(target))
    if level(s,1)>0 and s.shots<2 then
        if s.shots==0 then s.sameTarget=target
        elseif s.sameTarget~=target then s.sameTarget=nil end
        s.shots=s.shots+1
    end
    mark_focus(s,target)
end

local function siege_shot(s,target)
    if not valid(s,target) then return end
    local tag=kind(target)
    field.effect(native.fire,j.GetUnitX(target),j.GetUnitY(target))
    if hit(s,4,target,amount(s,4,200+card(s,4,"siege_add"))) and evolution.awakened(s.hero, s.code)
        and (tag=="boss" or tag=="elite") then
        next_job(s,4,0.6,function() hit(s,4,target,amount(s,4,75),true) end)
    end
end

local function apply_range(s,desired)
    if s.rangeBonus==desired then return end
    local api=JiuDou.runtime.japi
    local state=j.ConvertUnitState(0x16)
    local get=api.GetUnitState or j.GetUnitState
    local set=api.SetUnitState or j.SetUnitState
    local current=get(s.hero,state)
    if type(current)=="number" and current>0 and set then
        set(s.hero,state,current-s.rangeBonus+desired)
        s.rangeBonus=desired
    end
end

local function reduce_cooldown(s,seconds)
    local percent=cooldown.percent(s.hero)
    if seconds<=0 and percent<=0 then return end
    -- 施法效果回调时，原生施法尚未启动冷却。
    next_job(s,4,clock_step,function()
        cooldown.reduce_native(s.hero,s.abilityIds[4],percent,seconds)
    end)
end

local function reset(s)
    clear_focus(s)
    clear_storm(s)
    clear_bolts(s)
    if s.key=="Z" then clear_fire(s) end
    s.target,s.sameTarget=nil,nil
    s.shots,s.boosts,s.healAt=0,0,0
    s.pulseAt=now+40
    s.jobs={}
    if s.ring then j.DestroyEffect(s.ring); s.ring=nil end
end

local function tick()
    now=now+1
    expire_wind(false)
    for _,s in ipairs(order) do
        if field.alive(s.hero) then
            if #s.bolts>0 then update_bolts(s) end
            if s.key=="Z" then tick_fire(s) end
            if s.storm and s.storm.region~=block(j.GetUnitX(s.hero),j.GetUnitY(s.hero)) then clear_storm(s) end
            if s.focus and (now>=s.focusUntil or now%5==0 and not valid(s,s.focus)) then clear_focus(s) end
            -- 任务在同一帧内按登记顺序执行，避免多人同步与叠加回声的顺序依赖句柄。
            if #s.jobs>0 then
                local old=s.jobs
                s.jobs={}
                for _,job in ipairs(old) do
                    if job.at<=now then job.run() else s.jobs[#s.jobs+1]=job end
                end
            end
            if s.key=="C" then
                if now%5==0 then apply_range(s,card(s,1,"c_range")) end
            elseif s.key=="L" and level(s,1)>0 then
                follow_thunder_aura(s)
                if now>=s.pulseAt then
                    lightning(s)
                    s.pulseAt=now+40
                end
            elseif s.key=="L" and s.ring then
                j.DestroyEffect(s.ring)
                s.ring=nil
            end
        elseif s.storm then
            clear_storm(s)
        end
    end
end

local function listen(event,cb)
    local token=JiuDou.core.events.on(event,cb)
    scope:own(function() JiuDou.core.events.off(token) end)
end

local function register(results, events, action)
    local trigger=j.CreateTrigger()
    JiuDou.core.resource.trigger(scope,trigger)
    for _,result in ipairs(results) do
        if members[result.unit] then
            for _,event in ipairs(events) do j.TriggerRegisterUnitEvent(trigger,result.unit,event) end
        end
    end
    j.TriggerAddAction(trigger,action)
end

function module.start(results, borrowing)
    if scope then return false end
    results = results or {}
    invul=projector.rawcode_to_integer("Avul")
    for _,result in ipairs(results) do
        if result.unit and result.hero then
            local states = {}
            for _, key in ipairs(families) do
                local code = "H0"..key.."0"
                if borrowing or result.hero.rawcode==code then
                    local s={hero=result.unit,player=result.playerId,code=code,
                        key=key,skills={},abilityIds={},rangeBonus=0,bolts={}}
                    for i=1,4 do
                        s.skills[i]="A0"..key..i
                        s.abilityIds[i]=projector.rawcode_to_integer(s.skills[i])
                    end
                    reset(s)
                    order[#order+1],states[#states+1]=s,s
                    states[key]=s
                end
            end
            if #states>0 then members[result.unit] = states end
        end
    end
    if #order==0 then return false end
    scope=JiuDou.core.lifecycle.acquire("rogue.skills.trio",function()
        for _,s in ipairs(order) do
            reset(s)
            if s.key=="C" then apply_range(s,0) end
        end
        expire_wind(true)
        scope,now,order,members=nil,0,{},{}
    end)
    local attack,smart=j.OrderId("attack"),j.OrderId("smart")
    local move,stop,hold=j.OrderId("move"),j.OrderId("stop"),j.OrderId("holdposition")
    register(results,{j.EVENT_UNIT_ISSUED_TARGET_ORDER,j.EVENT_UNIT_ISSUED_POINT_ORDER,j.EVENT_UNIT_ISSUED_ORDER},function()
        local hero = j.GetTriggerUnit()
        local issued=j.GetIssuedOrderId()
        if issued==attack or issued==smart then
            local target=j.GetOrderTargetUnit()
            local enemy = field.alive(target) and j.IsUnitEnemy(target,j.GetOwningPlayer(hero)) and target or nil
            for _,s in ipairs(members[hero] or empty) do s.target=enemy end
        elseif issued==move or issued==stop or issued==hold then
            for _,s in ipairs(members[hero] or empty) do s.target=nil end
        end
    end)
    local function cast(s, ability)
        if s.key=="Z" then
            if block(j.GetUnitX(s.hero),j.GetUnitY(s.hero))~=s.fireRegion then
                clear_fire(s)
                s.jobs={}
            end
            if ability==s.abilityIds[1] then
                cast_wheels(s,j.GetSpellTargetX(),j.GetSpellTargetY())
            elseif ability==s.abilityIds[3] then
                cast_silk(s,j.GetSpellTargetX(),j.GetSpellTargetY())
            elseif ability==s.abilityIds[4] then
                cast_fire_r(s)
                reduce_cooldown(s,card(s,1,"z_recast"))
            end
            return
        end
        if ability==s.abilityIds[3] then
            local target=j.GetSpellTargetUnit()
            if not valid(s,target) then return end
            if s.key=="L" then
                mark_focus(s,target)
                drum(s,target,j.GetUnitX(target),j.GetUnitY(target),kind(target))
            else
                aim_shot(s,target)
            end
        elseif ability==s.abilityIds[4] then
            if s.key=="L" then
                start_storm(s)
                reduce_cooldown(s,card(s,1,"l_recast"))
            else
                siege_shot(s,j.GetSpellTargetUnit())
                reduce_cooldown(s,card(s,4,"siege_cd"))
            end
        end
    end
    register(results,{j.EVENT_UNIT_SPELL_EFFECT},function()
        local hero, ability = j.GetTriggerUnit(), j.GetSpellAbilityId()
        if not field.alive(hero) or j.GetUnitAbilityLevel(hero, ability) <= 0 then return end
        for _,s in ipairs(members[hero] or empty) do cast(s, ability) end
    end)
    register(results,{j.EVENT_UNIT_DEATH},function()
        for _,s in ipairs(members[j.GetTriggerUnit()] or empty) do reset(s) end
    end)
    listen("combat.damage",function(report)
        for _,s in ipairs(members[report.source] or empty) do
            local check=s.check
            if check and check.target==report.target and check.origin==report.origin
                and report.kind=="native" and report.amount>0 then check.landed=true end
        end
    end)
    listen("combat.basic_hit",function(report)
        local states=members[report.source]
        if not states or not field.alive(report.source) then return end
        for _,s in ipairs(states) do
            if not valid(s,s.target) then s.target=report.target end
            if s.key=="C" then gunshot(s,report) end
        end
    end)
    listen("evolution.training.changed",function(change)
        for _,s in ipairs(members[change.hero] or empty) do reset(s) end
    end)
    listen("skill.copy_switched",function(change)
        local states = members[change.hero]
        local s = states and states[change.from:sub(3,3)]
        if not s or change.from:sub(1,2) ~= "A0" then return end
        local slot = tonumber(change.from:sub(4,4))
        if slot == 1 then
            if s.key=="Z" then clear_wheels(s); s.burns={} end
            if s.ring then j.DestroyEffect(s.ring); s.ring=nil end
            s.shots,s.boosts,s.sameTarget=0,0,nil
            s.pulseAt=now+40
            if s.key == "C" then apply_range(s,0) end
        elseif slot == 2 then
            s.boosts,s.healAt=0,0
        elseif slot == 3 then
            clear_focus(s)
        elseif slot == 4 then
            clear_storm(s)
        end
        clear_bolts(s,slot)
        for index = #s.jobs, 1, -1 do
            if s.jobs[index].slot == slot then table.remove(s.jobs,index) end
        end
    end)
    JiuDou.core.timer.every(clock_step,tick,scope)
    return true
end

-- 预览逐级覆盖正在查看的技能等级，其它联动技能仍用英雄已学等级。
local function fire_preview(s,slot,p,add)
    local rank=math.max(1,level(s,slot))
    if slot==1 then
        add("每轮直击",fixed_amount(s,wheel_values[rank]))
        add("燃烧每秒",fixed_amount(s,burn_values[rank]))
        add("落点每跳",fixed_amount(s,floor_values[rank]))
        p.range,p.area,p.cooldown=550,fire_shape(s),5
        p.description="双轮分路飞出，风轮减速，火轮燃烧。会合后持续伤害 2 秒，再分路返回并再次伤敌。实击挂点火 4 秒。"
    elseif slot==2 then
        add("每次回复",fire_healing(s))
        p.cooldown=3-card(s,2,"heal_cd")/100
        p.description="双轮去程、落点、返程以及混天绫引爆实际伤敌时回血，共用回复间隔。"
    elseif slot==3 then
        add("绫击",fixed_amount(s,silk_values[rank]+card(s,3,"ignite_add")))
        add("打中标记爆炸",fixed_amount(s,collision_values[rank]+card(s,3,"ignite_blast")))
        p.range,p.area,p.cooldown,p.mana_cost=650,220,7,6
        p.description="直线伤敌并击退杂兵 180。绫线打中落地双轮时引发一次爆炸，双轮继续灼烧并按时返回。实击挂点火 4 秒。"
    else
        add("自身爆轮",amount(s,4,200+card(s,4,"blast_add")))
        local extra=evolution.branch(s.hero,s.code)==2 and card(s,1,"z_brand")>0 and 10 or 0
        add("点火每爆",fixed_amount(s,ignition_values[rank]+extra))
        p.area,p.cooldown=250+card(s,4,"blast_radius"),12-card(s,1,"z_recast")
        p.description="原地爆轮，并引爆 650 内至多八名带本人点火的敌人。每名目标周围连爆两轮，同一敌人每轮最多受伤一次。"
        if evolution.awakened(s.hero,s.code) then p.description=p.description.."1 秒后补一次半伤自身爆轮。" end
    end
end

local function thunder_preview(s,slot,p,add)
    local branch=evolution.branch(s.hero, s.code)
    if slot==1 then
        local head=100+card(s,1,"main_add")
        if branch==2 then head=head+50+card(s,1,"l_focus") end
        add("主雷",amount(s,1,head))
        add("每跳",amount(s,1,50+card(s,1,"l_jump")))
        p.range,p.area,p.cooldown=lightning_range,220+card(s,1,"jump_range")+card(s,1,"l_span"),2
        p.mana_cost=lightning_mana
        p.description=string.format("每次自动落雷消耗 %d 点法力。优先选择震鼓标记、当前普攻目标，再找首领、精英和最近杂兵。最多再跳 %d 名不同敌人。",
            lightning_mana,branch==1 and 3 or 1)
    elseif slot==2 then
        add("追雷",amount(s,2,40+card(s,2,"tail_add")))
        p.description=string.format("最后一名中雷者在 %g 秒后再吃一道追雷。",0.4-card(s,2,"tail_speed")/100)
    elseif slot==3 then
        add("精英追加",amount(s,3,40+card(s,3,"elite_add")))
        add("小震",amount(s,3,20))
        p.area=140+card(s,3,"shock_radius")
        p.description=string.format("对指定敌人震鼓并标记 %g 秒，自动落雷与大招优先打它。普通主雷也会附带震鼓。精英或首领受单体强击，杂兵最多震及 3 敌。",
            active_setting(s,"markSeconds",4))
    else
        add("主目标吃满",amount(s,4,300+card(s,4,"storm_add")))
        add("旁敌吃满",amount(s,4,100))
        p.range,p.area,p.cooldown=0,storm_radius,12-card(s,1,"l_recast")
        p.description=string.format("在施法时自身的位置形成半径 %d 的雷场，3 秒内落雷 %d 轮。每轮最多打击 %d 个敌人，包含主目标。离开雷场可躲后续落雷。",
            storm_radius,storm_waves,storm_target_limit+card(s,4,"storm_targets"))
        if evolution.awakened(s.hero, s.code) then add("觉醒重雷",amount(s,4,150)) end
    end
end

local function gun_preview(s,slot,p,add)
    local branch=evolution.branch(s.hero, s.code)
    if slot==1 then
        add("重弹",amount(s,1,115+card(s,1,"heavy_add"),card(s,1,"heavy_percent")+card(s,1,"c_lead")))
        p.description=string.format("每满三枪，普攻追加重弹。顺膛线命中可推进一枪。当前枪次 %d/3，换靶保留枪次。",s.shots)
        local range=card(s,1,"c_range")
        if range>0 then p.description=p.description..string.format("普攻距离增加 %d。",range) end
    elseif slot==2 then
        local bonus=branch==2 and (30+card(s,1,"c_fast")) or 18
        add("每枪追加",amount(s,2,bonus+card(s,2,"rapid_add"),card(s,2,"rapid_percent")))
        p.description=string.format("重弹命中后强化随后两次普通攻击，可换靶。当前还余 %d 发。",s.boosts)
    elseif slot==3 then
        local bonus=(branch==1 and 80+card(s,1,"c_same") or 55)+card(s,3,"same_add")
        add("点射",amount(s,3,active_setting(s,"shotMultiplierHundredth",60)))
        add("同靶追加",amount(s,3,bonus,card(s,3,"same_percent")))
        if card(s,1,"c_pierce")>0 then add("同靶精英",amount(s,3,bonus+50,card(s,3,"same_percent"))) end
        p.description=string.format("点射并锁定目标 %g 秒，命中推进一枪，最多蓄到两枪。对锁定目标的下一发重弹或连续三发同靶的重弹获得一份同靶奖励。",
            active_setting(s,"markSeconds",4))
    else
        add("破城弹",amount(s,4,200+card(s,4,"siege_add")))
        p.cooldown=8-card(s,4,"siege_cd")
        p.description="向指定敌人手动发射破城弹，可随时穿插在普攻之间，保留当前枪次。"
        if evolution.awakened(s.hero, s.code) then add("精英尾弹",amount(s,4,75)) end
    end
end

local previews={Z=fire_preview,L=thunder_preview,C=gun_preview}
function module.preview(hero,rawcode,previewLevel)
    local states=members[hero]
    local state=states and states[rawcode:sub(3,3)]
    local slot=tonumber(rawcode:sub(4))
    if not state or not slot or state.skills[slot]~=rawcode then return end
    local s=setmetatable({previewSlot=slot,previewLevel=previewLevel},{__index=state})
    local p={damages={}}
    local function add(label,value)
        p.damages[#p.damages+1]={label=label,value=value}
    end
    previews[state.key](s,slot,p,add)
    return p
end

function module.stop()
    return scope and JiuDou.core.lifecycle.release("rogue.skills.trio") or false
end

JiuDou.publish("gameplay.rogue.skills.trio",module)
return module
