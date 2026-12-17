-- Pack a standalone, non-saving JiuDou training map for previewing the effect.
local source, target = ...
assert(source and target, "Usage: build_lightning_preview.lua <base.w3x> <preview.w3x>")
local archive, _, replace, gameplay, write, core, mpq = assert(loadfile("tools/playtest_copy.lua"))(source, target)

local runtime = [=[
local jass = J.Common
local events = JiuDou.core.events
local timer = JiuDou.core.timer
local field = JiuDou.module("gameplay.adventure.field")
local rawcode = JiuDou.module("gameplay.hero.attribute.native_projector").rawcode_to_integer
local flashModel = [[war3mapModel\jd_leigong_storm_impact.mdx]]
local flareModel = [[Abilities\Spells\Orc\LightningBolt\LightningBoltMissile.mdl]]
local spokes = {{-415, -75}, {-300, 185}, {-38, 345}, {305, 205}}
local playing = false

local function report(message)
    local file = io.open([[Logs\JiuDouLightningPreview.txt]], "a")
    if file then
        file:write(message, "\n")
        file:close()
    end
end

local function play(cx, cy)
    if playing then return end
    playing = true
    local cz = japi.Z(cx, cy) + 80
    local strands = {}
    for index, point in ipairs(spokes) do
        local x, y = cx + point[1], cy + point[2]
        local z = japi.Z(x, y) + 60
        local length = math.sqrt(point[1]^2 + point[2]^2)
        local sx, sy = -point[2] * 22 / length, point[1] * 22 / length
        local primary = jass.AddLightningEx("CLPB", true, x, y, z, cx, cy, cz)
        local branch = jass.AddLightningEx("CLSB", true, x + sx, y + sy, z + 12, cx, cy, cz)
        assert(primary and primary ~= 0 and branch and branch ~= 0, "Lightning creation failed")
        jass.SetLightningColor(primary, 0.38, 0.74, 1, 0.72)
        jass.SetLightningColor(branch, 0.10, 0.42, 1, 0.27)
        strands[index] = {primary = primary, branch = branch}
    end
    report("ARC START " .. #strands)

    timer.after(0.22, function()
        field.effect(flashModel, cx, cy)
        local flare = jass.AddSpecialEffect(flareModel, cx, cy)
        if flare and flare ~= 0 then
            japi.YD_SetEffectZ(flare, cz)
            japi.YD_SetEffectSize(flare, 2.35)
            timer.after(0.16, function() japi.YD_SetEffectSize(flare, 1.35) end)
            timer.after(0.39, function() jass.DestroyEffect(flare) end)
        end
        for _, strand in ipairs(strands) do
            jass.SetLightningColor(strand.primary, 0.62, 0.88, 1, 1)
            jass.SetLightningColor(strand.branch, 0.21, 0.58, 1, 0.49)
        end
        report("CENTER FLASH")
    end)
    timer.after(0.70, function()
        for _, strand in ipairs(strands) do
            jass.SetLightningColor(strand.primary, 0.28, 0.63, 1, 0.42)
            jass.SetLightningColor(strand.branch, 0.10, 0.36, 1, 0.18)
        end
    end)
    timer.after(0.92, function()
        for _, strand in ipairs(strands) do
            jass.DestroyLightning(strand.primary)
            jass.DestroyLightning(strand.branch)
        end
        playing = false
        report("ARC END")
    end)
end

JiuDou.platform.archive.settle = function() end
JiuDou.gameplay.runMode.dialog.show_root = function(callback)
    callback({category = "TRAINING", name = "训练模式", modeId = 1})
end

events.on("game.running", function(data)
    local hero = data.hero_results[1].unit
    local player = jass.GetOwningPlayer(hero)
    local x, y = 6272, -1792
    local clearing = jass.Rect(x - 680, y - 700, x + 690, y + 730)
    jass.EnumDestructablesInRect(clearing, nil, function()
        jass.RemoveDestructable(jass.GetEnumDestructable())
    end)
    jass.RemoveRect(clearing)
    jass.SetUnitX(hero, x)
    jass.SetUnitY(hero, y)
    jass.SetUnitFacing(hero, 152)

    local fixtures = {}
    for index, point in ipairs(spokes) do
        local facing = math.deg(math.atan(-point[2], -point[1]))
        local unit = jass.CreateUnit(jass.Player(15), rawcode("nspg"), x + point[1], y + point[2], facing)
        jass.SetUnitPathing(unit, false)
        jass.SetUnitX(unit, x + point[1])
        jass.SetUnitY(unit, y + point[2])
        jass.SetUnitScale(unit, 0.88, 0.88, 0.88)
        jass.PauseUnit(unit, true)
        fixtures[index] = unit
    end
    jass.SetCameraPosition(x - 40, y + 45)
    jass.SetCameraField(jass.CAMERA_FIELD_TARGET_DISTANCE, 1450, 0)
    jass.SetCameraField(jass.CAMERA_FIELD_ANGLE_OF_ATTACK, 320, 0)
    timer.after(2, function()
        if jass.GetLocalPlayer() == player then jass.ClearTextMessages() end
    end)

    local command = jass.CreateTrigger()
    jass.TriggerRegisterPlayerChatEvent(command, player, "-arc", true)
    jass.TriggerAddAction(command, function()
        play(jass.GetUnitX(hero), jass.GetUnitY(hero))
    end)

    report("PREVIEW READY")
    for _, delay in ipairs({4, 7, 10}) do
        timer.after(delay, function()
            play(jass.GetUnitX(hero), jass.GetUnitY(hero))
        end)
    end
    timer.after(11.1, function()
        for _, unit in ipairs(fixtures) do jass.RemoveUnit(unit) end
        jass.DisplayTimedTextToPlayer(player, 0, 0, 7, "|cff80cfff输入 -arc 再播放一次电弧汇聚。|r")
    end)
end)
]=]

local selectHeroPath = gameplay .. [[selectHero\main.lua]]
local selectHero = replace(assert(archive:load_file(selectHeroPath)), "local candidates = draw_candidates(nil)", [[local candidates = draw_candidates(nil)
        if not contains_rawcode(candidates,"H0L0") then candidates[1]="H0L0" end]])
write(selectHeroPath, replace(selectHero, "start_timer(current_session)", [[start_timer(current_session)
    JiuDou.core.timer.after(0.25,function() send_pick(0,"H0L0") end)]]))
local debugPath = [[engine\drive\debug.lua]]
write(debugPath, replace(assert(archive:load_file(debugPath)), "['console'] = true", "['console'] = false"))
write("jd_lightning_preview.lua", runtime)
write("core.lua", replace(core, 'require("projects.start")', 'require("jd_lightning_preview")\nrequire("projects.start")'))
local mapInfo = assert(archive:load_file("war3map.w3i"))
if mapInfo:find([[ui\loading\LoadingScreen.mdx]], 1, true) then
    write("war3map.w3i", replace(mapInfo, [[ui\loading\LoadingScreen.mdx]], ""))
end
archive:close()

local result = assert(mpq.open({string = function() return target end}, true))
assert(result:load_file("jd_lightning_preview.lua") == runtime, "Missing preview code")
assert(result:has_file([[war3mapModel\jd_leigong_storm_impact.mdx]]), "Missing central flash model")
assert(result:has_file("war3map.j"), "Missing game script")
result:close()
print("PASS non-saving JiuDou lightning preview: " .. target)
