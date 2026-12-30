    --==================================================================
    -- Discord invite prompt (shown after loading finishes)
    --==================================================================
    function win:_maybeShowDiscord()
        local discord = options.Discord
        if type(discord) ~= "table" or discord.Enabled ~= true then
            return
        end
        local invite = type(discord.Invite) == "string" and discord.Invite or ""
        if invite == "" then
            return
        end
        local remember = discord.RememberJoins == true
        local folder = lib._config.FolderName or DEFAULT_CONFIG_FOLDER
        local markerPath = folder .. "/" .. DISCORD_REMEMBER_FILE
        if remember then
            if lib._discordRemembered then
                return
            end
            if hasFileApi() and fileExists(markerPath) then
                lib._discordRemembered = true
                return
            end
        end

        local function markRemembered()
            if not remember then
                return
            end
            lib._discordRemembered = true
            if hasFileApi() then
                ensureFolder(folder)
                writeFileSafe(markerPath, "1")
            end
        end

        local promptMaid = Maid.new()
        local dim = win:_new("Frame", {
            Size = UDim2.fromScale(1, 1),
            BackgroundColor3 = Color3.new(0, 0, 0),
            BackgroundTransparency = 0.55,
            BorderSizePixel = 0,
            Active = true,
            ZIndex = 300,
        }, gui)
        promptMaid:Add(dim)
        -- The prompt dim lives on the shared ScreenGui, so the owning window must
        -- tear it down too or it survives when that window closes first.
        winMaid:Add(function()
            promptMaid:Destroy()
        end)

        local card = win:_new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.fromOffset(400, 212),
            BackgroundColor3 = theme.Elevated,
            BorderSizePixel = 0,
            ZIndex = 301,
        }, dim)
        lib:_new("UICorner", { CornerRadius = UDim.new(0, R_SHEET) }, card)
        local cardStroke = lib:_new("UIStroke", {
            Thickness = 1,
            Color = lib._theme.Stroke,
            Transparency = lib._theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, card)
        lib:_bindTheme(card, "BackgroundColor3", "Elevated", promptMaid)
        lib:_bindTheme(cardStroke, "Color", "Stroke", promptMaid)
        lib:_bindTheme(cardStroke, "Transparency", "StrokeTransparency", promptMaid)

        local dTitle = lib:_new("TextLabel", {
            Position = UDim2.fromOffset(24, 24),
            Size = UDim2.new(1, -48, 0, 22),
            BackgroundTransparency = 1,
            Text = "Join our Discord",
            Font = FONT_BOLD,
            TextSize = 16,
            TextColor3 = lib._theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 302,
        }, card)
        lib:_bindTheme(dTitle, "TextColor3", "Text", promptMaid)

        local dBody = lib:_new("TextLabel", {
            Position = UDim2.fromOffset(24, 54),
            Size = UDim2.new(1, -48, 0, 36),
            BackgroundTransparency = 1,
            Text = "Updates, support and early builds live in the server. Copy the invite below.",
            Font = FONT,
            TextSize = 12,
            TextColor3 = lib._theme.SubText,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            ZIndex = 302,
        }, card)
        lib:_bindTheme(dBody, "TextColor3", "SubText", promptMaid)

        local inviteBox = lib:_new("Frame", {
            Position = UDim2.fromOffset(24, 100),
            Size = UDim2.new(1, -48, 0, 34),
            BackgroundColor3 = lib._theme.Input,
            BorderSizePixel = 0,
            ZIndex = 302,
        }, card)
        lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, inviteBox)
        lib:_bindTheme(inviteBox, "BackgroundColor3", "Input", promptMaid)
        local inviteLabel = lib:_new("TextLabel", {
            Position = UDim2.fromOffset(12, 0),
            Size = UDim2.new(1, -24, 1, 0),
            BackgroundTransparency = 1,
            Text = invite,
            Font = FONT_CODE,
            TextSize = 12,
            TextColor3 = lib._theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 303,
        }, inviteBox)
        lib:_bindTheme(inviteLabel, "TextColor3", "SubText", promptMaid)

        local function closePrompt()
            promptMaid:Destroy()
        end

        local copyBtn = lib:_new("TextButton", {
            Position = UDim2.fromOffset(24, 152),
            Size = UDim2.fromOffset(190, 34),
            BackgroundColor3 = lib._theme.Accent,
            BorderSizePixel = 0,
            Text = "Copy Invite & Continue",
            Font = FONT_MED,
            TextSize = 13,
            TextColor3 = lib._theme.OnAccent,
            AutoButtonColor = false,
            ZIndex = 303,
        }, card)
        lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, copyBtn)
        lib:_bindTheme(copyBtn, "BackgroundColor3", "Accent", promptMaid)
        lib:_bindTheme(copyBtn, "TextColor3", "OnAccent", promptMaid)
        promptMaid:Add(copyBtn.MouseButton1Click:Connect(function()
            if copyToClipboard(invite) then
                lib:Notify({ Title = "Discord", Content = "Invite copied to clipboard.", Duration = 3 })
            else
                lib:Notify({ Title = "Discord", Content = "Clipboard unavailable — invite: " .. invite, Duration = 5 })
            end
            markRemembered()
            closePrompt()
        end))

        local continueBtn = lib:_new("TextButton", {
            Position = UDim2.new(1, -24 - 130, 0, 152),
            Size = UDim2.fromOffset(130, 34),
            BackgroundColor3 = lib._theme.Interactive,
            BorderSizePixel = 0,
            Text = "Continue",
            Font = FONT_MED,
            TextSize = 13,
            TextColor3 = lib._theme.Text,
            AutoButtonColor = false,
            ZIndex = 303,
        }, card)
        lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, continueBtn)
        lib:_bindTheme(continueBtn, "BackgroundColor3", "Interactive", promptMaid)
        lib:_bindTheme(continueBtn, "TextColor3", "Text", promptMaid)
        promptMaid:Add(continueBtn.MouseButton1Click:Connect(function()
            markRemembered()
            closePrompt()
        end))
    end

