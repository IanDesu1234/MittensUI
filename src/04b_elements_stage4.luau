--==================================================================================
-- Stage 4A elements: Checkbox, RangeSlider, Segmented, ButtonRow, Group, Image, Code
-- Shares the Stage 3 lifecycle helper (initElement / fireChange) in 04_elements.luau.
-- Legacy option names stay: CurrentValue, Range, Increment, Suffix, Flag, Callback.
--==================================================================================

local function blendColors(a: Color3, b: Color3, t: number): Color3
    return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
end

--==================================================================================
-- Checkbox
--==================================================================================

function Elements.Checkbox(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Checkbox")
    local flag = opts.Flag
    local value = opts.CurrentValue == true

    local card = makeCard(win, tab, 40)
    local nameLabel = makeNameLabel(win, card, title, 30, 40)

    -- Oasis checkbox: flat row, title left, 16x16 r4 box right-aligned.
    local box = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -2, 0.5, 0),
        Size = UDim2.fromOffset(16, 16),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(box, R_MICRO)
    local boxStroke = win:_stroke(box, 1)

    local checkObj, checkIsText = createIcon(win, box, "check", 12, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(12, 12),
        ZIndex = 8,
        Visible = false,
    })
    local checkScale = win:_new("UIScale", { Scale = 0.6 }, checkObj)

    local hit = win:_new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local hovered = false

    local function paintHover()
        local t = Library._theme
        if value then
            return
        end
        box.BackgroundColor3 = hovered and t.ElevatedHover or t.Elevated
        box.BackgroundTransparency = 0.15
    end

    local function paintCheckColor()
        local t = Library._theme
        if checkIsText then
            checkObj.TextColor3 = t.OnAccent
        else
            checkObj.ImageColor3 = t.OnAccent
        end
    end

    local function paint(animated: boolean)
        local t = Library._theme
        local fill = value and t.Accent or (hovered and t.ElevatedHover or t.Elevated)
        local strokeColor = value and t.Accent or t.Stroke
        local strokeTrans = value and 0.2 or (t.StrokeTransparency + 0.15)
        if animated then
            local info = TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(box, "bg", info, { BackgroundColor3 = fill, BackgroundTransparency = value and 0 or 0.15 })
            Library:_tween(boxStroke, "stroke", info, { Color = strokeColor, Transparency = strokeTrans })
        else
            Library:_cancelTween(box, "bg")
            Library:_cancelTween(boxStroke, "stroke")
            box.BackgroundColor3 = fill
            box.BackgroundTransparency = value and 0 or 0.15
            boxStroke.Color = strokeColor
            boxStroke.Transparency = strokeTrans
        end
        checkObj.Visible = value
        local scaleInfo = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
        local targetScale = value and 1 or 0.6
        if animated then
            Library:_tween(checkScale, "checkScale", scaleInfo, { Scale = targetScale })
        else
            Library:_cancelTween(checkScale, "checkScale")
            checkScale.Scale = targetScale
        end
        paintCheckColor()
    end

    local el: any

    local function setValue(nextValue: boolean, silent: boolean)
        if el._destroyed then
            return
        end
        local changed = nextValue ~= value
        value = nextValue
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
        Set = function(self, nextValue: any)
            if self._destroyed then
                return
            end
            setValue(nextValue == true, false)
        end,
        _silentSet = function(nextValue: any)
            if el._destroyed then
                return
            end
            setValue(nextValue == true, true)
        end,
        Get = function(self)
            return value
        end,
    }

    win:_listen(function()
        paint(false)
        paintHover()
    end)

    win._maid:Add(hit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        hovered = true
        paintHover()
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setValue(not value, false)
    end))

    initElement(el, win, tab, true, opts)
    if flag then
        Library:_setFlag(win, flag, value)
    end
    paint(false)
    paintHover()
    return el
end

--==================================================================================
-- RangeSlider
--==================================================================================

function Elements.RangeSlider(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Range Slider")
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
        if snapped > maxValue then
            snapped = minValue + math.floor((maxValue - minValue) / increment + 1e-9) * increment
        end
        return math.clamp(snapped, minValue, maxValue)
    end

    local initial = type(opts.CurrentValue) == "table" and opts.CurrentValue or opts.CurrentRange
    local lo = clampToStep(type(initial) == "table" and initial[1] ~= nil and initial[1] or minValue)
    local hi = clampToStep(type(initial) == "table" and initial[2] ~= nil and initial[2] or maxValue)
    if lo > hi then
        lo, hi = hi, lo
    end

    local trackY = 26
    local card = makeCard(win, tab, 46)
    local nameLabel = makeNameLabel(win, card, title, 148, 20)

    -- Oasis value pill: h20 r5, right-aligned on the title line.
    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.fromOffset(72, 20),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 7,
    }, card)
    win:_corner(valueLabel, 5)
    win:_stroke(valueLabel, 1)
    win:_bind(valueLabel, "BackgroundColor3", "Elevated")
    win:_bind(valueLabel, "TextColor3", "Text")

    local hit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, trackY),
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local track = win:_new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        Size = UDim2.new(1, 0, 0, 4),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, hit)
    win:_corner(track, 99)
    win:_bind(track, "BackgroundColor3", "Elevated")

    local fill = win:_new("Frame", {
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, track)
    win:_corner(fill, 99)
    win:_bind(fill, "BackgroundColor3", "Accent")
    local fillGradient = win:_new("UIGradient", {
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, fill)

    local function makeHandle(): any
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
        local ring = win:_new("UIStroke", {
            Thickness = 2,
            Color = theme.Accent,
            Transparency = 0,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, handle)
        win:_bind(ring, "Color", "Accent")
        local scale = win:_new("UIScale", { Scale = 0.85 }, handle)
        return handle, ring, scale
    end
    local handleLo, ringLo, scaleLo = makeHandle()
    local handleHi, ringHi, scaleHi = makeHandle()

    local hovered = false
    local dragging: string? = nil

    local function paintHover()
        if not card.Parent then
            return
        end
        local active = hovered or dragging ~= nil
        local target = dragging ~= nil and 1.15 or (active and 1.0 or 0.85)
        local info = TweenInfo.new(0.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
        Library:_tween(scaleLo, "scale", info, { Scale = target })
        Library:_tween(scaleHi, "scale", info, { Scale = target })
    end

    local function paint(animated: boolean)
        local t = Library._theme
        local span = maxValue - minValue
        local pLo = math.clamp((lo - minValue) / span, 0, 1)
        local pHi = math.clamp((hi - minValue) / span, 0, 1)
        local fillPos = UDim2.new(pLo, 0, 0, 0)
        local fillSize = UDim2.new(math.max(0, pHi - pLo), 0, 1, 0)
        local posLo = UDim2.new(pLo, 0, 0, trackY + 8)
        local posHi = UDim2.new(pHi, 0, 0, trackY + 8)
        if animated then
            local info = TweenInfo.new(0.12, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(fill, "range", info, { Position = fillPos, Size = fillSize })
            Library:_tween(handleLo, "pos", info, { Position = posLo })
            Library:_tween(handleHi, "pos", info, { Position = posHi })
        else
            Library:_cancelTween(fill, "range")
            Library:_cancelTween(handleLo, "pos")
            Library:_cancelTween(handleHi, "pos")
            fill.Position = fillPos
            fill.Size = fillSize
            handleLo.Position = posLo
            handleHi.Position = posHi
        end
        fillGradient.Color = ColorSequence.new(t.Accent, t.AccentAlt)
        valueLabel.Text = formatNumber(lo) .. " – " .. formatNumber(hi) .. suffix
        local tw = 36
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(valueLabel.Text, 11, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            tw = math.ceil(bounds.X)
        end
        valueLabel.Size = UDim2.fromOffset(math.max(34, tw + 14), 20)
        paintHover()
    end

    local el: any

    local function setValue(newLo: any, newHi: any, silent: boolean)
        if el._destroyed then
            return
        end
        local nlo = clampToStep(newLo)
        local nhi = clampToStep(newHi)
        if nlo > nhi then
            nlo, nhi = nhi, nlo
        end
        local changed = nlo ~= lo or nhi ~= hi
        lo, hi = nlo, nhi
        paint((not silent) and dragging == nil)
        if flag then
            Library:_setFlag(win, flag, { lo, hi })
        end
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, { lo, hi })
        end
    end

    local function updateFromPointer(input: any, chosen: string)
        if el.Disabled then
            return
        end
        local width = hit.AbsoluteSize.X
        if width <= 0 then
            return
        end
        local pct = math.clamp((input.Position.X - hit.AbsolutePosition.X) / width, 0, 1)
        local v = clampToStep(minValue + (maxValue - minValue) * pct)
        if chosen == "lo" then
            if v > hi then
                v = hi
            end
            setValue(v, hi, false)
        else
            if v < lo then
                v = lo
            end
            setValue(lo, v, false)
        end
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _hit = hit,
        _titleLabel = nameLabel,
        Set = function(self, a: any, b: any)
            if self._destroyed then
                return
            end
            if type(a) == "table" then
                setValue(a[1] ~= nil and a[1] or lo, a[2] ~= nil and a[2] or hi, false)
            elseif a ~= nil and b ~= nil then
                setValue(a, b, false)
            elseif tonumber(a) ~= nil then
                local v = clampToStep(a)
                setValue(v, v, false)
            end
        end,
        _silentSet = function(raw: any)
            if el._destroyed then
                return
            end
            if type(raw) == "table" then
                setValue(raw[1] ~= nil and raw[1] or lo, raw[2] ~= nil and raw[2] or hi, true)
            elseif tonumber(raw) ~= nil then
                local v = clampToStep(raw)
                setValue(v, v, true)
            end
        end,
        Get = function(self)
            return { lo, hi }
        end,
    }

    win:_listen(function()
        paint(false)
    end)

    win._maid:Add(hit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        hovered = true
        paintHover()
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
    end))
    local function onRangePointer(input: any)
        if el._destroyed then
            win._pointer:End(el)
            return
        end
        if dragging == nil then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        updateFromPointer(input, dragging)
    end

    local function onRangePointerEnded(input: any)
        if dragging == nil then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = nil
            paint(false)
            if not el.Disabled and flag ~= nil then
                win:_notifyChanged()
            end
            win._pointer:End(el)
        end
    end

    win._maid:Add(hit.InputBegan:Connect(function(input: any)
        if el._destroyed or el.Disabled then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local width = math.max(1, hit.AbsoluteSize.X)
        local px = input.Position.X - hit.AbsolutePosition.X
        local span = maxValue - minValue
        local loX = ((lo - minValue) / span) * width
        local hiX = ((hi - minValue) / span) * width
        local pick: string
        if px <= loX then
            pick = "lo"
        elseif px >= hiX then
            pick = "hi"
        else
            pick = (px - loX) <= (hiX - px) and "lo" or "hi"
        end
        dragging = pick
        paint(false)
        updateFromPointer(input, pick)
        win._pointer:Begin(el, { Changed = onRangePointer, Ended = onRangePointerEnded, Origin = hit })
    end))

    initElement(el, win, tab, true, opts)
    if flag then
        Library:_setFlag(win, flag, { lo, hi })
    end
    paint(false)
    return el
end

--==================================================================================
-- Segmented control
--==================================================================================

function Elements.Segmented(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local hasTitle = opts.Name ~= nil and tostring(opts.Name) ~= ""
    local title = hasTitle and tostring(opts.Name) or "Segmented"
    local flag = opts.Flag

    local rawOptions = type(opts.Options) == "table" and opts.Options or {}
    local items = {}
    for i = 1, math.min(#rawOptions, 10) do
        local entry = rawOptions[i]
        if type(entry) == "table" then
            local value = entry.Value ~= nil and tostring(entry.Value) or tostring(entry.Name or entry.Label or entry.Text or "")
            local label = tostring(entry.Name or entry.Label or entry.Text or value)
            if value ~= "" then
                table.insert(items, { value = value, label = label })
            end
        else
            local text = tostring(entry)
            if text ~= "" then
                table.insert(items, { value = text, label = text })
            end
        end
    end
    if #items == 0 then
        items = { { value = "Option 1", label = "Option 1" }, { value = "Option 2", label = "Option 2" } }
    end

    local activeIndex = 1
    local wanted = opts.CurrentValue
    if wanted ~= nil then
        local wantedText = tostring(wanted)
        for i, item in ipairs(items) do
            if item.value == wantedText then
                activeIndex = i
                break
            end
        end
        if type(wanted) == "number" and items[wanted] and items[wanted].value ~= wantedText then
            activeIndex = math.clamp(math.floor(wanted), 1, #items)
        end
    end

    local count = #items
    local trackH = 26
    local cardH = hasTitle and (trackH + trackH) or trackH
    local trackY = hasTitle and trackH or 0
    local card = makeCard(win, tab, cardH)
    local titleLabel = nil
    if hasTitle then
        titleLabel = makeNameLabel(win, card, title, 0, 20)
    end

    -- Oasis segmented track: h26 r6, Elevated @0.15, stroke, pad 3, gap 3.
    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(0, trackY),
        Size = UDim2.new(1, 0, 0, trackH),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, card)
    win:_corner(track, R_CHIP)
    win:_stroke(track, 1)
    win:_bind(track, "BackgroundColor3", "Elevated")

    local indicator = win:_new("Frame", {
        Position = UDim2.new(0, 3, 0, 3),
        Size = UDim2.new(1 / count, -6 / count, 1, -6),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, track)
    win:_corner(indicator, R_MICRO)
    win:_bind(indicator, "BackgroundColor3", "Accent")

    local function indicatorPos(index: number): UDim2
        local n = count
        local i = index - 1
        return UDim2.new(i / n, 3 - 6 * i / n, 0, 3)
    end

    local hoveredIndex: number? = nil
    local labelButtons: { any } = {}
    local labelTexts: { any } = {}
    local chipBgs: { any } = {}
    -- Forward-declared: the chip handlers below close over both before they exist.
    local el: any
    local setValue: any

    local function paintLabels()
        local t = Library._theme
        for i, btn in ipairs(labelButtons) do
            local color
            if i == activeIndex then
                color = t.OnAccent
            elseif i == hoveredIndex then
                color = t.Text
            else
                color = t.TextDim or t.SubText
            end
            btn.TextColor3 = color
        end
        for i, chip in ipairs(chipBgs) do
            if i == activeIndex then
                chip.BackgroundTransparency = 1
            else
                chip.BackgroundTransparency = (i == hoveredIndex) and 0.55 or 1
            end
        end
    end

    local function moveIndicator(animated: boolean)
        local target = indicatorPos(activeIndex)
        if animated then
            Library:_tween(indicator, "segPos", TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Position = target })
        else
            Library:_cancelTween(indicator, "segPos")
            indicator.Position = target
        end
    end

    for i, item in ipairs(items) do
        local chip = win:_new("Frame", {
            Position = indicatorPos(i),
            Size = UDim2.new(1 / count, -6 / count, 1, -6),
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ZIndex = 7,
        }, track)
        win:_corner(chip, R_MICRO)
        win:_bind(chip, "BackgroundColor3", "ElevatedHover")
        chipBgs[i] = chip

        local btn = win:_new("TextButton", {
            Position = UDim2.new((i - 1) / count, 0, 0, 0),
            Size = UDim2.new(1 / count, 0, 1, 0),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 9,
        }, track)
        local label = win:_new("TextLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = item.label,
            FontFace = FONT_BOLD,
            TextSize = 11,
            TextColor3 = theme.TextDim or theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 9,
        }, btn)
        labelButtons[i] = label
        labelTexts[i] = item.label

        win._maid:Add(btn.MouseEnter:Connect(function()
            if el.Disabled or el._destroyed then
                return
            end
            hoveredIndex = i
            paintLabels()
        end))
        win._maid:Add(btn.MouseLeave:Connect(function()
            if hoveredIndex == i then
                hoveredIndex = nil
                paintLabels()
            end
        end))
        win._maid:Add(btn.MouseButton1Click:Connect(function()
            if el.Disabled or el._destroyed then
                return
            end
            setValue(items[i].value, false, true)
        end))
    end

    setValue = function(raw: any, silent: boolean, animated: boolean)
        if el._destroyed then
            return
        end
        local found: number? = nil
        if type(raw) == "number" then
            if items[math.floor(raw)] then
                found = math.floor(raw)
            else
                raw = tostring(raw)
            end
        end
        if not found then
            local text = tostring(raw)
            for i, item in ipairs(items) do
                if item.value == text then
                    found = i
                    break
                end
            end
        end
        if not found then
            return
        end
        local changed = found ~= activeIndex
        activeIndex = found
        if flag then
            Library:_setFlag(win, flag, items[activeIndex].value)
        end
        moveIndicator(animated and not silent)
        paintLabels()
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, items[activeIndex].value)
        end
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = titleLabel,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false, true)
        end,
        _silentSet = function(raw: any)
            if el._destroyed then
                return
            end
            setValue(raw, true, false)
        end,
        Get = function(self)
            return items[activeIndex].value
        end,
    }

    win:_listen(function()
        paintLabels()
    end)

    initElement(el, win, tab, true, opts)
    if flag then
        Library:_setFlag(win, flag, items[activeIndex].value)
    end
    indicator.Position = indicatorPos(activeIndex)
    paintLabels()
    return el
end

--==================================================================================
-- ButtonRow
--==================================================================================

function Elements.ButtonRow(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local specs = type(opts.Buttons) == "table" and opts.Buttons
        or type(opts.Actions) == "table" and opts.Actions
        or {}
    local items = {}
    for i = 1, math.min(#specs, 4) do
        local raw = specs[i]
        if type(raw) == "string" then
            table.insert(items, { name = raw })
        elseif type(raw) == "table" then
            table.insert(items, {
                name = tostring(raw.Name or raw.Text or raw.Label or ("Button " .. i)),
                style = raw.Style or raw.Variant,
                icon = raw.Icon,
                disabled = raw.Disabled == true,
                callback = raw.Callback or raw.OnClick,
                value = raw.Value,
            })
        end
    end
    if #items == 0 then
        items[1] = { name = "Button" }
    end

    local row = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 34),
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 7,
    }, row)
    win:_bind(descLabel, "TextColor3", "TextMuted")

    local n = #items
    local gap = 6
    local handles = {}
    local buttons = {}
    local el: any

    local function paintButton(b: any)
        if not b.btn.Parent then
            return
        end
        local t = Library._theme
        local blocked = b.spec.disabled or el.Disabled
        local style = b.style
        local fill, text, iconColor, strokeColor, strokeTrans, bgTransp
        if style == "Primary" then
            text = t.OnAccent
            iconColor = t.OnAccent
            fill = t.Accent
            bgTransp = b.hovered and 0 or 0.08
            if b.pressed then
                fill = blendColors(t.Accent, t.Shadow, 0.18)
            end
            strokeColor = t.Accent
            strokeTrans = 1
        elseif style == "Danger" then
            text = t.Danger
            iconColor = t.Danger
            fill = b.hovered and t.ElevatedHover or t.Elevated
            bgTransp = 0.15
            if b.pressed then
                fill = blendColors(fill, t.Danger, 0.28)
            end
            strokeColor = t.Danger
            strokeTrans = 0.6
        else
            fill = b.hovered and t.ElevatedHover or t.Elevated
            bgTransp = 0.15
            if b.pressed then
                fill = blendColors(fill, t.Shadow, 0.25)
            end
            text = t.Text
            iconColor = t.TextDim or t.SubText
            strokeColor = t.Stroke
            strokeTrans = t.StrokeTransparency + 0.1
        end
        b.btn.BackgroundColor3 = fill
        b.btn.BackgroundTransparency = blocked and math.min(1, bgTransp + 0.35) or bgTransp
        b.stroke.Color = strokeColor
        b.stroke.Transparency = blocked and 0.85 or strokeTrans
        b.label.TextColor3 = blocked and t.SubText or text
        b.label.TextTransparency = blocked and OPACITY.Disabled or 0
        if b.icon then
            local col = blocked and t.SubText or iconColor
            if b.iconIsText then
                b.iconObj.TextColor3 = col
                b.iconObj.TextTransparency = blocked and OPACITY.Disabled or 0
            else
                b.iconObj.ImageColor3 = col
                b.iconObj.ImageTransparency = blocked and OPACITY.Disabled or 0
            end
        end
    end

    local function paintAll()
        for _, b in ipairs(buttons) do
            paintButton(b)
        end
    end

    for i, spec in ipairs(items) do
        local styleIn = type(spec.style) == "string" and spec.style:lower() or "default"
        local style = (styleIn == "primary" and "Primary") or (styleIn == "danger" and "Danger") or "Default"

        local btn = win:_new("TextButton", {
            Position = UDim2.new((i - 1) / n, (i - 1) * gap - ((i - 1) * gap * (n - 1)) / n, 0, 0),
            Size = UDim2.new(1 / n, -(gap * (n - 1)) / n, 0, 30),
            BackgroundColor3 = theme.Elevated,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 7,
        }, row)
        win:_corner(btn, R_CHIP)
        local stroke = win:_stroke(btn, 1)

        local hasIcon = spec.icon ~= nil
        local label = win:_new("TextLabel", {
            Position = hasIcon and UDim2.new(0, 16, 0, 0) or UDim2.new(0, 0, 0, 0),
            Size = hasIcon and UDim2.new(1, -28, 1, 0) or UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = spec.name,
            FontFace = FONT_BOLD,
            TextSize = 12,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, btn)

        local iconObj, iconIsText = nil, false
        if hasIcon then
            iconObj, iconIsText = createIcon(win, btn, spec.icon, 14, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 10, 0.5, 0),
                ZIndex = 8,
            })
        end

        local b: any = {
            btn = btn,
            stroke = stroke,
            label = label,
            spec = spec,
            style = style,
            icon = hasIcon,
            iconObj = iconObj,
            iconIsText = iconIsText,
            hovered = false,
            pressed = false,
        }
        table.insert(buttons, b)

        win._maid:Add(btn.MouseEnter:Connect(function()
            if el.Disabled or spec.disabled then
                return
            end
            b.hovered = true
            paintButton(b)
        end))
        win._maid:Add(btn.MouseLeave:Connect(function()
            b.hovered = false
            b.pressed = false
            paintButton(b)
        end))
        win._maid:Add(btn.MouseButton1Down:Connect(function()
            if el.Disabled or spec.disabled then
                return
            end
            b.pressed = true
            paintButton(b)
        end))
        win._maid:Add(btn.MouseButton1Up:Connect(function()
            b.pressed = false
            paintButton(b)
        end))
        win._maid:Add(btn.MouseButton1Click:Connect(function()
            if el._destroyed or el.Disabled or spec.disabled then
                return
            end
            win:_notifyChanged()
            if type(spec.callback) == "function" then
                safeCall(spec.callback)
            end
            fireChange(el, opts, spec.value ~= nil and spec.value or spec.name, i)
        end))

        local handle: any = {}
        handle.Name = spec.name
        handle.SetDisabled = function(self, state: boolean)
            spec.disabled = state == true
            if spec.disabled then
                b.hovered = false
                b.pressed = false
            end
            paintButton(b)
        end
        handle.SetText = function(self, text: any)
            spec.name = tostring(text or "")
            label.Text = spec.name
        end
        handle.GetText = function(self)
            return spec.name
        end
        handle.Trigger = function(self)
            if el._destroyed or el.Disabled or spec.disabled then
                return
            end
            win:_notifyChanged()
            if type(spec.callback) == "function" then
                safeCall(spec.callback)
            end
            fireChange(el, opts, spec.value ~= nil and spec.value or spec.name, i)
        end
        handle.Button = btn
        table.insert(handles, handle)
    end

    el = {
        Container = row,
        Name = tostring(opts.Name or "Button Row"),
        Callback = opts.Callback,
        Buttons = handles,
        _descriptionEnabled = false,
        _layoutDescriptionCustom = function(hasDesc: boolean, value: string)
            row.Size = UDim2.new(1, 0, 0, hasDesc and 50 or 30)
            descLabel.Visible = hasDesc
            descLabel.Text = hasDesc and value or ""
        end,
        GetButton = function(self, key: any)
            if type(key) == "number" then
                return handles[key]
            end
            local text = tostring(key)
            for _, handle in ipairs(handles) do
                if handle.Name == text then
                    return handle
                end
            end
            return nil
        end,
        _onDisabledChanged = function(disabled: boolean)
            if disabled then
                for _, b in ipairs(buttons) do
                    b.hovered = false
                    b.pressed = false
                end
            end
            paintAll()
        end,
    }

    win:_listen(paintAll)
    initElement(el, win, tab, true, opts)
    paintAll()
    return el
end

--==================================================================================
-- Group (collapsible in-card container with its own Create* factories)
--==================================================================================

local attachGroupFactories: (any) -> ()

function Elements.Group(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Group")
    local collapsed = opts.Collapsed == true
    local expanded = not collapsed

    local headerBase = 22
    local descExtra = 0
    local headerH = headerBase

    local card = makeCard(win, tab, headerH)

    -- Oasis group header: h22 r5, Elevated on hover, chevron 13 at x9.
    local headerBg = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, headerBase),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, card)
    win:_corner(headerBg, 5)
    win:_bind(headerBg, "BackgroundColor3", "Elevated")

    local chevObj, chevIsText = createIcon(win, card, "chevron-down", 13, {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 9, 0, headerBase / 2),
        ZIndex = 8,
    })

    if opts.Icon ~= nil then
        local groupIcon, groupIconIsText, groupIconTint = createIcon(win, card, opts.Icon, 13, {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 20, 0, headerBase / 2),
            ZIndex = 8,
        })
        if groupIconIsText then
            win:_bind(groupIcon, "TextColor3", "Accent")
        elseif not groupIconTint then
            win:_bind(groupIcon, "ImageColor3", "Accent")
        end
    end

    local titleX = opts.Icon ~= nil and 39 or 20
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(titleX, 0),
        Size = UDim2.new(1, -(titleX + 10), 0, headerBase),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.TextDim or theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, card)
    win:_bind(titleLabel, "TextColor3", "TextDim")

    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(titleX, headerBase),
        Size = UDim2.new(1, -(titleX + 8), 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 8,
    }, card)
    win:_bind(descLabel, "TextColor3", "TextMuted")

    local headerHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, headerH),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local bodyClip = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH + 6),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Visible = expanded,
        ZIndex = 7,
    }, card)

    -- Vertical Divider rail at x8 with children indented to x18.
    local rail = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 0),
        Size = UDim2.new(0, 1, 1, 0),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, bodyClip)
    win:_bind(rail, "BackgroundColor3", "Divider")

    local bodyContent = win:_new("Frame", {
        Name = "Content",
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, bodyClip)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 8),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, bodyContent)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 2),
        PaddingBottom = UDim.new(0, 4),
        PaddingLeft = UDim.new(0, 18),
        PaddingRight = UDim.new(0, 0),
    }, bodyContent)

    local hint = win:_new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        Text = "No controls in this group yet",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        LayoutOrder = 0,
        ZIndex = 8,
    }, bodyContent)
    win:_bind(hint, "TextColor3", "TextMuted")

    local ctx: any = {
        _page = bodyContent,
        _elements = tab._elements,
        _decor = tab._decor,
        _isUserTab = tab._isUserTab,
        _win = win,
        _destroyed = false,
    }
    local el: any
    ctx._onElementAdded = function(_, child: any)
        hint.Visible = false
        if el ~= nil then
            table.insert(el._children, child)
        end
        if type(tab._onElementAdded) == "function" then
            tab:_onElementAdded(child)
        end
    end

    local contentH = 0
    local layoutToken = 0

    local function applyLayout(animated: boolean)
        if not el then
            return
        end
        layoutToken += 1
        local token = layoutToken
        local hH = headerBase + descExtra
        local tb = expanded and contentH or 0
        local total = hH + (expanded and (6 + contentH) or 0)
        headerHit.Size = UDim2.new(1, 0, 0, headerBase)
        bodyClip.Position = UDim2.fromOffset(0, hH + 6)
        -- Tracked per-target so a second toggle or relayout replaces the
        -- in-flight collapse tween instead of stacking on Size (Stage 5C, R7).
        Library:_cancelTween(card, "collapseSize")
        Library:_cancelTween(bodyClip, "collapseSize")
        if animated and card.Parent ~= nil then
            bodyClip.Visible = true
            local info = TweenInfo.new(MOTION.Collapse, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(card, "collapseSize", info, { Size = UDim2.new(1, 0, 0, total) })
            Library:_tween(bodyClip, "collapseSize", info, { Size = UDim2.new(1, 0, 0, tb) })
            task.delay(MOTION.Collapse + 0.03, function()
                if token ~= layoutToken or el == nil or el._destroyed then
                    return
                end
                card.Size = UDim2.new(1, 0, 0, total)
                bodyClip.Size = UDim2.new(1, 0, 0, tb)
                bodyClip.Visible = expanded
            end)
        else
            card.Size = UDim2.new(1, 0, 0, total)
            bodyClip.Size = UDim2.new(1, 0, 0, tb)
            bodyClip.Visible = expanded
        end
    end

    local hovered = false
    local function paintHover()
        if not headerBg.Parent then
            return
        end
        local t = Library._theme
        headerBg.BackgroundColor3 = t.Elevated
        local target = hovered and (t.ElevatedTransparency or 0.15) or 1
        Library:_tween(headerBg, "hoverBg", TweenInfo.new(0.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = target })
    end

    local function paintChevron()
        local t = Library._theme
        if chevIsText then
            chevObj.Text = expanded and "−" or "+"
        else
            local asset = Library:_asset(expanded and "chevron-down" or "chevron-right")
            if asset then
                chevObj.Image = asset
            end
        end
        local col = hovered and t.Text or (t.TextMuted or t.SubText)
        if chevIsText then
            chevObj.TextColor3 = col
        else
            chevObj.ImageColor3 = col
        end
    end

    local function setCollapsed(nextCollapsed: boolean, animated: boolean, notify: boolean)
        if el == nil or el._destroyed then
            return
        end
        nextCollapsed = nextCollapsed == true
        if collapsed == nextCollapsed then
            return
        end
        collapsed = nextCollapsed
        expanded = not collapsed
        paintChevron()
        applyLayout(animated)
        if notify and type(opts.OnCollapsedChanged) == "function" then
            safeCall(opts.OnCollapsedChanged, collapsed)
        end
        if notify and type(opts.Callback) == "function" then
            safeCall(opts.Callback, collapsed)
        end
    end

    el = {
        Container = card,
        Name = title,
        Callback = opts.Callback,
        _titleLabel = titleLabel,
        _ctx = ctx,
        _children = {},
        _descriptionEnabled = false,
        _layoutDescriptionCustom = function(hasDesc: boolean, value: string)
            descExtra = hasDesc and 14 or 0
            descLabel.Visible = hasDesc
            descLabel.Text = hasDesc and value or ""
            applyLayout(false)
        end,
        SetCollapsed = function(self, state: any)
            if self._destroyed then
                return
            end
            setCollapsed(state == true, true, false)
        end,
        Collapse = function(self)
            if self._destroyed then
                return
            end
            setCollapsed(true, true, false)
        end,
        Expand = function(self)
            if self._destroyed then
                return
            end
            setCollapsed(false, true, false)
        end,
        Toggle = function(self)
            if self._destroyed then
                return
            end
            setCollapsed(not collapsed, true, false)
        end,
        IsCollapsed = function(self)
            return collapsed
        end,
        Set = function(self, state: any)
            if self._destroyed then
                return
            end
            setCollapsed(state == true, true, false)
        end,
        Get = function(self)
            return collapsed
        end,
    }

    win:_listen(function()
        paintHover()
        paintChevron()
    end)

    win._maid:Add(headerHit.MouseEnter:Connect(function()
        hovered = true
        paintHover()
        paintChevron()
    end))
    win._maid:Add(headerHit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
        paintChevron()
    end))
    win._maid:Add(headerHit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setCollapsed(not collapsed, true, true)
    end))
    win._maid:Add(bodyContent:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if el == nil or el._destroyed then
            return
        end
        local h = bodyContent.AbsoluteSize.Y
        if math.abs(h - contentH) > 0.25 then
            contentH = h
            applyLayout(false)
        end
    end))

    initElement(el, win, tab, true, opts)

    local baseDestroy = el.Destroy
    el.Destroy = function(self)
        if self._destroyed then
            return
        end
        layoutToken += 1
        if animTween then
            pcall(function()
                animTween:Cancel()
            end)
            animTween = nil
        end
        local children = self._children
        self._children = {}
        for i = #children, 1, -1 do
            local child = children[i]
            if child and type(child.Destroy) == "function" then
                child:Destroy()
            end
        end
        self._ctx._destroyed = true
        baseDestroy(self)
    end

    attachGroupFactories(el)
    paintChevron()
    applyLayout(false)
    task.defer(function()
        if el._destroyed then
            return
        end
        local h = bodyContent.AbsoluteSize.Y
        if h > 0.25 then
            contentH = h
            applyLayout(false)
        end
    end)
    return el
end

-- Group Create<Kind> factories: every element kind except Group itself, so
-- nesting a group inside a group cannot recurse without a bound.
function attachGroupFactories(el: any)
    if type(el) ~= "table" or type(el._ctx) ~= "table" then
        return
    end
    local kinds = type(Library._elementKinds) == "table" and Library._elementKinds or {}
    for _, kind in ipairs(kinds) do
        if kind ~= "Group" then
            el["Create" .. kind] = function(self: any, ...: any)
                if self._destroyed then
                    return nil
                end
                local builder = Elements[kind]
                if type(builder) ~= "function" then
                    return nil
                end
                return runScopedElementBuild(self._win, builder, self._win, self._ctx, ...)
            end
        end
    end
end

--==================================================================================
-- Image
--==================================================================================

function Elements.Image(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local caption = opts.Caption ~= nil and tostring(opts.Caption) or ""
    local title = opts.Name ~= nil and tostring(opts.Name) or ""
    local height = math.clamp(tonumber(opts.Height) or 150, 56, 360)
    local aspect = (opts.Aspect == "Crop" or opts.Aspect == "crop") and "Crop" or "Fit"

    local function normalizeAsset(raw: any): string?
        if typeof(raw) == "number" then
            return "rbxassetid://" .. tostring(math.floor(raw))
        end
        if type(raw) ~= "string" then
            return nil
        end
        local trimmed = raw:match("^%s*(.-)%s*$") or ""
        if trimmed == "" then
            return nil
        end
        if trimmed:match("^%d+$") then
            return "rbxassetid://" .. trimmed
        end
        return trimmed
    end

    local currentImage = normalizeAsset(opts.Image ~= nil and opts.Image or opts.AssetId ~= nil and opts.AssetId or opts.Asset)
    local currentCaption = caption

    local card = makeCard(win, tab, height)
    card.ClipsDescendants = true
    card.BackgroundColor3 = theme.Elevated
    card.BackgroundTransparency = 0
    win:_corner(card, R_CHIP)
    win:_stroke(card, 1)
    win:_bind(card, "BackgroundColor3", "Elevated")

    local imageFrame = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 7,
    }, card)

    local phIcon = createIcon(win, imageFrame, "image", 22, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, -10),
        Size = UDim2.fromOffset(22, 22),
        ZIndex = 8,
    })
    local phText = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0.5, 6),
        Size = UDim2.fromOffset(160, 16),
        BackgroundTransparency = 1,
        Text = "No image",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, imageFrame)
    win:_bind(phText, "TextColor3", "TextMuted")

    local imageLabel = win:_new("ImageLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = "",
        ScaleType = aspect == "Crop" and Enum.ScaleType.Crop or Enum.ScaleType.Fit,
        ZIndex = 9,
    }, imageFrame)

    local captionLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(10, height + 6),
        Size = UDim2.new(1, -20, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 8,
    }, card)
    win:_bind(captionLabel, "TextColor3", "TextMuted")

    local el: any
    local descText = ""

    local function relayout(hasDesc: boolean, value: string)
        descText = value or ""
        local capH = currentCaption ~= "" and 22 or 0
        local descH = hasDesc and 18 or 0
        card.Size = UDim2.new(1, 0, 0, height + capH + descH)
        captionLabel.Visible = currentCaption ~= ""
        captionLabel.Position = UDim2.fromOffset(10, height + 4)
        local descLabel = el and el._descLabel
        if descLabel then
            descLabel.Visible = hasDesc
            descLabel.Text = hasDesc and descText or ""
            descLabel.Position = UDim2.fromOffset(0, height + capH)
            descLabel.Size = UDim2.new(1, 0, 0, 16)
        end
    end

    local function paintImage()
        if currentImage then
            imageLabel.Image = currentImage
            imageLabel.Visible = true
        else
            imageLabel.Image = ""
            imageLabel.Visible = false
        end
        captionLabel.Text = currentCaption
        relayout(descText ~= "", descText)
    end

    local function setImage(raw: any, silent: boolean)
        if el._destroyed then
            return
        end
        local nextImage = normalizeAsset(raw)
        local changed = nextImage ~= currentImage
        currentImage = nextImage
        paintImage()
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, currentImage or "")
        end
    end

    el = {
        Container = card,
        Name = title ~= "" and title or (currentCaption ~= "" and currentCaption or "Image"),
        Callback = opts.Callback,
        _titleLabel = nil,
        _layoutDescriptionCustom = function(hasDesc: boolean, value: string)
            relayout(hasDesc, value or "")
        end,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setImage(raw, false)
        end,
        SetImage = function(self, raw: any)
            if self._destroyed then
                return
            end
            setImage(raw, false)
        end,
        SetCaption = function(self, text: any)
            if self._destroyed then
                return
            end
            currentCaption = text ~= nil and tostring(text) or ""
            captionLabel.Text = currentCaption
            relayout(descText ~= "", descText)
        end,
        Get = function(self)
            return currentImage or ""
        end,
    }

    initElement(el, win, tab, true, opts)
    paintImage()
    return el
end

--==================================================================================
-- Code viewer / editor
--==================================================================================

local function measureCodeLineHeight(): number
    local ok1, one = pcall(function()
        return TextService:GetTextSize("Ag", 11, FONT_ENUM.FONT_CODE, Vector2.new(10000, 10000)).Y
    end)
    local ok2, two = pcall(function()
        return TextService:GetTextSize("Ag\nAg", 11, FONT_ENUM.FONT_CODE, Vector2.new(10000, 10000)).Y
    end)
    if ok1 and ok2 and type(one) == "number" and type(two) == "number" and two > one then
        return two - one
    end
    return 15
end

local CODE_LINE_HEIGHT = measureCodeLineHeight()

function Elements.Code(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = opts.Name ~= nil and tostring(opts.Name) or ""
    local language = opts.Language ~= nil and tostring(opts.Language) or ""
    local editable = opts.Editable == true
    local showNumbers = opts.LineNumbers ~= false
    local showCopy = opts.CopyButton ~= false
    local bodyH = math.clamp(tonumber(opts.Height) or 150, 80, 360)
    local maxLines = math.floor(math.clamp(tonumber(opts.MaxLines) or 400, 10, 2000))
    local flag = opts.Flag
    local headerH = (title ~= "" or language ~= "" or showCopy) and 24 or 0
    local pad = 10
    local lineH = CODE_LINE_HEIGHT

    local rawCode = opts.Code
    if rawCode == nil then
        rawCode = opts.Text
    end
    if rawCode == nil then
        rawCode = opts.Lines
    end
    if type(rawCode) == "table" then
        rawCode = table.concat(rawCode, "\n")
    end
    local current = rawCode ~= nil and tostring(rawCode) or ""

    local card = makeCard(win, tab, headerH + bodyH + pad * 2)
    card.BackgroundColor3 = theme.Background
    card.BackgroundTransparency = 0.2
    win:_corner(card, R_CHIP)
    win:_stroke(card, 1)
    win:_bind(card, "BackgroundColor3", "Background")

    local titleLabel = nil
    local statusLabel = nil
    local copyBtn = nil
    local copyIcon = nil
    local copyIconIsText = false
    local statusIsCopy = false

    local function paintStatus()
        if not statusLabel then
            return
        end
        local t = Library._theme
        if statusIsCopy then
            statusLabel.Text = "COPIED"
            statusLabel.TextColor3 = t.Accent
        else
            statusLabel.Text = string.upper(language)
            statusLabel.TextColor3 = t.TextMuted or t.SubText
        end
    end

    if headerH > 0 then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(10, 0),
            Size = UDim2.new(1, -70, 0, headerH),
            BackgroundTransparency = 1,
            Text = title,
            FontFace = FONT_BOLD,
            TextSize = 11,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, card)
        win:_bind(titleLabel, "TextColor3", "TextMuted")

        statusLabel = win:_new("TextLabel", {
            Position = UDim2.new(1, -62, 0, 0),
            Size = UDim2.fromOffset(40, headerH),
            BackgroundTransparency = 1,
            Text = string.upper(language),
            FontFace = FONT_MED,
            TextSize = 10,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, card)

        if showCopy then
            copyBtn = win:_new("TextButton", {
                Position = UDim2.new(1, -28, 0, 2),
                Size = UDim2.fromOffset(20, 20),
                BackgroundColor3 = theme.Elevated,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 9,
            }, card)
            win:_corner(copyBtn, R_MICRO)
            copyIcon, copyIconIsText = createIcon(win, copyBtn, "copy", 13, {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromScale(0.5, 0.5),
                ZIndex = 9,
            })
            if copyIconIsText then
                win:_bind(copyIcon, "TextColor3", "TextMuted")
            else
                win:_bind(copyIcon, "ImageColor3", "TextMuted")
            end
        end
    end

    local codeBg = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH),
        Size = UDim2.new(1, 0, 0, bodyH),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, card)

    local scroll = win:_new("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.fromOffset(0, 0),
        ScrollingDirection = Enum.ScrollingDirection.XY,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = theme.TextMuted,
        ClipsDescendants = true,
        ZIndex = 7,
    }, codeBg)
    win:_bind(scroll, "ScrollBarImageColor3", "TextMuted")

    local gutter = win:_new("TextLabel", {
        Position = UDim2.fromOffset(10, 8),
        Size = UDim2.fromOffset(26, 0),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextTransparency = 0.45,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 8,
        Visible = showNumbers,
    }, scroll)
    win:_bind(gutter, "TextColor3", "TextMuted")

    local textObj: any
    if editable then
        textObj = win:_new("TextBox", {
            Position = UDim2.fromOffset(10, 8),
            Size = UDim2.new(0, 200, 0, 0),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT_CODE,
            TextSize = 11,
            TextColor3 = theme.TextDim,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextWrapped = false,
            MultiLine = true,
            ClearTextOnFocus = false,
            TextEditable = true,
            ZIndex = 8,
        }, scroll)
    else
        textObj = win:_new("TextLabel", {
            Position = UDim2.fromOffset(10, 8),
            Size = UDim2.new(0, 200, 0, 0),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT_CODE,
            TextSize = 11,
            TextColor3 = theme.TextDim,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextWrapped = false,
            ZIndex = 8,
        }, scroll)
    end
    win:_bind(textObj, "TextColor3", "TextDim")

    local changing = false
    local refreshToken = 0
    local copyToken = 0

    local function splitLines(raw: string, cap: number): ({ string }, number)
        local out = {}
        local total = 0
        for line in (raw .. "\n"):gmatch("(.-)\n") do
            total += 1
            if total <= cap then
                out[total] = #line > 400 and (line:sub(1, 400) .. " …") or line
            end
        end
        if total == 0 then
            out[1] = ""
            total = 1
        end
        return out, total
    end

    local function refresh()
        if el and el._destroyed then
            return
        end
        local display: string
        local lineTotal: number
        if editable then
            display = current
            local _, nl = current:gsub("\n", "\n")
            lineTotal = math.min(nl + 1, 2000)
        else
            local lines, total = splitLines(current, maxLines)
            local hidden = total - #lines
            if hidden > 0 then
                lines[#lines + 1] = `-- … {hidden} more lines not shown`
            end
            display = table.concat(lines, "\n")
            lineTotal = #lines
        end
        if editable then
            if textObj.Text ~= display then
                changing = true
                textObj.Text = display
                changing = false
            end
        else
            textObj.Text = display
        end
        local digits = math.max(1, #tostring(lineTotal))
        local gutterW = showNumbers and (12 + digits * 6) or 0
        if showNumbers then
            local nums = {}
            for i = 1, lineTotal do
                nums[i] = tostring(i)
            end
            gutter.Text = table.concat(nums, "\n")
            gutter.Position = UDim2.fromOffset(10, 8)
            gutter.Size = UDim2.fromOffset(gutterW, lineTotal * lineH + 4)
            gutter.Visible = true
        else
            gutter.Visible = false
        end
        local textX = showNumbers and (10 + gutterW + 10) or 10
        local canvasY = math.max(bodyH - 2, lineTotal * lineH + 16)
        local textW = 240
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(display, 11, FONT_ENUM.FONT_CODE, Vector2.new(100000, 100000))
        end)
        if ok and typeof(bounds) == "Vector2" then
            textW = bounds.X
        end
        textW = math.clamp(textW, 160, 6000)
        textObj.Position = UDim2.fromOffset(textX, 8)
        textObj.Size = UDim2.fromOffset(textW + 24, lineTotal * lineH + 12)
        scroll.CanvasSize = UDim2.fromOffset(math.max(codeBg.AbsoluteSize.X - 2, textX + textW + 24), canvasY)
    end

    local function setCode(raw: any, silent: boolean)
        if el._destroyed then
            return
        end
        local nextText
        if raw == nil then
            nextText = ""
        elseif type(raw) == "table" then
            nextText = table.concat(raw, "\n")
        else
            nextText = tostring(raw)
        end
        local changed = nextText ~= current
        current = nextText
        if flag then
            Library:_setFlag(win, flag, current)
        end
        refresh()
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, current)
        end
    end

    el = {
        Container = card,
        Name = title ~= "" and title or (language ~= "" and ("Code " .. language) or "Code"),
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = titleLabel,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setCode(raw, false)
        end,
        SetCode = function(self, raw: any)
            if self._destroyed then
                return
            end
            setCode(raw, false)
        end,
        _silentSet = function(raw: any)
            if el._destroyed then
                return
            end
            setCode(raw, true)
        end,
        Get = function(self)
            return current
        end,
        GetCode = function(self)
            return current
        end,
        _onDisabledChanged = function(disabled: boolean)
            if editable then
                textObj.TextEditable = not disabled
                if disabled then
                    pcall(function()
                        textObj:ReleaseFocus()
                    end)
                end
            end
        end,
    }

    win:_listen(function()
        paintStatus()
    end)

    if editable then
        win._maid:Add(textObj:GetPropertyChangedSignal("Text"):Connect(function()
            if changing or el._destroyed then
                return
            end
            local nextText = textObj.Text
            if nextText == current then
                return
            end
            current = nextText
            if flag then
                Library:_setFlag(win, flag, current)
            end
            win:_notifyChanged()
            -- Debounced layout refresh: a long paste repaints once, not per character.
            refreshToken += 1
            local token = refreshToken
            task.delay(0.06, function()
                if token == refreshToken and not el._destroyed then
                    refresh()
                end
            end)
            fireChange(el, opts, current)
        end))
    end

    if copyBtn and copyIcon then
        win._maid:Add(copyBtn.MouseButton1Click:Connect(function()
            if el._destroyed then
                return
            end
            if copyToClipboard(current) then
                statusIsCopy = true
                paintStatus()
                if copyIconIsText then
                    copyIcon.TextColor3 = Library._theme.Accent
                else
                    copyIcon.ImageColor3 = Library._theme.Accent
                end
                copyToken += 1
                local token = copyToken
                task.delay(1.1, function()
                    if token ~= copyToken or el._destroyed then
                        return
                    end
                    statusIsCopy = false
                    paintStatus()
                    local col = statusLabel and statusLabel.TextColor3 or Library._theme.TextMuted
                    if copyIconIsText then
                        copyIcon.TextColor3 = Library._theme.TextMuted
                    else
                        copyIcon.ImageColor3 = Library._theme.TextMuted
                    end
                    _ = col
                end)
            end
        end))
    end

    initElement(el, win, tab, true, opts)
    if editable then
        textObj.TextEditable = not el.Disabled
    end
    if flag then
        Library:_setFlag(win, flag, current)
    end
    paintStatus()
    refresh()
    return el
end
