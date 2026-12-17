--- 战印与巡界活动。所有客户端以同一顺序建立控件。浏览、筛选和确认仅修改本地视图，
--- 装备、分解、强化等操作一律通过 main.send 传递所见的版本和编号。
local M, current = {}, nil
local j, core, api = J.Common, JiuDou.core, JiuDou.gameplay
local main = JiuDou.module("gameplay.seal.main")
local rules = JiuDou.module("gameplay.seal.rules")
local kit = "jiudou_combat:seal_"
local idle, on = "UI\\JiuDou\\row.blp", "UI\\JiuDou\\row-on.blp"
local chip = "UI\\JiuDou\\chip.blp"
local gold, cyan, dim = "|cfff6d48b", "|cff83e4e7", "|cffb3c8c1"
local good, warn, gray = "|cff99e5b1", "|cffffad72", "|cff85918e"
local quality = {"|cff99e5b1","|cff72beff","|cffd79bff","|cffffb45a","|cffff7777"}
local phases = {main="主线 · 仅查看",prepare="挑战准备",fight="加赛 · 仅查看",switch="双王换场",manage="通关整备"}
local titles = {"战印配装","战印预告","偏好与定向","战印战果","巡界活动","双王加赛"}
local base = {"首领直伤","生命上限","清怪直伤"}
local pairsText = {"普攻 +3%", "技能 +3%", "生命 +3%"}
local variants = {"并肩  普攻 +2%  召唤 +1%", "御器  技能 +2%  装备 +1%", "反攻  生命 +2%  英雄打王 +1%"}
local function pct(n)
    return string.format("%.2f%%",n/100)
end
local function tint(color, str)
    return color .. str .. "|r"
end
local function link_name(p)
    local h = api.meta.heroes.list[math.ceil(p/2)]
    return h.name .. " · " .. api.rogue.talents.path(h.code,(p-1)%2+1)[1]
end
local function template(t)
    if not t or t==0 then return "其余八种随机" end
    return rules.sets[rules.set(t)] .. "·" .. rules.names[t]
end
local function item_name(item)
    return tint(quality[item.q],rules.tiers[item.q] .. " " .. template(item.t))
end
local function line(item,key)
    local v = item[key]
    if not v or v==0 then return "" end
    local name, grade, n = rules.line(key,v)
    return tint(grade=="S" and gold or dim, name .. " " .. grade .. " +" .. pct(n))
end
local function lines(item)
    local result = {}
    for _, key in ipairs({"a","b","c"}) do
        if (item[key] or 0)>0 then result[#result+1]=line(item,key) end
    end
    return table.concat(result,"   ")
end
local function set_text(stats)
    if stats.pair==0 then return "尚未激活套装" end
    return rules.sets[stats.pair] .. "  " .. (stats.variant and variants or pairsText)[stats.pair]
end
local function status(s,slot)
    local n = s.levels[slot]
    return rules.parts[slot] .. " +" .. n
end

-- 通过预分配的文字和按钮池重绘。点击回调只引用本次显示的操作，翻页不建立新 Frame。
local function place(control,parent,x,y,w,h)
    return control:size(w,h):relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y)
end
local function controls(ui)
    local pane = ui.body
    ui.labels, ui.buttons, ui.actions = {}, {}, {}
    for i=1,48 do
        ui.labels[i] = UIText(kit.."label"..i,pane):show(false)
    end
    for i=1,48 do
        local b = UIButton(kit.."btn"..i,pane,{_hasBorder=false,_hasMark=false}):show(false)
        b:onEvent(eventKind.uiLeftClick,function()
            local action = ui.actions[i]
            if ui.open and not ui.closed and b:isShow() and action then
                ui.hint = nil
                action()
                if ui.open then ui.refresh(true) end
            end
        end)
        ui.buttons[i]=b
    end
    function ui.text(x,y,w,value,color,size,align,h)
        ui.n=ui.n+1
        place(ui.labels[ui.n],pane,x,y,w,h or 0.018):fontSize(size or 9)
            :textAlign(align or TEXT_ALIGN_LEFT):text(color and tint(color,value) or value):show(true)
    end
    function ui.button(x,y,w,value,action,lit,h,font)
        ui.k=ui.k+1
        ui.actions[ui.k]=action
        place(ui.buttons[ui.k],pane,x,y,w,h or 0.022):fontSize(font or 9)
            :texture(lit and on or idle):text(action and value or tint(gray,value)):show(true)
    end
end

local function select_item(ui,item)
    ui.selected=item and item.id or nil
    if item then ui.slot=rules.part(item.t) end
end
local function can_manage(v)
    return v.s and v.sealEligible and not v.done and not v.locked and v.phase=="manage"
end
local function can_clear(v)
    return can_manage(v) or v.s and v.sealEligible and not v.locked and v.phase=="prepare"
        and not v.skip and #v.s.bag>36
end

local function command(ui,op,x,y)
    local v = ui.v
    local p, rev, phase = ui.preset, v.s and v.s.rev or 0, v.phase
    return function()
        local now = main.view(ui.id)
        if not now or (now.s and now.s.rev or 0)~=rev or now.phase~=phase or now.done then
            ui.hint="状态已更新，请重新选择"
            return
        end
        ui.confirm=nil
        if main.send(op,x or 0,y or 0,p,rev)==false then ui.hint="指令未发送，请稍后重试" end
    end
end
local function ask(ui,title,op,x,y,details,items)
    local confirm = {title=title,details=details,items=items,page=1,rev=ui.v.s and ui.v.s.rev or 0,
        send=command(ui,op,x,y)}
    return function() ui.confirm=confirm end
end

local function pager(ui,x,y,w,page,total,change)
    ui.button(x,y,0.050,"上一页",page>1 and function() change(page-1) end)
    ui.text(x+0.052,y+0.002,w-0.104,page.." / "..total,dim,9,TEXT_ALIGN_CENTER)
    ui.button(x+w-0.050,y,0.050,"下一页",page<total and function() change(page+1) end)
end

local function confirm_page(ui)
    local c=ui.confirm
    ui.text(0.025,0.079,0.610,c.title,gold,12)
    ui.text(0.025,0.105,0.610,c.details,dim,10,nil,0.043)
    if c.items then
        for row=1,5 do
            local item=c.items[(c.page-1)*5+row]
            if item then
                ui.text(0.025,0.151+(row-1)*0.023,0.610,
                    "#" .. item.id .. "   " .. item_name(item) .. "      " .. lines(item)
                    .. tint(gold,"   +"..rules.salvage[item.q].." 砂"))
            end
        end
        if #c.items>5 then
            pager(ui,0.025,0.273,0.190,c.page,math.ceil(#c.items/5),function(n) c.page=n end)
        end
    end
    ui.button(0.415,0.271,0.099,"取消",function() ui.confirm=nil end)
    ui.button(0.524,0.271,0.110,tint(gold,"确认"..c.title),c.send,true)
end

local function salvage(ui,items,sand,id)
    if #items==0 then return function() ui.hint="没有可批量分解的绿蓝重复件" end end
    local text = string.format("共 %d 件，印砂 %d → %d。星级保留，单件消失，无法撤销。",#items,ui.v.s.sand,ui.v.s.sand+sand)
    if not id then text=text.."|n保留每种最后一件及本局掉落、比较中、锁定、在用或含 S 词条的战印。" end
    return ask(ui,id and "分解" or "批量分解",id and "salvage" or "batch",id or ui.selected or 0,0,text,items)
end

local function comparison(ui,stats,nextStats)
    local function delta(y,label,a,b,over)
        local color = b>a and good or b<a and warn or dim
        ui.text(0.015,y,0.046,label,dim)
        ui.text(0.062,y,0.089,ui.v.s and (pct(a).." → "..pct(b)) or "—  →  —",color,9)
        if over and over>0 then ui.text(0.150,y,0.042,pct(over),gray,8,TEXT_ALIGN_RIGHT) end
    end
    ui.text(0.015,0.067,0.180,"当前 → 试穿           灰字为溢出",gold,9)
    local target = ({"boss","elite","normal"})[ui.enemy]
    for i,label in ipairs({"首领","精英","普通怪"}) do
        ui.button(0.015+(i-1)*0.060,0.087,0.057,label,function() ui.enemy=i end,ui.enemy==i)
    end
    for i,src in ipairs({"basic","skill","summon","equipment"}) do
        local amount = rules.damage(stats,src,target)
        local nextAmount,over = rules.damage(nextStats,src,target)
        delta(0.111+(i-1)*0.019,({"普攻","技能","召唤","装备"})[i],amount,nextAmount,over)
    end
    delta(0.187,"生命",stats.life,nextStats.life,math.max(0,nextStats.c[1]-100))
    delta(0.206,"治疗",stats.heal,nextStats.heal,math.max(0,nextStats.c[2]-500))
    delta(0.225,"回蓝",stats.mana,nextStats.mana,math.max(0,nextStats.c[3]-500))
    ui.text(0.015,0.248,0.180,"当前  "..(ui.v.s and set_text(stats) or "—"),dim,8)
    ui.text(0.015,0.268,0.180,"试穿  "..(ui.v.s and set_text(nextStats) or "—"),cyan,8)
end

local function upgrade(ui,s,slot,level)
    local price = rules.cost(s,slot,level)
    if not price or s.sand<price then return nil end
    local old = s.levels[slot]
    local info = status(s,slot).." → +"..level.."    消耗 "..price.." 砂    余额 "..(s.sand-price)
        .."|n装备后"..base[slot].." +"..pct(4*(level-old)).."。八套预设共享强化等级，下局生效。"
    return ask(ui,"强化", "upgrade", slot,level,info)
end

local function equipment(ui,s,stats,item)
    local can, clear = can_manage(ui.v), can_clear(ui.v)
    local preset,slot = s.presets[ui.preset],ui.slot
    ui.button(0.202,0.066,0.033,"上",function() ui.preset=(ui.preset-2)%8+1 end)
    ui.text(0.237,0.068,0.128,link_name(ui.preset),gold,9,TEXT_ALIGN_CENTER)
    ui.button(0.366,0.066,0.033,"下",function() ui.preset=ui.preset%8+1 end)
    for i=1,3 do
        local worn = rules.find(s,preset[i])
        local desc = worn and (item_name(worn).." +"..pct(stats.main[i])) or (preset[i]==0 and "空位 · 自动补齐" or "已卸空")
        local caption=ui.v.s and (status(s,i).."   "..desc) or (rules.parts[i].."印   —   "..base[i])
        ui.button(0.202,0.092+(i-1)*0.026,0.197,caption,function()
            ui.slot=i
            select_item(ui,worn)
        end,i==slot)
    end
    local level, target = s.levels[slot],s.levels[slot]
    for l=level+1,10 do
        local cost=rules.cost(s,slot,l)
        if cost and cost<=s.sand then target=l end
    end
    local price = level<10 and rules.cost(s,slot,level+1)
    ui.button(0.202,0.172,0.096,not ui.v.s and "强化" or price and ("强化"..rules.parts[slot].." · "..price.."砂") or "已满级",
        can and price and upgrade(ui,s,slot,level+1))
    ui.button(0.302,0.172,0.097,target>level and ("连升至 +"..target) or "连续强化",
        can and target>level and upgrade(ui,s,slot,target))
    local worn=rules.find(s,preset[slot])
    local off = clear and worn and ask(ui,"卸下","off",slot,0,"卸下 "..item_name(worn).."，保留空槽。|n涉及的套装将随剩余件数调整，下局生效。")
    ui.button(0.202,0.199,0.096,"卸下"..rules.parts[slot].."印",off)
    local change
    if can and stats.three then
        local effect = (stats.variant and pairsText or variants)[stats.pair]
        change = ask(ui,"切换套效","variant",stats.variant and 0 or 1,0,
            "现有套效  "..set_text(stats).."|n切换为  "..effect.."，两种效果互斥。")
    end
    ui.button(0.302,0.199,0.097,stats.variant and "恢复两件" or "三件变体",change)
    if item then
        local text = "#"..item.id.."   "..item_name(item).."   "..rules.star(s.counts[item.t]).."星"
        ui.text(0.202,0.227,0.197,text)
        local primary = base[rules.part(item.t)].." +"..pct(rules.primary(s,item))
        ui.text(0.202,0.245,0.197,primary.."    第"..item.stage.."关",cyan)
        ui.text(0.202,0.263,0.197,line(item,"a").."    "..line(item,"b"),nil,8)
        ui.text(0.202,0.280,0.197,line(item,"c"),nil,8)
    else
        ui.text(0.202,0.238,0.197,rules.parts[slot].."印  ·  主属性  "..base[slot],cyan)
        ui.text(0.202,0.260,0.197,"同套两件激活，三件可切换变体",dim)
    end
end

local function filtered(ui,s)
    local result={}
    local f=ui.filters
    for i=#s.bag,1,-1 do
        local item=s.bag[i]
        local used=#rules.refs(s,item.id)>0
        if (f[1]==0 or f[1]==rules.part(item.t)) and (f[2]==0 or f[2]==rules.set(item.t))
            and (f[3]==0 or f[3]==item.q) and (f[4]==0 or (f[4]==1)==item.lock)
            and (f[5]==0 or f[5]==1 and used or f[5]==2 and not used
                or f[5]==3 and s.presets[ui.preset][rules.part(item.t)]==item.id) then
            result[#result+1]=item
        end
    end
    return result
end

local function inventory(ui,s,item)
    local x,w=0.408,0.240
    local filters = {rules.parts,rules.sets,rules.tiers,{"锁定","未锁"},{"在用","闲置","本套"}}
    for i,name in ipairs({"部位","套系","品质","锁","引用"}) do
        local val=ui.filters[i]
        ui.button(x+(i-1)*0.049,0.066,0.046,filters[i][val] or name,function()
            ui.filters[i]=(val+1)%(#filters[i]+1)
            ui.sheet=1
        end,val>0)
    end
    local result = filtered(ui,s)
    local pages = math.max(1,math.ceil(#result/9))
    ui.sheet=math.min(ui.sheet,pages)
    for i=1,9 do
        local entry = result[(ui.sheet-1)*9+i]
        local left,top=x+((i-1)%3)*0.081,0.093+math.floor((i-1)/3)*0.038
        if entry then
            local name = tint(quality[entry.q],template(entry.t))
            local refs = rules.refs(s,entry.id)
            local _, position = rules.find(s,entry.id)
            -- 小格优先保留锁定与引用标记，选中详情与操作仍使用完整永久编号。
            local short=tostring(entry.id)
            if #short>6 then short="…"..short:sub(-5) end
            local tag = (position>36 and "收" or "#") .. short .. (entry.lock and " 锁" or "") .. (#refs>0 and " 用" or "")
            ui.button(left,top,0.078,
                name.."|n"..tag,function() select_item(ui,entry) end,entry.id==ui.selected,0.035,9)
        else
            ui.button(left,top,0.078,"",nil,false,0.035,9)
        end
    end
    pager(ui,x,0.209,w,ui.sheet,pages,function(n) ui.sheet=n end)
    local clear, manage = can_clear(ui.v), can_manage(ui.v)
    local batch
    if clear then
        local items,amount=rules.batch(s,ui.selected or 0,ui.v.loot or {})
        batch=salvage(ui,items,amount)
    end
    local equip,lock,discard
    if item then
        local refs = rules.refs(s,item.id)
        local slot = rules.part(item.t)
        if manage and s.presets[ui.preset][slot]~=item.id then
            local before,after=rules.stats(s,ui.preset),rules.stats(s,ui.preset,item)
            if before.pair>0 and (before.pair~=after.pair or before.variant~=after.variant) then
                equip=ask(ui,"佩戴","equip",item.id,0,"换装将改变套效    "..link_name(ui.preset)
                    .."|n"..set_text(before).."  →  "..set_text(after))
            else equip=command(ui,"equip",item.id) end
        end
        if item.lock and clear then lock=command(ui,"unlock",item.id)
        elseif manage then lock=command(ui,"lock",item.id) end
        if clear and #refs==0 and not item.lock then discard=salvage(ui,{item},rules.salvage[item.q],item.id) end
        if #refs>0 then
            ui.button(x,0.235,w,"被 "..#refs.." 套引用 · 查看全部",function()
                local names={}
                for _, id in ipairs(refs) do names[#names+1]={label=link_name(id),preset=id} end
                ui.refs=names
            end,false,0.020)
        else
            ui.text(x,0.237,w,item.lock and "已锁定，解锁后可分解" or "无引用 · 可分解为 "..rules.salvage[item.q].." 砂",dim,9,TEXT_ALIGN_CENTER)
        end
    else
        local hint=#s.bag==0 and "通关后击败铸印尊者，参战达标可获两枚战印"
            or #result==0 and "暂无符合条件的战印" or "点击仓库战印，试穿并比较属性"
        ui.text(x,0.237,w,hint,dim,9,TEXT_ALIGN_CENTER)
    end
    ui.button(x,0.264,0.065,"下局佩戴",equip,equip~=nil)
    ui.button(x+0.068,0.264,0.049,item and item.lock and "解锁" or "锁定",lock)
    ui.button(x+0.120,0.264,0.049,"分解",discard)
    ui.button(x+0.172,0.264,0.068,"批量分解",batch)
end

local function loadout(ui,s)
    local item=rules.find(s,ui.selected or 0)
    local stats=rules.stats(s,ui.preset)
    local nextStats=item and rules.stats(s,ui.preset,item) or stats
    comparison(ui,stats,nextStats)
    equipment(ui,s,stats,item)
    inventory(ui,s,item)
end

local function preview(ui,s)
    local stage=ui.v.stage or 1
    local band=rules.band(stage)
    local drop=rules.rates[band]
    local first,second=rules.preview(s)
    ui.text(0.025,0.076,0.302,"铸印尊者  ·  第 "..stage.." 关",gold,12)
    ui.text(0.025,0.103,0.300,"参战达标后个人获得两枚战印和 "..rules.sand[band].." 印砂",cyan)
    ui.text(0.025,0.127,0.300,ui.v.s and ("第一枚    "..template(first).."     第二枚    "..template(second)) or "未读到战印档，以下仅展示新档规则",dim)
    local guarantee = stage>=11 and s.pity[3]>=11 and 5 or stage>=6 and s.pity[2]>=4 and 4
        or s.pity[1]>=3 and 3
    local newbie=s.wins==0 and "首次击杀同套天、地印均至少稀有"
        or s.wins==1 and "第二次击杀首件至少史诗"
        or guarantee and ("本次至少一枚"..rules.tiers[guarantee].."或以上品质")
        or "本次按自然概率掉落，两枚独立抽取"
    ui.text(0.025,0.151,0.300,newbie,gold)
    ui.text(0.025,0.174,0.300,"单件自然概率",dim)
    for i=1,5 do
        ui.text(0.025+(i-1)*0.058,0.194,0.058,rules.tiers[i].." "..drop[i].."%",quality[i],8)
    end
    ui.text(0.025,0.219,0.310,"距保底   紫 "..(4-s.pity[1]).." 次    橙 "..(stage>=6 and (5-s.pity[2]).." 次" or "冻结")
        .."    红 "..(stage>=11 and (12-s.pity[3]).." 次" or "冻结"),dim)
    if s.wins==0 then
        local choose = ui.v.s and ui.v.phase=="prepare" and ui.v.sealEligible and not ui.v.locked and not ui.v.skip or can_manage(ui.v)
        ui.text(0.025,0.256,0.075,"首组套系",gold)
        for i=1,3 do
            ui.button(0.099+(i-1)*0.075,0.253,0.070,rules.sets[i],choose and command(ui,"prefer",i),ui.v.s and i==rules.set(first))
        end
    else
        ui.button(0.025,0.251,0.131,"查看掉落偏好",function() ui.page=3 end)
        if s.focus>0 then
            local cancel=ui.v.sealEligible and not ui.v.locked and not ui.v.skip and
                (ui.v.phase=="prepare" or can_manage(ui.v))
            ui.button(0.160,0.251,0.156,"取消"..rules.lines.a[s.focus].."定向 · 40砂",cancel and command(ui,"focus",0))
        end
    end
    ui.text(0.352,0.077,0.285,"75 秒内击败首领",gold,11)
    ui.text(0.352,0.105,0.285,"躲开扇形重击。首领剩余 70%、35% 生命时|n"
        .."会短暂无敌。英雄站在亮起的印台上 1 秒即可|n"
        .."破印，成功后获得 4 秒安全输出时间。|n|n"
        .."造成 1% 伤害、成功踩台或为队友有效治疗|n"
        .."其生命上限的 10%，达成任意一项即算参战。|n"
        .."阵亡后留场仍可领奖，离场、失败均不发放。",dim,9,nil,0.126)
    if #s.bag>36 then
        ui.button(0.352,0.252,0.260,tint(warn,"剩余不足两格 · 点击整理仓库"),function() ui.page=1 end,true)
    else
        ui.text(0.352,0.253,0.282,"准备结束自动参战，可在双王加赛页投票或跳过。",cyan)
    end
end

local function preferences(ui,s)
    local manage=can_manage(ui.v)
    ui.text(0.025,0.074,0.300,"模板进度    1 / 3 / 6 件升星",gold,11)
    for t=1,9 do
        local part, set=rules.part(t),rules.set(t)
        local count=s.counts[t]
        ui.button(0.025+0.100*(part-1),0.105+0.052*(set-1),0.096,
            template(t).."|n"..rules.parts[part].."  "..(ui.v.s and (rules.star(count).."星  "..count.."/6") or "—"),
            manage and s.wins>=27 and command(ui,"target",t),s.wins>=27 and t==s.target,0.047)
    end
    ui.text(0.025,0.266,0.304,"分解保留星级。全三星后点左侧模板定向首件。",dim)
    ui.text(0.349,0.074,0.287,"下组套系",gold,11)
    for i=0,3 do
        ui.button(0.349+i*0.071,0.103,0.067,rules.sets[i] or "轮转",
            manage and s.wins<27 and command(ui,"prefer",i),ui.v.s and s.prefer==i)
    end
    ui.text(0.349,0.131,0.291,"每轮九枚，已开始的三件组不变。|n已完成 "..(ui.v.s and math.min(s.wins,27) or "—").." / 27 次，满星后首件可定向。",dim,9,nil,0.041)
    ui.text(0.349,0.181,0.291,"下次首件 · "..(ui.v.s and template(s.target) or "—").."    战法定向",gold,10)
    for i,name in ipairs({"取消","强袭","术法","驭灵"}) do
        ui.button(0.349+(i-1)*0.071,0.209,0.067,name,manage and s.wins>=27 and command(ui,"focus",i-1),ui.v.s and s.focus==i-1)
    end
    ui.text(0.349,0.241,0.290,"预选不扣砂。成功领取首件时消耗 40 印砂。|n档位仍为随机，失败保留设置。",dim,9,nil,0.042)
end

local function results(ui,s)
    local v=ui.v
    local data=v.lootState or s
    if v.loot and v.loot[1] then
        local fee=v.focusUsed and v.focusUsed>0 and ("    "..rules.lines.a[v.focusUsed].."定向 -40 砂") or ""
        ui.text(0.020,0.071,0.621,"铸印尊者 · 个人战利品   +"..(v.lootSand or rules.sand[rules.band(v.stage)]).." 印砂"..fee.."    "..(v.status or ""),gold,11,TEXT_ALIGN_CENTER)
        for i=1,2 do
            local item=v.loot[i]
            local t=item.t
            local x=0.020+(i-1)*0.315
            local suffix=v.lootNew and v.lootNew[i] and tint(good,"新模板") or ("第 "..data.counts[t].." / 6 枚")
            local label=item_name(item).."  #"..item.id.."   "..suffix.."|n"
                ..rules.parts[rules.part(t)].."印   "..rules.star(data.counts[t]).."星    "..base[rules.part(t)].." +"..pct(rules.primary(data,item))
                .."|n"..lines(item)
            local owned=rules.find(s,item.id)
            ui.button(x,0.097,0.305,label.."|n"..(owned and "点击试穿" or "已分解"),function()
                if owned then select_item(ui,owned) ui.page=1 end
            end,owned~=nil,0.092)
        end
    else
        ui.text(0.022,0.098,0.615,v.reason or "达成主线通关并击败铸印尊者后获得个人奖励",gold,11,TEXT_ALIGN_CENTER)
        ui.text(0.022,0.135,0.615,v.phase=="main" and "开战前须预留两格，右侧仓库可查看已持有战印。" or "本局没有新增战印，已入库的主线奖励不会丢失。",dim,9,TEXT_ALIGN_CENTER)
    end
    local c=v.combat or {}
    local total=(c.basic or 0)+(c.skill or 0)+(c.summon or 0)+(c.equipment or 0)
    local shares={}
    for i,src in ipairs({"basic","skill","summon","equipment"}) do
        local ratio=total>0 and string.format("%.1f%%",(c[src] or 0)/total*100) or "—"
        shares[i]=({"普攻","技能","召唤","装备"})[i].." "..ratio
    end
    ui.text(0.025,0.202,0.605,"首领直伤占比      "..table.concat(shares,"      "),cyan,10)
    local hits=c.hits or 0
    ui.text(0.025,0.228,0.605,"攻击套效    "..(hits>0 and (hits.." 段   估算额外伤害 "..math.floor(c.extra or 0)) or "本局未触发"),dim)
    local function restore(n)
        return n and n>0 and ("+"..math.floor(n)) or "本局未触发"
    end
    ui.text(0.025,0.251,0.605,"额外有效治疗    "..restore(c.heal).."         额外有效回蓝    "..restore(c.mana),dim)
    ui.text(0.025,0.274,0.605,"实际增益取决于对局和伤害来源，估算数值不代表通关时间缩短比例。",gray)
end

local function references(ui)
    ui.text(0.024,0.082,0.600,"引用此战印的专精 · 点击查看配装",gold,11)
    for i,name in ipairs(ui.refs) do
        ui.button(0.025+((i-1)%2)*0.210,0.119+math.floor((i-1)/2)*0.037,0.197,name.label,
            function() ui.preset,ui.refs=name.preset,nil end,ui.preset==name.preset,0.029)
    end
    ui.button(0.506,0.263,0.124,"返回",function() ui.refs=nil end)
end

local themeColors = {"|cff8fbfff","|cff76e4ff","|cffff954f","|cffffd35d","|cffb3a0ff",
    "|cff84f198","|cffffc26d","|cffcd84f7","|cffff768e"}
local function event_summary(e)
    local summary=(e.reason or "未参战").."    "..(e.status or "")
    if e.awarded then
        if e.unlock then summary=summary.."    新获 "..e.unlock end
    end
    return summary
end

local function festival(ui)
    local e=ui.v.event
    local color=themeColors[e.theme] or cyan
    local period=e.enabled and ("第 "..e.period.." 期") or "未开放"
    ui.text(0.024,0.071,0.302,"巡界星君  ·  "..(e.enabled and e.name.."    " or "")..period,color,12)
    ui.text(0.024,0.098,0.304,"北京时间周一 00:00 换期，以开局时间为准。",dim)
    ui.text(0.024,0.124,0.302,"本期讨伐  "..(e.count or "—").."/9",gold,10)
    local names={e.title,e.badge,e.aura}
    local slots={"头顶称号","头像徽记","星环特效"}
    for i,threshold in ipairs({3,6,9}) do
        local activeNow=(e.activeCount or 0)>=threshold
        local unlocked=e.enabled and e.count and e.count>=threshold
        local note=activeNow and "展示中" or unlocked and "下局展示"
            or e.enabled and e.count and ("还差 "..(threshold-e.count).." 次") or "未开放"
        local y=0.154+(i-1)*0.027
        ui.text(0.024,y,0.111,threshold.." 次  "..slots[i],dim)
        ui.text(0.139,y,0.089,names[i] or "—",unlocked and color or gray,10)
        ui.text(0.230,y,0.102,note,unlocked and good or dim)
    end
    ui.text(0.024,0.236,0.304,"外观限当期，换期重置讨伐次数。",gray)
    ui.text(0.346,0.071,0.295,"右侧蓝坛  ·  限时 75 秒",gold,11)
    ui.text(0.346,0.099,0.295,"主线 9/9 合格通关后可参战。|n连续两次进入蓝圈，星君停攻 4 秒，|n所受伤害提高 25%。破阵、造成 1% 伤害|n或有效治疗队友 10% 均算个人贡献。|n击败后按人结算，每局限一次。|n本期讨伐达到 3、6、9 次解锁外观。",dim,9,nil,0.106)
    local tickets=e.tickets~=nil and (e.tickets.." 张") or "未读回"
    local monthly=e.monthly==nil and "未读回" or e.monthly and "有效 · 免费刷新 +1" or "未生效"
    ui.text(0.346,0.212,0.295,"英雄刷新券  "..tickets,cyan)
    ui.text(0.346,0.236,0.295,"九斗月卡    "..monthly,cyan)
    ui.text(0.024,0.269,0.610,event_summary(e),e.awarded and good or gold,10)
end

local function challenge(ui)
    local v=ui.v
    local s,e=v.s,v.event
    local prepare,switch=v.phase=="prepare",v.phase=="switch"
    local seal=v.sealEligible and not v.skip
    local event=v.eventEligible and not v.skipEvent
    local ready,reason
    if seal and s then ready,reason=rules.can_reward(s) end
    local nextBoss=v.kind=="event" and "巡界星君" or "铸印尊者"
    local title=prepare and v.bothOpen==false and "单场准备  ·  倒计时结束自动参战，可个人跳过"
        or prepare and "投票选择第一场  ·  可改票，平票先战铸印尊者"
        or switch and ("下一场  ·  "..nextBoss.."     本轮可单独放弃")
        or v.phase=="manage" and "个人加赛战果  ·  奖励自动提交，配装下局生效"
        or "合格通关后可选两场，每场 75 秒，单场失败仍可挑战另一场"
    ui.text(0.020,0.067,0.620,title,gold,11,TEXT_ALIGN_CENTER)
    ui.text(0.023,0.096,0.300,"金坛  ·  铸印尊者",gold,11)
    ui.text(0.348,0.096,0.291,"蓝坛  ·  巡界星君  ·  "..(e.enabled and e.name or "未开放"),themeColors[e.theme] or cyan,11)
    ui.text(0.023,0.121,0.304,"点亮印台破印。个人战印 ×2，印砂 +"..rules.sand[rules.band(v.stage or 1)],dim)
    local reward="本局无额外奖励"
    if e.awarded then
        reward="个人奖励已提交"
    elseif e.status=="未确认" then
        reward="活动回执待核实"
    elseif e.enabled and e.count and (v.phase=="main" or event and (prepare or switch and v.kind=="event")) then
        local progress=e.count>=9 and "本期已满" or "本期讨伐 +1"
        reward=progress
    end
    ui.text(0.348,0.121,0.291,"连躲两次破阵。"..reward.."。",dim)
    local sealNote=v.skip and "已跳过战印" or prepare and reason or v.reason or "未参战"
    ui.text(0.023,0.145,0.304,sealNote.."    "..(v.status or ""),v.loot and good or prepare and reason and warn or cyan)
    ui.text(0.348,0.145,0.291,(e.reason or "未参战").."    "..(e.status or ""),e.awarded and good or cyan)
    if prepare and s and seal and s.wins==0 then
        ui.text(0.023,0.174,0.075,"首组套系",gold)
        local first=rules.preview(s)
        local chosen=rules.set(first)
        for i=1,3 do
            ui.button(0.097+(i-1)*0.075,0.171,0.070,rules.sets[i],
                not v.locked and i~=chosen and command(ui,"prefer",i),i==chosen)
        end
    elseif v.loot and v.loot[1] then
        ui.text(0.023,0.173,0.305,item_name(v.loot[1]).."   "..item_name(v.loot[2]),nil,8)
    elseif s then
        local a,b=rules.preview(s)
        ui.text(0.023,0.173,0.305,"预计  "..template(a).."   "..template(b),dim)
    end
    ui.text(0.348,0.173,0.291,"本期  "..(e.count or "—").."/9",dim)
    if prepare then
        for i,kind in ipairs({"seal","event"}) do
            local x=i==1 and 0.023 or 0.348
            local votes=i==1 and v.sealVotes or v.eventVotes
            local voted=v.vote==kind
            local allowed=(i==1 and ready) or (i==2 and event)
            local label=(voted and "我的选择" or "投票先打").."  ·  "..(votes or 0).." 票"
            if v.bothOpen==false then
                ui.text(x,0.209,0.174,allowed and "准备参战" or "未就绪",allowed and good or gray,10)
            else
                ui.button(x,0.203,0.174,label,allowed and command(ui,"vote",i),voted,0.028,10)
            end
            local available=(i==1 and seal) or (i==2 and event)
            local who=i==1 and "跳过战印" or "跳过巡界"
            ui.button(x+0.180,0.203,0.109,who,available and ask(ui,who,i==1 and "skip" or "skipEvent",0,0,
                "仅放弃本人这一场及对应奖励，不能撤回。另一场与主线奖励保留。"),false,0.028)
        end
    else
        local skipSeal=switch and v.kind=="seal" and seal
        local skipEvent=switch and v.kind=="event" and event
        ui.button(0.023,0.203,0.290,skipSeal and "放弃下一场 · 铸印尊者" or v.loot and "查看战印掉落" or "查看战印详情",
            skipSeal and ask(ui,"放弃","skip",0,0,"本人放弃铸印尊者和对应掉落，已有奖励保留。")
                or function() ui.page=v.loot and 4 or 2 end,skipSeal or v.loot~=nil,0.028)
        ui.button(0.348,0.203,0.289,skipEvent and "放弃下一场 · 巡界星君" or e.unlock and ("新获 "..e.unlock.." · 查看") or "查看活动进度",
            skipEvent and ask(ui,"放弃","skipEvent",0,0,"本人放弃巡界星君和对应奖励，已有奖励保留。")
                or function() ui.page=5 end,skipEvent or e.awarded,0.028)
    end
    if prepare and seal and reason then
        ui.button(0.023,0.243,0.290,#s.bag>36 and "开战前请腾位 · 整理仓库" or "查看战印预告与定向",
            function() ui.page=#s.bag>36 and 1 or 2 end,true)
    else
        ui.text(0.023,0.245,0.304,prepare and "未跳过且符合资格，倒计时后自动参战。" or "主线与已获奖励不受另一场胜负影响。",dim)
    end
    ui.text(0.348,0.245,0.292,"本人同局获两场奖励可点亮「双王尽破」。",gold)
    ui.text(0.023,0.273,0.612,"贡献满足其一即可    造成首领生命的 1% 伤害    破印或破阵    有效治疗队友生命的 10%",dim)
end

local function render(ui)
    local v=ui.v
    local s=v.s or ui.empty
    ui.n,ui.k=0,0
    local clock=v.phase=="main" and "" or ("   "..math.ceil(v.seconds or 0).." 秒")
    local activity=ui.page>=5
    local first,last=activity and 5 or 1,activity and 6 or 4
    local width=0.636/(last-first+1)
    ui.text(0.015,0.009,0.198,(activity and "活动   " or "战印   ")..(phases[v.phase] or "")..clock,gold,11)
    if activity then
        local e=v.event
        local theme=e.enabled and (e.name.." · 第 "..e.period.." 期") or "巡界未开放"
        ui.text(0.214,0.009,0.214,theme,themeColors[e.theme] or cyan)
        ui.text(0.435,0.009,0.148,"本期讨伐  "..(e.count or "—").."/9",dim,9,TEXT_ALIGN_RIGHT)
    else
        local store = v.s and ("印砂 "..s.sand.."   仓库 "..math.min(#s.bag,36).."/36   收件 "..math.max(0,#s.bag-36).."/2") or "未读取档案 · 仅供浏览"
        ui.text(0.214,0.009,0.222,store,cyan)
        if v.s then ui.text(0.438,0.009,0.145,"战印 "..(v.status or ""),dim,9,TEXT_ALIGN_RIGHT) end
    end
    ui.button(0.593,0.007,0.055,"关闭",ui.close)
    for i=first,last do
        ui.button(0.015+(i-first)*width,0.035,width-0.004,titles[i],function()
            ui.page,ui.confirm,ui.refs=i,nil,nil
        end,ui.page==i and not ui.confirm and not ui.refs)
    end
    ui.lightSeal(not activity)
    ui.lightEvent(activity)
    if ui.confirm then confirm_page(ui)
    elseif ui.refs then references(ui)
    elseif ui.page==5 then festival(ui)
    elseif ui.page==6 then challenge(ui)
    elseif ui.page==2 then preview(ui,s)
    elseif ui.page==4 then results(ui,s)
    elseif ui.page==3 then preferences(ui,s)
    else loadout(ui,s) end

    local note=ui.hint or (ui.page<=4 and v.message and v.message~="" and v.message)
    if v.phase=="prepare" or v.phase=="switch" then
        if not ui.confirm then
            if ui.page~=6 then
                ui.button(0.520,0.303,0.128,"返回双王加赛",function() ui.page,ui.refs=6,nil end,true)
            elseif v.phase=="prepare" and ((v.sealEligible and not v.skip) or (v.eventEligible and not v.skipEvent)) then
                ui.button(0.520,0.303,0.128,"个人结束加赛",ask(ui,"结束","leave",0,0,
                    "放弃本人本局剩余挑战，等待队友完成后整备。不会影响队友及已获奖励。"))
            end
        end
        if v.phase=="prepare" and v.sealEligible and not v.skip and #s.bag>36 then
            note=note or "战印需预留两格，开战前可卸下、解锁并分解腾位。"
        elseif v.phase=="prepare" then
            note=note or (v.bothOpen==false and "本次仅开放一场。跳过仅对本人有效，不能撤回。" or "投票只决定先后。跳过仅对本人有效，不能撤回。")
        else
            note=note or "换场期间不能改票、腾位或改动配装。"
        end
    elseif v.phase=="manage" then
        if v.done then note="已结束整备，等待其他玩家"
        elseif v.eligible and not ui.confirm then ui.button(0.520,0.303,0.128,"结束整备",command(ui,"done")) end
        note=note or "请在下局核对存档。已获奖励自动提交，无需手动领取。"
    end
    if not note or note=="" then
        note=ui.page>=5 and "通关后可参加挑战，活动外观不增加战力。"
            or v.reason or "点击上、下切换专精预设。部位、套系、品质、锁和引用可循环筛选。"
    end
    ui.text(0.015,0.305,0.493,note,(ui.hint or ui.page<=4 and v.locked) and warn or dim)
    for i=ui.n+1,ui.usedLabels do ui.labels[i]:show(false) end
    for i=ui.k+1,ui.usedButtons do ui.buttons[i]:show(false) ui.actions[i]=nil end
    ui.usedLabels,ui.usedButtons=ui.n,ui.k
end

local function show(ui,page)
    ui.combat:open_drawer(ui,ui.close,true)
    ui.page,ui.open,ui.confirm,ui.refs,ui.hint=page or 1,true,nil,nil,nil
    ui.body:show(true)
end

local function refresh(ui,force)
    if ui.closed then return end
    local v=main.view(ui.id)
    local phase=v and v.phase or "result"
    local visible=phase=="main" and api.rogue.state.get_by_player_id(ui.id)~=nil
        or phase=="prepare" or phase=="switch" or phase=="fight" or phase=="manage"
    local e=v and v.event
    local badge=e and e.enabled and (e.activeCount or 0)>=6 and visible
    if badge~=ui.badgeVisible then
        ui.badgeVisible=badge
        if badge then ui.badgeText:text(tint(themeColors[e.theme] or gold,"★ "..e.badge)) end
        ui.badge:show(badge==true)
    end
    if visible~=ui.visible then
        ui.visible=visible
        ui.root:show(visible)
        if not visible then ui.close() end
    end
    if not v then return end
    ui.v=v
    -- 未读档、空仓与首枚入库可能使用同一版本号。切换时清除旧筛选和操作。
    local bagSize=v.s and #v.s.bag or -1
    if ui.bagSize~=bagSize then
        if bagSize<=0 or (ui.bagSize or -1)<=0 then
            ui.sheet,ui.filters,ui.part=1,{0,0,0,0,0},0
            ui.selected,ui.refs,ui.unequip,ui.seal6Focus=nil,nil,nil,nil
            if ui.page<=4 then ui.confirm,ui.hint=nil,nil end
        end
        ui.bagSize,force=bagSize,true
    end
    local preset=v.preset and v.preset>=1 and v.preset<=8 and v.preset or 1
    if ui.phase~=phase or ui.activePreset~=preset then
        if phase=="fight" and ui.phase~=phase then ui.combat:close_meta() end
        ui.phase,ui.activePreset,ui.preset=phase,preset,preset
        ui.confirm,ui.refs,ui.hint=nil,nil,nil
        force=true
        if visible and v.eligible and (phase=="prepare" or phase=="switch") then show(ui,6)
        elseif visible and v.eligible and phase=="manage" then
            ui.sheet,ui.filters=1,{0,0,0,0,0}
            select_item(ui,v.loot and v.loot[1])
            show(ui,4)
        end
    end
    if not ui.open then return end
    local rev=v.s and v.s.rev or 0
    if ui.refs and (not v.s or not rules.find(v.s,ui.selected or 0)) then ui.refs=nil end
    if ui.confirm and ui.confirm.rev~=rev then
        ui.confirm=nil
        ui.hint="档案已更新，请重新确认"
    end
    if ui.selected and (not v.s or not rules.find(v.s,ui.selected)) then ui.selected=nil end
    local state=table.concat({rev,v.seconds or 0,v.status or "",v.message or "",v.reason or "",
        v.kind or "",tostring(v.bothOpen),v.vote or "",v.sealVotes or 0,v.eventVotes or 0,v.skipEvent and 1 or 0,
        e.status or "",e.reason or "",e.count or -1,e.tickets or -1,tostring(e.monthly),
        v.skip and 1 or 0,v.done and 1 or 0,v.eligible and 1 or 0,v.locked and 1 or 0},"/")
    if force or state~=ui.cache or (ui.page==4 and v.phase=="main") then
        ui.cache=state
        render(ui)
    end
end

function M.open()
    local ui=current
    if not ui or ui.closed or not ui.visible then return end
    show(ui,1)
    ui.refresh(true)
end

function M.start()
    if not UIBackdrop or not UIButton or not UIText or not UIKit then return end
    local scope=core.lifecycle.acquire("seal.panel")
    if not scope then return end
    local ui={id=j.GetPlayerId(j.GetLocalPlayer()),empty=rules.new(),filters={0,0,0,0,0},
        combat=UIKit("jiudou_combat"),usedLabels=0,usedButtons=0,slot=1,enemy=1,sheet=1,page=1}
    current=ui
    ui.root=UIBackdrop(kit.."root",UIGame):size(0.660,0.335)
        :relation(UI_ALIGN_TOP,UIGame,UI_ALIGN_TOP,0,-0.082):show(false)
    ui.body=UIBackdrop(kit.."body",ui.root):size(0.660,0.335):texture("UI\\JiuDou\\body.blp")
        :relation(UI_ALIGN_CENTER,ui.root,UI_ALIGN_CENTER,0,0):show(false)
    ui.toggle,ui.lightSeal=ui.combat:meta_button(kit.."open",ui.root,"seal")
    ui.festival,ui.lightEvent=ui.combat:meta_button(kit.."festival",ui.root,"festival")
    -- 头像旁的星徽独立于加赛抽屉，战斗中也只展示开局生效的当期外观。
    ui.badge=UIBackdrop(kit.."badge",UIGame):size(0.071,0.017):texture(chip)
        :relation(UI_ALIGN_CENTER,UIGame,UI_ALIGN_LEFT_BOTTOM,0.246,0.148):show(false)
    ui.badgeText=UIText(kit.."badgeText",ui.badge):size(0.069,0.016):fontSize(8)
        :relation(UI_ALIGN_CENTER,ui.badge,UI_ALIGN_CENTER,0,0):textAlign(TEXT_ALIGN_CENTER):show(true)
    function ui.close()
        ui.combat:release_drawer(ui)
        ui.open=false
        ui.confirm,ui.refs=nil,nil
        ui.body:show(false)
        ui.lightSeal(false)
        ui.lightEvent(false)
    end
    function ui.refresh(force) refresh(ui,force) end
    ui.toggle:onEvent(eventKind.uiLeftClick,function()
        if ui.open and ui.page<=4 then ui.close() else M.open() end
    end)
    ui.festival:onEvent(eventKind.uiLeftClick,function()
        if ui.closed or not ui.visible then return end
        if ui.open and ui.page>=5 then ui.close()
        else show(ui,5) ui.refresh(true) end
    end)
    scope:own(function()
        ui.closed=true
        ui.close()
        ui.root:show(false)
        class.destroy(ui.badge)
        class.destroy(ui.root)
        if current==ui then current=nil end
    end)
    controls(ui)
    core.timer.every(0.25,ui.refresh,scope)
    ui.refresh(true)
end

JiuDou.publish("gameplay.seal.panel",M)
return M
