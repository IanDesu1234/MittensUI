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
    Width = 212,
    RowHeight = 30,
    SeparatorHeight = 9,
    DialogWidth = 400,
    PaletteWidth = 520,
    PaletteRow = 32,
    PaletteVisibleRows = 6,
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
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
        ZIndex = 2,
    }, layers.tooltip)
    self:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, frame)
    local stroke = self:_new("UIStroke", {
        Thickness = 1,
        Color = self._theme.Stroke,
        Transparency = self._theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)
    local label = self:_new("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(1, -20, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = self._theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = false,
        ZIndex = 3,
    }, frame)
    self._tooltipFrame = frame
    self._tooltipLabel = label
    self:_listenTheme(self._guiMaid, function(t)
        frame.BackgroundColor3 = t.Elevated
        stroke.Color = t.Stroke
        stroke.Transparency = t.StrokeTransparency
        label.TextColor3 = t.Text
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
        return TextService:GetTextSize(text, 11, FONT, Vector2.new(10000, 100))
    end)
    local width = 120
    if ok and bounds and typeof(bounds) == "Vector2" then
        width = math.clamp(math.ceil(bounds.X) + 22, 48, 300)
    end
    label.Text = text
    label.TextWrapped = width >= 300
    frame.Size = UDim2.fromOffset(width, label.TextWrapped and math.clamp(bounds and bounds.Y or 28, 26, 120) + 12 or 26)
    if label.TextWrapped then
        label.Size = UDim2.new(1, -20, 1, -12)
        label.Position = UDim2.fromOffset(10, 6)
        label.TextYAlignment = Enum.TextYAlignment.Top
    else
        label.Size = UDim2.new(1, -20, 1, 0)
        label.Position = UDim2.fromOffset(10, 0)
        label.TextYAlignment = Enum.TextYAlignment.Center
    end
    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local p = position or self._pointer
    if not p then
        local okPos, mouse = pcall(function()
            return UserInputService:GetMouseLocation()
        end)
        p = (okPos and mouse) or Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    local x = p.X + 14
    local y = p.Y + 20
    if x + frame.Size.X.Offset > vp.X - 8 then
        x = p.X - frame.Size.X.Offset - 10
    end
    if y + frame.Size.Y.Offset > vp.Y - 8 then
        y = p.Y - frame.Size.Y.Offset - 10
    end
    x = math.clamp(x, 8, math.max(8, vp.X - frame.Size.X.Offset - 8))
    y = math.clamp(y, 8, math.max(8, vp.Y - frame.Size.Y.Offset - 8))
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
    local waitFor = tonumber(delay) or 0.28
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

function Window:ShowContextMenu(items: any, position: any?)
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

    local entries = {}
    for _, item in ipairs(items) do
        if item == "-" or (type(item) == "table" and (item.Separator == true or item.Name == "-")) then
            entries[#entries + 1] = { separator = true }
        elseif type(item) == "table" then
            local name = item.Name or item.Text or item.Label
            if name ~= nil then
                entries[#entries + 1] = {
                    name = tostring(name),
                    icon = item.Icon,
                    hint = item.Hint,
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
    local height = 8
    for _, entry in ipairs(entries) do
        height += entry.separator and OVERLAY.SeparatorHeight or OVERLAY.RowHeight
    end
    height += 4

    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local pos = position
    if type(pos) ~= "table" or pos.X == nil or pos.Y == nil then
        local okPos, mouse = pcall(function()
            return UserInputService:GetMouseLocation()
        end)
        pos = (okPos and mouse) or Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    local x = math.clamp(pos.X + 2, 8, math.max(8, vp.X - OVERLAY.Width - 8))
    local y = math.clamp(pos.Y + 2, 8, math.max(8, vp.Y - height - 8))

    local shadow = win:_new("Frame", {
        Position = UDim2.fromOffset(x, y + 4),
        Size = UDim2.fromOffset(OVERLAY.Width, height),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.55,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, layers.menu)
    win:_cornerIn(maid, shadow, R_CARD)
    bind(shadow, "BackgroundColor3", "Shadow")
    maid:Add(shadow)

    local panel = win:_new("Frame", {
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(OVERLAY.Width, height),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ClipsDescendants = false,
        Active = true,
        ZIndex = 2,
    }, layers.menu)
    win:_cornerIn(maid, panel, R_CARD)
    bind(panel, "BackgroundColor3", "Elevated")
    local panelStroke = win:_stroke(panel, 1)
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

    local cursor = 6
    for order, entry in ipairs(entries) do
        if entry.separator then
            win:_new("Frame", {
                Position = UDim2.fromOffset(10, cursor + 4),
                Size = UDim2.new(1, -20, 0, 1),
                BackgroundColor3 = theme.Stroke,
                BackgroundTransparency = theme.StrokeTransparency + 0.02,
                BorderSizePixel = 0,
                ZIndex = 3,
            }, panel)
            cursor += OVERLAY.SeparatorHeight
        else
            local row = win:_new("TextButton", {
                Position = UDim2.fromOffset(5, cursor),
                Size = UDim2.new(1, -10, 0, OVERLAY.RowHeight),
                BackgroundColor3 = theme.Interactive,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 4,
            }, panel)
            win:_cornerIn(maid, row, R_CHIP)
            bind(row, "BackgroundColor3", "Interactive")
            local padLeft = 8
            if entry.icon ~= nil and entry.icon ~= false then
                local obj, isText = createIcon(win, row, entry.icon, 14, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(0, 10, 0.5, 0),
                    ZIndex = 5,
                })
                local tint = entry.disabled and "SubText" or (entry.danger and "Danger" or "SubText")
                bind(obj, isText and "TextColor3" or "ImageColor3", tint)
                padLeft = 31
            end
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(padLeft, 0),
                Size = UDim2.new(1, -(padLeft + (entry.hint and 58 or 10)), 1, 0),
                BackgroundTransparency = 1,
                Text = entry.name,
                Font = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
            }, row)
            local tintKey = entry.disabled and "SubText" or (entry.danger and "Danger" or "Text")
            bind(label, "TextColor3", tintKey)
            if entry.hint then
                local hint = win:_new("TextLabel", {
                    Position = UDim2.new(1, -52, 0, 0),
                    Size = UDim2.fromOffset(44, OVERLAY.RowHeight),
                    BackgroundTransparency = 1,
                    Text = tostring(entry.hint),
                    Font = FONT_CODE,
                    TextSize = 10,
                    TextColor3 = theme.SubText,
                    TextXAlignment = Enum.TextXAlignment.Right,
                    TextYAlignment = Enum.TextYAlignment.Center,
                    ZIndex = 5,
                }, row)
                bind(hint, "TextColor3", "SubText")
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
            cursor += OVERLAY.RowHeight
        end
    end

    maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if menu._closed then
            return
        end
        local ut = input.UserInputType
        if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.MouseButton2 or ut == Enum.UserInputType.Touch then
            local px, py = input.Position.X, input.Position.Y
            local inside = px >= x and px <= x + OVERLAY.Width and py >= y and py <= y + height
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
            Icon = "package",
            Disabled = not card._isUserTab,
            Callback = function()
                if card._floating then
                    card:Dock()
                else
                    card:PopOut()
                end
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
    return self:ShowContextMenu(items, position)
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
    local width = math.clamp(tonumber(options.Width) or OVERLAY.DialogWidth, 300, 640)
    local innerWidth = width - 36

    local titleText = tostring(options.Title or "Confirm")
    local contentText = tostring(options.Content or options.Body or options.Description or "")
    local hasContent = contentText ~= ""
    local contentHeight = 0
    if hasContent then
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(contentText, 12, FONT, Vector2.new(innerWidth, 1200))
        end)
        contentHeight = math.clamp((ok and bounds and bounds.Y) or 30, 16, 260)
    end

    local inputCfg = options.Input
    local hasInput = inputCfg == true or type(inputCfg) == "table"
    if inputCfg == true then
        inputCfg = {}
    end

    local buttons = {}
    if type(options.Buttons) == "table" and #options.Buttons > 0 then
        for _, b in ipairs(options.Buttons) do
            if type(b) == "string" then
                b = { Name = b }
            end
            if type(b) == "table" and (b.Name or b.Text or b.Label) then
                buttons[#buttons + 1] = {
                    name = tostring(b.Name or b.Text or b.Label),
                    style = b.Style or "default",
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

    local cursor = 16
    local titleY = cursor
    cursor += 22
    local contentY = 0
    if hasContent then
        cursor += 6
        contentY = cursor
        cursor += contentHeight
    end
    local inputY = 0
    if hasInput then
        cursor += 10
        inputY = cursor
        cursor += 34
    end
    cursor += 18
    local buttonsY = cursor
    cursor += 34 + 16
    local height = cursor

    local scrim = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = zBase,
    }, layers.modal)
    bind(scrim, "BackgroundColor3", "Background")
    maid:Add(scrim)

    local shadow = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 5),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.55,
        BorderSizePixel = 0,
        ZIndex = zBase + 1,
    }, scrim)
    win:_cornerIn(maid, shadow, R_SHEET)
    bind(shadow, "BackgroundColor3", "Shadow")

    local card = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = zBase + 2,
    }, scrim)
    win:_cornerIn(maid, card, R_SHEET)
    bind(card, "BackgroundColor3", "Elevated")
    win:_stroke(card, 1)
    local cardScale = win:_new("UIScale", { Scale = 0.96 }, card)

    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(18, titleY),
        Size = UDim2.new(1, -36, 0, 22),
        BackgroundTransparency = 1,
        Text = titleText,
        Font = FONT_BOLD,
        TextSize = 15,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = zBase + 3,
    }, card)
    bind(titleLabel, "TextColor3", "Text")

    local contentLabel = nil
    if hasContent then
        contentLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(18, contentY),
            Size = UDim2.new(1, -36, 0, contentHeight),
            BackgroundTransparency = 1,
            Text = contentText,
            Font = FONT,
            TextSize = 12,
            TextColor3 = theme.SubText,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            ZIndex = zBase + 3,
        }, card)
        bind(contentLabel, "TextColor3", "SubText")
    end

    local inputBox = nil
    if hasInput then
        inputBox = win:_new("TextBox", {
            Position = UDim2.fromOffset(18, inputY),
            Size = UDim2.new(1, -36, 0, 34),
            BackgroundColor3 = theme.Input,
            BorderSizePixel = 0,
            Text = tostring(inputCfg.Value or ""),
            PlaceholderText = tostring(inputCfg.Placeholder or inputCfg.PlaceholderText or ""),
            PlaceholderColor3 = theme.SubText,
            TextColor3 = theme.Text,
            Font = FONT,
            TextSize = 13,
            ClearTextOnFocus = false,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = zBase + 3,
        }, card)
        win:_corner(inputBox, R_CHIP)
        win:_stroke(inputBox, 1)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 10),
            PaddingRight = UDim.new(0, 10),
        }, inputBox)
        bind(inputBox, "BackgroundColor3", "Input")
        bind(inputBox, "TextColor3", "Text")
        bind(inputBox, "PlaceholderColor3", "SubText")
    end

    local primaryButton = nil
    local closed = false
    local handle: any = { Frame = card, Closed = false, Result = nil }

    local function inputValue(): any
        return inputBox and inputBox.Text or nil
    end

    local function closeVisuals()
        local fade = TweenService:Create(scrim, TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
        local shrink = TweenService:Create(cardScale, TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 0.96 })
        fade:Play()
        shrink:Play()
        task.delay(0.16, function()
            maid:Destroy()
        end)
    end

    local function removeFromDialogs()
        for i = #win._dialogs, 1, -1 do
            if win._dialogs[i] == handle then
                table.remove(win._dialogs, i)
            end
        end
    end

    local function finish(button: any, isCancel: boolean)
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

    -- Buttons (right aligned, natural width clamped to the dialog width)
    local widths = {}
    local totalW = 0
    for i, b in ipairs(buttons) do
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(b.name, 12, FONT_MED, Vector2.new(400, 100))
        end)
        local w = math.clamp(math.ceil((ok and bounds and bounds.X) or 60) + 30, 84, 180)
        widths[i] = w
        totalW += w + (i > 1 and 8 or 0)
    end
    if totalW > innerWidth then
        local scaleDown = (innerWidth - (#buttons - 1) * 8) / math.max(1, totalW - (#buttons - 1) * 8)
        for i in ipairs(widths) do
            widths[i] = math.max(52, math.floor(widths[i] * scaleDown))
        end
    end
    local rowX = 18
    local accumulated = 0
    for i = 1, #buttons do
        accumulated += widths[i] + (i > 1 and 8 or 0)
    end
    local buttonStartX = width - 18 - accumulated
    local bx = buttonStartX
    for i, b in ipairs(buttons) do
        local button = win:_new("TextButton", {
            Position = UDim2.fromOffset(bx, buttonsY),
            Size = UDim2.fromOffset(widths[i], 34),
            BackgroundColor3 = theme.Interactive,
            BorderSizePixel = 0,
            Text = b.name,
            Font = FONT_MED,
            TextSize = 12,
            TextColor3 = theme.Text,
            AutoButtonColor = false,
            ZIndex = zBase + 4,
        }, card)
        win:_cornerIn(maid, button, R_CARD)
        local isPrimary = b.style == "primary"
        local isDanger = b.style == "danger" or b.danger
        if isPrimary then
            bind(button, "BackgroundColor3", "Accent")
            bind(button, "TextColor3", "OnAccent")
        elseif isDanger then
            bind(button, "BackgroundColor3", "Interactive")
            bind(button, "TextColor3", "Danger")
        else
            bind(button, "BackgroundColor3", "Interactive")
            bind(button, "TextColor3", "Text")
        end
        if not isPrimary then
            win:_stroke(button, 1)
        end
        if b.disabled then
            button.Active = false
            button.TextTransparency = 0.45
        else
            maid:Add(button.MouseEnter:Connect(function()
                local t = lib._theme
                if isPrimary then
                    button.BackgroundColor3 = t.Accent:Lerp(t.OnAccent, 0.12)
                elseif isDanger then
                    button.BackgroundColor3 = t.Danger:Lerp(t.Elevated, 0.82)
                else
                    button.BackgroundColor3 = t.Elevated
                end
            end))
            maid:Add(button.MouseLeave:Connect(function()
                local t = lib._theme
                if isPrimary then
                    button.BackgroundColor3 = t.Accent
                else
                    button.BackgroundColor3 = t.Interactive
                end
            end))
            maid:Add(button.MouseButton1Click:Connect(function()
                finish(b, false)
            end))
        end
        if isPrimary and primaryButton == nil and not b.disabled then
            primaryButton = { def = b, button = button }
        end
        bx += widths[i] + 8
    end

    if options.Dismissable ~= false then
        maid:Add(scrim.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                local abs = card.AbsolutePosition
                local size = card.AbsoluteSize
                local px, py = input.Position.X, input.Position.Y
                if px < abs.X or px > abs.X + size.X or py < abs.Y or py > abs.Y + size.Y then
                    finish(nil, true)
                end
            end
        end))
    end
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
        if contentLabel then
            contentLabel.Text = tostring(text or "")
        end
    end
    handle.SetValue = function(_, value: any)
        if inputBox then
            inputBox.Text = tostring(value or "")
        end
    end
    handle.GetValue = function()
        return inputBox and inputBox.Text or nil
    end

    self._dialogs[#self._dialogs + 1] = handle

    -- Entrance animation
    TweenService:Create(scrim, TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 0.5 }):Play()
    TweenService:Create(cardScale, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 1 }):Play()
    if inputBox and inputCfg.Focus ~= false then
        task.defer(function()
            if inputBox.Parent then
                pcall(function()
                    inputBox:CaptureFocus()
                end)
            end
        end)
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
        Input = options.Input,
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
    local height = 18 + (hasTitle and 22 or 0) + (hasText and 20 or 0) + 14 + 6 + 18
    local cardHeight = height

    local scrim = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = zBase,
    }, layers.modal)
    bind(scrim, "BackgroundColor3", "Background")
    maid:Add(scrim)

    local card = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, cardHeight),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = zBase + 2,
    }, scrim)
    win:_cornerIn(maid, card, R_SHEET)
    bind(card, "BackgroundColor3", "Elevated")
    win:_stroke(card, 1)
    local cardScale = win:_new("UIScale", { Scale = 0.97 }, card)

    local cursor = 18
    local titleLabel = nil
    if hasTitle then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(20, cursor),
            Size = UDim2.new(1, -40, 0, 22),
            BackgroundTransparency = 1,
            Text = titleText,
            Font = FONT_BOLD,
            TextSize = 14,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = zBase + 3,
        }, card)
        bind(titleLabel, "TextColor3", "Text")
        cursor += 22
    end
    local textLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(20, cursor),
        Size = UDim2.new(1, -40, 0, 18),
        BackgroundTransparency = 1,
        Text = textText,
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = hasText,
        ZIndex = zBase + 3,
    }, card)
    bind(textLabel, "TextColor3", "SubText")
    cursor += 20
    cursor += 14
    local trackY = cursor
    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(20, trackY),
        Size = UDim2.new(1, -40, 0, 4),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = zBase + 3,
    }, card)
    win:_cornerIn(maid, track, R_MICRO)
    bind(track, "BackgroundColor3", "Interactive")
    local fill = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = zBase + 4,
    }, track)
    win:_cornerIn(maid, fill, R_MICRO)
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

    TweenService:Create(scrim, TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 0.45 }):Play()
    TweenService:Create(cardScale, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 1 }):Play()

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
        local fade = TweenService:Create(scrim, TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
        local shrink = TweenService:Create(cardScale, TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 0.96 })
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
                Position = UDim2.fromOffset(20, 18),
                Size = UDim2.new(1, -40, 0, 22),
                BackgroundTransparency = 1,
                Text = value,
                Font = FONT_BOLD,
                TextSize = 14,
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
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 0.35,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Active = true,
        ZIndex = 1,
    }, layers.palette)
    bind(scrim, "BackgroundColor3", "Background")
    maid:Add(scrim)

    local panel = win:_new("Frame", {
        Position = UDim2.fromOffset(math.floor((vp.X - PANEL_W) / 2), 0),
        Size = UDim2.fromOffset(PANEL_W, 124),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 3,
    }, layers.palette)
    win:_cornerIn(maid, panel, R_PANEL)
    bind(panel, "BackgroundColor3", "Elevated")
    win:_stroke(panel, 1)
    maid:Add(panel)

    local searchIcon, searchIsText, searchTint = createIcon(win, panel, "search", 15, {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.fromOffset(16, 24),
        ZIndex = 4,
    })
    bind(searchIcon, searchIsText and "TextColor3" or "ImageColor3", "SubText")

    local box = win:_new("TextBox", {
        Position = UDim2.fromOffset(40, 8),
        Size = UDim2.new(1, -56, 0, 32),
        BackgroundTransparency = 1,
        Text = tostring(initialQuery or ""),
        PlaceholderText = "Type a command…",
        PlaceholderColor3 = theme.SubText,
        TextColor3 = theme.Text,
        Font = FONT,
        TextSize = 13,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 4,
    }, panel)
    bind(box, "TextColor3", "Text")
    bind(box, "PlaceholderColor3", "SubText")

    win:_new("Frame", {
        Position = UDim2.fromOffset(12, 48),
        Size = UDim2.new(1, -24, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.02,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)

    local list = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(8, 54),
        Size = UDim2.new(1, -16, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.Interactive,
        ScrollBarImageTransparency = 0.35,
        ClipsDescendants = true,
        Active = true,
        ZIndex = 4,
    }, panel)
    bind(list, "ScrollBarImageColor3", "Interactive")

    local footer = win:_new("TextLabel", {
        Position = UDim2.fromOffset(16, 0),
        Size = UDim2.new(1, -32, 0, 22),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 4,
    }, panel)
    bind(footer, "TextColor3", "SubText")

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
                BackgroundColor3 = theme.Interactive,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 5,
            }, list)
            win:_cornerIn(maid, rowBtn, R_CHIP)
            bind(rowBtn, "BackgroundColor3", "Interactive")
            local iconObj, isText = createIcon(win, rowBtn, entry.Icon or "default", 15, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 12, 0.5, 0),
                ZIndex = 6,
            })
            bind(iconObj, isText and "TextColor3" or "ImageColor3", "SubText")
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(38, 0),
                Size = UDim2.new(0.62, -38, 1, 0),
                BackgroundTransparency = 1,
                Text = tostring(entry.Name),
                Font = FONT_MED,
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
                Font = FONT_CODE,
                TextSize = 10,
                TextColor3 = theme.SubText,
                TextXAlignment = Enum.TextXAlignment.Right,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 6,
            }, rowBtn)
            bind(caption, "TextColor3", "SubText")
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
        local footerY = 54 + visibleH + 4
        footer.Position = UDim2.fromOffset(16, footerY)
        footer.Text = #results == 0
            and "No matching commands"
            or string.format("↑↓ navigate  ·  Enter run  ·  Esc close    %d result%s", #results, #results == 1 and "" or "s")
        panel.Size = UDim2.fromOffset(PANEL_W, footerY + 22 + 4)

        if #results == 0 then
            local empty = win:_new("TextLabel", {
                Position = UDim2.fromOffset(0, 4),
                Size = UDim2.new(1, 0, 0, ROW_H),
                BackgroundTransparency = 1,
                Text = "No commands match \"" .. tostring(box.Text or "") .. "\"",
                Font = FONT,
                TextSize = 12,
                TextColor3 = theme.SubText,
                TextXAlignment = Enum.TextXAlignment.Center,
                TextYAlignment = Enum.TextYAlignment.Center,
                ZIndex = 5,
            }, list)
            bind(empty, "TextColor3", "SubText")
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
    for i = 1, shown do
        local entry = entries[i]
        local row = self:_new("Frame", {
            Position = UDim2.fromOffset(0, (i - 1) * 26),
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundTransparency = 1,
            ZIndex = 4,
        }, rowsHolder)
        local nameLabel = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, -92, 1, 0),
            BackgroundTransparency = 1,
            Text = entry.Name,
            Font = FONT,
            TextSize = 12,
            TextColor3 = lib._theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 5,
        }, row)
        lib:_bindTo(self, rowMaid, nameLabel, "TextColor3", "Text")
        local chip = self:_new("Frame", {
            Position = UDim2.new(1, -86, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
            Size = UDim2.fromOffset(86, 20),
            BackgroundColor3 = lib._theme.Input,
            BorderSizePixel = 0,
            ZIndex = 5,
        }, row)
        self:_cornerIn(rowMaid, chip, R_CHIP)
        lib:_bindTo(self, rowMaid, chip, "BackgroundColor3", "Input")
        local keyLabel = self:_new("TextLabel", {
            Position = UDim2.fromOffset(4, 0),
            Size = UDim2.new(1, -8, 1, 0),
            BackgroundTransparency = 1,
            Text = entry.Key,
            Font = FONT_CODE,
            TextSize = 10,
            TextColor3 = lib._theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 6,
        }, chip)
        lib:_bindTo(self, rowMaid, keyLabel, "TextColor3", "SubText")
    end
    if #entries == 0 then
        local empty = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundTransparency = 1,
            Text = "No active keybinds",
            Font = FONT,
            TextSize = 11,
            TextColor3 = lib._theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 5,
        }, rowsHolder)
        lib:_bindTo(self, rowMaid, empty, "TextColor3", "SubText")
    end
    local visibleRows = math.max(1, shown)
    local countLabel = self._keybindOverlayCount
    if countLabel then
        countLabel.Text = tostring(#entries)
    end
    rowsHolder.Size = UDim2.new(1, 0, 0, visibleRows * 26)
    local extra = #entries > shown and 18 or 0
    local moreLabel = self._keybindOverlayMore
    if moreLabel then
        moreLabel.Visible = extra > 0
        moreLabel.Text = string.format("+%d more", #entries - shown)
    end
    frame.Size = UDim2.fromOffset(272, 40 + visibleRows * 26 + extra + 10)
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
        local frame = self:_new("Frame", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -16, 0, 72),
            Size = UDim2.fromOffset(272, 92),
            BackgroundColor3 = theme.Elevated,
            BorderSizePixel = 0,
            ZIndex = 3,
        }, layers.keybinds)
        self:_cornerIn(kbMaid, frame, R_CARD)
        lib:_bindTo(self, kbMaid, frame, "BackgroundColor3", "Elevated")
        local frameStroke = self:_new("UIStroke", {
            Thickness = 1,
            Color = theme.Stroke,
            Transparency = theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, frame)
        lib:_bindTo(self, kbMaid, frameStroke, "Color", "Stroke")
        lib:_bindTo(self, kbMaid, frameStroke, "Transparency", "StrokeTransparency")
        self._keybindOverlay = frame

        local dot = self:_new("Frame", {
            Position = UDim2.fromOffset(12, 15),
            Size = UDim2.fromOffset(6, 6),
            BackgroundColor3 = theme.Accent,
            BorderSizePixel = 0,
            ZIndex = 4,
        }, frame)
        self:_cornerIn(kbMaid, dot, R_MICRO)
        lib:_bindTo(self, kbMaid, dot, "BackgroundColor3", "Accent")
        local title = self:_new("TextLabel", {
            Position = UDim2.fromOffset(24, 8),
            Size = UDim2.new(1, -92, 0, 20),
            BackgroundTransparency = 1,
            Text = "KEYBINDS",
            Font = FONT_BOLD,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, title, "TextColor3", "SubText")
        local count = self:_new("TextLabel", {
            Position = UDim2.new(1, -62, 0, 8),
            Size = UDim2.fromOffset(24, 20),
            BackgroundTransparency = 1,
            Text = "0",
            Font = FONT_CODE,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, count, "TextColor3", "SubText")
        self._keybindOverlayCount = count

        local closeBtn = self:_new("TextButton", {
            Position = UDim2.new(1, -32, 0, 6),
            Size = UDim2.fromOffset(22, 22),
            BackgroundColor3 = theme.Interactive,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = ICON_GLYPHS.close,
            Font = FONT_MED,
            TextSize = 14,
            TextColor3 = theme.SubText,
            AutoButtonColor = false,
            ZIndex = 5,
        }, frame)
        self:_cornerIn(kbMaid, closeBtn, R_CHIP)
        lib:_bindTo(self, kbMaid, closeBtn, "TextColor3", "SubText")
        lib:_bindTo(self, kbMaid, closeBtn, "BackgroundColor3", "Interactive")
        kbMaid:Add(closeBtn.MouseEnter:Connect(function()
            closeBtn.BackgroundTransparency = 0
            closeBtn.TextColor3 = lib._theme.Text
        end))
        kbMaid:Add(closeBtn.MouseLeave:Connect(function()
            closeBtn.BackgroundTransparency = 1
            closeBtn.TextColor3 = lib._theme.SubText
        end))
        kbMaid:Add(closeBtn.MouseButton1Click:Connect(function()
            self:SetKeybindOverlay(false)
        end))

        self:_new("Frame", {
            Position = UDim2.fromOffset(12, 32),
            Size = UDim2.new(1, -24, 0, 1),
            BackgroundColor3 = theme.Stroke,
            BackgroundTransparency = theme.StrokeTransparency + 0.02,
            BorderSizePixel = 0,
            ZIndex = 4,
        }, frame)

        local rowsHolder = self:_new("Frame", {
            Position = UDim2.fromOffset(12, 40),
            Size = UDim2.new(1, -24, 0, 26),
            BackgroundTransparency = 1,
            ZIndex = 4,
        }, frame)
        self._keybindOverlayRows = rowsHolder

        local more = self:_new("TextLabel", {
            Position = UDim2.new(0, 12, 1, -20),
            Size = UDim2.new(1, -24, 0, 16),
            BackgroundTransparency = 1,
            Text = "",
            Font = FONT,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            Visible = false,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, more, "TextColor3", "SubText")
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
        Size = UDim2.fromOffset(140, 30),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.08,
        BorderSizePixel = 0,
        Active = false,
        ZIndex = 2,
    }, layers.watermark)
    win:_cornerIn(maid, frame, R_CHIP)
    bind(frame, "BackgroundColor3", "Elevated")
    win:_stroke(frame, 1)
    maid:Add(frame)

    local iconObj, iconIsText = nil, false
    if iconKey ~= nil and iconKey ~= false then
        iconObj, iconIsText = createIcon(win, frame, iconKey, 14, {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.fromOffset(16, 15),
            ZIndex = 3,
        })
        bind(iconObj, iconIsText and "TextColor3" or "ImageColor3", accent and "Accent" or "SubText")
    end

    local mainLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(iconObj and 28 or 12, 0),
        Size = UDim2.fromOffset(40, 30),
        BackgroundTransparency = 1,
        Text = textValue,
        Font = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 3,
    }, frame)
    bind(mainLabel, "TextColor3", "Text")

    local extraLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(40, 30),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 3,
    }, frame)
    bind(extraLabel, "TextColor3", "SubText")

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

    local function paintExtra()
        local parts = {}
        if subValue ~= "" then
            parts[#parts + 1] = subValue
        end
        if showTime then
            parts[#parts + 1] = os.date("%H:%M:%S")
        end
        if showFps then
            parts[#parts + 1] = string.format("%d FPS", math.floor(fps + 0.5))
        end
        extraLabel.Text = table.concat(parts, "  ·  ")
    end

    local function layout()
        local leftX = iconObj and 28 or 12
        local mainW = measureText(mainLabel.Text, 12, FONT_BOLD)
        mainLabel.Position = UDim2.fromOffset(leftX, 0)
        mainLabel.Size = UDim2.fromOffset(mainW + 2, 30)
        local extraText = extraLabel.Text
        local extraW = extraText ~= "" and measureText(extraText, 10, FONT_CODE) or 0
        local extraX = leftX + mainW + (extraW > 0 and 8 or 0)
        extraLabel.Position = UDim2.fromOffset(extraX, 0)
        extraLabel.Size = UDim2.fromOffset(math.max(extraW, 1) + 2, 30)
        extraLabel.Visible = extraW > 0
        local totalW = extraX + extraW + 12
        frame.Size = UDim2.fromOffset(totalW, 30)
        local ax = corner:find("right") and 1 or 0
        local ay = corner:find("bottom") and 1 or 0
        frame.AnchorPoint = Vector2.new(ax, ay)
        frame.Position = UDim2.new(ax, ax == 0 and 12 or -12, ay, ay == 0 and 12 or -12)
    end

    paintExtra()
    layout()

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
                    paintExtra()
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
        mainLabel.Text = textValue
        layout()
    end
    handle.SetSubtext = function(_, text: any)
        if not frameAlive then
            return
        end
        subValue = tostring(text or "")
        paintExtra()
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
