--==================================================================================
-- Window creation — frame, topbar, sidebar, page stack, favorites/search grids,
-- floating layer, mini bar, settings shell. Key gate + settings UI follow.
--==================================================================================

function Library:CreateWindow(options: WindowOptions?)
    options = options or {}
    local lib = self
    lib._destroyed = false
    lib.Destroyed = false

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

    local loading = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Visible = false,
        Active = true,
        ZIndex = 100,
    }, gui)
    win._loadingFrame = loading
    win:_bind(loading, "BackgroundColor3", "Background")

    local loadingGroup = win:_new("CanvasGroup", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        GroupTransparency = 0,
        ZIndex = 101,
    }, loading)

    local loadCard = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(360, 240),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 102,
    }, loadingGroup)
    win:_corner(loadCard, R_SHEET)
    win:_stroke(loadCard, 1)
    win:_bind(loadCard, "BackgroundColor3", "Elevated")
    local loadShadow = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 5),
        Size = UDim2.fromOffset(360, 240),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.6,
        BorderSizePixel = 0,
        ZIndex = 101,
    }, loadingGroup)
    win:_corner(loadShadow, R_SHEET)
    win:_bind(loadShadow, "BackgroundColor3", "Shadow")
    local loadIconBox = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0, 24),
        Size = UDim2.fromOffset(60, 60),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 103,
    }, loadCard)
    win:_corner(loadIconBox, R_SHEET)
    win:_stroke(loadIconBox)
    win:_bind(loadIconBox, "BackgroundColor3", "Interactive")
    local loadLogo, loadLogoIsText, loadLogoTintKey = createIcon(lib, loadIconBox, icon or "zap", 28, {
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 104,
    })
    if loadLogoIsText then
        win:_bind(loadLogo, "TextColor3", "Accent")
    elseif loadLogoTintKey ~= nil then
        win:_bind(loadLogo, "ImageColor3", "Accent")
    end

    local loadTitle = win:_new("TextLabel", {
        Position = UDim2.new(0, 0, 0, 86),
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        Text = loadingTitle,
        Font = FONT_BOLD,
        TextSize = 21,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 103,
    }, loadCard)
    win:_bind(loadTitle, "TextColor3", "Text")

    local loadSub = win:_new("TextLabel", {
        Position = UDim2.new(0, 0, 0, 114),
        Size = UDim2.new(1, 0, 0, 18),
        BackgroundTransparency = 1,
        Text = loadingSubtitle,
        Font = FONT,
        TextSize = 13,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 103,
    }, loadCard)
    win:_bind(loadSub, "TextColor3", "SubText")

    local loadTrack = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 1, -18),
        Size = UDim2.fromOffset(160, 4),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 103,
    }, loadCard)
    win:_corner(loadTrack, 2)
    win:_bind(loadTrack, "BackgroundColor3", "Interactive")

    local loadFill = win:_new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 104,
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

    local shadow = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 8),
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.66,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, root)
    win:_corner(shadow, R_PANEL)
    win:_bind(shadow, "BackgroundColor3", "Shadow")
    win:_listen(function()
        local current = lib._theme
        local light = (current.Background.R * 0.299 + current.Background.G * 0.587 + current.Background.B * 0.114) > 0.6
        shadow.BackgroundTransparency = light and 0.84 or 0.66
    end)

    local panel = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 2,
    }, root)
    win:_corner(panel, R_PANEL)
    win:_stroke(panel, 1)
    win:_bind(panel, "BackgroundColor3", "Background")
    win:_bind(panel, "BackgroundTransparency", "WindowTransparency")
    win._panel = panel

    -- Faint top wash: BackgroundAlt fading to transparent, clipped to the panel radius.
    local wash = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 170),
        BackgroundColor3 = theme.BackgroundAlt or theme.Background,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 2,
    }, panel)
    win:_corner(wash, R_PANEL)
    win:_bind(wash, "BackgroundColor3", "BackgroundAlt")
    win:_new("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.74),
            NumberSequenceKeypoint.new(0.5, 0.9),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, wash)

    --==================================================================
    -- Global topbar: brand, subtitle, search, window controls
    --==================================================================
    local topbar = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, TOPBAR_HEIGHT),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, panel)

    local logoIcon, logoIsText, logoTintKey = createIcon(lib, topbar, icon or "zap", 20, {
        Position = UDim2.fromOffset(27, 26),
        ZIndex = 6,
    })
    if logoIsText then
        win:_bind(logoIcon, "TextColor3", "Accent")
    elseif logoTintKey ~= nil then
        win:_bind(logoIcon, "ImageColor3", "Accent")
    end

    local nameLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(48, 8),
        Size = UDim2.new(1, -360, 0, 20),
        BackgroundTransparency = 1,
        Text = name,
        Font = FONT_BOLD,
        TextSize = 15,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, topbar)
    win:_bind(nameLabel, "TextColor3", "Text")

    local subtitleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(48, 27),
        Size = UDim2.new(1, -360, 0, 14),
        BackgroundTransparency = 1,
        Text = tostring(options.Subtitle or "OllieUI"),
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, topbar)
    win:_bind(subtitleLabel, "TextColor3", "SubText")

    local topbarLine = win:_new("Frame", {
        Position = UDim2.fromOffset(12, TOPBAR_HEIGHT - 1),
        Size = UDim2.new(1, -24, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.08,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, topbar)
    win:_bind(topbarLine, "BackgroundColor3", "Stroke")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.1, 0),
            NumberSequenceKeypoint.new(0.9, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, topbarLine)

    local searchBox = win:_new("TextBox", {
        Position = UDim2.new(1, -284, 0, 12),
        Size = UDim2.fromOffset(190, 28),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Search features",
        PlaceholderColor3 = theme.SubText,
        TextColor3 = theme.Text,
        Font = FONT,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        ZIndex = 5,
    }, topbar)
    win:_corner(searchBox, R_CHIP)
    local searchStroke = win:_stroke(searchBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 28),
        PaddingRight = UDim.new(0, 26),
    }, searchBox)
    win:_bind(searchBox, "BackgroundColor3", "Elevated")
    win:_bind(searchBox, "TextColor3", "Text")
    win:_bind(searchBox, "PlaceholderColor3", "SubText")

    local searchIcon, searchIconIsText, searchIconTintKey = createIcon(lib, topbar, "search", 13, {
        Position = UDim2.new(1, -269, 0, 26),
        ZIndex = 6,
    })
    local searchIconTintable = searchIconIsText or searchIconTintKey ~= nil
    win._searchBox = searchBox

    local clearSearch = win:_new("TextButton", {
        Position = UDim2.new(1, -118, 0, 17),
        Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = theme.Interactive,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Visible = false,
        ZIndex = 6,
    }, topbar)
    win:_corner(clearSearch, R_MICRO)
    win:_bind(clearSearch, "BackgroundColor3", "Interactive")
    local clearIcon, clearIsText, clearTintKey = createIcon(lib, clearSearch, "close", 9, {
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 7,
    })
    local clearTintable = clearIsText or clearTintKey ~= nil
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
    paintClearIcon(theme.SubText)
    winMaid:Add(clearSearch.MouseEnter:Connect(function()
        clearSearch.BackgroundTransparency = 0.35
        paintClearIcon(lib._theme.Text)
    end))
    winMaid:Add(clearSearch.MouseLeave:Connect(function()
        clearSearch.BackgroundTransparency = 1
        paintClearIcon(lib._theme.SubText)
    end))
    winMaid:Add(clearSearch.MouseButton1Click:Connect(function()
        searchBox.Text = ""
    end))

    local searchFocused = false
    local function paintSearchStroke()
        local current = lib._theme
        searchStroke.Color = searchFocused and current.Accent or current.Stroke
        searchStroke.Transparency = searchFocused and 0.2 or current.StrokeTransparency
        if searchIconTintable then
            local tint = searchFocused and current.Accent or current.SubText
            if searchIconIsText then
                searchIcon.TextColor3 = tint
            else
                searchIcon.ImageColor3 = tint
            end
        end
        paintClearIcon(current.SubText)
    end
    win:_listen(paintSearchStroke)
    winMaid:Add(searchBox.Focused:Connect(function()
        searchFocused = true
        paintSearchStroke()
    end))
    winMaid:Add(searchBox.FocusLost:Connect(function()
        searchFocused = false
        paintSearchStroke()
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

    -- Window controls: flat 28px tiles, wash on hover, red wash on close.
    local function iconButton(iconKey: string, xOffset: number, dangerHover: boolean?)
        local btn = win:_new("TextButton", {
            Position = UDim2.new(1, xOffset, 0, 12),
            Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = theme.Interactive,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 6,
        }, topbar)
        win:_corner(btn, R_CHIP)
        win:_bind(btn, "BackgroundColor3", "Interactive")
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
                btn.BackgroundColor3 = current.Interactive
                btn.BackgroundTransparency = hovered and 0.3 or 1
                paintIcon(hovered and current.Text or current.SubText)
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

    local minBtn = iconButton("minimize", -74)
    winMaid:Add(minBtn.MouseButton1Click:Connect(function()
        win:Minimize()
    end))

    local closeBtn = iconButton("close", -42, true)
    winMaid:Add(closeBtn.MouseButton1Click:Connect(function()
        -- Close hides the main window; floating panels stay on screen.
        win:Hide()
    end))

    --==================================================================
    -- Sidebar: nav group label, tab list, profile footer
    --==================================================================
    local sidebar = win:_new("Frame", {
        Position = UDim2.fromOffset(0, TOPBAR_HEIGHT),
        Size = UDim2.new(0, SIDEBAR_WIDTH, 1, -TOPBAR_HEIGHT),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, panel)

    local sidebarEdge = win:_new("Frame", {
        Position = UDim2.new(0, SIDEBAR_WIDTH, 0, TOPBAR_HEIGHT + 12),
        Size = UDim2.new(0, 1, 1, -(TOPBAR_HEIGHT + 24)),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.1,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)
    win:_bind(sidebarEdge, "BackgroundColor3", "Stroke")
    win:_new("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.12, 0),
            NumberSequenceKeypoint.new(0.88, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, sidebarEdge)

    local sbHeader = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 6),
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 4,
    }, sidebar)
    local sbGroupLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(16, 0),
        Size = UDim2.new(1, -24, 1, 0),
        BackgroundTransparency = 1,
        Text = "NAVIGATION",
        Font = FONT_BOLD,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 5,
    }, sbHeader)
    win:_bind(sbGroupLabel, "TextColor3", "SubText")

    local filterBox = win:_new("TextBox", {
        Name = "TabFilter",
        Position = UDim2.fromOffset(8, 34),
        Size = UDim2.new(1, -16, 0, 26),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Filter tabs",
        PlaceholderColor3 = theme.SubText,
        TextColor3 = theme.Text,
        Font = FONT,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        Visible = false,
        ZIndex = 5,
    }, sidebar)
    win:_corner(filterBox, R_CHIP)
    win:_stroke(filterBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 8),
    }, filterBox)
    win:_bind(filterBox, "BackgroundColor3", "Elevated")
    win:_bind(filterBox, "TextColor3", "Text")
    win:_bind(filterBox, "PlaceholderColor3", "SubText")
    win._tabsFilterBox = filterBox
    win._sidebar = sidebar
    winMaid:Add(filterBox:GetPropertyChangedSignal("Text"):Connect(function()
        win._tabsFilter = filterBox.Text
        if type(win._applySidebarFilter) == "function" then
            win:_applySidebarFilter(filterBox.Text)
        end
    end))

    local tabsScroll = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(8, 34),
        Size = UDim2.new(1, -16, 1, -34 - 84),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.Interactive,
        ClipsDescendants = true,
        ZIndex = 4,
    }, sidebar)
    win:_bind(tabsScroll, "ScrollBarImageColor3", "Interactive")
    win._tabsScroll = tabsScroll
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 3),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, tabsScroll)
    winMaid:Add(tabsScroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
        if type(win._updateNavIndicator) == "function" then
            win:_updateNavIndicator(true)
        end
    end))

    local navIndicator = win:_new("Frame", {
        Name = "NavIndicator",
        Position = UDim2.fromOffset(5, 46),
        Size = UDim2.fromOffset(3, 16),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 6,
    }, sidebar)
    win:_corner(navIndicator, R_MICRO)
    win:_bind(navIndicator, "BackgroundColor3", "Accent")
    win._navIndicator = navIndicator

    local footer = win:_new("Frame", {
        Position = UDim2.new(0, 0, 1, -80),
        Size = UDim2.new(1, 0, 0, 80),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, sidebar)
    local footerLine = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.08,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, footer)
    win:_bind(footerLine, "BackgroundColor3", "Stroke")

    local localPlayer = Players.LocalPlayer
    local avatar = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 24),
        Size = UDim2.fromOffset(32, 32),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 5,
    }, footer)
    win:_corner(avatar, 99)
    win:_stroke(avatar, 1)
    win:_bind(avatar, "BackgroundColor3", "Interactive")
    local avatarFallback, avatarFallbackIsText, avatarFallbackTintKey = createIcon(lib, avatar, "user", 14, {
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 6,
    })
    if avatarFallbackIsText then
        win:_bind(avatarFallback, "TextColor3", "SubText")
    elseif avatarFallbackTintKey ~= nil then
        win:_bind(avatarFallback, "ImageColor3", "SubText")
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
                    ZIndex = 7,
                }, avatar)
                if avatarFallback.Parent then
                    avatarFallback.Visible = false
                end
                winMaid:Add(picture)
            end
        end)
    end

    local profileName = win:_new("TextLabel", {
        Position = UDim2.fromOffset(50, 22),
        Size = UDim2.new(1, -88, 0, 16),
        BackgroundTransparency = 1,
        Text = localPlayer and tostring(localPlayer.DisplayName or localPlayer.Name) or "Player",
        Font = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, footer)
    win:_bind(profileName, "TextColor3", "Text")
    local profileHandle = win:_new("TextLabel", {
        Position = UDim2.fromOffset(50, 38),
        Size = UDim2.new(1, -88, 0, 13),
        BackgroundTransparency = 1,
        Text = localPlayer and ("@" .. tostring(localPlayer.Name)) or "@player",
        Font = FONT,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, footer)
    win:_bind(profileHandle, "TextColor3", "SubText")

    --==================================================================
    -- Content area: page header + scrolling pages
    --==================================================================
    local tabTitle = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 20, TOPBAR_HEIGHT + 10),
        Size = UDim2.new(0, 320, 0, 22),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_BOLD,
        TextSize = 16,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, panel)
    win:_bind(tabTitle, "TextColor3", "Text")
    win._tabTitleLabel = tabTitle

    local tabCaption = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 20, TOPBAR_HEIGHT + 31),
        Size = UDim2.new(0, 320, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, panel)
    win:_bind(tabCaption, "TextColor3", "SubText")
    win._tabCaptionLabel = tabCaption

    local pageLine = win:_new("Frame", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 20, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT - 1),
        Size = UDim2.new(1, -(SIDEBAR_WIDTH + 40), 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.1,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)
    win:_bind(pageLine, "BackgroundColor3", "Stroke")

    local pagesHolder = win:_new("Frame", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT),
        Size = UDim2.new(1, -SIDEBAR_WIDTH, 1, -(TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)),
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

        sidebar.Size = UDim2.new(0, sw, 1, -TOPBAR_HEIGHT)
        sidebarEdge.Position = UDim2.new(0, sw, 0, TOPBAR_HEIGHT + 12)
        sbGroupLabel.Visible = not compact
        profileName.Visible = not compact
        profileHandle.Visible = not compact
        avatar.Position = UDim2.fromOffset(12, compact and 10 or 24)
        if win._settingsGear then
            local gear = win._settingsGear.button
            if compact then
                gear.AnchorPoint = Vector2.new(0.5, 0.5)
                gear.Position = UDim2.new(0.5, 0, 0, 62)
            else
                gear.AnchorPoint = Vector2.new(1, 0.5)
                gear.Position = UDim2.new(1, -8, 0, 40)
            end
        end

        local contentX = sw + 20
        local contentW = -(contentX + 20)
        tabTitle.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + 10)
        tabTitle.Size = UDim2.new(1, contentW, 0, 22)
        tabCaption.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + 31)
        tabCaption.Size = UDim2.new(1, contentW, 0, 14)
        pageLine.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT - 1)
        pageLine.Size = UDim2.new(1, contentW, 0, 1)
        pagesHolder.Position = UDim2.fromOffset(sw, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)
        pagesHolder.Size = UDim2.new(1, -sw, 1, -(TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT))

        local rowH = compact and 40 or METRICS.SidebarRow
        local iconY = compact and 20 or 17
        for _, tab in ipairs(win._tabs) do
            local btn = tab._sidebarButton
            if btn and btn.Parent then
                btn.Size = UDim2.new(1, 0, 0, rowH)
                if tab._sidebarIcon then
                    tab._sidebarIcon.Position = UDim2.fromOffset(20, iconY)
                end
                if tab._sidebarLabel then
                    tab._sidebarLabel.Visible = not compact
                end
            end
        end
        if win._favButton then
            win._favButton.Size = UDim2.new(1, 0, 0, rowH)
            if win._favIcon then
                win._favIcon.Position = UDim2.fromOffset(20, iconY)
            end
        end
        if win._favLabel then
            win._favLabel.Visible = not compact
        end

        local compactTop = w < 460
        win._compactTopbar = compactTop
        logoIcon.Visible = not compactTop
        nameLabel.Visible = not compactTop
        subtitleLabel.Visible = not compactTop
        if compactTop then
            searchBox.Position = UDim2.fromOffset(12, 12)
            searchBox.Size = UDim2.new(1, -96, 0, METRICS.SearchHeight)
            searchIcon.Position = UDim2.fromOffset(27, 26)
            clearSearch.Position = UDim2.new(1, -106, 0, 17)
        else
            searchBox.Position = UDim2.new(1, -284, 0, 12)
            searchBox.Size = UDim2.fromOffset(METRICS.SearchWidth, METRICS.SearchHeight)
            searchIcon.Position = UDim2.new(1, -269, 0, 26)
            clearSearch.Position = UDim2.new(1, -118, 0, 17)
        end
        if win._tbDrag then
            local dragW = compactTop and 0 or math.max(0, w - 284 - 12)
            win._tbDrag.Size = UDim2.new(0, dragW, 0, TOPBAR_HEIGHT)
        end

        if type(win._refreshSidebarFilter) == "function" then
            win:_refreshSidebarFilter()
        end
        if type(win._relayoutHome) == "function" then
            win:_relayoutHome()
        end
        if type(win._updateNavIndicator) == "function" then
            win:_updateNavIndicator(true)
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
