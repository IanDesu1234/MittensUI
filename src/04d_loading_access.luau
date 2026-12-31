--==================================================================================
-- Loading modal + optional access-verification extension point
--
-- Three separate concerns:
--   * MittensLoading.buildCard(...)         presentation only (compact centred modal)
--   * MittensLoading.normalizeAccessConfig / normalizeAccessResult   pure helpers
--   * LoadingController                     state machine for progress/status/retry
--
-- Access verification is opt-in and disabled by default. Nothing here performs a
-- network request or ships a credential; a future integration supplies a Provider
-- through AccessConfig = { Enabled = true, Provider = function(context) ... end }.
--==================================================================================

-- One top-level local only: everything else lives in the block scope so the
-- concatenated single-chunk bundle stays under Luau's active-local limit.
local MittensLoading
do

local LOADING_CARD_WIDTH = 420
local LOADING_CARD_HEIGHT = 280
local LOADING_MARGIN = 24
local LOADING_SLIDE_WIDTH = 0.34
local LOADING_SLIDE_DURATION = 1.05
local LOADING_PROGRESS_TWEEN = 0.24
local LOADING_COMPLETE_TWEEN = 0.32

local LOADING_TIMING = {
    Initializing = 0.45,
    Loading = 0.65,
    AccessGranted = 0.45,
    Ready = 0.55,
    Fade = 0.30,
    PopIn = MOTION.Show,
}

local LOADING_TEXT = {
    InitializingTitle = "MittensUI",
    InitializingStatus = "Initializing library...",
    LoadingTitle = "Preparing your experience...",
    LoadingStatus = "Loading components...",
    ReadyTitle = "Welcome to MittensUI",
    ReadyStatus = "Successfully initialized.",
    ErrorTitle = "Unable to load",
    ErrorStatus = "MittensUI could not finish initializing.",
    Retry = "Try again",
    AccessVerifyingTitle = "Verifying access...",
    AccessVerifyingStatus = "Checking your access...",
    AccessGrantedTitle = "Access granted.",
    AccessGrantedStatus = "Continuing initialization...",
    AccessDeniedTitle = "Access denied.",
    AccessDeniedStatus = "Access to this experience was denied.",
    AccessFailedTitle = "Verification failed.",
    AccessFailedStatus = "Access could not be verified. Please try again.",
    AccessOfflineTitle = "Connection unavailable.",
    AccessOfflineStatus = "Could not reach the verification service.",
    AccessRetry = "Retry verification",
}

MittensLoading = {}
MittensLoading.Text = LOADING_TEXT
MittensLoading.Timing = LOADING_TIMING

local function loadingTonePalette(theme, tone)
    local accent = theme.Accent
    local accentAlt = theme.AccentAlt or accent
    if tone == "success" then
        return theme.Success, accentAlt, theme.Success
    elseif tone == "error" then
        return theme.Danger, theme.Warning, theme.Danger
    end
    return accent, accentAlt, theme.TextDim or theme.SubText or theme.Text
end

-- Repaints every accent-derived surface for the current tone. Called on theme
-- change as well, because gradients and tone-mapped colours cannot be bound.
function MittensLoading.applyTone(ui: any, theme: any)
    local base, alt, statusColor = loadingTonePalette(theme, ui._tone)
    local colors = ColorSequence.new(base, alt)
    ui.TileGradient.Color = colors
    ui.FillGradient.Color = colors
    ui.Hairline.BackgroundColor3 = base
    ui.Status.TextColor3 = statusColor
end

-- Builds the compact centred loading modal. The outer container stays fully
-- transparent (no fullscreen scrim); only the 420x280 card is visible.
function MittensLoading.buildCard(win: any, lib: any, gui: Instance, opts: any?)
    opts = type(opts) == "table" and opts or {}
    local theme = lib._theme
    local caption = type(opts.Caption) == "string" and opts.Caption or ""

    local loading = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
        ZIndex = 90,
    }, gui)

    -- Plain transparent Frame, not a CanvasGroup: CanvasGroup rasterises at the
    -- scaled resolution and smears text when the card pop-in/fit scale is active.
    local loadingLayer = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 91,
    }, loading)

    -- Stage is the scaled wrapper for card + shadow so both shrink together on
    -- narrow viewports and the card stays dead-centre while its own pop-in plays.
    local stage = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(LOADING_CARD_WIDTH, LOADING_CARD_HEIGHT),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 91,
    }, loadingLayer)
    local stageScale = win:_new("UIScale", { Scale = 1 }, stage)

    -- Drop shadow matches the main window shell: 6px drop, radius 12, .72 alpha.
    local loadShadow = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 6),
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.72,
        BorderSizePixel = 0,
        ZIndex = 91,
    }, stage)
    win:_corner(loadShadow, R_WINDOW)
    win:_bind(loadShadow, "BackgroundColor3", "Shadow")

    -- Card shell mirrors the main panel: radius 12, 45deg BackgroundAlt ->
    -- Background gradient, WindowTransparency, and the same 1px theme stroke.
    local loadCard = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 92,
    }, stage)
    win:_corner(loadCard, R_WINDOW)
    local loadCardStroke = win:_stroke(loadCard, 1.5)
    win:_bind(loadCard, "BackgroundTransparency", "WindowTransparency")
    local loadCardScale = win:_new("UIScale", { Scale = 1 }, loadCard)
    local cardGradient = win:_new("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, theme.BackgroundAlt or theme.Background),
            ColorSequenceKeypoint.new(0.55, theme.Background),
            ColorSequenceKeypoint.new(1, theme.Background),
        }),
    }, loadCard)

    local loadIconBox = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0, 62),
        Size = UDim2.fromOffset(64, 64),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 93,
    }, loadCard)
    win:_corner(loadIconBox, 16)
    local loadTileStroke = win:_stroke(loadIconBox, 1)
    local tileGradient = win:_new("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, loadIconBox)
    local loadLogo = createIcon(lib, loadIconBox, opts.Icon or "zap", 30, {
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 95,
    })
    -- The tile carries the accent gradient, so the glyph stays white on top.
    if typeof(loadLogo) == "Instance" and loadLogo:IsA("TextLabel") then
        loadLogo.TextColor3 = Color3.new(1, 1, 1)
    elseif typeof(loadLogo) == "Instance" and loadLogo:IsA("ImageLabel") then
        loadLogo.ImageColor3 = Color3.new(1, 1, 1)
    end

    -- Top accent hairline, same identity cue the notification toasts carry.
    local hairline = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 0),
        Size = UDim2.new(1, -32, 0, 2),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 94,
    }, loadCard)
    win:_new("UICorner", { CornerRadius = UDim.new(1, 0) }, hairline)
    win:_new("UIGradient", {
        Rotation = 0,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.25, 0),
            NumberSequenceKeypoint.new(0.75, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, hairline)

    local loadTitle = win:_new("TextLabel", {
        Position = UDim2.new(0, 24, 0, 102),
        Size = UDim2.new(1, -48, 0, 30),
        BackgroundTransparency = 1,
        Text = LOADING_TEXT.InitializingTitle,
        FontFace = FONT_BOLD,
        TextSize = 20,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 93,
    }, loadCard)
    win:_bind(loadTitle, "TextColor3", "Text")

    local loadSub = win:_new("TextLabel", {
        Position = UDim2.new(0, 30, 0, 136),
        Size = UDim2.new(1, -60, 0, 20),
        BackgroundTransparency = 1,
        Text = LOADING_TEXT.InitializingStatus,
        FontFace = FONT_MED,
        TextSize = 13,
        TextColor3 = theme.TextDim or theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 93,
    }, loadCard)

    local loadCaption = win:_new("TextLabel", {
        Position = UDim2.new(0, 38, 0, 158),
        Size = UDim2.new(1, -76, 0, 16),
        BackgroundTransparency = 1,
        Text = caption,
        Visible = caption ~= "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 93,
    }, loadCard)
    win:_bind(loadCaption, "TextColor3", "TextMuted")

    local loadTrack = win:_new("Frame", {
        Position = UDim2.new(0, 36, 0, 192),
        Size = UDim2.new(1, -72, 0, 6),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 93,
    }, loadCard)
    win:_corner(loadTrack, 3)
    win:_bind(loadTrack, "BackgroundColor3", "Interactive")

    -- Fill base stays white; the UIGradient carries Accent -> AccentAlt.
    local loadFill = win:_new("Frame", {
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 94,
    }, loadTrack)
    win:_corner(loadFill, 3)
    local fillGradient = win:_new("UIGradient", {
        Rotation = 0,
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, loadFill)

    local loadPercent = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -36, 0, 204),
        Size = UDim2.fromOffset(80, 14),
        BackgroundTransparency = 1,
        Text = "",
        Visible = false,
        FontFace = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 93,
    }, loadCard)
    win:_bind(loadPercent, "TextColor3", "TextMuted")

    local loadRetry = win:_new("TextButton", {
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 222),
        Size = UDim2.fromOffset(156, 34),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        Text = LOADING_TEXT.Retry,
        FontFace = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.OnAccent,
        AutoButtonColor = false,
        Visible = false,
        Active = true,
        ZIndex = 95,
    }, loadCard)
    win:_corner(loadRetry, R_CARD)
    win:_bind(loadRetry, "BackgroundColor3", "Accent")
    win:_bind(loadRetry, "TextColor3", "OnAccent")

    -- Fade driver: a parented NumberValue tweened 0 -> 1, applied by hand to
    -- every surface so the card dissolves without a CanvasGroup raster pass.
    local fadeDriver = win:_new("NumberValue", {
        Value = 0,
        Name = "LoadingFade",
    }, loadCard)

    local fadeBases: any = nil
    local function captureFadeBases()
        fadeBases = {
            card = loadCard.BackgroundTransparency,
            cardStroke = loadCardStroke.Transparency,
            shadow = loadShadow.BackgroundTransparency,
            tile = loadIconBox.BackgroundTransparency,
            tileStroke = loadTileStroke.Transparency,
            hairline = hairline.BackgroundTransparency,
            title = loadTitle.TextTransparency,
            status = loadSub.TextTransparency,
            caption = loadCaption.TextTransparency,
            track = loadTrack.BackgroundTransparency,
            fill = loadFill.BackgroundTransparency,
            percent = loadPercent.TextTransparency,
            retryBg = loadRetry.BackgroundTransparency,
            retryText = loadRetry.TextTransparency,
        }
        if typeof(loadLogo) == "Instance" then
            if loadLogo:IsA("TextLabel") then
                fadeBases.logo = loadLogo.TextTransparency
            elseif loadLogo:IsA("ImageLabel") then
                fadeBases.logo = loadLogo.ImageTransparency
            end
        end
    end
    local function applyFade(alpha: number)
        alpha = math.clamp(alpha, 0, 1)
        if not fadeBases then
            captureFadeBases()
        end
        local function lerp(base: number): number
            return math.clamp(base + (1 - base) * alpha, 0, 1)
        end
        local b = fadeBases
        loadCard.BackgroundTransparency = lerp(b.card)
        loadCardStroke.Transparency = lerp(b.cardStroke)
        loadShadow.BackgroundTransparency = lerp(b.shadow)
        loadIconBox.BackgroundTransparency = lerp(b.tile)
        loadTileStroke.Transparency = lerp(b.tileStroke)
        hairline.BackgroundTransparency = lerp(b.hairline)
        loadTitle.TextTransparency = lerp(b.title)
        loadSub.TextTransparency = lerp(b.status)
        loadCaption.TextTransparency = lerp(b.caption)
        loadTrack.BackgroundTransparency = lerp(b.track)
        loadFill.BackgroundTransparency = lerp(b.fill)
        loadPercent.TextTransparency = lerp(b.percent)
        loadRetry.BackgroundTransparency = lerp(b.retryBg)
        loadRetry.TextTransparency = lerp(b.retryText)
        if b.logo ~= nil and typeof(loadLogo) == "Instance" then
            if loadLogo:IsA("TextLabel") then
                loadLogo.TextTransparency = lerp(b.logo)
            elseif loadLogo:IsA("ImageLabel") then
                loadLogo.ImageTransparency = lerp(b.logo)
            end
        end
    end
    local function restoreFade()
        if fadeBases ~= nil then
            applyFade(0)
            fadeBases = nil
        end
    end
    fadeDriver:GetPropertyChangedSignal("Value"):Connect(function()
        applyFade(fadeDriver.Value)
    end)

    local ui: any = {
        Frame = loading,
        Layer = loadingLayer,
        Stage = stage,
        StageScale = stageScale,
        Shadow = loadShadow,
        Card = loadCard,
        CardStroke = loadCardStroke,
        CardScale = loadCardScale,
        CardGradient = cardGradient,
        FadeDriver = fadeDriver,
        CaptureFade = function()
            captureFadeBases()
        end,
        ApplyFade = applyFade,
        RestoreFade = restoreFade,
        Tile = loadIconBox,
        TileGradient = tileGradient,
        Logo = loadLogo,
        Hairline = hairline,
        Title = loadTitle,
        Status = loadSub,
        CaptionLabel = loadCaption,
        Track = loadTrack,
        Fill = loadFill,
        FillGradient = fillGradient,
        Percent = loadPercent,
        Retry = loadRetry,
        _tone = "normal",
        _caption = caption,
    }

    local function updateFit()
        local camera = workspace.CurrentCamera
        local vp = (camera and camera.ViewportSize) or Vector2.new(1920, 1080)
        local fitX = (vp.X - LOADING_MARGIN) / LOADING_CARD_WIDTH
        local fitY = (vp.Y - LOADING_MARGIN) / LOADING_CARD_HEIGHT
        stageScale.Scale = math.clamp(math.min(1, fitX, fitY), 0.2, 1)
    end
    updateFit()
    local winMaid = win._maid
    local camera = workspace.CurrentCamera
    if camera and winMaid then
        winMaid:Add(camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateFit))
    end
    if winMaid then
        winMaid:Add(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
            local cam = workspace.CurrentCamera
            if cam then
                winMaid:Add(cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateFit))
            end
            updateFit()
        end))
    end

    -- Same repaint contract as the main panel: 45deg BackgroundAlt -> Background
    -- gradient (or flat Background when Gradient is off) plus tone palette.
    local function paintCard()
        local t = lib._theme
        local gradientOn = t.Gradient ~= false
        cardGradient.Enabled = gradientOn
        cardGradient.Rotation = tonumber(t.GradientRotation) or 45
        loadCard.BackgroundColor3 = gradientOn and Color3.new(1, 1, 1) or t.Background
        cardGradient.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, t.BackgroundAlt or t.Background),
            ColorSequenceKeypoint.new(0.55, t.Background),
            ColorSequenceKeypoint.new(1, t.Background),
        })
        local light = (t.Background.R * 0.299 + t.Background.G * 0.587 + t.Background.B * 0.114) > 0.6
        loadShadow.BackgroundTransparency = light and 0.86 or 0.72
        -- One step stronger than the window chrome so the compact card reads as
        -- a bordered panel, not a floating blob, on bright game backdrops.
        loadCardStroke.Transparency = math.clamp((tonumber(t.StrokeTransparency) or 0.55) - 0.25, 0.15, 1)
        MittensLoading.applyTone(ui, t)
    end
    win:_listen(paintCard)
    paintCard()

    return ui
end

--==================================================================================
-- Access verification helpers (pure; no backend, endpoint, or credential lives here)
--==================================================================================

-- Normalizes AccessConfig from the window options or the Library default. Access
-- is enabled only when Enabled is literally true and a Provider function exists.
function MittensLoading.normalizeAccessConfig(lib: any, optionConfig: any)
    local source
    if type(optionConfig) == "table" then
        source = optionConfig
    elseif optionConfig == nil and type(lib) == "table" and type(lib.AccessConfig) == "table" then
        source = lib.AccessConfig
    end
    local enabled = type(source) == "table" and source.Enabled == true
    local provider = type(source) == "table" and type(source.Provider) == "function" and source.Provider or nil
    if enabled and provider == nil then
        warn("[MittensUI] AccessConfig.Enabled is true but no Provider function is set — skipping access verification")
        enabled = false
    end
    return { Enabled = enabled == true, Provider = provider }
end

local ACCESS_STATUS_ALIASES = {
    granted = "granted",
    allow = "granted",
    allowed = "granted",
    ok = "granted",
    success = "granted",
    denied = "denied",
    deny = "denied",
    forbidden = "denied",
    rejected = "denied",
    unauthorized = "denied",
    failed = "failed",
    failure = "failed",
    error = "failed",
    invalid = "failed",
    offline = "offline",
    unavailable = "offline",
    network = "offline",
    connection = "offline",
    timeout = "offline",
}

local ACCESS_DEFAULT_MESSAGE = {
    granted = LOADING_TEXT.AccessGrantedStatus,
    denied = LOADING_TEXT.AccessDeniedStatus,
    failed = LOADING_TEXT.AccessFailedStatus,
    offline = LOADING_TEXT.AccessOfflineStatus,
}

-- Maps whatever a future Provider returns into one internal result shape:
-- { Status = "granted" | "denied" | "failed" | "offline", Message, Retryable }.
-- true = granted, false = denied (not retryable), a thrown error is handled by
-- the caller as "failed". Unknown return values fail closed as "failed".
function MittensLoading.normalizeAccessResult(result: any)
    local status: string? = nil
    local message: string? = nil
    local retryable: boolean? = nil
    if result == true then
        status = "granted"
    elseif result == false then
        status = "denied"
        retryable = false
    elseif type(result) == "table" then
        if type(result.Status) == "string" then
            status = ACCESS_STATUS_ALIASES[string.lower(result.Status)]
        end
        if status == nil then
            if result.Granted == true then
                status = "granted"
            elseif result.Granted == false or result.Denied == true then
                status = "denied"
            elseif result.Offline == true or result.Unreachable == true then
                status = "offline"
            else
                status = "failed"
            end
        end
        for _, key in ipairs({ "Message", "Reason", "Error" }) do
            local candidate = result[key]
            if type(candidate) == "string" and candidate ~= "" then
                message = candidate
                break
            end
        end
        if type(result.Retryable) == "boolean" then
            retryable = result.Retryable
        end
    else
        status = "failed"
    end
    if status == nil then
        status = "failed"
    end
    if retryable == nil then
        retryable = status == "failed" or status == "offline"
    end
    if message == nil then
        message = ACCESS_DEFAULT_MESSAGE[status]
    end
    return { Status = status, Message = message, Retryable = retryable == true }
end

--==================================================================================
-- Loading controller — presentation state machine for the create-time modal
--==================================================================================

local LoadingController = {}
LoadingController.__index = LoadingController

function MittensLoading.newController(win: any, lib: any, ui: any, opts: any?)
    opts = type(opts) == "table" and opts or {}
    local accessConfig = MittensLoading.normalizeAccessConfig(lib, opts.AccessConfig)
    local self = setmetatable({
        win = win,
        lib = lib,
        ui = ui,
        titleOverride = type(opts.Title) == "string" and opts.Title or nil,
        caption = type(opts.Caption) == "string" and opts.Caption or "",
        accessConfig = accessConfig,
        access = {
            Status = accessConfig.Enabled and "idle" or "disabled",
            Message = nil,
            Attempt = 0,
        },
        state = "idle",
        token = 0,
        barMode = "hidden",
        progress = nil,
        slideTween = nil,
        slideGen = 0,
        progressTween = nil,
        fadeTween = nil,
        retryHandler = nil,
        error = nil,
        started = false,
        completed = false,
        finishing = nil,
    }, LoadingController)

    local winMaid = win._maid
    if winMaid and ui.Retry then
        winMaid:Add(ui.Retry.Activated:Connect(function()
            if not win.Destroyed then
                self:Retry()
            end
        end))
        winMaid:Add(ui.Retry.MouseEnter:Connect(function()
            if win.Destroyed then
                return
            end
            ui.Retry.BackgroundColor3 = lib._theme.Accent:Lerp(lib._theme.Text, 0.12)
        end))
        winMaid:Add(ui.Retry.MouseLeave:Connect(function()
            if win.Destroyed then
                return
            end
            ui.Retry.BackgroundColor3 = lib._theme.Accent
        end))
    end
    return self
end

function LoadingController:_bumpToken(): number
    self.token += 1
    return self.token
end

function LoadingController:_alive(token: number): boolean
    return not self.win.Destroyed and not self.completed and self.token == token
end

function LoadingController:_cancelSlide()
    self.slideGen += 1
    if self.slideTween then
        local tween = self.slideTween
        self.slideTween = nil
        pcall(function()
            tween:Cancel()
        end)
    end
end

function LoadingController:_cancelFade()
    if self.fadeTween then
        local tween = self.fadeTween
        self.fadeTween = nil
        pcall(function()
            tween:Cancel()
        end)
    end
    if self.ui and self.ui.RestoreFade then
        self.ui.RestoreFade()
    end
end

function LoadingController:_cancelProgressTween()
    if self.progressTween then
        local tween = self.progressTween
        self.progressTween = nil
        pcall(function()
            tween:Cancel()
        end)
    end
end

function LoadingController:_setTone(tone: string)
    self.ui._tone = tone
    MittensLoading.applyTone(self.ui, self.lib._theme)
end

function LoadingController:_setTexts(title: string, status: string)
    self.ui.Title.Text = title
    self.ui.Status.Text = status
end

function LoadingController:_showRetry(label: string, handler: (() -> ())?)
    local ui = self.ui
    ui.Retry.Text = label
    ui.Retry.Visible = true
    ui.Retry.BackgroundColor3 = self.lib._theme.Accent
    self.retryHandler = handler
end

function LoadingController:_hideRetry()
    self.ui.Retry.Visible = false
end

-- Reveals the card. On first appearance it resets visuals and plays the pop-in
-- once; later transitions keep the card on screen without replaying it.
function LoadingController:_presentCard()
    local ui = self.ui
    self:_cancelFade()
    local wasVisible = ui.Frame.Visible == true
    if not wasVisible then
        ui.RestoreFade()
        ui.CardScale.Scale = 0.94
        ui.Fill.Size = UDim2.new(0, 0, 1, 0)
        ui.Fill.Position = UDim2.new(0, 0, 0, 0)
        ui.Percent.Visible = false
        ui.Retry.Visible = false
        ui.Track.Visible = true
    end
    ui.Frame.Visible = true
    if not wasVisible then
        task.defer(function()
            if self.win.Destroyed or not ui.Frame.Visible then
                return
            end
            local pop = TweenService:Create(
                ui.CardScale,
                TweenInfo.new(LOADING_TIMING.PopIn, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                { Scale = 1 }
            )
            if self.win._maid then
                self.win._maid:Add(pop)
            end
            pop:Play()
        end)
    end
end

-- Indeterminate mode: a 34%-wide accent segment sweeps across the track and
-- loops. No percentage is ever shown while the real amount is unknown.
function LoadingController:_startIndeterminate()
    self:_cancelSlide()
    self:_cancelProgressTween()
    self.barMode = "indeterminate"
    self.ui.Percent.Visible = false
    self.ui.Fill.Visible = true
    local fill = self.ui.Fill
    local selfRef = self
    local gen = self.slideGen
    fill.Size = UDim2.new(LOADING_SLIDE_WIDTH, 0, 1, 0)
    fill.Position = UDim2.new(-LOADING_SLIDE_WIDTH, 0, 0, 0)
    task.spawn(function()
        while selfRef.slideGen == gen and selfRef.barMode == "indeterminate" and not selfRef.win.Destroyed do
            fill.Size = UDim2.new(LOADING_SLIDE_WIDTH, 0, 1, 0)
            fill.Position = UDim2.new(-LOADING_SLIDE_WIDTH, 0, 0, 0)
            local tween = TweenService:Create(
                fill,
                TweenInfo.new(LOADING_SLIDE_DURATION, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut),
                { Position = UDim2.new(1, 0, 0, 0) }
            )
            selfRef.slideTween = tween
            tween:Play()
            task.wait(LOADING_SLIDE_DURATION + 0.02)
            if selfRef.slideTween == tween then
                selfRef.slideTween = nil
            end
        end
    end)
end

-- Determinate mode: tween the fill to the measured fraction and print it.
function LoadingController:_setDeterminate(value: number)
    local p = math.clamp(value, 0, 1)
    self.progress = p
    self.barMode = "determinate"
    self:_cancelSlide()
    self:_cancelProgressTween()
    local ui = self.ui
    ui.Percent.Text = string.format("%d%%", math.floor(p * 100 + 0.5))
    ui.Percent.Visible = true
    ui.Fill.Visible = true
    local tween = TweenService:Create(
        ui.Fill,
        TweenInfo.new(LOADING_PROGRESS_TWEEN, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
        { Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(p, 0, 1, 0) }
    )
    self.progressTween = tween
    tween:Play()
end

function LoadingController:_completeBar()
    self.barMode = "complete"
    self:_cancelSlide()
    self:_cancelProgressTween()
    self.progress = 1
    local ui = self.ui
    ui.Track.Visible = true
    ui.Percent.Visible = false
    ui.Fill.Visible = true
    local tween = TweenService:Create(
        ui.Fill,
        TweenInfo.new(LOADING_COMPLETE_TWEEN, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
        { Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 1, 0) }
    )
    self.progressTween = tween
    tween:Play()
end

function LoadingController:_applyAccessVisuals(status: string, message: string?)
    local title, statusText, tone
    if status == "verifying" then
        title = LOADING_TEXT.AccessVerifyingTitle
        statusText = LOADING_TEXT.AccessVerifyingStatus
        tone = "normal"
    elseif status == "granted" then
        title = LOADING_TEXT.AccessGrantedTitle
        statusText = message or LOADING_TEXT.AccessGrantedStatus
        tone = "success"
    elseif status == "denied" then
        title = LOADING_TEXT.AccessDeniedTitle
        statusText = message or LOADING_TEXT.AccessDeniedStatus
        tone = "error"
    elseif status == "offline" then
        title = LOADING_TEXT.AccessOfflineTitle
        statusText = message or LOADING_TEXT.AccessOfflineStatus
        tone = "error"
    else
        title = LOADING_TEXT.AccessFailedTitle
        statusText = message or LOADING_TEXT.AccessFailedStatus
        tone = "error"
    end
    self:_setTone(tone)
    self:_setTexts(title, statusText)
    local waiting = status == "verifying" or status == "granted"
    self.ui.Track.Visible = waiting
    if not waiting then
        self.ui.Percent.Visible = false
    end
end

function LoadingController:_applyStageVisuals(stage: string)
    if stage == "loading" then
        self:_setTone("normal")
        self:_setTexts(self.titleOverride or LOADING_TEXT.LoadingTitle, LOADING_TEXT.LoadingStatus)
    elseif stage == "ready" then
        self:_setTone("success")
        self:_setTexts(LOADING_TEXT.ReadyTitle, LOADING_TEXT.ReadyStatus)
    else
        self:_setTone("normal")
        self:_setTexts(self.titleOverride or LOADING_TEXT.InitializingTitle, LOADING_TEXT.InitializingStatus)
    end
end

-- Access stage: only reached when AccessConfig.Enabled == true and a Provider
-- function was supplied. Runs the provider in a deferred thread so CreateWindow
-- still returns synchronously even if the provider yields.
function LoadingController:_runAccess()
    local win = self.win
    if win.Destroyed then
        return
    end
    local provider = self.accessConfig.Provider
    if type(provider) ~= "function" then
        self:_beginStages()
        return
    end
    local token = self:_bumpToken()
    win._sequence = "loading"
    self.state = "access"
    self.error = nil
    self.retryHandler = nil
    self.finishing = nil
    self.access.Status = "verifying"
    self.access.Message = nil
    self.access.Attempt += 1
    local attempt = self.access.Attempt
    self:_presentCard()
    self:_applyAccessVisuals("verifying", nil)
    self:_startIndeterminate()
    local lib = self.lib
    task.defer(function()
        if not self:_alive(token) then
            return
        end
        local ok, result = xpcall(function()
            return provider({
                Window = win,
                Library = lib,
                Attempt = attempt,
            })
        end, function(err)
            return debug.traceback(tostring(err), 2)
        end)
        if not self:_alive(token) then
            return
        end
        local norm
        if ok then
            norm = MittensLoading.normalizeAccessResult(result)
        else
            warn("[MittensUI] Access provider error: " .. tostring(result))
            norm = {
                Status = "failed",
                Message = LOADING_TEXT.AccessFailedStatus,
                Retryable = true,
            }
        end
        self:_applyAccessResult(token, norm)
    end)
end

function LoadingController:_applyAccessResult(token: number, norm: any)
    self.access.Status = norm.Status
    self.access.Message = norm.Message
    if norm.Status == "granted" then
        self:_applyAccessVisuals("granted", norm.Message)
        self:_completeBar()
        task.delay(LOADING_TIMING.AccessGranted, function()
            if self:_alive(token) then
                self:_beginStages()
            end
        end)
        return
    end
    self:_applyAccessVisuals(norm.Status, norm.Message)
    self:_cancelSlide()
    self:_cancelProgressTween()
    self.barMode = "hidden"
    self.progress = nil
    self.ui.Fill.Size = UDim2.new(0, 0, 1, 0)
    self.ui.Percent.Visible = false
    if norm.Retryable == true then
        self:_showRetry(LOADING_TEXT.AccessRetry, function()
            self:_runAccess()
        end)
    else
        self.retryHandler = nil
        self.ui.Retry.Visible = false
    end
end

-- Staged loading: INITIALIZING -> LOADING -> READY -> reveal. All timers carry
-- the run token, so retries, manual completion, failures, or Destroy silence
-- stale callbacks instead of letting them overwrite newer state.
function LoadingController:_beginStages()
    local win = self.win
    if win.Destroyed then
        return
    end
    local token = self:_bumpToken()
    win._sequence = "loading"
    self.state = "initializing"
    self.error = nil
    self.retryHandler = nil
    self.finishing = nil
    self.progress = nil
    self:_presentCard()
    self.ui.Track.Visible = true
    self.ui.Retry.Visible = false
    self:_applyStageVisuals("initializing")
    self:_startIndeterminate()
    task.delay(LOADING_TIMING.Initializing, function()
        if not self:_alive(token) then
            return
        end
        self.state = "loading"
        self:_applyStageVisuals("loading")
        task.delay(LOADING_TIMING.Loading, function()
            if not self:_alive(token) then
                return
            end
            self:_enterReady(token)
        end)
    end)
end

function LoadingController:_enterReady(token: number)
    self.state = "ready"
    self:_applyStageVisuals("ready")
    self.ui.Track.Visible = true
    self.ui.Retry.Visible = false
    self:_completeBar()
    task.delay(LOADING_TIMING.Ready, function()
        if self:_alive(token) then
            self:_finish(token)
        end
    end)
end

function LoadingController:_finish(token: number)
    if self.win.Destroyed then
        return
    end
    if self.finishing ~= nil then
        return
    end
    self.finishing = token
    local ui = self.ui
    ui.CaptureFade()
    ui.FadeDriver.Value = 0
    local fade = TweenService:Create(
        ui.FadeDriver,
        TweenInfo.new(LOADING_TIMING.Fade, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
        { Value = 1 }
    )
    if self.win._maid then
        self.win._maid:Add(fade)
    end
    self.fadeTween = fade
    fade:Play()
    task.delay(LOADING_TIMING.Fade + 0.02, function()
        if self.win.Destroyed then
            return
        end
        if self.finishing ~= token then
            return
        end
        self.finishing = nil
        ui.Frame.Visible = false
        ui.RestoreFade()
        ui.FadeDriver.Value = 0
        self.completed = true
        self.barMode = "hidden"
        self.progress = nil
        self:_cancelSlide()
        self:_cancelProgressTween()
        self:_bumpToken()
        self:_completeReveal()
    end)
end

function LoadingController:_completeReveal()
    local win = self.win
    if win.Destroyed then
        return
    end
    win._sequence = "ready"
    if win.State ~= "regular" then
        -- Hide()/Minimize() was called while the card was up; respect it.
        if win._rootScale then
            win._rootScale.Scale = 1
        end
        return
    end
    local root = win._root
    if root then
        root.Visible = true
    end
    if win._rootScale then
        local pop = TweenService:Create(
            win._rootScale,
            TweenInfo.new(MOTION.Show, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
            { Scale = 1 }
        )
        if win._maid then
            win._maid:Add(pop)
        end
        pop:Play()
    end
    if type(win._maybeShowDiscord) == "function" then
        local ok, err = pcall(win._maybeShowDiscord, win)
        if not ok then
            warn("[MittensUI] Discord prompt error: " .. tostring(err))
        end
    end
end

function LoadingController:Start()
    if self.win.Destroyed or self.started then
        return
    end
    self.started = true
    if self.accessConfig.Enabled and type(self.accessConfig.Provider) == "function" then
        self:_runAccess()
    else
        self:_beginStages()
    end
end

function LoadingController:SetStatus(status: any, options: any?)
    if self.win.Destroyed or self.state == "idle" or self.completed then
        return
    end
    options = type(options) == "table" and options or {}
    if type(status) == "string" then
        self.ui.Status.Text = status
    end
    if type(options.Title) == "string" then
        self.ui.Title.Text = options.Title
    end
    if type(options.Caption) == "string" then
        self.ui.CaptionLabel.Text = options.Caption
        self.ui.CaptionLabel.Visible = options.Caption ~= ""
    end
    if options.Tone == "normal" or options.Tone == "success" or options.Tone == "error" then
        self:_setTone(options.Tone)
    end
end

function LoadingController:SetProgress(value: any)
    if self.win.Destroyed then
        return
    end
    if self.state == "idle" or self.completed or self.state == "error" or self.state == "ready" then
        return
    end
    if self.state == "access" and self.access.Status ~= "verifying" and self.access.Status ~= "granted" then
        return
    end
    if value == nil or value == true then
        self.progress = nil
        self.ui.Track.Visible = true
        self:_startIndeterminate()
        return
    end
    local n = tonumber(value)
    if n == nil then
        return
    end
    self.ui.Track.Visible = true
    self:_setDeterminate(n)
end

function LoadingController:Complete()
    if self.win.Destroyed or self.completed then
        return
    end
    if self.state == "initializing" or self.state == "loading" then
        local token = self:_bumpToken()
        self:_enterReady(token)
    elseif self.state == "ready" and self.finishing == nil then
        local token = self:_bumpToken()
        self:_finish(token)
    end
end

function LoadingController:Fail(message: any, options: any?)
    if self.win.Destroyed or self.completed then
        return
    end
    if self.state == "idle" then
        return
    end
    options = type(options) == "table" and options or {}
    self:_bumpToken()
    self.finishing = nil
    self:_cancelFade()
    self:_cancelSlide()
    self:_cancelProgressTween()
    self.barMode = "hidden"
    self.progress = nil
    self.state = "error"
    self.error = type(message) == "string" and message ~= "" and message or LOADING_TEXT.ErrorStatus
    local title = type(options.Title) == "string" and options.Title ~= "" and options.Title or LOADING_TEXT.ErrorTitle
    local ui = self.ui
    ui.Frame.Visible = true
    ui.RestoreFade()
    ui.CardScale.Scale = 1
    self:_setTone("error")
    self:_setTexts(title, self.error)
    ui.Track.Visible = false
    ui.Percent.Visible = false
    ui.Fill.Size = UDim2.new(0, 0, 1, 0)
    if options.Retry ~= false and options.Retryable ~= false then
        local label = type(options.RetryLabel) == "string" and options.RetryLabel ~= "" and options.RetryLabel or LOADING_TEXT.Retry
        local handler = type(options.Retry) == "function" and options.Retry or nil
        self:_showRetry(label, handler)
    else
        self.retryHandler = nil
        ui.Retry.Visible = false
    end
end

function LoadingController:Retry()
    if self.win.Destroyed then
        return
    end
    local retryable = self.state == "error"
        or (self.state == "access" and self.access.Status ~= "verifying" and self.access.Status ~= "granted")
    if not retryable then
        return
    end
    local handler = self.retryHandler
    if type(handler) == "function" then
        local ok, err = xpcall(handler, debug.traceback)
        if not ok then
            warn("[MittensUI] Loading retry failed: " .. tostring(err))
        end
    else
        self:_beginStages()
    end
end

function LoadingController:AccessSnapshot()
    return {
        Enabled = self.accessConfig.Enabled == true,
        Status = self.access.Status,
        Message = self.access.Message,
        Attempt = self.access.Attempt,
    }
end

function LoadingController:Snapshot()
    local ui = self.ui
    return {
        State = self.state,
        Title = ui.Title.Text,
        Status = ui.Status.Text,
        Caption = ui.CaptionLabel.Visible and ui.CaptionLabel.Text or "",
        Progress = self.progress,
        Tone = ui._tone,
        Error = self.error,
        Access = self:AccessSnapshot(),
    }
end

--==================================================================================
-- Public Window loading/access surface
--==================================================================================

local function loadingControllerOf(self: any): any
    if type(self) ~= "table" or self.Destroyed then
        return nil
    end
    local controller = self._loadingController
    if type(controller) ~= "table" then
        return nil
    end
    return controller
end

-- Updates the dynamic status line. Optional second argument:
-- { Title = string, Caption = string, Tone = "normal" | "success" | "error" }.
function Window:SetLoadingStatus(status: any, options: any?)
    local controller = loadingControllerOf(self)
    if controller then
        controller:SetStatus(status, options)
    end
end

-- Real progress only: number 0..1 = determinate (clamped), nil/true = indeterminate.
function Window:SetLoadingProgress(value: any)
    local controller = loadingControllerOf(self)
    if controller then
        controller:SetProgress(value)
    end
end

-- Snapshot: { State, Title, Status, Caption, Progress, Tone, Error, Access }.
function Window:GetLoadingState()
    local controller = loadingControllerOf(self)
    if controller then
        return controller:Snapshot()
    end
    return nil
end

-- Access snapshot: { Enabled, Status, Message, Attempt }.
function Window:GetAccessState()
    local controller = loadingControllerOf(self)
    if controller then
        return controller:AccessSnapshot()
    end
    return nil
end

-- Jumps straight to READY and reveals the interface.
function Window:CompleteLoading()
    local controller = loadingControllerOf(self)
    if controller then
        controller:Complete()
    end
end

-- Shows the ERROR state with a readable message. options = { Title, Retry = fn, RetryLabel }.
function Window:FailLoading(message: any, options: any?)
    local controller = loadingControllerOf(self)
    if controller then
        controller:Fail(message, options)
    end
end

-- Re-runs the active retry handler (or restarts loading when none is set).
function Window:RetryLoading()
    local controller = loadingControllerOf(self)
    if controller then
        controller:Retry()
    end
end

end
