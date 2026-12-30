    --==================================================================
    -- Favorites sidebar entry + view
    --==================================================================
    -- Oasis tab-row parity: h30 r7, Elevated @ .15 selected / .60 hover / 1 idle,
    -- icon 15 at x12, label 13 Medium at x36.
    local favBtn = win:_new("TextButton", {
        Name = "Tab_favorites",
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = 0,
        ZIndex = 4,
    }, tabsScroll)
    win:_corner(favBtn, 7)
    local favIcon, favIconIsText, favIconTintKey = createIcon(win, favBtn, "star", 15, {
        Position = UDim2.fromOffset(12, 7.5),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = 5,
    })
    local favLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(36, 0),
        Size = UDim2.new(1, -44, 1, 0),
        BackgroundTransparency = 1,
        Text = "Favorites",
        FontFace = FONT_MED,
        TextSize = 13,
        TextColor3 = theme.TextDim,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, favBtn)
    win._favButton = favBtn
    win._favIcon = favIcon
    win._favLabel = favLabel
    win._favHovered = false
    win._paintFavoritesButton = function()
        if win.Destroyed then
            return
        end
        local t = lib._theme
        local active = win._mode == "favorites"
        local hover = win._favHovered == true
        favBtn.BackgroundColor3 = t.Elevated
        favBtn.BackgroundTransparency = active and ELEVATED_TRANSPARENCY or (hover and 0.60 or 1)
        local tint = active and t.Accent or (hover and t.Text or t.TextMuted)
        if favIconIsText then
            favIcon.TextColor3 = tint
        elseif favIconTintKey ~= nil then
            favIcon.ImageColor3 = tint
        end
        favLabel.TextColor3 = (active or hover) and t.Text or t.TextDim
        favLabel.FontFace = FONT_MED
    end
    winMaid:Add(favBtn.MouseEnter:Connect(function()
        win._favHovered = true
        win:_paintFavoritesButton()
    end))
    winMaid:Add(favBtn.MouseLeave:Connect(function()
        win._favHovered = false
        win:_paintFavoritesButton()
    end))
    winMaid:Add(favBtn.MouseButton1Click:Connect(function()
        if not win.Destroyed then
            win:SelectFavorites()
        end
    end))

    local favScroll = win:_new("ScrollingFrame", {
        Name = "FavoritesView",
        Size = UDim2.fromScale(1, 1),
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
        ZIndex = 6,
    }, pagesHolder)
    win:_bind(favScroll, "ScrollBarImageColor3", "TextMuted")
    win._favScroll = favScroll
    win._favLayout = ColumnLayout.new(win, favScroll)

    -- Empty state: 28px icon over a 12px TextMuted caption (icon mirrors favEmpty.Visible).
    local favEmptyIcon, favEmptyIconIsText, favEmptyIconTintKey = createIcon(win, pagesHolder, "star", 28, {
        Name = "FavoritesEmptyIcon",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, -32),
        ZIndex = 9,
        Visible = false,
    })
    if favEmptyIconIsText then
        win:_bind(favEmptyIcon, "TextColor3", "TextMuted")
    elseif favEmptyIconTintKey ~= nil then
        win:_bind(favEmptyIcon, "ImageColor3", "TextMuted")
    end
    win._favEmptyIcon = favEmptyIcon

    local favEmpty = win:_new("TextLabel", {
        Name = "FavoritesEmpty",
        Position = UDim2.fromOffset(20, 26),
        Size = UDim2.new(1, -40, 1, -26),
        BackgroundTransparency = 1,
        Text = "No favorites yet. Tap the star on any module card to pin it here.",
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = true,
        Visible = false,
        ZIndex = 9,
    }, pagesHolder)
    win:_bind(favEmpty, "TextColor3", "TextMuted")
    win._favEmpty = favEmpty
    winMaid:Add(favEmpty:GetPropertyChangedSignal("Visible"):Connect(function()
        if favEmptyIcon.Parent then
            favEmptyIcon.Visible = favEmpty.Visible
        end
    end))

    --==================================================================
    -- Search results grid
    --==================================================================
    local searchScroll = win:_new("ScrollingFrame", {
        Name = "SearchView",
        Size = UDim2.fromScale(1, 1),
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
        ZIndex = 6,
    }, pagesHolder)
    win:_bind(searchScroll, "ScrollBarImageColor3", "TextMuted")
    win._searchScroll = searchScroll
    win._searchLayout = ColumnLayout.new(win, searchScroll)

    local searchEmpty = win:_new("TextLabel", {
        Name = "SearchEmpty",
        Position = UDim2.fromOffset(20, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = true,
        Visible = false,
        ZIndex = 9,
    }, pagesHolder)
    win:_bind(searchEmpty, "TextColor3", "TextMuted")
    win._searchEmpty = searchEmpty

    --==================================================================
    -- Floating layer: sibling of root so panels survive hide/minimize
    --==================================================================
    local floatLayer = win:_new("Frame", {
        Name = "FloatLayer",
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = false,
        ZIndex = 200,
    }, gui)
    win._floatLayer = floatLayer

