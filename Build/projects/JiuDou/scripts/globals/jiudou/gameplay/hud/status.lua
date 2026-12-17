--- HUD 本地快照。只读已存在的计时器和计数器，不执行技能判定、不写背包缓存。
local game, cfg = JiuDou.gameplay, JiuDou.config
local M = {}
local red = {B0N1=true,B0N2=true,B9S4=true,B6B1=true,BPSE=true,BSTN=true,Bslo=true,Bcri=true,
    Bfro=true,Bens=true,Bhex=true,Bsil=true,Bena=true,Bpoi=true}
local function art(code)
    local skill = (cfg.abilities or {})[code]
    return skill and skill.Art or "status-gem"
end

local function hero_effects(list, hero, code)
    local skills = game.rogue and game.rogue.skills
    if not skills then return end
    local frost = code=="H0E0"
    local owner = frost and skills.arthas or code=="H0W0" and skills.wukong
    if owner and owner.stack_view then
        local n,limit,left,chance = owner.stack_view(hero)
        if n then
            list[#list+1] = {key=frost and "B0E3" or "B0W1", priority=2, stacks=n, limit=limit,
                duration=left,ready=n>=limit,art=art(frost and "A0E3" or "A0W3"),
                procChance=not frost and chance or nil,readyText=not frost and "战意已满" or nil,
                name=frost and "霜之哀伤 · 饥渴" or "齐天战意",
                description=frost and "普攻积攒魂魄，满层后下一次普攻触发强化斩击。" or "普攻叠加战意，提高暴击概率。"}
        end
    elseif code=="H0B0" and skills.hero_damage then
        local bull = skills.hero_damage
        local time,reduction,maxHits,hits,heavy,low,armor,regen = bull.hud_status(hero)
        if not time then return end
        if time>0 then
            list[#list+1] = {key="B0B1",priority=1,name="妖王怒吼",art=art("A0B2"),duration=time,
                description=bull.can_mitigate() and ("受到伤害降低 "..reduction.."%") or "怒吼持续中"}
        end
        if armor or (low and low>0) then
            local desc = {}
            if regen then desc[#desc+1]="每秒恢复 "..regen.."% 最大生命" end
            if armor and bull.can_mitigate() then desc[#desc+1]="减伤 +"..armor.."%（与怒吼合计最多 40%）" end
            if low and low>0 then desc[#desc+1]="普攻伤害 +"..low.."%" end
            list[#list+1] = {key="B0B2",priority=1,name="妖王铁躯",art=art("A0B3"),
                description=table.concat(desc,"|n")}
        end
        if maxHits then
            list[#list+1] = {key="charge",priority=2,name="混世魔王 · 冲撞",art=art("A0B1"),
                progress=hits,limit=maxHits,ready=hits>=maxHits,description="受击蓄力，蓄满后朝目标方向施放裂地重锤触发冲撞。"}
        end
        if heavy then
            list[#list+1] = {key="heavy",priority=2,name="强化反击",art=art("A0B4"),
                ready=true,cooldown=bull.remaining_proc_cooldown(hero),description="下一次反击触发重击。"}
        end
    end
end

local triggers = {on_attack_hit="普攻命中", on_interval="周期触发", on_kill="击杀敌人"}
local function equipment(list,hero)
    local eq = game.equipment
    local config = cfg.equipment
    if not (eq and eq.instance and eq.auto_skill and config) then return end
    local seen = {}
    local function add(item,slot,kind,id,row)
        if not row or row.eventType=="none" then return end
        local key,cd = eq.auto_skill.cooldown_view(hero,kind,item.uid,id,row.eventType)
        local template = config.templates[item.templateId]
        local def = (cfg.items or {})[item.rawcode] or {}
        local source = string.format("%d 格 · %s",slot+1,def.Name or (template and template.name) or item.rawcode)
        local shared = seen[key]
        if shared then
            shared.source = shared.source.."|n"..source
            return
        end
        local trigger = triggers[row.eventType]
        local period = (kind=="auto" and row.eventType=="on_interval") and row.interval or row.internalCooldown
        local desc = row.description or ""
        if trigger then
            if row.chance and row.chance<100 then trigger=trigger.."  "..row.chance.."%" end
            if period and period>0 then trigger=trigger.."  ·  冷却 "..period.." 秒" end
            desc=desc.."|n"..trigger
        end
        local info = {key=key,priority=cd>0 and 3 or trigger and 4 or 5,art=def.Art or "status-gem",
            name=row.name,kind=kind=="auto" and "自动" or "被动",source=source,description=desc,cooldown=cd}
        seen[key] = info
        list[#list+1] = info
    end
    -- get_equipment_instances 会重建同步的 slots，异步显示只逐格查询。
    for slot=0,5 do
        local handle = eq.instance.get_item_in_slot(hero,slot)
        local item = handle and eq.instance.get_by_item(handle)
        if item then
            add(item,slot,"auto",item.autoSkillId,config.autoSkills[item.autoSkillId])
            for _,id in ipairs(item.passiveSkillIds) do add(item,slot,"passive",id,config.passives[id]) end
        end
    end
end

-- 计数器直接对应 powers.every 的取模余数。组合专属进度挂在其中一个成员上。
local counters = {
    [7]={"burn",3,4}, [13]={"spring",8,7}, [17]={"charge",4,9}, [18]={"storm",10,12},
    [19]={"shock",6}, [20]={"arrow",5}, [23]={"lava",6,nil,15,4}, [25]={"crystal",4},
    [29]={"beastBolt",4,25}, [30]={"beast",5,nil,18,3}, [31]={"spirit",4},
    [32]={"nest",8}, [33]={"thorn",8,nil,20,5}, [34]={"arcane",5},
}
local function progress(info,s,id)
    local spec = counters[id]
    if spec and (not spec[3] or s.bonds[spec[3]]) then
        info.progress = (s.tally or {})[spec[1]] or 0
        info.limit = spec[4] and s.bonds[spec[4]] and spec[5] or spec[2]
        if spec[3] then info.progressName=game.adventure.catalog.bonds[spec[3]][1] end
    elseif id==1 then info.progress,info.limit=s.hits%4,4
    elseif id==3 then info.progress,info.limit=s.combo%3,3
    elseif id==5 then info.progress,info.limit=s.kills%10,10
    elseif id==11 and s.bonds[6] then info.progress,info.limit,info.progressName=s.combo%5,5,"破岳" end
    if id==9 and s.bonds[5] then info.ready=s.frostReady==true
    elseif id==15 and s.bonds[8] then info.ready=s.mountain==true
    elseif id==17 and s.bonds[9] then info.ready=s.charged end
end

-- 纯数值遗物不占格。组合有独立计数或就绪状态时，只保留承载该状态的成员。
-- 魔镜、箭袋和护符没有进度条，但施法、普攻或受击时会触发。
local function relic_status(s,id)
    local info={}
    progress(info,s,id)
    if info.progress~=nil or info.ready~=nil or id==2 or id==4 or id==6 then return info end
end

local function adventure(list,hero)
    local api = game.adventure
    if not (api and api.main and api.main.hud_status) then return end
    local s,now,streak,remaining = api.main.hud_status(hero)
    if not s then return end
    local catalog = api.catalog
    local function timed(key,name,icon,description)
        local expiry = s.buffs[key]
        if expiry and expiry>now then
            list[#list+1]={key=key,priority=1,art=icon,name=name,duration=expiry-now,description=description}
        end
    end
    if streak and streak.attackSpeed > 0 then
        list[#list+1] = {key="adventure.fury",priority=1,art="ReplaceableTextures\\CommandButtons\\BTNBloodLust.blp",
            name=streak.title,duration=remaining,description=string.format("攻击速度 +%d%%",streak.attackSpeed)}
    end
    timed("adventure.banner","胜利战旗",(cfg.buffs.BZ03 or {}).Buffart or "status-gem","攻击速度 +25%")
    local deadlines = {[6]=s.nextReflect,[33]=s.thornAt,[25]=s.bonds[23] and s.frostAt or nil}
    for id,def in ipairs(catalog.items) do
        local info = s.collected[id] and relic_status(s,id)
        if info then
            info.key,info.kind,info.name,info.description="relic:"..id,"遗物",def[1],def[2]
            info.art=string.format("war3mapUI\\jiudou_rogue_reward\\assets\\relic-%02d.blp",id)
            if deadlines[id] then info.cooldown=math.max(0,deadlines[id]-now) end
            if id==25 and s.bonds[23] then info.description=info.description.."|n霜雷 · 冷却 3 秒" end
            for _,k in ipairs(catalog.related[id]) do
                if s.bonds[k] then
                    local bond=catalog.bonds[k]
                    info.description=info.description.."|n|cff90e7ae"..bond[1].."|r  "..bond[3]
                end
            end
            local active=info.ready or info.progress or (info.cooldown or 0)>0
            info.priority=active and 3 or 4
            list[#list+1]=info
        end
    end
end

local function native(list,_,_,buffs)
    local seen={}
    for _,info in ipairs(list) do seen[info.key]=true end
    for _,b in ipairs(buffs) do
        if not seen[b.code] then
            list[#list+1]={key=b.code,priority=1,art=b.art,name=b.name,description=b.description,debuff=red[b.code]}
            seen[b.code]=true
        end
    end
end

local sources={hero_effects,native,equipment,adventure}
function M.summon_snapshot(buffs)
    local list={}
    native(list,nil,nil,buffs)
    return list
end

function M.snapshot(hero,code,buffs,report)
    local list={}
    for i,source in ipairs(sources) do
        local ok,err=pcall(source,list,hero,code,buffs)
        if not ok and report then report(i,err) end
    end
    -- 同优先级按来源顺序、装备格位和遗物编号稳定排列，秒数变化不导致重排。
    for i,info in ipairs(list) do info.order=i end
    table.sort(list,function(a,b)
        if a.priority==b.priority then return a.order<b.order end
        return a.priority<b.priority
    end)
    return list
end

JiuDou.publish("gameplay.hud.status",M)
return M
