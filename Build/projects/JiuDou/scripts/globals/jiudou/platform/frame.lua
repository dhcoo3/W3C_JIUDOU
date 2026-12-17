--- DzFrame 平台适配层。
--- 负责封装 KKWE/YDWE 提供的动态本地界面 API，业务模块不得直接调用 JAPI。
JiuDou = JiuDou or {}
JiuDou.runtime = JiuDou.runtime or {}
local japi = {}

local function refresh_japi()
    japi = (JiuDou.runtime and JiuDou.runtime.japi) or {}
    return japi
end

local module = {}

local REQUIRED_API_NAMES = {
    "DzGetGameUI",
    "DzCreateFrameByTagName",
    "DzFrameSetPoint",
    "DzFrameSetSize",
    "DzFrameSetText",
    "DzFrameSetTexture",
    "DzFrameSetScriptByCode",
    "DzFrameShow",
    "DzDestroyFrame",
}

--- Warcraft III 的 FRAMEPOINT_TOPLEFT 枚举值。
module.POINT_TOPLEFT = 0
--- Warcraft III 的 FRAMEPOINT_TOP 枚举值。
module.POINT_TOP = 1
--- Warcraft III 的 FRAMEPOINT_TOPRIGHT 枚举值。
module.POINT_TOPRIGHT = 2
--- Warcraft III 的 FRAMEPOINT_LEFT 枚举值。
module.POINT_LEFT = 3
--- Warcraft III 的 FRAMEPOINT_CENTER 枚举值。
module.POINT_CENTER = 4
--- Warcraft III 的 FRAMEPOINT_RIGHT 枚举值。
module.POINT_RIGHT = 5
--- Warcraft III 的 FRAMEPOINT_BOTTOMLEFT 枚举值。
module.POINT_BOTTOMLEFT = 6
--- Warcraft III 的 FRAMEPOINT_BOTTOM 枚举值。
module.POINT_BOTTOM = 7
--- Warcraft III 的 FRAMEPOINT_BOTTOMRIGHT 枚举值。
module.POINT_BOTTOMRIGHT = 8

--- Warcraft III 的 FRAMEEVENT_CONTROL_CLICK 枚举值。
module.EVENT_CONTROL_CLICK = 1
--- DzFrame 鼠标移入事件。
module.EVENT_MOUSE_ENTER = 2
--- DzFrame 鼠标移出事件。
module.EVENT_MOUSE_LEAVE = 3

--- 获取当前运行时缺失的 DzFrame 接口名称。
---@return string[] names 缺失接口列表；为空时表示接口完整
function module.get_missing_api_names()
    refresh_japi()
    local names = {}
    if type(japi) ~= "table" then
        table.insert(names, "JAPI")
        return names
    end

    for _, name in ipairs(REQUIRED_API_NAMES) do
        if type(japi[name]) ~= "function" then
            table.insert(names, name)
        end
    end

    return names
end

--- 判断当前运行时是否支持创建动态 DzFrame 本地界面。
---@return boolean available 是否具备节点创建和控件操作接口
function module.is_available()
    return #module.get_missing_api_names() == 0
end

--- 获取游戏主界面，作为自定义界面的父节点。
---@return frame|nil parent 游戏主界面；接口缺失时为空
function module.get_game_ui()
    if not module.is_available() then
        return nil
    end

    return japi.DzGetGameUI()
end

--- 使用 Tag 创建界面节点，避免重复名称导致的退出崩溃。
---@param frame_type string DzFrame 节点类型
---@param name string 节点名称
---@param parent frame 父节点
---@param template string Warcraft III 内置模板名称
---@param frame_id integer 节点编号
---@return frame|nil created 创建结果
function module.create(frame_type, name, parent, template, frame_id)
    if not module.is_available() or parent == nil then
        return nil
    end

    -- 部分 KKWE 版本会把无效模板组合报告为 Lua/JASS 异常；本地 Tooltip
    -- 必须安全降级到原生界面，不能中断整张地图的运行时初始化。
    local ok, created = pcall(
        japi.DzCreateFrameByTagName,
        frame_type,
        name,
        parent,
        template or "",
        frame_id or 0
    )
    if not ok or created == nil or created == 0 then
        return nil
    end
    return created
end

--- 按 Warcraft 原生 Frame 名称查找界面节点。
--- 同时覆盖普通 Frame、SimpleFrame、SimpleFontString 和 SimpleTexture，
--- 主要用于接入物品栏与单英雄属性信息区。
---@param name string 原生 Frame 名称
---@param frame_id integer Frame 实例编号
---@return frame|nil found 找到的界面节点
function module.find_by_name(name, frame_id)
    refresh_japi()
    if type(japi) ~= "table" then
        return nil
    end

    local found = nil
    if type(japi.DzFrameFindByName) == "function" then
        found = japi.DzFrameFindByName(name, frame_id or 0)
    end
    if (found == nil or found == 0) and type(japi.DzSimpleFrameFindByName) == "function" then
        found = japi.DzSimpleFrameFindByName(name, frame_id or 0)
    end
    if (found == nil or found == 0) and type(japi.DzSimpleFontStringFindByName) == "function" then
        found = japi.DzSimpleFontStringFindByName(name, frame_id or 0)
    end
    if (found == nil or found == 0) and type(japi.DzSimpleTextureFindByName) == "function" then
        found = japi.DzSimpleTextureFindByName(name, frame_id or 0)
    end
    if found == nil or found == 0 then
        return nil
    end
    return found
end

--- 直接获取原生 6 格物品栏按钮。
--- 这是比按名称查找更可靠的方式；部分客户端不会暴露 InventoryButton_* 名称。
---@param slot integer 0 到 5 的物品栏槽位
---@return frame|nil button 原生物品栏按钮
function module.get_item_bar_button(slot)
    refresh_japi()
    if type(japi) ~= "table" then
        return nil
    end

    if type(japi.DzFrameGetItemBarButton) == "function" then
        local ok, button = pcall(japi.DzFrameGetItemBarButton, slot)
        if ok and button ~= nil and button ~= 0 then
            return button
        end
    end

    local prefixes = {
        "InventoryButton_",
        "SimpleInventoryButton_",
        "InventoryButton",
    }
    for _, prefix in ipairs(prefixes) do
        local button = module.find_by_name(prefix .. tostring(slot), 0)
        if button ~= nil then
            return button
        end
    end
    return nil
end

--- 直接获取 Warcraft 原生技能栏按钮。
--- row/column 对应 DzFrameGetCommandBarButton 的行列坐标；技能物编的
--- Buttonpos_2/Buttonpos_1 分别对应 row/column。
---@param row integer 技能栏行，通常为 0 到 2
---@param column integer 技能栏列，通常为 0 到 3
---@return frame|nil button 原生技能栏按钮
function module.get_command_bar_button(row, column)
    refresh_japi()
    if type(japi) ~= "table" or type(japi.DzFrameGetCommandBarButton) ~= "function" then
        return nil
    end
    local ok, button = pcall(japi.DzFrameGetCommandBarButton, row, column)
    if ok and button ~= nil and button ~= 0 then
        return button
    end
    return nil
end

-- 原生详情面板包含攻击、护甲、三围和状态标签。重选时引擎可能重新显示它。
-- 只处理单选本地英雄；多选和取消选择时不能强制 Show，否则会盖住编队栏。
function module.hide_hero_detail(state)
    local api = refresh_japi()
    if not api.DzSimpleFrameFindByName or not api.DzSimpleFrameShow then return end
    -- 重建控制台时同名节点的句柄也可能更新。缺少可见性接口时不能仅凭缓存跳过。
    local detail = api.DzSimpleFrameFindByName("SimpleInfoPanelUnitDetail", 0)
    if not detail or detail == 0 then return end
    local changed = state.detail ~= detail
    state.detail = detail
    if changed or not state.hidden or not api.KKSimpleFrameIsVisible or api.KKSimpleFrameIsVisible(detail) then
        api.DzSimpleFrameShow(detail, false)
        state.hidden = true
    end
end

function module.release_hero_detail(state)
    if not state.hidden then return end
    -- 直接从英雄切换到信使时，游戏可能沿用隐藏状态。只在单选时交还详情面板。
    local api = refresh_japi()
    local detail = api.DzSimpleFrameFindByName("SimpleInfoPanelUnitDetail", 0)
    if detail and detail ~= 0 and (not api.KKSimpleFrameIsVisible or not api.KKSimpleFrameIsVisible(detail)) then
        api.DzSimpleFrameShow(detail, true)
    end
    state.hidden, state.detail = nil, nil
end

-- 枚举本地界面使用的技能 ID，状态图标不依赖已隐藏的原生 Buff 按钮。
function module.ability_ids(unit, out)
    local api = refresh_japi()
    if not api.EXGetUnitAbilityByIndex or not api.EXGetAbilityId then return false end
    local n = 0
    for i = 0, 255 do
        local ability = api.EXGetUnitAbilityByIndex(unit, i)
        if not ability or ability == 0 then break end
        local raw = api.EXGetAbilityId(ability)
        if raw and raw > 0 then
            n = n + 1
            out[n] = raw
        end
    end
    for i = #out, n+1, -1 do out[i] = nil end
    return true
end

local function read_unit_state(unit, state)
    local getter, convert = refresh_japi().GetUnitState, J.Common.ConvertUnitState
    if not getter or not convert then return end
    local ok, value = pcall(getter, unit, convert(state))
    if ok and type(value) == "number" then return value end
end

function module.unit_weapon_stats(unit)
    return read_unit_state(unit, 0x20), read_unit_state(unit, 0x16)
end

--- 返回指定单位是否选中、是否单选，以及客户端确认单选时的当前单位。
function module.single_selection(unit, player)
    local api = refresh_japi()
    local single = false
    if type(api.DzGetLocalSelectUnitCount) == "function" then
        local ok, count = pcall(api.DzGetLocalSelectUnitCount)
        if ok and type(count) == "number" and count >= 0 then
            if count ~= 1 then return false, false end
            single = true
        end
    end
    -- 底栏跟随本机预览窗口。快速切换时同步选择事件可能还未到达。
    if type(api.DzGetSelectedLeaderUnit) == "function" then
        local ok, leader = pcall(api.DzGetSelectedLeaderUnit)
        if ok and leader and leader ~= 0 then return leader == unit, true, single and leader or nil end
    end
    local selected = J.Common.IsUnitSelected(unit, player)
    return selected, single or selected
end

--- 原生学习页把英雄技能放在命令 ID 中，技能 ID 本身是 AHer。
--- 仅本地界面使用。缺少 KK 扩展时由调用方退回物编位置。
function module.command_binding(button)
    local api = refresh_japi()
    if type(api.KKCommandButtonGetAbilityId) ~= "function"
        or type(api.KKCommandButtonGetOrderId) ~= "function" then return end
    local ok, ability = pcall(api.KKCommandButtonGetAbilityId, button)
    local valid, order = pcall(api.KKCommandButtonGetOrderId, button)
    if ok and valid and type(ability) == "number" and type(order) == "number" then
        return ability, order
    end
end

-- 1.27 会反复显示原生指令，学习时将命中区域一并移出。关闭时与 HUD 共用格心，
-- 不用 DzFrameGetPointRelative 返回的内部父节点（不能作为 SetPoint 的 Frame）。
function module.learning_commands(state,open,center)
    local api=refresh_japi()
    if not open and not state.hiddenCommands then return end
    local movable=api.DzFrameClearAllPoints and api.DzFrameSetAbsolutePoint
    state.hiddenCommands=state.hiddenCommands or {}
    for i=0,11 do
        local button=state.buttons[i]
        local saved=state.hiddenCommands[i]
        if button and open then
            if not saved and movable then
                state.hiddenCommands[i]=button
                api.DzFrameClearAllPoints(button)
                api.DzFrameSetAbsolutePoint(button,module.POINT_CENTER,-1,-1)
            elseif not movable and api.DzSimpleFrameShow then
                state.hiddenCommands[i]=button
                api.DzSimpleFrameShow(button,false)
            end
        elseif saved then
            if movable then
                local x,y=center(i)
                api.DzFrameClearAllPoints(saved)
                api.DzFrameSetAbsolutePoint(saved,module.POINT_CENTER,x,y)
            else
                local ability,order=module.command_binding(saved)
                if ability~=0 or order~=0 then api.DzSimpleFrameShow(saved,true) end
            end
            state.hiddenCommands[i]=nil
        end
    end
    if not open then state.hiddenCommands=nil end
end

-- 点击前重新校验命令，防止快速切页后把学习操作送到攻击或施法按钮。
function module.click_research(button, expected)
    local api=refresh_japi()
    if not button or not api.KKCommandButtonClick then return false end
    local _,order=module.command_binding(button)
    if order~=expected then return false end
    api.KKCommandButtonClick(button,1)
    return true
end

-- 读取当前技能实例的剩余冷却（秒）。不能缓存技能句柄，技能变身或重学会换实例。
function module.skill_cooldown(unit, raw)
    local api = refresh_japi()
    if not api.EXGetUnitAbility or not api.EXGetAbilityState then return 0 end
    local ability = api.EXGetUnitAbility(unit, raw)
    if not ability or ability == 0 then return 0 end
    local remaining = api.EXGetAbilityState(ability, 1) -- ABILITY_STATE_COOLDOWN
    return remaining and remaining > 0 and remaining or 0
end

-- 原生扫光会绘制在文字上方。只在显示数字期间降低其不透明度。
function module.soften_cooldown(button)
    local api = refresh_japi()
    local get = api.KKCommandGetCooldownModel or api.DzFrameGetCommandBarButtonCooldownIndicator
    if not get or not api.DzFrameGetAlpha or not api.DzFrameSetAlpha then return end
    local sprite = get(button)
    if not sprite or sprite == 0 then return end
    local alpha = api.DzFrameGetAlpha(sprite)
    if not alpha or alpha <= 85 then return end
    api.DzFrameSetAlpha(sprite, 85)
    return function() api.DzFrameSetAlpha(sprite, alpha) end
end

--- 获取 Warcraft 原生物品 Tooltip 根节点。
---@return frame|nil tooltip 原生 Tooltip；接口缺失时为空
function module.get_tooltip()
    refresh_japi()
    if type(japi) ~= "table" or type(japi.DzFrameGetTooltip) ~= "function" then
        return nil
    end
    local ok, tooltip = pcall(japi.DzFrameGetTooltip)
    if not ok or tooltip == nil or tooltip == 0 then
        return nil
    end
    return tooltip
end

--- 获取 Frame 指定锚点的绝对坐标。
--- 这是可选 JAPI；缺失时返回 nil，不影响其他 Frame 功能。
---@param target frame 目标 Frame
---@param anchor integer 锚点枚举
---@return number|nil x X 坐标
---@return number|nil y Y 坐标
function module.get_point(target, anchor)
    refresh_japi()
    if target == nil or type(japi) ~= "table"
        or type(japi.DzFrameGetPointX) ~= "function"
        or type(japi.DzFrameGetPointY) ~= "function" then
        return nil, nil
    end
    if type(japi.DzFrameGetPointValid) == "function" then
        local valid_ok, valid = pcall(japi.DzFrameGetPointValid, target, anchor)
        if not valid_ok or valid == false then
            return nil, nil
        end
    end
    local x_ok, x = pcall(japi.DzFrameGetPointX, target, anchor)
    local y_ok, y = pcall(japi.DzFrameGetPointY, target, anchor)
    if not x_ok or not y_ok or type(x) ~= "number" or type(y) ~= "number" then
        return nil, nil
    end
    return x, y
end

--- 获取 Frame 的实际尺寸。
--- 这是可选 JAPI；缺失时返回 nil。
---@param target frame 目标 Frame
---@return number|nil width 宽度
---@return number|nil height 高度
function module.get_size(target)
    refresh_japi()
    if target == nil or type(japi) ~= "table"
        or type(japi.DzFrameGetWidth) ~= "function"
        or type(japi.DzFrameGetHeight) ~= "function" then
        return nil, nil
    end
    local width_ok, width = pcall(japi.DzFrameGetWidth, target)
    local height_ok, height = pcall(japi.DzFrameGetHeight, target)
    if not width_ok or not height_ok or type(width) ~= "number" or type(height) ~= "number" then
        return nil, nil
    end
    return width, height
end

local function get_client_width()
    if type(japi.GetClientWidth) == "function" then
        local ok, width = pcall(japi.GetClientWidth)
        if ok and type(width) == "number" and width > 0 then
            return width
        end
    end
    if type(japi.DzGetClientWidth) == "function" then
        local ok, width = pcall(japi.DzGetClientWidth)
        if ok and type(width) == "number" and width > 0 then
            return width
        end
    end
    return nil
end

local function get_client_height()
    if type(japi.GetClientHeight) == "function" then
        local ok, height = pcall(japi.GetClientHeight)
        if ok and type(height) == "number" and height > 0 then
            return height
        end
    end
    if type(japi.DzGetClientHeight) == "function" then
        local ok, height = pcall(japi.DzGetClientHeight)
        if ok and type(height) == "number" and height > 0 then
            return height
        end
    end
    return nil
end

local function normalize_x(value)
    if type(value) ~= "number" then
        return nil
    end
    if math.abs(value) <= 1.0 then
        return value
    end
    if type(japi.RX) == "function" then
        local ok, result = pcall(japi.RX, value)
        if ok and type(result) == "number" then
            return result
        end
    end
    local client_width = get_client_width()
    return client_width and value / client_width * 0.8 or nil
end

local function normalize_y(value)
    if type(value) ~= "number" then
        return nil
    end
    if math.abs(value) <= 1.0 then
        return value
    end
    if type(japi.RY) == "function" then
        local ok, result = pcall(japi.RY, value)
        if ok and type(result) == "number" then
            return result
        end
    end
    local client_height = get_client_height()
    return client_height and value / client_height * 0.6 or nil
end

--- 获取原生 Tooltip 的归一化几何信息。
--- 坐标和尺寸兼容像素单位与 UIKit 归一化单位，统一返回 0.8×0.6 坐标。
---@return table|nil geometry {x:number,y:number,width:number,height:number}
function module.get_tooltip_geometry()
    refresh_japi()
    local tooltip = module.get_tooltip()
    if tooltip == nil then
        return nil
    end
    local x, y = module.get_point(tooltip, module.POINT_TOPLEFT)
    local width, height = module.get_size(tooltip)
    if x == nil or y == nil or width == nil or height == nil
        or width <= 0 or height <= 0 then
        return nil
    end
    local normalized_x = normalize_x(x)
    local normalized_y = normalize_y(y)
    local normalized_width = normalize_x(width)
    local normalized_height = normalize_y(height)
    if normalized_x == nil or normalized_y == nil
        or normalized_width == nil or normalized_height == nil then
        return nil
    end
    return {
        x = normalized_x,
        y = normalized_y,
        width = normalized_width,
        height = normalized_height,
    }
end

-- 技能、装备、英雄属性共用同一个命令栏提示。War3 会在技能刷新时主动 Show，
-- 因此只在进入和离开时改变锚点，不在渲染循环中反复隐藏或显示。
-- 热加载时仍须能恢复热加载前移出屏幕的那个原生提示框。
local tooltip = JiuDou.platform.frame and JiuDou.platform.frame._tooltip or {}
module._tooltip = tooltip

local function anchor_tip(target, x, y)
    japi.DzFrameClearAllPoints(target)
    japi.DzFrameSetAbsolutePoint(target, module.POINT_BOTTOMRIGHT, x, y)
end

local function park_tip()
    local target = module.get_tooltip()
    if not target then return end
    local tip = {target = target}
    if type(japi.DzFrameClearAllPoints) == "function" and type(japi.DzFrameSetAbsolutePoint) == "function" then
        local x, y = module.get_point(target, module.POINT_BOTTOMRIGHT)
        x, y = normalize_x(x), normalize_y(y)
        -- 1.27 没有锚点读取接口时使用命令栏提示的默认右下角。
        tip.x = x and x > 0 and x <= 0.8 and x or 0.79
        tip.y = y and y > 0 and y <= 0.6 and y or 0.16
        tip.moved = pcall(anchor_tip, target, -1, -1)
    end
    if not tip.moved then
        tip.faded = module.set_alpha(target, 0)
        module.set_visible(target, false)
    end
    tooltip.parked = tip
end

--- 自绘面板接管命令栏提示。延迟渲染只能重试当前面板，不能抢回已交给其他面板的提示。
function module.suspend_native_tooltip(owner, retry)
    if retry and tooltip.owner ~= owner then return false end
    tooltip.owner = owner
    if not tooltip.parked then park_tip() end
    return true
end

function module.release_native_tooltip(owner)
    if tooltip.owner ~= owner then return end
    local tip = tooltip.parked
    tooltip.owner, tooltip.parked = nil, nil
    if not tip or module.get_tooltip() ~= tip.target then return end
    -- 先收起旧内容，再恢复位置。是否显示下一条提示完全由引擎决定。
    module.set_visible(tip.target, false)
    if tip.moved then pcall(anchor_tip, tip.target, tip.x, tip.y) end
    if tip.faded then module.set_alpha(tip.target, 255) end
end

--- 设置节点的 Tooltip。
--- KKWE/YDWE 的 DzFrameSetTooltip 可在 Warcraft III 1.27 中替换原生 Tooltip。
---@param target frame 触发 Tooltip 的节点
---@param tooltip frame Tooltip 根节点
---@return boolean success 是否设置成功
function module.set_tooltip(target, tooltip)
    if target == nil or tooltip == nil or type(japi) ~= "table"
        or type(japi.DzFrameSetTooltip) ~= "function" then
        return false
    end
    return pcall(japi.DzFrameSetTooltip, target, tooltip)
end

--- 获取当前鼠标命中的本地 Frame。
--- 1.27 的原生 UI 没有 BlzFrameGetMouseFocus，KKAPI 通过 DzGetMouseFocus 提供同等能力。
---@return frame|nil target 当前鼠标命中的 Frame；接口缺失或没有命中时为空
function module.get_mouse_focus()
    refresh_japi()
    if type(japi) ~= "table" or type(japi.DzGetMouseFocus) ~= "function" then
        return nil
    end
    local ok, target = pcall(japi.DzGetMouseFocus)
    if not ok or target == nil or target == 0 then
        return nil
    end
    return target
end

--- 仅由本地玩家读取。影响游戏状态前必须同步坐标。
function module.mouse_terrain_position()
    local api = refresh_japi()
    if not api.DzGetMouseTerrainX or not api.DzGetMouseTerrainY then return nil end
    return api.DzGetMouseTerrainX(), api.DzGetMouseTerrainY()
end

--- 设置节点相对锚点位置。
---@param target frame 目标节点
---@param point integer 目标锚点
---@param relative frame 参照节点
---@param relative_point integer 参照锚点
---@param offset_x number 横向偏移
---@param offset_y number 纵向偏移
---@return nil
function module.set_point(target, point, relative, relative_point, offset_x, offset_y)
    if target == nil or relative == nil or type(japi.DzFrameSetPoint) ~= "function" then
        return
    end

    japi.DzFrameSetPoint(target, point, relative, relative_point, offset_x, offset_y)
end

--- 设置节点尺寸。
---@param target frame 目标节点
---@param width number 宽度
---@param height number 高度
---@return nil
function module.set_size(target, width, height)
    if target == nil or type(japi.DzFrameSetSize) ~= "function" then
        return
    end

    japi.DzFrameSetSize(target, width, height)
end

--- 设置背景贴图。
---@param target frame 目标节点
---@param texture string 地图内贴图路径
---@param tiled integer 是否平铺，0 表示不平铺
---@return nil
function module.set_texture(target, texture, tiled)
    if target == nil or type(japi.DzFrameSetTexture) ~= "function" then
        return
    end

    japi.DzFrameSetTexture(target, texture, tiled or 0)
end

--- 设置节点文字。
---@param target frame 目标节点
---@param value string 显示文本
---@return nil
function module.set_text(target, value)
    if target == nil or type(japi.DzFrameSetText) ~= "function" then
        return
    end

    japi.DzFrameSetText(target, value)
end

--- 创建居中显示在单位原生血条上方的文本，由客户端逐帧跟随单位与镜头。
---@param unit unit 文本跟随的单位
---@param name string 此文本使用的唯一控件名
---@param value string 显示文本，可包含颜色码
---@return function|nil release 解除绑定并销毁控件，客户端不支持绑定时为空
function module.create_overhead_text(unit, name, value)
    refresh_japi()
    local bind, unbind = japi.DzFrameBindWidget, japi.DzFrameUnBind
    local get_offset = japi.DzGetUnitOverheadOffset
    local lower_layer = japi.DzFrameGetLowerLevelFrame
    local set_font, set_alignment = japi.DzFrameSetFont, japi.DzFrameSetTextAlignment
    local ignore_mouse = japi.DzFrameSetIgnoreTrackEvents
    if not (bind and unbind and get_offset and lower_layer and set_font and set_alignment and ignore_mouse) then
        return nil
    end

    local ok, offset, root = pcall(function() return get_offset(unit), lower_layer() end)
    if not ok or type(offset) ~= "number" or not root or root == 0 then return nil end
    local anchor = module.create("FRAME", name, root)
    if not anchor then return nil end
    local label = module.create("TEXT", name .. "Text", anchor)
    if not label then
        module.destroy(anchor)
        return nil
    end

    local function release()
        unbind(anchor)
        module.destroy(label)
        module.destroy(anchor)
    end
    ok = pcall(function()
        module.set_size(anchor, 0.15, 0.022)
        module.set_size(label, 0.15, 0.022)
        module.set_point(label, module.POINT_CENTER, anchor, module.POINT_CENTER, 0, 0)
        set_font(label, "fonts.ttf", 0.015, 0)
        set_alignment(label, 16)
        module.set_text(label, value)
        module.set_alpha(label, 235)
        ignore_mouse(anchor, true)
        ignore_mouse(label, true)
        bind(anchor, unit, 0, 0, offset, 0, 0.013, false, true, false)
    end)
    if not ok then
        pcall(unbind, anchor)
        module.destroy(label)
        module.destroy(anchor)
        return nil
    end
    return release
end

--- 设置节点显示状态。
---@param target frame 目标节点
---@param visible boolean 是否显示
---@return nil
function module.set_visible(target, visible)
    refresh_japi()
    if target == nil or type(japi) ~= "table" then
        return false
    end

    -- DzFrameGetTooltip 在不同客户端可能返回普通 Frame 或 SimpleFrame。
    -- 两类句柄必须分别尝试对应的显示接口，否则 SimpleFrame 类型的
    -- 原生物品 Tooltip 会继续留在自定义装备 Tooltip 后面。
    local applied = false
    if type(japi.DzSimpleFrameShow) == "function" then
        local ok = pcall(japi.DzSimpleFrameShow, target, visible)
        applied = applied or ok
    end
    if type(japi.DzFrameShow) == "function" then
        local ok = pcall(japi.DzFrameShow, target, visible)
        applied = applied or ok
    end
    return applied
end

--- 设置节点透明度。
---@param target frame 目标节点
---@param alpha integer 透明度，范围 0 到 255
---@return boolean applied 是否成功调用透明度接口
function module.set_alpha(target, alpha)
    refresh_japi()
    if target == nil or type(japi) ~= "table" or type(japi.DzFrameSetAlpha) ~= "function" then
        return false
    end

    return pcall(japi.DzFrameSetAlpha, target, alpha)
end

--- 设置按钮可用状态。
---@param target frame 目标节点
---@param enabled boolean 是否可用
---@return nil
function module.set_enabled(target, enabled)
    if target == nil or type(japi.DzFrameSetEnable) ~= "function" then
        return
    end

    japi.DzFrameSetEnable(target, enabled)
end

--- 绑定本地点击回调。
---@param target frame 目标节点
---@param callback fun() 点击后的本地回调
---@return nil
function module.on_click(target, callback)
    if target == nil or type(japi.DzFrameSetScriptByCode) ~= "function" then
        return
    end

    japi.DzFrameSetScriptByCode(target, module.EVENT_CONTROL_CLICK, callback, false)
end

--- 绑定鼠标移入事件。
---@param target frame 目标节点
---@param callback fun() 鼠标移入后的本地回调
---@return boolean bound 是否成功绑定
function module.on_mouse_enter(target, callback)
    if target == nil or type(japi.DzFrameSetScriptByCode) ~= "function" then
        return false
    end
    local ok = pcall(japi.DzFrameSetScriptByCode, target, module.EVENT_MOUSE_ENTER, callback, false)
    return ok
end

--- 绑定鼠标移出事件。
---@param target frame 目标节点
---@param callback fun() 鼠标移出后的本地回调
---@return boolean bound 是否成功绑定
function module.on_mouse_leave(target, callback)
    if target == nil or type(japi.DzFrameSetScriptByCode) ~= "function" then
        return false
    end
    local ok = pcall(japi.DzFrameSetScriptByCode, target, module.EVENT_MOUSE_LEAVE, callback, false)
    return ok
end

-- 技能和装备共用一块面板。只在本地采样焦点，原生按钮重绘产生的
-- Enter / Leave 记录原生按钮，不能直接开关面板。
local slots = {}
local sampler, hint, sampled, visible, last_text
local misses, age = 0, 0

local function dismiss()
    if not visible then return end
    local kit = visible.kit
    visible, last_text = nil, nil
    kit:hide()
    module.release_native_tooltip(kit)
end

local function sample_hover()
    -- 1.27 的 DzGetMouseFocus 在技能图标上会返回另一个非零句柄。
    -- 只有命中已注册的其他格位才能推翻 Enter，重绘中的短暂 Leave 由下方合并。
    local slot = slots[module.get_mouse_focus()]
    if slot and slot ~= hint then hint = nil end
    slot = slot or hint
    -- 允许重绘时短暂丢失一次焦点。命中下一个按钮时立即切换。
    if not slot and visible and misses == 0 then
        misses = 1
        return
    end
    misses = 0
    if not slot then
        sampled = nil
        return dismiss()
    end
    if sampled == slot then
        age = age + 1
        if age < 8 then return end
    end
    sampled, age = slot, 0
    local text, layout = slot.read()
    if not text then return dismiss() end
    local kit = slot.kit
    local same_kit = visible and visible.kit == kit
    if not module.suspend_native_tooltip(kit, visible == slot) then
        return dismiss()
    end
    if visible ~= slot or text ~= last_text then
        kit:set_text(text, layout)
    end
    -- 两种 kit 共用同一根节点。切换时直接交接，避免中间帧露出原生框。
    visible, last_text = slot, text
    if not same_kit and not kit:show() then dismiss() end
end

function module.watch_hover(button, kit, read)
    if slots[button] then return slots[button].kit == kit end
    local slot = {kit = kit, read = read}
    slots[button] = slot
    if not sampler and async and async.loc and async.setInterval then
        local ticket = {}
        sampler = ticket
        async.loc(function()
            if sampler == ticket then ticket.timer = async.setInterval(2, sample_hover) end
        end)
    end
    function slot.enter()
        if slots[button] ~= slot then return end
        hint = slot
        if not sampler then sample_hover() end
    end
    function slot.leave()
        if hint ~= slot then return end
        hint = nil
        if not sampler then misses = 1 sample_hover() end
    end
    module.on_mouse_enter(button, slot.enter)
    module.on_mouse_leave(button, slot.leave)
    return true
end

function module.hide_hover(kit)
    if visible and visible.kit == kit then dismiss() end
end

function module.unwatch_hover(kit)
    module.hide_hover(kit)
    for button, slot in pairs(slots) do
        if slot.kit == kit then
            if sampled == slot then sampled = nil end
            if hint == slot then hint = nil end
            slots[button] = nil
        end
    end
    if not next(slots) and sampler then
        if sampler.timer then class.destroy(sampler.timer) end
        sampler = nil
    end
end

--- 销毁根节点及其子节点。
---@param target frame|nil 根节点
---@return nil
function module.destroy(target)
    if target == nil or type(japi.DzDestroyFrame) ~= "function" then
        return
    end

    japi.DzDestroyFrame(target)
end

JiuDou.platform = JiuDou.platform or {}
JiuDou.platform.frame = module
return module
