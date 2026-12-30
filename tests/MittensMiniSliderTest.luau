--!nonstrict
-- Focused live harness: slider knob z-order + movable minimized mini bar.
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

local mini = win._miniBar
check("mini bar exists", mini ~= nil)
check("mini bar starts hidden", mini.Visible == false)
win:Minimize()
check("minimize hides root", win.State == "minimized" and win._root.Visible == false)
check("minimize shows mini bar", mini.Visible == true)
check("mini bar dimensions", mini.Size.X.Offset == 256 and mini.Size.Y.Offset == 52, tostring(mini.Size))
local vp = win:_viewportSize()
local pos0 = win._miniPos
check("mini bar starts inside viewport", pos0.X >= 0 and pos0.Y >= 0 and pos0.X <= vp.X - 256 and pos0.Y <= vp.Y - 52, tostring(pos0))

local function fakeInput(t: Enum.UserInputType, x: number, y: number)
    return { UserInputType = t, Position = Vector3.new(x, y, 0) }
end
local function beginOn(inst: Instance, input: any): number
    local fired = 0
    for _, c in ipairs(getconnections(inst.InputBegan)) do
        if type(c.Function) == "function" then
            c.Function(input)
            fired += 1
        end
    end
    return fired
end
local function dispatchChanged(input: any)
    for _, entry in pairs(win._pointer._active) do
        if entry.changed then
            entry.changed(input)
        end
    end
end
local function dispatchEnded(input: any)
    for _, entry in pairs(win._pointer._active) do
        if entry.ended then
            entry.ended(input)
        end
    end
end

check("mini drag plate exposed", win._miniDrag ~= nil)
local fired = beginOn(win._miniDrag, fakeInput(Enum.UserInputType.MouseButton1, 300, 30))
check("mini drag InputBegan fires", fired >= 1, fired)
check("mini drag registers pointer entry", win._pointer:IsActive(mini) == true)
local dx = 80
local dy = 40
local targetX = math.clamp(pos0.X + dx, 0, math.max(0, vp.X - 256))
local targetY = math.clamp(pos0.Y + dy, 0, math.max(0, vp.Y - 52))
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, 300 + dx, 30 + dy))
local moved = win._miniPos
check("mini drag moves bar on X", math.abs(moved.X - targetX) < 0.01, `{moved.X} vs {targetX}`)
check("mini drag moves bar on Y", math.abs(moved.Y - targetY) < 0.01, `{moved.Y} vs {targetY}`)
check("mini bar Position follows drag", math.abs(mini.Position.X.Offset - moved.X) < 0.01 and math.abs(mini.Position.Y.Offset - moved.Y) < 0.01, tostring(mini.Position))

-- Overshoot clamps to the bottom-right corner.
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, 99999, 99999))
local right = win._miniPos
check("mini drag clamps max X", math.abs(right.X - (vp.X - 256)) < 0.01, right.X)
check("mini drag clamps max Y", math.abs(right.Y - (vp.Y - 52)) < 0.01, right.Y)
-- Undershoot clamps to the top-left corner.
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, -99999, -99999))
local left = win._miniPos
check("mini drag clamps min X/Y", left.X == 0 and left.Y == 0, tostring(left))
-- Park at a known spot.
local parkedX = math.min(140, math.max(0, vp.X - 256))
local parkedY = math.min(90, math.max(0, vp.Y - 52))
win:_setMiniBarPosition(Vector2.new(parkedX, parkedY))
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, 300, 30))
check("mini drag releases pointer entry", win._pointer:IsActive(mini) == false)
check("mini drag ended leaves position parked", math.abs(win._miniPos.X - parkedX) < 0.01 and math.abs(win._miniPos.Y - parkedY) < 0.01, tostring(win._miniPos))

win:Restore()
check("restore hides mini bar and shows root", win.State == "regular" and mini.Visible == false and win._root.Visible == true)
win:Minimize()
check("re-minimize restores parked position", math.abs(win._miniPos.X - parkedX) < 0.01 and math.abs(win._miniPos.Y - parkedY) < 0.01, tostring(win._miniPos))

-- Mini close hides both; Toggle returns to minimized bar with parked position.
local okClick = pcall(function()
    for _, c in ipairs(getconnections(win._miniClose.MouseButton1Click)) do
        if type(c.Function) == "function" then c.Function() end
    end
end)
check("mini close handler fires", okClick)
check("mini close hides bar", win.State == "hidden" and mini.Visible == false and win._root.Visible == false, win.State)
win:Toggle()
check("toggle from hidden returns mini bar", win.State == "minimized" and mini.Visible == true and win._root.Visible == false, win.State)
win:Restore()

-- Viewport shrink re-clamps the parked bar.
local realViewport = win._viewportSize
win._viewportSize = function()
    return Vector2.new(400, 320)
end
win:_fitToViewport(false)
check("viewport change clamps mini bar", win._miniPos.X <= 400 - 256 and win._miniPos.Y <= 320 - 52 and win._miniPos.X >= 0 and win._miniPos.Y >= 0, tostring(win._miniPos))
win._viewportSize = realViewport

print("MINISLIDER_RESULT", "pass=" .. Results.pass, "fail=" .. Results.fail)
getgenv().MiniSliderResults = Results
