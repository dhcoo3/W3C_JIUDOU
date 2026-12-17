--- 底部战斗界面。学习页临时接管本地命令卡，技能升级仍通过原生学习指令处理。
local ui = UIKit("jiudou_hud_bottom")
local combat = UIKit("jiudou_combat")
local j, core = J.Common, JiuDou.core
local frame = JiuDou.module("platform.frame")
local stats = JiuDou.module("gameplay.hero.stats")
local experience = JiuDou.module("gameplay.experience.main")
local passives = JiuDou.module("gameplay.skill.common_passives")
local arthas = JiuDou.module("gameplay.rogue.skills.arthas")
local wukong = JiuDou.module("gameplay.rogue.skills.wukong")
-- 热更后沿用本局计时器，下一次采样调用最新的刷新函数。
local controller = ui._hudController or {}
ui._hudController = controller
local module = {}

local function compact(n)
    n = math.floor(n or 0)
    if math.abs(n) < 10000 then return tostring(n) end
    if math.abs(n) >= 100000000 then return string.format("%.2f亿",n/100000000) end
    return string.format("%.2f万",n/10000)
end

local primary = {strength=4,agility=5,intelligence=6}
local attributes = {"strength","agility","intelligence"}
local attribute_names = {"力量","敏捷","智力"}
local function signed(n)
    return (n>0 and "+" or "")..math.floor(n)
end
local function percent(n)
    return math.floor(n or 0).."%"
end
local function range(minimum,spread)
    if spread==0 then return tostring(minimum) end
    return minimum.." – "..(minimum+spread)
end

local function armor_reduction(armor)
    return armor>=0 and armor/(1000+armor) or (0.999^(-armor)-1)
end

-- 与底栏共用同一份结算快照。物编只提供攻击骰子、基础间隔等静态信息。
local function detail(s,index)
    local v,unit = s.snapshot, s.unitConfig
    if index==1 then
        local dice=unit.dice1 or 0
        local base=(unit.dmgplus1 or 0)+dice
        local spread=dice*math.max(0,(unit.sides1 or 1)-1)
        local permanent=(v.permanent_damage_bp or 0)/100
        return range(v.attack,spread), {
            {"基础攻击",range(base,spread)},
            {"附加攻击合计",signed(v.attack-base)},
            {"攻击距离",tostring(unit.rangeN1 or 0)},
            {"三维换算攻击（投影前）",signed(v.attack_from_attributes or 0)},
            {"普攻加成",signed(v.basic_attack_bonus_percent or 0).."%"},
            {"局内最终伤害增幅",signed(v.final_damage_percent or 0).."%"},
            {"局外直伤增幅",(permanent>0 and "+" or "")..string.format("%.2f%%",permanent)},
            {"普攻暴击率 / 暴击伤害",percent(v.basic_crit_percent).." / "..percent(v.basic_crit_damage_percent)},
            {"命中率 / 护甲穿透",percent(v.hit_percent).." / "..(v.armor_penetration or 0)},
            {"吸血",percent(v.lifesteal_percent)},
        }
    elseif index==2 then
        local armor, base=v.armor or 0,unit.def or 0
        -- misc.ini 的 defensearmor 为 0.001。穿透取决于攻击者，此处展示未受穿透的数值。
        local reduction=armor_reduction(armor)
        return tostring(armor), {
            {"基础护甲",tostring(base)},
            {"附加护甲",signed(armor-base)},
            {"护甲减伤（未计穿透）",string.format("%.2f%%",100*reduction)},
            {"额外减伤",percent(v.damage_reduction_percent)},
            {"闪避率",percent(v.dodge_percent)},
            {"最大生命",tostring(math.floor(v.health or 0))},
            {"生命增幅合计",signed(v.health_amplification_percent or 0).."%"},
        }
    elseif index==3 then
        local speed=math.max(1,v.attack_speed_percent or 100)
        local period=math.max(0.001,unit.cool1 or 1)
        return percent(speed), {
            {"基础攻击间隔",string.format("%.2f 秒",period)},
            {"当前攻击间隔",string.format("%.2f 秒",period*100/speed)},
            {"预计每秒攻击",string.format("%.2f 次",speed/(100*period))},
            {"攻速上限",percent(stats.ATTACK_SPEED_MAX_PERCENT)},
        }
    end
    local attribute,name=attributes[index-3],attribute_names[index-3]
    local n=v[attribute] or 0
    local before=v[attribute.."_before_amplification"] or n
    local amplification=v[attribute.."_amplification_percent"] or 0
    local isPrimary=index==s.primaryIndex
    local rate=isPrimary and 2 or 1
    local rows={
        {"增幅前"..name,tostring(before)},
        {name.."增幅",signed(amplification).."% / "..signed(n-before).." 点"},
        {"攻击力（每点 +"..rate.."）",signed(n*rate)},
    }
    local bonus=signed(math.floor(n/10)).."%"
    if index==4 then
        rows[4]={"基础生命（每点 +25）",signed(n*25)}
        rows[5]={"生命增幅（每 10 点 +1%）",bonus}
    elseif index==5 then
        rows[4]={"普攻加成（每 10 点 +1%）",bonus}
    else
        rows[4]={"技能伤害（每 10 点 +1%）",bonus}
    end
    return tostring(n),rows,isPrimary
end

local function summon_detail(s,index)
    local v, cfg=s.summon,s.summonConfig
    if index==1 then
        local dice=cfg.dice1 or 0
        return tostring(v.damage), {
            {"伤害口径","脚本每击 · 目标结算前"},
            {"原生武器基础伤害",range((cfg.dmgplus1 or 0)+dice,dice*math.max(0,(cfg.sides1 or 1)-1))},
        }
    elseif index==2 then
        return s.summonValues[index], {
            {"基础护甲",tostring(cfg.def or 0)},
            {"护甲减伤（未计穿透）",string.format("%.2f%%",100*armor_reduction(v.armor))},
            {"最大生命",tostring(math.floor(j.GetUnitState(s.displayed,j.UNIT_STATE_MAX_LIFE)))},
        }
    elseif index==3 then
        return s.summonValues[index], {{"属性口径","物编基础攻击间隔"}}
    elseif index==4 then
        return s.summonValues[index], {{"基础攻击距离",tostring(cfg.rangeN1 or 0)}}
    elseif index==5 then
        return s.summonValues[index], {{"基础移动速度",tostring(cfg.spd or 0)}}
    end
    local rule=v.triggerInterval and "脚本伤害最短间隔" or "普通攻击命中时触发"
    return s.summonValues[index],{{"触发规则",rule}}
end

local function refresh_tip(s)
    local index=ui:hovered_stat()
    if not index and not s.hover then return end
    s.hover=index
    if index and s.summon then
        ui:stat_detail(index,summon_detail(s,index))
    elseif index then
        ui:stat_detail(index,detail(s,index))
    else
        ui:stat_detail(nil)
    end
end

local function update_hero(s)
    local v = stats.get_snapshot(s.unit)
    local e = experience.get_snapshot(s.unit)
    local current, needed = e.currentExp or 0, e.nextLevelExp or 0
    local xp = needed>0 and ("经验  "..compact(current).." / "..compact(needed)) or "已满级"
    s.snapshot,s.primaryIndex=v,primary[stats.get_primary_attribute(s.unit)]
    ui:hero(s.hero.name,e.level,{
        compact(v.attack), compact(v.armor), percent(math.max(1,v.attack_speed_percent or 100)),
        compact(v.strength),compact(v.agility),compact(v.intelligence)
    },s.primaryIndex,current,needed,xp)
end

local function update_summon(s,unit,summon)
    local cfg=JiuDou.config.units[summon.rawcode] or {}
    local armor,attackRange=frame.unit_weapon_stats(unit)
    armor=armor or cfg.def or 0
    summon.armor=math.floor(armor*100+0.5)/100
    local speed=j.GetUnitMoveSpeed and j.GetUnitMoveSpeed(unit) or cfg.spd or 0
    s.summonConfig=cfg
    s.summonValues={
        compact(summon.damage), string.format("%g",summon.armor), string.format("%.2f 秒",cfg.cool1 or 0),
        compact(attackRange or cfg.rangeN1), compact(speed),
        summon.triggerInterval and string.format("%.2f 秒",summon.triggerInterval) or "每次命中",
    }
    ui:summon(cfg.Name or summon.rawcode,s.summonValues,summon.remaining,summon.duration)
end

local function vitals(unit)
    local function value(which) return math.max(0,math.floor(j.GetUnitState(unit,which))) end
    local hp, maxHp = value(j.UNIT_STATE_LIFE), value(j.UNIT_STATE_MAX_LIFE)
    local mp, maxMp = value(j.UNIT_STATE_MANA), value(j.UNIT_STATE_MAX_MANA)
    ui:vitals(hp,maxHp,compact(hp).." / "..compact(maxHp),mp,maxMp,compact(mp).." / "..compact(maxMp))
end

local function id(str)
    local a,b,c,d = str:byte(1,4)
    return ((a*256+b)*256+c)*256+d
end

-- 原生增益和减益也是单位的技能条目。只取 Buff 物编，排除普通技能与隐藏的辅助技能。
local function status_info(raw)
    local code = string.pack(">I4",raw)
    local config = (JiuDou.config.buffs or {})[code]
    local slk = J.Slk and J.Slk.buff and J.Slk.buff[code]
    if not config and not slk then return false end
    local art = (config and config.Buffart) or (slk and slk.Buffart)
    if not art or art=="" or art=="_" then
        if not config then return false end
        art = "status-gem"
    end
    return {
        code=code, art=art,
        name=(config and config.Bufftip) or (slk and slk.Bufftip) or code,
        description=(config and config.Buffubertip) or (slk and slk.Buffubertip) or "",
    }
end

local function read_buffs(unit,data)
    if not frame.ability_ids(unit,data.ids) then
        -- 没有 EX 枚举接口的客户端仍能显示项目物编中的状态。
        data.ids = {}
        for code in pairs(JiuDou.config.buffs or {}) do
            local raw = id(code)
            if j.GetUnitAbilityLevel(unit,raw)>0 then data.ids[#data.ids+1]=raw end
        end
    end
    local list = data.list
    local count, seen = 0, {}
    for _,raw in ipairs(data.ids) do
        if data.cache[raw]==nil then data.cache[raw]=status_info(raw) end
        local info = data.cache[raw]
        if info and not seen[raw] then
            seen[raw]=true
            count=count+1
            list[count]=info
        end
    end
    for i=#list,count+1,-1 do list[i]=nil end
    table.sort(list,function(a,b) return a.code<b.code end)
end

local status = JiuDou.module("gameplay.hud.status")
local function update_status(s,unit)
    local function report(source,err)
        if s.buffs.errors[source] then return end
        s.buffs.errors[source]=true
        ui.lastError="[hud.status/"..source.."] "..tostring(err)
        if core.log then pcall(core.log.error,ui.lastError) end
    end
    if s.tick==0 then
        local ok,err=pcall(read_buffs,unit,s.buffs)
        if not ok then report("native",err) end
    end
    local list = s.summon and status.summon_snapshot(s.buffs.list)
        or status.snapshot(unit,s.hero.rawcode,s.buffs.list,report)
    ui:statuses(list,report)
end

local shortNames = {A0N4="九曜坠落", A0E3="霜之哀伤"}
local function prepare_skills(s)
    s.codes, s.positions, s.maxLevels = {}, {}, {}
    local copy = JiuDou.gameplay.skill and JiuDou.gameplay.skill.copy
    for index,native in ipairs(s.hero.abilities) do
        local code, equipped
        if copy then code, equipped = copy.slot(s.unit, index) end
        code = code or native
        local a = JiuDou.config.abilities[code]
        if a then
            local skill = {key=a.Hotkey,name=shortNames[code] or a.Name,code=code,raw=id(code),
                art=a.Art or ("war3mapImage\\selectHero\\skills\\"..code:lower()..".blp"),
                limit=a.levels,required=a.reqLevel or 1,step=a.levelSkip or 0}
            s.codes[id(code)] = skill
            if not equipped then
                s.maxLevels[id(code)] = a.levels
                s.positions[a.Buttonpos_2*4+a.Buttonpos_1] = skill
            end
            if code=="A0E4" then s.codes[id("R0E4")] = {key="R",name="献祭"} end
        end
    end
end

-- 同一格在学习、施法、选目标时可绑定不同指令。未知指令只保留原生显示。
local orders = {
    [851986]={"M","移动"}, [851972]={"S","停止"}, [851993]={"H","驻守"},
    [851983]={"A","攻击"}, [851990]={"P","巡逻"},
    [851975]={nil,"取消"},
}
local utilities = { [id("A0TP")]={"T","传送"}, [id("A0DG")]={"G","残影步"} }
local arthas = JiuDou.module("gameplay.rogue.skills.arthas")
local bull = JiuDou.module("gameplay.rogue.skills.hero_damage")
local summon, sacrifice, stomp = id("A0E4"), id("R0E4"), id("A0B4")
local function cooldown(unit, ability)
    local seconds = frame.skill_cooldown(unit, ability)
    if ability == summon or ability == sacrifice then
        return math.max(seconds, arthas.remaining_cooldown(unit, ability))
    elseif ability == stomp then
        return math.max(seconds, bull.remaining_proc_cooldown(unit))
    end
    return seconds
end

local function restore_sweeps(s)
    for i,restore in pairs(s.sweeps) do
        if restore then restore() end
        s.sweeps[i]=nil
    end
end

local function close_learning(s)
    s.nativeLearn,s.extraLearn=false,false
    frame.learning_commands(s,false,ui.command_center)
    if s.studyHover then
        UIKit("jiudou_skill_tooltip"):hide()
        s.studyHover=nil
    end
end

local function commands(s)
    local normal, research, cancel, learnSlot = false, false, false, nil
    local nativePoints = j.GetHeroSkillPoints(s.unit)
    for i=8,11 do
        local skill=s.positions[i]
        if skill then skill.researchButton=nil end
    end
    for i=0,11 do
        local button = s.buttons[i] or frame.get_command_bar_button(math.floor(i/4),i%4)
        s.buttons[i] = button
        local ability,order
        if button then ability,order = frame.command_binding(button) end
        if i == 0 then normal = order == 851986 end
        if i == 7 then learnSlot = order end
        if i == 11 then cancel = order == 851975 end
        local skill = s.codes[order] or s.codes[ability]
        local action = utilities[ability] or orders[order]
        local remaining
        if s.codes[order] then
            research = true
            skill.researchButton=button
            local nextLevel = j.GetUnitAbilityLevel(s.unit,order)+1
            ui:command(i,"rune-learn",skill.key,skill.name,nextLevel)
        elseif skill then
            remaining = cooldown(s.unit,ability)
            ui:command(i,"rune-key",skill.key,skill.name,nil,remaining)
        elseif order==852000 then
            ui:command(i,"rune-plus",nil,"学习",nativePoints)
        elseif action then
            remaining = utilities[ability] and cooldown(s.unit,ability)
            ui:command(i,action[1] and "rune-key" or "rune",action[1],action[2],nil,remaining)
        elseif ability == 0 and order == 0 then
            local locked = normal and s.positions[i]
            if locked then
                ui:command(i,"rune-lock",locked.key,locked.name)
            else
                ui:command(i,"rune-empty")
            end
        else
            ui:command(i,nil)
        end
        if remaining and remaining>0 then
            if s.sweeps[i]==nil then s.sweeps[i]=frame.soften_cooldown(button) or false end
        elseif s.sweeps[i]~=nil then
            if s.sweeps[i] then s.sweeps[i]() end
            s.sweeps[i]=nil
        end
    end
    s.nativeLearn = research or (cancel and not normal)
    local fallback = normal and (learnSlot==0 or learnSlot==852000)
    if fallback and nativePoints>0 and learnSlot==852000 then
        for ability,limit in pairs(s.maxLevels) do
            if j.GetUnitAbilityLevel(s.unit,ability)<limit then fallback=false break end
        end
    end
    if not fallback then s.extraLearn=false end
    local opened = s.nativeLearn or s.extraLearn
    if opened then
        local level=experience.get_snapshot(s.unit).level
        for i=8,11 do
            local skill=s.positions[i]
            if skill then
                skill.rank=j.GetUnitAbilityLevel(s.unit,skill.raw)
                skill.available=s.nativeLearn and skill.researchButton and nativePoints>0
                    and skill.rank<skill.limit and level>=skill.required+skill.rank*skill.step
            end
        end
    end
    frame.learning_commands(s,opened,ui.command_center)
    local passive,hover=ui:learning(opened,fallback,passives.points(s.unit),s.unit,passives,s.positions)
    if hover or s.studyHover then
        local tip=UIKit("jiudou_skill_tooltip")
        if hover and not combat:drawer_open() then
            if s.studyHover~=hover or s.tick==0 then
                local text,layout=JiuDou.gameplay.skill.tooltip.build_description(s.unit,hover.code,true)
                if text then tip:set_text(text,layout) tip:show() else tip:hide() end
            end
            s.studyHover=hover
        else
            tip:hide()
            s.studyHover=nil
        end
    end
    return passive or hover~=nil
end

-- 仅在自绘信息区接管共用提示框。TAB 打开时也要拦住引擎重新弹出的旧提示。
local function guard_tooltip(s,inside)
    if inside then
        frame.suspend_native_tooltip(s)
        s.guarded=true
    elseif s.guarded then
        frame.release_native_tooltip(s)
        s.guarded=nil
    end
end

local function refresh(s)
    s.stage = "selection"
    local selected, single, leader = frame.single_selection(s.unit,s.player)
    s.single = single
    local summon
    if not selected and leader then
        summon=arthas.summon_view(leader) or wukong.summon_view(leader)
    end
    local unit=selected and s.unit or summon and leader
    if unit~=s.displayed then
        if ui:is_visible() then ui:hide() end
        close_learning(s)
        restore_sweeps(s)
        s.displayed,s.tick,s.hover=unit,0,nil
        s.buffs.ids,s.buffs.list={},{}
        if summon then
            ui:learning(false,false,0)
            for i=0,11 do ui:command(i,nil) end
        end
    end
    s.summon=summon
    if not unit then
        guard_tooltip(s,false)
        if ui:is_visible() then ui:hide() end
        if single then frame.release_hero_detail(s) end
        return
    end
    if ui:is_visible() then frame.hide_hero_detail(s) end
    s.stage = summon and "summon" or "hero"
    if summon then update_summon(s,unit,summon) else update_hero(s) end
    s.stage = "buffs"
    update_status(s,unit)
    s.stage = "vitals"
    vitals(unit)
    s.stage = "commands"
    local overPassive=not summon and commands(s)
    s.stage = "display"
    -- 第一次绘制成功后再接管，避免重选时读数异常导致两层同时隐藏。
    if not ui:is_visible() then
        ui:show()
        frame.hide_hero_detail(s)
    end
    guard_tooltip(s,overPassive or ui:over_hero_panel())
    s.tick = (s.tick+1)%4
    s.stage = "hover"
    -- 本地抽屉与属性/状态详情区域相交，切页前收起浮层，关闭后按鼠标位置恢复。
    if combat:drawer_open() then
        if not s.drawer then
            ui:clear_hover()
            s.hover,s.drawer=nil,true
        end
        return
    end
    s.drawer=nil
    refresh_tip(s)
    if not s.hover then ui:status_hover() else ui:hide_status_tip() end
end

-- 局部捕获错误，下一轮重新读取完整快照。
local function tick(s)
    if controller.active ~= s then return end
    s.single = false
    local ok,err = pcall(refresh,s)
    if ok then
        s.failures = 0
        return
    end
    if s.stage ~= s.failedStage then s.failures = 0 end
    s.failedStage = s.stage
    s.failures = s.failures+1
    if s.failures == 1 then
        ui.lastError = "[hud.bottom/"..s.stage.."] "..tostring(err)
        if core.log then pcall(core.log.error,ui.lastError) end
    end
    s.hover = nil
    if s.stage == "hover" then
        pcall(ui.clear_hover,ui)
        return
    end
    s.tick = 0
    -- 短暂读取失败保留上一帧。连续失败时交还原生界面，继续重试。
    if not ui:is_visible() or s.failures >= 3 then
        pcall(close_learning,s)
        pcall(guard_tooltip,s,false)
        pcall(ui.hide,ui)
        if s.single then pcall(frame.release_hero_detail,s) end
        pcall(restore_sweeps,s)
    end
end

local function start(data)
    -- 所有客户端创建相同的周期计时器，包括没有本地英雄的观战者。
    -- 单次异步回调丢失不会阻止下一次刷新。低帧率下只绘制最后一份。
    local s
    local scope = core.lifecycle.acquire("hud.bottom",function()
        if not s or controller.active ~= s then return end
        controller.active = nil
        close_learning(s)
        guard_tooltip(s,false)
        local _,single = frame.single_selection(s.unit,s.player)
        if single then frame.release_hero_detail(s) end
        restore_sweeps(s)
        ui:hide()
    end)
    local generation=0
    local function schedule()
        if not s or controller.active~=s then return end
        generation=generation+1
        local ticket=generation
        async.loc(function()
            if ticket==generation then controller.tick(s) end
        end)
    end
    core.timer.every(0.05,schedule,scope)
    ui:prepare()
    ui:prepare_learning(passives.definitions,function(index)
        if not s or controller.active~=s or not frame.single_selection(s.unit,s.player) then return end
        if index and index>=8 then
            local skill=s.positions[index]
            if s.nativeLearn and skill and skill.available then
                frame.click_research(skill.researchButton,skill.raw)
            end
        elseif index then
            if s.nativeLearn or s.extraLearn then passives.request(s.unit,index) end
        elseif s.nativeLearn then
            frame.click_research(s.buttons[11],851975)
        else
            s.extraLearn = not s.extraLearn
        end
    end)
    local player = j.GetLocalPlayer()
    for _,result in ipairs(data.hero_results or {}) do
        if result.playerId == j.GetPlayerId(player) then
            s = {player=player,unit=result.unit,hero=result.hero,buttons={},sweeps={},tick=0,failures=0}
            ui.lastError = nil
            s.unitConfig = JiuDou.config.units[s.hero.rawcode] or {}
            s.buffs = {cache={},ids={},list={},errors={}}
            prepare_skills(s)
            controller.active = s
            schedule()
            break
        end
    end
end

controller.tick=tick
if controller.switched then core.events.off(controller.switched) end
controller.switched=core.events.on("skill.copy_switched",function(change)
    local s=controller.active
    if s and change.hero==s.unit then prepare_skills(s) end
end)
if controller.start then core.events.off(controller.start) end
controller.start=core.events.on("game.running",start)
function module.is_visible() return ui:is_visible() end
function module.get_last_error() return ui:get_last_error() end
JiuDou.publish("gameplay.hud.bottom",module)
return module
