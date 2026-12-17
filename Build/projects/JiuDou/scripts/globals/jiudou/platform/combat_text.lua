--- KK 漂浮数字绘制。每组只绑定一个世界坐标，子节点直接使用预切的 BLP 字形。
local module = {}
local TEXTURES = "war3mapUI\\jiudou_combat\\assets\\float-b\\"
local CENTER = 4
local GLYPHS = "0123456789+.e-KMBTQai"
local glyphs = {}
for row = 0, 4 do
    glyphs[row] = {}
    for column = 1, #GLYPHS do
        local char = GLYPHS:sub(column, column)
        glyphs[row][char] = {
            texture = TEXTURES .. row .. "-" .. column .. ".blp",
            aspect = 0.75, advance = char == "." and 0.32 or 0.63,
        }
    end
end

local appearances = {
    basic = {row = 0, size = 0.025}, skill = {row = 1, size = 0.025},
    heal = {row = 2, size = 0.024},
    basic_critical = {row = 3, size = 0.037, burst = {texture = TEXTURES .. "burst.blp"}},
    skill_critical = {row = 3, size = 0.037, burst = {texture = TEXTURES .. "burst-blue.blp"}},
}
local rewards = {
    {key = "gold", row = 0, icon = {texture = TEXTURES .. "coin.blp", aspect = 1, advance = 0.99}},
    {key = "lumber", row = 2, icon = {texture = TEXTURES .. "logs.blp", aspect = 1, advance = 0.99}},
    {key = "kills", row = 4, icon = {texture = TEXTURES .. "skull.blp", aspect = 1, advance = 0.99}},
}

local function append_glyphs(parts, value, row)
    for index = 1, #value do
        local glyph = glyphs[row][value:sub(index, index)]
        if not glyph then return false end
        parts[#parts + 1] = glyph
    end
    return true
end

local function compose(value, style)
    local parts = {}
    if style then
        if not append_glyphs(parts, value, style.row) then return nil end
        return parts
    end
    for _, item in ipairs(rewards) do
        local text = value[item.key]
        if text then
            if #parts > 0 then parts[#parts + 1] = false end
            parts[#parts + 1] = item.icon
            if not append_glyphs(parts, text, item.row) then return nil end
        end
    end
    return parts
end

function module.create()
    local api = JiuDou.runtime.japi
    local frame = JiuDou.platform.frame
    if not frame then return nil end
    local required = {
        "DzFrameGetLowerLevelFrame", "DzFrameBindWorldPos", "DzFrameUnBind", "DzGetTerrainZ",
        "DzFrameClearAllPoints", "DzFrameShow", "DzFrameSetAlpha",
        "DzFrameSetIgnoreTrackEvents", "DzFrameSetPriority",
    }
    for _, name in ipairs(required) do
        if type(api[name]) ~= "function" then return nil end
    end
    local ok, parent = pcall(api.DzFrameGetLowerLevelFrame)
    if not ok or not parent or parent == 0 then return nil end

    local slots = {}
    local renderer = {}
    local failed = false

    local function create_frame(kind, name, owner)
        local handle = assert(frame.create(kind, name, owner), "漂浮数字 Frame 创建失败")
        api.DzFrameSetIgnoreTrackEvents(handle, true)
        return handle
    end

    local function create_tile(name, owner)
        local handle = create_frame("BACKDROP", name, owner)
        return {handle = handle}
    end

    local function place(handle, owner, x, y)
        api.DzFrameClearAllPoints(handle)
        api.DzFrameSetPoint(handle, CENTER, owner, CENTER, x, y)
    end

    local function draw(tile, part, owner, x, width, height)
        if tile.part ~= part then
            api.DzFrameSetTexture(tile.handle, part.texture, 0)
            tile.part = part
        end
        api.DzFrameSetSize(tile.handle, width, height)
        place(tile.handle, owner, x, 0)
        api.DzFrameShow(tile.handle, true)
    end

    local function paint(index, x, y, height, value, kind)
        local style = appearances[kind]
        local parts = compose(value, style)
        if not parts or #parts == 0 then return false end

        local slot = slots[index]
        if not slot then
            local name = "JiuDouCombatFloat" .. index
            local anchor = assert(frame.create("FRAME", name, parent), "漂浮数字锚点创建失败")
            slot = {anchor = anchor, name = name, glyphs = {}}
            slots[index] = slot
            api.DzFrameShow(anchor, false)
            api.DzFrameSetIgnoreTrackEvents(anchor, true)
            api.DzFrameSetSize(anchor, 0.001, 0.001)
            slot.group = create_frame("FRAME", name .. "Group", anchor)
            api.DzFrameSetSize(slot.group, 0.001, 0.001)
        end

        local size = style and style.size or 0.022
        local total = 0
        for _, part in ipairs(parts) do total = total + (part and part.advance or 0.53) end
        size = math.min(size, 0.29 / total)
        local width = japi and japi.UIAdaptive and japi.UIAdaptive(size) or size
        local burst = style and style.burst
        if burst and not slot.burst then
            -- 先绘制底图；普通数字已经占过的槽位使用专属的暴击底层。
            slot.burst = create_tile(slot.name .. "Burst", slot.group)
            api.DzFrameSetPriority(slot.burst.handle, 0)
        end
        if slot.burst then
            if burst then
                draw(slot.burst, burst, slot.group, 0, math.max(total + 1.25, 3.1) * width, size * 1.9)
            else
                api.DzFrameShow(slot.burst.handle, false)
            end
        end

        local offset, used = -total / 2, 0
        for _, part in ipairs(parts) do
            local advance = part and part.advance or 0.53
            if part then
                used = used + 1
                if not slot.glyphs[used] then
                    slot.glyphs[used] = create_tile(slot.name .. "Glyph" .. used, slot.group)
                    api.DzFrameSetPriority(slot.glyphs[used].handle, 1)
                end
                draw(slot.glyphs[used], part, slot.group, (offset + advance / 2) * width,
                    part.aspect * width, size)
            end
            offset = offset + advance
        end
        for i = used + 1, slot.used or 0 do api.DzFrameShow(slot.glyphs[i].handle, false) end
        slot.used = used
        place(slot.group, slot.anchor, 0, 0)
        api.DzFrameSetAlpha(slot.group, 255)
        api.DzFrameShow(slot.anchor, true)
        slot.bound = true
        api.DzFrameBindWorldPos(slot.anchor, x, y, api.DzGetTerrainZ(x, y) + height, 0, 0, false)
        return true
    end

    function renderer.hide(index)
        local slot = slots[index]
        if not slot then return end
        if slot.bound then
            api.DzFrameUnBind(slot.anchor)
            slot.bound = false
        end
        api.DzFrameShow(slot.anchor, false)
    end

    function renderer.show(index, x, y, height, value, kind)
        if failed then return false end
        local drawn, result = pcall(paint, index, x, y, height, value, kind)
        if drawn then return result end
        -- Frame 创建中断时销毁整条半成品，由业务使用原生标签继续显示。
        local slot = slots[index]
        if slot then
            pcall(renderer.hide, index)
            pcall(frame.destroy, slot.anchor)
            slots[index] = nil
        end
        failed = true
        print("B 版飘字 Frame 创建失败，后续使用原生文字：" .. tostring(result))
        return false
    end

    function renderer.update(index, rise, alpha)
        local slot = slots[index]
        place(slot.group, slot.anchor, 0, rise)
        if alpha then api.DzFrameSetAlpha(slot.group, alpha) end
    end

    function renderer.destroy()
        for index, slot in pairs(slots) do
            renderer.hide(index)
            frame.destroy(slot.anchor)
        end
    end

    return renderer
end

JiuDou.publish("platform.combat_text", module)
