--- 个人存档。固定创建控件，仅本地切页，所有数字来自开局档案和主线进度。
local j = J.Common
local core, api = JiuDou.core, JiuDou.gameplay
local M = {}
local rules = JiuDou.module("gameplay.meta.cultivation")
local kit = "jiudou_combat:archive_"
local idle, active = "UI\\JiuDou\\row.blp", "UI\\JiuDou\\row-on.blp"
local chip, lit = "UI\\JiuDou\\chip.blp", "UI\\JiuDou\\active.blp"
local gold, cyan, muted, warn = "|cfff6d48b", "|cff83e4e7", "|cffb3c8c1", "|cffffad72"
local tabs = {"修行", "英雄", "图鉴", "战印", "成就"}
local modes = {test = "KK 自测", live = "KK 正式", offline = "离线练习", error = "读档异常"}
local function bonus(bp)
    return string.format("+%.2f%%", bp / 100)
end

local function target(data, summary)
    if data.mode == "offline" then return "练习对局不写入存档" end
    if data.mode == "live" then return "正式服仅查看，暂不提交局外进度" end
    if not data.cleared then return "关卡读档异常，本局不存档" end
    if summary.stage > data.cleared + 1 then return "跳关陪练，本局不存档" end
    if not data.available then return "修行读档异常，保护原有修行记录" end
    if not data.canSaveAccount then return "本局不提交修行" end
    if data.level >= data.maxLevel then return "修行已满级，合格通关仍累计胜场" end
    local award = rules.xp_for_wins(data.wins + 1) - data.xp
    return "合格通关可得 " .. award .. " 修行经验，下局生效"
end

local function label(parent, key, x, y, width, font, align)
    return UIText(kit .. key, parent):size(width, 0.019):fontSize(font or 9)
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, x, -y)
        :textAlign(align or TEXT_ALIGN_CENTER)
end

local function button(parent, key, callback)
    local opts = {_hasBorder = false, _hasMark = false}
    if key=="dismiss" or key=="bookDismiss" or key=="achDismiss" then opts._highlightFdfName=false end
    local b = UIButton(kit .. key, parent, opts)
    b:onEvent(eventKind.uiLeftClick, callback)
    return b
end

-- xlik 将同一鼠标事件广播给命中区域内的每个控件。背景收起操作不能吞掉上层格子的选择。
local function dismiss_on_blank(cells,collapse)
    return function(event)
        if event then
            for _,cell in ipairs(cells) do
                if cell.node:isInside(event.rx,event.ry) then return end
            end
        end
        collapse()
    end
end

local function strip(parent, key, y)
    return UIBackdrop(kit .. key, parent):texture(idle):size(0.320, 0.023)
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0.010, -y)
end

local function account(parent, d)
    local maxed = d.level >= d.maxLevel
    label(parent, "level", 0.015, 0.062, 0.132, 12, TEXT_ALIGN_LEFT)
        :text(d.available and gold .. "账号修行  " .. d.level .. " 级|r" or muted .. "账号修行|r")
    label(parent, "xp", 0.153, 0.062, 0.171, 10, TEXT_ALIGN_RIGHT)
        :text(d.available and (maxed and gold .. "已满级|r" or cyan .. "经验  " .. d.progress .. " / " .. rules.PER_LEVEL .. "|r")
            or warn .. "修行档不可用|r")
    local bar = UIBackdrop(kit .. "bar", parent):texture(idle):size(0.310, 0.011)
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0.015, -0.085)
    local ratio = d.available and (maxed and 1 or d.progress / rules.PER_LEVEL) or 0
    UIBackdrop(kit .. "fill", bar):texture(lit):size(math.max(0.001, 0.306 * ratio), 0.008)
        :relation(UI_ALIGN_LEFT_TOP, bar, UI_ALIGN_LEFT_TOP, 0.002, -0.0015):show(ratio > 0)
    label(parent, "wins", 0.015, 0.099, 0.160, 9, TEXT_ALIGN_LEFT)
        :text(muted .. "合格通关  " .. (d.available and d.wins or "—") .. " 次|r")
    label(parent, "next", 0.175, 0.099, 0.150, 9, TEXT_ALIGN_RIGHT)
        :text(muted .. (not d.available and "—" or maxed and "累计经验 " .. d.xp or "升级还差 " .. d.need .. " 经验") .. "|r")
    strip(parent, "header", 0.118):size(0.320, 0.017)
    local items = api.meta.items
    local rows = {
        {"养成来源", "进度", "常驻战力"},
        {"账号修行", d.available and d.level .. " / " .. d.maxLevel or "—",
            d.available and "+" .. (d.damageBp + d.lifeBp) or "—"},
        {"英雄熟练度", d.heroes and d.heroLevels .. " / " .. #api.meta.heroes.list * api.meta.heroes.MAX_LEVEL or "—",
            d.heroes and "+" .. d.heroPower or "—"},
        {"装备与遗物", (d.equipment or d.relic) and math.floor(d.collectionPower/items.POWER) .. " / " ..
            (#items.equipment + #items.relic) * items.MAX_LEVEL or "—",
            (d.equipment or d.relic) and "+" .. d.collectionPower or "—"},
        {"账号成就", d.achievements and d.achievementCount .. " / " .. #api.meta.achievements.list or "—",
            d.achievements and "+" .. d.achievementPower or "—"},
    }
    for r, values in ipairs(rows) do
        for col, text in ipairs(values) do
            local tint = r == 1 and gold or col == 3 and cyan or muted
            label(parent, "value" .. r .. col, 0.014 + (col - 1) * 0.104, 0.118 + (r - 1) * 0.016, 0.104)
                :size(0.104, 0.016):text(tint .. text .. "|r")
        end
    end
    label(parent,"accountBonus",0.010,0.198,0.320):text(d.available and cyan .. "修行加成   直伤 " ..
        bonus(d.damageBp) .. "    生命上限 " .. bonus(d.lifeBp) .. "|r" or muted .. "未读取修行加成|r")
    label(parent, "rule", 0.010, 0.215, 0.320)
        :text(muted .. "每级直伤 " .. bonus(rules.DAMAGE_BP) .. "，生命 " .. bonus(rules.LIFE_BP) .. "    " .. d.maxLevel .. " 级封顶|r")
end

local function box(parent,key,texture,x,y,w,h)
    return UIBackdrop(kit..key,parent):texture(texture):size(w,h)
        :relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y)
end

local function hero_page(parent,d)
    local ruleset = api.meta.heroes
    local xp = d.heroes and d.heroes.xp
    local frames, popup, selected = {}, nil, nil
    local function rim(name)
        return japi.AssetsUI("jiudou_rogue_reward","relic-"..name,"image")
    end
    local normal, full, focus = rim("rim"),rim("linked"),rim("current")
    local function collapse()
        if selected then frames[selected].frame:texture(frames[selected].base) end
        selected=nil
        popup:show(false)
    end
    button(parent,"dismiss",dismiss_on_blank(frames,collapse)):texture(X_UI_NIL):size(0.450,0.218)
        :relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,0,0)
    label(parent,"bagTitle",0.004,0.001,0.130,11,TEXT_ALIGN_LEFT):text(gold.."英雄熟练度|r")
    label(parent,"bagRule",0.128,0.001,0.157,9,TEXT_ALIGN_RIGHT)
        :text(muted.."合格通关 +"..ruleset.AWARD.."   全英雄共享|r")
    local totals=box(parent,"totals","UI\\JiuDou\\body.blp",0.299,0,0.150,0.213)
    label(totals,"totalTitle",0.008,0.011,0.134,11):text(gold.."总加成|r")
    local attributes,seen={},{}
    for _,h in ipairs(ruleset.list) do
        if not seen[h.stat] then
            attributes[#attributes+1]=h
            seen[h.stat]=true
        end
    end
    for i,h in ipairs(attributes) do
        local y=0.036+(i-1)*0.096/#attributes
        label(totals,"attr"..i,0.014,y,0.078,10,TEXT_ALIGN_LEFT):text(muted..h.label.."|r")
        label(totals,"total"..i,0.092,y,0.044,10,TEXT_ALIGN_RIGHT)
            :text(cyan..(xp and "+"..d.heroStats[h.stat].."%" or "—").."|r")
    end
    box(totals,"divider",active,0.012,0.136,0.126,0.002)
    label(totals,"levels",0.007,0.147,0.136,10):text(muted.."英雄总等级   |r"..gold..
        (xp and d.heroLevels.." / "..#ruleset.list*ruleset.MAX_LEVEL or "—").."|r")
    label(totals,"heroTotal",0.007,0.174,0.136,10):text(muted.."常驻战力   |r"..gold..
        (xp and "+"..d.heroPower or "—").."|r")

    local title, number, effect, contribution, need, fill
    local function select_hero(i)
        collapse()
        selected=i
        local h,cell=ruleset.list[i],frames[i]
        cell.frame:texture(focus)
        local lv,progress,left=ruleset.progress(xp and xp[i] or 0)
        local x=math.min(cell.x+0.012,0.287-0.189)
        -- 首行向下，次行向上，始终留在头像区内。
        local y=cell.y+0.088
        if y+0.102>0.220 then y=math.max(0,cell.y-0.103) end
        popup:relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y)
        title:text(gold..h.name..(xp and "   Lv."..lv or "").."|r")
        number:text(xp and (left==0 and gold.."已满级|r" or progress.." / "..ruleset.PER_LEVEL) or "未读取")
        fill:size(math.max(0.001,0.166*progress/ruleset.PER_LEVEL),0.014):show(progress>0)
        effect:text(muted.."每级"..h.label.." +"..h.step.."%|r")
        contribution:text(cyan.."当前贡献   "..(xp and "+"..lv*h.step.."%" or "—").."|r")
        need:text(muted..(not xp and "本局未应用熟练度加成" or left==0 and "已达等级上限"
            or "升级还需合格通关 "..left.." 次").."|r")
        popup:show(true)
    end
    for i,h in ipairs(ruleset.list) do
        local x,y=0.004+((i-1)%4)*0.072,0.029+math.floor((i-1)/4)*0.094
        local cell=button(parent,"hero"..i,function() select_hero(i) end):texture(X_UI_NIL)
            :size(0.063,0.087):relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y)
        local lv=ruleset.progress(xp and xp[i] or 0)
        local base=lv==ruleset.MAX_LEVEL and full or normal
        local frame=box(cell,"rim"..i,base,0,0,0.063,0.068)
        frames[i]={x=x,y=y,base=base,frame=frame,node=cell}
        box(frame,"portrait"..i,japi.AssetsImage("selectHero/portraits/"..h.code:lower()),
            0.003,0.003,0.057,0.062):alpha(xp and xp[i]>0 and 255 or 98)
        local badge=box(frame,"badge"..i,chip,0.041,0.047,0.022,0.021)
        label(badge,"rank"..i,0,0,0.022,10):text(gold..(xp and lv or "—").."|r")
        label(cell,"heroName"..i,0,0.068,0.063,9):text((lv>0 and gold or muted)..h.name.."|r")
    end
    popup=box(parent,"detail","UI\\JiuDou\\body.blp",0,0,0.189,0.102):show(false)
    title=label(popup,"heroTitle",0.008,0.006,0.173,10)
    local bar=box(popup,"heroBar",idle,0.010,0.028,0.169,0.018)
    fill=box(bar,"heroFill",japi.AssetsUI("jiudou_hud_bottom","xp","image"),0.0015,0.002,0.001,0.014)
    number=label(bar,"heroXP",0,0,0.169,9)
    effect=label(popup,"heroEffect",0.006,0.046,0.177,9)
    contribution=label(popup,"contribution",0.006,0.062,0.177,9)
    need=label(popup,"need",0.006,0.078,0.177,9)
    return collapse,select_hero
end

local function seals(parent)
    label(parent, "sealTitle", 0.010, 0.075, 0.320, 12):text(gold .. "铸印尊者 · 个人战利品|r")
    label(parent, "sealReward", 0.010, 0.104, 0.320):text(cyan .. "主线通关后可挑战，合格击杀掉落两枚战印和印砂|r")
    label(parent, "sealInfo", 0.010, 0.126, 0.320):text(muted .. "模板共用星级，槽位共用强化，专精分别保存配装|r")
    button(parent, "sealOpen", function()
        local panel = api.seal and api.seal.panel
        if panel then panel.open() end
    end):size(0.165, 0.029):texture(active):fontSize(10):text("查看战印与挑战奖励")
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0.087, -0.159)
    label(parent, "sealRule", 0.010, 0.197, 0.320):text(muted .. "战印按伤害来源、目标和套效分别计算，下局生效|r")
end

-- 所有玩家创建相同数量的格子、详情和按钮，切页只重用这些本地控件。
local paper = "UI\\JiuDou\\body.blp"
local function plaque(parent,key,x,y,w,h,onClick)
    return button(parent,key,onClick):texture(idle):fontSize(9):size(w,h)
        :relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y)
end

local function rail(parent,key,title,y)
    local pane = box(parent,key,paper,0.299,0,0.150,0.213)
    label(pane,key.."Title",0.008,0.007,0.134,11):text(gold..title.."|r")
    box(pane,key.."Line",active,0.012,y,0.126,0.002)
    return pane
end

local function catalog(parent,d)
    local items, format = api.meta.items, api.meta.achievements.format
    local id = j.GetPlayerId(j.GetLocalPlayer())
    local cells, switches, page = {}, {}, {equipment=1,relic=1}
    local order = {equipment=items.order("equipment"),relic=items.order("relic")}
    local size, kind, selected, popup = 12, "equipment"
    local function collapse()
        if selected then cells[selected].frame:texture(cells[selected].base) end
        selected = nil
        popup:show(false)
    end
    plaque(parent,"bookDismiss",0,0,0.450,0.218,dismiss_on_blank(cells,collapse)):texture(X_UI_NIL)
    local totals = rail(parent,"bookTotals","图鉴总加成",0.129)
    local available = d.equipment or d.relic
    for i,stat in ipairs({"attack","health","strength","agility","intelligence"}) do
        local text = format(stat,d.collectionStats[stat] or 0)
        label(totals,"bookBonus"..i,0.017,0.029+(i-1)*0.019,0.118,10,TEXT_ALIGN_LEFT)
            :text(available and cyan..text.."|r" or muted.."—|r")
    end
    local function count(key,n)
        return d[key] and n.."/"..#items[key] or "—"
    end
    label(totals,"bookCounts",0.006,0.133,0.138,8):text(muted.."装备 "..count("equipment",d.equipmentCount)..
        "   遗物 "..count("relic",d.relicCount).."|r")
    local cap = (#items.equipment+#items.relic)*items.MAX_LEVEL
    label(totals,"bookLevels",0.006,0.155,0.138):text(muted.."总等级  |r"..gold..
        (available and math.floor(d.collectionPower/items.POWER).." / "..cap or "—").."|r")
    label(totals,"bookPower",0.006,0.178,0.138,10):text(muted.."常驻战力  |r"..gold..
        (available and "+"..d.collectionPower or "—").."|r")

    local pageNo, rule, title, source, fill, number, perLevel, contribution, need, status
    local function refresh()
        if not parent:isShow() then return end
        local seen = items.seen(id,kind)
        for i,c in ipairs(cells) do
            local obtained = c.index and seen[c.index] == true or false
            if obtained~=c.seen then
                c.mark:show(obtained)
                c.seen = obtained
            end
            if i==selected then
                status:text(obtained and cyan.."本局已获得|r" or muted.."本局未获得|r")
            end
        end
    end
    local function rim(name)
        return japi.AssetsUI("jiudou_rogue_reward","relic-"..name,"image")
    end
    local normal, full, focus = rim("rim"),rim("linked"),rim("current")
    local function select_item(slot)
        collapse()
        local c = cells[slot]
        if not c or not c.index then return end
        selected = slot
        c.frame:texture(focus)
        local record, def = d[kind],items[kind][c.index]
        local lv, progress, left = items.level(record and record.xp[c.index] or 0)
        -- 详情在相邻两列展开，永不盖住选中项、页签、翻页按钮或右栏。
        local x = (slot-1)%4 < 2 and 0.146 or 0.001
        local y = math.min(0.063, math.max(0.028,c.y-0.035))
        popup:relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y)
        title:text(gold..def.name..(record and "   Lv."..lv or "").."|r")
        source:text(muted..def.source.."|r")
        number:text(not record and "未读取" or left==0 and gold.."已满级|r" or progress.." / "..items.PER_LEVEL)
        fill:size(math.max(0.001,0.120*progress/items.PER_LEVEL),0.013):show(progress>0)
        perLevel:text(muted.."每级"..format(def.stat,items.STEP).."|r")
        contribution:text(cyan.."当前贡献  "..(record and format(def.stat,lv*items.STEP) or "—").."|r")
        need:text(muted..(not record and "本局不保存此项" or left==0 and "已达等级上限"
            or "再获得并通关 "..left.." 局升级").."|r")
        popup:show(true)
        refresh()
    end
    local function show(key,number)
        collapse()
        kind = key
        local pages = math.ceil(#order[kind]/size)
        page[kind] = (number-1)%pages+1
        for _,k in ipairs({"equipment","relic"}) do
            switches[k]:texture(kind==k and active or idle):text((kind==k and gold or muted)..
                (k=="equipment" and "装备" or "遗物").."|r")
        end
        pageNo:text(gold..page[kind].." / "..pages.."|r")
        local record = d[kind]
        rule:text(record and muted.."获得并合格通关 +"..items.AWARD.."|r" or warn.."未读取此页存档|r")
        for slot,c in ipairs(cells) do
            c.index = order[kind][(page[kind]-1)*size+slot]
            c.node:show(c.index~=nil)
            if c.index then
                local def = items[kind][c.index]
                local xp = record and record.xp[c.index] or 0
                local lv = items.level(xp)
                c.base = lv==items.MAX_LEVEL and full or normal
                c.frame:texture(c.base)
                c.icon:texture(def.icon):alpha(xp>0 and 255 or 96)
                c.rank:text((lv==items.MAX_LEVEL and gold or xp>0 and cyan or muted)..(record and lv or "—").."|r")
            end
        end
        refresh()
    end
    for i,k in ipairs({"equipment","relic"}) do
        switches[k]=plaque(parent,"bookTab"..i,0.003+(i-1)*0.070,0,0.066,0.023,function() show(k,page[k]) end)
    end
    rule=label(parent,"bookRule",0.144,0.002,0.142,9,TEXT_ALIGN_RIGHT)
    for slot=1,size do
        local x,y=0.014+((slot-1)%4)*0.072,0.028+math.floor((slot-1)/4)*0.054
        local node=plaque(parent,"item"..slot,x,y,0.046,0.050,function(event)
            if event and popup:isInside(event.rx,event.ry) then return end
            select_item(slot)
        end):texture(X_UI_NIL)
        local frame=box(node,"itemRim"..slot,normal,0,0,0.046,0.050)
        local icon=box(frame,"itemIcon"..slot,X_UI_NIL,0.002,0.002,0.042,0.046)
        local badge=box(frame,"itemBadge"..slot,chip,0.026,0.033,0.020,0.017)
        local rank=label(badge,"itemRank"..slot,0,0,0.020,9):size(0.020,0.017)
        local mark=box(frame,"itemMark"..slot,lit,0,0,0.023,0.015):show(false)
        label(mark,"itemSeen"..slot,0,0,0.023,8):size(0.023,0.015):text(cyan.."本局|r")
        cells[slot]={node=node,frame=frame,icon=icon,rank=rank,mark=mark,y=y}
    end
    plaque(parent,"bookPrev",0.039,0.192,0.066,0.021,function() show(kind,page[kind]-1) end):text("上一页")
    pageNo=label(parent,"bookPage",0.107,0.193,0.076,10)
    plaque(parent,"bookNext",0.185,0.192,0.066,0.021,function() show(kind,page[kind]+1) end):text("下一页")
    popup=box(parent,"itemDetail",paper,0,0,0.143,0.125):show(false)
    title=label(popup,"itemTitle",0.004,0.005,0.135,10)
    source=label(popup,"itemSource",0.004,0.021,0.135,8)
    local bar=box(popup,"itemBar",idle,0.010,0.040,0.123,0.017)
    fill=box(bar,"itemFill",japi.AssetsUI("jiudou_hud_bottom","xp","image"),0.0015,0.002,0.001,0.013)
    number=label(bar,"itemXP",0,0,0.123):size(0.123,0.017)
    perLevel=label(popup,"itemPer",0.003,0.057,0.137)
    contribution=label(popup,"itemContribution",0.003,0.072,0.137)
    need=label(popup,"itemNeed",0.003,0.087,0.137,8)
    status=label(popup,"itemStatus",0.003,0.102,0.137,8)
    show("equipment",1)
    return {collapse=collapse,refresh=refresh,show=show,select=select_item}
end

local function achievements(parent,d,summary)
    local book, mask = api.meta.achievements, d.achievements
    local id = j.GetPlayerId(j.GetLocalPlayer())
    local cells, lines, earned, known = {},{},{},{}
    local selected, popup, title, goal, effect, status, power
    local function collapse()
        if selected then cells[selected].rim:texture(cells[selected].base) end
        selected=nil
        popup:show(false)
    end
    plaque(parent,"achDismiss",0,0,0.450,0.218,dismiss_on_blank(cells,collapse)):texture(X_UI_NIL)
    local totals=rail(parent,"achTotals","成就总加成",0.160)
    for i,def in ipairs(book.list) do
        if book.has(mask,i) and not known[def.stat] then
            known[def.stat]=true
            earned[#earned+1]=book.format(def.stat,d.achievementStats[def.stat])
        end
    end
    for i=1,6 do
        lines[i]=label(totals,"achStat"..i,0.014,0.028+(i-1)*0.017,0.122,9,TEXT_ALIGN_LEFT)
    end
    local page, pages = 1,math.max(1,math.ceil(#earned/6))
    local pageNo=label(totals,"achPage",0.046,0.136,0.058)
    local function show(n)
        page=(n-1)%pages+1
        for i,line in ipairs(lines) do
            local str=earned[(page-1)*6+i]
            if #earned==0 and i==1 then str=mask and "尚未解锁" or "未读取" end
            line:text(str and cyan..str.."|r" or "")
        end
        pageNo:text(muted..page.." / "..pages.."|r"):show(pages>1)
    end
    plaque(totals,"achPrev",0.013,0.136,0.032,0.019,function() show(page-1) end):text("<"):show(pages>1)
    plaque(totals,"achNext",0.105,0.136,0.032,0.019,function() show(page+1) end):text(">"):show(pages>1)
    label(totals,"achCount",0.006,0.162,0.138):text(mask and muted.."已达成   |r"..gold..
        d.achievementCount.." / "..#book.list.."|r" or warn.."成就档未读取|r")
    label(totals,"achPower",0.006,0.181,0.138,10):text(muted.."常驻战力   |r"..gold..
        (mask and "+"..d.achievementPower or "—").."|r")
    show(1)
    local function refresh()
        if not selected or not parent:isShow() then return end
        local progress
        if not mask then progress = warn.."未读取"
        elseif book.has(mask,selected) then progress = cyan.."已达成"
        else
            local value=book.progress(id,selected,d.cleared,d.available and d.wins or nil,summary)
            progress=muted.."未达成   "..(value or "—")
        end
        status:text(progress.."|r")
    end
    local function select_goal(i)
        collapse()
        selected=i
        local def=book.list[i]
        cells[i].rim:texture(active)
        local x = math.min(math.max(0,cells[i].x-0.067),0.105)
        popup:relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-0.108)
        title:text(gold..def.name.."|r")
        goal:text(muted..def.condition.."|r")
        effect:text(cyan..book.format(def.stat,def.value).."|r")
        power:text(gold.."常驻战力 +"..def.power.."|r")
        popup:show(true)
        refresh()
    end
    for i,def in ipairs(book.list) do
        local x,y=0.002+((i-1)%6)*0.048,0.003+math.floor((i-1)/6)*0.053
        local unlocked=book.has(mask,i)
        local base=unlocked and japi.AssetsUI("jiudou_rogue_reward","relic-linked","image") or idle
        local cell=plaque(parent,"achCell"..i,x,y,0.045,0.049,function() select_goal(i) end):texture(X_UI_NIL)
        local rim=box(cell,"achRim"..i,base,0,0,0.045,0.049)
        local face=box(rim,"achFace"..i,unlocked and chip or idle,0.002,0.002,0.041,0.045)
        local tint=unlocked and gold or muted
        label(face,"achName"..i,0,0.005,0.041,10):text(tint..def.name:sub(1,6).."|r")
        label(face,"achSuffix"..i,0,0.021,0.041,10):text(tint..def.name:sub(7).."|r")
        cells[i]={rim=rim,base=base,x=x,node=cell}
    end
    popup=box(parent,"achDetail",paper,0,0,0.185,0.086):show(false)
    title=label(popup,"achTitle",0.007,0.003,0.171,10)
    goal=label(popup,"achGoal",0.007,0.019,0.171)
    status=label(popup,"achProgress",0.007,0.034,0.171)
    effect=label(popup,"achEffect",0.007,0.049,0.171)
    power=label(popup,"achContribution",0.007,0.064,0.171)
    local rule="合格通关后自动记录，下局读回生效"
    if not mask then rule="本局不提交成就，也不应用成就加成"
    elseif d.cleared and summary.stage>d.cleared+1 then rule="跳关陪练，本局不新增成就" end
    label(parent,"achRule",0.001,0.196,0.289):text(muted..rule.."|r")
    return {collapse=collapse,refresh=refresh,select=select_goal,show=show}
end

local function build(ui, d, summary)
    local combat = UIKit("jiudou_combat")
    local root = UIBackdrop(kit .. "root", UIGame):size(0.600, 0.330)
        :relation(UI_ALIGN_TOP, UIGame, UI_ALIGN_TOP, 0, -0.086):show(false)
    ui.root = root
    local function collapse()
        ui.collapseHero()
        ui.book.collapse()
        ui.ach.collapse()
    end
    function ui.refresh()
        ui.book.refresh()
        ui.ach.refresh()
    end
    local body = UIBackdrop(kit .. "body", root):texture("UI\\JiuDou\\body.blp"):size(0.600, 0.330)
        :relation(UI_ALIGN_CENTER, root, UI_ALIGN_CENTER, 0, 0):show(false)
    local toggle, highlight = combat:meta_button(kit .. "open", root, "archive")
    toggle:onEvent(eventKind.uiLeftClick, function()
        if ui.closed or not root:isShow() then return end
        if body:isShow() then ui.close() return end
        combat:open_drawer(ui, ui.close, true)
        highlight(true)
        body:show(true)
        ui.refresh()
    end)
    function ui.close()
        combat:release_drawer(ui)
        collapse()
        body:show(false)
        highlight(false)
    end
    label(body, "title", 0.015, 0.008, 0.132, 12, TEXT_ALIGN_LEFT):text(gold .. "九斗存档|r")
    label(body, "mode", 0.386, 0.008, 0.134, 9, TEXT_ALIGN_RIGHT):text(muted .. (modes[d.mode] or modes.error) .. "  仅查看|r")
    button(body, "close", ui.close):size(0.045, 0.021):texture(idle):fontSize(9):text("关闭")
        :relation(UI_ALIGN_LEFT_TOP, body, UI_ALIGN_LEFT_TOP, 0.541, -0.009)
    local pages, buttons = {}, {}
    local function select(index)
        collapse()
        for i, tab in ipairs(buttons) do
            pages[i]:show(i == index)
            tab:texture(i == index and active or idle):text((i == index and gold or muted) .. tabs[i] .. "|r")
        end
        ui.refresh()
    end
    for i = 1, #tabs do
        local wide = i==2 or i==3 or i==5
        local page = UIBackdrop(kit .. "page" .. i, body):size(wide and 0.450 or 0.340,wide and 0.218 or 0.235)
            :relation(UI_ALIGN_LEFT_TOP,body,UI_ALIGN_LEFT_TOP,wide and 0.132 or 0.184,wide and -0.041 or -0.001):show(false)
        pages[i] = page
        buttons[i] = button(body, "tab" .. i, function() select(i) end):size(0.105, 0.031):fontSize(11)
            :relation(UI_ALIGN_LEFT_TOP, body, UI_ALIGN_LEFT_TOP, 0.014, -0.044 - (i - 1)*0.040)
        if i == 1 then account(page, d)
        elseif i == 2 then ui.collapseHero,ui.selectHero=hero_page(page, d)
        elseif i == 3 then ui.book=catalog(page, d)
        elseif i == 4 then seals(page)
        elseif i == 5 then ui.ach=achievements(page,d,summary) end
    end
    select(1)
    local score = box(body,"score",idle,0.014,0.265,0.572,0.024)
    label(score, "power", 0.008, 0.002, 0.146, 10, TEXT_ALIGN_LEFT):text(gold ..  "常驻战力   " .. d.power .. "|r")
    label(score, "cleared", 0.402, 0.002, 0.155, 9, TEXT_ALIGN_RIGHT)
        :text(muted .. "最高通关  " .. (d.cleared or "—") .. " / 20|r")
    ui.stage = label(score, "stage", 0.164, 0.002, 0.240, 10)
    label(body, "target", 0.014, 0.293, 0.572):text(muted .. target(d, summary) .. "|r")
end

function M.start()
    if not UIBackdrop or not UIButton or not UIText or not UIKit then return end
    local scope = core.lifecycle.acquire("meta.panel")
    if not scope then return end
    local id = j.GetPlayerId(j.GetLocalPlayer())
    local ui = {}
    local summary = api.runMode.match.summary()
    local combat = UIKit("jiudou_combat")
    scope:own(function()
        ui.closed = true
        if ui.close then ui.close() end
        if ui.root then
            ui.root:show(false)
            class.destroy(ui.root)
        end
    end)
    build(ui, rules.view(id), summary)
    local function update()
        local hero = api.rogue.state.get_by_player_id(id)
        local visible = hero ~= nil
        if ui.visible ~= visible then
            ui.visible = visible
            if not visible then ui.close() end
            ui.root:show(visible)
        end
        ui.refresh()
        if ui.kills ~= summary.kills then
            ui.kills = summary.kills
            ui.stage:text(cyan .. "第 " .. summary.stage .. " 关    主线首领  " .. ui.kills .. " / 9|r")
        end
    end
    update()
    local listener = core.events.on("pve.tick", update)
    -- 9/9 后停表，先刷新最后一次击杀并让出加赛面板，最终结算由生命周期清理入口。
    local finish = core.events.on("pve.finish", function()
        update()
        ui.close()
    end)
    scope:own(function() core.events.off(listener) core.events.off(finish) end)
end

JiuDou.publish("gameplay.meta.panel", M)
return M
