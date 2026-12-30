    -- Mini bar mirrors the Oasis window shell (r12, Background @ WindowTransparency)
    -- with a compact icon chip, title/subtitle stack and a drag plate so the
    -- minimized window can be parked anywhere on screen.
    local MINI_W = 256
    local MINI_H = 52
    local miniBar = win:_new("Frame", {
        Name = "MiniBar",
        Size = UDim2.fromOffset(MINI_W, MINI_H),
        Position = UDim2.fromOffset(startX, startY),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 10,
    }, gui)
    win:_corner(miniBar, R_WINDOW)
    win:_stroke(miniBar, 1)
    win:_bind(miniBar, "BackgroundTransparency", "WindowTransparency")
    win._miniBar = miniBar

    local miniGradient = win:_new("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, theme.BackgroundAlt or theme.Background),
            ColorSequenceKeypoint.new(0.6, theme.Background),
            ColorSequenceKeypoint.new(1, theme.Background),
        }),
    }, miniBar)

    local iconChip = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 10),
        Size = UDim2.fromOffset(32, 32),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 11,
    }, miniBar)
    win:_corner(iconChip, 9)
    local chipGradient = win:_new("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, iconChip)

    local miniIcon = createIcon(lib, iconChip, icon, 18, {
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 12,
    })
    local miniIconIsText = miniIcon:IsA("TextLabel")
    local function paintMiniSurface()
        local current = lib._theme
        local gradientOn = current.Gradient ~= false
        miniGradient.Enabled = gradientOn
        miniGradient.Rotation = tonumber(current.GradientRotation) or 45
        miniGradient.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, current.BackgroundAlt or current.Background),
            ColorSequenceKeypoint.new(0.6, current.Background),
            ColorSequenceKeypoint.new(1, current.Background),
        })
        miniBar.BackgroundColor3 = gradientOn and Color3.new(1, 1, 1) or current.Background
        chipGradient.Color = ColorSequence.new(current.Accent, current.AccentAlt)
        if miniIconIsText then
            miniIcon.TextColor3 = Color3.new(1, 1, 1)
        else
            miniIcon.ImageColor3 = Color3.new(1, 1, 1)
        end
    end
    paintMiniSurface()
    win:_listen(paintMiniSurface)

    local miniName = win:_new("TextLabel", {
        Position = UDim2.fromOffset(54, 7),
        Size = UDim2.new(1, -146, 0, 18),
        BackgroundTransparency = 1,
        Text = name,
        FontFace = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 11,
    }, miniBar)
    win:_bind(miniName, "TextColor3", "Text")

    local miniSub = win:_new("TextLabel", {
        Position = UDim2.fromOffset(54, 24),
        Size = UDim2.new(1, -146, 0, 14),
        BackgroundTransparency = 1,
        Text = "Drag to move",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 11,
    }, miniBar)
    win:_bind(miniSub, "TextColor3", "TextMuted")

    -- Six-dot grip cue between the title block and the two control tiles.
    local miniGrip = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -80, 0.5, 0),
        Size = UDim2.fromOffset(7, 12),
        BackgroundTransparency = 1,
        ZIndex = 11,
    }, miniBar)
    for _, dot in ipairs({ { 0, 0 }, { 5, 0 }, { 0, 5 }, { 5, 5 }, { 0, 10 }, { 5, 10 } }) do
        local pip = win:_new("Frame", {
            Position = UDim2.fromOffset(dot[1], dot[2]),
            Size = UDim2.fromOffset(2, 2),
            BackgroundColor3 = theme.TextMuted,
            BackgroundTransparency = 0.45,
            BorderSizePixel = 0,
            ZIndex = 11,
        }, miniGrip)
        win:_corner(pip, 1)
        win:_bind(pip, "BackgroundColor3", "TextMuted")
    end

    -- 28x28 r6 tiles; close sits at right -12, restore at -44 (gap 4).
    local function miniTile(iconKey: string, xOffset: number)
        local btn = win:_new("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, xOffset, 0.5, 0),
            Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 13,
        }, miniBar)
        win:_corner(btn, R_CHIP)
        win:_bind(btn, "BackgroundColor3", "ElevatedHover")
        local glyph, glyphIsText, glyphTintKey = createIcon(lib, btn, iconKey, 14, {
            Position = UDim2.fromScale(0.5, 0.5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 14,
        })
        local tintable = glyphIsText or glyphTintKey ~= nil
        local hovered = false
        local function paint()
            local current = lib._theme
            btn.BackgroundColor3 = current.ElevatedHover
            btn.BackgroundTransparency = hovered and 0.25 or 1
            if not tintable then
                return
            end
            local tint = hovered and current.Text or current.TextDim
            if glyphIsText then
                glyph.TextColor3 = tint
            else
                glyph.ImageColor3 = tint
            end
        end
        paint()
        win:_listen(paint)
        winMaid:Add(btn.MouseEnter:Connect(function()
            hovered = true
            paint()
        end))
        winMaid:Add(btn.MouseLeave:Connect(function()
            hovered = false
            paint()
        end))
        return btn
    end

    local restoreBtn = miniTile("chevron-up", -44)
    win._miniRestore = restoreBtn
    winMaid:Add(restoreBtn.MouseButton1Click:Connect(function()
        win:Restore()
    end))
    local miniClose = miniTile("close", -12)
    win._miniClose = miniClose
    winMaid:Add(miniClose.MouseButton1Click:Connect(function()
        win:Hide()
    end))

    -- Whole-bar drag plate beneath the control tiles; the bar stays inside the
    -- viewport and remembers where it was parked across minimize cycles.
    local miniDrag = win:_new("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 10,
    }, miniBar)
    win._miniDrag = miniDrag

    local miniDragState = { active = false, start = Vector2.zero, origin = Vector2.zero }

    local function clampMiniPos(pos: Vector2): Vector2
        local vp = type(win._viewportSize) == "function" and win:_viewportSize() or Vector2.new(1920, 1080)
        local x = math.clamp(pos.X, 0, math.max(0, vp.X - MINI_W))
        local y = math.clamp(pos.Y, 0, math.max(0, vp.Y - MINI_H))
        return Vector2.new(x, y)
    end

    function win:_setMiniBarPosition(pos: Vector2): Vector2
        local clamped = clampMiniPos(pos)
        win._miniPos = clamped
        if win._miniBar then
            win._miniBar.Position = UDim2.fromOffset(clamped.X, clamped.Y)
        end
        return clamped
    end

    function win:_clampMiniBar()
        if win._miniBar and win._miniPos then
            win:_setMiniBarPosition(win._miniPos)
        end
    end

    local function onMiniDrag(input: InputObject)
        if not miniDragState.active or (input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch) then
            return
        end
        local dx = input.Position.X - miniDragState.origin.X
        local dy = input.Position.Y - miniDragState.origin.Y
        win:_setMiniBarPosition(Vector2.new(miniDragState.start.X + dx, miniDragState.start.Y + dy))
    end

    local function onMiniDragEnded(input: InputObject)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if miniDragState.active then
                miniDragState.active = false
                win._pointer:End(miniBar)
            end
        end
    end

    winMaid:Add(miniDrag.InputBegan:Connect(function(input)
        if win.Destroyed or win.State ~= "minimized" then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local pos = miniBar.Position
        miniDragState.start = Vector2.new(pos.X.Offset, pos.Y.Offset)
        miniDragState.origin = Vector2.new(input.Position.X, input.Position.Y)
        miniDragState.active = true
        win._pointer:Begin(miniBar, {
            Changed = onMiniDrag,
            Ended = onMiniDragEnded,
            Scroll = false,
        })
    end))

    --==================================================================
    -- Dragging (topbar title area + sidebar header)
    --==================================================================
    local dragState = { active = false, start = Vector2.zero, origin = Vector2.zero }

    local function onWindowDrag(input: InputObject)
        if not dragState.active then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local scale = win._rootScale.Scale
        if scale <= 0 then
            scale = 1
        end
        local dx = (input.Position.X - dragState.origin.X) / scale
        local dy = (input.Position.Y - dragState.origin.Y) / scale
        local w = math.max(root.AbsoluteSize.X, 120)
        local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
        local newX = math.clamp(dragState.start.X + dx, -w + 80, math.max(-w + 80, vp.X - 80))
        local newY = math.clamp(dragState.start.Y + dy, 0, math.max(0, vp.Y - 44))
        root.Position = UDim2.fromOffset(newX, newY)
    end

    local function onWindowDragEnded(input: InputObject, handle: Frame)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragState.active = false
            win._pointer:End(handle)
        end
    end

    local function bindDrag(handle: Frame)
        winMaid:Add(handle.InputBegan:Connect(function(input)
            if win.State ~= "regular" or not root.Visible then
                return
            end
            if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            dragState.active = true
            local abs = root.AbsolutePosition
            dragState.start = Vector2.new(abs.X, abs.Y)
            dragState.origin = Vector2.new(input.Position.X, input.Position.Y)
            root.Position = UDim2.fromOffset(abs.X, abs.Y)
            win._pointer:Begin(handle, {
                Changed = onWindowDrag,
                Ended = function(ipt: InputObject)
                    onWindowDragEnded(ipt, handle)
                end,
                Scroll = false,
            })
        end))
    end

    local tbDrag = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(300, TOPBAR_HEIGHT),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 7,
    }, topbar)
    bindDrag(tbDrag)
    win._tbDrag = tbDrag

    local sbDrag = win:_new("Frame", {
        -- Header-height only; any taller and it swallows clicks on the first tab.
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 7,
    }, sbHeader)
    bindDrag(sbDrag)
    win._sbDrag = sbDrag

    --==================================================================
    -- Window resize handles (Stage 5B): right, bottom, corner. Ride the
    -- shared pointer controller; clamped to viewport, min 320x280.
    --==================================================================
    local function bindResize(handle: GuiObject)
        local state = { active = false, startW = 0, startH = 0, originX = 0, originY = 0 }
        local function changed(input: InputObject)
            if not state.active then
                return
            end
            if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            local scale = win._rootScale.Scale
            if scale <= 0 then
                scale = 1
            end
            local vp = win:_viewportSize()
            local rx = root.Position.X.Offset
            local ry = root.Position.Y.Offset
            local maxW = math.max(WINDOW_FIT_MIN_WIDTH, math.min(2400, vp.X - rx - WINDOW_MARGIN))
            local maxH = math.max(WINDOW_FIT_MIN_HEIGHT, math.min(1600, vp.Y - ry - WINDOW_MARGIN))
            local nw = math.clamp(state.startW + (input.Position.X - state.originX) / scale, WINDOW_FIT_MIN_WIDTH, maxW)
            local nh = math.clamp(state.startH + (input.Position.Y - state.originY) / scale, WINDOW_FIT_MIN_HEIGHT, maxH)
            root.Size = UDim2.fromOffset(math.floor(nw + 0.5), math.floor(nh + 0.5))
        end
        local function ended(input: InputObject)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                if state.active then
                    state.active = false
                    win._pointer:End(handle)
                    win._userSized = true
                    win:_applyResponsive()
                end
            end
        end
        winMaid:Add(handle.InputBegan:Connect(function(input)
            if win.State ~= "regular" or not root.Visible then
                return
            end
            if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            state.active = true
            state.startW = root.Size.X.Offset
            state.startH = root.Size.Y.Offset
            state.originX = input.Position.X
            state.originY = input.Position.Y
            win._pointer:Begin(handle, { Changed = changed, Ended = ended, Scroll = false })
        end))
    end

    local rightGrip = win:_new("Frame", {
        Name = "ResizeRight",
        Position = UDim2.new(1, -WINDOW_RESIZE_GRIP, 0, TOPBAR_HEIGHT),
        Size = UDim2.new(0, WINDOW_RESIZE_GRIP, 1, -(TOPBAR_HEIGHT + WINDOW_RESIZE_GRIP)),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 9,
    }, panel)
    bindResize(rightGrip)

    local bottomGrip = win:_new("Frame", {
        Name = "ResizeBottom",
        Position = UDim2.new(0, 0, 1, -WINDOW_RESIZE_GRIP),
        Size = UDim2.new(1, -WINDOW_RESIZE_GRIP, 0, WINDOW_RESIZE_GRIP),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 9,
    }, panel)
    bindResize(bottomGrip)

    -- Corner grip: 16x16 with six 2px dots in a diagonal triangle (Oasis style).
    local cornerGrip = win:_new("TextButton", {
        Name = "ResizeCorner",
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -3, 1, -3),
        Size = UDim2.fromOffset(16, 16),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, panel)
    local gripDots = {
        { 10, 2 }, { 10, 6 }, { 10, 10 },
        { 6, 6 }, { 6, 10 },
        { 2, 10 },
    }
    for _, dot in ipairs(gripDots) do
        local pip = win:_new("Frame", {
            Position = UDim2.fromOffset(dot[1], dot[2]),
            Size = UDim2.fromOffset(2, 2),
            BackgroundColor3 = theme.TextMuted,
            BorderSizePixel = 0,
            ZIndex = 11,
        }, cornerGrip)
        win:_corner(pip, 1)
        win:_bind(pip, "BackgroundColor3", "TextMuted")
    end
    bindResize(cornerGrip)
    win._resizeGrips = { right = rightGrip, bottom = bottomGrip, corner = cornerGrip }

    --==================================================================
    -- Global UI toggle keybind
    --==================================================================
    winMaid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if processed or win.Destroyed or win._sequence ~= "ready" or win._capturingKeybind ~= nil then
            return
        end
        if input.KeyCode ~= Enum.KeyCode.Unknown and input.KeyCode == win.ToggleKey then
            win:Toggle()
        end
    end))

    --==================================================================
    -- Settings tab (gear + page) populated once all builders exist
    --==================================================================
    if options.SettingsTab ~= false then
        local settingsTab = createTab(win, "Settings", "settings", { UserTab = false, SidebarEntry = true })
        win._settingsTab = settingsTab
        -- Oasis pins the Settings entry into SidebarBottom above the user card.
        local settingsBtn = settingsTab._sidebarButton
        if settingsBtn and win._sidebarSettingsSlot then
            settingsBtn.Parent = win._sidebarSettingsSlot
            settingsBtn.LayoutOrder = 0
            settingsBtn.Position = UDim2.fromOffset(0, 0)
            settingsBtn.Size = UDim2.new(1, 0, 0, 30)
        end
    end
