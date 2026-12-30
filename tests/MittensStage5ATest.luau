--!nonstrict
-- Stage 5A live harness: shared pointer controller.
-- Simulates pointer input by invoking the real InputBegan signal connections
-- (firesignal is a no-op in Real) and dispatching the controller's active
-- entries the same way its UserInputService listeners do.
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
    Name = "Mittens Stage 5A",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
local tab = win:CreateTab("Main", "home")
local cardA = tab:CreateCard("Alpha", { Description = "first card" })
local toggleCb = 0
cardA:CreateToggle({ Name = "Alpha Toggle", Flag = "s5_alpha", CurrentValue = false, Callback = function() toggleCb += 1 end })
local sliderCb = 0
local slider = cardA:CreateSlider({ Name = "Alpha Slider", Flag = "s5_slider", Min = 0, Max = 100, CurrentValue = 25, Callback = function() sliderCb += 1 end })
local colorCb = 0
local colorEl = cardA:CreateColorPicker({ Name = "Alpha Color", Flag = "s5_color", Color = Color3.fromRGB(80, 120, 200), Callback = function() colorCb += 1 end })
local cardB = tab:CreateCard("Beta", { Description = "second card" })
local rangeCb = 0
local range = cardB:CreateRangeSlider({ Name = "Beta Range", Flag = "s5_range", Range = { 0, 100 }, CurrentValue = { 10, 40 }, Callback = function() rangeCb += 1 end })
task.wait(0.3)
-- Let the one-time loading intro finish (it adds its own startup tweens to win._maid).
local readyWait = 0
while win._sequence ~= "ready" and readyWait < 4 do
    task.wait(0.1)
    readyWait += 0.1
end
check("window reached ready state before measurements", win._sequence == "ready", win._sequence)

local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
print("INFO viewport", vp.X, vp.Y)

local function fakeInput(userInputType: Enum.UserInputType, x: number, y: number)
    return { UserInputType = userInputType, Position = Vector3.new(x, y, 0) }
end

-- Invokes every Lua InputBegan handler on an instance with a synthetic input.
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

-- Mirrors PointerController's UIS listeners: run every active entry's handler.
local function dispatchChanged(input: any): number
    local n = 0
    for _, entry in pairs(win._pointer._active) do
        if entry.changed then
            entry.changed(input)
            n += 1
        end
    end
    return n
end
local function dispatchEnded(input: any): number
    local n = 0
    for _, entry in pairs(win._pointer._active) do
        if entry.ended then
            entry.ended(input)
            n += 1
        end
    end
    return n
end
local function maidCount(): number
    return #win._maid._tasks
end

--==========================================================================
-- 1. Controller present, idle, lazy
--==========================================================================
check("win._pointer exists", win._pointer ~= nil and type(win._pointer.Begin) == "function")
check("controller idle at rest", win._pointer:Count() == 0, win._pointer:Count())
check("controller connects lazily", win._pointer._connected == false)

--==========================================================================
-- 2. Card header drag -> move across columns -> drop
--==========================================================================
local header = cardA._header
local hx, hy = header.AbsolutePosition.X + 30, header.AbsolutePosition.Y + 12
local tasksBefore = maidCount()
local fired = beginOn(header, fakeInput(Enum.UserInputType.MouseButton1, hx, hy))
check("header InputBegan handler fired", fired >= 1, fired)
check("controller connected after first Begin", win._pointer._connected == true)
check("Begin adds exactly two maid tasks (InputChanged + InputEnded)", maidCount() == tasksBefore + 2, maidCount() - tasksBefore)
check("Begin registers active entry", win._pointer:IsActive(cardA) == true and win._pointer:Count() == 1, win._pointer:Count())

local layout = cardA._layout
local scroll = layout.scroll
check("scroll frame exists", scroll ~= nil and scroll:IsA("ScrollingFrame"))
check("drag locks the nearest scroller", scroll.ScrollingEnabled == false and win._pointer._locks[scroll] ~= nil and win._pointer._locks[scroll].count == 1)

-- Move past threshold to start the drag.
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, hx + 20, hy))
check("movement past threshold starts card drag", cardA._dragging == true)

-- Drop on the other column, near card B's top.
local bPos = cardB.frame.AbsolutePosition
local colBefore = layout:_find(cardA)
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, bPos.X + 30, bPos.Y + 14))
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, bPos.X + 30, bPos.Y + 14))
local colAfter = layout:_find(cardA)
check("drop ends drag", cardA._dragging == false and layout._dragging == nil)
check("drop clears active entry", win._pointer:Count() == 0 and win._pointer:IsActive(cardA) == false, win._pointer:Count())
check("drop unlocks the scroller", scroll.ScrollingEnabled == true and win._pointer._locks[scroll] == nil)
check("drop indicator hidden", layout.indicator.Visible == false)
check("card moved to the target column", colAfter ~= nil and colAfter ~= colBefore, tostring(colBefore) .. "->" .. tostring(colAfter))

--==========================================================================
-- 3. Ref-counted scroll locks
--==========================================================================
local ownerA = cardB.frame
local ownerB = slider._hit
local probe = cardB.frame
local okLock1 = win._pointer:Begin(ownerA, { Scroll = true })
check("Begin with Scroll=true locks scroller", okLock1 == true and scroll.ScrollingEnabled == false)
check("live owner registered", win._pointer:Count() == 1)
win._pointer:Begin(ownerA, { Scroll = true })
check("re-Begin same owner replaces entry without leaking lock", win._pointer:Count() == 1 and win._pointer._locks[scroll].count == 1, win._pointer:Count())
win._pointer:Begin(ownerB, { Scroll = true })
check("second owner shares the lock (count=2)", win._pointer:Count() == 2 and win._pointer._locks[scroll].count == 2)
win._pointer:End(ownerA)
check("first End keeps scroller locked while second owner lives", scroll.ScrollingEnabled == false and win._pointer._locks[scroll].count == 1)
win._pointer:End(ownerB)
check("last End restores scroller", scroll.ScrollingEnabled == true and win._pointer._locks[scroll] == nil and win._pointer:Count() == 0)
win._pointer:Begin(ownerA, { Scroll = true })
win._pointer:Begin(ownerB, { Scroll = true })
win._pointer:ReleaseAll()
check("ReleaseAll unlocks every scroller", scroll.ScrollingEnabled == true and win._pointer:Count() == 0)
check("lazy connect did not add more maid tasks", maidCount() == tasksBefore + 2, maidCount() - tasksBefore)

--==========================================================================
-- 4. Slider drag through the controller
--==========================================================================
local hit = slider._hit
check("slider exposes _hit", hit ~= nil)
local hp = hit.AbsolutePosition
local hw = hit.AbsoluteSize.X
local hh = hit.AbsoluteSize.Y
local cbBefore = sliderCb
beginOn(hit, fakeInput(Enum.UserInputType.MouseButton1, hp.X + hw * 0.25, hp.Y + hh * 0.5))
check("slider Begin registers active entry", win._pointer:IsActive(slider) == true and win._pointer:Count() == 1)
check("slider drag locks scroller", scroll.ScrollingEnabled == false)
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, hp.X + hw * 0.75, hp.Y + hh * 0.5))
local sv = slider:GetValue()
check("slider drag updates value", math.abs(sv - 75) <= 1, sv)
check("slider drag fires callback", sliderCb > cbBefore, sliderCb)
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, hp.X + hw * 0.75, hp.Y + hh * 0.5))
check("slider End releases entry and scroller", win._pointer:Count() == 0 and scroll.ScrollingEnabled == true)

--==========================================================================
-- 5. RangeSlider drag
--==========================================================================
local rhit = range._hit
local rp = rhit.AbsolutePosition
local rw = rhit.AbsoluteSize.X
local rh = rhit.AbsoluteSize.Y
local rcbBefore = rangeCb
beginOn(rhit, fakeInput(Enum.UserInputType.MouseButton1, rp.X + rw * 0.85, rp.Y + rh * 0.5))
check("range Begin registers active entry", win._pointer:IsActive(range) == true and win._pointer:Count() == 1)
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, rp.X + rw * 0.97, rp.Y + rh * 0.5))
local rv = range:GetValue()
check("range drag moves the high handle", type(rv) == "table" and rv[2] >= 90, type(rv) == "table" and (rv[1] .. ".." .. rv[2]) or tostring(rv))
check("range drag fires callback", rangeCb > rcbBefore, rangeCb)
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, rp.X + rw * 0.97, rp.Y + rh * 0.5))
check("range End releases entry and scroller", win._pointer:Count() == 0 and scroll.ScrollingEnabled == true)

--==========================================================================
-- 6. ColorPicker SV + hue drags
--==========================================================================
colorEl._expand()
task.wait(0.35)
local svHit = colorEl._svHit
local hueHit = colorEl._hueHit
local sp = svHit.AbsolutePosition
local ss = svHit.AbsoluteSize
local ccbBefore = colorCb
check("SV hit has rendered size after expand", ss.X > 0 and ss.Y > 0, ss.X .. "x" .. ss.Y)
beginOn(svHit, fakeInput(Enum.UserInputType.MouseButton1, sp.X + ss.X * 0.5, sp.Y + ss.Y * 0.5))
check("SV Begin registers active entry", win._pointer:IsActive(colorEl) == true and win._pointer:Count() == 1)
local c0 = colorEl:GetValue()
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, sp.X + ss.X * 0.9, sp.Y + ss.Y * 0.1))
local c1 = colorEl:GetValue()
check("SV drag changes colour", typeof(c1) == "Color3" and typeof(c0) == "Color3" and (c1.R ~= c0.R or c1.G ~= c0.G or c1.B ~= c0.B), tostring(c1))
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, sp.X + ss.X * 0.9, sp.Y + ss.Y * 0.1))
check("SV End releases entry", win._pointer:Count() == 0)
local hpos = hueHit.AbsolutePosition
local hsz = hueHit.AbsoluteSize
beginOn(hueHit, fakeInput(Enum.UserInputType.MouseButton1, hpos.X + hsz.X * 0.2, hpos.Y + hsz.Y * 0.5))
check("hue Begin registers active entry", win._pointer:IsActive(colorEl) == true)
local c2 = colorEl:GetValue()
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, hpos.X + hsz.X * 0.75, hpos.Y + hsz.Y * 0.5))
local c3 = colorEl:GetValue()
check("hue drag changes colour", typeof(c3) == "Color3" and (c3.R ~= c2.R or c3.G ~= c2.G or c3.B ~= c2.B), tostring(c3))
check("colour drags fired callbacks", colorCb > ccbBefore, colorCb)
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, hpos.X + hsz.X * 0.75, hpos.Y + hsz.Y * 0.5))
check("hue End releases entry", win._pointer:Count() == 0)

--==========================================================================
-- 7. Floating panel header drag + grip resize through the controller
--==========================================================================
cardB:PopOut()
task.wait(0.15)
local panel = cardB._panel
check("panel popped out", panel ~= nil and cardB:IsFloating() == true)
local phead = panel._header
local phPos = phead.AbsolutePosition
local pStart = panel:GetPosition()
local tasksBeforePanel = maidCount()
beginOn(phead, fakeInput(Enum.UserInputType.MouseButton1, phPos.X + 40, phPos.Y + 10))
check("panel header Begin registers active entry", win._pointer:IsActive(panel) == true and win._pointer:Count() == 1)
check("panel header drag adds no maid tasks", maidCount() == tasksBeforePanel, maidCount() - tasksBeforePanel)
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, phPos.X + 40 + 60, phPos.Y + 10 + 40))
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, phPos.X + 40 + 60, phPos.Y + 10 + 40))
task.wait(0.25)
local pMoved = panel:GetPosition()
check("panel drag moved the panel", math.abs(pMoved.X - pStart.X) > 1 or math.abs(pMoved.Y - pStart.Y) > 1, tostring(pStart) .. " -> " .. tostring(pMoved))
check("panel drag released entry", win._pointer:Count() == 0)

local grip = panel._grip
local gPos = grip.AbsolutePosition
local gW = panel:GetWidth()
beginOn(grip, fakeInput(Enum.UserInputType.MouseButton1, gPos.X + 4, gPos.Y + 4))
check("grip Begin registers active entry", win._pointer:IsActive(grip) == true and win._pointer:Count() == 1)
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, gPos.X + 4 + 60, gPos.Y + 4))
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, gPos.X + 4 + 60, gPos.Y + 4))
local gW2 = panel:GetWidth()
check("grip drag resized the panel", math.abs(gW2 - gW) > 1, tostring(gW) .. " -> " .. tostring(gW2))
check("grip drag released entry", win._pointer:Count() == 0)

panel:Destroy()
task.wait(0.05)
check("panel destroy cleaned up", cardB:IsFloating() == false and win._pointer:Count() == 0)

--==========================================================================
-- 8. Pop-out / dock cycles add no listeners to the window maid
--==========================================================================
local tasksBeforeCycles = maidCount()
for _ = 1, 3 do
    cardB:PopOut()
    task.wait(0.05)
    cardB:Dock()
    task.wait(0.05)
end
check("3 pop-out/dock cycles add no maid tasks", maidCount() == tasksBeforeCycles, maidCount() - tasksBeforeCycles)

--==========================================================================
-- 9. Destroy cleanup releases the controller's listeners
--==========================================================================
lib:Destroy()
task.wait(0.05)
check("library destroyed", lib.Destroyed == true and win.Destroyed == true)
check("window maid cleaned on destroy", win._maid._destroyed == true and #win._maid._tasks == 0)
local stale = false
for _, root in ipairs({ gethui(), game:GetService("CoreGui") }) do
    for _, child in ipairs(root:GetChildren()) do
        local ok, attr = pcall(function()
            return child:GetAttribute("RayfieldUI")
        end)
        if ok and attr == true then
            stale = true
        end
    end
end
check("no stale GUI after destroy", stale == false)

print(string.format("STAGE5A RESULT pass=%d fail=%d", Results.pass, Results.fail))
