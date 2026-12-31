    local function startLoading()
        if win.Destroyed then
            return
        end
        win._sequence = "loading"
        loadingGroup.GroupTransparency = 0
        loadCardScale.Scale = 0.96
        loadFill.Size = UDim2.new(0, 0, 1, 0)
        loading.Visible = true

        task.defer(function()
            if win.Destroyed then
                return
            end
            local popIn = TweenService:Create(
                loadCardScale,
                TweenInfo.new(MOTION.Show, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                { Scale = 1 }
            )
            local barTween = TweenService:Create(
                loadFill,
                TweenInfo.new(1.25, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
                { Size = UDim2.new(1, 0, 1, 0) }
            )
            winMaid:Add(popIn)
            winMaid:Add(barTween)
            popIn:Play()
            barTween:Play()
            task.delay(1.45, function()
                if win.Destroyed then
                    return
                end
                local fadeGroup = TweenService:Create(
                    loadingGroup,
                    TweenInfo.new(0.35, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                    { GroupTransparency = 1 }
                )
                winMaid:Add(fadeGroup)
                fadeGroup:Play()
                task.delay(0.36, function()
                    if win.Destroyed then
                        return
                    end
                    loading.Visible = false
                    win.State = "regular"
                    root.Visible = true
                    local popTween = TweenService:Create(
                        win._rootScale,
                        TweenInfo.new(MOTION.Show, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                        { Scale = 1 }
                    )
                    winMaid:Add(popTween)
                    popTween:Play()
                    win._sequence = "ready"
                    win:_maybeShowDiscord()
                end)
            end)
        end)
    end

    local keySettings: KeySettings = type(options.KeySettings) == "table" and options.KeySettings or {}

    local function buildKeyOverlay(): CanvasGroup
        -- Transparent input blocker only; the visible UI is the centred card.
        local overlay = win:_new("CanvasGroup", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            GroupTransparency = 0,
            Active = true,
            ZIndex = 200,
        }, gui)
        winMaid:Add(overlay)

        local cardShadow = win:_new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 5),
            Size = UDim2.fromOffset(380, 304),
            BackgroundColor3 = theme.Shadow,
            BackgroundTransparency = 0.55,
            BorderSizePixel = 0,
            ZIndex = 200,
        }, overlay)
        win:_corner(cardShadow, R_PANEL)
        win:_bind(cardShadow, "BackgroundColor3", "Shadow")

        local card = win:_new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.fromOffset(380, 304),
            BackgroundColor3 = theme.Elevated,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            ZIndex = 201,
        }, overlay)
        win:_corner(card, R_PANEL)
        win:_stroke(card, 1)
        win:_bind(card, "BackgroundColor3", "Elevated")

        local iconBox = win:_new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0, 42),
            Size = UDim2.fromOffset(48, 48),
            BackgroundColor3 = theme.Elevated,
            BorderSizePixel = 0,
            ZIndex = 202,
        }, card)
        win:_corner(iconBox, R_SHEET)
        win:_stroke(iconBox, 1)
        win:_bind(iconBox, "BackgroundColor3", "Elevated")
        local keyIcon, keyIconIsText, keyIconTintKey = createIcon(lib, iconBox, "key", 22, {
            Position = UDim2.fromScale(0.5, 0.5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 203,
        })
        if keyIconIsText then
            win:_bind(keyIcon, "TextColor3", "Accent")
        elseif keyIconTintKey ~= nil then
            win:_bind(keyIcon, "ImageColor3", "Accent")
        end

        local kTitle = win:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 76),
            Size = UDim2.new(1, 0, 0, 22),
            BackgroundTransparency = 1,
            Text = tostring(keySettings.Title or "Key System"),
            FontFace = FONT_BOLD,
            TextSize = 15,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            ZIndex = 202,
        }, card)
        win:_bind(kTitle, "TextColor3", "Text")

        local kSub = win:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 99),
            Size = UDim2.new(1, 0, 0, 16),
            BackgroundTransparency = 1,
            Text = tostring(keySettings.Subtitle or "Enter your key to continue"),
            FontFace = FONT,
            TextSize = 12,
            TextColor3 = theme.TextDim,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 202,
        }, card)
        win:_bind(kSub, "TextColor3", "TextDim")

        local keyBox = win:_new("TextBox", {
            Position = UDim2.new(0, 40, 0, 126),
            Size = UDim2.new(1, -80, 0, 36),
            BackgroundColor3 = theme.Surface,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            Text = "",
            PlaceholderText = "Paste key",
            PlaceholderColor3 = theme.TextMuted,
            TextColor3 = theme.Text,
            FontFace = FONT_MED,
            TextSize = 12,
            ClearTextOnFocus = false,
            ZIndex = 202,
        }, card)
        win:_corner(keyBox, R_CARD)
        local keyStroke = win:_stroke(keyBox, 1)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 12),
            PaddingRight = UDim.new(0, 12),
        }, keyBox)
        win:_bind(keyBox, "BackgroundColor3", "Surface")
        win:_bind(keyBox, "TextColor3", "Text")
        win:_bind(keyBox, "PlaceholderColor3", "TextMuted")

        local keyFocused = false
        local function paintKeyStroke()
            local current = lib._theme
            keyBox.BackgroundColor3 = keyFocused and current.Surface:Lerp(current.Elevated, 0.5) or current.Surface
            keyStroke.Color = keyFocused and current.Accent or current.Stroke
            keyStroke.Transparency = keyFocused and 0.15 or current.StrokeTransparency
        end
        win:_listen(paintKeyStroke)
        winMaid:Add(keyBox.Focused:Connect(function()
            keyFocused = true
            paintKeyStroke()
        end))
        winMaid:Add(keyBox.FocusLost:Connect(function()
            keyFocused = false
            paintKeyStroke()
        end))

        local feedback = win:_new("TextLabel", {
            Position = UDim2.fromOffset(40, 167),
            Size = UDim2.new(1, -80, 0, 16),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT,
            TextSize = 11,
            TextColor3 = theme.Danger,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 202,
        }, card)

        local noteLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(40, 187),
            Size = UDim2.new(1, -80, 0, 40),
            BackgroundTransparency = 1,
            Text = tostring(keySettings.Note or "Enter a valid key above to unlock the interface."),
            FontFace = FONT,
            TextSize = 11,
            TextColor3 = theme.TextDim,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 202,
        }, card)
        win:_bind(noteLabel, "TextColor3", "TextDim")

        local btnRow = win:_new("Frame", {
            Position = UDim2.fromOffset(0, 246),
            Size = UDim2.new(1, 0, 0, 34),
            BackgroundTransparency = 1,
            ZIndex = 202,
        }, card)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 10),
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, btnRow)

        local function makeKeyButton(text: string, primary: boolean, order: number)
            local btn = win:_new("TextButton", {
                Size = UDim2.new(0, 0, 0, 34),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = primary and theme.Accent or theme.ElevatedHover,
                BorderSizePixel = 0,
                Text = text,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = primary and theme.OnAccent or theme.Text,
                AutoButtonColor = false,
                LayoutOrder = order,
                ZIndex = 203,
            }, btnRow)
            win:_corner(btn, R_CARD)
            win:_new("UIPadding", {
                PaddingLeft = UDim.new(0, 14),
                PaddingRight = UDim.new(0, 14),
            }, btn)
            if primary then
                win:_bind(btn, "BackgroundColor3", "Accent")
                win:_bind(btn, "TextColor3", "OnAccent")
            else
                win:_bind(btn, "BackgroundColor3", "ElevatedHover")
                win:_bind(btn, "TextColor3", "Text")
            end
            return btn
        end

        local setFeedback: (string, boolean) -> () = function(text: string, isError: boolean)
            feedback.Text = text
            feedback.TextColor3 = isError and themeColor("Danger") or themeColor("Accent")
        end

        local verifyBtn = makeKeyButton("Verify Key", true, 1)
        winMaid:Add(verifyBtn.MouseButton1Click:Connect(function()
            if type(win._keySubmit) == "function" then
                win._keySubmit()
            end
        end))

        local http = keySettings.HttpGet
        local url = type(http) == "table" and type(http.Url) == "string" and http.Url or ""
        if url ~= "" then
            local linkBtn = makeKeyButton("Copy Link", false, 2)
            winMaid:Add(linkBtn.MouseButton1Click:Connect(function()
                if copyToClipboard(url) then
                    setFeedback("Link copied to clipboard.", false)
                else
                    setFeedback("Clipboard unavailable — copy the link manually.", true)
                end
            end))
            if feedback.Text == "" then
                setFeedback("Need a key? Copy the link, then paste the key back here.", false)
            end
        end

        -- win._keySubmit is wired by the caller right after the overlay exists
        win._keyOverlay = overlay
        win._keyBox = keyBox
        win._keySetFeedback = setFeedback
        task.defer(function()
            if keyBox and keyBox.Parent then
                pcall(function()
                    keyBox:CaptureFocus()
                end)
            end
        end)
        return overlay
    end

    -- Valid keys + remote fetch
    local validKeys: { [string]: boolean } = {}
    local function addKey(raw: any)
        if type(raw) == "string" or type(raw) == "number" then
            local trimmed = tostring(raw):match("^%s*(.-)%s*$")
            if trimmed and trimmed ~= "" then
                validKeys[trimmed] = true
            end
        elseif type(raw) == "table" then
            for _, candidate in pairs(raw) do
                if type(candidate) == "string" or type(candidate) == "number" then
                    local trimmed = tostring(candidate):match("^%s*(.-)%s*$")
                    if trimmed and trimmed ~= "" then
                        validKeys[trimmed] = true
                    end
                end
            end
        end
    end
    if keySettings.Key ~= nil then
        addKey(keySettings.Key)
    end
    local httpSettings = keySettings.HttpGet
    local remoteUrl = type(httpSettings) == "table" and type(httpSettings.Url) == "string" and httpSettings.Url or ""
    local remoteConfigured = keySettings.GrabKeyFromSite == true and remoteUrl ~= ""
    local fetchedRemote = false

    local function fetchSiteKeys(): boolean
        if fetchedRemote then
            return true
        end
        if not remoteConfigured then
            return false
        end
        local ok, body = httpGet(remoteUrl)
        if not ok or type(body) ~= "string" then
            return false
        end
        fetchedRemote = true
        local trimmed = body:match("^%s*(.-)%s*$") or body
        local decodeOk, decoded = pcall(function()
            return HttpService:JSONDecode(trimmed)
        end)
        if type(httpSettings.Key) == "string" and httpSettings.Key ~= "" then
            if decodeOk and type(decoded) == "table" and decoded[httpSettings.Key] ~= nil then
                addKey(decoded[httpSettings.Key])
            end
        elseif decodeOk then
            if type(decoded) == "string" or type(decoded) == "number" then
                addKey(decoded)
            elseif type(decoded) == "table" then
                for _, value in pairs(decoded) do
                    if type(value) == "string" or type(value) == "number" then
                        addKey(value)
                    end
                end
            end
        elseif trimmed ~= "" then
            addKey(trimmed)
        end
        return next(validKeys) ~= nil
    end

    local function finishKeyStage()
        if win.Destroyed then
            return
        end
        startLoading()
    end

    if options.KeySystem == true then
        win._sequence = "key"
        if remoteConfigured then
            pcall(fetchSiteKeys)
        end
        local hasKeys = next(validKeys) ~= nil
        if not hasKeys and not remoteConfigured then
            warn("[OllieUI] KeySystem enabled without Key list or HttpGet URL — skipping key gate")
            finishKeyStage()
        else
            local keyFileName = type(keySettings.FileName) == "string" and keySettings.FileName ~= "" and keySettings.FileName or DEFAULT_KEY_FILE
            local savedValid = false
            if keySettings.SaveKey == true and hasFileApi() then
                local okRead, saved = readFileSafe(keyFileName)
                if okRead and type(saved) == "string" then
                    local trimmed = saved:match("^%s*(.-)%s*$") or saved
                    if trimmed ~= "" and validKeys[trimmed] == true then
                        savedValid = true
                    end
                end
            end
            if savedValid then
                finishKeyStage()
            else
                local overlay = buildKeyOverlay()
                local submitting = false

                local function focusKeyBox()
                    if win._keyBox and win._keyBox.Parent then
                        pcall(function()
                            win._keyBox:CaptureFocus()
                        end)
                    end
                end

                local function submit()
                    if submitting then
                        return
                    end
                    local entered = tostring(win._keyBox.Text or ""):match("^%s*(.-)%s*$") or ""
                    if entered == "" then
                        win._keySetFeedback("Enter a key first.", true)
                        focusKeyBox()
                        return
                    end
                    submitting = true
                    win._keySetFeedback("Checking key...", false)
                    if not next(validKeys) and remoteConfigured and not fetchedRemote then
                        pcall(fetchSiteKeys)
                    end
                    if validKeys[entered] == true then
                        if keySettings.SaveKey == true and hasFileApi() then
                            writeFileSafe(keyFileName, entered)
                        end
                        win._keySetFeedback("Key verified.", false)
                        if overlay and overlay.Parent then
                            local fade = TweenService:Create(
                                overlay,
                                TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                                { GroupTransparency = 1 }
                            )
                            winMaid:Add(fade)
                            fade:Play()
                        end
                        task.delay(0.22, function()
                            if overlay and overlay.Parent then
                                overlay:Destroy()
                            end
                            win._keyOverlay = nil
                            finishKeyStage()
                        end)
                    else
                        submitting = false
                        if remoteConfigured and not fetchedRemote then
                            win._keySetFeedback("Could not fetch remote keys — check your connection.", true)
                        else
                            win._keySetFeedback("Invalid key — try again.", true)
                        end
                        focusKeyBox()
                    end
                end

                -- Rebind the overlay's hook now that submit exists
                win._keySubmit = submit
                local keyBox = win._keyBox
                winMaid:Add(keyBox.FocusLost:Connect(function(enterPressed)
                    if enterPressed then
                        submit()
                    end
                end))
            end
        end
    else
        finishKeyStage()
    end
