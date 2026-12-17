-- 仅在断网 Visual QA 副本内驱动 GM 的命令处理函数。交付包不含该入口。
local file=...
assert(file:match("^%.codex_tmp/opening%-tests/VisualGM%w+%.w3x$"))
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local f=assert(io.open("Build/vendor/w3x2lni/script/ffi/stormlib.lua","rb"))
local mpq=assert(load((f:read("a"):gsub("stormlib%.SFileCompactArchive%(self.handle, nil, false%)",""))))()
f:close()
local a=assert(mpq.open({string=function() return file end},false))
assert(a:has_file("jd_local_gm.lua"))
assert(a:load_file("qa.lua"):find("archive.settle=function() end",1,true))
local function inject(key,needle,code)
    local s=assert(a:load_file(key))
    local i,j=s:find(needle,1,true)
    assert(i and not s:find(needle,j+1,true),key)
    s=s:sub(1,j).."\n"..code.."\n"..s:sub(j+1)
    assert(load(s,key))
    assert(a:save_file(key,s))
end
local function replace(key,needle,code)
    local s=assert(a:load_file(key))
    local i,j=s:find(needle,1,true)
    assert(i and not s:find(needle,j+1,true),key)
    s=s:sub(1,i-1)..code..s:sub(j+1)
    assert(load(s,key))
    assert(a:save_file(key,s))
end
inject("jd_local_gm.lua",'j.TriggerRegisterPlayerChatEvent(trigger,j.Player(id),"-",false)',[=[
    function JDProbeCommand(text)
        execute(ctx,text)
        JDTestLog("GM "..text.." "..status(ctx))
    end
]=])
inject("projects\\JiuDou\\scripts\\globals\\jiudou\\gameplay\\seal\\panel.lua","function M.open()",[=[
    local function labelOf(button)
        return (button._text._content or ""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
    end
    local originalView
    M.localPostClear=function(phase,loot)
        originalView=originalView or main.view
        main.view=function(id)
            local v=originalView(id)
            if id==current.id then
                v.phase,v.loot,v.kind,v.immediate=phase,loot,"event",false
                v.eligible,v.sealEligible,v.locked,v.seconds=true,true,false,5
            end
            return v
        end
        current.refresh(true)
    end
    M.localResume=function()
        main.view,originalView=originalView,nil
        current.refresh(true)
    end
    M.localButton=function(label,enabled)
        for i=1,current.k do
            local button=current.buttons[i]
            if labelOf(button)==label and button:isShow() then
                if enabled==false then assert(not current.actions[i],label.." should be disabled") return end
                assert(current.actions[i],label.." should be clickable")
                event.asyncTrigger(button,eventKind.uiLeftClick,{triggerPlayer=PlayerLocal()})
                return
            end
        end
        error("Missing control "..label)
    end
    M.localCard=function(index)
        local card=current.seal6Icons[index]
        assert(card.button:isShow() and card.action,"card "..index.." should be clickable")
        event.asyncTrigger(card.button,eventKind.uiLeftClick,{triggerPlayer=PlayerLocal()})
    end
    M.localEvent=function()
        event.asyncTrigger(current.festival,eventKind.uiLeftClick,{triggerPlayer=PlayerLocal()})
    end
    M.localState=function()
        return current.preset,current.sheet,current.selected,current.slot,current.page,current.part
    end
    M.localText=function(fragment)
        for i=1,current.n do
            local label=current.labels[i]
            if label:isShow() and (label._content or ""):find(fragment,1,true) then return true end
        end
        return false
    end
    M.localStockCheck=function(count)
        assert(current.open and current.page==1 and M.localText("战印仓库"))
        for i,card in ipairs(current.seal6Icons) do
            assert(card.button:isShow(),"hidden slot "..i)
            if i>24 then
                assert(card.action and card.slotLabel:isShow())
            elseif i>count then
                assert(card.q==0 and not card.action and not card.focus:isShow()
                    and not card.border:isShow() and not card.tagPlate:isShow(),"stale slot "..i)
            else
                assert(card.q>0 and card.action and card.border:isShow())
            end
        end
        if count==0 then
            assert(M.localText("主属性") and M.localText("参战达标") and M.localText("全属性"))
            for _,label in ipairs({"锁定","分解","批量分解","卸下","取消试穿"}) do M.localButton(label,false) end
        end
    end
    M.localPortraitCheck=function()
        local width,height=japi.GetClientWidth(),japi.GetClientHeight()
        local _,_,w,h=table.unpack(current.body:anchor())
        local aspect=(w*width/0.8)/(h*height/0.6)
        assert(current.portrait and math.abs(aspect-1.38)<0.015,"widened frame ratio")
        local definitions=require("jd_seal6_attributes").comparison_rows()
        assert(current.statRows==#definitions and M.localText("全属性") and M.localText("精英怪召唤"),
            "full attribute list, got "..tostring(current.statRows).." at "..width.."x"..height)
        local _,top,wBody,hBody=table.unpack(current.body:anchor())
        for _,row in ipairs(definitions) do
            local count=0
            for i=1,current.n do
                local label=current.labels[i]
                local value=(label._content or ""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
                if label:isShow() and value==row.name then
                    local _,y,_,h=table.unpack(label:anchor())
                    assert(y-h/2>top-hBody/2,row.name.." below panel")
                    count=count+1
                end
            end
            assert(count==1,row.name.." must appear once")
        end
        assert(wBody>0 and not current.statWheel:isShow(),"all stats fit")
        for i,label in ipairs({"战印配装","战印预告","偏好与定向"}) do
            local b=current.buttons[1+i]
            assert(b:isShow() and labelOf(b)==label,"left tab "..label)
            if i>1 then
                local x,y=table.unpack(b:anchor())
                local px,py=table.unpack(current.buttons[i]:anchor())
                assert(x==px and y<py,"vertical tab spacing")
            end
        end
        for i=1,current.k do assert(labelOf(current.buttons[i])~="战印战果","results tab removed") end
        for slot,name in ipairs({"天","地","人","日","月","星"}) do
            local card=current.seal6Icons[24+slot]
            local x,y=table.unpack(card.slotLabel:anchor())
            local cx,cy=table.unpack(card.button:anchor())
            assert(card.slotLabel._content==name.."印" and card.slotLabel:isShow(),"slot label "..name)
            assert(x<cx and y>cy and card.button:isInside(x,y),"slot label anchor "..name)
        end
        local kind=width/height<1.5 and "4:3" or "16:9"
        JDTestLog("SEAL6_PORTRAIT_OK "..kind.." "..width.."x"..height.." "..string.format("%.3f",aspect))
    end
]=])
inject("qa.lua","local hero,token,game,unit,finished",[=[
local function capture_file(name)
    local f=io.open("C:\\JDResults\\seal6-"..name,"r")
    if not f then return false end
    f:close()
    return true
end
local capture=capture_file("capture.txt")
local sceneClock=0
local function scene_time(elapsed)
    if not capture then return elapsed end
    if sceneClock==14 and not capture_file("4x3.ack") then return end
    if sceneClock==23 and japi.GetClientWidth()<japi.GetClientHeight()*1.5 then return end
    if sceneClock==24 and not capture_file("16x9.ack") then return end
    sceneClock=math.min(elapsed,sceneClock+0.25)
    return sceneClock
end
]=])
replace("qa.lua","    local ok,err=pcall(show,clock.elapsed)",[=[
    local now=scene_time(clock.elapsed)
    if now==nil then return end
    local ok,err=pcall(show,now)
]=])
inject("qa.lua","local function show(now)",[=[
    local main=api.seal.main
    local panel=api.seal.panel
    local function power() return api.meta.cultivation.view(0).power end
    local function damage() return api.hero.stats.get_permanent_damage_bp(main.localPlayer(0).unit) end
    if now==1 then
        JDTestLog("GM_ENV "..tostring(JiuDou.platform.archive.snapshot(0)).." "..tostring(LK_DEBUG))
        assert(JDProbeCommand,"offline GM not registered")
        JDProbeCommand("-gm")
        JiuDou.platform.sync.send_sync_data("JD_Evo",token.."|1")
    elseif now==3 then
        JDProbeCommand("-gm all")
        assert(power()==4650 and damage()==200 and main.active_set(0)==1 and main.view(0).event.activeCount==9)
        assert(#main.view(0).s.bag==36 and #main.view(0).s.presets[1]==6 and main.view(0).s.levels[6]==100)
        local h=main.localPlayer(0).unit
        assert(api.hero.stats.get_source(h,"seal.gm").attack==60)
        api.meta.panel.localRefresh(1)
    elseif now==6 then
        JDProbeCommand("-gm hero 1 5")
        assert(power()==4625)
        api.meta.panel.localRefresh(2)
    elseif now==9 then
        JDProbeCommand("-全英雄熟练")
        api.meta.panel.localRefresh(3)
    elseif now==11 then
        api.meta.panel.localRefresh(5)
    elseif now==13 then
        panel.open()
    elseif now==14 then
        JDProbeCommand("-混合战印")
        assert(#main.view(0).s.bag==42)
        panel.localPortraitCheck()
    elseif now==15 then
        panel.localStockCheck(24)
        panel.localButton("下一页")
    elseif now==16 then
        panel.localStockCheck(18)
        local _,sheet=panel.localState()
        assert(sheet==2,"24 items per page")
        panel.localCard(12)
    elseif now==17 then
        local _,_,selected,slot=panel.localState()
        assert(selected==36 and slot==6 and panel.localText("试穿详情"),"visible trial details")
        assert(panel.localText("最终伤害"),"affix in comparison or details")
        JDTestLog("SEAL6_INLINE_TRIAL_OK")
        panel.localButton("立即佩戴")
    elseif now==18 then
        local source=api.hero.stats.get_source(main.localPlayer(0).unit,"seal.gm")
        assert(source and source.final_damage_percent==1,"live final damage source")
        JDTestLog("SEAL6_SOURCE_OK")
        panel.localButton("下")
    elseif now==19 then
        local v=main.view(0)
        local browsing=panel.localState()
        assert(browsing~=v.preset,"another preset")
        assert(main.send("upgrade",2,97,browsing,v.s.rev))
        panel.localCard(26)
    elseif now==20 then
        local v=main.view(0)
        local browsing=panel.localState()
        assert(v.s.levels[2]==97,"upgrade test setup")
        panel.localButton("强化 3 次 · 9砂")
        -- Repeat the exact request with its old revision. Only one may apply.
        assert(main.send("upgrade",2,100,browsing,v.s.rev))
    elseif now==21 then
        local v=main.view(0)
        assert(v.s.levels[2]==100 and v.s.sand==9810,"cost, cap and duplicate")
        assert(panel.localText("已满级"),"inline max-level message")
        JDTestLog("SEAL6_CAP_OK")
        panel.localCard(25)
    elseif now==22 then
        panel.localButton("强化 1 次 · 1砂")
    elseif now==23 then
        local v=main.view(0)
        assert(v.s.levels[1]==11 and v.s.sand==9809,"single inline upgrade")
        JDProbeCommand("-gm sand 1")
    elseif now==24 then
        panel.localCard(25)
        panel.localPortraitCheck()
    elseif now==25 then
        panel.localButton("强化 10 次 · 11砂",false)
        assert(panel.localText("批量强化印砂不足"))
        panel.localButton("卸下")
    elseif now==26 then
        panel.localButton("确认卸下")
    elseif now==27 then
        local v=main.view(0)
        local browsing=panel.localState()
        assert(browsing~=v.preset and v.s.presets[browsing][1]==-1 and v.s.presets[v.preset][1]>0
            and v.s.levels[1]==11 and v.s.sand==1,"unequip affects only the browsed preset and retains level")
        assert(panel.localText("空槽"),"inline empty slot")
        panel.localButton("强化 1 次 · 1砂",false)
        JDTestLog("SEAL6_INLINE_ACTION_OK")
        panel.localButton("战印预告")
    elseif now==28 then
        assert(select(5,panel.localState())==2 and panel.localText("单件自然概率"),"preview navigation")
        panel.localButton("偏好与定向")
    elseif now==29 then
        assert(select(5,panel.localState())==3 and panel.localText("战印图鉴与首件定向"),"preferences navigation")
        local bag=main.view(0).s.bag
        local dropped={id=9999,t=bag[1].t,q=bag[1].q}
        panel.localPostClear("switch",{dropped,bag[36]})
        assert(select(5,panel.localState())==6,"switch opens double boss")
        panel.localButton("查看战印掉落")
    elseif now==30 then
        local _,sheet,id,_,page,part=panel.localState()
        assert(page==1 and part==0 and sheet==2 and id==main.view(0).s.bag[36].id,"locate owned reward")
        panel.localPostClear("manage",main.view(0).loot)
    elseif now==31 then
        local _,sheet,id,_,page=panel.localState()
        assert(page==1 and sheet==2 and id==main.view(0).s.bag[36].id,"manage opens loadout with reward")
        panel.localPostClear("switch",nil)
        panel.localButton("查看战印详情")
    elseif now==32 then
        assert(select(5,panel.localState())==2,"no loot opens preview")
        panel.localPostClear("manage",nil)
        local _,sheet,id,_,page=panel.localState()
        assert(page==1 and sheet==1 and not id,"no loot opens clean loadout in manage")
        panel.localResume()
        JDTestLog("SEAL6_NAV_REWARD_OK")
        panel.localEvent()
    elseif now==34 then
        JDProbeCommand("-gm reset")
        assert(power()==0 and damage()==0 and #main.view(0).s.bag==0 and main.active_set(0)==0)
        panel.open()
        panel.localStockCheck(0)
        assert(panel.localText("尚未获得战印"))
        panel.localCard(27)
    elseif now==35 then
        assert(panel.localText("主属性 · 全属性"))
        JDTestLog("SEAL6_EMPTY_OK")
    elseif now==36 then
        JDProbeCommand("-gm all")
        panel.open()
        panel.localStockCheck(24)
    elseif now==39 then
        JDProbeCommand("-gm off")
        assert(power()==0 and not main.view(0).s)
        panel.open()
        panel.localStockCheck(0)
        assert(panel.localText("未读取档案"))
        panel.localButton("下局佩戴",false)
        JDTestLog("SEAL6_NO_ARCHIVE_OK")
        local source=api.hero.stats.get_source(main.localPlayer(0).unit,"seal.gm")
        assert(source.attack==0 and source.final_damage_percent==0)
        JDTestLog("GM_ROUTE_PASS")
    end
    local state=api.rogue.state.get_by_player_id(0)
    if state and state.currentOffer then api.rogue.main.debug_timeout(0) end
]=])
a:close()
print("PASS staged GM offline route")
