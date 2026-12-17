--- 遗物背包只读本局数据。显示顺序跟随区域池，状态、图标和存档沿用遗物编号。
local jass = J.Common
local relics = JiuDou.module("gameplay.adventure.relics")
local catalog = JiuDou.module("gameplay.adventure.catalog")
local module = {}
local kit = "jiudou_rogue_reward:relic_"
local row, active, body = "UI\\JiuDou\\row.blp", "UI\\JiuDou\\row-on.blp", "UI\\JiuDou\\body.blp"
local gold, teal, green, dim = "|cfff6d48b", "|cff83e4e7", "|cff99e5b1", "|cffb3c8c1"
local width, height, rewardWidth = 0.516, 0.354, 0.216
-- 以原面板的中心为锚点，统一缩放元素与事件命中范围。侧栏入口由 combat:shortcut 单独定尺寸。
local scale = 0.70
local top = 0.083 + height*(1-scale)/2
local targets = {["拾取"]="地面遗物", ["精英"]="本区精英", ["刷新点"]="精英刷新点"}

local function place(node,parent,x,y,w,h)
    return node:size(w*scale,h*scale):relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x*scale,-y*scale)
end

local function button(parent,key,x,y,w,h,callback)
    local b = UIButton(kit..key,parent,{_highlightFdfName=false,_hasBorder=false,_hasMark=false})
    place(b,parent,x,y,w,h):texture(row):fontSize(9*scale)
    b:onEvent(eventKind.uiLeftClick,callback)
    return b
end

local function label(parent,key,x,y,w,h,font,align)
    return place(UIText(kit..key,parent),parent,x,y,w,h):fontSize((font or 9)*scale):textAlign(align or TEXT_ALIGN_CENTER)
end

local function image(parent,key,x,y,w,h)
    return place(UIBackdrop(kit..key,parent),parent,x,y,w,h)
end

local function location(ui)
    local x,y,kind = relics.target(ui.player,ui.selected,ui.live)
    return x,y,targets[kind] or "等待刷新"
end

local function ping(ui)
    if not ui.browsing or ui.player.id ~= jass.GetPlayerId(jass.GetLocalPlayer()) then return end
    -- 点击时重新取坐标，避免标记已经拾取或过期的掉落。
    local x,y,status = location(ui)
    ui.cache = nil
    ui.target:text(teal..status.."|r")
    if x then jass.PingMinimapEx(x,y,2,255,195,40,true) end
end

local function inventory(ui)
    local bag = ui.catalog
    ui.title = label(bag,"title",0.015,0.010,0.262,0.022,11)
    ui.entries = {}
    local index = 0
    for _,pool in ipairs(catalog.pools) do
        for _,id in ipairs(pool) do
            local x,y = 0.011+(index%8)*0.035,0.039+math.floor(index/8)*0.061
            local cell = button(bag,"entry"..id,x,y,0.034,0.058,function()
                ui.selected,ui.page = id,1
                module.render(ui)
            end):texture(X_UI_NIL)
            local frame = image(cell,"rim"..id,0.001,0,0.032,0.043)
            local icon = image(frame,"icon"..id,0.002,0.0027,0.028,0.0376)
                :texture(string.format("relic-%02d",id))
            local name = label(cell,"name"..id,0,0.043,0.034,0.015,8)
            ui.entries[id] = {frame=frame,icon=icon,name=name}
            index = index+1
        end
    end
    label(bag,"legend",0.157,0.292,0.125,0.038,8)
        :text("|cff38ff93◆ 当前选中|r      |cffffda37◆ 关联遗物|r|n"..dim.."暗色图标为未收集|r")
end

local function turn(ui,delta)
    local pages = math.ceil(#catalog.related[ui.selected]/2)
    ui.page = (ui.page-1+delta)%pages+1
    module.render(ui)
end

function module.start(ui)
    ui.selected,ui.page = catalog.pools[1][1],1
    ui.book = button(ui.root,"open",0,0,0.045,0.021,function()
        ui.toggle(true)
        if ui.player then module.render(ui) end
    end)
    UIKit("jiudou_combat"):shortcut(ui.book,"relic")
    ui.catalog = UIBackdrop(kit.."body",ui.root):size(width*scale,height*scale)
        :relation(UI_ALIGN_TOP,UIGame,UI_ALIGN_TOP,0,-top):texture(body):show(false)
    inventory(ui)
    local detail = image(ui.catalog,"detail",0.296,0.006,0.214,0.342):texture(body)
    ui.name = label(detail,"name",0.012,0.009,0.076,0.024,12,TEXT_ALIGN_LEFT)
    ui.toggleReward = button(detail,"rewards",0.090,0.009,0.070,0.023,function()
        ui.rewardsOpen = not ui.rewardsOpen
        module.render(ui)
    end):text("收集奖励")
    button(detail,"close",0.162,0.009,0.043,0.023,ui.close):text("关闭")
    image(detail,"portraitRim",0.012,0.039,0.046,0.062):texture("relic-rim")
    ui.portrait = image(detail,"portrait",0.014,0.042,0.042,0.056)
    ui.status = label(detail,"status",0.066,0.046,0.137,0.019,9,TEXT_ALIGN_LEFT)
    ui.effect = label(detail,"effect",0.066,0.063,0.137,0.032,9,TEXT_ALIGN_LEFT)
    label(detail,"heading",0.012,0.105,0.092,0.022,10,TEXT_ALIGN_LEFT):text(gold.."关联组合|r")
    ui.prev = button(detail,"prev",0.107,0.105,0.030,0.021,function() turn(ui,-1) end):text("<")
    ui.pagination = label(detail,"page",0.138,0.105,0.036,0.021)
    ui.next = button(detail,"next",0.175,0.105,0.030,0.021,function() turn(ui,1) end):text(">")
    ui.groups = {}
    for i=1,2 do
        local card = image(detail,"card"..i,0.008,0.131+(i-1)*0.086,0.198,0.084):texture(row)
        ui.groups[i] = {
            card=card,
            title=label(card,"group"..i,0.009,0.010,0.180,0.014,9),
            members=label(card,"members"..i,0.008,0.024,0.182,0.032,8),
            effect=label(card,"bonus"..i,0.008,0.055,0.182,0.019,8),
        }
    end
    button(detail,"ping",0.010,0.307,0.108,0.024,function() ping(ui) end):texture(active):text("小地图显示坐标")
    ui.target = label(detail,"target",0.119,0.307,0.086,0.024,9)
    ui.rewardPanel = image(ui.catalog,"rewardPanel",width+0.004,0,rewardWidth,height):texture(body):show(false)
    ui.rewards = {}
    for i in ipairs(catalog.milestones) do
        ui.rewards[i] = label(ui.rewardPanel,"reward"..i,0.010,0.013+(i-1)*0.041,0.196,0.038,9)
    end
end

local function renderGroup(group,p,k)
    group.card:show(k ~= nil)
    if not k then return end
    local def = catalog.bonds[k]
    local members,owned = {},0
    for i,id in ipairs(def[2]) do
        if i>1 then members[#members+1] = (i-1)%3==0 and #def[2]>4 and "|n" or " + " end
        local has = p.collected[id]
        if has then owned = owned+1 end
        members[#members+1] = (has and green or dim)..catalog.items[id][1].."|r"
    end
    local status = p.bonds[k] and green.."已激活" or dim.."未激活  "..owned.."/"..#def[2]
    group.title:text(gold..def[1].."|r     "..status.."|r")
    group.members:text(table.concat(members))
    group.effect:text(def[3])
end

local function renderRewards(ui,n)
    local open = ui.rewardsOpen == true
    if ui.shifted ~= open then
        ui.shifted = open
        ui.catalog:relation(UI_ALIGN_TOP,UIGame,UI_ALIGN_TOP,open and -(rewardWidth+0.004)*scale/2 or 0,-top)
    end
    ui.rewardPanel:show(open)
    ui.toggleReward:texture(open and active or row)
    if not open then return end
    for i,m in ipairs(catalog.milestones) do
        local progress = n>=m[1] and green.."已达成" or dim..n.."/"..m[1]
        local separator = #m[2]>36 and "|n" or " · "
        ui.rewards[i]:text(progress.."|r   "..m[1].." 件"..separator..m[2])
    end
end

function module.update(ui,p,now,live)
    ui.player,ui.live = p,live
    if not ui.browsing then return "" end
    local _,_,status = location(ui)
    return ui.selected.."/"..p.ground.version..status
end

function module.render(ui)
    ui.catalog:show(ui.browsing == true)
    ui.book:paint_entry(ui.browsing)
    if not ui.browsing then return end
    local p,id = ui.player,ui.selected
    local count,area = #p.relics,catalog.region[id]
    ui.title:text(gold.."遗物背包|r     "..teal..count.." / "..#catalog.items.."|r")
    local related,linked = catalog.related[id],{}
    for _,k in ipairs(related) do
        for _,other in ipairs(catalog.bonds[k][2]) do linked[other]=true end
    end
    for i,entry in ipairs(ui.entries) do
        local has = p.collected[i]
        entry.frame:texture(i==id and "relic-current" or linked[i] and "relic-linked" or "relic-rim")
        entry.icon:alpha(has and 255 or 132)
        entry.name:text((has and gold or dim)..catalog.items[i][1].."|r")
    end
    ui.name:text(gold..catalog.items[id][1].."|r")
    ui.portrait:texture(string.format("relic-%02d",id))
    ui.status:text((p.collected[id] and green.."已收集" or dim.."未收集").."|r    "..teal..area.."区 · "..catalog.areas[area].."|r")
    ui.effect:text(catalog.items[id][2])
    local pages = math.ceil(#related/2)
    ui.prev:show(pages>1)
    ui.next:show(pages>1)
    ui.pagination:show(pages>1):text(ui.page.." / "..pages)
    for i,group in ipairs(ui.groups) do renderGroup(group,p,related[(ui.page-1)*2+i]) end
    local _,_,status = location(ui)
    ui.target:text(teal..status.."|r")
    renderRewards(ui,count)
end

JiuDou.publish("gameplay.adventure.relic_panel",module)
return module
