-- 离线走 xlik 的真实鼠标路由。直接调用按钮回调无法检测焦点被隐藏控件占用。
local function noop() end
must, pairx, PlayerLocal = assert, pairs, noop
sync, async = {must=noop}, {call=function(_, fn) fn() end}
function promise(fn, _, _, data) fn(data) end
function Pool() return {count=function() return 0 end} end
cursor = {isQuoting=function() return false end}
local cache = {}
class = {cache=function() return cache end, is=function(o) return type(o)=="table" end}
function Meta(name) return {_className=name} end
function oMeta(fields, proto) return setmetatable(fields, {__index=proto}) end
japi = {DZ_FrameShow=noop}
for _,file in ipairs({"common/datum","class/meta/array","common/eventKind","common/event",
    "common/keyboard","japi/lk","class/ui/_ui"}) do
    dofile("Build/library/"..file..".lua")
end

UIGame = {}
local frame = UI("UIBackdrop")
local function make(parent, name, x)
    local o = oMeta({_id=name,_parent=parent,_children={},_anchor={x,.3,.04,.02}},frame)
    if parent~=UIGame then parent._children[name]=o end
    return o
end
local function button(parent, name, x, click)
    local b = make(parent,name,x)
    -- UIButton 默认高亮会绑定这两个事件，点击仅在进入后接通。
    b:onEvent(eventKind.uiEnter, "lk_highlight", noop)
    b:onEvent(eventKind.uiLeave, "lk_highlight", noop)
    b:onEvent(eventKind.uiLeftClick, click or noop)
    return b
end
local function mouse(kind,x)
    japi._cursor.rx,japi._cursor.ry=x,.3
    event.asyncTrigger("mouse",kind,{rx=x,ry=.3})
end
local function hover(x) mouse(eventKind.mouseMove,x) end
local function click(x)
    hover(x)
    mouse(eventKind.mouseLeftClick,x)
end

-- 遗物入口和图鉴同属初始隐藏的父控件。图鉴还包含独立开关的页签。
local root = make(UIGame,"root",.6):show(false)
local book = make(root,"book",.4):show(false)
local page = make(book,"page",.4):show(false)
local entry = button(root,"entry",.03,function() book:show(true) page:show(true) end)
local row = button(page,"row",.4)
keyboard.onPress(9,"tab",function() book:show(false) end)
root:show(true)
for i=1,4 do
    click(.03)
    assert(book:isShow(), "entry did not reopen on pass "..i)
    hover(.2)
    hover(.4)
    assert(japi._cursor.focusUI==row, "page row did not receive hover")
    event.asyncTrigger("keyboard9",eventKind.keyboardPress,{triggerKey=9})
    assert(not book:isShow())
    hover(.2)
    hover(.03)
    assert(japi._cursor.focusUI==entry, "hidden row blocked entry after Tab")
    -- 关闭期间切换子页，不应提前注册或丢失下一次悬停。
    page:show(false):show(true)
    if i%2==0 then root:show(false):show(true) end
end
print("PASS nested UI hover, Tab, reopen, hidden page and parent toggles")

-- 两层按钮重叠时，下一候选可能在当前按钮释放焦点前已被收起。
hover(.2)
local first=button(root,"first",.5)
local second=button(root,"second",.5)
hover(.5)
local current = japi.UIFocus()
assert(current==first or current==second)
local other = current==first and second or first
other:show(false)
current:show(false)
hover(.03)
assert(japi.UIFocus()==entry, "queued hidden button stole focus")
hover(.2)
current:show(true)
other:show(true)
hover(.5)
current=japi.UIFocus()
assert(current==first or current==second)
other=current==first and second or first
current:show(false)
assert(japi.UIFocus()==other and japi._cursor.focusTo==nil, "visible button did not inherit focus")
other:show(false)
assert(japi.UIFocus()==nil, "focus was handed off twice")
print("PASS pending focus rejected for hidden buttons, handed off once for visible buttons")
