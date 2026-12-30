    --==================================================================
    -- Settings UI, config autoload, first tab on screen
    --==================================================================
    if win.Config == nil then
        win.Config = ConfigManager.new(win)
    end
    if win._settingsTab then
        win:_buildSettings()
    end
    win:_initThemeEditor()

    -- Theme presets and named profiles live in Config.json; read the store on
    -- every window so the editor lists them even when auto-save is off.
    lib:_loadConfigStore()
    if lib._config.Enabled and lib._profileAutoload ~= nil then
        lib:LoadConfiguration(true)
    end
    win:_syncThemeUI()
    win:_syncConfigUI()
    win._userSized = false
    win:_fitToViewport(true)

    if win.ActiveTab == nil then
        win:_showTab(win._firstTab or win._settingsTab)
    end
    if type(win._initOverlayShortcuts) == "function" then
        win:_initOverlayShortcuts()
    end

    return win
end

