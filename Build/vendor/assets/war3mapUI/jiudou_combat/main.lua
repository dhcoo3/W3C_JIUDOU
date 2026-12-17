--- 战斗界面共用文字样式和右侧显示区域。只处理本地可见性，计时与选项仍由玩法层维护。
local ui = UIKit("jiudou_combat")
ui.colors = {
    gold = "F6D48B", cyan = "83E4E7", body = "E4EAE5", muted = "B3C8C1",
    disabled = "91A59F", warning = "FFAD72", active = "99E5B1",
}
local sides, current, view = {}, nil, nil
local learningTip = false
local commandEntries = {raid=true, domain=true, storm=true, relic=true}

-- 控制台位置按屏宽，图标本身按高度等比缩放。
local entries = {
    raid={0.6365,0.181,"突袭"}, domain={0.6809,0.181,"九域"},
    storm={0.7253,0.181,"天灾"}, relic={0.7697,0.181,"遗物"},
    event={0.514,0.539,"奇遇"}, attributes={0.283,0.094,"属性",0.022},
    growth={0.494,0.099,"突破",0.023},
}
function ui:shortcut(button, name)
    if name=="copy" then
        return button:size(0.045,0.021):fontSize(10):texture("UI\\JiuDou\\chip.blp")
            :relation(UI_ALIGN_CENTER,UIGame,UI_ALIGN_LEFT_BOTTOM,0.0285,0.202)
    end
    local pos = assert(entries[name],name)
    if commandEntries[name] then
        button._jdCommandEntry = true
        if name~="raid" then self:sidebar(button,true) end
    end
    local size = pos[4] or 0.033
    local key = "jiudou_combat:dock_"..name
    button:adaptive(false):size(size+0.006,size+0.012):texture(X_UI_NIL):text("")
        :relation(UI_ALIGN_CENTER,UIGame,UI_ALIGN_LEFT_BOTTOM,pos[1],pos[2])
    local function layer(kind,suffix,w,h,y)
        return kind(key..suffix,button):adaptive(true):size(w,h)
            :relation(UI_ALIGN_CENTER,button,UI_ALIGN_CENTER,0,y)
    end
    local glow=layer(UIBackdrop,"_glow",size*1.55,size*1.55,0.005)
    local icon=layer(UIBackdrop,"_icon",size,size,0.005)
    local width=name=="storm" and 0.047 or 0.032
    layer(UIBackdrop,"_shade",width+0.009,0.016,-size/2):texture("jd-shade"):alpha(112)
    local label=layer(UIText,"_label",width,0.013,-size/2):fontSize(pos[4] and 8 or 9)
    local over,selected,caption,off,cue=false,false,pos[3],name=="raid",false
    local function paint()
        icon:texture("jd-"..name..(off and "-off" or ""))
        glow:texture(selected and "jd-aqua" or "jd-aura"):alpha(selected and 155 or 125):show(selected or over or cue)
        local color=(over or selected) and ui.colors.cyan or off and ui.colors.disabled
            or cue and "FFF092" or ui.colors.gold
        label:text("|cff"..color..caption.."|r")
    end
    button:onEvent(eventKind.uiEnter,function() over=true paint() end)
    button:onEvent(eventKind.uiLeave,function() over=false paint() end)
    function button:paint_entry(on,text,disabled,pending)
        selected,caption,off,cue=on==true,text or pos[3],disabled==true,pending==true
        paint()
    end
    paint()
    return button
end

-- 头像随原生控制台横向伸缩，入口从头像右缘开始按屏幕高度等比排列。
local dock = {archive = 1, seal = 2, festival = 3}
function ui:meta_button(key, parent, name)
    local anchor = UIBackdrop(key .. "_anchor", parent):size(0.001, 0.001)
        :relation(UI_ALIGN_LEFT_TOP, UIGame, UI_ALIGN_LEFT_TOP, 0.044, -0.025)
    local button = UIButton(key, anchor, {_highlightFdfName=false, _hasBorder=false, _hasMark=false})
        :adaptive(true):size(0.041, 0.041)
        :relation(UI_ALIGN_LEFT_TOP, anchor, UI_ALIGN_LEFT_TOP, (dock[name]-1)*0.043, 0)
    local hovered, selected = false, false
    local function paint()
        button:texture(name .. (selected and "-on" or hovered and "-hover" or ""))
    end
    button:onEvent(eventKind.uiEnter, function() hovered=true paint() end)
    button:onEvent(eventKind.uiLeave, function() hovered=false paint() end)
    paint()
    return button, function(on)
        if selected ~= on then selected=on paint() end
    end
end

-- 仅遮挡本地选择控件。选项、收起状态、倒计时及超时处理始终留给原系统管理。
local covered, listeners = false, {}
function ui:on_meta_cover(name, callback)
    listeners[name] = callback
    if callback then callback(covered) end
end
local function cover(on)
    if covered == on then return end
    covered = on
    for _, callback in pairs(listeners) do callback(on) end
end

-- 抽屉只切换本地显示。换页时立即撤下上一个面板，避免残留可点击的旧选项。
local owner, dismiss
function ui:open_drawer(key, close, meta)
    if owner and owner ~= key then dismiss() end
    owner, dismiss = key, close
    cover(meta == true)
end

function ui:release_drawer(key)
    if owner == key then
        owner, dismiss = nil, nil
        cover(false)
    end
end

function ui:close_meta()
    if covered and dismiss then dismiss() end
end

function ui:drawer_open()
    return owner ~= nil
end

local bossBar
function ui:bind_boss_bar(bar)
    bossBar = bar
    if bar then bar:show(not UIKit("jiudou_cataclysm"):is_visible()) end
end

function ui:show_boss_bar(visible)
    if bossBar then bossBar:show(visible) end
end

-- 原生技能/物品提示与学习页的被动提示各自持有遮挡状态。
-- 后者只覆盖指令栏上方四个入口，保留抽屉、锻造和强化选择。
local function show_side(root)
    root:show(current == nil and not (learningTip and root._jdCommandEntry))
end

function ui:learning_tip(visible)
    if learningTip == visible then return end
    learningTip = visible
    for side in pairs(sides) do
        if side._jdCommandEntry then show_side(side) end
    end
end

function ui:sidebar(root, visible)
    sides[root] = visible and true or nil
    if visible then show_side(root) else root:show(false) end
end

-- 以 |n 和换行符为硬换行。逐个读取 UTF-8 字符，不在颜色标签中断行。
local function wrap(value, width, font)
    local result = {}
    for line in (value:gsub("\r\n?", "\n"):gsub("|n", "\n") .. "\n"):gmatch("(.-)\n") do
        local parts, span, active, i = {}, 0, "", 1
        while i <= #line do
            local token = line:match("^|c%x%x%x%x%x%x%x%x", i) or line:match("^|r", i)
            if token then
                active = token == "|r" and "" or token
            else
                token = line:match("^.[\128-\191]*", i)
                local size = vistring.width(token, font)
                if span > 0 and span + size > width then
                    result[#result+1] = table.concat(parts) .. (active ~= "" and "|r" or "")
                    parts, span = {active}, 0
                end
                span = span + size
            end
            parts[#parts+1] = token
            i = i + #token
        end
        result[#result+1] = table.concat(parts) .. (active ~= "" and "|r" or "")
    end
    return result
end

-- 固定右下角，向上增长，避开指令栏。复用同一组 Frame，快速跨栏时旧悬停不能关闭新提示。
local WIDTH = 0.310
local function prepare()
    if view then return end
    local root = UIBackdrop("jiudou_equipment_tooltip:detail", UIGame):texture("panel")
        :adaptive(true):size(WIDTH, 0.1):relation(UI_ALIGN_RIGHT_BOTTOM, UIGame, UI_ALIGN_RIGHT_BOTTOM, -0.009, 0.177)
        :show(false)
    view = {root = root}
    view.title = UIText("jiudou_combat:title", root):adaptive(true):size(0.222, 0.020)
        :relation(UI_ALIGN_LEFT_TOP, root, UI_ALIGN_LEFT_TOP, 0.013, -0.010)
        :fontSize(12):textAlign(TEXT_ALIGN_LEFT)
    view.tag = UIText("jiudou_combat:tag", root):adaptive(true):size(0.044, 0.020)
        :relation(UI_ALIGN_RIGHT_TOP, root, UI_ALIGN_RIGHT_TOP, -0.013, -0.010)
        :fontSize(9):textAlign(TEXT_ALIGN_RIGHT)
    view.body = UIText("jiudou_combat:body", root):adaptive(true)
        :relation(UI_ALIGN_LEFT_TOP, root, UI_ALIGN_LEFT_TOP, 0.013, -0.034)
        :textAlign(TEXT_ALIGN_LEFT)
    view.notes = UIText("jiudou_combat:notes", root):adaptive(true):textAlign(TEXT_ALIGN_LEFT)
    view.columns = {}
    for i=1,4 do
        view.columns[i] = UIText("jiudou_combat:col" .. i, root):adaptive(true)
            :textAlign(i == 1 and TEXT_ALIGN_LEFT or TEXT_ALIGN_CENTER)
    end
end

local function render(text, tag, layout)
    local title, body = text:gsub("|n", "\n"):match("^([^\n]*)\n*(.*)$")
    local rows = layout and layout.rows
    -- 1.27 的蓝耗和学习条件独立于提示底框，固定在原生命令栏上方。
    -- 原生栏按屏幕宽度拉伸，UIKit 按高度缩放，宽屏下需要反算最小宽度。
    local width = rows and math.max(WIDTH, japi.UIDisAdaptive(0.230)) or WIDTH
    local bottom = rows and 0.150 or 0.177
    view.root:relation(UI_ALIGN_RIGHT_BOTTOM, UIGame, UI_ALIGN_RIGHT_BOTTOM, -0.009, bottom)
    if rows and #rows[1] > #view.columns then layout, rows = nil, nil end
    local intro, notes, font, first, middle, last
    for size = 11, 8, -1 do
        font = size
        intro = wrap(layout and layout.intro or body, width - 0.034, size)
        notes = layout and layout.notes ~= "" and wrap(layout.notes, width - 0.034, size) or {}
        first = vistring.height(#intro, size) + 0.005
        middle = rows and vistring.height(#rows, size) + 0.008 or 0
        last = #notes > 0 and vistring.height(#notes, size) + 0.005 or 0
        if first + middle + last <= 0.335 then break end
    end
    view.root:size(width, math.min(0.335, first + middle + last) + 0.046)
    view.title:text("|cff" .. ui.colors.gold .. title .. "|r")
    view.tag:text("|cff" .. ui.colors.cyan .. tag .. "|r")
    view.body:size(width - 0.026, first):fontSize(font):text("|cff" .. ui.colors.body .. table.concat(intro, "|n") .. "|r")
    for index, column in ipairs(view.columns) do
        local visible = rows and index <= #rows[1]
        column:show(not not visible)
        if visible then
            local values = {}
            for _, row in ipairs(rows) do values[#values+1] = row[index] end
            local w = (width - 0.026 - 0.080) / (#rows[1] - 1)
            local x = index == 1 and 0 or 0.080 + (index-2) * w
            column:size(index == 1 and 0.080 or w, middle)
                :relation(UI_ALIGN_LEFT_TOP, view.root, UI_ALIGN_LEFT_TOP, 0.013+x, -0.034-first)
                :fontSize(font):text(table.concat(values, "|n"))
        end
    end
    view.notes:show(last > 0)
    if last > 0 then
        view.notes:size(width - 0.026, last):fontSize(font)
            :relation(UI_ALIGN_LEFT_TOP, view.root, UI_ALIGN_LEFT_TOP, 0.013, -0.034-first-middle)
            :text(table.concat(notes, "|n"))
    end
end

function ui:bind_tip(kit, tag)
    local text, layout = "", nil
    function kit:prepare() prepare() end
    function kit:set_text(value, data)
        text, layout = tostring(value or ""), data
        if current == kit then render(text, tag, layout) end
    end
    function kit:show()
        prepare()
        if current ~= kit then
            current = kit
            for side in pairs(sides) do side:show(false) end
            render(text, tag, layout)
        end
        view.root:show(true)
        return true
    end
    function kit:hide()
        if current ~= kit then return end
        current = nil
        view.root:show(false)
        for side in pairs(sides) do show_side(side) end
    end
    function kit:is_visible() return current == kit end
end

-- 本局战况按席位排列。所有客户端分配同样多的控件，翻页、收起和高亮只改本地显示。
local score
local function compact(n)
    if n>=100000000 then return string.format("%.1f亿",n/100000000) end
    if n>=10000 then return string.format("%.1f万",n/10000) end
    return tostring(math.floor(n))
end
local function clip(text,width)
    text=tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("[|%c]","")
    if text=="" then return "—" end
    if vistring.width(text,8)<=width then return text end
    local s=""
    for ch in text:gmatch(".[\128-\191]*") do
        if vistring.width(s..ch.."…",8)>width then break end
        s=s..ch
    end
    return s.."…"
end
function ui:score_start()
    local function make(kind,id,parent,x,y,w,h)
        return kind("jiudou_combat:score_"..id,parent,{_highlightFdfName=false,_hasBorder=false,_hasMark=false})
            :adaptive(false):size(w,h):relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y)
    end
    local root=make(UIBackdrop,"board",UIGame,0.540,0.029,0.256,0.044):texture("jd-board"):show(false)
    root:block(true)
    local toggle=make(UIButton,"toggle",root,0,0,0.256,0.020):fontSize(9)
    local head={"平台玩家名字","地图等级","战斗力","英雄名字","天赋专精","击杀数量","累计伤害"}
    local widths={0.046,0.031,0.027,0.034,0.035,0.031,0.039}
    local rows,lights={},{}
    for i=0,4 do
        rows[i]={}
        local x,y=0.003,0.002+0.017*i
        if i>0 then
            lights[i]=make(UIBackdrop,"local"..i,root,0.003,y,0.249,0.017):texture("jd-aura"):alpha(46)
        end
        for k,w in ipairs(widths) do
            rows[i][k]=make(UIText,i.."_"..k,root,x,y,w,0.017):fontSize(i==0 and 7 or 8)
            x=x+w
        end
    end
    local fold=make(UIText,"fold",root,0.245,0.002,0.009,0.016):fontSize(9):text("−")
    local line=make(UIBackdrop,"line",root,0.005,0.019,0.246,0.001):texture("jd-line")
    local prev=make(UIButton,"prev",root,0.077,0.089,0.032,0.016):fontSize(9):text("上页")
    local nextPage=make(UIButton,"next",root,0.147,0.089,0.032,0.016):fontSize(9):text("下页")
    local number=make(UIText,"page",root,0.110,0.089,0.036,0.016):fontSize(8)
    local collapsed,page,pages=false,1,1
    score={root=root}
    function score.draw()
        if not score.data then return end
        local data=score.data
        pages=math.max(1,math.ceil(#data/4))
        page=math.min(pages,page)
        local count=math.min(4,#data-4*(page-1))
        local pager=not collapsed and pages>1
        local width=collapsed and 0.066 or 0.256
        root:size(width,collapsed and 0.021 or 0.023+0.017*count+(pager and 0.018 or 0))
            :relation(UI_ALIGN_RIGHT_TOP,UIGame,UI_ALIGN_RIGHT_TOP,-0.004,-0.029)
            :show(#data>0 and not covered and not score.reserved)
        toggle:size(width,0.020):text(collapsed and "|cfff6d48b局内信息  +|r" or "")
        fold:show(not collapsed)
        line:show(not collapsed)
        prev:show(pager)
        nextPage:show(pager)
        number:show(pager):text(page.."/"..pages)
        for i=0,4 do
            local p=data[(page-1)*4+i]
            local visible=not collapsed and i<=count
            local mine=p and score.id==p.id
            if i>0 then lights[i]:show(visible and mine or false) end
            local values=i==0 and head or p and {p.name,p.level,p.power,p.hero,p.spec,p.kills,compact(p.damage)}
            for k,col in ipairs(rows[i]) do
                col:show(visible)
                if visible then
                    local color=i==0 and "83E4E7" or mine and "FFE2A3" or "E4EAE5"
                    col:text("|cff"..color..(i==0 and values[k] or (k==1 or k==4 or k==5) and clip(values[k],widths[k]) or tostring(values[k])).."|r")
                end
            end
        end
    end
    toggle:onEvent(eventKind.uiLeftClick,function()
        if not score.reserved then collapsed=not collapsed score.draw() end
    end)
    prev:onEvent(eventKind.uiLeftClick,function() page=page==1 and pages or page-1 score.draw() end)
    nextPage:onEvent(eventKind.uiLeftClick,function() page=page%pages+1 score.draw() end)
    self:on_meta_cover("score",score.draw)
end

-- 强化三选一使用同一角落，结束或最小化后恢复玩家原先的展开状态。
function ui:reserve_score_space(on)
    if score and score.reserved~=on then
        score.reserved=on
        score.draw()
    end
end

function ui:score_update(rows,id)
    score.data,score.id=rows,id
    score.draw()
end
function ui:score_stop()
    self:on_meta_cover("score",nil)
    if score then class.destroy(score.root) end
    score=nil
end
