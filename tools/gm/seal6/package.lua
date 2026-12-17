-- Install the experimental six-slot system only into the offline GM MPQ copy.
local P={}
local dir="tools/gm/seal6/"

local function change(s,needle,into)
    local a,b=s:find(needle,1,true)
    assert(a and not s:find(needle,b+1,true),"six-slot build anchor: "..needle)
    return s:sub(1,a-1)..into..s:sub(b+1)
end

local function section(s,first,last,body)
    local a=s:find(first,1,true)
    local b=s:find(last,a and a+1 or 1,true)
    assert(a and b,"six-slot build section: "..first)
    return s:sub(1,a-1)..body.."\n\n"..s:sub(b)
end

function P.runtime(s)
    s=s:gsub("\r\n","\n")
    s=section(s,"local function warehouse(kind)","-- 只组合数值",
        "local function warehouse(kind) return rules.fixture(kind) end")
    s=change(s,"local function projectSeal(ctx)",[[local effects=require("jd_seal6_effects")
local function projectSeal(ctx)]])
    s=change(s,[[    if not stats.set_permanent(p.unit,v.totalDamageBp,v.totalLifeBp+(p.stats and p.stats.life or 0)) then]],[[    effects.equip(p.unit,p.stats and p.stats.effect)
    local projected
    if p.stats then projected=stats.set_source(p.unit,"seal.gm",p.stats.attrs)
    else stats.clear_source(p.unit,"seal.gm") projected=true end
    if not projected or not stats.set_permanent(p.unit,v.totalDamageBp,v.totalLifeBp) then]])
    s=change(s,'local ctx={id=id,player=p,adventure=s,originalEvent=p.event,hero=h,rev=0}',
        'local ctx={id=id,player=p,adventure=s,originalEvent=p.event,hero=h,rev=0}\n    effects.bind(ctx,scope)')
    s=change(s,'        meta.cultivation.view,seal.view,seal.localEdit=base,view,nil',
        '        meta.cultivation.view,seal.view,seal.localEdit=base,view,nil\n        stats.clear_source(p.unit,"seal.gm")')
    s=change(s,'seal [mix/clear] / sand 数量','seal [mix/clear] / sealdrop [关卡] / sand 数量')
    s=change(s,'    elseif op=="seal" and',[[    elseif op=="sealdrop" then
        local stage=number(a,20,20)
        if not stage or stage<1 then return invalid("-gm sealdrop 1~20") end
        local s=copy(ctx.player.s or rules.new())
        local items,why=rules.reward(s,stage,ctx.rev*48271,ctx.player.preset)
        if not items then say(id,why) return end
        replaceSeal(ctx,s)
        say(id,"模拟掉落 "..rules.tiers[items[1].q].." "..rules.names[items[1].t]..
            " 与 "..rules.tiers[items[2].q].." "..rules.names[items[2].t])
        resetBag=true
    elseif op=="seal" and]])
    return s
end

local function panel(s)
    s=change(s,'local kit = "jiudou_combat:seal_"','local kit = "jiudou_combat:seal_"\nlocal seal6=require("jd_seal6_panel")')
    s=change(s,'"偏好与定向","战印战果","巡界活动"','"偏好与定向",false,"巡界活动"')
    s=change(s,'return "其余八种随机"','return "未收录优先"')
    s=section(s,'local function line(item,key)','-- 通过预分配','')
    s=section(s,'local function comparison(','local function preview(',[[local function handlers(ui)
    return {link=link_name,command=command,salvage=salvage,manage=can_manage(ui.v),clear=can_clear(ui.v)}
end
local function loadout(ui,s) seal6.render(ui,s,handlers(ui)) end]])
    s=s:gsub('#s%.bag>36','#s.bag>rules.capacity'):gsub('#v%.s%.bag>36','#v.s.bag>rules.capacity')
    s=change(s,'math.min(#s.bag,36).."/36   收件 "..math.max(0,#s.bag-36)', 'math.min(#s.bag,rules.capacity).."/"..rules.capacity.."   收件 "..math.max(0,#s.bag-rules.capacity)')
    s=change(s,'    ui.text(0.015,0.009,0.198,(activity and "活动   " or "战印   ")..(v.immediate and "GM 测试 · 即时生效" or phases[v.phase] or "")..clock,gold,11)',[[    local heading=(activity and "活动   " or "战印   ")..(v.immediate and "GM 测试 · 即时生效" or phases[v.phase] or "")..clock
    if ui.portrait and v.immediate then heading="战印 · GM 即时生效" end
    ui.text(0.015,0.009,0.198,heading,gold,ui.portrait and 9 or 11)]])
    s=change(s,'        ui.text(0.214,0.009,0.222,store,cyan)',
        '        ui.text(0.214,0.009,ui.portrait and 0.264 or 0.222,store,cyan,ui.portrait and 8 or nil)')
    s=change(s,'        for i=1,3 do\n            ui.button(0.099+(i-1)*0.075,0.253,0.070,','        for i=1,6 do\n            ui.button(0.025+(i-1)*0.050,0.253,0.047,')
    s=change(s,'ui.text(0.025,0.256,0.075,"首组套系",gold)','ui.text(0.025,0.239,0.300,"前三胜可集齐首套",gold,8)')
    s=change(s,'"取消"..rules.lines.a[s.focus].."定向 · 40砂"','"取消词条定向 · 40砂"')
    s=section(s,'local function preferences(','local function results(',[[local function preferences(ui,s) seal6.preferences(ui,s,handlers(ui)) end]])
    s=section(s,'local function results(','local function references(','')
    s=change(s,'    elseif ui.page==4 then results(ui,s)\n','')
    s=change(s,'or function() ui.page=v.loot and 4 or 2 end',[[or function()
                    ui.page=v.loot and 1 or 2
                    if v.loot then seal6.locateReward(ui,v.s,v.loot) end
                end]])
    s=change(s,'            select_item(ui,v.loot and v.loot[1])\n            show(ui,4)',
        '            seal6.locateReward(ui,v.s,v.loot)\n            show(ui,1)')
    s=section(s,'    for i=first,last do','    ui.lightSeal(not activity)',[[    local function switch(i)
        ui.page,ui.confirm,ui.refs,ui.unequip=i,nil,nil,nil
    end
    if activity then
        for i=first,last do
            ui.button(0.015+(i-first)*width,0.035,width-0.004,titles[i],function() switch(i) end,
                ui.page==i and not ui.confirm and not ui.refs)
        end
    else
        seal6.nav(ui,titles,switch)
    end
    ui.sealContent=not activity and (ui.page~=1 or ui.confirm~=nil or ui.refs~=nil)]])
    s=change(s,'    else loadout(ui,s) end\n','    else loadout(ui,s) end\n    ui.sealContent=false\n')
    s=change(s,'    ui.n,ui.k=0,0','    ui.n,ui.k=0,0\n    seal6.hide(ui)')
    s=change(s,'    for i=1,48 do\n        ui.labels[i]', '    for i=1,152 do\n        ui.labels[i]')
    s=change(s,'        place(ui.labels[ui.n],pane,x,y,w,h or 0.018)',
        '        local sx,sy=ui.layoutScale or 1,ui.layoutScaleY or 1\n        x,w=seal6.contentX(ui,x,w)\n        place(ui.labels[ui.n],pane,x*sx,y*sy,w*sx,(h or 0.018)*sy)')
    s=change(s,'        place(ui.buttons[ui.k],pane,x,y,w,h or 0.022)',
        '        local sx,sy=ui.layoutScale or 1,ui.layoutScaleY or 1\n        x,w=seal6.contentX(ui,x,w)\n        place(ui.buttons[ui.k],pane,x*sx,y*sy,w*sx,(h or 0.022)*sy)')
    s=change(s,'    if force or state~=ui.cache or (ui.page==4 and v.phase=="main") then',
        '    local resized=seal6.updateLayout(ui)\n    if force or resized or state~=ui.cache then')
    s=change(s,'    ui.text(0.015,0.305,0.493,note,(ui.hint or ui.page<=4 and v.locked) and warn or dim)',[[    local noteColor=(ui.hint or ui.page<=4 and v.locked) and warn or dim
    if ui.portrait then
        if v.immediate and not ui.hint and (not v.message or v.message=="") then
            note="当前专精即时生效 · 其他预设供试配"
        end
        local x=ui.page==1 and 0.281 or 0.115
        ui.text(x,0.404,0.647-x,note,noteColor,8,nil,0.015)
    else
        ui.text(0.015,0.305,0.493,note,noteColor)
    end]])
    s=change(s,'ui.button(0.520,0.303,0.128,"返回双王加赛"',
        'ui.button(ui.portrait and 0.010 or 0.520,ui.portrait and 0.213 or 0.303,ui.portrait and 0.091 or 0.128,"返回双王加赛"')
    s=change(s,'ui.button(0.520,0.303,0.128,"结束整备"',
        'ui.button(ui.portrait and 0.010 or 0.520,ui.portrait and 0.213 or 0.303,ui.portrait and 0.091 or 0.128,"结束整备"')
    s=change(s,'        ui.open=false\n        ui.confirm,ui.refs=nil,nil','        ui.open=false\n        ui.confirm,ui.refs,ui.unequip=nil,nil,nil')
    s=change(s,'    controls(ui)\n    core.timer.every',[[    controls(ui)
    seal6.init(ui)
    core.timer.every(0.15,function() seal6.animate(ui) end,scope)
    core.timer.every]])
    s=change(s,'ui.preset=ui.activePreset\n    end','ui.preset,ui.part,ui.statOffset=ui.activePreset,0,0\n    end')
    return s
end

local function tab(s)
    s=change(s,'local attribute_config = JiuDou.config.attributes','local display = require("jd_seal6_attributes")')
    s=section(s,'local function ordered_definitions()','local function format_value(','')
    s=change(s,'ipairs(ordered_definitions())','ipairs(display.configured())')
    for id,label in pairs({
        level="等级",experience="经验",experience_bonus_percent="经验加成",
        gold_drop_bonus_percent="金币掉落加成",special_spawn_bonus_percent="特殊怪生成概率加成",
        normal_monster_spawn="普通怪召唤",elite_monster_spawn="精英怪召唤",
    }) do
        s=change(s,'"'..label..'：','display.label("'..id..'").."：')
    end
    return s
end

local function main(s)
    s=change(s,'    for i=1,3 do if s.presets[index][i]>0 then','    for i=1,6 do if s.presets[index][i]>0 then')
    s=change(s,'    p.stats=stats\nend',[[    p.stats=stats
    if p.s then JiuDou.gameplay.hero.stats.set_source(hero,"seal.gm",stats.attrs) end
    require("jd_seal6_effects").equip(hero,stats.effect)
end]])
    s=change(s,'#p.s.bag>36','#p.s.bag>rules.capacity')
    return s
end

local function combat(s)
    s=change(s,'local module = {}','local module = {}\nlocal seal6=require("jd_seal6_effects")')
    s=change(s,'    local basic = report.isBasicAttack\n',[[    if report.origin=="seal6.follow" and active_call then
        if write_event_damage(active_call.amount) then
            report.amount,report.adjustedAmount=active_call.amount,active_call.amount
        end
        return true
    end
    local basic = report.isBasicAttack
]])
    s=change(s,'    local amount = raw_amount\n    if owner', '    local amount = raw_amount\n    local crit = 1\n    if owner')
    s=change(s,'            amount = amount * stat(owner, prefix .. "_crit_damage_percent", 150) / 100',
        '            crit = stat(owner, prefix .. "_crit_damage_percent", 150) / 100\n            amount = amount * crit\n            report.seal6Crit = true')
    s=change(s,'    if amount == raw_amount then return true end',
        '    report.seal6CritFactor=crit\n    amount=seal6.incoming(report.target,amount)\n    if amount == raw_amount then return true end')
    s=change(s,'    if owner and adventure and adventure.damage_bonus then',
        '    if report.origin=="seal6.follow" then finalPercent=0 end\n    if report.origin~="seal6.follow" and owner and adventure and adventure.damage_bonus then')
    s=change(s,'    if owner and report.amount > 0 and (is_basic_attack or boss or extraPercent+finalPercent>0 or permanent>0) then',
        '    if report.origin~="seal6.follow" and owner and report.amount > 0 and (is_basic_attack or boss or extraPercent+finalPercent>0 or permanent>0) then')
    s=change(s,'    local steal = is_basic_attack and stat(owner, "lifesteal_percent") or 0',[[    if sourceKind and report.amount>0 then
        seal6.attack(owner,report,base/(report.seal6CritFactor or 1))
    end
    local steal = is_basic_attack and stat(owner, "lifesteal_percent") or 0]])
    s=change(s,'        recovery.apply_fixed(owner, math.floor(actual * steal / 100), "combat.lifesteal", owner)',
        '        local request=math.floor(actual * steal / 100)\n        seal6.steal(owner,request)\n        recovery.apply_fixed(owner, request, "combat.lifesteal", owner)')
    return s
end

function P.install(get,read,save,asset)
    for _,module in ipairs({"config","rules","panel","effects","attributes"}) do
        save("jd_seal6_"..module..".lua",get(dir..module..".lua"))
    end
    for key,patch in pairs({["seal/main"]=main,["seal/panel"]=panel,["combat/damage"]=combat,["hero/ui/attributes"]=tab}) do
        save(key,patch(read(key):gsub("\r\n","\n")))
    end
    for _,name in ipairs({"hero_damage","wukong","houyi","arthas"}) do
        local key="rogue/skills/"..name
        local source=read(key):gsub("\r\n","\n")
        source=change(source,"local spell_trigger = nil","local spell_trigger = nil\nlocal seal6Effects = require(\"jd_seal6_effects\")")
        local declaration=(name=="arthas" or name=="wukong") and "        local ability_id = jass.GetSpellAbilityId()" or "        local ability = jass.GetSpellAbilityId()"
        save(key,change(source,declaration,declaration..'\n        seal6Effects.beginCast(hero,'..
            ((name=="arthas" or name=="wukong") and "ability_id" or "ability")..")"))
    end
    local function pack(name)
        local data=get(dir.."texture/"..name..".blp")
        assert(data:sub(1,4)=="BLP1",name)
        asset("UI\\JiuDou\\Seal6\\"..name..".blp",data)
    end
    for t=1,36 do pack(string.format("seal%02d",t)) end
    for q=1,5 do
        for frame=0,(q>=4 and 15 or 0) do pack("rim"..q.."_"..frame) end
    end
    pack("selection")
end

return P
