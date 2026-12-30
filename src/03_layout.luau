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
-- ColumnLayout — responsive 2/3-column masonry grid with tweened placement
--==================================================================================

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
    local inner = width - 36
    local wanted
    if inner < COLUMN_1_MAX_WIDTH then
        wanted = 1
    elseif inner >= COLUMN_3_MIN_WIDTH then
        wanted = 3
    else
        wanted = 2
    end
    if wanted ~= self.colCount then
        self:_rebalance(wanted)
    end
    local colW = (inner - CARD_GAP * (wanted - 1)) / wanted
    return wanted, colW, 20, width
end

function ColumnLayout:_colX(ci: number, colW: number): number
    return 20 + (ci - 1) * (colW + CARD_GAP)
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
    if animate and target.Position ~= pos then
        local tween = TweenService:Create(target, EASE_MOTION, { Position = pos, Size = size })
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
    local top = 8
    local maxBottom = top

    for ci = 1, count do
        local y = top
        local x = self:_colX(ci, colW)
        for _, card in ipairs(self.cols[ci]) do
            if card._floating then
                local ph = card._placeholder
                if ph then
                    ph.Visible = true
                    self:_place(ph, UDim2.fromOffset(x, y), UDim2.fromOffset(colW, CARD_PLACEHOLDER_HEIGHT), animate)
                end
                y += CARD_PLACEHOLDER_HEIGHT + CARD_GAP
            elseif card._viewLayout == self and not card._destroyed then
                if card._placeholder then
                    card._placeholder.Visible = false
                end
                local h = card:_layoutHeight()
                self:_place(card.frame, UDim2.fromOffset(x, y), UDim2.fromOffset(colW, h), animate)
                y += h + CARD_GAP
            end
        end
        if y > maxBottom then
            maxBottom = y
        end
    end

    local canvasH = math.max(maxBottom - CARD_GAP + 18, self.scroll.AbsoluteSize.Y)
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
    col = math.clamp(col, 1, 3)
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
    local y = 8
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
    self.indicator.Position = UDim2.fromOffset(self:_colX(ci, colW), y - 7)
    self.indicator.Size = UDim2.fromOffset(colW, 2)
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
    local theme = Library._theme
    local id = uniqueName(sub.ID .. ":" .. slugify(title), win._ids)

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
        _adoptedBy = nil,
        _destroyed = false,
        _bodyHeight = 0,
        _dragOrigin = nil,
        _panel = nil,
        _sourceLabel = nil,
    }, ModuleCard)

    local frame = win:_new("Frame", {
        Name = "Card_" .. id,
        Size = UDim2.new(1, 0, 0, CARD_HEADER_HEIGHT),
        BackgroundColor3 = theme.Surface,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, sub._layout.layer)
    win:_corner(frame, R_CARD)
    win:_bind(frame, "BackgroundColor3", "Surface")
    local frameStroke = win:_stroke(frame, 1)
    frameStroke.Transparency = 0.9

    local body = win:_new("Frame", {
        Name = "Body",
        Position = UDim2.fromOffset(0, CARD_HEADER_HEIGHT),
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = false,
        ZIndex = 6,
    }, frame)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, CARD_PAD_X),
        PaddingRight = UDim.new(0, CARD_PAD_X),
        PaddingBottom = UDim.new(0, CARD_PAD_BOTTOM),
        PaddingTop = UDim.new(0, 0),
    }, body)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, 6),
    }, body)

    local header = win:_new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, CARD_HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Active = true,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, frame)

    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -96, 0, CARD_HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, header)
    win:_bind(titleLabel, "TextColor3", "Text")

    local hairline = win:_new("Frame", {
        Position = UDim2.new(0, 10, 0, CARD_HEADER_HEIGHT - 1),
        Size = UDim2.new(1, -20, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = 0.9,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, header)
    win:_bind(hairline, "BackgroundColor3", "Stroke")

    local sourceLabel = win:_new("TextLabel", {
        Name = "SourceCaption",
        Size = UDim2.new(1, 0, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_BOLD,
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

    card._page = body
    card._frame = frame
    card.frame = frame
    card._header = header
    card._titleLabel = titleLabel
    card._body = body
    card._frameStroke = frameStroke
    card._sourceLabel = sourceLabel
    card._favorite = opts.Favorited == true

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

    local function makeHeaderButton(iconKey: string, xOffset: number, onClick: any): (TextButton, Instance, boolean)
        local btn = win:_new("TextButton", {
            Position = UDim2.new(1, xOffset, 0, 7),
            Size = UDim2.fromOffset(24, 24),
            BackgroundColor3 = theme.Interactive,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 10,
        }, header)
        win:_corner(btn, R_CHIP)
        local obj, isText = createIcon(win, btn, iconKey, 13, {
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

    -- Header actions claim slots from the right edge inward: the rightmost button
    -- ends 10 px inside the card, each earlier slot sits 28 px left. A fixed
    -- xOffset for the pop-out button hung 14 px past the frame and was clipped away.
    local headerCursor = -10
    local function claimHeaderSlot(): number
        local x = headerCursor - 24
        headerCursor = x - 4
        return x
    end
    local hasCollapse = card._collapsible
    local hasStar = card._isUserTab and opts.Favorite ~= false
    local hasPop = card._isUserTab
    local slotPop = hasPop and claimHeaderSlot() or -34
    local slotStar = hasStar and claimHeaderSlot() or -34
    local slotCollapse = hasCollapse and claimHeaderSlot() or -34

    -- Collapse / expand arrow ------------------------------------------------------
    if hasCollapse then
        local function paintCollapse(hovered: boolean)
            local collapsed = card._collapsed
            if card._collapseIsText then
                card._collapseObj.Text = collapsed and "+" or "−"
            else
                local asset = collapsed and Library:_asset("chevron-right") or Library:_asset("chevron-down")
                if asset then
                    card._collapseObj.Image = asset
                end
            end
            paintIcon(card._collapseObj, card._collapseIsText, hovered and themeColor("Text") or themeColor("SubText"))
            card._collapseBtn.BackgroundTransparency = hovered and 0.55 or 1
        end
        local collapseBtn, collapseObj, collapseIsText = makeHeaderButton("chevron-down", slotCollapse, function()
            card:SetCollapsed(not card._collapsed)
        end)
        card._collapseBtn, card._collapseObj, card._collapseIsText = collapseBtn, collapseObj, collapseIsText
        card._paintCollapse = paintCollapse
        collapseBtn.MouseEnter:Connect(function()
            paintCollapse(true)
        end)
        collapseBtn.MouseLeave:Connect(function()
            paintCollapse(false)
        end)
        paintCollapse(false)
    end

    -- Favorite star ----------------------------------------------------------------
    if hasStar then
        local function paintStar(hovered: boolean)
            local on = card._favorite
            paintIcon(card._starObj, card._starIsText, on and themeColor("Accent") or (hovered and themeColor("Text") or themeColor("SubText")))
            card._starBtn.BackgroundTransparency = hovered and 0.55 or 1
        end
        local starBtn, starObj, starIsText = makeHeaderButton("star", slotStar, function()
            card:SetFavorite(not card._favorite)
        end)
        card._starBtn, card._starObj, card._starIsText = starBtn, starObj, starIsText
        card._paintStar = paintStar
        starBtn.MouseEnter:Connect(function()
            paintStar(true)
        end)
        starBtn.MouseLeave:Connect(function()
            paintStar(false)
        end)
        paintStar(false)
    end

    -- Pop-out ----------------------------------------------------------------------
    if hasPop then
        local function paintPop(hovered: boolean)
            paintIcon(card._popObj, card._popIsText, hovered and themeColor("Text") or themeColor("SubText"))
            card._popBtn.BackgroundTransparency = hovered and 0.55 or 1
        end
        local popBtn, popObj, popIsText = makeHeaderButton("package", slotPop, function()
            if card._floating then
                card:SetFloating(false)
            else
                card:SetFloating(true)
            end
        end)
        card._popBtn, card._popObj, card._popIsText = popBtn, popObj, popIsText
        card._paintPop = paintPop
        popBtn.MouseEnter:Connect(function()
            paintPop(true)
        end)
        popBtn.MouseLeave:Connect(function()
            paintPop(false)
        end)
        paintPop(false)
    end

    -- Header hover affordance -------------------------------------------------------
    header.MouseEnter:Connect(function()
        if not card._dragging then
            frame.BackgroundColor3 = themeColor("Elevated")
        end
    end)
    header.MouseLeave:Connect(function()
        if not card._dragging then
            frame.BackgroundColor3 = themeColor("Surface")
        end
    end)

    -- Placeholder shown in the home grid while the card floats ----------------------
    local placeholder = win:_new("Frame", {
        Name = "FloatingSlot",
        Size = UDim2.fromOffset(100, CARD_PLACEHOLDER_HEIGHT),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 4,
        Parent = sub._layout.layer,
    })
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
        Font = FONT_MED,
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

    -- Body size tracking ------------------------------------------------------------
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
        layout:ShowIndicator(localPos.X + grabOffset.X, localPos.Y + card.frame.AbsoluteSize.Y / 2)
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
    if self._collapsed then
        return CARD_HEADER_HEIGHT
    end
    return CARD_HEADER_HEIGHT + math.max(0, self._bodyHeight)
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
        self.frame.BackgroundTransparency = 0
        if self._frameStroke then
            self._frameStroke.Enabled = true
        end
        if self._header then
            self._header.Visible = true
        end
        self._body.Position = UDim2.fromOffset(0, CARD_HEADER_HEIGHT)
        self._body.Visible = not self._collapsed
        if self._popBtn then
            self._popBtn.Visible = true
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
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.Interactive,
        ScrollBarImageTransparency = 0.35,
        ClipsDescendants = true,
        Active = true,
        Visible = false,
        ZIndex = 5,
    }, tab._subHolder)
    win:_bind(page, "ScrollBarImageColor3", "Interactive")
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
    for i = #self._cards, 1, -1 do
        local card = self._cards[i]
        self._cards[i] = nil
        card:Destroy()
    end
    self._page:Destroy()
end

--==================================================================================
-- Tab construction — sidebar entry, sub-tab strip, page holder
--==================================================================================

createTab = function(win: any, name: string, icon: any, opts: any?): any
    opts = opts or {}
    local lib = Library
    local theme = lib._theme
    local isUser = opts.UserTab ~= false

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
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 20),
        PaddingRight = UDim.new(0, 16),
        PaddingTop = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 8),
    }, strip)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        Padding = UDim.new(0, 6),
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
        Icon = icon,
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

    -- Sidebar entry ---------------------------------------------------------------
    local btn = win:_new("TextButton", {
        Name = "Tab_" .. tab.ID,
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = theme.Interactive,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = win:_order(win._tabsScroll),
        ZIndex = 4,
    }, win._tabsScroll)
    win:_corner(btn, R_CHIP)
    tab._section = win._currentSection

    local iconSize = 15
    local iconObj, iconIsText = createIcon(win, btn, icon or "circle", iconSize, {
        Position = UDim2.fromOffset(20, 17),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 5,
    })
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(34, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = name,
        Font = FONT_MED,
        TextSize = 12,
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
        iconObj.Position = UDim2.fromOffset(20, 20)
    end

    tab._paintSidebar = function(hovered: boolean?)
        if tab._destroyed or not btn.Parent then
            return
        end
        local t = lib._theme
        local active = win._mode == "tab" and win.ActiveTab == tab
        local hover = hovered == true or tab._hovered
        btn.BackgroundColor3 = t.Interactive
        btn.BackgroundTransparency = active and 0.35 or (hover and 0.72 or 1)
        if active then
            paintIcon(iconObj, iconIsText, t.Accent)
            label.TextColor3 = t.Text
            label.Font = FONT_BOLD
        else
            paintIcon(iconObj, iconIsText, hover and t.Text or t.SubText)
            label.TextColor3 = hover and t.Text or t.SubText
            label.Font = FONT_MED
        end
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
    local offset = show and SUBTAB_HEIGHT or 0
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
        sub._page.Position = UDim2.fromOffset(0, 8)
        Library:_tween(sub._page, "subSelect", TweenInfo.new(MOTION.SubTabFade, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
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
    if sub._pill then
        sub._pill.Text = clean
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
    local pill = win:_new("TextButton", {
        Name = "Pill_" .. sub.ID,
        Size = UDim2.new(0, 0, 0, 28),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = theme.Interactive,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = table.find(self._subs, sub) or #self._subs,
        ZIndex = 7,
    }, strip)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 13),
        PaddingRight = UDim.new(0, 13),
    }, pill)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 6),
    }, pill)
    win:_corner(pill, R_PANEL)

    local hasIcon = sub.Icon ~= nil and sub.Icon ~= ""
    local iconObj: Instance? = nil
    local iconIsText = false
    if hasIcon then
        local o, isText = createIcon(win, pill, sub.Icon, 12, {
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
        Font = FONT_MED,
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
    sub._pillHovered = false
    sub._pillTween = nil

    sub._paintPill = function(animate: boolean?)
        if self._destroyed or sub._destroyed or not pill.Parent then
            return
        end
        local t = Library._theme
        local active = self._activeSub == sub
        local bg, transp, fg, font
        if active then
            bg, transp, fg, font = t.Accent, 0, t.OnAccent, FONT_BOLD
        else
            bg = t.Interactive
            transp = sub._pillHovered and 0.5 or 1
            fg = sub._pillHovered and t.Text or t.SubText
            font = FONT_MED
        end
        label.Font = font
        label.TextColor3 = fg
        if iconObj then
            paintIcon(iconObj, iconIsText, fg)
        end
        if sub._pillTween then
            pcall(function()
                sub._pillTween:Cancel()
            end)
            sub._pillTween = nil
        end
        if animate == true then
            local tw = TweenService:Create(pill, TweenInfo.new(MOTION.SubTabFade, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
                BackgroundColor3 = bg,
                BackgroundTransparency = transp,
            })
            tw:Play()
            sub._pillTween = tw
        else
            pill.BackgroundColor3 = bg
            pill.BackgroundTransparency = transp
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
        if self._activeSub ~= sub then
            sub._paintPill(true)
        end
    end))
    win._maid:Add(pill.MouseLeave:Connect(function()
        sub._pillHovered = false
        if self._activeSub ~= sub then
            sub._paintPill(true)
        end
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

function Tab:Destroy(): ()
    if self._destroyed then
        return
    end
    self._destroyed = true
    for i = #self._subs, 1, -1 do
        local sub = self._subs[i]
        self._subs[i] = nil
        sub:Destroy()
    end
    if self._sidebarButton then
        self._sidebarButton:Destroy()
    end
    self._page:Destroy()
    if self._win and not self._win.Destroyed then
        if type(self._win._applySidebarFilter) == "function" then
            self._win:_applySidebarFilter(self._win._tabsFilter or "")
        end
        if type(self._win._updateNavIndicator) == "function" then
            self._win:_updateNavIndicator(true)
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
        Size = UDim2.fromOffset(initW, 120),
        BackgroundColor3 = theme.Surface,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = z,
        Visible = true,
    }, win._floatLayer)
    win:_corner(panel, R_CARD)
    Library:_bindTheme(panel, "BackgroundColor3", "Surface", panelMaid)
    Library:_bindTheme(panel, "BackgroundTransparency", "WindowTransparency", panelMaid)
    local stroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 0.82,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, panel)
    Library:_bindTheme(stroke, "Color", "Stroke", panelMaid)

    local header = win:_new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, FLOAT_HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Active = true,
        BorderSizePixel = 0,
        ZIndex = z + 1,
    }, panel)

    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -48, 0, FLOAT_HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Text = card.Title,
        Font = FONT_BOLD,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = z + 2,
    }, header)
    Library:_bindTheme(titleLabel, "TextColor3", "Text", panelMaid)

    local hairline = win:_new("Frame", {
        Position = UDim2.new(0, 10, 0, FLOAT_HEADER_HEIGHT - 1),
        Size = UDim2.new(1, -20, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = 0.9,
        BorderSizePixel = 0,
        ZIndex = z + 2,
    }, header)
    Library:_bindTheme(hairline, "BackgroundColor3", "Stroke", panelMaid)

    local dockBtn = win:_new("TextButton", {
        Position = UDim2.new(1, -32, 0, 5),
        Size = UDim2.fromOffset(24, 22),
        BackgroundColor3 = theme.Interactive,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = z + 3,
    }, header)
    win:_corner(dockBtn, R_CHIP)
    local dockIcon, dockIsText = createIcon(win, dockBtn, "home", 12, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = z + 4,
    })
    paintIcon(dockIcon, dockIsText, theme.SubText)
    dockBtn.MouseEnter:Connect(function()
        paintIcon(dockIcon, dockIsText, themeColor("Accent"))
        dockBtn.BackgroundTransparency = 0.55
    end)
    dockBtn.MouseLeave:Connect(function()
        paintIcon(dockIcon, dockIsText, themeColor("SubText"))
        dockBtn.BackgroundTransparency = 1
    end)

    -- Resize grip: bottom-right corner, drag to change panel width ---------------
    local grip = win:_new("TextButton", {
        Name = "ResizeGrip",
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, 0, 1, 0),
        Size = UDim2.fromOffset(FLOAT_GRIP, FLOAT_GRIP),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = z + 3,
    }, panel)
    local gripIcon, gripIsText = createIcon(win, grip, "chevron-down", 10, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.55, 0.55),
        ZIndex = z + 4,
    })
    if gripIcon then
        pcall(function()
            gripIcon.Rotation = -45
        end)
    end
    paintIcon(gripIcon, gripIsText, theme.SubText)

    local body = win:_new("Frame", {
        Name = "Body",
        Position = UDim2.fromOffset(FLOAT_PAD, FLOAT_HEADER_HEIGHT + FLOAT_PAD),
        Size = UDim2.new(1, -FLOAT_PAD * 2, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = false,
        ZIndex = z + 1,
    }, panel)

    local self = setmetatable({
        _win = win,
        _card = card,
        _panel = panel,
        _header = header,
        _titleLabel = titleLabel,
        _dockBtn = dockBtn,
        _body = body,
        _stroke = stroke,
        _grip = grip,
        _z = z,
        _width = initW,
        _posTween = nil,
        _sizeTween = nil,
        _destroyed = false,
        _maid = panelMaid,
    }, FloatingPanel)

    -- Position: stored config wins, else a cascaded spot near the top-right.
    local px, py
    if type(storedPos) == "table" and tonumber(storedPos.X) and tonumber(storedPos.Y) then
        px, py = tonumber(storedPos.X), tonumber(storedPos.Y)
    elseif type(win._floatingPos[card.ID]) == "table" then
        px, py = win._floatingPos[card.ID].X, win._floatingPos[card.ID].Y
    else
        local count = 0
        for _ in pairs(win._floatingPos) do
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
            local maxW = math.max(120, math.min(FLOAT_MAX_WIDTH, viewport.X - FLOAT_EDGE - startX))
            local minW = math.min(FLOAT_MIN_WIDTH, maxW)
            local nw = math.clamp(resizeStartW + (input.Position.X - resizeStartPos.X), minW, maxW)
            if math.abs(nw - self._width) > 0.25 then
                self._width = nw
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
        if self._destroyed then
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
        if self._destroyed then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            resizing = true
            self:Focus()
            resizeStartPos = Vector2.new(input.Position.X, input.Position.Y)
            resizeStartW = self._width
            refreshViewport()
            win._pointer:Begin(grip, { Changed = onPanelPointer, Ended = onPanelPointerEnded, Origin = grip })
        end
    end))

    -- Panel-scoped connection: lives and dies with the panel, not the window,
    -- so pop-out/dock cycles never accumulate listeners in win._maid.
    self._maid:Add(dockBtn.MouseButton1Click:Connect(function()
        if self._destroyed then
            return
        end
        win._floatingPos[card.ID] = { X = panel.Position.X.Offset, Y = panel.Position.Y.Offset, W = self._width }
        card:SetFloating(false)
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
    self._titleLabel.ZIndex = z + 2
    self._dockBtn.ZIndex = z + 3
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
        h = FLOAT_HEADER_HEIGHT + FLOAT_PAD * 2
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
    if self._destroyed or not self._panel then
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
    local targetH = FLOAT_HEADER_HEIGHT + FLOAT_PAD + bodyH + FLOAT_PAD
    local panel = self._panel
    local viewport = panelViewport(self._win)
    local w = math.min(self._width, math.max(120, viewport.X))
    local target = UDim2.fromOffset(w, targetH)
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
    if animate then
        if self._sizeTween then
            pcall(function() self._sizeTween:Cancel() end)
        end
        self._sizeTween = TweenService:Create(panel, EASE_COLLAPSE, { Size = target })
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
    local panel = self._panel
    local viewport = panelViewport(self._win)
    local w = self._width
    local h = panel.AbsoluteSize.Y
    if h <= 0 then
        h = FLOAT_HEADER_HEIGHT + FLOAT_PAD * 2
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
            return Elements[kind](win, card, ...)
        end
    end
end

attachElementFactories(Tab)
attachElementFactories(SubTab)
attachElementFactories(ModuleCard)
