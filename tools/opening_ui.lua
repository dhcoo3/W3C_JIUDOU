-- 只在单人 QA 副本中运行。捕获真实按钮回调并按场景调用，不模拟输入。
local j, core, api = J.Common, JiuDou.core, JiuDou.gameplay
local skill, gear = UIKit("jiudou_skill_tooltip"), UIKit("jiudou_equipment_tooltip")
local hero, done, clicks = nil, false, {}
local makeButton = UIButton
UIButton = function(key, ...)
    local control = makeButton(key, ...)
    local name = key:match("^jiudou_rogue_reward:(.*)")
    if name then
        local bind = control.onEvent
        control.onEvent = function(self, kind, ...)
            if kind == eventKind.uiLeftClick then clicks[name] = select(-1, ...) end
            return bind(self, kind, ...)
        end
    end
    return control
end
local function click(name)
    assert(clicks[name], "no action " .. name)()
end
api.runMode.dialog.show_root = function(cb)
    cb({category="PVE",name="普通模式",modeId=1,level=1})
end
core.events.on("game.running", function(data)
    hero = data.hero_results[1].unit
    j.SetUnitInvulnerable(hero, true)
    j.PauseUnit(hero, true)
    j.SelectHeroSkill(hero, ((65*256+48)*256+78)*256+49)
end)

local function show_skill()
    local text, layout = api.skill.tooltip.build_description(hero, "A0N1")
    assert(text:find("贯日箭") and text:find("冷却"))
    assert(#layout.rows >= 4)
    skill:set_text(text, layout)
    assert(skill:show() and skill:is_visible())
end

local function show_equipment()
    local piece = {
        templateId="WEAPON_1", level=1, stats={attack=21,health=180,armor=3,basicAttackBonusPercent=6},
        autoSkillId="AUTO_FLAME_BURST", passiveSkillIds={"PASSIVE_ATTACK","PASSIVE_HEALTH"},
        comboPieceId="FLAME_1", comboSetId="FLAME_HEART",
    }
    local text = api.equipment.tooltip.build_description(piece, hero)
    assert(text:find("雷火爆发") and text:find("0/3"))
    gear:set_text(text)
    assert(gear:show() and not skill:is_visible())
    skill:hide()
    assert(gear:is_visible())
end

local scenarios = {
    [2] = {"Opening", function() assert(api.evolution.main.pending(0)) end},
    [3] = {"Specialization", function() click("evolution_2") end},
    [5] = {"Domains", function() click("domain_toggle") end},
    [8] = {"Skill", function() click("domain_toggle") show_skill() end},
    [11] = {"Equipment", show_equipment},
    [14] = {"Quest", function() gear:hide() api.domain.main.set_objective("追宝 · 击败金色逃兵  25秒") end},
    [16] = {"Offer", function() assert(api.rogue.main.grant_offer(0)) end},
    [19] = {"Selected", function() click("card2:button") end},
    [22] = {"Inspect", show_skill},
    [25] = {"Restored", function() skill:hide() end},
    [28] = {"Collapsed", function() click("minimize") end},
    [30] = {"Reopened", function() click("pending") end},
    [32] = {"Confirm", function() click("confirm:button") end},
    [35] = {"Relics", function()
        assert(not api.rogue.state.get_by_player_id(0).currentOffer)
        click("relic_open")
    end},
    [36] = {"Tracking", function() click("relic_track") end},
}
core.events.on("pve.tick", function(c)
    if not hero or done then return end
    local scene = scenarios[c.elapsed]
    if scene then
        local ok, err = pcall(scene[2])
        if not ok then
            done = true
            JDTestLog("FAIL " .. scene[1] .. " " .. tostring(err))
            JDTestLog("END SCENARIO failures=1")
            return
        end
        JDTestLog("SCENE " .. scene[1])
    elseif c.elapsed >= 38 then
        done = true
        JDTestLog("END SCENARIO failures=0")
    end
end,-25)
