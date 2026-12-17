--- 原生个人结算。只读终局快照，各页均保留 War3 的个人退出按钮。
local jass = J.Common
local module = {}
local tabs = {"个人战报", "构筑回顾", "资格与存档", "成就回执", "加赛回执"}
-- 从「资格与存档」依次查看成就和加赛，每页保留两个翻页键和退出键。
local links = {{2,3},{1,3},{1,4},{5,3},{1,4}}
local required = {
    "Player", "GetPlayerSlotState", "GetPlayerController", "GetTriggerPlayer", "GetClickedButton",
    "DialogCreate", "DialogDestroy", "DialogSetMessage", "DialogAddButton", "DialogAddQuitButton",
    "DialogDisplay", "CreateTrigger", "DestroyTrigger", "TriggerRegisterDialogEvent", "TriggerAddAction",
}

-- 4:3 与宽屏共用同一份内容，预留三枚按钮。先裁正文，再包颜色，避免截断控制码。
local function fit(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " "):gsub("[|%c]", " ")
    local width, cut = 0, 0
    for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        width = width + (#char == 1 and 1 or 2)
        if width > 30 then return text:sub(1, cut) .. "…" end
        if width <= 28 then cut = cut + #char end
    end
    return text
end

local function page(index, lines)
    lines[1] = lines[1] .. "  " .. index .. "/" .. #tabs
    for i, line in ipairs(lines) do lines[i] = fit(line) end
    lines[1] = "|cffffd271" .. lines[1] .. "|r"
    return table.concat(lines, "|n")
end

local function amount(value)
    value = math.floor(value or 0)
    if value >= 100000000 then return string.format("%.1f亿", value / 100000000) end
    if value >= 10000 then return string.format("%.1f万", value / 10000) end
    return tostring(value)
end

local function report(data, row)
    local seconds = math.floor(data.elapsed or 0)
    local stage = data.stage and "第" .. data.stage .. "关 " or ""
    local result = data.outcome == "WIN" and "通关" or "未通关"
    local lines = {
        stage .. result .. "  " .. tabs[1],
        string.format("%02d:%02d  天灾 %d/9  参与 %d/9", math.floor(seconds / 60), seconds % 60,
            data.kills or 0, row.bossCount or 0),
        string.format("%s  %d级  阵亡 %d次", row.name or "未选将", row.level or 0, row.deaths or 0),
        "击杀 " .. amount(row.kills) .. "  精英 " .. amount(row.elites),
        "输出 " .. amount(row.damage) .. "  承伤 " .. amount(row.taken),
        "治疗 " .. amount(row.healing) .. "  占领 " .. (row.occupied or 0) .. "/9",
    }
    if row.sealLoot then
        lines[#lines+1] = "战印 " .. row.sealLoot .. "  " .. (row.sealStatus or "待核实")
    elseif row.sealReason then
        lines[#lines+1] = "战印 " .. row.sealReason
    elseif row.routeIds and #row.routeIds > 0 then
        lines[#lines+1] = "路线 " .. table.concat(row.routeIds, "→")
    end
    local r = data.outcome == "WIN" and row.receipt
    if r and r.accountSubmitted then
        -- 保留首屏参与说明。实际增量和等级在资格页显示。
        lines[4] = lines[4] .. (r.xpGain > 0 and ("  修行+" .. r.xpGain) or "  修行满级")
    end
    if r and r.eligible and r.mode=="test" and r.achievementSubmitted and (r.achievementAdded or 0)>0 then
        lines[6] = lines[6] .. "  成就+" .. r.achievementAdded
    end
    local note = r and r.reason or data.reason or result
    if r and r.observation then note = note .. "  " .. r.observation end
    lines[#lines + 1] = note
    return page(1, lines)
end

local function build(row)
    local gear = 0
    for _, item in pairs(row.equipment or {}) do if not item.empty then gear = gear + 1 end end
    local cards = {}
    for i, card in ipairs(row.cards or {}) do
        cards[i] = {name = (card.rare and "★" or "") .. (card.name or ("#" .. card.id)),
            level = card.level or 1, rare = card.rare == true, order = i}
    end
    table.sort(cards, function(a, b)
        if a.rare ~= b.rare then return a.rare end
        if a.level == b.level then return a.order < b.order end
        return a.level > b.level
    end)
    local top = {}
    for i = 1, math.min(3, #cards) do top[i] = cards[i].name .. " " .. cards[i].level .. "级" end
    local lines = {
        tabs[2],
        ((row.specialization or "") ~= "" and row.specialization or "未选专精")
            .. (row.awakened and "  已觉醒" or "  未觉醒"),
        "装备 " .. gear .. "件  突破 " .. (row.breakthroughs or 0) .. "  祭献 " .. (row.sacrifices or 0),
        "卡牌 " .. #cards .. "张" .. (#top > 0 and ("  " .. top[1]) or ""),
    }
    if #top >= 2 then lines[#lines + 1] = table.concat(top, "  ", 2) end
    -- 复用快照中已解析为中文名的两枚祝福与最多三种天灾能力。
    for _, detail in ipairs(row.build or {}) do
        if detail:match("^祝福 ") or detail:match("^能力 ") or detail:match("^    ") then
            lines[#lines + 1] = detail
        end
    end
    return page(2, lines)
end

local modes = {test = "自测", live = "正式", offline = "离线", error = "异常"}
local function receipt(data, row)
    local r = row.receipt or {}
    local qualified = data.outcome == "WIN" and r.eligible and not row.left
    local lines = {
        tabs[3],
        "本局遗物 " .. (row.relicCount or 0) .. "  羁绊 " .. (row.bondCount or 0),
        "拾取 " .. (row.pickups or 0) .. "次  重复 " .. (row.duplicateRelics or 0) .. "次",
        (modes[r.mode] or "未启用") .. "  " .. (data.outcome ~= "WIN" and "主线未通关" or r.reason or "无结算记录"),
    }
    if qualified and r.mode=="test" then
        lines[1] = tabs[3] .. "  " .. (modes[r.mode] or "")
        lines[2] = "遗物" .. (row.relicCount or 0) .. " 羁绊" .. (row.bondCount or 0)
            .. " 拾取" .. (row.pickups or 0) .. " 重复" .. (row.duplicateRelics or 0)
        lines[3], lines[4] = nil, nil
    end
    if not qualified then
        lines[#lines + 1] = "本局不计入局外进度"
    else
        local progress = r.progressStatus or "进度未提交"
        local sent = r.mode == "test" and r.progressSubmitted
        local recorded = r.equipmentSubmitted or r.relicSubmitted
        if sent and r.before and r.after then
            progress = progress .. "  " .. r.before .. "→" .. r.after .. "关"
        elseif r.before ~= nil then
            progress = progress .. "  原进度 " .. r.before .. "关"
        end
        lines[#lines + 1] = progress
        if r.accountStatus then
            if r.accountSubmitted then
                local lv = r.levelBefore == r.levelAfter and (r.levelAfter .. "级")
                    or (r.levelBefore .. "→" .. r.levelAfter .. "级")
                local change = r.xpGain == 0 and "满级 通关+1" or ("经验+" .. r.xpGain)
                lines[#lines + 1] = "修行已提交 " .. change .. " " .. lv
            else
                lines[#lines + 1] = r.accountStatus
            end
        end
        if r.equipmentStatus then lines[#lines+1] = r.equipmentStatus end
        if r.relicStatus then lines[#lines+1] = r.relicStatus end
        if r.heroBookStatus then
            lines[#lines+1] = r.heroBookStatus
        end
        if sent or recorded or r.accountSubmitted or r.heroBookSubmitted then lines[#lines + 1] = "预计变更，下局读取时核验" end
    end
    if qualified and r.mode=="test" and r.achievementStatus then
        lines[1]=lines[1] .. "  " .. (r.achievementSubmitted and ("成就+" .. (r.achievementAdded or 0))
            or r.achievementSubmitted==false and "待核实" or "")
    end
    return page(3, lines)
end

local function achievements(data,row)
    local r=row.receipt or {}
    local lines={tabs[4]}
    if data.outcome~="WIN" or not r.eligible or row.left then
        lines[2]=data.outcome~="WIN" and "主线未通关" or r.reason or "无结算记录"
        lines[3]="本局不新增成就"
    elseif r.mode~="test" then
        lines[2]="本局不提交成就"
    elseif not r.achievementSubmitted then
        lines[2]=r.achievementStatus or "成就未提交"
        if r.achievementSubmitted==false then lines[3]="提交结果请在下局核实" end
    else
        lines[2]="已提交 " .. (r.achievementAdded or 0) .. " 项，下局读回生效"
        local names={}
        for name in ((r.achievementNames or "") .. "、"):gmatch("(.-)、") do
            if name~="" then names[#names+1]=name end
        end
        local rules=JiuDou.gameplay.meta.achievements
        local details,power={},0
        for i,def in ipairs(rules.list) do
            if rules.has(r.achievementAfter,i) and not rules.has(r.achievementBefore,i) then
                power=power+def.power
                details[#details+1]=def.name.."  "..rules.format(def.stat,def.value)
            end
        end
        -- 为双王追加失败保留一行。多项同时达成时列全名称，单项属性可在成就页查看。
        if #details==#names and #names<=5 then
            for _,line in ipairs(details) do lines[#lines+1]=line end
        else
            lines[#lines+1]="战力 +"..power.."  详见存档成就页"
            for first=1,math.min(12,#names),3 do
                lines[#lines+1]=table.concat(names,"、",first,math.min(first+2,#names))
            end
        end
    end
    if r.dualSubmitted==false then lines[#lines+1]="双王追加未确认，下局核实" end
    return page(4,lines)
end

-- 两份个人奖励都受理才能计入双王。掉落预览、队友击杀均不能替代本人回执。
local function challenges(data,row)
    local r=row.receipt or {}
    local lines={tabs[5]}
    if data.outcome~="WIN" or not r.eligible or row.left or r.mode~="test" then
        lines[2]=data.outcome~="WIN" and "主线未通关" or r.reason or "无结算记录"
        lines[3]="本局不提交加赛奖励"
        return page(5,lines)
    end
    lines[2]="战印  "..(row.sealLoot or row.sealReason or "未参战")
    lines[3]="战印档  "..(row.sealStatus or (r.sealAccepted and "已提交" or "无新增回执"))
    lines[4]="巡界  "..(row.eventReason or "未参战")
    lines[5]="活动档  "..(row.eventStatus or "无新增回执")
    local count=row.eventCount and ("本期 "..row.eventCount.."/9") or "本期 —"
    if r.eventAccepted then
        lines[6]=count
        lines[7]=row.eventUnlock and ("新获 "..row.eventUnlock.."  下局展示") or "本局无新增外观"
    else
        lines[6]=count
        lines[7]="未确认新增活动奖励"
    end
    local both=r.sealAccepted and r.eventAccepted
    local unlocked=r.achievementSubmitted and (r.achievementNames or ""):find("双王尽破",1,true)
    lines[8]=r.dualSubmitted==false and "双王尽破  提交未确认" or both and (unlocked and "双王尽破  本局点亮" or "双王达标  详见成就回执")
        or "双王尽破  本局未达标"
    return page(5,lines)
end

local function handle(value)
    assert(value and value ~= 0, "结算句柄不可用")
    return value
end

local function create(data, scope)
    local views, routes = {}, {}
    -- 不按本地玩家分支。所有客户端以固定顺序分配相同数量的句柄。
    for id = 0, 11 do
        local player = jass.Player(id)
        local row = data.players[id] or {}
        if not row.left and jass.GetPlayerSlotState(player) == jass.PLAYER_SLOT_STATE_PLAYING
            and jass.GetPlayerController(player) == jass.MAP_CONTROL_USER then
            local view = {player = player, dialogs = {}, current = 1}
            views[#views + 1] = view
            for index, text in ipairs({report(data, row), build(row), receipt(data, row), achievements(data,row), challenges(data,row)}) do
                local dialog = scope:add(handle(jass.DialogCreate()), jass.DialogDestroy)
                view.dialogs[index] = dialog
                jass.DialogSetMessage(dialog, text)
                for _,target in ipairs(links[index]) do
                    local button = handle(jass.DialogAddButton(dialog, tabs[target], 0))
                    routes[button] = {view = view, source = index, target = target}
                end
                handle(jass.DialogAddQuitButton(dialog, false, "退出游戏", 0))
            end
        end
    end
    if #views == 0 then return false end
    local trigger = JiuDou.core.resource.trigger(scope, handle(jass.CreateTrigger()))
    for _, view in ipairs(views) do
        for _, dialog in ipairs(view.dialogs) do jass.TriggerRegisterDialogEvent(trigger, dialog) end
    end
    jass.TriggerAddAction(trigger, function()
        if scope:is_closed() then return end
        local route = routes[jass.GetClickedButton()]
        if not route then return end
        local view = route.view
        if jass.GetTriggerPlayer() ~= view.player or view.current ~= route.source then return end
        -- 原生点击已收起来源页。PauseGame 后直接翻页，不等待逻辑帧或计时器。
        local ok = pcall(jass.DialogDisplay, view.player, view.dialogs[route.target], true)
        if ok then
            view.current = route.target
        else
            pcall(jass.DialogDisplay, view.player, view.dialogs[route.source], true)
        end
    end)
    for _, view in ipairs(views) do
        scope:own(function() jass.DialogDisplay(view.player, view.dialogs[view.current], false) end)
        jass.DialogDisplay(view.player, view.dialogs[1], true)
    end
    return true
end

--- 失败时撤回已显示的页，交回单页退出弹窗。
---@param data PveMatchSummary
---@param parent table
---@return boolean
function module.show(data, parent)
    if not parent or parent:is_closed() or not data.players or not next(data.players) then return false end
    for _, name in ipairs(required) do if type(jass[name]) ~= "function" then return false end end
    local scope = parent:child("result.panel")
    local ok, displayed = pcall(create, data, scope)
    if ok and displayed then return true end
    scope:clear()
    parent:detach(scope)
    if not ok then print("个人结算分页不可用 " .. tostring(displayed)) end
    return false
end

JiuDou.publish("gameplay.runMode.result_panel", module)
return module
