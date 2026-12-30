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
        if rec._applyAccent then
            rec._applyAccent()
        end
        local iconObj = rec._iconObj
        if iconObj and iconObj.Parent and not rec._customIcon and iconObj:IsA("TextLabel") then
            iconObj.Text = ICON_GLYPHS[iconKey] or iconObj.Text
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

    local BODY_TOP = 11
    local BODY_BOTTOM = 13
    local TITLE_H = 18
    local BODY_GAP = 3
    local leftPad = 52

    local title = rec.Title
    local content = rec.Content
    local hasContent = content ~= ""
    local actions = rec.Actions
    local hasActions = type(actions) == "table" and #actions > 0

    local holder = lib:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        LayoutOrder = lib._notifOrder,
        ZIndex = 401,
        ClipsDescendants = false,
    }, stack)
    lib._notifOrder += 1

    local card = lib:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        Position = UDim2.fromOffset(330, 0),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.04,
        BorderSizePixel = 0,
        ZIndex = 402,
        ClipsDescendants = false,
    }, holder)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, card)
    local cardStroke = lib:_new("UIStroke", {
        Thickness = 1,
        Color = typeColor:Lerp(theme.Stroke, 0.35),
        Transparency = 0.30,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(card, "BackgroundColor3", "Elevated")

    -- Type-coloured wash: top-left glow that fades to the elevated surface.
    local wash = lib:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = typeColor,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 402,
        Active = false,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, wash)
    lib:_new("UIGradient", {
        Rotation = 18,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.80),
            NumberSequenceKeypoint.new(0.45, 0.92),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, wash)

    -- Top edge accent hairline, fading at both ends.
    local topStrip = lib:_new("Frame", {
        Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(1, -24, 0, 2),
        BackgroundColor3 = typeColor,
        BorderSizePixel = 0,
        ZIndex = 404,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 1) }, topStrip)
    local topGrad = lib:_new("UIGradient", {
        Color = ColorSequence.new(typeColor, typeColor:Lerp(Color3.new(1, 1, 1), 0.35)),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.22, 0),
            NumberSequenceKeypoint.new(0.78, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, topStrip)

    local accentBar = lib:_new("Frame", {
        Size = UDim2.new(0, 4, 1, -18),
        Position = UDim2.fromOffset(9, 9),
        BackgroundColor3 = typeColor,
        BorderSizePixel = 0,
        ZIndex = 404,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 2) }, accentBar)
    local accentGrad = lib:_new("UIGradient", {
        Rotation = 90,
        Color = ColorSequence.new(typeColor, typeColor:Lerp(Color3.new(1, 1, 1), 0.35)),
    }, accentBar)
    rec._accentBar = accentBar

    -- Icon sits inside a type-tinted chip so the accent carries the status.
    local iconChip = lib:_new("Frame", {
        Position = UDim2.fromOffset(14, 11),
        Size = UDim2.fromOffset(30, 30),
        BackgroundColor3 = typeColor,
        BackgroundTransparency = 0.82,
        BorderSizePixel = 0,
        ZIndex = 404,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, iconChip)
    local chipStroke = lib:_new("UIStroke", {
        Thickness = 1,
        Color = typeColor,
        Transparency = 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, iconChip)

    local iconSource = rec.Image
    if iconSource == nil or iconSource == "" then
        iconSource = rec.Icon
    end
    if iconSource == nil or iconSource == "" then
        iconSource = defaultIcon
    end
    local iconObj, iconIsText = createIcon(lib, iconChip, iconSource, 16, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 405,
    })
    iconObj.ZIndex = 405
    if iconIsText then
        iconObj.TextColor3 = typeColor
    else
        iconObj.ImageColor3 = typeColor
    end
    rec._iconObj = iconObj
    rec._iconIsText = iconIsText

    local titleLabel = lib:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, BODY_TOP),
        Size = UDim2.new(1, -(leftPad + 30), 0, TITLE_H),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 404,
    }, card)
    bind(titleLabel, "TextColor3", "Text")
    rec._titleLabel = titleLabel

    local textWidth = NOTIFY_WIDTH - leftPad - 30
    local contentHeight = 0
    if hasContent then
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(content, 12, FONT_ENUM.FONT, Vector2.new(textWidth, 1000))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            contentHeight = math.max(14, math.ceil(bounds.Y))
        else
            contentHeight = 16
        end
    end

    local contentLabel = lib:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, BODY_TOP + TITLE_H + BODY_GAP),
        Size = UDim2.new(1, -(leftPad + 30), 0, contentHeight),
        BackgroundTransparency = 1,
        Text = content,
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.TextDim or theme.SubText,
        TextWrapped = true,
        RichText = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Visible = hasContent,
        ZIndex = 404,
    }, card)
    bind(contentLabel, "TextColor3", "TextDim")
    rec._contentLabel = contentLabel
    rec._leftPad = leftPad

    local track, fill, fillGrad, paintAccent
    local function updateStroke()
        local t = lib._theme
        local c = t[rec._colorKey] or t.Accent
        if cardStroke and cardStroke.Parent then
            cardStroke.Color = c:Lerp(t.Stroke, rec._hovered and 0.15 or 0.35)
            cardStroke.Transparency = rec._hovered and 0.05 or 0.30
        end
    end
    paintAccent = function(t)
        t = t or lib._theme
        local c = t[rec._colorKey] or t.Accent
        local light = c:Lerp(Color3.new(1, 1, 1), 0.35)
        local seq = ColorSequence.new(c, light)
        accentBar.BackgroundColor3 = c
        accentGrad.Color = seq
        wash.BackgroundColor3 = c
        topStrip.BackgroundColor3 = c
        topGrad.Color = seq
        iconChip.BackgroundColor3 = c
        chipStroke.Color = c
        if iconObj and iconObj.Parent then
            if iconIsText then
                iconObj.TextColor3 = c
            else
                iconObj.ImageColor3 = c
            end
        end
        if track and track.Parent then
            track.BackgroundColor3 = c
        end
        if fill and fill.Parent then
            fill.BackgroundColor3 = c
        end
        if fillGrad then
            fillGrad.Color = seq
        end
        updateStroke()
    end
    rec._applyAccent = function()
        paintAccent(lib._theme)
    end
    rec._wash = wash
    rec._topStrip = topStrip
    rec._iconChip = iconChip
    rec._chipStroke = chipStroke
    rec._cardStroke = cardStroke
    lib:_listenTheme(notifMaid, function(t)
        paintAccent(t)
    end)

    local actionRow = nil
    if hasActions then
        actionRow = lib:_new("Frame", {
            Position = UDim2.fromOffset(leftPad, BODY_TOP),
            Size = UDim2.new(1, -(leftPad + 30), 0, 24),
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
        for index, action in ipairs(actions) do
            local style = action.Style ~= nil and string.lower(tostring(action.Style)) or nil
            local danger = action.Danger == true or style == "danger"
            local primary = not danger and (style == "primary" or (style == nil and index == 1))
            local bgKey = danger and "Danger" or (primary and "Accent" or "ElevatedHover")
            local fgKey = (danger or primary) and "OnAccent" or "Text"
            local btn = lib:_new("TextButton", {
                Size = UDim2.new(0, 0, 0, 22),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = theme[bgKey],
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                Text = tostring(action.Name or "Action"),
                FontFace = FONT_MED,
                TextSize = 11,
                TextColor3 = theme[fgKey],
                AutoButtonColor = false,
                LayoutOrder = index,
                ZIndex = 405,
            }, actionRow)
            lib:_new("UICorner", { CornerRadius = UDim.new(0, 5) }, btn)
            lib:_new("UIPadding", {
                PaddingLeft = UDim.new(0, 10),
                PaddingRight = UDim.new(0, 10),
            }, btn)
            bind(btn, "BackgroundColor3", bgKey)
            bind(btn, "TextColor3", fgKey)
            notifMaid:Add(btn.MouseEnter:Connect(function()
                local t = lib._theme
                btn.BackgroundColor3 = t[bgKey]:Lerp(t.Text, 0.12)
            end))
            notifMaid:Add(btn.MouseLeave:Connect(function()
                btn.BackgroundColor3 = themeColor(bgKey)
            end))
            notifMaid:Add(btn.MouseButton1Click:Connect(function()
                safeCall(action.Callback)
                rec:_dismissImpl()
            end))
        end
    end

    -- Progress bar: 3px strip inset at the bottom, type-tinted with a gradient fill.
    track = lib:_new("Frame", {
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 10, 1, -4),
        Size = UDim2.new(1, -20, 0, 3),
        BackgroundColor3 = typeColor,
        BackgroundTransparency = 0.72,
        BorderSizePixel = 0,
        ZIndex = 405,
        Visible = rec.Indeterminate or type(rec.Progress) == "number",
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 2) }, track)
    fill = lib:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = typeColor,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 406,
    }, track)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 2) }, fill)
    fillGrad = lib:_new("UIGradient", {
        Color = ColorSequence.new(typeColor, typeColor:Lerp(Color3.new(1, 1, 1), 0.35)),
    }, fill)
    local indetMaid = Maid.new()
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
            owner:Add(task.spawn(function()
                while rec._alive and not rec.Dismissed and rec.Indeterminate and owner == indetMaid do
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

    local closeBtn = lib:_new("TextButton", {
        Position = UDim2.new(1, -30, 0, 8),
        Size = UDim2.fromOffset(22, 22),
        BackgroundColor3 = theme.ElevatedHover,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = ICON_GLYPHS.close,
        FontFace = FONT_MED,
        TextSize = 13,
        TextColor3 = theme.TextMuted,
        AutoButtonColor = false,
        ZIndex = 406,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 5) }, closeBtn)
    bind(closeBtn, "BackgroundColor3", "ElevatedHover")
    bind(closeBtn, "TextColor3", "TextMuted")
    notifMaid:Add(closeBtn.MouseEnter:Connect(function()
        closeBtn.BackgroundTransparency = 0
        closeBtn.TextColor3 = themeColor("Text")
    end))
    notifMaid:Add(closeBtn.MouseLeave:Connect(function()
        closeBtn.BackgroundTransparency = 1
        closeBtn.TextColor3 = themeColor("TextMuted")
    end))
    notifMaid:Add(closeBtn.MouseButton1Click:Connect(function()
        rec:_dismissImpl()
    end))
    rec._closeBtn = closeBtn

    -- Hover pauses the auto-dismiss countdown and brightens the tinted border.
    notifMaid:Add(card.MouseEnter:Connect(function()
        rec._hovered = true
        updateStroke()
    end))
    notifMaid:Add(card.MouseLeave:Connect(function()
        rec._hovered = false
        updateStroke()
    end))

    local function measureContent(text: string): number
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, 12, FONT_ENUM.FONT, Vector2.new(textWidth, 1000))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return math.max(14, math.ceil(bounds.Y))
        end
        return 16
    end

    -- Manual vertical flow: 11 top, title 18, gap 3, content, gap 3, actions 24, 13 bottom.
    local function syncLayout()
        local cursor = BODY_TOP + TITLE_H
        if hasContent then
            cursor += BODY_GAP
            contentHeight = measureContent(contentLabel.Text)
            contentLabel.Position = UDim2.fromOffset(leftPad, cursor)
            contentLabel.Size = UDim2.new(1, -(leftPad + 30), 0, contentHeight)
            contentLabel.Visible = true
            cursor += contentHeight
        else
            contentLabel.Visible = false
            contentLabel.Size = UDim2.new(1, -(leftPad + 30), 0, 0)
        end
        if actionRow and actionRow.Parent then
            cursor += BODY_GAP
            actionRow.Position = UDim2.fromOffset(leftPad, cursor)
            cursor += 24
        end
        cursor += BODY_BOTTOM
        holder.Size = UDim2.new(1, 0, 0, cursor)
        card.Size = UDim2.new(1, 0, 0, cursor)
    end
    rec._syncLayout = syncLayout
    rec._relayout = function()
        if rec._syncLayout then
            rec._syncLayout()
        end
    end
    syncLayout()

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
        local outTime = (MOTION and tonumber(MOTION.ToastOut)) or 0.35
        local slideOut = TweenService:Create(
            card,
            TweenInfo.new(outTime, Enum.EasingStyle.Quint, Enum.EasingDirection.In),
            { Position = UDim2.fromOffset(330, 0) }
        )
        slideOut:Play()
        task.delay(outTime + 0.02, function()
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
    rec._track = track
    rec._fill = fill
    rec._fillGrad = fillGrad
    rec._mounted = true
    rec._alive = true
    table.insert(lib._notifActive, rec)
    if rec.Id ~= nil then
        lib._notifById[rec.Id] = rec
    end

    local inTime = (MOTION and tonumber(MOTION.ToastIn)) or 0.45
    local slideIn = TweenService:Create(
        card,
        TweenInfo.new(inTime, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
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
