--- 铸印尊者与巡界星君。只使用主线判胜时的英雄句柄与队伍，不注册到主线怪物、经验、金币或装备表。
local j, core = J.Common, JiuDou.core
local api = JiuDou.gameplay
local main = JiuDou.module("gameplay.seal.main")
local field = JiuDou.module("gameplay.adventure.field")
local projector = JiuDou.module("gameplay.hero.attribute.native_projector")
local damage = JiuDou.module("gameplay.combat.damage")
local M, run = {}, nil

-- 战斗用整数十分之一秒，独立于主线 0.25 秒时钟。中央广场左侧祭坛与左右印台。
local X, Y, PLATE, EAST = -420, 0, 460, 420
local RATE, PREPARE, FIGHT, SWITCH, TOTAL, MANAGE = 10, 150, 750, 150, 1800, 300
local stages = {prepare="SEAL_PREPARE", fight="SEAL_FIGHT", switch="CHALLENGE_SWITCH", manage="SEAL_MANAGE", result="RESULT"}
local names = {seal="铸印尊者", event="巡界星君"}
local positions = {seal=X, event=EAST}
local models = {seal="B9M1", event="B3M1"}
local blue = "Abilities\\Spells\\Human\\Brilliance\\Brilliance.mdl"
local safe = "Abilities\\Spells\\Human\\MassTeleport\\MassTeleportTarget.mdl"
local effects = {"bolt","ice","fire","reward","bossBolt","heal","hit","ring","thunderHit"}
local altar = "Abilities\\Spells\\Human\\Resurrect\\ResurrectTarget.mdl"
local light = "Abilities\\Spells\\Other\\GeneralAuraTarget\\GeneralAuraTarget.mdl"
local shield = "Abilities\\Spells\\Human\\DivineShield\\DivineShieldTarget.mdl"
local flare = "Abilities\\Spells\\Other\\Doom\\DoomDeath.mdl"
local limits = {70, 35}
local fan_radius, fan_half_angle = 650, math.pi / 4

local function present(p)
    return p and not p.entry.left and j.GetPlayerSlotState(j.Player(p.id)) == j.PLAYER_SLOT_STATE_PLAYING
end

local function living(p)
    return p.active and present(p) and field.alive(p.hero)
end

function M.is_boss(unit)
    return run ~= nil and unit ~= nil and unit == run.boss
end

function M.multiplier(unit)
    if M.is_boss(unit) and run.kind=="event" and run.phase=="fight" and run.tick<run.safeUntil then
        return 1.25
    end
    return 1
end

local function floor_hp(r)
    if r.kind=="event" then return 0 end
    local percent = limits[r.broken+1]
    return percent and math.floor(r.max * percent / 100) or 0
end

-- 原生伤害事件触发时实际生命尚未扣除，绝不在这里切无敌或创建印台。
-- 第二返回值供伤害服务限制同一段的原生伤害、嵌套伤害与普攻补扣。
function M.cap(unit, amount, id)
    if not M.is_boss(unit) then return amount, 0 end
    local r, p = run, run.byId[id]
    local hp = j.GetUnitState(unit, j.UNIT_STATE_LIFE)
    if r.phase ~= "fight" or r.plate or not present(p) or not p.active then return 0, hp end
    local floor = floor_hp(r)
    return math.min(amount, math.max(0, hp-floor)), floor
end

function M.hit(id, amount)
    local p = run and run.byId[id]
    if present(p) and p.active and run.phase == "fight" and amount > 0 then
        p.damage = p.damage + amount
    end
end

function M.heal(id, target, amount)
    local r = run
    local p, ally = r and r.byId[id], r and r.byHero[target]
    if not present(p) or not p.active or r.phase ~= "fight" or not ally or ally == p
        or not living(ally) or amount <= 0 then return end
    -- 按接受者分别累计有效治疗，不能把给多人的零散治疗合为一名队友的 10%。
    local hp = j.GetUnitState(target, j.UNIT_STATE_MAX_LIFE)
    if hp > 0 then p.healing[target] = (p.healing[target] or 0) + amount / hp end
    -- 多段治疗逐次除以当时的生命上限，十次 1% 相加可能略低于 0.1。
    if (p.healing[target] or 0) + 1e-12 >= 0.1 then p.support = true end
end

local function label(r, text, x, y, height, color)
    if not j.CreateTextTag or not j.SetTextTagPos then return end
    if not r.tag then
        r.tag = j.CreateTextTag()
        if not r.tag or r.tag == 0 then r.tag = nil return end
        j.SetTextTagPermanent(r.tag, true)
    end
    j.SetTextTagPos(r.tag, x - 115, y, height or 130)
    if text ~= r.text then
        r.text = text
        j.SetTextTagText(r.tag, (color or "|cffffd36f") .. text .. "|r", 0.021)
    end
end

local function clear_fx(r)
    for _, fx in ipairs(r.fx) do field.release(fx) end
    r.fx = {}
end

local function mark(r, model, x, y, duration)
    local fx = field.hold(model, x, y, duration)
    if fx then r.fx[#r.fx+1] = fx end
end

local function remove_boss(r)
    clear_fx(r)
    if r.tag then j.DestroyTextTag(r.tag) r.tag, r.text = nil, nil end
    if r.boss then
        damage.unregister_target(r.boss)
        j.RemoveUnit(r.boss)
        r.boss = nil
    end
end

-- 预览为中立无碰撞投影，独立于实际战斗单位。未出战的一侧保持封印。
local function release_altar(r,kind)
    local a=r.altars[kind]
    if not a then return end
    remove_boss(a)
    if a.image then j.RemoveUnit(a.image) end
    r.altars[kind]=nil
end

local function show_altar(r,kind)
    local x=positions[kind]
    local a={fx={}}
    r.altars[kind]=a
    local raw=api.monster.config.get_variant_rawcode(models[kind],r.data)
    local template=raw and JiuDou.config.units[raw]
    if template then
        local object=api.monster.config.get_spawn_rawcode(raw)
        local u=j.CreateUnit(j.Player(15), projector.rawcode_to_integer(object),x,Y,270)
        if u and u~=0 then
            a.image=u
            j.PauseUnit(u,true)
            j.SetUnitInvulnerable(u,true)
            for id in (template.abilList or ""):gmatch("[%w_]+") do
                if #id==4 then j.UnitRemoveAbility(u,projector.rawcode_to_integer(id)) end
            end
            j.UnitAddAbility(u,projector.rawcode_to_integer("Aloc"))
            j.SetUnitPathing(u,false)
            if kind=="event" then j.SetUnitVertexColor(u,86,192,255,145)
            else j.SetUnitVertexColor(u,255,213,101,145) end
            for _,p in ipairs(r.players) do
                if present(p) then j.UnitShareVision(u,j.Player(p.id),true) end
            end
        end
    end
    mark(a,kind=="event" and blue or light,x,Y,TOTAL/RATE)
    mark(a,shield,x,Y,TOTAL/RATE)
    field.effect(kind=="event" and safe or altar,x,Y)
end

local function countdown(r)
    local secs=math.ceil((r.duration-r.tick)/RATE)
    for _,kind in ipairs({"seal","event"}) do
        local a=r.altars[kind]
        if a then
            local text=(kind=="event" and r.themeName.." · " or "")..names[kind]
            if r.phase=="fight" then text=text.." · 封印中" else text=text.."  "..secs.." 秒" end
            label(a,text,positions[kind],Y,205,kind=="event" and "|cff70dfff" or nil)
        end
    end
end

local function change(r, phase, duration)
    r.phase, r.tick, r.duration = phase, 0, duration
    r.data.phase = phase=="fight" and r.kind=="event" and "EVENT_FIGHT" or stages[phase]
    main.phase(phase, duration / RATE, r.kind)
end

local function refill(p,center)
    local u = p.hero
    local x, y = center + (p.id%4-1.5)*110, Y - 360 - math.floor(p.id/4)*120
    if not field.alive(u) then
        if not j.ReviveHero(u, x, y, true) and not field.alive(u) then return false end
        api.hero.stats.refresh(u)
        core.events.emit("hero.revived", {playerId=p.id, unit=u})
    end
    p.entry.dead, p.entry.respawnAt = false, nil
    j.IssueImmediateOrder(u, "stop")
    j.SetUnitPosition(u, x, y)
    j.SetUnitState(u, j.UNIT_STATE_LIFE, j.GetUnitState(u, j.UNIT_STATE_MAX_LIFE))
    j.SetUnitState(u, j.UNIT_STATE_MANA, j.GetUnitState(u, j.UNIT_STATE_MAX_MANA))
    if j.GetLocalPlayer() == j.Player(p.id) then
        j.SetCameraPosition(center, Y)
        j.ClearSelection()
        j.SelectUnit(u, true)
    end
    return true
end

local function result_for(p, r, won, reason)
    if not present(p) then return false, "已离场" end
    if not p.active then return false, p.reason or ("未参加"..names[r.kind].."挑战") end
    if not won then return false, reason end
    if p.damage >= r.max / 100 then return true, "有效伤害达标" end
    if p.activated then return true, r.kind=="event" and "连续躲避达标" or "成功破印" end
    if p.support then return true, "有效治疗达标" end
    return false, names[r.kind].."贡献不足"
end

local function can_start(r,kind)
    for _,p in ipairs(r.players) do
        if present(p) and main.participates(p.id,kind) then return true end
    end
    return false
end

-- 各王独立计算个人贡献。阵亡英雄仅在准备和换场时复活。
local function reset_party(r,center)
    r.count,r.moving,r.guarded,r.broken=0,0,0,0
    r.nextHit,r.nextFan,r.safeUntil=20,80,0
    r.step,r.cycle,r.nextZone=1,0,40
    r.fan,r.plate,r.zone=nil,nil,nil
    for _,p in ipairs(r.players) do
        p.active,p.ready,p.reason=false,false,nil
        p.damage,p.streak,p.healing,p.support,p.activated=0,0,{},false,false
        if present(p) then
            local v=main.view(p.id)
            if v.eligible then
                p.ready=refill(p,center)
                if not p.ready then p.reason="英雄恢复失败" end
            else
                p.reason=v.reason
            end
            if field.alive(p.hero) then
                p.held=true
                j.SetUnitInvulnerable(p.hero,true)
                j.PauseUnit(p.hero,true)
            end
        end
    end
end

local function conclude(r,won,reason)
    local kind=r.kind
    if r.finished[kind] then return end
    r.finished[kind]=true
    release_altar(r,kind)
    remove_boss(r)
    print(string.format("JD_BONUS_END kind=%s reason=%s players=%d time=%.1f guard=%.1f move=%.1f",
        kind,reason,r.count,r.tick/RATE,r.guarded/RATE,r.moving/RATE))
    for _,p in ipairs(r.players) do
        local awarded,message=result_for(p,r,won,reason)
        local ok,err=pcall(main.finish,p.id,awarded,message,kind)
        if not ok then print("JD_BONUS_REWARD player="..p.id.." error="..tostring(err)) end
        if present(p) and p.active then
            if field.alive(p.hero) then
                j.PauseUnit(p.hero,true)
                j.SetUnitInvulnerable(p.hero,true)
            end
            field.notice(message,p.id,4)
        end
    end
    local nextKind=kind=="seal" and "event" or "seal"
    if not r.finished[nextKind] and not r.onlyKind then
        r.kind=nextKind
        if r.total+SWITCH<TOTAL and can_start(r,nextKind) then
            reset_party(r,positions[nextKind])
            change(r,"switch",SWITCH)
            countdown(r)
            field.notice(reason.."，15 秒后挑战"..names[nextKind].."。可跳过本场。",nil,5)
            return
        end
        -- 无人愿意或剩余时间不足也要结清各自跳过原因和战印准备操作。
        release_altar(r,nextKind)
        r.finished[nextKind]=true
        for _,p in ipairs(r.players) do
            local why=r.total+SWITCH>=TOTAL and "加赛时间不足" or "无人参加"..names[nextKind]
            if nextKind=="seal" and present(p) then why=main.view(p.id).reason or why end
            main.finish(p.id,false,why,nextKind)
        end
    end
    r.kind=nil
    change(r,"manage",MANAGE)
    field.notice(reason.."，进入 30 秒个人整备。主线胜利已保留。",nil,5)
end

local function spawn(r)
    local kind=r.kind
    local code=api.monster.config.get_variant_rawcode(models[kind],r.data)
    local template=code and JiuDou.config.units[code]
    local final=JiuDou.config.units[api.monster.config.get_variant_rawcode("B9M1",r.data)]
    if not template or not final then return false end
    local x=positions[kind]
    r.max=math.ceil((420000+(r.data.stage-1)*8000)*(100+85*(r.count-1))/100)
    local u=api.monster.config.create_variant_unit(j.Player(12),code,x,Y,270,{HP=r.max})
    if not u or u==0 then return false end
    r.boss=u
    j.PauseUnit(u,true)
    for raw in (template.abilList or ""):gmatch("[%w_]+") do
        if #raw==4 then j.UnitRemoveAbility(u,projector.rawcode_to_integer(raw)) end
    end
    r.attack=math.max(1,math.floor((final.dmgplus1+(final.dice1 or 1))*0.65))
    j.SetUnitState(u,j.UNIT_STATE_LIFE,r.max)
    if kind=="event" then j.SetUnitVertexColor(u,86,192,255,255)
    else j.SetUnitVertexColor(u,255,211,115,255) end
    if not damage.register_target(u,true,template.def) then return false end
    for _,p in ipairs(r.players) do
        if present(p) then j.UnitShareVision(u,j.Player(p.id),true) end
    end
    field.effect(kind=="event" and safe or altar,x,Y)
    label(r,names[kind].."   75 秒",x,Y,190,kind=="event" and "|cff70dfff" or nil)
    return true
end

local function start_fight(r)
    local kind=r.kind
    release_altar(r,kind)
    for _,p in ipairs(r.players) do
        if present(p) and p.ready then
            if main.participates(p.id,kind) then
                p.active=true
                r.count=r.count+1
            else
                local v=main.view(p.id)
                p.reason=kind=="event" and v.event.reason or v.reason
            end
        end
    end
    if r.count==0 then return conclude(r,false,"无人参加"..names[kind]) end
    if r.total>=TOTAL then return conclude(r,false,"加赛时间已到") end
    change(r,"fight",math.min(FIGHT,TOTAL-r.total))
    countdown(r) -- 立即把另一祭坛切到封印提示，避免残留准备倒计时。
    if not spawn(r) then return conclude(r,false,names[kind].."召唤失败") end
    for _,p in ipairs(r.players) do
        if p.active then
            j.PauseUnit(p.hero,false)
            j.SetUnitInvulnerable(p.hero,false)
        end
    end
    local goal=kind=="event" and "连续躲避两次星阵" or "激活印台"
    field.notice(names[kind].."现身！命中 1% 生命、"..goal.."或有效治疗队友 10% 即有贡献。",nil,5)
end

local function closest(r, x, y)
    local best, distance
    for _, p in ipairs(r.players) do
        if living(p) then
            local dx, dy = j.GetUnitX(p.hero)-x, j.GetUnitY(p.hero)-y
            local d = dx*dx + dy*dy
            if not distance or d < distance then best, distance = p.hero, d end
        end
    end
    return best, math.sqrt(distance or 0)
end

local function pulse(r, p, percent, origin)
    local hp = j.GetUnitState(p.hero, j.UNIT_STATE_MAX_LIFE)
    damage.deal(r.boss, p.hero, math.floor(hp * percent / 100), j.DAMAGE_TYPE_UNIVERSAL, origin)
end

local function start_plate(r)
    clear_fx(r)
    r.fan, r.safeUntil = nil, 0
    local left = r.broken == 0
    local x, y = X + (left and -PLATE or PLATE), Y
    r.plate = {x=x, y=y, elapsed=0, progress={}}
    j.SetUnitInvulnerable(r.boss, true)
    mark(r, shield, j.GetUnitX(r.boss), j.GetUnitY(r.boss), 5.1)
    mark(r, field.fx.warningRing, x, y, 5.1)
    mark(r, light, x, y, 5.1)
    field.effect(altar, x, y)
    field.notice((left and "左" or "右") .. "印台亮起！英雄站入金圈 1 秒，5 秒内破印。", nil, 4)
    label(r, "破印 5 秒", x, y)
end

local function process_plate(r)
    local plate = r.plate
    r.guarded = r.guarded+1
    plate.elapsed = plate.elapsed+1
    local held, activated = 0, false
    for _, p in ipairs(r.players) do
        if living(p) and field.near(p.hero, plate.x, plate.y, 176) then
            local n = (plate.progress[p.id] or 0) + 1
            plate.progress[p.id], held = n, math.max(n, held)
            if n >= RATE then
                p.activated, activated = true, true
            end
        else
            plate.progress[p.id] = 0
        end
    end
    if not activated and plate.elapsed < 5*RATE then
        label(r, string.format("破印 %.1f 秒   %d%%", (50-plate.elapsed)/RATE, held*10), plate.x, plate.y)
        return
    end
    r.broken, r.plate = r.broken+1, nil
    clear_fx(r)
    j.SetUnitInvulnerable(r.boss, false)
    if activated then
        field.effect(field.fx.reward, plate.x, plate.y)
        r.safeUntil = r.tick+4*RATE
        field.notice("破印成功！铸印尊者失衡 4 秒，趁机输出。", nil, 3)
    else
        field.notice("破印超时！冲击全场，损失 20% 生命上限。", nil, 3)
        for _, p in ipairs(r.players) do
            if living(p) then
                field.effect(field.fx.hit, j.GetUnitX(p.hero), j.GetUnitY(p.hero))
                pulse(r, p, 20, "seal.shock")
            end
        end
    end
    r.nextHit = math.max(r.safeUntil, r.tick) + RATE
    r.nextFan = math.max(r.nextFan, math.max(r.safeUntil, r.tick)+2*RATE)
end

-- 锁定施法起点及朝向，预警后不追踪。半径 650，左右各 45 度。
local function telegraph(r, x, y, angle)
    r.fan = {x=x, y=y, dx=math.cos(angle), dy=math.sin(angle), due=r.tick+15}
    r.nextFan = r.tick+80
    j.SetUnitAnimation(r.boss, "spell")
    local outline = field.sector_outline(x, y, angle, fan_half_angle, fan_radius, 1.5)
    if outline then
        for _, fx in ipairs(outline) do r.fx[#r.fx+1] = fx end
    else
        for k=-4,4 do
            local a = angle+k*fan_half_angle/4
            mark(r, field.fx.warningRing, x+fan_radius*math.cos(a), y+fan_radius*math.sin(a), 1.5)
            if math.abs(k)==4 then
                for _, d in ipairs({210, 430}) do
                    mark(r, field.fx.warningRing, x+d*math.cos(a), y+d*math.sin(a), 1.5)
                end
            end
        end
    end
    field.notice("扇形重击 · 离开正面或绕到背后", nil, 1.5)
end

local function strike(r)
    local f = r.fan
    clear_fx(r)
    r.fan, r.nextHit = nil, r.tick+5
    field.effect(field.fx.hit, f.x, f.y)
    for _, k in ipairs({-1,0,1}) do
        local a = math.atan(f.dy, f.dx) + k*math.pi/5
        field.effect(flare, f.x+460*math.cos(a), f.y+460*math.sin(a))
    end
    for _, p in ipairs(r.players) do
        if living(p) then
            local dx, dy = j.GetUnitX(p.hero)-f.x, j.GetUnitY(p.hero)-f.y
            local dot, d2 = dx*f.dx + dy*f.dy, dx*dx + dy*dy
            if d2 <= fan_radius*fan_radius and dot >= 0 and dot*dot*2 >= d2 then
                pulse(r, p, 18, "seal.fan")
            end
        end
    end
end

-- 每轮两次预告，主题决定起始方向、顺逆时针和落点特效。安全圈只检查存活的本体。
local function open_zone(r,step)
    if step==1 then
        r.cycle=r.cycle+1
        for _,p in ipairs(r.players) do p.streak=0 end
    end
    local direction=r.theme%2==0 and -1 or 1
    local angle=(r.theme-1)*math.pi*2/9 + direction*((r.cycle-1)*math.pi*0.75+(step-1)*math.pi*0.5)
    local x,y=EAST+310*math.cos(angle),Y+310*math.sin(angle)
    local radius=220
    r.zone={x=x,y=y,radius=radius,step=step,due=r.tick+25}
    j.SetUnitAnimation(r.boss,"spell")
    mark(r,blue,x,y,2.6)
    field.effect(safe,x,y)
    for k=0,11 do
        local a=k*math.pi/6
        mark(r,blue,x+radius*math.cos(a),y+radius*math.sin(a),2.6)
    end
    field.notice("|cff77ddff"..r.themeName.."星阵 "..step.."/2|r  进入蓝圈躲避，2.5 秒后判定。",nil,2.4)
end

local function resolve_zone(r)
    local zone=r.zone
    local burst=false
    r.zone=nil
    clear_fx(r)
    for _,p in ipairs(r.players) do
        if living(p) then
            if field.near(p.hero,zone.x,zone.y,zone.radius) then
                p.streak=p.streak+1
                field.effect(field.fx.reward,j.GetUnitX(p.hero),j.GetUnitY(p.hero))
                if p.streak==2 then p.activated,burst=true,true end
            else
                p.streak=0
                field.effect(field.fx[effects[r.theme]],j.GetUnitX(p.hero),j.GetUnitY(p.hero))
                pulse(r,p,18,"event.constellation")
            end
        end
    end
    if zone.step==1 then
        r.nextZone,r.step=r.tick+5,2
        return
    end
    if burst then
        r.safeUntil=r.tick+40
        field.effect(field.fx.reward,EAST,Y)
        field.notice("星阵破解！巡界星君停攻 4 秒，受到伤害提高 25%。",nil,3)
    else
        field.notice("未连续躲避两次，下轮可重新破阵。",nil,2)
    end
    local resume=math.max(r.safeUntil,r.tick)
    r.nextZone,r.step,r.nextHit=resume+40,1,resume+5
end

local function star_fight(r,target,life)
    local seconds=math.ceil((r.duration-r.tick)/RATE)
    local zone=r.zone
    if zone then
        label(r,string.format("安全区 %d/2  %.1f 秒  剩余%d秒",zone.step,(zone.due-r.tick)/RATE,seconds),
            zone.x,zone.y,160,"|cff70dfff")
        if r.tick>=zone.due then resolve_zone(r) end
        return
    end
    local status=r.tick<r.safeUntil and "易伤 +25%" or math.ceil(life/r.max*100).."%"
    label(r,"巡界星君  "..status.."  "..seconds.."秒",EAST,Y,190,"|cff70dfff")
    if r.tick<r.safeUntil then return end
    if r.tick>=r.nextZone then return open_zone(r,r.step or 1) end
    if r.tick>=r.nextHit then
        local x,y=j.GetUnitX(target),j.GetUnitY(target)
        j.SetUnitFacing(r.boss,math.atan(y-Y,x-EAST)*180/math.pi)
        j.SetUnitAnimation(r.boss,"attack")
        field.effect(field.fx[effects[r.theme]],x,y)
        damage.deal(r.boss,target,r.attack,j.DAMAGE_TYPE_MAGIC,"event.star")
        r.nextHit=r.tick+20
    end
end

local function fight(r)
    local u = r.boss
    if not field.alive(u) then
        -- 缺少事件改伤能力的运行环境不可跳过血线直接领奖。
        if r.kind=="event" then return conclude(r,true,"已击败巡界星君") end
        local valid = r.broken == 2
        return conclude(r, valid, valid and "已击败铸印尊者" or "破印阶段异常，本场不发战印")
    end
    local x, y = j.GetUnitX(u), j.GetUnitY(u)
    local target, distance = closest(r, x, y)
    if not target then return conclude(r,false,names[r.kind].."挑战全队阵亡或离场") end
    if r.tick>=r.duration or r.total>=TOTAL then return conclude(r,false,names[r.kind].."挑战超时") end
    if r.plate then return process_plate(r) end
    local life = j.GetUnitState(u, j.UNIT_STATE_LIFE)
    if r.kind=="event" then return star_fight(r,target,life) end
    if r.broken < 2 and math.floor(life) <= floor_hp(r) then return start_plate(r) end
    local status = r.fan and "扇形重击" or r.tick < r.safeUntil and "失衡" or math.ceil(life/r.max*100) .. "%"
    label(r, "铸印尊者  " .. status .. "  " .. math.ceil((r.duration-r.tick)/RATE) .. "秒", x, y, 190)
    if r.tick < r.safeUntil then return end
    if r.fan then
        if r.tick >= r.fan.due then strike(r) end
        return
    end
    local angle = math.atan(j.GetUnitY(target)-y, j.GetUnitX(target)-x)
    j.SetUnitFacing(u, angle*180/math.pi)
    if r.tick >= r.nextFan then return telegraph(r, x, y, angle) end
    if distance > 168 then
        r.moving = r.moving+1
        if not r.walk then j.SetUnitAnimation(u, "walk") r.walk = true end
        j.SetUnitPosition(u, x+30*math.cos(angle), y+30*math.sin(angle))
    elseif r.tick >= r.nextHit then
        r.nextHit, r.walk = r.tick+20, false
        j.SetUnitAnimation(u, "attack")
        damage.deal(u, target, r.attack, j.DAMAGE_TYPE_NORMAL, "seal.melee")
    end
end

local function cleanup()
    local r = run
    if not r then return end
    run = nil
    remove_boss(r)
    release_altar(r,"seal")
    release_altar(r,"event")
    for _, p in ipairs(r.players) do
        if p.held and present(p) then
            j.PauseUnit(p.hero, false)
            j.SetUnitInvulnerable(p.hero, false)
        end
    end
end

local function finish(r)
    if run ~= r then return end
    local ok, err = pcall(change, r, "result", 0)
    if not ok then print("JD_SEAL_CLOSE " .. tostring(err)) end
    core.lifecycle.release("seal.boss")
    r.complete()
end

local function tick(r)
    r.tick=r.tick+1
    if r.phase=="manage" then
        if r.tick>=MANAGE or main.all_done() then return finish(r) end
    else
        r.total=r.total+1
        local elapsed=r.data.elapsed+r.total/RATE
        api.adventure.main.bonus_tick(elapsed)
        api.domain.main.bonus_tick(elapsed)
        if r.phase=="fight" then
            fight(r)
        elseif r.tick>=r.duration or r.total>=TOTAL then
            if r.phase=="prepare" then
                r.kind=r.onlyKind or main.first()
                -- 平票默认战印。若该场无人可上（全员跳过或仓库满），直接开另一场。
                if not r.onlyKind and not can_start(r,r.kind) then
                    local other=r.kind=="seal" and "event" or "seal"
                    if can_start(r,other) then r.kind=other end
                end
            end
            return start_fight(r)
        elseif r.tick%RATE==0 then
            countdown(r)
            if r.phase=="prepare" and not main.any_willing() then
                r.kind=r.onlyKind or "seal"
                return conclude(r,false,"全员已结束加赛")
            end
            if r.phase=="switch" and not can_start(r,r.kind) then
                return conclude(r,false,"无人参加"..names[r.kind])
            end
        end
    end
    if r.tick>0 and r.tick%RATE==0 then main.phase(r.phase,(r.duration-r.tick)/RATE,r.kind) end
end

function M.start(data, entries, complete)
    if run or not main.begin(data) then return false end
    local scope = core.lifecycle.acquire("seal.boss", cleanup)
    if not scope then return false end
    local r = {
        data=data,complete=complete,total=0,players={},byId={},byHero={},fx={},altars={},finished={},
        theme=main.theme() or 1,themeName=main.theme_name() or "九域",
    }
    run=r
    change(r,"prepare",PREPARE)
    field.set_time(data.elapsed)
    for _,entry in ipairs(entries) do
        local p={entry=entry,id=entry.result.playerId,hero=entry.result.unit}
        r.players[#r.players+1],r.byId[p.id],r.byHero[p.hero]=p,p,p
    end
    reset_party(r,0)
    local hasSeal,hasEvent=false,false
    for _,p in ipairs(r.players) do
        if present(p) then
            local v=main.view(p.id)
            hasSeal,hasEvent=hasSeal or v.sealEligible,hasEvent or v.eventEligible
        end
    end
    if hasSeal then show_altar(r,"seal") end
    if hasEvent then show_altar(r,"event") end
    countdown(r)
    if hasSeal and hasEvent then
        field.notice("主线通关！15 秒内投票选择首战。左侧战印，右侧活动，平票先战印。可单独跳过。",nil,6)
    else
        local kind=hasEvent and "event" or "seal"
        r.onlyKind=kind
        field.notice("主线通关！15 秒后挑战"..names[kind].."，可单独跳过。",nil,6)
    end
    local timer = core.timer.every(1/RATE, function()
        if run ~= r then return end
        local ok, err = pcall(tick, r)
        if not ok then
            print("JD_SEAL_ABORT " .. tostring(err))
            finish(r)
        end
    end, scope)
    if not timer then core.lifecycle.release("seal.boss") return false end
    return true
end

JiuDou.publish("gameplay.seal.boss", M)
return M
