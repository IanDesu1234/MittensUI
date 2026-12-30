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

local DESCRIPTION_EXTRA = 18

local function removeFromList(list: { any }?, target: any)
    if type(list) ~= "table" then
        return
    end
    for i = #list, 1, -1 do
        if list[i] == target then
            table.remove(list, i)
        end
    end
end

-- Fires the legacy `Callback` and every `OnChanged` listener on the element
-- with the same argument list, so old and new call sites stay in lockstep.
local function fireChange(el: any, opts: any, ...: any)
    if type(opts) == "table" and type(opts.Callback) == "function" then
        safeCall(opts.Callback, ...)
    end
    if el and el._listeners then
        for _, fn in ipairs(el._listeners) do
            safeCall(fn, ...)
        end
    end
end

local function initElement(el: any, win: any, tab: any, searchable: boolean?, opts: any)
    el._win = win
    el._tab = tab
    el._origin = el.Container and el.Container.Parent or tab._page
    el._searchable = (searchable ~= false) and tab._isUserTab == true and el.Container ~= nil
    el._destroyed = false
    el._listeners = {}
    el.Visible = true
    el.Disabled = false
    el.Description = ""

    local container = el.Container
    local baseHeight = 0
    if container and container:IsA("GuiObject") and container.Size.Y.Scale == 0 then
        baseHeight = container.Size.Y.Offset
    end
    el._baseHeight = baseHeight

    -- Disabled shade: an active overlay swallows pointer input so a disabled
    -- control cannot be clicked, dragged or focused. Button opts out and dims
    -- itself through its style painter instead.
    if container and el._veilEnabled ~= false then
        local veil = win:_new("Frame", {
            Name = "DisabledShade",
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = themeColor("Surface"),
            BackgroundTransparency = OPACITY.Disabled,
            BorderSizePixel = 0,
            Visible = false,
            Active = true,
            ZIndex = 40,
        }, container)
        win:_corner(veil, R_CARD)
        win:_bind(veil, "BackgroundColor3", "Surface")
        el._veil = veil
    end

    if container and el._descriptionEnabled ~= false then
        local descLabel = win:_new("TextLabel", {
            Name = "Description",
            Position = UDim2.new(0, 12, 0, math.max(0, baseHeight - 4)),
            Size = UDim2.new(1, -24, 0, 16),
            BackgroundTransparency = 1,
            Text = "",
            Font = FONT,
            TextSize = 11,
            TextColor3 = themeColor("SubText"),
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Visible = false,
            ZIndex = 9,
        }, container)
        win:_bind(descLabel, "TextColor3", "SubText")
        el._descLabel = descLabel
        if el._titleLabel then
            el._titleSize = el._titleLabel.Size
        end
    end

    local function layoutDescription(hasDesc: boolean)
        if not container or not el._descLabel then
            return
        end
        local extra = hasDesc and DESCRIPTION_EXTRA or 0
        local size = container.Size
        container.Size = UDim2.new(size.X.Scale, size.X.Offset, 0, baseHeight + extra)
        el._descLabel.Text = hasDesc and el.Description or ""
        el._descLabel.Visible = hasDesc
        el._descLabel.Position = UDim2.new(0, 12, 0, math.max(0, baseHeight - 4))
        if el._titleLabel and el._titleSize then
            if hasDesc then
                el._titleLabel.Size = UDim2.new(el._titleSize.X.Scale, el._titleSize.X.Offset, 0, baseHeight)
            else
                el._titleLabel.Size = el._titleSize
            end
        end
        if el._onDescription then
            el._onDescription(hasDesc, baseHeight, extra)
        end
    end

    el.SetVisible = function(self, visible: any)
        if self._destroyed then
            return self
        end
        self.Visible = visible ~= false
        if self.Container then
            self.Container.Visible = self.Visible
        end
        if self._onVisibilityChanged then
            self._onVisibilityChanged(self.Visible)
        end
        return self
    end

    el.SetDisabled = function(self, disabled: any)
        if self._destroyed then
            return self
        end
        self.Disabled = disabled == true
        if self._veil then
            self._veil.Visible = self.Disabled
        end
        if self._onDisabledChanged then
            self._onDisabledChanged(self.Disabled)
        end
        return self
    end

    el.SetDescription = function(self, text: any)
        if self._destroyed then
            return self
        end
        local value = text == nil and "" or tostring(text)
        self.Description = value
        local hasDesc = value ~= ""
        if self._layoutDescriptionCustom then
            self._layoutDescriptionCustom(hasDesc, value)
        else
            layoutDescription(hasDesc)
        end
        if self._win and type(self._win._invalidateSearchIndex) == "function" then
            self._win:_invalidateSearchIndex()
        end
        return self
    end

    el.OnChanged = function(self, fn: any)
        if self._destroyed or type(fn) ~= "function" then
            return self
        end
        table.insert(self._listeners, fn)
        return self
    end

    el.SetValue = function(self, ...: any)
        if type(self.Set) == "function" then
            self:Set(...)
        end
        return self
    end

    el.GetValue = function(self)
        if type(self.Get) == "function" then
            return self:Get()
        end
        return nil
    end

    el.Destroy = function(self)
        if self._destroyed then
            return
        end
        self._destroyed = true
        removeFromList(win._elements, self)
        removeFromList(tab._elements, self)
        if self.Flag and Library._elementsByFlag[self.Flag] == self then
            Library._elementsByFlag[self.Flag] = nil
        end
        if self.Container and self.Container.Parent then
            self.Container:Destroy()
        end
        table.clear(self._listeners)
        if win and type(win._invalidateSearchIndex) == "function" then
            win:_invalidateSearchIndex()
        end
    end
    table.insert(win._elements, el)
    table.insert(tab._elements, el)
    if type(win._invalidateSearchIndex) == "function" then
        win:_invalidateSearchIndex()
    end
    if el.Flag then
        Library._elementsByFlag[el.Flag] = el
    end
    if tab._onElementAdded then
        tab:_onElementAdded(el)
    end
    if win.ActiveTab == tab then
        win:_updateTabCaption()
    end

    if opts then
        if type(opts.OnChanged) == "function" then
            table.insert(el._listeners, opts.OnChanged)
        end
        if opts.Visible == false then
            el:SetVisible(false)
        end
        if opts.Disabled == true then
            el:SetDisabled(true)
        end
        if opts.Description ~= nil then
            el:SetDescription(opts.Description)
        end
    end
    -- Hover tooltip: surfaces the live Description text (Stage 4B overlay layer).
    if container and type(win._attachTooltip) == "function" then
        el._tooltip = win:_attachTooltip(container, function()
            if el._destroyed then
                return ""
            end
            return el.Description
        end)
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
    el._descriptionEnabled = false
    el.Set = function(self, newName: string)
        if self._destroyed then
            return
        end
        local text = tostring(newName or "")
        label.Text = string.upper(text)
        self.Name = text
        layoutRule(label.Text)
    end
    return initElement(el, win, tab, true)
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
    local el: any = {
        Container = holder,
        Name = "Divider",
    }
    el._descriptionEnabled = false
    return initElement(el, win, tab, true)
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

    local current = tostring(text or "")
    local el: any = {
        Container = holder,
        Name = tostring(text or "Label"),
        _titleLabel = label,
        Set = function(self, value: string)
            if self._destroyed then
                return
            end
            local nextText = tostring(value or "")
            local changed = nextText ~= current
            current = nextText
            label.Text = current
            self.Name = current
            if changed then
                fireChange(self, nil, current)
            end
        end,
        Get = function()
            return current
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

    local descriptionText = ""
    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 7,
    }, card)
    win:_bind(descLabel, "TextColor3", "SubText")

    local el: any
    local function layoutParagraph()
        local hasDesc = descriptionText ~= ""
        local bodyH = 14 + titleH + ((titleH > 0 and contentH > 0) and 4 or 0) + contentH
        contentLabel.Size = UDim2.new(1, -24, 0, contentH)
        descLabel.Visible = hasDesc
        if hasDesc then
            descLabel.Text = descriptionText
            descLabel.Position = UDim2.fromOffset(12, bodyH + 2)
        end
        card.Size = UDim2.new(1, 0, 0, bodyH + 14 + (hasDesc and DESCRIPTION_EXTRA or 0))
    end
    layoutParagraph()

    el = {
        Container = card,
        Name = title ~= "" and title or (content ~= "" and content:sub(1, 24) or "Paragraph"),
        _descriptionEnabled = false,
        _layoutDescriptionCustom = function(hasDesc: boolean, text: string)
            descriptionText = hasDesc and text or ""
            layoutParagraph()
        end,
        Set = function(self, value: string)
            if self._destroyed then
                return
            end
            local nextContent = tostring(value or "")
            local changed = nextContent ~= content
            content = nextContent
            if title == "" then
                self.Name = content ~= "" and content:sub(1, 24) or "Paragraph"
            end
            contentH = measureWrapped(content, 12, liveContentWidth())
            contentLabel.Text = content
            layoutParagraph()
            if changed then
                fireChange(self, opts, content)
            end
        end,
        Get = function()
            return content
        end,
    }
    win._maid:Add(card:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if el._destroyed or not card.Parent then
            return
        end
        local h = measureWrapped(content, 12, liveContentWidth())
        if h ~= contentH then
            contentH = h
            layoutParagraph()
        end
    end))
    return initElement(el, win, tab, true, opts)
end

--==================================================================================
-- Stat
--==================================================================================

function Elements.Stat(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local card = makeCard(win, tab, 44)
    local title = tostring(opts.Name or "Stat")
    local nameLabel = makeNameLabel(win, card, title, 140)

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
    local rowCompact = false
    local function layoutTrend()
        local valueW = measureStatText(valueLabel.Text, 13)
        local trendW = measureStatText(trendLabel.Text, 11)
        local trendBox = trendW > 0 and math.ceil(trendW) or 0
        local gap = trendBox > 0 and 8 or 0
        trendLabel.Visible = trendBox > 0
        trendLabel.Size = UDim2.fromOffset(math.max(1, trendBox), 16)
        local yScale = rowCompact and 0 or 0.5
        local yOffset = rowCompact and 22 or 0
        trendLabel.Position = UDim2.new(1, -12, yScale, yOffset)
        valueLabel.Position = UDim2.new(1, -(12 + trendBox + gap), yScale, yOffset)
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

    local currentValue = valueLabel.Text
    local el: any = {
        Container = card,
        Name = title,
        _titleLabel = nameLabel,
        _onDescription = function(hasDesc: boolean)
            rowCompact = hasDesc
            layoutTrend()
        end,
        Set = function(self, value: any, trend: any?)
            if self._destroyed then
                return
            end
            local nextValue = tostring(value)
            local changed = nextValue ~= currentValue
            currentValue = nextValue
            valueLabel.Text = currentValue
            if trend ~= nil then
                trendText = tostring(trend)
                trendLabel.Text = trendText
                changed = true
                paintTrend()
            end
            layoutTrend()
            if changed then
                fireChange(self, opts, currentValue)
            end
        end,
        Get = function()
            return currentValue
        end,
    }
    return initElement(el, win, tab, true, opts)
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
    local nameLabel = makeNameLabel(win, card, title, 148)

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
            win._maid:Add(tween)
            tween:Play()
        end
        paintLabel()
        if flag then
            Library.Flags[flag] = current
        end
        if not silent then
            win:_notifyChanged()
        end
    end

    local el: any = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = nameLabel,
        Set = function(self, value: any)
            if self._destroyed then
                return
            end
            local before = current
            setValue(value, false)
            if current ~= before then
                fireChange(self, opts, current)
            end
        end,
        Get = function()
            return current
        end,
        _silentSet = function(value: any)
            setValue(value, true)
        end,
    }
    return initElement(el, win, tab, true, opts)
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
    local nameLabel = makeNameLabel(win, card, title, 80, 38)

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
    local VALID_COLOR_KEYS = {
        SubText = true, Text = true, Accent = true, Danger = true,
        Success = true, Warning = true,
    }
    local COLOR_ALIASES = {
        info = "SubText", warn = "Warning", warning = "Warning",
        error = "Danger", success = "Success", danger = "Danger",
        accent = "Accent", text = "Text", subtext = "SubText",
    }
    local function resolveColorKey(colorKey: any): string
        if type(colorKey) ~= "string" then
            return "SubText"
        end
        if VALID_COLOR_KEYS[colorKey] then
            return colorKey
        end
        local mapped = COLOR_ALIASES[colorKey:lower()]
        if mapped and VALID_COLOR_KEYS[mapped] then
            return mapped
        end
        return "SubText"
    end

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
        local key = resolveColorKey(colorKey)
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

    local function appendText(text: any, colorKey: string?)
        local raw = tostring(text or "")
        for piece in (raw .. "\n"):gmatch("(.-)\n") do
            if piece ~= "" then
                logLine(piece, colorKey)
            end
        end
    end

    local el: any = {
        Container = card,
        Name = title,
        _titleLabel = nameLabel,
        Log = function(self, text: any, colorKey: string?)
            if self._destroyed then
                return
            end
            appendText(text, colorKey)
        end,
        Set = function(self, text: any, colorKey: string?)
            if self._destroyed then
                return
            end
            appendText(text, colorKey)
        end,
        Clear = function(self)
            if self._destroyed then
                return
            end
            clearLines()
        end,
        Get = function(self)
            local out = {}
            if self._destroyed then
                return out
            end
            for _, line in ipairs(lines) do
                if line.Parent then
                    out[#out + 1] = line.Text
                end
            end
            return out
        end,
    }
    return initElement(el, win, tab, true, opts)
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
    local currentTitle = title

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

    local el: any
    local iconObj: any = nil
    local function layoutLabel()
        if iconObj then
            label.Position = UDim2.fromOffset(32, 0)
            label.Size = UDim2.new(1, -44, 1, 0)
            label.TextXAlignment = Enum.TextXAlignment.Left
        else
            label.Position = UDim2.fromOffset(12, 0)
            label.Size = UDim2.new(1, -24, 1, 0)
            label.TextXAlignment = Enum.TextXAlignment.Center
        end
    end
    local function applyIcon(icon: any)
        if iconObj and iconObj.Parent then
            iconObj:Destroy()
        end
        iconObj = nil
        if icon ~= nil then
            local obj, isText, tintKey = createIcon(win, btn, icon, 14, {
                Position = UDim2.fromOffset(12, 17),
                AnchorPoint = Vector2.new(0, 0.5),
                ZIndex = 8,
            })
            iconObj = obj
            if isText then
                win:_bind(iconObj, "TextColor3", "SubText")
            elseif tintKey then
                win:_bind(iconObj, "ImageColor3", tintKey)
            else
                win:_bind(iconObj, "ImageColor3", "SubText")
            end
        end
        layoutLabel()
        el._titleSize = label.Size
        if el._descLabel and el._descLabel.Visible then
            label.Size = UDim2.new(label.Size.X.Scale, label.Size.X.Offset, 0, 34)
        end
    end

    local scale = win:_new("UIScale", { Scale = 1 }, btn)

    el = {
        Container = btn,
        Name = title,
        Callback = opts.Callback,
        _veilEnabled = false,
        _titleLabel = label,
        Set = function(self, value: any)
            self:SetText(value)
            return self
        end,
        SetText = function(self, value: any)
            if self._destroyed then
                return self
            end
            currentTitle = tostring(value or "")
            label.Text = currentTitle
            self.Name = currentTitle
            return self
        end,
        Get = function()
            return currentTitle
        end,
        SetIcon = function(self, icon: any)
            if self._destroyed then
                return self
            end
            applyIcon(icon)
            return self
        end,
    }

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
    applyIcon(opts.Icon)

    local function tweenScale(target: number, duration: number)
        local tween = TweenService:Create(
            scale,
            TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
            { Scale = target }
        )
        win._maid:Add(tween)
        tween:Play()
    end
    el._onDisabledChanged = function(value: boolean)
        disabled = value
        hovered = false
        pressed = false
        paint()
        tweenScale(1, MOTION.Release)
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
        fireChange(el, opts)
    end))
    return initElement(el, win, tab, true, opts)
end

function Elements.Toggle(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Toggle")
    local flag = opts.Flag
    local value = opts.CurrentValue == true

    local card, cardPlate = makeCard(win, tab, 44)
    local nameLabel = makeNameLabel(win, card, title, 76)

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

    local el: any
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
            fireChange(el, opts, value)
        end
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = nameLabel,
        _onDescription = function(hasDesc: boolean)
            track.Position = hasDesc and UDim2.new(1, -SPACE_3, 0, 22) or UDim2.new(1, -SPACE_3, 0.5, 0)
        end,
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
    initElement(el, win, tab, true, opts)

    win._maid:Add(hit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        hovered = true
        paintHover()
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        pressed = false
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Down:Connect(function()
        if el.Disabled then
            return
        end
        pressed = true
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Up:Connect(function()
        pressed = false
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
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

    local card, cardPlate = makeCard(win, tab, 64)
    local nameLabel = makeNameLabel(win, card, title, 112)

    local valueLabel = win:_new("TextButton", {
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
        AutoButtonColor = false,
        ZIndex = 8,
    }, card)
    win:_bind(valueLabel, "TextColor3", "SubText")

    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(SPACE_3, 40),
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
        Position = UDim2.new(0, 0, 0, 42),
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
        Position = UDim2.fromOffset(SPACE_3, 29),
        Size = UDim2.new(1, -24, 0, 30),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    -- Range captions under the track: tiny, quiet, always readable.
    local showRange = opts.ShowRange ~= false
    local minCaption: any = nil
    local maxCaption: any = nil
    if showRange then
        minCaption = win:_new("TextLabel", {
            Position = UDim2.fromOffset(SPACE_3, 48),
            Size = UDim2.new(0.5, -SPACE_3, 0, 10),
            BackgroundTransparency = 1,
            Text = `{formatNumber(minValue)}{suffix}`,
            Font = FONT,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(minCaption, "TextColor3", "SubText")
        maxCaption = win:_new("TextLabel", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -SPACE_3, 0, 48),
            Size = UDim2.new(0.5, -SPACE_3, 0, 10),
            BackgroundTransparency = 1,
            Text = `{formatNumber(maxValue)}{suffix}`,
            Font = FONT,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(maxCaption, "TextColor3", "SubText")
    end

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
        local targetPos = UDim2.new(percent, 0, 0, 42)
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

    local el: any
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
            fireChange(el, opts, current)
        end
    end

    local valueEdit: any = nil
    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _hit = hit,
        _titleLabel = nameLabel,
        _onDisabledChanged = function(value: boolean)
            if value then
                dragging = false
                hovered = false
                if valueEdit then
                    valueEdit:Destroy()
                    valueEdit = nil
                    valueLabel.Visible = true
                end
                paintHover()
                paint(false)
            end
        end,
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
    initElement(el, win, tab, true, opts)

    local function updateFromInput(input: InputObject)
        if el.Disabled then
            return
        end
        local abs = hit.AbsolutePosition
        local width = hit.AbsoluteSize.X
        if width <= 0 then
            return
        end
        local percent = math.clamp((input.Position.X - abs.X) / width, 0, 1)
        setValue(clampToStep(minValue + (maxValue - minValue) * percent), false)
    end

    local function onSliderPointer(input: InputObject)
        if el._destroyed or el.Disabled then
            win._pointer:End(el)
            return
        end
        if not dragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            updateFromInput(input)
        end
    end

    local function onSliderPointerEnded(input: InputObject)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if dragging then
                dragging = false
                paint(false)
            end
            win._pointer:End(el)
        end
    end

    win._maid:Add(hit.InputBegan:Connect(function(input)
        if el.Disabled then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            paint(false)
            updateFromInput(input)
            win._pointer:Begin(el, { Changed = onSliderPointer, Ended = onSliderPointerEnded, Origin = hit })
        end
    end))
    win._maid:Add(hit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        hovered = true
        paintHover()
        paint(false)
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
        paint(false)
    end))

    -- Click the value readout to type an exact number; Enter/blur commits,
    -- junk input snaps back to the current value.
    local function closeValueEdit(commitEdit: boolean)
        if not valueEdit then
            return
        end
        local edit = valueEdit
        valueEdit = nil
        local raw = edit.Text
        edit:Destroy()
        if el._destroyed then
            return
        end
        valueLabel.Visible = true
        if commitEdit then
            local n = tonumber(raw)
            if n ~= nil then
                setValue(clampToStep(n), false)
            else
                paint(false)
            end
        end
        paint(false)
    end

    win._maid:Add(valueLabel.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled or valueEdit then
            return
        end
        dragging = false
        valueLabel.Visible = false
        local edit = win:_new("TextBox", {
            AnchorPoint = Vector2.new(1, 0),
            Position = valueLabel.Position,
            Size = valueLabel.Size,
            BackgroundColor3 = theme.Input,
            BorderSizePixel = 0,
            Text = formatNumber(current),
            Font = FONT_CODE,
            TextSize = 12,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Right,
            ClearTextOnFocus = false,
            ZIndex = 12,
        }, card)
        win:_corner(edit, R_CHIP)
        win:_stroke(edit, 1)
        win:_bind(edit, "BackgroundColor3", "Input")
        win:_bind(edit, "TextColor3", "Text")
        valueEdit = edit
        edit.FocusLost:Connect(function()
            closeValueEdit(true)
        end)
        task.defer(function()
            if edit.Parent then
                edit:CaptureFocus()
            end
        end)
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
    local minValue = tonumber(opts.Min)
    local maxValue = tonumber(opts.Max)
    if minValue and maxValue and maxValue < minValue then
        minValue, maxValue = maxValue, minValue
    end
    local showClear = opts.ClearButton ~= false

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
        PaddingRight = UDim.new(0, showClear and 26 or 8),
    }, box)
    win:_bind(box, "BackgroundColor3", "Input")
    win:_bind(box, "TextColor3", "Text")
    win:_bind(box, "PlaceholderColor3", "SubText")

    local clearBtn: any = nil
    if showClear then
        clearBtn = win:_new("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -4, 0.5, 0),
            Size = UDim2.fromOffset(20, 20),
            BackgroundTransparency = 1,
            Text = "×",
            Font = FONT_MED,
            TextSize = 15,
            TextColor3 = theme.SubText,
            AutoButtonColor = false,
            Visible = current ~= "",
            ZIndex = 9,
        }, box)
        win:_bind(clearBtn, "TextColor3", "SubText")
    end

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

    local el: any
    local function coerce(raw: any, validate: boolean): string
        local value = tostring(raw or "")
        if numbersOnly then
            value = sanitizeNumericText(value)
        end
        if minValue ~= nil or maxValue ~= nil then
            local n = tonumber(value)
            if n ~= nil then
                if minValue ~= nil then
                    n = math.max(minValue, n)
                end
                if maxValue ~= nil then
                    n = math.min(maxValue, n)
                end
                value = formatNumber(n)
            end
        end
        if validate and type(opts.Validate) == "function" then
            local ok, verdict = pcall(opts.Validate, value)
            if ok then
                if verdict == false then
                    return current
                elseif type(verdict) == "string" then
                    value = verdict
                end
            end
        end
        return value
    end

    local function setValue(raw: any, silent: boolean, clearVisual: boolean)
        local value = coerce(raw, not silent)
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
                fireChange(el, opts, current)
            end
        end
        if clearBtn then
            clearBtn.Visible = box.Text ~= ""
        end
    end

    if clearBtn then
        win._maid:Add(clearBtn.MouseEnter:Connect(function()
            if el.Disabled then
                return
            end
            clearBtn.TextColor3 = Library._theme.Text
        end))
        win._maid:Add(clearBtn.MouseLeave:Connect(function()
            clearBtn.TextColor3 = Library._theme.SubText
        end))
        win._maid:Add(clearBtn.MouseButton1Click:Connect(function()
            if el._destroyed or el.Disabled then
                return
            end
            box.Text = ""
            setValue("", false, true)
        end))
    end

    win._maid:Add(box.FocusLost:Connect(function()
        setValue(box.Text, false, true)
    end))

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _textBox = box,
        _onDisabledChanged = function(value: boolean)
            if value then
                focused = false
                pcall(function()
                    box:ReleaseFocus()
                end)
                paintStroke()
            end
        end,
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
    return initElement(el, win, tab, true, opts)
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

local KEY_MODIFIERS = {
    LeftControl = true, RightControl = true,
    LeftShift = true, RightShift = true,
    LeftAlt = true, RightAlt = true,
}
local MODIFIER_ORDER = { "LeftControl", "RightControl", "LeftShift", "RightShift", "LeftAlt", "RightAlt" }

-- "LeftControl+K", "LeftControl + K" or {"LeftControl", "K"} all collapse to
-- the canonical "LeftControl+K". Unknown parts drop; nothing valid -> "None".
local function normalizeCombo(raw: any): string
    if type(raw) == "table" then
        local parts = {}
        for _, item in ipairs(raw) do
            local name = normalizeKeyName(item)
            if name ~= "None" then
                table.insert(parts, name)
            end
        end
        if #parts == 0 then
            return "None"
        end
        return table.concat(parts, "+")
    end
    if type(raw) == "string" and raw:find("+", 1, true) then
        local parts = {}
        for piece in raw:gmatch("[^+]+") do
            local trimmed = piece:match("^%s*(.-)%s*$")
            if trimmed ~= "" then
                local name = normalizeKeyName(trimmed)
                if name ~= "None" then
                    table.insert(parts, name)
                end
            end
        end
        if #parts == 0 then
            return "None"
        end
        return table.concat(parts, "+")
    end
    return normalizeKeyName(raw)
end

-- Splits a canonical combo into the main key and modifier list. A lone
-- modifier is legal and becomes the main key.
local function splitCombo(combo: string): (string?, { string })
    if combo == "" or combo == "None" then
        return nil, {}
    end
    local mods = {}
    local mainKey: string? = nil
    for part in combo:gmatch("[^+]+") do
        if KEY_MODIFIERS[part] then
            table.insert(mods, part)
        else
            mainKey = part
        end
    end
    if mainKey == nil then
        mainKey = table.remove(mods, #mods)
    end
    return mainKey, mods
end

local function formatCombo(combo: string): string
    if combo == "" or combo == "None" then
        return "None"
    end
    local pieces = {}
    for part in combo:gmatch("[^+]+") do
        table.insert(pieces, formatKeyName(part))
    end
    return table.concat(pieces, " + ")
end

function Elements.Keybind(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Keybind")
    local flag = opts.Flag
    local modeIn = type(opts.Mode) == "string" and opts.Mode:lower() or nil
    local mode: string
    if modeIn == "hold" then
        mode = "Hold"
    elseif modeIn == "toggle" then
        mode = "Toggle"
    elseif modeIn == "always" or modeIn == "press" then
        mode = "Always"
    elseif opts.HoldToInteract == true then
        mode = "Hold"
    else
        mode = "Always"
    end
    local keyName: string
    if opts.CurrentKeybind == nil or opts.CurrentKeybind == "" then
        keyName = "K"
    else
        keyName = normalizeCombo(opts.CurrentKeybind)
    end
    local capturing = false
    local toggleState = false
    local holdActive = false

    local card = makeCard(win, tab, 44)
    local nameLabel = makeNameLabel(win, card, title, 104)

    -- Flat keycap: sized to its glyphs with a 44px floor, no bevel plate.
    local keyBtn = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0.5, 0),
        Size = UDim2.fromOffset(44, 24),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Text = formatCombo(keyName),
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
            if mode == "Toggle" and toggleState then
                keyStroke.Color = t.Accent
                keyStroke.Transparency = 0.25
            else
                keyStroke.Color = t.Stroke
                keyStroke.Transparency = buttonHovered and math.max(0, t.StrokeTransparency - 0.1) or t.StrokeTransparency
            end
        end
    end

    local el: any
    local function setValue(raw: any, silent: boolean)
        local normalized = normalizeCombo(raw)
        local previous = keyName
        capturing = false
        if win._capturingKeybind == el then
            win._capturingKeybind = nil
        end
        keyName = normalized
        keyBtn.Text = formatCombo(keyName)
        layoutChip()
        paintChip()
        if flag then
            Library.Flags[flag] = keyName
        end
        if not silent then
            win:_notifyChanged()
            if previous ~= normalized then
                if type(opts.OnKeyChanged) == "function" then
                    safeCall(opts.OnKeyChanged, keyName)
                end
                fireChange(el, opts, keyName)
            end
        end
        if type(win.RefreshKeybindOverlay) == "function" then
            win:RefreshKeybindOverlay()
        end
    end

    local function startCapturing()
        if el._destroyed or el.Disabled then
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
        keyBtn.Text = formatCombo(keyName)
        layoutChip()
        paintChip()
    end

    local function heldModifiers(): { string }
        local held = {}
        for _, name in ipairs(MODIFIER_ORDER) do
            local ok, item = pcall(function()
                return Enum.KeyCode[name]
            end)
            if ok and item ~= nil then
                local down, isDown = pcall(function()
                    return UserInputService:IsKeyDown(item)
                end)
                if down and isDown then
                    table.insert(held, name)
                end
            end
        end
        return held
    end

    -- True when the pressed key is the combo's main key and every modifier
    -- in the combo is currently held down.
    local function comboMatches(pressed: string): boolean
        local mainKey, mods = splitCombo(keyName)
        if mainKey == nil or pressed ~= mainKey then
            return false
        end
        if #mods == 0 then
            return true
        end
        local held = heldModifiers()
        local heldSet = {}
        for _, name in ipairs(held) do
            heldSet[name] = true
        end
        for _, name in ipairs(mods) do
            if not heldSet[name] then
                return false
            end
        end
        return true
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        Mode = mode,
        _titleLabel = nameLabel,
        _chip = keyBtn,
        _onDescription = function(hasDesc: boolean)
            keyBtn.Position = hasDesc and UDim2.new(1, -SPACE_3, 0, 22) or UDim2.new(1, -SPACE_3, 0.5, 0)
        end,
        _onDisabledChanged = function(value: boolean)
            if value then
                if capturing then
                    stopCapturing()
                end
                buttonHovered = false
                if win._keybindHovered == el then
                    win._keybindHovered = nil
                end
                holdActive = false
                toggleState = false
                paintChip()
            end
            if type(win.RefreshKeybindOverlay) == "function" then
                win:RefreshKeybindOverlay()
            end
        end,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false)
        end,
        Get = function()
            return keyName
        end,
        _silentSet = function(raw: any)
            setValue(raw, true)
        end,
        _startCapture = function()
            startCapturing()
        end,
        _stopCapture = function()
            stopCapturing()
        end,
    }

    win:_listen(paintChip)
    paintChip()
    initElement(el, win, tab, true, opts)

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
        if type(win.RefreshKeybindOverlay) == "function" then
            win:RefreshKeybindOverlay()
        end
    end

    win._maid:Add(keyBtn.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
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
        if el._destroyed or el.Disabled then
            return
        end
        if capturing then
            stopCapturing()
        else
            startCapturing()
        end
    end))
    win._maid:Add(keyBtn.MouseButton2Click:Connect(function()
        if el._destroyed or el.Disabled then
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
                if KEY_MODIFIERS[pressed] then
                    -- Wait for the non-modifier half of the chord.
                    local held = heldModifiers()
                    keyBtn.Text = #held > 0 and formatCombo(table.concat(held, "+")) or "Press a key"
                    layoutChip()
                    return
                end
                local held = heldModifiers()
                table.insert(held, pressed)
                setValue(table.concat(held, "+"), false)
            end
            return
        end
        if win._capturingKeybind ~= nil then
            return
        end
        if processed or buttonHovered or el.Disabled then
            return
        end
        if keyName == "None" or keyName == "" then
            return
        end
        local pressed = keyFromInput(input)
        if pressed == nil or not comboMatches(pressed) then
            return
        end
        if mode == "Toggle" then
            toggleState = not toggleState
            paintChip()
            win:_notifyChanged()
            fireChange(el, opts, toggleState)
        elseif mode == "Hold" then
            holdActive = true
            win:_notifyChanged()
            fireChange(el, opts, true)
        else
            win:_notifyChanged()
            fireChange(el, opts, true)
        end
    end))

    win._maid:Add(UserInputService.InputEnded:Connect(function(input)
        if el._destroyed or mode ~= "Hold" or not holdActive or capturing or win._capturingKeybind ~= nil then
            return
        end
        if keyName == "None" or keyName == "" then
            return
        end
        local pressed = keyFromInput(input)
        local mainKey = splitCombo(keyName)
        if pressed ~= nil and mainKey ~= nil and pressed == mainKey then
            holdActive = false
            win:_notifyChanged()
            fireChange(el, opts, false)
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
    local MAX_VISIBLE_ROWS = 8
    local rowH = 30
    local listPad = SPACE_1
    local filterH = 32

    local optionsList: { string } = {}
    if type(opts.Options) == "table" then
        for _, item in ipairs(opts.Options) do
            optionsList[#optionsList + 1] = tostring(item)
        end
    end

    local headerH = 44
    local descExtra = 0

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
    local nameLabel = makeNameLabel(win, card, title, 120, headerH)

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
        Size = UDim2.new(1, -16, 0, 0),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ClipsDescendants = true,
        ZIndex = 8,
    }, card)
    win:_corner(optionsFrame, R_CARD)
    win:_stroke(optionsFrame, 1)
    win:_bind(optionsFrame, "BackgroundColor3", "Elevated")

    -- Filter field appears only when the list is long enough to need it.
    local filterBox = win:_new("TextBox", {
        Position = UDim2.fromOffset(6, 6),
        Size = UDim2.new(1, -12, 0, 24),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Filter...",
        PlaceholderColor3 = theme.SubText,
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.Text,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        Visible = false,
        ZIndex = 12,
    }, optionsFrame)
    win:_corner(filterBox, R_CHIP)
    win:_stroke(filterBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
    }, filterBox)
    win:_bind(filterBox, "BackgroundColor3", "Input")
    win:_bind(filterBox, "TextColor3", "Text")
    win:_bind(filterBox, "PlaceholderColor3", "SubText")

    local listScroll = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(),
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = theme.SubText,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarImageTransparency = 0.4,
        ZIndex = 8,
    }, optionsFrame)
    win:_bind(listScroll, "ScrollBarImageColor3", "SubText")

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
    local filterText = ""
    local showFilter = #optionsList > MAX_VISIBLE_ROWS
    local filtered: { string } = {}
    local listHeight = 0

    local function recomputeFiltered()
        filtered = {}
        local needle = filterText:lower()
        for _, option in ipairs(optionsList) do
            if needle == "" or option:lower():find(needle, 1, true) then
                filtered[#filtered + 1] = option
            end
        end
    end
    recomputeFiltered()

    local function relayout()
        local visibleRows = math.min(#filtered, MAX_VISIBLE_ROWS)
        local rowsH = visibleRows * rowH + listPad * 2
        local filterOffset = showFilter and filterH or 0
        listHeight = filterOffset + rowsH
        filterBox.Visible = showFilter
        optionsFrame.Position = UDim2.fromOffset(SPACE_2, headerH + descExtra)
        optionsFrame.Size = UDim2.new(1, -16, 0, listHeight)
        listScroll.Position = UDim2.fromOffset(0, filterOffset)
        listScroll.Size = UDim2.new(1, 0, 0, rowsH)
        listScroll.CanvasSize = UDim2.new(0, 0, 0, #filtered * rowH + listPad * 2)
        card.Size = UDim2.new(1, 0, 0, headerH + descExtra + (expanded and listHeight or 0))
    end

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

    -- Rows are rebuilt whenever SetOptions swaps the list or the filter changes,
    -- so their connections live locally and die with the button.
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
        for index, option in ipairs(filtered) do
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
            }, listScroll)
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
                if (el and el._destroyed) or el.Disabled or not onRowClick then
                    return
                end
                onRowClick(row, index)
            end)
        end
        relayout()
    end

    local function notifyChanged()
        local value = getFlagValue()
        if flag then
            Library.Flags[flag] = value
        end
        win:_notifyChanged()
        fireChange(el, opts, value)
    end

    local setExpanded: (boolean) -> ()

    onRowClick = function(row)
        if el._destroyed or el.Disabled then
            return
        end
        if multiple then
            selectedMap[row.option] = (not selectedMap[row.option]) or nil
            paint()
            notifyChanged()
        else
            singleValue = row.option
            setExpanded(false)
            paint()
            notifyChanged()
        end
    end

    setExpanded = function(nextExpanded: boolean)
        if el and el._destroyed then
            return
        end
        if nextExpanded and (el.Disabled or #optionsList == 0) then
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
        if not nextExpanded and filterText ~= "" then
            filterText = ""
            filterBox.Text = ""
            recomputeFiltered()
            rebuildRows()
        end
        expanded = nextExpanded
        optionsFrame.Visible = expanded
        relayout()
        if expanded then
            win._openDropdown = el
        elseif win._openDropdown == el then
            win._openDropdown = nil
        end
        paint()
    end

    rebuildRows()

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = nameLabel,
        _onDescription = function(hasDesc: boolean)
            descExtra = hasDesc and DESCRIPTION_EXTRA or 0
            relayout()
        end,
        _onDisabledChanged = function(value: boolean)
            if value then
                headerHovered = false
                if expanded then
                    setExpanded(false)
                end
                paint()
            end
        end,
    }
    initElement(el, win, tab, true, opts)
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
        for i = #rowConns, 1, -1 do
            rowConns[i]:Disconnect()
            rowConns[i] = nil
        end
        baseDestroy(self)
    end

    win._maid:Add(headerHit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        headerHovered = true
        paint()
    end))
    win._maid:Add(headerHit.MouseLeave:Connect(function()
        headerHovered = false
        paint()
    end))
    win._maid:Add(headerHit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setExpanded(not expanded)
    end))
    win._maid:Add(filterBox:GetPropertyChangedSignal("Text"):Connect(function()
        if el._destroyed then
            return
        end
        local text = filterBox.Text or ""
        if text == filterText then
            return
        end
        filterText = text
        recomputeFiltered()
        rebuildRows()
        paint()
    end))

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
                fireChange(el, opts, arr)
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
                fireChange(el, opts, singleValue)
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
        showFilter = #optionsList > MAX_VISIBLE_ROWS
        if filterText ~= "" then
            filterText = ""
            filterBox.Text = ""
        end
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
        recomputeFiltered()
        rebuildRows()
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
    local nameLabel = makeNameLabel(win, card, title, 124, headerH)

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
    local descExtra = 0
    local dragSV = false
    local dragHue = false
    local el: any

    local function relayoutPicker()
        picker.Position = UDim2.fromOffset(0, headerH + descExtra)
        card.Size = UDim2.new(1, 0, 0, headerH + descExtra + (expanded and pickerH or 0))
    end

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
            fireChange(el, opts, currentColor)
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
        if nextExpanded and el.Disabled then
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
        picker.Visible = expanded
        relayoutPicker()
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
        _svHit = svHit,
        _hueHit = hueHit,
        _titleLabel = nameLabel,
        _onDescription = function(hasDesc: boolean)
            descExtra = hasDesc and DESCRIPTION_EXTRA or 0
            relayoutPicker()
        end,
        _onDisabledChanged = function(value: boolean)
            if value then
                dragSV = false
                dragHue = false
                headerHovered = false
                if expanded then
                    setExpanded(false)
                end
                paintHeader()
            end
        end,
    }
    initElement(el, win, tab, true, opts)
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

    local function resolveColor(color: any): Color3?
        if typeof(color) == "Color3" then
            return color
        end
        if type(color) == "string" then
            return hexToColor3(color)
        end
        return nil
    end

    el.Set = function(self, color: any)
        if self._destroyed then
            return
        end
        local resolved = resolveColor(color)
        if not resolved then
            return
        end
        applyFromColor(resolved)
        paint()
        commit(true)
    end
    el.Get = function()
        return currentColor
    end
    el._silentSet = function(color: any)
        local resolved = resolveColor(color)
        if not resolved then
            return
        end
        applyFromColor(resolved)
        paint()
        commit(false)
    end

    win:_listen(function()
        paint()
    end)

    win._maid:Add(headerHit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        headerHovered = true
        paintHeader()
    end))
    win._maid:Add(headerHit.MouseLeave:Connect(function()
        headerHovered = false
        paintHeader()
    end))
    win._maid:Add(headerHit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setExpanded(not expanded)
    end))

    -- Swatch chip doubles as a copy-hex button: click copies RRGGBB, label
    -- confirms for a beat, then restores the live hex readout.
    local copyHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 13,
    }, swatchChip)
    local copyResetToken = 0
    win._maid:Add(copyHit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        local ri = math.clamp(math.floor(currentColor.R * 255 + 0.5), 0, 255)
        local gi = math.clamp(math.floor(currentColor.G * 255 + 0.5), 0, 255)
        local bi = math.clamp(math.floor(currentColor.B * 255 + 0.5), 0, 255)
        local hex = string.format("%02X%02X%02X", ri, gi, bi)
        local copied = false
        if type(setclipboard) == "function" then
            local ok = pcall(setclipboard, hex)
            copied = ok
        end
        copyResetToken += 1
        local token = copyResetToken
        swatchLabel.Text = copied and "Copied" or hex
        task.delay(0.8, function()
            if token == copyResetToken and not el._destroyed and swatchLabel.Parent then
                paint()
            end
        end)
    end))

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

    local function onColorPointer(input: InputObject)
        if el._destroyed or el.Disabled then
            win._pointer:End(el)
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        if dragSV then
            updateSV(input)
        elseif dragHue then
            updateHue(input)
        end
    end

    local function onColorPointerEnded(input: InputObject)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragSV = false
            dragHue = false
            win._pointer:End(el)
        end
    end

    win._maid:Add(svHit.InputBegan:Connect(function(input)
        if el._destroyed or el.Disabled then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragSV = true
            updateSV(input)
            win._pointer:Begin(el, { Changed = onColorPointer, Ended = onColorPointerEnded, Origin = svHit })
        end
    end))
    win._maid:Add(hueHit.InputBegan:Connect(function(input)
        if el._destroyed or el.Disabled then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragHue = true
            updateHue(input)
            win._pointer:Begin(el, { Changed = onColorPointer, Ended = onColorPointerEnded, Origin = hueHit })
        end
    end))

    local function commitRGBBoxes()
        if el._destroyed or el.Disabled then
            paint()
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
    end
    win._maid:Add(rBox.FocusLost:Connect(commitRGBBoxes))
    win._maid:Add(gBox.FocusLost:Connect(commitRGBBoxes))
    win._maid:Add(bBox.FocusLost:Connect(commitRGBBoxes))
    win._maid:Add(hexBox.FocusLost:Connect(function()
        if el._destroyed or el.Disabled then
            paint()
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

