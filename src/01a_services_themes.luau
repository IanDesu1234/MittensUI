--==================================================================================
-- Services
--==================================================================================

local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local RunService = game:GetService("RunService")

-- Typography — four FontFace tokens (Ubuntu family, Oasis parity §5). Every text
-- object assigns FontFace = FONT*; TextService measurement uses FONT_ENUM.
--   FONT      body, paragraphs, inputs, notification content, footer (Ubuntu Regular)
--   FONT_MED  card labels, tab labels, buttons, chips, captions  (Ubuntu Medium)
--   FONT_BOLD window name, loading/page titles, section headers, card titles (Ubuntu SemiBold)
--   FONT_CODE numeric readouts, console lines, keybind names, key-gate input (Roboto Mono)
local UBUNTU_FAMILY = "rbxasset://fonts/families/Ubuntu.json"
local MONO_FAMILY = "rbxasset://fonts/families/RobotoMono.json"
local FONT = Font.new(UBUNTU_FAMILY, Enum.FontWeight.Regular, Enum.FontStyle.Normal)
local FONT_MED = Font.new(UBUNTU_FAMILY, Enum.FontWeight.Medium, Enum.FontStyle.Normal)
local FONT_BOLD = Font.new(UBUNTU_FAMILY, Enum.FontWeight.SemiBold, Enum.FontStyle.Normal)
local FONT_CODE = Font.new(MONO_FAMILY, Enum.FontWeight.Regular, Enum.FontStyle.Normal)
-- Enum equivalents purely for TextService:GetTextSize (it takes Enum.Font, not Font).
local FONT_ENUM = {
    FONT = Enum.Font.Ubuntu,
    FONT_MED = Enum.Font.Ubuntu,
    FONT_BOLD = Enum.Font.Ubuntu,
    FONT_CODE = Enum.Font.RobotoMono,
}

-- Resolved theme shape after normalizeTheme(): every field present and typed.
-- WindowTransparency and Radius are style tokens carried with the theme.
type Theme = {
    Name: string,
    Background: Color3,
    BackgroundAlt: Color3,
    Surface: Color3,
    Elevated: Color3,
    Interactive: Color3,
    Input: Color3,
    Text: Color3,
    SubText: Color3,
    Accent: Color3,
    AccentAlt: Color3,
    OnAccent: Color3,
    Knob: Color3,
    Stroke: Color3,
    StrokeTransparency: number,
    Danger: Color3,
    Success: Color3,
    Warning: Color3,
    Shadow: Color3,
    WindowTransparency: number,
    Radius: number,
}

-- Theme keys accepted from overrides, custom tables and config files (§4).
-- Colour keys take Color3; numeric keys are clamped by the engine.
local THEME_COLOR_KEYS = {
    "Background",
    "BackgroundAlt",
    "Surface",
    "Elevated",
    "Interactive",
    "Input",
    "Text",
    "SubText",
    "Accent",
    "AccentAlt",
    "OnAccent",
    "Knob",
    "Stroke",
    "Danger",
    "Success",
    "Warning",
    "Shadow",
}
local THEME_COLOR_SET: { [string]: boolean } = {}
for _, key in ipairs(THEME_COLOR_KEYS) do
    THEME_COLOR_SET[key] = true
end
-- key -> { min, max, fallback }
local THEME_NUMBER_KEYS: { [string]: { number } } = {
    Radius = { 2, 18, 8 },
    WindowTransparency = { 0, 0.6, 0 },
    StrokeTransparency = { 0, 1, 0.88 },
}

-- Type scale (px, §5). Named so builders stop typing size literals.
local TEXT_SIZE = {
    LoadingTitle = 21,
    PageTitle = 16,
    Title = 14,
    Control = 13,
    Body = 13,
    Section = 12,
    Tab = 12,
    Caption = 11,
    Footer = 10,
}

-- Opacity tokens (§6.4). Used for disabled, hint and wash states.
local OPACITY = {
    Disabled = 0.45,
    Hint = 0.6,
    Focus = 0.2,
    HairlineHoverDelta = 0.08,
}

-- Component metrics (§6.1). Builders read sizes from here instead of literals.
local METRICS = {
    Row = 44,
    CardHeader = 38,
    Button = 34,
    SidebarRow = 34,
    IconButton = 28,
    Chip = 24,
    SearchWidth = 190,
    SearchHeight = 28,
    ToggleWidth = 34,
    ToggleHeight = 18,
    ToggleKnob = 12,
    ToggleInset = 3,
    HeaderTitleX = 10,
    RowLabelX = 12,
    RowRightX = -12,
}

--==================================================================================
-- Constants
--==================================================================================

local CONFIG_SCHEMA_VERSION = 3
-- Oasis parity geometry (OasisUI components/Window.lua, Page.lua, Module.lua).
local WINDOW_WIDTH = 780
local WINDOW_HEIGHT = 520
local WINDOW_MIN_WIDTH = 560
local WINDOW_MIN_HEIGHT = 380
local SIDEBAR_WIDTH = 164
local TOPBAR_HEIGHT = 50
local PAGE_HEADER_HEIGHT = 12
local ELEMENT_GAP = 6

-- Card grid (Oasis module cards: 2 columns, 10px gap, 1/6/14/1 column padding).
local CARD_HEADER_HEIGHT = METRICS.CardHeader
local CARD_GAP = 10
local CARD_PAD_X = 12
local CARD_PAD_BOTTOM = 12
local CARD_PLACEHOLDER_HEIGHT = METRICS.Row
local CARD_OPTIONS_PAD_TOP = 2
local CARD_OPTIONS_GAP = 9
local FLOAT_WIDTH = 260
local FLOAT_MIN_WIDTH = 180
local FLOAT_MAX_WIDTH = 560
local FLOAT_GRIP = 14
local FLOAT_SNAP_DIST = 14
local FLOAT_EDGE = 8
local FLOAT_HEADER_HEIGHT = 34
local FLOAT_PAD = 10
-- Oasis pages are always two columns; the 3-col / 1-col breakpoints are disabled.
local COLUMN_3_MIN_WIDTH = 1e9
local COLUMN_1_MAX_WIDTH = 0
local COMPACT_WIDTH = 680
local SIDEBAR_COMPACT_WIDTH = 56
local WINDOW_MARGIN = 12
local WINDOW_FIT_MIN_WIDTH = 320
local WINDOW_FIT_MIN_HEIGHT = 280
local WINDOW_RESIZE_GRIP = 8
local SUBTAB_HEIGHT = 30
local SUBTAB_PAGE_OFFSET = 38
local SEARCH_DEBOUNCE = 0.05

-- Oasis surface-tint constants (tokens, not colours).
local SURFACE_TRANSPARENCY = 0.30
local ELEVATED_TRANSPARENCY = 0.15
local WINDOW_TRANSPARENCY = 0.06

-- Spacing (Oasis 4-pt-ish scale).
local SPACE_1 = 4
local SPACE_2 = 8
local SPACE_3 = 12
local SPACE_4 = 16
local SPACE_5 = 20

-- Radius scale (Oasis: micro 4-5, chip/field/element 6-8, panel/window 12).
local R_MICRO = 4
local R_CHIP = 6
local R_CARD = 8
local R_PANEL = 12
local R_SHEET = 12
local R_WINDOW = 12

-- Notification geometry (Oasis: 300px wide, 14px corner inset, 8px gap).
local NOTIFY_WIDTH = 300
local NOTIFY_GAP = 8
local NOTIFY_EDGE = 14

-- Motion (§9), Oasis parity timings in seconds. Quint Out unless noted.
local MOTION = {
    Show = 0.30,
    Hover = 0.18,
    Press = 0.08,
    Release = 0.14,
    PageFade = 0.30,
    ToastIn = 0.45,
    ToastOut = 0.35,
    Collapse = 0.28,
    Reorder = 0.20,
    SubTab = 0.18,
    Float = 0.25,
    Snap = 0.14,
    SubTabFade = 0.15,
}
-- One tween profile for every layout/float motion in the library (Quint Out).
local EASE_MOTION = TweenInfo.new(MOTION.Reorder, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local EASE_SNAP = TweenInfo.new(MOTION.Snap, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local EASE_COLLAPSE = TweenInfo.new(MOTION.Collapse, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local PRESS_SCALE = 0.985
local DEFAULT_CONFIG_FOLDER = "RayfieldConfigs"
local DEFAULT_CONFIG_FILE = "Config.json"
local DEFAULT_KEY_FILE = "RayfieldKey.txt"
local DISCORD_REMEMBER_FILE = "DiscordRemembered.txt"
local VALID_INPUT = {
    [Enum.UserInputType.MouseButton1] = true,
    [Enum.UserInputType.MouseButton2] = true,
    [Enum.UserInputType.MouseButton3] = true,
    [Enum.UserInputType.Touch] = true,
}

--==================================================================================
-- Generic helpers
--==================================================================================

local function safeCall(fn, ...)
    if type(fn) ~= "function" then
        return
    end
    local args = table.pack(...)
    task.spawn(function()
        local ok, err = xpcall(function()
            fn(table.unpack(args, 1, args.n))
        end, debug.traceback)
        if not ok then
            warn(`[OllieUI] callback error: {tostring(err)}`)
        end
    end)
end

local function randomName(): string
    local parts = {}
    for i = 1, 8 do
        parts[i] = string.format("%x", math.random(0, 15))
    end
    return "r" .. table.concat(parts)
end

local function resolveGuiParent(): Instance
    if type(gethui) == "function" then
        local ok, hui = pcall(gethui)
        if ok and typeof(hui) == "Instance" then
            local readable, _ = pcall(function()
                return hui:GetChildren()
            end)
            if readable then
                return hui
            end
        end
    end
    -- Studio scripts cannot reliably parent into CoreGui; go straight to PlayerGui there.
    local okRun, isStudio = pcall(function()
        return RunService:IsStudio()
    end)
    if not (okRun and isStudio) then
        local ok, cg = pcall(function()
            return game:GetService("CoreGui")
        end)
        if ok and typeof(cg) == "Instance" then
            local readable, _ = pcall(function()
                return cg:GetChildren()
            end)
            if readable then
                return cg
            end
        end
    end
    local ok2, pg = pcall(function()
        return Players.LocalPlayer:WaitForChild("PlayerGui", 5)
    end)
    if ok2 and typeof(pg) == "Instance" then
        return pg
    end
    error("[OllieUI] No valid GUI parent available")
end

--==================================================================================
-- Executor API guards
--==================================================================================

local function hasFileApi(): boolean
    return type(writefile) == "function" and type(readfile) == "function"
end

local function ensureFolder(folder: string): boolean
    if type(isfolder) == "function" then
        local ok, exists = pcall(isfolder, folder)
        if ok and exists then
            return true
        end
    end
    if type(makefolder) == "function" then
        local ok = pcall(makefolder, folder)
        return ok
    end
    return false
end

local function fileExists(path: string): boolean
    if type(isfile) ~= "function" then
        return false
    end
    local ok, res = pcall(isfile, path)
    return ok and res == true
end

local function readFileSafe(path: string): (boolean, string?)
    if type(readfile) ~= "function" then
        return false, nil
    end
    local ok, res = pcall(readfile, path)
    if ok and type(res) == "string" then
        return true, res
    end
    return false, nil
end

local function writeFileSafe(path: string, content: string): boolean
    if type(writefile) ~= "function" then
        return false
    end
    local ok = pcall(writefile, path, content)
    return ok
end

local function deleteFileSafe(path: string): boolean
    if type(delfile) ~= "function" then
        return false
    end
    local ok = pcall(delfile, path)
    return ok
end

local function writeFileAtomic(path: string, content: string): boolean
    if type(writefile) ~= "function" then
        return false
    end
    local tmp = `{path}.{string.format("%x", math.random(0, 16 ^ 6))}.tmp`
    if not writeFileSafe(tmp, content) then
        return writeFileSafe(path, content)
    end
    if type(renamefile) == "function" then
        local ok = pcall(renamefile, tmp, path)
        if ok then
            return true
        end
        if fileExists(path) then
            deleteFileSafe(path)
        end
        local ok2 = pcall(renamefile, tmp, path)
        if ok2 then
            return true
        end
    end
    local ok = writeFileSafe(path, content)
    deleteFileSafe(tmp)
    return ok
end

local function copyToClipboard(text: string): boolean
    if type(setclipboard) == "function" then
        local ok = pcall(setclipboard, text)
        if ok then
            return true
        end
    end
    if type(toclipboard) == "function" then
        local ok = pcall(toclipboard, text)
        if ok then
            return true
        end
    end
    return false
end

local function httpGet(url: string): (boolean, string)
    if type(request) == "function" then
        local ok, res = pcall(request, { Url = url, Method = "GET" })
        if ok then
            if type(res) == "table" and type(res.Body) == "string" then
                return true, res.Body
            elseif type(res) == "string" then
                return true, res
            end
        end
    end
    if type(http_request) == "function" then
        local ok, res = pcall(http_request, { Url = url, Method = "GET" })
        if ok then
            if type(res) == "table" and type(res.Body) == "string" then
                return true, res.Body
            elseif type(res) == "string" then
                return true, res
            end
        end
    end
    if type(httpget) == "function" then
        local ok, res = pcall(httpget, { Url = url, Method = "GET" })
        if ok and type(res) == "string" then
            return true, res
        end
    end
    local ok, res = pcall(function()
        return (game :: any):HttpGet(url)
    end)
    if ok and type(res) == "string" then
        return true, res
    end
    return false, "no HTTP API available"
end

--==================================================================================
-- Maid: tracks connections, instances, tweens, threads and plain cleanups
--==================================================================================

local Maid = {}
Maid.__index = Maid

function Maid.new()
    return setmetatable({ _tasks = {}, _destroyed = false }, Maid)
end

function Maid:Add(item: any)
    if item == nil then
        return item
    end
    -- While an element builder is running its window maid forwards every add
    -- into a per-element scope, so Destroy() can release connections, theme
    -- bindings and listeners without waiting for the whole window to close.
    local capture = self._capture
    if capture ~= nil then
        return capture:Add(item)
    end
    if self._destroyed then
        -- Late additions to a dead owner are released immediately.
        self:_release(item)
        return item
    end
    self._tasks[#self._tasks + 1] = item
    return item
end

function Maid:AddCleanup(fn: () -> ())
    return self:Add(fn)
end

function Maid:_release(item: any)
    local kind = typeof(item)
    if kind == "RBXScriptConnection" then
        pcall(item.Disconnect, item)
    elseif kind == "Tween" then
        pcall(item.Cancel, item)
    elseif kind == "Instance" then
        pcall(item.Destroy, item)
    elseif kind == "thread" then
        pcall(task.cancel, item)
    elseif type(item) == "function" then
        local ok, err = pcall(item)
        if not ok then
            warn(`[OllieUI] cleanup error: {tostring(err)}`)
        end
    elseif type(item) == "table" then
        if type(item.Cancel) == "function" then
            pcall(item.Cancel, item)
        elseif type(item.Destroy) == "function" then
            pcall(item.Destroy, item)
        end
    end
end

function Maid:DoCleaning()
    local tasks = self._tasks
    self._tasks = {}
    for i = #tasks, 1, -1 do
        self:_release(tasks[i])
    end
end

function Maid:Destroy()
    self._destroyed = true
    self:DoCleaning()
end

--==================================================================================
-- Colour math (WCAG 2.1 relative luminance + contrast)
--==================================================================================

local function colorLuminance(c: Color3): number
    local function linear(v: number): number
        return if v <= 0.04045 then v / 12.92 else ((v + 0.055) / 1.055) ^ 2.4
    end
    return 0.2126 * linear(c.R) + 0.7152 * linear(c.G) + 0.0722 * linear(c.B)
end

local function contrastRatio(a: Color3, b: Color3): number
    local la, lb = colorLuminance(a), colorLuminance(b)
    local hi, lo = math.max(la, lb), math.min(la, lb)
    return (hi + 0.05) / (lo + 0.05)
end

-- Picks whichever of the two inks reads better on `background`.
local function readableInk(background: Color3, light: Color3?, dark: Color3?): Color3
    local l = light or Color3.fromRGB(255, 255, 255)
    local d = dark or Color3.fromRGB(12, 12, 14)
    return if contrastRatio(background, d) >= contrastRatio(background, l) then d else l
end

-- Blends `fg` toward the better contrasting of `toward` and the readable ink
-- for `bg`, only as far as needed to clear `floor` against `bg`.
local function ensureContrast(fg: Color3, bg: Color3, floor: number, toward: Color3): Color3
    if contrastRatio(fg, bg) >= floor then
        return fg
    end
    local target = toward
    if contrastRatio(toward, bg) < contrastRatio(readableInk(bg), bg) then
        target = readableInk(bg)
    end
    local lo, hi = 0, 1
    for _ = 1, 8 do
        local mid = (lo + hi) * 0.5
        if contrastRatio(fg:Lerp(target, mid), bg) >= floor then
            hi = mid
        else
            lo = mid
        end
    end
    return fg:Lerp(target, hi)
end

-- Direction a surface tier should step for the given base surface.
local function surfaceLift(surface: Color3): Color3
    return if colorLuminance(surface) < 0.35 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(0, 0, 0)
end

--==================================================================================
-- Theme definitions
--==================================================================================

-- Sapphire Edition palettes (§4). Every palette carries the full semantic set:
-- surfaces, ink, accent + on-accent, stroke, and status colours (Danger/Success/
-- Warning). Style tokens WindowTransparency/Radius are added by normalizeTheme.
--   Default   — "Sapphire" deep navy-black + royal blue
--   Slate     — "Obsidian" greyscale graphite + silver
--   Light     — "Paper"    cool white + cobalt
--   Amethyst  — violet-black + electric lilac
--   Ember     — charred brown-black + molten orange
--   Emerald   — forest-black + jade
--   Crimson   — wine-black + rose red
--   Nord      — polar slate + ice cyan
--   Mocha     — espresso + latte gold
--   Sunset    — dusk plum + pink-coral
--   Cream     — warm paper + burnt amber (light)
local Themes: { [string]: any } = {
    Default = {
        Name = "Default",
        Background = Color3.fromRGB(6, 6, 9),
        BackgroundAlt = Color3.fromRGB(36, 38, 46),
        Surface = Color3.fromRGB(12, 12, 16),
        Elevated = Color3.fromRGB(24, 25, 32),
        Interactive = Color3.fromRGB(33, 34, 43),
        Input = Color3.fromRGB(17, 18, 24),
        Text = Color3.fromRGB(232, 233, 240),
        SubText = Color3.fromRGB(152, 154, 168),
        Accent = Color3.fromRGB(78, 132, 255),
        AccentAlt = Color3.fromRGB(140, 205, 255),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(88, 92, 110),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(236, 88, 88),
        Success = Color3.fromRGB(74, 200, 122),
        Warning = Color3.fromRGB(244, 182, 62),
        Divider = Color3.fromRGB(52, 54, 66),
        SurfaceHover = Color3.fromRGB(20, 20, 26),
        TextMuted = Color3.fromRGB(98, 100, 114),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Slate = {
        Name = "Slate",
        Background = Color3.fromRGB(5, 5, 6),
        BackgroundAlt = Color3.fromRGB(48, 48, 52),
        Surface = Color3.fromRGB(11, 11, 12),
        Elevated = Color3.fromRGB(24, 24, 27),
        Interactive = Color3.fromRGB(34, 34, 38),
        Input = Color3.fromRGB(20, 20, 22),
        Text = Color3.fromRGB(232, 233, 240),
        SubText = Color3.fromRGB(152, 154, 168),
        Accent = Color3.fromRGB(222, 222, 228),
        AccentAlt = Color3.fromRGB(120, 120, 130),
        OnAccent = Color3.fromRGB(12, 12, 14),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(92, 92, 100),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(236, 88, 88),
        Success = Color3.fromRGB(74, 200, 122),
        Warning = Color3.fromRGB(244, 182, 62),
        Divider = Color3.fromRGB(55, 55, 60),
        SurfaceHover = Color3.fromRGB(20, 20, 22),
        TextMuted = Color3.fromRGB(98, 100, 110),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Light = {
        Name = "Light",
        Background = Color3.fromRGB(238, 240, 245),
        BackgroundAlt = Color3.fromRGB(255, 255, 255),
        Surface = Color3.fromRGB(255, 255, 255),
        Elevated = Color3.fromRGB(236, 238, 244),
        Interactive = Color3.fromRGB(226, 229, 238),
        Input = Color3.fromRGB(244, 246, 250),
        Text = Color3.fromRGB(24, 26, 34),
        SubText = Color3.fromRGB(92, 98, 116),
        Accent = Color3.fromRGB(52, 104, 242),
        AccentAlt = Color3.fromRGB(116, 168, 255),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(176, 182, 198),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(189, 52, 52),
        Success = Color3.fromRGB(20, 118, 68),
        Warning = Color3.fromRGB(138, 90, 0),
        Divider = Color3.fromRGB(214, 218, 228),
        SurfaceHover = Color3.fromRGB(246, 247, 251),
        TextMuted = Color3.fromRGB(146, 152, 168),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Amethyst = {
        Name = "Amethyst",
        Background = Color3.fromRGB(9, 7, 15),
        BackgroundAlt = Color3.fromRGB(34, 28, 52),
        Surface = Color3.fromRGB(15, 12, 24),
        Elevated = Color3.fromRGB(27, 22, 42),
        Interactive = Color3.fromRGB(38, 32, 56),
        Input = Color3.fromRGB(20, 17, 31),
        Text = Color3.fromRGB(234, 230, 246),
        SubText = Color3.fromRGB(164, 154, 188),
        Accent = Color3.fromRGB(154, 110, 255),
        AccentAlt = Color3.fromRGB(196, 162, 255),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(92, 82, 126),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(240, 92, 118),
        Success = Color3.fromRGB(72, 200, 146),
        Warning = Color3.fromRGB(246, 190, 84),
        Divider = Color3.fromRGB(48, 42, 66),
        SurfaceHover = Color3.fromRGB(22, 18, 34),
        TextMuted = Color3.fromRGB(120, 112, 144),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Ember = {
        Name = "Ember",
        Background = Color3.fromRGB(12, 8, 7),
        BackgroundAlt = Color3.fromRGB(48, 34, 28),
        Surface = Color3.fromRGB(20, 14, 12),
        Elevated = Color3.fromRGB(34, 24, 20),
        Interactive = Color3.fromRGB(46, 34, 28),
        Input = Color3.fromRGB(26, 19, 16),
        Text = Color3.fromRGB(244, 232, 224),
        SubText = Color3.fromRGB(184, 158, 144),
        Accent = Color3.fromRGB(255, 122, 54),
        AccentAlt = Color3.fromRGB(255, 164, 104),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(112, 86, 72),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(240, 86, 86),
        Success = Color3.fromRGB(94, 200, 124),
        Warning = Color3.fromRGB(250, 192, 76),
        Divider = Color3.fromRGB(60, 44, 36),
        SurfaceHover = Color3.fromRGB(28, 20, 17),
        TextMuted = Color3.fromRGB(126, 106, 96),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Emerald = {
        Name = "Emerald",
        Background = Color3.fromRGB(6, 12, 10),
        BackgroundAlt = Color3.fromRGB(30, 52, 42),
        Surface = Color3.fromRGB(11, 19, 16),
        Elevated = Color3.fromRGB(20, 34, 28),
        Interactive = Color3.fromRGB(28, 48, 39),
        Input = Color3.fromRGB(15, 25, 21),
        Text = Color3.fromRGB(226, 242, 234),
        SubText = Color3.fromRGB(146, 174, 160),
        Accent = Color3.fromRGB(44, 196, 124),
        AccentAlt = Color3.fromRGB(98, 228, 162),
        OnAccent = Color3.fromRGB(10, 20, 15),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(72, 110, 94),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(238, 94, 94),
        Success = Color3.fromRGB(92, 214, 142),
        Warning = Color3.fromRGB(242, 190, 80),
        Divider = Color3.fromRGB(36, 58, 48),
        SurfaceHover = Color3.fromRGB(16, 27, 23),
        TextMuted = Color3.fromRGB(104, 128, 116),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Crimson = {
        Name = "Crimson",
        Background = Color3.fromRGB(10, 6, 8),
        BackgroundAlt = Color3.fromRGB(52, 32, 38),
        Surface = Color3.fromRGB(17, 11, 14),
        Elevated = Color3.fromRGB(29, 19, 24),
        Interactive = Color3.fromRGB(42, 28, 34),
        Input = Color3.fromRGB(23, 15, 19),
        Text = Color3.fromRGB(244, 228, 232),
        SubText = Color3.fromRGB(184, 152, 160),
        Accent = Color3.fromRGB(236, 74, 106),
        AccentAlt = Color3.fromRGB(255, 128, 150),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(110, 76, 86),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(246, 96, 96),
        Success = Color3.fromRGB(76, 198, 140),
        Warning = Color3.fromRGB(246, 186, 86),
        Divider = Color3.fromRGB(54, 36, 43),
        SurfaceHover = Color3.fromRGB(24, 16, 20),
        TextMuted = Color3.fromRGB(128, 104, 112),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Nord = {
        Name = "Nord",
        Background = Color3.fromRGB(11, 15, 20),
        BackgroundAlt = Color3.fromRGB(54, 66, 80),
        Surface = Color3.fromRGB(18, 23, 29),
        Elevated = Color3.fromRGB(30, 38, 47),
        Interactive = Color3.fromRGB(42, 52, 63),
        Input = Color3.fromRGB(23, 29, 36),
        Text = Color3.fromRGB(230, 238, 246),
        SubText = Color3.fromRGB(154, 170, 186),
        Accent = Color3.fromRGB(102, 196, 226),
        AccentAlt = Color3.fromRGB(150, 222, 245),
        OnAccent = Color3.fromRGB(12, 20, 26),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(88, 104, 120),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(236, 96, 112),
        Success = Color3.fromRGB(88, 204, 154),
        Warning = Color3.fromRGB(240, 192, 92),
        Divider = Color3.fromRGB(52, 66, 80),
        SurfaceHover = Color3.fromRGB(25, 32, 40),
        TextMuted = Color3.fromRGB(112, 128, 144),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Mocha = {
        Name = "Mocha",
        Background = Color3.fromRGB(11, 9, 7),
        BackgroundAlt = Color3.fromRGB(58, 46, 36),
        Surface = Color3.fromRGB(19, 15, 12),
        Elevated = Color3.fromRGB(32, 25, 20),
        Interactive = Color3.fromRGB(46, 36, 29),
        Input = Color3.fromRGB(25, 20, 16),
        Text = Color3.fromRGB(242, 232, 220),
        SubText = Color3.fromRGB(186, 166, 146),
        Accent = Color3.fromRGB(216, 164, 96),
        AccentAlt = Color3.fromRGB(240, 198, 138),
        OnAccent = Color3.fromRGB(24, 16, 10),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(112, 94, 78),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(238, 92, 88),
        Success = Color3.fromRGB(90, 196, 132),
        Warning = Color3.fromRGB(240, 190, 86),
        Divider = Color3.fromRGB(60, 48, 38),
        SurfaceHover = Color3.fromRGB(27, 21, 17),
        TextMuted = Color3.fromRGB(128, 110, 94),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Sunset = {
        Name = "Sunset",
        Background = Color3.fromRGB(11, 7, 15),
        BackgroundAlt = Color3.fromRGB(54, 38, 68),
        Surface = Color3.fromRGB(17, 12, 23),
        Elevated = Color3.fromRGB(29, 20, 38),
        Interactive = Color3.fromRGB(43, 30, 54),
        Input = Color3.fromRGB(23, 16, 31),
        Text = Color3.fromRGB(242, 230, 246),
        SubText = Color3.fromRGB(180, 156, 190),
        Accent = Color3.fromRGB(246, 104, 176),
        AccentAlt = Color3.fromRGB(255, 154, 206),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(110, 82, 124),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(244, 94, 104),
        Success = Color3.fromRGB(80, 200, 146),
        Warning = Color3.fromRGB(246, 190, 90),
        Divider = Color3.fromRGB(54, 40, 68),
        SurfaceHover = Color3.fromRGB(24, 17, 32),
        TextMuted = Color3.fromRGB(126, 108, 138),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Cream = {
        Name = "Cream",
        Background = Color3.fromRGB(246, 240, 230),
        BackgroundAlt = Color3.fromRGB(255, 255, 255),
        Surface = Color3.fromRGB(255, 250, 242),
        Elevated = Color3.fromRGB(238, 230, 218),
        Interactive = Color3.fromRGB(228, 218, 204),
        Input = Color3.fromRGB(250, 245, 236),
        Text = Color3.fromRGB(38, 32, 26),
        SubText = Color3.fromRGB(104, 92, 80),
        Accent = Color3.fromRGB(148, 78, 20),
        AccentAlt = Color3.fromRGB(196, 120, 58),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(196, 184, 166),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(178, 46, 44),
        Success = Color3.fromRGB(20, 116, 66),
        Warning = Color3.fromRGB(132, 86, 6),
        Divider = Color3.fromRGB(220, 210, 194),
        SurfaceHover = Color3.fromRGB(249, 243, 234),
        TextMuted = Color3.fromRGB(146, 134, 118),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
}
