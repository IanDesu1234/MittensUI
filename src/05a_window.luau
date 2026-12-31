--==================================================================================
-- Window creation — frame, topbar, sidebar, page stack, favorites/search grids,
-- floating layer, mini bar, settings shell. Key gate + settings UI follow.
--==================================================================================

export type WindowConfigurationOptions = {
    Enabled: boolean?,
    FolderName: string?,
    FileName: string?,
}

export type WindowDiscordOptions = {
    Enabled: boolean?,
    Invite: string?,
    RememberJoins: boolean?,
}

export type KeySettings = {
    Key: (string | { string })?,
    Title: string?,
    Subtitle: string?,
    Note: string?,
    SaveKey: boolean?,
    FileName: string?,
    GrabKeyFromSite: boolean?,
    HttpGet: { [string]: any }?,
}

export type WindowOptions = {
    Name: string?,
    Icon: string?,
    LoadingTitle: string?,
    LoadingSubtitle: string?,
    Subtitle: string?,
    ToggleKeybind: (EnumItem | string)?,
    ToggleUIKeybind: (EnumItem | string)?,
    SecureMode: boolean?,
    Theme: (string | { [string]: any })?,
    SidebarFilter: boolean?,
    SearchShortcut: boolean?,
    SettingsTab: boolean?,
    KeySystem: boolean?,
    KeySettings: KeySettings?,
    Discord: WindowDiscordOptions?,
    ConfigurationSaving: WindowConfigurationOptions?,
}

function Library:CreateWindow(options: WindowOptions?)
    options = options or {}
    local lib = self
    lib._destroyed = false
    lib.Destroyed = false

    local name = tostring(options.Name or "Rayfield")
    local icon = options.Icon or "zap"
    local loadingTitle = tostring(options.LoadingTitle or name)
    local loadingSubtitle = tostring(options.LoadingSubtitle or "OllieUI")
    -- Rayfield compatibility: ToggleKeybind (and its ToggleUIKeybind alias) may
    -- arrive as a KeyCode EnumItem or as the key's name ("H", "RightShift").
    local function resolveToggleKey(raw: any): any
        if typeof(raw) == "EnumItem" and raw.EnumType == Enum.KeyCode then
            return raw
        end
        if type(raw) == "string" and raw ~= "" then
            local name = raw
            if #name == 1 then
                name = string.upper(name)
            end
            local enumLib: any = Enum.KeyCode
            local okEnum, code = pcall(function()
                return enumLib[name]
            end)
            if okEnum and typeof(code) == "EnumItem" then
                return code
            end
        end
        return nil
    end
    local toggleKey = resolveToggleKey(options.ToggleKeybind) or resolveToggleKey(options.ToggleUIKeybind)
    if toggleKey == nil then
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
        -- Stage 5C: per-window flag state (see Library:_setFlag).
        _flags = {},
        _elementsByFlag = {},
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
        -- Stage 4B overlay state
        _commands = nil,
        _commandOrder = nil,
        _dialogs = {},
        _palette = nil,
        _contextMenu = nil,
        _loadingOverlayHandle = nil,
        _keybindOverlay = nil,
        _keybindOverlayOn = false,
        _keybindOverlayMaid = nil,
        _keybindOverlayRows = nil,
        _keybindOverlayCount = nil,
        _keybindOverlayMore = nil,
        _keybindOverlayToggle = nil,
        _watermark = nil,
        _modalZ = 20,
        -- Stage 4C navigation + search state
        _sidebar = nil,
        _navIndicator = nil,
        _navIndicatorY = nil,
        _tabsFilterBox = nil,
        _tabsFilter = "",
        _sidebarFilterOpt = options.SidebarFilter == true,
        _tabSections = {},
        _currentSection = nil,
        _searchIndex = nil,
        _searchIndexDirty = true,
        _searchExpanded = {},
        _searchShortcut = options.SearchShortcut ~= false,
        _pillDrag = nil,
        -- No-op defaults; post-build stages override these when the matching
        -- chrome exists. Window creation with SettingsTab=false stays safe.
        _paintSettingsGear = function() end,
        _paintFavoritesButton = function() end,
    }
    win = setmetatable(winObj, Window)
    -- One shared pointer dispatcher per window (Stage 5A): drag surfaces register
    -- only while a pointer is down, so idle cost is zero global listeners.
    win._pointer = createPointerController(win)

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
            lib:_scheduleSave(win)
        end
    end

    table.insert(lib._windows, win)
    -- Primary window keeps the legacy Library.Flags alias; extra windows get
    -- their own flag table so equal flag names never collide (Stage 5C, R9).
    if lib:_isPrimaryWindow(win) then
        win.Flags = lib.Flags
    else
        win.Flags = win._flags
    end

    local theme = lib._theme
    local viewport = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local availW = math.max(160, viewport.X - WINDOW_MARGIN * 2)
    local availH = math.max(160, viewport.Y - WINDOW_MARGIN * 2)
    local startW = math.min(WINDOW_WIDTH, availW)
    local startH = math.min(WINDOW_HEIGHT, availH)
    local startX = math.max(0, math.floor((viewport.X - startW) / 2))
    local startY = math.max(0, math.floor((viewport.Y - startH) / 2))

    -- Loading is a compact centred card, not a fullscreen sheet.
    local loading = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
        ZIndex = 90,
    }, gui)
    win._loadingFrame = loading

    local loadingGroup = win:_new("CanvasGroup", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        GroupTransparency = 0,
        ZIndex = 91,
    }, loading)

    local loadShadow = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 5),
        Size = UDim2.fromOffset(340, 208),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.55,
        BorderSizePixel = 0,
        ZIndex = 91,
    }, loadingGroup)
    win:_corner(loadShadow, R_PANEL)
    win:_bind(loadShadow, "BackgroundColor3", "Shadow")

    local loadCard = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(340, 208),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 92,
    }, loadingGroup)
    win:_corner(loadCard, R_PANEL)
    win:_stroke(loadCard, 1)
    win:_bind(loadCard, "BackgroundColor3", "Elevated")
    local loadCardScale = win:_new("UIScale", { Scale = 1 }, loadCard)

    local loadIconBox = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0, 40),
        Size = UDim2.fromOffset(56, 56),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 93,
    }, loadCard)
    win:_corner(loadIconBox, R_SHEET)
    win:_stroke(loadIconBox)
    win:_bind(loadIconBox, "BackgroundColor3", "Interactive")
    local loadLogo, loadLogoIsText, loadLogoTintKey = createIcon(lib, loadIconBox, icon or "zap", 26, {
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 94,
    })
    if loadLogoIsText then
        win:_bind(loadLogo, "TextColor3", "Accent")
    elseif loadLogoTintKey ~= nil then
        win:_bind(loadLogo, "ImageColor3", "Accent")
    end

    local loadTitle = win:_new("TextLabel", {
        Position = UDim2.new(0, 20, 0, 78),
        Size = UDim2.new(1, -40, 0, 22),
        BackgroundTransparency = 1,
        Text = loadingTitle,
        FontFace = FONT_BOLD,
        TextSize = 16,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 93,
    }, loadCard)
    win:_bind(loadTitle, "TextColor3", "Text")

    local loadSub = win:_new("TextLabel", {
        Position = UDim2.new(0, 20, 0, 102),
        Size = UDim2.new(1, -40, 0, 16),
        BackgroundTransparency = 1,
        Text = loadingSubtitle,
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 93,
    }, loadCard)
    win:_bind(loadSub, "TextColor3", "SubText")

    local loadTrack = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 1, -22),
        Size = UDim2.fromOffset(160, 4),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 93,
    }, loadCard)
    win:_corner(loadTrack, 2)
    win:_bind(loadTrack, "BackgroundColor3", "Interactive")

    local loadFill = win:_new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 94,
    }, loadTrack)
    win:_corner(loadFill, 2)
    win:_bind(loadFill, "BackgroundColor3", "Accent")

    --==================================================================
    -- Main root + panel
    --==================================================================
    root = win:_new("Frame", {
        Name = name,
        Size = UDim2.fromOffset(startW, startH),
        Position = UDim2.fromOffset(startX, startY),
        AnchorPoint = Vector2.new(0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 10,
    }, gui)
    win._root = root
    win._rootScale = win:_new("UIScale", { Scale = 0.96 }, root)

    -- Subtle drop shadow under the rounded shell.
    local shadow = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 6),
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.72,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, root)
    win:_corner(shadow, R_WINDOW)
    win:_bind(shadow, "BackgroundColor3", "Shadow")
    win:_listen(function()
        local current = lib._theme
        local light = (current.Background.R * 0.299 + current.Background.G * 0.587 + current.Background.B * 0.114) > 0.6
        shadow.BackgroundTransparency = light and 0.86 or 0.72
    end)

    -- Oasis root panel: radius 12, window transparency .06, 45 deg BackgroundAlt -> Background gradient.
    local panel = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 2,
    }, root)
    win:_corner(panel, R_WINDOW)
    win:_stroke(panel, 1)
    win:_bind(panel, "BackgroundTransparency", "WindowTransparency")
    win._panel = panel

    local panelGradient = win:_new("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, theme.BackgroundAlt or theme.Background),
            ColorSequenceKeypoint.new(0.55, theme.Background),
            ColorSequenceKeypoint.new(1, theme.Background),
        }),
    }, panel)
    local function paintPanel()
        local current = lib._theme
        local gradientOn = current.Gradient ~= false
        panelGradient.Enabled = gradientOn
        panelGradient.Rotation = tonumber(current.GradientRotation) or 45
        panel.BackgroundColor3 = gradientOn and Color3.new(1, 1, 1) or current.Background
        panelGradient.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, current.BackgroundAlt or current.Background),
            ColorSequenceKeypoint.new(0.55, current.Background),
            ColorSequenceKeypoint.new(1, current.Background),
        })
    end
    paintPanel()
    win:_listen(paintPanel)

    --==================================================================
    -- Global topbar: brand, subtitle, search, window controls
    --==================================================================
    local topbar = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, TOPBAR_HEIGHT),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, panel)

    -- Logo: 22px at (16, 14) with an Accent -> AccentAlt 45 deg gradient.
    local logoIcon, logoIsText, logoTintKey = createIcon(lib, topbar, icon or "zap", 22, {
        Position = UDim2.fromOffset(16, 14),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = 6,
    })
    local logoGradient = win:_new("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, logoIcon)
    local function paintLogo()
        local current = lib._theme
        logoGradient.Color = ColorSequence.new(current.Accent, current.AccentAlt)
        if logoIsText then
            logoIcon.TextColor3 = Color3.new(1, 1, 1)
        elseif logoTintKey ~= nil then
            logoIcon.ImageColor3 = Color3.new(1, 1, 1)
        end
    end
    paintLogo()
    win:_listen(paintLogo)

    -- Heading row: title 15 SemiBold auto-X + optional tag pill.
    local heading = win:_new("Frame", {
        Position = UDim2.fromOffset(48, 8),
        Size = UDim2.new(0, 0, 0, 18),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        ClipsDescendants = false,
        ZIndex = 6,
    }, topbar)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 6),
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, heading)

    local nameLabel = win:_new("TextLabel", {
        LayoutOrder = 1,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = name,
        FontFace = FONT_BOLD,
        TextSize = 15,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, heading)
    win:_bind(nameLabel, "TextColor3", "Text")

    local rawOpts: any = options
    local rawTags = rawOpts.Tags
    if type(rawTags) ~= "table" then
        rawTags = rawOpts.Tag ~= nil and { rawOpts.Tag } or nil
    end
    if type(rawTags) == "table" then
        for index, entry in ipairs(rawTags) do
            local tag = type(entry) == "string" and { Text = entry } or (type(entry) == "table" and entry or nil)
            if tag then
                local custom = typeof(tag.Color) == "Color3" and tag.Color or nil
                local chip = win:_new("Frame", {
                    LayoutOrder = 1 + index,
                    AutomaticSize = Enum.AutomaticSize.X,
                    Size = UDim2.new(0, 0, 0, 16),
                    BackgroundColor3 = custom or theme.Elevated,
                    BackgroundTransparency = custom and 0 or ELEVATED_TRANSPARENCY,
                    BorderSizePixel = 0,
                    ZIndex = 6,
                }, heading)
                win:_corner(chip, R_MICRO)
                win:_new("UIPadding", {
                    PaddingLeft = UDim.new(0, 6),
                    PaddingRight = UDim.new(0, 6),
                }, chip)
                if not custom then
                    win:_bind(chip, "BackgroundColor3", "Elevated")
                end
                local tagLabel = win:_new("TextLabel", {
                    Size = UDim2.new(0, 0, 1, 0),
                    AutomaticSize = Enum.AutomaticSize.X,
                    BackgroundTransparency = 1,
                    Text = tostring(tag.Text or tag.Title or ""),
                    FontFace = FONT_BOLD,
                    TextSize = 10,
                    TextColor3 = custom and theme.OnAccent or theme.TextDim,
                    TextXAlignment = Enum.TextXAlignment.Center,
                    TextYAlignment = Enum.TextYAlignment.Center,
                    ZIndex = 7,
                }, chip)
                if not custom then
                    win:_bind(tagLabel, "TextColor3", "TextDim")
                end
            end
        end
    end

    local subtitleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(48, 27),
        Size = UDim2.fromOffset(260, 14),
        BackgroundTransparency = 1,
        Text = tostring(options.Subtitle or "OllieUI"),
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, topbar)
    win:_bind(subtitleLabel, "TextColor3", "TextMuted")

    local topbarLine = win:_new("Frame", {
        Position = UDim2.fromOffset(12, TOPBAR_HEIGHT),
        Size = UDim2.new(1, -24, 0, 1),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, topbar)
    win:_bind(topbarLine, "BackgroundColor3", "Divider")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.15, 0),
            NumberSequenceKeypoint.new(0.85, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, topbarLine)

    -- Search: 200x28 r7 shell, sits left of the two 28px window buttons.
    -- Right edge geometry: close [-12..-40], minimize [-44..-72], gap 4, search [-76..-276].
    local searchFrame = win:_new("Frame", {
        Name = "Search",
        Position = UDim2.new(1, -276, 0, 11),
        Size = UDim2.fromOffset(200, 28),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = ELEVATED_TRANSPARENCY,
        BorderSizePixel = 0,
        ZIndex = 5,
    }, topbar)
    win._searchFrame = searchFrame
    win:_corner(searchFrame, 7)
    win:_bind(searchFrame, "BackgroundColor3", "Elevated")
    local searchStroke = win:_stroke(searchFrame, 1)
    local searchIcon, searchIconIsText, searchIconTintKey = createIcon(lib, searchFrame, "search", 13, {
        Position = UDim2.new(0, 9, 0.5, -6.5),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = 6,
    })
    local searchIconTintable = searchIconIsText or searchIconTintKey ~= nil
    local function paintSearchIcon(color: Color3)
        if not searchIconTintable then
            return
        end
        if searchIconIsText then
            searchIcon.TextColor3 = color
        else
            searchIcon.ImageColor3 = color
        end
    end

    local searchBox = win:_new("TextBox", {
        Position = UDim2.fromOffset(28, 0),
        Size = UDim2.new(1, -58, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Search features",
        PlaceholderColor3 = theme.TextMuted,
        TextColor3 = theme.Text,
        FontFace = FONT_MED,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        ZIndex = 6,
    }, searchFrame)
    win:_bind(searchBox, "TextColor3", "Text")
    win:_bind(searchBox, "PlaceholderColor3", "TextMuted")
    win._searchBox = searchBox

    local clearSearch = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        Size = UDim2.fromOffset(12, 12),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Visible = false,
        ZIndex = 7,
    }, searchFrame)
    local clearIcon, clearIsText, clearTintKey = createIcon(lib, clearSearch, "close", 10, {
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 7,
    })
    local clearTintable = clearIsText or clearTintKey ~= nil
    local clearHovered = false
    local function paintClearIcon(color: Color3)
        if not clearTintable then
            return
        end
        if clearIsText then
            clearIcon.TextColor3 = color
        else
            clearIcon.ImageColor3 = color
        end
    end
    local function paintClear()
        local current = lib._theme
        paintClearIcon(clearHovered and current.Text or current.TextMuted)
    end
    paintClear()
    win:_listen(paintClear)
    winMaid:Add(clearSearch.MouseEnter:Connect(function()
        clearHovered = true
        paintClear()
    end))
    winMaid:Add(clearSearch.MouseLeave:Connect(function()
        clearHovered = false
        paintClear()
    end))
    winMaid:Add(clearSearch.MouseButton1Click:Connect(function()
        searchBox.Text = ""
    end))

    local searchFocused = false
    local function applySearchStroke(animate: boolean)
        local current = lib._theme
        local goals = searchFocused
            and { Color = current.Accent, Transparency = 0.30 }
            or { Color = current.Stroke, Transparency = current.StrokeTransparency + 0.1 }
        if animate then
            lib:_tween(searchStroke, "focus", TweenInfo.new(0.15, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), goals)
        else
            lib:_cancelTween(searchStroke, "focus")
            searchStroke.Color = goals.Color
            searchStroke.Transparency = goals.Transparency
        end
        paintSearchIcon(searchFocused and current.Accent or current.TextMuted)
    end
    applySearchStroke(false)
    win:_listen(function()
        applySearchStroke(false)
        paintClear()
    end)
    winMaid:Add(searchBox.Focused:Connect(function()
        searchFocused = true
        applySearchStroke(true)
    end))
    winMaid:Add(searchBox.FocusLost:Connect(function()
        searchFocused = false
        applySearchStroke(true)
    end))
    winMaid:Add(searchBox:GetPropertyChangedSignal("Text"):Connect(function()
        clearSearch.Visible = searchBox.Text ~= ""
        if win._suppressSearch then
            return
        end
        local text = searchBox.Text
        if win._mode == "search" and text == win._searchRaw then
            return
        end
        win:_queueSearch(text)
    end))

    -- Window controls: 28x28 r6 tiles in the actions strip, hover ElevatedHover @ 0.30.
    local function iconButton(iconKey: string, xOffset: number, dangerHover: boolean?)
        local btn = win:_new("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, xOffset, 0.5, 0),
            Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 6,
        }, topbar)
        win:_corner(btn, R_CHIP)
        win:_bind(btn, "BackgroundColor3", "ElevatedHover")
        local iconObj, iconIsText, iconTintKey = createIcon(lib, btn, iconKey, 14, {
            Position = UDim2.fromScale(0.5, 0.5),
            ZIndex = 7,
        })
        local iconTintable = iconIsText or iconTintKey ~= nil
        local hovered = false
        local function paintIcon(color: Color3)
            if not iconTintable then
                return
            end
            if iconIsText then
                iconObj.TextColor3 = color
            else
                iconObj.ImageColor3 = color
            end
        end
        local function paint()
            local current = lib._theme
            if hovered and dangerHover then
                btn.BackgroundColor3 = current.Danger
                btn.BackgroundTransparency = 0.82
                paintIcon(current.Danger)
            else
                btn.BackgroundColor3 = current.ElevatedHover
                btn.BackgroundTransparency = hovered and 0.30 or 1
                paintIcon(hovered and current.Text or current.TextDim)
            end
        end
        paint()
        win:_listen(paint)
        winMaid:Add(btn.MouseEnter:Connect(function()
            hovered = true
            paint()
        end))
        winMaid:Add(btn.MouseLeave:Connect(function()
            hovered = false
            paint()
        end))
        return btn
    end

    local minBtn = iconButton("minimize", -44)
    winMaid:Add(minBtn.MouseButton1Click:Connect(function()
        win:Minimize()
    end))

    local closeBtn = iconButton("close", -12, true)
    winMaid:Add(closeBtn.MouseButton1Click:Connect(function()
        -- Close hides the main window; floating panels stay on screen.
        win:Hide()
    end))

    --==================================================================
    -- Sidebar: nav group label, tab list, profile footer
    --==================================================================
    local sidebar = win:_new("Frame", {
        Position = UDim2.fromOffset(0, TOPBAR_HEIGHT + 1),
        Size = UDim2.new(0, SIDEBAR_WIDTH, 1, -(TOPBAR_HEIGHT + 1)),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, panel)

    -- Vertical divider at x=sidebarWidth, Oasis Window.lua sideDivider:
    -- Position (SidebarWidth, TOP+12), Size (1, -(TOP+24)), fades to nothing at both ends.
    local sidebarEdge = win:_new("Frame", {
        Position = UDim2.new(0, SIDEBAR_WIDTH, 0, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT),
        Size = UDim2.new(0, 1, 1, -(TOPBAR_HEIGHT + 24)),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)
    win:_bind(sidebarEdge, "BackgroundColor3", "Divider")
    win:_new("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.15, 0),
            NumberSequenceKeypoint.new(0.85, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, sidebarEdge)

    -- Drag strip only; the old "NAVIGATION" group label is gone (tab list starts at top).
    local sbHeader = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 8),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 4,
    }, sidebar)
    local sbGroupLabel = win:_new("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        Visible = false,
        ZIndex = 5,
    }, sbHeader)

    -- Filter box (only shown when TabFilter is enabled): 26px r6 shell at (10, 8).
    local filterBox = win:_new("TextBox", {
        Name = "TabFilter",
        Position = UDim2.fromOffset(10, 8),
        Size = UDim2.new(1, -20, 0, 26),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = ELEVATED_TRANSPARENCY,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Filter tabs",
        PlaceholderColor3 = theme.TextMuted,
        TextColor3 = theme.Text,
        FontFace = FONT_MED,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        Visible = false,
        ZIndex = 6,
    }, sidebar)
    win:_corner(filterBox, R_CHIP)
    win:_stroke(filterBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 8),
    }, filterBox)
    win:_bind(filterBox, "BackgroundColor3", "Elevated")
    win:_bind(filterBox, "TextColor3", "Text")
    win:_bind(filterBox, "PlaceholderColor3", "TextMuted")
    win._tabsFilterBox = filterBox
    win._sidebar = sidebar
    winMaid:Add(filterBox:GetPropertyChangedSignal("Text"):Connect(function()
        win._tabsFilter = filterBox.Text
        if type(win._applySidebarFilter) == "function" then
            win:_applySidebarFilter(filterBox.Text)
        end
    end))

    local tabsScroll = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 1, -94),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.TextMuted,
        ScrollBarImageTransparency = 0.4,
        ClipsDescendants = true,
        ZIndex = 4,
    }, sidebar)
    win:_bind(tabsScroll, "ScrollBarImageColor3", "TextMuted")
    win._tabsScroll = tabsScroll
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 3),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, tabsScroll)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 10),
        PaddingBottom = UDim.new(0, 10),
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 10),
    }, tabsScroll)
    winMaid:Add(tabsScroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
        if type(win._updateNavIndicator) == "function" then
            win:_updateNavIndicator(true)
        end
    end))

    -- 06_api positions the indicator at x=5 inside its parent; a 5px shim lands it on the row's left edge.
    local navShim = win:_new("Frame", {
        Position = UDim2.fromOffset(5, 0),
        Size = UDim2.new(0, 0, 0, 0),
        BackgroundTransparency = 1,
        ZIndex = 6,
    }, sidebar)
    local navIndicator = win:_new("Frame", {
        Name = "NavIndicator",
        Position = UDim2.fromOffset(5, 46),
        Size = UDim2.fromOffset(3, 16),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 6,
    }, navShim)
    win:_corner(navIndicator, 2)
    win:_bind(navIndicator, "BackgroundColor3", "Accent")
    win._navIndicator = navIndicator

    -- Sidebar bottom: 30px pinned Settings row above a 42px user card, 6/10 side
    -- margins (Oasis Window.lua SidebarBottom: height 94, padding 6/10/10/10, gap 6).
    local footer = win:_new("Frame", {
        Name = "SidebarBottom",
        Position = UDim2.new(0, 0, 1, -94),
        Size = UDim2.new(1, 0, 0, 94),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, sidebar)
    win._sidebarBottom = footer
    local settingsSlot = win:_new("Frame", {
        Name = "SettingsSlot",
        Position = UDim2.fromOffset(10, 6),
        Size = UDim2.new(1, -20, 0, 30),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, footer)
    win._sidebarSettingsSlot = settingsSlot
    local userCard = win:_new("TextButton", {
        Name = "UserCard",
        Position = UDim2.fromOffset(10, 42),
        Size = UDim2.new(1, -20, 0, 42),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.40,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 5,
    }, footer)
    win:_corner(userCard, R_CARD)
    win:_bind(userCard, "BackgroundColor3", "Elevated")
    local userCardHovered = false
    local function paintUserCard()
        userCard.BackgroundTransparency = userCardHovered and 0.25 or 0.40
    end
    win:_listen(paintUserCard)
    winMaid:Add(userCard.MouseEnter:Connect(function()
        userCardHovered = true
        paintUserCard()
    end))
    winMaid:Add(userCard.MouseLeave:Connect(function()
        userCardHovered = false
        paintUserCard()
    end))
    win._userCard = userCard

    local localPlayer = Players.LocalPlayer
    local avatar = win:_new("Frame", {
        Position = UDim2.fromOffset(7, 7),
        Size = UDim2.fromOffset(28, 28),
        BackgroundColor3 = theme.ElevatedHover,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, userCard)
    win:_corner(avatar, 99)
    win:_bind(avatar, "BackgroundColor3", "ElevatedHover")
    local avatarFallback, avatarFallbackIsText, avatarFallbackTintKey = createIcon(lib, avatar, "user", 14, {
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 7,
    })
    if avatarFallbackIsText then
        win:_bind(avatarFallback, "TextColor3", "TextMuted")
    elseif avatarFallbackTintKey ~= nil then
        win:_bind(avatarFallback, "ImageColor3", "TextMuted")
    end
    if localPlayer then
        task.spawn(function()
            local ok, content = pcall(function()
                return Players:GetUserThumbnailAsync(localPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
            end)
            if ok and type(content) == "string" and content ~= "" and not win.Destroyed and avatar.Parent then
                local picture = lib:_new("ImageLabel", {
                    Size = UDim2.fromScale(1, 1),
                    BackgroundTransparency = 1,
                    BorderSizePixel = 0,
                    Image = content,
                    ScaleType = Enum.ScaleType.Crop,
                    ZIndex = 8,
                }, avatar)
                if avatarFallback.Parent then
                    avatarFallback.Visible = false
                end
                winMaid:Add(picture)
            end
        end)
    end

    local profileName = win:_new("TextLabel", {
        Position = UDim2.fromOffset(42, 7),
        Size = UDim2.new(1, -48, 0, 15),
        BackgroundTransparency = 1,
        Text = localPlayer and tostring(localPlayer.DisplayName or localPlayer.Name) or "Player",
        FontFace = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, userCard)
    win:_bind(profileName, "TextColor3", "Text")
    local profileHandle = win:_new("TextLabel", {
        Position = UDim2.fromOffset(42, 22),
        Size = UDim2.new(1, -48, 0, 12),
        BackgroundTransparency = 1,
        Text = localPlayer and ("@" .. tostring(localPlayer.Name)) or "@player",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, userCard)
    win:_bind(profileHandle, "TextColor3", "TextMuted")

    --==================================================================
    -- Content area: page header + scrolling pages
    --==================================================================
    -- Oasis has no in-content page heading; keep the objects (06_api updates their
    -- text for search/favorites) but hidden for normal tab mode.
    local tabTitle = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, TOPBAR_HEIGHT + 14),
        Size = UDim2.new(0, 320, 0, 22),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 16,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 5,
    }, panel)
    win:_bind(tabTitle, "TextColor3", "Text")
    win._tabTitleLabel = tabTitle

    local tabCaption = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, TOPBAR_HEIGHT + 35),
        Size = UDim2.new(0, 320, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 5,
    }, panel)
    win:_bind(tabCaption, "TextColor3", "TextMuted")
    win._tabCaptionLabel = tabCaption

    local pageLine = win:_new("Frame", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT - 1),
        Size = UDim2.new(1, -(SIDEBAR_WIDTH + 28), 0, 1),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 4,
    }, panel)
    win:_bind(pageLine, "BackgroundColor3", "Divider")

    -- Oasis Window.lua Content: Position (SidebarWidth + 14, TOP + 12),
    -- Size (1, -SidebarWidth - 26) — 178..768 / 590 wide at 780.
    local pagesHolder = win:_new("Frame", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT),
        Size = UDim2.new(1, -(SIDEBAR_WIDTH + 26), 1, -(TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        ZIndex = 4,
    }, panel)
    win._pagesHolder = pagesHolder

    --==================================================================
    -- Responsive chrome (Stage 5B): compact sidebar rail under COMPACT_WIDTH,
    -- compact topbar on narrow windows, plus viewport fit / position clamp.
    --==================================================================
    win._sidebarWidth = SIDEBAR_WIDTH
    win._compactSidebar = false
    win._compactTopbar = false
    win._userSized = false

    function win:_viewportSize(): Vector2
        local cam = workspace.CurrentCamera
        if cam then
            return cam.ViewportSize
        end
        return Vector2.new(1920, 1080)
    end

    function win:_applyResponsive()
        if win.Destroyed or not root then
            return
        end
        local w = root.Size.X.Offset
        if w <= 0 then
            w = WINDOW_WIDTH
        end
        local compact = w < COMPACT_WIDTH
        local sw = compact and SIDEBAR_COMPACT_WIDTH or SIDEBAR_WIDTH
        win._compactSidebar = compact
        win._sidebarWidth = sw

        sidebar.Position = UDim2.fromOffset(0, TOPBAR_HEIGHT + 1)
        sidebar.Size = UDim2.new(0, sw, 1, -(TOPBAR_HEIGHT + 1))
        sidebarEdge.Position = UDim2.new(0, sw, 0, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)
        sbGroupLabel.Visible = false
        userCard.Visible = true
        profileName.Visible = not compact
        profileHandle.Visible = not compact
        avatar.Position = UDim2.fromOffset(compact and 4 or 7, 7)

        local contentX = sw + 14
        local contentW = -(contentX + 14)
        tabTitle.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + 14)
        tabTitle.Size = UDim2.new(1, contentW, 0, 22)
        tabCaption.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + 35)
        tabCaption.Size = UDim2.new(1, contentW, 0, 14)
        pageLine.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT - 1)
        pageLine.Size = UDim2.new(1, contentW, 0, 1)
        -- Content gutter follows the rail: x = sw + 14, width = 1, -(sw + 26).
        pagesHolder.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)
        pagesHolder.Size = UDim2.new(1, -(sw + 26), 1, -(TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT))

        -- Compact topbar (< 460): brand hides, search fills the left of the actions strip.
        local compactTop = w < 460
        win._compactTopbar = compactTop
        logoIcon.Visible = not compactTop
        heading.Visible = not compactTop
        nameLabel.Visible = not compactTop
        subtitleLabel.Visible = not compactTop
        if compactTop then
            searchFrame.Position = UDim2.fromOffset(12, 11)
            searchFrame.Size = UDim2.new(1, -96, 0, 28)
        else
            searchFrame.Position = UDim2.new(1, -276, 0, 11)
            searchFrame.Size = UDim2.fromOffset(200, 28)
        end
        if win._tbDrag then
            local dragW = compactTop and 0 or math.max(0, w - 288)
            win._tbDrag.Size = UDim2.new(0, dragW, 0, TOPBAR_HEIGHT)
        end

        if type(win._refreshSidebarFilter) == "function" then
            win:_refreshSidebarFilter()
        else
            win:_layoutSidebarList()
        end
        win:_oasisStyleTabRows()
        if type(win._relayoutHome) == "function" then
            win:_relayoutHome()
        end
        if type(win._updateNavIndicator) == "function" then
            win:_updateNavIndicator(true)
        end
    end

    -- Sidebar row geometry for the compact rail. 03_layout already builds Oasis rows
    -- (h30, r7, icon 15 at x12, label 13 at x36); favorites in 05b matches that layout,
    -- so here we only hide labels and centre the icons when the rail collapses.
    function win:_oasisStyleTabRows()
        local compact = win._compactSidebar == true
        local function styleRow(btn, icon, label)
            if not btn or not btn.Parent then
                return
            end
            if btn.Size.Y.Offset ~= 30 or btn.Size.X.Scale ~= 1 then
                btn.Size = UDim2.new(1, 0, 0, 30)
            end
            if icon then
                -- icon anchors are (0, 0) at 15px: x=12 in full mode; centred in the 36px compact rail row (10.5).
                icon.Position = compact and UDim2.fromOffset(10.5, 7.5) or UDim2.fromOffset(12, 7.5)
            end
            if label then
                if label.Position.X.Offset ~= 36 then
                    label.Position = UDim2.fromOffset(36, 0)
                end
                if label.Size.X.Offset ~= -44 then
                    label.Size = UDim2.new(1, -44, 1, 0)
                end
                label.Visible = not compact
            end
        end
        for _, tab in ipairs(win._tabs or {}) do
            if tab._sidebarButton and tab._sidebarButton.Parent then
                styleRow(tab._sidebarButton, tab._sidebarIcon, tab._sidebarLabel)
            end
        end
        if win._favButton and win._favButton.Parent then
            styleRow(win._favButton, win._favIcon, win._favLabel)
        end
    end

    -- 06_api computes tabsScroll geometry for the old layout; override with Oasis numbers.
    function win:_layoutSidebarList()
        local compact = win._compactSidebar == true
        if compact then
            filterBox.Visible = false
            tabsScroll.Position = UDim2.fromOffset(0, 4)
            tabsScroll.Size = UDim2.new(1, 0, 1, -98)
        elseif filterBox.Visible then
            tabsScroll.Position = UDim2.fromOffset(0, 40)
            tabsScroll.Size = UDim2.new(1, 0, 1, -134)
        else
            tabsScroll.Position = UDim2.fromOffset(0, 0)
            tabsScroll.Size = UDim2.new(1, 0, 1, -94)
        end
    end

    local baseRefreshFilter = win._refreshSidebarFilter
    if type(baseRefreshFilter) == "function" then
        win._refreshSidebarFilter = function(self)
            baseRefreshFilter(self)
            win:_layoutSidebarList()
        end
    end
    local baseUpdateNav = win._updateNavIndicator
    if type(baseUpdateNav) == "function" then
        win._updateNavIndicator = function(self, instant)
            win:_oasisStyleTabRows()
            return baseUpdateNav(self, instant)
        end
    end

    function win:_fitToViewport(center: boolean?)
        if win.Destroyed or not root then
            return
        end
        local vp = win:_viewportSize()
        local maxW = math.max(160, vp.X - WINDOW_MARGIN * 2)
        local maxH = math.max(160, vp.Y - WINDOW_MARGIN * 2)
        local minW = math.min(WINDOW_FIT_MIN_WIDTH, maxW)
        local minH = math.min(WINDOW_FIT_MIN_HEIGHT, maxH)
        local w, h
        if win._userSized and not center then
            local cur = root.Size
            w = math.clamp(cur.X.Offset, minW, math.min(2400, maxW))
            h = math.clamp(cur.Y.Offset, minH, math.min(1600, maxH))
        else
            w = math.clamp(math.min(WINDOW_WIDTH, maxW), minW, math.min(2400, maxW))
            h = math.clamp(math.min(WINDOW_HEIGHT, maxH), minH, math.min(1600, maxH))
        end
        root.Size = UDim2.fromOffset(w, h)
        local limX = math.max(0, vp.X - w)
        local limY = math.max(0, vp.Y - h)
        local px = root.Position.X.Offset
        local py = root.Position.Y.Offset
        if center then
            px = math.floor(limX / 2)
            py = math.floor(limY / 2)
        else
            px = math.clamp(px, 0, limX)
            py = math.clamp(py, 0, limY)
        end
        root.Position = UDim2.fromOffset(px, py)
        win:_applyResponsive()
        -- R13: resizing or a viewport change re-clamps every open floating panel.
        if type(win._panels) == "table" then
            for _, p in pairs(win._panels) do
                if p and not p._destroyed and type(p.ClampToViewport) == "function" then
                    p:ClampToViewport(false)
                end
            end
        end
        if type(win._positionMiniBar) == "function" then
            win:_positionMiniBar()
        end
    end

    win:_applyResponsive()

    local function bindViewportSize(cam)
        if win._viewportConn then
            pcall(function()
                win._viewportConn:Disconnect()
            end)
            win._viewportConn = nil
        end
        if cam then
            win._viewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
                if not win.Destroyed then
                    win:_fitToViewport(false)
                end
            end)
            winMaid:Add(win._viewportConn)
        end
    end
    bindViewportSize(workspace.CurrentCamera)
    winMaid:Add(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        bindViewportSize(workspace.CurrentCamera)
        if not win.Destroyed then
            win:_fitToViewport(false)
        end
    end))
