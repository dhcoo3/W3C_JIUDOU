--- 本地遗物图鉴。浏览、切页、追踪都只修改本地视图。
local jass = J.Common
local relics = JiuDou.module("gameplay.adventure.relics")
local catalog = JiuDou.module("gameplay.adventure.catalog")
local module = {}
local kit = "jiudou_rogue_reward:relic_"
local row, active = "UI\\JiuDou\\row.blp", "UI\\JiuDou\\row-on.blp"
local gold, teal, green, dim = "|cfff6d48b", "|cff83e4e7", "|cff99e5b1", "|cffb3c8c1"
local function button(parent, key, x, y, w, h, callback)
    local b = UIButton(kit .. key, parent, {_hasBorder=false, _hasMark=false})
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, x, -y)
        :size(w, h):texture(row):fontSize(9)
    b:onEvent(eventKind.uiLeftClick, callback)
    return b
end

local function label(parent, key, x, y, w, h)
    return UIText(kit .. key, parent):relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, x, -y)
        :size(w, h):fontSize(9)
end

local directions={"东","东北","北","西北","西","西南","南","东南"}
local function locate(ui)
    local x,y,where=relics.target(ui.player,ui.track,ui.live)
    if not x then return "等待刷新" end
    local hero=ui.player.hero
    local dx,dy=x-jass.GetUnitX(hero),y-jass.GetUnitY(hero)
    local distance=math.floor(math.sqrt(dx*dx+dy*dy)+0.5)
    if distance==0 then return where.." 就在脚下" end
    local index=math.floor(math.atan(dy,dx)*4/math.pi+0.5)%8+1
    return where.." "..directions[index].." "..distance
end

local function choose(ui,id)
    ui.selected,ui.area,ui.page,ui.cache=id,catalog.region[id],1,nil
    ui.combo=catalog.related[id][1]
end

local function missing(p,k)
    local first,ground,n=nil,nil,0
    for _,id in ipairs(catalog.bonds[k][2]) do
        if p.collected[id] then n=n+1
        else
            first=first or id
            if p.drops[id] then ground=ground or id end
        end
    end
    return ground or first,n
end

local function follow(ui,id,k)
    ui.track,ui.follow,ui.cache=id,k,nil
end

local function showCombo(ui,k)
    ui.combo,ui.page,ui.cache=k,2,nil
    ui.sheet=math.ceil(k/7)
end

function module.start(ui)
    ui.entries,ui.areas,ui.tabs,ui.rewards,ui.groups={},{},{},{},{}
    ui.sheet=1
    choose(ui,1)
    ui.book=button(ui.root,"open",0,0,0.045,0.021,function() ui.toggle(true) end)
    UIKit("jiudou_combat"):shortcut(ui.book,"relic"):text("遗物")
    local body=UIBackdrop(kit.."body",ui.root)
        :relation(UI_ALIGN_TOP,UIGame,UI_ALIGN_TOP,0,-0.087)
        :size(0.326,0.333):texture("UI\\JiuDou\\body.blp"):show(false)
    ui.catalog=body
    ui.title=label(body,"title",0.008,0.003,0.263,0.022)
    button(body,"close",0.274,0.004,0.045,0.020,ui.close):text("关闭")
    for i,name in ipairs({"区域掉落","组合图鉴","收集奖励"}) do
        ui.tabs[i]=button(body,"tab"..i,0.007+(i-1)*0.105,0.027,0.102,0.022,function()
            if i==2 then showCombo(ui,ui.combo)
            elseif i==1 then
                local related=false
                for _,k in ipairs(catalog.related[ui.selected]) do if k==ui.combo then related=true end end
                if not related then ui.combo=catalog.related[ui.selected][1] end
                ui.page,ui.cache=1,nil
            else ui.page,ui.cache=i,nil end
        end):text(name)
    end
    local function page(i)
        return UIBackdrop(kit.."page"..i,body):size(0.312,0.244)
            :relation(UI_ALIGN_LEFT_TOP,body,UI_ALIGN_LEFT_TOP,0.007,-0.052):show(false)
    end
    ui.pages={page(1),page(2),page(3)}
    local area,group,rewards=table.unpack(ui.pages)
    for i=1,9 do
        ui.areas[i]=button(area,"area"..i,(i-1)%3*0.105,math.floor((i-1)/3)*0.022,0.102,0.021,function()
            local pool=catalog.pools[i]
            local id=pool[1]
            for _,v in ipairs(pool) do
                if ui.player.drops[v] and not ui.player.collected[v] then id=v break end
                if not ui.player.collected[v] then id=v end
            end
            choose(ui,id)
        end)
    end
    ui.rule=label(area,"rule",0,0.067,0.312,0.021)
    for i=1,4 do
        ui.entries[i]=button(area,"entry"..i,0,0.089+(i-1)*0.023,0.312,0.022,function()
            choose(ui,catalog.pools[ui.area][i])
        end)
    end
    ui.detail=label(area,"detail",0,0.181,0.312,0.034)
    ui.mate=button(area,"mate",0,0.216,0.182,0.023,function() showCombo(ui,ui.combo) end)
    ui.trackButton=button(area,"track",0.185,0.216,0.127,0.023,function()
        if ui.track==ui.selected then follow(ui,nil)
        elseif not ui.player.collected[ui.selected] then follow(ui,ui.selected) end
    end):texture(active)
    for i=1,7 do
        ui.groups[i]=button(group,"group"..i,0,(i-1)*0.021,0.312,0.020,function()
            showCombo(ui,(ui.sheet-1)*7+i)
        end)
    end
    ui.effect=label(group,"effect",0,0.148,0.312,0.046)
    ui.partner=button(group,"partner",0,0.195,0.166,0.022,function()
        local id=missing(ui.player,ui.combo)
        if id then choose(ui,id) end
    end)
    ui.chase=button(group,"chase",0.169,0.195,0.143,0.022,function()
        if ui.follow==ui.combo then follow(ui,nil)
        else
            local id=missing(ui.player,ui.combo)
            if id then follow(ui,id,ui.combo) end
        end
    end):texture(active)
    for i,delta in ipairs({-1,1}) do
        button(group,"pageTurn"..i,(i-1)*0.215,0.219,0.097,0.021,function()
            showCombo(ui,((ui.sheet-1+delta)%math.ceil(#catalog.bonds/7))*7+1)
        end):text(i==1 and "上一页" or "下一页")
    end
    ui.pagination=button(group,"pagination",0.099,0.219,0.114,0.021,function()
        local list=catalog.related[ui.selected]
        local nextIndex=1
        for i,k in ipairs(list) do if k==ui.combo then nextIndex=i%#list+1 break end end
        showCombo(ui,list[nextIndex])
    end):fontSize(8)
    for i=1,#catalog.milestones do
        ui.rewards[i]=label(rewards,"reward"..i,0,0.022*(i-1),0.312,0.022)
    end
    ui.rules=label(rewards,"rules",0,0.178,0.312,0.021):fontSize(8)
    ui.archive=label(rewards,"archive",0,0.200,0.312,0.040)
    ui.hint=label(body,"hint",0.007,0.295,0.310,0.017):fontSize(8)
    ui.shortcut=button(body,"shortcut",0.007,0.312,0.204,0.018,function()
        if ui.ground then choose(ui,ui.ground) follow(ui,ui.ground)
        elseif ui.track then choose(ui,ui.track) end
    end):fontSize(8)
    ui.cancel=button(body,"cancel",0.214,0.312,0.105,0.018,function() follow(ui,nil) end):fontSize(8)
end

-- 组合追踪随缺件变化；已落地优先，其余按配方顺序。只在图鉴中显示方位与距离。
function module.update(ui,p,now,live,hidden)
    ui.player,ui.now,ui.live=p,now,live
    if ui.follow then
        local id=missing(p,ui.follow)
        if id~=ui.track then follow(ui,id,id and ui.follow or nil) end
    elseif ui.track and p.collected[ui.track] then follow(ui,nil) end
    local stamp=ui.browsing and not hidden and (ui.track or next(p.drops)) and math.floor(now) or 0
    return table.concat({p.pending,p.misses[ui.area],p.ground.version,stamp},"/")
end

function module.render(ui)
    ui.book:texture(ui.browsing and "UI\\JiuDou\\active.blp" or "UI\\JiuDou\\chip.blp")
    ui.catalog:show(not not ui.browsing)
    if not ui.browsing then return end
    local p=ui.player
    local n,groups,available=#p.relics,0,0
    for _ in pairs(p.bonds) do groups=groups+1 end
    ui.ground=nil
    for _,d in ipairs(p.ground.list) do
        if not p.collected[d.id] then
            available=available+1
            ui.ground=ui.ground or d.id
        end
    end
    ui.title:text(gold.."九域遗物  "..n.."/36|r   "..teal.."组合 "..groups.."/28|r   必掉 ×"..p.pending)
    for i,b in ipairs(ui.tabs) do
        b:texture(ui.page==i and active or row)
        ui.pages[i]:show(ui.page==i)
    end
    if ui.page==1 then
        for i,pool in ipairs(catalog.pools) do
            local total,drop=0,false
            for _,id in ipairs(pool) do
                if p.collected[id] then total=total+1 end
                if p.drops[id] then drop=true end
            end
            ui.areas[i]:texture(i==ui.area and active or row)
                :text((drop and gold.."!" or total==4 and green or teal)..i.." "..catalog.areas[i].."  "..total.."/4|r")
        end
        ui.rule:text(dim.."精英 "..relics.chance.."% · 本区再击杀 "..(relics.pity-p.misses[ui.area]).." 次保底 · 右键拾取|r")
        for i,id in ipairs(catalog.pools[ui.area]) do
            local item,drop=catalog.items[id],p.drops[id]
            local status=drop and gold..(p.collected[id] and "重复 " or "落地 ")..math.ceil(drop.expires-ui.now).."秒" or p.collected[id] and green.."已生效"
                or id==ui.track and teal.."追踪中" or dim.."未获得"
            local saved=p.saved and p.saved.items[id] and "  已入档" or ""
            ui.entries[i]:texture(id==ui.selected and active or row)
                :text((id==ui.selected and gold.."› " or "|cffe4eae5")..item[1].."|r    "..status..saved.."|r")
        end
        local id=ui.selected
        ui.detail:text(gold..catalog.items[id][1].."|r  "..catalog.items[id][2].."|n"..teal.."关联 "..#catalog.related[id].." 组|r · "..catalog.bonds[ui.combo][1])
        ui.mate:text("查看关联组合  ›")
        ui.trackButton:text(ui.track==id and "取消追踪" or p.collected[id] and "拾取已生效" or p.drops[id] and "追踪掉落" or "追踪本区精英")
    elseif ui.page==2 then
        for i,b in ipairs(ui.groups) do
            local k=(ui.sheet-1)*7+i
            local def=catalog.bonds[k]
            if def then
                local _,count=missing(p,k)
                local related=false
                for _,id in ipairs(def[2]) do if id==ui.selected then related=true end end
                b:texture(k==ui.combo and active or row):text((related and gold.."◆ " or dim) .. def[1].."|r   "
                    ..(p.bonds[k] and green.."已激活" or teal..count.."/"..#def[2])..(p.saved and p.saved.bonds[k] and "  已入档" or "").."|r")
            end
            b:show(def~=nil)
        end
        local k=ui.combo
        local def,parts=catalog.bonds[k],{}
        for _,id in ipairs(def[2]) do
            parts[#parts+1]=(p.collected[id] and green or gold)..catalog.region[id].."区"..(#def[2]>4 and "" or catalog.items[id][1]).."|r"
        end
        ui.effect:fontSize(8):text(table.concat(parts,"  ").."|n"..def[3])
        local id=missing(p,k)
        ui.partner:text(id and ("查看 "..catalog.region[id].."区 "..catalog.items[id][1]) or "全部生效")
        ui.chase:text(ui.follow==k and "取消组合追踪" or id and "追踪组合缺件" or "组合已激活")
        ui.pagination:text(ui.sheet.."/4 · 切换关联")
    else
        for i,m in ipairs(catalog.milestones) do
            ui.rewards[i]:fontSize(8):text((n>=m[1] and green.."已达成" or dim..n.."/"..m[1]).."|r   "..m[1].." 件 · "..m[2])
        end
        ui.rules:text(gold.."全员右键拾取|r · 重复遗物拾取后消失，无额外奖励")
        local a = p.saved
        if a then
            local damage, life = JiuDou.gameplay.meta.cultivation.collection_bonus(a)
            ui.archive:fontSize(8):text(string.format("图鉴 %d/36 · 组合 %d/28 · 收藏分 %d|n直伤 +%.2f%% · 生命 +%.2f%% · 下局更新",
                a.count, a.groups, a.power, damage / 100, life / 100))
        else
            ui.archive:fontSize(8):text("本局未读到云图鉴 · 仅本局生效|nKK 自测档可用时，通关后提交新增记录")
        end
    end
    local track=ui.track
    ui.hint:text(track and teal..(ui.follow and catalog.bonds[ui.follow][1] or "正在追踪").." · "
        ..catalog.region[track].."区 "..catalog.items[track][1].." · "..locate(ui).."|r" or dim.."右键拾取，本局全生效 · 金色方块标出关联组合|r")
    ui.shortcut:text(ui.ground and gold.."定位掉落 "..available.." · "..catalog.items[ui.ground][1].."|r" or track and "查看追踪目标" or "地面暂无缺件")
    ui.cancel:text(track and "停止追踪" or "未追踪")
end
JiuDou.publish("gameplay.adventure.relic_panel", module)
return module
