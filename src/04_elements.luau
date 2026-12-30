--==================================================================================
-- Element builders: shared helpers
--==================================================================================

local function formatNumber(n: number): string
    if math.abs(n - math.floor(n + 0.5)) < 1e-9 then
        local rounded = math.floor(n + 0.5)
        if rounded == 0 then
            return "0"
        end
        return tostring(rounded)
    end
    local text = string.format("%.4f", n)
    text = text:gsub("0+$", ""):gsub("%.$", "")
    if text == "-0" or text == "" then
        return "0"
    end
    return text
end

-- 9-slice plate over a control surface. bindKey keeps the tint on a theme token;
-- omit bindKey when the caller paints ImageColor3 from a live state (hover/toggle).
local function attachPlate(win: any, parent: Instance, key: string, props: { [string]: any }?, bindKey: string?)
    local plate = createAssetImage(win, parent, key, props)
    -- Plates default to a neutral tint in the manifest, so createAssetImage never
    -- fires its tint callback for them; bind the token here so theme switches land.
    if plate and bindKey then
        win:_bind(plate, "ImageColor3", bindKey)
    end
    return plate
end

-- Lifts a card between Elevated (rest) and Interactive (hover) on both the
-- procedural frame fill and the 9-slice plate when the asset pack resolves.
local function tintCard(card: Instance, plate: Instance?, key: string)
    local color = themeColor(key)
    card.BackgroundColor3 = color
    if plate then
        plate.ImageColor3 = color
    end
end

-- Flat Oasis-style control card: sits one step above the module card fill so
-- nested controls read as tiles, not cutouts. Returns (card, nil).
local function makeCard(win: any, tab: any, height: number, parentOverride: Instance?)
    local theme = Library._theme
    local parent = parentOverride or tab._page
    local card = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        LayoutOrder = win:_order(tab._page),
        ClipsDescendants = false,
        ZIndex = 6,
    }, parent)
    win:_corner(card, R_CARD)
    win:_stroke(card, 1)
    win:_bind(card, "BackgroundColor3", "Elevated")
    return card, nil
end

local function makeNameLabel(win: any, card: Instance, text: string, widthOffset: number?, headerHeight: number?)
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SPACE_3, 0),
        Size = headerHeight and UDim2.new(1, -(widthOffset or 24), 0, headerHeight) or UDim2.new(1, -(widthOffset or 24), 1, 0),
        BackgroundTransparency = 1,
        Text = text,
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Control,
        TextColor3 = themeColor("Text"),
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(label, "TextColor3", "Text")
    return label
end

local function initElement(el: any, win: any, tab: any, searchable: boolean?)
    el._win = win
    el._tab = tab
    el._origin = el.Container and el.Container.Parent or tab._page
    el._searchable = (searchable ~= false) and tab._isUserTab == true and el.Container ~= nil
    el._destroyed = false
    el.Destroy = function()
        if el._destroyed then
            return
        end
        el._destroyed = true
        if el.Container and el.Container.Parent then
            el.Container:Destroy()
        end
        if el.Flag and Library._elementsByFlag[el.Flag] == el then
            Library._elementsByFlag[el.Flag] = nil
        end
    end
    table.insert(win._elements, el)
    table.insert(tab._elements, el)
    if el.Flag then
        Library._elementsByFlag[el.Flag] = el
    end
    if tab._onElementAdded then
        tab:_onElementAdded(el)
    end
    if win.ActiveTab == tab then
        win:_updateTabCaption()
    end
    return el
end

--==================================================================================
-- Section / Divider / Label / Paragraph
--==================================================================================

function Elements.Section(win, tab, name: string)
    local theme = Library._theme
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    local accent = win:_new("Frame", {
        Position = UDim2.new(0, 2, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.fromOffset(5, 5),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, holder)
    win:_corner(accent, 2)
    win:_bind(accent, "BackgroundColor3", "Accent")
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(15, 0),
        Size = UDim2.new(1, -18, 1, 0),
        BackgroundTransparency = 1,
        Text = string.upper(tostring(name or "Section")),
        Font = FONT_BOLD,
        TextSize = TEXT_SIZE.Section - 1,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, holder)
    win:_bind(label, "TextColor3", "SubText")

    -- Fading hairline trailing the label: measures the text so the rule starts
    -- a fixed 12 px after the last glyph, never runs under it.
    local rule = win:_new("Frame", {
        Position = UDim2.new(0, 60, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.new(0, 0, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.1,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, holder)
    win:_bind(rule, "BackgroundColor3", "Stroke")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, rule)
    local RULE_FALLBACK = WINDOW_WIDTH - SIDEBAR_WIDTH - 20 - 16 - 14
    local function layoutRule(text: string)
        local width = 56
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, TEXT_SIZE.Section - 1, FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            width = bounds.X
        end
        -- The rule tracks the live holder width so it fits a two-column module
        -- card as cleanly as the old full-width page.
        local holderW = holder.AbsoluteSize.X
        local maxW = holderW > 32 and (holderW - 20) or RULE_FALLBACK
        local x = 15 + width + 12
        local remaining = maxW - x
        if remaining < 16 then
            rule.Visible = false
            return
        end
        rule.Visible = true
        rule.Position = UDim2.new(0, x, 0.5, 0)
        rule.Size = UDim2.new(0, remaining, 0, 1)
    end
    layoutRule(label.Text)
    win._maid:Add(holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if holder.Parent then
            layoutRule(label.Text)
        end
    end))

    table.insert(tab._decor, holder)
    local el: any = {
        Container = holder,
        Name = tostring(name or "Section"),
    }
    el.Set = function(self, newName: string)
        if self._destroyed then
            return
        end
        local text = tostring(newName or "")
        label.Text = string.upper(text)
        self.Name = text
        layoutRule(label.Text)
    end
    el.Destroy = function()
        if holder.Parent then
            holder:Destroy()
        end
    end
    return el
end

function Elements.Divider(win, tab)
    local theme = Library._theme
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 9),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    local line = win:_new("Frame", {
        Position = UDim2.new(0, 4, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.new(1, -8, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.03,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, holder)
    win:_bind(line, "BackgroundColor3", "Stroke")
    table.insert(tab._decor, holder)
    return {
        Container = holder,
        Destroy = function()
            if holder.Parent then
                holder:Destroy()
            end
        end,
    }
end

function Elements.Label(win, tab, text: string, icon: any?)
    local theme = Library._theme
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local textX = 2
    if icon ~= nil then
        local iconObj, isText, tintKey = createIcon(Library, holder, icon, 16, {
            Position = UDim2.new(0, 10, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 7,
        })
        if isText then
            win:_bind(iconObj, "TextColor3", "SubText")
        elseif tintKey then
            win:_bind(iconObj, "ImageColor3", tintKey)
        end
        textX = 24
    end

    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(textX, 0),
        Size = UDim2.new(1, -(textX + 2), 1, 0),
        BackgroundTransparency = 1,
        Text = tostring(text or ""),
        Font = FONT,
        TextSize = TEXT_SIZE.Body,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, holder)
    win:_bind(label, "TextColor3", "Text")

    local el: any = {
        Container = holder,
        Name = tostring(text or "Label"),
        Set = function(self, value: string)
            if self._destroyed then
                return
            end
            label.Text = tostring(value or "")
            self.Name = label.Text
        end,
    }
    return initElement(el, win, tab, true)
end

-- Card width (page 612 minus page padding 36) minus the card's own 24px inset.
-- Must match the live label width or wrapped paragraphs mis-size their cards.
local PARAGRAPH_TEXT_WIDTH = WINDOW_WIDTH - SIDEBAR_WIDTH - 20 - 16 - 24

local function measureWrapped(text: string, size: number, width: number): number
    if text == "" then
        return 0
    end
    local ok, bounds = pcall(function()
        return TextService:GetTextSize(text, size, FONT, Vector2.new(width, 10000))
    end)
    if ok and bounds and typeof(bounds) == "Vector2" then
        return math.max(16, math.ceil(bounds.Y))
    end
    return 32
end

function Elements.Paragraph(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Title or "")
    local content = tostring(opts.Content or "")
    local titleH = title ~= "" and 18 or 0

    local card = makeCard(win, tab, 14 + titleH + 18 + 14)
    local function liveContentWidth(): number
        local w = card.AbsoluteSize.X
        if w > 24 then
            return w - 24
        end
        return PARAGRAPH_TEXT_WIDTH
    end
    local contentH = measureWrapped(content, 12, liveContentWidth())
    card.Size = UDim2.new(1, 0, 0, 14 + titleH + ((titleH > 0 and contentH > 0) and 4 or 0) + contentH + 14)
    local y = 12
    local titleLabel = nil
    if title ~= "" then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(12, y),
            Size = UDim2.new(1, -24, 0, titleH),
            BackgroundTransparency = 1,
            Text = title,
            Font = FONT_BOLD,
            TextSize = 13,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(titleLabel, "TextColor3", "Text")
        y += titleH + 4
    end
    local contentLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, y),
        Size = UDim2.new(1, -24, 0, contentH),
        BackgroundTransparency = 1,
        Text = content,
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 7,
    }, card)
    win:_bind(contentLabel, "TextColor3", "SubText")

    local el: any = {
        Container = card,
        Name = title ~= "" and title or (content ~= "" and content:sub(1, 24) or "Paragraph"),
        Set = function(self, value: string)
            if self._destroyed then
                return
            end
            content = tostring(value or "")
            if title == "" then
                self.Name = content ~= "" and content:sub(1, 24) or "Paragraph"
            end
            local newContentH = measureWrapped(content, 12, liveContentWidth())
            contentLabel.Text = content
            contentLabel.Size = UDim2.new(1, -24, 0, newContentH)
            card.Size = UDim2.new(1, 0, 0, 14 + titleH + ((titleH > 0 and newContentH > 0) and 4 or 0) + newContentH + 14)
        end,
    }
    win._maid:Add(card:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if el._destroyed or not card.Parent then
            return
        end
        local h = measureWrapped(content, 12, liveContentWidth())
        if h ~= contentH then
            contentH = h
            contentLabel.Size = UDim2.new(1, -24, 0, h)
            card.Size = UDim2.new(1, 0, 0, 14 + titleH + ((titleH > 0 and h > 0) and 4 or 0) + h + 14)
        end
    end))
    return initElement(el, win, tab, true)
end

--==================================================================================
-- Stat
--==================================================================================

function Elements.Stat(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local card = makeCard(win, tab, 44)
    local title = tostring(opts.Name or "Stat")
    makeNameLabel(win, card, title, 140)

    local trendText = opts.Trend and tostring(opts.Trend) or ""
    local trendLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(90, 16),
        BackgroundTransparency = 1,
        Text = trendText,
        Font = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.Accent,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(130, 18),
        BackgroundTransparency = 1,
        Text = tostring(opts.Value or ""),
        Font = FONT_CODE,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "Text")

    -- Value then delta, flush right: measure both strings so the pair reads as
    -- one figure with a delta and never overlaps when the value grows.
    local function measureStatText(text: string, size: number): number
        if text == "" then
            return 0
        end
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, size, FONT_CODE, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return bounds.X
        end
        return 0
    end
    local function layoutTrend()
        local valueW = measureStatText(valueLabel.Text, 13)
        local trendW = measureStatText(trendLabel.Text, 11)
        local trendBox = trendW > 0 and math.ceil(trendW) or 0
        local gap = trendBox > 0 and 8 or 0
        trendLabel.Visible = trendBox > 0
        trendLabel.Size = UDim2.fromOffset(math.max(1, trendBox), 16)
        trendLabel.Position = UDim2.new(1, -12, 0.5, 0)
        valueLabel.Position = UDim2.new(1, -(12 + trendBox + gap), 0.5, 0)
        valueLabel.Size = UDim2.fromOffset(math.max(130, math.ceil(valueW) + 8), 18)
    end
    layoutTrend()

    local function paintTrend()
        if not trendLabel.Parent then
            return
        end
        local negative = trendText:sub(1, 1) == "-"
        trendLabel.TextColor3 = negative and themeColor("Danger") or themeColor("Accent")
    end
    paintTrend()
    win:_listen(paintTrend)

    local el: any = {
        Container = card,
        Name = title,
        Set = function(self, value: any, trend: any?)
            if self._destroyed then
                return
            end
            valueLabel.Text = tostring(value)
            if trend ~= nil then
                trendText = tostring(trend)
                trendLabel.Text = trendText
                paintTrend()
            end
            layoutTrend()
        end,
    }
    return initElement(el, win, tab, true)
end

--==================================================================================
-- ProgressBar
--==================================================================================

function Elements.ProgressBar(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Progress")
    local maxValue = tonumber(opts.MaxValue) or 100
    if maxValue <= 0 then
        maxValue = 100
    end
    local suffix = tostring(opts.Suffix or "")
    local current = math.clamp(tonumber(opts.CurrentValue) or 0, 0, maxValue)
    local flag = opts.Flag
    local percent = math.clamp(current / maxValue, 0, 1)

    local card = makeCard(win, tab, 56)
    makeNameLabel(win, card, title, 148)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -12, 0, 9),
        Size = UDim2.fromOffset(130, 18),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "SubText")

    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 37),
        Size = UDim2.new(1, -24, 0, 6),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, 3)
    win:_bind(track, "BackgroundColor3", "Interactive")

    local fill = win:_new("Frame", {
        Size = UDim2.new(percent, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(fill, 3)
    win:_bind(fill, "BackgroundColor3", "Accent")

    local function paintLabel()
        valueLabel.Text = (`{formatNumber(current)} / {formatNumber(maxValue)}{suffix}`)
    end
    paintLabel()
    if flag then
        Library.Flags[flag] = current
    end

    local function setValue(value: any, silent: boolean)
        local numeric = tonumber(value)
        if numeric == nil then
            return
        end
        current = math.clamp(numeric, 0, maxValue)
        percent = math.clamp(current / maxValue, 0, 1)
        local targetSize = UDim2.new(percent, 0, 1, 0)
        if silent then
            fill.Size = targetSize
        else
            local tween = TweenService:Create(
                fill,
                TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                { Size = targetSize }
            )
            tween:Play()
        end
        paintLabel()
        if flag then
            Library.Flags[flag] = current
        end
        if not silent then
            win:_notifyChanged()
            if type(opts.Callback) == "function" then
                safeCall(opts.Callback, current)
            end
        end
    end

    local el: any = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        Set = function(self, value: any)
            if self._destroyed then
                return
            end
            setValue(value, false)
        end,
        _silentSet = function(value: any)
            setValue(value, true)
        end,
    }
    return initElement(el, win, tab, true)
end

--==================================================================================
-- Console
--==================================================================================

function Elements.Console(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Console")
    local maxLines = math.max(1, math.floor(tonumber(opts.MaxLines) or 100))

    local card = makeCard(win, tab, 178)
    makeNameLabel(win, card, title, 80, 38)

    local clearBtn = win:_new("TextButton", {
        Position = UDim2.new(1, -58, 0, 10),
        Size = UDim2.fromOffset(46, 24),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Text = "",
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Caption,
        TextColor3 = theme.Text,
        AutoButtonColor = false,
        ZIndex = 7,
    }, card)
    win:_corner(clearBtn, R_CHIP)
    win:_stroke(clearBtn, 1)
    local clearHovered = false
    local clearPressed = false
    win:_bind(clearBtn, "BackgroundColor3", "Elevated")
    local clearLabel = win:_new("TextLabel", {
        Position = UDim2.fromScale(0, 0),
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "Clear",
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Caption,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, clearBtn)
    win:_bind(clearLabel, "TextColor3", "Text")
    local function paintClear()
        if not clearBtn.Parent then
            return
        end
        local t = Library._theme
        local fill = clearPressed and t.Interactive:Lerp(t.Shadow, 0.12) or (clearHovered and t.Interactive or t.Elevated)
        clearBtn.BackgroundColor3 = fill
        clearBtn.TextColor3 = t.Text
        clearLabel.TextColor3 = t.Text
    end
    win:_listen(paintClear)
    paintClear()
    win._maid:Add(clearBtn.MouseEnter:Connect(function()
        clearHovered = true
        paintClear()
    end))
    win._maid:Add(clearBtn.MouseLeave:Connect(function()
        clearHovered = false
        clearPressed = false
        paintClear()
    end))
    win._maid:Add(clearBtn.MouseButton1Down:Connect(function()
        clearPressed = true
        paintClear()
    end))
    win._maid:Add(clearBtn.MouseButton1Up:Connect(function()
        clearPressed = false
        paintClear()
    end))

    local logFrame = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(12, 34),
        Size = UDim2.new(1, -24, 0, 130),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.Interactive,
        ClipsDescendants = true,
        ZIndex = 7,
    }, card)
    win:_corner(logFrame, 6)
    win:_bind(logFrame, "BackgroundColor3", "Input")
    win:_bind(logFrame, "ScrollBarImageColor3", "Interactive")
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 2),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, logFrame)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 6),
        PaddingBottom = UDim.new(0, 6),
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
    }, logFrame)

    local lines = {}
    local lineOrder = 0
    local VALID_COLOR_KEYS = { SubText = true, Text = true, Accent = true, Danger = true }

    local function scrollToBottom()
        task.defer(function()
            if not logFrame.Parent then
                return
            end
            pcall(function()
                local canvasY = logFrame.AbsoluteCanvasSize.Y
                local windowY = logFrame.AbsoluteWindowSize.Y
                logFrame.CanvasPosition = Vector2.new(0, math.max(0, canvasY - windowY))
            end)
        end)
    end

    local function logLine(text: string, colorKey: string?)
        if not logFrame.Parent then
            return
        end
        local key = type(colorKey) == "string" and VALID_COLOR_KEYS[colorKey] and colorKey or "SubText"
        local stamp = os.date("%H:%M:%S")
        local full = `[{stamp}] {text}`
        lineOrder += 1
        local label = win:_new("TextLabel", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Text = full,
            Font = FONT_CODE,
            TextSize = 11,
            TextColor3 = theme[key],
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            LayoutOrder = lineOrder,
            ZIndex = 8,
        }, logFrame)
        win:_bind(label, "TextColor3", key)
        table.insert(lines, label)
        while #lines > maxLines do
            local oldest = table.remove(lines, 1)
            if oldest and oldest.Parent then
                oldest:Destroy()
            end
        end
        scrollToBottom()
    end

    local function clearLines()
        for _, label in ipairs(lines) do
            if label.Parent then
                label:Destroy()
            end
        end
        table.clear(lines)
        if logFrame.Parent then
            logFrame.CanvasPosition = Vector2.new(0, 0)
        end
    end

    win._maid:Add(clearBtn.MouseButton1Click:Connect(clearLines))

    local el: any = {
        Container = card,
        Name = title,
        Log = function(self, text: any, colorKey: string?)
            if self._destroyed then
                return
            end
            local raw = tostring(text or "")
            for piece in (raw .. "\n"):gmatch("(.-)\n") do
                if piece ~= "" then
                    logLine(piece, colorKey)
                end
            end
        end,
        Clear = function(self)
            if self._destroyed then
                return
            end
            clearLines()
        end,
    }
    return initElement(el, win, tab, true)
end

--==================================================================================
-- Button
--==================================================================================

function Elements.Button(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Button")
    local styleIn = type(opts.Style) == "string" and opts.Style:lower() or "default"
    local style = (styleIn == "primary" and "Primary") or (styleIn == "danger" and "Danger") or "Default"
    local disabled = opts.Disabled == true

    local btn = win:_new("TextButton", {
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    win:_corner(btn, R_CARD)
    local stroke = win:_stroke(btn, 1)

    -- Flat centered button: accent primary, elevated default, danger wash.
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 1, 0),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, btn)

    local scale = win:_new("UIScale", { Scale = 1 }, btn)

    local el: any = {
        Container = btn,
        Name = title,
        Callback = opts.Callback,
        Set = function() end,
    }
    initElement(el, win, tab, true)

    local hovered = false
    local pressed = false

    local function blend(a: Color3, b: Color3, t: number): Color3
        return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
    end

    local function paint()
        if el._destroyed then
            return
        end
        local current = Library._theme
        local fill, textColor
        if style == "Primary" then
            textColor = current.OnAccent
            fill = current.Accent
            if hovered then
                fill = blend(fill, current.Text, 0.1)
            end
            if pressed then
                fill = blend(fill, current.Shadow, 0.18)
            end
        elseif style == "Danger" then
            textColor = current.Danger
            fill = current.Elevated
            if hovered then
                fill = blend(fill, current.Danger, 0.16)
            end
            if pressed then
                fill = blend(fill, current.Danger, 0.28)
            end
        else
            textColor = current.Text
            fill = current.Elevated
            if hovered then
                fill = current.Interactive
            end
            if pressed then
                fill = blend(current.Interactive, current.Shadow, 0.25)
            end
        end
        if disabled then
            textColor = current.SubText
        end
        btn.BackgroundColor3 = fill
        btn.BackgroundTransparency = disabled and OPACITY.Disabled or 0
        label.TextColor3 = textColor
        label.TextTransparency = disabled and OPACITY.Disabled or 0
        stroke.Color = style == "Danger" and current.Danger or current.Stroke
        stroke.Transparency = style == "Primary" and 1
            or (hovered and math.max(0, current.StrokeTransparency - 0.08) or current.StrokeTransparency)
    end
    win:_listen(paint)
    paint()

    local function tweenScale(target: number, duration: number)
        local tween = TweenService:Create(
            scale,
            TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
            { Scale = target }
        )
        win._maid:Add(tween)
        tween:Play()
    end

    win._maid:Add(btn.MouseEnter:Connect(function()
        if disabled then
            return
        end
        hovered = true
        paint()
    end))
    win._maid:Add(btn.MouseLeave:Connect(function()
        hovered = false
        pressed = false
        tweenScale(1, MOTION.Release)
        paint()
    end))
    win._maid:Add(btn.MouseButton1Down:Connect(function()
        if disabled then
            return
        end
        pressed = true
        tweenScale(PRESS_SCALE, MOTION.Press)
        paint()
    end))
    win._maid:Add(btn.MouseButton1Up:Connect(function()
        pressed = false
        tweenScale(1, MOTION.Release)
        paint()
    end))
    win._maid:Add(btn.MouseButton1Click:Connect(function()
        if el._destroyed or disabled then
            return
        end
        win:_notifyChanged()
        safeCall(opts.Callback)
    end))
    return el
end

function Elements.Toggle(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Toggle")
    local flag = opts.Flag
    local value = opts.CurrentValue == true

    local card, cardPlate = makeCard(win, tab, 44)
    makeNameLabel(win, card, title, 76)

    -- Oasis pill switch: 34x18 track, 12px knob, 3px inset.
    local track = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0.5, 0),
        Size = UDim2.fromOffset(34, 18),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, R_PANEL)
    local trackStroke = win:_stroke(track, 1)

    local knob = win:_new("Frame", {
        Position = UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = theme.Knob,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(knob, R_PANEL)
    win:_bind(knob, "BackgroundColor3", "Knob")

    local hit = win:_new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local hovered = false
    local pressed = false

    local function paintHover()
        if not card.Parent then
            return
        end
        local t = Library._theme
        if pressed then
            local base = t.Elevated
            local fill = Color3.new(
                base.R + (t.Interactive.R - base.R) * 0.5,
                base.G + (t.Interactive.G - base.G) * 0.5,
                base.B + (t.Interactive.B - base.B) * 0.5
            )
            card.BackgroundColor3 = fill
            if cardPlate then
                cardPlate.ImageColor3 = fill
            end
            return
        end
        tintCard(card, cardPlate, hovered and "Interactive" or "Elevated")
    end

    local function paint(animated: boolean)
        local t = Library._theme
        -- On light surfaces a white knob needs a deeper off-track to stay legible.
        local bgLum = t.Background.R * 0.299 + t.Background.G * 0.587 + t.Background.B * 0.114
        local offTrack = bgLum > 0.6 and t.Elevated:Lerp(t.SubText, 0.55) or t.Elevated
        local trackColor = value and t.Accent or offTrack
        local targetPos = UDim2.fromOffset(value and 19 or 3, 3)
        local targetStroke = value and 1 or t.StrokeTransparency
        if animated then
            TweenService:Create(
                track,
                TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                { BackgroundColor3 = trackColor }
            ):Play()
            TweenService:Create(
                trackStroke,
                TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                { Transparency = targetStroke }
            ):Play()
            TweenService:Create(
                knob,
                TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                { Position = targetPos }
            ):Play()
        else
            track.BackgroundColor3 = trackColor
            trackStroke.Transparency = targetStroke
            knob.Position = targetPos
        end
    end

    paint(false)
    paintHover()
    win:_listen(function()
        paint(false)
        paintHover()
    end)

    if flag then
        Library.Flags[flag] = value
    end

    local function setValue(raw: any, silent: boolean)
        local newValue = raw == true
        local changed = newValue ~= value
        value = newValue
        paint(not silent)
        if flag then
            Library.Flags[flag] = value
        end
        if not silent and changed then
            win:_notifyChanged()
            if type(opts.Callback) == "function" then
                safeCall(opts.Callback, value)
            end
        end
    end

    local el: any = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false)
        end,
        Get = function()
            return value
        end,
        _silentSet = function(raw: any)
            setValue(raw, true)
        end,
    }
    initElement(el, win, tab, true)

    win._maid:Add(hit.MouseEnter:Connect(function()
        hovered = true
        paintHover()
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        pressed = false
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Down:Connect(function()
        pressed = true
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Up:Connect(function()
        pressed = false
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Click:Connect(function()
        if el._destroyed then
            return
        end
        setValue(not value, false)
    end))
    return el
end

--==================================================================================
-- Slider
--==================================================================================

function Elements.Slider(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Slider")
    local range = type(opts.Range) == "table" and opts.Range or { 0, 100 }
    local minValue = tonumber(range[1]) or 0
    local maxValue = tonumber(range[2]) or 100
    if maxValue <= minValue then
        maxValue = minValue + 1
    end
    local increment = tonumber(opts.Increment) or 1
    if increment <= 0 then
        increment = 1
    end
    local suffix = tostring(opts.Suffix or "")
    local flag = opts.Flag

    local function clampToStep(raw: any): number
        local numeric = math.clamp(tonumber(raw) or minValue, minValue, maxValue)
        local steps = math.floor((numeric - minValue) / increment + 0.5)
        local snapped = minValue + steps * increment
        if snapped > maxValue + 1e-9 then
            snapped = maxValue
        end
        snapped = math.floor(snapped * 1e9 + 0.5) / 1e9
        return math.clamp(snapped, minValue, maxValue)
    end

    local current = clampToStep(tonumber(opts.CurrentValue) or minValue)

    local card, cardPlate = makeCard(win, tab, 56)
    makeNameLabel(win, card, title, 112)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -SPACE_3, 0, SPACE_2),
        Size = UDim2.fromOffset(90, 18),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "SubText")

    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(SPACE_3, 39),
        Size = UDim2.new(1, -24, 0, 4),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, 2)
    win:_bind(track, "BackgroundColor3", "Interactive")

    local fill = win:_new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(fill, 2)
    win:_bind(fill, "BackgroundColor3", "Accent")

    -- Round white thumb with an accent ring; no bevel plates.
    local handle = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0, 41),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = theme.Knob,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, card)
    win:_corner(handle, R_PANEL)
    win:_bind(handle, "BackgroundColor3", "Knob")
    local handleRing = win:_new("UIStroke", {
        Thickness = 2,
        Color = theme.Accent,
        Transparency = 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, handle)

    local hit = win:_new("TextButton", {
        Position = UDim2.fromOffset(SPACE_3, 28),
        Size = UDim2.new(1, -24, 0, 26),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local hovered = false
    local dragging = false
    local function paintHover()
        if not card.Parent then
            return
        end
        tintCard(card, cardPlate, hovered and "Interactive" or "Elevated")
    end

    local function paint(animate: boolean)
        local t = Library._theme
        local percent = (current - minValue) / (maxValue - minValue)
        local targetSize = UDim2.new(percent, 0, 1, 0)
        local targetPos = UDim2.new(percent, 0, 0, 41)
        if animate then
            TweenService:Create(
                fill,
                TweenInfo.new(0.12, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                { Size = targetSize }
            ):Play()
            TweenService:Create(
                handle,
                TweenInfo.new(0.12, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                { Position = targetPos }
            ):Play()
        else
            fill.Size = targetSize
            handle.Position = targetPos
        end
        local active = hovered or dragging
        handle.Size = active and UDim2.fromOffset(14, 14) or UDim2.fromOffset(12, 12)
        handleRing.Transparency = active and 0 or 0.25
        valueLabel.Text = `{formatNumber(current)}{suffix}`
    end

    paint(false)
    paintHover()
    win:_listen(function()
        paint(false)
        paintHover()
    end)

    if flag then
        Library.Flags[flag] = current
    end

    local function setValue(raw: any, silent: boolean)
        local snapped = clampToStep(raw)
        local changed = snapped ~= current
        current = snapped
        -- During a drag the handle must track the pointer on the same frame; a
        -- 0.12s tween per mouse move stacks and leaves the thumb trailing behind.
        paint(not silent and not dragging)
        if flag then
            Library.Flags[flag] = current
        end
        if not silent and changed then
            win:_notifyChanged()
            if type(opts.Callback) == "function" then
                safeCall(opts.Callback, current)
            end
        end
    end

    local el: any = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false)
        end,
        Get = function()
            return current
        end,
        _silentSet = function(raw: any)
            setValue(raw, true)
        end,
    }
    initElement(el, win, tab, true)

    local function updateFromInput(input: InputObject)
        local abs = hit.AbsolutePosition
        local width = hit.AbsoluteSize.X
        if width <= 0 then
            return
        end
        local percent = math.clamp((input.Position.X - abs.X) / width, 0, 1)
        setValue(clampToStep(minValue + (maxValue - minValue) * percent), false)
    end

    win._maid:Add(hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            paint(false)
            updateFromInput(input)
        end
    end))
    win._maid:Add(UserInputService.InputChanged:Connect(function(input)
        if not dragging or el._destroyed then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            updateFromInput(input)
        end
    end))
    win._maid:Add(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if dragging then
                dragging = false
                paint(false)
            end
        end
    end))
    win._maid:Add(hit.MouseEnter:Connect(function()
        hovered = true
        paintHover()
        paint(false)
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
        paint(false)
    end))

    return el
end

--==================================================================================
-- Input
--==================================================================================

local function sanitizeNumericText(text: string): string
    local out = {}
    local hasDot = false
    local hasMinus = false
    for i = 1, #text do
        local ch = text:sub(i, i)
        if ch:match("%d") then
            out[#out + 1] = ch
        elseif ch == "." and not hasDot then
            hasDot = true
            out[#out + 1] = ch
        elseif ch == "-" and not hasMinus and #out == 0 then
            hasMinus = true
            out[#out + 1] = ch
        end
    end
    return table.concat(out)
end

function Elements.Input(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Input")
    local flag = opts.Flag
    local numbersOnly = opts.NumbersOnly == true
    local clearAfter = opts.RemoveTextAfterFocusLost == true
    local current = tostring(opts.CurrentValue or "")

    -- Two-row tile: label on top, full-width field beneath. A side-by-side
    -- field would collide with the label inside a narrow column card.
    local card = makeCard(win, tab, 72)
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SPACE_3, 8),
        Size = UDim2.new(1, -24, 0, 18),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Control,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(titleLabel, "TextColor3", "Text")

    local box = win:_new("TextBox", {
        Position = UDim2.fromOffset(SPACE_3, 32),
        Size = UDim2.new(1, -24, 0, 30),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        Text = current,
        PlaceholderText = tostring(opts.PlaceholderText or ""),
        PlaceholderColor3 = theme.SubText,
        TextColor3 = theme.Text,
        Font = FONT,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        ZIndex = 8,
    }, card)
    if numbersOnly then
        box.Font = FONT_CODE
    end
    win:_corner(box, R_CHIP)
    local boxStroke = win:_stroke(box, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 8),
    }, box)
    win:_bind(box, "BackgroundColor3", "Input")
    win:_bind(box, "TextColor3", "Text")
    win:_bind(box, "PlaceholderColor3", "SubText")

    local focused = false
    local function paintStroke()
        if not box.Parent then
            return
        end
        local t = Library._theme
        box.BackgroundColor3 = focused and t.Input:Lerp(t.Elevated, 0.5) or t.Input
        boxStroke.Color = focused and t.Accent or t.Stroke
        boxStroke.Transparency = focused and 0.15 or t.StrokeTransparency
    end
    win:_listen(paintStroke)
    paintStroke()
    win._maid:Add(box.Focused:Connect(function()
        focused = true
        paintStroke()
    end))
    win._maid:Add(box.FocusLost:Connect(function()
        focused = false
        paintStroke()
    end))

    if flag then
        Library.Flags[flag] = current
    end

    local function setValue(raw: any, silent: boolean, clearVisual: boolean)
        local value = tostring(raw or "")
        if numbersOnly then
            value = sanitizeNumericText(value)
        end
        local changed = value ~= current
        current = value
        if flag then
            Library.Flags[flag] = current
        end
        if silent then
            box.Text = current
        else
            if clearAfter and clearVisual then
                box.Text = ""
            else
                box.Text = current
            end
            if changed then
                win:_notifyChanged()
                if type(opts.Callback) == "function" then
                    safeCall(opts.Callback, current)
                end
            end
        end
    end

    win._maid:Add(box.FocusLost:Connect(function()
        setValue(box.Text, false, true)
    end))

    local el: any = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _textBox = box,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false, false)
        end,
        Get = function()
            return current
        end,
        _silentSet = function(raw: any)
            setValue(raw, true, false)
        end,
    }
    return initElement(el, win, tab, true)
end

--==================================================================================
-- Keybind
--==================================================================================

local function formatKeyName(name: string?): string
    if name == nil or name == "" or name == "None" then
        return "None"
    end
    local text = tostring(name):gsub("^%l", string.upper)
    text = text:gsub("(%l)(%u)", "%1 %2")
    text = text:gsub("MouseButton(%d)", "Mouse %1")
    return text
end

local function keyFromInput(input: InputObject): string?
    if input.KeyCode ~= Enum.KeyCode.Unknown then
        return input.KeyCode.Name
    end
    local ut = input.UserInputType
    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.MouseButton2 or ut == Enum.UserInputType.MouseButton3 then
        return ut.Name
    end
    return nil
end

-- Accepts a KeyCode EnumItem, a valid KeyCode name, or a mouse button name.
-- Anything else collapses to "None" so Set/config restores never poison state.
local function normalizeKeyName(raw: any): string
    if typeof(raw) == "EnumItem" then
        if raw.EnumType == Enum.KeyCode then
            return raw.Name
        end
        return "None"
    end
    if type(raw) == "number" then
        raw = tostring(raw)
    end
    if type(raw) ~= "string" or raw == "" then
        return "None"
    end
    if raw == "None" then
        return "None"
    end
    if raw == "MouseButton1" or raw == "MouseButton2" or raw == "MouseButton3" then
        return raw
    end
    local ok, item = pcall(function()
        return Enum.KeyCode[raw]
    end)
    if ok and item ~= nil then
        return raw
    end
    return "None"
end

function Elements.Keybind(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Keybind")
    local flag = opts.Flag
    local hold = opts.HoldToInteract == true
    local keyName: string
    if opts.CurrentKeybind == nil or opts.CurrentKeybind == "" then
        keyName = "K"
    else
        keyName = normalizeKeyName(opts.CurrentKeybind)
    end
    local capturing = false

    local card = makeCard(win, tab, 44)
    makeNameLabel(win, card, title, 104)

    -- Flat keycap: sized to its glyphs with a 44px floor, no bevel plate.
    local keyBtn = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0.5, 0),
        Size = UDim2.fromOffset(44, 24),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Text = formatKeyName(keyName),
        Font = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.Text,
        AutoButtonColor = false,
        ZIndex = 7,
    }, card)
    win:_corner(keyBtn, R_CHIP)
    local keyStroke = win:_stroke(keyBtn, 1)

    local function layoutChip()
        local text = keyBtn.Text
        local width = 0
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, 12, FONT_MED, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            width = bounds.X
        end
        local chipW = math.max(44, math.ceil(width) + 24)
        keyBtn.Size = UDim2.fromOffset(chipW, 24)
    end
    layoutChip()

    if flag then
        Library.Flags[flag] = keyName
    end

    local el: any = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
    }
    initElement(el, win, tab, true)

    local buttonHovered = false

    local function paintChip()
        if not keyBtn.Parent then
            return
        end
        local t = Library._theme
        if capturing then
            keyBtn.BackgroundColor3 = t.Accent
            keyBtn.TextColor3 = t.OnAccent
            keyStroke.Color = t.Accent
            keyStroke.Transparency = 1
        else
            keyBtn.BackgroundColor3 = buttonHovered and t.Interactive or t.Elevated
            keyBtn.TextColor3 = t.Text
            keyStroke.Color = t.Stroke
            keyStroke.Transparency = buttonHovered and math.max(0, t.StrokeTransparency - 0.1) or t.StrokeTransparency
        end
    end
    win:_listen(paintChip)
    paintChip()

    local function startCapturing()
        if el._destroyed then
            return
        end
        local previous = win._capturingKeybind
        if previous and previous ~= el and type(previous._stopCapture) == "function" then
            previous:_stopCapture()
        end
        capturing = true
        win._capturingKeybind = el
        keyBtn.Text = "Press a key"
        layoutChip()
        paintChip()
    end

    local function stopCapturing()
        capturing = false
        if win._capturingKeybind == el then
            win._capturingKeybind = nil
        end
        if el._destroyed then
            return
        end
        keyBtn.Text = formatKeyName(keyName)
        layoutChip()
        paintChip()
    end

    local function setValue(raw: any, silent: boolean)
        local normalized = normalizeKeyName(raw)
        local previous = keyName
        capturing = false
        if win._capturingKeybind == el then
            win._capturingKeybind = nil
        end
        keyName = normalized
        keyBtn.Text = formatKeyName(keyName)
        layoutChip()
        paintChip()
        if flag then
            Library.Flags[flag] = keyName
        end
        if not silent then
            win:_notifyChanged()
            if previous ~= normalized and type(opts.OnKeyChanged) == "function" then
                safeCall(opts.OnKeyChanged, keyName)
            end
        end
    end

    el.Set = function(self, raw: any)
        if self._destroyed then
            return
        end
        setValue(raw, false)
    end
    el.Get = function()
        return keyName
    end
    el._silentSet = function(raw: any)
        setValue(raw, true)
    end
    el._startCapture = function()
        startCapturing()
    end
    el._stopCapture = function()
        stopCapturing()
    end
    el._chip = keyBtn
    local baseDestroy = el.Destroy
    el.Destroy = function(self)
        if win._capturingKeybind == self then
            capturing = false
            win._capturingKeybind = nil
        end
        if win._keybindHovered == self then
            win._keybindHovered = nil
        end
        baseDestroy(self)
    end

    win._maid:Add(keyBtn.MouseEnter:Connect(function()
        buttonHovered = true
        win._keybindHovered = el
        paintChip()
    end))
    win._maid:Add(keyBtn.MouseLeave:Connect(function()
        buttonHovered = false
        if win._keybindHovered == el then
            win._keybindHovered = nil
        end
        paintChip()
    end))
    win._maid:Add(keyBtn.MouseButton1Click:Connect(function()
        if el._destroyed then
            return
        end
        if capturing then
            stopCapturing()
        else
            startCapturing()
        end
    end))
    win._maid:Add(keyBtn.MouseButton2Click:Connect(function()
        if el._destroyed then
            return
        end
        setValue("None", false)
    end))

    win._maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if el._destroyed then
            return
        end
        if capturing then
            if win._capturingKeybind ~= el then
                capturing = false
                return
            end
            -- A mouse press while the cursor sits on a keybind chip belongs to that
            -- chip (toggle capture / clear); never record it as the captured key.
            local ut = input.UserInputType
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.MouseButton2 or ut == Enum.UserInputType.MouseButton3 then
                local hoveredChip = win._keybindHovered
                if hoveredChip ~= nil and not hoveredChip._destroyed and hoveredChip._chip then
                    local chip = hoveredChip._chip
                    local abs = chip.AbsolutePosition
                    local size = chip.AbsoluteSize
                    local pt = input.Position
                    if chip.Parent and pt.X >= abs.X and pt.X <= abs.X + size.X and pt.Y >= abs.Y and pt.Y <= abs.Y + size.Y then
                        return
                    end
                end
                win._keybindHovered = nil
            end
            local pressed = keyFromInput(input)
            if input.KeyCode == Enum.KeyCode.Escape then
                stopCapturing()
                return
            end
            if pressed then
                keyName = pressed
                if flag then
                    Library.Flags[flag] = keyName
                end
                win:_notifyChanged()
                stopCapturing()
                if type(opts.OnKeyChanged) == "function" then
                    safeCall(opts.OnKeyChanged, keyName)
                end
            end
            return
        end
        if win._capturingKeybind ~= nil then
            return
        end
        if processed or buttonHovered then
            return
        end
        if keyName == "None" or keyName == "" then
            return
        end
        local pressed = keyFromInput(input)
        if pressed ~= keyName then
            return
        end
        if type(opts.Callback) == "function" then
            safeCall(opts.Callback, true)
        end
    end))

    win._maid:Add(UserInputService.InputEnded:Connect(function(input)
        if el._destroyed or not hold or capturing or win._capturingKeybind ~= nil then
            return
        end
        if keyName == "None" or keyName == "" then
            return
        end
        local pressed = keyFromInput(input)
        if pressed == keyName and type(opts.Callback) == "function" then
            safeCall(opts.Callback, false)
        end
    end))

    return el
end

--==================================================================================
-- Dropdown
--==================================================================================

function Elements.Dropdown(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Dropdown")
    local flag = opts.Flag
    local multiple = opts.MultipleOptions == true

    local optionsList: { string } = {}
    if type(opts.Options) == "table" then
        for _, item in ipairs(opts.Options) do
            optionsList[#optionsList + 1] = tostring(item)
        end
    end

    local headerH = 44
    local rowH = 30
    local listPad = SPACE_1
    local listHeight = #optionsList > 0 and (#optionsList * rowH + listPad * 2) or 0

    local singleValue: string? = nil
    local selectedMap: { [string]: boolean } = {}

    if multiple then
        if type(opts.CurrentOption) == "table" then
            for _, item in ipairs(opts.CurrentOption) do
                local key = tostring(item)
                for _, option in ipairs(optionsList) do
                    if option == key then
                        selectedMap[option] = true
                    end
                end
            end
        elseif type(opts.CurrentOption) == "string" then
            for _, option in ipairs(optionsList) do
                if option == opts.CurrentOption then
                    selectedMap[option] = true
                end
            end
        end
    else
        for _, option in ipairs(optionsList) do
            if option == opts.CurrentOption then
                singleValue = option
                break
            end
        end
        if singleValue == nil and #optionsList > 0 then
            singleValue = optionsList[1]
        end
    end

    local card, cardPlate = makeCard(win, tab, headerH)
    makeNameLabel(win, card, title, 120, headerH)

    local selectedLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -34, 0, headerH / 2),
        Size = UDim2.fromOffset(116, 18),
        BackgroundTransparency = 1,
        Text = "None",
        Font = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)

    local chevron, chevronIsText, chevronTintKey = createIcon(win, card, "chevron-down", 12, {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0, headerH / 2),
        ZIndex = 7,
    })
    local chevronTintable = chevronIsText or chevronTintKey ~= nil
    local function paintChevron(expandedNow: boolean, t: any)
        local image = Library:_asset(expandedNow and "chevron-up" or "chevron-down")
        if not chevronIsText and image then
            chevron.Image = image
        end
        if not chevronTintable then
            return
        end
        local tint = expandedNow and t.Accent or t.SubText
        if chevronIsText then
            chevron.TextColor3 = tint
        else
            chevron.ImageColor3 = tint
        end
    end

    -- Floating list: one step lifted off the card, hairline edge.
    local optionsFrame = win:_new("Frame", {
        Position = UDim2.fromOffset(SPACE_2, headerH),
        Size = UDim2.new(1, -16, 0, listHeight),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ClipsDescendants = true,
        ZIndex = 8,
    }, card)
    win:_corner(optionsFrame, R_CARD)
    win:_stroke(optionsFrame, 1)
    win:_bind(optionsFrame, "BackgroundColor3", "Elevated")

    local headerHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, headerH),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local expanded = false
    local headerHovered = false
    local hoveredRow: number? = nil
    local rows = {}
    local rowConns: { any } = {}
    local onRowClick: ((any) -> ())? = nil
    local el: any

    local function getSelectedArray(): { string }
        local out = {}
        for _, option in ipairs(optionsList) do
            if selectedMap[option] then
                out[#out + 1] = option
            end
        end
        return out
    end

    local function getFlagValue(): any
        if multiple then
            return getSelectedArray()
        end
        return singleValue or "None"
    end

    local function displayText(): string
        if multiple then
            local arr = getSelectedArray()
            if #arr == 0 then
                return "None"
            end
            return table.concat(arr, ", ")
        end
        return singleValue or "None"
    end

    local function paint()
        if el and el._destroyed then
            return
        end
        local t = Library._theme
        local fill = (headerHovered or expanded) and t.Elevated or t.Surface
        card.BackgroundColor3 = fill
        if cardPlate then
            cardPlate.ImageColor3 = fill
        end
        selectedLabel.Text = displayText()
        local hasSelection = multiple and (#getSelectedArray() > 0) or (not multiple and singleValue ~= nil)
        selectedLabel.TextColor3 = hasSelection and t.Text or t.SubText
        paintChevron(expanded, t)
        for index, row in ipairs(rows) do
            local isSelected
            if multiple then
                isSelected = selectedMap[row.option] == true
            else
                isSelected = singleValue == row.option
            end
            row.button.BackgroundColor3 = t.Interactive
            row.button.BackgroundTransparency = (hoveredRow == index) and 0.45 or 1
            row.button.TextColor3 = isSelected and t.Accent or t.SubText
            row.tick.Visible = isSelected == true
        end
    end

    -- Rows are rebuilt whenever SetOptions swaps the list (config profiles,
    -- theme presets), so their connections live locally and die with the button.
    local function rebuildRows()
        for i = #rowConns, 1, -1 do
            rowConns[i]:Disconnect()
            rowConns[i] = nil
        end
        for i = #rows, 1, -1 do
            if rows[i].button and rows[i].button.Parent then
                rows[i].button:Destroy()
            end
            rows[i] = nil
        end
        hoveredRow = nil
        for index, option in ipairs(optionsList) do
            local rowBtn = win:_new("TextButton", {
                Position = UDim2.fromOffset(0, listPad + (index - 1) * rowH),
                Size = UDim2.new(1, 0, 0, rowH),
                BackgroundColor3 = theme.Interactive,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = option,
                Font = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.SubText,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                AutoButtonColor = false,
                ZIndex = 9,
            }, optionsFrame)
            win:_new("UIPadding", {
                PaddingLeft = UDim.new(0, SPACE_4),
                PaddingRight = UDim.new(0, 26),
            }, rowBtn)
            local tick = win:_new("Frame", {
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -13, 0.5, 0),
                Size = UDim2.fromOffset(6, 6),
                BackgroundColor3 = theme.Accent,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 10,
            }, rowBtn)
            win:_corner(tick, R_PANEL)
            win:_bind(tick, "BackgroundColor3", "Accent")
            local row = { button = rowBtn, tick = tick, option = option }
            rows[index] = row
            rowConns[#rowConns + 1] = rowBtn.MouseEnter:Connect(function()
                hoveredRow = index
                paint()
            end)
            rowConns[#rowConns + 1] = rowBtn.MouseLeave:Connect(function()
                if hoveredRow == index then
                    hoveredRow = nil
                    paint()
                end
            end)
            rowConns[#rowConns + 1] = rowBtn.MouseButton1Click:Connect(function()
                if (el and el._destroyed) or not onRowClick then
                    return
                end
                onRowClick(row, index)
            end)
        end
    end

    local function fireChange()
        local value = getFlagValue()
        if flag then
            Library.Flags[flag] = value
        end
        win:_notifyChanged()
        if type(opts.Callback) == "function" then
            safeCall(opts.Callback, value)
        end
    end

    local setExpanded: (boolean) -> ()

    onRowClick = function(row)
        if el._destroyed then
            return
        end
        if multiple then
            selectedMap[row.option] = (not selectedMap[row.option]) or nil
            paint()
            fireChange()
        else
            singleValue = row.option
            setExpanded(false)
            paint()
            fireChange()
        end
    end

    setExpanded = function(nextExpanded: boolean)
        if el and el._destroyed then
            return
        end
        if nextExpanded and #optionsList == 0 then
            nextExpanded = false
        end
        if nextExpanded then
            local prev = win._openDropdown
            if prev and prev ~= el then
                win._openDropdown = nil
                if type(prev._collapse) == "function" then
                    prev._collapse()
                end
            end
        end
        expanded = nextExpanded
        optionsFrame.Visible = expanded
        card.Size = UDim2.new(1, 0, 0, headerH + (expanded and listHeight or 0))
        if expanded then
            win._openDropdown = el
        elseif win._openDropdown == el then
            win._openDropdown = nil
        end
        paint()
    end

    rebuildRows()

    win._maid:Add(headerHit.MouseEnter:Connect(function()
        headerHovered = true
        paint()
    end))
    win._maid:Add(headerHit.MouseLeave:Connect(function()
        headerHovered = false
        paint()
    end))
    win._maid:Add(headerHit.MouseButton1Click:Connect(function()
        if el._destroyed then
            return
        end
        setExpanded(not expanded)
    end))

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
    }
    initElement(el, win, tab, true)
    el._collapse = function()
        setExpanded(false)
    end
    el._expand = function()
        setExpanded(true)
    end

    local baseDestroy = el.Destroy
    el.Destroy = function(self)
        if win._openDropdown == self then
            win._openDropdown = nil
        end
        baseDestroy(self)
    end

    local function setValue(raw: any, silent: boolean)
        if multiple then
            local newMap: { [string]: boolean } = {}
            if type(raw) == "table" then
                for _, item in ipairs(raw) do
                    newMap[tostring(item)] = true
                end
            elseif type(raw) == "string" then
                newMap[raw] = true
            end
            local changed = false
            for _, option in ipairs(optionsList) do
                local before = selectedMap[option] == true
                local after = newMap[option] == true
                if before ~= after then
                    changed = true
                end
                selectedMap[option] = after or nil
            end
            paint()
            local arr = getSelectedArray()
            if flag then
                Library.Flags[flag] = arr
            end
            if not silent and changed then
                win:_notifyChanged()
                if type(opts.Callback) == "function" then
                    safeCall(opts.Callback, arr)
                end
            end
        else
            local candidate: string? = nil
            if type(raw) == "string" then
                candidate = raw
            elseif type(raw) == "number" then
                candidate = tostring(raw)
            end
            local value: string? = nil
            for _, option in ipairs(optionsList) do
                if option == candidate then
                    value = option
                    break
                end
            end
            if value == nil then
                value = singleValue or optionsList[1]
            end
            local changed = value ~= singleValue
            singleValue = value
            paint()
            if flag then
                Library.Flags[flag] = singleValue or "None"
            end
            if not silent and changed then
                win:_notifyChanged()
                if type(opts.Callback) == "function" then
                    safeCall(opts.Callback, singleValue)
                end
            end
        end
    end

    el.Set = function(self, raw: any)
        if self._destroyed then
            return
        end
        setValue(raw, false)
    end
    el.Get = function()
        return getFlagValue()
    end
    el._silentSet = function(raw: any)
        setValue(raw, true)
    end
    -- Swap the option list in place without firing the callback. Used by the
    -- settings tab when profile names or theme presets change under the header.
    el.SetOptions = function(self, list: { any }, selected: any?)
        if self._destroyed then
            return
        end
        local rebuilt: { string } = {}
        if type(list) == "table" then
            for _, item in ipairs(list) do
                rebuilt[#rebuilt + 1] = tostring(item)
            end
        end
        optionsList = rebuilt
        selectedMap = {}
        singleValue = nil
        listHeight = #optionsList > 0 and (#optionsList * rowH + listPad * 2) or 0
        if multiple then
            local picks: { any } = {}
            if type(selected) == "table" then
                picks = selected
            elseif type(selected) == "string" then
                picks = { selected }
            end
            for _, item in ipairs(picks) do
                local key = tostring(item)
                for _, option in ipairs(optionsList) do
                    if option == key then
                        selectedMap[option] = true
                    end
                end
            end
        else
            for _, option in ipairs(optionsList) do
                if option == tostring(selected) then
                    singleValue = option
                    break
                end
            end
            if singleValue == nil and #optionsList > 0 then
                singleValue = optionsList[1]
            end
        end
        rebuildRows()
        optionsFrame.Size = UDim2.new(1, -16, 0, listHeight)
        card.Size = UDim2.new(1, 0, 0, headerH + (expanded and listHeight or 0))
        if expanded and #optionsList == 0 then
            setExpanded(false)
        else
            paint()
        end
        if flag then
            Library.Flags[flag] = getFlagValue()
        end
    end

    if flag then
        Library.Flags[flag] = getFlagValue()
    end
    paint()
    win:_listen(paint)
    return el
end

--==================================================================================
-- ColorPicker
--==================================================================================

local function hexToColor3(raw: string): Color3?
    local text = tostring(raw or ""):gsub("#", "")
    text = text:match("^%s*(.-)%s*$") or ""
    if #text == 3 then
        text = text:sub(1, 1):rep(2) .. text:sub(2, 2):rep(2) .. text:sub(3, 3):rep(2)
    end
    if #text ~= 6 or not text:match("^%x%x%x%x%x%x$") then
        return nil
    end
    local r = tonumber(text:sub(1, 2), 16) or 0
    local g = tonumber(text:sub(3, 4), 16) or 0
    local b = tonumber(text:sub(5, 6), 16) or 0
    return Color3.fromRGB(r, g, b)
end

local function colorsDiffer(a: Color3, b: Color3): boolean
    local eps = 1 / 510
    return math.abs(a.R - b.R) > eps or math.abs(a.G - b.G) > eps or math.abs(a.B - b.B) > eps
end

function Elements.ColorPicker(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Color Picker")
    local flag = opts.Flag

    local initialColor: Color3 = typeof(opts.Color) == "Color3" and opts.Color or Color3.fromRGB(124, 140, 248)
    local h, s, v = initialColor:ToHSV()
    local currentColor = Color3.fromHSV(h, s, v)
    local lastCommitted = currentColor

    local headerH = 44
    local pickerH = 214

    local card, cardPlate = makeCard(win, tab, headerH)
    -- 124 keeps the label 8 px clear of the 104 px swatch chip at the right edge.
    makeNameLabel(win, card, title, 124, headerH)

    -- Neutral readout chip: colour lives in a 12 px square, hex in mono text.
    local SWATCH_W = 104
    local swatchChip = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0, 22),
        Size = UDim2.fromOffset(SWATCH_W, 24),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, card)
    win:_corner(swatchChip, R_CHIP)
    win:_stroke(swatchChip, 1)
    win:_bind(swatchChip, "BackgroundColor3", "Input")
    local swatch = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 6),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = currentColor,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, swatchChip)
    win:_corner(swatch, R_MICRO)
    win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Shadow,
        Transparency = 0.45,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, swatch)
    local swatchLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(26, 0),
        Size = UDim2.fromOffset(56, 24),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 9,
    }, swatchChip)
    win:_bind(swatchLabel, "TextColor3", "Text")

    local chevron, chevronIsText, chevronTintKey = createIcon(win, card, "chevron-down", 11, {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -(SPACE_3 + 10), 0, 22),
        ZIndex = 9,
    })
    local chevronTintable = chevronIsText or chevronTintKey ~= nil
    local function paintChevron(expandedNow: boolean, t: any)
        local image = Library:_asset(expandedNow and "chevron-up" or "chevron-down")
        if not chevronIsText and image then
            chevron.Image = image
        end
        if not chevronTintable then
            return
        end
        local tint = expandedNow and t.Accent or t.SubText
        if chevronIsText then
            chevron.TextColor3 = tint
        else
            chevron.ImageColor3 = tint
        end
    end

    local headerHit = win:_new("TextButton", {
        Size = UDim2.new(1, 0, 0, headerH),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local picker = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH),
        Size = UDim2.new(1, 0, 0, pickerH),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 7,
    }, card)
    win:_corner(picker, R_PANEL)
    win:_stroke(picker, 1)
    win:_bind(picker, "BackgroundColor3", "Elevated")

    -- SV square (saturation X, value Y): hue base + white and black washes.
    local sv = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 10),
        Size = UDim2.new(1, -24, 0, 92),
        BackgroundColor3 = Color3.fromHSV(h, 1, 1),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 8,
    }, picker)
    win:_corner(sv, R_CHIP)
    win:_new("UIGradient", {
        Color = ColorSequence.new(Color3.new(1, 1, 1)),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, sv)
    local svShade = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BorderSizePixel = 0,
        ZIndex = 9,
    }, sv)
    win:_new("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(1, 0),
        }),
    }, svShade)

    local svMarker = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(s, 1 - v),
        Size = UDim2.fromOffset(12, 12),
        BackgroundTransparency = 1,
        ZIndex = 11,
    }, sv)
    win:_corner(svMarker, 6)
    win:_new("UIStroke", {
        Thickness = 2,
        Color = Color3.new(1, 1, 1),
        Transparency = 0.1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, svMarker)

    -- Hue spectrum bar: fixed slices, no gradients.
    local hueBar = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 108),
        Size = UDim2.new(1, -24, 0, 12),
        BackgroundColor3 = Color3.fromRGB(255, 0, 0),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 8,
    }, picker)
    win:_corner(hueBar, 6)
    local HUE_SLICES = 24
    for sliceIndex = 0, HUE_SLICES - 1 do
        win:_new("Frame", {
            Position = UDim2.fromScale(sliceIndex / HUE_SLICES, 0),
            Size = UDim2.fromScale(1 / HUE_SLICES + 0.002, 1),
            BackgroundColor3 = Color3.fromHSV((sliceIndex + 0.5) / HUE_SLICES, 1, 1),
            BorderSizePixel = 0,
            ZIndex = 8,
        }, hueBar)
    end

    local hueMarker = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 12, 0, 114),
        Size = UDim2.fromOffset(8, 16),
        BackgroundColor3 = theme.Knob,
        BorderSizePixel = 0,
        ZIndex = 12,
    }, picker)
    win:_corner(hueMarker, R_CHIP)
    win:_bind(hueMarker, "BackgroundColor3", "Knob")
    local hueStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Shadow,
        Transparency = 0.45,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, hueMarker)
    win:_bind(hueStroke, "Color", "Shadow")

    -- RGB row: three equal columns that stretch with the card width, so the
    -- picker fits a 2-column module card (~300 px) and a floating panel alike.
    local function makePickerLabel(parent: Instance, text: string, x: UDim, y: number, height: number)
        local label = win:_new("TextLabel", {
            Position = UDim2.new(x.Scale, x.Offset, 0, y),
            Size = UDim2.new(parent == picker and 1 or 1, 0, 0, height),
            BackgroundTransparency = 1,
            Text = text,
            Font = FONT_MED,
            TextSize = 11,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 8,
        }, parent)
        win:_bind(label, "TextColor3", "SubText")
        return label
    end

    local function makePickerBox(x: UDim2, width: UDim2, y: number, height: number, codeFont: boolean?)
        local box = win:_new("TextBox", {
            Position = x,
            Size = UDim2.new(width.Scale, width.Offset, 0, height),
            BackgroundColor3 = theme.Input,
            BorderSizePixel = 0,
            Text = "",
            Font = FONT,
            TextSize = 12,
            TextColor3 = theme.Text,
            ClearTextOnFocus = false,
            ZIndex = 8,
        }, picker)
        if codeFont then
            box.Font = FONT_CODE
        end
        win:_corner(box, R_CHIP)
        win:_stroke(box, 1)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 7),
            PaddingRight = UDim.new(0, 7),
        }, box)
        win:_bind(box, "BackgroundColor3", "Input")
        win:_bind(box, "TextColor3", "Text")
        return box
    end

    local function colX(index: number): UDim
        -- Columns start at 12 px + index * (W - 16) / 3.
        return UDim.new(index / 3, 12 - index * (16 / 3))
    end

    local rgbY = 130
    local colW = UDim.new(1 / 3, -(40 / 3))
    local rBox, gBox, bBox
    do
        local channels = { { "R", 0 }, { "G", 1 }, { "B", 2 } }
        local boxes = {}
        for _, ch in ipairs(channels) do
            local label = makePickerLabel(picker, ch[1], colX(ch[2]), rgbY, 14)
            label.Size = UDim2.new(1 / 3, -(40 / 3), 0, 14)
            label.TextXAlignment = Enum.TextXAlignment.Left
            boxes[ch[2]] = makePickerBox(UDim2.new(colX(ch[2]).Scale, colX(ch[2]).Offset, 0, rgbY + 16), colW, rgbY + 16, 26, false)
            boxes[ch[2]].TextXAlignment = Enum.TextXAlignment.Center
        end
        rBox, gBox, bBox = boxes[0], boxes[1], boxes[2]
    end

    local hexRowY = 178
    local hexLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, hexRowY),
        Size = UDim2.fromOffset(26, 26),
        BackgroundTransparency = 1,
        Text = "Hex",
        Font = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, picker)
    win:_bind(hexLabel, "TextColor3", "SubText")
    local hexBox = makePickerBox(UDim2.new(0, 40, 0, hexRowY), UDim.new(0, 92), hexRowY, 26, true)
    hexBox.TextXAlignment = Enum.TextXAlignment.Center

    local hsvLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -12, 0, hexRowY),
        Size = UDim2.new(0, 160, 0, 26),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, picker)
    win:_bind(hsvLabel, "TextColor3", "SubText")

    local svHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(12, 10),
        Size = UDim2.new(1, -24, 0, 92),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 13,
    }, picker)
    local hueHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(12, 102),
        Size = UDim2.new(1, -24, 0, 24),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 13,
    }, picker)

    local expanded = false
    local headerHovered = false
    local el: any

    local function paintHeader()
        if el and el._destroyed then
            return
        end
        local t = Library._theme
        local fill = (headerHovered or expanded) and t.Interactive or t.Elevated
        card.BackgroundColor3 = fill
        if cardPlate then
            cardPlate.ImageColor3 = fill
        end
        paintChevron(expanded, t)
    end

    local function paint()
        local t = Library._theme
        local hueColor = Color3.fromHSV(h, 1, 1)
        sv.BackgroundColor3 = hueColor
        currentColor = Color3.fromHSV(h, s, v)
        svMarker.Position = UDim2.fromScale(s, 1 - v)
        local barWidth = hueBar.AbsoluteSize.X
        if barWidth <= 0 then
            barWidth = math.max(40, picker.AbsoluteSize.X - 24)
        end
        hueMarker.Position = UDim2.new(0, 12 + h * barWidth, 0, 114)
        swatch.BackgroundColor3 = currentColor
        local ri = math.clamp(math.floor(currentColor.R * 255 + 0.5), 0, 255)
        local gi = math.clamp(math.floor(currentColor.G * 255 + 0.5), 0, 255)
        local bi = math.clamp(math.floor(currentColor.B * 255 + 0.5), 0, 255)
        rBox.Text = tostring(ri)
        gBox.Text = tostring(gi)
        bBox.Text = tostring(bi)
        local hex = string.format("%02X%02X%02X", ri, gi, bi)
        hexBox.Text = hex
        swatchLabel.Text = hex
        swatchLabel.TextColor3 = t.Text
        hsvLabel.Text = string.format(
            "H:%d° S:%d%% V:%d%%",
            math.floor(h * 360 + 0.5) % 360,
            math.floor(s * 100 + 0.5),
            math.floor(v * 100 + 0.5)
        )
        hsvLabel.TextColor3 = t.SubText
        paintHeader()
    end

    local function commit(notify: boolean)
        local changed = colorsDiffer(lastCommitted, currentColor)
        lastCommitted = currentColor
        if flag then
            Library.Flags[flag] = currentColor
        end
        if notify and changed then
            win:_notifyChanged()
            if type(opts.Callback) == "function" then
                safeCall(opts.Callback, currentColor)
            end
        end
    end

    local function applyFromColor(color: Color3)
        local nh, ns, nv = color:ToHSV()
        if ns > 0 and nv > 0 then
            h = nh
        end
        s = ns
        v = nv
    end

    paint()
    if flag then
        Library.Flags[flag] = currentColor
    end
    lastCommitted = currentColor

    local function setExpanded(nextExpanded: boolean)
        if el and el._destroyed then
            return
        end
        if nextExpanded then
            local prev = win._openDropdown
            if prev and prev ~= el then
                win._openDropdown = nil
                if type(prev._collapse) == "function" then
                    prev._collapse()
                end
            end
        end
        expanded = nextExpanded
        picker.Visible = expanded
        card.Size = UDim2.new(1, 0, 0, headerH + (expanded and pickerH or 0))
        if expanded then
            win._openDropdown = el
        elseif win._openDropdown == el then
            win._openDropdown = nil
        end
        paintHeader()
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
    }
    initElement(el, win, tab, true)
    el._collapse = function()
        setExpanded(false)
    end
    el._expand = function()
        setExpanded(true)
    end
    local baseDestroy = el.Destroy
    el.Destroy = function(self)
        if win._openDropdown == self then
            win._openDropdown = nil
        end
        baseDestroy(self)
    end

    el.Set = function(self, color: any)
        if self._destroyed or typeof(color) ~= "Color3" then
            return
        end
        applyFromColor(color)
        paint()
        commit(true)
    end
    el.Get = function()
        return currentColor
    end
    el._silentSet = function(color: any)
        if typeof(color) ~= "Color3" then
            return
        end
        applyFromColor(color)
        paint()
        commit(false)
    end

    win:_listen(function()
        paint()
    end)

    win._maid:Add(headerHit.MouseEnter:Connect(function()
        headerHovered = true
        paintHeader()
    end))
    win._maid:Add(headerHit.MouseLeave:Connect(function()
        headerHovered = false
        paintHeader()
    end))
    win._maid:Add(headerHit.MouseButton1Click:Connect(function()
        if el._destroyed then
            return
        end
        setExpanded(not expanded)
    end))

    local dragSV = false
    local dragHue = false

    local function updateSV(input: InputObject)
        local abs = sv.AbsolutePosition
        local size = sv.AbsoluteSize
        if size.X <= 0 or size.Y <= 0 then
            return
        end
        s = math.clamp((input.Position.X - abs.X) / size.X, 0, 1)
        v = 1 - math.clamp((input.Position.Y - abs.Y) / size.Y, 0, 1)
        paint()
        commit(true)
    end

    local function updateHue(input: InputObject)
        local abs = hueBar.AbsolutePosition
        local size = hueBar.AbsoluteSize
        if size.X <= 0 then
            return
        end
        h = math.clamp((input.Position.X - abs.X) / size.X, 0, 1)
        paint()
        commit(true)
    end

    win._maid:Add(svHit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragSV = true
            updateSV(input)
        end
    end))
    win._maid:Add(hueHit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragHue = true
            updateHue(input)
        end
    end))
    win._maid:Add(UserInputService.InputChanged:Connect(function(input)
        if el._destroyed then
            return
        end
        if dragSV and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            updateSV(input)
        elseif dragHue and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            updateHue(input)
        end
    end))
    win._maid:Add(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragSV = false
            dragHue = false
        end
    end))

    win._maid:Add(rBox.FocusLost:Connect(function()
        if el._destroyed then
            return
        end
        local r = tonumber(rBox.Text)
        local g = tonumber(gBox.Text)
        local b = tonumber(bBox.Text)
        if not r or not g or not b then
            paint()
            return
        end
        r = math.clamp(math.floor(r + 0.5), 0, 255)
        g = math.clamp(math.floor(g + 0.5), 0, 255)
        b = math.clamp(math.floor(b + 0.5), 0, 255)
        applyFromColor(Color3.fromRGB(r, g, b))
        paint()
        commit(true)
    end))
    win._maid:Add(gBox.FocusLost:Connect(function()
        if el._destroyed then
            return
        end
        local r = tonumber(rBox.Text)
        local g = tonumber(gBox.Text)
        local b = tonumber(bBox.Text)
        if not r or not g or not b then
            paint()
            return
        end
        r = math.clamp(math.floor(r + 0.5), 0, 255)
        g = math.clamp(math.floor(g + 0.5), 0, 255)
        b = math.clamp(math.floor(b + 0.5), 0, 255)
        applyFromColor(Color3.fromRGB(r, g, b))
        paint()
        commit(true)
    end))
    win._maid:Add(bBox.FocusLost:Connect(function()
        if el._destroyed then
            return
        end
        local r = tonumber(rBox.Text)
        local g = tonumber(gBox.Text)
        local b = tonumber(bBox.Text)
        if not r or not g or not b then
            paint()
            return
        end
        r = math.clamp(math.floor(r + 0.5), 0, 255)
        g = math.clamp(math.floor(g + 0.5), 0, 255)
        b = math.clamp(math.floor(b + 0.5), 0, 255)
        applyFromColor(Color3.fromRGB(r, g, b))
        paint()
        commit(true)
    end))
    win._maid:Add(hexBox.FocusLost:Connect(function()
        if el._destroyed then
            return
        end
        local parsed = hexToColor3(hexBox.Text)
        if not parsed then
            paint()
            return
        end
        applyFromColor(parsed)
        paint()
        commit(true)
    end))

    return el
end

