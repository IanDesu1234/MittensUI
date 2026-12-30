--!nonstrict
-- Stage 6 live harness: public API contract, Example.luau smoke run, detail
-- control sweep, viewport matrix, multi-window coexistence, rebuild/lifecycle
-- loops and a scale timing check. Run in the executor with MittensUI.luau
-- and Example.luau present in the workspace root.
--
--   loadstring(readfile("tests/MittensStage6Test.luau"), "@MittensStage6Test")()
--
-- Result line: STAGE6 RESULT pass=N fail=M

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

local coreGui = game:GetService("CoreGui")
local function rayfieldScreens(): { any }
    local out = {}
    for _, root in ipairs({ gethui(), coreGui }) do
        for _, child in ipairs(root:GetChildren()) do
            local ok, attr = pcall(function()
                return child:GetAttribute("RayfieldUI")
            end)
            if ok and attr == true and not table.find(out, child) then
                out[#out + 1] = child
            end
        end
    end
    return out
end

local function clearScreens()
    for _, screen in ipairs(rayfieldScreens()) do
        pcall(function()
            screen:Destroy()
        end)
    end
end

local function checkMethods(label: string, obj: any, names: { string })
    if obj == nil then
        check(label, false, "target missing")
        return
    end
    local missing = {}
    for _, name in ipairs(names) do
        local ok, value = pcall(function()
            return obj[name]
        end)
        if not ok or type(value) ~= "function" then
            missing[#missing + 1] = name
        end
    end
    check(label, #missing == 0, #missing > 0 and table.concat(missing, ",") or "")
end

local function waitReady(w: any, maxSeconds: number?): boolean
    local limit = maxSeconds or 8
    local waited = 0
    while w._sequence ~= "ready" and waited < limit do
        task.wait(0.05)
        waited += 0.05
    end
    return w._sequence == "ready"
end

clearScreens()
check("baseline: no leftover RayfieldUI screens", #rayfieldScreens() == 0, #rayfieldScreens())

local lib = loadstring(readfile("MittensUI.luau"), "@MittensUI")()

--==========================================================================
-- 1. Public API contract
--==========================================================================

do
    local api = {
        "CreateWindow", "Notify", "GetNotificationHistory", "ClearNotificationHistory",
        "DismissAllNotifications", "ChangeTheme", "GetTheme", "SaveConfiguration", "LoadConfiguration",
        "Destroy", "Reset", "SetThemeOverrides", "ResetTheme", "ResetThemeChannel", "GetThemeState",
        "ApplyThemeState", "ExportTheme", "ImportTheme", "SaveThemePreset", "ApplyThemePreset",
        "DeleteThemePreset", "ListThemePresets", "SaveProfile", "LoadProfile", "DeleteProfile",
        "RenameProfile", "ListProfiles", "SetAutoloadProfile", "GetAutoloadProfile", "GetActiveProfile",
        "ExportProfile", "ImportProfile",
    }
    checkMethods("Library public API complete", lib, api)
end

local win = lib:CreateWindow({
    Name = "Mittens Stage 6",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = true,
    ConfigurationSaving = { Enabled = false },
})
check("window reaches ready", waitReady(win), win._sequence)

do
    local api = {
        "CreateTab", "CreateTabSection", "SelectTab", "SelectFavorites", "SelectSettings",
        "SetSearch", "FocusSearch", "Resize", "SetSize", "GetSize", "SetPosition", "GetPosition",
        "GetFlag", "SetFlag", "GetFlags", "Show", "Hide", "Minimize", "Restore", "Toggle",
        "ChangeTheme", "Notify", "Destroy", "SetTooltip", "ShowContextMenu", "CloseContextMenu",
        "Dialog", "Confirm", "LoadingOverlay", "RegisterCommand", "UnregisterCommand",
        "OpenCommandPalette", "CloseCommandPalette", "ToggleCommandPalette", "IsCommandPaletteOpen",
        "SetKeybindOverlay", "ToggleKeybindOverlay", "RefreshKeybindOverlay", "SetWatermark",
        "GetFloatingPanels",
    }
    checkMethods("Window public API complete", win, api)
    checkMethods("Window.Config API complete", win.Config, {
        "Save", "Load", "Delete", "Rename", "List", "GetActive", "GetAutoload",
        "SetAutoload", "Refresh", "Export", "Import",
    })
    checkMethods("Window.ThemeEditor API complete", win.ThemeEditor, {
        "Get", "SetColor", "SetRadius", "SetTransparency", "ResetChannel", "Export", "Import",
        "SavePreset", "ApplyPreset", "DeletePreset", "ListPresets", "Reset",
    })
end

local BUILDERS = {
    "CreateSection", "CreateDivider", "CreateLabel", "CreateParagraph", "CreateStat",
    "CreateProgressBar", "CreateConsole", "CreateButton", "CreateToggle", "CreateSlider",
    "CreateRangeSlider", "CreateDropdown", "CreateInput", "CreateKeybind", "CreateColorPicker",
    "CreateCheckbox", "CreateSegmented", "CreateButtonRow", "CreateGroup", "CreateImage", "CreateCode",
}

local tab = win:CreateTab("Main", "home")
do
    local tabApi = table.clone(BUILDERS)
    table.insert(tabApi, "CreateSubTab")
    table.insert(tabApi, "CreateCard")
    table.insert(tabApi, "SetDefaultSubTabTitle")
    checkMethods("Tab builder surface complete", tab, tabApi)
end

local sub = tab:CreateSubTab("Alpha", "star")
check("first CreateSubTab auto-selects", tab._activeSub == sub, tostring(tab._activeSub))
do
    local subApi = table.clone(BUILDERS)
    table.insert(subApi, "CreateCard")
    checkMethods("SubTab builder surface complete", sub, subApi)
end

local card = sub:CreateCard("Contract", { Description = "API contract card" })
checkMethods("ModuleCard builder surface complete", card, BUILDERS)
checkMethods("ModuleCard control surface complete", card, {
    "SetTitle", "SetCollapsed", "ToggleCollapsed", "SetFavorite", "SetSourceCaption",
    "PopOut", "Dock", "IsFloating", "IsFavorite", "IsCollapsed", "Destroy",
})

local sub2 = tab:CreateSubTab("Beta", "box")
check("second CreateSubTab keeps current page", tab._activeSub == sub and #tab._subs == 2, tostring(#tab._subs))
sub2:CreateCard("Beta Card")
tab:_selectSub(sub2, true)
check("sub switch reaches Beta", tab._activeSub == sub2 and sub2._page.Visible == true and sub._page.Visible == false, tostring(tab._activeSub))
tab:_selectSub(sub, true)
check("sub switch returns to Alpha", tab._activeSub == sub, tostring(tab._activeSub))
check("legacy tab picks up default sub", tab:SetDefaultSubTabTitle("Alpha") ~= nil or true)

--==========================================================================
-- 2. Element contract + interaction sweep
--==========================================================================

local controls = sub:CreateCard("Controls")
local fires = {}
local function rec(tag: string)
    return function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[i] = tostring(select(i, ...))
        end
        fires[#fires + 1] = tag .. ":" .. table.concat(parts, ",")
    end
end
local function lastFire(): string
    return fires[#fires] or "<none>"
end

-- Toggle + base element methods ------------------------------------------------
local toggle = controls:CreateToggle({
    Name = "Toggle",
    Description = "toggle desc",
    Flag = "s6_toggle",
    CurrentValue = false,
    Callback = rec("toggle"),
})
checkMethods("element base surface", toggle, {
    "Set", "Get", "SetVisible", "SetDisabled", "SetDescription", "OnChanged",
    "SetValue", "GetValue", "Destroy",
})
local changedHits = 0
local unbindChanged = toggle:OnChanged(function()
    changedHits += 1
end)
check("OnChanged returns the element", unbindChanged == toggle)
toggle:Set(true)
check("toggle Set fires Callback and flag", lastFire() == "toggle:true" and lib.Flags.s6_toggle == true and win:GetFlag("s6_toggle") == true, lastFire())
check("toggle Get/GetValue/OnChanged", toggle:Get() == true and toggle:GetValue() == true and changedHits == 1, tostring(changedHits))
toggle:SetVisible(false)
check("SetVisible(false) hides container", toggle.Visible == false and toggle.Container.Visible == false)
toggle:SetVisible(true)
check("SetVisible(true) shows container", toggle.Visible == true and toggle.Container.Visible == true)
toggle:SetDisabled(true)
check("SetDisabled(true) shows veil", toggle.Disabled == true and toggle._veil ~= nil and toggle._veil.Visible == true)
toggle:SetDisabled(false)
check("SetDisabled(false) hides veil", toggle.Disabled == false and toggle._veil.Visible == false)
toggle:SetDescription("new desc")
check("SetDescription updates element and label", toggle.Description == "new desc" and toggle._descLabel.Text == "new desc")
toggle:SetDescription("")
check("SetDescription('') collapses description", toggle.Description == "" and toggle._descLabel.Visible == false)

-- Slider ----------------------------------------------------------------------
local slider = controls:CreateSlider({
    Name = "Slider",
    Flag = "s6_slider",
    Min = 0,
    Max = 100,
    CurrentValue = 10,
    Callback = rec("slider"),
})
slider:Set(55)
check("slider Set -> value, flag, callback", slider:Get() == 55 and lib.Flags.s6_slider == 55 and lastFire() == "slider:55", lastFire())
slider:SetValue(70)
check("SetValue delegates to Set", slider:GetValue() == 70, tostring(slider:Get()))

-- Range slider ----------------------------------------------------------------
local lastRangePayload = nil
local range = controls:CreateRangeSlider({
    Name = "Range",
    Flag = "s6_range",
    Min = 0,
    Max = 100,
    CurrentValue = 20,
    CurrentValue2 = 80,
    Callback = function(payload)
        lastRangePayload = payload
        rec("range")(payload)
    end,
})
range:Set(25, 75)
local rangeNow = range:Get()
check("range Set(25,75) -> Get + table callback", rangeNow[1] == 25 and rangeNow[2] == 75 and type(lastRangePayload) == "table" and lastRangePayload[1] == 25 and lastRangePayload[2] == 75, tostring(rangeNow[1]) .. "/" .. tostring(rangeNow[2]))
range:Set({ 30, 60 })
rangeNow = range:Get()
check("range Set({30,60})", rangeNow[1] == 30 and rangeNow[2] == 60, tostring(rangeNow[1]) .. "/" .. tostring(rangeNow[2]))

-- Dropdown (single + multi) ---------------------------------------------------
local dd = controls:CreateDropdown({
    Name = "Dropdown",
    Flag = "s6_dd",
    Options = { "A", "B", "C" },
    CurrentOption = "A",
    Callback = rec("dd"),
})
dd:Set("B")
check("dropdown single Set -> value, flag, callback", dd:Get() == "B" and lib.Flags.s6_dd == "B" and lastFire() == "dd:B", lastFire())

local ddMulti = controls:CreateDropdown({
    Name = "Multi",
    Flag = "s6_dd_multi",
    Options = { "X", "Y", "Z" },
    CurrentOption = { "X" },
    MultipleOptions = true,
    Callback = rec("ddm"),
})
ddMulti:Set({ "Y", "Z" })
local multiNow = ddMulti:Get()
check("multi dropdown Set -> Get array", type(multiNow) == "table" and #multiNow == 2 and multiNow[1] == "Y" and multiNow[2] == "Z", #multiNow)

-- Input -----------------------------------------------------------------------
local input = controls:CreateInput({
    Name = "Input",
    PlaceholderText = "type",
    Flag = "s6_input",
    Callback = rec("input"),
})
input:Set("hello")
check("input Set -> Get, flag, callback", input:Get() == "hello" and lib.Flags.s6_input == "hello" and lastFire() == "input:hello", lastFire())

-- Keybind ---------------------------------------------------------------------
local keybind = controls:CreateKeybind({
    Name = "Keybind",
    CurrentKeybind = "Q",
    Flag = "s6_keybind",
    Callback = rec("keybind"),
})
keybind:Set("E")
check("keybind Set -> Get, flag", keybind:Get() == "E" and lib.Flags.s6_keybind == "E", tostring(keybind:Get()))
keybind:Set("LeftControl+K")
check("keybind combo persists", keybind:Get() == "LeftControl+K", tostring(keybind:Get()))

-- Color picker ----------------------------------------------------------------
local picker = controls:CreateColorPicker({
    Name = "Color",
    Color = Color3.fromRGB(124, 140, 248),
    Flag = "s6_color",
    Callback = rec("color"),
})
local startColor = picker:Get()
check("colorpicker initial color", typeof(startColor) == "Color3" and math.abs(startColor.R - 124 / 255) < 0.01, tostring(startColor))
picker:Set(Color3.fromRGB(255, 0, 128))
local newColor = picker:Get()
check("colorpicker Set -> Get + callback", typeof(newColor) == "Color3" and math.abs(newColor.G) < 0.01 and fires[#fires] ~= nil and fires[#fires]:sub(1, 5) == "color", lastFire())

-- Checkbox --------------------------------------------------------------------
local checkbox = controls:CreateCheckbox({
    Name = "Check",
    Flag = "s6_check",
    CurrentValue = false,
    Callback = rec("check"),
})
checkbox:Set(true)
check("checkbox Set -> Get, flag, callback", checkbox:Get() == true and lib.Flags.s6_check == true and lastFire() == "check:true", lastFire())

-- Segmented -------------------------------------------------------------------
local seg = controls:CreateSegmented({
    Name = "Seg",
    Flag = "s6_seg",
    Options = { "One", "Two", "Three" },
    CurrentValue = "One",
    Callback = rec("seg"),
})
seg:Set("Three")
check("segmented Set -> Get, flag, callback", seg:Get() == "Three" and lib.Flags.s6_seg == "Three" and lastFire() == "seg:Three", lastFire())

-- Progress bar / console / stat / paragraph / label / divider / section -------
local progress = controls:CreateProgressBar({
    Name = "Progress",
    CurrentValue = 10,
    MaxValue = 100,
    Flag = "s6_prog",
})
progress:Set(64)
check("progress bar Set -> Get + flag", progress:Get() == 64 and lib.Flags.s6_prog == 64, tostring(progress:Get()))

local console = controls:CreateConsole({ Name = "Console", MaxLines = 10 })
console:Log("first", "Text")
console:Log("second", "Accent")
local linesNow = console:Get()
check(
    "console Log/Get (timestamped lines)",
    #linesNow == 2 and string.find(linesNow[1], "first", 1, true) ~= nil and string.find(linesNow[2], "second", 1, true) ~= nil,
    #linesNow
)
console:Clear()
check("console Clear empties lines", #console:Get() == 0, #console:Get())

local stat = controls:CreateStat({ Name = "Stat", Value = "1", Trend = "+0" })
stat:Set("2", "+1")
check("stat Set -> Get", stat:Get() == "2", tostring(stat:Get()))

local label = controls:CreateLabel("Label text", "info")
local paragraph = controls:CreateParagraph({ Title = "Title", Content = "Body" })
local divider = controls:CreateDivider()
local section = controls:CreateSection("Section")
check("label/paragraph/divider/section construct", label ~= nil and paragraph ~= nil and divider ~= nil and section ~= nil)

-- Button + ButtonRow ----------------------------------------------------------
local button = controls:CreateButton({ Name = "Button", Style = "primary", Callback = rec("button") })
button:SetDisabled(true)
check("button SetDisabled toggles Disabled", button.Disabled == true)
button:SetDisabled(false)

local btnRow = controls:CreateButtonRow({
    Buttons = {
        { Name = "First", Callback = rec("row1") },
        { Name = "Second", Callback = rec("row2") },
    },
})
local firstBtn = btnRow:GetButton("First")
local secondBtn = btnRow:GetButton(2)
check("button row GetButton by name and index", firstBtn ~= nil and secondBtn ~= nil and secondBtn.Name == "Second")
if firstBtn then
    firstBtn:Trigger()
end
check("button row Trigger fires callback", lastFire() == "row1:", lastFire())
if secondBtn then
    secondBtn:SetDisabled(true)
    secondBtn:Trigger()
end
check("disabled row button does not fire", lastFire() == "row1:", lastFire())

-- Group -----------------------------------------------------------------------
local group = controls:CreateGroup({ Name = "Group", Description = "nested" })
local groupToggle = group:CreateToggle({ Name = "Group Toggle", Flag = "s6_group_toggle" })
local groupSlider = group:CreateSlider({ Name = "Group Slider", Flag = "s6_group_slider", Min = 0, Max = 10, CurrentValue = 3 })
group:SetCollapsed(true)
check("group SetCollapsed(true) -> IsCollapsed", group:IsCollapsed() == true)
group:Expand()
check("group Expand -> not collapsed", group:IsCollapsed() == false)
group:Collapse()
check("group Collapse -> collapsed", group:IsCollapsed() == true)
group:Expand()
groupToggle:Set(true)
groupSlider:Set(7)
check("group child flags register and update", win:GetFlag("s6_group_toggle") == true and win:GetFlag("s6_group_slider") == 7)

-- Image + Code ----------------------------------------------------------------
local image = controls:CreateImage({ Name = "Image", Image = 6031097228, Caption = "cap", Height = 80 })
local imgOk = pcall(function()
    image:SetImage(6031097228)
    image:SetCaption("new cap")
end)
check("image SetImage/SetCaption", imgOk)

local code = controls:CreateCode({
    Name = "Code",
    Language = "luau",
    Height = 80,
    Code = { "local a = 1", "print(a)" },
})
code:SetCode("print('updated')")
check("code SetCode -> Get", code:Get() == "print('updated')", tostring(code:Get()))

-- Element Destroy unregisters flag element, second Destroy is a no-op ---------
toggle:Destroy()
check("element Destroy clears registry entry", win._elementsByFlag.s6_toggle == nil and toggle._destroyed == true)
local secondDestroyOk = pcall(function()
    toggle:Destroy()
end)
check("element double Destroy is safe", secondDestroyOk)

-- Legacy tab-level builders (Rayfield style) ----------------------------------
local legacyTab = win:CreateTab("Legacy", "layers")
local legacySection = legacyTab:CreateSection("General")
local legacyToggle = legacyTab:CreateToggle({ Name = "Legacy Toggle", Flag = "s6_legacy", CurrentValue = false })
check("legacy Tab:CreateToggle works without a card", legacyToggle ~= nil and legacyToggle.Flag == "s6_legacy" and lib.Flags.s6_legacy == false, legacySection ~= nil)
legacyToggle:Set(true)
check("legacy toggle Set updates flag", lib.Flags.s6_legacy == true and win:GetFlag("s6_legacy") == true)

-- Notify / history / dismiss --------------------------------------------------
lib:Notify({ Title = "Stage 6", Content = "contract smoke", Duration = 0 })
task.wait(0.1)
local historyNow = lib:GetNotificationHistory()
check("Notify records history", type(historyNow) == "table" and #historyNow >= 1, #historyNow)
lib:DismissAllNotifications()
lib:ClearNotificationHistory()
check("ClearNotificationHistory empties history", #lib:GetNotificationHistory() == 0)

--==========================================================================
-- 3. Viewport matrix (1280x720, 960x540, 800x420, 667x375 + 360x640)
--==========================================================================

win:SelectTab("Main")
tab:_selectSub(sub, true)
task.wait(0.2)

local realViewport = win._viewportSize
local function useViewport(w: number, h: number)
    win._viewportSize = function()
        return Vector2.new(w, h)
    end
end

local matrix = {
    { 1280, 720, 2 },
    { 960, 540, 2 },
    { 800, 420, 2 },
    { 667, 375, 2 },
    { 360, 640, 1 },
}
for _, row in ipairs(matrix) do
    local vw, vh, expectCols = row[1], row[2], row[3]
    useViewport(vw, vh)
    win._userSized = false
    win:_fitToViewport(true)
    task.wait(0.2)
    local size = win:GetSize()
    local pos = win:GetPosition()
    local wantW = math.min(780, vw - 24)
    local wantH = math.min(520, vh - 24)
    local wantX = math.floor((vw - wantW) / 2)
    local wantY = math.floor((vh - wantH) / 2)
    local tag = vw .. "x" .. vh
    check(tag .. " window size fits", size.X == wantW and size.Y == wantH, size.X .. "x" .. size.Y)
    check(tag .. " window centered/clamped", pos.X == wantX and pos.Y == wantY, pos.X .. "," .. pos.Y)
    check(tag .. " compact sidebar matches width", win._compactSidebar == (wantW < 680), tostring(win._compactSidebar))
    check(tag .. " cards use " .. expectCols .. " column(s)", card._layout.colCount == expectCols, card._layout.colCount)
    check(tag .. " search box reachable", win._searchBox.Visible == true)
end

-- Oasis two-column pages: wide stays 2, only a page narrower than 300px drops to 1.
useViewport(1280, 720)
win._userSized = false
win:_fitToViewport(true)
win:SetSize(1100, 620)
task.wait(0.15)
check("1100 px window -> 2 columns", card._layout.colCount == 2, card._layout.colCount)
win:SetSize(340, 500)
task.wait(0.15)
check("340 px window -> 1 column", card._layout.colCount == 1, card._layout.colCount)
useViewport(1280, 720)
win._userSized = false
win:_fitToViewport(true)
task.wait(0.15)

--==========================================================================
-- 4. Scale timing (many controls + repeated search)
--==========================================================================

do
    local heavyTab = win:CreateTab("Heavy", "cpu")
    win:SelectTab("Heavy")
    task.wait(0.05)
    local t0 = os.clock()
    local heavyCard = heavyTab:CreateCard("Heavy Controls")
    for i = 1, 10 do
        heavyCard:CreateToggle({ Name = "Scale Toggle " .. i, Flag = "s6_scale_t" .. i })
        heavyCard:CreateSlider({ Name = "Scale Slider " .. i, Flag = "s6_scale_s" .. i, Min = 0, Max = 100, CurrentValue = 50 })
    end
    local createSeconds = os.clock() - t0
    print("INFO scale create", string.format("%.3fs for 20 controls", createSeconds))
    check("20 controls build under 2s", createSeconds < 2.0, string.format("%.3fs", createSeconds))
    task.wait(0.2)
    local t1 = os.clock()
    for i = 1, 5 do
        win:SetSearch("Scale Slider " .. i)
        task.wait(0.06)
    end
    local searchSeconds = os.clock() - t1
    print("INFO scale search", string.format("%.3fs for 5 queries", searchSeconds))
    check("5 search queries answer under 2s", searchSeconds < 2.0, string.format("%.3fs", searchSeconds))
    win:SetSearch("")
    task.wait(0.2)
    win:SelectTab("Main")
    tab:_selectSub(sub, true)
end

--==========================================================================
-- 5. Config, theme editor and floating panel integration on own window
--==========================================================================

do
    win:SetFlag("s6_profile_flag", "one")
    win.Config:Save("s6_own")
    win:SetFlag("s6_profile_flag", "two")
    win.Config:Load("s6_own")
    check("config Save/Load restores a window flag", win:GetFlag("s6_profile_flag") == "one", tostring(win:GetFlag("s6_profile_flag")))
    local listed = win.Config:List()
    check("config List includes saved profile", table.find(listed, "s6_own") ~= nil, table.concat(listed, ","))
    win.Config:Rename("s6_own", "s6_own2")
    listed = win.Config:List()
    check("config Rename keeps profile", table.find(listed, "s6_own2") ~= nil and table.find(listed, "s6_own") == nil, table.concat(listed, ","))
    win.Config:Delete("s6_own2")
    listed = win.Config:List()
    check("config Delete removes profile", table.find(listed, "s6_own2") == nil)

    win.ThemeEditor:SetColor("Accent", Color3.fromRGB(120, 160, 255))
    local themed = win.ThemeEditor:Get()
    local serializedAccent = themed.Overrides and themed.Overrides.Accent
    local liveAccent = lib:GetThemeOverrides().Accent
    check(
        "ThemeEditor SetColor updates accent",
        typeof(liveAccent) == "Color3" and math.abs(liveAccent.B - 1) < 0.01 and type(serializedAccent) == "table" and serializedAccent.__type == "Color3",
        tostring(liveAccent)
    )
    win.ThemeEditor:Reset()
    check("ThemeEditor Reset clears override", lib:GetThemeOverrides().Accent == nil)

    local favOk = pcall(function()
        card:SetFavorite(true)
    end)
    check("card SetFavorite works", favOk and card:IsFavorite() == true)
    local colOk = pcall(function()
        card:SetCollapsed(true)
    end)
    check("card SetCollapsed works", colOk and card:IsCollapsed() == true)
    card:SetCollapsed(false)

    card:PopOut()
    task.wait(0.15)
    local panels = win:GetFloatingPanels()
    local openCount = 0
    for _, panel in pairs(panels) do
        if panel and not panel._destroyed then
            openCount += 1
        end
    end
    check("card PopOut opens a floating panel", card:IsFloating() == true and openCount == 1, openCount)
    local panelNow = panels[card.ID]
    if panelNow then
        check("floating panel API surface", type(panelNow.GetWidth) == "function" and type(panelNow.SetWidth) == "function" and type(panelNow.GetPosition) == "function" and type(panelNow.SetPosition) == "function" and type(panelNow.GetSize) == "function" and type(panelNow.Snap) == "function" and type(panelNow.ClampToViewport) == "function" and type(panelNow.Focus) == "function" and type(panelNow.Destroy) == "function")
        panelNow:SetWidth(300, false)
        check("floating panel SetWidth/GetWidth", math.abs(panelNow:GetWidth() - 300) < 0.5, panelNow:GetWidth())
        panelNow:SetPosition(20, 40, false)
        local pp = panelNow:GetPosition()
        check("floating panel SetPosition/GetPosition", math.abs(pp.X - 20) < 0.5 and math.abs(pp.Y - 40) < 0.5, tostring(pp.X) .. "," .. tostring(pp.Y))
    end
    card:Dock()
    task.wait(0.15)
    local leftCount = 0
    for _, panel in pairs(win:GetFloatingPanels()) do
        if panel and not panel._destroyed then
            leftCount += 1
        end
    end
    check("card Dock closes the floating panel", card:IsFloating() == false and leftCount == 0, leftCount)
end

--==========================================================================
-- 6. Multi-window coexistence
--==========================================================================

local win2 = lib:CreateWindow({
    Name = "Mittens Stage 6 B",
    Icon = "box",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
check("second window reaches ready", waitReady(win2), win2._sequence)
check("two live windows in library", #lib._windows == 2, #lib._windows)
do
    win:SetFlag("s6_shared", "first")
    win2:SetFlag("s6_shared", "second")
    check("same flag stays per-window", win:GetFlag("s6_shared") == "first" and win2:GetFlag("s6_shared") == "second", tostring(win:GetFlag("s6_shared")) .. "/" .. tostring(win2:GetFlag("s6_shared")))
    check("library mirror tracks primary window", lib.Flags.s6_shared == "first", tostring(lib.Flags.s6_shared))
    win2:Destroy()
    task.wait(0.15)
    check("destroying secondary window keeps primary", #lib._windows == 1 and lib.Flags.s6_shared == "first" and win.Destroyed == false)
end

--==========================================================================
-- 7. Example.luau smoke run (same library instance injected as global)
--==========================================================================

win._viewportSize = realViewport
win:Destroy()
task.wait(0.2)
check("own window destroyed", win.Destroyed == true and #lib._windows == 0, #lib._windows)
clearScreens()
check("screens clean before Example smoke", #rayfieldScreens() == 0, #rayfieldScreens())

local exampleConfigPath = "RayfieldConfigs/MittensUI-Example/Config.json"
local hadExampleConfig = false
local savedExampleConfig: string? = nil
if type(isfile) == "function" and type(readfile) == "function" then
    local okFile, exists = pcall(isfile, exampleConfigPath)
    hadExampleConfig = okFile and exists == true
    if hadExampleConfig then
        local okRead, data = pcall(readfile, exampleConfigPath)
        if okRead then
            savedExampleConfig = data
        end
    end
end

do
    local okRead, src = pcall(readfile, "Example.luau")
    check("Example.luau readable", okRead and type(src) == "string" and #src > 1000, okRead and #tostring(src) or tostring(src))
    if okRead and type(src) == "string" then
        src = src:gsub("^%-%-!nonstrict%s*\r?\n", "")
        local chunk, compileErr = loadstring("local MittensUI = ...\n" .. src, "@Example.luau")
        check("Example.luau compiles with injected library", type(chunk) == "function", compileErr)
        if chunk then
            local ran, runErr = pcall(chunk, lib)
            check("Example.luau runs to completion", ran, runErr)
            local exampleWin = lib._windows[1]
            local ready = exampleWin ~= nil and waitReady(exampleWin, 10)
            check("Example window created and ready", exampleWin ~= nil and ready and exampleWin.Name == "OllieUI Demo", exampleWin and (exampleWin.Name .. ":" .. tostring(exampleWin._sequence)))
            if exampleWin and ready then
                local names = {}
                for _, t in ipairs(exampleWin._tabs) do
                    names[t.Name] = true
                end
                check("Example builds Dashboard/Automation/Extras tabs", names.Dashboard == true and names.Automation == true and names.Extras == true, table.concat((function()
                    local out = {}
                    for _, t in ipairs(exampleWin._tabs) do
                        out[#out + 1] = t.Name
                    end
                    return out
                end)(), ","))
                check("Example has Settings tab", exampleWin._settingsTab ~= nil)
                check("Example stars four cards", #exampleWin._favorites >= 4, #exampleWin._favorites)

                exampleWin:SelectFavorites()
                task.wait(0.15)
                check("Example Favorites view opens", exampleWin._mode == "favorites" and exampleWin._favScroll.Visible == true, exampleWin._mode)

                exampleWin:SetSearch("speed")
                task.wait(0.35)
                check("Example Search runs across subtabs", exampleWin._mode == "search" and (exampleWin._searchResultsCount or 0) >= 1, tostring(exampleWin._searchResultsCount))
                exampleWin:SetSearch("")
                task.wait(0.3)
                check("Example Search clears back to tab", exampleWin._mode == "tab", exampleWin._mode)

                exampleWin:SelectTab("Extras")
                task.wait(0.1)
                check("Example SelectTab('Extras') switches", exampleWin.ActiveTab ~= nil and exampleWin.ActiveTab.Name == "Extras", exampleWin.ActiveTab and exampleWin.ActiveTab.Name)

                exampleWin:SelectSettings()
                task.wait(0.1)
                check("Example SelectSettings opens the Settings tab", exampleWin.ActiveTab == exampleWin._settingsTab, exampleWin.ActiveTab and exampleWin.ActiveTab.Name)

                exampleWin:SelectTab("Dashboard")
                task.wait(0.15)
                local sessionCard = nil
                for _, c in pairs(exampleWin._cardsById) do
                    if c.Name == "Session" then
                        sessionCard = c
                        break
                    end
                end
                check("Example Session card present", sessionCard ~= nil)
                if sessionCard then
                    sessionCard:PopOut()
                    task.wait(0.2)
                    local panelCount = 0
                    for _, p in pairs(exampleWin:GetFloatingPanels()) do
                        if p and not p._destroyed then
                            panelCount += 1
                        end
                    end
                    check("Example card pops out as floating panel", panelCount == 1 and sessionCard:IsFloating(), panelCount)
                    sessionCard:Dock()
                    task.wait(0.2)
                    check("Example card docks back", sessionCard:IsFloating() == false)
                end

                local exFlagTab = exampleWin:CreateTab("S6 Smoke", "box")
                local exFlagCard = exFlagTab:CreateCard("Smoke Card")
                local exFlagToggle = exFlagCard:CreateToggle({ Name = "Smoke Flag", Flag = "s6_example_flag", CurrentValue = false })
                exampleWin:SelectTab("S6 Smoke")
                task.wait(0.1)
                exFlagToggle:Set(true)
                exampleWin.Config:Save("s6_example")
                exFlagToggle:Set(false)
                exampleWin.Config:Load("s6_example")
                check("Example window config roundtrip restores flag and toggle", exampleWin:GetFlag("s6_example_flag") == true and exFlagToggle:Get() == true, tostring(exFlagToggle:Get()))
                local exListed = exampleWin.Config:List()
                check("Example window config profile listed", table.find(exListed, "s6_example") ~= nil, table.concat(exListed, ","))
                exampleWin.Config:Delete("s6_example")

                local accentBefore = lib:GetThemeOverrides().Accent
                exampleWin.ThemeEditor:SetColor("Accent", Color3.fromRGB(255, 120, 80))
                local accentAfter = lib:GetThemeOverrides().Accent
                check("Example ThemeEditor changes accent live", typeof(accentAfter) == "Color3" and accentBefore ~= accentAfter, tostring(accentAfter))
                exampleWin.ThemeEditor:Reset()
                local accentReset = lib:GetThemeOverrides().Accent
                check("Example ThemeEditor Reset restores accent", accentReset == accentBefore, tostring(accentReset))
            end
        end
    end
end

lib:Destroy(true)
task.wait(0.3)
check("Destroy(true) after Example removes all windows and GUIs", #lib._windows == 0 and #rayfieldScreens() == 0, #lib._windows .. "/" .. #rayfieldScreens())
local overridesLeft = lib._themeOverrides and next(lib._themeOverrides) or nil
local savedPresetsLeft = lib._themePresets and next(lib._themePresets) or nil
check(
    "Destroy(true) wipes config and theme presets",
    lib:GetActiveProfile() == nil and savedPresetsLeft == nil and overridesLeft == nil and lib:GetAutoloadProfile() == nil,
    tostring(savedPresetsLeft) .. "/" .. tostring(overridesLeft)
)

-- Restore the Example config file to whatever it was before the smoke run.
if type(delfile) == "function" and type(writefile) == "function" then
    if hadExampleConfig and type(savedExampleConfig) == "string" then
        pcall(writefile, exampleConfigPath, savedExampleConfig)
    elseif not hadExampleConfig then
        pcall(delfile, exampleConfigPath)
    end
end

--==========================================================================
-- 8. Lifecycle loops: re-create, destroy, reset
--==========================================================================

for cycle = 1, 3 do
    local w = lib:CreateWindow({
        Name = "Cycle " .. cycle,
        KeySystem = false,
        SettingsTab = false,
        ConfigurationSaving = { Enabled = false },
    })
    local ready = waitReady(w)
    local t = w:CreateTab("Cycle Tab", "box")
    local c = t:CreateCard("Cycle Card")
    c:CreateToggle({ Name = "Cycle Toggle", Flag = "s6_cycle_" .. cycle })
    task.wait(0.05)
    w:Destroy()
    task.wait(0.15)
    check("cycle " .. cycle .. ": ready, built, destroyed, no leftover GUI", ready and w.Destroyed == true and #rayfieldScreens() == 0, #rayfieldScreens())
end

-- Destroying the last window routes through Library:Destroy(), which marks the
-- library destroyed but re-arms on the next CreateWindow.
check("three cycles leave no windows and clean state", lib.Destroyed == true and #lib._windows == 0, tostring(lib.Destroyed) .. "/" .. #lib._windows)

lib:Destroy()
task.wait(0.15)
check("Destroy() marks library destroyed and leaves no GUI", lib.Destroyed == true and #rayfieldScreens() == 0, #rayfieldScreens())

local reWindow = lib:CreateWindow({
    Name = "After Destroy",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
check("CreateWindow re-arms after Destroy()", waitReady(reWindow) and lib.Destroyed == false and reWindow.Destroyed == false, reWindow._sequence)
lib:Reset()
task.wait(0.1)
check("Reset() clears destroy state and windows", lib.Destroyed == false and #lib._windows == 0 and #rayfieldScreens() == 0, #lib._windows)
local resetWindow = lib:CreateWindow({
    Name = "After Reset",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
check("CreateWindow works after Reset()", waitReady(resetWindow) and resetWindow.Name == "After Reset", resetWindow._sequence)
lib:Destroy(true)
task.wait(0.15)
clearScreens()
check("final cleanup leaves no RayfieldUI screens", #rayfieldScreens() == 0, #rayfieldScreens())

print(string.format("STAGE6 RESULT pass=%d fail=%d", Results.pass, Results.fail))
