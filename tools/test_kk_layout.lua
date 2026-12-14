-- Exercise the actual UIKit definitions with inert frames, without starting Warcraft.
local kit="Build/vendor/assets/war3mapUI/jiudou_select_hero/"
local all={}
local noop=function(self) return self end
local function frame(key,parent)
    local f={key=key,parent=parent,showing=true}
    all[key]=f
    function f:size(w,h) self.w,self.h=w,h return self end
    function f:relation(_,_,_,x,y) self.x,self.y=x,y return self end
    function f:fontSize(n) self.font=n return self end
    function f:text(v) self.label=v return self end
    function f:show(ok) self.showing=ok return self end
    function f:isShow() return self.showing end
    function f:onEvent(_,_,fn) self.click=fn return self end
    f.texture,f.adaptive,f.alpha,f.esc,f.closer=noop,noop,noop,noop,noop
    return f
end
eventKind={uiLeftClick=1}
UIBackdrop,UIButton,UIText,UIPlate=frame,frame,frame,frame
UIGame={}
local ui={}
UIKit=function() return ui end
japi={AssetsFont=function() return "default" end}
dofile("Build/library/common/mbstring.lua")
dofile("Build/library/common/vistring.lua")
function string.subCount(s,pattern) local _,n=s:gsub(pattern,"") return n end
dofile(kit.."scripts/view.lua")
dofile(kit.."scripts/controls.lua")
dofile(kit.."main.lua")
assert(ui:show({onRefresh=noop,onConfirm=noop}))
ui:set_ticket_prompt(true)
ui:set_subtitle("月卡生效  ·  免费刷新 2 次  ·  刷新券 2147483647 张")
ui:set_refresh_text("使用刷新券（2147483647）")
ui:set_confirm_text("确认用券")
local v=ui._jiudouSelectHeroView
assert(v.ticketPrompt.showing and not v.detailText.showing)
assert(v.ticketPrompt.y-v.ticketPrompt.h/2>v.refreshButton.y+v.refreshButton.h/2)
assert(v.ticketPrompt.y+v.ticketPrompt.h/2<v.cards[1].normal.y-v.cards[1].normal.h/2)
JiuDou={publish=function(_,m) JiuDou.panel=m end}
dofile("Build/projects/JiuDou/scripts/globals/jiudou/platform/kk_panel.lua")
JiuDou.panel.update({test=false})
assert(not all["jd_kk:toggle"])
JiuDou.panel.update({test=true,cleared=20,count=2147483647,free=2,loaded=true,month=true,
    archive="进度已提交",room="已调用 20",result="失败 · 调用失败",spend="回执超时，待核实",
    events={"JDMODE","JDARTHAS","JDSTART","JDROGUE","JDBOSS","JDSHOP","JDTIME"}})
assert(not all["jd_kk:diagnostics"].showing)
all["jd_kk:toggle"].click()
assert(all["jd_kk:diagnostics"].showing)
for _,wh in ipairs({{1024,768},{1920,1080}}) do
    local w,h=wh[1],wh[2]
    local scale=h/0.6
    for _,f in pairs(all) do
        if f.label then
            local width=vistring.width(f.label,f.font)
            assert(width<=f.w+0.001,f.key.." overflow "..width.." / "..f.w)
        end
        if f.parent==v.root then
            assert((math.abs(f.x)+f.w/2)*scale<=w/2,f.key)
            assert((math.abs(f.y+v.root.y)+f.h/2)*scale<=h/2,f.key)
        end
    end
    print("PASS layout simulation",w,h,"ticket, controls, card bounds, panel text")
end
ui:set_ticket_prompt(false)
assert(not v.ticketPrompt.showing and v.detailText.showing)
