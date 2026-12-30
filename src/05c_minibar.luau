    local miniBar = win:_new("Frame", {
        Size = UDim2.fromOffset(250, 44),
        Position = UDim2.fromOffset(startX, startY),
        BackgroundColor3 = theme.Surface,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 10,
    }, gui)
    win:_corner(miniBar, R_PANEL)
    win:_stroke(miniBar, 1)
    win:_bind(miniBar, "BackgroundColor3", "Surface")
    win._miniBar = miniBar

    local miniIcon, miniIconIsText, miniIconTintKey = createIcon(lib, miniBar, icon, 18, {
        Position = UDim2.new(0, 20, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 11,
    })
    if miniIconIsText then
        win:_bind(miniIcon, "TextColor3", "Accent")
    elseif miniIconTintKey ~= nil then
        win:_bind(miniIcon, "ImageColor3", "Accent")
    end
    local miniName = win:_new("TextLabel", {
        Position = UDim2.fromOffset(38, 0),
        Size = UDim2.new(1, -128, 1, 0),
        BackgroundTransparency = 1,
        Text = name,
        Font = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 11,
    }, miniBar)
    win:_bind(miniName, "TextColor3", "Text")

    local function miniTile(iconKey: string, xOffset: number)
        local btn = win:_new("TextButton", {
            Position = UDim2.new(1, xOffset, 0, 8),
            Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = theme.Interactive,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 12,
        }, miniBar)
        win:_corner(btn, R_CHIP)
        win:_bind(btn, "BackgroundColor3", "Interactive")
        local glyph, glyphIsText, glyphTintKey = createIcon(lib, btn, iconKey, 14, {
            Position = UDim2.fromScale(0.5, 0.5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 13,
        })
        local tintable = glyphIsText or glyphTintKey ~= nil
        local function paint(color: Color3)
            if not tintable then
                return
            end
            if glyphIsText then
                glyph.TextColor3 = color
            else
                glyph.ImageColor3 = color
            end
        end
        paint(themeColor("SubText"))
        winMaid:Add(btn.MouseEnter:Connect(function()
            btn.BackgroundTransparency = 0
            paint(themeColor("Text"))
        end))
        winMaid:Add(btn.MouseLeave:Connect(function()
            btn.BackgroundTransparency = 1
            paint(themeColor("SubText"))
        end))
        return btn
    end

    local restoreBtn = miniTile("chevron-up", -72)
    winMaid:Add(restoreBtn.MouseButton1Click:Connect(function()
        win:Restore()
    end))
    local miniClose = miniTile("close", -38)
    winMaid:Add(miniClose.MouseButton1Click:Connect(function()
        win:Hide()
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

    local cornerGrip = win:_new("TextButton", {
        Name = "ResizeCorner",
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, 0, 1, 0),
        Size = UDim2.fromOffset(WINDOW_RESIZE_GRIP, WINDOW_RESIZE_GRIP),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, panel)
    local cornerIcon, cornerIsText, cornerTintKey = createIcon(lib, cornerGrip, "chevron-down", 10, {
        Position = UDim2.fromScale(0.5, 0.5),
        Rotation = -45,
        ZIndex = 11,
    })
    if cornerIsText then
        win:_bind(cornerIcon, "TextColor3", "SubText")
    elseif cornerTintKey ~= nil then
        win:_bind(cornerIcon, "ImageColor3", "SubText")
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

        local gear = win:_new("TextButton", {
            Position = UDim2.new(1, -8, 0, 40),
            AnchorPoint = Vector2.new(1, 0.5),
            Size = UDim2.fromOffset(26, 26),
            BackgroundColor3 = theme.Interactive,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 5,
        }, footer)
        win:_corner(gear, R_CHIP)
        win:_bind(gear, "BackgroundColor3", "Interactive")
        local gearIcon, gearIsText, gearTintKey = createIcon(lib, gear, "settings", 16, {
            Position = UDim2.fromScale(0.5, 0.5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 6,
        })
        win._settingsGear = {
            button = gear,
            icon = gearIcon,
            isText = gearIsText,
            tintable = gearIsText or gearTintKey ~= nil,
            hovered = false,
        }
        win._paintSettingsGear = function()
            local g = win._settingsGear
            if not g or win.Destroyed then
                return
            end
            local current = lib._theme
            local active = win.ActiveTab == settingsTab
            g.button.BackgroundTransparency = (active or g.hovered) and 0 or 1
            if g.tintable then
                local tint = active and current.Accent or (g.hovered and current.Text or current.SubText)
                if g.isText then
                    g.icon.TextColor3 = tint
                else
                    g.icon.ImageColor3 = tint
                end
            end
        end
        win:_listen(win._paintSettingsGear)
        winMaid:Add(gear.MouseEnter:Connect(function()
            win._settingsGear.hovered = true
            win:_paintSettingsGear()
        end))
        winMaid:Add(gear.MouseLeave:Connect(function()
            win._settingsGear.hovered = false
            win:_paintSettingsGear()
        end))
        winMaid:Add(gear.MouseButton1Click:Connect(function()
            win:_selectTab(settingsTab)
        end))
    end
