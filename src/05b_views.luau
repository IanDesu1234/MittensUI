    --==================================================================
    -- Favorites sidebar entry + view
    --==================================================================
    local favBtn = win:_new("TextButton", {
        Name = "Tab_favorites",
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = theme.Interactive,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = 0,
        ZIndex = 4,
    }, tabsScroll)
    win:_corner(favBtn, R_CHIP)
    local favIcon, favIconIsText, favIconTintKey = createIcon(win, favBtn, "star", 15, {
        Position = UDim2.fromOffset(20, 17),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 5,
    })
    local favLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(34, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = "Favorites",
        Font = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.SubText,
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
        local hover = win._favHovered
        favBtn.BackgroundColor3 = t.Interactive
        favBtn.BackgroundTransparency = active and 0.35 or (hover and 0.72 or 1)
        local tint = active and t.Accent or (hover and t.Text or t.SubText)
        if favIconIsText then
            favIcon.TextColor3 = tint
        elseif favIconTintKey ~= nil then
            favIcon.ImageColor3 = tint
        end
        favLabel.TextColor3 = (active or hover) and t.Text or t.SubText
        favLabel.Font = active and FONT_BOLD or FONT_MED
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
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.Interactive,
        ScrollBarImageTransparency = 0.35,
        ClipsDescendants = true,
        Active = true,
        Visible = false,
        ZIndex = 6,
    }, pagesHolder)
    win:_bind(favScroll, "ScrollBarImageColor3", "Interactive")
    win._favScroll = favScroll
    win._favLayout = ColumnLayout.new(win, favScroll)

    local favEmpty = win:_new("TextLabel", {
        Name = "FavoritesEmpty",
        Position = UDim2.fromOffset(20, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = "No favorites yet. Tap the star on any module card to pin it here.",
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = true,
        Visible = false,
        ZIndex = 9,
    }, pagesHolder)
    win:_bind(favEmpty, "TextColor3", "SubText")
    win._favEmpty = favEmpty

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
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.Interactive,
        ScrollBarImageTransparency = 0.35,
        ClipsDescendants = true,
        Active = true,
        Visible = false,
        ZIndex = 6,
    }, pagesHolder)
    win:_bind(searchScroll, "ScrollBarImageColor3", "Interactive")
    win._searchScroll = searchScroll
    win._searchLayout = ColumnLayout.new(win, searchScroll)

    local searchEmpty = win:_new("TextLabel", {
        Name = "SearchEmpty",
        Position = UDim2.fromOffset(20, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = true,
        Visible = false,
        ZIndex = 9,
    }, pagesHolder)
    win:_bind(searchEmpty, "TextColor3", "SubText")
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

