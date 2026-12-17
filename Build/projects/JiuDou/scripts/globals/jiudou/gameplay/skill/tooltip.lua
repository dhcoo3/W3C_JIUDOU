--- 游戏内技能栏动态 Tooltip。
--- 动态技能快照由共用战斗面板排版，原生提示只在悬停期间隐藏。
local jass = J.Common
local abilities = JiuDou.config.abilities or {}
local frame = JiuDou.module("platform.frame")
local preview = JiuDou.module("gameplay.skill.preview")
local lifecycle = JiuDou.core and JiuDou.core.lifecycle
local install_timer
local function stop_install_timer()
    if install_timer then
        if install_timer.frame then class.destroy(install_timer.frame) end
        install_timer = nil
    end
end

local ui = UIKit("jiudou_skill_tooltip")
local module = {}

local INSTALL_INTERVAL = 1.0
local MAX_INSTALL_ATTEMPTS = 10

local COLOR = {
    dynamic = "|cff83e4e7",
    current = "|cff99e5b1",
    section = "|cfff6d48b",
    reset = "|r",
}

local active_hero = nil
local active_hero_definition = nil
local runtime_scope = nil
local install_attempts = 0
local started = false
local function color(value, color_code)
    return (color_code or COLOR.dynamic) .. tostring(value) .. COLOR.reset
end

local function normalize_description(text)
    text = tostring(text or "")
    -- 自定义面板不会让 Warcraft 解析 <Axxx,FieldN>，这些字段由上面的
    -- 动态数值行展示；移除标签，避免将原生占位符直接显示给玩家。
    text = string.gsub(text, "<[^>]+>", "")
    return text
end

local function format_level_value(entry, current_level, value, suffix)
    if value == nil then
        return nil
    end
    local shown = tostring(value) .. (suffix or "")
    if entry.level == current_level then
        return color("[" .. shown .. "]", COLOR.current)
    end
    return color(shown, current_level == 0 and COLOR.dynamic or "|cffb3c8c1")
end

-- 控件按列绘制，文本版仍可用于命令行预览和回归。
local function metrics(snapshot, learning)
    local rows, levels = {}, snapshot.levels or {}
    local function add(label, value, suffix, show_zero)
        local cells, nonzero = {label}, false
        for _, entry in ipairs(levels) do
            local n = value(entry)
            if n and tonumber(n) ~= 0 then nonzero = true end
            cells[#cells+1] = format_level_value(entry, snapshot.current_level, n, suffix) or "—"
        end
        if nonzero or show_zero then rows[#rows+1] = cells end
    end
    local header, labels = {color("等级", COLOR.section)}, {}
    for _, entry in ipairs(levels) do
        header[#header+1] = color(entry.level .. "级",
            entry.level == snapshot.current_level and COLOR.current or COLOR.section)
        for index, damage in ipairs(entry.damages or {}) do
            labels[index] = labels[index] or damage.label or "伤害"
        end
    end
    rows[1] = header
    if learning then
        local ability = abilities[snapshot.rawcode]
        local first, step = tonumber(ability.reqLevel), tonumber(ability.levelSkip)
        if first and step then
            add("英雄等级", function(e) return first + (e.level - 1) * step end, "级")
        end
    end
    for i, label in ipairs(labels) do
        add(label, function(e)
            local part = e.damages and e.damages[i]
            return part and part.value
        end, nil, true)
    end
    add("冷却", function(e) return e.cooldown end, "秒", true)
    add("蓝耗", function(e) return e.mana_cost end, nil, true)
    add("距离", function(e) return e.range end)
    add("范围", function(e) return e.area end)
    return rows
end

local function replace_token(text, token, value)
    return string.gsub(text, token, color(value))
end

local function format_rogue_description(effect)
    local text = tostring(effect.description or "")
    text = replace_token(text, "{value_hundredth}", string.format(
        "%d.%02d",
        math.floor(math.abs(effect.value or 0) / 100),
        math.abs(effect.value or 0) % 100
    ))
    text = replace_token(text, "{value_tenth}", string.format(
        "%d.%d",
        math.floor(math.abs(effect.value or 0) / 10),
        math.abs(effect.value or 0) % 10
    ))
    text = replace_token(text, "{value}", effect.value or 0)
    return text
end

--- 将运行时快照排版为带动态颜色的 Tooltip 文本。
---@param hero unit 当前英雄
---@param rawcode string 技能 Rawcode
---@param learning boolean|nil 当前为原生技能学习页
---@return string|nil description
---@return table|nil layout 等级表与补充说明
function module.build_description(hero, rawcode, learning)
    local snapshot = preview.build(hero, rawcode)
    if snapshot == nil then
        return nil
    end

    local lines = {}
    local title = snapshot.name or rawcode
    if snapshot.current_level > 0 then
        title = title .. "    " .. color(snapshot.current_level .. " 级", COLOR.current)
    else
        title = title .. "    " .. color("未学习", "|cffb3c8c1")
    end
    table.insert(lines, title)
    local description = normalize_description(snapshot.description)
    if description ~= "" then table.insert(lines, description) end
    local rows = metrics(snapshot, learning)
    table.insert(lines, "")
    for _, row in ipairs(rows) do
        lines[#lines+1] = row[1] .. "    " .. table.concat(row, " / ", 2)
    end
    local after = #lines + 1
    local branch = snapshot.evolution
    if branch and branch ~= "" then
        table.insert(lines, "")
        table.insert(lines, color(branch, COLOR.section))
    end
    if #(snapshot.rogue_effects or {}) > 0 then
        table.insert(lines, "")
        table.insert(lines, color("强化效果", COLOR.section))
        for _, effect in ipairs(snapshot.rogue_effects) do
            table.insert(lines, color(effect.name .. " " .. effect.level .. "级", COLOR.section)
                .. "  " .. format_rogue_description(effect))
        end
    end
    return table.concat(lines, "|n"), {
        intro = description, rows = rows, notes = table.concat(lines, "|n", after),
    }
end

local function skill_id(code)
    local a, b, c, d = code:byte(1, 4)
    return ((a * 256 + b) * 256 + c) * 256 + d
end

local function install_hooks()
    if not frame.is_available() then return false end
    local positions = {}
    for index, code in ipairs(active_hero_definition.abilities or {}) do
        local ability = abilities[code]
        if ability then
            local row, col = tonumber(ability.Buttonpos_2), tonumber(ability.Buttonpos_1)
            if row and col then positions[row * 4 + col] = index end
        end
    end
    -- 学习时右下角被取消占用，大招上移到原来的加号。两个位置都需监听。
    if positions[11] and not positions[7] then positions[7] = false end
    local complete = true
    for index, slot in pairs(positions) do
        local button = frame.get_command_bar_button(math.floor(index / 4), index % 4)
        if not button or not frame.watch_hover(button, ui, function()
            if not active_hero then return end
            local ability, order = frame.command_binding(button)
            local copy = JiuDou.gameplay.skill and JiuDou.gameplay.skill.copy
            local hovered
            for key, native in ipairs(active_hero_definition.abilities) do
                local code, equipped
                if copy then code, equipped = copy.slot(active_hero, key) end
                code = code or native
                local raw = skill_id(code)
                if ability == raw or (code == "A0E4" and ability == skill_id("R0E4"))
                    or (ability == nil and slot == key) then
                    hovered = code
                end
                if order == raw and not equipped then
                    return module.build_description(active_hero, code, true)
                end
            end
            if hovered then return module.build_description(active_hero, hovered, false) end
        end) then
            complete = false
        end
    end
    return complete
end

local function schedule_install()
    if install_timer or not (async and async.loc and async.setInterval) then return end
    install_attempts = 0
    local ticket = {}
    install_timer = ticket
    async.loc(function()
        if install_timer ~= ticket then return end
        ticket.frame = async.setInterval(INSTALL_INTERVAL * 60, function()
            install_attempts = install_attempts + 1
            local ok = install_hooks()
            if ok or install_attempts >= MAX_INSTALL_ATTEMPTS then
                if not ok then print("技能 Tooltip 接入失败：未能绑定全部原生技能按钮") end
                stop_install_timer()
            end
        end)
    end)
end

--- 启动本地英雄技能栏 Tooltip。
---@param hero_results table[] 已创建的英雄结果
---@return boolean started_now
function module.start(hero_results)
    if started then
        return true
    end
    local player_id
    if type(jass.GetLocalPlayer) == "function" and type(jass.GetPlayerId) == "function" then
        player_id = jass.GetPlayerId(jass.GetLocalPlayer())
    end
    if player_id == nil then
        return false
    end
    for _, result in ipairs(hero_results or {}) do
        if result.playerId == player_id then
            active_hero = result.unit
            active_hero_definition = result.hero
            break
        end
    end
    if active_hero == nil or active_hero_definition == nil then
        return false
    end

    runtime_scope = lifecycle and lifecycle.acquire("gameplay.skill.tooltip", function()
        stop_install_timer()
        frame.unwatch_hover(ui)
        active_hero = nil
        active_hero_definition = nil
        started = false
    end) or nil

    started = true
    -- 各玩家在相同阶段创建面板，后续只更新本地文本和可见性。
    if ui.prepare then ui:prepare() end
    local ok = install_hooks()
    if not ok then
        schedule_install()
    end
    return true
end

function module.stop()
    return lifecycle ~= nil and lifecycle.release("gameplay.skill.tooltip") or false
end

function module.hide()
    frame.hide_hover(ui)
end

JiuDou.publish("gameplay.skill.tooltip", module)
return module
