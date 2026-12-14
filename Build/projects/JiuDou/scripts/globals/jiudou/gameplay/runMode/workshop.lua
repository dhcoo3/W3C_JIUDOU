--- 同步操作统一从玩家席位、局号、当前报价版本验证。展开/收起和格位选择仅为本地状态。
local j,core,api=J.Common,JiuDou.core,JiuDou.gameplay
local sync=JiuDou.module("platform.sync")
local panel={}
local game,ui
local prefix="JD_Camp"
local kit="jiudou_rogue_reward:camp_"
local bg="UI\\JiuDou\\row.blp"
local chip,active="UI\\JiuDou\\chip.blp","UI\\JiuDou\\active.blp"
local gold,teal,muted="|cfff6d48b","|cff83e4e7","|cffb3c8c1"
local labels={[2]="突破",[3]="奇遇"}
local positions={[2]="growth",[3]="event"}
local function release_space()
    if not ui.forgeX then return end
    ui.forgeX=nil
    UIKit("jiudou_hud_bottom"):reserve_inventory_panel(nil)
end
local function place_body(body,forge)
    if forge then
        local edge=UIKit("jiudou_rogue_reward"):reward_left()
        local x=math.min(0.552,(edge or 0.8)-0.111-0.006)
        if ui.forgeX==x then return end
        ui.forgeX=x
        UIKit("jiudou_hud_bottom"):reserve_inventory_panel(x-0.111)
        body:relation(UI_ALIGN_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,x,0.146)
    else
        release_space()
        body:relation(UI_ALIGN_LEFT_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,0.057,0.191)
    end
end
local function button(name,parent,x,y,w,h,callback)
    local b=UIButton(kit..name,parent,{_hasMark=false,_hasBorder=false})
        :relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,x,-y):size(w,h):texture(w<0.110 and chip or bg):fontSize(10)
    b:onEvent(eventKind.uiLeftClick,callback)
    return b
end

local function selected_hero()
    local player=j.GetLocalPlayer()
    local hero=game.heroes[j.GetPlayerId(player)]
    if hero and api.adventure.field.alive(hero) and JiuDou.platform.frame.single_selection(hero,player) then
        return hero
    end
end

local function equipment_uid(hero,slot)
    local store=api.equipment.instance
    local item=hero and store.get_item_in_slot(hero,slot)
    local eq=item and store.get_by_item(item)
    if eq and eq.item==item then return eq.uid end
end

local function close()
    release_space()
    local combat=UIKit("jiudou_combat")
    combat:release_drawer(ui)
    combat:sidebar(ui.body,false)
    ui.tab,ui.current,ui.key,ui.uid=0,nil,nil,nil
end

function panel.open(tab,slot)
    if not ui then return end
    if tab==0 then return close() end
    local uid
    if tab==1 then
        if not ui.hammers[slot] or not ui.hammers[slot]:isShow() then return end
        uid=equipment_uid(selected_hero(),slot)
        if not uid or uid~=ui.items[slot] then return close() end
        if ui.tab==1 and ui.slot==slot and ui.uid==uid then return close() end
        api.equipment.tooltip.hide()
    end
    UIKit("jiudou_combat"):open_drawer(ui,close)
    ui.slot,ui.uid=slot or 0,uid
    ui.tab,ui.current,ui.key=tab,nil,nil
    ui.body:show(false)
    place_body(ui.body,tab==1)
end

local function send(index)
    if not ui or not ui.current or not ui.body:isShow() then return end
    local page=ui.current
    local option=page.options[index]
    if not option then return end
    local data={game.token,ui.tab,page.revision,index,ui.slot}
    if ui.tab==1 then
        if page.uid~=ui.uid or equipment_uid(selected_hero(),ui.slot)~=ui.uid then return close() end
        if option.disabled then
            if index==4 then api.adventure.field.notice(option.detail,j.GetPlayerId(j.GetLocalPlayer()),3) end
            return
        end
        data[6]=page.uid
    end
    sync.send_sync_data(prefix,table.concat(data,"|"))
end

-- 只读本机选择与库存，按原生物品格 0～5 排列；不创建或修改装备。
local function refresh_hammers()
    local hero=ui.root:isShow() and selected_hero() or nil
    for i=0,5 do
        local uid=equipment_uid(hero,i)
        ui.items[i]=uid
        local activeSlot=ui.tab==1 and ui.slot==i and ui.uid==uid
        ui.hammers[i]:texture(activeSlot and "camp-hammer-on" or "camp-hammer"):show(uid~=nil)
    end
    if ui.tab==1 then
        if ui.items[ui.slot]~=ui.uid then return close() end
        place_body(ui.body,true)
    end
end

function panel.over_hammer(slot)
    return ui and ui.hammers[slot] and ui.hammers[slot]:isInside()
end

local function build()
    local root=UIBackdrop(kit.."root",UIGame)
        :relation(UI_ALIGN_LEFT_BOTTOM,UIGame,UI_ALIGN_LEFT_BOTTOM,0.006,0.2475)
        :size(0.045,0.021):show(false)
    ui={root=root,tab=0,slot=0,tabs={},rows={},items={},hammers={}}
    for k=2,3 do
        ui.tabs[k]=button("tab"..k,root,0,0,0.045,0.021,function()
            panel.open(ui.tab==k and 0 or k)
        end)
        UIKit("jiudou_combat"):shortcut(ui.tabs[k],positions[k])
    end
    local body=UIBackdrop(kit.."body",root)
        :size(0.222,0.22):texture("UI\\JiuDou\\body.blp"):show(false)
    ui.body=body
    place_body(body,false)
    ui.heading=button("heading",body,0.004,0.003,0.214,0.022,function() panel.open(0) end)
    ui.hint=UIText(kit.."hint",body):size(0.209,0.024):fontSize(9)
        :relation(UI_ALIGN_LEFT_TOP,body,UI_ALIGN_LEFT_TOP,0.007,-0.027)
    -- 与原生控制台 1600×512 的六格中心对齐。只让小锤本身拦截鼠标。
    for i=0,5 do
        local x,y=0.53175+(i%2)*0.040,0.096-math.floor(i/2)*0.038
        local hammer=UIButton(kit.."hammer"..i,root,{_hasMark=false,_hasBorder=false})
            :adaptive(false):size(0.0108,0.014)
            :relation(UI_ALIGN_CENTER,UIGame,UI_ALIGN_LEFT_BOTTOM,x+0.0105,y-0.0095)
            :texture("camp-hammer"):show(false)
        hammer:onEvent(eventKind.uiEnter,function() api.equipment.tooltip.hide() end)
        hammer:onEvent(eventKind.uiLeftClick,function() panel.open(1,i) end)
        ui.hammers[i]=hammer
    end
    for i=1,6 do
        ui.rows[i]=button("row"..i,body,0.004,0.075+(i-1)*0.030,0.214,0.029,function() send(i) end):fontSize(9)
    end
end

local function render(id,elapsed)
    if not ui then return end
    local hero=game.heroes[id]
    local combat=UIKit("jiudou_combat")
    local visible=hero and api.adventure.field.alive(hero)
    ui.root:show(not not visible)
    if not visible then
        if ui.tab~=0 then close() end
        return
    end
    if not ui.sampler then refresh_hammers() end
    local progress=api.breakthrough.main.view(id)
    local event=api.adventure.challenge.view(id)
    local rogue=api.rogue.state.get_by_hero(hero)
    local busy=(rogue and rogue.currentOffer) or api.evolution.main.pending(id)
    if elapsed>=12 and not busy and not combat:drawer_open() and progress and progress.pending and ui.seen~=progress.revision then
        panel.open(2)
    end
    if ui.tab==2 and progress and progress.pending then ui.seen=progress.revision end
    for i=2,3 do
        local b=ui.tabs[i]
        b:show(elapsed>=12)
        local cue=(i==2 and progress and progress.pending) or (i==3 and event and event.pending)
        local text=(i==ui.tab and teal or (cue and gold or muted))..labels[i].."|r"
        if ui[i]~=text then b:texture((i==ui.tab or cue) and active or chip):text(text) ui[i]=text end
    end
    if ui.tab==0 then return end
    local page=ui.tab==1 and api.equipment.forge.view(id,ui.slot)
        or (ui.tab==2 and progress) or (ui.tab==3 and event)
    if ui.tab==1 and (not page or page.uid~=ui.uid) then return close() end
    combat:sidebar(ui.body,not not page)
    if not page then ui.current=nil return end
    ui.current=page
    local parts={ui.tab,page.revision,ui.slot,page.title,page.info}
    for _,v in ipairs(page.options) do parts[#parts+1]=v.label..(v.detail or "") end
    local key=table.concat(parts,"/")
    if ui.key==key then return end
    ui.key=key
    ui.heading:texture("UI\\JiuDou\\notice.blp"):text(gold..page.title.."|r    "..teal.."收起|r")
    ui.hint:text(muted..page.info.."|r")
    local top=0.051
    for i,b in ipairs(ui.rows) do
        local item=page.options[i]
        b:show(item~=nil)
        if item then
            local danger=ui.tab==1 and i==5
            local color=item.disabled and muted or (danger and "|cffffae95" or gold)
            b:texture(danger and "camp-salvage" or bg):relation(UI_ALIGN_LEFT_TOP,ui.body,UI_ALIGN_LEFT_TOP,0.004,-top-(i-1)*0.030)
                :text(color..item.label.."|r|n"..muted..(item.detail or "").."|r")
        end
    end
    ui.body:size(0.222,top+0.030*#page.options+0.004)
end

local function receive()
    local sender=sync.get_sync_player()
    if not sender or not game then return end
    local id=j.GetPlayerId(sender)
    if not game.heroes[id] or not api.adventure.field.alive(game.heroes[id])
        or j.GetPlayerSlotState(sender)~=j.PLAYER_SLOT_STATE_PLAYING then return end
    -- 锻造单独要求第六段装备 UID，旧面板的合成/信使请求不能被当作转移/分解。
    local data=sync.get_sync_data() or ""
    local token,k,r,n,s,uid=data:match("^(.-)|(1)|(%d+)|([1-5])|([0-5])|(%d+)$")
    if not token then token,k,r,n,s=data:match("^(.-)|([23])|(%d+)|([1-6])|([0-5])$") end
    if token~=game.token then return end
    local module=game.pages[tonumber(k)]
    local ok,msg=module.apply(id,tonumber(r),tonumber(n),tonumber(s),tonumber(uid))
    if k=="1" and ok and ui and id==j.GetPlayerId(j.GetLocalPlayer()) then refresh_hammers() end
    if msg and (not ok or k~="2") then api.adventure.field.notice(msg,id,3) end
end

local function stop()
    if ui then
        if ui.sampler then class.destroy(ui.sampler) end
        close()
        class.destroy(ui.root)
    end
    ui,game=nil,nil
end

function panel.start(selection,heroes,seed)
    local scope=core.lifecycle.acquire("runMode.workshop",stop)
    if not scope then return false end
    game={heroes={},token=core.lifecycle.get_id().."/"..seed,pages={api.equipment.forge,api.breakthrough.main,api.adventure.challenge}}
    for _,r in ipairs(heroes) do game.heroes[r.playerId]=r.unit end
    local trigger=core.resource.trigger(scope,j.CreateTrigger())
    if not sync.register_sync_data(trigger,prefix,false) then return false end
    j.TriggerAddAction(trigger,receive)
    if UIBackdrop and UIButton and UIText then
        build()
        local owner=ui
        if async and async.loc and async.setInterval then
            async.loc(function()
                if ui~=owner then return end
                ui.sampler=async.setInterval(4,function()
                    if ui==owner then refresh_hammers() end
                end)
            end)
        end
    end
    return true
end

function panel.tick(tick,elapsed)
    if game and ui then render(j.GetPlayerId(j.GetLocalPlayer()),elapsed) end
end

JiuDou.publish("gameplay.runMode.workshop",panel)
return panel
