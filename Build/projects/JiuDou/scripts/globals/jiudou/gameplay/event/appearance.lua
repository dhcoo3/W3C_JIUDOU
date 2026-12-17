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

--- 为已解锁称号的英雄安装当期外观。
---@param scope table 局内外观的资源作用域
---@param unit unit 英雄句柄
---@param v {enabled:boolean, activeCount:integer, theme:integer, title:string} 活动外观快照
function M.attach(scope,unit,v)
    if not v.enabled or (v.activeCount or 0)<3 then return end
    local title="〔"..v.title.."〕"
    local c=palettes[v.theme]
    local frame=JiuDou.platform and JiuDou.platform.frame
    local releaseTitle=frame and frame.create_overhead_text(unit,"JiuDouEventTitle"..j.GetHandleId(unit),
        string.format("|cff%02x%02x%02x%s|r",c[1],c[2],c[3],title))
    if releaseTitle then scope:own(releaseTitle) end

    local tag,fx
    if not releaseTitle and j.CreateTextTag and j.SetTextTagPos and j.SetTextTagText and j.DestroyTextTag then
        tag=j.CreateTextTag()
        if tag and tag~=0 then
            j.SetTextTagText(tag,title,0.018)
            j.SetTextTagColor(tag,c[1],c[2],c[3],235)
            j.SetTextTagPermanent(tag,true)
        else tag=nil end
    end
    if not tag and v.activeCount<9 then return end

    -- 旧客户端的原生飘字从左端绘制，按六个全宽字符的宽度补偿。
    local halfTitleWidth=72
    local fallbackHeight=112
    local function update()
        local alive=j.GetUnitState(unit,j.UNIT_STATE_LIFE)>0.405
        if tag then
            j.SetTextTagVisibility(tag,alive)
            if alive then
                local flyHeight=j.GetUnitFlyHeight and j.GetUnitFlyHeight(unit) or 0
                j.SetTextTagPos(tag,j.GetUnitX(unit)-halfTitleWidth,j.GetUnitY(unit),fallbackHeight+flyHeight)
            end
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
    JiuDou.core.timer.every(tag and 0.03 or 0.15,update,scope)
end

JiuDou.publish("gameplay.event.appearance",M)
return M
