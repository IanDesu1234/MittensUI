--!nonstrict
--[[
    Example.luau — feature tour for MittensUI.luau (OllieUI / Sapphire, modular build)

    Loading options:
      1. ModuleScript:  local Library = require(script.Parent.MittensUI)
      2. Executor + file: keep both files in the same folder, then run this script
                          (loadMittens below reads "MittensUI.luau" from the workspace)
      3. Remote:        local Library = loadstring(game:HttpGet("https://your.host/MittensUI.luau"))()

    What this tour touches:
      - Module Cards in a responsive 2/3-column masonry grid (drag by header)
      - Sub-Tabs with the pill strip (Dashboard -> Overview / Live Tools)
      - Favorites (star cards, open the sidebar Favorites view)
      - Floating panels (pop-out icon on a card header; stays up while hidden)
      - Live Theme Editor + Configuration + Interface cards in Settings
      - Top "Search features" box filtering cards across tabs and highlighting controls
        (searches titles, descriptions, tab/sub-tab names and controls; Ctrl+F focus, Esc clear)
      - Sidebar tab filter (auto with more than 6 tabs, or SidebarFilter = true) and CreateTabSection captions
      - Named Config profiles with layout, favorites, theme and floating positions
]]

local function loadMittens(): any
    if type(MittensUI) == "table" and type((MittensUI :: any).CreateWindow) == "function" then
        return MittensUI
    end
    if type(Rayfield) == "table" and type((Rayfield :: any).CreateWindow) == "function" then
        return Rayfield
    end
    if type(readfile) == "function" and type(loadstring) == "function" then
        for _, path in ipairs({ "MittensUI.luau", "Rayfield.luau", "UI LIBRARY/MittensUI.luau" }) do
            local ok, src = pcall(readfile, path)
            if ok and type(src) == "string" and #src > 0 then
                local chunk, err = loadstring(src, "@MittensUI.luau")
                if not chunk then
                    error(`MittensUI.luau failed to compile: {tostring(err)}`)
                end
                return chunk()
            end
        end
    end
    error("MittensUI.luau not found — require it as a ModuleScript, readfile it beside this script, or load it with loadstring(game:HttpGet(url))()")
end

local Library = loadMittens()
local Players = game:GetService("Players")

--==================================================================================
-- Window: loading screen, config persistence, Settings tab (Theme Editor built in)
--==================================================================================

local Window = Library:CreateWindow({
    Name = "OllieUI Demo",
    Icon = "zap", -- Lucide-style glyph name, or an asset id like 1234567890 / "rbxassetid://..."
    LoadingTitle = "OllieUI",
    LoadingSubtitle = "Modular build — loading modules",
    ToggleKeybind = Enum.KeyCode.RightShift,
    Theme = "Default",
    SettingsTab = true,
    SecureMode = true,
    KeySystem = false,
    -- SearchShortcut = false disables Ctrl+F; SidebarFilter = true always shows the tab filter.
    SearchShortcut = true,

    Discord = {
        Enabled = false,
        Invite = "https://discord.gg/ojailbreaks",
        RememberJoins = true,
    },

    ConfigurationSaving = {
        Enabled = true,
        FolderName = "MittensUI-Example",
        FileName = "Config.json",
    },
})

--==================================================================================
-- Tab 1: Dashboard — two Sub-Tabs, each with its own Module Card grid
--==================================================================================

local dashboard = Window:CreateTab("Dashboard", "layout-dashboard")
local overview = dashboard:CreateSubTab("Overview", "home")
local liveTools = dashboard:CreateSubTab("Live Tools", "sliders")

-- Make Overview the visible page on first open even though Live Tools was created second.
dashboard:SelectSubTab("Overview", true)

--------------------------------------------------------------------
-- Overview / Session card (starred by default so Favorites has content)
--------------------------------------------------------------------
local sessionCard = overview:CreateCard("Session", { Favorited = true })

local stat = sessionCard:CreateStat({
    Name = "Players Online",
    Value = tostring(#Players:GetPlayers()),
    Trend = "+0",
})

local progress = sessionCard:CreateProgressBar({
    Name = "Demo Progress",
    CurrentValue = 35,
    MaxValue = 100,
    Suffix = "%",
    Flag = "demo_progress",
})

sessionCard:CreateDivider()

local console = sessionCard:CreateConsole({
    Name = "Console",
    MaxLines = 60,
})

console:Log("Console ready. MaxLines = 60.", "Text")

--------------------------------------------------------------------
-- Overview / Quick Actions card
--------------------------------------------------------------------
local actionsCard = overview:CreateCard("Quick Actions", { Favorited = true })

local demoButton
demoButton = actionsCard:CreateButton({
    Name = "Run Demo",
    Style = "primary",
    Callback = function()
        console:Log("Demo started.", "Accent")
        task.spawn(function()
            progress:Set(0)
            for step = 1, 10 do
                task.wait(0.12)
                if Window.Destroyed then
                    return
                end
                progress:Set(step * 10)
                console:Log(`Progress {step * 10}%`, step == 10 and "Accent" or "SubText")
            end
            local online = #Players:GetPlayers()
            stat:Set(tostring(online), "+1")
            console:Log(`Players online: {online}`, "Text")
            Library:Notify({
                Title = "Demo Complete",
                Content = `Progress reached 100% with {online} player(s) online.`,
                Duration = 4,
                Image = "check",
            })
        end)
    end,
})

actionsCard:CreateButton({
    Name = "Show Basic Notification",
    Callback = function()
        Library:Notify({
            Title = "Basic Toast",
            Content = "Slides in from the right, auto-dismisses after 4 seconds.",
            Duration = 4,
            Image = "info",
        })
    end,
})

actionsCard:CreateButton({
    Name = "Show Action Notification",
    Callback = function()
        Library:Notify({
            Title = "Action Required",
            Content = "This toast stays open until an action is chosen or it is closed.",
            Duration = 0,
            Image = "sparkles",
            Actions = {
                {
                    Name = "Log Flags",
                    Callback = function()
                        for flag, value in pairs(Library.Flags) do
                            print(`[Example] {flag} = {tostring(value)}`)
                        end
                        console:Log("Flag snapshot printed to the developer console.", "Accent")
                    end,
                },
                {
                    Name = "Dismiss",
                },
            },
        })
    end,
})

actionsCard:CreateLabel("Cards can be starred, collapsed, popped out, or dragged between columns.", "info")

--------------------------------------------------------------------
-- Overview / Notes card (collapsible + paragraph)
--------------------------------------------------------------------
local notesCard = overview:CreateCard("Notes", { Favorited = true })

notesCard:CreateParagraph({
    Title = "Modular architecture",
    Content = "Every card is a self-contained Module Card with its own header, drag handle, collapse arrow, favorite star and pop-out button. Sub-tabs carry their own grids; the sidebar Favorites view gathers every starred card live.",
})

notesCard:CreateParagraph({
    Content = "Drag a card header to reorder inside a column or move it to another column. Pop a card out to pin it on screen as a floating panel while the main window is hidden (RightShift toggles the window).",
})

--------------------------------------------------------------------
-- Live Tools / Movement card
--------------------------------------------------------------------
local movementCard = liveTools:CreateCard("Movement")

movementCard:CreateSection("Toggles and Sliders")

local toggle = movementCard:CreateToggle({
    Name = "Enable Module",
    CurrentValue = true,
    Flag = "demo_toggle",
    Callback = function(value)
        print(`[Example] demo_toggle -> {tostring(value)}`)
    end,
})

local slider = movementCard:CreateSlider({
    Name = "Walk Speed",
    Range = { 0, 100 },
    Increment = 5,
    Suffix = " studs",
    CurrentValue = 25,
    Flag = "demo_slider",
    Callback = function(value)
        print(`[Example] demo_slider -> {value}`)
    end,
})

--------------------------------------------------------------------
-- Live Tools / Targeting card
--------------------------------------------------------------------
local targetingCard = liveTools:CreateCard("Targeting")

targetingCard:CreateSection("Selections")

local modeDropdown = targetingCard:CreateDropdown({
    Name = "Mode",
    Options = { "Legit", "Blatant", "Custom" },
    CurrentOption = "Legit",
    Flag = "demo_mode",
    Callback = function(option)
        print(`[Example] demo_mode -> {tostring(option)}`)
    end,
})

local modulesDropdown = targetingCard:CreateDropdown({
    Name = "Modules",
    Options = { "ESP", "Speed", "Fly", "Infinite Jump" },
    CurrentOption = { "ESP", "Speed" },
    MultipleOptions = true,
    Flag = "demo_modules",
    Callback = function(selected)
        print(`[Example] demo_modules -> {table.concat(selected, ", ")}`)
    end,
})

targetingCard:CreateSection("Keybinds")

local pressKeybind
pressKeybind = targetingCard:CreateKeybind({
    Name = "Press Keybind",
    CurrentKeybind = "Q",
    HoldToInteract = false,
    Flag = "demo_keybind",
    Callback = function(state)
        print(`[Example] press keybind -> {tostring(state)}`)
        console:Log(`Press keybind fired (state={tostring(state)}, key={tostring(pressKeybind:Get())}).`, "Accent")
    end,
})

targetingCard:CreateKeybind({
    Name = "Hold Keybind",
    CurrentKeybind = "F",
    HoldToInteract = true,
    Flag = "demo_hold_key",
    Callback = function(state)
        print(`[Example] hold keybind -> {state and "down" or "up"}`)
    end,
})

--------------------------------------------------------------------
-- Live Tools / Identity card (inputs + color)
--------------------------------------------------------------------
local identityCard = liveTools:CreateCard("Identity")

identityCard:CreateInput({
    Name = "Display Name",
    CurrentValue = "",
    PlaceholderText = "Type a name...",
    RemoveTextAfterFocusLost = false,
    Flag = "demo_name",
    Callback = function(text)
        print(`[Example] demo_name -> {text}`)
    end,
})

identityCard:CreateInput({
    Name = "PIN (numeric, clears on blur)",
    CurrentValue = "",
    PlaceholderText = "0000",
    NumbersOnly = true,
    RemoveTextAfterFocusLost = true,
    Flag = "demo_pin",
    Callback = function(text)
        print(`[Example] demo_pin -> {text}`)
    end,
})

identityCard:CreateColorPicker({
    Name = "Highlight Color",
    Color = Color3.fromRGB(124, 140, 248),
    Flag = "demo_color",
    Callback = function(color)
        print(`[Example] demo_color -> #{color:ToHex()}`)
    end,
})

identityCard:CreateLabel("Right-click a keybind to clear it. Click it, then press a key to rebind.", "info")

--==================================================================================
-- Sidebar section captions group the tabs that follow them.
--==================================================================================

local automationSection = Window:CreateTabSection("Automation")

--==================================================================================
-- Tab 2: Automation — flat tab-level grid named via SetDefaultSubTabTitle
--==================================================================================

local automation = Window:CreateTab("Automation", "cpu")
automation:SetDefaultSubTabTitle("Modules")

local farmingCard = automation:CreateCard("Farming", { Favorited = true })
farmingCard:CreateToggle({
    Name = "Auto Collect",
    Flag = "auto_collect",
})
farmingCard:CreateSlider({
    Name = "Collect Radius",
    Range = { 1, 50 },
    Increment = 1,
    CurrentValue = 12,
    Suffix = " studs",
    Flag = "collect_radius",
})

local visualsCard = automation:CreateCard("Visuals")
visualsCard:CreateDropdown({
    Name = "ESP Style",
    Options = { "Box", "Chams", "Skeleton" },
    CurrentOption = "Box",
    Flag = "esp_style",
})
visualsCard:CreateColorPicker({
    Name = "ESP Color",
    Color = Color3.fromRGB(255, 138, 92),
    Flag = "esp_color",
})

local hotkeysCard = automation:CreateCard("Hotkeys")
hotkeysCard:CreateKeybind({
    Name = "Toggle Auto Collect",
    CurrentKeybind = "E",
    Flag = "auto_collect_key",
})

--==================================================================================
-- Tab 3: Extras — flags, themes, config helpers, teardown
--==================================================================================

local extras = Window:CreateTab("Extras", "star")

local flagsCard = extras:CreateCard("Flags")
flagsCard:CreateButton({
    Name = "Read Flags Now",
    Callback = function()
        local color = Library.Flags.demo_color
        local summary = {
            `toggle = {tostring(Library.Flags.demo_toggle)}`,
            `slider = {tostring(Library.Flags.demo_slider)}`,
            `mode = {tostring(Library.Flags.demo_mode)}`,
            `modules = [{table.concat(Library.Flags.demo_modules or {}, ", ")}]`,
            `name = "{tostring(Library.Flags.demo_name)}"`,
            `keybind = {tostring(Library.Flags.demo_keybind)}`,
            `auto_collect = {tostring(Library.Flags.auto_collect)}`,
            `esp_style = {tostring(Library.Flags.esp_style)}`,
            `color = #{typeof(color) == "Color3" and (color :: Color3):ToHex() or "?"}`,
        }
        local text = table.concat(summary, " | ")
        print(`[Example] {text}`)
        console:Log(text, "Text")
        Library:Notify({
            Title = "Library.Flags",
            Content = `toggle={tostring(Library.Flags.demo_toggle)}, slider={tostring(Library.Flags.demo_slider)}, mode={tostring(Library.Flags.demo_mode)}`,
            Duration = 5,
            Image = "flag",
        })
    end,
})

local themesCard = extras:CreateCard("Themes")

local customTheme = {
    Name = "Ember",
    Background = Color3.fromHex("#141011"),
    Surface = Color3.fromHex("#1B1516"),
    Elevated = Color3.fromHex("#241B1D"),
    Interactive = Color3.fromHex("#332528"),
    Input = Color3.fromHex("#161112"),
    Accent = Color3.fromHex("#FF8A5C"),
    OnAccent = Color3.fromHex("#1A0E0A"),
    Text = Color3.fromHex("#F5EDEA"),
    SubText = Color3.fromHex("#A3908A"),
    Stroke = Color3.fromHex("#FFFFFF"),
    StrokeTransparency = 0.9,
}

local themeOrder = { "Default", "Slate", "Light", "Ember" }
local themeIndex = 1

themesCard:CreateButton({
    Name = "Cycle Theme (Default -> Slate -> Light -> Ember)",
    Callback = function()
        themeIndex = (themeIndex % #themeOrder) + 1
        local nextName = themeOrder[themeIndex]
        local ok
        if nextName == "Ember" then
            ok = Library:ChangeTheme(customTheme)
        else
            ok = Library:ChangeTheme(nextName)
        end
        console:Log(ok and `Theme changed to {nextName}.` or `Theme "{nextName}" failed to apply.`, ok and "Accent" or "Danger")
    end,
})

themesCard:CreateButton({
    Name = "Apply Slate Theme Directly",
    Callback = function()
        Window:ChangeTheme("Slate")
        themeIndex = 2
        console:Log("Theme set to Slate via Window:ChangeTheme.", "Accent")
    end,
})

themesCard:CreateParagraph({
    Content = "For live accent, background, surface, border and text pickers plus corner radius and transparency sliders, open Settings (gear in the sidebar). Theme presets you save there live in Config.json beside your profiles.",
})

local viewsCard = extras:CreateCard("Views and Config")

viewsCard:CreateButton({
    Name = "Open Favorites",
    Callback = function()
        Window:SelectFavorites()
    end,
})

viewsCard:CreateButton({
    Name = "Search for 'speed'",
    Callback = function()
        Window:SetSearch("speed")
    end,
})

viewsCard:CreateButton({
    Name = "Focus Search (also Ctrl+F)",
    Callback = function()
        Window:FocusSearch()
    end,
})

viewsCard:CreateButton({
    Name = "Clear Search / Back to Tab",
    Callback = function()
        Window:SetSearch("")
        Window:SelectTab("Dashboard")
    end,
})

viewsCard:CreateButton({
    Name = "Pop Out Session Card",
    Callback = function()
        sessionCard:PopOut()
    end,
})

viewsCard:CreateButton({
    Name = "Open Settings (Theme Editor)",
    Callback = function()
        Window:SelectSettings()
    end,
})

viewsCard:CreateButton({
    Name = "Save Config as 'example'",
    Style = "primary",
    Callback = function()
        Window.Config:Save("example")
    end,
})

viewsCard:CreateButton({
    Name = "Load Config 'example'",
    Callback = function()
        Window.Config:Load("example")
    end,
})

viewsCard:CreateParagraph({
    Title = "How persistence works",
    Content = "Named profiles store every flag, favorites, per-page column layout and card order, collapsed cards, floating panel positions, active tab/sub-tab, toggle key and theme overrides. Saves are debounced (1.2 s), schema-versioned, and written to Config.json; corrupt files are copied to Config.json.corrupt and defaults stay in place.",
})

local controlsCard = extras:CreateCard("New Controls")

controlsCard:CreateCheckbox({
    Name = "Enable Aimbot Assist",
    Flag = "example_checkbox",
    Callback = function(state)
        console:Log(`Checkbox: {state}`, state and "Accent" or "SubText")
    end,
})

local range = controlsCard:CreateRangeSlider({
    Name = "Render Distance",
    Range = { 100, 2000 },
    Increment = 50,
    Suffix = " studs",
    CurrentValue = { 250, 900 },
    Flag = "example_range",
    Callback = function(lo, hi)
        console:Log(`Range: {lo}-{hi}`, "Text")
    end,
})

controlsCard:CreateSegmented({
    Name = "Performance Mode",
    Options = { "Balanced", { Name = "FPS", Value = "fps" }, { Name = "Quality", Value = "quality" } },
    CurrentValue = "Balanced",
    Flag = "example_segmented",
    Callback = function(mode)
        console:Log(`Mode: {mode}`, "Accent")
    end,
})

controlsCard:CreateButtonRow({
    Buttons = {
        { Name = "Apply", Style = "primary", Callback = function() console:Log("Applied.", "Accent") end },
        { Name = "Reset", Callback = function() range:Set({ 250, 900 }) end },
        { Name = "Wipe", Style = "danger", Callback = function() console:Log("Wiped.", "Danger") end },
    },
})

local group = controlsCard:CreateGroup({ Name = "Advanced Tuning", Description = "Nested controls share the page flag registry." })
group:CreateToggle({ Name = "Fast Cast", Flag = "example_group_toggle" })
group:CreateSlider({ Name = "Sensitivity", Range = { 0.1, 5 }, Increment = 0.1, CurrentValue = 1, Flag = "example_group_slider" })

controlsCard:CreateImage({
    Name = "Banner",
    Image = 6031097228,
    Caption = "Image element with placeholder fallback",
    Height = 100,
})

controlsCard:CreateCode({
    Name = "Sample Snippet",
    Language = "luau",
    Height = 110,
    Code = {
        "local ok, result = pcall(function()",
        "    return 'hello from the Code element'",
        "end)",
        "print(ok, result)",
    },
})

local overlayCard = extras:CreateCard("Overlays & Dialogs")

local notifyBtn = overlayCard:CreateButton({
    Name = "Notify: progress demo",
    Callback = function()
        Library:Notify({
            Id = "example_progress",
            Title = "Applying preset",
            Content = "Writing configuration…",
            Type = "info",
            Progress = 0,
            Duration = 0,
        })
        task.spawn(function()
            for step = 1, 10 do
                task.wait(0.15)
                Library:Notify({ Id = "example_progress", Progress = step / 10 })
            end
            Library:Notify({
                Id = "example_progress",
                Title = "Preset applied",
                Content = "All settings saved.",
                Type = "success",
                Progress = false,
                Duration = 3,
            })
        end)
    end,
})
Window:SetTooltip(notifyBtn.Container, "Typed toast with an in-place progress bar")

overlayCard:CreateButton({
    Name = "Open command palette (Ctrl+K)",
    Callback = function()
        Window:OpenCommandPalette()
    end,
})
Window:RegisterCommand({
    Name = "Ping",
    Description = "Send a test notification",
    Category = "Example",
    Icon = "check",
    Callback = function()
        Library:Notify({ Title = "Pong", Content = "Command palette executed.", Type = "success" })
    end,
})

overlayCard:CreateButton({
    Name = "Confirm dialog",
    Callback = function()
        Window:Confirm({
            Title = "Reset settings?",
            Content = "This clears local flags for this session.",
            ConfirmText = "Reset",
            ConfirmStyle = "danger",
            OnConfirm = function()
                Library:Notify({ Title = "Settings reset", Type = "warning" })
            end,
        })
    end,
})

overlayCard:CreateButton({
    Name = "Loading overlay (2 s)",
    Callback = function()
        local load = Window:LoadingOverlay({ Title = "Working", Text = "Please wait", Progress = 0 })
        task.spawn(function()
            for step = 1, 8 do
                task.wait(0.25)
                load:SetProgress(step / 8)
            end
            load:SetText("Done")
            task.wait(0.2)
            load:Close()
        end)
    end,
})

overlayCard:CreateToggle({
    Name = "Watermark",
    Callback = function(state)
        if state then
            Window:SetWatermark({ Text = "MITTENSUI", Subtext = "Sapphire", ShowFps = true, ShowTime = true, Corner = "bottom-left" })
        else
            Window:SetWatermark(false)
        end
    end,
})

local teardownCard = extras:CreateCard("Teardown")
teardownCard:CreateButton({
    Name = "Hide Window (floating panels stay)",
    Callback = function()
        Window:Hide()
    end,
})
teardownCard:CreateButton({
    Name = "Minimize to Mini Bar",
    Callback = function()
        Window:Minimize()
    end,
})
teardownCard:CreateButton({
    Name = "Destroy UI",
    Style = "danger",
    Callback = function()
        Library:Destroy()
    end,
})
teardownCard:CreateParagraph({
    Title = "Cleanup",
    Content = "Destroy disconnects every drag and input listener, closes floating panels, cancels tweens via Maid, removes the ScreenGui, and clears flags and element registries.",
})

--==================================================================================
-- Programmatic updates (Set) and direct flag writes
--==================================================================================

local refreshTick = 0
task.spawn(function()
    while true do
        task.wait(5)
        if not Window or Window.Destroyed then
            break
        end
        refreshTick += 1
        local online = #Players:GetPlayers()
        stat:Set(tostring(online), `+{refreshTick % 3}`)
    end
end)

-- Programmatic setters keep flags, visuals, and callbacks in sync:
-- toggle:Set(false)
-- slider:Set(60)
-- modeDropdown:Set("Custom")
-- modulesDropdown:Set({ "Fly", "Infinite Jump" })
-- pressKeybind:Set("G")
-- progress:Set(100)
-- console:Log("manual line", "Accent"); console:Clear()
-- checkbox:Set(true); checkbox:Get()
-- range:Set({ 400, 1200 }); range:Set(300, 800); range:Get()
-- segmented:Set("fps"); segmented:Set(1); segmented:Get()
-- buttonRow:GetButton("Apply"):Trigger(); buttonRow:GetButton(2):SetDisabled(true)
-- group:Collapse(); group:Expand(); group:SetCollapsed(true); group:IsCollapsed()
-- image:SetImage(6031097228); image:SetCaption("New caption")
-- code:SetCode("print('updated')"); code:GetCode()

-- Window / view helpers:
-- Window:SelectTab("Dashboard")
-- Window:SelectFavorites()
-- Window:SelectSettings()
-- Window:SetSearch("speed")
-- Window:Resize(980, 640)
-- sessionCard:SetFavorite(true); sessionCard:SetCollapsed(true); sessionCard:PopOut(); sessionCard:Dock()

-- Theme editor handle:
-- Window.ThemeEditor:SetColor("Accent", Color3.fromRGB(120, 160, 255))
-- Window.ThemeEditor:SetTransparency(0.12); Window.ThemeEditor:SetRadius(10)
-- Window.ThemeEditor:SavePreset("Midnight"); Window.ThemeEditor:ApplyPreset("Slate"); Window.ThemeEditor:Reset()

-- Named configs:
-- Window.Config:Save("pvp"); Window.Config:Load("pvp"); Window.Config:Rename("pvp", "pvp2")
-- Window.Config:Delete("pvp2"); Window.Config:SetAutoload("pvp")

-- When you are done (or from another script/UI):
-- Library:Destroy()
