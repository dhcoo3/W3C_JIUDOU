--- 统一战斗伤害事件服务。
---
--- 项目所有战斗单位均使用 Hero 攻击与 Hero 护甲。Lua 伤害也明确使用 Hero 攻击类型，
--- 从而不再触发普通/穿刺/攻城/魔法与轻中重甲之间的原生克制倍率。
--- Warcraft III 1.27 没有 BlzSetEventDamage。普通攻击加成因此采用受伤事件后的
--- 生命值补偿：原生攻击先完成护甲结算，本服务再直接扣除 floor(已结算伤害×普攻加成/100)
--- 点生命。补偿使用 SetUnitState，不会再次触发 EVENT_UNIT_DAMAGED。
local jass = J.Common
local hero_stats = JiuDou.module("gameplay.hero.stats")
local recovery = JiuDou.module("gameplay.combat.recovery")
local evolution = JiuDou.module("gameplay.evolution.main")
local events = JiuDou.core and JiuDou.core.events
local modifiers = JiuDou.core and JiuDou.core.modifier
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local resource_api = JiuDou.core and JiuDou.core.resource
local timer_service = JiuDou.core and JiuDou.core.timer

local module = {}

local started = false
local warned_unavailable = false
local damage_trigger = nil
local attack_trigger = nil
local cleanup_timer = nil
local event_clock = 0.0
local subscribers = {}
local hero_sources = {}
local registered_targets = {}
local pending_attacks = {}
local pending_non_basic_damage = {}
local applying_compensation = {}
local active_report = nil
local active_call = nil
local runtime_scope = nil

local ATTACK_MARK_DURATION = 0.90

local function handle_id(handle)
    if handle == nil or type(jass.GetHandleId) ~= "function" then return nil end
    return jass.GetHandleId(handle)
end

local function attack_key(source, target)
    local source_id, target_id = handle_id(source), handle_id(target)
    if source_id == nil or target_id == nil then return nil end
    return tostring(source_id) .. ":" .. tostring(target_id)
end

local function is_alive(target)
    return target ~= nil
        and type(jass.GetUnitState) == "function"
        and jass.UNIT_STATE_LIFE ~= nil
        and (tonumber(jass.GetUnitState(target, jass.UNIT_STATE_LIFE)) or 0) > 0.405
end

local function emit(report)
    if events ~= nil and type(events.emit) == "function" then
        events.emit("combat.damage", report)
    end
    for _, subscriber in ipairs(subscribers) do
        pcall(subscriber, report)
    end
end

local function mark_attack(source, target)
    if source == nil or target == nil then return end
    if not hero_sources[handle_id(source)] and not hero_sources[handle_id(target)] then return end
    local key = attack_key(source, target)
    if key ~= nil then
        pending_attacks[key] = {
            source = source,
            target = target,
            expiresAt = event_clock + ATTACK_MARK_DURATION,
        }
    end
end

local function take_attack_mark(source, target)
    local key = attack_key(source, target)
    local mark = key ~= nil and pending_attacks[key] or nil
    if mark == nil then return false end
    pending_attacks[key] = nil
    return mark.expiresAt >= event_clock
end

local function cleanup_attack_marks()
    event_clock = event_clock + 0.10
    for key, mark in pairs(pending_attacks) do
        if mark.expiresAt < event_clock then pending_attacks[key] = nil end
    end
    for key, expires_at in pairs(pending_non_basic_damage) do
        if expires_at < event_clock then pending_non_basic_damage[key] = nil end
    end
end

local function take_non_basic_mark(source, target)
    local key = attack_key(source, target)
    local expires_at = key ~= nil and pending_non_basic_damage[key] or nil
    if expires_at == nil then return false end
    pending_non_basic_damage[key] = nil
    return expires_at >= event_clock
end

local function apply_compensation(target, compensation, reserved_life)
    if target == nil or type(jass.SetUnitState) ~= "function" or jass.UNIT_STATE_LIFE == nil then
        return 0
    end
    if compensation <= 0 then return 0 end

    local target_id = handle_id(target)
    if target_id ~= nil and applying_compensation[target_id] then return 0 end
    if target_id ~= nil then applying_compensation[target_id] = true end
    local current = math.max(0, tonumber(jass.GetUnitState(target, jass.UNIT_STATE_LIFE)) or 0)
    -- 监听器可能触发嵌套伤害（如后羿日印）。按回调结束后的生命计算普攻补偿上限。
    if reserved_life then compensation = math.min(compensation, math.max(0, math.floor(current - reserved_life))) end
    if current > 0.405 and compensation > 0 then
        jass.SetUnitState(target, jass.UNIT_STATE_LIFE, math.max(0, current - compensation))
    end
    if target_id ~= nil then applying_compensation[target_id] = nil end
    return compensation, current
end

-- 只有明确登记的直接伤害进入永久层。持续龙卷、印记引爆、回响、转伤、反射、
-- 环境伤害和受击回调内的二次触发均不继承这一层。召唤直伤按主人结算。
local direct_origins = {
    ["skill.A0W1"] = true, ["skill.A0W2"] = true, ["skill.A0W2.origin"] = true,
    ["skill.A0N1"] = true, ["skill.A0N2"] = true, ["skill.A0N4"] = true,
    ["skill.A0B1"] = true, ["skill.A0B4"] = true, ["skill.A0E1"] = true,
    ["skill.A0W4"] = true, ["skill.A0W2.clone"] = true, ["skill.A0E4"] = true,
    ["skill.A0Z4"] = true, ["skill.A0L1"] = true, ["skill.A0L3"] = true, ["skill.A0L4"] = true,
    ["skill.A0C1"] = true, ["skill.A0C3"] = true, ["skill.A0C4"] = true,
    ["skill.A0M1"] = true, ["skill.A0M3"] = true, ["skill.A0M4"] = true,
}

local function is_direct(report)
    if report.parent then return false end
    local origin = report.origin
    return report.isBasicAttack or direct_origins[origin]
        or (type(origin) == "string" and origin:sub(1, 10) == "equipment.")
end

local function stat(hero, id, default)
    return (hero and hero_stats.get_stat and hero_stats.get_stat(hero, id)) or default or 0
end

local function roll(percent)
    return percent >= 100 or (percent > 0 and jass.GetRandomInt(1, 100) <= percent)
end

local function write_event_damage(amount)
    local api = JiuDou.runtime and JiuDou.runtime.japi
    local setter = (api and api.EXSetEventDamage) or jass.BlzSetEventDamage or (japi and japi.YD_SetEventDamage)
    if setter then return setter(amount) ~= false end
    return false
end

-- 原生事件已经应用防御。只补足本次攻击忽略的正护甲比例，不触动目标的护甲状态。
local function pierced_damage(amount, target, penetration)
    if penetration <= 0 then return amount end
    local armor_state = jass.ConvertUnitState and jass.ConvertUnitState(0x20)
    -- common.GetUnitState 对扩展枚举会返回 0；KKWE 的 JAPI 同名函数读取实际护甲。
    local api = JiuDou.runtime and JiuDou.runtime.japi
    local getter = api and api.GetUnitState
    local armor = armor_state and getter and getter(target, armor_state)
    if type(armor) ~= "number" then
        local code = J.I2C and jass.GetUnitTypeId and J.I2C(jass.GetUnitTypeId(target))
        local unit = code and JiuDou.config.units[code]
        local registered = registered_targets[handle_id(target)]
        armor = hero_stats.get_stat(target, "armor") or (registered and registered.armor) or (unit and unit.def) or 0
    end
    if armor <= 0 then return amount end
    return amount * (1000 + armor) / (1000 + math.max(0, armor - penetration))
end

local function resolve_hit(report, owner, raw_amount)
    local basic = report.isBasicAttack
    if basic and not roll(stat(owner, "hit_percent", 100) - stat(report.target, "dodge_percent")) then
        if write_event_damage(0) then return false end
    end
    local origin = report.origin
    local trial_skill = type(origin) == "string" and origin:match("^skill%.(A0[ZLCM][1-4])")
    local skill_hit = direct_origins[origin] or origin == "skill.A0E3" or origin == "skill.A0W3" or trial_skill
    local equipment_hit = type(origin) == "string" and origin:sub(1, 10) == "equipment."
    local amount = raw_amount
    if owner and (basic or skill_hit or equipment_hit) then
        amount = pierced_damage(amount, report.target, stat(owner, "armor_penetration"))
        local prefix = basic and "basic" or "skill"
        if roll(stat(owner, prefix .. "_crit_percent")) then
            report.isCritical = true
            amount = amount * stat(owner, prefix .. "_crit_damage_percent", 150) / 100
        end
    end
    -- 所有受击来源共用这一步。后续的普攻补偿以减伤后的数值为基数。
    local reduction = stat(report.target, "damage_reduction_percent")
    if reduction > 0 then amount = amount * (100 - reduction) / 100 end
    if amount == raw_amount then return true end
    -- 原生伤害是单精度，整点护甲反算可能产生不足一个 ULP 的舍入误差。
    amount = math.floor(amount + math.min(0.001, amount * 0.0000001))
    if write_event_damage(amount) then
        report.amount = amount
        report.adjustedAmount = amount
        return amount > 0
    end
    report.isCritical = false
    return true
end

local function emit_hit_resolved(report, parent, owner, amount)
    if not owner or not events or amount <= 0 then return end
    -- 猴兵的原生攻击和主人的属性伤害属于同一棒，合用原生命中的飘字。
    if report.origin == "skill.A0W4" and parent and parent.isBasicAttack
        and parent.target == report.target and parent.source ~= owner and report.source == owner
        and hero_sources[handle_id(parent.source)] == owner then
        parent.summonFloatAmount = (parent.summonFloatAmount or 0) + amount
        parent.summonFloatCritical = parent.summonFloatCritical or report.isCritical
        return
    end
    events.emit("combat.hit_resolved", {
        owner = owner,
        target = report.target,
        amount = amount + (report.summonFloatAmount or 0),
        isBasicAttack = report.isBasicAttack and owner == report.source,
        isCritical = report.isCritical == true or report.summonFloatCritical == true,
    })
end

local function on_unit_damaged()
    if type(jass.GetTriggerUnit) ~= "function"
        or type(jass.GetEventDamageSource) ~= "function"
        or type(jass.GetEventDamage) ~= "function" then
        return
    end
    local target = jass.GetTriggerUnit()
    local source = jass.GetEventDamageSource()
    local raw_amount = tonumber(jass.GetEventDamage()) or 0
    if target == nil or source == nil or raw_amount <= 0 then return end
    local amount = math.floor(raw_amount + 0.5)
    local is_internal_damage = take_non_basic_mark(source, target)
    local scripted = active_call and active_call.source == source and active_call.target == target
    local is_basic_attack = not scripted and not is_internal_damage and take_attack_mark(source, target)
    local api = JiuDou.runtime and JiuDou.runtime.japi
    if not scripted and not is_internal_damage and api and api.EXGetEventDamageData then
        is_basic_attack = api.EXGetEventDamageData(2) == 1
    end
    local parent = active_report
    local report = {
        source = source,
        target = target,
        amount = amount,
        kind = "native",
        synthetic = false,
        isBasicAttack = is_basic_attack,
        origin = active_call and active_call.source == source and active_call.target == target and active_call.origin or nil,
        parent = parent,
    }
    local owner = hero_sources[handle_id(source)]
    if owner == true then owner = source end
    if not resolve_hit(report, owner, raw_amount) then return end
    local direct = is_direct(report)
    local resolved_amount = report.adjustedAmount or raw_amount
    local seal = JiuDou.gameplay.seal
    local challenge = seal and seal.boss and seal.boss.is_boss(target) and seal.boss
    local credit
    if challenge then
        credit = jass.GetPlayerId(jass.GetOwningPlayer(owner or source))
        -- 巡界星君失衡期只放大原生直伤一次，余下加成和贡献沿用同一段伤害。
        local multiplier=challenge.multiplier and challenge.multiplier(target) or 1
        if direct and multiplier>1 then
            local amplified=math.floor(resolved_amount*multiplier+0.5)
            if write_event_damage(amplified) then
                resolved_amount,report.amount,report.adjustedAmount=amplified,amplified,amplified
            end
        end
        local capped, floorLife = challenge.cap(target,resolved_amount,credit)
        -- 嵌套伤害发生在父事件原生扣血之前，父事件的待扣值也要预留。
        local parent = active_report
        while parent do
            if parent.target==target then floorLife=math.max(floorLife,parent.reservedLife or 0) end
            parent=parent.parent
        end
        capped=math.min(capped,math.max(0,jass.GetUnitState(target,jass.UNIT_STATE_LIFE)-floorLife))
        if capped<resolved_amount then
            if not write_event_damage(capped) then print("JD_SEAL damage setter unavailable") end
            resolved_amount=capped
            report.amount=math.floor(capped+0.5)
        end
        if capped<=0 then return end
        report.reservedLife=floorLife+capped
    end
    local reported_amount = report.amount
    active_report = report
    emit(report)
    if is_basic_attack and report.amount > 0 and events then events.emit("combat.basic_hit", report) end
    active_report, report.parent = parent, nil

    -- 召唤物按登记的英雄归属结算。统一补偿一次，避免二次触发攻击特效或越过封印血线。
    local dealt = 0
    local registered = registered_targets[handle_id(target)]
    local boss = registered and registered.boss
    local adventure = JiuDou.gameplay.adventure and JiuDou.gameplay.adventure.main
    local extraPercent = 0
    local finalPercent = stat(owner, "final_damage_percent")
    if owner and adventure and adventure.damage_bonus then
        extraPercent = adventure.damage_bonus(owner,boss,report.origin)
    end
    local permanent = direct and owner and hero_stats.get_permanent_damage_bp
        and hero_stats.get_permanent_damage_bp(owner) or 0
    local sourceKind,targetKind,setBp,base = nil,nil,0,report.amount
    if direct and owner and seal and seal.main then
        local monsters=JiuDou.gameplay.monster and JiuDou.gameplay.monster.main
        targetKind=boss and "boss" or (monsters and monsters.seal_target and monsters.seal_target(target))
        if targetKind=="boss" or targetKind=="elite" or targetKind=="normal" then
            if source~=owner or report.origin=="skill.A0W2.clone" or report.origin=="skill.A0W4"
                or report.origin=="skill.A0E4" then sourceKind="summon"
            elseif is_basic_attack then sourceKind="basic"
            elseif report.origin and report.origin:sub(1,10)=="equipment." then sourceKind="equipment"
            else sourceKind="skill" end
            local bp
            bp,setBp=seal.main.damage(owner,sourceKind,targetKind)
            permanent=math.min(1200,permanent+bp)
        end
    end
    if owner and report.amount > 0 and (is_basic_attack or boss or extraPercent+finalPercent>0 or permanent>0) then
        local basic = is_basic_attack and math.floor(report.amount * hero_stats.get_basic_attack_bonus_percent(owner) / 100) or 0
        local percent = boss and evolution.boss_damage_percent(owner) or 0
        local extra = math.floor((report.amount + basic) * (percent+extraPercent) / 100 + 0.5)
        extra = extra + math.floor((report.amount + basic + extra) * finalPercent / 100 + 0.5)
        -- 局内最终伤害确定后只乘一次，全程保留基点精度，合并为原来的单次补扣。
        base = report.amount + basic + extra
        local permanent_bonus = math.floor(base * permanent / 10000 + 0.5)
        extra = extra + permanent_bonus
        -- 致死一击仍由原生事件完成，保留击杀归属和阶段保护。
        local reserved = report.reservedLife or report.amount
        local compensation, before = apply_compensation(target, basic + extra, reserved)
        dealt = compensation
        if compensation > 0 then
            emit({
                source = source,
                target = target,
                amount = compensation,
                kind = is_basic_attack and "basic_attack_bonus" or (boss and "boss_damage_bonus")
                    or (permanent_bonus > 0 and "permanent_bonus" or "relic_bonus"),
                -- 原生受伤事件返回后才扣主伤害。统计补偿时先预留主伤害占用的生命。
                availableLife = math.max(0, before - report.amount),
                synthetic = true,
                isBasicAttack = is_basic_attack,
            })
        end
    end
    if challenge or sourceKind then
        local available=math.max(0,jass.GetUnitState(target,jass.UNIT_STATE_LIFE))
        local native = report.amount == reported_amount and resolved_amount or report.amount
        local actual = dealt + math.min(native,available)
        if challenge then challenge.hit(credit,actual) end
        if sourceKind then seal.main.record(owner,sourceKind,targetKind,actual,base,setBp) end
    end
    emit_hit_resolved(report, parent, owner, report.amount + dealt)
    local steal = is_basic_attack and stat(owner, "lifesteal_percent") or 0
    if steal > 0 and is_alive(owner) then
        local remaining = math.max(0, jass.GetUnitState(target, jass.UNIT_STATE_LIFE))
        local native = report.amount == reported_amount and resolved_amount or report.amount
        local actual = dealt + math.min(remaining, native)
        recovery.apply_fixed(owner, math.floor(actual * steal / 100), "combat.lifesteal", owner)
    end
end

local function register_damage_trigger(scope)
    if type(jass.CreateTrigger) ~= "function"
        or type(jass.TriggerAddAction) ~= "function"
        or type(jass.TriggerRegisterUnitEvent) ~= "function"
        or jass.EVENT_UNIT_DAMAGED == nil then
        return false
    end
    damage_trigger = jass.CreateTrigger()
    if damage_trigger == nil then return false end
    if scope ~= nil then resource_api.trigger(scope, damage_trigger) end
    jass.TriggerAddAction(damage_trigger, on_unit_damaged)
    return true
end

local function register_attack_trigger(scope)
    if type(jass.TriggerRegisterPlayerUnitEvent) ~= "function"
        or type(jass.TriggerAddAction) ~= "function"
        or jass.EVENT_PLAYER_UNIT_ATTACKED == nil
        or type(jass.Player) ~= "function" then
        return false
    end
    attack_trigger = jass.CreateTrigger()
    if attack_trigger == nil then return false end
    if scope ~= nil then resource_api.trigger(scope, attack_trigger) end
    for player_id = 0, 15 do
        jass.TriggerRegisterPlayerUnitEvent(
            attack_trigger,
            jass.Player(player_id),
            jass.EVENT_PLAYER_UNIT_ATTACKED,
            nil
        )
    end
    jass.TriggerAddAction(attack_trigger, function()
        local source = type(jass.GetAttacker) == "function" and jass.GetAttacker() or nil
        local target = type(jass.GetAttackedUnitBJ) == "function" and jass.GetAttackedUnitBJ()
            or (type(jass.GetTriggerUnit) == "function" and jass.GetTriggerUnit() or nil)
        mark_attack(source, target)
    end)
    return true
end

---@param hero_results HeroSelectionResult[]
---@return boolean started_now
function module.start(hero_results)
    if started then return true end
    runtime_scope = lifecycle and lifecycle.acquire("combat.damage", function()
        started = false
        damage_trigger, attack_trigger, cleanup_timer = nil, nil, nil
        subscribers, hero_sources, registered_targets = {}, {}, {}
        pending_attacks, pending_non_basic_damage, applying_compensation = {}, {}, {}
        event_clock = 0.0
    end) or nil
    if not register_damage_trigger(runtime_scope) or not register_attack_trigger(runtime_scope) then
        if lifecycle ~= nil then lifecycle.release("combat.damage") end
        if not warned_unavailable then
            warned_unavailable = true
            print("统一伤害事件未启动：当前运行时缺少 1.27 单位受伤或攻击事件接口")
        end
        return false
    end
    for _, result in ipairs(hero_results or {}) do
        if result.unit ~= nil then
            local id = handle_id(result.unit)
            if id ~= nil then hero_sources[id] = true end
        end
    end
    started = true
    for _, result in ipairs(hero_results or {}) do module.register_target(result.unit) end
    if timer_service and timer_service.every then
        local mana = jass.UNIT_STATE_MANA or (jass.ConvertUnitState and jass.ConvertUnitState(2))
        local max_mana = jass.UNIT_STATE_MAX_MANA or (jass.ConvertUnitState and jass.ConvertUnitState(3))
        timer_service.every(1, function()
            for _, result in ipairs(hero_results or {}) do
                local hero = result.unit
                local regen = stat(hero, "mana_regen")
                if regen > 0 and mana and max_mana and is_alive(hero) then
                    local current, cap = jass.GetUnitState(hero, mana), jass.GetUnitState(hero, max_mana)
                    if current < cap then
                        local seal=JiuDou.gameplay.seal
                        if seal and seal.main then regen=seal.main.restore(hero,regen,"mana",cap-current) end
                        jass.SetUnitState(hero,mana,math.min(cap,current+regen))
                    end
                end
            end
        end, runtime_scope)
    end
    if timer_service ~= nil then cleanup_timer = timer_service.every(0.10, cleanup_attack_marks, runtime_scope) end
    return true
end

function module.stop()
    if lifecycle ~= nil and lifecycle.release("combat.damage") then return true end
    return false
end

---@param target unit
---@param is_boss boolean|nil 只标记主线首领，不含封印和援军
---@param armor number|nil JAPI 不可用时使用的逻辑变体护甲
---@return boolean registered
function module.register_target(target, is_boss, armor)
    if not started or target == nil or damage_trigger == nil then return false end
    local target_id = handle_id(target)
    if target_id == nil then return false end
    local registered = registered_targets[target_id]
    if registered then
        if is_boss then registered.boss = true end
        if armor ~= nil then registered.armor = armor end
        return true
    end
    jass.TriggerRegisterUnitEvent(damage_trigger, target, jass.EVENT_UNIT_DAMAGED)
    registered_targets[target_id] = {boss = is_boss, armor = armor}
    return true
end

-- 1.27 的单位事件随句柄移除，Lua 侧也须允许后续复用该编号的单位重新登记。
function module.unregister_target(target)
    local id = handle_id(target)
    if not id or not registered_targets[id] then return false end
    registered_targets[id] = nil
    for key, mark in pairs(pending_attacks) do
        if mark.target == target or mark.source == target then pending_attacks[key] = nil end
    end
    local prefix, suffix = tostring(id) .. ":", ":" .. tostring(id)
    for key in pairs(pending_non_basic_damage) do
        if key:sub(1, #prefix) == prefix or key:sub(-#suffix) == suffix then pending_non_basic_damage[key] = nil end
    end
    return true
end

---@param subscriber fun(report:table)
---@return boolean added
function module.subscribe(subscriber)
    if type(subscriber) ~= "function" then return false end
    table.insert(subscribers, subscriber)
    return true
end

---@param hero unit
---@param owner unit|nil 预留给需要继承英雄普攻加成的召唤物
function module.register_attack_source(hero, owner)
    local id = handle_id(hero)
    if id == nil then return false end
    hero_sources[id] = owner or true
    return true
end

function module.unregister_attack_source(unit)
    local id = handle_id(unit)
    if id then hero_sources[id] = nil end
end

--- 统一造成技能/触发/召唤物伤害的入口。
---@param source unit 伤害来源
---@param target unit 伤害目标
---@param amount integer 原始伤害
---@param damage_type number|nil Warcraft 伤害类型
---@param origin string|nil 平衡日志与直伤来源判定
---@return boolean applied
function module.deal(source, target, amount, damage_type, origin)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    if source == nil or target == nil or amount <= 0 or type(jass.UnitDamageTarget) ~= "function" then
        return false
    end

    local context = {
        source = source,
        target = target,
        amount = amount,
        damageType = damage_type or jass.DAMAGE_TYPE_MAGIC,
        kind = "synthetic",
        origin = origin,
        cancelled = false,
    }
    if modifiers ~= nil and type(modifiers.apply) == "function" then
        local allowed = modifiers.apply("damage.before", context)
        if not allowed or context.cancelled then
            return false
        end
    end
    amount = math.max(0, math.floor(tonumber(context.amount) or 0))
    if amount <= 0 then
        return false
    end

    local key = attack_key(source, target)
    local target_id = handle_id(target)
    if key ~= nil and target_id ~= nil and registered_targets[target_id] then
        pending_non_basic_damage[key] = event_clock + 0.25
    end
    local previous_call = active_call
    active_call = context
    local ok = pcall(function()
        jass.UnitDamageTarget(
            source,
            target,
            amount,
            true,
            false,
            jass.ATTACK_TYPE_HERO,
            context.damageType,
            jass.WEAPON_TYPE_WHOKNOWS
        )
    end)
    active_call = previous_call
    if not ok and key ~= nil then pending_non_basic_damage[key] = nil end
    return ok
end

--- Register a priority modifier for skill/trigger damage before it reaches Warcraft.
---@param callback fun(context:table):boolean|nil
---@param priority integer|nil
---@return table|nil token
function module.register_modifier(callback, priority)
    if modifiers == nil or type(modifiers.on) ~= "function" then
        return nil
    end
    return modifiers.on("damage.before", callback, priority)
end

function module.is_started() return started end

JiuDou.publish("gameplay.combat.damage", module)
return module
