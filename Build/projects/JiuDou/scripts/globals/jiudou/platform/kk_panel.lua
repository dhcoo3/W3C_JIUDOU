--- 自测服本地只读面板。小按钮与面板分开，折叠时不遮挡游戏。
local M, panel, toggle = {}, nil, nil
local rows = {}
local function create()
    panel = UIPlate("jd_kk:diagnostics")
    panel:texture("UI\\JiuDou\\body.blp"):size(0.298,0.275)
        :relation(UI_ALIGN_LEFT_TOP,UIGame,UI_ALIGN_LEFT_TOP,0.012,-0.100):show(false)
    for i=1,10 do
        rows[i] = UIText("jd_kk:row"..i,panel)
        rows[i]:size(0.278,0.021):relation(UI_ALIGN_TOP,panel,UI_ALIGN_TOP,0,-0.013-(i-1)*0.025):fontSize(9)
    end
    toggle = UIButton("jd_kk:toggle",UIGame)
    toggle:texture("UI\\JiuDou\\active.blp"):size(0.051,0.024)
        :relation(UI_ALIGN_LEFT_TOP,UIGame,UI_ALIGN_LEFT_TOP,0.005,-0.073):text("KK 联测"):fontSize(9)
    toggle:onEvent(eventKind.uiLeftClick,"jd_kk_fold",function()
        panel:show(not panel:isShow())
    end)
end

function M.update(s)
    if not s.test or not UIPlate then return end
    if not panel then create() end
    local month = s.month==nil and "未知" or (s.month and "生效" or "未生效")
    local lines = {
        "KK 自测  ·  九斗 1.0.1",
        "JT1PVE  "..(s.cleared and s.cleared.."/20" or "读档失败").."  "..(s.archive or "未提交"),
        "背包 "..(s.loaded==nil and "待读取" or (s.loaded and "正常" or "异常")).."  ·  月卡 "..month,
        "免费剩余 "..(s.free or "—").."  ·  英雄刷新券 "..(s.count or "—"),
        "用券  "..(s.spend or "未使用"),
        "最高通关  "..(s.room or "待上报").."  ·  "..(s.result or "未结算"),
        "本局埋点  "..#s.events.."  ·  ! 表示调用异常",
    }
    for i=1,3 do
        local first = (i-1)*3+1
        lines[7+i] = table.concat(s.events,"  ",first,math.min(#s.events,first+2))
    end
    for i,row in ipairs(rows) do row:text((i==1 and "|cfff6d48b" or "|cffc8edff")..(lines[i] or "").."|r") end
end
JiuDou.publish("platform.kkPanel", M)
return M
