--- 天灾降临 UIKit。
--- 套件只负责静态美术字；显示时机和计时由外部业务层负责。

local ui = UIKit("jiudou_cataclysm")
local banner = nil

local function ensure_banner()
    if banner ~= nil then
        return banner
    end
    banner = UIBackdrop("jiudou_cataclysm:banner", UIGame)
        :adaptive(true):size(0.168, 0.037)
        :relation(UI_ALIGN_CENTER, UIGame, UI_ALIGN_CENTER, 0.0, 0.225)
        :texture("cataclysm-title-v1")
    UIText("jiudou_cataclysm:title", banner)
        :relation(UI_ALIGN_CENTER, banner, UI_ALIGN_CENTER, 0, 0)
        :fontSize(13):text("|cffFFCF8B天 灾 降 临|r")
    return banner
end

function ui:show()
    UIKit("jiudou_combat"):show_boss_bar(false)
    ensure_banner():show(true)
    return true
end

function ui:hide()
    if banner ~= nil then
        banner:show(false)
    end
    UIKit("jiudou_combat"):show_boss_bar(true)
end

function ui:is_visible()
    return banner ~= nil and banner:isShow()
end
