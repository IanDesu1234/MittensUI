--==================================================================================
-- Shared GUI + notification layer
--==================================================================================

function Library:_ensureGui(): Instance
    if self._gui and self._gui.Parent then
        return self._gui
    end

    local parent = resolveGuiParent()

    -- Anti-detection / reload hygiene: clear stale copies of this or earlier sessions.
    local ok, children = pcall(function()
        return parent:GetChildren()
    end)
    if ok then
        for _, child in ipairs(children) do
            if typeof(child) == "Instance" and child:IsA("ScreenGui") then
                local stale = child.Name == "Rayfield-Old" or child.Name == "Rayfield"
                if not stale then
                    local attrOk, attr = pcall(function()
                        return child:GetAttribute("RayfieldUI")
                    end)
                    stale = attrOk and attr == true
                end
                if stale then
                    pcall(function()
                        child:Destroy()
                    end)
                end
            end
        end
    end

    local gui = Instance.new("ScreenGui")
    gui.Name = self.SecureMode and randomName() or "Rayfield"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.DisplayOrder = 500
    gui:SetAttribute("RayfieldUI", true)

    if type(syn) == "table" and type(syn.protect_gui) == "function" then
        pcall(syn.protect_gui, gui)
    end

    local parented = pcall(function()
        gui.Parent = parent
    end)
    if not parented or gui.Parent == nil then
        local localPlayer = Players.LocalPlayer
        local playerGui = localPlayer and localPlayer:FindFirstChildOfClass("PlayerGui")
        if playerGui then
            local okFallback = pcall(function()
                gui.Parent = playerGui
            end)
            if not okFallback then
                gui:Destroy()
                error("[OllieUI] Could not parent ScreenGui to PlayerGui")
            end
        else
            gui:Destroy()
            error("[OllieUI] No writable GUI parent available")
        end
    end
    self._gui = gui
    self._guiMaid = Maid.new()
    self._notifMaid = Maid.new()
    self._notifOrder = 0

    local layer = self:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        ZIndex = 400,
        Active = false,
    }, gui)

    local stack = self:_new("Frame", {
        Position = UDim2.new(1, -NOTIFY_EDGE, 0, NOTIFY_EDGE),
        AnchorPoint = Vector2.new(1, 0),
        Size = UDim2.new(0, NOTIFY_WIDTH, 1, -NOTIFY_EDGE * 2),
        BackgroundTransparency = 1,
        ZIndex = 400,
        Active = false,
    }, layer)

    self:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, NOTIFY_GAP),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, stack)

    self._notifLayer = layer
    self._notifStack = stack
    return gui
end

--==================================================================================
-- Notifications
--==================================================================================

function Library:Notify(options: NotificationOptions?)
    options = options or {}
    self:_ensureGui()
    local stack = self._notifStack
    local notifMaid = Maid.new()
    local theme = self._theme
    local bind = function(inst: Instance, prop: string, key: string)
        return self:_bindTheme(inst, prop, key, notifMaid)
    end

    local title = tostring(options.Title or "Notification")
    local content = tostring(options.Content or "")
    local hasContent = content ~= ""
    local duration = options.Duration
    if duration == nil then
        duration = 5
    end
    local actions = options.Actions
    local image = options.Image

    local hasImage = image ~= nil and image ~= ""
    local leftPad = hasImage and 52 or 14
    local textWidth = NOTIFY_WIDTH - leftPad - 44
    local contentHeight = 0
    if hasContent then
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(content, 12, FONT, Vector2.new(textWidth - 12, 1000))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            contentHeight = math.clamp(bounds.Y, 16, 68)
        else
            contentHeight = 34
        end
    end
    local hasActions = type(actions) == "table" and #actions > 0
    local toastHeight = 12 + 18 + (hasContent and (4 + contentHeight) or 0) + (hasActions and 30 or 0) + 12

    local holder = self:_new("Frame", {
        Size = UDim2.new(1, 0, 0, toastHeight),
        BackgroundTransparency = 1,
        LayoutOrder = self._notifOrder,
        ZIndex = 401,
        ClipsDescendants = false,
    }, stack)
    self._notifOrder += 1

    local card = self:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        Position = UDim2.fromScale(1.15, 0),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 402,
        ClipsDescendants = false,
    }, holder)
    self:_new("UICorner", { CornerRadius = UDim.new(0, R_PANEL) }, card)
    local cardStroke = self:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(card, "BackgroundColor3", "Elevated")
    bind(cardStroke, "Color", "Stroke")

    local accentBar = self:_new("Frame", {
        Size = UDim2.new(0, 3, 1, -16),
        Position = UDim2.new(0, 0, 0, 8),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 403,
    }, card)
    self:_new("UICorner", { CornerRadius = UDim.new(0, R_MICRO) }, accentBar)
    bind(accentBar, "BackgroundColor3", "Accent")

    if hasImage then
        local iconObj, isText = createIcon(self, card, image, 30, {
            Position = UDim2.fromOffset(26, 24),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 404,
        })
        iconObj.ZIndex = 404
        if isText then
            bind(iconObj, "TextColor3", "Accent")
        elseif type(image) == "string" and not isAssetIcon(image) then
            -- Named icon resolved from the pack: tint as a text glyph.
            bind(iconObj, "ImageColor3", "Text")
        end
    end

    local titleLabel = self:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, 12),
        Size = UDim2.new(1, -(leftPad + 40), 0, 18),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 404,
    }, card)
    bind(titleLabel, "TextColor3", "Text")

    local contentLabel = self:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, 34),
        Size = UDim2.new(1, -(leftPad + 16), 0, contentHeight),
        BackgroundTransparency = 1,
        Text = content,
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Visible = hasContent,
        ZIndex = 404,
    }, card)
    bind(contentLabel, "TextColor3", "SubText")

    local dismissed = false
    local notifHandle: any

    local function dismiss()
        if dismissed or notifMaid._destroyed then
            return
        end
        dismissed = true
        local slideOut = TweenService:Create(
            card,
            TweenInfo.new(MOTION.ToastOut, Enum.EasingStyle.Quart, Enum.EasingDirection.In),
            { Position = UDim2.fromScale(1.2, 0) }
        )
        slideOut:Play()
        task.delay(MOTION.ToastOut + 0.02, function()
            notifMaid:Destroy()
        end)
    end

    -- Close: 22x22 chip, glyph from the monochrome table, top-right.
    local closeBtn = self:_new("TextButton", {
        Position = UDim2.new(1, -30, 0, 8),
        Size = UDim2.fromOffset(22, 22),
        BackgroundColor3 = theme.Interactive,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = ICON_GLYPHS.close,
        Font = FONT_MED,
        TextSize = 14,
        TextColor3 = theme.SubText,
        AutoButtonColor = false,
        ZIndex = 405,
    }, card)
    self:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, closeBtn)
    bind(closeBtn, "BackgroundColor3", "Interactive")
    bind(closeBtn, "TextColor3", "SubText")
    notifMaid:Add(closeBtn.MouseEnter:Connect(function()
        closeBtn.BackgroundTransparency = 0
        closeBtn.TextColor3 = themeColor("Text")
    end))
    notifMaid:Add(closeBtn.MouseLeave:Connect(function()
        closeBtn.BackgroundTransparency = 1
        closeBtn.TextColor3 = themeColor("SubText")
    end))
    notifMaid:Add(closeBtn.MouseButton1Click:Connect(dismiss))

    if hasActions then
        local actionRow = self:_new("Frame", {
            Position = UDim2.new(0, leftPad, 1, -12 - 24),
            Size = UDim2.new(1, -(leftPad + 16), 0, 24),
            BackgroundTransparency = 1,
            ZIndex = 404,
        }, card)
        self:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 6),
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, actionRow)
        local function hoverFill(): Color3
            local current = self._theme
            local light = (current.Background.R * 0.299 + current.Background.G * 0.587 + current.Background.B * 0.114) > 0.6
            return light and current.Background or current.Elevated
        end
        for index, action in ipairs(actions) do
            local btn = self:_new("TextButton", {
                Size = UDim2.new(0, 0, 0, 24),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = theme.Interactive,
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                Text = tostring(action.Name or "Action"),
                Font = FONT_MED,
                TextSize = 11,
                TextColor3 = theme.Text,
                AutoButtonColor = false,
                LayoutOrder = index,
                ZIndex = 405,
            }, actionRow)
            self:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, btn)
            self:_new("UIPadding", {
                PaddingLeft = UDim.new(0, 10),
                PaddingRight = UDim.new(0, 10),
            }, btn)
            bind(btn, "BackgroundColor3", "Interactive")
            bind(btn, "TextColor3", "Text")
            notifMaid:Add(btn.MouseEnter:Connect(function()
                btn.BackgroundColor3 = hoverFill()
            end))
            notifMaid:Add(btn.MouseLeave:Connect(function()
                btn.BackgroundColor3 = themeColor("Interactive")
            end))
            notifMaid:Add(btn.MouseButton1Click:Connect(function()
                safeCall(action.Callback)
                dismiss()
            end))
        end
    end

    notifMaid:AddCleanup(function()
        if holder and holder.Parent then
            holder:Destroy()
        end
    end)

    local slideIn = TweenService:Create(
        card,
        TweenInfo.new(MOTION.ToastIn, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
        { Position = UDim2.fromOffset(0, 0) }
    )
    notifMaid:Add(slideIn)
    slideIn:Play()

    if type(duration) == "number" and duration > 0 then
        task.delay(duration, function()
            if not dismissed then
                dismiss()
            end
        end)
    end

    notifHandle = {
        Holder = holder,
        Card = card,
        Dismiss = dismiss,
        Close = dismiss,
    }
    return notifHandle
end
