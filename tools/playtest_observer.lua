-- 只在独立盲测/联机观察副本内加载。仅记录约定的游戏事件，不记录聊天、姓名和键鼠。
local j, core, api = J.Common, JiuDou.core, JiuDou.gameplay
local study, hero, closed, now = {}, nil, false, 0
JDStudy = study
local filename, errorReported
local function append(line)
    if not filename then
        for i=1,999 do
            local path=string.format("Logs\\JD-%s-%03d.log",mode,i)
            local existing=io.open(path,"rb")
            if not existing then filename=path break end
            existing:close()
        end
    end
    local file=filename and io.open(filename,"ab")
    if not file then error("log unavailable") end
    local ok=file:write(line,"\n")
    file:close()
    assert(ok,"log write")
end
-- 不让本地文件权限或空间故障中断同步游戏。
local function write(line)
    if closed or errorReported then return end
    if not pcall(append,line) then
        errorReported=true
        j.DisplayTimedTextToPlayer(j.GetLocalPlayer(),0,0,8,"无法写入测试记录，请检查游戏 Logs 目录。")
    end
end
function study.record(kind,...)
    if not hero or closed then return end
    write(string.format("EVENT %.2f %s %s",now,kind,table.concat({...}," ")))
end
function study.stop(reason)
    if not closed and hero then
        write(string.format("BLIND END %.2f %s",now,reason))
        closed=true
    end
end
function study.snap(kind)
    if not study.snapshot then return end
    local ok,text=pcall(study.snapshot)
    write(ok and ("COOP SNAP "..kind.." "..text) or "SNAPSHOT FAILED")
end
if mode=="coop" then
    local original=print
    function print(first,...)
        if type(first)=="string" and (first:find("^选将启动：参与玩家=") or first:find("^游戏模式已确定：")
            or first:find("^PVE 刷怪状态摘要：") or first:find("^PVE 对照 ") or first:find("^PVE 结算 ")
            or first:find("^JD_ARCHIVE ") or first:find("^JD_BALANCE ")
            or first:find("%[ERROR%]") or first:find("stack traceback:")) then write(first) end
        return original(first,...)
    end
    local awakened,results={},{}
    core.events.on("game.running",function(data)
        results=data.hero_results
        local ok,line=pcall(function()
            local f=assert(io.open("Logs\\JD-Coop.txt","rb"))
            local data=f:read("*l")
            f:close()
            return data
        end)
        local run,hash
        if ok and line then run,hash=line:match("^([%w._%-]+) (%x+)%s*$") end
        if run and #run<=64 and #hash==64 then
            write("COOP BEGIN v=1 run="..run.." map="..hash.." local="..j.GetPlayerId(j.GetLocalPlayer()))
        else
            write("COOP INVALID missing JD-Coop.txt")
        end
    end)
    core.events.on("pve.tick",function()
        for _,r in ipairs(results) do
            if not awakened[r.playerId] and api.evolution.main.awakened(r.unit) then
                awakened[r.playerId]=true
                study.snap("awake="..r.playerId)
            end
        end
    end,-51)
    return
end
core.events.on("game.running",function(data)
    local result=data.hero_results[1]
    if #data.hero_results~=1 or data.selection.category~="PVE" or data.selection.modeId~=1
        or data.selection.level~=1 or result.hero.rawcode~="H0N0" then
        write("BLIND INVALID expected solo PVE 1 H0N0")
        closed=true
        return
    end
    hero=result.unit
    write(string.format("BLIND BEGIN v=1 seed=%d block=%d x=%d y=%d",data.monster_seed,
        result.blockId,result.positionX,result.positionY))
    study.record("MAP",api.domain.main.summary())
end)
core.events.on("hero.revived",function() study.record("REVIVE") end)
core.events.on("pve.boss_spawn",function(data) study.record("BOSS",data.id) end)
core.events.on("boss.killed",function(data) study.record("KILL",data.bossId) end)
local firstElite=false
core.events.on("pve.monster_death",function(m)
    if hero and not firstElite and m.kind=="elite" and m.playerId~=nil then
        firstElite=true
        study.record("ELITE",m.blockId)
    end
end)
core.events.on("pve.tick",function(clock)
    now=clock.elapsed
    if not hero or closed or (clock.tick%60~=0 and clock.tick~=4) then return end
    local items,gear={},api.equipment.instance
    for slot=0,5 do
        local item=gear.get_item_in_slot(hero,slot)
        local record=item and gear.get_by_item(item)
        items[slot+1]=record and record.uid or 0
    end
    study.record("STATE",j.GetHeroLevel(hero),math.floor(j.GetWidgetLife(hero)),
        math.floor(j.GetUnitX(hero)),math.floor(j.GetUnitY(hero)),table.concat(items,"/"))
    if now>=360 then study.stop("six_minutes") end
end,-51)
