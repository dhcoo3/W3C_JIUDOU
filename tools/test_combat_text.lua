-- 同一批同步事件分别以两名本地玩家的视角运行，检查私有收益和公用伤害标签。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local function run(localPlayer)
    local tags, tick, cleanup = {}, nil, nil
    local last_text
    local function noop() end
    J = {Common={
        CreateTextTag=function() local t={} tags[#tags+1]=t return t end,
        DestroyTextTag=function(t) t.destroyed=true end,
        SetTextTagText=function(t,text,size) t.text,t.size,last_text=text,size,text end,
        SetTextTagPos=function(t,x,y,z) t.x,t.y,t.z=x,y,z end,
        SetTextTagColor=function(t,r,g,b,a) t.r,t.g,t.b,t.a=r,g,b,a end,
        SetTextTagVelocity=function(t,x,y) t.speed=y end,
        SetTextTagVisibility=function(t,v) t.visible=v end,
        SetTextTagSuspended=noop,SetTextTagPermanent=noop,SetTextTagAge=noop,
        GetLocalPlayer=function() return localPlayer end,
        GetOwningPlayer=function(u) return u.owner end, GetHandleId=function(u) return u.id end,
        GetUnitX=function(u) return u.x end, GetUnitY=function(u) return u.y end,
        UNIT_STATE_LIFE=0, GetUnitState=function(u) return u.life or 100 end,
        IsUnitEnemy=function(u,p) return u.owner~=p end, CreateTimer=noop, TimerStart=noop,
    }}
    JiuDou=nil
    dofile(root.."core/00_namespace.lua")
    local events=dofile(root.."core/20_event_bus.lua") or JiuDou.core.events
    JiuDou.core.timer={every=function(_,fn) tick=fn return true end}
    JiuDou.core.lifecycle={acquire=function(_,fn) cleanup=fn return {} end,release=function() cleanup() return true end}
    JiuDou.publish("gameplay.combat.damage",{start=function() return true end})
    local display=dofile(root.."gameplay/combat/damage_numbers.lua")
    local a,b,enemy={id=1,owner=0,x=11,y=22},{id=2,owner=1,x=55,y=66},{id=3,owner=12,x=700,y=850}
    assert(display.start({{unit=a,playerId=0},{unit=b,playerId=1}}))
    events.emit("pve.gold",{playerId=0,delta=20})
    events.emit("pve.gold",{playerId=0,delta=-12})
    events.emit("pve.gold",{playerId=0,delta=5})
    events.emit("economy.kills_changed",{playerId=0,kills=10,killDelta=2,lumberDelta=3})
    events.emit("economy.kills_changed",{playerId=1,kills=20,killDelta=1,lumberDelta=0})
    for i=1,9 do tick() end
    for _,t in ipairs(tags) do assert(not t.text) end
    a.x=91
    tick()
    local ownA,ownB
    for _,t in ipairs(tags) do
        if t.text and t.x==a.x then ownA=t elseif t.text and t.x==b.x then ownB=t end
    end
    assert(ownA.y==22 and ownA.visible==(localPlayer==0))
    assert(ownA.text=="|cffffd75c金币 +25|r  |cff74dbc3木材 +3|r  |cffd2afff杀敌 +2|r")
    assert(ownB.visible==(localPlayer==1) and ownB.text=="|cffd2afff杀敌 +1|r")
    for i=1,100 do
        events.emit("combat.hit_resolved",{owner=a,target=enemy,amount=122,isBasicAttack=true,isCritical=false})
    end
    assert(ownA.visible==(localPlayer==0) and ownA.x==91)
    events.emit("combat.hit_resolved",{owner=a,target=enemy,amount=183,isBasicAttack=false,isCritical=true})
    local normal,crit
    for _,t in ipairs(tags) do
        if t.text=="122" then normal=t elseif t.text=="183" then crit=t end
    end
    assert(normal.visible and crit.visible and normal.y==850 and crit.b==255 and crit.r~=normal.r)
    assert(math.abs(crit.size/normal.size-1.4)<0.001 and crit.speed>normal.speed)
    for i=1,4 do tick() end
    assert(math.abs(crit.size/normal.size-1.15)<0.001)
    for i=1,10 do tick() end
    assert(not normal.visible and crit.visible and crit.a<255)
    for i=1,6 do tick() end
    assert(not crit.visible and not ownA.visible)
    for _, example in ipairs({
        {9999, "9999"}, {10000, "10.0K"}, {10049, "10.0K"}, {10050, "10.1K"},
        {9999000, "9999.0K"}, {9999001, "10.0M"}, {9999000000, "9999.0M"}, {9999000001, "10.0B"},
        {9999000000001, "10.0T"}, {9999000000000000, "9999.0T"}, {9999000000000001, "10.0Qa"},
        {9999e15, "9999.0Qa"}, {1e19, "10.0Qi"}, {9999e18, "9999.0Qi"}, {1e22, "1.0e+22"},
    }) do
        events.emit("combat.hit_resolved",{owner=a,target=enemy,amount=example[1],isBasicAttack=true})
        assert(last_text == example[2], tostring(example[1]) .. " displayed as " .. tostring(last_text))
    end
    a.life = 850
    tick()
    assert(last_text == "750")
    assert(display.register_recovery_target(enemy))
    enemy.life = 10150
    tick()
    assert(last_text == "10.1K")
    events.emit("pve.gold",{playerId=0,delta=5000})
    events.emit("pve.gold",{playerId=0,delta=5050})
    events.emit("economy.kills_changed",{playerId=0,lumberDelta=9999001,killDelta=10000})
    for i=1,10 do tick() end
    assert(tags[64].text=="|cffffd75c金币 +10.1K|r  |cff74dbc3木材 +10.0M|r  |cffd2afff杀敌 +10.0K|r")
    assert(display.stop())
    for _,t in ipairs(tags) do assert(t.destroyed) end
end
run(0)
run(1)
print("PASS native fallback, one-hit display, number thresholds, healing, resource batching and visibility")

local function run_b_style(local_player)
    local handles, native_shows, tick, cleanup = {}, 0, nil, nil
    local function noop() end
    J = {Common = {
        CreateTextTag = function() return {} end, DestroyTextTag = noop,
        SetTextTagText = noop, SetTextTagPos = noop, SetTextTagColor = noop, SetTextTagVelocity = noop,
        SetTextTagVisibility = function(_, visible) if visible then native_shows = native_shows + 1 end end,
        SetTextTagSuspended = noop, SetTextTagPermanent = noop, SetTextTagAge = noop,
        GetLocalPlayer = function() return local_player end, GetOwningPlayer = function(unit) return unit.owner end,
        GetHandleId = function(unit) return unit.id end, GetUnitX = function(unit) return unit.x end,
        GetUnitY = function(unit) return unit.y end, IsUnitEnemy = function(unit, player) return unit.owner ~= player end,
        UNIT_STATE_LIFE = 0, GetUnitState = function(unit) return unit.life or 100 end,
        CreateTimer = noop, TimerStart = noop,
    }, Japi = {
        DzCreateFrameByTagName = function(kind, name, parent)
            local handle = {name = name, kind = kind, parent = parent}
            handles[name] = handle
            return handle
        end,
        DzGetGameUI = function() return 1 end, DzFrameGetLowerLevelFrame = function() return 2 end,
        DzFrameSetSize = noop, DzFrameSetText = noop, DzFrameSetScriptByCode = noop,
        DzFrameSetIgnoreTrackEvents = function(handle, ignore) assert(ignore) end,
        DzFrameSetPriority = function(handle, priority) handle.priority = priority end,
        DzGetTerrainZ = function() return 20 end,
        DzFrameSetTexture = function(handle, texture) handle.texture = texture end,
        DzFrameClearAllPoints = noop,
        DzFrameSetPoint = function(handle, _, _, _, x, y) handle.x, handle.y = x, y end,
        DzFrameBindWorldPos = function(handle, x, y, z) handle.bound = {x, y, z} end,
        DzFrameUnBind = function(handle) handle.bound = nil end,
        DzFrameShow = function(handle, visible) handle.visible = visible end,
        DzFrameSetAlpha = function(handle, alpha) handle.alpha = alpha end,
        DzDestroyFrame = function(handle) assert(not handle.bound) handle.destroyed = true end,
    }}
    JiuDou = nil
    dofile(root .. "core/00_namespace.lua")
    dofile(root .. "core/20_event_bus.lua")
    dofile(root .. "platform/frame.lua")
    dofile(root .. "platform/combat_text.lua")
    local events = JiuDou.core.events
    JiuDou.core.timer = {every = function(_, fn) tick = fn return true end}
    JiuDou.core.lifecycle = {
        acquire = function(_, fn) cleanup = fn return {} end,
        release = function() cleanup() return true end,
    }
    JiuDou.publish("gameplay.combat.damage", {start = function() return true end})
    local display = dofile(root .. "gameplay/combat/damage_numbers.lua")
    local hero = {id = 1, owner = 0, x = 200, y = 400}
    local ally = {id = 2, owner = 1, x = 300, y = 400}
    local enemy = {id = 3, owner = 12, x = 700, y = 850}
    local function hit(amount, critical, basic)
        events.emit("combat.hit_resolved", {owner = hero, target = enemy, amount = amount,
            isCritical = critical, isBasicAttack = basic})
    end
    assert(display.start({{unit = hero, playerId = 0}, {unit = ally, playerId = 1}}))
    events.emit("pve.gold", {playerId = 0, delta = 21})
    events.emit("economy.kills_changed", {playerId = 0, lumberDelta = 4, killDelta = 3})
    for i = 1, 10 do tick() end
    local reward = "JiuDouCombatFloat63"
    assert((handles[reward] ~= nil) == (local_player == 0))
    if handles[reward] then
        assert(handles[reward].bound[1] == 200 and handles[reward].bound[3] == 205)
        local gold, wood, kills = handles[reward .. "Glyph1"], handles[reward .. "Glyph5"], handles[reward .. "Glyph8"]
        assert(gold.texture:match("\\coin%.blp$") and wood.texture:match("\\logs%.blp$")
            and kills.texture:match("\\skull%.blp$"))
        assert(gold.x < wood.x and wood.x < kills.x)
        assert(handles[reward .. "Glyph2"].texture:match("\\0%-11%.blp$")
            and handles[reward .. "Glyph6"].texture:match("\\2%-11%.blp$"))
    end
    hit(10000, true, true)
    local crit = "JiuDouCombatFloat1"
    local backdrop = handles[crit .. "Burst"]
    assert(handles[crit].visible and handles[crit].bound[3] == 150)
    assert(backdrop.texture:match("\\burst%.blp$") and backdrop.priority == 0)
    assert(handles[crit .. "Glyph5"].priority == 1 and not handles[crit .. "Glyph6"])
    assert(handles[crit .. "Glyph5"].texture:match("\\3%-15%.blp$"))
    local first, second, dot = handles[crit .. "Glyph1"], handles[crit .. "Glyph2"], handles[crit .. "Glyph3"]
    assert(dot.texture:match("\\3%-12%.blp$") and dot.x - second.x < second.x - first.x)
    for i = 1, 12 do tick() end
    assert(handles[crit .. "Group"].y > 0 and handles[crit .. "Group"].alpha < 255)
    for i = 1, 59 do hit(1284, false, true) end
    hit(9999001, true, false)
    assert(handles[crit .. "Burst"] == backdrop and backdrop.visible)
    assert(backdrop.texture:match("\\burst%-blue%.blp$"))
    assert(handles[crit .. "Glyph5"].texture:match("\\3%-16%.blp$"))
    for i = 1, 59 do hit(1284, false, true) end
    hit(9, false, false)
    assert(handles[crit].visible and not handles[crit .. "Burst"].visible)
    assert(handles[crit .. "Glyph1"].texture:match("\\1%-10%.blp$") and not handles[crit .. "Glyph2"].visible)
    assert(native_shows == 0)
    for i = 1, 20 do tick() end
    assert(not handles[crit].bound and not handles[crit].visible)
    hero.life = 10150
    tick()
    local heal = "JiuDouCombatFloat2Glyph"
    assert(handles[heal .. "1"].texture:match("\\2%-2%.blp$"))
    assert(handles[heal .. "5"].texture:match("\\2%-15%.blp$"))
    assert(not handles[heal .. "6"] or not handles[heal .. "6"].visible)
    events.emit("pve.gold", {playerId = 0, delta = 10050})
    events.emit("economy.kills_changed", {playerId = 0, lumberDelta = 9999001, killDelta = 10000})
    for i = 1, 10 do tick() end
    local compact_reward = "JiuDouCombatFloat64Glyph"
    if local_player == 0 then
        assert(handles[compact_reward .. "1"].texture:match("\\coin%.blp$"))
        assert(handles[compact_reward .. "2"].texture:match("\\0%-11%.blp$"))
        assert(handles[compact_reward .. "7"].texture:match("\\0%-15%.blp$"))
        assert(handles[compact_reward .. "8"].texture:match("\\logs%.blp$"))
        assert(handles[compact_reward .. "14"].texture:match("\\2%-16%.blp$"))
        assert(handles[compact_reward .. "15"].texture:match("\\skull%.blp$"))
        assert(handles[compact_reward .. "21"].texture:match("\\4%-15%.blp$"))
    else
        assert(not handles[compact_reward .. "1"])
    end
    assert(native_shows == 0)
    assert(display.stop() and handles[crit].destroyed)
end

run_b_style(0)
run_b_style(1)
print("PASS style B glyph textures, reward icons, two critical backgrounds, local visibility and frame reuse")
