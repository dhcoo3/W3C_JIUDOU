-- 根目录执行 Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/test_result_panel.lua
-- 只模拟原生弹窗事件。宽度是字宽预算，不能替代 War3 双机与分辨率实测。
local root = "Build/projects/JiuDou/scripts/globals/jiudou/"
local visible, created, listeners = {}, {}, {}
local sender, clicked, paused, fail_id
local function destroy(handle)
    assert(not handle.destroyed, "重复清理")
    handle.destroyed = true
end

local function check_layout(text)
    local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", "\n")
    assert(not plain:find("|", 1, true))
    assert(utf8.len(plain))
    for _, viewport in ipairs({{1024, 768}, {1366, 768}}) do
        -- 宽屏仍受原生 4:3 弹窗宽度约束。按 15 全角、8 行加 3 按钮保守检查。
        local width = math.min(30, math.floor(viewport[1] * 22.5 / viewport[2]))
        local height = 0
        for line in plain:gmatch("[^\n]+") do
            local units = 0
            for _, code in utf8.codes(line) do units = units + (code < 128 and 1 or 2) end
            assert(units <= width, viewport[1] .. "px 行过宽 " .. line)
            height = height + 1
        end
        assert(height <= 8, "结算过高 " .. plain)
    end
end

local j = {
    Player = function(id) return id end,
    PLAYER_SLOT_STATE_PLAYING = 1, MAP_CONTROL_USER = 1,
    GetPlayerController = function(id) return id == 4 and 2 or 1 end,
    GetPlayerSlotState = function(id) return (id == 0 or id == 3 or id == 4 or id == 9) and 1 or 0 end,
    GetTriggerPlayer = function() return sender end,
    GetClickedButton = function() return clicked end,
    PauseGame = function(on) assert(on) paused = on end,
    DialogCreate = function()
        assert(not paused, "暂停后分配弹窗")
        local dialog = {buttons = {}}
        created[#created + 1] = dialog
        return dialog
    end,
    DialogDestroy = destroy,
    DialogSetMessage = function(d, text)
        check_layout(text)
        d.text = text
    end,
    DialogAddButton = function(d, name, key)
        assert(key == 0 and not d.buttons[name])
        check_layout(name)
        local b = {}
        d.buttons[name] = b
        return b
    end,
    DialogAddQuitButton = function(d, score, caption, key)
        assert(not score and caption == "退出游戏" and key == 0)
        d.quit = {}
        return d.quit
    end,
    DialogDisplay = function(id, d, show)
        assert(not d.destroyed and d.quit and d.listener)
        if show then
            if fail_id == id then fail_id = nil error("模拟展示失败") end
            assert(not visible[id], "重复弹窗")
            visible[id] = d
        else
            if visible[id] == d then visible[id] = nil end
        end
    end,
    CreateTrigger = function()
        local t = {}
        listeners[#listeners + 1] = t
        return t
    end,
    TriggerRegisterDialogEvent = function(t, d) d.listener = t end,
    TriggerAddAction = function(t, action) t.action = action end,
    DestroyTrigger = destroy,
}
J = {Common = j}
dofile(root .. "core/00_namespace.lua")
dofile(root .. "core/30_resource.lua")
dofile(root .. "gameplay/meta/achievements.lua")
local panel = dofile(root .. "gameplay/runMode/result_panel.lua")
local function click(id, name)
    local source = visible[id]
    sender, clicked = id, assert(source.buttons[name])
    visible[id] = nil
    source.listener.action()
    assert(visible[id], "翻页后没有可退出的弹窗")
end

local function has(id, text, expected)
    assert((visible[id].text:find(text, 1, true) ~= nil) == (expected ~= false), text .. " / " .. visible[id].text)
end

local function cleanup(scope)
    scope:clear()
    scope:clear()
    assert(not next(visible))
    for _, d in ipairs(created) do assert(d.destroyed) end
    for _, t in ipairs(listeners) do
        assert(t.destroyed)
        if t.action then t.action() end
    end
    assert(not next(visible))
    created, listeners, paused = {}, {}, false
end

local receipt = {
    mode = "test", eligible = true, reason = "合格首通", before = 19, after = 20,
    accountSubmitted = true, accountStatus = "修行已提交", xpGain = 40, levelBefore = 9, levelAfter = 10,
    sealAccepted = true, eventAccepted = true, heroBookStatus = "后羿 熟练度 +10  升至 Lv.10",
    achievementSubmitted = true, achievementAdded = 12, achievementStatus = "成就已提交",
    achievementBefore = 0, achievementAfter = 4095,
    achievementNames = "初破九王、普通登顶、双宝共鸣、借力天灾、困难登顶、五关立足、困难过半、五战告捷、三域在握、全身而退、九域归一、双王尽破",
    progressSubmitted = true, equipmentSubmitted = true, relicSubmitted = true, observation = "参与不足两场，仅记录",
    progressStatus = "进度已提交", equipmentStatus = "装备熟练度 +35 升级35件", relicStatus = "遗物熟练度 +36 升级36件",
}
local me = {
    eventReason = "已击败巡界星君", eventStatus = "已提交", eventCount = 6,
    eventUnlock = "雷霆星徽",
    name = "后羿", level = 99, deaths = 3, occupied = 9, bossCount = 1,
    damage = 124000000, taken = 3000, healing = 1430, kills = 600, elites = 84,
    routeIds = {1, 2, 3, 4, 5, 6, 7, 8, 9}, specialization = "星火", awakened = true,
    cards = {{name = "初阶", level = 1}, {name = "三重", level = 3},
        {name = "最高", level = 10}, {name = "二重", level = 2}},
    equipment = {[1] = {}, [2] = {empty = true}, [6] = {}}, breakthroughs = 6, sacrifices = 7,
    build = {"路线 1→2→3", "祝福 雷霆、寒冰", "专精 星火", "能力 狼影追猎、熔岩烙印",
        "     胜利战旗  羁绊 2组", "遗物 36/36", "突破 6次  祭献 7次"},
    relicCount = 36, bondCount = 12, duplicateRelics = 21, receipt = receipt,
}
local other = {name = "|cffff0000队友|r|n" .. string.rep("长", 24),
    receipt = {eligible = false, mode = "live", reason = "跳关陪练", addedItems = 5, addedBonds = 2}}
local data = {stage = 20, elapsed = 1799.8, kills = 9, outcome = "WIN", reason = "挑战胜利",
    players = {[0] = me, [3] = {left = true}, [4] = {}, [9] = other}}
local scope = JiuDou.core.resource.scope("result")
assert(panel.show(data, scope))
j.PauseGame(true)
assert(#created == 10 and #listeners == 1 and not visible[3] and not visible[4])
for _, dialog in ipairs(created) do
    local n = 0
    for _ in pairs(dialog.buttons) do n = n + 1 end
    assert(dialog.quit and n == 2)
end
has(0, "第20关 通关")
has(0, "29:59")
has(0, "参与 1/9")
has(0, "修行+40")
has(0, "输出 1.2亿")
has(0, "合格首通")
has(0, "参与不足两场，仅记录")
has(0, "1→2→3→4→5→6→7→8→9")
has(9, "…")
has(9, "后羿", false)
local first = visible[0]
sender, clicked = 9, first.buttons["构筑回顾"]
first.listener.action()
assert(visible[0] == first)
click(0, "构筑回顾")
has(0, "已觉醒")
has(0, "装备 2件")
has(0, "最高 10级")
has(0, "初阶", false)
has(0, "胜利战旗")
assert(me.cards[1].name == "初阶", "翻页改变原快照")
sender, clicked = 0, first.buttons["资格与存档"]
first.listener.action()
has(0, "2/5")
click(9, "资格与存档")
has(9, "跳关陪练")
has(9, "预计", false)
click(0, "资格与存档")
has(0, "遗物36")
has(0, "后羿 熟练度 +10  升至 Lv.10")
has(0, "19→20关")
has(0, "装备熟练度 +35")
has(0, "遗物熟练度 +36")
has(0, "修行已提交 经验+40 9→10级")
has(0, "下局读取时核验")
has(0, "成就+12")
click(0, "成就回执")
has(0, "4/5")
has(0, "已提交 12 项")
has(0, "战力 +400")
has(0, "初破九王")
has(0, "九域归一")
click(9, "成就回执")
has(9, "跳关陪练")
has(9, "本局不新增成就")
has(9, "初破九王", false)
click(9, "加赛回执")
has(9, "跳关陪练")
has(9, "雷霆星徽", false)
has(0, "双王尽破")
click(0, "加赛回执")
has(0, "5/5")
has(0, "已击败巡界星君")
has(0, "本期 6/9")
has(0, "图鉴 +1", false)
has(0, "雷霆星徽")
has(0, "双王尽破  本局点亮")
click(0, "成就回执")
click(0, "资格与存档")
fail_id = 0
click(0, "个人战报")
has(0, "3/5")
click(0, "个人战报")
assert(visible[0] == first and #created == 10)
sender, clicked = 0, first.quit
first.listener.action()
assert(visible[0] == first)
cleanup(scope)
assert(not panel.show(data, scope))

for _, outcome in ipairs({"WIPE", "TIMEOUT", "ABORT", "WIN"}) do
    scope = JiuDou.core.resource.scope("result")
    data.outcome = outcome
    data.reason = outcome == "WIN" and "挑战胜利" or "挑战失败"
    if outcome == "WIN" then
        receipt.reason, receipt.progressStatus, receipt.equipmentStatus = "合格重打", "进度保持", "装备熟练度未确认"
        receipt.progressSubmitted, receipt.equipmentSubmitted, receipt.relicSubmitted = nil, false, false
        receipt.relicStatus = "遗物熟练度未确认"
        receipt.accountSubmitted, receipt.accountStatus = false, "修行未确认"
        receipt.achievementSubmitted, receipt.achievementStatus = false, "成就未确认"
        receipt.heroBookStatus = "熟练度提交未确认"
        me.eventStatus = "已提交"
    end
    assert(panel.show(data, scope))
    click(0, "资格与存档")
    has(0, "预计", false)
    has(0, "19→20关", false)
    if outcome == "WIN" then has(0, "修行未确认") has(0, "经验+", false) end
    has(0, outcome == "WIN" and "装备熟练度未确认" or "本局不计入局外进度")
    click(0, "成就回执")
    has(0, outcome == "WIN" and "成就未确认" or "本局不新增成就")
    has(0,"初破九王",false)
    has(0,"+1.50%",false)
    click(0,"加赛回执")
    has(0, outcome == "WIN" and "本期 6/9" or "主线未通关")
    has(0, "图鉴 +1", false)
    has(0, "本局点亮", false)
    cleanup(scope)
end
-- 主线成就已受理，双王追加失败。巡界不显示旧图鉴奖励。
receipt.achievementSubmitted,receipt.achievementStatus,receipt.dualSubmitted=true,"成就已提交",false
receipt.achievementNames,receipt.achievementAdded="初破九王",1
receipt.achievementAfter=1
me.eventStatus="已提交"
scope=JiuDou.core.resource.scope("result")
assert(panel.show(data,scope))
click(0,"资格与存档")
click(0,"成就回执")
has(0,"初破九王")
has(0,"攻击 +20")
has(0,"双王追加未确认")
click(0,"加赛回执")
has(0,"图鉴已满",false)
has(0,"图鉴 +0",false)
has(0,"双王尽破  提交未确认")
cleanup(scope)
receipt.dualSubmitted=nil
receipt.achievementSubmitted, receipt.achievementStatus = nil, "成就无新增"
receipt.xpGain, receipt.levelBefore, receipt.levelAfter = 0, 10, 10
receipt.accountSubmitted, receipt.accountStatus = true, "修行已提交"
scope = JiuDou.core.resource.scope("result")
assert(panel.show(data, scope))
has(0, "修行满级")
click(0, "资格与存档")
has(0, "满级 通关+1")
has(0, "下局读取时核验")
click(0,"成就回执")
has(0,"成就无新增")
has(0,"初破九王",false)
cleanup(scope)
me.receipt = {eligible = true, mode = "live", reason = "合格重打", before = 20,
    progressStatus = "正式档只读"}
scope = JiuDou.core.resource.scope("result")
assert(panel.show(data, scope))
click(0, "资格与存档")
has(0, "正式档只读")
has(0, "原进度 20关")
has(0, "预计", false)
click(0, "成就回执")
click(0, "加赛回执")
has(0, "本局不提交加赛奖励")
has(0, "雷霆星徽", false)
cleanup(scope)

me.receipt, other.receipt = {eligible = false, mode = "offline", reason = "离线练习"}, nil
scope = JiuDou.core.resource.scope("result")
assert(panel.show(data, scope))
click(0, "资格与存档")
click(9, "资格与存档")
has(0, "离线")
has(9, "无结算记录")
cleanup(scope)

scope = JiuDou.core.resource.scope("result")
assert(not panel.show({outcome = "ABORT", players = {}}, scope))
local fn = j.GetClickedButton
j.GetClickedButton = nil
assert(not panel.show(data, scope) and #created == 0)
j.GetClickedButton = fn
fail_id = 9
assert(not panel.show(data, scope))
assert(not next(visible) and #scope.resources == 0)
cleanup(scope)
print("PASS result_panel - paging, receipts, layout budgets 4:3 / 16:9, rollback, cleanup")
