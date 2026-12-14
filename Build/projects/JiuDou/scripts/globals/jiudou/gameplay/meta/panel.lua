--- 个人存档。固定创建控件，仅本地切页，所有数字来自开局档案和主线进度。
local j = J.Common
local core, api = JiuDou.core, JiuDou.gameplay
local M = {}
local rules = JiuDou.module("gameplay.meta.cultivation")
local kit = "jiudou_combat:archive_"
local idle, active = "UI\\JiuDou\\row.blp", "UI\\JiuDou\\row-on.blp"
local chip, lit = "UI\\JiuDou\\chip.blp", "UI\\JiuDou\\active.blp"
local gold, cyan, muted, warn = "|cfff6d48b", "|cff83e4e7", "|cffb3c8c1", "|cffffad72"
local tabs = {"修行", "英雄", "图鉴", "战印", "成就"}
local modes = {test = "KK 自测", live = "KK 正式", offline = "离线练习", error = "读档异常"}
local function bonus(bp)
    return string.format("+%.2f%%", bp / 100)
end

local function target(data, summary)
    if data.mode == "offline" then return "练习对局不写入存档" end
    if data.mode == "live" then return "正式服仅查看，暂不提交局外进度" end
    if not data.cleared then return "关卡读档异常，本局不存档" end
    if summary.stage > data.cleared + 1 then return "跳关陪练，本局不存档" end
    if not data.available then return "修行读档异常，保护原有修行记录" end
    if not data.canSaveAccount then return "本局不提交修行" end
    if data.level >= data.maxLevel then return "修行已满级，合格通关仍累计胜场" end
    local award = rules.xp_for_wins(data.wins + 1) - data.xp
    return "合格通关可得 " .. award .. " 修行经验，下局生效"
end

local function label(parent, key, x, y, width, font, align)
    return UIText(kit .. key, parent):size(width, 0.019):fontSize(font or 9)
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, x, -y)
        :textAlign(align or TEXT_ALIGN_CENTER)
end

local function button(parent, key, callback)
    local b = UIButton(kit .. key, parent, {_hasBorder = false, _hasMark = false})
    b:onEvent(eventKind.uiLeftClick, callback)
    return b
end

local function strip(parent, key, y)
    return UIBackdrop(kit .. key, parent):texture(idle):size(0.320, 0.023)
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0.010, -y)
end

local function account(parent, d)
    local maxed = d.level >= d.maxLevel
    label(parent, "level", 0.015, 0.062, 0.132, 12, TEXT_ALIGN_LEFT)
        :text(d.available and gold .. "账号修行  " .. d.level .. " 级|r" or muted .. "账号修行|r")
    label(parent, "xp", 0.153, 0.062, 0.171, 10, TEXT_ALIGN_RIGHT)
        :text(d.available and (maxed and gold .. "已满级|r" or cyan .. "经验  " .. d.progress .. " / " .. rules.PER_LEVEL .. "|r")
            or warn .. "修行档不可用|r")
    local bar = UIBackdrop(kit .. "bar", parent):texture(idle):size(0.310, 0.011)
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0.015, -0.085)
    local ratio = d.available and (maxed and 1 or d.progress / rules.PER_LEVEL) or 0
    UIBackdrop(kit .. "fill", bar):texture(lit):size(math.max(0.001, 0.306 * ratio), 0.008)
        :relation(UI_ALIGN_LEFT_TOP, bar, UI_ALIGN_LEFT_TOP, 0.002, -0.0015):show(ratio > 0)
    label(parent, "wins", 0.015, 0.099, 0.160, 9, TEXT_ALIGN_LEFT)
        :text(muted .. "合格通关  " .. (d.available and d.wins or "—") .. " 次|r")
    label(parent, "next", 0.175, 0.099, 0.150, 9, TEXT_ALIGN_RIGHT)
        :text(muted .. (not d.available and "—" or maxed and "累计经验 " .. d.xp or "升级还差 " .. d.need .. " 经验") .. "|r")
    strip(parent, "header", 0.118):size(0.320, 0.017)
    local rows = {
        {"属性来源", "直伤", "生命上限"},
        {"账号修行", d.available and bonus(d.damageBp) or "—", d.available and bonus(d.lifeBp) or "—"},
        {"遗物图鉴", d.bookAvailable and bonus(d.relicDamageBp) or "—", d.bookAvailable and bonus(d.relicLifeBp) or "—"},
        {"英雄图鉴", d.heroes and d.heroes.points and bonus(d.heroDamageBp) or "—",
            d.heroes and d.heroes.points and bonus(d.heroLifeBp) or "—"},
        {"账号成就", d.achievements and bonus(d.achievementDamageBp) or "—",
            d.achievements and bonus(d.achievementLifeBp) or "—"},
        {"共享合计", bonus(d.totalDamageBp), bonus(d.totalLifeBp)},
    }
    for r, values in ipairs(rows) do
        for col, text in ipairs(values) do
            local tint = r == 1 and gold or r == #rows and cyan or muted
            label(parent, "value" .. r .. col, 0.014 + (col - 1) * 0.104, 0.118 + (r - 1) * 0.016, 0.104)
                :size(0.104, 0.016)
                :text(tint .. text .. "|r")
        end
    end
    label(parent, "rule", 0.010, 0.215, 0.320)
        :text(muted .. "每级直伤 " .. bonus(rules.DAMAGE_BP) .. "，生命 " .. bonus(rules.LIFE_BP) .. "    " .. d.maxLevel .. " 级封顶|r")
end

local function thresholds(count, levels)
    local out = {}
    for _, n in ipairs(levels) do
        out[#out + 1] = (count >= n and cyan or muted) .. n .. "|r"
    end
    return table.concat(out, "     ")
end

local function catalog(parent, d)
    local ok = d.bookAvailable
    label(parent, "collection", 0.012, 0.065, 0.316, 11)
        :text(ok and gold .. "遗物收藏分  " .. d.collectionScore .. " / 1060|r" or warn .. "本局未读取遗物图鉴|r")
    label(parent, "scoreRule", 0.012, 0.087, 0.316)
        :text(muted .. "每件 10 分，每组 25 分。收藏分不计入战力|r")
    local function line(key, y, title, count, levels, stat, bp)
        local band = strip(parent, key, y)
        label(band, key .. "Count", 0.008, 0.002, 0.135, 10, TEXT_ALIGN_LEFT)
            :text(gold .. title .. "   " .. (ok and count or "—") .. " / " .. levels[#levels] .. "|r")
        label(band, key .. "Stat", 0.144, 0.002, 0.168, 10, TEXT_ALIGN_RIGHT)
            :text(cyan .. stat .. "  " .. (ok and bonus(bp) or "—") .. "|r")
        label(parent, key .. "Goals", 0.012, y + 0.025, 0.316)
            :text(muted .. "每档 " .. bonus(rules.STEP_BP) .. "       |r" .. thresholds(ok and count or 0, levels))
    end
    line("items", 0.111, "遗物", d.itemCount, rules.ITEM_STEPS, "生命上限", d.relicLifeBp)
    line("bonds", 0.161, "组合", d.bondCount, rules.BOND_STEPS, "直伤", d.relicDamageBp)
    label(parent, "bondRule", 0.010, 0.213, 0.320)
        :text(muted .. "组合须在同一局激活。点击左侧遗物查看掉落|r")
end

local function hero_page(parent, d)
    local ruleset, heroes = api.meta.heroes, d.heroes or {}
    local buttons, rows, builds = {}, {}, {}
    local title = label(parent, "heroTitle", 0.010, 0.085, 0.320, 10)
    local effect = label(parent, "heroEffect", 0.010, 0.103, 0.320)
    for b = 1, 2 do
        local y = 0.124 + (b-1)*0.044
        local band = strip(parent, "heroBand" .. b, y)
        rows[b] = label(band, "heroRecord" .. b, 0.004, 0.002, 0.312, 9)
        builds[b] = label(parent, "heroBuild" .. b, 0.010, y+0.022, 0.320, 9)
    end
    label(parent, "heroRule", 0.010, 0.213, 0.320)
        :text(muted .. "合格通关 +1 点，1 / 3 / 5 点升星，所有英雄共享|r")

    local function select_hero(i)
        local hero, record = ruleset.list[i], heroes[i]
        for k, btn in ipairs(buttons) do
            btn:texture(k == i and active or idle)
                :text((k == i and gold or muted) .. ruleset.list[k].name .. "|r")
        end
        local points = heroes.points and heroes.points[i]
        local badge = record and record[1].wins > 0 and record[2].wins > 0
        local star = points and ("图鉴 " .. points .. "/5    " .. ruleset.stars(points) .. " 星") or "图鉴未读取"
        title:text(gold .. hero.name .. "   " .. star .. (badge and "   双专精" or "") .. "|r")
        if points then
            local damage, life = ruleset.bonus({points})
            effect:text(cyan .. "该英雄贡献    直伤 " .. bonus(damage) .. "    生命 " .. bonus(life) .. "|r")
        else
            effect:text(muted .. "本局未应用英雄图鉴加成|r")
        end
        for b = 1, 2 do
            local row = record and record[b]
            local name = api.rogue.talents.path(hero.code,b)[1]
            local stats = row and "暂无通关" or "战绩未读取"
            local build = row and "首通后展示最快构筑" or "—"
            if row and row.wins > 0 then
                stats = string.format("%d胜  最高%d关  最快%02d:%02d.%02d  最少阵亡%d次",
                    row.wins, row.stage, math.floor(row.ticks/240), math.floor(row.ticks/4)%60,
                    row.ticks%4*25, row.deaths)
                build = ruleset.build_text(hero.code,b,row)
            end
            rows[b]:text(gold .. name .. "|r  " .. cyan .. stats .. "|r")
            builds[b]:text(muted .. build .. "|r")
        end
    end
    local current = api.rogue.state.get_by_player_id(j.GetPlayerId(j.GetLocalPlayer()))
    local selected = 1
    for i = 1, #ruleset.list do
        if current and current.heroRawcode == ruleset.list[i].code then selected = i end
        buttons[i] = button(parent, "hero" .. i, function() select_hero(i) end)
            :size(0.077, 0.022):fontSize(10)
            :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0.011+(i-1)*0.080, -0.061)
    end
    select_hero(selected)
end

local function seals(parent)
    label(parent, "sealTitle", 0.010, 0.075, 0.320, 12):text(gold .. "铸印尊者 · 个人战利品|r")
    label(parent, "sealReward", 0.010, 0.104, 0.320):text(cyan .. "主线通关后可挑战，合格击杀掉落两枚战印和印砂|r")
    label(parent, "sealInfo", 0.010, 0.126, 0.320):text(muted .. "模板共用星级，槽位共用强化，专精分别保存配装|r")
    button(parent, "sealOpen", function()
        local panel = api.seal and api.seal.panel
        if panel then panel.open() end
    end):size(0.165, 0.029):texture(active):fontSize(10):text("查看战印与挑战奖励")
        :relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, 0.087, -0.159)
    label(parent, "sealRule", 0.010, 0.197, 0.320):text(muted .. "战印按伤害来源、目标和套效分别计算，下局生效|r")
end

-- 两类成就共用六行。切页和本局进度只改本机文字，不在本地分支创建控件。
local function achievements(parent, d, summary)
    local book, mask = api.meta.achievements, d.achievements
    local id = j.GetPlayerId(j.GetLocalPlayer())
    local chosen, buttons, rows = 1, {}, {}
    local totals = {d.achievementDamageBp, d.achievementLifeBp}
    local function refresh()
        if not parent:isShow() then return end
        for n, cells in ipairs(rows) do
            local i = (chosen-1)*6+n
            local state
            if mask and book.has(mask,i) then
                state = cyan .. "已点亮"
            elseif not mask then
                state = warn .. "未读取"
            else
                local progress = book.progress(id,i,d.cleared,d.available and d.wins or nil,summary)
                state = muted .. (progress or "未达成")
            end
            if state~=cells.state then
                cells.progress:text(state .. "|r")
                cells.state=state
            end
        end
    end
    local function show(group)
        chosen=group
        for i,b in ipairs(buttons) do
            local stat = i==1 and "直伤" or "生命"
            local value = mask and bonus(totals[i]) or "—"
            b:texture(chosen==i and active or idle)
                :text((chosen==i and gold or muted) .. stat .. "  " .. value .. "|r")
        end
        for n,cells in ipairs(rows) do
            local i=(chosen-1)*6+n
            local entry = book.list[i]
            local litUp = mask and book.has(mask,i)
            cells.title:text((litUp and gold or muted) .. entry.name .. "|r")
            cells.goal:text(muted .. entry.condition .. "|r")
            cells.value:text((litUp and cyan or muted) .. bonus(entry.bp) .. "|r")
        end
        refresh()
    end
    for i=1,2 do
        buttons[i]=button(parent, "achTab" .. i, function() show(i) end)
            :size(0.095,0.022):fontSize(9)
            :relation(UI_ALIGN_LEFT_TOP,parent,UI_ALIGN_LEFT_TOP,0.011+(i-1)*0.098,-0.061)
    end
    label(parent,"achCount",0.208,0.063,0.116,10,TEXT_ALIGN_RIGHT)
        :text(mask and gold .. "已点亮  " .. d.achievementCount .. " / 12|r" or warn .. "成就档未读取|r")
    for n=1,6 do
        local y=0.087 + (n-1)*0.020
        if n%2==1 then strip(parent,"achBand" .. n,y):size(0.320,0.019) end
        rows[n]={
            title=label(parent,"achName" .. n,0.015,y,0.051,9,TEXT_ALIGN_LEFT),
            goal=label(parent,"achGoal" .. n,0.069,y,0.124,9,TEXT_ALIGN_LEFT),
            progress=label(parent,"achProgress" .. n,0.193,y,0.077,9),
            value=label(parent,"achValue" .. n,0.271,y,0.053,9,TEXT_ALIGN_RIGHT),
        }
    end
    local rule = "合格通关自动记入，首次达成后下局读回生效"
    if not mask then rule="本局不提交成就，也不应用成就加成"
    elseif d.cleared and summary.stage>d.cleared+1 then rule="跳关陪练，本局不新增成就" end
    label(parent,"achRule",0.010,0.211,0.320,9):text(muted .. rule .. "|r")
    show(1)
    return refresh
end

local function build(ui, d, summary)
    local combat = UIKit("jiudou_combat")
    local root = UIBackdrop(kit .. "root", UIGame):size(0.340, 0.311)
        :relation(UI_ALIGN_TOP, UIGame, UI_ALIGN_TOP, 0, -0.094):show(false)
    ui.root = root
    local body = UIBackdrop(kit .. "body", root):texture("UI\\JiuDou\\body.blp"):size(0.340, 0.311)
        :relation(UI_ALIGN_CENTER, root, UI_ALIGN_CENTER, 0, 0):show(false)
    local toggle = button(root, "open", function()
        if ui.closed or not root:isShow() then return end
        if body:isShow() then ui.close() return end
        combat:open_drawer(ui, ui.close)
        ui.toggle:texture(lit)
        body:show(true)
        ui.refreshAchievements()
    end)
    ui.toggle = combat:shortcut(toggle, "archive"):text("存档")
    function ui.close()
        combat:release_drawer(ui)
        body:show(false)
        toggle:texture(chip)
    end
    label(body, "title", 0.015, 0.008, 0.132, 12, TEXT_ALIGN_LEFT):text(gold .. "九斗存档|r")
    label(body, "mode", 0.137, 0.008, 0.134, 9, TEXT_ALIGN_RIGHT):text(muted .. (modes[d.mode] or modes.error) .. "  仅查看|r")
    button(body, "close", ui.close):size(0.045, 0.021):texture(idle):fontSize(9):text("关闭")
        :relation(UI_ALIGN_LEFT_TOP, body, UI_ALIGN_LEFT_TOP, 0.284, -0.007)
    local pages, buttons = {}, {}
    local function select(index)
        for i, tab in ipairs(buttons) do
            pages[i]:show(i == index)
            tab:texture(i == index and active or idle):text((i == index and gold or muted) .. tabs[i] .. "|r")
        end
        if index==5 then ui.refreshAchievements() end
    end
    for i = 1, #tabs do
        local page = UIBackdrop(kit .. "page" .. i, body):size(0.340, 0.235)
            :relation(UI_ALIGN_LEFT_TOP, body, UI_ALIGN_LEFT_TOP, 0, 0):show(false)
        pages[i] = page
        buttons[i] = button(body, "tab" .. i, function() select(i) end):size(0.062, 0.023):fontSize(10)
            :relation(UI_ALIGN_LEFT_TOP, body, UI_ALIGN_LEFT_TOP, 0.011 + (i - 1) * 0.064, -0.032)
        if i == 1 then account(page, d)
        elseif i == 2 then hero_page(page, d)
        elseif i == 3 then catalog(page, d)
        elseif i == 4 then seals(page)
        elseif i == 5 then ui.refreshAchievements=achievements(page,d,summary) end
    end
    select(1)
    local score = strip(body, "score", 0.236)
    label(score, "power", 0.008, 0.002, 0.146, 10, TEXT_ALIGN_LEFT):text(gold ..  "常驻战力   " .. d.power .. "|r")
    label(score, "cleared", 0.157, 0.002, 0.155, 9, TEXT_ALIGN_RIGHT)
        :text(muted .. "最高通关  " .. (d.cleared or "—") .. " / 20|r")
    ui.stage = label(body, "stage", 0.010, 0.263, 0.320, 10)
    label(body, "target", 0.010, 0.282, 0.320):text(muted .. target(d, summary) .. "|r")
end

function M.start()
    if not UIBackdrop or not UIButton or not UIText or not UIKit then return end
    local scope = core.lifecycle.acquire("meta.panel")
    if not scope then return end
    local id = j.GetPlayerId(j.GetLocalPlayer())
    local ui = {}
    local summary = api.runMode.match.summary()
    local combat = UIKit("jiudou_combat")
    scope:own(function()
        ui.closed = true
        if ui.close then ui.close() end
        if ui.root then
            combat:sidebar(ui.root, false)
            class.destroy(ui.root)
        end
    end)
    build(ui, rules.view(id), summary)
    local function update()
        if ui.finished then return end
        local hero = api.rogue.state.get_by_player_id(id)
        local visible = hero ~= nil and not hero.currentOffer and not api.evolution.main.pending(id)
        if ui.visible ~= visible then
            ui.visible = visible
            if not visible then ui.close() end
            combat:sidebar(ui.root, visible)
        end
        ui.refreshAchievements()
        if ui.kills ~= summary.kills then
            ui.kills = summary.kills
            ui.stage:text(cyan .. "第 " .. summary.stage .. " 关    主线首领  " .. ui.kills .. " / 9|r")
        end
    end
    update()
    local listener = core.events.on("pve.tick", update)
    -- 主线停表后不再派发 pve.tick，主动让出抽屉，防止旧存档页遮住双王战斗。
    local finish=core.events.on("pve.finish",function()
        ui.finished,ui.visible=true,false
        ui.close()
        combat:sidebar(ui.root,false)
    end)
    scope:own(function() core.events.off(listener) core.events.off(finish) end)
end

JiuDou.publish("gameplay.meta.panel", M)
return M
