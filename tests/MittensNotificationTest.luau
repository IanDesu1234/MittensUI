--!nonstrict
-- Focused live harness: notification accent layer, type recolouring, theme
-- refresh, progress gradient, and hover border states.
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

local function colorsClose(a: Color3, b: Color3): boolean
    return math.abs(a.R - b.R) < 0.01 and math.abs(a.G - b.G) < 0.01 and math.abs(a.B - b.B) < 0.01
end

local lib = loadstring(readfile("MittensUI.luau"), "@MittensUI")()
local win = lib:CreateWindow({
    Name = "Mittens Notifications",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
    Theme = "Default",
})
local readyWait = 0
while win._sequence ~= "ready" and readyWait < 4 do
    task.wait(0.1)
    readyWait += 0.1
end
lib:ChangeTheme("Default")
task.wait(0.1)

lib:ClearNotificationHistory()
local n = lib:Notify({
    Title = "Build ok",
    Content = "Compiled clean",
    Type = "success",
    Duration = 0,
    Progress = 0.4,
})
local t = lib._theme
local success = t.Success

check("notify mounted", n ~= nil and n.Card ~= nil and n._colorKey == "Success")
local function hasLeftRail(card: any): boolean
    for _, d in ipairs(card:GetDescendants()) do
        if d:IsA("Frame") and d.Size == UDim2.new(0, 4, 1, -18) and d.Position == UDim2.fromOffset(9, 9) then
            return true
        end
    end
    return false
end
check("left rail removed", n._accentBar == nil and not hasLeftRail(n.Card))

check("type wash exists", n._wash ~= nil and n._wash.Parent == n.Card)
check("type wash is success color", colorsClose(n._wash.BackgroundColor3, success), tostring(n._wash.BackgroundColor3))
local washGrad = n._wash and n._wash:FindFirstChildOfClass("UIGradient")
check("type wash fades out", washGrad ~= nil and washGrad.Transparency.Keypoints[#washGrad.Transparency.Keypoints].Value == 1)

check("top accent strip exists", n._topStrip ~= nil and n._topStrip.Parent == n.Card)
local topGrad = n._topStrip and n._topStrip:FindFirstChildOfClass("UIGradient")
check("top accent strip gradient present", topGrad ~= nil and topGrad.Color.Keypoints[1].Value == success)

check("icon chip exists", n._iconChip ~= nil and n._iconChip.Parent == n.Card)
check("icon chip is 30x30", n._iconChip ~= nil and n._iconChip.Size == UDim2.fromOffset(30, 30), tostring(n._iconChip and n._iconChip.Size))
check("icon chip tinted success", n._iconChip ~= nil and colorsClose(n._iconChip.BackgroundColor3, success))
check("icon chip stroke exists", n._chipStroke ~= nil and n._chipStroke.Parent == n._iconChip and colorsClose(n._chipStroke.Color, success))
check("icon sits inside chip", n._iconObj ~= nil and n._iconObj.Parent == n._iconChip, tostring(n._iconObj and n._iconObj.Parent))
check("icon tinted success", n._iconObj ~= nil and (n._iconIsText and n._iconObj.TextColor3 == success or (not n._iconIsText and n._iconObj.ImageColor3 == success)))

check("card stroke exists", n._cardStroke ~= nil and n._cardStroke.Parent == n.Card)
check("card stroke tinted success", n._cardStroke ~= nil and colorsClose(n._cardStroke.Color, success:Lerp(t.Stroke, 0.35)), tostring(n._cardStroke and n._cardStroke.Color))

check("progress track visible", n._track ~= nil and n._track.Visible == true and n._track.Parent == n.Card)
check("progress track tinted success", n._track ~= nil and colorsClose(n._track.BackgroundColor3, success))
check("progress fill at 0.4", n._fill ~= nil and math.abs(n._fill.Size.X.Scale - 0.4) < 0.001, tostring(n._fill and n._fill.Size))
local fillGrad = n._fill and n._fill:FindFirstChildOfClass("UIGradient")
check("progress fill gradient present", fillGrad ~= nil and fillGrad.Color.Keypoints[1].Value == success)

check("close button is 22x22", n._closeBtn ~= nil and n._closeBtn.Size == UDim2.fromOffset(22, 22), tostring(n._closeBtn and n._closeBtn.Size))
check("close button has corner", n._closeBtn ~= nil and n._closeBtn:FindFirstChildOfClass("UICorner") ~= nil)

-- Live type switch recolours every accent surface.
n:SetType("error")
local danger = t.Danger
check("SetType updates top accent strip", colorsClose(n._topStrip.BackgroundColor3, danger) and topGrad.Color.Keypoints[1].Value == danger, tostring(n._topStrip.BackgroundColor3))
check("SetType updates wash", colorsClose(n._wash.BackgroundColor3, danger))
check("SetType updates icon chip", colorsClose(n._iconChip.BackgroundColor3, danger) and colorsClose(n._chipStroke.Color, danger))
check("SetType updates card stroke", colorsClose(n._cardStroke.Color, danger:Lerp(t.Stroke, 0.35)), tostring(n._cardStroke.Color))
check("SetType updates progress track", colorsClose(n._track.BackgroundColor3, danger))
check("SetType updates progress fill gradient", fillGrad.Color.Keypoints[1].Value == danger)
check("SetType updates indicator colour", (n._iconIsText and n._iconObj.TextColor3 == danger) or ((not n._iconIsText) and n._iconObj.ImageColor3 == danger))

-- Progress updates fill width.
n:SetProgress(0.75)
check("SetProgress resizes fill", math.abs(n._fill.Size.X.Scale - 0.75) < 0.001, tostring(n._fill.Size))

-- Hover brightens the border and marks the record hovered.
local function fire(sig: any)
    for _, c in ipairs(getconnections(sig)) do
        if type(c.Function) == "function" then
            c.Function()
        end
    end
end
fire(n.Card.MouseEnter)
check("hover marks record", n._hovered == true)
check("hover brightens stroke", math.abs(n._cardStroke.Transparency - 0.05) < 0.001, n._cardStroke.Transparency)
fire(n.Card.MouseLeave)
check("leave clears hover", n._hovered == false)
check("leave restores stroke", math.abs(n._cardStroke.Transparency - 0.30) < 0.001, n._cardStroke.Transparency)

-- Theme switch repaints accent surfaces from the new palette.
lib:ChangeTheme("Slate")
task.wait(0.1)
local slateDanger = lib._theme.Danger
check("theme switch updates top strip", colorsClose(n._topStrip.BackgroundColor3, slateDanger) and topGrad.Color.Keypoints[1].Value == slateDanger, tostring(n._topStrip.BackgroundColor3))
check("theme switch updates icon chip", colorsClose(n._iconChip.BackgroundColor3, slateDanger))
check("theme switch updates card stroke", colorsClose(n._cardStroke.Color, slateDanger:Lerp(lib._theme.Stroke, 0.35)))
lib:ChangeTheme("Default")
task.wait(0.1)
check("theme restore updates top strip", colorsClose(n._topStrip.BackgroundColor3, lib._theme.Danger) and topGrad.Color.Keypoints[1].Value == lib._theme.Danger)

lib:DismissAllNotifications()
task.wait(0.2)
lib:ClearNotificationHistory()
check("cleanup clears active + history", #lib._notifActive == 0 and #lib:GetNotificationHistory() == 0)

print("NOTIFICATION_RESULT", "pass=" .. Results.pass, "fail=" .. Results.fail)
getgenv().NotificationResults = Results
