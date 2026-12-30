from pathlib import Path

root = Path(r'C:\Users\ADMIN\Desktop\LANG KWENTA NA FILES\SCRIPT HUB\UI LIBRARY')
old = (root / 'MittensUI.luau').read_text(encoding='utf-8').splitlines()
src = root / 'src'

preamble = r'''--==================================================================================
-- Window creation — frame, topbar, sidebar, page stack, favorites/search grids,
-- floating layer, mini bar, settings shell. Key gate + settings UI follow.
--==================================================================================

function Library:CreateWindow(options: WindowOptions?)
    options = options or {}
    local lib = self
    lib._destroyed = false

    local name = tostring(options.Name or "Rayfield")
    local icon = options.Icon or "zap"
    local loadingTitle = tostring(options.LoadingTitle or name)
    local loadingSubtitle = tostring(options.LoadingSubtitle or "OllieUI")
    local toggleKey = options.ToggleKeybind
    if typeof(toggleKey) ~= "EnumItem" or toggleKey.EnumType ~= Enum.KeyCode then
        toggleKey = Enum.KeyCode.RightShift
    end
    if options.SecureMode ~= nil then
        lib.SecureMode = options.SecureMode == true
    end
    if options.Theme ~= nil then
        lib:ChangeTheme(options.Theme)
    end

    local configOpts = options.ConfigurationSaving
    if type(configOpts) == "table" then
        lib._config.Enabled = configOpts.Enabled == true
        lib._config.FolderName = type(configOpts.FolderName) == "string" and configOpts.FolderName ~= "" and configOpts.FolderName or DEFAULT_CONFIG_FOLDER
        lib._config.FileName = type(configOpts.FileName) == "string" and configOpts.FileName ~= "" and configOpts.FileName or DEFAULT_CONFIG_FILE
    end

    local gui = lib:_ensureGui()
    local root = nil
    local win

    local winMaid = Maid.new()
    local winObj: any = {
        Name = name,
        Options = options,
        Tabs = {},
        Elements = {},
        Flags = lib.Flags,
        ToggleKey = toggleKey,
        ActiveTab = nil,
        State = "regular",
        Destroyed = false,
        _destroyed = false,
        _gui = gui,
        _root = nil,
        _maid = winMaid,
        _elements = {},
        _orders = {},
        _allTabs = {},
        _tabs = {},
        _settingsTab = nil,
        _mode = "tab",
        _searchQuery = "",
        _searchRaw = "",
        _searchToken = 0,
        _suppressSearch = false,
        _favorites = {},
        _favoriteSet = {},
        _floatingPos = {},
        _panels = {},
        _floatZ = 200,
        _cards = {},
        _cardsById = {},
        _subsById = {},
        _tabById = {},
        _ids = {},
        _pageIds = {},
        _corners = {},
        _highlightStrokes = {},
        _sequence = "boot",
        _prevState = "regular",
        _config = lib._config,
        _lastUserTab = nil,
    }
    win = setmetatable(winObj, Window)

    function win:_new(className: string, props: { [string]: any }?, parent: Instance?)
        return lib:_new(className, props, parent)
    end

    function win:_bind(obj: Instance, prop: string, key: string)
        return lib:_bindTheme(obj, prop, key, winMaid)
    end

    function win:_listen(fn)
        return lib:_listenTheme(winMaid, fn)
    end

    function win:_stroke(parent: Instance, thickness: number?)
        local s = lib:_new("UIStroke", {
            Thickness = thickness or 1,
            Color = lib._theme.Stroke,
            Transparency = lib._theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, parent)
        win:_bind(s, "Color", "Stroke")
        win:_bind(s, "Transparency", "StrokeTransparency")
        return s
    end

    -- Every corner registers here so the live radius slider can rescale the whole UI.
    function win:_corner(parent: Instance, radius: number?)
        local base = radius or R_CARD
        local c = lib:_new("UICorner", { CornerRadius = UDim.new(0, base) }, parent)
        local scale = (tonumber(lib._theme.Radius) or 8) / 8
        c.CornerRadius = UDim.new(0, math.clamp(math.floor(base * scale + 0.5), 0, 28))
        win._corners[c] = { base = base }
        return c
    end

    function win:_order(parent: Instance): number
        local n = (win._orders[parent] or 0) + 1
        win._orders[parent] = n
        return n
    end

    function win:_notifyChanged()
        if not lib._loadingConfig then
            lib:_scheduleSave()
        end
    end

    table.insert(lib._windows, win)

    local theme = lib._theme
    local viewport = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local startX = math.max(0, math.floor((viewport.X - WINDOW_WIDTH) / 2))
    local startY = math.max(0, math.floor((viewport.Y - WINDOW_HEIGHT) / 2))

'''

segA = '\n'.join(old[2029:2658]) + '\n'
(root / 'src' / '05a_window.luau').write_text(preamble + segA, encoding='utf-8')

segC = '\n'.join(old[2708:2936]) + '\n'
(root / 'src' / '05c_minibar.luau').write_text(segC, encoding='utf-8')

kg = (src / '05_keygate.luau').read_text(encoding='utf-8').splitlines()
(root / 'src' / '05d_keygate.luau').write_text('\n'.join(kg[:442]) + '\n', encoding='utf-8')
(src / '05_keygate.luau').unlink()
print('05a lines', len((root / 'src' / '05a_window.luau').read_text(encoding='utf-8').splitlines()))
print('05c lines', len(segC.splitlines()))
print('05d lines', 442)
print('C start:', segC.splitlines()[0][:70])
print('C end:', segC.splitlines()[-2][:60], '|', segC.splitlines()[-1][:60])
print('A start:', segA.splitlines()[0][:60])
print('A end:', segA.splitlines()[-1][:70])
