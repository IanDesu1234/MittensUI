--!nonstrict
-- Focused live harness: slider knob z-order, fixed top-centre mini bar,
-- and main window drag (no jump, cursor-accurate, clamped on screen).
local Results = { pass = 0, fail = 0 }
local function check(name: string, cond: any, detail: any?)
    if cond then
        Results.pass += 1
        print("PASS", name, detail ~= nil and tostring(detail) or "")
    else
        Results.fail += 1
        print("FAIL", name, detail ~= nil and tostring(detail) or "")
    end
end

for _, root in ipairs({ gethui(), game:GetService("CoreGui") }) do
    for _, child in ipairs(root:GetChildren()) do
        local ok, attr = pcall(function()
            return child:GetAttribute("RayfieldUI")
        end)
        if ok and attr == true then
            child:Destroy()
        end
    end
end

local lib = loadstring(readfile("MittensUI.luau"), "@MittensUI")()
local win = lib:CreateWindow({
    Name = "Mittens Mini Slider",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
local tab = win:CreateTab("Main", "home")
local card = tab:CreateCard("Sliders")
local slider = card:CreateSlider({ Name = "Walk Speed", Range = { 0, 100 }, Increment = 5, CurrentValue = 64 })
local range = card:CreateRangeSlider({ Name = "Range", Range = { 0, 100 }, Increment = 5, CurrentValue = { 20, 70 } })
task.wait(0.4)
local readyWait = 0
while win._sequence ~= "ready" and readyWait < 4 do
    task.wait(0.1)
    readyWait += 0.1
end
check("window ready", win._sequence == "ready", win._sequence)

local function handlesOf(el: any): { any }
    local out = {}
    for _, d in ipairs(el.Container:GetDescendants()) do
        if d:IsA("Frame") and d.Size == UDim2.fromOffset(12, 12) then
            table.insert(out, d)
        end
    end
    return out
end

local sHandles = handlesOf(slider)
local rHandles = handlesOf(range)
check("slider has one knob", #sHandles == 1, #sHandles)
check("range slider has two knobs", #rHandles == 2, #rHandles)
if #sHandles == 1 then
    check("slider knob draws above hit subtree", sHandles[1].ZIndex > slider._hit.ZIndex, `{sHandles[1].ZIndex}>{slider._hit.ZIndex}`)
    check("slider knob z above track levels", sHandles[1].ZIndex > 10, sHandles[1].ZIndex)
end
for i, h in ipairs(rHandles) do
    check("range knob " .. i .. " draws above hit subtree", h.ZIndex > range._hit.ZIndex, `{h.ZIndex}>{range._hit.ZIndex}`)
end

-- =====================================================================
-- Mini bar: pinned top-centre, no drag affordance.
-- =====================================================================
local mini = win._miniBar
local MINI_W, MINI_H = 256, 52
check("mini bar exists", mini ~= nil)
check("mini bar starts hidden", mini.Visible == false)
check("mini bar has no drag plate", win._miniDrag == nil, tostring(win._miniDrag))

local function assertCenteredTop(label: string, vp: Vector2)
    task.wait()
    local guiOrigin = mini.Parent.AbsolutePosition
    local abs = mini.AbsolutePosition
    local wantX = math.floor((vp.X - MINI_W) / 2)
    check(label .. " X centred", math.abs(mini.Position.X.Offset - wantX) <= 1, `{mini.Position.X.Offset} vs {wantX}`)
    check(label .. " rendered X centred", math.abs((abs.X - guiOrigin.X) - wantX) <= 1, `{abs.X - guiOrigin.X} vs {wantX}`)
    check(label .. " offset Y is 0", mini.Position.Y.Offset == 0, mini.Position.Y.Offset)
    check(label .. " renders at GUI top edge", math.abs(abs.Y - guiOrigin.Y) <= 0.01, `{abs.Y} vs {guiOrigin.Y}`)
    check(label .. " size 256x52", mini.Size == UDim2.fromOffset(MINI_W, MINI_H), tostring(mini.Size))
end

local realViewport = win._viewportSize
local vpNow = win:_viewportSize()
win:Minimize()
check("minimize hides root", win.State == "minimized" and win._root.Visible == false)
check("minimize shows mini bar", mini.Visible == true)
assertCenteredTop("mini bar centered top", vpNow)

local subText = ""
for _, d in ipairs(mini:GetDescendants()) do
    if d:IsA("TextLabel") and d.Text == "Minimized" then
        subText = d.Text
    end
end
check("mini bar subtitle shows Minimized", subText == "Minimized", subText)

win:Restore()
check("restore hides mini bar and shows root", win.State == "regular" and mini.Visible == false and win._root.Visible == true)

-- Viewport change while minimized re-pins the bar to the new top-centre.
win:Minimize()
local narrow = Vector2.new(400, 320)
win._viewportSize = function()
    return narrow
end
win:_fitToViewport(false)
assertCenteredTop("mini bar recentres on viewport shrink", narrow)
win._viewportSize = realViewport
win:_fitToViewport(true)
assertCenteredTop("mini bar recentres on viewport restore", vpNow)
win:Restore()

-- =====================================================================
-- Main window drag: no mouse-down jump, 1:1 cursor tracking, on-screen clamp.
-- =====================================================================
local root = win._root
local gui = root.Parent
win:_fitToViewport(true)
task.wait()
local startOffset = Vector2.new(root.Position.X.Offset, root.Position.Y.Offset)
local startAbs = root.AbsolutePosition
local parentAbs = gui.AbsolutePosition
local renderedSize = root.AbsoluteSize

local function fakeInput(t: Enum.UserInputType, x: number, y: number)
    return { UserInputType = t, Position = Vector3.new(x, y, 0) }
end

local function beginOn(inst: any, input: any): number
    local fired = 0
    for _, c in ipairs(getconnections(inst.InputBegan)) do
        if type(c.Function) == "function" then
            c.Function(input)
            fired += 1
        end
    end
    return fired
end

local function expectedOffset(originOffset: Vector2, originInput: Vector2, input: Vector2): Vector2
    local vp = win:_viewportSize()
    local maxX = math.max(0, vp.X - renderedSize.X)
    local maxY = math.max(0, vp.Y - renderedSize.Y)
    return Vector2.new(
        math.clamp(originOffset.X + (input.X - originInput.X), 0, maxX),
        math.clamp(originOffset.Y + (input.Y - originInput.Y), 0, maxY)
    )
end

check("topbar drag strip exposed", win._tbDrag ~= nil)
local fired = beginOn(win._tbDrag, fakeInput(Enum.UserInputType.MouseButton1, 300, 30))
local entry = win._pointer._active[win._tbDrag]
check("main drag InputBegan fires", fired >= 1, fired)
check("main drag registers pointer entry", win._pointer:IsActive(win._tbDrag) == true)
check(
    "mouse-down does not move window",
    root.Position.X.Offset == startOffset.X and root.Position.Y.Offset == startOffset.Y,
    tostring(root.Position)
)

local originInput = Vector2.new(300, 30)
local targetInput = Vector2.new(370, 70)
local want = expectedOffset(startOffset, originInput, targetInput)
if entry and entry.changed then
    entry.changed(fakeInput(Enum.UserInputType.MouseMovement, targetInput.X, targetInput.Y))
end
local movedOffset = Vector2.new(root.Position.X.Offset, root.Position.Y.Offset)
check("main drag tracks cursor X", math.abs(movedOffset.X - want.X) < 0.01, `{movedOffset.X} vs {want.X}`)
check("main drag tracks cursor Y", math.abs(movedOffset.Y - want.Y) < 0.01, `{movedOffset.Y} vs {want.Y}`)
local movedAbs = root.AbsolutePosition
local expectAbsDelta = Vector2.new(want.X - startOffset.X, want.Y - startOffset.Y)
check(
    "window moves with cursor absolute delta",
    math.abs((movedAbs.X - startAbs.X) - expectAbsDelta.X) < 0.01 and math.abs((movedAbs.Y - startAbs.Y) - expectAbsDelta.Y) < 0.01,
    `{movedAbs.X - startAbs.X},{movedAbs.Y - startAbs.Y} vs {expectAbsDelta.X},{expectAbsDelta.Y}`
)

-- Overshoot past bottom-right stays fully on screen.
if entry and entry.changed then
    entry.changed(fakeInput(Enum.UserInputType.MouseMovement, 99999, 99999))
end
local vp = win:_viewportSize()
local atMax = Vector2.new(root.Position.X.Offset, root.Position.Y.Offset)
check(
    "drag overshoot clamps right edge on screen",
    math.abs(atMax.X - math.max(0, vp.X - renderedSize.X)) <= 1,
    `{atMax.X} vs {vp.X - renderedSize.X}`
)
check(
    "drag overshoot clamps bottom edge on screen",
    math.abs(atMax.Y - math.max(0, vp.Y - renderedSize.Y)) <= 1,
    `{atMax.Y} vs {vp.Y - renderedSize.Y}`
)

-- Undershoot past top-left clamps to offset 0,0, which renders at the GUI's top-left.
if entry and entry.changed then
    entry.changed(fakeInput(Enum.UserInputType.MouseMovement, -99999, -99999))
end
local atMin = root.AbsolutePosition
check(
    "drag undershoot clamps to top-left corner",
    math.abs(root.Position.X.Offset) < 0.01 and math.abs(root.Position.Y.Offset) < 0.01,
    tostring(root.Position)
)
check(
    "clamped window renders at GUI top-left",
    math.abs(atMin.X - parentAbs.X) < 0.01 and math.abs(atMin.Y - parentAbs.Y) < 0.01,
    `{atMin} vs {parentAbs}`
)

-- Release ends the drag; further movement must not move the window.
if entry then
    entry.ended(fakeInput(Enum.UserInputType.MouseButton1, 0, 0))
end
check("main drag releases pointer entry", win._pointer:IsActive(win._tbDrag) == false)
local parked = Vector2.new(root.Position.X.Offset, root.Position.Y.Offset)
if entry and entry.changed then
    entry.changed(fakeInput(Enum.UserInputType.MouseMovement, 300, 300))
end
check(
    "window stays put after drag ends",
    root.Position.X.Offset == parked.X and root.Position.Y.Offset == parked.Y,
    tostring(root.Position)
)

-- Sidebar header drag shares the same corrected path.
win:_fitToViewport(true)
task.wait()
local sbStart = Vector2.new(root.Position.X.Offset, root.Position.Y.Offset)
local sbFired = beginOn(win._sbDrag, fakeInput(Enum.UserInputType.Touch, 40, 20))
local sbEntry = win._pointer._active[win._sbDrag]
if sbEntry and sbEntry.changed then
    sbEntry.changed(fakeInput(Enum.UserInputType.Touch, 70, 45))
end
local sbWant = expectedOffset(sbStart, Vector2.new(40, 20), Vector2.new(70, 45))
check("sidebar drag strip registers", sbFired >= 1 and win._pointer:IsActive(win._sbDrag) == true)
check(
    "sidebar drag tracks touch delta",
    math.abs(root.Position.X.Offset - sbWant.X) < 0.01 and math.abs(root.Position.Y.Offset - sbWant.Y) < 0.01,
    `{root.Position.X.Offset},{root.Position.Y.Offset} vs {sbWant.X},{sbWant.Y}`
)
if sbEntry then
    sbEntry.ended(fakeInput(Enum.UserInputType.Touch, 70, 45))
end
check("sidebar drag releases pointer entry", win._pointer:IsActive(win._sbDrag) == false)

-- Mini close hides both; Toggle returns to the centred minimized bar.
win:Minimize()
local okClick = pcall(function()
    for _, c in ipairs(getconnections(win._miniClose.MouseButton1Click)) do
        if type(c.Function) == "function" then
            c.Function()
        end
    end
end)
check("mini close handler fires", okClick)
check("mini close hides bar and root", win.State == "hidden" and mini.Visible == false and win._root.Visible == false, win.State)
win:Toggle()
check("toggle from hidden returns minimized state", win.State == "minimized" and mini.Visible == true and win._root.Visible == false, win.State)
assertCenteredTop("mini bar centered after toggle", win:_viewportSize())
win:Restore()

-- Toggle keybind hides/shows the main panel only; minimized mini bar stays.
local uis = game:GetService("UserInputService")
local function pressToggleKey(): number
    local synthetic = {
        KeyCode = win.ToggleKey,
        UserInputType = Enum.UserInputType.Keyboard,
        Position = Vector3.new(0, 0, 0),
    }
    local fired = 0
    for _, c in ipairs(getconnections(uis.InputBegan)) do
        if type(c.Function) == "function" then
            local ok = pcall(c.Function, synthetic, false)
            if ok then
                fired += 1
            end
        end
    end
    return fired
end

local keyFired = pressToggleKey()
check("toggle keybind handler fires", keyFired >= 1, keyFired)
check(
    "keybind hides main window in regular state",
    win.State == "hidden" and win._root.Visible == false and mini.Visible == false,
    win.State
)
pressToggleKey()
check(
    "keybind restores main window in regular state",
    win.State == "regular" and win._root.Visible == true and mini.Visible == false,
    win.State
)

win:Minimize()
check(
    "keybind scenario starts minimized",
    win.State == "minimized" and mini.Visible == true and win._root.Visible == false,
    win.State
)
pressToggleKey()
check(
    "keybind leaves minimized gui visible",
    win.State == "minimized" and mini.Visible == true and win._root.Visible == false,
    win.State
)
pressToggleKey()
check(
    "keybind second press still leaves minimized gui visible",
    win.State == "minimized" and mini.Visible == true and win._root.Visible == false,
    win.State
)

win:Minimize()
local okMiniCloseKey = pcall(function()
    for _, c in ipairs(getconnections(win._miniClose.MouseButton1Click)) do
        if type(c.Function) == "function" then
            c.Function()
        end
    end
end)
check("mini close fires before keybind restore", okMiniCloseKey and win.State == "hidden" and mini.Visible == false)
pressToggleKey()
check(
    "keybind from mini-closed hidden shows main window",
    win.State == "regular" and win._root.Visible == true and mini.Visible == false,
    win.State
)

print("MINISLIDER_RESULT", "pass=" .. Results.pass, "fail=" .. Results.fail)
getgenv().MiniSliderResults = Results
