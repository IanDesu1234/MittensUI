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

-- Oasis-style element row shell: transparent frame (no fill, no stroke). The
-- title sits left and the control right; fixed height keeps the module card's
-- auto-Y body sizing unchanged.
local function makeCard(win: any, tab: any, height: number, parentOverride: Instance?)
    local parent = parentOverride or tab._page
    local card = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = win:_order(tab._page),
        ClipsDescendants = false,
        ZIndex = 6,
    }, parent)
    return card, nil
end

local function makeNameLabel(win: any, card: Instance, text: string, widthOffset: number?, headerHeight: number?)
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = headerHeight and UDim2.new(1, -(widthOffset or 0), 0, headerHeight) or UDim2.new(1, -(widthOffset or 0), 1, 0),
        BackgroundTransparency = 1,
        Text = text,
        FontFace = FONT_MED,
        TextSize = 12,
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
        win:_corner(veil, R_CHIP)
        win:_bind(veil, "BackgroundColor3", "Surface")
        el._veil = veil
    end

    if container and el._descriptionEnabled ~= false then
        local descLabel = win:_new("TextLabel", {
            Name = "Description",
            Position = UDim2.new(0, 0, 0, math.max(0, baseHeight - 4)),
            Size = UDim2.new(1, 0, 0, 16),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT,
            TextSize = 11,
            TextColor3 = themeColor("TextMuted"),
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Visible = false,
            ZIndex = 9,
        }, container)
        win:_bind(descLabel, "TextColor3", "TextMuted")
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
        el._descLabel.Position = UDim2.new(0, 0, 0, math.max(0, baseHeight - 4))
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
        if self.Container then
            removeFromList(tab._decor, self.Container)
        end
        Library:_unregisterFlag(win, self.Flag, self)
        if self._tooltip and type(self._tooltip.Remove) == "function" then
            pcall(self._tooltip.Remove, self._tooltip)
        end
        self._tooltip = nil
        -- Per-element scope maid (Stage 9): disconnect input listeners and
        -- release theme bindings/listeners at element teardown, not window close.
        if self._scopeMaid then
            self._scopeMaid:Destroy()
            self._scopeMaid = nil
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
        Library:_registerFlag(win, el)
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
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, -2, 1, 0),
        BackgroundTransparency = 1,
        Text = string.upper(tostring(name or "Section")),
        FontFace = FONT_BOLD,
        TextSize = TEXT_SIZE.Footer,
        TextColor3 = themeColor("TextMuted"),
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, holder)
    win:_bind(label, "TextColor3", "TextMuted")

    -- Fading hairline trailing the label: measures the text so the rule starts
    -- a fixed 10 px after the last glyph, never runs under it.
    local rule = win:_new("Frame", {
        Position = UDim2.new(0, 60, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.new(0, 0, 0, 1),
        BackgroundColor3 = themeColor("Divider"),
        BorderSizePixel = 0,
        ZIndex = 6,
    }, holder)
    win:_bind(rule, "BackgroundColor3", "Divider")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, rule)
    -- Oasis default card content width: (590 - 10) / 2 - 7 - 2*12 = 259.
    local RULE_FALLBACK = (WINDOW_WIDTH - SIDEBAR_WIDTH - 26 - CARD_GAP) / 2 - 7 - 2 * CARD_PAD_X
    local function layoutRule(text: string)
        local width = 56
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, TEXT_SIZE.Footer, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            width = bounds.X
        end
        -- The rule tracks the live holder width so it fits a two-column module
        -- card as cleanly as the old full-width page.
        local holderW = holder.AbsoluteSize.X
        local maxW = holderW > 32 and holderW or RULE_FALLBACK
        local x = width + 10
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

function Elements.Divider(win, tab, opts: any?)
    local caption = ""
    if type(opts) == "string" then
        caption = opts
    elseif type(opts) == "table" then
        caption = tostring(opts.Caption or opts.Text or opts.Title or opts.Name or "")
    end
    local hasCaption = caption ~= ""
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, hasCaption and 16 or 7),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local function makeLine(flip: boolean)
        local line = win:_new("Frame", {
            Position = UDim2.new(0, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundColor3 = themeColor("Divider"),
            BorderSizePixel = 0,
            ZIndex = 7,
        }, holder)
        win:_bind(line, "BackgroundColor3", "Divider")
        win:_new("UIGradient", {
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, flip and 0 or 1),
                NumberSequenceKeypoint.new(1, flip and 1 or 0),
            }),
        }, line)
        return line
    end

    if not hasCaption then
        local single = makeLine(false)
        local grad = single:FindFirstChildOfClass("UIGradient")
        if grad then
            grad.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1),
                NumberSequenceKeypoint.new(0.5, 0),
                NumberSequenceKeypoint.new(1, 1),
            })
        end
    else
        local left = makeLine(false)
        local right = makeLine(true)
        local capLabel = win:_new("TextLabel", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = caption,
            FontFace = FONT_BOLD,
            TextSize = TEXT_SIZE.Footer,
            TextColor3 = themeColor("TextMuted"),
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 8,
        }, holder)
        win:_bind(capLabel, "TextColor3", "TextMuted")
        local function layout()
            local capW = 40
            local ok, bounds = pcall(function()
                return TextService:GetTextSize(caption, TEXT_SIZE.Footer, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
            end)
            if ok and bounds and typeof(bounds) == "Vector2" then
                capW = bounds.X
            end
            local holderW = holder.AbsoluteSize.X
            local w = holderW > 0 and holderW or 280
            local gap = 8
            local half = math.floor(w * 0.5)
            local capHalf = math.ceil(capW * 0.5) + gap
            left.Position = UDim2.new(0, 0, 0.5, 0)
            left.Size = UDim2.new(0, math.max(0, half - capHalf), 0, 1)
            right.Position = UDim2.new(0, half + capHalf, 0.5, 0)
            right.Size = UDim2.new(0, math.max(0, w - (half + capHalf)), 0, 1)
        end
        layout()
        win._maid:Add(holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
            if holder.Parent then
                layout()
            end
        end))
    end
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
    -- The 4th arg is the legacy icon; a table carries Oasis Label options.
    local opts = type(icon) == "table" and icon or nil
    if opts then
        icon = opts.Icon
    end
    local textSize = opts and tonumber(opts.Size) or 12
    local rich = not (opts and opts.RichText == false)
    local titleColor = theme.TextDim or theme.SubText
    local valueColor = theme.Text
    if opts then
        if typeof(opts.Color) == "Color3" then
            titleColor = opts.Color
        elseif type(opts.Color) == "string" and typeof(theme[opts.Color]) == "Color3" then
            titleColor = theme[opts.Color]
        end
        if typeof(opts.ValueColor) == "Color3" then
            valueColor = opts.ValueColor
        elseif type(opts.ValueColor) == "string" and typeof(theme[opts.ValueColor]) == "Color3" then
            valueColor = theme[opts.ValueColor]
        end
    end

    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local textX = 0
    if icon ~= nil then
        local iconObj, isText, tintKey = createIcon(Library, holder, icon, 14, {
            Position = UDim2.new(0, 7, 0, 9),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 7,
        })
        if isText then
            win:_bind(iconObj, "TextColor3", "TextMuted")
        elseif tintKey then
            win:_bind(iconObj, "ImageColor3", tintKey)
        end
        textX = 18
    end

    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(textX, 0),
        Size = UDim2.new(1, -textX, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = tostring(text or ""),
        FontFace = FONT,
        TextSize = textSize,
        TextColor3 = titleColor,
        RichText = rich,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 7,
    }, holder)

    local valueText: string? = opts and opts.Value ~= nil and tostring(opts.Value) or nil
    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.new(0, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = valueText or "",
        FontFace = FONT_BOLD,
        TextSize = textSize,
        TextColor3 = valueColor,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        Visible = valueText ~= nil,
        ZIndex = 7,
    }, holder)

    local current = tostring(text or "")
    local el: any

    local function layout()
        if el and el._destroyed then
            return
        end
        local w = holder.AbsoluteSize.X
        if w <= 0 then
            w = 300
        end
        local reserve = 0
        if valueText and valueText ~= "" then
            local vw = 40
            local ok, bounds = pcall(function()
                return TextService:GetTextSize(valueText, textSize, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
            end)
            if ok and bounds and typeof(bounds) == "Vector2" then
                vw = math.ceil(bounds.X)
            end
            vw = math.min(vw, math.floor(w * 0.6))
            valueLabel.Size = UDim2.new(0, vw, 0, 16)
            valueLabel.Visible = true
            reserve = vw + 8
        else
            valueLabel.Visible = false
        end
        label.Size = UDim2.new(1, -(textX + reserve), 0, 0)
    end

    local function syncHeight()
        if el and el._destroyed then
            return
        end
        local th = math.max(20, math.ceil(label.AbsoluteSize.Y))
        if math.abs(holder.Size.Y.Offset - th) > 0.5 then
            holder.Size = UDim2.new(1, 0, 0, th)
        end
    end

    el = {
        Container = holder,
        Name = tostring(text or "Label"),
        _titleLabel = label,
        Set = function(self, value: any)
            if self._destroyed then
                return
            end
            if type(value) == "table" then
                if value.Title ~= nil then
                    value = value.Title
                elseif value.Text ~= nil then
                    value = value.Text
                end
            end
            local nextText = tostring(value or "")
            local changed = nextText ~= current
            current = nextText
            label.Text = current
            self.Name = current
            if changed then
                fireChange(self, opts, current)
            end
        end,
        Get = function()
            return current
        end,
    }
    layout()
    win._maid:Add(holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
    win._maid:Add(label:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncHeight))
    local result = initElement(el, win, tab, true)
    result.SetValue = function(self, value: any)
        if self._destroyed then
            return self
        end
        valueText = value == nil and "" or tostring(value)
        valueLabel.Text = valueText
        layout()
        return self
    end
    result.SetValueColor = function(self, color: any)
        if self._destroyed then
            return self
        end
        if typeof(color) == "Color3" then
            valueLabel.TextColor3 = color
        elseif type(color) == "string" and typeof(Library._theme[color]) == "Color3" then
            valueLabel.TextColor3 = Library._theme[color]
        end
        return self
    end
    return result
end

-- Oasis paragraph box: padding top 9 / right 10 / bottom 10, left 32 with icon else 10.
-- Oasis paragraph text width: card content 259 minus the box's 10px side pads = 239.
local PARAGRAPH_TEXT_WIDTH = (WINDOW_WIDTH - SIDEBAR_WIDTH - 26 - CARD_GAP) / 2 - 7 - 2 * CARD_PAD_X - 20

local function measureWrapped(text: string, size: number, width: number): number
    if text == "" then
        return 0
    end
    local ok, bounds = pcall(function()
        return TextService:GetTextSize(text, size, FONT_ENUM.FONT, Vector2.new(width, 10000))
    end)
    if ok and bounds and typeof(bounds) == "Vector2" then
        return math.max(16, math.ceil(bounds.Y))
    end
    return 32
end

function Elements.Paragraph(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Title or opts.Name or "")
    local content = tostring(opts.Content or "")
    local hasIcon = opts.Icon ~= nil
    local padTop, padRight, padBottom = 9, 10, 10
    local padLeft = hasIcon and 32 or 10
    local gap = 3
    local titleH = title ~= "" and 17 or 0

    local card = makeCard(win, tab, padTop + titleH + 18 + padBottom)
    card.BackgroundColor3 = theme.Elevated
    card.BackgroundTransparency = 0.35
    win:_corner(card, R_CHIP)
    win:_bind(card, "BackgroundColor3", "Elevated")
    if hasIcon then
        local iconObj, isText, tintKey = createIcon(Library, card, opts.Icon, 14, {
            Position = UDim2.fromOffset(11 + 7, 10 + 7),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 7,
        })
        if isText then
            win:_bind(iconObj, "TextColor3", "Accent")
        elseif tintKey then
            win:_bind(iconObj, "ImageColor3", tintKey)
        end
    end
    local function liveContentWidth(): number
        local w = card.AbsoluteSize.X
        if w > (padLeft + padRight) then
            return w - padLeft - padRight
        end
        return PARAGRAPH_TEXT_WIDTH
    end
    local contentH = measureWrapped(content, 11, liveContentWidth())
    local y = padTop
    -- Title label is always built (hidden while empty) so Rayfield-style
    -- Paragraph:Set({ Title = ..., Content = ... }) can add a title later.
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(padLeft, padTop),
        Size = UDim2.new(1, -(padLeft + padRight), 0, titleH),
        BackgroundTransparency = 1,
        Text = title,
        Visible = title ~= "",
        FontFace = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(titleLabel, "TextColor3", "Text")
    if title ~= "" then
        y += titleH + gap
    end
    local contentLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(padLeft, y),
        Size = UDim2.new(1, -(padLeft + padRight), 0, contentH),
        BackgroundTransparency = 1,
        Text = content,
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = themeColor("TextDim"),
        RichText = true,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 7,
    }, card)
    win:_bind(contentLabel, "TextColor3", "TextDim")

    local descriptionText = ""
    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(padLeft, 0),
        Size = UDim2.new(1, -(padLeft + padRight), 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = themeColor("TextMuted"),
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 7,
    }, card)
    win:_bind(descLabel, "TextColor3", "TextMuted")

    local el: any
    local function layoutParagraph()
        local hasDesc = descriptionText ~= ""
        local hasTitle = titleH > 0
        titleLabel.Visible = hasTitle
        titleLabel.Text = title
        titleLabel.Size = UDim2.new(1, -(padLeft + padRight), 0, titleH)
        contentLabel.Position = UDim2.fromOffset(padLeft, padTop + (hasTitle and (titleH + gap) or 0))
        local bodyH = padTop + titleH + ((hasTitle and contentH > 0) and gap or 0) + contentH + padBottom
        contentLabel.Size = UDim2.new(1, -(padLeft + padRight), 0, contentH)
        descLabel.Visible = hasDesc
        if hasDesc then
            descLabel.Text = descriptionText
            descLabel.Position = UDim2.fromOffset(padLeft, bodyH + 2)
        end
        card.Size = UDim2.new(1, 0, 0, bodyH + (hasDesc and DESCRIPTION_EXTRA or 0))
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
        Set = function(self, value: any)
            if self._destroyed then
                return
            end
            local nextTitle = title
            local nextContent = content
            if type(value) == "table" then
                -- Rayfield compatibility: Paragraph:Set({ Title = ..., Content = ... }).
                if value.Title ~= nil or value.Name ~= nil then
                    nextTitle = tostring(value.Title or value.Name or "")
                end
                if value.Content ~= nil then
                    nextContent = tostring(value.Content or "")
                elseif value.Desc ~= nil then
                    nextContent = tostring(value.Desc or "")
                end
            else
                nextContent = tostring(value or "")
            end
            local changed = nextContent ~= content or nextTitle ~= title
            title = nextTitle
            content = nextContent
            titleH = title ~= "" and 17 or 0
            if title ~= "" then
                self.Name = title
            else
                self.Name = content ~= "" and content:sub(1, 24) or "Paragraph"
            end
            contentH = measureWrapped(content, 11, liveContentWidth())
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
    el.SetContent = function(self, text: any)
        return self:Set(text)
    end
    win._maid:Add(card:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if el._destroyed or not card.Parent then
            return
        end
        local h = measureWrapped(content, 11, liveContentWidth())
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
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(90, 16),
        BackgroundTransparency = 1,
        Text = trendText,
        FontFace = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.Accent,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(130, 18),
        BackgroundTransparency = 1,
        Text = tostring(opts.Value or ""),
        FontFace = FONT_CODE,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "TextDim")

    -- Value then delta, flush right: measure both strings so the pair reads as
    -- one figure with a delta and never overlaps when the value grows.
    local function measureStatText(text: string, size: number): number
        if text == "" then
            return 0
        end
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, size, FONT_ENUM.FONT_CODE, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return bounds.X
        end
        return 0
    end
    local rowCompact = false
    local function layoutTrend()
        local valueW = measureStatText(valueLabel.Text, 12)
        local trendW = measureStatText(trendLabel.Text, 11)
        local trendBox = trendW > 0 and math.ceil(trendW) or 0
        local gap = trendBox > 0 and 8 or 0
        trendLabel.Visible = trendBox > 0
        trendLabel.Size = UDim2.fromOffset(math.max(1, trendBox), 16)
        local yScale = rowCompact and 0 or 0.5
        local yOffset = rowCompact and 22 or 0
        trendLabel.Position = UDim2.new(1, 0, yScale, yOffset)
        valueLabel.Position = UDim2.new(1, -(trendBox + gap), yScale, yOffset)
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

    local card = makeCard(win, tab, 50)
    local nameLabel = makeNameLabel(win, card, title, 140, 20)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.fromOffset(130, 20),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "TextDim")

    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 28),
        Size = UDim2.new(1, 0, 0, 6),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, 99)
    win:_bind(track, "BackgroundColor3", "Elevated")

    local customFill = typeof(opts.Color) == "Color3" and opts.Color or nil
    local fill = win:_new("Frame", {
        Size = UDim2.new(percent, 0, 1, 0),
        BackgroundColor3 = customFill or theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(fill, 99)
    if not customFill then
        win:_bind(fill, "BackgroundColor3", "Accent")
    end

    local function paintLabel()
        valueLabel.Text = (`{formatNumber(current)} / {formatNumber(maxValue)}{suffix}`)
    end
    paintLabel()
    if flag then
        Library:_setFlag(win, flag, current)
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
            Library:_cancelTween(fill, "size")
            fill.Size = targetSize
        else
            Library:_tween(fill, "size", TweenInfo.new(MOTION.Float, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = targetSize })
        end
        paintLabel()
        if flag then
            Library:_setFlag(win, flag, current)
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
    local nameLabel = makeNameLabel(win, card, title, 56, 24)

    local clearBtn = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 1),
        Size = UDim2.fromOffset(46, 22),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        FontFace = FONT_MED,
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
        FontFace = FONT_MED,
        TextSize = 11,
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
        local fill = clearPressed and t.Elevated:Lerp(t.Shadow, 0.12) or (clearHovered and t.ElevatedHover or t.Elevated)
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
        Position = UDim2.fromOffset(0, 28),
        Size = UDim2.new(1, 0, 0, 140),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 0.25,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = theme.Divider,
        ClipsDescendants = true,
        ZIndex = 7,
    }, card)
    win:_corner(logFrame, 6)
    win:_stroke(logFrame, 1)
    win:_bind(logFrame, "BackgroundColor3", "Background")
    win:_bind(logFrame, "ScrollBarImageColor3", "Divider")
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 2),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, logFrame)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 8),
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 10),
    }, logFrame)

    local lines = {}
    local lineOrder = 0
    local VALID_COLOR_KEYS = {
        SubText = true, TextDim = true, Text = true, Accent = true, Danger = true,
        Success = true, Warning = true,
    }
    local COLOR_ALIASES = {
        info = "TextDim", warn = "Warning", warning = "Warning",
        error = "Danger", success = "Success", danger = "Danger",
        accent = "Accent", text = "Text", subtext = "TextDim",
    }
    local function resolveColorKey(colorKey: any): string
        if type(colorKey) ~= "string" then
            return "TextDim"
        end
        if VALID_COLOR_KEYS[colorKey] then
            return colorKey
        end
        local mapped = COLOR_ALIASES[colorKey:lower()]
        if mapped and VALID_COLOR_KEYS[mapped] then
            return mapped
        end
        return "TextDim"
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
            FontFace = FONT_CODE,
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
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    win:_corner(btn, R_CHIP)
    local stroke = win:_stroke(btn, 1)

    -- Oasis button: full-width h30 r6, 12 SemiBold, centered icon + label group.
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 1, 0),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, btn)

    local el: any
    local iconObj: any = nil
    local iconIsText = false
    local function layoutLabel()
        if iconObj then
            local tw = 0
            local ok, bounds = pcall(function()
                return TextService:GetTextSize(label.Text, 12, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
            end)
            if ok and bounds and typeof(bounds) == "Vector2" then
                tw = bounds.X
            end
            local bw = btn.AbsoluteSize.X
            if bw <= 0 then
                bw = 200
            end
            local total = 14 + 6 + tw
            local x = math.max(8, math.floor((bw - total) * 0.5))
            iconObj.Position = UDim2.new(0, x, 0.5, 0)
            iconObj.AnchorPoint = Vector2.new(0, 0.5)
            label.Position = UDim2.new(0, x + 14 + 6, 0, 0)
            label.Size = UDim2.new(1, -(x + 14 + 6 + 8), 1, 0)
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
        iconIsText = false
        if icon ~= nil then
            local obj, isText, tintKey = createIcon(win, btn, icon, 14, {
                Position = UDim2.fromOffset(12, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                ZIndex = 8,
            })
            iconObj = obj
            iconIsText = isText == true
            -- Colour is owned by paint() so style/hover/disabled states land.
            if not iconIsText then
                local startColor = style == "Primary" and theme.OnAccent or (style == "Danger" and theme.Danger or theme.TextDim or theme.SubText)
                iconObj.ImageColor3 = startColor
            end
        end
        layoutLabel()
        el._titleSize = label.Size
        if el._descLabel and el._descLabel.Visible then
            label.Size = UDim2.new(label.Size.X.Scale, label.Size.X.Offset, 0, 30)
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
            layoutLabel()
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
        local fill, textColor, iconColor, bgTransp
        if style == "Primary" then
            textColor = current.OnAccent
            iconColor = current.OnAccent
            fill = current.Accent
            bgTransp = hovered and 0 or 0.08
            if pressed then
                fill = blend(fill, current.Shadow, 0.18)
            end
        elseif style == "Danger" then
            textColor = current.Danger
            iconColor = current.Danger
            fill = hovered and current.ElevatedHover or current.Elevated
            bgTransp = 0.15
            if pressed then
                fill = blend(fill, current.Danger, 0.28)
            end
        else
            textColor = current.Text
            iconColor = current.TextDim or current.SubText
            fill = hovered and current.ElevatedHover or current.Elevated
            bgTransp = 0.15
            if pressed then
                fill = blend(fill, current.Shadow, 0.25)
            end
        end
        if disabled then
            textColor = current.SubText
            iconColor = current.SubText
        end
        btn.BackgroundColor3 = fill
        btn.BackgroundTransparency = disabled and math.min(1, bgTransp + 0.35) or bgTransp
        label.TextColor3 = textColor
        label.TextTransparency = disabled and OPACITY.Disabled or 0
        if iconObj and iconObj.Parent then
            if iconIsText then
                iconObj.TextColor3 = iconColor
                iconObj.TextTransparency = disabled and OPACITY.Disabled or 0
            else
                iconObj.ImageColor3 = iconColor
                iconObj.ImageTransparency = disabled and OPACITY.Disabled or 0
            end
        end
        stroke.Color = style == "Danger" and current.Danger or current.Stroke
        stroke.Transparency = style == "Primary" and 1
            or (style == "Danger" and 0.6)
            or (current.StrokeTransparency + 0.1)
    end
    win:_listen(paint)
    paint()
    applyIcon(opts.Icon)
    win._maid:Add(btn:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutLabel))

    local function tweenScale(target: number, duration: number)
        Library:_tween(scale, "scale", TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = target })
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

    -- Oasis pill switch: 30x16 track, 10px knob, 3px inset.
    local track = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, -8),
        Size = UDim2.fromOffset(30, 16),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, 99)
    local trackStroke = win:_stroke(track, 1)

    local knob = win:_new("Frame", {
        Position = UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(10, 10),
        BackgroundColor3 = theme.SubText,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(knob, 99)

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
        -- Row shell is transparent; hover leaves the switch itself unchanged.
    end

    local function paint(animated: boolean)
        local t = Library._theme
        local trackColor = value and t.Accent or t.Elevated
        local knobColor = value and t.OnAccent or (t.TextDim or t.SubText)
        local targetPos = UDim2.fromOffset(value and 17 or 3, 3)
        local targetStroke = value and 1 or t.StrokeTransparency
        if animated then
            local info = TweenInfo.new(0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(track, "bg", info, { BackgroundColor3 = trackColor })
            Library:_tween(trackStroke, "transp", info, { Transparency = targetStroke })
            Library:_tween(knob, "pos", info, { Position = targetPos })
            Library:_tween(knob, "bg", info, { BackgroundColor3 = knobColor })
        else
            Library:_cancelTween(track, "bg")
            Library:_cancelTween(trackStroke, "transp")
            Library:_cancelTween(knob, "pos")
            Library:_cancelTween(knob, "bg")
            track.BackgroundColor3 = trackColor
            trackStroke.Transparency = targetStroke
            knob.Position = targetPos
            knob.BackgroundColor3 = knobColor
        end
    end

    paint(false)
    paintHover()
    win:_listen(function()
        paint(false)
        paintHover()
    end)

    if flag then
        Library:_setFlag(win, flag, value)
    end

    local el: any
    local function setValue(raw: any, silent: boolean)
        local newValue = raw == true
        local changed = newValue ~= value
        value = newValue
        paint(not silent)
        if flag then
            Library:_setFlag(win, flag, value)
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
            track.Position = hasDesc and UDim2.new(1, 0, 0, 14) or UDim2.new(1, 0, 0.5, -8)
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

    local showRange = opts.ShowRange ~= false
    local showButtons = opts.Buttons == true
    local trackY = 26
    local valueBox: any = nil
    local card, cardPlate = makeCard(win, tab, showRange and 64 or 46)
    local nameLabel = makeNameLabel(win, card, title, 112, 20)

    -- Oasis value box: h20 r5, min width 34, 11 SemiBold Text, editable.
    valueBox = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.fromOffset(34, 20),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        AutoButtonColor = false,
        ZIndex = 8,
    }, card)
    win:_corner(valueBox, 5)
    win:_stroke(valueBox, 1)
    win:_bind(valueBox, "BackgroundColor3", "Elevated")
    win:_bind(valueBox, "TextColor3", "Text")
    local valueLabel = valueBox

    local hit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, trackY),
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    -- Oasis rail: h4 pill, Elevated @0.15, Accent -> AccentAlt gradient fill.
    local railLeft = showButtons and 22 or 0
    local railRight = showButtons and -22 or 0
    local track = win:_new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, railLeft, 0.5, 0),
        Size = UDim2.new(1, railRight - railLeft, 0, 4),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, hit)
    win:_corner(track, 99)
    win:_bind(track, "BackgroundColor3", "Elevated")

    local fill = win:_new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(fill, 99)
    win:_bind(fill, "BackgroundColor3", "Accent")
    local fillGradient = win:_new("UIGradient", {
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, fill)

    -- Oasis knob: 12x12 circle, Text fill, Accent 2px ring, UIScale 0.85 -> 1 -> 1.15.
    local handle = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0, trackY + 8),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = theme.Text,
        BorderSizePixel = 0,
        ZIndex = 12,
    }, card)
    win:_corner(handle, 99)
    win:_bind(handle, "BackgroundColor3", "Text")
    local handleRing = win:_new("UIStroke", {
        Thickness = 2,
        Color = theme.Accent,
        Transparency = 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, handle)
    win:_bind(handleRing, "Color", "Accent")
    local handleScale = win:_new("UIScale", { Scale = 0.85 }, handle)

    -- Optional 16x16 minus/plus steppers inside the track row (opts.Buttons).
    local minusBtn: any = nil
    local plusBtn: any = nil
    if showButtons then
        local function makeStepper(icon: string, anchorX: number)
            local btn = win:_new("TextButton", {
                AnchorPoint = Vector2.new(anchorX, 0.5),
                Position = UDim2.new(anchorX, 0, 0.5, 0),
                Size = UDim2.fromOffset(16, 16),
                BackgroundTransparency = 1,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 11,
            }, hit)
            local glyph, isText, tintKey = createIcon(win, btn, icon, 14, {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromScale(0.5, 0.5),
                ZIndex = 11,
            })
            local function tint(key: string)
                local color = themeColor(key)
                if isText then
                    glyph.TextColor3 = color
                else
                    glyph.ImageColor3 = color
                end
            end
            tint("TextMuted")
            win._maid:Add(btn.MouseEnter:Connect(function()
                if el and not el.Disabled then
                    tint("Text")
                end
            end))
            win._maid:Add(btn.MouseLeave:Connect(function()
                tint("TextMuted")
            end))
            return btn
        end
        minusBtn = makeStepper("minus", 0)
        plusBtn = makeStepper("plus", 1)
    end

    -- Range captions under the track: tiny, quiet, always readable.
    local minCaption: any = nil
    local maxCaption: any = nil
    if showRange then
        minCaption = win:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 46),
            Size = UDim2.new(0.5, 0, 0, 12),
            BackgroundTransparency = 1,
            Text = `{formatNumber(minValue)}{suffix}`,
            FontFace = FONT,
            TextSize = 10,
            TextColor3 = themeColor("TextMuted"),
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(minCaption, "TextColor3", "TextMuted")
        maxCaption = win:_new("TextLabel", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, 0, 0, 46),
            Size = UDim2.new(0.5, 0, 0, 12),
            BackgroundTransparency = 1,
            Text = `{formatNumber(maxValue)}{suffix}`,
            FontFace = FONT,
            TextSize = 10,
            TextColor3 = themeColor("TextMuted"),
            TextXAlignment = Enum.TextXAlignment.Right,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(maxCaption, "TextColor3", "TextMuted")
    end

    local hovered = false
    local valueHovered = false
    local dragging = false
    local function paintHover()
        if not card.Parent then
            return
        end
        valueBox.BackgroundColor3 = valueHovered and themeColor("ElevatedHover") or themeColor("Elevated")
        local scale = dragging and 1.15 or (hovered and 1.0 or 0.85)
        Library:_tween(handleScale, "scale", TweenInfo.new(0.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = scale })
    end

    local function paint(animate: boolean)
        local t = Library._theme
        local percent = (current - minValue) / (maxValue - minValue)
        local targetSize = UDim2.new(percent, 0, 1, 0)
        local targetPos = UDim2.new(percent, 0, 0, trackY + 8)
        if animate then
            local info = TweenInfo.new(0.12, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(fill, "size", info, { Size = targetSize })
            Library:_tween(handle, "pos", info, { Position = targetPos })
        else
            Library:_cancelTween(fill, "size")
            Library:_cancelTween(handle, "pos")
            fill.Size = targetSize
            handle.Position = targetPos
        end
        fillGradient.Color = ColorSequence.new(t.Accent, t.AccentAlt)
        local text = `{formatNumber(current)}{suffix}`
        valueBox.Text = text
        local textW = 24
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, 11, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            textW = math.ceil(bounds.X)
        end
        valueBox.Size = UDim2.fromOffset(math.max(34, textW + 14), 20)
    end

    paint(false)
    paintHover()
    win:_listen(function()
        paint(false)
        paintHover()
    end)

    if flag then
        Library:_setFlag(win, flag, current)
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
            Library:_setFlag(win, flag, current)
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
        local abs = track.AbsolutePosition
        local width = track.AbsoluteSize.X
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

    win._maid:Add(valueLabel.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        valueHovered = true
        paintHover()
    end))
    win._maid:Add(valueLabel.MouseLeave:Connect(function()
        valueHovered = false
        paintHover()
    end))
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
            BackgroundColor3 = theme.ElevatedHover,
            BorderSizePixel = 0,
            Text = formatNumber(current),
            FontFace = FONT_BOLD,
            TextSize = 11,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            ClearTextOnFocus = false,
            ZIndex = 12,
        }, card)
        win:_corner(edit, 5)
        local editStroke = win:_stroke(edit, 1)
        editStroke.Color = theme.Accent
        editStroke.Transparency = 0.2
        win:_bind(edit, "BackgroundColor3", "ElevatedHover")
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

    if minusBtn then
        win._maid:Add(minusBtn.MouseButton1Click:Connect(function()
            if el._destroyed or el.Disabled then
                return
            end
            setValue(clampToStep(current - increment), false)
        end))
    end
    if plusBtn then
        win._maid:Add(plusBtn.MouseButton1Click:Connect(function()
            if el._destroyed or el.Disabled then
                return
            end
            setValue(clampToStep(current + increment), false)
        end))
    end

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

    -- Oasis input row: title line on top, field beneath (h28, or h72 multiline).
    local multiline = opts.Multiline == true
    local fieldH = multiline and 72 or 28
    local fieldY = 26
    local fieldBottom = fieldY + fieldH
    local baseCardH = fieldBottom + 6
    local icon = opts.Icon
    local card = makeCard(win, tab, baseCardH)
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(titleLabel, "TextColor3", "Text")

    if icon ~= nil then
        local iconObj, isText, tintKey = createIcon(win, card, icon, 13, {
            Position = UDim2.fromOffset(9 + 6.5, fieldY + fieldH * 0.5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 9,
        })
        if isText then
            win:_bind(iconObj, "TextColor3", "TextMuted")
        elseif tintKey then
            win:_bind(iconObj, "ImageColor3", tintKey)
        end
    end

    local box = win:_new("TextBox", {
        Position = UDim2.fromOffset(0, fieldY),
        Size = UDim2.new(1, 0, 0, fieldH),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = current,
        PlaceholderText = tostring(opts.PlaceholderText or opts.Placeholder or ""),
        PlaceholderColor3 = themeColor("TextMuted"),
        TextColor3 = theme.Text,
        FontFace = FONT_MED,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = multiline and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
        TextWrapped = multiline,
        ClearTextOnFocus = false,
        ZIndex = 8,
    }, card)
    if numbersOnly then
        box.FontFace = FONT_CODE
    end
    win:_corner(box, R_CHIP)
    local boxStroke = win:_stroke(box, 1)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, multiline and 6 or 0),
        PaddingBottom = UDim.new(0, multiline and 6 or 0),
        PaddingLeft = UDim.new(0, icon ~= nil and 28 or 10),
        PaddingRight = UDim.new(0, showClear and 26 or 10),
    }, box)
    win:_bind(box, "BackgroundColor3", "Elevated")
    win:_bind(box, "TextColor3", "Text")
    win:_bind(box, "PlaceholderColor3", "TextMuted")

    local clearBtn: any = nil
    if showClear then
        clearBtn = win:_new("TextButton", {
            AnchorPoint = Vector2.new(1, multiline and 0 or 0.5),
            Position = multiline and UDim2.new(1, -8, 0, fieldY + 4) or UDim2.new(1, -8, 0, fieldY + fieldH * 0.5),
            Size = UDim2.fromOffset(18, 18),
            BackgroundTransparency = 1,
            Text = "×",
            FontFace = FONT_MED,
            TextSize = 14,
            TextColor3 = theme.SubText,
            AutoButtonColor = false,
            Visible = current ~= "",
            ZIndex = 9,
        }, card)
        win:_bind(clearBtn, "TextColor3", "TextMuted")
    end

    -- Error label (h12, 10 Danger) sits between the field and the description.
    local errorLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, fieldBottom + 2),
        Size = UDim2.new(1, 0, 0, 12),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.Danger,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 9,
    }, card)
    win:_bind(errorLabel, "TextColor3", "Danger")
    local errorExtra = 0

    local el: any
    local function applyLayout()
        if el and el._destroyed then
            return
        end
        local hasDesc = (el and el.Description or "") ~= ""
        card.Size = UDim2.new(1, 0, 0, baseCardH + errorExtra + (hasDesc and DESCRIPTION_EXTRA or 0))
        errorLabel.Visible = errorLabel.Text ~= ""
        if el and el._descLabel then
            el._descLabel.Position = UDim2.new(0, 0, 0, math.max(0, baseCardH + errorExtra - 4))
        end
    end
    local function setError(text: string?)
        local value = text == nil and "" or tostring(text)
        errorLabel.Text = value
        errorExtra = value ~= "" and 14 or 0
        applyLayout()
    end

    local focused = false
    local hovered = false
    local function paintStroke(animated: boolean)
        if not box.Parent then
            return
        end
        local t = Library._theme
        box.BackgroundColor3 = hovered and t.ElevatedHover or t.Elevated
        local targetColor = focused and t.Accent or t.Stroke
        local targetTrans = focused and 0.2 or (t.StrokeTransparency + 0.1)
        if animated then
            local info = TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(boxStroke, "focusColor", info, { Color = targetColor })
            Library:_tween(boxStroke, "focusTransp", info, { Transparency = targetTrans })
        else
            Library:_cancelTween(boxStroke, "focusColor")
            Library:_cancelTween(boxStroke, "focusTransp")
            boxStroke.Color = targetColor
            boxStroke.Transparency = targetTrans
        end
    end
    win:_listen(function()
        paintStroke(false)
    end)
    paintStroke(false)
    win._maid:Add(box.Focused:Connect(function()
        focused = true
        paintStroke(true)
    end))
    win._maid:Add(box.FocusLost:Connect(function()
        focused = false
        paintStroke(true)
    end))
    win._maid:Add(box.MouseEnter:Connect(function()
        if el and el.Disabled then
            return
        end
        hovered = true
        paintStroke(false)
    end))
    win._maid:Add(box.MouseLeave:Connect(function()
        hovered = false
        paintStroke(false)
    end))

    if flag then
        Library:_setFlag(win, flag, current)
    end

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
                    setError(opts.ErrorMessage or "Invalid value")
                    return current
                elseif type(verdict) == "string" then
                    value = verdict
                end
            end
        end
        setError("")
        return value
    end

    local function setValue(raw: any, silent: boolean, clearVisual: boolean)
        local value = coerce(raw, not silent)
        local changed = value ~= current
        current = value
        if flag then
            Library:_setFlag(win, flag, current)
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
            clearBtn.TextColor3 = Library._theme.TextMuted or Library._theme.SubText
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
    local result = initElement(el, win, tab, true, opts)
    result._layoutDescriptionCustom = function()
        applyLayout()
    end
    result.SetError = function(self, text: any)
        if self._destroyed then
            return self
        end
        setError(text)
        return self
    end
    result.SetPlaceholder = function(self, text: any)
        if self._destroyed then
            return self
        end
        box.PlaceholderText = tostring(text or "")
        return self
    end
    if opts.Error ~= nil then
        setError(opts.Error)
    end
    return result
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

    -- Oasis key pill: h20, r4, min-width 30, pad 0,7, 10 SemiBold, optional mode glyph.
    local keyBtn = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(30, 20),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 7,
    }, card)
    win:_corner(keyBtn, R_MICRO)
    local keyStroke = win:_stroke(keyBtn, 1)

    local keyLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 7, 0.5, 0),
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = formatCombo(keyName),
        FontFace = FONT_BOLD,
        TextSize = 10,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, keyBtn)
    win:_bind(keyLabel, "TextColor3", "Text")

    local modeLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 9,
        TextColor3 = theme.Accent,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        Visible = false,
        ZIndex = 8,
    }, keyBtn)
    win:_bind(modeLabel, "TextColor3", "Accent")

    local function measureText(text: string, size: number): number
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, size, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return math.ceil(bounds.X)
        end
        return 0
    end

    local function layoutChip()
        local textW = measureText(keyLabel.Text, 10)
        local glyphW = modeLabel.Visible and measureText(modeLabel.Text, 9) or 0
        local gap = glyphW > 0 and 4 or 0
        local inner = textW + gap + glyphW
        local chipW = math.max(30, inner + 14)
        keyBtn.Size = UDim2.fromOffset(chipW, 20)
        local startX = math.max(7, math.floor((chipW - inner) * 0.5))
        keyLabel.Position = UDim2.new(0, startX, 0.5, 0)
        modeLabel.Position = UDim2.new(0, startX + textW + gap, 0.5, 0)
    end

    if flag then
        Library:_setFlag(win, flag, keyName)
    end

    local buttonHovered = false

    local function paintChip()
        if not keyBtn.Parent then
            return
        end
        local t = Library._theme
        local hasKey = keyName ~= nil and keyName ~= "" and keyName ~= "None"
        local showMode = not capturing and hasKey and mode ~= "Always"
        modeLabel.Visible = showMode
        modeLabel.Text = showMode and mode:sub(1, 1) or ""
        layoutChip()
        keyBtn.BackgroundColor3 = buttonHovered and t.ElevatedHover or t.Elevated
        keyBtn.BackgroundTransparency = math.min(t.ElevatedTransparency or 0.15, 0.2)
        keyLabel.TextColor3 = (capturing or hasKey) and t.Text or t.TextMuted
        if capturing then
            keyStroke.Color = t.Accent
            keyStroke.Transparency = 0
        elseif mode == "Toggle" and toggleState then
            keyStroke.Color = t.Accent
            keyStroke.Transparency = 0.25
        else
            keyStroke.Color = t.Stroke
            keyStroke.Transparency = buttonHovered and math.max(0, t.StrokeTransparency - 0.05) or (t.StrokeTransparency + 0.15)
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
        keyLabel.Text = formatCombo(keyName)
        layoutChip()
        paintChip()
        if flag then
            Library:_setFlag(win, flag, keyName)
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
        keyLabel.Text = "Press a key"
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
        keyLabel.Text = formatCombo(keyName)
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
            keyBtn.Position = hasDesc and UDim2.new(1, 0, 0, 12) or UDim2.new(1, 0, 0.5, 0)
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
                    keyLabel.Text = #held > 0 and formatCombo(table.concat(held, "+")) or "Press a key"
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
    local rowH = 26
    local rowGap = 4
    local listPad = 5
    local filterH = 36

    local optionsList: { string } = {}
    if type(opts.Options) == "table" then
        for _, item in ipairs(opts.Options) do
            optionsList[#optionsList + 1] = tostring(item)
        end
    end

    local titleH = 20
    local fieldY = 26
    local fieldH = 28
    local headerH = fieldY + fieldH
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
    local nameLabel = makeNameLabel(win, card, title, 120, titleH)

    -- Oasis dropdown: title line on top, full-width field (h28 r6) beneath.
    local headerHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, fieldY),
        Size = UDim2.new(1, 0, 0, fieldH),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)
    win:_corner(headerHit, R_CHIP)
    local fieldStroke = win:_stroke(headerHit, 1)

    local selectedLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(1, -54, 1, 0),
        BackgroundTransparency = 1,
        Text = "None",
        FontFace = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 11,
    }, headerHit)

    local badge = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -28, 0.5, 0),
        Size = UDim2.fromOffset(0, 16),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 12,
    }, headerHit)
    win:_corner(badge, 99)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 5),
        PaddingRight = UDim.new(0, 5),
    }, badge)
    local badgeLabel = win:_new("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 10,
        TextColor3 = theme.OnAccent,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 13,
    }, badge)
    win:_bind(badge, "BackgroundColor3", "Accent")
    win:_bind(badgeLabel, "TextColor3", "OnAccent")

    local chevron, chevronIsText, chevronTintKey = createIcon(win, headerHit, "chevron-down", 14, {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        ZIndex = 11,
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
        local tint = expandedNow and t.Accent or (t.TextMuted or t.SubText)
        if chevronIsText then
            chevron.TextColor3 = tint
        else
            chevron.ImageColor3 = tint
        end
    end

    -- Inline list styled like the Oasis popup: Elevated r8, pad 5, gap 4 rows h26 r5.
    local optionsFrame = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH + 6),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ClipsDescendants = true,
        ZIndex = 8,
    }, card)
    win:_corner(optionsFrame, R_CARD)
    local optionsStroke = win:_stroke(optionsFrame, 1)
    win:_bind(optionsFrame, "BackgroundColor3", "Elevated")

    -- Filter field appears only when the list is long enough to need it.
    local filterBox = win:_new("TextBox", {
        Position = UDim2.fromOffset(5, 5),
        Size = UDim2.new(1, -10, 0, 26),
        BackgroundColor3 = theme.ElevatedHover,
        BackgroundTransparency = 0.55,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Search...",
        PlaceholderColor3 = theme.TextMuted,
        FontFace = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.Text,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        Visible = false,
        ZIndex = 12,
    }, optionsFrame)
    win:_corner(filterBox, 5)
    win:_stroke(filterBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 8),
    }, filterBox)
    win:_bind(filterBox, "BackgroundColor3", "ElevatedHover")
    win:_bind(filterBox, "TextColor3", "Text")
    win:_bind(filterBox, "PlaceholderColor3", "TextMuted")

    local listScroll = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(),
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.TextMuted,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarImageTransparency = 0.4,
        ZIndex = 8,
    }, optionsFrame)
    win:_bind(listScroll, "ScrollBarImageColor3", "TextMuted")

    local emptyLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, listPad),
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        Text = "No results",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        Visible = false,
        ZIndex = 9,
    }, optionsFrame)
    win:_bind(emptyLabel, "TextColor3", "TextMuted")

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
        local isEmpty = #filtered == 0
        local rowsH = isEmpty and 24 or (visibleRows * rowH + math.max(0, visibleRows - 1) * rowGap)
        rowsH = rowsH + listPad * 2
        local filterOffset = showFilter and filterH or 0
        listHeight = filterOffset + rowsH
        filterBox.Visible = showFilter
        emptyLabel.Visible = isEmpty
        optionsFrame.Position = UDim2.fromOffset(0, headerH + descExtra + 6)
        optionsFrame.Size = UDim2.new(1, 0, 0, listHeight)
        listScroll.Position = UDim2.fromOffset(0, filterOffset)
        listScroll.Size = UDim2.new(1, 0, 0, rowsH)
        listScroll.CanvasSize = UDim2.new(0, 0, 0, isEmpty and 0 or (#filtered * (rowH + rowGap) - rowGap + listPad * 2))
        card.Size = UDim2.new(1, 0, 0, headerH + descExtra + (expanded and (6 + listHeight) or 0))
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
        local active = headerHovered or expanded
        headerHit.BackgroundColor3 = active and t.ElevatedHover or t.Elevated
        headerHit.BackgroundTransparency = 0.15
        fieldStroke.Color = expanded and t.Accent or t.Stroke
        fieldStroke.Transparency = expanded and 0.2 or (active and math.max(0, t.StrokeTransparency - 0.1) or (t.StrokeTransparency + 0.1))
        optionsStroke.Transparency = math.max(0, t.StrokeTransparency - 0.15)
        optionsFrame.BackgroundColor3 = t.Elevated
        selectedLabel.Text = displayText()
        local selectedCount = multiple and #getSelectedArray() or 0
        local hasSelection = multiple and (selectedCount > 0) or (not multiple and singleValue ~= nil)
        selectedLabel.TextColor3 = hasSelection and t.Text or (t.TextMuted or t.SubText)
        local many = multiple and selectedCount > 0
        badge.Visible = many
        badgeLabel.Text = many and tostring(selectedCount) or ""
        selectedLabel.Size = UDim2.new(1, many and -76 or -54, 1, 0)
        paintChevron(expanded, t)
        for index, row in ipairs(rows) do
            local isSelected
            if multiple then
                isSelected = selectedMap[row.option] == true
            else
                isSelected = singleValue == row.option
            end
            row.button.BackgroundColor3 = t.ElevatedHover
            row.button.BackgroundTransparency = (hoveredRow == index) and 0 or (isSelected and 0.55 or 1)
            row.button.TextColor3 = isSelected and t.Text or (t.TextDim or t.SubText)
            row.tick.Visible = isSelected == true
            if row.tickIsText then
                row.tick.TextColor3 = t.Accent
            else
                row.tick.ImageColor3 = t.Accent
            end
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
                Position = UDim2.fromOffset(5, listPad + (index - 1) * (rowH + rowGap)),
                Size = UDim2.new(1, -10, 0, rowH),
                BackgroundColor3 = theme.ElevatedHover,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = option,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.TextDim,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                AutoButtonColor = false,
                ZIndex = 9,
            }, listScroll)
            win:_corner(rowBtn, 5)
            win:_new("UIPadding", {
                PaddingLeft = UDim.new(0, 26),
                PaddingRight = UDim.new(0, 8),
            }, rowBtn)
            local tick, tickIsText = createIcon(win, rowBtn, "check", 12, {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0, 13, 0.5, 0),
                Visible = false,
                ZIndex = 10,
            })
            if tickIsText then
                tick.TextColor3 = theme.Accent
            else
                tick.ImageColor3 = theme.Accent
            end
            local row = { button = rowBtn, tick = tick, tickIsText = tickIsText == true, option = option }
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
            Library:_setFlag(win, flag, value)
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
                Library:_setFlag(win, flag, arr)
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
                Library:_setFlag(win, flag, singleValue or "None")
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
            Library:_setFlag(win, flag, getFlagValue())
        end
    end
    -- Rayfield compatibility: Dropdown:Refresh(list) swaps the option list in
    -- place and keeps the current selection where it still exists in the list.
    el.Refresh = function(self, list: { any }, selected: any?)
        if self._destroyed then
            return
        end
        local keep = selected
        if keep == nil then
            if multiple then
                keep = getSelectedArray()
            else
                keep = singleValue
            end
        end
        self:SetOptions(list, keep)
    end

    if flag then
        Library:_setFlag(win, flag, getFlagValue())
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

    local titleH = 20
    local fieldY = 26
    local fieldH = 28
    local headerH = fieldY + fieldH
    local pickerH = 218

    local card, cardPlate = makeCard(win, tab, headerH)
    local nameLabel = makeNameLabel(win, card, title, 124, titleH)

    -- Oasis field: full-width h28 r6 with a 32x18 colour swatch and hex readout.
    local swatchChip = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, fieldY),
        Size = UDim2.new(1, 0, 0, fieldH),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)
    win:_corner(swatchChip, R_CHIP)
    local fieldStroke = win:_stroke(swatchChip, 1)
    local swatch = win:_new("Frame", {
        Position = UDim2.fromOffset(10, 5),
        Size = UDim2.fromOffset(32, 18),
        BackgroundColor3 = currentColor,
        BorderSizePixel = 0,
        ZIndex = 11,
    }, swatchChip)
    win:_corner(swatch, 5)
    win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Shadow,
        Transparency = 0.45,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, swatch)
    local swatchLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(50, 0),
        Size = UDim2.new(1, -100, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 11,
    }, swatchChip)
    win:_bind(swatchLabel, "TextColor3", "Text")

    local chevron, chevronIsText, chevronTintKey = createIcon(win, swatchChip, "chevron-down", 14, {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        ZIndex = 11,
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
        local tint = expandedNow and t.Accent or (t.TextMuted or t.SubText)
        if chevronIsText then
            chevron.TextColor3 = tint
        else
            chevron.ImageColor3 = tint
        end
    end

    local headerHit = swatchChip

    local picker = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH + 6),
        Size = UDim2.new(1, 0, 0, pickerH),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 7,
    }, card)
    win:_corner(picker, R_CARD)
    local pickerStroke = win:_stroke(picker, 1)
    win:_bind(picker, "BackgroundColor3", "Elevated")

    -- SV square (saturation X, value Y): hue base + white and black washes.
    local sv = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 8),
        Size = UDim2.new(1, -16, 0, 132),
        BackgroundColor3 = Color3.fromHSV(h, 1, 1),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 8,
    }, picker)
    win:_corner(sv, 5)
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
        Size = UDim2.fromOffset(10, 10),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 11,
    }, sv)
    win:_corner(svMarker, 99)
    win:_new("UIStroke", {
        Thickness = 1,
        Color = Color3.new(0, 0, 0),
        Transparency = 0.35,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, svMarker)

    -- Hue spectrum bar: fixed slices, no gradients. h10 pill at y148.
    local hueBar = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 148),
        Size = UDim2.new(1, -16, 0, 10),
        BackgroundColor3 = Color3.fromRGB(255, 0, 0),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 8,
    }, picker)
    win:_corner(hueBar, 99)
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
        Position = UDim2.new(0, 8, 0, 153),
        Size = UDim2.fromOffset(6, 14),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 12,
    }, picker)
    win:_corner(hueMarker, 99)
    win:_new("UIStroke", {
        Thickness = 1,
        Color = Color3.new(0, 0, 0),
        Transparency = 0.35,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, hueMarker)

    -- Inputs row h24: hex flex field + R/G/B 34px fields, matching Oasis popup.
    local function makePickerBox(x: UDim2, widthScale: number, widthOffset: number, anchorX: number)
        local box = win:_new("TextBox", {
            AnchorPoint = Vector2.new(anchorX, 0),
            Position = x,
            Size = UDim2.new(widthScale, widthOffset, 0, 24),
            BackgroundColor3 = theme.Elevated,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            Text = "",
            FontFace = FONT_MED,
            TextSize = 11,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            ClearTextOnFocus = false,
            ZIndex = 8,
        }, picker)
        win:_corner(box, 5)
        win:_stroke(box, 1)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 4),
            PaddingRight = UDim.new(0, 4),
        }, box)
        win:_bind(box, "BackgroundColor3", "Elevated")
        win:_bind(box, "TextColor3", "Text")
        return box
    end

    local rgbY = 166
    local hexBox = makePickerBox(UDim2.new(0, 8, 0, rgbY), 1, -130, 0)
    local rBox = makePickerBox(UDim2.new(1, -118, 0, rgbY), 0, 34, 1)
    local gBox = makePickerBox(UDim2.new(1, -80, 0, rgbY), 0, 34, 1)
    local bBox = makePickerBox(UDim2.new(1, -42, 0, rgbY), 0, 34, 1)

    local hsvLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -8, 0, 196),
        Size = UDim2.new(1, -16, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, picker)
    win:_bind(hsvLabel, "TextColor3", "TextMuted")

    local svHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(8, 8),
        Size = UDim2.new(1, -16, 0, 132),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 13,
    }, picker)
    local hueHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(8, 141),
        Size = UDim2.new(1, -16, 0, 24),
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
        picker.Position = UDim2.fromOffset(0, headerH + descExtra + 6)
        card.Size = UDim2.new(1, 0, 0, headerH + descExtra + (expanded and (6 + pickerH) or 0))
    end

    local function paintHeader()
        if el and el._destroyed then
            return
        end
        local t = Library._theme
        local active = headerHovered or expanded
        headerHit.BackgroundColor3 = active and t.ElevatedHover or t.Elevated
        headerHit.BackgroundTransparency = 0.15
        fieldStroke.Color = expanded and t.Accent or t.Stroke
        fieldStroke.Transparency = expanded and 0.2 or (active and math.max(0, t.StrokeTransparency - 0.1) or (t.StrokeTransparency + 0.1))
        pickerStroke.Transparency = math.max(0, t.StrokeTransparency - 0.15)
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
            barWidth = math.max(40, picker.AbsoluteSize.X - 16)
        end
        hueMarker.Position = UDim2.new(0, 8 + h * barWidth, 0, 153)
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
        hsvLabel.TextColor3 = t.TextMuted or t.SubText
        paintHeader()
    end

    local function commit(notify: boolean)
        local changed = colorsDiffer(lastCommitted, currentColor)
        lastCommitted = currentColor
        if flag then
            Library:_setFlag(win, flag, currentColor)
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
        Library:_setFlag(win, flag, currentColor)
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
        Position = UDim2.fromOffset(10, 5),
        Size = UDim2.fromOffset(32, 18),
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

