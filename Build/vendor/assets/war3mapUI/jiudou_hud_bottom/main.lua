--- 仅在选中本地英雄时覆盖原生控制台。重绘状态栏，保留头像、物品栏和指令按钮。
local ui = UIKit("jiudou_hud_bottom")
local board, title, rank, exp, life, mana
local numbers, labels, tiles = {}, {}, {}
local names = {"攻击", "护甲", "攻速", "力量", "敏捷", "智力"}
local prefix = "jiudou_hud_bottom:"
local function place(widget, w, h, x, y)
    return widget:adaptive(false):size(w,h):relation(UI_ALIGN_CENTER,UIGame,UI_ALIGN_LEFT_BOTTOM,x,y)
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
    return {fill=fill, caption=caption, w=w-0.003, h=h-0.003}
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
local firstY, rowStep = 0.0795, 0.0216
local detail, heading, amount, rows
local tipX=0.404
local function prepare_detail()
    detail=UIBackdrop(prefix.."detail",board):adaptive(false):size(0.227,0.08):texture("stat-card")
        :relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,tipX,0.142):show(false)
    local function field(name,side,y,w,size,align)
        local left=side==UI_ALIGN_LEFT
        return UIText(prefix..name,detail):adaptive(false):size(w,0.018)
            :relation(side,detail,left and UI_ALIGN_LEFT_TOP or UI_ALIGN_RIGHT_TOP,left and 0.013 or -0.013,-y)
            :fontSize(size):textAlign(align)
    end
    heading=field("detail-title",UI_ALIGN_LEFT,0.020,0.100,12,TEXT_ALIGN_LEFT)
    amount=field("detail-value",UI_ALIGN_RIGHT,0.020,0.106,12,TEXT_ALIGN_RIGHT)
    rows={}
    for i=1,7 do
        local y=0.043+(i-1)*0.017
        rows[i]={label=field("detail-key"..i,UI_ALIGN_LEFT,y,0.121,10,TEXT_ALIGN_LEFT),
            value=field("detail-number"..i,UI_ALIGN_RIGHT,y,0.075,10,TEXT_ALIGN_RIGHT)}
    end
end

function ui:hovered_stat()
    local x,y=japi.MouseRX(),japi.MouseRY()
    if not x or not y or x<0.3005 or x>0.5075 or y<firstY-2.5*rowStep or y>=firstY+0.5*rowStep then return end
    return 1+math.floor((firstY-y)/rowStep+0.5)+(x>=0.404 and 3 or 0)
end

function ui:stat_detail(index,value,lines,primary)
    if not index then detail:show(false) return end
    detail:size(0.227,0.046+#lines*0.017)
    heading:text("|cffffda8e"..names[index].."|r"..(primary and "  |cff82efd3主属性|r" or ""))
    amount:text("|cff92efd0"..value.."|r")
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

local capacity, slots = 12, {}
local overflow, tip, tipText, hovered
-- 属性和状态详情靠锻造面板左侧排列，保留原本的悬停与点击区域。
function ui:reserve_inventory_panel(left)
    tipX=left and math.min(0.404,left-0.006-0.227/2) or 0.404
    if detail then detail:relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,tipX,0.142) end
    if tip then tip:relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,tipX,0.142) end
end

local function prepare_status()
    -- 图标跟随整块底板，状态栏顶沿与属性面板下沿相接。
    local bar=place(UIBackdrop(prefix.."status",board):texture("status-strip"),0.207,0.018,0.404,0.009)
    text("status-title",bar,0.315,0.009,0.025,9):text("|cffffd88d状态|r")
    for i=1,capacity do
        local x=0.337+(i-1)*0.01465
        local icon=place(UIBackdrop(prefix.."buff"..i,bar),0.01155,0.0142,x,0.009):show(false)
        place(UIBackdrop(prefix.."rim"..i,icon):texture("status-rim"),0.01325,0.0166,x,0.009)
        slots[i]={icon=icon}
    end
    overflow=text("extra",bar,0.337+(capacity-1)*0.01465,0.009,0.014,8):show(false)
    tip=UIBackdrop(prefix.."status-tip",board):adaptive(false):texture("status-card")
        :relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,tipX,0.142):show(false)
    tipText=UIText(prefix.."status-desc",tip):adaptive(false):fontSize(10):textAlign(TEXT_ALIGN_LEFT)
        :relation(UI_ALIGN_CENTER,tip,UI_ALIGN_CENTER,0,0)
end

function ui:statuses(list)
    local more=#list>capacity
    for i,slot in ipairs(slots) do
        local info=list[i]
        if more and i==capacity then
            local names={}
            for k=i,#list do names[#names+1]=list[k].name end
            info={art="status-gem",name="其他状态",description=table.concat(names,"  ·  ")}
            overflow:text("|cffffedc3+"..#names.."|r")
        end
        if info~=slot.info then
            slot.info=info
            if info then slot.icon:texture(info.art) end
            slot.icon:show(info~=nil)
        end
    end
    overflow:show(more)
end

function ui:status_hover()
    local current
    for _,slot in ipairs(slots) do
        if slot.info and slot.icon:isInside() then current=slot.info break end
    end
    if current==hovered then return end
    hovered=current
    if not current then tip:show(false) return end
    local value="|cffffd88d"..current.name.."|r"
    local lines=1
    if current.description~="" then
        local desc=current.description:gsub("\r?\n","|n")
        for line in (desc.."|n"):gmatch("(.-)|n") do
            lines=lines+math.max(1,math.ceil(mbstring.len(line)/21))
        end
        value=value.."|n"..desc
    end
    local h=math.min(0.36,0.030+lines*0.015)
    tip:size(0.202,h)
    tipText:size(0.181,h-0.015):text(value)
    tip:show(true)
end

function ui:prepare()
    if board then return end
    board = place(UIBackdrop(prefix.."stone",UIGame):texture("hero-stone"),0.207,0.0965,0.404,0.066):show(false)
    prepare_status()
    prepare_detail()
    title = text("name",board,0.330,0.1015,0.047,11)
    rank = text("level",board,0.366,0.1015,0.025,9)
    exp = meter("xp",board,0.440,0.1015,0.114,0.0135)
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
        local x, y = 0.6365 + i%4*0.0444, 0.1115 - math.floor(i/4)*0.0446
        local tile = place(UIBackdrop(prefix.."frame"..i,board),0.0418,0.043,x,y):show(false)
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
end

function ui:hero(name, level, values, primary, current, needed, xpText)
    title:text("|cffffd88d"..name.."|r")
    rank:text("|cff87e5ce"..level.."级|r")
    update_meter(exp,current,needed,xpText)
    for i=1,6 do
        labels[i]:text((i==primary and "|cff82efd3" or "|cffd3c6a2")..names[i].."|r")
        numbers[i]:text((i==primary and "|cff82efd3" or "|cfffff2d5")..values[i].."|r")
    end
end

function ui:vitals(hp,maxHp,hpText,mp,maxMp,mpText)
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
        tile.frame:show(face ~= nil)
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

function ui:show()
    self:prepare()
    board:show(true)
    return true
end
function ui:clear_hover()
    detail:show(false)
    hovered=nil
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
