--- 当期外观只读取开局快照，不创建技能或改变英雄数值。
local M = {}
local j=J.Common
local palettes={
    {143,191,255},{118,228,255},{255,149,79},{255,211,93},{179,160,255},
    {132,241,152},{255,194,109},{205,132,247},{255,118,142},
}
-- 使用地图已有的常驻光环模型，避免把一次性施法特效当作环绕外观。
local rings={
    "Abilities\\Spells\\Other\\GeneralAuraTarget\\GeneralAuraTarget.mdl",
    "Abilities\\Spells\\Human\\Brilliance\\Brilliance.mdl",
    "Abilities\\Spells\\Human\\DevotionAura\\DevotionAura.mdl",
}

function M.attach(scope,unit,v)
    if not v.enabled or (v.activeCount or 0)<3 then return end
    local tag,fx
    if j.CreateTextTag and j.SetTextTagPosUnit and j.SetTextTagText and j.DestroyTextTag then
        tag=j.CreateTextTag()
        if tag and tag~=0 then
            local c=palettes[v.theme]
            j.SetTextTagText(tag,"〔"..v.title.."〕",0.018)
            j.SetTextTagColor(tag,c[1],c[2],c[3],235)
            j.SetTextTagPermanent(tag,true)
        else tag=nil end
    end
    local function update()
        local alive=j.GetUnitState(unit,j.UNIT_STATE_LIFE)>0.405
        if tag then
            j.SetTextTagVisibility(tag,alive)
            if alive then j.SetTextTagPosUnit(tag,unit,205) end
        end
        if v.activeCount>=9 and j.AddSpecialEffectTarget then
            if not alive and fx then j.DestroyEffect(fx) fx=nil end
            if alive and not fx then fx=j.AddSpecialEffectTarget(rings[(v.theme-1)%#rings+1],unit,"origin") end
        end
    end
    scope:own(function()
        if tag then j.DestroyTextTag(tag) end
        if fx then j.DestroyEffect(fx) end
    end)
    update()
    JiuDou.core.timer.every(0.15,update,scope)
end

JiuDou.publish("gameplay.event.appearance",M)
return M
