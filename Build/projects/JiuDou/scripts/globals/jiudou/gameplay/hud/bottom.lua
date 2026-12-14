--- 底部战斗界面。仅本地读取选择、命令卡与属性快照，不改原生按钮或战斗状态。
local ui = UIKit("jiudou_hud_bottom")
local combat = UIKit("jiudou_combat")
local j, core = J.Common, JiuDou.core
local frame = JiuDou.module("platform.frame")
local stats = JiuDou.module("gameplay.hero.stats")
local experience = JiuDou.module("gameplay.experience.main")
local module = {}
local active

local function compact(n)
    n = math.floor(n or 0)
    if math.abs(n) < 10000 then return tostring(n) end
    if math.abs(n) >= 100000000 then return string.format("%.2f亿",n/100000000) end
    return string.format("%.2f万",n/10000)
end

local primary = {strength=4,agility=5,intelligence=6}
local attributes = {"strength","agility","intelligence"}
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

-- 与底栏共用同一份结算快照。物编只提供攻击骰子、基础间隔等静态信息。
local function detail(s,index)
    local v,unit = s.snapshot, s.unitConfig
    if index==1 then
        local dice=unit.dice1 or 0
        local base=(unit.dmgplus1 or 0)+dice
        local spread=dice*math.max(0,(unit.sides1 or 1)-1)
        return range(v.attack,spread), {
            {"基础攻击",range(base,spread)},
            {"附加攻击",signed(v.attack-base)},
            {"攻击距离",tostring(unit.rangeN1 or 0)},
            {"普攻加成",signed(v.basic_attack_bonus_percent or 0).."%"},
            {"普攻暴击率 / 暴击伤害",percent(v.basic_crit_percent).." / "..percent(v.basic_crit_damage_percent)},
            {"命中率 / 护甲穿透",percent(v.hit_percent).." / "..(v.armor_penetration or 0)},
            {"吸血",percent(v.lifesteal_percent)},
        }
    elseif index==2 then
        local armor, base=v.armor or 0,unit.def or 0
        -- misc.ini 的 defensearmor 为 0.001。穿透取决于攻击者，此处展示未受穿透的数值。
        local reduction=armor>=0 and armor/(1000+armor) or (0.999^(-armor)-1)
        return tostring(armor), {
            {"基础护甲",tostring(base)},
            {"附加护甲",signed(armor-base)},
            {"护甲减伤（未计穿透）",string.format("%.2f%%",100*reduction)},
            {"额外减伤",percent(v.damage_reduction_percent)},
            {"闪避率",percent(v.dodge_percent)},
            {"最大生命",tostring(math.floor(v.health or 0))},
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
    local n=v[attributes[index-3]] or 0
    local isPrimary=index==s.primaryIndex
    local rate=isPrimary and 2 or 1
    local rows={{"攻击力（每点 +"..rate.."）",signed(n*rate)}}
    local bonus=signed(math.floor(n/10)).."%"
    if index==4 then
        rows[2]={"基础生命（每点 +25）",signed(n*25)}
        rows[3]={"生命增幅（每 10 点 +1%）",bonus}
    elseif index==5 then
        rows[2]={"普攻加成（每 10 点 +1%）",bonus}
    else
        rows[2]={"技能伤害（每 10 点 +1%）",bonus}
    end
    return tostring(n),rows,isPrimary
end

local function refresh_tip(s,fresh)
    local index=ui:hovered_stat()
    if index==s.hover and not (index and fresh) then return end
    s.hover=index
    if index then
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
        compact(v.attack), compact(v.armor), (v.attack_speed_percent or 100).."%",
        compact(v.strength),compact(v.agility),compact(v.intelligence)
    },s.primaryIndex,current,needed,xp)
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

local function update_status(s)
    local data = s.buffs
    if not frame.ability_ids(s.unit,data.ids) then
        -- 没有 EX 枚举接口的客户端仍能显示项目物编中的状态。
        data.ids = {}
        for code in pairs(JiuDou.config.buffs or {}) do
            local raw = id(code)
            if j.GetUnitAbilityLevel(s.unit,raw)>0 then data.ids[#data.ids+1]=raw end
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
    ui:statuses(list)
end

local shortNames = {A0N4="九曜坠落", A0E3="霜之哀伤"}
local function prepare_skills(s)
    s.codes, s.positions = {}, {}
    for _,code in ipairs(s.hero.abilities) do
        local a = JiuDou.config.abilities[code]
        if a then
            local skill = {key=a.Hotkey,name=shortNames[code] or a.Name}
            s.codes[id(code)] = skill
            s.positions[a.Buttonpos_2*4+a.Buttonpos_1] = skill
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

local function commands(s)
    local normal = false
    for i=0,11 do
        local button = s.buttons[i] or frame.get_command_bar_button(math.floor(i/4),i%4)
        s.buttons[i] = button
        local ability,order
        if button then ability,order = frame.command_binding(button) end
        if i == 0 then normal = order == 851986 end
        local skill = s.codes[order] or s.codes[ability]
        local action = utilities[ability] or orders[order]
        local remaining
        if s.codes[order] then
            local nextLevel = j.GetUnitAbilityLevel(s.unit,order)+1
            ui:command(i,"rune-learn",skill.key,skill.name,nextLevel)
        elseif skill then
            remaining = cooldown(s.unit,ability)
            ui:command(i,"rune-key",skill.key,skill.name,nil,remaining)
        elseif order==852000 then
            ui:command(i,"rune-plus",nil,"学习",j.GetHeroSkillPoints(s.unit))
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
end

local function refresh(s)
    s.stage = "selection"
    local selected, single = frame.single_selection(s.unit,s.player)
    s.single = single
    if not selected then
        if ui:is_visible() then ui:hide() end
        if single then frame.release_hero_detail(s) end
        if next(s.sweeps) then restore_sweeps(s) end
        s.tick,s.hover = 0,nil
        return
    end
    if s.tick == 0 then
        s.stage = "hero"
        update_hero(s)
        s.stage = "buffs"
        update_status(s)
    end
    s.stage = "vitals"
    vitals(s.unit)
    s.stage = "commands"
    commands(s)
    s.stage = "display"
    -- 第一次绘制成功后再接管，避免重选时读数异常导致两层同时隐藏。
    if not ui:is_visible() then ui:show() end
    frame.hide_hero_detail(s)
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
    refresh_tip(s,s.tick==1)
    ui:status_hover()
end

-- TimerAsync 在回调返回后才续订。局部捕获错误，下一轮重新读取完整快照。
local function tick(s)
    if active ~= s then return end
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
        pcall(ui.hide,ui)
        if s.single then pcall(frame.release_hero_detail,s) end
        pcall(restore_sweeps,s)
    end
end

local function start(data)
    ui:prepare()
    local player = j.GetLocalPlayer()
    for _,result in ipairs(data.hero_results or {}) do
        if result.playerId == j.GetPlayerId(player) then
            local s = {player=player,unit=result.unit,hero=result.hero,buttons={},sweeps={},tick=0,failures=0}
            ui.lastError = nil
            s.unitConfig = JiuDou.config.units[s.hero.rawcode] or {}
            s.buffs = {cache={},ids={},list={}}
            prepare_skills(s)
            core.lifecycle.acquire("hud.bottom",function()
                if s.timer then class.destroy(s.timer) end
                if active == s then
                    local _,single = frame.single_selection(s.unit,s.player)
                    if single then frame.release_hero_detail(s) end
                    restore_sweeps(s)
                    active = nil
                    ui:hide()
                end
            end)
            active = s
            async.loc(function()
                if active ~= s then return end
                s.timer = async.setInterval(4,function() tick(s) end)
                tick(s)
            end)
            break
        end
    end
end

core.events.on("game.running",start)
function module.is_visible() return ui:is_visible() end
function module.get_last_error() return ui:get_last_error() end
JiuDou.publish("gameplay.hud.bottom",module)
return module
