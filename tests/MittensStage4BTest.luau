--!nonstrict
-- Stage 4B live test: overlays, tooltips, context menus, dialogs, loading,
-- command palette, keybind overlay, watermark, notifications v2, destroy.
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
local function fireClick(btn: any): boolean
    local ok, conns = pcall(getconnections, btn.MouseButton1Click)
    if not ok or type(conns) ~= "table" then
        return false
    end
    local fired = false
    for _, c in ipairs(conns) do
        if type(c.Function) == "function" then
            task.spawn(c.Function)
            fired = true
        end
    end
    return fired
end
local function findButtons(root: any): { any }
    local out = {}
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("TextButton") then
            out[#out + 1] = d
        end
    end
    return out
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
    Name = "Mittens Stage 4B",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = true,
    ConfigurationSaving = { Enabled = false },
})
local tab = win:CreateTab("Overlays", "layers")
local card = tab:CreateCard("Overlay Targets", { Description = "card desc" })
task.wait(0.2)

--==========================================================================
-- Overlay root + layers
--==========================================================================
check("settings keybind toggle exists", win._keybindOverlayToggle ~= nil)
check("commands initialized", type(win._commands) == "table" and type(win._commandOrder) == "table")

--==========================================================================
-- Tooltips
--==========================================================================
local tipBtn = card:CreateButton({ Name = "Tip Target", Callback = function() end })
check("element tooltip hook attached", tipBtn._tooltip ~= nil and type(tipBtn._tooltip.Remove) == "function")
local dyn = "Dynamic tooltip text"
local tipH = win:SetTooltip(tipBtn.Container, function() return dyn end)
check("SetTooltip returns handle", tipH ~= nil and type(tipH.Remove) == "function")

lib:_showTooltipNow("Dynamic tooltip text", Vector2.new(120, 120))
local layers = lib._overlayLayers
check("overlay layers created", layers ~= nil and layers.root ~= nil and layers.tooltip ~= nil and layers.palette ~= nil)
check("tooltip visible", lib._tooltipFrame ~= nil and lib._tooltipFrame.Visible == true)
check("tooltip text", lib._tooltipLabel.Text == "Dynamic tooltip text", lib._tooltipLabel.Text)
local wBefore = lib._tooltipFrame.Size.X.Offset
lib:_showTooltipNow("A much longer tooltip string to force a wider measured tooltip box than before", Vector2.new(120, 120))
check("tooltip measures text", lib._tooltipFrame.Size.X.Offset > wBefore, lib._tooltipFrame.Size.X.Offset)
lib:_showTooltip("Delayed tip", Vector2.new(200, 200), 0.05)
task.wait(0.12)
check("delayed tooltip shows", lib._tooltipFrame.Visible == true and lib._tooltipLabel.Text == "Delayed tip")
lib:_hideTooltip()
check("tooltip hidden", lib._tooltipFrame.Visible == false)
lib:_showTooltipNow("Theme check", Vector2.new(100, 100))
lib:ChangeTheme("Slate")
check("tooltip follows theme", lib._tooltipFrame.BackgroundColor3 == lib._theme.Elevated)
lib:ChangeTheme("Default")
lib:_hideTooltip()
tipH.Remove()
check("tooltip handle Remove", lib._tooltipFrame.Visible == false)

--==========================================================================
-- Context menu
--==========================================================================
local clicked = 0
local menu = win:ShowContextMenu({
    { Name = "First", Hint = "Ctrl+1", Callback = function() clicked += 1 end },
    { Name = "Danger Zone", Danger = true, Callback = function() end },
    { Name = "Disabled Item", Disabled = true, Callback = function() end },
    "-",
    { Name = "Last", Icon = "copy", Callback = function() end },
}, Vector2.new(200, 160))
check("context menu open", menu ~= nil and win._contextMenu == menu)
local menuButtons = findButtons(menu.Frame)
check("context menu rows built", #menuButtons == 4, #menuButtons)
local fired = fireClick(menuButtons[1])
task.wait(0.05)
check("context menu click runs callback + closes", fired and clicked == 1 and win._contextMenu == nil, clicked)
local menu2 = win:ShowContextMenu({
    { Name = "A", Callback = function() end },
    { Name = "B", Callback = function() end },
})
check("context menu reopen", menu2 ~= nil)
win:CloseContextMenu()
check("context menu closed", win._contextMenu == nil)
check("context menu with empty items returns nil", win:ShowContextMenu({}, Vector2.new(10, 10)) == nil)

local favBefore = card._favorite == true
local cardMenu = win:_showCardContextMenu(card, Vector2.new(300, 200))
check("card context menu opens", cardMenu ~= nil and win._contextMenu == cardMenu)
local cardMenuButtons = findButtons(cardMenu.Frame)
check("card context menu has 4 enabled rows", #cardMenuButtons == 4, #cardMenuButtons)
fireClick(cardMenuButtons[1])
task.wait(0.08)
check("card menu favorite toggles", (card._favorite == true) ~= favBefore)
win:CloseContextMenu()
if (card._favorite == true) ~= favBefore then
    card:SetFavorite(favBefore)
end

--==========================================================================
-- Dialog + Confirm
--==========================================================================
local confirmArgs = nil
local dialog = win:Dialog({
    Title = "Rename Profile",
    Content = "Pick a new name for this configuration.",
    Input = { Placeholder = "Profile name", Value = "alpha" },
    OnConfirm = function(value)
        confirmArgs = value
    end,
    Buttons = {
        { Name = "Cancel", Style = "default", Value = false, Cancel = true },
        { Name = "Apply", Style = "primary", Value = true, Confirm = true },
    },
})
check("dialog created", dialog ~= nil and dialog.Frame ~= nil and #win._dialogs == 1)
check("dialog GetValue initial", dialog:GetValue() == "alpha")
dialog:SetValue("beta")
dialog:SetTitle("Rename Profile v2")
dialog:SetContent("Updated body")
check("dialog SetValue/GetValue", dialog:GetValue() == "beta")
local dlgButtons = findButtons(dialog.Frame)
check("dialog buttons built", #dlgButtons == 2, #dlgButtons)
local okClick = fireClick(dlgButtons[2])
task.wait(0.25)
check("dialog confirm callback + input", okClick and confirmArgs == "beta", confirmArgs)
check("dialog closed and removed", dialog.Closed == true and dialog.Result == true and #win._dialogs == 0, dialog.Result)

local cancelResult = "unset"
local cancelCalled = false
local confirm2 = win:Confirm({
    Title = "Delete Config?",
    Content = "This cannot be undone.",
    ConfirmText = "Delete",
    CancelText = "Keep",
    ConfirmStyle = "danger",
    OnCancel = function() cancelCalled = true end,
    OnResult = function(res) cancelResult = res end,
})
local c2Buttons = findButtons(confirm2.Frame)
check("confirm buttons built", #c2Buttons == 2, #c2Buttons)
fireClick(c2Buttons[1])
task.wait(0.2)
check("confirm cancel returns false + OnCancel", confirm2.Result == false and cancelResult == false and cancelCalled == true, tostring(cancelResult))

local confirm3 = win:Confirm({ Title = "Go?", Content = "Proceed" })
confirm3:Close()
task.wait(0.2)
check("dialog Close dismisses", confirm3.Closed == true and #win._dialogs == 0)

--==========================================================================
-- Loading overlay
--==========================================================================
local load = win:LoadingOverlay({ Title = "Loading", Text = "Fetching data", Progress = 0.25 })
check("loading overlay created", load ~= nil and load.Frame ~= nil and win._loadingOverlayHandle == load)
load:SetText("Halfway")
load:SetTitle("Still loading")
load:SetProgress(0.75)
load:SetProgress(0.9)
check("loading progress accepted", load.Closed == false)
load:SetProgress(nil)
task.wait(0.1)
load:SetText("Almost done")
load:Close()
task.wait(0.25)
check("loading overlay closed", load.Closed == true and win._loadingOverlayHandle == nil)

--==========================================================================
-- Command palette
--==========================================================================
local cmdRan = 0
local cmdName = win:RegisterCommand({
    Name = "Test Command",
    Description = "Runs the test callback",
    Category = "Tests",
    Icon = "check",
    Keybind = "Ctrl+T",
    Callback = function() cmdRan += 1 end,
})
check("register command", cmdName == "Test Command" and win._commands["Test Command"] ~= nil)
check("IsCommandPaletteOpen false initially", win:IsCommandPaletteOpen() == false)
local pal = win:OpenCommandPalette("test")
check("palette open", pal ~= nil and win._palette == pal and win:IsCommandPaletteOpen() == true)
local foundIndex = nil
for i, entry in ipairs(pal._results) do
    if entry.Name == "Test Command" then
        foundIndex = i
    end
end
check("palette fuzzy finds command", foundIndex ~= nil, #pal._results)
pal.Execute(pal, foundIndex)
task.wait(0.15)
check("palette execute runs callback + closes", cmdRan == 1 and win._palette == nil and win:IsCommandPaletteOpen() == false, cmdRan)

local palEmpty = win:OpenCommandPalette("zzzzqqxx")
local populatedBefore = #palEmpty._results
palEmpty.SearchBox.Text = "favorites"
task.wait(0.15)
local hasFavorites = false
for _, entry in ipairs(palEmpty._results) do
    if entry.Name == "Open Favorites" then
        hasFavorites = true
    end
end
check("palette filter updates live", populatedBefore == 0 and hasFavorites, #palEmpty._results)
check("palette has built-in entries", #win:_collectPaletteEntries() >= 5)
win:CloseCommandPalette()
check("palette closes", win._palette == nil)
check("unregister command", win:UnregisterCommand("Test Command") == true and win._commands["Test Command"] == nil)
check("unregister missing returns false", win:UnregisterCommand("Test Command") == false)

--==========================================================================
-- Keybind overlay
--==========================================================================
local kb = card:CreateKeybind({ Name = "Test Action Key", CurrentKeybind = "Q", Callback = function() end })
task.wait(0.05)
check("toggle overlay on", (function()
    win:SetKeybindOverlay(true)
    return win._keybindOverlay ~= nil and win._keybindOverlayOn == true
end)())
task.wait(0.05)
local collected = win:_collectKeybinds()
local hasKb = false
for _, entry in ipairs(collected) do
    if entry.Name == "Test Action Key" and entry.Key ~= "None" then
        hasKb = true
    end
end
check("collect keybinds includes element", hasKb, #collected)
check("overlay rows rendered", win._keybindOverlayRows ~= nil and #win._keybindOverlayRows:GetChildren() > 0)
check("overlay count label", win._keybindOverlayCount.Text == tostring(#collected), win._keybindOverlayCount.Text)
check("snapshot Ui keybind flag", lib:_takeSnapshot(win).Ui.KeybindOverlay == true)
local snap = lib:_takeSnapshot(win)
win:SetKeybindOverlay(false)
task.wait(0.03)
check("toggle overlay off", win._keybindOverlay == nil and win._keybindOverlayOn == false)
check("snapshot reflects off", lib:_takeSnapshot(win).Ui.KeybindOverlay == false)
lib:_applySnapshot(win, snap)
task.wait(0.03)
check("snapshot restores keybind overlay", win._keybindOverlayOn == true and win._keybindOverlay ~= nil)
local toggleSilent = win._keybindOverlayToggle ~= nil and win._keybindOverlayToggle:Get() == true
check("settings toggle synced", toggleSilent)
win:SetKeybindOverlay(false)

--==========================================================================
-- Watermark
--==========================================================================
local wm = win:SetWatermark({
    Text = "MITTLENS",
    Subtext = "stage4b",
    ShowTime = true,
    ShowFps = true,
    Corner = "bottom-left",
    Icon = "zap",
})
check("watermark created", wm ~= nil and wm.Frame ~= nil and win._watermark == wm)
check("watermark corner anchoring", wm.Frame.AnchorPoint.X == 0 and wm.Frame.AnchorPoint.Y == 1 and wm.Frame.Position.X.Scale == 0 and wm.Frame.Position.X.Offset == 12 and wm.Frame.Position.Y.Scale == 1 and wm.Frame.Position.Y.Offset == -12)
task.wait(0.35)
local wmTexts = {}
for _, d in ipairs(wm.Frame:GetDescendants()) do
    if d:IsA("TextLabel") then
        wmTexts[#wmTexts + 1] = d.Text
    end
end
local joined = table.concat(wmTexts, "|")
check("watermark shows text + subtext + time + fps", string.find(joined, "MITTLENS", 1, true) ~= nil and string.find(joined, "stage4b", 1, true) ~= nil and string.find(joined, "FPS", 1, true) ~= nil and string.find(joined, ":", 1, true) ~= nil, joined)
local wmWidth = wm.Frame.Size.X.Offset
wm:SetSubtext("much longer subtext that widens the watermark")
check("watermark resizes on subtext", wm.Frame.Size.X.Offset > wmWidth, wm.Frame.Size.X.Offset)
wm:SetText("X")
check("watermark stays valid", wm.Closed == false and wm.Frame.Parent ~= nil)
wm:Close()
task.wait(0.05)
check("watermark closed", win._watermark == nil and wm.Closed == true)
local wm2 = win:SetWatermark("Plain string")
check("watermark string form", wm2 ~= nil)
check("watermark replaced", win:SetWatermark(nil) == nil and win._watermark == nil)

--==========================================================================
-- Notifications v2
--==========================================================================
lib:ClearNotificationHistory()
check("history cleared", #lib:GetNotificationHistory() == 0)

local n1 = lib:Notify({ Title = "Build ok", Content = "Compiled clean", Type = "success", Duration = 0 })
check("notify active", n1 ~= nil and n1.Card ~= nil and #lib._notifActive == 1)
check("notify type styling", n1.Type == "success" and n1._colorKey == "Success" and n1._titleLabel.Text == "Build ok")
local hist = lib:GetNotificationHistory()
check("history records notify", #hist == 1 and hist[1].Title == "Build ok" and hist[1].Type == "success", #hist)

local n1b = lib:Notify({ Id = n1.Id, Title = "Build updated", Content = "Now with errors", Type = "error", Progress = 0.5 })
check("update by Id returns same handle", n1b == n1)
check("update by Id applies fields", n1.Title == "Build updated" and n1.Content == "Now with errors" and n1._colorKey == "Danger" and n1._titleLabel.Text == "Build updated" and n1._contentLabel.Text == "Now with errors")
check("update by Id keeps one history entry", #lib:GetNotificationHistory() == 1 and lib:GetNotificationHistory()[1].Title == "Build updated", #lib:GetNotificationHistory())
n1:SetProgress(0.85)
check("SetProgress number", n1.Progress == 0.85 and n1.Indeterminate == false)
n1:SetProgress(true)
task.wait(0.05)
check("SetProgress indeterminate", n1.Indeterminate == true)
n1:SetProgress(false)
check("SetProgress false hides", n1.Progress == nil and n1.Indeterminate == false)
n1:SetType("warning")
check("SetType live", n1._colorKey == "Warning")

local dismissedCb = 0
n1.OnDismiss = function() dismissedCb += 1 end
n1:Dismiss()
task.wait(0.3)
check("dismiss removes active + byId", #lib._notifActive == 0 and lib._notifById[n1.Id] == nil and n1.Dismissed == true)
check("OnDismiss fired once", dismissedCb == 1, dismissedCb)

local actionRan = 0
local nAction = lib:Notify({
    Title = "Update ready",
    Content = "Restart now?",
    Type = "info",
    Duration = 0,
    Actions = {
        { Name = "Restart", Callback = function() actionRan += 1 end },
    },
})
local actionBtns = findButtons(nAction.Card)
local actionBtn = nil
for _, b in ipairs(actionBtns) do
    if b.Text == "Restart" then
        actionBtn = b
    end
end
check("notification action button exists", actionBtn ~= nil)
if actionBtn then
    fireClick(actionBtn)
    task.wait(0.3)
end
check("notification action callback + dismiss", actionRan == 1 and nAction.Dismissed == true)
lib:DismissAllNotifications()
task.wait(0.25)

-- Queue: 5 active cap, 2 queued
local qHandles = {}
for i = 1, 7 do
    qHandles[i] = lib:Notify({ Title = "Queue " .. i, Content = "Queued toast", Duration = 0 })
end
check("active capped at 5", #lib._notifActive == 5, #lib._notifActive)
check("two queued", #lib._notifQueue == 2 and qHandles[6].Queued == true and qHandles[7].Queued == true, #lib._notifQueue)
qHandles[1]:Dismiss()
task.wait(0.05)
check("queue pumps on dismiss", #lib._notifActive == 5 and #lib._notifQueue == 1 and qHandles[6].Queued == false and qHandles[6]._mounted == true)
check("queued handle can Dismiss", (function()
    qHandles[7]:Dismiss()
    return qHandles[7].Dismissed == true and #lib._notifQueue == 0
end)())
lib:DismissAllNotifications()
task.wait(0.3)
check("DismissAllNotifications clears", #lib._notifActive == 0 and #lib._notifQueue == 0)

-- History cap + clear
local oldMax = lib._notifMaxHistory
lib._notifMaxHistory = 3
for i = 1, 5 do
    local n = lib:Notify({ Title = "Hist " .. i, Type = "info", Duration = 0 })
    n:Dismiss()
end
task.wait(0.25)
local capped = lib:GetNotificationHistory()
check("history capped at max", #capped == 3 and capped[1].Title == "Hist 5", #capped)
lib._notifMaxHistory = oldMax
lib:ClearNotificationHistory()
check("history clear", #lib:GetNotificationHistory() == 0)
check("legacy string notify", (function()
    local s = lib:Notify("Simple message")
    local ok = s ~= nil and s.Content == "Simple message" and s._contentLabel.Visible == true
    s:Dismiss()
    return ok
end)())
task.wait(0.25)
lib:DismissAllNotifications()
task.wait(0.2)

--==========================================================================
-- Destroy cleanup
--==========================================================================
win:SetKeybindOverlay(true)
win:OpenCommandPalette("build")
local danglingDialog = win:Dialog({ Title = "Dangling", Content = "Should close with window" })
local danglingLoad = win:LoadingOverlay({ Text = "Busy" })
local danglingWm = win:SetWatermark({ Text = "WM" })
win:ShowContextMenu({ { Name = "Menu", Callback = function() end } }, Vector2.new(50, 50))
local danglingNotif = lib:Notify({ Title = "Still here", Duration = 0 })
check("pre-destroy overlays active", win._keybindOverlay ~= nil and win._palette ~= nil and #win._dialogs == 1 and win._contextMenu ~= nil and win._watermark ~= nil and #lib._notifActive == 1)
lib:Destroy()
task.wait(0.3)
check("window list cleared", #lib._windows == 0)
check("overlay fields cleared", win._keybindOverlay == nil and win._palette == nil and win._contextMenu == nil and win._loadingOverlayHandle == nil and win._watermark == nil and #win._dialogs == 0)
check("library overlay state cleared", lib._overlayLayers == nil and lib._tooltipFrame == nil and lib._gui == nil and #lib._notifActive == 0 and #lib._notifQueue == 0 and #lib._notifHistory == 0)
check("dialog closed by destroy", danglingDialog.Closed == true and danglingLoad.Closed == true and danglingWm.Closed == true)
local staleGui = false
for _, root in ipairs({ gethui(), game:GetService("CoreGui") }) do
    for _, child in ipairs(root:GetChildren()) do
        local ok, attr = pcall(function()
            return child:GetAttribute("RayfieldUI")
        end)
        if ok and attr == true then
            staleGui = true
        end
    end
end
check("no stale GUI after destroy", staleGui == false)
local _ = danglingNotif

print(string.format("STAGE4B RESULT pass=%d fail=%d", Results.pass, Results.fail))
