-- 在 Visual 离线专用副本中展示模拟开局档。拒绝修改正常候选地图。
local file=...
assert(file:match("^%.codex_tmp/opening%-tests/VisualMeta%w+%.w3x$"))
package.path="Build/vendor/w3x2lni/script/?.lua;"..package.path
package.cpath="Build/vendor/w3x2lni/bin/?.dll;"..package.cpath
local f=assert(io.open("Build/vendor/w3x2lni/script/ffi/stormlib.lua","rb"))
local mpq=assert(load((f:read("a"):gsub("stormlib%.SFileCompactArchive%(self.handle, nil, false%)",""))))()
f:close()
local a=assert(mpq.open({string=function() return file end},false))
local qa=assert(a:load_file("qa.lua"))
assert(qa:find("archive.settle=function() end",1,true) and qa:find("VISUAL ",1,true))
local function patch(key,s,needle,rep)
    local lo,hi=s:find(needle,1,true)
    assert(lo and not s:find(needle,hi+1,true),needle)
    local next=s:sub(1,lo-1)..rep..s:sub(hi+1)
    assert(load(next,key))
    assert(a:save_file(key,next))
end
local gp="projects\\JiuDou\\scripts\\globals\\jiudou\\gameplay\\"
local m=gp.."meta\\panel.lua"
patch(m,(assert(a:load_file(m)):gsub("\r\n","\n")),"    select(1)\n    local score",[[    function M.sample(i,at)
        assert(root:isShow(),"archive hidden")
        if i==-1 then
            event.asyncTrigger(toggle,at==2 and eventKind.uiEnter or eventKind.uiLeave,{triggerPlayer=PlayerLocal()})
            return
        end
        if i==0 or not body:isShow() then
            event.asyncTrigger(toggle,eventKind.uiLeftClick,{triggerPlayer=PlayerLocal()})
        end
        if i==0 then return end
        select(i)
        if i==2 and at~=7 then ui.selectHero(at==10 and 1 or 3) end
        if i==3 then
            ui.book.show(at>=21 and "relic" or "equipment",at==19 and 3 or at==23 and 2 or at==25 and 3 or 1)
            if at==17 then ui.book.select(1)
            elseif at==19 then ui.book.select(11)
            elseif at==23 then ui.book.select(4)
            elseif at==25 then ui.book.select(12) end
        end
        if i==5 and at>=31 then
            ui.ach.show(at==31 and 1 or 2)
            ui.ach.select(at==31 and 7 or 12)
        end
    end
    select(1)
    local score]])
local s=gp.."seal\\panel.lua"
patch(s,assert(a:load_file(s)),"function M.open()",[[function M.sample(i)
    assert(current and current.visible,"seal hidden")
    if i==6 then
        show(current,i)
        current.refresh(true)
    else
        event.asyncTrigger(i==5 and current.festival or current.toggle,eventKind.uiLeftClick,{triggerPlayer=PlayerLocal()})
    end
end
function M.open()]])
patch("qa.lua",qa,"local function show(now)",[[
-- 不连接平台、不授予写权限，仅供本地沙盒观察。
local adapter=JiuDou.platform.kk_adapter
local codec=JiuDou.platform.archive_codec
local run=codec.run_id(1699999999,12,"qa")
local stamp=codec.hero_stamp(run)
local function xp(kind)
    local record={xp={},stamp=stamp}
    for i=1,#api.meta.items[kind] do
        record.xp[i]=({25,0,1,100,0,8})[(i-1)%6+1]
    end
    return assert(codec.encode_items(kind,record))
end
local mock={
    JT1PVE="5",JT1EQP=xp("equipment"),JT1RXP=xp("relic"),
    JT1ACC=assert(codec.encode_account({xp=600,wins=10,lastRun=run})),
    JT1HERO=assert(codec.encode_hero(1,{330,200,1000,0,stamp=stamp})),
    JT1ACH=assert(codec.encode_achievements(2047)),
    JT1EVT=assert(codec.encode_event({period=api.event.rules.current(1700000000).period,
        count=9,hero=2,points=1,stamp=stamp})),
}
adapter.write=function() error("unexpected archive write") end
adapter.request=function(kind,op,player,key)
    if op==55 or op==74 then return true end
    if op==5 then return mock[key] or "" end
    if op==6 then return 0 end
    if op==11 then return 1700000000 end
end
JiuDou.platform.kk.init=function() end
local pendingTab
local function show(now)
    if now==1 or now==2 then
        assert(api.evolution.main.pending(0),"missing initial choice")
        api.meta.panel.sample(0,now)
        JDTestLog("META_TOGGLE t="..now)
    end
    if now==2 or now==3 then api.meta.panel.sample(-1,now) end
    if now==3 then JiuDou.platform.sync.send_sync_data("JD_Evo",token.."|1") end
    local tab=({[4]=1,[7]=2,[10]=2,[13]=2,[15]=3,[17]=3,[19]=3,[21]=3,[23]=3,[25]=3,
        [27]=4,[29]=5,[31]=5,[33]=5,[34]=6,[35]=7,[37]=8})[now]
    if tab then
        assert(not pendingTab,"previous page still blocked")
        pendingTab={tab,now}
    end
    local rogue=api.rogue.state.get_by_player_id(0)
    if rogue and rogue.currentOffer then
        api.rogue.main.debug_timeout(0)
    elseif pendingTab and not api.evolution.main.pending(0) then
        local at=pendingTab[2]
        tab,pendingTab=pendingTab[1],nil
        if tab<=5 then api.meta.panel.sample(tab,at)
        else api.seal.panel.sample(({1,5,6})[tab-5]) end
        JDTestLog("META_PAGE "..tab.." t="..at)
    end
]])
a:close()
print("PASS isolated metadata fixture and UI probe")
