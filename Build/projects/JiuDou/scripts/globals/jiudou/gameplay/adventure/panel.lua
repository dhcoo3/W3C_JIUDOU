--- 天灾与遗物共用一份本地抽屉状态。预览不改变装备，确认提交渲染时的版本。
local powers = JiuDou.module("gameplay.adventure.powers")
local catalog = JiuDou.module("gameplay.adventure.relic_panel")
local panel, view = {}, nil
local KIT = "jiudou_rogue_reward:adventure_"
local icons = {"wolf","lava","banner","spear","army","heal","hammer","frost"}
local gold,green,gray = "|cfff6d48b","|cff99e5b1","|cffb3c8c1"
local art = "war3mapUI\\jiudou_combat\\assets\\jd-"

local function node(kind,parent,name,x,y,w,h)
    return kind(KIT..name,parent,{_hasBorder=false,_hasMark=false,_highlightFdfName=false})
        :adaptive(true):size(w,h):relation(UI_ALIGN_CENTER,parent,UI_ALIGN_CENTER,x,y)
end
local function label(parent,name,x,y,w,h,size)
    return node(UIText,parent,name,x,y,w,h):fontSize(size)
end

local function refresh(ui)
    local player = ui.player
    ui.header:paint_entry(ui.open,"天灾 "..#player.powers.."/3")
    ui.body:show(ui.open)
    if not ui.open then return end
    local slots = {}
    for i=1,3 do
        local id=player.powers[i]
        ui.slots[i]:text(id and green..powers.names[id].."|r" or gray.."空槽 "..i.."|r")
        if id then slots[id]=i end
    end
    local id=ui.powerId
    for i,row in ipairs(ui.rows) do
        local owned=player.unlocked[i]
        row.icon:texture(art..icons[i]..(owned and "" or "-off")..".blp")
        row.lock:show(not owned)
        row.halo:show(slots[i]~=nil)
        row.title:text((i==id and gold or slots[i] and green or owned and "|cffedeae3" or gray)..powers.names[i].."|r")
        row.line:show(i==id)
    end
    local owned,slot=player.unlocked[id],slots[id]
    ui.powerName:text(gold..powers.names[id].."|r")
    ui.powerEffect:text(powers.hints[id])
    local status=not owned and "未获得  ·  击败第"..id.."区首领解锁"
        or slot and green.."已激活  ·  第 "..slot.." 槽|r"
        or #player.powers==3 and "将替换「"..powers.names[player.powers[1]].."」" or "已获得  ·  可激活"
    ui.powerStatus:text(status)
    ui.apply:show(not not owned):text(slot and "卸下" or "激活")
end

function panel.start(send)
    if not UIBackdrop or not UIButton then return end
    local combat=UIKit("jiudou_combat")
    local root=UIBackdrop(KIT.."root",UIGame):size(0.001,0.001)
        :relation(UI_ALIGN_CENTER,UIGame,UI_ALIGN_CENTER,0,0):show(false)
    local ui={root=root,rows={},slots={},powerId=1,open=false}
    function ui.close()
        combat:release_drawer(ui)
        ui.open,ui.browsing,ui.cache,ui.rewardsOpen=false,false,nil,false
        ui.body:show(false)
        ui.catalog:show(false)
        ui.book:paint_entry(false)
        refresh(ui)
    end
    function ui.toggle(book)
        if not ui.player then return end
        local wasOpen=book and ui.browsing or not book and ui.open
        ui.close()
        if not wasOpen then
            combat:open_drawer(ui,ui.close)
            ui.browsing,ui.open=book,not book
            refresh(ui)
        end
    end
    ui.header=combat:shortcut(UIButton(KIT.."title",root,{_hasMark=false,_hasBorder=false,_highlightFdfName=false}),"storm")
    ui.header:onEvent(eventKind.uiLeftClick,function() ui.toggle(false) end)
    ui.special=node(UIButton,root,"special",0,0.195,0.152,0.022):fontSize(9)
        :texture("UI\\JiuDou\\row-on.blp"):show(false)
    ui.special:onEvent(eventKind.uiLeftClick,function()
        if ui.action then send(ui.revision,ui.action,0) end
    end)
    local body=node(UIBackdrop,root,"body",0,0.035,0.450,0.227):texture(art.."altar.blp"):show(false)
    body:block(true)
    ui.body=body
    label(body,"heading",0,0.079,0.2,0.020,13):text(gold.."天灾祭坛|r")
    local close=node(UIButton,body,"close",0.181,0.080,0.049,0.018):fontSize(9):text("关闭")
    close:onEvent(eventKind.uiLeftClick,ui.close)
    for i=1,8 do
        local b=node(UIButton,body,"row"..i,-0.174+(i-1)%4*0.060,0.027-math.floor((i-1)/4)*0.074,0.058,0.070)
        local row={}
        row.halo=node(UIBackdrop,b,"halo"..i,0,0.007,0.061,0.061):texture(art.."green.blp"):alpha(180)
        row.icon=node(UIBackdrop,b,"icon"..i,0,0.007,0.048,0.048):texture(art..icons[i].."-off.blp")
        row.lock=node(UIBackdrop,b,"lock"..i,0.014,-0.008,0.015,0.015):texture(art.."lock.blp")
        row.title=label(b,"caption"..i,0,-0.024,0.057,0.015,10)
        row.line=node(UIBackdrop,b,"line"..i,0,-0.033,0.050,0.002):texture(art.."line.blp")
        b:onEvent(eventKind.uiLeftClick,function() ui.powerId=i refresh(ui) end)
        ui.rows[i]=row
    end
    ui.powerName=label(body,"name",0.122,0.044,0.171,0.021,13)
    ui.powerEffect=label(body,"effect",0.122,0.017,0.164,0.032,10)
    ui.powerStatus=label(body,"status",0.122,-0.007,0.165,0.018,9)
    ui.apply=node(UIButton,body,"apply",0.122,-0.035,0.089,0.024):fontSize(10):texture("UI\\JiuDou\\row-on.blp")
    ui.apply:onEvent(eventKind.uiLeftClick,function()
        if ui.open and ui.player.unlocked[ui.powerId] and ui.revision==ui.player.revision then
            send(ui.revision,"p",ui.powerId)
        end
    end)
    node(UIBackdrop,body,"divider",0.122,-0.058,0.163,0.002):texture(art.."line.blp")
    for i=1,3 do ui.slots[i]=label(body,"slot"..i,0.122+(i-2)*0.055,-0.076,0.054,0.019,9) end
    catalog.start(ui)
    view=ui
end

function panel.update(player,quest,hidden,now,live)
    local ui=view
    if not ui then return end
    local sacrifice=quest and not quest.bounty and quest.kind==2
    local action=sacrifice and "s" or (player.counter and "c" or nil)
    if hidden and (ui.open or ui.browsing) then ui.close() end
    local extra=catalog.update(ui,player,now,live)
    local key=(hidden and "0" or "1")..(action or "")..player.revision.."/"..extra
    if ui.cache==key then return end
    ui.cache=key
    UIKit("jiudou_combat"):sidebar(ui.root,not hidden)
    if hidden then return end
    ui.action,ui.revision=action,player.revision
    catalog.render(ui)
    ui.special:show(action~=nil)
    if action then ui.special:text(sacrifice and "献祭当前生命 20%  ·  -altar" or "反制下次天灾  ·  -seal") end
    refresh(ui)
end

function panel.stop()
    if view then
        UIKit("jiudou_combat"):release_drawer(view)
        local combat=UIKit("jiudou_combat")
        combat:sidebar(view.header,false)
        combat:sidebar(view.book,false)
        combat:sidebar(view.root,false)
        class.destroy(view.root)
    end
    view=nil
end

JiuDou.publish("gameplay.adventure.panel",panel)
return panel
