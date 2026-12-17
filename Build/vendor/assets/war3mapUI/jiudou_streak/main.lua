--- 左上角连杀 HUD。只显示传入的本地快照，时间插值和动效不会回写玩法状态。
local ui = UIKit("jiudou_streak")
local PREFIX = "jiudou_streak:"
local X, Y = 0.006, -0.158
local TITLE_W, TITLE_H = 0.114, 0.029
local DIGIT_W, DIGIT_H, DIGIT_STEP = 0.023, 0.035, 0.020
local SUFFIX_W, SUFFIX_H = 0.026, 0.013
local BAR_W, BAR_H = 0.083, 0.0045
local view

local function passive(frame)
    local api = JiuDou.runtime.japi
    if type(api.DzFrameSetIgnoreTrackEvents) == "function" then
        api.DzFrameSetIgnoreTrackEvents(frame._handle, true)
    end
    return frame
end

local function place(frame, parent, x, y, width, height)
    return frame:size(width, height):relation(UI_ALIGN_LEFT_TOP, parent, UI_ALIGN_LEFT_TOP, x, -y)
end

local function backdrop(name, parent, art, x, y, width, height)
    return place(passive(UIBackdrop(PREFIX .. name, parent)):texture(art), parent, x, y, width, height)
end

local function label(name, parent, x, y, width, size, alignment)
    return place(passive(UIText(PREFIX .. name, parent)), parent, x, y, width, 0.014)
        :fontSize(size):textAlign(alignment)
end

local function layout_title()
    local pulse = view.titlePulse
    place(view.title, view.root, -0.002 - 0.003 * pulse, 0.001,
        TITLE_W * (1 + 0.09 * pulse), TITLE_H * (1 - 0.04 * pulse))
end

local function layout_count()
    local pulse = view.countPulse
    local size = math.min(1, 0.100 / (view.length * DIGIT_STEP + 0.003))
    local step = DIGIT_STEP * size * (1 + 0.075 * pulse)
    local width = DIGIT_W * size * (1 + 0.075 * pulse)
    local height = DIGIT_H * size * (1 - 0.04 * pulse)
    local baseline = 0.065
    for index = 1, view.length do
        place(view.digits[index], view.root, -0.001 + (index - 1) * step, baseline - height, width, height)
    end
    place(view.suffix, view.root, view.length * step + 0.004, baseline - SUFFIX_H - 0.001, SUFFIX_W, SUFFIX_H)
end

local function draw()
    local domain = JiuDou.gameplay.domain.panel
    local drawer = domain and domain.drawer_open()
    local visible = view.count ~= nil and not view.covered and not drawer
    view.root:show(visible)
    if not visible then return end
    local sinceSample = math.max(0, os.clock() - view.sampleAt)
    local remaining = math.max(0, view.remaining - math.min(view.step, sinceSample))
    local width = BAR_W * remaining / view.window
    view.fill:show(width > 0):size(math.max(0.0001, width), BAR_H)
    view.fill:texture(remaining <= 1.5 and "fill-low" or "fill")
    -- 同步断连前保持最后一个 0.1 秒，避免活跃状态显示 0 秒。
    local tenths = math.max(1, math.ceil(remaining * 10))
    if tenths ~= view.tenths then
        view.tenths = tenths
        view.seconds:text(string.format("|cffffdfaa%.1f 秒|r", tenths / 10))
    end
end

local function animate()
    if not view or not view.count then return end
    if view.titlePulse > 0 then
        view.titlePulse = math.max(0, view.titlePulse - 0.16)
        layout_title()
    end
    if view.countPulse > 0 then
        view.countPulse = math.max(0, view.countPulse - 0.24)
        layout_count()
    end
    draw()
end

function ui:start(step)
    if view then return true end
    local root = passive(UIBackdrop(PREFIX .. "root", UIGame)):block(false)
        :size(0.132, 0.105):relation(UI_ALIGN_LEFT_TOP, UIGame, UI_ALIGN_LEFT_TOP, X, Y):show(false)
    view = {root = root, digits = {}, titlePulse = 0, countPulse = 0, step = step}
    local ok, err = pcall(function()
        view.title = backdrop("title", root, "title-0", -0.002, 0.001, TITLE_W, TITLE_H)
        -- 预建帧，避免客户端按各自的击杀位数创建不同数量的帧。
        for index = 1, 19 do
            view.digits[index] = backdrop("digit-" .. index, root, "digit-0", 0, 0, DIGIT_W, DIGIT_H):show(false)
        end
        view.suffix = backdrop("suffix", root, "suffix", 0, 0, SUFFIX_W, SUFFIX_H)
        local plate = backdrop("plate", root, "plate", 0, 0.070, 0.120, 0.033)
        backdrop("track", plate, "track", 0.006, 0.006, BAR_W, BAR_H)
        view.fill = backdrop("fill", plate, "fill", 0.006, 0.006, BAR_W, BAR_H)
        view.seconds = label("seconds", plate, 0.091, 0.001, 0.023, 9, TEXT_ALIGN_RIGHT)
        label("attack", plate, 0.006, 0.016, 0.062, 9, TEXT_ALIGN_LEFT):text("|cffb2cbd5攻击速度|r")
        view.attack = label("value", plate, 0.066, 0.016, 0.048, 12, TEXT_ALIGN_RIGHT)
        UIKit("jiudou_combat"):on_meta_cover(PREFIX, function(covered)
            view.covered = covered
            draw()
        end)
        japi.AsyncRefresh(PREFIX, animate)
    end)
    if not ok then
        self:stop()
        error(err)
    end
    return true
end

function ui:update(count, stage, remaining, window)
    if not view then return end
    if not count then
        view.count, view.stage, view.tenths = nil, nil, nil
        view.root:show(false)
        return
    end
    if count ~= view.count or remaining ~= view.remaining then
        view.sampleAt = os.clock()
    end
    view.remaining, view.window = remaining, window
    if stage.id ~= view.stage then
        view.title:texture("title-" .. stage.id)
        view.attack:text(string.format("|cffffd98e+%d%%|r", stage.attackSpeed))
        view.stage = stage.id
        view.titlePulse = stage.id > 0 and 1 or 0
        layout_title()
    end
    if count ~= view.count then
        view.count, view.countPulse = count, 1
        local digits = tostring(count)
        view.length = #digits
        for index, tile in ipairs(view.digits) do
            local visible = index <= view.length
            if visible then tile:texture("digit-" .. digits:sub(index, index)) end
            tile:show(visible)
        end
        layout_count()
    end
    draw()
end

function ui:stop()
    if not view then return end
    japi.AsyncRefresh(PREFIX, nil)
    UIKit("jiudou_combat"):on_meta_cover(PREFIX, nil)
    view.root:show(false)
    class.destroy(view.root)
    view = nil
end
