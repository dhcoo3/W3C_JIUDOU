-- 在仓库根目录用 Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_pve.lua 执行。
-- 保留实际时间线回调、刷怪槽、游戏事件、配置、进化、九域、奇遇和结算逻辑。
-- 模拟原生调用与英雄战斗，不能据此判断寻路、伤害平衡或不同客户端间同步。
local root = "Build/projects/JiuDou/scripts/globals/"
local function load_module(path) return dofile(root .. "jiudou/" .. path .. ".lua") end
local function noop() end
local function yes() return true end
local function identity(x) return x end
local function zero() return 0 end
local function run(seed, win, mode, level, stress, viewer, profile, check_aggro)
    local heroCode = profile and profile.code or "H0N0"
    local projection, wallet, grants = {}, 6500, 0
    local actor, count = 0, viewer and 2 or 1
    local left_players = {}
    local checkpoints = {}
    local started = os.clock()
    local frames, units, deaths, chat, errors = 0, {}, {}, {}, {}
    local hero, dead, input, step, result, paused, selected
    local normal_slots, guardians, specials, elites, chests = {}, {}, {}, {}, {}
    local killer
    local native_units = {}
    local function native_id(raw)
        local a,b,c,d=raw:byte(1,4)
        return ((a*256+b)*256+c)*256+d
    end
    local special_count, capacity_notices, counter_uses = 0, 0, 0
    local final_boss, final_hits, first_hit = nil, 0, nil
    local live, peak = 0, 0
    local handles, handle_peak = {}, {}
    local function factory(kind)
        handles[kind], handle_peak[kind] = 0, 0
        return function()
            handles[kind] = handles[kind] + 1
            handle_peak[kind] = math.max(handle_peak[kind], handles[kind])
            return {kind = kind}
        end
    end
    local function release(h)
        assert(h and not h.destroyed, "重复释放模拟句柄")
        h.destroyed = true
        handles[h.kind] = handles[h.kind] - 1
    end
    local createItem=factory("items")
    local itemList,pickupEvent,carrier,picked={},{}
    local function pickup(unit,item)
        carrier,picked=unit,item
        pickupEvent[unit.owner].action()
        carrier,picked=nil,nil
    end
    local effect = factory("effects")
    local j = {
        EVENT_PLAYER_UNIT_PICKUP_ITEM=77,
        CreateItem=function(code,x,y)
            local item=createItem()
            item.x,item.y,item.code=x,y,code
            itemList[#itemList+1]=item
            return item
        end,
        SetItemInvulnerable=noop,RemoveItem=release,GetItemX=function(i) return i.x end,GetItemY=function(i) return i.y end,
        GetManipulatingUnit=function() return carrier end, GetManipulatedItem=function() return picked end,
        Player = identity, GetPlayerId = identity, GetLocalPlayer = function() return viewer or 0 end, GetTriggerPlayer = function() return actor end,
        SelectUnit = function(u) selected = u end, ClearSelection = noop, SetCameraPosition = noop,
        PLAYER_SLOT_STATE_PLAYING = 1, GetPlayerSlotState = function(id) return id < count and not left_players[id] and 1 or 0 end,
        MAP_CONTROL_USER = 0, GetPlayerController = zero, GetHeroLevel = function() return 25 end,
        UNIT_STATE_LIFE = "life", UNIT_STATE_MAX_LIFE = "max", EVENT_PLAYER_UNIT_DEATH = 1,
        GetUnitState = function(u,k) return u[k] end, SetUnitState = function(u,k,v) u[k] = v end,
        GetWidgetLife = function(u) return u.life end, GetHandleId = function(u) return u.id end,
        GetUnitX = function(u) return u.x end, GetUnitY = function(u) return u.y end,
        GetOwningPlayer = function(u) return u.owner end,
        GetDyingUnit = function() return dead end, GetKillingUnit = function() return killer or hero end,
        GetEventPlayerChatString = function() return input end,
        CreateTrigger = factory("triggers"), DestroyTrigger = release,
        AddSpecialEffect = effect, AddSpecialEffectTarget = effect, DestroyEffect = release,
        CreateTextTag = factory("labels"), DestroyTextTag = release, SetTextTagText = noop, SetTextTagPosUnit = noop, SetTextTagPos = noop, SetTextTagVisibility = noop,
        TriggerAddAction = function(t,fn) t.action = fn end,
        TriggerRegisterPlayerChatEvent = function(t) chat[t] = true end,
        TriggerRegisterPlayerUnitEvent = function(t, owner, event)
            if event==77 then pickupEvent[owner]=t end
            if event == 1 and owner == 12 then deaths[#deaths+1] = t end
        end,
        CreateUnit = function(owner, raw, x, y)
            assert(raw and x and y)
            local u = {id = #units + 1, x = x, y = y, owner = owner, life = 100, max = 100, raw = raw}
            local base = native_units[raw]
            if base then
                u.life, u.max, u.attack, u.armor = base.HP, base.HP, base.dmgplus1, base.def
            end
            units[u.id] = u
            if raw == native_id("uTrC") then chests[#chests+1] = u end
            live = live + 1
            peak = math.max(peak, live)
            return u
        end,
        RemoveUnit = function(u)
            if u.life > 0 then live = live - 1 end
            u.life = 0
        end,
        DisplayTimedTextToPlayer = function(_, _, _, _, text)
            if text:find("特殊怪已满") then capacity_notices = capacity_notices + 1 end
            if text:find("天灾反制成功") then counter_uses = counter_uses + 1 end
        end,
        SetUnitInvulnerable = function(u, enabled) u.shield = enabled end,
        IsTerrainPathable = function() return false end, UnitAddAbility = yes, SetUnitAbilityLevel = yes,
        PauseGame = function(on) paused = on end, DialogCreate = yes,
        DialogSetMessage = function(_, text) result = text end,
    }
    for method in ("TriggerRegisterUnitEvent TriggerRegisterPlayerEvent "
        .. "IssueImmediateOrder "
        .. "PingMinimapEx PingMinimap UnitShareVision SetUnitScale SetUnitVertexColor SetUnitMoveSpeed PauseUnit "
        .. "DialogAddQuitButton DialogDisplay DialogDestroy"):gmatch("%S+") do j[method] = noop end
    j.IssueTargetOrder = function(_, order) return order == "attack" end
    j.IssuePointOrder = function(_, order) return order == "move" end
    if check_aggro then
        j.SetUnitAcquireRange = function(unit, radius) unit.acquire = radius end
        j.SetUnitCreepGuard = function(unit, enabled) unit.creep_guard = enabled end
        j.RemoveGuardPosition = function(unit) unit.no_guard_position = true end
        j.GetUnitCurrentOrder = function(unit) return unit.order or 0 end
        j.IssueTargetOrder = function(unit, order, target)
            if unit.reject_attack then unit.reject_attack = nil return false end
            unit.order, unit.target = order == "attack" and 851983 or order, target
            unit.attacks = (unit.attacks or 0) + 1
            return true
        end
        j.IssuePointOrder = function(unit, order, x, y)
            unit.order, unit.target, unit.move_x, unit.move_y = order, nil, x, y
            return true
        end
    end
    J, JiuDou = {Common = j}, nil
    load_module("core/00_namespace")
    local core, publish = JiuDou.core, JiuDou.publish
    core.log = {error = function(fmt,...) errors[#errors+1] = string.format(fmt,...) end}
    for _, file in ipairs({"20_event_bus","30_resource","40_random","85_lifecycle"}) do load_module("core/" .. file) end
    local result_scope = core.resource.scope("test")
    core.procedure = {
        scope = function() return result_scope end, current = function() return "running" end,
        change = function(name) assert(name == "result") return core.lifecycle.finish() end,
    }
    for _, name in ipairs({"regions","units","abilities","buffs","boss_affixes","equipment"}) do
        dofile(root .. "config/" .. name .. ".lua")
    end
    for raw,row in pairs(JiuDou.config.units) do
        if (row.baseUnitId and not row.spawnRawcode) or raw:match("^R[2-9][MR]1$") then
            native_units[native_id(raw)] = row
        end
    end
    local function mock(path, value) publish("gameplay." .. path, value) end
    publish("platform.sync", {register_sync_data = function() return false end})
    mock("runMode.dialog", {close = noop})
    mock("rogue.ui.popup", {hide = noop})
    mock("rogue.state", {get_by_hero = noop})
    mock("rogue.main", {grant_refresh_count = noop})
    mock("combat.damage", {
        register_target = function(u)
            -- 前两波没有奇遇目标。此时额外注册的中立敌对单位只有九域守护者。
            if stress and frames <= 9 and u.owner == 12 then guardians[#guardians+1] = u end
        end,
        deal = function(source, target, value)
            if source == final_boss and target == hero then
                final_hits = final_hits + 1
                first_hit = first_hit or value
            end
        end,
    })
    mock("equipment.instance", {get_item_in_slot = noop})
    mock("equipment.forge", {start = yes, tick = noop, summary = function() return "-" end})
    -- 启动真实工作台与突破，模拟的原生环境没有 UI，省略聚合输入触发器。
    local platform = JiuDou.platform.sync
    platform.register_sync_data = function(_, prefix) return prefix == "JD_Camp" end
    mock("combat.recovery", {calculate_fixed = zero, apply_fixed = yes, apply_percent = yes})
    mock("combat.damage_numbers", {register_target = noop})
    mock("hero.stats", {
        get_primary_attribute = function() return profile and profile.primary or "agility" end,
        set_source = function(_,source,value)
            if source == "breakthrough" then projection = value end
            return true
        end,
        clear_source = noop
    })
    mock("hero.attribute.native_projector", {
        rawcode_to_integer = identity,
        apply_life_projection = function(u, _, delta, _, base)
            u.max, u.life = base + delta, base + delta
            return true
        end,
        apply_initial_signed_projection = function(u, positive, _, delta)
            if positive[1] == "ED00" then u.attack = u.attack + delta
            else u.armor = u.armor + delta / 10 end
            return true
        end,
    })
    local function registered(unit, _, raw)
        unit.registered = true
        local row = JiuDou.config.units[raw]
        if row and row.baseUnitId and row.baseUnitId:match("^N[1-9][MR]1$") then
            assert(unit.attack == row.dmgplus1 and unit.armor == row.def)
            if frames == 0 then assert(unit.max == row.HP and unit.life == row.HP) end
        end
        if not stress then return end
        local config = JiuDou.gameplay.monster.config
        if raw == config.get_variant_rawcode(config.SPECIAL_GOLD_RAWCODE)
            or raw == config.get_variant_rawcode(config.SPECIAL_EXPERIENCE_RAWCODE) then
            specials[#specials+1] = unit
        end
    end
    mock("gold.main", {add = noop, get = function() return profile and wallet or 0 end,
        adjust_sync = function(id,delta)
            if not profile or id~=0 or wallet+delta<0 then return false end
            wallet = wallet + delta
            return true
        end, register_monster = registered, unregister_monster = noop})
    mock("experience.main", {get_overflow = function()
        -- 以不同阶段的固定经验输入测试。战斗、物品和升级速度均非实机数据。
        if profile and frames >= 3900 then return math.min(7700, (frames-3900)*3) end
    end, BREAKTHROUGH_LIMIT = 5, BREAKTHROUGH_COSTS = {1000,1200,1500,1800,2200},
        BREAKTHROUGH_THRESHOLDS = {[0]=0,1000,2200,3700,5500,7700}, register_monster = registered, unregister_monster = noop,
        get_snapshot = function()
            if profile then return {level = 25, maxLevel = 25, totalExp = 12840 + math.max(0, math.min(7700, (frames-3900)*3))} end
            return {level = 1, maxLevel = 25, totalExp = 0}
        end})
    if stress then
        load_module("gameplay/monster/special_spawn_sync")
        load_module("gameplay/monster/special_spawn")
    else
        mock("monster.special_spawn", {start = yes, stop = noop, roll_death = function() return {} end})
    end
    mock("monster.ui.cataclysm", {show = noop, hide = noop})
    mock("monster.ui.special_count", {start = noop, set_count = function(count)
        assert(count >= 0 and count <= 300)
        special_count = count
    end})
    local function assert_regional_object(slot)
        local row = JiuDou.config.units[slot.rawcode]
        local role = row.baseUnitId:sub(3,3) == "M" and "melee" or "ranged"
        local region = JiuDou.config.regions["Map_Block_" .. slot.blockId]
        local object = assert(region[role .. "Object"])
        assert(slot.spawnRawcode == object and slot.unit.raw == native_id(object))
    end
    mock("monster.timeline", {create = function() return {
        stop = function() step = nil end,
        start_scheduler = function(_,dt,fn) assert(dt == 0.25) step = fn return true end,
        start_initial_batches = function(_,queue,_,_,spawn,finish)
            assert(#queue == 477)
            for _, slot in ipairs(queue) do
                spawn(slot)
                if slot.kind == "normal" then
                    assert_regional_object(slot)
                    normal_slots[#normal_slots+1] = slot
                elseif slot.kind == "elite" then elites[#elites+1] = slot end
            end
            finish()
            return true
        end,
    } end})
    for _, name in ipairs({"meta/cultivation","meta/heroes","runMode/config","monster/config","monster/random","monster/initial_queue","monster/chests","monster/main",
        "adventure/catalog","adventure/challenge","adventure/disaster","adventure/field","adventure/main","adventure/panel","adventure/powers","adventure/relics","adventure/relic_panel","rogue/talents",
        "domain/blessings","domain/main","domain/panel","evolution/main","breakthrough/main","runMode/workshop","runMode/match","runMode/balance","runMode/contribution","runMode/pve"}) do
        load_module("gameplay/" .. name)
    end
    local api = JiuDou.gameplay
    local match, adventure = api.runMode.match, api.adventure.main
    local function command(value, sender)
        actor, input = sender or 0, value
        for trigger in pairs(chat) do trigger.action() end
    end
    local function kill(unit)
        assert(unit.life > 0 and not unit.shield)
        unit.life, dead = 0, unit
        live = live - 1
        for _, trigger in ipairs(deaths) do trigger.action() end
    end
    core.lifecycle.begin(seed)
    hero = j.CreateUnit(0, heroCode, 0, 0)
    local heroes = {{playerId = 0, blockId = 1, unit = hero, hero = {rawcode = heroCode, name = profile and profile.name or "后羿"}}}
    if viewer then
        heroes[2] = {playerId = 1, blockId = 2, unit = j.CreateUnit(1, "H0W0", 200, 200),
            hero = {rawcode = "H0W0", name = "孙悟空"}}
    end
    local selection = {category = "PVE", level = level, modeId = mode}
    local cleared = 0
    core.events.on("pve.main_cleared", function(data)
        assert(match.phase()=="MAIN_CLEARED" and not step and adventure.summary()=="")
        assert(core.lifecycle.is_active() and not paused and data.players[0].catalog)
        cleared = cleared + 1
    end)
    assert(api.runMode.pve.start(selection, heroes, seed))
    core.events.on("pve.monster_death", function(info)
        if info.unit then
            assert(info.unit.registered and info.rawcode and info.slotId and info.generation)
            info.unit.reward_event = true
        end
    end)
    assert(#chests == 90 and #units == 477 + count + #chests and heroes[(viewer or 0)+1].unit == selected)
    local chest_blocks = {}
    for _, chest in ipairs(chests) do
        for _, area in ipairs(api.monster.config.BLOCKS) do
            local r = area.region
            if chest.x >= r.minX and chest.x <= r.maxX and chest.y >= r.minY and chest.y <= r.maxY then
                chest_blocks[area.id] = (chest_blocks[area.id] or 0) + 1
            end
        end
        assert(chest.owner == 12 and not chest.registered)
    end
    for id = 1, 9 do assert(chest_blocks[id] == 10) end
    local chest_deaths = {}
    core.events.on("pve.chest_death", function(info) chest_deaths[#chest_deaths+1] = info end)
    if check_aggro then
        local ally = heroes[2].unit
        local test_slot, other_slot
        for _, slot in ipairs(normal_slots) do
            if slot.blockId == 1 then test_slot = slot end
            if slot.blockId == 2 then other_slot = slot end
        end
        local mob, other = test_slot.unit, other_slot.unit
        local block = test_slot.region
        assert(mob.acquire == 0 and mob.creep_guard == false and mob.no_guard_position)
        local function tick_ai()
            for _ = 1, 2 do frames = frames + 1 step() end
            assert(#errors == 0, errors[1])
        end
        for _ = 1, 10 do api.domain.main.on_kill("elite", 1, 0, mob.x, mob.y) end
        kill(units[#units])
        assert(api.domain.main.is_captured(1), "测试需要已占领区域")
        mob.x, mob.y = block.minX + 200, block.minY + 200
        hero.x, hero.y = block.maxX - 300, mob.y
        ally.x, ally.y = other.x, other.y
        assert(hero.x - mob.x > 1250)
        mob.reject_attack = true
        tick_ai()
        assert(not mob.target and other.target == ally, "相邻区应各自追踪区内英雄")
        tick_ai()
        assert(mob.target == hero and mob.attacks == 1, "全区追击应重试失败的命令")
        tick_ai()
        assert(mob.attacks == 1, "有效攻击指令不应反复重发")
        mob.order = nil
        tick_ai()
        assert(mob.target == hero and mob.attacks == 2, "原地停下后应重新追击")
        mob.order = "move"
        tick_ai()
        assert(mob.target == hero and mob.attacks == 3, "原生回营命令打断后应重新追击")

        ally.x, ally.y = mob.x + 160, mob.y
        tick_ai()
        assert(mob.target == ally and other.order == "move", "同区优先追更近的英雄")
        hero.x, hero.y = ally.x, ally.y
        tick_ai()
        assert(mob.target == hero, "等距时优先较低的玩家编号")
        hero.x, hero.y = other.x, other.y
        tick_ai()
        assert(mob.target == ally and other.target == hero, "跨区后两边都应换目标")
        hero.x, hero.y = ally.x, ally.y
        hero.life = 0
        tick_ai()
        assert(mob.target == ally, "阵亡英雄不可作为目标")
        left_players[1] = true
        tick_ai()
        assert(not mob.target and mob.order == "move"
            and mob.move_x == test_slot.homeX and mob.move_y == test_slot.homeY, "区域无人时回出生点")
        mob.order = nil
        tick_ai()
        assert(mob.order == "move", "回位中断后应继续回位")
        assert(core.lifecycle.finish())
        result_scope:clear()
        return
    end
    if viewer then
        core.events.on("pve.tick", function(clock)
            if clock.tick % 720 == 0 or clock.tick == 12 or clock.tick == 3650 then
                checkpoints[#checkpoints+1] = table.concat({api.monster.main.get_state_summary(),
                    api.domain.main.summary(), api.evolution.main.summary(), adventure.summary(), api.adventure.challenge.summary(), api.breakthrough.main.summary(),
                    match.summary().kills}, " ")
            end
        end, -55)
    end
    local seen = 0
    core.events.on("pve.boss_spawn", function(info)
        seen = seen + 1
        assert(info.id == seen and frames == 720 * seen)
        hero.x, hero.y = info.unit.x, info.unit.y
        if seen == 9 then final_boss, info.unit.life = info.unit, 40 end
    end)
    -- 使用真实死亡触发器和每个槽的随机流，连续击杀两代普通怪，压满 300 个特殊槽。
    local function stress_wave(tick)
        if tick == 1 or tick == 9 or tick == 6483 or tick == 6491 or tick == 7160 or tick == 7168 then
            assert(#normal_slots == 450)
            for _, slot in ipairs(normal_slots) do kill(slot.unit) end
        end
        if tick == 9 then
            assert(special_count == 300 and #specials == 300 and #guardians == 9)
            for _, unit in ipairs(guardians) do
                kill(unit)
                assert(not unit.registered and not unit.reward_event, "守护者不应有常驻怪经济登记或掉落事件")
            end
            assert(api.domain.main.result(0).count == 9 and match.summary().kills == 0)
            command("-d19")
            command("-d28")
            assert(api.domain.main.summary():find("0=9%-8"))
            for i = 1, 3 do kill(specials[i]) end
            assert(special_count == 297 and match.summary().kills == 0)
        elseif tick == 17 then
            assert(capacity_notices > 0 and special_count == 297)
        elseif tick == 89 then
            assert(special_count == 0)
            for _, unit in ipairs(specials) do assert(unit.life == 0) end
        elseif tick == 6499 or tick == 7176 then
            assert(match.summary().kills == 0 and special_count == 300)
            local state = api.monster.main.get_state_summary()
            assert(state:find("alive=450/27/9,special=300/300,slots=486+300", 1, true), state)
            assert(state:find("specialPeak=300"))
        end
    end
    local initialArmy, refreshed, dualSkills = {}, 0, 0
    for tick = 1, 7200 do
        frames = tick
        if tick == 21 then
            kill(chests[1])
            killer = heroes[2] and heroes[2].unit
            for _, trigger in ipairs(deaths) do trigger.action() end
            killer = nil
            assert(#chest_deaths == 1 and chest_deaths[1].blockId == 1 and chest_deaths[1].elapsed == 5)
            assert(not chests[1].reward_event)
        elseif tick == 33 then
            kill(chests[2])
            assert(#chest_deaths == 2 and chest_deaths[2].blockId == 1 and chest_deaths[2].elapsed == 8)
        end
        if tick == 10 and not stress then
            kill(normal_slots[1].unit)
            local before = #units
            adventure.grant_relic(0)
            for i = 1, 10 do
                core.events.emit("pve.monster_death", {kind = "elite", blockId = 1, slotId = 900+i, playerId = 0, x = hero.x, y = hero.y})
            end
            assert(#units == before + 1)
            kill(units[#units])
            assert(api.domain.main.describe(0):find("路线 1"))
            assert(api.domain.main.is_captured(1) and not api.domain.main.is_captured(2))
            assert(match.summary().kills == 0)
        end
        if tick == 7200 and win then
            for id = 9, stress and 1 or 9, -1 do kill(adventure.get_boss(id)) end
        end
        step()
        if tick == 59 then
            assert(#chests == 90)
        elseif tick == 60 or tick == 72 then
            local previous = tick == 60 and chests[1] or chests[2]
            assert(#chests == (tick == 60 and 91 or 92))
            local chest, region = chests[#chests], api.monster.config.BLOCKS[1].region
            assert(chest.x >= region.minX and chest.x <= region.maxX and chest.y >= region.minY and chest.y <= region.maxY)
            assert(chest.x ~= previous.x or chest.y ~= previous.y)
        end
        if stress and tick == 1439 then
            for _, slot in ipairs(normal_slots) do initialArmy[slot.id] = slot.unit end
            assert(api.monster.main.army_snapshot().refreshed == 0)
        elseif stress and tick >= 1440 and tick <= 1770 then
            local army = api.monster.main.army_snapshot()
            assert(army.refreshed >= refreshed and army.refreshed - refreshed <= 2)
            refreshed = army.refreshed
            if tick == 1770 then
                local replaced = 0
                for _, slot in ipairs(normal_slots) do
                    if slot.blockId == 2 then
                        assert(slot.unit == initialArmy[slot.id],"换掉了英雄所在区域的怪物")
                    elseif slot.unit ~= initialArmy[slot.id] then
                        assert(initialArmy[slot.id].life == 0 and slot.tier == 3)
                        assert_regional_object(slot)
                        replaced = replaced + 1
                    end
                end
                assert(replaced > 200 and special_count == 0 and match.summary().kills == 0)
            end
        elseif stress and tick == 6480 then
            for _, slot in ipairs(elites) do
                local hp = JiuDou.config.units[slot.rawcode].HP
                local base = slot.trait == "veteran" and math.floor(hp*1.25) or hp
                local expected = math.floor(base * (120 + 9 * slot.tier) / 100 + 0.5)
                assert(slot.unit.max == expected, "精英应只应用一次阶级增幅，老兵另有 25%")
                if slot.tier>=8 and slot.trait=="veteran" then
                    local a,b=slot.eliteAbilityRawcode:match("^(....)%+(....)$")
                    assert(a and b and a~=b)
                    dualSkills=dualSkills+1
                end
            end
            local army=api.monster.main.army_snapshot()
            assert(army.swift>0 and army.heavy>0 and dualSkills>0)
            for _, slot in ipairs(normal_slots) do
                assert_regional_object(slot)
                if slot.trait=="heavy" then
                    local base=JiuDou.config.units[slot.rawcode].HP
                    assert(slot.unit.max==base+math.floor(base*35/100), "重甲近战生命应增加 35%")
                end
            end
        end
        if stress then stress_wave(tick) end
        if profile and tick >= 3900 and tick < 7200 then
            local growth = api.breakthrough.main
            if tick%400 == 0 and grants<3 then
                assert(growth.sacrifice(0))
                grants = grants+1
            end
            local v = growth.view(0)
            if v.pending then
                assert(growth.apply(0,v.revision,1))
                assert(not growth.apply(0,v.revision,1))
            end
            if tick==7199 then
                local outcome = growth.result(0)
                assert(outcome.count==5 and outcome.sacrifices==3 and wallet==2000)
                assert(projection[profile.primary]==95)
                assert(growth.area_bonus(hero,profile.raw)==profile.radius)
                assert(api.evolution.main.awakened(hero))
                print("PASS SIM " .. heroCode .. " " .. growth.summary() .. " wallet=" .. wallet)
            end
        end
        assert(#errors == 0, errors[1])
        if tick < 7200 then assert(not match.is_finished()) end
        if tick == 1 then
            command("-e2")
            if viewer then
                command("-e1", 1)
                assert(api.evolution.main.branch(heroes[2].unit) == 1)
                assert(not api.evolution.main.pending(1))
            end
            assert(api.evolution.main.branch(hero) == 2)
        elseif tick == 12 and not stress then
            assert(#itemList>=3 and adventure.result(0).relics=="","未点击时站在遗物上不得自动领取")
            for _,item in ipairs(itemList) do
                assert(not item.destroyed)
                pickup(hero,item)
                assert(item.destroyed)
            end
            assert(adventure.result(0).relics:find("/36"))
            if viewer then
                assert(adventure.result(1).relics=="")
                local ally=heroes[2].unit
                adventure.grant_relic(0)
                core.events.emit("pve.monster_death",{kind="elite",blockId=2,slotId=922,playerId=0,x=ally.x,y=ally.y})
                local drop=itemList[#itemList]
                local before=adventure.result(0).catalog
                assert(not drop.destroyed)
                pickup(ally,drop)
                pickup(hero,drop)
                assert(drop.destroyed and adventure.result(1).relics~="" and adventure.result(0).catalog==before)
            end
        elseif tick == 1200 then
            if viewer then assert(api.domain.main.result(1).count == 1) end
            assert(api.evolution.main.branch(hero) == 2)
        elseif tick == 2400 or tick == 4560 then
            local first = adventure.describe(0)
            command("-r1")
            command("-r2")
            assert(first == adventure.describe(0), "旧的定时遗物不得继续发放")
        elseif tick == 6481 then
            assert(adventure.get_boss(9).shield)
            if win then
                for _,seal in ipairs({units[#units], units[#units - 1]}) do
                    kill(seal)
                    assert(not seal.registered and not seal.reward_event, "封印不应有常驻怪经济登记或掉落事件")
                end
            end
        elseif tick == 6482 and win then
            assert(not adventure.get_boss(9).shield)
            command("-seal")
            assert(adventure.summary():match("^%d+,%d+,1,"))
        elseif tick == 6516 and win then
            -- 第一轮 12% 冲锋应被抵消，第二轮霜袭正常命中三次，且不能重复反制。
            assert(counter_uses == 1 and final_hits == 3 and first_hit == 5)
            command("-seal")
            assert(adventure.summary():match("^%d+,%d+,0,"))
        elseif tick == 6560 then
            assert(not adventure.get_boss(9).shield)
        end
        if not stress and seen > 0 and seen < 9 and tick == seen * 720 + 48 then
            kill(adventure.get_boss(seen))
            assert(match.summary().kills == seen)
            if seen >= 4 then command("-p" .. seen) end
        end
        if tick == (stress and 4321 or 3650) then assert(api.evolution.main.awakened(hero)) end
    end
    assert(cleared == (win and 1 or 0) and match.phase()=="RESULT" and not step)
    local row=match.summary().players[0]
    assert(#row.bossDetails==9 and row.heroCode==heroCode and row.relicCount and row.bondCount)
    assert(seen == 9 and paused and result:find(win and "挑战胜利" or "时间耗尽"))
    assert(not core.lifecycle.is_active() and adventure.summary() == "")
    assert(not api.domain.main.is_captured(1))
    assert(match.summary().elapsed == 1800 and match.summary().kills == (win and 9 or 8))
    for i = count+1, #units do assert(units[i].life == 0) end
    assert(live == count and counter_uses == (win and 1 or 0))
    for kind, count in pairs(handles) do assert(count == 0, kind .. " 未释放 " .. count) end
    if stress then
        assert(match.summary().players[0].occupied == 9 and special_count == 0)
        assert(not api.monster.special_spawn.is_started() and api.adventure.field.counts() == 0)
        assert(api.monster.main.get_state_summary():find("special=0/0,slots=0+0", 1, true))
        print(string.format("PVE stress seed=%d, peak=%d, created=%d, special=%d, live=%d, CPU=%.3fs",
            seed, peak, #units, #specials, live, os.clock() - started))
        print(string.format("Handle peaks: effects=%d, triggers=%d, labels=%d, remaining=0",
            handle_peak.effects, handle_peak.triggers, handle_peak.labels))
    end
    result_scope:clear()
    return result, checkpoints
end
if ... == "aggro" or ... == nil then
    run(328732123, false, 1, 1, false, 0, nil, true)
    run(328732123, false, 2, 10, false, 1, nil, true)
    print("PASS area aggro: normal and hard, far target after capture, two-player retarget, idle retries and return")
    if ... == "aggro" then return end
end
if ... == "roster" then
    for idx,profile in ipairs({
        {code="H0N0",name="后羿",primary="agility",raw="A0N1",radius=46},
        {code="H0W0",name="孙悟空",primary="agility",raw="A0W2",radius=190},
        {code="H0B0",name="牛魔王",primary="strength",raw="A0B4",radius=190},
        {code="H0E0",name="阿尔萨斯",primary="intelligence",raw="A0E2",radius=152}
    }) do
        run(328732122+idx,true,1,1,false,nil,profile)
    end
    print("PASS SIMULATED: four heroes, 7200 ticks each, 5 breakthroughs + 3 sacrifices, phase transitions, cleanup")
    return
end
if ... == "coop" then
    -- 两次独立重建 Lua 状态，只切换本地视角。不能代替客户端联网验收。
    for index, seed in ipairs({328732123, 107, 109}) do
        local win = index ~= 2
        local mode, level = 1, 1
        if index == 3 then mode, level = 2, 10 end
        local _, left = run(seed, win, mode, level, false, 0)
        local _, right = run(seed, win, mode, level, false, 1)
        assert(#left == 12 and #left == #right)
        for i, line in ipairs(left) do
            assert(right[i] == line, "seed=" .. seed .. " sample=" .. i .. " " .. line .. " vs " .. right[i])
        end
        print("PASS SIMULATED paired perspectives seed=" .. seed .. " checkpoints=" .. #left)
    end
    print("PVE smoke OK: 3 simulated pairs, 7200 ticks each, 2 victories + timeout, remaining=0")
    return
end
local first = run(20261212, true, 1, 1)
assert(first == run(20261212, true, 1, 1))
run(107, false, 1, 10)
run(108, true, 2, 1)
run(109, false, 2, 10)
run(328732114, true, 2, 10, true)
print("PVE smoke OK: 6 x 7200 ticks, 9 bosses, 300 specials, 9 domains, victory/timeout, counters, choices, cleanup")
