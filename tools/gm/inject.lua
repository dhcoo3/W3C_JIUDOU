-- 仅转换已打包副本。所有定位点都必须唯一，避免版本漂移时输出半可用的 GM 包。
local function change(s,needle,value)
    local i,j=s:find(needle,1,true)
    assert(i and not s:find(needle,j+1,true),"GM patch anchor: "..needle)
    return s:sub(1,i-1)..value..s:sub(j+1)
end

local patches={}
patches["selectHero/main"]=function(s)
    return change(s,"    start_timer(current_session)",[[    -- 单机 GM 副本可直接点名，确认仍交给标准 PICK 流程。
    if LK_DEBUG and #parsed.playerIds == 1 and current_session.scope then
        local id = parsed.playerIds[1]
        local selecting = current_session
        local codes = {"H0Z0", "H0L0", "H0C0", "H0M0"}
        local player = jass.Player(id)
        local trigger = jass.CreateTrigger()
        resource_api.trigger(selecting.scope, trigger)
        jass.TriggerRegisterPlayerChatEvent(trigger, player, "-pick ", false)
        jass.TriggerRegisterPlayerChatEvent(trigger, player, "-gm", false)
        jass.TriggerRegisterPlayerChatEvent(trigger, player, "-刷新英雄", true)
        jass.TriggerAddAction(trigger, function()
            if jass.GetTriggerPlayer() ~= player or current_session ~= selecting or selecting.completed
                or selecting.finalSent or selecting.remainingSeconds <= 0 then return end
            local state = selecting.players[id]
            if not state or state.left or state.submittedRawcode then return end
            local chat = (jass.GetEventPlayerChatString() or ""):lower():match("^%s*(.-)%s*$")
            if chat:match("^%-gm%s+refresh$") or chat == "-刷新英雄" then
                local archive = JiuDou.platform.archive
                if archive.snapshot(id) == "offline" and module.grant_refresh_count(player, 99) then
                    jass.DisplayTimedTextToPlayer(player, 0, 0, 6,
                        "[GM] 免费刷新 +99 次，剩余 " .. state.refreshRemaining .. " 次")
                end
                return
            end
            local n = chat:match("^%-pick ([1-4])$")
            local code = n and codes[tonumber(n)]
            if not code or state.request or state.prepared then return end
            if not contains_rawcode(state.candidates, code) then state.candidates[1] = code end
            send_pick(id, code)
        end)
        jass.DisplayTimedTextToPlayer(player, 0, 0, 20,
            "本地试选：输入 -pick 1 哪吒 / -pick 2 雷公 / -pick 3 铜须 / -pick 4 墨子")
        if JiuDou.platform.archive.snapshot(id) == "offline" then
            jass.DisplayTimedTextToPlayer(player, 0, 0, 20, "选将 GM：输入 -gm refresh 增加 99 次免费刷新")
        end
    end
    start_timer(current_session)]])
end
patches["adventure/main"]=function(s)
    return change(s,"function module.collected(id)",[[function module.localState(id)
    return game and game.byId[id]
end
function module.collected(id)]])
end
patches["seal/main"]=function(s)
    s=change(s,"function M.view(id)",[[function M.localPlayer(id) return players[id] end
function M.view(id)]])
    -- 仍走原战印同步通道，先核对场次、阶段、玩家与修订号。禁止调用持久化分支。
    return change(s,"local function receive(id,text)",[[local function receive(id,text)
    if M.localEdit and game and game.phase=="main" and type(text)=="string" and #text<=100 then
        local run,op,x,y,preset,rev=text:match("^([%x%-]+)|main|([a-zA-Z]+)|(%d+)|(%d+)|([1-8])|(%d+)$")
        if run==game.run and run then
            M.localEdit(id,op,tonumber(x),tonumber(y),tonumber(preset),tonumber(rev))
        end
        return
    end]])
end
patches["seal/panel"]=function(s)
    s=change(s,"local function can_manage(v)","local function can_manage(v)\n    if v.immediate then return v.s~=nil end")
    s=change(s,'(phases[v.phase] or "")','(v.immediate and "GM 测试 · 即时生效" or phases[v.phase] or "")')
    s=change(s,'"下局佩戴"','ui.v.immediate and "立即佩戴" or "下局佩戴"')
    s=s:gsub('，下局生效。"', '，"..(ui.v.immediate and "即时生效。" or "下局生效。")')
    return change(s,"function M.open()",[[function M.localRefresh(clear)
    local ui=current
    if not ui or ui.closed then return end
    if clear then
        ui.sheet,ui.filters,ui.selected,ui.confirm,ui.refs,ui.hint=1,{0,0,0,0,0},nil,nil,nil,nil
        ui.preset=ui.activePreset
    end
    ui.badgeVisible=nil
    ui.refresh(true)
end
function M.open()]])
end

patches["meta/panel"]=function(s)
    s=change(s,"战印按伤害来源、目标和套效分别计算，下局生效","战印按伤害来源、目标和套效分别计算")
    s=change(s,"local modes = {",'local modes = {gm="GM 测试", ')
    s=change(s,"local function target(data, summary)",[[local function target(data, summary)
    if data.mode=="gm" then return "GM 测试模式 · 本局不存档" end]])
    s=change(s,"local function select(index)\n        collapse()",[[local function select(index)
        ui.tab=index
        collapse()]])
    s=change(s,"    select(1)\n    local score",[[    ui.showTab=function(index)
        if not body:isShow() then
            combat:open_drawer(ui,ui.close,true)
            highlight(true)
            body:show(true)
        end
        select(index)
    end
    ui.body=body
    select(1)
    local score]])
    return change(s,'    local listener = core.events.on("pve.tick", update)',[[    -- 原面板只在建立时读取一次。同步命令中完整释放旧控件和鼠标绑定，再恢复原页。
    function M.localRefresh(page)
        if ui.closed then return end
        local tab=page or (ui.body:isShow() and ui.tab)
        ui.close()
        class.destroy(ui.root)
        ui.visible,ui.kills=nil,nil
        build(ui,rules.view(id),summary)
        update()
        if tab then ui.showTab(tab) end
    end
    scope:own(function() M.localRefresh=nil end)
    local listener = core.events.on("pve.tick", update)]])
end
return function(read,write)
    for name,patch in pairs(patches) do
        local src=patch((read(name):gsub("\r\n","\n")))
        assert(load(src,name))
        write(name,src)
    end
end
