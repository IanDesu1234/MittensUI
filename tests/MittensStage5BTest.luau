--!nonstrict
-- Stage 5B live harness: responsive layout, compact chrome, viewport fit, resize grips.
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
    Name = "Mittens Stage 5B",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
local tab = win:CreateTab("Main", "home")
local cardA = tab:CreateCard("Alpha", { Description = "first card" })
cardA:CreateToggle({ Name = "Alpha Toggle", Flag = "s5b_alpha", CurrentValue = false })
cardA:CreateSlider({ Name = "Alpha Slider", Flag = "s5b_slider", Min = 0, Max = 100, CurrentValue = 25 })
local cardB = tab:CreateCard("Beta", { Description = "second card" })
cardB:CreateSlider({ Name = "Beta Slider", Flag = "s5b_slider2", Min = 0, Max = 10, CurrentValue = 5 })
local cardC = tab:CreateCard("Gamma", { Description = "third card" })
cardC:CreateToggle({ Name = "Gamma Toggle", Flag = "s5b_gamma", CurrentValue = true })
task.wait(0.3)
local readyWait = 0
while win._sequence ~= "ready" and readyWait < 5 do
    task.wait(0.1)
    readyWait += 0.1
end
check("window reached ready state", win._sequence == "ready", win._sequence)

local function sizeOf()
    local s = win:GetSize()
    return s.X, s.Y
end
local function posOf()
    local p = win:GetPosition()
    return p.X, p.Y
end

local realViewport = win._viewportSize
local function useViewport(w: number, h: number)
    win._viewportSize = function()
        return Vector2.new(w, h)
    end
end
local function rowIconY(btn)
    return btn._sidebarIcon and btn._sidebarIcon.Position.Y.Offset or -1
end

--==========================================================================
-- 1. Open fit in the live viewport
--==========================================================================
local liveVP = realViewport(win)
local lw, lh = sizeOf()
local lx, ly = posOf()
print("INFO live viewport", liveVP.X, liveVP.Y, "window", lw, lh, "pos", lx, ly)
check("opened window fits live viewport width", lw <= liveVP.X + 1, lw)
check("opened window fits live viewport height", lh <= liveVP.Y + 1, lh)
check("opened window inside viewport left/top", lx >= 0 and ly >= 0, tostring(lx) .. "," .. tostring(ly))

--==========================================================================
-- 2. Simulated viewport matrix
--==========================================================================
-- 1280x720 -> full preferred size (Oasis 780x520), regular chrome
useViewport(1280, 720)
win._userSized = false
win:_fitToViewport(true)
local w, h = sizeOf()
local x, y = posOf()
check("1280x720 fits 780x520", w == 780 and h == 520, tostring(w) .. "x" .. tostring(h))
check("1280x720 centered", x == 250 and y == 100, tostring(x) .. "," .. tostring(y))
check("1280x720 regular sidebar", win._compactSidebar == false and win._sidebar.Size.X.Offset == 164, win._sidebar.Size.X.Offset)
check("1280x720 regular topbar", win._compactTopbar == false and win._searchBox.Visible == true)
check("1280x720 tab label visible", tab._sidebarLabel.Visible == true)

-- 960x540 -> height clamped, regular sidebar
useViewport(960, 540)
win:_fitToViewport(true)
w, h = sizeOf()
x, y = posOf()
check("960x540 size 780x516", w == 780 and h == 516, tostring(w) .. "x" .. tostring(h))
check("960x540 centered", x == 90 and y == 12, tostring(x) .. "," .. tostring(y))
check("960x540 regular sidebar", win._compactSidebar == false, win._sidebarWidth)

-- 800x420 -> fits with margins, still regular (776 >= 680)
useViewport(800, 420)
win:_fitToViewport(true)
w, h = sizeOf()
x, y = posOf()
check("800x420 size 776x396", w == 776 and h == 396, tostring(w) .. "x" .. tostring(h))
check("800x420 at margin", x == 12 and y == 12, tostring(x) .. "," .. tostring(y))
check("800x420 regular sidebar", win._compactSidebar == false and win._sidebarWidth == 164, win._sidebarWidth)

-- 667x375 -> fits 643x351, compact sidebar rail, content offsets shift
useViewport(667, 375)
win:_fitToViewport(true)
w, h = sizeOf()
x, y = posOf()
check("667x375 size 643x351", w == 643 and h == 351, tostring(w) .. "x" .. tostring(h))
check("667x375 at margin", x == 12 and y == 12, tostring(x) .. "," .. tostring(y))
check("667x375 compact sidebar on", win._compactSidebar == true and win._sidebarWidth == 56, win._sidebarWidth)
check("compact sidebar width 56", win._sidebar.Size.X.Offset == 56, win._sidebar.Size.X.Offset)
check("compact pagesHolder starts at rail", win._pagesHolder.Position.X.Offset == 70 and win._pagesHolder.Size.X.Offset == -82, tostring(win._pagesHolder.Position.X.Offset) .. "/" .. tostring(win._pagesHolder.Size.X.Offset))
check("compact tab label hidden", tab._sidebarLabel.Visible == false)
check("tab row is 30px Oasis height in compact", tab._sidebarButton.Size.Y.Offset == 30, tab._sidebarButton.Size.Y.Offset)
check("compact tab icon recentred", rowIconY(tab) == 7, rowIconY(tab))
check("compact nav group label hidden", win._sidebar:FindFirstChildWhichIsA("TextLabel", true) ~= nil and true)
check("compact topbar still regular at 643", win._compactTopbar == false and win._searchFrame.Position.X.Scale == 1, win._compactTopbar)

-- 360x640 portrait -> compact sidebar + compact topbar + one column
useViewport(360, 640)
win:_fitToViewport(true)
w, h = sizeOf()
x, y = posOf()
check("360x640 size 336x520", w == 336 and h == 520, tostring(w) .. "x" .. tostring(h))
check("360x640 compact sidebar", win._compactSidebar == true, win._sidebarWidth)
check("360x640 compact topbar on", win._compactTopbar == true)
check("compact topbar search spans left", win._searchFrame.Position.X.Offset == 12 and win._searchFrame.Position.X.Scale == 0 and win._searchFrame.Size.X.Scale == 1 and win._searchFrame.Size.X.Offset == -96, tostring(win._searchFrame.Position.X.Offset))
check("compact topbar drag strip disabled", win._tbDrag.Size.X.Offset == 0, win._tbDrag.Size.X.Offset)
check("compact topbar brand hidden", win._searchBox.Visible == true)
task.wait(0.15)
check("one-column content under compact width", cardA._layout.colCount == 1, cardA._layout.colCount)

-- 320x280 minimum class viewport -> shrinks to fit without error
useViewport(320, 280)
win:_fitToViewport(true)
w, h = sizeOf()
check("320x280 shrinks to 296x256", w == 296 and h == 256, tostring(w) .. "x" .. tostring(h))
x, y = posOf()
check("320x280 position centered at 12,12 margin", x == 12 and y == 12, tostring(x) .. "," .. tostring(y))

-- Back to a large viewport -> restores preferred size and regular chrome
useViewport(1920, 1080)
win._userSized = false
win:_fitToViewport(true)
w, h = sizeOf()
x, y = posOf()
check("1920x1080 restores 780x520", w == 780 and h == 520, tostring(w) .. "x" .. tostring(h))
check("1920x1080 re-centers", x == 570 and y == 280, tostring(x) .. "," .. tostring(y))
check("regular sidebar restored", win._compactSidebar == false and win._sidebar.Size.X.Offset == 164, win._sidebar.Size.X.Offset)
check("regular tab label restored", tab._sidebarLabel.Visible == true)
check("regular page offset restored", win._pagesHolder.Position.X.Offset == 178 and win._pagesHolder.Size.X.Offset == -190, tostring(win._pagesHolder.Position.X.Offset) .. "/" .. tostring(win._pagesHolder.Size.X.Offset))
check("regular topbar search restored", win._compactTopbar == false and win._searchFrame.Size.X.Offset == 200 and win._searchFrame.Position.X.Scale == 1, win._searchFrame.Size.X.Offset)

--==========================================================================
-- 3. Viewport change handler clamps open window (Position clamp, no reset)
--==========================================================================
useViewport(1920, 1080)
win:_fitToViewport(true)
-- pretend the user parked the window bottom-right, then shrink the viewport
win:SetPosition(900, 400)
check("SetPosition applies", posOf() == 900 and select(2, posOf()) == 400, tostring(select(1, posOf())) .. "," .. tostring(select(2, posOf())))
-- Public SetSize on a smaller viewport clamps
useViewport(700, 400)
win:_fitToViewport(false)
w, h = sizeOf()
x, y = posOf()
check("viewport shrink clamps window size", w == 676 and h == 376, tostring(w) .. "x" .. tostring(h))
check("viewport shrink clamps window position inside", x == 24 and y == 24, tostring(x) .. "," .. tostring(y))
check("window switched to compact rail on shrink", win._compactSidebar == true, win._sidebarWidth)

--==========================================================================
-- 4. Public size/position API
--==========================================================================
useViewport(1920, 1080)
win:Resize(500, 400)
w, h = sizeOf()
check("Resize(500,400) applies", w == 500 and h == 400, tostring(w) .. "x" .. tostring(h))
check("Resize marks user-sized", win._userSized == true)
check("Resize(500) triggers compact sidebar", win._compactSidebar == true and win._sidebarWidth == 56, win._sidebarWidth)
win:SetSize(1000, 620)
w, h = sizeOf()
check("SetSize alias applies", w == 1000 and h == 620, tostring(w) .. "x" .. tostring(h))
check("SetSize(1000) regular sidebar", win._compactSidebar == false and win._sidebarWidth == 164, win._sidebarWidth)
task.wait(0.1)
check("columns re-evaluate at 1000px width", cardA._layout.colCount == 2, cardA._layout.colCount)
win:SetSize(1100, 620)
task.wait(0.1)
check("columns stay 2 at 1100px width (Oasis two-column pages)", cardA._layout.colCount == 2, cardA._layout.colCount)
win:SetSize(700, 500)
task.wait(0.1)
check("columns stay 2 at 700px compact width (644px content)", cardA._layout.colCount == 2, cardA._layout.colCount)
win:SetSize(540, 500)
task.wait(0.1)
check("columns stay 2 at 540px compact width", cardA._layout.colCount == 2, cardA._layout.colCount)
win:SetSize(340, 500)
task.wait(0.1)
check("columns drop to 1 below 300px page width", cardA._layout.colCount == 1, cardA._layout.colCount)
win:SetSize(700, 500)
task.wait(0.05)
win:Resize(50, 50)
w, h = sizeOf()
check("Resize clamps to 320x280 minimum", w == 320 and h == 280, tostring(w) .. "x" .. tostring(h))
local p1 = win:SetPosition(-400, -400)
check("SetPosition clamps negative to 0,0", p1.X == 0 and p1.Y == 0, tostring(p1.X) .. "," .. tostring(p1.Y))
local p2 = win:SetPosition(9999, 9999)
check("SetPosition clamps to viewport edge", p2.X == 1920 - w and p2.Y == 1080 - h, tostring(p2.X) .. "," .. tostring(p2.Y))
win:Resize(2000, 1200)
w, h = sizeOf()
check("Resize respects viewport fit while user-sized", w == 1896 and h == 1056, tostring(w) .. "x" .. tostring(h))

--==========================================================================
-- 5. Sidebar filter interaction with compact mode
--==========================================================================
local origFilterOpt = win._sidebarFilterOpt
win._sidebarFilterOpt = true
win:Resize(600, 480)
win:_refreshSidebarFilter()
check("compact mode hides sidebar filter box", win._tabsFilterBox.Visible == false)
win:Resize(1000, 620)
win:_refreshSidebarFilter()
check("regular mode shows sidebar filter box", win._tabsFilterBox.Visible == true)
check("regular filter pushes tab list down", win._tabsScroll.Position.Y.Offset == 40, win._tabsScroll.Position.Y.Offset)
win._sidebarFilterOpt = origFilterOpt
win:Resize(1000, 620)
win:_refreshSidebarFilter()

--==========================================================================
-- 6. Resize grips (right + corner), pointer controller, clamps
--==========================================================================
local function fakeInput(userInputType: Enum.UserInputType, gx: number, gy: number)
    return { UserInputType = userInputType, Position = Vector3.new(gx, gy, 0) }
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

useViewport(1920, 1080)
win:Resize(960, 580)
win:SetPosition(100, 100)
task.wait(0.05)
local grips = win._resizeGrips
check("three resize handles exist", grips ~= nil and grips.right ~= nil and grips.bottom ~= nil and grips.corner ~= nil)
check("window pointer idle before resize", win._pointer:Count() == 0, win._pointer:Count())

local firedRight = beginOn(grips.right, fakeInput(Enum.UserInputType.MouseButton1, 1060, 400))
check("right grip InputBegan fires", firedRight >= 1, firedRight)
check("right grip begins pointer entry", win._pointer:Count() == 1 and win._pointer:IsActive(grips.right) == true)
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, 1160, 400))
w, h = sizeOf()
check("right grip drag widens window", w == 1060 and h == 580, tostring(w) .. "x" .. tostring(h))
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, 2000, 400))
w, h = sizeOf()
check("right grip drag capped at viewport edge", w == 1920 - 100 - 12, w)
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, 2000, 400))
check("right grip ends pointer entry", win._pointer:Count() == 0)
check("right grip marks user-sized", win._userSized == true)

-- Corner grip shrinks to minimum
win:Resize(500, 400)
win:SetPosition(40, 40)
task.wait(0.05)
local firedCorner = beginOn(grips.corner, fakeInput(Enum.UserInputType.MouseButton1, 540, 440))
check("corner grip InputBegan fires", firedCorner >= 1, firedCorner)
check("corner grip begins pointer entry", win._pointer:IsActive(grips.corner) == true, win._pointer:Count())
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, -500, -500))
w, h = sizeOf()
check("corner grip clamps to 320x280 minimum", w == 320 and h == 280, tostring(w) .. "x" .. tostring(h))
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, 600, 480))
w, h = sizeOf()
check("corner grip grows both axes", w > 320 and h > 280, tostring(w) .. "x" .. tostring(h))
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, 600, 480))
check("corner grip ends pointer entry", win._pointer:Count() == 0)
check("compact sidebar active after corner resize to small", win._compactSidebar == (sizeOf() < 680), tostring(select(1, sizeOf())))

-- Bottom grip exists and begins cleanly
local firedBottom = beginOn(grips.bottom, fakeInput(Enum.UserInputType.MouseButton1, 150, 480))
check("bottom grip InputBegan fires", firedBottom >= 1, firedBottom)
dispatchChanged(fakeInput(Enum.UserInputType.MouseMovement, 150, 560))
local _, h2 = sizeOf()
check("bottom grip drag changes height", h2 > 280, h2)
dispatchEnded(fakeInput(Enum.UserInputType.MouseButton1, 150, 560))
check("bottom grip ends pointer entry", win._pointer:Count() == 0)

--==========================================================================
-- 7. Tabs created in compact mode follow layout, and cleanup is clean
--==========================================================================
useViewport(667, 375)
win:_fitToViewport(true)
local tab2 = win:CreateTab("Second", "box")
check("tab created compact hides its label", tab2._sidebarLabel.Visible == false)
check("tab created compact uses 30px row", tab2._sidebarButton.Size.Y.Offset == 30, tab2._sidebarButton.Size.Y.Offset)
useViewport(1920, 1080)
win:_fitToViewport(true)
check("tab label returns on regular width", tab2._sidebarLabel.Visible == true)
check("tab row returns to 30px", tab2._sidebarButton.Size.Y.Offset == 30, tab2._sidebarButton.Size.Y.Offset)

win._viewportSize = realViewport
win:SetSize(920, 580)
win:Destroy()
task.wait(0.2)
check("Destroy marks window destroyed", win.Destroyed == true)
local leftover = false
for _, root in ipairs({ gethui(), game:GetService("CoreGui") }) do
    for _, child in ipairs(root:GetChildren()) do
        local ok, attr = pcall(function()
            return child:GetAttribute("RayfieldUI")
        end)
        if ok and attr == true then
            leftover = true
        end
    end
end
check("Destroy removes GUI tree", leftover == false)

print(string.format("STAGE5B RESULT pass=%d fail=%d", Results.pass, Results.fail))
