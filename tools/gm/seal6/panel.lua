-- Runtime UI for the same six-slot arrangement as the offline design preview.
local M={}
local R=JiuDou.module("gameplay.seal.rules")
local display=require("jd_seal6_attributes")
local gold,cyan,muted="|cffffda91","|cff80e4d7","|cffbed1ca"
local green,red="|cff83f197","|cffff746f"
local rarity={"|cff55ee85","|cff52b2ff","|cffca82ff","|cffffa53d","|cffff535a"}
local path="UI\\JiuDou\\Seal6\\"
local drawingHeight=0.424
local portraitHeight=0.377
local designWidth=0.660
local portraitWidth=portraitHeight*1.38
local statsTop,statsHeight=0.083,0.326
local slotBackdrop="UI\\JiuDou\\slot.blp"
local badgeBackdrop="UI\\JiuDou\\chip.blp"
local regions={
    stats={0.173,0.235}, equipped={0.426,0.159},
    detail={0.603,0.186}, upgrade={0.807,0.177},
    stock={0.426,0.558},
}
local function area(ui,region)
    local left,width=table.unpack(regions[region])
    left,width=left*designWidth,width*designWidth
    return {
        text=function(x,y,w,...) ui.text(left+x*width,y,w*width,...) end,
        button=function(x,y,w,...) ui.button(left+x*width,y,w*width,...) end,
        left=left,width=width,
    }
end
local function text(col,s) return col..s.."|r" end
local function at(control,parent,x,y,w,h)
    return control:size(w,h):relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y)
end
local function name(item) return R.sets[R.set(item.t)].."·"..R.names[item.t] end
local function main_line(s,item,level)
    local key=R.mains[R.part(item.t)]
    local label=key=="all" and table.concat({display.label("strength"),display.label("agility"),
        display.label("intelligence")},"／").."各" or display.label(key)
    return label.." +"..R.value(key,R.primary(s,item,level))
end
local function affixes(item)
    local out={}
    for _,code in ipairs(item.rolls) do
        local key,n,grade=R.affix(item,code)
        out[#out+1]=display.label(key).." "..grade.." +"..R.value(key,n)
    end
    return out
end
M.itemName=name
M.mainLine=main_line
M.affixes=affixes

function M.updateLayout(ui)
    local portrait=ui.page<=3
    local pixelsW,pixelsH=japi.GetClientWidth(),japi.GetClientHeight()
    if pixelsW<=0 or pixelsH<=0 then pixelsW,pixelsH=1280,720 end
    if portrait==ui.portrait and pixelsW==ui.clientWidth and pixelsH==ui.clientHeight then return false end
    ui.portrait,ui.clientWidth,ui.clientHeight=portrait,pixelsW,pixelsH
    local w,h,top=designWidth,0.335,0.082
    if portrait then
        w=math.min(0.748,portraitWidth*(4/3)*pixelsH/pixelsW)
        h,top=portraitHeight,0.072
    end
    ui.layoutScale=w/designWidth
    ui.layoutScaleY=portrait and h/drawingHeight or 1
    ui.body:size(w,h)
    ui.root:size(w,h):relation(UI_ALIGN_TOP,UIGame,UI_ALIGN_TOP,0,-top)
    return true
end

function M.contentX(ui,x,w)
    if ui.sealContent then return 0.104+x*0.84,w*0.84 end
    return x,w
end

function M.nav(ui,titles,switch)
    for i=1,3 do
        ui.button(0.010,0.051+(i-1)*0.049,0.091,titles[i],function() switch(i) end,
            ui.page==i and not ui.confirm and not ui.refs,0.036,9)
    end
end

function M.locateReward(ui,s,loot)
    ui.part,ui.sheet,ui.selected,ui.unequip=0,1,nil,nil
    if not s or not loot then return end
    for _,reward in ipairs(loot) do
        for index,item in ipairs(s.bag) do
            if reward.id==item.id then
                ui.sheet,ui.slot,ui.selected=math.ceil(index/24),R.part(item.t),item.id
                return
            end
        end
    end
end

local function scrollStats(ui,step)
    local last=math.max(0,#ui.statDefinitions-ui.statRows)
    local offset=math.max(0,math.min(last,(ui.statOffset or 0)+step))
    if offset~=(ui.statOffset or 0) then
        ui.statOffset=offset
        ui.refresh(true)
    end
end

function M.init(ui)
    ui.seal6Icons={}
    for i=1,30 do
        local key="jiudou_combat:seal6_art"..i
        local card={}
        card.button=UIButton(key,ui.body,{_hasBorder=false,_hasMark=false,_highlightFdfName=false}):show(false)
        card.border=UIBackdrop(key.."rim",card.button)
        card.focus=UIBackdrop(key.."cursor",card.button):texture(path.."selection.blp")
        card.tagPlate=UIBackdrop(key.."tagPlate",card.button):texture(badgeBackdrop):show(false)
        card.tag=UIText(key.."tag",card.tagPlate):fontSize(8):textAlign(TEXT_ALIGN_RIGHT)
        if i>24 then
            card.slotPlate=UIBackdrop(key.."slotPlate",card.button):texture(badgeBackdrop)
            card.slotLabel=UIText(key.."slotLabel",card.slotPlate):fontSize(8):textAlign(TEXT_ALIGN_CENTER)
        end
        card.button:onEvent(eventKind.uiLeftClick,function()
            if ui.open and card.button:isShow() and card.action then
                card.action()
                ui.refresh(true)
            end
        end)
        ui.seal6Icons[i]=card
    end
    ui.statWheel=UIBackdrop("jiudou_combat:seal6_statWheel",ui.body):texture(X_UI_NIL):show(false)
    ui.statWheel:onEvent(eventKind.uiWheel,function(info)
        if ui.open and ui.page==1 and ui.statWheel:isShow() and not ui.confirm and info.delta and info.delta~=0 then
            scrollStats(ui,info.delta>0 and -1 or 1)
        end
    end)
end

function M.hide(ui)
    if not ui.seal6Icons then return end
    ui.statWheel:show(false)
    for _,card in ipairs(ui.seal6Icons) do
        if card.q then
            card.action,card.q=nil,nil
            card.button:show(false)
        end
    end
end

function M.animate(ui)
    -- Reused controls, one local clock, only animate visible high-quality frames.
    if ui.closed or not ui.open or not ui.seal6Icons then return end
    ui.seal6Tick=(ui.seal6Tick or 0)+1
    for _,card in ipairs(ui.seal6Icons) do
        if card.q and card.q>=4 then
            local frame=card.q==5 and ui.seal6Tick%16 or math.floor(ui.seal6Tick*2/3)%16
            if card.frame~=frame then
                card.frame=frame
                card.border:texture(path.."rim"..card.q.."_"..frame..".blp")
            end
        end
    end
end

local function icon(ui,index,item,x,y,w,h,action,selected,tag,slotName)
    local card=ui.seal6Icons[index]
    local scale=ui.layoutScale or 1
    local sy=ui.layoutScaleY or 1
    local width,height=w*scale,h*sy
    card.q,card.frame,card.action=item and item.q or 0,0,action
    local texture=item and path..string.format("seal%02d.blp",item.t) or slotBackdrop
    at(card.button,ui.body,x*scale,y*sy,width,height):texture(texture):show(true)
    if item then at(card.border,card.button,0,0,width,height):texture(path.."rim"..item.q.."_0.blp") end
    card.border:show(item~=nil)
    at(card.focus,card.button,-0.002*scale,-0.001,width+0.004*scale,height+0.002):show(selected==true)
    local tagWidth=(slotName and 0.034 or 0.023)*scale
    at(card.tagPlate,card.button,width-tagWidth-0.002*scale,height-0.013,tagWidth,0.012):show(tag~=nil)
    at(card.tag,card.tagPlate,0,0,tagWidth-0.002*scale,0.011):text(tag or "")
    if card.slotLabel then
        local slotWidth=0.67*width
        at(card.slotPlate,card.button,0.002*scale,0.001,slotWidth,0.014):show(slotName~=nil)
        at(card.slotLabel,card.slotPlate,0,0,slotWidth,0.014):text(slotName or "")
    end
end

local function select_slot(ui,slot)
    ui.slot,ui.part,ui.sheet=slot,slot,1
    ui.selected,ui.hint,ui.unequip=nil,nil,nil
end

local function page(ui,x,y,w,index,total,go,back,forward)
    ui.button(x,y,0.045,back,index>1 and function() go(index-1) end,false,0.016,8)
    ui.text(x+0.050,y,w-0.100,index.." / "..total,muted,8,TEXT_ALIGN_CENTER)
    ui.button(x+w-0.045,y,0.045,forward,index<total and function() go(index+1) end,false,0.016,8)
end

local function compare(ui,now,trial)
    local a=area(ui,"stats")
    ui.statDefinitions=ui.statDefinitions or display.comparison_rows()
    local definitions=ui.statDefinitions
    local rows=ui.clientHeight>=480 and #definitions
        or math.max(1,math.floor(#definitions*ui.clientHeight/480))
    local groupGap=0.002
    local rowHeight=(statsHeight-groupGap*3)/rows
    ui.statRows=rows
    local maxOffset=#definitions-rows
    ui.statOffset=math.min(ui.statOffset or 0,maxOffset)

    a.text(0,0.049,1,"全属性",gold,10,TEXT_ALIGN_CENTER)
    a.text(0,0.067,0.52,"战印加成",gold,8)
    a.text(0.54,0.067,0.19,"当前",gold,8,TEXT_ALIGN_RIGHT)
    a.text(0.75,0.067,0.25,"试穿后",gold,8,TEXT_ALIGN_RIGHT)
    local prevGroup,y=nil,statsTop
    for i=1,rows do
        local def=definitions[ui.statOffset+i]
        if prevGroup and prevGroup~=def.group then y=y+groupGap end
        local current=display.contribution(now.attrs,def.attributeId)
        local after=trial and display.contribution(trial.attrs,def.attributeId)
        local color=after and (after>current and green or after<current and red)
        a.text(0,y,0.56,def.name,muted,8,nil,rowHeight)
        a.text(0.55,y,0.18,ui.v.s and display.value(def,current) or "—",nil,8,TEXT_ALIGN_RIGHT,rowHeight)
        a.text(0.74,y,0.26,after and display.value(def,after) or "—",color,8,TEXT_ALIGN_RIGHT,rowHeight)
        prevGroup,y=def.group,y+rowHeight
    end
    if maxOffset>0 then
        local scale=ui.layoutScale
        local sy=ui.layoutScaleY
        at(ui.statWheel,ui.body,a.left*scale,statsTop*sy,a.width*scale,statsHeight*sy):show(true)
        a.button(0,0.049,0.18,"上移",ui.statOffset>0 and function() scrollStats(ui,-1) end,false,0.015,7)
        a.button(0.82,0.049,0.18,"下移",ui.statOffset<maxOffset and function() scrollStats(ui,1) end,false,0.015,7)
    end
    if not trial then return end
    local delta={}
    for _,perk in ipairs(now.bonus) do
        if trial.counts[perk.set]<perk.tier then
            delta[#delta+1]=text(red,"− "..R.sets[perk.set].." "..perk.tier.."件")
        end
    end
    for _,perk in ipairs(trial.bonus) do
        if now.counts[perk.set]<perk.tier then
            delta[#delta+1]=text(green,"+ "..R.sets[perk.set].." "..perk.tier.."件")
        end
    end
    if #delta>0 then ui.text(0.281,0.385,0.230,table.concat(delta,"  "),nil,8,nil,0.013) end
end

local function cycle_preset(ui,direction)
    ui.preset=(ui.preset-1+direction)%8+1
    ui.selected,ui.hint,ui.unequip=nil,nil,nil
end

local function equipped(ui,s,h)
    local a=area(ui,"equipped")
    a.text(0,0.049,1,"当前配装",gold,10,TEXT_ALIGN_CENTER)
    a.button(0,0.074,0.15,"上",function() cycle_preset(ui,-1) end,false,0.019,8)
    a.text(0.16,0.074,0.68,(h.link(ui.preset):gsub(" · "," ")),cyan,8,TEXT_ALIGN_CENTER,0.019)
    a.button(0.85,0.074,0.15,"下",function() cycle_preset(ui,1) end,false,0.019,8)
    for slot=1,6 do
        local item=R.find(s,s.presets[ui.preset][slot])
        local x=a.left+((slot-1)%2)*a.width*0.53
        local y=0.102+math.floor((slot-1)/2)*0.052
        icon(ui,24+slot,item,x,y,a.width*0.47,0.044,function() select_slot(ui,slot) end,ui.slot==slot,
            ui.v.s and text(gold,"+"..s.levels[slot]) or nil,R.parts[slot].."印")
    end
end

local function detail(ui,s,h,item,trial)
    local a=area(ui,"detail")
    a.text(0,0.049,1,trial and "试穿详情" or "战印详情",gold,10,TEXT_ALIGN_CENTER)
    local equip,lock,discard,salvageBatch
    if item then
        a.text(0,0.077,1,name(item),rarity[item.q],9)
        a.text(0,0.094,1,R.tiers[item.q].." "..R.star(s.counts[item.t]).."星 · 第"..item.stage.."关",muted,8)
        a.text(0,0.112,1,main_line(s,item),cyan,8)
        local refs=R.refs(s,item.id)
        a.text(0,0.130,1,(item.lock and "已锁定" or "未锁定").." · "..#refs.."套在用",muted,8)
        for k,line in ipairs(affixes(item)) do a.text(0,0.148+(k-1)*0.016,1,line,muted,8) end
        equip=trial and h.manage and h.command(ui,"equip",item.id)
        if h.clear then
            lock=h.command(ui,item.lock and "unlock" or "lock",item.id)
            discard=not item.lock and #refs==0 and h.salvage(ui,{item},R.salvage[item.q],item.id)
            local batch,sand=R.batch(s,item.id,ui.v.loot)
            salvageBatch=h.salvage(ui,batch,sand,nil)
        end
    else
        local key=R.mains[ui.slot]
        a.text(0,0.077,1,R.parts[ui.slot].."印槽",gold,9)
        a.text(0,0.098,1,"主属性 · "..(key=="all" and "全属性" or display.label(key)),cyan,8)
        a.text(0,0.128,1,"获取方式",gold,8)
        a.text(0,0.148,1,"通关后击败铸印尊者",muted,8)
        a.text(0,0.165,1,"参战达标可获两枚战印",muted,8)
    end
    a.button(0,0.198,0.40,ui.v.immediate and "立即佩戴" or "下局佩戴",equip,trial,0.020,8)
    a.button(0.43,0.198,0.26,item and item.lock and "解锁" or "锁定",lock,false,0.020,8)
    a.button(0.72,0.198,0.28,"分解",discard,false,0.019,8)
    a.button(0,0.224,0.48,"取消试穿",trial and function() ui.selected=nil end,false,0.020,8)
    a.button(0.52,0.224,0.48,"批量分解",salvageBatch,false,0.020,8)
end

local function set_and_upgrade(ui,s,now,h,worn)
    local a=area(ui,"upgrade")
    a.text(0,0.049,1,"当前套装效果",gold,10,TEXT_ALIGN_CENTER)
    if #now.bonus==0 then
        a.text(0,0.076,1,"同套 2 / 4 / 6 件激活",cyan,8)
        a.text(0,0.097,1,"在「偏好与定向」查看",muted,8)
        a.text(0,0.114,1,"各套装的加成效果",muted,8)
    end
    for i,perk in ipairs(now.bonus) do
        a.text(0,0.073+(i-1)*0.021,1,R.sets[perk.set].." "..perk.tier.."件 "..perk.text,cyan,8,nil,0.021)
    end
    local slot=ui.slot
    local level=s.levels[slot]
    a.text(0,0.140,1,R.parts[slot].."印槽  "..(ui.v.s and ("+"..level) or "—").." / +"..R.maxLevel,gold,8)
    local reason
    if not ui.v.s then reason="仅供浏览"
    elseif not worn then reason="空槽 · 请先装备战印"
    elseif level>=R.maxLevel then reason="已满级"
    elseif not h.manage then reason="当前仅可查看" end
    local one,many
    for i,steps in ipairs({1,10}) do
        local target=math.min(R.maxLevel,level+steps)
        local count=target-level
        local cost=R.cost(s,slot,target)
        local affordable=cost and s.sand>=cost
        if i==1 then one=affordable else many=affordable end
        local can=worn and h.manage and affordable
        local caption="强化 "..(count>0 and count or steps).." 次"
        if ui.v.s and cost then caption=caption.." · "..cost.."砂" end
        a.button(0,0.164+(i-1)*0.025,1,caption,can and h.command(ui,"upgrade",slot,target),
            can and true or false,0.021,8)
    end
    if not reason and not one then reason="印砂不足"
    elseif not reason and not many then reason="批量强化印砂不足" end
    local pending=ui.unequip
    if pending and (not worn or not h.clear or pending.id~=worn.id or pending.slot~=slot
        or pending.rev~=s.rev or pending.preset~=ui.preset or pending.phase~=ui.v.phase) then
        ui.unequip,pending=nil,nil
    end
    if pending then
        local send=h.command(ui,"off",slot,0)
        a.button(0,0.215,0.48,"确认卸下",function()
            ui.unequip=nil
            send()
        end,true,0.019,8)
        a.button(0.52,0.215,0.48,"取消卸下",function() ui.unequip=nil end,false,0.019,8)
    else
        a.button(0,0.215,0.43,"卸下",worn and h.clear and function()
            ui.unequip={id=worn.id,slot=slot,rev=s.rev,preset=ui.preset,phase=ui.v.phase}
        end,false,0.019,8)
        if reason then a.text(0,0.239,1,reason,muted,8) end
    end
end

local function stock(ui,s)
    local a=area(ui,"stock")
    a.text(0,0.267,0.22,"战印仓库",gold,10)
    for k=0,6 do
        a.button(0.25+k*0.108,0.264,0.102,k==0 and "全" or R.parts[k],function()
            ui.part,ui.sheet=k,1
        end,(ui.part or 0)==k,0.017,8)
    end
    local bag={}
    for _,w in ipairs(s.bag) do
        if not ui.part or ui.part==0 or R.part(w.t)==ui.part then bag[#bag+1]=w end
    end
    local total=math.max(1,math.ceil(#bag/24))
    ui.sheet=math.min(ui.sheet or 1,total)
    for n=1,24 do
        local w=bag[(ui.sheet-1)*24+n]
        local x=a.left+((n-1)%8)*0.126*a.width
        local y=0.288+math.floor((n-1)/8)*0.033
        if w then
            local slot=R.part(w.t)
            local tag=s.presets[ui.preset][slot]==w.id and text(cyan,"用") or w.lock and text(gold,"锁")
            icon(ui,n,w,x,y,0.115*a.width,0.030,function()
                ui.selected,ui.slot,ui.unequip=w.id,slot,nil
            end,w.id==ui.selected,tag or nil)
        else
            icon(ui,n,nil,x,y,0.115*a.width,0.030,nil,false)
        end
    end
    if #bag==0 and not ui.selected then
        local hint=not ui.v.s and "选择印槽查看主属性" or #s.bag==0 and "尚未获得战印" or "没有符合筛选条件的战印"
        a.text(0,0.386,0.58,hint,muted,8,nil,0.014)
    end
    page(ui,0.501,0.386,0.148,ui.sheet,total,function(n) ui.sheet=n end,"上一页","下一页")
end

function M.render(ui,s,h)
    local worn=R.find(s,s.presets[ui.preset][ui.slot])
    local picked=R.find(s,ui.selected or 0)
    local trial=picked and R.part(picked.t)==ui.slot and (not worn or worn.id~=picked.id)
    local now=R.stats(s,ui.preset)
    compare(ui,now,trial and R.stats(s,ui.preset,picked) or nil)
    equipped(ui,s,h)
    detail(ui,s,h,trial and picked or worn,trial)
    set_and_upgrade(ui,s,now,h,worn)
    stock(ui,s)
end

function M.preferences(ui,s,h)
    local set=ui.set6 or R.set(s.target>0 and s.target or ((s.prefer-1)*6+1))
    ui.text(0.020,0.068,0.625,"战印图鉴与首件定向",gold,11,TEXT_ALIGN_CENTER)
    for i=1,6 do
        ui.button(0.022+(i-1)*0.104,0.096,0.097,R.sets[i],function() ui.set6=i end,set==i)
    end
    for slot=1,6 do
        local t=(set-1)*6+slot
        ui.button(0.022+(slot-1)*0.104,0.128,0.097,
            R.names[t].."|n"..R.parts[slot].."印  "..(ui.v.s and (R.star(s.counts[t]).."星") or "—"),
            h.manage and s.wins>=3 and h.command(ui,"target",t),s.target==t,0.032,8)
    end
    for i,tier in ipairs({2,4,6}) do
        ui.text(0.025,0.166+i*0.022,0.618,tier.." 件  "..R.set_description(set,tier),i==3 and gold or cyan,9)
    end
    ui.button(0.025,0.250,0.134,"设为首套 · "..R.sets[set],h.manage and h.command(ui,"prefer",set))
    ui.button(0.168,0.250,0.131,"清除首件定向",h.manage and s.wins>=3 and s.target~=0 and h.command(ui,"target",0))
    ui.button(0.308,0.250,0.150,"首件词条 · 40砂",h.manage and s.wins>=3 and function() ui.seal6Focus=not ui.seal6Focus end)
    if ui.seal6Focus and s.wins>=3 then
        local t=R.preview(s)
        for i,key in ipairs(R.pool(R.part(t))) do
            ui.button(0.023+(i-1)*0.090,0.280,0.086,display.label(key),h.manage and h.command(ui,"focus",i),s.focus==i,0.018,8)
        end
        ui.button(0.567,0.280,0.078,"取消",h.manage and h.command(ui,"focus",0),false,0.018,8)
    end
end

return M
