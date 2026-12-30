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
    self:_notifEnsureState()
    -- The GUI was rebuilt; stale toasts and queued records died with the old one.
    table.clear(self._notifActive)
    table.clear(self._notifQueue)
    table.clear(self._notifById)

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
-- Notifications v2 (Stage 4B)
--   Types info/success/warning/error, custom Icon/Image, optional Progress bar,
--   update-by-Id, history ring buffer, active cap with queue, hover-paused timer.
--   Legacy fields Title/Content/Duration/Actions/Image and Dismiss/Close hold.
--==================================================================================

function Library:_notifEnsureState()
    if not self._notifActive then
        self._notifActive = {}
    end
    if not self._notifQueue then
        self._notifQueue = {}
    end
    if not self._notifById then
        self._notifById = {}
    end
    if not self._notifHistory then
        self._notifHistory = {}
    end
    if not self._notifMaxActive then
        self._notifMaxActive = 5
    end
    if not self._notifMaxHistory then
        self._notifMaxHistory = 50
    end
    if not self._notifSeq then
        self._notifSeq = 0
    end
end

-- Returns color channel key + default glyph for a notification type.
function Library:_notifStyle(typeName: any): (string, string)
    local t = tostring(typeName or "info"):lower()
    if t == "success" then
        return "Success", "check"
    elseif t == "warning" then
        return "Warning", "warning"
    elseif t == "error" or t == "danger" then
        return "Danger", "alert"
    end
    return "Accent", "info"
end

function Library:_notifDetach(rec: any)
    for i = #self._notifActive, 1, -1 do
        if self._notifActive[i] == rec then
            table.remove(self._notifActive, i)
        end
    end
    if rec.Id ~= nil and self._notifById[rec.Id] == rec then
        self._notifById[rec.Id] = nil
    end
    rec._mounted = false
end

function Library:_pumpNotifications()
    if self._destroyed then
        return
    end
    self:_notifEnsureState()
    local maxActive = self._notifMaxActive or 5
    while #self._notifActive < maxActive and #self._notifQueue > 0 do
        local nextRec = table.remove(self._notifQueue, 1)
        nextRec.Queued = false
        if not nextRec.Dismissed then
            self:_notifMount(nextRec)
        end
    end
end

function Library:_notifRecordHistory(rec: any)
    self:_notifEnsureState()
    local entry = {
        Id = rec.Id,
        Type = rec.Type,
        Title = rec.Title,
        Content = rec.Content,
        Timestamp = rec.Timestamp,
    }
    table.insert(self._notifHistory, 1, entry)
    local maxHistory = self._notifMaxHistory or 50
    while #self._notifHistory > maxHistory do
        table.remove(self._notifHistory)
    end
    rec._historyEntry = entry
end

function Library:_notifCreate(options: any, explicitId: string?): any
    self:_notifEnsureState()
    self._notifSeq = (tonumber(self._notifSeq) or 0) + 1
    local rec: any = {}
    rec.Id = explicitId or ("notif-" .. tostring(self._notifSeq))
    rec.Type = tostring(options.Type or "info"):lower()
    rec.Title = tostring(options.Title or "Notification")
    rec.Content = options.Content ~= nil and tostring(options.Content) or ""
    rec.Duration = options.Duration
    if rec.Duration == nil then
        rec.Duration = 5
    end
    rec.Actions = options.Actions
    rec.Image = options.Image
    rec.Icon = options.Icon
    rec._customIcon = (options.Image ~= nil and options.Image ~= "") or options.Icon ~= nil
    rec.Timestamp = os.time()
    rec.Queued = false
    rec.Dismissed = false
    rec._mounted = false
    rec._hovered = false
    rec._alive = false
    if type(options.Progress) == "number" then
        rec.Progress = math.clamp(options.Progress, 0, 1)
        rec.Indeterminate = false
    elseif options.Progress == true then
        rec.Progress = nil
        rec.Indeterminate = true
    else
        rec.Progress = nil
        rec.Indeterminate = false
    end
    rec.OnDismiss = options.OnDismiss

    local lib = self
    rec.Dismiss = function()
        if rec._dismissImpl then
            rec._dismissImpl()
            return
        end
        if rec.Dismissed then
            return
        end
        rec.Dismissed = true
        rec._alive = false
        rec.Queued = false
        for i = #lib._notifQueue, 1, -1 do
            if lib._notifQueue[i] == rec then
                table.remove(lib._notifQueue, i)
            end
        end
        lib:_notifDetach(rec)
        if type(rec.OnDismiss) == "function" then
            safeCall(rec.OnDismiss, rec)
        end
    end
    rec.Close = rec.Dismiss
    rec.SetTitle = function(a: any, b: any)
        local text = (a == rec) and b or a
        if rec.Dismissed then
            return
        end
        rec.Title = tostring(text or "")
        if rec._titleLabel and rec._titleLabel.Parent then
            rec._titleLabel.Text = rec.Title
        end
        if rec._historyEntry then
            rec._historyEntry.Title = rec.Title
        end
    end
    rec.SetContent = function(a: any, b: any)
        local text = tostring(((a == rec) and b or a) or "")
        if rec.Dismissed then
            return
        end
        local wasEmpty = rec.Content == ""
        local nowEmpty = text == ""
        rec.Content = text
        if rec._historyEntry then
            rec._historyEntry.Content = rec.Content
        end
        if rec._contentLabel and rec._contentLabel.Parent then
            rec._contentLabel.Text = text
            rec._contentLabel.Visible = not nowEmpty
            if wasEmpty ~= nowEmpty then
                local extra = nowEmpty and 0 or 20
                rec._contentLabel.Size = UDim2.new(1, -(rec._leftPad + 16), 0, nowEmpty and 0 or 18)
                if rec._relayout then
                    rec._relayout(extra)
                end
            end
        end
    end
    rec.SetProgress = function(a: any, b: any)
        local value
        if a == rec then
            value = b
        else
            value = a
        end
        if rec.Dismissed then
            return
        end
        if value == nil or value == false then
            rec.Progress = nil
            rec.Indeterminate = false
        elseif value == true then
            rec.Progress = nil
            rec.Indeterminate = true
        elseif type(value) == "number" then
            rec.Progress = math.clamp(value, 0, 1)
            rec.Indeterminate = false
        else
            return
        end
        if rec._applyProgress then
            rec._applyProgress()
        end
    end
    rec.SetType = function(a: any, b: any)
        local value
        if a == rec then
            value = b
        else
            value = a
        end
        if rec.Dismissed then
            return
        end
        rec.Type = tostring(value or "info"):lower()
        if rec._historyEntry then
            rec._historyEntry.Type = rec.Type
        end
        local colorKey, iconKey = lib:_notifStyle(rec.Type)
        rec._colorKey = colorKey
        local t = lib._theme
        local color = t[colorKey] or t.Accent
        if rec._accentBar and rec._accentBar.Parent then
            rec._accentBar.BackgroundColor3 = color
        end
        local iconObj = rec._iconObj
        if iconObj and iconObj.Parent then
            if rec._iconIsText then
                iconObj.TextColor3 = color
            else
                iconObj.ImageColor3 = color
            end
            if not rec._customIcon and iconObj:IsA("TextLabel") then
                iconObj.Text = ICON_GLYPHS[iconKey] or iconObj.Text
            end
        end
    end
    return rec
end

function Library:_notifMount(rec: any)
    if rec.Dismissed or rec._mounted then
        return
    end
    if self._destroyed then
        return
    end
    self:_ensureGui()
    local stack = self._notifStack
    if not stack then
        return
    end
    self:_notifEnsureState()
    local maxActive = self._notifMaxActive or 5
    if #self._notifActive >= maxActive then
        rec.Queued = true
        table.insert(self._notifQueue, rec)
        return
    end

    local lib = self
    local notifMaid = Maid.new()
    local bind = function(inst: Instance, prop: string, key: string)
        return lib:_bindTheme(inst, prop, key, notifMaid)
    end
    local theme = lib._theme
    local colorKey, defaultIcon = lib:_notifStyle(rec.Type)
    rec._colorKey = colorKey
    local typeColor = theme[colorKey] or theme.Accent

    local title = rec.Title
    local content = rec.Content
    local hasContent = content ~= ""
    local actions = rec.Actions
    local hasActions = type(actions) == "table" and #actions > 0
    local leftPad = 52
    local textWidth = NOTIFY_WIDTH - leftPad - 34
    local contentHeight = 0
    if hasContent then
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(content, 12, FONT, Vector2.new(textWidth, 1000))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            contentHeight = math.clamp(bounds.Y, 16, 68)
        else
            contentHeight = 34
        end
    end

    local cursor = 12
    local titleY = cursor
    cursor += 18
    local contentY = 0
    if hasContent then
        cursor += 4
        contentY = cursor
        cursor += contentHeight
    end
    local actionsY = 0
    if hasActions then
        cursor += 6
        actionsY = cursor
        cursor += 24
    end
    cursor += 10
    local toastHeight = cursor + 4

    local holder = lib:_new("Frame", {
        Size = UDim2.new(1, 0, 0, toastHeight),
        BackgroundTransparency = 1,
        LayoutOrder = lib._notifOrder,
        ZIndex = 401,
        ClipsDescendants = false,
    }, stack)
    lib._notifOrder += 1

    local card = lib:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        Position = UDim2.fromScale(1.15, 0),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 402,
        ClipsDescendants = false,
    }, holder)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_PANEL) }, card)
    local cardStroke = lib:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(card, "BackgroundColor3", "Elevated")
    bind(cardStroke, "Color", "Stroke")
    bind(cardStroke, "Transparency", "StrokeTransparency")

    local accentBar = lib:_new("Frame", {
        Size = UDim2.new(0, 3, 1, -16),
        Position = UDim2.new(0, 0, 0, 8),
        BackgroundColor3 = typeColor,
        BorderSizePixel = 0,
        ZIndex = 403,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_MICRO) }, accentBar)
    rec._accentBar = accentBar

    local iconSource = rec.Image
    if iconSource == nil or iconSource == "" then
        iconSource = rec.Icon
    end
    if iconSource == nil or iconSource == "" then
        iconSource = defaultIcon
    end
    local iconObj, iconIsText = createIcon(lib, card, iconSource, 26, {
        AnchorPoint = Vector2.new(0, 0),
        Position = UDim2.fromOffset(14, 13),
        ZIndex = 404,
    })
    iconObj.ZIndex = 404
    if iconIsText then
        iconObj.TextColor3 = typeColor
    else
        iconObj.ImageColor3 = typeColor
    end
    rec._iconObj = iconObj
    rec._iconIsText = iconIsText

    local titleLabel = lib:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, titleY),
        Size = UDim2.new(1, -(leftPad + 34), 0, 18),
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
    rec._titleLabel = titleLabel

    local contentLabel = lib:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, contentY),
        Size = UDim2.new(1, -(leftPad + 16), 0, hasContent and contentHeight or 0),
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
    rec._contentLabel = contentLabel
    rec._leftPad = leftPad

    -- Type color follows theme refreshes and live SetType calls.
    lib:_listenTheme(notifMaid, function(t)
        local c = t[rec._colorKey] or t.Accent
        if accentBar and accentBar.Parent then
            accentBar.BackgroundColor3 = c
        end
        if iconObj and iconObj.Parent then
            if iconIsText then
                iconObj.TextColor3 = c
            else
                iconObj.ImageColor3 = c
            end
        end
    end)

    local actionRow = nil
    if hasActions then
        actionRow = lib:_new("Frame", {
            Position = UDim2.fromOffset(leftPad, actionsY),
            Size = UDim2.new(1, -(leftPad + 14), 0, 24),
            BackgroundTransparency = 1,
            ZIndex = 404,
        }, card)
        lib:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 6),
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, actionRow)
        rec._relayout = function(extra: number)
            holder.Size = UDim2.new(1, 0, 0, toastHeight + extra)
            if actionRow and actionRow.Parent then
                actionRow.Position = UDim2.fromOffset(leftPad, actionsY + extra)
            end
        end
        local function hoverFill(): Color3
            local current = lib._theme
            local light = (current.Background.R * 0.299 + current.Background.G * 0.587 + current.Background.B * 0.114) > 0.6
            return light and current.Background or current.Elevated
        end
        for index, action in ipairs(actions) do
            local btn = lib:_new("TextButton", {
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
            lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, btn)
            lib:_new("UIPadding", {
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
                rec:_dismissImpl()
            end))
        end
    end

    -- Progress track sits in the reserved bottom strip and hides when unused.
    local track = lib:_new("Frame", {
        Position = UDim2.new(0, leftPad, 1, -12),
        Size = UDim2.new(1, -(leftPad + 14), 0, 3),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 404,
        Visible = rec.Indeterminate or type(rec.Progress) == "number",
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_MICRO) }, track)
    bind(track, "BackgroundColor3", "Interactive")
    local fill = lib:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = typeColor,
        BorderSizePixel = 0,
        ZIndex = 405,
    }, track)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_MICRO) }, fill)
    notifMaid:Add(lib:_listenTheme(notifMaid, function(t)
        local c = t[rec._colorKey] or t.Accent
        if fill and fill.Parent then
            fill.BackgroundColor3 = c
        end
    end))
    local indetMaid = Maid.new()
    local indetKick = 0
    local function paintProgress()
        if not fill or not fill.Parent then
            return
        end
        if rec.Indeterminate then
            track.Visible = true
            fill.Position = UDim2.fromOffset(0, 0)
            fill.Size = UDim2.new(0.3, 0, 1, 0)
        elseif type(rec.Progress) == "number" then
            track.Visible = true
            fill.Position = UDim2.fromOffset(0, 0)
            fill.Size = UDim2.new(math.clamp(rec.Progress, 0, 1), 0, 1, 0)
        else
            track.Visible = false
            fill.Position = UDim2.fromOffset(0, 0)
            fill.Size = UDim2.new(0, 0, 1, 0)
        end
    end
    rec._applyProgress = function()
        if indetMaid then
            indetMaid:Destroy()
            indetMaid = Maid.new()
        end
        paintProgress()
        if rec.Indeterminate then
            local owner = indetMaid
            local still = false
            owner:Add(task.spawn(function()
                while rec._alive and not rec.Dismissed and rec.Indeterminate and owner == indetMaid and not still do
                    fill.Position = UDim2.new(-0.3, 0, 0, 0)
                    local tw = TweenService:Create(
                        fill,
                        TweenInfo.new(1.0, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut),
                        { Position = UDim2.new(1, 0, 0, 0) }
                    )
                    tw:Play()
                    task.wait(1.05)
                    if tw.PlaybackState == Enum.PlaybackState.Playing then
                        tw:Cancel()
                    end
                end
            end))
        end
    end
    -- Kick indeterminate animation when the toast mounts in that state.
    if rec.Indeterminate then
        local kick = task.spawn(function()
            task.wait(0)
            if rec._alive and not rec.Dismissed and rec.Indeterminate and rec._applyProgress then
                rec._applyProgress()
            end
        end)
        notifMaid:Add(kick)
    else
        paintProgress()
    end
    local _ = indetKick

    local closeBtn = lib:_new("TextButton", {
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
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, closeBtn)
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
    notifMaid:Add(closeBtn.MouseButton1Click:Connect(function()
        rec:_dismissImpl()
    end))

    -- Hover pauses the auto-dismiss countdown.
    notifMaid:Add(card.MouseEnter:Connect(function()
        rec._hovered = true
    end))
    notifMaid:Add(card.MouseLeave:Connect(function()
        rec._hovered = false
    end))

    local function dismiss()
        if rec.Dismissed then
            return
        end
        rec.Dismissed = true
        rec._alive = false
        if rec.Queued then
            rec.Queued = false
            for i = #lib._notifQueue, 1, -1 do
                if lib._notifQueue[i] == rec then
                    table.remove(lib._notifQueue, i)
                end
            end
            lib:_notifDetach(rec)
            if type(rec.OnDismiss) == "function" then
                safeCall(rec.OnDismiss, rec)
            end
            return
        end
        lib:_notifDetach(rec)
        if indetMaid then
            indetMaid:Destroy()
        end
        local slideOut = TweenService:Create(
            card,
            TweenInfo.new(MOTION.ToastOut, Enum.EasingStyle.Quart, Enum.EasingDirection.In),
            { Position = UDim2.fromScale(1.2, 0) }
        )
        slideOut:Play()
        task.delay(MOTION.ToastOut + 0.02, function()
            notifMaid:Destroy()
        end)
        if type(rec.OnDismiss) == "function" then
            safeCall(rec.OnDismiss, rec)
        end
        lib:_pumpNotifications()
    end
    rec._dismissImpl = dismiss

    notifMaid:AddCleanup(function()
        rec._alive = false
        if holder and holder.Parent then
            holder:Destroy()
        end
    end)

    rec.Holder = holder
    rec.Card = card
    rec._mounted = true
    rec._alive = true
    table.insert(lib._notifActive, rec)
    if rec.Id ~= nil then
        lib._notifById[rec.Id] = rec
    end

    local slideIn = TweenService:Create(
        card,
        TweenInfo.new(MOTION.ToastIn, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
        { Position = UDim2.fromOffset(0, 0) }
    )
    notifMaid:Add(slideIn)
    slideIn:Play()

    local duration = tonumber(rec.Duration)
    if duration and duration > 0 then
        task.spawn(function()
            local remaining = duration
            while rec._alive and not rec.Dismissed and remaining > 0 do
                task.wait(0.05)
                if not rec._hovered then
                    remaining -= 0.05
                end
            end
            if rec._alive and not rec.Dismissed then
                dismiss()
            end
        end)
    end
end

function Library:Notify(options: any?)
    self:_notifEnsureState()
    if type(options) == "string" then
        options = { Content = options }
    end
    options = type(options) == "table" and options or {}
    self:_ensureGui()

    local explicitId = options.Id ~= nil and tostring(options.Id) or nil
    if explicitId then
        local existing = self._notifById[explicitId]
        if existing and not existing.Dismissed then
            if options.Title ~= nil then
                existing.SetTitle(existing, options.Title)
            end
            if options.Content ~= nil then
                existing.SetContent(existing, options.Content)
            end
            if options.Type ~= nil then
                existing.SetType(existing, options.Type)
            end
            if options.Progress ~= nil then
                existing.SetProgress(existing, options.Progress)
            end
            if options.Duration ~= nil then
                existing.Duration = options.Duration
            end
            return existing
        end
    end

    local rec = self:_notifCreate(options, explicitId)
    self:_notifRecordHistory(rec)
    if explicitId then
        self._notifById[explicitId] = rec
    end
    self:_notifMount(rec)
    return rec
end

function Library:GetNotificationHistory(): { any }
    self:_notifEnsureState()
    local out = {}
    for i, entry in ipairs(self._notifHistory) do
        out[i] = {
            Id = entry.Id,
            Type = entry.Type,
            Title = entry.Title,
            Content = entry.Content,
            Timestamp = entry.Timestamp,
        }
    end
    return out
end

function Library:ClearNotificationHistory()
    self:_notifEnsureState()
    table.clear(self._notifHistory)
end

function Library:DismissAllNotifications()
    self:_notifEnsureState()
    for i = #self._notifQueue, 1, -1 do
        local rec = table.remove(self._notifQueue, 1)
        if rec then
            rec.Queued = false
            if rec._dismissImpl then
                rec._dismissImpl()
            else
                rec.Dismissed = true
                self:_notifDetach(rec)
            end
        end
    end
    -- Dismiss iterates the live list via _notifDetach, so snapshot first.
    local snapshot = {}
    for i, rec in ipairs(self._notifActive) do
        snapshot[i] = rec
    end
    for _, rec in ipairs(snapshot) do
        if rec._dismissImpl then
            rec._dismissImpl()
        else
            rec.Dismissed = true
            self:_notifDetach(rec)
        end
    end
end
