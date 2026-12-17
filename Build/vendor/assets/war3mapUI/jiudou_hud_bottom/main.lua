--- 单选英雄或召唤物时重绘信息栏，保留原生头像、物品栏和指令按钮。
local ui = UIKit("jiudou_hud_bottom")
local combat = UIKit("jiudou_combat")
-- xlik 热更会替换套件方法，但已有帧和刷新回调仍然存活。
-- 保留整套帧引用，避免新方法读到空的局部变量，旧控件却还停在画面上。
local view = ui._hudView or {}
local board, title, rank = view.board, view.title, view.rank
local exp, life, mana = view.exp, view.life, view.mana
local numbers, labels, tiles = view.numbers or {}, view.labels or {}, view.tiles or {}
local names = {"攻击", "护甲", "攻速", "力量", "敏捷", "智力"}
local summonNames = {"每击伤害", "护甲", "基础间隔", "攻击距离", "移动速度", "触发间隔"}
local prefix = "jiudou_hud_bottom:"
local function place(widget, w, h, x, y)
    return widget:adaptive(false):size(w,h):relation(UI_ALIGN_CENTER,UIGame,UI_ALIGN_LEFT_BOTTOM,x,y)
end

local commandWidth,commandHeight=0.0418,0.043
local function command_center(index)
    return 0.6365+index%4*0.0444,0.1115-math.floor(index/4)*0.0446
end
ui.command_center=command_center

function ui:is_over_command(index, x, y)
    if view.learning and board and board:isShow() then return false end
    local cx,cy=command_center(index)
    return x and y and math.abs(x-cx)<=commandWidth/2 and math.abs(y-cy)<=commandHeight/2
end

local function text(key, parent, x, y, width, size, align)
    return place(UIText(prefix..key,parent),width,0.016,x,y)
        :fontSize(size):textAlign(align or TEXT_ALIGN_CENTER)
end

local function meter(key, parent, x, y, w, h)
    local base = place(UIBackdrop(prefix..key,parent):texture("gauge"),w,h,x,y)
    local fill = UIBackdrop(prefix..key.."-fill",base):texture(key):adaptive(false)
        :size(w-0.003,h-0.003):relation(UI_ALIGN_LEFT,base,UI_ALIGN_LEFT,0.0015,0)
    local caption = text(key.."-text",base,x,y,w-0.002,9)
    return {base=base, fill=fill, caption=caption, w=w-0.003, h=h-0.003}
end

local function update_meter(bar, current, maximum, value)
    local fraction = maximum > 0 and math.max(0, math.min(1, current / maximum)) or 1
    local width = math.floor(fraction * bar.w * 4000 + 0.5)/4000
    if width ~= bar.last then
        if width > 0 then bar.fill:size(width,bar.h) end
        bar.fill:show(width > 0)
        bar.last = width
    end
    bar.caption:text("|cfffff5dc"..value.."|r")
end

-- 只读本地鼠标位置。每行的图标、标签和数值共享一个悬停区域，不创建按钮。
local firstY, rowStep = 0.073, 0.0255
local detail, heading, amount, rows = view.detail, view.heading, view.amount, view.rows
local tipX,tipY=view.tipX or 0.404,0.195
local function detail_field(name,side,y,w,size,align)
    local left=side==UI_ALIGN_LEFT
    return UIText(prefix..name,detail):adaptive(false):size(w,0.018)
        :relation(side,detail,left and UI_ALIGN_LEFT_TOP or UI_ALIGN_RIGHT_TOP,left and 0.013 or -0.013,-y)
        :fontSize(size):textAlign(align)
end

local function prepare_detail()
    detail=UIBackdrop(prefix.."detail",board):adaptive(false):size(0.227,0.08):texture("stat-card")
        :relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,tipX,tipY):show(false)
    heading=detail_field("detail-title",UI_ALIGN_LEFT,0.020,0.100,12,TEXT_ALIGN_LEFT)
    amount=detail_field("detail-value",UI_ALIGN_RIGHT,0.020,0.106,12,TEXT_ALIGN_RIGHT)
    rows={}
end

function ui:over_hero_panel()
    local x,y=japi.MouseRX(),japi.MouseRY()
    return x and y and x>=0.3005 and x<=0.5075 and y>=0 and y<=0.114
end

function ui:hovered_stat()
    local x,y=japi.MouseRX(),japi.MouseRY()
    if not x or not y or x<0.3005 or x>0.5075 or y<firstY-2.5*rowStep or y>=firstY+0.5*rowStep then return end
    return 1+math.floor((firstY-y)/rowStep+0.5)+(x>=0.404 and 3 or 0)
end

function ui:stat_detail(index,value,lines,primary)
    if not index then detail:show(false) return end
    detail:size(0.227,0.046+#lines*0.017)
    local label = (view.summon and summonNames or names)[index]
    heading:text("|cffffda8e"..label.."|r"..(primary and "  |cff82efd3主属性|r" or ""))
    amount:text("|cff92efd0"..value.."|r")
    -- 保留热更前已有的行。更长的明细首次打开时才创建额外文本节点。
    for i=#rows+1,#lines do
        local y=0.043+(i-1)*0.017
        rows[i]={label=detail_field("detail-key"..i,UI_ALIGN_LEFT,y,0.121,10,TEXT_ALIGN_LEFT),
            value=detail_field("detail-number"..i,UI_ALIGN_RIGHT,y,0.075,10,TEXT_ALIGN_RIGHT)}
    end
    for i,row in ipairs(rows) do
        local line=lines[i]
        row.label:show(line~=nil)
        row.value:show(line~=nil)
        if line then
            row.label:text("|cffe0d8bd"..line[1].."|r")
            row.value:text("|cfffff6da"..line[2].."|r")
        end
    end
    detail:show(true)
end

local columns, capacity, slots = 16, 32, view.slots or {}
local bar, tip, tipText = view.bar, view.tip, view.tipText

-- 状态详情在两排图标上方，锻造抽屉打开时沿用属性说明的避让位置。
function ui:reserve_inventory_panel(left)
    tipX=left and math.min(0.404,left-0.006-0.227/2) or 0.404
    view.tipX=tipX
    if detail then detail:relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,tipX,tipY) end
    if tip then tip:relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,tipX,tipY) end
end

local function prepare_status()
    bar=place(UIBackdrop(prefix.."status",board),0.300,0.047,0.357,0.1655):show(false)
    for i=1,capacity do
        local x=0.2165+((i-1)%columns)*0.01865
        local y=0.1535+math.floor((i-1)/columns)*0.024
        local icon=place(UIBackdrop(prefix.."buff"..i,bar),0.0172,0.0217,x,y):show(false)
        local shade=place(UIBackdrop(prefix.."shade"..i,icon):texture("status-shade"),0.0172,0.0217,x,y):show(false)
        local rim=place(UIBackdrop(prefix.."rim"..i,icon),0.0183,0.0229,x,y)
        local band=place(UIBackdrop(prefix.."band"..i,icon):texture("status-shade"),0.0165,0.010,x,y)
            :alpha(196):show(false)
        local value=text("timer"..i,icon,x,y,0.018,8):show(false)
        local badge=place(UIBackdrop(prefix.."stackBg"..i,icon):texture("gauge"),0.0072,0.0085,x+0.005,y-0.0068):show(false)
        local stack=text("stack"..i,badge,x+0.005,y-0.0068,0.007,7)
        slots[i]={icon=icon,rim=rim,shade=shade,band=band,value=value,badge=badge,stack=stack}
    end
    tip=UIBackdrop(prefix.."status-tip",board):adaptive(false):texture("stat-card")
        :relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,tipX,tipY):show(false)
    tipText=UIText(prefix.."status-desc",tip):adaptive(false):fontSize(10):textAlign(TEXT_ALIGN_LEFT)
        :relation(UI_ALIGN_CENTER,tip,UI_ALIGN_CENTER,0,0)
end

local function seconds(n)
    if n and n>0 then return string.format("%.1f",math.max(1,math.ceil(n*10-0.0001))/10) end
end

local function display(slot,info)
    if not info then
        if slot.info then slot.icon:show(false) end
        slot.info=nil
        return
    end
    local cd=seconds(info.cooldown)
    local time=cd or seconds(info.duration)
    local value,digits=nil,time
    if time then
        local color=(cd and info.cooldown or info.duration)<=3 and "|cffffa65a" or cd and "|cfffff8ed" or "|cffacffd4"
        value=color..time.."|r"
    elseif info.progress then
        digits=info.progress.."/"..info.limit
        value="|cfffff6cf"..digits.."|r"
    end
    local rim=info.debuff and "status-harm" or info.ready and not cd and "status-ready" or "status-rim"
    if slot.art~=info.art then slot.icon:texture(info.art) slot.art=info.art end
    if slot.border~=rim then slot.rim:texture(rim) slot.border=rim end
    local opacity=cd and 128 or 0
    if slot.opacity~=opacity then
        slot.shade:alpha(opacity):show(opacity>0)
        slot.opacity=opacity
    end
    if slot.number~=value or slot.layers~=info.stacks then
        slot.band:show(value~=nil)
        slot.value:show(value~=nil)
        if value then
            slot.band:relation(UI_ALIGN_CENTER,slot.icon,UI_ALIGN_CENTER,0,info.stacks and 0.003 or 0)
            slot.value:relation(UI_ALIGN_CENTER,slot.band,UI_ALIGN_CENTER,0,0)
                :fontSize(#digits>3 and 6.5 or 8.6):text(value)
        end
        slot.badge:show(info.stacks~=nil)
        if info.stacks then slot.stack:text("|cffffe19d"..info.stacks.."|r") end
        slot.number,slot.layers=value,info.stacks
    end
    if not slot.info then slot.icon:show(true) end
    slot.info=info
end

function ui:statuses(list,report)
    bar:show(#list>0)
    for i,slot in ipairs(slots) do
        local ok,err=pcall(display,slot,list[i])
        if not ok then
            slot.info=nil
            slot.icon:show(false)
            report("slot"..i,err)
        end
    end
end

local function describe(info)
    local lines={"|cffffd88d"..info.name.."|r"..(info.kind and "    |cff8eddd7"..info.kind.."|r" or "")}
    if info.source then lines[#lines+1]="|cffb6ccc3"..info.source.."|r" end
    if info.description and info.description~="" then lines[#lines+1]=info.description:gsub("\r?\n","|n") end
    if info.stacks then lines[#lines+1]="当前层数    "..info.stacks.." / "..info.limit end
    if info.procChance then lines[#lines+1]="下次普攻触发率    "..info.procChance.."%" end
    if info.progress then lines[#lines+1]=(info.progressName or "触发").."进度    "..info.progress.." / "..info.limit end
    local cd,left=seconds(info.cooldown),seconds(info.duration)
    if cd then lines[#lines+1]="剩余冷却    "..cd.." 秒" end
    if left then lines[#lines+1]="剩余时间    "..left.." 秒" end
    if info.ready and not cd then lines[#lines+1]="|cff83efbc"..(info.readyText or "已就绪").."|r" end
    return table.concat(lines,"|n")
end

function ui:hide_status_tip()
    if view.hovered then tip:show(false) view.hovered=nil end
end

function ui:status_hover()
    local current
    local x,y=japi.MouseRX(),japi.MouseRY()
    for _,slot in ipairs(slots) do
        if slot.info and slot.icon:isInside(x,y) then current=slot.info break end
    end
    if not current then return self:hide_status_tip() end
    local value=describe(current)
    if value==view.hovered then return end
    view.hovered=value
    local lines=0
    for line in (value.."|n"):gmatch("(.-)|n") do
        local plain=line:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
        lines=lines+math.max(1,math.ceil(mbstring.len(plain)/20))
    end
    local h=math.min(0.346,0.026+lines*0.0125)
    tip:size(0.227,h)
    tipText:size(0.201,h-0.018):text(value)
    tip:show(true)
end

local previousPrepare=ui.prepare
function ui:prepare()
    if view.board then return end
    board = place(UIBackdrop(prefix.."stone",UIGame):texture("hero-stone"),0.207,0.114,0.404,0.057):show(false)
    prepare_status()
    prepare_detail()
    title = text("name",board,0.330,0.1005,0.047,11)
    rank = text("level",board,0.366,0.1005,0.025,9)
    exp = meter("xp",board,0.429,0.1005,0.092,0.0135)
    life = meter("life",board,0.2535,0.02175,0.082,0.0145)
    mana = meter("mana",board,0.2535,0.00725,0.082,0.0145)
    for i=1,6 do
        local x = i<=3 and 0.3005 or 0.3992
        local y = firstY - (i-1)%3 * rowStep
        labels[i] = text("label"..i,board,x+0.027,y,0.031,10,TEXT_ALIGN_LEFT)
        numbers[i] = text("value"..i,board,x+0.093,y,0.045,11,TEXT_ALIGN_RIGHT)
        numbers[i]:relation(UI_ALIGN_RIGHT,UIGame,UI_ALIGN_LEFT_BOTTOM,x+0.093,y)
        labels[i]:relation(UI_ALIGN_LEFT,UIGame,UI_ALIGN_LEFT_BOTTOM,x+0.026,y)
    end
    -- 全部为无点击区域的装饰，透出原生图标、选中效果和冷却扫光。
    for i=0,11 do
        local x,y=command_center(i)
        local tile = place(UIBackdrop(prefix.."frame"..i,board),commandWidth,commandHeight,x,y):show(false)
        -- 纯显示层，避开左上热键和底部技能名，鼠标仍由原生技能按钮接收。
        local badge=place(UIBackdrop(prefix.."cooldown"..i,tile):texture("gauge"),
            0.025,0.0155,x,y+0.0015):show(false)
        tiles[i]={
            badge=badge,
            time=text("remaining"..i,badge,x,y+0.0015,0.025,12),
            frame=tile,
            key=text("key"..i,tile,x-0.014,y+0.015,0.012,9),
            name=text("action"..i,tile,x,y-0.0143,0.041,9),
            amount=text("count"..i,tile,x+0.0105,y-0.0051,0.015,8),
        }
    end
    view.board,view.title,view.rank=board,title,rank
    view.exp,view.life,view.mana=exp,life,mana
    view.numbers,view.labels,view.tiles=numbers,labels,tiles
    view.detail,view.heading,view.amount,view.rows=detail,heading,amount,rows
    view.bar,view.tip,view.tipText,view.slots=bar,tip,tipText,slots
    self._hudView=view
end

-- 首次从未保存引用的旧版热更时，通过 xlik 的同名控件缓存重新绑定。
if previousPrepare and not view.board and ui.isStarted and ui:isStarted() then
    ui:prepare()
end

local function set_unit_layout(summon)
    if view.summon==summon then return end
    view.summon=summon
    title:size(summon and 0.072 or 0.047,0.016)
        :relation(UI_ALIGN_CENTER,UIGame,UI_ALIGN_LEFT_BOTTOM,summon and 0.341 or 0.330,0.1005)
    rank:show(not summon)
end

function ui:hero(name, level, values, primary, current, needed, xpText)
    set_unit_layout(false)
    title:text("|cffffd88d"..name.."|r")
    rank:text("|cff87e5ce"..level.."级|r")
    update_meter(exp,current,needed,xpText)
    for i=1,6 do
        labels[i]:text((i==primary and "|cff82efd3" or "|cffd3c6a2")..names[i].."|r")
        numbers[i]:text((i==primary and "|cff82efd3" or "|cfffff2d5")..values[i].."|r")
    end
end

function ui:summon(name, values, remaining, duration)
    set_unit_layout(true)
    title:text("|cffffd88d"..name.."|r")
    update_meter(exp,remaining,duration,"剩余时间  "..math.ceil(remaining).." 秒")
    for i=1,6 do
        labels[i]:text("|cffd3c6a2"..summonNames[i].."|r")
        numbers[i]:text("|cfffff2d5"..values[i].."|r")
    end
end

function ui:vitals(hp,maxHp,hpText,mp,maxMp,mpText)
    mana.base = mana.base or UIBackdrop(prefix.."mana",board)
    mana.base:show(not view.summon or maxMp>0)
    update_meter(life,hp,maxHp,hpText)
    update_meter(mana,mp,maxMp,mpText)
end

function ui:command(index, face, key, caption, amount, remaining)
    local tile = tiles[index]
    -- 向上取到十分之一秒，最后不足 0.1 秒时也不提前显示 0.0。
    local tenths = remaining and remaining>0 and math.max(1,math.ceil(remaining*10-0.0001)) or 0
    if tenths ~= tile.tenths then
        tile.tenths=tenths
        if tenths>0 then
            tile.time:text(string.format("|cfffff4cf%.1f|r",tenths/10))
        end
        tile.badge:show(tenths>0)
    end
    if face ~= tile.face then
        tile.face = face
        if face then tile.frame:texture(face) end
        tile.frame:show(face ~= nil and not view.learning)
    end
    if key ~= tile.hotkey then
        tile.hotkey = key
        tile.key:text(key and "|cffffe1a0"..key.."|r" or "")
    end
    if tile.count ~= amount then
        tile.count = amount
        tile.amount:text(amount and "|cffffdf88"..amount.."|r" or "")
    end
    if caption ~= tile.label then
        tile.label = caption
        tile.name:text(caption and "|cfffff0cd"..caption.."|r" or "")
    end
end

-- 独立学习页：四个通用被动、收起、四个英雄技能。所有玩家预建相同控件。
function ui:prepare_learning(definitions,action)
    view.learnAction=action
    if view.study then return end
    local firstX,y=command_center(0)
    local lastX=command_center(3)
    local row=place(UIBackdrop(prefix.."learn-row",board),lastX-firstX+commandWidth,commandHeight,
        (firstX+lastX)/2,y):show(false)
    view.learnRow,view.learnButtons=row,{}
    local function button(key,parent,slot)
        local x,y=command_center(slot)
        return place(UIButton(prefix..key,parent,{_hasMark=false,_hasBorder=false,_highlightFdfName=false}),commandWidth,commandHeight,x,y)
    end
    for index,def in ipairs(definitions) do
        local x,y=command_center(index-1)
        local b=button("learn"..index,row,index-1)
            :texture("ReplaceableTextures\\CommandButtons\\"..def.icon..".blp")
        b:onEvent(eventKind.uiLeftClick,function() view.learnAction(index) end)
        local rim=place(UIBackdrop(prefix.."learn-rim"..index,b):texture("rune"),commandWidth,commandHeight,x,y)
        text("learn-name"..index,rim,x,y-0.0143,0.041,9):text("|cfffff0cd"..def.name.."|r")
        local badge=place(UIBackdrop(prefix.."learn-badge"..index,b):texture("gauge"),0.023,0.011,x+0.0075,y+0.0135)
        view.learnButtons[index]={button=b,level=text("learn-level"..index,badge,x+0.0075,y+0.0135,0.023,8)}
    end
    view.study={}
    for index=8,11 do
        local x,y=command_center(index)
        local b=button("study"..index,row,index)
        b:onEvent(eventKind.uiLeftClick,function() view.learnAction(index) end)
        local shade=place(UIBackdrop(prefix.."study-shade"..index,b):texture("status-shade"),commandWidth,commandHeight,x,y):alpha(125)
        local rim=place(UIBackdrop(prefix.."study-rim"..index,b):texture("rune-key"),commandWidth,commandHeight,x,y)
        local badge=place(UIBackdrop(prefix.."study-badge"..index,b):texture("gauge"),0.021,0.011,x+0.0085,y+0.0135)
        view.study[index]={button=b,shade=shade,
            key=text("study-key"..index,rim,x-0.014,y+0.015,0.012,9),
            name=text("study-name"..index,rim,x,y-0.0143,0.041,9),
            level=text("study-level"..index,badge,x+0.0085,y+0.0135,0.021,8)}
    end
    local entry=button("learn-entry",board,7)
    entry:onEvent(eventKind.uiLeftClick,function() view.learnAction() end)
    view.entry=entry:fontSize(10):show(false)
    local tooltipX,tooltipY=(firstX+lastX)/2,0.169
    view.learnTip=place(UIBackdrop(prefix.."learn-tip",board):texture("stat-card"),0.182,0.059,tooltipX,tooltipY):show(false)
    view.learnText=place(UIText(prefix.."learn-desc",view.learnTip),0.162,0.052,tooltipX,tooltipY)
        :fontSize(10):textAlign(TEXT_ALIGN_LEFT)
end

local function show_learning_tip(visible)
    if view.learnTip then view.learnTip:show(visible) end
    combat:learning_tip(visible)
end

function ui:learning(open,entry,points,unit,passives,skills)
    open=not not open
    view.learning=open
    view.entry:show(open or entry)
    if open or entry then
        view.entry:texture("gauge"):text((open and "收起" or "学习").."|n"..points.." 点")
    end
    for i=0,11 do
        local tile=tiles[i]
        tile.frame:show(not open and not (i==7 and entry) and tile.face~=nil)
    end
    view.learnRow:show(open)
    if not open then show_learning_tip(false) return false end
    local hover
    for i,slot in ipairs(view.learnButtons) do
        local rank=passives.level(unit,i)
        local color=rank>=passives.max_level and "|cff82efd3" or points>0 and "|cffffdf88" or "|cffc1bcb0"
        slot.level:text(color..rank.."/"..passives.max_level.."|r")
        if slot.button:isInside() then hover=i end
    end
    if hover then
        local def,rank=passives.definitions[hover],passives.level(unit,hover)
        local full=rank>=passives.max_level
        local effect=def.second and "普攻和技能暴击率各" or def.name
        local cost=full and "已满级" or (points>0 and "消耗 1 技能点" or "技能点不足，需要 1 点")
        view.learnText:text("|cffffdf88"..def.name.."  "..rank.."/"..passives.max_level.."|r|n"..effect
            .." +"..rank.."%"..(full and "" or " → +"..(rank+1).."%").."|n"..cost)
    end
    show_learning_tip(hover~=nil and not combat:drawer_open())
    local researchHover
    for index=8,11 do
        local slot,skill=view.study[index],skills[index]
        slot.button:show(skill~=nil)
        if skill then
            slot.button:texture(skill.art)
            slot.shade:show(not skill.available)
            slot.key:text("|cffffe1a0"..skill.key.."|r")
            slot.name:text("|cfffff0cd"..skill.name.."|r")
            local color=skill.rank>=skill.limit and "|cff82efd3" or skill.available and "|cffffdf88" or "|cffc1bcb0"
            slot.level:text(color..skill.rank.."/"..skill.limit.."|r")
            if slot.button:isInside() then researchHover=skill end
        end
    end
    return hover~=nil,researchHover
end

function ui:show()
    self:prepare()
    board:show(true)
    return true
end
function ui:clear_hover()
    show_learning_tip(false)
    detail:show(false)
    view.hovered=nil
    tip:show(false)
end
function ui:hide()
    if board then
        self:clear_hover()
        board:show(false)
    end
end
function ui:is_visible() return board ~= nil and board:isShow() end
function ui:get_last_error() return self.lastError or "" end
