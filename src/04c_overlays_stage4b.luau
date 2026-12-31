--==================================================================================
-- Stage 4B: shared overlay & system layer
--   Tooltips, Context Menus, Dialogs/Confirm, Loading Overlay, Command Palette,
--   Keybind Overlay, Watermark. Everything lives on one GUI-level overlay root
--   above the windows and is bound to the live theme.
--==================================================================================

local OVERLAY = {
    RootZ = 450,
    Layers = {
        watermark = 1,
        keybinds = 2,
        menu = 3,
        modal = 4,
        palette = 5,
        tooltip = 6,
    },
    Width = 184,
    CardMenuWidth = 190,
    RowHeight = 26,
    SeparatorHeight = 7,
    DialogWidth = 340,
    PaletteWidth = 520,
    PaletteRow = 32,
    PaletteVisibleRows = 6,
    KeybindWidth = 210,
    KeybindRowHeight = 17,
    WatermarkHeight = 28,
}

-- Bind a theme property whose binding dies with a scoped Maid instead of the window.
function Library:_bindTo(win: any, maid: any, obj: Instance, prop: string, key: string)
    local target = self:_bindTheme(obj, prop, key)
    if maid then
        maid:AddCleanup(function()
            target.alive = false
        end)
    end
    return target
end

-- Radius registration that drops out of the live-radius table when the overlay closes.
function Window:_cornerIn(maid: any, parent: Instance, radius: number?)
    local corner = self:_corner(parent, radius)
    if maid then
        maid:AddCleanup(function()
            self._corners[corner] = nil
        end)
    end
    return corner
end

--==================================================================================
-- Shared overlay root + layers
--==================================================================================

function Library:_ensureOverlay(): any
    local gui = self:_ensureGui()
    if self._overlayLayers and self._overlayLayers.root and self._overlayLayers.root.Parent == gui then
        return self._overlayLayers
    end
    local root = self:_new("Frame", {
        Name = "OverlayRoot",
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = false,
        ZIndex = OVERLAY.RootZ,
    }, gui)
    local layers: any = { root = root }
    for name, z in pairs(OVERLAY.Layers) do
        layers[name] = self:_new("Frame", {
            Name = "Overlay_" .. name,
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Active = false,
            ZIndex = z,
        }, root)
    end
    self._overlayLayers = layers
    if type(UserInputService) == "table" and UserInputService.InputChanged then
        if self._guiMaid then
            self._guiMaid:Add(UserInputService.InputChanged:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                    self._pointer = Vector2.new(input.Position.X, input.Position.Y)
                end
            end))
        end
    end
    return layers
end

--==================================================================================
-- Tooltips
--==================================================================================

function Library:_ensureTooltipFrame(): Instance
    local layers = self:_ensureOverlay()
    if self._tooltipFrame and self._tooltipFrame.Parent then
        return self._tooltipFrame
    end
    local frame = self:_new("Frame", {
        Name = "Tooltip",
        Size = UDim2.fromOffset(120, 26),
        BackgroundColor3 = self._theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
        ZIndex = 2,
    }, layers.tooltip)
    self:_new("UICorner", { CornerRadius = UDim.new(0, 5) }, frame)
    local stroke = self:_new("UIStroke", {
        Thickness = 1,
        Color = self._theme.Stroke,
        Transparency = 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)
    local label = self:_new("TextLabel", {
        Position = UDim2.fromOffset(8, 5),
        Size = UDim2.new(1, -16, 1, -10),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = self._theme.TextDim or self._theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        ZIndex = 3,
    }, frame)
    self._tooltipFrame = frame
    self._tooltipLabel = label
    self:_listenTheme(self._guiMaid, function(t)
        frame.BackgroundColor3 = t.Elevated
        stroke.Color = t.Stroke
        label.TextColor3 = t.TextDim or t.SubText
    end)
    return frame
end

function Library:_hideTooltip()
    self._tooltipToken = (tonumber(self._tooltipToken) or 0) + 1
    if self._tooltipFrame then
        self._tooltipFrame.Visible = false
    end
end

function Library:_showTooltipNow(text: string, position: Vector2?)
    local frame = self:_ensureTooltipFrame()
    local label = self._tooltipLabel
    text = tostring(text or "")
    if text == "" then
        frame.Visible = false
        return
    end
    local ok, bounds = pcall(function()
        return TextService:GetTextSize(text, 11, FONT_ENUM.FONT, Vector2.new(224, 1000))
    end)
    local textW, textH = 120, 14
    if ok and bounds and typeof(bounds) == "Vector2" then
        textW = math.clamp(math.ceil(bounds.X), 1, 224)
        textH = math.clamp(math.ceil(bounds.Y), 14, 1000)
    end
    label.Text = text
    label.TextWrapped = true
    label.TextYAlignment = Enum.TextYAlignment.Top
    local width = math.clamp(textW + 16, 24, 240)
    local height = math.clamp(textH + 10, 24, 1010)
    label.Size = UDim2.new(1, -16, 1, -10)
    label.Position = UDim2.fromOffset(8, 5)
    frame.Size = UDim2.fromOffset(width, height)
    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local p = position or self._pointer
    if not p then
        local okPos, mouse = pcall(function()
            return UserInputService:GetMouseLocation()
        end)
        p = (okPos and mouse) or Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    local x = p.X + 14
    local y = p.Y + 18
    if y + height > vp.Y - 6 then
        y = p.Y - height - 8
    end
    x = math.clamp(x, 6, math.max(6, vp.X - width - 6))
    y = math.clamp(y, 6, math.max(6, vp.Y - height - 6))
    frame.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
    frame.Visible = true
end

function Library:_showTooltip(text: string, position: Vector2?, delay: number?)
    text = tostring(text or "")
    if text == "" then
        self:_hideTooltip()
        return
    end
    local token = (tonumber(self._tooltipToken) or 0) + 1
    self._tooltipToken = token
    local waitFor = tonumber(delay) or 0.5
    if waitFor <= 0 then
        self:_showTooltipNow(text, position)
        return
    end
    task.delay(waitFor, function()
        if self._tooltipToken == token and not self._destroyed then
            self:_showTooltipNow(text, position)
        end
    end)
end

-- Hover target helper used by Window:SetTooltip and initElement descriptions.
function Window:_attachTooltip(target: Instance, textOrFn: any)
    if not target or typeof(target) ~= "Instance" then
        return nil
    end
    local win = self
    local handle: any = { _active = true }
    local function resolve(): string
        if not handle._active then
            return ""
        end
        local value = textOrFn
        if type(value) == "function" then
            local ok, result = pcall(value)
            value = ok and result or ""
        end
        return value ~= nil and tostring(value) or ""
    end
    local function show()
        local text = resolve()
        if text ~= "" then
            local pos = Library._pointer
            if Library._activeWindow ~= win and #Library._windows == 1 then
                Library._activeWindow = win
            end
            Library:_showTooltip(text, pos)
        end
    end
    win._maid:Add(target.MouseEnter:Connect(show))
    win._maid:Add(target.MouseLeave:Connect(function()
        Library:_hideTooltip()
    end))
    win._maid:Add(target.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            Library:_hideTooltip()
        end
    end))
    handle.Remove = function()
        handle._active = false
        Library:_hideTooltip()
    end
    return handle
end

function Window:SetTooltip(target: Instance, textOrFn: any)
    if self.Destroyed then
        return nil
    end
    return self:_attachTooltip(target, textOrFn)
end

--==================================================================================
-- Context menus
--==================================================================================

function Window:CloseContextMenu()
    local menu = self._contextMenu
    if not menu then
        return
    end
    self._contextMenu = nil
    menu._closed = true
    pcall(function()
        menu._maid:Destroy()
    end)
end

function Window:ShowContextMenu(items: any, position: any?, opts: any?)
    if self.Destroyed then
        return nil
    end
    self:CloseContextMenu()
    Library:_hideTooltip()
    if type(items) ~= "table" or #items == 0 then
        return nil
    end
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end

    local menuOpts: any = type(opts) == "table" and opts or {}
    local menuWidth = tonumber(type(opts) == "number" and opts or menuOpts.Width) or OVERLAY.Width
    menuWidth = math.clamp(menuWidth, 120, 320)
    local menuTitle = menuOpts.Title
    if menuTitle ~= nil then
        menuTitle = tostring(menuTitle)
        if menuTitle == "" then
            menuTitle = nil
        end
    end

    local entries = {}
    for _, item in ipairs(items) do
        if item == "-" or (type(item) == "table" and (item.Separator == true or item.Name == "-")) then
            entries[#entries + 1] = { separator = true }
        elseif type(item) == "table" then
            local name = item.Name or item.Title or item.Text or item.Label
            if name ~= nil then
                entries[#entries + 1] = {
                    name = tostring(name),
                    icon = item.Icon,
                    hint = item.Hint,
                    checked = item.Checked,
                    danger = item.Danger == true,
                    disabled = item.Disabled == true,
                    callback = item.Callback,
                }
            end
        end
    end
    if #entries == 0 then
        maid:Destroy()
        return nil
    end

    -- Panel height is known before build so the menu can clamp against the viewport.
    local contentHeight = menuTitle and 20 or 0
    local itemCount = menuTitle and 1 or 0
    for _, entry in ipairs(entries) do
        contentHeight += entry.separator and OVERLAY.SeparatorHeight or OVERLAY.RowHeight
        itemCount += 1
    end
    local height = 8 + contentHeight + math.max(0, itemCount - 1) * 1

    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local pos = position
    if type(pos) ~= "table" or pos.X == nil or pos.Y == nil then
        local okPos, mouse = pcall(function()
            return UserInputService:GetMouseLocation()
        end)
        pos = (okPos and mouse) or Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    local x = math.clamp(pos.X + 2, 8, math.max(8, vp.X - menuWidth - 8))
    local y = math.clamp(pos.Y + 2, 8, math.max(8, vp.Y - height - 8))

    local shadow = win:_new("Frame", {
        Position = UDim2.fromOffset(x, y + 4),
        Size = UDim2.fromOffset(menuWidth, height),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.62,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, layers.menu)
    win:_cornerIn(maid, shadow, R_CARD)
    bind(shadow, "BackgroundColor3", "Shadow")
    maid:Add(shadow)

    local panel = win:_new("Frame", {
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(menuWidth, height),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ClipsDescendants = false,
        Active = true,
        ZIndex = 2,
    }, layers.menu)
    win:_cornerIn(maid, panel, R_CARD)
    bind(panel, "BackgroundColor3", "Elevated")
    local panelStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 0.40,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, panel)
    bind(panelStroke, "Color", "Stroke")
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 4),
        PaddingLeft = UDim.new(0, 4),
        PaddingRight = UDim.new(0, 4),
    }, panel)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, 1),
    }, panel)
    local panelScale = win:_new("UIScale", { Scale = 0.96 }, panel)
    local scaleTween = TweenService:Create(panelScale, TweenInfo.new(0.14, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1 })
    maid:Add(scaleTween)
    scaleTween:Play()
    maid:Add(panel)
    maid:AddCleanup(function()
        win._contextMenu = nil
    end)

    local menu: any = {
        Frame = panel,
        _maid = maid,
        _closed = false,
    }
    local function close()
        if win._contextMenu == menu then
            win:CloseContextMenu()
        end
    end
    menu.Close = close
    win._contextMenu = menu

    local layoutOrder = 0
    if menuTitle then
        layoutOrder += 1
        local titleLabel = win:_new("TextLabel", {
            LayoutOrder = layoutOrder,
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            Text = menuTitle,
            FontFace = FONT_BOLD,
            TextSize = 11,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 5,
        }, panel)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 6),
            PaddingRight = UDim.new(0, 6),
        }, titleLabel)
        bind(titleLabel, "TextColor3", "TextMuted")
    end
    for _, entry in ipairs(entries) do
        layoutOrder += 1
        if entry.separator then
            local holder = win:_new("Frame", {
                LayoutOrder = layoutOrder,
                Size = UDim2.new(1, 0, 0, OVERLAY.SeparatorHeight),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                ZIndex = 3,
            }, panel)
            local line = win:_new("Frame", {
                Position = UDim2.new(0, 4, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                Size = UDim2.new(1, -8, 0, 1),
                BackgroundColor3 = theme.Divider,
                BorderSizePixel = 0,
                ZIndex = 4,
            }, holder)
            bind(line, "BackgroundColor3", "Divider")
        else
            local row = win:_new("TextButton", {
                LayoutOrder = layoutOrder,
                Size = UDim2.new(1, 0, 0, OVERLAY.RowHeight),
                BackgroundColor3 = theme.ElevatedHover,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 4,
            }, panel)
            win:_cornerIn(maid, row, 5)
            bind(row, "BackgroundColor3", "ElevatedHover")
            local padLeft = 8
            if entry.icon ~= nil and entry.icon ~= false then
                local obj, isText = createIcon(win, row, entry.icon, 14, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(0, 8, 0.5, 0),
                    ZIndex = 5,
                })
                local tint = entry.disabled and "TextDim" or (entry.danger and "Danger" or "TextDim")
                bind(obj, isText and "TextColor3" or "ImageColor3", tint ~= "TextDim" and tint or "TextDim")
                if entry.disabled then
                    if isText then
                        obj.TextTransparency = 0.6
                    else
                        obj.ImageTransparency = 0.6
                    end
                end
                padLeft = 30
            end
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(padLeft, 0),
                Size = UDim2.new(1, -(padLeft + 28), 1, 0),
                BackgroundTransparency = 1,
                Text = entry.name,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
            }, row)
            local tintKey = entry.danger and "Danger" or "Text"
            bind(label, "TextColor3", tintKey)
            if entry.disabled then
                label.TextTransparency = 0.6
            end
            if entry.checked ~= nil then
                local check, checkIsText = createIcon(win, row, "check", 13, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(1, -21, 0.5, 0),
                    ZIndex = 6,
                })
                bind(check, checkIsText and "TextColor3" or "ImageColor3", "Accent")
                if checkIsText then
                    check.TextTransparency = entry.checked and 0 or 1
                else
                    check.ImageTransparency = entry.checked and 0 or 1
                end
            elseif entry.hint ~= nil then
                local hint = win:_new("TextLabel", {
                    Position = UDim2.new(1, -68, 0, 0),
                    Size = UDim2.fromOffset(60, OVERLAY.RowHeight),
                    BackgroundTransparency = 1,
                    Text = tostring(entry.hint),
                    FontFace = FONT,
                    TextSize = 11,
                    TextColor3 = theme.TextMuted,
                    TextXAlignment = Enum.TextXAlignment.Right,
                    TextYAlignment = Enum.TextYAlignment.Center,
                    TextTruncate = Enum.TextTruncate.AtEnd,
                    ZIndex = 5,
                }, row)
                bind(hint, "TextColor3", "TextMuted")
            end
            if entry.disabled then
                row.Active = false
            else
                maid:Add(row.MouseEnter:Connect(function()
                    row.BackgroundTransparency = 0
                end))
                maid:Add(row.MouseLeave:Connect(function()
                    row.BackgroundTransparency = 1
                end))
                maid:Add(row.MouseButton1Click:Connect(function()
                    close()
                    safeCall(entry.callback)
                end))
            end
        end
    end

    maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if menu._closed then
            return
        end
        local ut = input.UserInputType
        if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.MouseButton2 or ut == Enum.UserInputType.Touch then
            local px, py = input.Position.X, input.Position.Y
            local inside = px >= x and px <= x + menuWidth and py >= y and py <= y + height
            if not inside then
                close()
            end
        elseif ut == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode.Escape then
            close()
        end
    end))

    return menu
end

function Window:_showCardContextMenu(card: any, position: any?)
    if not card or card._destroyed then
        return nil
    end
    local items: any = {
        {
            Name = card._favorite and "Remove from Favorites" or "Add to Favorites",
            Icon = "star",
            Callback = function()
                card:SetFavorite(not card._favorite)
            end,
        },
        {
            Name = card._collapsed and "Expand Card" or "Collapse Card",
            Icon = card._collapsed and "chevron-down" or "chevron-right",
            Disabled = not card._collapsible,
            Callback = function()
                card:ToggleCollapsed()
            end,
        },
        {
            Name = card._floating and "Dock Panel" or "Pop Out Panel",
            Icon = "external-link",
            Disabled = not card._isUserTab,
            Callback = function()
                if card._floating then
                    card:Dock()
                else
                    card:PopOut()
                end
            end,
        },
        {
            Name = card._floating
                and ((card._panel and card._panel:IsMaximized()) and "Restore Panel" or "Maximize Panel")
                or (card._maximized and "Restore Card" or "Maximize Card"),
            Icon = ((card._floating and card._panel and card._panel:IsMaximized()) or (not card._floating and card._maximized))
                and "restore" or "maximize",
            Callback = function()
                if card._floating and card._panel and not card._panel._destroyed then
                    card._panel:ToggleMaximized()
                else
                    card:ToggleMaximized()
                end
            end,
        },
        {
            Name = "Tile Floating Modules",
            Icon = "layout-grid",
            Disabled = next(self._panels) == nil,
            Callback = function()
                self:ArrangeFloatingPanels("grid")
            end,
        },
        "-",
        {
            Name = "Copy Card ID",
            Icon = "copy",
            Callback = function()
                copyToClipboard(card.ID)
                Library:Notify({ Title = "Copied", Content = card.ID, Duration = 2, Type = "success" })
            end,
        },
    }
    return self:ShowContextMenu(items, position, { Width = OVERLAY.CardMenuWidth })
end

--==================================================================================
-- Modal dialogs + confirmation dialogs
--==================================================================================

function Window:Dialog(options: any)
    if self.Destroyed then
        return nil
    end
    if type(options) == "string" then
        options = { Content = options }
    end
    options = options or {}
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end

    self._modalZ = (tonumber(self._modalZ) or 20) + 4
    local zBase = self._modalZ
    local width = math.clamp(tonumber(options.Width) or OVERLAY.DialogWidth, 280, 520)
    local innerWidth = width - 32

    local titleText = tostring(options.Title or "Confirm")
    local contentText = tostring(options.Content or options.Body or options.Description or "")
    local hasContent = contentText ~= ""

    -- Input fields: legacy single Input plus Oasis-style Inputs list.
    local fieldSpecs = {}
    local function pushField(cfg: any)
        if cfg == true then
            cfg = {}
        end
        if type(cfg) ~= "table" then
            return
        end
        fieldSpecs[#fieldSpecs + 1] = {
            title = cfg.Title ~= nil and tostring(cfg.Title) or nil,
            placeholder = tostring(cfg.Placeholder or cfg.PlaceholderText or ""),
            value = tostring(cfg.Value ~= nil and cfg.Value or cfg.Default or ""),
            multiline = cfg.Multiline == true,
            height = tonumber(cfg.Height),
            monospace = cfg.Monospace == true or cfg.Mono == true,
            readonly = cfg.ReadOnly == true,
            maxLength = tonumber(cfg.MaxLength),
            focus = cfg.Focus,
            changed = cfg.Changed,
        }
    end
    if options.Input == true or type(options.Input) == "table" then
        pushField(options.Input == true and {} or options.Input)
    end
    if type(options.Inputs) == "table" then
        for _, group in ipairs(options.Inputs) do
            if type(group) == "table" and group.Title == nil and type(group[1]) == "table" then
                for _, sub in ipairs(group) do
                    pushField(sub)
                end
            else
                pushField(group)
            end
        end
    end

    local optionSpec: any = nil
    if type(options.Options) == "table" then
        local values = {}
        for _, v in ipairs(options.Options.Values or {}) do
            if type(v) == "table" then
                values[#values + 1] = {
                    title = tostring(v.Title or v.Name or v.Value or ""),
                    value = v.Value ~= nil and v.Value or v.Title or v.Name,
                    icon = v.Icon,
                }
            else
                values[#values + 1] = { title = tostring(v), value = v }
            end
        end
        if #values > 0 then
            optionSpec = {
                title = options.Options.Title ~= nil and tostring(options.Options.Title) or nil,
                values = values,
                maxVisible = math.max(1, tonumber(options.Options.MaxVisible) or 5),
                empty = tostring(options.Options.Empty or "No options"),
                callback = options.Options.Callback,
                selected = 1,
            }
            local default = options.Options.Default
            if default ~= nil then
                for i, v in ipairs(values) do
                    if v.value == default then
                        optionSpec.selected = i
                        break
                    end
                end
            end
        end
    end

    local toggleSpecs = {}
    if type(options.Toggles) == "table" then
        for _, t in ipairs(options.Toggles) do
            if type(t) == "table" then
                toggleSpecs[#toggleSpecs + 1] = {
                    title = tostring(t.Title or t.Name or ""),
                    value = t.Default == true,
                    callback = t.Callback,
                }
            end
        end
    end

    local buttons = {}
    if type(options.Buttons) == "table" and #options.Buttons > 0 then
        for _, b in ipairs(options.Buttons) do
            if type(b) == "string" then
                b = { Name = b }
            end
            if type(b) == "table" and (b.Name or b.Title or b.Text or b.Label) then
                buttons[#buttons + 1] = {
                    name = tostring(b.Name or b.Title or b.Text or b.Label),
                    style = string.lower(tostring(b.Style or "default")),
                    value = b.Value,
                    danger = b.Danger == true,
                    disabled = b.Disabled == true,
                    isConfirm = b.Confirm == true,
                    isCancel = b.Cancel == true,
                    callback = b.Callback,
                }
            end
        end
    end
    if #buttons == 0 then
        buttons[1] = { name = "OK", style = "primary", isConfirm = true }
    end

    -- Scrim: pure black fading to 0.45, no click-to-dismiss.
    local scrim = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = zBase,
    }, layers.modal)
    maid:Add(scrim)

    local card = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = zBase + 2,
    }, scrim)
    win:_cornerIn(maid, card, R_PANEL)
    bind(card, "BackgroundColor3", "Elevated")
    local cardStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(cardStroke, "Color", "Stroke")
    bind(cardStroke, "Transparency", "StrokeTransparency")
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 16),
        PaddingBottom = UDim.new(0, 16),
        PaddingLeft = UDim.new(0, 16),
        PaddingRight = UDim.new(0, 16),
    }, card)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, 10),
    }, card)
    local cardScale = win:_new("UIScale", { Scale = 0.94 }, card)

    -- Header
    local header = win:_new("Frame", {
        LayoutOrder = 1,
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = zBase + 3,
    }, card)
    local headerPad = 0
    if options.Icon ~= nil and options.Icon ~= false then
        local iconObj, iconIsText = createIcon(win, header, options.Icon, 18, {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 0, 0.5, 0),
            ZIndex = zBase + 4,
        })
        bind(iconObj, iconIsText and "TextColor3" or "ImageColor3", "Accent")
        headerPad = 26
    end
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(headerPad, 0),
        Size = UDim2.new(1, -headerPad, 1, 0),
        BackgroundTransparency = 1,
        Text = titleText,
        FontFace = FONT_BOLD,
        TextSize = 15,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = zBase + 3,
    }, header)
    bind(titleLabel, "TextColor3", "Text")

    local contentLabel = win:_new("TextLabel", {
        LayoutOrder = 2,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = contentText,
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.TextDim or theme.SubText,
        TextWrapped = true,
        RichText = true,
        Visible = hasContent,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = zBase + 3,
    }, card)
    bind(contentLabel, "TextColor3", "TextDim")

    local handle: any = { Frame = card, Closed = false, Result = nil }
    local boxes = {}
    local boxSpecs = {}
    local primaryButton: any = nil
    local closed = false
    local finish: any = nil
    local openFade: any = nil
    local openScale: any = nil
    local refreshOptionRows: any = nil

    local function inputValue(): any
        return boxes[1] and boxes[1].Text or nil
    end

    -- Input fields
    if #fieldSpecs > 0 then
        local inputWrap = win:_new("Frame", {
            LayoutOrder = 3,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ZIndex = zBase + 3,
        }, card)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 8),
        }, inputWrap)

        local innerY = 1080
        if win._root and win._root.Parent then
            local okAbs, abs = pcall(function()
                return win._root.AbsoluteSize
            end)
            if okAbs and abs and abs.Y > 0 then
                innerY = abs.Y
            end
        end

        local order = 0
        for index, spec in ipairs(fieldSpecs) do
            if spec.title then
                order += 1
                local cap = win:_new("TextLabel", {
                    LayoutOrder = order,
                    Size = UDim2.new(1, 0, 0, 14),
                    BackgroundTransparency = 1,
                    Text = spec.title,
                    FontFace = FONT_MED,
                    TextSize = 11,
                    TextColor3 = theme.TextDim or theme.SubText,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    ZIndex = zBase + 3,
                }, inputWrap)
                bind(cap, "TextColor3", "TextDim")
            end
            order += 1
            local fieldHeight = 30
            if spec.multiline then
                fieldHeight = math.clamp(spec.height or 160, 60, math.max(60, innerY - 170))
            end
            local field = win:_new("Frame", {
                LayoutOrder = order,
                Size = UDim2.new(1, 0, 0, fieldHeight),
                BackgroundColor3 = theme.Surface,
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                ZIndex = zBase + 3,
            }, inputWrap)
            win:_cornerIn(maid, field, R_CARD)
            bind(field, "BackgroundColor3", "Surface")
            local fieldStroke = win:_new("UIStroke", {
                Thickness = 1,
                Color = theme.Stroke,
                Transparency = theme.StrokeTransparency,
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            }, field)
            bind(fieldStroke, "Color", "Stroke")
            bind(fieldStroke, "Transparency", "StrokeTransparency")

            local box = win:_new("TextBox", {
                Position = spec.multiline and UDim2.fromOffset(8, 6) or UDim2.fromOffset(10, 0),
                Size = spec.multiline and UDim2.new(1, -16, 1, -12) or UDim2.new(1, -20, 1, 0),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = spec.value,
                PlaceholderText = spec.placeholder,
                PlaceholderColor3 = theme.TextMuted,
                TextColor3 = theme.Text,
                FontFace = spec.monospace and FONT_CODE or FONT_MED,
                TextSize = 12,
                ClearTextOnFocus = false,
                MultiLine = spec.multiline,
                TextWrapped = spec.multiline,
                TextEditable = not spec.readonly,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = spec.multiline and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
                ZIndex = zBase + 4,
            }, field)
            if spec.maxLength then
                box.MaxLength = spec.maxLength
            end
            bind(box, "TextColor3", "Text")
            bind(box, "PlaceholderColor3", "TextMuted")
            maid:Add(box.Focused:Connect(function()
                fieldStroke.Color = lib._theme.Accent
                fieldStroke.Transparency = 0
            end))
            maid:Add(box.FocusLost:Connect(function(enterPressed)
                fieldStroke.Color = lib._theme.Stroke
                fieldStroke.Transparency = lib._theme.StrokeTransparency
                if enterPressed and not spec.multiline and primaryButton then
                    finish(primaryButton.def, false)
                end
            end))
            if type(spec.changed) == "function" then
                maid:Add(box:GetPropertyChangedSignal("Text"):Connect(function()
                    if not closed then
                        safeCall(spec.changed, box.Text, handle)
                    end
                end))
            end
            boxes[#boxes + 1] = box
            boxSpecs[#boxSpecs + 1] = spec
        end
    end

    -- Option picker rows
    if optionSpec then
        local optWrap = win:_new("Frame", {
            LayoutOrder = 4,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            ZIndex = zBase + 3,
        }, card)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 4),
        }, optWrap)
        if optionSpec.title then
            local cap = win:_new("TextLabel", {
                LayoutOrder = 1,
                Size = UDim2.new(1, 0, 0, 14),
                BackgroundTransparency = 1,
                Text = optionSpec.title,
                FontFace = FONT_MED,
                TextSize = 11,
                TextColor3 = theme.TextDim or theme.SubText,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = zBase + 3,
            }, optWrap)
            bind(cap, "TextColor3", "TextDim")
        end
        local values = optionSpec.values
        local visibleCount = math.min(#values, optionSpec.maxVisible)
        local listHeight = visibleCount * 26 + math.max(0, visibleCount - 1) * 2 + 6
        local list = win:_new("ScrollingFrame", {
            LayoutOrder = 2,
            Size = UDim2.new(1, 0, 0, listHeight),
            BackgroundColor3 = theme.Surface,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            ScrollBarThickness = 4,
            ScrollBarImageColor3 = theme.TextMuted,
            ScrollingDirection = Enum.ScrollingDirection.Y,
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            ZIndex = zBase + 3,
        }, optWrap)
        win:_cornerIn(maid, list, R_CARD)
        bind(list, "BackgroundColor3", "Surface")
        bind(list, "ScrollBarImageColor3", "TextMuted")
        local listStroke = win:_new("UIStroke", {
            Thickness = 1,
            Color = theme.Stroke,
            Transparency = theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, list)
        bind(listStroke, "Color", "Stroke")
        win:_new("UIPadding", {
            PaddingTop = UDim.new(0, 3),
            PaddingBottom = UDim.new(0, 3),
            PaddingLeft = UDim.new(0, 3),
            PaddingRight = UDim.new(0, 3),
        }, list)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 2),
        }, list)
        local optionRows = {}
        local function refreshOptions()
            for i, rowData in ipairs(optionRows) do
                local selected = (optionSpec.selected == i)
                rowData.row.BackgroundTransparency = selected and 0.55 or 1
                if rowData.checkIsText then
                    rowData.check.TextTransparency = selected and 0 or 1
                else
                    rowData.check.ImageTransparency = selected and 0 or 1
                end
            end
        end
        refreshOptionRows = refreshOptions
        for i, value in ipairs(values) do
            local row = win:_new("TextButton", {
                LayoutOrder = i,
                Size = UDim2.new(1, 0, 0, 26),
                BackgroundColor3 = theme.ElevatedHover,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = zBase + 4,
            }, list)
            win:_cornerIn(maid, row, 5)
            bind(row, "BackgroundColor3", "ElevatedHover")
            if value.icon ~= nil and value.icon ~= false then
                local iconObj, iconIsText = createIcon(win, row, value.icon, 13, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(0, 10, 0.5, 0),
                    ZIndex = zBase + 5,
                })
                bind(iconObj, iconIsText and "TextColor3" or "ImageColor3", "TextDim")
            end
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(26, 0),
                Size = UDim2.new(1, -52, 1, 0),
                BackgroundTransparency = 1,
                Text = value.title,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = zBase + 5,
            }, row)
            bind(label, "TextColor3", "Text")
            local check, checkIsText = createIcon(win, row, "check", 12, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(1, -14, 0.5, 0),
                ZIndex = zBase + 5,
            })
            bind(check, checkIsText and "TextColor3" or "ImageColor3", "Accent")
            optionRows[i] = { row = row, check = check, checkIsText = checkIsText }
            maid:Add(row.MouseEnter:Connect(function()
                if optionSpec.selected ~= i then
                    row.BackgroundTransparency = 0
                end
            end))
            maid:Add(row.MouseLeave:Connect(function()
                if optionSpec.selected ~= i then
                    row.BackgroundTransparency = 1
                end
            end))
            maid:Add(row.MouseButton1Click:Connect(function()
                if closed then
                    return
                end
                optionSpec.selected = i
                refreshOptions()
                safeCall(optionSpec.callback, value.value, i, handle)
            end))
        end
        refreshOptions()
    end

    -- Toggles
    if #toggleSpecs > 0 then
        local toggleWrap = win:_new("Frame", {
            LayoutOrder = 5,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            ZIndex = zBase + 3,
        }, card)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 6),
        }, toggleWrap)
        local togglePainters = {}
        for i, spec in ipairs(toggleSpecs) do
            local row = win:_new("TextButton", {
                LayoutOrder = i,
                Size = UDim2.new(1, 0, 0, 30),
                BackgroundColor3 = theme.Surface,
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = zBase + 3,
            }, toggleWrap)
            win:_cornerIn(maid, row, R_CARD)
            bind(row, "BackgroundColor3", "Surface")
            local rowStroke = win:_new("UIStroke", {
                Thickness = 1,
                Color = theme.Stroke,
                Transparency = theme.StrokeTransparency,
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            }, row)
            bind(rowStroke, "Color", "Stroke")
            bind(rowStroke, "Transparency", "StrokeTransparency")
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(10, 0),
                Size = UDim2.new(1, -60, 1, 0),
                BackgroundTransparency = 1,
                Text = spec.title,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                ZIndex = zBase + 4,
            }, row)
            bind(label, "TextColor3", "Text")
            local track = win:_new("Frame", {
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.fromOffset(30, 16),
                BackgroundColor3 = theme.Elevated,
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                ZIndex = zBase + 4,
            }, row)
            win:_cornerIn(maid, track, 8)
            local knob = win:_new("Frame", {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 3, 0.5, 0),
                Size = UDim2.fromOffset(10, 10),
                BackgroundColor3 = theme.TextDim or theme.SubText,
                BorderSizePixel = 0,
                ZIndex = zBase + 5,
            }, track)
            win:_cornerIn(maid, knob, 5)
            local function paint()
                local t = lib._theme
                if spec.value then
                    track.BackgroundColor3 = t.Accent
                    knob.BackgroundColor3 = t.OnAccent
                    knob.Position = UDim2.new(0, 17, 0.5, 0)
                else
                    track.BackgroundColor3 = t.Elevated
                    knob.BackgroundColor3 = t.TextDim or t.SubText
                    knob.Position = UDim2.new(0, 3, 0.5, 0)
                end
            end
            paint()
            togglePainters[#togglePainters + 1] = paint
            maid:Add(row.MouseButton1Click:Connect(function()
                if closed then
                    return
                end
                spec.value = not spec.value
                paint()
                safeCall(spec.callback, spec.value, handle)
            end))
        end
        lib:_listenTheme(maid, function()
            for _, paint in ipairs(togglePainters) do
                paint()
            end
        end)
    end

    local errorLabel = win:_new("TextLabel", {
        LayoutOrder = 6,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.Danger,
        TextWrapped = true,
        Visible = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = zBase + 3,
    }, card)
    bind(errorLabel, "TextColor3", "Danger")

    local function removeFromDialogs()
        for i = #win._dialogs, 1, -1 do
            if win._dialogs[i] == handle then
                table.remove(win._dialogs, i)
            end
        end
    end

    local function closeVisuals()
        if openFade then
            pcall(openFade.Cancel, openFade)
            openFade = nil
        end
        if openScale then
            pcall(openScale.Cancel, openScale)
            openScale = nil
        end
        local fade = TweenService:Create(scrim, TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
        local shrink = TweenService:Create(cardScale, TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 0.94 })
        fade:Play()
        shrink:Play()
        task.delay(0.16, function()
            maid:Destroy()
        end)
    end

    finish = function(button: any, isCancel: boolean)
        if closed then
            return
        end
        closed = true
        handle.Closed = true
        if button then
            if button.value ~= nil then
                handle.Result = button.value
            else
                handle.Result = button.name
            end
        else
            handle.Result = nil
        end
        removeFromDialogs()
        Library:_hideTooltip()
        closeVisuals()
        if button and not button.isCancel and not isCancel then
            if type(button.callback) == "function" then
                safeCall(button.callback, inputValue())
            end
            if button.isConfirm or button.style == "primary" then
                safeCall(options.OnConfirm, inputValue(), handle)
            end
            safeCall(options.OnResult, handle.Result, inputValue(), handle)
        else
            if not isCancel then
                -- Explicit cancel button: still report its value.
                safeCall(options.OnResult, handle.Result, inputValue(), handle)
            end
            safeCall(options.OnCancel, handle)
        end
    end

    -- Buttons: right aligned, auto width (min 72), h30, r8, 12 SemiBold.
    local buttonRow = win:_new("Frame", {
        LayoutOrder = 7,
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = zBase + 3,
    }, card)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 8),
    }, buttonRow)

    local primaryCandidate = nil
    for i, b in ipairs(buttons) do
        local isPrimary = b.style == "primary"
        local isDanger = b.style == "danger" or b.danger
        local bgKey, fgKey = "ElevatedHover", "Text"
        if isPrimary then
            bgKey, fgKey = "Accent", "OnAccent"
        elseif isDanger then
            bgKey, fgKey = "Danger", "OnAccent"
        end
        local button = win:_new("TextButton", {
            LayoutOrder = i,
            Size = UDim2.new(0, 72, 0, 30),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = theme[bgKey],
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            Text = b.name,
            FontFace = FONT_BOLD,
            TextSize = 12,
            TextColor3 = theme[fgKey],
            AutoButtonColor = false,
            ZIndex = zBase + 4,
        }, buttonRow)
        win:_cornerIn(maid, button, R_CARD)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 14),
            PaddingRight = UDim.new(0, 14),
        }, button)
        bind(button, "BackgroundColor3", bgKey)
        bind(button, "TextColor3", fgKey)
        if b.disabled then
            button.Active = false
            button.TextTransparency = 0.45
        else
            maid:Add(button.MouseEnter:Connect(function()
                local t = lib._theme
                button.BackgroundColor3 = t[bgKey]:Lerp(t.Text, 0.1)
            end))
            maid:Add(button.MouseLeave:Connect(function()
                button.BackgroundColor3 = lib._theme[bgKey]
            end))
            maid:Add(button.MouseButton1Click:Connect(function()
                finish(b, false)
            end))
            if b.isConfirm then
                primaryCandidate = { def = b, button = button }
            elseif isPrimary and primaryCandidate == nil then
                primaryCandidate = { def = b, button = button }
            end
        end
    end
    primaryButton = primaryCandidate

    maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if closed or input.UserInputType ~= Enum.UserInputType.Keyboard then
            return
        end
        if input.KeyCode == Enum.KeyCode.Escape then
            if options.Dismissable ~= false then
                finish(nil, true)
            end
        elseif input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter then
            if primaryButton then
                finish(primaryButton.def, false)
            end
        end
    end))

    handle.Close = function()
        finish(nil, true)
    end
    handle.SetTitle = function(_, text: any)
        titleLabel.Text = tostring(text or "")
    end
    handle.SetContent = function(_, text: any)
        local value = tostring(text or "")
        contentLabel.Text = value
        contentLabel.Visible = value ~= ""
    end
    handle.SetValue = function(_, a: any, b: any)
        if b == nil then
            if boxes[1] then
                boxes[1].Text = tostring(a or "")
            end
            return
        end
        local box = boxes[tonumber(a) or 1]
        if box then
            box.Text = tostring(b or "")
        end
    end
    handle.GetValue = function(_, index: any)
        local box = boxes[tonumber(index) or 1]
        return box and box.Text or nil
    end
    handle.SetError = function(_, text: any)
        local value = text ~= nil and tostring(text) or ""
        errorLabel.Text = value
        errorLabel.Visible = value ~= ""
    end
    handle.GetOption = function(_, index: any)
        if not optionSpec then
            return nil
        end
        local i = tonumber(index) or optionSpec.selected
        local v = optionSpec.values[i]
        return v and v.value or nil
    end
    handle.SetOption = function(_, index: any)
        if not optionSpec then
            return
        end
        local i = math.clamp(tonumber(index) or 1, 1, #optionSpec.values)
        optionSpec.selected = i
        if refreshOptionRows then
            refreshOptionRows()
        end
    end
    handle.GetToggle = function(_, index: any)
        local i = tonumber(index) or 1
        local spec = toggleSpecs[i]
        return spec and spec.value or false
    end
    handle.SetToggle = function(_, index: any, value: any)
        local i = tonumber(index) or 1
        local spec = toggleSpecs[i]
        if spec then
            spec.value = value == true
        end
    end

    self._dialogs[#self._dialogs + 1] = handle

    -- Entrance animation
    openFade = TweenService:Create(scrim, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 0.45 })
    openScale = TweenService:Create(cardScale, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
    openFade:Play()
    openScale:Play()

    for index, box in ipairs(boxes) do
        local spec = boxSpecs[index]
        if not spec.readonly and (spec.focus == true or (spec.focus == nil and index == 1)) then
            task.defer(function()
                if box.Parent then
                    pcall(function()
                        box:CaptureFocus()
                    end)
                end
            end)
            break
        end
    end
    return handle
end

function Window:Confirm(options: any)
    options = type(options) == "string" and { Title = "Confirm", Content = options } or (options or {})
    local confirmText = tostring(options.ConfirmText or options.Confirm or "Confirm")
    local cancelText = tostring(options.CancelText or options.Cancel or "Cancel")
    local confirmStyle = options.Style or options.ConfirmStyle or "primary"
    return self:Dialog({
        Title = options.Title or "Confirm",
        Content = options.Content or options.Body or options.Description,
        Width = options.Width,
        Dismissable = options.Dismissable,
        Icon = options.Icon,
        Width = options.Width,
        Input = options.Input,
        Inputs = options.Inputs,
        Options = options.Options,
        Toggles = options.Toggles,
        OnConfirm = options.OnConfirm,
        OnCancel = options.OnCancel,
        OnResult = options.OnResult,
        Buttons = {
            { Name = cancelText, Style = "default", Value = false, Cancel = true },
            { Name = confirmText, Style = confirmStyle, Value = true, Confirm = true, Danger = confirmStyle == "danger" },
        },
    })
end

--==================================================================================
-- Loading overlay
--==================================================================================

function Window:LoadingOverlay(options: any)
    if self.Destroyed then
        return nil
    end
    if type(options) == "string" then
        options = { Text = options }
    end
    options = type(options) == "table" and options or {}
    if self._loadingOverlayHandle then
        pcall(function()
            self._loadingOverlayHandle:Close()
        end)
    end
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end

    self._modalZ = (tonumber(self._modalZ) or 20) + 4
    local zBase = self._modalZ
    local width = 320
    local titleText = tostring(options.Title or "")
    local textText = tostring(options.Text or options.Content or "")
    local hasTitle = titleText ~= ""
    local hasText = textText ~= ""
    local height = 16 + (hasTitle and 20 or 0) + (hasTitle and hasText and 6 or 0) + (hasText and 16 or 0) + 12 + 4 + 16
    local cardHeight = height

    local scrim = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = zBase,
    }, layers.modal)
    maid:Add(scrim)

    local card = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, cardHeight),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = zBase + 2,
    }, scrim)
    win:_cornerIn(maid, card, R_PANEL)
    bind(card, "BackgroundColor3", "Elevated")
    local cardStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(cardStroke, "Color", "Stroke")
    bind(cardStroke, "Transparency", "StrokeTransparency")
    local cardScale = win:_new("UIScale", { Scale = 0.96 }, card)

    local cursor = 16
    local titleLabel = nil
    if hasTitle then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(16, cursor),
            Size = UDim2.new(1, -32, 0, 20),
            BackgroundTransparency = 1,
            Text = titleText,
            FontFace = FONT_BOLD,
            TextSize = 15,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = zBase + 3,
        }, card)
        bind(titleLabel, "TextColor3", "Text")
        cursor += 20
        if hasText then
            cursor += 6
        end
    end
    local textLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(16, cursor),
        Size = UDim2.new(1, -32, 0, 16),
        BackgroundTransparency = 1,
        Text = textText,
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.TextDim or theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = hasText,
        ZIndex = zBase + 3,
    }, card)
    bind(textLabel, "TextColor3", "TextDim")
    cursor += 16 + 12
    local trackY = cursor
    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(16, trackY),
        Size = UDim2.new(1, -32, 0, 4),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = zBase + 3,
    }, card)
    win:_cornerIn(maid, track, 2)
    bind(track, "BackgroundColor3", "Elevated")
    local fill = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = zBase + 4,
    }, track)
    win:_cornerIn(maid, fill, 2)
    bind(fill, "BackgroundColor3", "Accent")

    local alive = true
    local closed = false
    local indeterminate = options.Progress == nil
    local progressValue = tonumber(options.Progress) or 0
    local handle: any = { Frame = card, Closed = false }

    local function paintProgress()
        if closed and not alive then
            return
        end
        if indeterminate then
            fill.Size = UDim2.new(0.32, 0, 1, 0)
            fill.BackgroundTransparency = 0
        else
            fill.Position = UDim2.fromOffset(0, 0)
            fill.Size = UDim2.new(math.clamp(progressValue, 0, 1), 0, 1, 0)
        end
    end

    local function runIndeterminate()
        task.spawn(function()
            while alive and not closed and indeterminate do
                fill.Position = UDim2.new(-0.32, 0, 0, 0)
                local tw = TweenService:Create(
                    fill,
                    TweenInfo.new(1.05, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut),
                    { Position = UDim2.new(1, 0, 0, 0) }
                )
                tw:Play()
                local done = false
                local conn
                conn = tw.Completed:Connect(function()
                    done = true
                end)
                while alive and not closed and indeterminate and not done do
                    task.wait(0.05)
                end
                if conn then
                    conn:Disconnect()
                end
                if tw.PlaybackState == Enum.PlaybackState.Playing then
                    tw:Cancel()
                end
                if alive and not closed and indeterminate then
                    task.wait(0.08)
                end
            end
        end)
    end

    paintProgress()
    if indeterminate then
        runIndeterminate()
    end

    TweenService:Create(scrim, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 0.45 }):Play()
    TweenService:Create(cardScale, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

    maid:AddCleanup(function()
        alive = false
        closed = true
        if win._loadingOverlayHandle == handle then
            win._loadingOverlayHandle = nil
        end
    end)

    local function close()
        if closed then
            return
        end
        closed = true
        handle.Closed = true
        alive = false
        local fade = TweenService:Create(scrim, TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
        local shrink = TweenService:Create(cardScale, TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 0.96 })
        fade:Play()
        shrink:Play()
        task.delay(0.16, function()
            maid:Destroy()
        end)
    end

    handle.Close = close
    handle.SetText = function(_, text: any)
        if closed then
            return
        end
        local value = tostring(text or "")
        textLabel.Text = value
        textLabel.Visible = value ~= ""
    end
    handle.SetTitle = function(_, text: any)
        if closed then
            return
        end
        local value = tostring(text or "")
        if titleLabel then
            titleLabel.Text = value
        else
            titleLabel = win:_new("TextLabel", {
                Position = UDim2.fromOffset(16, 16),
                Size = UDim2.new(1, -32, 0, 20),
                BackgroundTransparency = 1,
                Text = value,
                FontFace = FONT_BOLD,
                TextSize = 15,
                TextColor3 = lib._theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = zBase + 3,
            }, card)
            bind(titleLabel, "TextColor3", "Text")
        end
    end
    handle.SetProgress = function(_, value: any)
        if closed then
            return
        end
        if type(value) == "number" then
            local wasIndeterminate = indeterminate
            indeterminate = false
            progressValue = math.clamp(value, 0, 1)
            paintProgress()
            if wasIndeterminate then
                -- Stop the sliding loop on its next tick.
                fill.Position = UDim2.fromOffset(0, 0)
            end
        elseif value == nil or value == true then
            local wasIndeterminate = indeterminate
            indeterminate = true
            paintProgress()
            if not wasIndeterminate then
                runIndeterminate()
            end
        end
    end

    self._loadingOverlayHandle = handle
    return handle
end

--==================================================================================
-- Command Palette
--==================================================================================

function Window:RegisterCommand(command: any)
    if self.Destroyed or type(command) ~= "table" then
        return nil
    end
    local name = tostring(command.Name or command.Title or command.Label or ""):match("^%s*(.-)%s*$") or ""
    if name == "" then
        return nil
    end
    if not self._commands then
        self._commands = {}
        self._commandOrder = {}
    end
    if self._commands[name] == nil then
        table.insert(self._commandOrder, name)
    end
    self._commands[name] = {
        Name = name,
        Description = tostring(command.Description or command.Subtitle or ""),
        Icon = command.Icon,
        Category = tostring(command.Category or "Commands"),
        Keybind = command.Keybind,
        Callback = command.Callback,
    }
    return name
end

function Window:UnregisterCommand(name: string)
    if not self._commands then
        return false
    end
    if self._commands[name] == nil then
        return false
    end
    self._commands[name] = nil
    for i = #self._commandOrder, 1, -1 do
        if self._commandOrder[i] == name then
            table.remove(self._commandOrder, i)
        end
    end
    return true
end

function Window:_collectPaletteEntries(): { any }
    local entries = {}
    for _, tab in ipairs(self._tabs) do
        if not tab._destroyed then
            entries[#entries + 1] = {
                Name = "Open " .. tostring(tab.Name),
                Description = "Switch to the " .. tostring(tab.Name) .. " tab",
                Icon = tab.Icon or "file",
                Category = "Navigation",
                Callback = function()
                    self:SelectTab(tab)
                end,
            }
        end
    end
    entries[#entries + 1] = {
        Name = "Open Favorites",
        Description = "Show every starred module card",
        Icon = "star",
        Category = "Navigation",
        Callback = function()
            self:SelectFavorites()
        end,
    }
    if self._settingsTab then
        entries[#entries + 1] = {
            Name = "Open Settings",
            Description = "Theme editor, configuration and interface",
            Icon = "settings",
            Category = "Navigation",
            Callback = function()
                self:SelectSettings()
            end,
        }
    end
    entries[#entries + 1] = {
        Name = "Toggle Keybind Overlay",
        Description = "Show or hide the active keybind list",
        Icon = "key",
        Category = "Interface",
        Callback = function()
            self:SetKeybindOverlay(not self._keybindOverlayOn)
        end,
    }
    entries[#entries + 1] = {
        Name = "Close Window",
        Description = "Hide the main window (floating panels stay visible)",
        Icon = "close",
        Category = "Interface",
        Callback = function()
            self:Hide()
        end,
    }
    if self._commands then
        for _, name in ipairs(self._commandOrder) do
            local cmd = self._commands[name]
            if cmd then
                entries[#entries + 1] = cmd
            end
        end
    end
    return entries
end

function Window:CloseCommandPalette()
    local pal = self._palette
    if not pal then
        return
    end
    self._palette = nil
    pal._closed = true
    pcall(function()
        pal._maid:Destroy()
    end)
end

function Window:IsCommandPaletteOpen(): boolean
    return self._palette ~= nil
end

function Window:OpenCommandPalette(initialQuery: string?)
    if self.Destroyed then
        return nil
    end
    self:CloseCommandPalette()
    self:CloseContextMenu()
    Library:_hideTooltip()
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end
    local PANEL_W = OVERLAY.PaletteWidth
    local ROW_H = OVERLAY.PaletteRow
    local MAX_ROWS = OVERLAY.PaletteVisibleRows

    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    PANEL_W = math.clamp(vp.X - 32, 280, PANEL_W)

    local scrim = win:_new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Active = true,
        ZIndex = 1,
    }, layers.palette)
    maid:Add(scrim)

    local panel = win:_new("Frame", {
        Position = UDim2.fromOffset(math.floor((vp.X - PANEL_W) / 2), 0),
        Size = UDim2.fromOffset(PANEL_W, 124),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 3,
    }, layers.palette)
    win:_cornerIn(maid, panel, R_PANEL)
    bind(panel, "BackgroundColor3", "Elevated")
    local panelStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 0.40,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, panel)
    bind(panelStroke, "Color", "Stroke")
    maid:Add(panel)

    local searchField = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 8),
        Size = UDim2.new(1, -16, 0, 32),
        BackgroundColor3 = theme.Surface,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)
    win:_cornerIn(maid, searchField, R_CHIP)
    bind(searchField, "BackgroundColor3", "Surface")
    local searchStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, searchField)
    bind(searchStroke, "Color", "Stroke")
    bind(searchStroke, "Transparency", "StrokeTransparency")

    local searchIcon, searchIsText, searchTint = createIcon(win, searchField, "search", 14, {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.fromOffset(10, 16),
        ZIndex = 5,
    })
    bind(searchIcon, searchIsText and "TextColor3" or "ImageColor3", "TextMuted")

    local box = win:_new("TextBox", {
        Position = UDim2.fromOffset(30, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = tostring(initialQuery or ""),
        PlaceholderText = "Type a command…",
        PlaceholderColor3 = theme.TextMuted,
        TextColor3 = theme.Text,
        FontFace = FONT_MED,
        TextSize = 12,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 5,
    }, searchField)
    bind(box, "TextColor3", "Text")
    bind(box, "PlaceholderColor3", "TextMuted")

    local list = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(8, 46),
        Size = UDim2.new(1, -16, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.TextMuted,
        ScrollBarImageTransparency = 0.35,
        ClipsDescendants = true,
        Active = true,
        ZIndex = 4,
    }, panel)
    bind(list, "ScrollBarImageColor3", "TextMuted")

    local footer = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 4,
    }, panel)
    bind(footer, "TextColor3", "TextMuted")

    local palette: any = {
        Frame = panel,
        SearchBox = box,
        List = list,
        _maid = maid,
        _closed = false,
        _rows = {},
        _results = {},
        _selected = 1,
        _query = "",
    }
    win._palette = palette

    local function fuzzyScore(query: string, text: string): number?
        if query == "" then
            return 1
        end
        local qi, ti, n, m = 1, 1, #query, #text
        local total, streak, first = 0, 0, nil
        while qi <= n and ti <= m do
            local qc = query:sub(qi, qi)
            local tc = text:sub(ti, ti)
            if qc == tc then
                if first == nil then
                    first = ti
                end
                streak += 1
                total += 1 + streak * 2
                if ti == 1 or text:sub(ti - 1, ti - 1):match("[%s_%-/%.]") then
                    total += 6
                end
                qi += 1
            else
                streak = 0
            end
            ti += 1
        end
        if qi <= n then
            return nil
        end
        return total - (first or 0) * 0.15 - (m - n) * 0.05
    end

    local paintSelection = function()
        for index, row in ipairs(palette._rows) do
            local selected = index == palette._selected
            row.button.BackgroundTransparency = selected and 0 or 1
            row.label.TextColor3 = selected and lib._theme.Accent or lib._theme.Text
        end
    end

    local executeIndex: any
    local refreshList: any

    executeIndex = function(index: number)
        local entry = palette._results[index]
        if not entry then
            return
        end
        win:CloseCommandPalette()
        local ok = pcall(entry.Callback)
        if not ok then
            warn("[OllieUI] command failed: " .. tostring(entry.Name))
        end
    end

    refreshList = function()
        local query = tostring(box.Text or ""):lower():match("^%s*(.-)%s*$") or ""
        palette._query = query
        local entries = win:_collectPaletteEntries()
        local scored = {}
        for order, entry in ipairs(entries) do
            local nameLower = tostring(entry.Name):lower()
            local descLower = tostring(entry.Description or ""):lower()
            local score = fuzzyScore(query, nameLower)
            if score == nil and descLower ~= "" then
                score = fuzzyScore(query, descLower)
                if score ~= nil then
                    score = score - 6
                end
            end
            if score ~= nil then
                scored[#scored + 1] = { entry = entry, score = score, order = order }
            end
        end
        if query == "" then
            table.sort(scored, function(a, b)
                return a.order < b.order
            end)
        else
            table.sort(scored, function(a, b)
                if math.abs(a.score - b.score) > 0.0001 then
                    return a.score > b.score
                end
                return a.order < b.order
            end)
        end
        local results = {}
        for i = 1, math.min(#scored, 40) do
            results[i] = scored[i].entry
        end
        palette._results = results
        palette._selected = 1

        for _, row in ipairs(palette._rows) do
            row.button:Destroy()
        end
        palette._rows = {}
        if palette._empty then
            palette._empty:Destroy()
            palette._empty = nil
        end
        for index, entry in ipairs(results) do
            local rowBtn = win:_new("TextButton", {
                Position = UDim2.fromOffset(0, (index - 1) * ROW_H),
                Size = UDim2.new(1, 0, 0, ROW_H),
                BackgroundColor3 = theme.ElevatedHover,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 5,
            }, list)
            win:_cornerIn(maid, rowBtn, R_CHIP)
            bind(rowBtn, "BackgroundColor3", "ElevatedHover")
            local iconObj, isText = createIcon(win, rowBtn, entry.Icon or "default", 14, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 12, 0.5, 0),
                ZIndex = 6,
            })
            bind(iconObj, isText and "TextColor3" or "ImageColor3", "TextDim")
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(34, 0),
                Size = UDim2.new(0.62, -34, 1, 0),
                BackgroundTransparency = 1,
                Text = tostring(entry.Name),
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 6,
            }, rowBtn)
            bind(label, "TextColor3", "Text")
            local rightText = entry.Keybind and tostring(entry.Keybind) or tostring(entry.Category or "")
            local caption = win:_new("TextLabel", {
                Position = UDim2.new(1, -150, 0, 0),
                Size = UDim2.fromOffset(138, ROW_H),
                BackgroundTransparency = 1,
                Text = rightText,
                FontFace = FONT_BOLD,
                TextSize = 10,
                TextColor3 = theme.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Right,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 6,
            }, rowBtn)
            bind(caption, "TextColor3", "TextMuted")
            if entry.Description and entry.Description ~= "" then
                rowBtn.MouseEnter:Connect(function()
                    footer.Text = "↑↓ navigate  ·  Enter run  ·  Esc close    " .. tostring(entry.Description)
                end)
            end
            rowBtn.MouseButton1Click:Connect(function()
                executeIndex(index)
            end)
            palette._rows[index] = { button = rowBtn, label = label, entry = entry }
        end

        local listH = math.max(#results, 1) * ROW_H
        local shownRows = math.min(math.max(#results, 1), MAX_ROWS)
        local visibleH = shownRows * ROW_H
        list.CanvasSize = UDim2.new(0, 0, 0, listH)
        list.Size = UDim2.new(1, -16, 0, visibleH)
        list.CanvasPosition = Vector2.new(0, 0)
        local footerY = 46 + visibleH + 4
        footer.Position = UDim2.fromOffset(12, footerY)
        footer.Text = #results == 0
            and "No matching commands"
            or string.format("↑↓ navigate  ·  Enter run  ·  Esc close    %d result%s", #results, #results == 1 and "" or "s")
        panel.Size = UDim2.fromOffset(PANEL_W, footerY + 16 + 8)

        if #results == 0 then
            local empty = win:_new("TextLabel", {
                Position = UDim2.fromOffset(0, 4),
                Size = UDim2.new(1, 0, 0, ROW_H),
                BackgroundTransparency = 1,
                Text = "No commands match \"" .. tostring(box.Text or "") .. "\"",
                FontFace = FONT,
                TextSize = 12,
                TextColor3 = theme.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Center,
                TextYAlignment = Enum.TextYAlignment.Center,
                ZIndex = 5,
            }, list)
            bind(empty, "TextColor3", "TextMuted")
            palette._empty = empty
        end
        paintSelection()
    end

    palette.Execute = function(_, index: number?)
        executeIndex(index or palette._selected)
    end
    palette.Refresh = function()
        refreshList()
    end

    local function moveSelection(delta: number)
        local count = #palette._results
        if count == 0 then
            return
        end
        palette._selected = ((palette._selected - 1 + delta) % count) + 1
        local rowH = ROW_H
        local top = (palette._selected - 1) * rowH
        local visible = list.Size.Y.Offset
        local pos = list.CanvasPosition.Y
        if top < pos then
            list.CanvasPosition = Vector2.new(0, top)
        elseif top + rowH > pos + visible then
            list.CanvasPosition = Vector2.new(0, top + rowH - visible)
        end
        paintSelection()
    end

    local function reposition()
        local vpx = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
        local ph = panel.Size.Y.Offset
        local px = math.floor((vpx.X - PANEL_W) / 2)
        local py = math.clamp(math.floor(vpx.Y * 0.1), 12, math.max(12, vpx.Y - ph - 12))
        panel.Position = UDim2.fromOffset(px, py)
    end

    refreshList()
    reposition()

    maid:Add(box:GetPropertyChangedSignal("Text"):Connect(function()
        if not palette._closed then
            refreshList()
            reposition()
        end
    end))
    maid:Add(scrim.MouseButton1Click:Connect(function()
        win:CloseCommandPalette()
    end))
    maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if palette._closed or input.UserInputType ~= Enum.UserInputType.Keyboard then
            return
        end
        local key = input.KeyCode
        if key == Enum.KeyCode.Escape then
            win:CloseCommandPalette()
        elseif key == Enum.KeyCode.Down then
            moveSelection(1)
        elseif key == Enum.KeyCode.Up then
            moveSelection(-1)
        elseif key == Enum.KeyCode.Return or key == Enum.KeyCode.KeypadEnter then
            executeIndex(palette._selected)
        end
    end))
    maid:Add(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
        if not palette._closed then
            reposition()
        end
    end))

    task.defer(function()
        if box.Parent and not palette._closed then
            pcall(function()
                box:CaptureFocus()
            end)
        end
    end)

    return palette
end

function Window:ToggleCommandPalette()
    if self._palette then
        self:CloseCommandPalette()
    else
        self:OpenCommandPalette()
    end
end

--==================================================================================
-- Keybind overlay
--==================================================================================

function Window:_collectKeybinds(): { any }
    local out = {}
    for _, el in ipairs(self._elements) do
        if el._chip and not el._destroyed and el.Visible ~= false and el.Disabled ~= true then
            local key = type(el.Get) == "function" and el:Get() or nil
            if type(key) == "string" and key ~= "" and key ~= "None" then
                out[#out + 1] = {
                    Name = tostring(el.Name or "Keybind"),
                    Key = key,
                    Mode = tostring(el.Mode or "Hold"),
                }
            end
        end
    end
    table.sort(out, function(a, b)
        return a.Name:lower() < b.Name:lower()
    end)
    return out
end

function Window:_refreshKeybindOverlay()
    local frame = self._keybindOverlay
    if not frame or not frame.Parent then
        return
    end
    local lib = Library
    local rowsHolder = self._keybindOverlayRows
    if not rowsHolder then
        return
    end
    if self._keybindOverlayRowMaid then
        self._keybindOverlayRowMaid:Destroy()
    end
    local rowMaid = Maid.new()
    self._keybindOverlayRowMaid = rowMaid
    for _, child in ipairs(rowsHolder:GetChildren()) do
        if child:IsA("GuiObject") then
            child:Destroy()
        end
    end
    local entries = self:_collectKeybinds()
    local shown = math.min(#entries, 14)
    local kbWidth = tonumber(frame:GetAttribute("KbWidth")) or OVERLAY.KeybindWidth
    local rowH = OVERLAY.KeybindRowHeight
    local gap = 6
    local y = 0

    local function addCaption(text: string)
        local caption = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, y),
            Size = UDim2.new(1, 0, 0, 14),
            BackgroundTransparency = 1,
            Text = string.upper(text),
            FontFace = FONT_BOLD,
            TextSize = 9,
            TextColor3 = lib._theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 5,
        }, rowsHolder)
        lib:_bindTo(self, rowMaid, caption, "TextColor3", "TextMuted")
        y += 18
    end

    local function addRow(entry: any)
        local row = self:_new("Frame", {
            Position = UDim2.fromOffset(0, y),
            Size = UDim2.new(1, 0, 0, rowH),
            BackgroundTransparency = 1,
            ZIndex = 4,
        }, rowsHolder)
        local nameLabel = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, -112, 1, 0),
            BackgroundTransparency = 1,
            Text = entry.Name,
            FontFace = FONT_MED,
            TextSize = 11,
            TextColor3 = lib._theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 5,
        }, row)
        lib:_bindTo(self, rowMaid, nameLabel, "TextColor3", "Text")

        local modeLabel = self:_new("TextLabel", {
            Position = UDim2.new(1, -40, 0, 0),
            Size = UDim2.fromOffset(40, rowH),
            BackgroundTransparency = 1,
            Text = entry.Mode,
            FontFace = FONT,
            TextSize = 10,
            TextColor3 = lib._theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 5,
        }, row)
        lib:_bindTo(self, rowMaid, modeLabel, "TextColor3", "TextMuted")

        local pill = self:_new("Frame", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -46, 0.5, 0),
            Size = UDim2.new(0, 0, 0, 15),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = lib._theme.Elevated,
            BackgroundTransparency = 0.2,
            BorderSizePixel = 0,
            ZIndex = 5,
        }, row)
        self:_cornerIn(rowMaid, pill, R_MICRO)
        self:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 5),
            PaddingRight = UDim.new(0, 5),
        }, pill)
        local keyLabel = self:_new("TextLabel", {
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = entry.Key,
            FontFace = FONT_BOLD,
            TextSize = 10,
            TextColor3 = lib._theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 6,
        }, pill)
        local active = false
        local function paintPill()
            local t = lib._theme
            pill.BackgroundColor3 = active and t.Accent or t.Elevated
            pill.BackgroundTransparency = active and 0.75 or 0.2
            keyLabel.TextColor3 = active and t.Accent or t.TextMuted
        end
        paintPill()
        lib:_listenTheme(rowMaid, function()
            paintPill()
        end)

        local keyName = tostring(entry.Key or ""):match("([^+]+)$")
        keyName = keyName and keyName:match("^%s*(.-)%s*$") or ""
        if keyName ~= "" then
            local lowerKey = string.lower(keyName)
            rowMaid:Add(UserInputService.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.Keyboard and string.lower(input.KeyCode.Name) == lowerKey then
                    active = true
                    paintPill()
                end
            end))
            rowMaid:Add(UserInputService.InputEnded:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.Keyboard and string.lower(input.KeyCode.Name) == lowerKey then
                    active = false
                    paintPill()
                end
            end))
        end
        y += rowH + gap
    end

    local groupModes = self._keybindOverlayGroup == true
    local lastMode = nil
    for i = 1, shown do
        local entry = entries[i]
        if groupModes and entry.Mode ~= lastMode then
            addCaption(entry.Mode)
            lastMode = entry.Mode
        end
        addRow(entry)
    end

    local contentHeight = 0
    if shown > 0 then
        contentHeight = math.max(0, y - gap)
    else
        local empty = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, 0, 0, 16),
            BackgroundTransparency = 1,
            Text = "No active keybinds",
            FontFace = FONT,
            TextSize = 11,
            TextColor3 = lib._theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 5,
        }, rowsHolder)
        lib:_bindTo(self, rowMaid, empty, "TextColor3", "TextMuted")
        contentHeight = 16
    end

    local countLabel = self._keybindOverlayCount
    if countLabel then
        countLabel.Text = tostring(#entries)
    end
    rowsHolder.Size = UDim2.new(1, 0, 0, contentHeight)
    local extraH = #entries > shown and 16 or 0
    local moreLabel = self._keybindOverlayMore
    if moreLabel then
        moreLabel.Visible = extraH > 0
        moreLabel.Position = UDim2.fromOffset(10, 40 + contentHeight + 2)
        moreLabel.Text = string.format("+%d more", #entries - shown)
    end
    frame.Size = UDim2.fromOffset(kbWidth, 40 + contentHeight + extraH + 9)
end

function Window:RefreshKeybindOverlay()
    if self._keybindOverlay then
        self:_refreshKeybindOverlay()
    end
end

function Window:SetKeybindOverlay(visible: boolean)
    if self.Destroyed then
        return
    end
    visible = visible == true
    local changed = (self._keybindOverlayOn == true) ~= visible
    self._keybindOverlayOn = visible
    if self._keybindOverlayToggle and type(self._keybindOverlayToggle._silentSet) == "function" then
        self._keybindOverlayToggle._silentSet(visible)
    end
    if not visible then
        if self._keybindOverlayRowMaid then
            self._keybindOverlayRowMaid:Destroy()
            self._keybindOverlayRowMaid = nil
        end
        if self._keybindOverlayMaid then
            self._keybindOverlayMaid:Destroy()
            self._keybindOverlayMaid = nil
        end
        if self._keybindOverlay then
            self._keybindOverlay:Destroy()
            self._keybindOverlay = nil
            self._keybindOverlayRows = nil
            self._keybindOverlayCount = nil
            self._keybindOverlayMore = nil
        end
    elseif self._keybindOverlay == nil or self._keybindOverlay.Parent == nil then
        local lib = Library
        local layers = lib:_ensureOverlay()
        local theme = lib._theme
        local kbMaid = Maid.new()
        self._keybindOverlayMaid = kbMaid
        self._keybindOverlayGroup = (self.Options and (self.Options.KeybindOverlayGroup == true or self.Options.KeybindGroup == true)) or false
        local kbWidth = OVERLAY.KeybindWidth
        if self.Options then
            local customWidth = tonumber(self.Options.KeybindOverlayWidth or self.Options.KeybindWidth)
            if customWidth then
                kbWidth = math.clamp(customWidth, 160, 340)
            end
        end
        local frame = self:_new("Frame", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -16, 0, 72),
            Size = UDim2.fromOffset(kbWidth, 92),
            BackgroundColor3 = theme.Surface,
            BackgroundTransparency = 0.12,
            BorderSizePixel = 0,
            ZIndex = 3,
        }, layers.keybinds)
        frame:SetAttribute("KbWidth", kbWidth)
        self:_cornerIn(kbMaid, frame, R_CARD)
        lib:_bindTo(self, kbMaid, frame, "BackgroundColor3", "Surface")
        local frameStroke = self:_new("UIStroke", {
            Thickness = 1,
            Color = theme.Stroke,
            Transparency = theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, frame)
        lib:_bindTo(self, kbMaid, frameStroke, "Color", "Stroke")
        lib:_bindTo(self, kbMaid, frameStroke, "Transparency", "StrokeTransparency")
        self._keybindOverlay = frame

        local keyIcon, keyIconIsText = createIcon(self, frame, "keyboard", 13, {
            AnchorPoint = Vector2.new(0, 0),
            Position = UDim2.fromOffset(10, 11),
            ZIndex = 4,
        })
        lib:_bindTo(self, kbMaid, keyIcon, keyIconIsText and "TextColor3" or "ImageColor3", "Accent")

        local title = self:_new("TextLabel", {
            Position = UDim2.fromOffset(30, 8),
            Size = UDim2.new(1, -120, 0, 18),
            BackgroundTransparency = 1,
            Text = "Keybinds",
            FontFace = FONT_BOLD,
            TextSize = 12,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, title, "TextColor3", "Text")
        local count = self:_new("TextLabel", {
            Position = UDim2.new(1, -66, 0, 8),
            Size = UDim2.new(0, 40, 0, 18),
            BackgroundTransparency = 1,
            Text = "0",
            FontFace = FONT_BOLD,
            TextSize = 10,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, count, "TextColor3", "TextMuted")
        self._keybindOverlayCount = count

        local closeBtn = self:_new("TextButton", {
            Position = UDim2.new(1, -22, 0, 6),
            Size = UDim2.fromOffset(16, 16),
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = ICON_GLYPHS.close,
            FontFace = FONT_MED,
            TextSize = 12,
            TextColor3 = theme.TextMuted,
            AutoButtonColor = false,
            ZIndex = 5,
        }, frame)
        self:_cornerIn(kbMaid, closeBtn, R_MICRO)
        lib:_bindTo(self, kbMaid, closeBtn, "TextColor3", "TextMuted")
        lib:_bindTo(self, kbMaid, closeBtn, "BackgroundColor3", "ElevatedHover")
        kbMaid:Add(closeBtn.MouseEnter:Connect(function()
            closeBtn.BackgroundTransparency = 0
            closeBtn.TextColor3 = lib._theme.Text
        end))
        kbMaid:Add(closeBtn.MouseLeave:Connect(function()
            closeBtn.BackgroundTransparency = 1
            closeBtn.TextColor3 = lib._theme.TextMuted
        end))
        kbMaid:Add(closeBtn.MouseButton1Click:Connect(function()
            self:SetKeybindOverlay(false)
        end))

        local hairline = self:_new("Frame", {
            Position = UDim2.fromOffset(10, 34),
            Size = UDim2.new(1, -20, 0, 1),
            BackgroundColor3 = theme.Stroke,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, hairline, "BackgroundColor3", "Stroke")
        self:_new("UIGradient", {
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.65),
                NumberSequenceKeypoint.new(0.5, 0.1),
                NumberSequenceKeypoint.new(1, 0.65),
            }),
        }, hairline)

        local rowsHolder = self:_new("Frame", {
            Position = UDim2.fromOffset(10, 40),
            Size = UDim2.new(1, -20, 0, 17),
            BackgroundTransparency = 1,
            ZIndex = 4,
        }, frame)
        self._keybindOverlayRows = rowsHolder

        local more = self:_new("TextLabel", {
            Position = UDim2.fromOffset(10, 60),
            Size = UDim2.new(1, -20, 0, 14),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT,
            TextSize = 10,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            Visible = false,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, more, "TextColor3", "TextMuted")
        self._keybindOverlayMore = more

        self:_refreshKeybindOverlay()
    else
        self:_refreshKeybindOverlay()
    end
    if changed then
        self:_notifyChanged()
    end
end

function Window:ToggleKeybindOverlay()
    self:SetKeybindOverlay(not self._keybindOverlayOn)
end

function Window:_snapshotUi(): any
    return {
        KeybindOverlay = self._keybindOverlayOn == true,
    }
end

function Window:_applySnapshotUi(ui: any)
    if type(ui) ~= "table" then
        return
    end
    if type(ui.KeybindOverlay) == "boolean" then
        self:SetKeybindOverlay(ui.KeybindOverlay)
    end
end

--==================================================================================
-- Watermark
--==================================================================================

function Window:SetWatermark(options: any)
    if self.Destroyed then
        return nil
    end
    if self._watermark then
        pcall(function()
            self._watermark:Close()
        end)
        self._watermark = nil
    end
    if options == nil or options == false then
        return nil
    end
    if type(options) == "string" then
        options = { Text = options }
    end
    options = type(options) == "table" and options or {}
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end

    local corner = tostring(options.Corner or "top-right"):lower()
    local textValue = tostring(options.Text or options.Name or win.Name or "MittensUI")
    local subValue = options.Subtext ~= nil and tostring(options.Subtext) or ""
    local showTime = options.ShowTime == true
    local showFps = options.ShowFps == true
    local iconKey = options.Icon
    if iconKey == nil then
        iconKey = win.Options and win.Options.Icon or "zap"
    end
    local accent = options.Accent ~= false

    local frame = win:_new("Frame", {
        Size = UDim2.fromOffset(140, OVERLAY.WatermarkHeight),
        BackgroundColor3 = theme.Surface,
        BackgroundTransparency = 0.12,
        BorderSizePixel = 0,
        Active = false,
        ZIndex = 2,
    }, layers.watermark)
    win:_cornerIn(maid, frame, 7)
    bind(frame, "BackgroundColor3", "Surface")
    local frameStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)
    lib:_bindTo(win, maid, frameStroke, "Color", "Stroke")
    maid:Add(frame)

    local iconObj, iconIsText = nil, false
    if iconKey ~= nil and iconKey ~= false then
        iconObj, iconIsText = createIcon(win, frame, iconKey, 14, {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 12, 0, OVERLAY.WatermarkHeight / 2),
            ZIndex = 3,
        })
        if accent then
            if iconIsText then
                iconObj.TextColor3 = Color3.new(1, 1, 1)
            else
                iconObj.ImageColor3 = Color3.new(1, 1, 1)
            end
            local gradient = win:_new("UIGradient", {
                Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, theme.Accent),
                    ColorSequenceKeypoint.new(1, theme.AccentAlt),
                }),
            }, iconObj)
            lib:_listenTheme(maid, function(t)
                gradient.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, t.Accent),
                    ColorSequenceKeypoint.new(1, t.AccentAlt),
                })
            end)
        else
            lib:_bindTo(win, maid, iconObj, iconIsText and "TextColor3" or "ImageColor3", "TextDim")
        end
    end

    local richLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(40, OVERLAY.WatermarkHeight),
        BackgroundTransparency = 1,
        RichText = true,
        Text = "",
        FontFace = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 3,
    }, frame)
    bind(richLabel, "TextColor3", "Text")

    local frameAlive = true
    local frames = 0
    local fps = 0
    local lastFpsClock = os.clock()
    local alive = true
    local handle: any = { Frame = frame, Closed = false }

    local function measureText(text: string, size: number, font: any): number
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, size, font, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return math.ceil(bounds.X)
        end
        return #text * size * 0.58
    end

    local function escapeRich(text: string): string
        local out = text:gsub("&", "&amp;")
        out = out:gsub("<", "&lt;")
        out = out:gsub(">", "&gt;")
        return out
    end

    local function hexColor(color: Color3): string
        return string.format(
            "#%02x%02x%02x",
            math.clamp(math.floor(color.R * 255 + 0.5), 0, 255),
            math.clamp(math.floor(color.G * 255 + 0.5), 0, 255),
            math.clamp(math.floor(color.B * 255 + 0.5), 0, 255)
        )
    end

    local function buildMarkup(): (string, number)
        local t = lib._theme
        local titleColor = accent and t.Accent or t.Text
        local chunks = {
            "<b><font color=\"" .. hexColor(titleColor) .. "\">" .. escapeRich(textValue) .. "</font></b>",
        }
        local totalW = measureText(textValue, 11, FONT_ENUM.FONT_BOLD)
        local separator = "<font color=\"" .. hexColor(t.TextMuted) .. "\"> | </font>"
        local separatorW = measureText(" | ", 11, FONT_ENUM.FONT_MED)
        local extras = {}
        if subValue ~= "" then
            extras[#extras + 1] = subValue
        end
        if showTime then
            extras[#extras + 1] = os.date("%H:%M:%S")
        end
        if showFps then
            extras[#extras + 1] = string.format("%d FPS", math.floor(fps + 0.5))
        end
        for _, extra in ipairs(extras) do
            chunks[#chunks + 1] = separator .. escapeRich(extra)
            totalW += separatorW + measureText(extra, 11, FONT_ENUM.FONT_MED)
        end
        return table.concat(chunks, ""), totalW
    end

    local function layout()
        local markup, textW = buildMarkup()
        richLabel.Text = markup
        local leftX = 12
        if iconObj then
            iconObj.Position = UDim2.new(0, 12, 0, OVERLAY.WatermarkHeight / 2)
            leftX = 12 + 14 + 8
        end
        richLabel.Position = UDim2.fromOffset(leftX, 0)
        richLabel.Size = UDim2.fromOffset(math.max(1, textW) + 4, OVERLAY.WatermarkHeight)
        local totalW = leftX + textW + 12
        frame.Size = UDim2.fromOffset(math.ceil(totalW), OVERLAY.WatermarkHeight)
        local ax = corner:find("right") and 1 or 0
        local ay = corner:find("bottom") and 1 or 0
        frame.AnchorPoint = Vector2.new(ax, ay)
        frame.Position = UDim2.new(ax, ax == 0 and 12 or -12, ay, ay == 0 and 12 or -12)
    end

    layout()
    lib:_listenTheme(maid, function()
        layout()
    end)

    if showFps or showTime then
        maid:Add(RunService.RenderStepped:Connect(function()
            if not frameAlive then
                return
            end
            frames += 1
            local now = os.clock()
            if now - lastFpsClock >= 0.25 then
                fps = frames / (now - lastFpsClock)
                frames = 0
                lastFpsClock = now
                if frameAlive then
                    layout()
                end
            end
        end))
    end

    maid:AddCleanup(function()
        alive = false
        frameAlive = false
        handle.Closed = true
        if win._watermark == handle then
            win._watermark = nil
        end
    end)

    handle.Close = function()
        if not frameAlive then
            return
        end
        frameAlive = false
        maid:Destroy()
    end
    handle.SetText = function(_, text: any)
        if not frameAlive then
            return
        end
        textValue = tostring(text or "")
        layout()
    end
    handle.SetSubtext = function(_, text: any)
        if not frameAlive then
            return
        end
        subValue = tostring(text or "")
        layout()
    end

    self._watermark = handle
    return handle
end

--==================================================================================
-- Overlay lifecycle
--==================================================================================

function Window:_closeOverlays()
    if self._contextMenu then
        self:CloseContextMenu()
    end
    if self._palette then
        self:CloseCommandPalette()
    end
    if self._dialogs then
        for i = #self._dialogs, 1, -1 do
            local dialog = self._dialogs[i]
            if dialog and not dialog.Closed then
                dialog.Closed = true
                if dialog.Close then
                    pcall(dialog.Close, dialog)
                end
            end
        end
        table.clear(self._dialogs)
    end
    if self._loadingOverlayHandle then
        pcall(function()
            self._loadingOverlayHandle:Close()
        end)
        self._loadingOverlayHandle = nil
    end
    if self._keybindOverlayRowMaid then
        self._keybindOverlayRowMaid:Destroy()
        self._keybindOverlayRowMaid = nil
    end
    if self._keybindOverlayMaid then
        self._keybindOverlayMaid:Destroy()
        self._keybindOverlayMaid = nil
    end
    if self._keybindOverlay then
        local frame = self._keybindOverlay
        self._keybindOverlay = nil
        self._keybindOverlayRows = nil
        self._keybindOverlayCount = nil
        self._keybindOverlayMore = nil
        if frame and frame.Parent then
            frame:Destroy()
        end
    end
    if self._watermark then
        local wm = self._watermark
        self._watermark = nil
        if wm.Close then
            pcall(wm.Close, wm)
        end
    end
    Library:_hideTooltip()
end

function Window:_initOverlayShortcuts()
    local win = self
    local lib = Library
    if not win._commands then
        win._commands = {}
        win._commandOrder = {}
    end
    if win._root then
        win._maid:Add(win._root.MouseEnter:Connect(function()
            lib._activeWindow = win
        end))
    end
    -- Ctrl+K opens the command palette for the active window.
    win._maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if win.Destroyed or win._sequence ~= "ready" or win._capturingKeybind ~= nil then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.Keyboard then
            return
        end
        -- Escape clears an active search while the search box holds focus.
        if input.KeyCode == Enum.KeyCode.Escape then
            local box = win._searchBox
            if box and box:IsFocused() then
                win:_clearSearchBox()
                win:_applySearch("")
                pcall(function()
                    box:ReleaseFocus()
                end)
            end
            return
        end
        if input.KeyCode ~= Enum.KeyCode.K and input.KeyCode ~= Enum.KeyCode.F then
            return
        end
        local ctrl = false
        pcall(function()
            ctrl = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
        end)
        if not ctrl then
            return
        end
        local active = lib._activeWindow
        if active == nil or active.Destroyed then
            active = win
        end
        if active ~= win and #lib._windows > 1 then
            return
        end
        if input.KeyCode == Enum.KeyCode.F then
            if win._searchShortcut ~= false then
                win:FocusSearch()
            end
            return
        end
        win:ToggleCommandPalette()
    end))
end
