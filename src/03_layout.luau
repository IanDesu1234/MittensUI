--==================================================================================
-- Layout layer: ColumnLayout, ModuleCard, SubTab, Tab shell, FloatingPanel
--==================================================================================

local Window = {}
Window.__index = Window

local Tab = {}
Tab.__index = Tab

local SubTab = {}
SubTab.__index = SubTab

local ModuleCard = {}
ModuleCard.__index = ModuleCard

local ColumnLayout = {}
ColumnLayout.__index = ColumnLayout

local FloatingPanel = {}
FloatingPanel.__index = FloatingPanel

local Elements = {}
local createTab

local function slugify(text: any): string
    local raw = tostring(text or ""):lower()
    raw = raw:gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
    if raw == "" then
        raw = "item"
    end
    return raw
end

local function uniqueName(base: string, taken: { [string]: boolean }): string
    if not taken[base] then
        taken[base] = true
        return base
    end
    local n = 2
    while taken[base .. "-" .. tostring(n)] do
        n += 1
    end
    local id = base .. "-" .. tostring(n)
    taken[id] = true
    return id
end

local function trimSpaces(text: any): string
    return tostring(text or ""):match("^%s*(.-)%s*$") or ""
end

--==================================================================================
-- ColumnLayout — Oasis two-column grid (one column only under 300px page width)
--==================================================================================

-- Oasis page column padding: 1 top, 6 right, 14 bottom, 1 left (Page.lua).
local COL_PAD_TOP = 1
local COL_PAD_RIGHT = 6
local COL_PAD_BOTTOM = 14
local COL_PAD_LEFT = 1
local COL_SINGLE_MIN_WIDTH = 300
local EASE_CARD = TweenInfo.new(MOTION.Collapse, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

function ColumnLayout.new(win: any, scroll: ScrollingFrame)
    local layer = win:_new("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = false,
        ZIndex = 5,
    }, scroll)

    local indicator = win:_new("Frame", {
        Size = UDim2.fromOffset(0, 2),
        Position = UDim2.fromOffset(0, 0),
        BackgroundColor3 = Library._theme.Accent,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 70,
    }, layer)
    win:_corner(indicator, 1)
    win:_bind(indicator, "BackgroundColor3", "Accent")

    local self = setmetatable({
        win = win,
        scroll = scroll,
        layer = layer,
        indicator = indicator,
        cols = { {}, {}, {} },
        colCount = 2,
        _order = {},
        _userArranged = false,
        _autoPackToken = 0,
        _tweens = {},
        _relayoutQueued = false,
        _dragging = nil,
    }, ColumnLayout)

    win._maid:Add(scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if not win.Destroyed then
            self:Relayout(false)
        end
    end))
    win._maid:Add(scroll)

    return self
end

function ColumnLayout:_metrics(): (number, number, number, number)
    local width = self.scroll.AbsoluteSize.X
    if width <= 0 then
        width = 716
    end
    -- Oasis pages hold two columns of 50%-5; the single-column fallback only
    -- kicks in when the page itself is narrower than 300px.
    local wanted = if width < COL_SINGLE_MIN_WIDTH then 1 else 2
    if wanted ~= self.colCount then
        self:_rebalance(wanted)
    end
    local colW = (width - CARD_GAP * (wanted - 1)) / wanted
    return wanted, colW, 0, width
end

function ColumnLayout:_colX(ci: number, colW: number): number
    return (ci - 1) * (colW + CARD_GAP)
end

function ColumnLayout:_colHeight(ci: number): number
    local total = 0
    for _, card in ipairs(self.cols[ci]) do
        total += card:_layoutHeight() + CARD_GAP
    end
    return total
end

-- Greedy height-aware deal used until the user arranges the layout by hand.
-- Column count changes keep creation order; manual layouts keep column-major order.
function ColumnLayout:_assignColumns(cards: { any }, count: number): { { any } }
    local fresh: { { any } } = { {}, {}, {} }
    if self._userArranged then
        for i, card in ipairs(cards) do
            local ci = ((i - 1) % count) + 1
            table.insert(fresh[ci], card)
        end
        return fresh
    end
    local heights: { [number]: number } = {}
    for ci = 1, count do
        heights[ci] = 0
    end
    for _, card in ipairs(cards) do
        local target, best = 1, math.huge
        for ci = 1, count do
            if heights[ci] < best then
                best = heights[ci]
                target = ci
            end
        end
        table.insert(fresh[target], card)
        heights[target] += (card._floating and CARD_PLACEHOLDER_HEIGHT or card:_layoutHeight()) + CARD_GAP
    end
    return fresh
end

function ColumnLayout:_rebalance(count: number)
    local flat: { any } = {}
    if self._userArranged then
        for ci = 1, 3 do
            for _, card in ipairs(self.cols[ci] or {}) do
                flat[#flat + 1] = card
            end
        end
    else
        local seen: { [any]: boolean } = {}
        for _, card in ipairs(self._order) do
            if not card._destroyed and self:_find(card) then
                seen[card] = true
                flat[#flat + 1] = card
            end
        end
        for ci = 1, 3 do
            for _, card in ipairs(self.cols[ci] or {}) do
                if not seen[card] then
                    seen[card] = true
                    flat[#flat + 1] = card
                end
            end
        end
    end
    self.colCount = count
    self.cols = self:_assignColumns(flat, count)
end

function ColumnLayout:_markUserArranged()
    self._userArranged = true
    self._autoPackToken += 1
end

-- Body heights are measured asynchronously, so cards added in one builder pass
-- all report height 0 when AddCard runs and land round-robin (1,2,1,2). Re-pack
-- once after the first frames so the columns balance on measured heights.
-- Any drag, MoveCard or ApplyLayout cancels the pending pass.
function ColumnLayout:_scheduleAutoPack()
    if self._userArranged or self.win.Destroyed then
        return
    end
    self._autoPackToken += 1
    local token = self._autoPackToken
    task.delay(0.06, function()
        if self.win.Destroyed or self._userArranged or token ~= self._autoPackToken or self._dragging then
            return
        end
        self:_autoPack()
    end)
end

function ColumnLayout:_autoPack()
    if self._userArranged or self.win.Destroyed then
        return
    end
    local flat: { any } = {}
    local seen: { [any]: boolean } = {}
    for _, card in ipairs(self._order) do
        if not card._destroyed and self:_find(card) then
            seen[card] = true
            flat[#flat + 1] = card
        end
    end
    for ci = 1, 3 do
        for _, card in ipairs(self.cols[ci] or {}) do
            if not seen[card] and not card._destroyed then
                seen[card] = true
                flat[#flat + 1] = card
            end
        end
    end
    local fresh = self:_assignColumns(flat, self.colCount)
    local changed = false
    for ci = 1, 3 do
        local a, b = self.cols[ci] or {}, fresh[ci] or {}
        if #a ~= #b then
            changed = true
        else
            for i = 1, #a do
                if a[i] ~= b[i] then
                    changed = true
                    break
                end
            end
        end
        if changed then
            break
        end
    end
    if not changed then
        return
    end
    self.cols = fresh
    self:Relayout(true)
end

function ColumnLayout:_shortestColumn(): number
    local best, bestH = 1, math.huge
    for ci = 1, self.colCount do
        local h = self:_colHeight(ci)
        if h < bestH then
            best, bestH = ci, h
        end
    end
    return best
end

function ColumnLayout:_find(card: any): (number?, number?)
    for ci = 1, self.colCount do
        for i, entry in ipairs(self.cols[ci]) do
            if entry == card then
                return ci, i
            end
        end
    end
    return nil, nil
end

function ColumnLayout:_place(target: Instance, pos: UDim2, size: UDim2, animate: boolean)
    local pending = self._tweens[target]
    if pending then
        pending:Cancel()
        self._tweens[target] = nil
    end
    if animate and (target.Position ~= pos or target.Size ~= size) then
        local tween = TweenService:Create(target, EASE_CARD, { Position = pos, Size = size })
        self._tweens[target] = tween
        tween:Play()
    else
        target.Position = pos
        target.Size = size
    end
end

function ColumnLayout:Relayout(animate: boolean, dragged: any?)
    self._relayoutQueued = false
    local count, colW = self:_metrics()
    local top = COL_PAD_TOP
    local cardW = math.max(1, colW - COL_PAD_LEFT - COL_PAD_RIGHT)
    local fullW = math.max(1, colW * count + CARD_GAP * (count - 1) - COL_PAD_LEFT - COL_PAD_RIGHT)
    local ys: { [number]: number } = {}
    local idx: { [number]: number } = {}
    for ci = 1, count do
        ys[ci] = top
        idx[ci] = 1
    end
    local maxY = top
    while true do
        local pickCi: number? = nil
        local pickY = math.huge
        for ci = 1, count do
            local list = self.cols[ci]
            if idx[ci] <= #list then
                local cy = ys[ci]
                if cy < pickY then
                    pickY = cy
                    pickCi = ci
                end
            end
        end
        if not pickCi then
            break
        end
        local ci = pickCi
        local card = self.cols[ci][idx[ci]]
        idx[ci] += 1
        if card._floating then
            local ph = card._placeholder
            if ph then
                ph.Visible = true
                self:_place(ph, UDim2.fromOffset(self:_colX(ci, colW) + COL_PAD_LEFT, ys[ci]), UDim2.fromOffset(cardW, CARD_PLACEHOLDER_HEIGHT), animate)
            end
            ys[ci] += CARD_PLACEHOLDER_HEIGHT + CARD_GAP
            if ys[ci] > maxY then
                maxY = ys[ci]
            end
        elseif card._viewLayout == self and not card._destroyed then
            if card._placeholder then
                card._placeholder.Visible = false
            end
            local h = card:_layoutHeight()
            if card._maximized then
                -- Full-width module: span both columns at the lowest current
                -- column edge, then push every column below it.
                local spanY = top
                for j = 1, count do
                    if ys[j] > spanY then
                        spanY = ys[j]
                    end
                end
                self:_place(card.frame, UDim2.fromOffset(COL_PAD_LEFT, spanY), UDim2.fromOffset(fullW, h), animate)
                local nextY = spanY + h + CARD_GAP
                for j = 1, count do
                    ys[j] = nextY
                end
                if nextY > maxY then
                    maxY = nextY
                end
            else
                self:_place(card.frame, UDim2.fromOffset(self:_colX(ci, colW) + COL_PAD_LEFT, ys[ci]), UDim2.fromOffset(cardW, h), animate)
                ys[ci] += h + CARD_GAP
                if ys[ci] > maxY then
                    maxY = ys[ci]
                end
            end
        end
    end
    local canvasH = math.max(maxY - CARD_GAP + COL_PAD_BOTTOM, self.scroll.AbsoluteSize.Y)
    self.scroll.CanvasSize = UDim2.new(0, 0, 0, canvasH)
end

function ColumnLayout:ScheduleRelayout()
    if self._relayoutQueued or self.win.Destroyed then
        return
    end
    self._relayoutQueued = true
    task.defer(function()
        if not self.win.Destroyed and self._relayoutQueued then
            self:Relayout(true)
        end
    end)
end

function ColumnLayout:AddCard(card: any, ci: number?, index: number?)
    card._layout = self
    card._viewLayout = self
    card.frame.Parent = self.layer
    if card._placeholder then
        card._placeholder.Parent = self.layer
    end
    self._order[#self._order + 1] = card
    local explicit = ci ~= nil or index ~= nil
    if explicit then
        self:_markUserArranged()
    end
    local col = ci or self:_shortestColumn()
    col = math.clamp(col, 1, self.colCount)
    self.cols[col] = self.cols[col] or {}
    if index then
        table.insert(self.cols[col], math.clamp(index, 1, #self.cols[col] + 1), card)
    else
        table.insert(self.cols[col], card)
    end
    self:Relayout(true)
    if not explicit then
        self:_scheduleAutoPack()
    end
end

function ColumnLayout:RemoveCard(card: any, silent: boolean?)
    for ci = 1, 3 do
        local list = self.cols[ci]
        for i = #list, 1, -1 do
            if list[i] == card then
                table.remove(list, i)
            end
        end
    end
    if card._destroyed then
        for i = #self._order, 1, -1 do
            if self._order[i] == card then
                table.remove(self._order, i)
            end
        end
    end
    if not silent then
        self:Relayout(true)
    end
end

function ColumnLayout:InsertCard(card: any, ci: number, index: number)
    ci = math.clamp(ci, 1, self.colCount)
    local list = self.cols[ci]
    table.insert(list, math.clamp(index, 1, #list + 1), card)
    card._layout = self
    card._viewLayout = self
    card.frame.Parent = self.layer
end

function ColumnLayout:MoveCard(card: any, ci: number, index: number)
    self:_markUserArranged()
    self:RemoveCard(card, true)
    self:InsertCard(card, ci, index)
    self:Relayout(true)
end

function ColumnLayout:ClearCards()
    self.cols = { {}, {}, {} }
    self:Relayout(false)
end

-- Pointer target: nearest column center + insertion index + hairline Y.
function ColumnLayout:DropTarget(px: number, py: number): (number, number, number)
    local count, colW = self:_metrics()
    local bestCi, bestDist = 1, math.huge
    for ci = 1, count do
        local center = self:_colX(ci, colW) + colW / 2
        local d = math.abs(px - center)
        if d < bestDist then
            bestCi, bestDist = ci, d
        end
    end
    local y = COL_PAD_TOP
    local idx = #self.cols[bestCi] + 1
    for i, card in ipairs(self.cols[bestCi]) do
        local h = card._floating and CARD_PLACEHOLDER_HEIGHT or card:_layoutHeight()
        if py < y + h / 2 then
            idx = i
            break
        end
        y += h + CARD_GAP
    end
    return bestCi, idx, y
end

function ColumnLayout:ShowIndicator(px: number, py: number)
    local count, colW = self:_metrics()
    local ci, idx, y = self:DropTarget(px, py)
    local x = self:_colX(ci, colW) + COL_PAD_LEFT
    local cardW = math.max(1, colW - COL_PAD_LEFT - COL_PAD_RIGHT)
    self.indicator.Position = UDim2.fromOffset(x, math.max(0, y - 6))
    self.indicator.Size = UDim2.fromOffset(cardW, 2)
    self.indicator.Visible = true
end

-- Applies a stored layout: ordered card IDs per column, unlisted cards appended.
function ColumnLayout:ApplyLayout(cols: any)
    if type(cols) ~= "table" then
        return
    end
    self:_markUserArranged()
    local byId: { [string]: any } = {}
    local all: { any } = {}
    for ci = 1, self.colCount do
        for _, card in ipairs(self.cols[ci]) do
            byId[card.ID] = card
            all[#all + 1] = card
        end
    end
    -- Also catch cards parked in unused third column.
    for ci = self.colCount + 1, 3 do
        for _, card in ipairs(self.cols[ci]) do
            byId[card.ID] = card
            all[#all + 1] = card
        end
    end
    local placed: { [string]: boolean } = {}
    local fresh = { {}, {}, {} }
    for ci = 1, 3 do
        if type(cols[ci]) == "table" then
            for _, id in ipairs(cols[ci]) do
                local card = byId[id]
                if card and not placed[id] then
                    placed[id] = true
                    table.insert(fresh[ci], card)
                end
            end
        end
    end
    for _, card in ipairs(all) do
        if not placed[card.ID] then
            placed[card.ID] = true
            local target = 1
            local bestH = math.huge
            for ci = 1, self.colCount do
                local h = 0
                for _, c in ipairs(fresh[ci]) do
                    h += c:_layoutHeight() + CARD_GAP
                end
                if ci == 1 then
                    h = h
                end
                if h < bestH then
                    bestH = h
                    target = ci
                end
            end
            table.insert(fresh[target], card)
        end
    end
    self.cols = fresh
    for ci = 1, 3 do
        for _, card in ipairs(self.cols[ci]) do
            card._layout = self
            if not card._floating then
                card._viewLayout = self
                card.frame.Parent = self.layer
            end
        end
    end
    self:Relayout(false)
end

function ColumnLayout:Snapshot(): { { string } }
    local out: { { string } } = {}
    for ci = 1, 3 do
        out[ci] = {}
        for _, card in ipairs(self.cols[ci]) do
            table.insert(out[ci], card.ID)
        end
    end
    return out
end

--==================================================================================
-- ModuleCard — self-contained card with draggable header + auto-sized body
--==================================================================================

local function paintIcon(obj: Instance, isText: boolean, color: Color3)
    if isText then
        obj.TextColor3 = color
    else
        obj.ImageColor3 = color
    end
end

function ModuleCard.new(win: any, sub: any, title: string, opts: any?)
    opts = opts or {}
    local id = uniqueName(sub.ID .. ":" .. slugify(title), win._ids)

    local keyText: string? = nil
    if opts.Keybind ~= nil and opts.Keybind ~= false and opts.Keybind ~= "" then
        if type(opts.Keybind) == "table" then
            local rawKey = opts.Keybind.Key or opts.Keybind[1]
            if rawKey ~= nil and rawKey ~= "" then
                keyText = tostring(rawKey)
            end
        else
            keyText = tostring(opts.Keybind)
        end
    elseif opts.Key ~= nil and opts.Key ~= false and opts.Key ~= "" then
        keyText = tostring(opts.Key)
    end

    local theme = Library._theme
    local card: any = setmetatable({
        ID = id,
        Name = title,
        Title = title,
        Description = opts.Description ~= nil and tostring(opts.Description) or "",
        _win = win,
        _sub = sub,
        _layout = sub._layout,
        _viewLayout = sub._layout,
        _elements = {},
        _decor = {},
        _isUserTab = sub._isUserTab == true and opts._internal ~= true,
        _collapsed = false,
        _collapsible = opts.Collapsible ~= false,
        _favorite = false,
        _floating = false,
        _maximized = false,
        _adoptedBy = nil,
        _destroyed = false,
        _bodyHeight = 0,
        _headerHeight = CARD_HEADER_HEIGHT,
        _dragOrigin = nil,
        _panel = nil,
        _sourceLabel = nil,
        _icon = opts.Icon,
        _keybind = keyText,
        _risky = opts.Risky == true,
        _locked = opts.Locked == true,
        _enabled = opts.Enabled == true or opts.Active == true,
        _hovered = false,
        _description = nil,
    }, ModuleCard)

    local frame = win:_new("Frame", {
        Name = "Card_" .. id,
        Size = UDim2.new(1, 0, 0, CARD_HEADER_HEIGHT),
        BackgroundColor3 = theme.Surface,
        BackgroundTransparency = SURFACE_TRANSPARENCY,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, sub._layout.layer)
    win:_corner(frame, R_CARD)
    win:_bind(frame, "BackgroundColor3", "Surface")

    -- Oasis card outline: state driven (hover / accent for enabled cards) and
    -- tweened over 0.12s rather than theme-bound directly.
    local frameStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency or 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)

    -- Header ----------------------------------------------------------------------
    -- Auto-height stack: padding 11/12/10/12, gap 3, title row 18, description,
    -- 11px divider strip, 18px footer row.
    local header = win:_new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Active = true,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, frame)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 11),
        PaddingRight = UDim.new(0, 12),
        PaddingBottom = UDim.new(0, 10),
        PaddingLeft = UDim.new(0, 12),
    }, header)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, 3),
    }, header)

    local titleRow = win:_new("Frame", {
        Name = "TitleRow",
        Size = UDim2.new(1, 0, 0, 18),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = 1,
        ZIndex = 8,
    }, header)

    local titleX = 0
    local iconObj: Instance? = nil
    local iconIsText = false
    if opts.Icon ~= nil and opts.Icon ~= "" then
        iconObj, iconIsText = createIcon(win, titleRow, opts.Icon, 15, {
            Position = UDim2.fromOffset(0, 1.5),
            AnchorPoint = Vector2.new(0, 0),
            ZIndex = 9,
        })
        paintIcon(iconObj, iconIsText, theme.Accent)
        titleX = 21
    end

    local hasCollapse = card._collapsible
    local hasStar = card._isUserTab and opts.Favorite ~= false
    local hasPop = card._isUserTab
    local hasMax = opts.Maximizable ~= false
    local rightCount = (hasCollapse and 1 or 0) + (hasStar and 1 or 0) + (hasPop and 1 or 0) + (hasMax and 1 or 0)
    local rightWidth = 0
    if hasCollapse then
        rightWidth += 16
    end
    if hasStar then
        rightWidth += 14
    end
    if hasPop then
        rightWidth += 14
    end
    if hasMax then
        rightWidth += 14
    end
    if rightCount > 1 then
        rightWidth += 4 * (rightCount - 1)
    end

    -- Fixed fill width: AutomaticSize.X + TextTruncate truncated short titles to
    -- "Quick..." on first render, because the auto-measure ran before the font face loaded.
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(titleX, 0),
        Size = UDim2.new(1, -(titleX + (rightCount > 0 and rightWidth + 6 or 0)), 1, 0),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 9,
    }, titleRow)
    win:_new("UISizeConstraint", { MaxSize = Vector2.new(190, 18) }, titleLabel)
    local descShown = card.Description ~= ""

    -- Right action cluster: gap 4, 14px star/pop icons, 16px chevron.
    local right = win:_new("Frame", {
        Name = "Actions",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(0, 18),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, titleRow)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Padding = UDim.new(0, 4),
    }, right)

    local function makeHeaderButton(iconKey: string, size: number, iconSize: number, order: number, onClick: any): (TextButton, Instance, boolean)
        local btn = win:_new("TextButton", {
            Size = UDim2.fromOffset(size, size),
            LayoutOrder = order,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 10,
        }, right)
        local obj, isText = createIcon(win, btn, iconKey, iconSize, {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            ZIndex = 11,
        })
        btn.MouseButton1Click:Connect(function()
            if not card._destroyed then
                onClick()
            end
        end)
        return btn, obj, isText
    end

    local function setIconAlpha(obj: Instance?, isText: boolean, alpha: number)
        if not obj then
            return
        end
        if isText then
            obj.TextTransparency = alpha
        else
            obj.ImageTransparency = alpha
        end
    end

    -- Description -----------------------------------------------------------------
    local description = win:_new("TextLabel", {
        Name = "Description",
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = card.Description,
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Visible = descShown,
        LayoutOrder = 2,
        ZIndex = 8,
    }, header)
    win:_bind(description, "TextColor3", "TextMuted")
    card._description = description

    -- Divider strip: 11px tall, 1px Divider rule fading at both ends ---------------
    local dividerStrip = win:_new("Frame", {
        Name = "Divider",
        Size = UDim2.new(1, 0, 0, 11),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = 3,
        ZIndex = 8,
    }, header)
    local rule = win:_new("Frame", {
        Name = "Rule",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(1, 24, 0, 1),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, dividerStrip)
    win:_bind(rule, "BackgroundColor3", "Divider")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.65),
            NumberSequenceKeypoint.new(0.5, 0),
            NumberSequenceKeypoint.new(1, 0.65),
        }),
    }, rule)

    -- Footer row: key pill left, 16px collapse chevron right ----------------------
    local footer = win:_new("Frame", {
        Name = "Footer",
        Size = UDim2.new(1, 0, 0, 18),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = 4,
        ZIndex = 8,
    }, header)
    if keyText ~= nil then
        local keyPill = win:_new("Frame", {
            Name = "KeyPill",
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 0, 0.5, 0),
            Size = UDim2.fromOffset(0, 18),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = theme.Elevated,
            BackgroundTransparency = ELEVATED_TRANSPARENCY,
            BorderSizePixel = 0,
            ZIndex = 9,
        }, footer)
        win:_corner(keyPill, R_MICRO)
        win:_bind(keyPill, "BackgroundColor3", "Elevated")
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 7),
            PaddingRight = UDim.new(0, 7),
        }, keyPill)
        local pillStroke = win:_new("UIStroke", {
            Thickness = 1,
            Color = theme.Stroke,
            Transparency = 0.7,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, keyPill)
        win:_bind(pillStroke, "Color", "Stroke")
        local keyLabel = win:_new("TextLabel", {
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = keyText,
            FontFace = FONT_BOLD,
            TextSize = 10,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 10,
        }, keyPill)
        win:_bind(keyLabel, "TextColor3", "Text")
        card._keyPill = keyPill
        card._keyLabel = keyLabel
    end

    -- Footer collapse chevron (16px, right-aligned).
    local footerCollapseBtn: TextButton? = nil
    local footerCollapseObj: Instance? = nil
    local footerCollapseIsText = false
    if hasCollapse then
        footerCollapseBtn = win:_new("TextButton", {
            Name = "FooterCollapse",
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.fromOffset(16, 16),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 9,
        }, footer)
        footerCollapseObj, footerCollapseIsText = createIcon(win, footerCollapseBtn, "chevron-up", 16, {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            ZIndex = 10,
        })
        footerCollapseBtn.MouseButton1Click:Connect(function()
            if not card._destroyed then
                card:SetCollapsed(not card._collapsed)
            end
        end)
    end
    card._footerCollapseBtn = footerCollapseBtn
    card._footerCollapseObj = footerCollapseObj
    card._footerCollapseIsText = footerCollapseIsText

    -- Collapse / expand arrow ------------------------------------------------------
    if hasCollapse then
        local function paintCollapse()
            local collapsed = card._collapsed
            local function paintOne(obj: Instance?, isText: boolean)
                if not obj then
                    return
                end
                if isText then
                    obj.Text = collapsed and "+" or "−"
                else
                    local asset = Library:_asset(collapsed and "chevron-down" or "chevron-up")
                    if asset then
                        obj.Image = asset
                    end
                end
                paintIcon(obj, isText, themeColor("TextMuted"))
                setIconAlpha(obj, isText, 0)
            end
            paintOne(card._collapseObj, card._collapseIsText)
            paintOne(card._footerCollapseObj, card._footerCollapseIsText)
        end
        local collapseBtn, collapseObj, collapseIsText = makeHeaderButton("chevron-up", 16, 16, 4, function()
            card:SetCollapsed(not card._collapsed)
        end)
        card._collapseBtn, card._collapseObj, card._collapseIsText = collapseBtn, collapseObj, collapseIsText
        card._paintCollapse = paintCollapse
        paintCollapse()
    end

    -- Favorite star ----------------------------------------------------------------
    if hasStar then
        local starHovered = false
        local function paintStar()
            if not card._starObj then
                return
            end
            local t = Library._theme
            local on = card._favorite
            local shown = on or card._hovered
            local col = on and t.Warning or (starHovered and t.Text or t.TextMuted)
            paintIcon(card._starObj, card._starIsText, col)
            setIconAlpha(card._starObj, card._starIsText, shown and 0 or 1)
        end
        local starBtn, starObj, starIsText = makeHeaderButton("star", 14, 14, 1, function()
            card:SetFavorite(not card._favorite)
        end)
        card._starBtn, card._starObj, card._starIsText = starBtn, starObj, starIsText
        card._paintStar = paintStar
        starBtn.MouseEnter:Connect(function()
            starHovered = true
            paintStar()
        end)
        starBtn.MouseLeave:Connect(function()
            starHovered = false
            paintStar()
        end)
        paintStar()
    end

    -- Maximize (inline full-width span) ---------------------------------------------
    if hasMax then
        local maxHovered = false
        local function paintMax()
            if not card._maxObj then
                return
            end
            local t = Library._theme
            local on = card._maximized
            local shown = card._hovered or on
            if card._maxIsText then
                card._maxObj.Text = on and "-" or "+"
            else
                local asset = Library:_asset(on and "restore" or "maximize")
                if asset then
                    card._maxObj.Image = asset
                end
            end
            paintIcon(card._maxObj, card._maxIsText, on and t.Accent or (maxHovered and t.Text or t.TextMuted))
            setIconAlpha(card._maxObj, card._maxIsText, shown and 0 or 1)
        end
        local maxBtn, maxObj, maxIsText = makeHeaderButton("maximize", 14, 14, 2, function()
            card:ToggleMaximized()
        end)
        card._maxBtn, card._maxObj, card._maxIsText = maxBtn, maxObj, maxIsText
        card._paintMax = paintMax
        maxBtn.MouseEnter:Connect(function()
            maxHovered = true
            paintMax()
        end)
        maxBtn.MouseLeave:Connect(function()
            maxHovered = false
            paintMax()
        end)
        paintMax()
    end

    -- Pop-out ----------------------------------------------------------------------
    if hasPop then
        local popHovered = false
        local function paintPop()
            if not card._popObj then
                return
            end
            local t = Library._theme
            local shown = card._hovered or card._floating
            paintIcon(card._popObj, card._popIsText, popHovered and t.Text or t.TextMuted)
            setIconAlpha(card._popObj, card._popIsText, shown and 0 or 1)
        end
        local popBtn, popObj, popIsText = makeHeaderButton("external-link", 14, 14, 3, function()
            if card._floating then
                card:SetFloating(false)
            else
                card:SetFloating(true)
            end
        end)
        card._popBtn, card._popObj, card._popIsText = popBtn, popObj, popIsText
        card._paintPop = paintPop
        popBtn.MouseEnter:Connect(function()
            popHovered = true
            paintPop()
        end)
        popBtn.MouseLeave:Connect(function()
            popHovered = false
            paintPop()
        end)
        paintPop()
    end

    -- Body -------------------------------------------------------------------------
    local body = win:_new("Frame", {
        Name = "Body",
        Position = UDim2.fromOffset(0, CARD_HEADER_HEIGHT),
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, frame)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, CARD_PAD_X),
        PaddingRight = UDim.new(0, CARD_PAD_X),
        PaddingBottom = UDim.new(0, CARD_PAD_BOTTOM),
        PaddingTop = UDim.new(0, CARD_OPTIONS_PAD_TOP),
    }, body)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, CARD_OPTIONS_GAP),
    }, body)

    local sourceLabel = win:_new("TextLabel", {
        Name = "SourceCaption",
        Size = UDim2.new(1, 0, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_MED,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        LayoutOrder = 0,
        ZIndex = 8,
    }, body)
    win:_bind(sourceLabel, "TextColor3", "Accent")

    -- Default icon for pop-out floats / placeholders.
    local fallbackIcon: Instance? = nil
    local fallbackIconIsText = false

    card._page = body
    card._options = body
    card._frame = frame
    card.frame = frame
    card._header = header
    card._titleLabel = titleLabel
    card._body = body
    card._frameStroke = frameStroke
    card._sourceLabel = sourceLabel
    card._favorite = opts.Favorited == true
    card._iconObj = iconObj
    card._iconIsText = iconIsText
    card._headerHeight = 74 + (descShown and 17 or 0)

    -- Stroke paint -----------------------------------------------------------------
    local function paintStroke(animate: boolean?)
        if card._destroyed then
            return
        end
        local t = Library._theme
        local col: Color3
        local transparency: number
        if card._enabled then
            col = t.Accent
            transparency = math.clamp((t.StrokeTransparency or 0.55) + 0.10, 0.35, 0.75)
        else
            local base = t.StrokeTransparency or 0.55
            col = t.Stroke
            transparency = card._hovered and math.max(0, base - 0.15) or base
        end
        if animate == true then
            Library:_tween(frameStroke, "cardStroke", TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                Color = col,
                Transparency = transparency,
            })
        else
            Library:_cancelTween(frameStroke, "cardStroke")
            frameStroke.Color = col
            frameStroke.Transparency = transparency
        end
    end
    card._paintStroke = paintStroke
    paintStroke(false)

    local function paintTitle()
        local t = Library._theme
        if card._locked then
            titleLabel.TextColor3 = t.TextDim or t.SubText
        elseif card._risky then
            titleLabel.TextColor3 = t.Danger
        else
            titleLabel.TextColor3 = t.Text
        end
        if iconObj then
            paintIcon(iconObj, iconIsText, t.Accent)
        end
    end
    paintTitle()

    local function refreshReveal()
        if card._paintStar then
            card._paintStar()
        end
        if card._paintPop then
            card._paintPop()
        end
    end
    -- _favorite is assigned after the star block was built, so paint once with it set.
    refreshReveal()

    frame.MouseEnter:Connect(function()
        if card._hovered or card._destroyed then
            return
        end
        card._hovered = true
        paintStroke(true)
        refreshReveal()
    end)
    frame.MouseLeave:Connect(function()
        if not card._hovered or card._destroyed then
            return
        end
        card._hovered = false
        paintStroke(true)
        refreshReveal()
    end)

    win:_listen(function()
        if not card._destroyed then
            paintStroke(false)
            paintTitle()
            if card._paintCollapse then
                card._paintCollapse()
            end
            if card._paintMax then
                card._paintMax()
            end
            refreshReveal()
        end
    end)

    win._cardsById[id] = card
    win._cards[#win._cards + 1] = card
    -- Favorited cards created with opts.Favorited must enter the window
    -- registry up front, otherwise Favorites persistence misses them.
    if card._favorite and card._isUserTab then
        win._favoriteSet[id] = true
        win._favorites[#win._favorites + 1] = id
    end
    if type(win._invalidateSearchIndex) == "function" then
        win:_invalidateSearchIndex()
    end

    -- Placeholder shown in the home grid while the card floats ----------------------
    local placeholder = win:_new("Frame", {
        Name = "FloatingSlot",
        Size = UDim2.fromOffset(100, CARD_PLACEHOLDER_HEIGHT),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 4,
    }, sub._layout.layer)
    win:_corner(placeholder, R_CARD)
    win:_stroke(placeholder, 1)
    local phIcon, phIsText = createIcon(win, placeholder, "package", 13, {
        Position = UDim2.fromOffset(16, CARD_PLACEHOLDER_HEIGHT / 2),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 5,
    })
    paintIcon(phIcon, phIsText, themeColor("Accent"))
    local phLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(30, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, placeholder)
    win:_bind(phLabel, "TextColor3", "SubText")
    local phHit = win:_new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 6,
    }, placeholder)
    phHit.MouseButton1Click:Connect(function()
        if card._panel then
            card._panel:Focus()
        end
    end)
    card._placeholder = placeholder
    card._placeholderLabel = phLabel
    card._placeholderIcon = phIcon
    card._placeholderIconIsText = phIsText

    -- Header/body measurement tracking ----------------------------------------------
    local function onHeaderResized()
        if card._destroyed then
            return
        end
        local h = header.AbsoluteSize.Y
        if h < 1 then
            return
        end
        if math.abs(h - card._headerHeight) > 0.25 then
            card._headerHeight = h
            if not card._floating then
                body.Position = UDim2.fromOffset(0, h)
            end
            if card._floating then
                if card._panel then
                    card._panel:_syncSize(true)
                end
            elseif card._collapsed then
                if card._layout then
                    card._layout:ScheduleRelayout()
                end
            else
                card:_refreshHeight()
            end
        end
    end
    header:GetPropertyChangedSignal("AbsoluteSize"):Connect(onHeaderResized)

    body:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if card._destroyed then
            return
        end
        local h = body.AbsoluteSize.Y
        if math.abs(h - card._bodyHeight) > 0.25 then
            card._bodyHeight = h
            card:_refreshHeight()
        end
    end)

    -- Drag-and-drop by header -------------------------------------------------------
    local pendingPos: Vector2? = nil
    local pendingInput: InputObject? = nil
    local dragInput: InputObject? = nil
    local grabOffset = Vector2.new(0, 0)

    local function updateDrag(input: InputObject)
        local layout = card._layout
        if not layout then
            return
        end
        local localPos = Vector2.new(input.Position.X, input.Position.Y) - layout.layer.AbsolutePosition - grabOffset
        card.frame.Position = UDim2.fromOffset(localPos.X, localPos.Y)
        layout:ShowIndicator(localPos.X + grabOffset.X + 1, localPos.Y + card.frame.AbsoluteSize.Y / 2)
    end

    local function startDrag(input: InputObject)
        local layout = card._layout
        if card._dragging or card._floating or card._viewLayout ~= layout then
            return
        end
        local ci, idx = layout:_find(card)
        if not ci or not idx then
            return
        end
        card._dragOrigin = { ci = ci, idx = idx, layout = layout }
        layout:_markUserArranged()
        table.remove(layout.cols[ci], idx)
        layout:Relayout(true)
        card._dragging = true
        layout._dragging = card
        frame.ZIndex = 60
        local abs = frame.AbsolutePosition
        grabOffset = Vector2.new(input.Position.X - abs.X, input.Position.Y - abs.Y)
        dragInput = input
        layout:ShowIndicator(input.Position.X - layout.layer.AbsolutePosition.X, input.Position.Y - layout.layer.AbsolutePosition.Y)
    end

    local function finishDrag()
        local layout = card._layout
        card._dragging = false
        if not layout then
            return
        end
        local indicatorPos = layout.indicator.Position
        local px = indicatorPos.X.Offset + 1
        local py = indicatorPos.Y.Offset + 8
        local ci, idx = layout:DropTarget(px, py)
        layout.indicator.Visible = false
        layout._dragging = nil
        frame.ZIndex = 6
        card._dragOrigin = nil
        layout:InsertCard(card, ci, idx)
        layout:Relayout(true)
        win:_notifyChanged()
    end

    local function cancelDrag()
        local origin = card._dragOrigin
        card._dragging = false
        card._dragOrigin = nil
        if not origin or not origin.layout then
            return
        end
        local layout = origin.layout
        layout.indicator.Visible = false
        layout._dragging = nil
        frame.ZIndex = 6
        layout:InsertCard(card, origin.ci, origin.idx)
        layout:Relayout(true)
    end

    if card._isUserTab then
        local touchHoldToken = 0

        local function onCardPointer(input: InputObject)
            if card._destroyed then
                win._pointer:End(card)
                return
            end
            if pendingInput ~= nil and pendingPos ~= nil then
                local okInput = input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
                if okInput and (Vector2.new(input.Position.X, input.Position.Y) - pendingPos).Magnitude >= 4 then
                    local startInput = pendingInput
                    touchHoldToken += 1
                    pendingPos = nil
                    pendingInput = nil
                    startDrag(startInput)
                end
            end
            if card._dragging and dragInput ~= nil then
                local isMove = input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
                if isMove then
                    updateDrag(input)
                end
            end
        end

        local function onCardPointerEnded(input: InputObject)
            if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            touchHoldToken += 1
            pendingPos = nil
            pendingInput = nil
            if card._destroyed then
                win._pointer:End(card)
                return
            end
            if card._dragging then
                dragInput = nil
                -- Accept the drop only when the pointer is inside the grid.
                local layout = card._layout
                if layout then
                    local rel = Vector2.new(input.Position.X, input.Position.Y) - layout.layer.AbsolutePosition
                    if rel.X >= 0 and rel.Y >= 0 and rel.X <= layout.layer.AbsoluteSize.X and rel.Y <= math.max(layout.scroll.AbsoluteSize.Y, layout.scroll.CanvasSize.Y.Offset) then
                        finishDrag()
                    else
                        cancelDrag()
                    end
                else
                    cancelDrag()
                end
            end
            win._pointer:End(card)
        end

        header.InputBegan:Connect(function(input)
            if card._destroyed or card._floating then
                return
            end
            if input.UserInputType == Enum.UserInputType.MouseButton2 then
                if type(win._showCardContextMenu) == "function" then
                    win:_showCardContextMenu(card, Vector2.new(input.Position.X, input.Position.Y))
                end
                return
            end
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                pendingPos = Vector2.new(input.Position.X, input.Position.Y)
                pendingInput = input
                win._pointer:Begin(card, { Changed = onCardPointer, Ended = onCardPointerEnded, Origin = header })
                if input.UserInputType == Enum.UserInputType.Touch then
                    touchHoldToken += 1
                    local token = touchHoldToken
                    task.delay(0.55, function()
                        if token == touchHoldToken and not card._destroyed and pendingInput == input and not card._dragging then
                            pendingInput = nil
                            pendingPos = nil
                            win._pointer:End(card)
                            if type(win._showCardContextMenu) == "function" then
                                win:_showCardContextMenu(card, Vector2.new(input.Position.X, input.Position.Y))
                            end
                        end
                    end)
                end
            end
        end)
    end

    frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if card._floating and card._panel and not card._destroyed then
            card._panel:_syncSize(true)
        end
    end)

    if opts.Collapsed == true then
        card._collapsed = false
        card:SetCollapsed(true, true)
    end

    return card
end

function ModuleCard:_layoutHeight(): number
    if self._floating then
        return CARD_PLACEHOLDER_HEIGHT
    end
    local headerH = self._headerHeight or CARD_HEADER_HEIGHT
    if self._collapsed then
        return headerH
    end
    return headerH + math.max(0, self._bodyHeight)
end

function ModuleCard:_refreshHeight()
    if self._destroyed then
        return
    end
    if self._floating then
        if self._panel then
            self._panel:_syncSize(true)
        end
        return
    end
    if self._collapsed then
        return
    end
    if self._layout then
        self._layout:ScheduleRelayout()
    end
end

function ModuleCard:SetTitle(text: string): ()
    if self._destroyed then
        return
    end
    self.Title = tostring(text)
    self.Name = self.Title
    self._titleLabel.Text = self.Title
    if self._placeholderLabel then
        self._placeholderLabel.Text = self.Title
    end
    if self._panel then
        self._panel._titleLabel.Text = self.Title
    end
end

function ModuleCard:SetCollapsed(state: boolean, instant: boolean?): ()
    if self._destroyed then
        return
    end
    state = state == true
    if self._collapsed == state and not instant then
        return
    end
    self._collapsed = state
    if self._collapsible and self._paintCollapse then
        self._paintCollapse(false)
    end
    if self._panel and self._panel._paintCollapseBtn then
        self._panel._paintCollapseBtn()
    end
    if not state then
        self._body.Visible = true
    end
    local layout = self._layout
    if self._floating then
        if self._panel then
            self._panel:_syncSize(not instant)
        end
    elseif layout then
        layout:Relayout(not instant)
    end
    if state then
        task.delay(MOTION.Collapse + 0.02, function()
            if not self._destroyed and self._collapsed then
                self._body.Visible = false
                -- Delayed re-fit: once the clipped body is gone the card snaps to
                -- the measured header while the frame height tween has settled.
                if self._layout and not self._floating then
                    self._layout:ScheduleRelayout()
                elseif self._panel then
                    self._panel:_syncSize(false)
                end
            end
        end)
    end
    self._win:_notifyChanged()
    if self._win._mode == "search" and self._win._searchQuery ~= "" then
        self._win:_refreshSearchHighlights()
    end
end

function ModuleCard:ToggleCollapsed(): ()
    self:SetCollapsed(not self._collapsed)
end

function ModuleCard:SetFavorite(state: boolean): ()
    if self._destroyed then
        return
    end
    self._favorite = state == true
    if self._paintStar then
        self._paintStar(false)
    end
    self._win:_onFavoriteChanged(self, self._favorite)
end

function ModuleCard:IsFavorite(): boolean
    return self._favorite == true
end

function ModuleCard:IsCollapsed(): boolean
    return self._collapsed == true
end

-- Source caption row shown at the top of the card body while it is adopted
-- into a cross-tab view (search results). Hidden for normal page cards.
function ModuleCard:SetSourceCaption(text: any): ()
    if self._destroyed or not self._sourceLabel then
        return
    end
    local value = text == nil and "" or tostring(text)
    local show = value ~= ""
    local label = self._sourceLabel
    if label.Visible == show and label.Text == value then
        return
    end
    label.Text = value
    label.Visible = show
    if self._layout and not self._floating then
        self._layout:ScheduleRelayout()
    end
end

function ModuleCard:IsFloating(): boolean
    return self._floating == true
end

function ModuleCard:_cardForElements(): any
    return self
end

function ModuleCard:_onElementAdded(el: any): ()
    local win = self._win
    if win._mode == "search" and win._searchQuery ~= "" then
        win:_queueSearchRefresh()
    end
end

function ModuleCard:SetFloating(state: boolean, storedPos: any?): ()
    if self._destroyed then
        return
    end
    state = state == true
    if self._floating == state then
        return
    end
    local win = self._win
    if state then
        win:_releaseAdoption()
        self._floating = true
        if self._popBtn then
            self._popBtn.Visible = false
        end
        if self._panel then
            self._panel:Destroy(true)
            self._panel = nil
        end
        self._panel = FloatingPanel.new(win, self, storedPos)
        -- The floating panel brings its own header + dock button; the card frame
        -- inside it renders only the body so the title is never shown twice.
        self._header.Visible = false
        self._body.Position = UDim2.fromOffset(0, 0)
        self._body.Visible = not self._collapsed
        self.frame.BackgroundTransparency = 1
        if self._frameStroke then
            self._frameStroke.Enabled = false
        end
        if self._paintPop then
            self._paintPop()
        end
        self._viewLayout = self._layout
        self.frame.Parent = self._panel._body
        self.frame.Position = UDim2.fromOffset(0, 0)
        local bodyH = self._collapsed and 0 or math.max(self._bodyHeight, self._body.AbsoluteSize.Y)
        self.frame.Size = UDim2.new(1, 0, 0, bodyH)
        self.frame.ZIndex = 3
        self._panel:_syncSize(true)
        if self._layout then
            self._layout:Relayout(true)
        end
        if win._mode == "favorites" then
            win:_rebuildFavorites()
        end
        win:_notifyChanged()
    else
        local homeSub = self._sub
        local panel = self._panel
        self._panel = nil
        if panel then
            panel:Destroy(true)
        end
        self._floating = false
        self._viewLayout = self._layout
        self.frame.Parent = self._layout.layer
        self.frame.ZIndex = 6
        self.frame.BackgroundTransparency = SURFACE_TRANSPARENCY
        if self._frameStroke then
            self._frameStroke.Enabled = true
        end
        if self._paintStroke then
            self._paintStroke(false)
        end
        if self._header then
            self._header.Visible = true
        end
        self._body.Position = UDim2.fromOffset(0, self._headerHeight or CARD_HEADER_HEIGHT)
        self._body.Visible = not self._collapsed
        if self._popBtn then
            self._popBtn.Visible = true
        end
        if self._paintPop then
            self._paintPop()
        end
        if self._placeholder then
            self._placeholder.Visible = false
        end
        if homeSub and homeSub._layout == self._layout then
            self._layout:Relayout(true)
        end
        win:_notifyChanged()
        if win._mode == "favorites" then
            win:_rebuildFavorites()
        end
    end
end

function ModuleCard:IsMaximized(): boolean
    return self._maximized == true
end

function ModuleCard:SetMaximized(state: boolean, silent: boolean?): ()
    if self._destroyed then
        return
    end
    state = state == true
    if self._maximized == state then
        return
    end
    self._maximized = state
    if self._paintMax then
        self._paintMax()
    end
    if not self._floating and self._layout then
        self._layout:Relayout(true)
    end
    if not silent then
        self._win:_notifyChanged()
    end
end

function ModuleCard:ToggleMaximized(): ()
    self:SetMaximized(not self._maximized)
end

function ModuleCard:Maximize(): ()
    self:SetMaximized(true)
end

function ModuleCard:Restore(): ()
    self:SetMaximized(false)
end

function ModuleCard:PopOut(): ()
    self:SetFloating(true)
end

function ModuleCard:Dock(): ()
    self:SetFloating(false)
end

function ModuleCard:Destroy(): ()
    if self._destroyed then
        return
    end
    self._destroyed = true
    if self._frameStroke then
        Library:_cancelTween(self._frameStroke, "cardStroke")
    end
    local win = self._win
    if win._pointer then
        win._pointer:End(self)
    end
    if self._panel then
        self._panel:Destroy(true)
        self._panel = nil
    end
    if self._viewLayout and self._viewLayout ~= self._layout then
        self._viewLayout:RemoveCard(self, true)
    end
    if self._layout then
        self._layout:RemoveCard(self, true)
        self._layout:Relayout(false)
    end
    if self._placeholder then
        self._placeholder:Destroy()
        self._placeholder = nil
    end
    for _, el in ipairs(self._elements) do
        if el.Flag then
            Library:_unregisterFlag(win, el.Flag, el)
        end
    end
    self._elements = {}
    if self._sub then
        for i = #self._sub._cards, 1, -1 do
            if self._sub._cards[i] == self then
                table.remove(self._sub._cards, i)
            end
        end
    end
    win._cardsById[self.ID] = nil
    for i = #win._cards, 1, -1 do
        if win._cards[i] == self then
            table.remove(win._cards, i)
        end
    end
    if type(win._invalidateSearchIndex) == "function" then
        win:_invalidateSearchIndex()
    end
    win:_removeFavoriteId(self.ID)
    self.frame:Destroy()
    win:_notifyChanged()
end

--==================================================================================
-- SubTab — one page (own scrolling frame + ColumnLayout + card list)
--==================================================================================

function SubTab.new(win: any, tab: any, name: string, icon: any?)
    local id = uniqueName(tab.ID .. "/" .. slugify(name), win._pageIds)
    local theme = Library._theme
    local page = win:_new("ScrollingFrame", {
        Name = "Sub_" .. id,
        Size = UDim2.new(1, 0, 1, 0),
        Position = UDim2.fromOffset(0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.TextMuted,
        ScrollBarImageTransparency = 0.4,
        ClipsDescendants = true,
        Active = true,
        Visible = false,
        ZIndex = 5,
    }, tab._subHolder)
    win:_bind(page, "ScrollBarImageColor3", "TextMuted")
    win:_corner(page, 0)

    local self = setmetatable({
        ID = id,
        Name = name,
        Icon = icon,
        _win = win,
        _tab = tab,
        _tabId = tab.ID,
        _isUserTab = tab._isUserTab,
        _elements = {},
        _decor = {},
        _cards = {},
        _page = page,
        _layout = ColumnLayout.new(win, page),
        -- Named separately from the `_defaultCard` method: a field with the
        -- method's name would resolve through the metatable before assignment.
        _implicitCard = nil,
        _pill = nil,
    }, SubTab)
    win._subsById[id] = self
    return self
end

function SubTab:CreateCard(title: string, opts: any?): any
    if self._win.Destroyed then
        return nil
    end
    opts = opts or {}
    if opts._internal == nil and not self._isUserTab then
        opts = table.clone(opts)
        opts._internal = true
    end
    local card = ModuleCard.new(self._win, self, tostring(title or "Module"), opts)
    table.insert(self._cards, card)
    self._layout:AddCard(card)
    return card
end

function SubTab:_defaultCard(): any
    if self._implicitCard == nil or self._implicitCard._destroyed then
        self._implicitCard = self:CreateCard("General", { Collapsible = true })
    end
    return self._implicitCard
end

function SubTab:_cardForElements(): any
    return self:_defaultCard()
end

function SubTab:Destroy(): ()
    if self._destroyed then
        return
    end
    self._destroyed = true
    local win = self._win
    local tab = self._tab
    for i = #self._cards, 1, -1 do
        local card = self._cards[i]
        self._cards[i] = nil
        if card and type(card.Destroy) == "function" then
            card:Destroy()
        end
    end
    if self._pill then
        self._pill:Destroy()
        self._pill = nil
    end
    if win and type(win._subsById) == "table" then
        win._subsById[self.ID] = nil
    end
    if tab then
        for i = #tab._subs, 1, -1 do
            if tab._subs[i] == self then
                table.remove(tab._subs, i)
            end
        end
        if tab._activeSub == self then
            tab._activeSub = nil
        end
        if tab._defaultSub == self then
            tab._defaultSub = nil
        end
        if tab._implicitCard ~= nil and tab._implicitCard._destroyed then
            tab._implicitCard = nil
        end
        if not tab._destroyed then
            if tab._activeSub == nil and #tab._subs > 0 then
                tab:_selectSub(tab._subs[1], true)
            end
            tab:_refreshStrip()
            if win then
                if win.ActiveTab == tab then
                    win:_updateHeader()
                    if type(win._updateTabCaption) == "function" then
                        win:_updateTabCaption()
                    end
                end
            end
        end
    end
    if self._page then
        self._page:Destroy()
        self._page = nil
    end
end

--==================================================================================
-- Tab construction — sidebar entry, sub-tab strip, page holder
--==================================================================================

-- Sidebar tabs created without an explicit icon (for example Rayfield-style
-- CreateTab("Pets")) get a readable default instead of the generic circle.
local TAB_ICON_FALLBACKS: { [string]: string } = {
    main = "home",
    home = "home",
    dashboard = "home",
    shops = "circle-dollar-sign",
    shop = "circle-dollar-sign",
    store = "circle-dollar-sign",
    pets = "cat",
    pet = "cat",
    eggs = "egg",
    egg = "egg",
    automation = "bot",
    auto = "bot",
    farm = "bot",
    loadouts = "save",
    loadout = "save",
    plants = "leaf",
    plant = "leaf",
    garden = "leaf",
    inventory = "box",
    items = "box",
    event = "gift",
    events = "gift",
    trader = "handshake",
    trade = "handshake",
    trading = "handshake",
    shaders = "sparkles",
    shader = "sparkles",
    visuals = "sparkles",
    misc = "code",
    miscellaneous = "code",
    other = "code",
    settings = "settings",
    config = "settings",
    favorites = "star",
}

local function resolveTabIcon(name: string, icon: any?): any
    if type(icon) == "string" and icon ~= "" then
        return icon
    end
    if icon ~= nil and type(icon) ~= "string" then
        return icon
    end
    local key = tostring(name or ""):lower():match("^%s*(.-)%s*$") or ""
    if TAB_ICON_FALLBACKS[key] then
        return TAB_ICON_FALLBACKS[key]
    end
    for token, mapped in pairs(TAB_ICON_FALLBACKS) do
        if #token >= 4 and key:find(token, 1, true) then
            return mapped
        end
    end
    return "circle"
end

createTab = function(win: any, name: string, icon: any, opts: any?): any
    opts = opts or {}
    local lib = Library
    local theme = lib._theme
    local isUser = opts.UserTab ~= false
    local resolvedIcon = resolveTabIcon(name, icon)

    local page = win:_new("Frame", {
        Name = "Tab_" .. slugify(name),
        Size = UDim2.fromScale(1, 1),
        Position = UDim2.fromOffset(0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 5,
    }, win._pagesHolder)

    local strip = win:_new("ScrollingFrame", {
        Name = "SubTabs",
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, SUBTAB_HEIGHT),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.X,
        ScrollingDirection = Enum.ScrollingDirection.X,
        ScrollBarThickness = 0,
        VerticalScrollBarInset = Enum.ScrollBarInset.None,
        ClipsDescendants = true,
        Visible = false,
        ZIndex = 6,
    }, page)
    -- Oasis Tab.lua sub-tab bar: Padding(0, 2, 0, 2), horizontal list gap 4.
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 2),
        PaddingRight = UDim.new(0, 2),
        PaddingTop = UDim.new(0, 0),
        PaddingBottom = UDim.new(0, 0),
    }, strip)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        Padding = UDim.new(0, 4),
    }, strip)

    local subHolder = win:_new("Frame", {
        Name = "SubHolder",
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 5,
    }, page)

    local tab: any = setmetatable({
        ID = uniqueName(slugify(name), win._ids),
        Name = name,
        Icon = resolvedIcon,
        _win = win,
        _isUserTab = isUser,
        _page = page,
        _strip = strip,
        _subHolder = subHolder,
        _subs = {},
        _activeSub = nil,
        _active = false,
        _elements = {},
        _decor = {},
        _cards = {},
        _hovered = false,
        _destroyed = false,
        _defaultSub = nil,
    }, Tab)

    -- Sidebar entry: Oasis tab row — 30px, r7, Elevated wash, icon at x12,
    -- 13px Medium label at x36.
    local btn = win:_new("TextButton", {
        Name = "Tab_" .. tab.ID,
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = win:_order(win._tabsScroll),
        ZIndex = 4,
    }, win._tabsScroll)
    win:_corner(btn, 7)
    tab._section = win._currentSection

    local iconSize = 15
    local iconObj, iconIsText = createIcon(win, btn, resolvedIcon, iconSize, {
        Position = UDim2.fromOffset(12, 7.5),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = 5,
    })
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(36, 0),
        Size = UDim2.new(1, -44, 1, 0),
        BackgroundTransparency = 1,
        Text = name,
        FontFace = FONT_MED,
        TextSize = 13,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, btn)

    tab._sidebarButton = btn
    tab._sidebarIcon = iconObj
    tab._sidebarIconIsText = iconIsText
    tab._sidebarLabel = label
    -- Tabs can be created after the window already switched to the compact rail.
    if win._compactSidebar == true then
        label.Visible = false
        btn.Size = UDim2.new(1, 0, 0, 40)
        iconObj.Position = UDim2.fromOffset(12.5, 12.5)
    end

    tab._paintSidebar = function(hovered: boolean?)
        if tab._destroyed or not btn.Parent then
            return
        end
        local t = lib._theme
        local active = win._mode == "tab" and win.ActiveTab == tab
        local hover = hovered == true or tab._hovered
        btn.BackgroundColor3 = t.Elevated
        btn.BackgroundTransparency = active and ELEVATED_TRANSPARENCY or (hover and 0.60 or 1)
        local dim = t.TextDim or t.SubText
        local muted = t.TextMuted or t.SubText
        if active then
            paintIcon(iconObj, iconIsText, t.Accent)
        else
            paintIcon(iconObj, iconIsText, hover and dim or muted)
        end
        label.TextColor3 = (active or hover) and t.Text or dim
        label.FontFace = FONT_MED
    end

    win:_listen(function()
        if not tab._destroyed then
            tab._paintSidebar(false)
        end
    end)
    win._maid:Add(btn.MouseEnter:Connect(function()
        tab._hovered = true
        tab._paintSidebar(true)
    end))
    win._maid:Add(btn.MouseLeave:Connect(function()
        tab._hovered = false
        tab._paintSidebar(false)
    end))
    win._maid:Add(btn.MouseButton1Click:Connect(function()
        if not win.Destroyed then
            win:_selectTab(tab)
        end
    end))

    table.insert(win._tabs, tab)
    win._tabById[tab.ID] = tab
    if isUser then
        table.insert(win._allTabs, tab)
        table.insert(win.Tabs, tab)
    end

    if win._firstTab == nil and isUser then
        win._firstTab = tab
    end
    if type(win._refreshSidebarFilter) == "function" then
        win:_refreshSidebarFilter()
    end
    if type(win._updateNavIndicator) == "function" then
        win:_updateNavIndicator(true)
    end

    return tab
end

function Tab:_refreshStrip()
    local count = #self._subs
    local show = count > 1
    self._strip.Visible = show
    local offset = show and SUBTAB_PAGE_OFFSET or 0
    self._subHolder.Position = UDim2.fromOffset(0, offset)
    self._subHolder.Size = UDim2.new(1, 0, 1, -offset)
    self._strip.CanvasSize = UDim2.new(0, 0, 0, 0)
end

function Tab:_updateHeader()
    local win = self._win
    if win.Destroyed then
        return
    end
    if win._mode == "tab" and win.ActiveTab == self then
        win:_updateHeader()
    end
end

function Tab:_selectSub(sub: any, silent: boolean?)
    if sub == nil or sub._page == nil then
        return
    end
    if self._activeSub == sub and sub._page.Visible then
        return
    end
    local prev = self._activeSub
    self._activeSub = sub
    if prev and prev ~= sub then
        prev._page.Visible = false
        if prev._paintPill then
            prev._paintPill(not silent)
        end
    end
    sub._page.Visible = true
    if sub._paintPill then
        sub._paintPill(not silent)
    end
    if self == self._win.ActiveTab or silent == nil then
        -- Tracked via the shared tween manager so rapid pill clicks replace the
        -- in-flight page tween instead of stacking on Position (Stage 5C, R7).
        Library:_cancelTween(sub._page, "subSelect")
        sub._page.Position = UDim2.fromOffset(0, 10)
        Library:_tween(sub._page, "subSelect", TweenInfo.new(MOTION.PageFade, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
            Position = UDim2.fromOffset(0, 0),
        })
        sub._layout:Relayout(false)
    end
    self:_updateHeader()
    if not silent then
        self._win:_notifyChanged()
    end
end

function Tab:_ensureSub(): any
    if #self._subs == 0 then
        local sub = SubTab.new(self._win, self, "General", "circle")
        table.insert(self._subs, sub)
        self:_refreshStrip()
        self._activeSub = sub
        sub._page.Visible = true
        self._defaultSub = sub
        return sub
    end
    return self._activeSub or self._subs[1]
end

-- Names the tab-level card grid (the implicit "General" sub-tab created the
-- first time Tab:CreateCard / Tab:Create<Element> is called).
function Tab:SetDefaultSubTabTitle(title: string): any
    if self._win.Destroyed then
        return self
    end
    local sub = self:_ensureSub()
    local clean = tostring(title or ""):match("^%s*(.-)%s*$") or ""
    if clean == "" then
        clean = "General"
    end
    sub.Name = clean
    if sub._pillLabel then
        sub._pillLabel.Text = clean
    end
    self:_updateHeader()
    if self == self._win.ActiveTab then
        self._win:_updateHeader()
    end
    return self
end

function Tab:_makePill(sub: any)
    if sub._pill ~= nil or sub._destroyed then
        return
    end
    local strip = self._strip
    local win = self._win
    local theme = Library._theme
    -- Oasis sub-tab chip: 26px tall, r6, auto width, 11px side padding
    -- (9px on the icon side), 6 gap.
    local hasIcon = sub.Icon ~= nil and sub.Icon ~= ""
    local pill = win:_new("TextButton", {
        Name = "Pill_" .. sub.ID,
        Size = UDim2.new(0, 0, 0, 26),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = table.find(self._subs, sub) or #self._subs,
        ZIndex = 7,
    }, strip)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, hasIcon and 9 or 11),
        PaddingRight = UDim.new(0, 11),
    }, pill)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 6),
    }, pill)
    win:_corner(pill, R_CHIP)
    local pillStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, pill)

    local iconObj: Instance? = nil
    local iconIsText = false
    if hasIcon then
        local o, isText = createIcon(win, pill, sub.Icon, 13, {
            AnchorPoint = Vector2.new(0, 0),
            LayoutOrder = 1,
            ZIndex = 8,
        })
        iconObj, iconIsText = o, isText
    end
    local label = win:_new("TextLabel", {
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = sub.Name,
        FontFace = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        LayoutOrder = 2,
        ZIndex = 8,
    }, pill)

    sub._pill = pill
    sub._pillLabel = label
    sub._pillIcon = iconObj
    sub._pillIconIsText = iconIsText
    sub._pillStroke = pillStroke
    sub._pillHovered = false
    sub._pillTween = nil
    sub._pillStrokeTween = nil

    sub._paintPill = function(animate: boolean?)
        if self._destroyed or sub._destroyed or not pill.Parent then
            return
        end
        local t = Library._theme
        local active = self._activeSub == sub
        local hover = sub._pillHovered == true
        local dim = t.TextDim or t.SubText
        local muted = t.TextMuted or t.SubText
        local bg = t.Elevated
        local bgTrans = if active then ELEVATED_TRANSPARENCY else (if hover then 0.60 else 1)
        local strokeColor = if active then t.Accent else t.Stroke
        local strokeTrans = if active then 0.55 else 1
        -- Oasis Tab.lua chip label: Text when selected, TextDim on hover, TextMuted otherwise.
        local labelColor = if active then t.Text elseif hover then dim else muted
        -- Oasis chip icon: Accent when selected, TextMuted otherwise (no hover swap).
        local iconColor = if active then t.Accent else muted

        label.TextColor3 = labelColor
        if iconObj then
            paintIcon(iconObj, iconIsText, iconColor)
        end
        if sub._pillTween then
            pcall(function()
                sub._pillTween:Cancel()
            end)
            sub._pillTween = nil
        end
        if sub._pillStrokeTween then
            pcall(function()
                sub._pillStrokeTween:Cancel()
            end)
            sub._pillStrokeTween = nil
        end
        if animate == true then
            local info = TweenInfo.new(MOTION.SubTab, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            local tw = TweenService:Create(pill, info, {
                BackgroundColor3 = bg,
                BackgroundTransparency = bgTrans,
            })
            tw:Play()
            sub._pillTween = tw
            local st = TweenService:Create(pillStroke, info, {
                Color = strokeColor,
                Transparency = strokeTrans,
            })
            st:Play()
            sub._pillStrokeTween = st
        else
            pill.BackgroundColor3 = bg
            pill.BackgroundTransparency = bgTrans
            pillStroke.Color = strokeColor
            pillStroke.Transparency = strokeTrans
        end
    end
    sub._paintPill(false)

    win:_listen(function()
        if not self._destroyed then
            sub._paintPill(false)
        end
    end)
    win._maid:Add(pill.MouseEnter:Connect(function()
        sub._pillHovered = true
        sub._paintPill(true)
    end))
    win._maid:Add(pill.MouseLeave:Connect(function()
        sub._pillHovered = false
        sub._paintPill(true)
    end))
    win._maid:Add(pill.MouseButton1Down:Connect(function(x: number)
        if win.Destroyed then
            return
        end
        win._pillDrag = {
            tab = self,
            x = x,
            canvas = strip.CanvasPosition.X,
            moved = false,
        }
    end))
    win._maid:Add(pill.MouseButton1Click:Connect(function()
        if win.Destroyed then
            return
        end
        local movedAt = self._pillDragMoved
        if movedAt and (os.clock() - movedAt) < 0.3 then
            return
        end
        self:_selectSub(sub)
    end))
    if type(win._ensurePillDrag) == "function" then
        win:_ensurePillDrag()
    end
end


function Tab:CreateSubTab(name: string, icon: any?): any
    if self._win.Destroyed then
        return nil
    end
    local hadNone = #self._subs == 0
    local sub = SubTab.new(self._win, self, tostring(name or "Sub Tab"), icon)
    table.insert(self._subs, sub)
    self:_makePill(sub)
    -- A tab-level grid created before the first explicit sub-tab already owns
    -- _subs[1]; give it a pill too so it stays reachable under the strip.
    for _, existing in ipairs(self._subs) do
        if existing._pill == nil then
            self:_makePill(existing)
        end
    end
    self:_refreshStrip()
    if hadNone or self._activeSub == nil then
        self:_selectSub(sub, true)
    else
        -- Keep the current page on screen; the new pill is ready but its grid
        -- stays hidden until clicked.
        sub._page.Visible = false
        if sub._paintPill then
            sub._paintPill()
        end
    end
    self:_updateHeader()
    self._win:_notifyChanged()
    return sub
end

-- Public sub-tab selection (Stage V4): accepts a SubTab handle, its display
-- name, or a 1-based index. Returns the Tab for chaining; unknown targets are
-- ignored so stale handles cannot switch a destroyed page.
function Tab:SelectSubTab(target: any, silent: boolean?): any
    if self._destroyed or self._win.Destroyed then
        return self
    end
    local found: any = nil
    if type(target) == "table" then
        for _, sub in ipairs(self._subs) do
            if sub == target then
                found = sub
                break
            end
        end
    elseif type(target) == "number" then
        found = self._subs[target]
    elseif type(target) == "string" then
        local wanted = target:lower()
        for _, sub in ipairs(self._subs) do
            if tostring(sub.Name or ""):lower() == wanted then
                found = sub
                break
            end
        end
    end
    if found == nil or found._destroyed then
        return self
    end
    self:_selectSub(found, silent == true)
    return self
end

function Tab:CreateCard(title: string, opts: any?): any
    local sub = self:_ensureSub()
    return sub:CreateCard(title, opts)
end

function Tab:_defaultCard(): any
    local sub = self:_ensureSub()
    return sub:_defaultCard()
end

function Tab:_cardForElements(): any
    return self:_defaultCard()
end

local function removeTableRef(list: any, item: any)
    if type(list) ~= "table" then
        return
    end
    for i = #list, 1, -1 do
        if list[i] == item then
            table.remove(list, i)
        end
    end
end

function Tab:Destroy(): ()
    if self._destroyed then
        return
    end
    self._destroyed = true
    local win = self._win
    local subs = self._subs
    self._subs = {}
    for i = #subs, 1, -1 do
        local sub = subs[i]
        if sub then
            sub:Destroy()
        end
    end
    if self._sidebarButton then
        self._sidebarButton:Destroy()
        self._sidebarButton = nil
    end
    if self._page then
        self._page:Destroy()
        self._page = nil
    end
    if win then
        removeTableRef(win._tabs, self)
        removeTableRef(win._allTabs, self)
        removeTableRef(win.Tabs, self)
        if type(win._tabById) == "table" then
            win._tabById[self.ID] = nil
        end
        if win._firstTab == self then
            win._firstTab = nil
            for _, candidate in ipairs(win._tabs) do
                if candidate._isUserTab and not candidate._destroyed then
                    win._firstTab = candidate
                    break
                end
            end
        end
        if win._settingsTab == self then
            win._settingsTab = nil
        end
        if not win.Destroyed then
            if win.ActiveTab == self then
                local replacement = nil
                for _, candidate in ipairs(win._tabs) do
                    if not candidate._destroyed and candidate._isUserTab then
                        replacement = candidate
                        break
                    end
                end
                if replacement == nil then
                    for _, candidate in ipairs(win._tabs) do
                        if not candidate._destroyed then
                            replacement = candidate
                            break
                        end
                    end
                end
                win.ActiveTab = nil
                if replacement ~= nil and type(win._showTab) == "function" then
                    win:_showTab(replacement)
                else
                    if type(win._updateHeader) == "function" then
                        win:_updateHeader()
                    end
                    if type(win._updateTabCaption) == "function" then
                        win:_updateTabCaption()
                    end
                end
            end
            if type(win._refreshSidebarFilter) == "function" then
                win:_refreshSidebarFilter()
            end
            if type(win._applySidebarFilter) == "function" then
                win:_applySidebarFilter(win._tabsFilter or "")
            end
            if type(win._updateNavIndicator) == "function" then
                win:_updateNavIndicator(true)
            end
            if type(win._invalidateSearchIndex) == "function" then
                win:_invalidateSearchIndex()
            end
            if not win._loadingConfig and type(win._notifyChanged) == "function" then
                win:_notifyChanged()
            end
        end
    end
end

--==================================================================================
-- FloatingPanel — draggable HUD panel holding a detached ModuleCard
--==================================================================================

-- Panels clamp against the same viewport the window uses, so a stubbed or
-- overridden win:_viewportSize() moves panels with the rest of the layout.
local function panelViewport(win: any): Vector2
    if win and type(win._viewportSize) == "function" then
        local ok, result = pcall(win._viewportSize, win)
        if ok and typeof(result) == "Vector2" and result.X > 0 and result.Y > 0 then
            return result
        end
    end
    local cam = workspace.CurrentCamera
    if cam and cam.ViewportSize.X > 0 and cam.ViewportSize.Y > 0 then
        return cam.ViewportSize
    end
    return Vector2.new(1280, 720)
end

-- Oasis Panel: default 260x320, min resize 180x120, collapse settles at the
-- 34px header strip. Width comes from FLOAT_WIDTH in the shared constants.
local FLOAT_DEFAULT_HEIGHT = 320
local FLOAT_MIN_HEIGHT = 120
local FLOAT_MAX_MARGIN = 10
local EASE_FLOAT = TweenInfo.new(MOTION.Float, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

function FloatingPanel.new(win: any, card: any, storedPos: any?)
    local theme = Library._theme
    win._floatZ = (win._floatZ or 200) + 1
    local z = win._floatZ

    local viewport = panelViewport(win)
    local initW = FLOAT_WIDTH
    local storedW = type(storedPos) == "table" and tonumber(storedPos.W) or nil
    if not storedW and type(win._floatingPos[card.ID]) == "table" then
        storedW = tonumber(win._floatingPos[card.ID].W)
    end
    if storedW then
        initW = math.clamp(storedW, FLOAT_MIN_WIDTH, FLOAT_MAX_WIDTH)
    end
    initW = math.clamp(initW, math.min(FLOAT_MIN_WIDTH, math.max(120, viewport.X - FLOAT_EDGE * 2)), FLOAT_MAX_WIDTH)

    -- Panel-scoped maid: theme bindings on a floating panel die with the panel,
    -- not with the window, so pop-out/dock cycles leave no tasks in win._maid.
    local panelMaid = Maid.new()
    local panel = win:_new("Frame", {
        Name = "Float_" .. card.ID,
        Size = UDim2.fromOffset(initW, FLOAT_DEFAULT_HEIGHT),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = math.min(theme.WindowTransparency or 0, 0.15),
        BorderSizePixel = 0,
        Active = true,
        ZIndex = z,
        Visible = true,
    }, win._floatLayer)
    win:_corner(panel, R_PANEL)
    Library:_bindTheme(panel, "BackgroundColor3", "Background", panelMaid)
    Library:_listenTheme(panelMaid, function(t)
        panel.BackgroundTransparency = math.min(t.WindowTransparency or 0, 0.15)
    end)
    local stroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency or 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, panel)
    Library:_bindTheme(stroke, "Color", "Stroke", panelMaid)
    Library:_bindTheme(stroke, "Transparency", "StrokeTransparency", panelMaid)

    local header = win:_new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, FLOAT_HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Active = true,
        BorderSizePixel = 0,
        ZIndex = z + 1,
    }, panel)

    local headerIcon, headerIconIsText = createIcon(win, header, card._icon or "package", 15, {
        Position = UDim2.fromOffset(12, (FLOAT_HEADER_HEIGHT - 15) / 2),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = z + 2,
    })
    paintIcon(headerIcon, headerIconIsText, theme.Accent)

    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(34, 0),
        Size = UDim2.new(1, -118, 0, FLOAT_HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Text = card.Title,
        FontFace = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = z + 2,
    }, header)
    Library:_bindTheme(titleLabel, "TextColor3", "Text", panelMaid)

    -- Header actions: 22x22 r5 buttons, 12px icons, gap 2, anchored 8px from right.
    local actions = win:_new("Frame", {
        Name = "Actions",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0, FLOAT_HEADER_HEIGHT / 2),
        Size = UDim2.fromOffset(0, 22),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = z + 2,
    }, header)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Padding = UDim.new(0, 2),
    }, actions)

    local self: any
    local maxObjRef: any = nil
    local function makeActionButton(iconKey: string, order: number, onClick: any): (TextButton, Instance, boolean)
        local btn = win:_new("TextButton", {
            Size = UDim2.fromOffset(22, 22),
            LayoutOrder = order,
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = z + 3,
        }, actions)
        win:_corner(btn, 5)
        local obj, isText = createIcon(win, btn, iconKey, 12, {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            ZIndex = z + 4,
        })
        paintIcon(obj, isText, theme.TextDim or theme.SubText)
        btn.MouseEnter:Connect(function()
            btn.BackgroundTransparency = 0.30
            paintIcon(obj, isText, themeColor("Text"))
        end)
        btn.MouseLeave:Connect(function()
            btn.BackgroundTransparency = 1
            if obj == maxObjRef and self and self._maximized then
                paintIcon(obj, isText, themeColor("Accent"))
            else
                paintIcon(obj, isText, Library._theme.TextDim or Library._theme.SubText)
            end
        end)
        btn.MouseButton1Click:Connect(function()
            if not panel.Parent then
                return
            end
            onClick()
        end)
        return btn, obj, isText
    end

    local collapseBtn: TextButton? = nil
    local collapseObj: Instance? = nil
    local collapseIsText = false
    if card._collapsible ~= false then
        collapseBtn, collapseObj, collapseIsText = makeActionButton("chevron-up", 1, function()
            card:SetCollapsed(not card._collapsed)
        end)
    end
    local maxBtn, maxObj, maxIsText = makeActionButton("maximize", 2, function()
        self:ToggleMaximized()
    end)
    maxObjRef = maxObj
    local dockBtn, dockIcon, dockIsText = makeActionButton("home", 3, function()
        win._floatingPos[card.ID] = { X = panel.Position.X.Offset, Y = panel.Position.Y.Offset, W = self._width }
        card:SetFloating(false)
    end)

    -- Fading hairline divider at y34, inset 10px each side.
    local hairline = win:_new("Frame", {
        Position = UDim2.fromOffset(10, FLOAT_HEADER_HEIGHT),
        Size = UDim2.new(1, -20, 0, 1),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = z + 2,
    }, panel)
    Library:_bindTheme(hairline, "BackgroundColor3", "Divider", panelMaid)
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.65),
            NumberSequenceKeypoint.new(0.5, 0),
            NumberSequenceKeypoint.new(1, 0.65),
        }),
    }, hairline)

    -- Resize grip: 14x14, six 2px dots in the bottom-right corner.
    local grip = win:_new("TextButton", {
        Name = "ResizeGrip",
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -2, 1, -2),
        Size = UDim2.fromOffset(FLOAT_GRIP, FLOAT_GRIP),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = z + 3,
    }, panel)
    local dotOffsets = {
        Vector2.new(10, 2),
        Vector2.new(6, 6), Vector2.new(10, 6),
        Vector2.new(2, 10), Vector2.new(6, 10), Vector2.new(10, 10),
    }
    local gripDots: { Frame } = {}
    for _, off in ipairs(dotOffsets) do
        local dot = win:_new("Frame", {
            Position = UDim2.fromOffset(off.X, off.Y),
            Size = UDim2.fromOffset(2, 2),
            BackgroundColor3 = theme.TextMuted or theme.SubText,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            ZIndex = z + 4,
        }, grip)
        Library:_bindTheme(dot, "BackgroundColor3", "TextMuted", panelMaid)
        gripDots[#gripDots + 1] = dot
    end

    -- Body: starts at y35, padding 10 top / 12 right / 12 bottom / 12 left, gap 9.
    local body = win:_new("ScrollingFrame", {
        Name = "Body",
        Position = UDim2.fromOffset(0, FLOAT_HEADER_HEIGHT + 1),
        Size = UDim2.new(1, 0, 0, 0),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.Accent,
        ScrollBarImageTransparency = 0.35,
        VerticalScrollBarInset = Enum.ScrollBarInset.None,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = z + 1,
    }, panel)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, FLOAT_PAD),
        PaddingRight = UDim.new(0, 12),
        PaddingBottom = UDim.new(0, 12),
        PaddingLeft = UDim.new(0, 12),
    }, body)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, CARD_OPTIONS_GAP),
    }, body)

    self = setmetatable({
        _win = win,
        _card = card,
        _panel = panel,
        _header = header,
        _titleLabel = titleLabel,
        _icon = headerIcon,
        _iconIsText = headerIconIsText,
        _actions = actions,
        _dockBtn = dockBtn,
        _maxBtn = maxBtn,
        _maxObj = maxObj,
        _maxIsText = maxIsText,
        _maximized = false,
        _restore = nil,
        _fixedHeight = nil,
        _collapseBtn = collapseBtn,
        _collapseObj = collapseObj,
        _collapseIsText = collapseIsText,
        _body = body,
        _stroke = stroke,
        _hairline = hairline,
        _grip = grip,
        _gripDots = gripDots,
        _z = z,
        _width = initW,
        _height = nil,
        _posTween = nil,
        _sizeTween = nil,
        _destroyed = false,
        _maid = panelMaid,
    }, FloatingPanel)

    function self._paintCollapseBtn()
        if not collapseObj then
            return
        end
        local collapsed = card._collapsed == true
        if collapseIsText then
            collapseObj.Text = collapsed and "+" or "−"
        else
            local asset = Library:_asset(collapsed and "chevron-down" or "chevron-up")
            if asset then
                collapseObj.Image = asset
            end
        end
    end
    self._paintCollapseBtn()

    function self._paintMaxBtn()
        if not maxObj then
            return
        end
        local on = self._maximized == true
        if maxIsText then
            maxObj.Text = on and "-" or "+"
        else
            local asset = Library:_asset(on and "restore" or "maximize")
            if asset then
                maxObj.Image = asset
            end
        end
        paintIcon(maxObj, maxIsText, on and themeColor("Accent") or (Library._theme.TextDim or Library._theme.SubText))
    end
    self._paintMaxBtn()

    Library:_listenTheme(panelMaid, function(t)
        paintIcon(headerIcon, headerIconIsText, t.Accent)
        if collapseObj then
            paintIcon(collapseObj, collapseIsText, t.TextDim or t.SubText)
        end
        if maxObj then
            paintIcon(maxObj, maxIsText, self._maximized and t.Accent or (t.TextDim or t.SubText))
        end
    end)

    -- Position: stored config wins, else a cascaded spot near the top-right.
    local px, py
    if type(storedPos) == "table" and tonumber(storedPos.X) and tonumber(storedPos.Y) then
        px, py = tonumber(storedPos.X), tonumber(storedPos.Y)
    elseif type(win._floatingPos[card.ID]) == "table" then
        px, py = win._floatingPos[card.ID].X, win._floatingPos[card.ID].Y
    else
        local count = 0
        for _ in pairs(win._panels) do
            count += 1
        end
        px = math.max(FLOAT_EDGE, viewport.X - initW - 24 - (count % 5) * 18)
        py = 64 + (count % 6) * 22
    end
    px = math.clamp(px, 0, math.max(0, viewport.X - initW))
    py = math.clamp(py, 0, math.max(0, viewport.Y - 60))
    panel.Position = UDim2.fromOffset(px, py)

    win._floatingPos[card.ID] = { X = px, Y = py, W = initW }
    win._panels[card.ID] = self

    -- Pop-in scale animation.
    local scale = win:_new("UIScale", { Scale = 0.92 }, panel)
    Library:_tween(scale, "pop", TweenInfo.new(MOTION.Float, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1 })

    -- Any press raises the panel in the float layer stack.
    self._maid:Add(panel.InputBegan:Connect(function(input)
        if self._destroyed then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            self:Focus()
        end
    end))

    -- Drag by header; resize by grip. Both ride the window pointer controller
    -- (Stage 5A) and only hold a slot while the pointer is down.
    local dragging = false
    local dragStartPos = Vector2.new(0, 0)
    local dragStartPanel = Vector2.new(0, 0)
    local resizing = false
    local resizeStartPos = Vector2.new(0, 0)
    local resizeStartW = initW
    local resizeStartH = FLOAT_DEFAULT_HEIGHT

    local function refreshViewport()
        viewport = panelViewport(win)
    end

    local function onPanelPointer(input: InputObject)
        if self._destroyed then
            win._pointer:End(self)
            win._pointer:End(grip)
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        if dragging then
            local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStartPos
            local nx = math.clamp(dragStartPanel.X + delta.X, 0, math.max(0, viewport.X - self._width))
            local ny = math.clamp(dragStartPanel.Y + delta.Y, 0, math.max(0, viewport.Y - FLOAT_HEADER_HEIGHT))
            panel.Position = UDim2.fromOffset(nx, ny)
        elseif resizing then
            local startX = panel.Position.X.Offset
            local startY = panel.Position.Y.Offset
            local maxW = math.max(120, math.min(FLOAT_MAX_WIDTH, viewport.X - FLOAT_EDGE - startX))
            local minW = math.min(FLOAT_MIN_WIDTH, maxW)
            local dx = input.Position.X - resizeStartPos.X
            local dy = input.Position.Y - resizeStartPos.Y
            local nw = math.clamp(resizeStartW + dx, minW, maxW)
            local maxH = math.max(FLOAT_MIN_HEIGHT, viewport.Y - startY)
            local nh = math.clamp(resizeStartH + dy, FLOAT_MIN_HEIGHT, maxH)
            if math.abs(nw - self._width) > 0.25 or math.abs(nh - (self._height or 0)) > 0.25 then
                self._width = nw
                self._height = nh
                self._fixedHeight = nh
                self:_syncSize(false)
            end
        end
    end

    local function onPanelPointerEnded(input: InputObject)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        if self._destroyed then
            win._pointer:End(self)
            win._pointer:End(grip)
            return
        end
        if dragging then
            dragging = false
            local cx = panel.Position.X.Offset
            local cy = panel.Position.Y.Offset
            local tx, ty = self:_snapTarget(cx, cy)
            if tx ~= cx or ty ~= cy then
                if self._posTween then
                    pcall(function() self._posTween:Cancel() end)
                end
                self._posTween = TweenService:Create(panel, EASE_SNAP, { Position = UDim2.fromOffset(tx, ty) })
                self._posTween:Play()
            end
            win._floatingPos[card.ID] = { X = tx, Y = ty, W = self._width }
            win:_notifyChanged()
            win._pointer:End(self)
        end
        if resizing then
            resizing = false
            win._floatingPos[card.ID] = { X = panel.Position.X.Offset, Y = panel.Position.Y.Offset, W = self._width }
            win:_notifyChanged()
            win._pointer:End(grip)
        end
    end

    self._maid:Add(header.InputBegan:Connect(function(input)
        if self._destroyed or self._maximized then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if self._posTween then
                pcall(function() self._posTween:Cancel() end)
                self._posTween = nil
            end
            dragging = true
            self:Focus()
            dragStartPos = Vector2.new(input.Position.X, input.Position.Y)
            dragStartPanel = Vector2.new(panel.Position.X.Offset, panel.Position.Y.Offset)
            refreshViewport()
            win._pointer:Begin(self, { Changed = onPanelPointer, Ended = onPanelPointerEnded, Origin = header })
        end
    end))

    self._maid:Add(grip.InputBegan:Connect(function(input)
        if self._destroyed or self._maximized then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            resizing = true
            self:Focus()
            resizeStartPos = Vector2.new(input.Position.X, input.Position.Y)
            resizeStartW = self._width
            resizeStartH = panel.AbsoluteSize.Y
            if resizeStartH <= 0 then
                resizeStartH = FLOAT_DEFAULT_HEIGHT
            end
            refreshViewport()
            win._pointer:Begin(grip, { Changed = onPanelPointer, Ended = onPanelPointerEnded, Origin = grip })
        end
    end))

    -- Clamp every open panel when the viewport changes (resolution / mobile rotate).
    if not win._floatViewportBound then
        win._floatViewportBound = true
        local cam = workspace.CurrentCamera
        if cam then
            win._maid:Add(cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
                if win.Destroyed then
                    return
                end
                for _, p in pairs(win._panels) do
                    if not p._destroyed then
                        p:ClampToViewport(true)
                    end
                end
            end))
        end
    end

    return self
end


function FloatingPanel:_setZ(z: number): ()
    self._z = z
    if not self._panel then
        return
    end
    self._panel.ZIndex = z
    self._header.ZIndex = z + 1
    if self._hairline then
        self._hairline.ZIndex = z + 2
    end
    if self._icon then
        self._icon.ZIndex = z + 2
    end
    self._titleLabel.ZIndex = z + 2
    if self._actions then
        self._actions.ZIndex = z + 2
    end
    if self._collapseBtn then
        self._collapseBtn.ZIndex = z + 3
    end
    if self._collapseObj then
        self._collapseObj.ZIndex = z + 4
    end
    self._dockBtn.ZIndex = z + 3
    if self._maxBtn then
        self._maxBtn.ZIndex = z + 3
        for _, child in ipairs(self._maxBtn:GetChildren()) do
            if child:IsA("GuiObject") then
                child.ZIndex = z + 4
            end
        end
    end
    self._body.ZIndex = z + 1
    for _, child in ipairs(self._dockBtn:GetChildren()) do
        if child:IsA("GuiObject") then
            child.ZIndex = z + 4
        end
    end
    if self._grip then
        self._grip.ZIndex = z + 3
        for _, child in ipairs(self._grip:GetChildren()) do
            if child:IsA("GuiObject") then
                child.ZIndex = z + 4
            end
        end
    end
end

function FloatingPanel:Focus(): ()
    if self._destroyed then
        return
    end
    local win = self._win
    win._floatZ = (win._floatZ or 200) + 1
    if win._floatZ > 4000 then
        -- Renumber the stack so a long session never runs ZIndex off the rails.
        local list = {}
        for _, p in pairs(win._panels) do
            if not p._destroyed then
                list[#list + 1] = p
            end
        end
        table.sort(list, function(a, b)
            return a._z < b._z
        end)
        local base = 200
        for _, p in ipairs(list) do
            base += 1
            p:_setZ(base)
        end
        win._floatZ = base + 1
    end
    self:_setZ(win._floatZ)
end

function FloatingPanel:_snapTarget(x: number, y: number): (number, number)
    local vp = panelViewport(self._win)
    local w = self._width
    local h = (self._panel and self._panel.AbsoluteSize.Y) or 0
    if h <= 0 then
        h = FLOAT_DEFAULT_HEIGHT
    end
    local bestX, bestY = x, y
    local bestDX, bestDY = FLOAT_SNAP_DIST + 1, FLOAT_SNAP_DIST + 1

    local function considerX(candidate: number)
        local d = math.abs(candidate - x)
        if d <= FLOAT_SNAP_DIST and d < bestDX then
            bestDX = d
            bestX = candidate
        end
    end
    local function considerY(candidate: number)
        local d = math.abs(candidate - y)
        if d <= FLOAT_SNAP_DIST and d < bestDY then
            bestDY = d
            bestY = candidate
        end
    end

    -- Screen edges + margins.
    considerX(FLOAT_EDGE)
    considerX(vp.X - w - FLOAT_EDGE)
    considerX(vp.X - w)
    considerY(FLOAT_EDGE)
    considerY(vp.Y - h - FLOAT_EDGE)

    -- Sibling panels: align edges, or park flush beside a neighbour.
    for _, other in pairs(self._win._panels) do
        if other ~= self and not other._destroyed and other._panel then
            local ox = other._panel.Position.X.Offset
            local oy = other._panel.Position.Y.Offset
            local ow = other._width or FLOAT_WIDTH
            local oh = other._panel.AbsoluteSize.Y
            considerX(ox)
            considerX(ox + ow - w)
            considerX(ox + ow + FLOAT_EDGE)
            considerX(ox - w - FLOAT_EDGE)
            considerY(oy)
            considerY(oy + oh - h)
            considerY(oy + oh + FLOAT_EDGE)
            considerY(oy - h - FLOAT_EDGE)
        end
    end

    bestX = math.clamp(bestX, 0, math.max(0, vp.X - w))
    bestY = math.clamp(bestY, 0, math.max(0, vp.Y - math.min(h, vp.Y)))
    return bestX, bestY
end

function FloatingPanel:_storePos(): ()
    if self._destroyed or not self._panel or self._maximized then
        return
    end
    self._win._floatingPos[self._card.ID] = {
        X = self._panel.Position.X.Offset,
        Y = self._panel.Position.Y.Offset,
        W = self._width,
    }
end

function FloatingPanel:_syncSize(animate: boolean): number
    if self._destroyed or not self._panel then
        return 0
    end
    local card = self._card
    local bodyH = card._collapsed and 0 or math.max(card._bodyHeight, (card._body and card._body.AbsoluteSize.Y) or 0)
    card.frame.Size = UDim2.new(1, 0, 0, bodyH)
    local panel = self._panel
    local viewport = panelViewport(self._win)
    local maximized = self._maximized == true
    local targetH
    if card._collapsed then
        targetH = FLOAT_HEADER_HEIGHT
    elseif maximized then
        local m = FLOAT_MAX_MARGIN
        self._width = math.max(120, viewport.X - m * 2)
        targetH = math.max(FLOAT_MIN_HEIGHT, viewport.Y - m * 2)
    else
        local contentH = FLOAT_HEADER_HEIGHT + 1 + FLOAT_PAD + bodyH + 12
        if self._fixedHeight then
            targetH = math.max(FLOAT_MIN_HEIGHT, self._fixedHeight)
        else
            local floorH = math.max(FLOAT_MIN_HEIGHT, self._height or FLOAT_DEFAULT_HEIGHT)
            targetH = math.max(contentH, floorH)
        end
    end
    local w = math.min(self._width, math.max(120, viewport.X))
    local target = UDim2.fromOffset(w, targetH)
    if maximized then
        local m = FLOAT_MAX_MARGIN
        panel.Position = UDim2.fromOffset(math.min(m, math.max(0, (viewport.X - w) / 2)), m)
    else
        local x = panel.Position.X.Offset
        local y = panel.Position.Y.Offset
        local maxX = math.max(0, viewport.X - w)
        if x > maxX then
            x = maxX
        end
        local maxY = math.max(0, viewport.Y - math.min(targetH, viewport.Y))
        if y > maxY then
            y = maxY
        end
        if x ~= panel.Position.X.Offset or y ~= panel.Position.Y.Offset then
            panel.Position = UDim2.fromOffset(x, y)
            self:_storePos()
        end
    end
    if self._body then
        local bodyHeight = math.max(0, targetH - FLOAT_HEADER_HEIGHT - 1)
        self._body.Size = UDim2.new(1, 0, 0, bodyHeight)
    end
    if self._grip then
        self._grip.Visible = not maximized
    end
    if animate then
        if self._sizeTween then
            pcall(function() self._sizeTween:Cancel() end)
        end
        self._sizeTween = TweenService:Create(panel, EASE_FLOAT, { Size = target })
        self._sizeTween:Play()
    else
        if self._sizeTween then
            pcall(function() self._sizeTween:Cancel() end)
            self._sizeTween = nil
        end
        panel.Size = target
    end
    return targetH
end

function FloatingPanel:GetWidth(): number
    return self._width
end

function FloatingPanel:SetWidth(width: number, animate: boolean?): number
    if self._destroyed or not self._panel then
        return 0
    end
    if self._maximized then
        return self._width
    end
    local viewport = panelViewport(self._win)
    local maxW = math.max(120, math.min(FLOAT_MAX_WIDTH, viewport.X - FLOAT_EDGE * 2))
    local minW = math.min(FLOAT_MIN_WIDTH, maxW)
    local w = math.clamp(tonumber(width) or self._width, minW, maxW)
    self._width = w
    local panel = self._panel
    local x = panel.Position.X.Offset
    local maxX = math.max(0, viewport.X - w)
    if x > maxX then
        panel.Position = UDim2.fromOffset(maxX, panel.Position.Y.Offset)
    end
    self:_syncSize(animate == true)
    self:_storePos()
    return w
end

function FloatingPanel:SetSize(width: number?, height: number?, animate: boolean?): Vector2
    if self._destroyed or not self._panel then
        return Vector2.zero
    end
    if self._maximized then
        self:SetMaximized(false, false)
    end
    local viewport = panelViewport(self._win)
    local maxW = math.max(120, math.min(FLOAT_MAX_WIDTH, viewport.X - FLOAT_EDGE * 2))
    local minW = math.min(FLOAT_MIN_WIDTH, maxW)
    local w = math.clamp(tonumber(width) or self._width, minW, maxW)
    self._width = w
    if height ~= nil then
        local maxH = math.max(FLOAT_MIN_HEIGHT, viewport.Y)
        self._fixedHeight = math.clamp(tonumber(height) or FLOAT_DEFAULT_HEIGHT, FLOAT_MIN_HEIGHT, maxH)
        self._height = self._fixedHeight
    else
        self._fixedHeight = nil
    end
    local panel = self._panel
    local x = math.clamp(panel.Position.X.Offset, 0, math.max(0, viewport.X - w))
    panel.Position = UDim2.fromOffset(x, panel.Position.Y.Offset)
    self:_syncSize(animate == true)
    self:_storePos()
    return Vector2.new(self._width, panel.AbsoluteSize.Y)
end

function FloatingPanel:IsMaximized(): boolean
    return self._maximized == true
end

function FloatingPanel:SetMaximized(state: boolean, animate: boolean?): ()
    if self._destroyed or not self._panel then
        return
    end
    state = state == true
    if self._maximized == state then
        return
    end
    local win = self._win
    local panel = self._panel
    if state then
        if self._card and self._card._collapsed then
            self._card:SetCollapsed(false)
        end
        self._restore = {
            X = panel.Position.X.Offset,
            Y = panel.Position.Y.Offset,
            W = self._width,
            H = panel.AbsoluteSize.Y > 0 and panel.AbsoluteSize.Y or (self._height or FLOAT_DEFAULT_HEIGHT),
            Fixed = self._fixedHeight,
        }
        self._maximized = true
        if self._posTween then
            pcall(function() self._posTween:Cancel() end)
            self._posTween = nil
        end
        self._paintMaxBtn()
        self:_syncSize(animate == true)
    else
        local r = self._restore or {
            X = panel.Position.X.Offset,
            Y = panel.Position.Y.Offset,
            W = FLOAT_WIDTH,
            H = FLOAT_DEFAULT_HEIGHT,
            Fixed = nil,
        }
        self._maximized = false
        self._restore = nil
        local viewport = panelViewport(win)
        local maxW = math.max(120, viewport.X)
        self._width = math.clamp(tonumber(r.W) or FLOAT_WIDTH, math.min(FLOAT_MIN_WIDTH, maxW), math.max(FLOAT_MIN_WIDTH, math.min(FLOAT_MAX_WIDTH, maxW)))
        self._height = tonumber(r.H) or FLOAT_DEFAULT_HEIGHT
        self._fixedHeight = r.Fixed
        local x = math.clamp(tonumber(r.X) or 0, 0, math.max(0, viewport.X - self._width))
        local y = math.clamp(tonumber(r.Y) or 0, 0, math.max(0, viewport.Y - 40))
        if self._posTween then
            pcall(function() self._posTween:Cancel() end)
            self._posTween = nil
        end
        panel.Position = UDim2.fromOffset(x, y)
        win._floatingPos[self._card.ID] = { X = x, Y = y, W = self._width }
        self._paintMaxBtn()
        self:_syncSize(animate == true)
    end
    win:_notifyChanged()
end

function FloatingPanel:ToggleMaximized(): ()
    self:SetMaximized(not self._maximized)
end

function FloatingPanel:GetPosition(): Vector2
    if self._destroyed or not self._panel then
        return Vector2.zero
    end
    return Vector2.new(self._panel.Position.X.Offset, self._panel.Position.Y.Offset)
end

function FloatingPanel:GetSize(): Vector2
    if self._destroyed or not self._panel then
        return Vector2.zero
    end
    return Vector2.new(self._width, self._panel.AbsoluteSize.Y)
end

function FloatingPanel:SetPosition(x: number?, y: number?, animate: boolean?): Vector2
    if self._destroyed or not self._panel then
        return Vector2.zero
    end
    if self._maximized then
        return self:GetPosition()
    end
    local panel = self._panel
    local viewport = panelViewport(self._win)
    local w = self._width
    local h = panel.AbsoluteSize.Y
    if h <= 0 then
        h = FLOAT_DEFAULT_HEIGHT
    end
    local nx = math.clamp(tonumber(x) or panel.Position.X.Offset, 0, math.max(0, viewport.X - w))
    local ny = math.clamp(tonumber(y) or panel.Position.Y.Offset, 0, math.max(0, viewport.Y - math.min(h, 40)))
    if self._posTween then
        pcall(function() self._posTween:Cancel() end)
        self._posTween = nil
    end
    if animate then
        self._posTween = TweenService:Create(panel, EASE_SNAP, { Position = UDim2.fromOffset(nx, ny) })
        self._posTween:Play()
    else
        panel.Position = UDim2.fromOffset(nx, ny)
    end
    self._win._floatingPos[self._card.ID] = { X = nx, Y = ny, W = w }
    return Vector2.new(nx, ny)
end

function FloatingPanel:Snap(animate: boolean?): Vector2
    if self._destroyed or not self._panel then
        return Vector2.zero
    end
    local panel = self._panel
    local tx, ty = self:_snapTarget(panel.Position.X.Offset, panel.Position.Y.Offset)
    return self:SetPosition(tx, ty, animate ~= false)
end

function FloatingPanel:ClampToViewport(animate: boolean?): ()
    if self._destroyed or not self._panel then
        return
    end
    if self._maximized then
        self:_syncSize(animate == true)
        return
    end
    local viewport = panelViewport(self._win)
    local maxW = math.max(120, math.min(FLOAT_MAX_WIDTH, viewport.X))
    local w = math.clamp(self._width, math.min(FLOAT_MIN_WIDTH, maxW), maxW)
    local widthChanged = math.abs(w - self._width) > 0.25
    self._width = w
    local panel = self._panel
    local nx = math.clamp(panel.Position.X.Offset, 0, math.max(0, viewport.X - w))
    local ny = math.clamp(panel.Position.Y.Offset, 0, math.max(0, viewport.Y - 40))
    if widthChanged then
        self:_syncSize(animate == true)
    end
    self:SetPosition(nx, ny, animate == true)
end

function FloatingPanel:Destroy(silent: boolean?): ()
    if self._destroyed then
        return
    end
    local win = self._win
    local card = self._card
    -- A public Destroy() docks the card first so it never floats over a dead panel.
    if not silent and card and not card._destroyed and card._panel == self then
        card:SetFloating(false)
        return
    end
    self._destroyed = true
    if win and win._pointer then
        win._pointer:End(self)
        if self._grip then
            win._pointer:End(self._grip)
        end
    end
    if self._posTween then
        pcall(function() self._posTween:Cancel() end)
        self._posTween = nil
    end
    if self._sizeTween then
        pcall(function() self._sizeTween:Cancel() end)
        self._sizeTween = nil
    end
    if self._maid then
        self._maid:Destroy()
        self._maid = nil
    end
    if card and win._panels[card.ID] == self then
        win._panels[card.ID] = nil
    end
    -- Reparent the card out before destroying the panel: Destroy() locks the
    -- Parent of every descendant, which would make the card undockable.
    if card and card.frame and self._panel and card.frame.Parent == self._body then
        card.frame.Parent = win._floatLayer
    end
    if self._panel then
        self._panel:Destroy()
        self._panel = nil
    end
end

--==================================================================================
-- Element factory generation — Tab / SubTab / ModuleCard all expose Create<X>
--==================================================================================

local ELEMENT_KINDS = {
    "Section", "Divider", "Label", "Paragraph", "Stat", "ProgressBar", "Console",
    "Button", "Toggle", "Slider", "Dropdown", "Input", "Keybind", "ColorPicker",
    "Checkbox", "RangeSlider", "Segmented", "ButtonRow", "Group", "Image", "Code",
}
Library._elementKinds = ELEMENT_KINDS

-- Runs an element builder with win._maid forwarding into a private scope maid.
-- The returned element owns that scope and destroys it on element Destroy()
-- (Stage 9 / V4 P0): connections, theme bindings, theme listeners and tooltip
-- hooks no longer pile up in win._maid for the lifetime of the window.
function runScopedElementBuild(win: any, builder: any, ...: any): any
    local baseMaid = type(win) == "table" and win._maid or nil
    if baseMaid == nil then
        return builder(...)
    end
    local prev = baseMaid._capture
    local scope = Maid.new()
    baseMaid._capture = scope
    local ok, result = pcall(builder, ...)
    baseMaid._capture = prev
    if not ok then
        scope:Destroy()
        error(result, 0)
    end
    if type(result) == "table" then
        if result._scopeMaid == nil then
            result._scopeMaid = scope
        else
            scope:Destroy()
        end
    else
        scope:Destroy()
    end
    return result
end

local function attachElementFactories(cls: any)
    for _, kind in ipairs(ELEMENT_KINDS) do
        cls["Create" .. kind] = function(self: any, ...: any)
            if self._destroyed then
                return nil
            end
            local card = self:_cardForElements()
            if not card then
                return nil
            end
            local win = self._win or card._win
            return runScopedElementBuild(win, Elements[kind], win, card, ...)
        end
    end
end

attachElementFactories(Tab)
attachElementFactories(SubTab)
attachElementFactories(ModuleCard)
