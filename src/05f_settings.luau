    --==================================================================
    -- Settings tab content: Live Theme Editor, Configuration, Interface
    -- Built through the regular element factory so every control gets
    -- theme bindings, stroke hairlines and Maid cleanup for free.
    --==================================================================
    function win:_buildSettings()
        local settingsTab = win._settingsTab
        if not settingsTab then
            return
        end
        win.Config = ConfigManager.new(win)
        win._themeUI = {}
        win._configNameInput = { Value = "" }
        win._configSelected = nil
        win._themeSelected = lib._themeIsCustom and "Custom" or lib._themeName

        ------------------------------------------------------------------
        -- Theme Editor
        ------------------------------------------------------------------
        local themeCard = settingsTab:CreateCard("Theme Editor", { Collapsible = false })
        local ui = win._themeUI

        local initialPresets = lib:ListThemePresets()
        if lib._themeIsCustom and not table.find(initialPresets, "Custom") then
            table.insert(initialPresets, "Custom")
        end
        ui.dropdown = themeCard:CreateDropdown({
            Name = "Theme Preset",
            Options = initialPresets,
            CurrentOption = win._themeSelected,
            Callback = function(choice: string)
                win._themeSelected = choice
                if choice == "Custom" then
                    return
                end
                if lib:ApplyThemePreset(choice) then
                    win:_syncThemeUI()
                end
            end,
        })

        ui.accent = themeCard:CreateColorPicker({
            Name = "Accent",
            Color = lib._theme.Accent,
            Callback = function(color: Color3)
                win:_setThemeChannel("Accent", color)
            end,
        })
        ui.background = themeCard:CreateColorPicker({
            Name = "Background",
            Color = lib._theme.Background,
            Callback = function(color: Color3)
                win:_setThemeChannel("Background", color)
            end,
        })
        ui.surface = themeCard:CreateColorPicker({
            Name = "Surface",
            Color = lib._theme.Surface,
            Callback = function(color: Color3)
                win:_setThemeChannel("Surface", color)
            end,
        })
        ui.border = themeCard:CreateColorPicker({
            Name = "Border",
            Color = lib._theme.Stroke,
            Callback = function(color: Color3)
                win:_setThemeChannel("Border", color)
            end,
        })
        ui.text = themeCard:CreateColorPicker({
            Name = "Text",
            Color = lib._theme.Text,
            Callback = function(color: Color3)
                win:_setThemeChannel("Text", color)
            end,
        })
        ui.transparency = themeCard:CreateSlider({
            Name = "Window Transparency",
            Range = { 0, 0.6 },
            Increment = 0.01,
            CurrentValue = lib._theme.WindowTransparency,
            Suffix = "",
            Callback = function(value: number)
                win:_setThemeChannel("Transparency", value)
            end,
        })
        ui.radius = themeCard:CreateSlider({
            Name = "Corner Radius",
            Range = { 2, 18 },
            Increment = 1,
            CurrentValue = lib._theme.Radius,
            Suffix = "px",
            Callback = function(value: number)
                win:_setThemeChannel("Radius", value)
            end,
        })
        win._themeResetChannel = "Accent"
        ui.resetChannel = themeCard:CreateDropdown({
            Name = "Reset Channel",
            Options = { "Accent", "Background", "Surface", "Border", "Text", "Transparency", "Radius" },
            CurrentOption = "Accent",
            Callback = function(choice: string)
                win._themeResetChannel = choice
            end,
        })
        themeCard:CreateButton({
            Name = "Reset Selected Channel",
            Callback = function()
                local channel = win._themeResetChannel or "Accent"
                if lib:ResetThemeChannel(channel) then
                    lib:Notify({ Title = "Theme", Content = (`Reset {channel} to theme default`), Duration = 3 })
                    win:_syncThemeUI()
                else
                    lib:Notify({ Title = "Theme", Content = (`{channel} is already at its theme default`), Duration = 3 })
                end
            end,
        })
        ui.themeExportInput = themeCard:CreateInput({
            Name = "Theme JSON",
            PlaceholderText = "Export fills this; paste JSON here to import",
            Callback = function(_value: string) end,
        })
        themeCard:CreateButton({
            Name = "Export Theme",
            Callback = function()
                local json = lib:ExportTheme()
                if json == nil then
                    lib:Notify({ Title = "Theme", Content = "Failed to encode theme.", Duration = 4 })
                    return
                end
                if ui.themeExportInput and not ui.themeExportInput._destroyed and type(ui.themeExportInput._silentSet) == "function" then
                    ui.themeExportInput._silentSet(json)
                end
                if type(setclipboard) == "function" then
                    pcall(setclipboard, json)
                end
                lib:Notify({ Title = "Theme", Content = "Theme JSON copied to clipboard.", Duration = 3 })
            end,
        })
        themeCard:CreateButton({
            Name = "Import Theme",
            Style = "primary",
            Callback = function()
                local raw = ""
                if ui.themeExportInput and not ui.themeExportInput._destroyed and type(ui.themeExportInput.Get) == "function" then
                    raw = tostring(ui.themeExportInput:Get() or "")
                end
                local ok, msg = lib:ImportTheme(raw)
                lib:Notify({ Title = "Theme", Content = msg, Duration = ok and 3 or 5 })
                if ok then
                    win:_syncThemeUI()
                end
            end,
        })

        ui.presetInput = { Value = "" }
        ui.presetInputEl = themeCard:CreateInput({
            Name = "Preset Name",
            PlaceholderText = "e.g. Midnight",
            Callback = function(value: string)
                ui.presetInput.Value = value
            end,
        })
        themeCard:CreateButton({
            Name = "Save Preset",
            Style = "primary",
            Callback = function()
                local typed = ui.presetInput.Value
                if type(ui.presetInputEl.Get) == "function" then
                    local live = tostring(ui.presetInputEl:Get() or "")
                    if live ~= "" then
                        typed = live
                    end
                end
                typed = tostring(typed or ""):match("^%s*(.-)%s*$") or ""
                if typed == "" then
                    lib:Notify({ Title = "Theme", Content = "Type a preset name first.", Duration = 3 })
                    return
                end
                if lib:SaveThemePreset(typed) then
                    win._themeSelected = typed
                    lib:Notify({ Title = "Theme", Content = (`Saved preset "{typed}"`), Duration = 3 })
                    win:_syncThemeUI()
                end
            end,
        })
        themeCard:CreateButton({
            Name = "Delete Preset",
            Style = "danger",
            Callback = function()
                local selected = tostring(win._themeSelected or "")
                if selected == "" or lib._themePresets[selected] == nil then
                    lib:Notify({ Title = "Theme", Content = "Only saved custom presets can be deleted.", Duration = 3 })
                    return
                end
                if lib:DeleteThemePreset(selected) then
                    win._themeSelected = lib._themeIsCustom and "Custom" or lib._themeName
                    lib:Notify({ Title = "Theme", Content = (`Deleted preset "{selected}"`), Duration = 3 })
                    win:_syncThemeUI()
                end
            end,
        })
        themeCard:CreateButton({
            Name = "Reset Theme",
            Callback = function()
                lib:ResetTheme()
                win._themeSelected = lib._themeName
                win:_syncThemeUI()
            end,
        })
        themeCard:CreateParagraph({
            Content = "Changes apply live to every card, border and floating panel. Reset a single channel from the dropdown above, or export/import the whole theme as JSON. Saved presets live beside your configs in Config.json.",
        })

        ------------------------------------------------------------------
        -- Configuration
        ------------------------------------------------------------------
        local configCard = settingsTab:CreateCard("Configuration", { Collapsible = false })
        win._configInputEl = configCard:CreateInput({
            Name = "Config Name",
            PlaceholderText = "e.g. pvp",
            Callback = function(value: string)
                win._configNameInput.Value = value
            end,
        })
        win._configDropdown = configCard:CreateDropdown({
            Name = "Saved Configs",
            Options = lib:ListProfiles(),
            CurrentOption = lib:GetActiveProfile(),
            Callback = function(choice: string)
                win._configSelected = choice
                win:_setConfigNameText(choice)
            end,
        })
        configCard:CreateButton({
            Name = "Save Config",
            Style = "primary",
            Callback = function()
                win.Config:Save(win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Load Config",
            Callback = function()
                win.Config:Load(win._configSelected or win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Rename Config",
            Callback = function()
                win.Config:Rename(win._configSelected, win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Delete Config",
            Style = "danger",
            Callback = function()
                win.Config:Delete(win._configSelected or win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Set Autoload",
            Callback = function()
                win.Config:SetAutoload(win._configSelected or win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Reload From Disk",
            Callback = function()
                win.Config:Refresh(true)
            end,
        })
        configCard:CreateToggle({
            Name = "Auto-Save",
            CurrentValue = lib._config.Enabled == true,
            Callback = function(state: boolean)
                lib._config.Enabled = state == true
                if state then
                    lib:_loadConfigStore()
                    if lib._profileActive == nil then
                        lib._profileActive = "default"
                    end
                    lib:_scheduleSave()
                else
                    lib._saveToken += 1
                end
                win:_syncConfigUI()
            end,
        })
        win._configExportEl = configCard:CreateInput({
            Name = "Config JSON",
            PlaceholderText = "Export fills this; paste JSON here to import",
            Callback = function(_value: string) end,
        })
        configCard:CreateButton({
            Name = "Export Config",
            Callback = function()
                local target = win._configSelected or win:_currentConfigName()
                local json = win.Config:Export(target)
                if json == nil then
                    lib:Notify({ Title = "Config Manager", Content = "Pick or name an existing config first.", Duration = 4 })
                    return
                end
                if win._configExportEl and not win._configExportEl._destroyed and type(win._configExportEl._silentSet) == "function" then
                    win._configExportEl._silentSet(json)
                end
                lib:Notify({ Title = "Config Manager", Content = (`Exported "{target}" and copied to clipboard.`), Duration = 3 })
            end,
        })
        configCard:CreateButton({
            Name = "Import Config",
            Style = "primary",
            Callback = function()
                local raw = ""
                if win._configExportEl and not win._configExportEl._destroyed and type(win._configExportEl.Get) == "function" then
                    raw = tostring(win._configExportEl:Get() or "")
                end
                local name = win:_currentConfigName()
                if name == "" then
                    name = win._configSelected or "imported"
                end
                local ok, msg = win.Config:Import(name, raw)
                lib:Notify({ Title = "Config Manager", Content = msg, Duration = ok and 3 or 5 })
                win:_refreshConfigList()
            end,
        })
        win._configStatusLabel = configCard:CreateParagraph({
            Content = "Active: none  ·  Autoload: off",
        })
        configCard:CreateParagraph({
            Content = "Profiles store flags, favorites, column layout, floating positions, collapsed cards, active tab, toggle key and theme overrides in Config.json.",
        })

        ------------------------------------------------------------------
        -- Interface
        ------------------------------------------------------------------
        local interfaceCard = settingsTab:CreateCard("Interface", { Collapsible = false })
        win._settingsKeybindElement = interfaceCard:CreateKeybind({
            Name = "Toggle UI Keybind",
            CurrentKeybind = win.ToggleKey,
            Callback = function(_down: boolean) end,
            OnKeyChanged = function(keyName: string)
                win:_applyToggleKeybindName(keyName)
            end,
        })
        win._keybindOverlayToggle = interfaceCard:CreateToggle({
            Name = "Keybind Overlay",
            Description = "Show the active keybind list in the corner of the screen",
            CurrentValue = win._keybindOverlayOn == true,
            Callback = function(state: boolean)
                win:SetKeybindOverlay(state == true)
            end,
        })
        interfaceCard:CreateParagraph({
            Title = "Shortcuts",
            Content = "Drag any card header to reorder or move it between columns. Star a card to pin it to Favorites. Use the pop-out button on a card header to detach it as a floating panel.",
        })
        interfaceCard:CreateParagraph({
            Content = "Search filters cards across every tab and sub-tab and outlines matching controls. Close hides the window and leaves floating panels on screen.",
        })

        win:_syncConfigUI()
    end

