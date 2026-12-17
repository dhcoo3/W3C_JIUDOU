-- 测试用的本地 UIKit，坐标原点在左上。按 xlik 的 0.8×0.6 和 adaptive 计算矩形。
local function noop(self) return self end
local kits = {}
function UIKit(name)
    kits[name] = kits[name] or {}
    return kits[name]
end
eventKind = {uiLeftClick = 1, uiEnter = 2, uiLeave = 3}
class = {destroy = noop}
UI_ALIGN_LEFT_TOP, UI_ALIGN_TOP, UI_ALIGN_RIGHT_TOP = {0,0}, {0.5,0}, {1,0}
UI_ALIGN_LEFT_BOTTOM, UI_ALIGN_BOTTOM, UI_ALIGN_CENTER = {0,1}, {0.5,1}, {0.5,0.5}
UIGame = {left = 0, top = 0, width = 0.8, height = 0.6, isShow = function() return true end}
local mock = {scale = 1, frames = {}}
local function layout(f)
    if not f.anchor then return f end
    local p, a, b = f.relative, f.anchor, f.point
    f.left = p.left + p.width*a[1] - f.width*b[1] + f.x*(f.auto and mock.scale or 1)
    f.top = p.top + p.height*a[2] - f.height*b[2] - f.y
    return f
end
function UIBackdrop(key, parent, opts)
    local f = {opts=opts, width=0, height=0, visible=true, auto=parent.auto, fontSize=noop, textAlign=noop, alpha=noop, block=noop}
    function f:adaptive(on) self.auto=on return self end
    function f:size(w,h)
        self.width,self.height=w*(self.auto and mock.scale or 1),h
        return layout(self)
    end
    function f:relation(point,p,anchor,x,y)
        self.point,self.relative,self.anchor,self.x,self.y=point,p,anchor,x,y
        return layout(self)
    end
    function f:show(on) self.visible=on return self end
    function f:isShow() return self.visible and parent:isShow() end
    function f:isInside(x,y)
        x,y=x or japi.MouseRX(),y or japi.MouseRY()
        return self:isShow() and x>=self.left and x<=self.left+self.width
            and 0.6-y>=self.top and 0.6-y<=self.top+self.height
    end
    function f:text(v) self.value=v return self end
    function f:texture(v) self.image=v return self end
    function f:onEvent(event,id,fn)
        local prop=event==eventKind.uiEnter and "enter" or event==eventKind.uiLeave and "leave" or "click"
        self[prop]=fn or type(id)=="function" and id or nil
        return self
    end
    mock.frames[key:match("domain_(.+)$") or key] = f
    return f
end
UIText, UIButton = UIBackdrop, UIBackdrop
japi = {AssetsFont = function() return "default" end}
dofile("Build/library/common/mbstring.lua")
dofile("Build/library/common/vistring.lua")
function string.subCount(s, pattern) local _, n = s:gsub(pattern,"") return n end
for _, name in ipairs({"combat","cataclysm","hero_attributes"}) do
    dofile("Build/vendor/assets/war3mapUI/jiudou_"..name.."/main.lua")
end
return mock
