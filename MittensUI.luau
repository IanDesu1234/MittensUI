--!nonstrict
--[[
    MittensUI / OllieUI — Oasis-inspired Modular UI Library (v3)
    Single-file Luau for Roblox client executors and Roblox Studio.
    Built from src/ fragments by tools/build_lib.py — edit fragments, then build.

    Public surface (Rayfield-compatible, unchanged):
      Library:CreateWindow(options)        -> Window
      Window:CreateTab(name, icon)         -> Tab
      Tab:Create<Element>(options)         -> Element      (legacy: auto card)
      Library:Notify(options)              -> Notification
      Library:ChangeTheme(name|table)      -> boolean
      Library:SaveConfiguration()          -> boolean
      Library:LoadConfiguration()          -> boolean
      Library:Destroy()
      Library.Flags[flag]
      Library.Themes.Default / .Slate / .Light

    New modular surface (OasisUI-inspired architecture):
      Tab:CreateSubTab(name, icon)         -> SubTab (own card grid + pill strip)
      Tab:CreateCard(title, opts)          -> ModuleCard (also SubTab:CreateCard)
      Tab:SetDefaultSubTabTitle(title)     -> names the tab-level card grid
      ModuleCard:Create<Element>(options)  -> Element      (same builders as Tab)
      ModuleCard:SetTitle / SetCollapsed / SetFavorite / PopOut / Dock / Destroy
      Window:SelectTab / SelectFavorites / SelectSettings / SetSearch / Resize
      Window.Config                        -> ConfigManager (named profiles)
      Window.ThemeEditor                   -> live theme editor state

    Architecture:
      ModuleCard      self-contained card: header (title, collapse, star, pop-out)
                      + body of element cards; draggable by header.
      ColumnLayout    responsive 2/3-column masonry per page; card heights are
                      measured from live body size; drag/drop reorders with a
                      hairline drop indicator and tweened snap.
      SubTab          named pill-strip page inside a Tab, each with its own grid.
      Favorites       sidebar view that adopts every starred card (live controls).
      FloatingPanel   draggable HUD panel on the shared GUI layer that holds a
                      detached ModuleCard; stays visible while the main window
                      is hidden or minimized; dock button returns it home.
      ThemeEditor     live accent/background/surface/border/text pickers,
                      background transparency + corner radius sliders, presets.
      ConfigManager   schema-3 Config.json profiles: flags, favorites, layout
                      (column assignment + card order), collapsed state, theme
                      customization, floating panel positions, active views.

    Code standards: Maid-tracked teardown, task.* scheduling, guarded executor
    globals (type(...) == "function"), type annotations on public functions,
    TweenService motion (Quint/Quart Out, 0.14–0.22 s).
]]

--==================================================================================
-- Services
--==================================================================================

local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local RunService = game:GetService("RunService")

-- Typography — four font tokens (§5). Nothing else in this file assigns Enum.Font.
--   FONT      body, paragraphs, inputs, notification content, footer
--   FONT_MED  card labels, tab labels, buttons, chips, captions
--   FONT_BOLD window name, loading/page titles, section headers, card titles, toast title
--   FONT_CODE numeric readouts, console lines, keybind names, key-gate input
local FONT = Enum.Font.Gotham
local FONT_MED = Enum.Font.GothamMedium
local FONT_BOLD = Enum.Font.GothamBold
local FONT_CODE = Enum.Font.Code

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
local WINDOW_WIDTH = 920
local WINDOW_HEIGHT = 580
local WINDOW_MIN_WIDTH = 660
local WINDOW_MIN_HEIGHT = 420
local SIDEBAR_WIDTH = 168
local TOPBAR_HEIGHT = 52
local PAGE_HEADER_HEIGHT = 54
local ELEMENT_GAP = 8

-- Card grid (Oasis-inspired module cards inside tabs and sub-tabs).
local CARD_HEADER_HEIGHT = METRICS.CardHeader
local CARD_GAP = 12
local CARD_PAD_X = 8
local CARD_PAD_BOTTOM = 8
local CARD_PLACEHOLDER_HEIGHT = METRICS.Row
local FLOAT_WIDTH = 288
local FLOAT_MIN_WIDTH = 220
local FLOAT_MAX_WIDTH = 560
local FLOAT_GRIP = 14
local FLOAT_SNAP_DIST = 14
local FLOAT_EDGE = 8
local FLOAT_HEADER_HEIGHT = 32
local FLOAT_PAD = 6
local COLUMN_3_MIN_WIDTH = 820
-- Stage 5B responsive thresholds: single-column content, compact sidebar rail,
-- and the minimum window size used by fit-to-viewport and resize handles.
local COLUMN_1_MAX_WIDTH = 520
local COMPACT_WIDTH = 760
local SIDEBAR_COMPACT_WIDTH = 56
local WINDOW_MARGIN = 12
local WINDOW_FIT_MIN_WIDTH = 320
local WINDOW_FIT_MIN_HEIGHT = 280
local WINDOW_RESIZE_GRIP = 8
local SUBTAB_HEIGHT = 44
local SEARCH_DEBOUNCE = 0.05

-- Spacing scale (4-pt grid, §6.1).
local SPACE_1 = 4
local SPACE_2 = 8
local SPACE_3 = 12
local SPACE_4 = 16
local SPACE_5 = 20

-- Radius scale (§6.2). These are the only corner radii the file is allowed to use.
local R_MICRO = 3
local R_CHIP = 6
local R_CARD = 8
local R_PANEL = 12
local R_SHEET = 14

-- Notification geometry (§7.2).
local NOTIFY_WIDTH = 320
local NOTIFY_GAP = 8
local NOTIFY_EDGE = 16

-- Motion (§9). Durations in seconds; Quart Out unless noted.
local MOTION = {
    Show = 0.18,
    Hover = 0.08,
    Press = 0.08,
    Release = 0.10,
    PageFade = 0.10,
    ToastIn = 0.35,
    ToastOut = 0.22,
    Collapse = 0.20,
    Reorder = 0.20,
    SubTab = 0.18,
    Float = 0.20,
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
--   Default — "Sapphire" deep navy-black + royal blue
--   Slate   — "Obsidian" greyscale graphite + silver
--   Light   — "Paper"    cool white + cobalt
local Themes: { [string]: any } = {
    Default = {
        Name = "Default",
        Background = Color3.fromRGB(6, 6, 9),
        BackgroundAlt = Color3.fromRGB(36, 38, 46),
        Surface = Color3.fromRGB(13, 14, 19),
        Elevated = Color3.fromRGB(25, 27, 35),
        Interactive = Color3.fromRGB(34, 35, 44),
        Input = Color3.fromRGB(18, 20, 27),
        Text = Color3.fromRGB(232, 233, 240),
        SubText = Color3.fromRGB(154, 156, 174),
        Accent = Color3.fromRGB(78, 132, 255),
        AccentAlt = Color3.fromRGB(140, 205, 255),
        OnAccent = Color3.fromRGB(12, 12, 14),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(88, 92, 110),
        StrokeTransparency = 0.88,
        Danger = Color3.fromRGB(236, 88, 88),
        Success = Color3.fromRGB(69, 194, 131),
        Warning = Color3.fromRGB(229, 172, 78),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
    Slate = {
        Name = "Slate",
        Background = Color3.fromRGB(5, 5, 6),
        BackgroundAlt = Color3.fromRGB(48, 48, 52),
        Surface = Color3.fromRGB(12, 13, 15),
        Elevated = Color3.fromRGB(24, 25, 28),
        Interactive = Color3.fromRGB(34, 35, 41),
        Input = Color3.fromRGB(19, 20, 23),
        Text = Color3.fromRGB(232, 233, 240),
        SubText = Color3.fromRGB(154, 156, 174),
        Accent = Color3.fromRGB(222, 222, 228),
        AccentAlt = Color3.fromRGB(120, 120, 130),
        OnAccent = Color3.fromRGB(12, 12, 14),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(92, 92, 100),
        StrokeTransparency = 0.88,
        Danger = Color3.fromRGB(236, 88, 88),
        Success = Color3.fromRGB(69, 194, 131),
        Warning = Color3.fromRGB(229, 172, 78),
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
        Accent = Color3.fromRGB(42, 88, 220),
        AccentAlt = Color3.fromRGB(116, 168, 255),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(176, 182, 198),
        StrokeTransparency = 0.55,
        Danger = Color3.fromRGB(189, 52, 52),
        Success = Color3.fromRGB(20, 118, 68),
        Warning = Color3.fromRGB(138, 90, 0),
        Shadow = Color3.fromRGB(0, 0, 0),
    },
}

--==================================================================================
-- Library core state + theme engine
--==================================================================================

local DEFAULT_STYLE = {
    WindowTransparency = 0,
    Radius = 8,
    StrokeTransparency = 0.88,
}

local THEME_COLOR_FALLBACK = {
    Danger = Color3.fromRGB(236, 88, 88),
    Success = Color3.fromRGB(69, 194, 131),
    Warning = Color3.fromRGB(229, 172, 78),
    Knob = Color3.fromRGB(255, 255, 255),
    OnAccent = Color3.fromRGB(12, 12, 14),
    Text = Color3.fromRGB(232, 233, 240),
    Surface = Color3.fromRGB(13, 14, 19),
    Background = Color3.fromRGB(6, 6, 9),
}

local function clampThemeNumber(key: string, value: any): number?
    local n = tonumber(value)
    if n == nil then
        return nil
    end
    local bounds = THEME_NUMBER_KEYS[key]
    if not bounds then
        return nil
    end
    if key == "Radius" then
        n = math.floor(n + 0.5)
    end
    return math.clamp(n, bounds[1], bounds[2])
end

-- Fills every Theme field from `theme`, falling back to Themes.Default and then
-- to hard fallbacks for malformed input. Derived tokens are recomputed here so
-- custom colours can never produce unreadable ink on accent or subtext.
local function normalizeTheme(theme: any): any
    local source = type(theme) == "table" and theme or {}
    local defaults = Themes.Default or {}
    local out: any = {}
    for _, key in ipairs(THEME_COLOR_KEYS) do
        local value = source[key]
        if typeof(value) ~= "Color3" then
            value = defaults[key]
        end
        if typeof(value) ~= "Color3" then
            value = THEME_COLOR_FALLBACK[key] or Color3.fromRGB(255, 255, 255)
        end
        out[key] = value
    end
    out.Name = type(source.Name) == "string" and source.Name or "Custom"
    for key in pairs(THEME_NUMBER_KEYS) do
        out[key] = clampThemeNumber(key, source[key]) or DEFAULT_STYLE[key] or 0
    end

    -- OnAccent always follows Accent luminance (white vs ink) so custom accents
    -- keep readable button labels without a second manual picker.
    out.OnAccent = readableInk(out.Accent)
    -- SubText must clear 4.5:1 on cards; nudge it toward Text only when needed.
    out.SubText = ensureContrast(out.SubText, out.Surface, 4.5, out.Text)
    if source.AccentAlt == nil then
        out.AccentAlt = out.Accent:Lerp(Color3.fromRGB(255, 255, 255), 0.35)
    end
    if source.BackgroundAlt == nil then
        out.BackgroundAlt = out.Background:Lerp(surfaceLift(out.Background), 0.12)
    end
    return out
end

-- Expands partial overrides into consistent families: Surface drives its three
-- tiers, Background drives the top wash, Accent drives AccentAlt. Explicit
-- overrides for the derived keys win when supplied alongside the source key.
local function expandOverrides(overrides: { [string]: any }, base: any): any
    local out: any = {}
    for key, value in pairs(overrides) do
        out[key] = value
    end
    if overrides.Surface ~= nil then
        local surface = overrides.Surface
        local lift = surfaceLift(surface)
        if overrides.Elevated == nil then
            out.Elevated = surface:Lerp(lift, 0.06)
        end
        if overrides.Interactive == nil then
            out.Interactive = surface:Lerp(lift, 0.11)
        end
        if overrides.Input == nil then
            out.Input = surface:Lerp(lift, 0.03)
        end
    end
    if overrides.Background ~= nil and overrides.BackgroundAlt == nil then
        out.BackgroundAlt = overrides.Background:Lerp(surfaceLift(overrides.Background), 0.12)
    end
    if overrides.Accent ~= nil and overrides.AccentAlt == nil then
        out.AccentAlt = overrides.Accent:Lerp(Color3.fromRGB(255, 255, 255), 0.35)
    end
    if overrides.Text ~= nil and overrides.SubText == nil then
        local ref = overrides.Background or base.Background
        out.SubText = overrides.Text:Lerp(ref, 0.42)
    end
    return out
end

local function cloneTable(source: any): any
    local out: any = {}
    for key, value in pairs(source) do
        out[key] = value
    end
    return out
end

local Library = {
    Flags = {},
    Themes = Themes,
    Assets = {},
    AssetOverrides = {},
    AssetFolder = nil,
    SecureMode = true,
    _theme = normalizeTheme(Themes.Default),
    _themeName = "Default",
    _themeIsCustom = false,
    _baseThemeName = "Default",
    _themeOverrides = {},
    _themePresets = {},
    _radius = DEFAULT_STYLE.Radius,
    _themeBindings = {},
    _themeListeners = {},
    _windows = {},
    _elementsByFlag = {},
    _gui = nil,
    _guiMaid = nil,
    _notifMaid = nil,
    _notifStack = nil,
    _notifLayer = nil,
    _overlayLayers = nil,
    _tooltipFrame = nil,
    _tooltipLabel = nil,
    _tooltipToken = 0,
    _pointer = nil,
    _tweens = setmetatable({}, { __mode = "k" }),
    _storeLoaded = false,
    _activeWindow = nil,
    _notifActive = {},
    _notifQueue = {},
    _notifById = {},
    _notifHistory = {},
    _notifSeq = 0,
    _notifMaxActive = 5,
    _notifMaxHistory = 50,
    _destroyed = false,
    Destroyed = false,
    _config = {
        Enabled = false,
        FolderName = DEFAULT_CONFIG_FOLDER,
        FileName = DEFAULT_CONFIG_FILE,
    },
    _profiles = {},
    _profileActive = nil,
    _profileAutoload = nil,
    _saveToken = 0,
    _discordRemembered = false,
}

--==================================================================================
-- Pointer controller (Stage 5A) — one InputChanged/InputEnded pair per window.
-- Drag surfaces register only while a pointer is down, so pointer-move cost is
-- O(active drags) instead of O(cards + sliders + panels). On touch, the nearest
-- ancestor ScrollingFrame is locked while the drag is active so the page does
-- not scroll under the control (R1/R2/R3/R4).
--==================================================================================

local PointerController = {}
PointerController.__index = PointerController

local function findScroller(instance: any): any
    local node = instance
    for _ = 1, 10 do
        if typeof(node) ~= "Instance" then
            break
        end
        if node:IsA("ScrollingFrame") then
            return node
        end
        node = node.Parent
    end
    return nil
end

function createPointerController(win: any): any
    local active: { [any]: any } = {}
    -- Ref-counted scroll locks: two active drags over the same ScrollingFrame
    -- must not let the first End unlock it while the second is still live.
    local locks: { [any]: { count: number, wasScrollable: boolean } } = {}

    -- ScrollingFrame's toggle is ScrollingEnabled (Scrollable was retired).
    local function lockScroll(scroller: any)
        local lock = locks[scroller]
        if lock then
            lock.count += 1
            return
        end
        locks[scroller] = { count = 1, wasScrollable = scroller.ScrollingEnabled }
        scroller.ScrollingEnabled = false
    end

    local function unlockScroll(scroller: any)
        local lock = locks[scroller]
        if not lock then
            return
        end
        lock.count -= 1
        if lock.count > 0 then
            return
        end
        locks[scroller] = nil
        scroller.ScrollingEnabled = lock.wasScrollable
    end

    local controller = setmetatable({
        _win = win,
        _active = active,
        _locks = locks,
        _connected = false,
    }, PointerController)

    function controller:_connect()
        if self._connected then
            return
        end
        self._connected = true
        win._maid:Add(UserInputService.InputChanged:Connect(function(input)
            for _, entry in pairs(active) do
                if entry.changed then
                    entry.changed(input)
                end
            end
        end))
        win._maid:Add(UserInputService.InputEnded:Connect(function(input)
            for _, entry in pairs(active) do
                if entry.ended then
                    entry.ended(input)
                end
            end
        end))
    end

    function controller:Begin(owner: any, handlers: any): boolean
        if owner == nil or type(handlers) ~= "table" then
            return false
        end
        local scroll = handlers.Scroll
        if scroll == true then
            scroll = findScroller(owner)
        elseif scroll == nil and handlers.Origin ~= nil then
            scroll = findScroller(handlers.Origin)
        end
        local previous = active[owner]
        if previous and previous.locked and previous.scroll then
            unlockScroll(previous.scroll)
        end
        local entry: any = {
            changed = handlers.Changed,
            ended = handlers.Ended,
            scroll = scroll,
            locked = false,
        }
        if scroll then
            lockScroll(scroll)
            entry.locked = true
        end
        active[owner] = entry
        self:_connect()
        return true
    end

    function controller:End(owner: any): ()
        local entry = active[owner]
        if not entry then
            return
        end
        active[owner] = nil
        if entry.locked and entry.scroll then
            unlockScroll(entry.scroll)
            entry.locked = false
        end
    end

    function controller:IsActive(owner: any): boolean
        return active[owner] ~= nil
    end

    function controller:Count(): number
        local count = 0
        for _ in pairs(active) do
            count += 1
        end
        return count
    end

    function controller:ReleaseAll(): ()
        for _, entry in pairs(active) do
            if entry.locked and entry.scroll then
                unlockScroll(entry.scroll)
                entry.locked = false
            end
        end
        table.clear(active)
    end

    return controller
end

Library.Themes = Themes
-- Design tokens exposed for developers writing custom controls against the skin.
Library.Tokens = {
    TextSize = TEXT_SIZE,
    Opacity = OPACITY,
    Metrics = METRICS,
    Space = { SPACE_1, SPACE_2, SPACE_3, SPACE_4, SPACE_5 },
    Radius = { Micro = R_MICRO, Chip = R_CHIP, Card = R_CARD, Panel = R_PANEL, Sheet = R_SHEET },
    Motion = MOTION,
}
Library.ThemeColorKeys = THEME_COLOR_KEYS
Library.ThemeNumberKeys = THEME_NUMBER_KEYS

function Library:_new(className: string, props: { [string]: any }?, parent: Instance?)
    local inst = Instance.new(className)
    if self.SecureMode then
        inst.Name = randomName()
    end
    if props then
        for key, value in pairs(props) do
            inst[key] = value
        end
    end
    if parent then
        inst.Parent = parent
    end
    return inst
end

function Library:_bindTheme(obj: Instance, prop: string, key: string, maid: any?)
    local target = { obj = obj, prop = prop, key = key, alive = true }
    self._themeBindings[#self._themeBindings + 1] = target
    local value = self._theme[key]
    if value ~= nil then
        pcall(function()
            obj[prop] = value
        end)
    end
    if maid then
        maid:Add(function()
            target.alive = false
        end)
    end
    return target
end

function Library:_listenTheme(maid: any?, fn: (Theme) -> ())
    local entry = { fn = fn, alive = true }
    self._themeListeners[#self._themeListeners + 1] = entry
    if maid then
        maid:Add(function()
            entry.alive = false
        end)
    end
    return entry
end

--==================================================================================
-- Tracked tween manager (Stage 5C, R7)
--
-- One live tween per (target, channel). Starting a new tween on the same
-- channel cancels the previous one, so rapid clicks never stack tweens on one
-- property. Targets are weak keys, so destroyed instances are not retained,
-- and nothing is pushed into win._maid (which would grow without bound).
--==================================================================================

function Library:_tween(target: Instance, channel: string, info: TweenInfo, goals: { [string]: any }): Tween?
    if typeof(target) ~= "Instance" or target.Parent == nil then
        return nil
    end
    local bucket = self._tweens[target]
    if not bucket then
        bucket = {}
        self._tweens[target] = bucket
    end
    local prev = bucket[channel]
    if prev then
        pcall(prev.Cancel, prev)
        bucket[channel] = nil
    end
    local ok, tw = pcall(function()
        return TweenService:Create(target, info, goals)
    end)
    if not ok or not tw then
        return nil
    end
    bucket[channel] = tw
    tw:Play()
    return tw
end

function Library:_cancelTween(target: Instance, channel: string?)
    local bucket = self._tweens[target]
    if not bucket then
        return
    end
    if channel ~= nil then
        local tw = bucket[channel]
        if tw then
            pcall(tw.Cancel, tw)
            bucket[channel] = nil
        end
        return
    end
    for key, tw in pairs(bucket) do
        pcall(tw.Cancel, tw)
        bucket[key] = nil
    end
    self._tweens[target] = nil
end

-- Cancels every tracked tween whose target has been destroyed or lives under
-- `root`. Called when a window is torn down.
function Library:_sweepTweens(root: Instance?)
    for target, bucket in pairs(self._tweens) do
        local dead = typeof(target) ~= "Instance" or target.Parent == nil
        if not dead and root ~= nil then
            local ok, under = pcall(function()
                return target == root or target:IsDescendantOf(root)
            end)
            dead = ok and under == true
        end
        if dead then
            for key, tw in pairs(bucket) do
                pcall(tw.Cancel, tw)
                bucket[key] = nil
            end
            self._tweens[target] = nil
        end
    end
end

function Library:_refreshTheme()
    local theme = self._theme

    local bindings = self._themeBindings
    local write = 0
    for i = 1, #bindings do
        local target = bindings[i]
        if target.alive then
            write += 1
            bindings[write] = target
            local value = theme[target.key]
            if value ~= nil then
                pcall(function()
                    target.obj[target.prop] = value
                end)
            end
        end
    end
    for i = write + 1, #bindings do
        bindings[i] = nil
    end

    local listeners = self._themeListeners
    local kept = 0
    for i = 1, #listeners do
        local entry = listeners[i]
        if entry.alive then
            kept += 1
            listeners[kept] = entry
            local ok, err = pcall(entry.fn, theme)
            if not ok then
                warn(`[OllieUI] theme listener error: {tostring(err)}`)
            end
        end
    end
    for i = kept + 1, #listeners do
        listeners[i] = nil
    end

    -- Corner radius tokens live outside per-property bindings (they are UDims),
    -- so every window re-applies its tracked UICorners here.
    self._radius = tonumber(theme.Radius) or DEFAULT_STYLE.Radius
    for _, win in ipairs(self._windows) do
        if not win.Destroyed and type(win._applyRadius) == "function" then
            win:_applyRadius()
        end
    end
end

function Library:_recomputeTheme()
    local base = normalizeTheme(self.Themes[self._baseThemeName] or self.Themes.Default)
    local merged = cloneTable(base)
    for key, value in pairs(expandOverrides(self._themeOverrides, base)) do
        merged[key] = value
    end
    self._theme = normalizeTheme(merged)
    local customizing = next(self._themeOverrides) ~= nil
    self._themeIsCustom = customizing
    self._themeName = customizing and "Custom" or self._baseThemeName
    self._radius = tonumber(self._theme.Radius) or DEFAULT_STYLE.Radius
end

function Library:_syncThemeWindows()
    for _, win in ipairs(self._windows) do
        if not win.Destroyed and type(win._syncThemeUI) == "function" then
            win:_syncThemeUI()
        end
    end
end

function Library:ChangeTheme(themeNameOrTable: (string | Theme)): boolean
    if type(themeNameOrTable) == "string" then
        local found = self.Themes[themeNameOrTable]
        if not found then
            warn(`[OllieUI] Unknown theme "{themeNameOrTable}"`)
            return false
        end
        self._baseThemeName = themeNameOrTable
        self._themeOverrides = {}
        self:_recomputeTheme()
    elseif type(themeNameOrTable) == "table" then
        local source: any = themeNameOrTable
        local baseName = type(source.Base) == "string" and self.Themes[source.Base] and source.Base or "Default"
        local overrides: any = {}
        for key, value in pairs(source) do
            if THEME_COLOR_SET[key] and typeof(value) == "Color3" then
                overrides[key] = value
            elseif THEME_NUMBER_KEYS[key] ~= nil then
                local n = clampThemeNumber(key, value)
                if n ~= nil then
                    overrides[key] = n
                end
            end
        end
        self._baseThemeName = baseName
        self._themeOverrides = overrides
        self:_recomputeTheme()
    else
        return false
    end

    self:_refreshTheme()
    self:_syncThemeWindows()
    return true
end

function Library:GetTheme(): string
    return self._themeName
end

-- Live theme editor entry point: merges a partial override table (Accent,
-- Background, Surface, Stroke, Text, WindowTransparency, Radius, ...) into the
-- active base palette, recomputes, and pushes every change to open windows.
function Library:SetThemeOverrides(partial: { [string]: any }?): boolean
    if type(partial) ~= "table" then
        return false
    end
    -- Validate first: unknown keys and wrong value types are ignored rather
    -- than stored, so a bad editor/import call cannot half-apply a theme.
    local valid: any = {}
    local accepted = 0
    for key, value in pairs(partial) do
        if THEME_COLOR_SET[key] then
            if typeof(value) == "Color3" then
                valid[key] = value
                accepted += 1
            end
        elseif THEME_NUMBER_KEYS[key] ~= nil then
            local n = clampThemeNumber(key, value)
            if n ~= nil then
                valid[key] = n
                accepted += 1
            end
        end
    end
    if accepted == 0 then
        return false
    end
    -- Changing a family root clears stale derived overrides from earlier edits.
    if valid.Accent ~= nil and valid.AccentAlt == nil then
        self._themeOverrides.AccentAlt = nil
    end
    if valid.Background ~= nil and valid.BackgroundAlt == nil then
        self._themeOverrides.BackgroundAlt = nil
    end
    if valid.Text ~= nil and valid.SubText == nil then
        self._themeOverrides.SubText = nil
    end
    if valid.Surface ~= nil then
        for _, tier in ipairs({ "Elevated", "Interactive", "Input" }) do
            if valid[tier] == nil then
                self._themeOverrides[tier] = nil
            end
        end
    end
    for key, value in pairs(valid) do
        self._themeOverrides[key] = value
    end
    self:_recomputeTheme()
    self:_refreshTheme()
    self:_syncThemeWindows()
    return true
end

function Library:ResetTheme(): boolean
    return self:ChangeTheme(self._baseThemeName)
end

function Library:GetThemeOverrides(): { [string]: any }
    return cloneTable(self._themeOverrides)
end

-- Editor channel -> override keys that belong to that family. Clearing every
-- key lets the active base palette's value flow back in through recompute.
local THEME_CHANNEL_KEYS: { [string]: { string } } = {
    Accent = { "Accent", "AccentAlt", "OnAccent" },
    Background = { "Background", "BackgroundAlt" },
    Surface = { "Surface", "Elevated", "Interactive", "Input" },
    Border = { "Stroke" },
    Text = { "Text", "SubText" },
    Transparency = { "WindowTransparency" },
    Radius = { "Radius" },
}

function Library:ResetThemeChannel(channel: string): boolean
    local key = tostring(channel or ""):match("^%s*(.-)%s*$") or ""
    local list = THEME_CHANNEL_KEYS[key]
    if not list and key ~= "" then
        -- Accept "Stroke" / "WindowTransparency" aliases from raw theme keys.
        if key == "Stroke" then
            list = THEME_CHANNEL_KEYS.Border
        elseif key == "WindowTransparency" then
            list = THEME_CHANNEL_KEYS.Transparency
        end
    end
    if not list then
        return false
    end
    local changed = false
    for _, overrideKey in ipairs(list) do
        if self._themeOverrides[overrideKey] ~= nil then
            self._themeOverrides[overrideKey] = nil
            changed = true
        end
    end
    if not changed then
        return false
    end
    self:_recomputeTheme()
    self:_refreshTheme()
    self:_syncThemeWindows()
    return true
end

-- Portable JSON export/import of the active theme (Base + Overrides state).
function Library:ExportTheme(): string?
    local ok, json = pcall(function()
        return HttpService:JSONEncode(self:GetThemeState())
    end)
    if not ok or type(json) ~= "string" then
        return nil
    end
    return json
end

function Library:ImportTheme(json: string): (boolean, string)
    local raw = tostring(json or ""):match("^%s*(.-)%s*$") or ""
    if raw == "" then
        return false, "Paste theme JSON first."
    end
    local ok, decoded = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not ok or type(decoded) ~= "table" then
        return false, "That is not valid theme JSON."
    end
    if type(decoded.Overrides) ~= "table" and type(decoded.Base) ~= "string" then
        return false, "JSON is missing Base and Overrides."
    end
    if not self:ApplyThemeState(decoded) then
        return false, "Theme data could not be applied."
    end
    return true, "Theme imported."
end

-- Gold serialization form of the active theme, saved with each config profile.
function Library:GetThemeState(): { [string]: any }
    local overrides: any = {}
    for key, value in pairs(self._themeOverrides) do
        local kind = typeof(value)
        if kind == "Color3" then
            overrides[key] = { __type = "Color3", R = value.R, G = value.G, B = value.B }
        elseif kind == "number" or kind == "string" or kind == "boolean" then
            overrides[key] = value
        end
    end
    return { Base = self._baseThemeName, Overrides = overrides }
end

function Library:ApplyThemeState(state: any): boolean
    if type(state) ~= "table" then
        return false
    end
    local baseName = type(state.Base) == "string" and self.Themes[state.Base] and state.Base or "Default"
    local overrides: any = {}
    if type(state.Overrides) == "table" then
        for key, value in pairs(state.Overrides) do
            if THEME_COLOR_SET[key] and type(value) == "table" and value.__type == "Color3" then
                overrides[key] = Color3.new(
                    math.clamp(tonumber(value.R) or 0, 0, 1),
                    math.clamp(tonumber(value.G) or 0, 0, 1),
                    math.clamp(tonumber(value.B) or 0, 0, 1)
                )
            elseif THEME_NUMBER_KEYS[key] ~= nil then
                local n = clampThemeNumber(key, value)
                if n ~= nil then
                    overrides[key] = n
                end
            end
        end
    end
    self._baseThemeName = baseName
    self._themeOverrides = overrides
    self:_recomputeTheme()
    self:_refreshTheme()
    self:_syncThemeWindows()
    return true
end

-- Save the current customization as a named preset (stored beside profiles in
-- Config.json so a preset can be applied from any profile).
function Library:SaveThemePreset(name: string?): boolean
    local clean = tostring(name or ""):match("^%s*(.-)%s*$") or ""
    if clean == "" then
        return false
    end
    self._themePresets[clean] = self:GetThemeState()
    self:_writeConfigFile()
    self:_syncThemeWindows()
    return true
end

function Library:DeleteThemePreset(name: string): boolean
    if self._themePresets[name] == nil then
        return false
    end
    self._themePresets[name] = nil
    self:_writeConfigFile()
    self:_syncThemeWindows()
    return true
end

function Library:ApplyThemePreset(name: string): boolean
    if self.Themes[name] then
        return self:ChangeTheme(name)
    end
    local preset = self._themePresets[name]
    if type(preset) ~= "table" then
        return false
    end
    return self:ApplyThemeState(preset)
end

function Library:ListThemePresets(): { string }
    local out: { string } = {}
    for name in pairs(self.Themes) do
        out[#out + 1] = name
    end
    for name in pairs(self._themePresets) do
        out[#out + 1] = name
    end
    table.sort(out)
    return out
end

local function themeColor(key: string): Color3
    return Library._theme[key]
end

local function colorToHex(color: Color3): string
    return string.format(
        "#%02x%02x%02x",
        math.clamp(math.floor(color.R * 255 + 0.5), 0, 255),
        math.clamp(math.floor(color.G * 255 + 0.5), 0, 255),
        math.clamp(math.floor(color.B * 255 + 0.5), 0, 255)
    )
end

local function hexToColor3(hex: string): Color3?
    local clean = tostring(hex or ""):gsub("#", ""):match("^%s*(.-)%s*$") or ""
    if #clean == 3 then
        clean = clean:sub(1, 1):rep(2) .. clean:sub(2, 2):rep(2) .. clean:sub(3, 3):rep(2)
    end
    if #clean ~= 6 or clean:match("%x") == nil or #clean:gsub("%x", "") ~= 0 then
        return nil
    end
    local r = tonumber(clean:sub(1, 2), 16) or 0
    local g = tonumber(clean:sub(3, 4), 16) or 0
    local b = tonumber(clean:sub(5, 6), 16) or 0
    return Color3.fromRGB(r, g, b)
end

-- Asset resolver (Bench Edition §8)
--   Library:_asset(key) -> image: string?   (single lookup; cached; never throws)
--   resolveAsset(key) -> (image: string?, tint: "none"|"accent"|"subtext")
--   createAssetImage(owner, parent, key, props, bind) -> ImageLabel?
-- Resolution order (DESIGN §8.3): Library.AssetOverrides[key] -> Assets/assets.json
-- entry (baked ASSET_MANIFEST with an executor-local overlay) -> getcustomasset on
-- (Library.AssetFolder or "Assets") .. "/" .. file -> nil (procedural fallback).
--==================================================================================

local ASSET_MANIFEST_PATH = "Assets/assets.json"

-- BEGIN ASSET_MANIFEST (generated from Assets/assets.json)
local ASSET_MANIFEST: { [string]: any } = {
    ["button_idle"] = { file = "button_idle.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "none" },
    ["button_hover"] = { file = "button_hover.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "none" },
    ["button_press"] = { file = "button_press.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "none" },
    ["button_accent_idle"] = { file = "button_accent_idle.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "accent" },
    ["button_accent_hover"] = { file = "button_accent_hover.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "accent" },
    ["button_accent_press"] = { file = "button_accent_press.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "accent" },
    ["tab_idle"] = { file = "tab_idle.png", w = 160, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tab_hover"] = { file = "tab_hover.png", w = 160, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tab_active"] = { file = "tab_active.png", w = 160, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tile_idle"] = { file = "tile_idle.png", w = 40, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tile_hover"] = { file = "tile_hover.png", w = 40, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tile_press"] = { file = "tile_press.png", w = 40, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["field"] = { file = "field.png", w = 96, h = 36, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["card"] = { file = "card.png", w = 96, h = 48, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "none" },
    ["toggle_track_off"] = { file = "toggle_track_off.png", w = 44, h = 22, slice = { l = 11, t = 11, r = 11, b = 11 }, tintable = true, tint = "none" },
    ["toggle_track_on"] = { file = "toggle_track_on.png", w = 44, h = 22, slice = { l = 11, t = 11, r = 11, b = 11 }, tintable = true, tint = "none" },
    ["toggle_knob"] = { file = "toggle_knob.png", w = 20, h = 20, slice = nil, tintable = true, tint = "none" },
    ["slider_thumb"] = { file = "slider_thumb.png", w = 14, h = 24, slice = nil, tintable = true, tint = "none" },
    ["logo"] = { file = "logo.png", w = 64, h = 64, slice = nil, tintable = true, tint = "accent" },
    ["settings"] = { file = "icons/settings.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["gear"] = { file = "icons/gear.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["home"] = { file = "icons/home.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["user"] = { file = "icons/user.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["users"] = { file = "icons/users.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["shield"] = { file = "icons/shield.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["lock"] = { file = "icons/lock.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["key"] = { file = "icons/key.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["zap"] = { file = "icons/zap.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["bolt"] = { file = "icons/bolt.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["star"] = { file = "icons/star.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["terminal"] = { file = "icons/terminal.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["console"] = { file = "icons/console.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["sliders"] = { file = "icons/sliders.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["menu"] = { file = "icons/menu.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["package"] = { file = "icons/package.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["box"] = { file = "icons/box.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["search"] = { file = "icons/search.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["close"] = { file = "icons/close.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["x"] = { file = "icons/x.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["minimize"] = { file = "icons/minimize.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["minus"] = { file = "icons/minus.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["plus"] = { file = "icons/plus.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["check"] = { file = "icons/check.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["copy"] = { file = "icons/copy.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["clipboard"] = { file = "icons/clipboard.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["discord"] = { file = "icons/discord.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["save"] = { file = "icons/save.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["folder"] = { file = "icons/folder.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["file"] = { file = "icons/file.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["refresh"] = { file = "icons/refresh.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["reload"] = { file = "icons/reload.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["info"] = { file = "icons/info.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["alert"] = { file = "icons/alert.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["warning"] = { file = "icons/warning.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["heart"] = { file = "icons/heart.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["flag"] = { file = "icons/flag.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["fire"] = { file = "icons/fire.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["sparkles"] = { file = "icons/sparkles.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["cpu"] = { file = "icons/cpu.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["database"] = { file = "icons/database.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["globe"] = { file = "icons/globe.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["eye"] = { file = "icons/eye.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["code"] = { file = "icons/code.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["wand"] = { file = "icons/wand.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["gamepad"] = { file = "icons/gamepad.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["music"] = { file = "icons/music.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["image"] = { file = "icons/image.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["sword"] = { file = "icons/sword.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["crown"] = { file = "icons/crown.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["gift"] = { file = "icons/gift.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["clock"] = { file = "icons/clock.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["trash"] = { file = "icons/trash.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["edit"] = { file = "icons/edit.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["link"] = { file = "icons/link.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["wifi"] = { file = "icons/wifi.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["circle"] = { file = "icons/circle.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["dot"] = { file = "icons/dot.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["chevron"] = { file = "icons/chevron.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["default"] = { file = "icons/default.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["chevron-down"] = { file = "icons/chevron-down.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["chevron-right"] = { file = "icons/chevron-right.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["chevron-up"] = { file = "icons/chevron-up.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["wrench"] = { file = "icons/wrench.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["hammer"] = { file = "icons/hammer.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["caliper"] = { file = "icons/caliper.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["screwdriver"] = { file = "icons/screwdriver.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["worklamp"] = { file = "icons/worklamp.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["bench"] = { file = "icons/bench.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
}
-- END ASSET_MANIFEST

local ASSET_TINT_KEY: { [string]: string } = {
    accent = "Accent",
    text = "Text",
    subtext = "SubText",
}

local VALID_ASSET_TINTS: { [string]: boolean } = {
    none = true,
    accent = true,
    text = true,
    subtext = true,
}

local assetRuntimeLoaded = false
local assetSpecs: { [string]: any } = {}

local function normalizeAssetTint(tint: any): string
    if type(tint) == "string" and VALID_ASSET_TINTS[tint] then
        return tint
    end
    return "none"
end

local function mergeAssetSpec(base: any, extra: any, target: { [string]: any })
    if type(base) == "table" then
        for key, value in pairs(base) do
            target[key] = value
        end
    end
    if type(extra) == "table" then
        for key, value in pairs(extra) do
            if key ~= "source" then
                target[key] = value
            end
        end
    end
end

-- Baked manifest first, executor-local Assets/assets.json second (if readable).
local function loadAssetSpecs(): { [string]: any }
    if assetRuntimeLoaded then
        return assetSpecs
    end
    assetRuntimeLoaded = true
    local specs: { [string]: any } = {}
    for key, spec in pairs(ASSET_MANIFEST) do
        local merged = {}
        mergeAssetSpec(spec, nil, merged)
        specs[key] = merged
    end
    if type(readfile) == "function" then
        local ok, raw = pcall(readfile, ASSET_MANIFEST_PATH)
        if ok and type(raw) == "string" and raw ~= "" then
            local decodeOk, decoded = pcall(function()
                return HttpService:JSONDecode(raw)
            end)
            local incoming = decodeOk and type(decoded) == "table" and (decoded.assets or decoded.slots)
            if type(incoming) == "table" then
                for key, spec in pairs(incoming) do
                    if type(key) == "string" and type(spec) == "table" then
                        local merged = {}
                        mergeAssetSpec(specs[key], spec, merged)
                        specs[key] = merged
                    end
                end
            end
        end
    end
    assetSpecs = specs
    return specs
end

local function assetSpecFor(key: string): any
    local ok, spec = pcall(function()
        return loadAssetSpecs()[key]
    end)
    if ok and type(spec) == "table" then
        return spec
    end
    return nil
end

function Library:SetAssetFolder(path: string)
    if type(path) == "string" and path ~= "" then
        local trimmed = path:gsub("[/\\]+$", "")
        if trimmed ~= "" then
            self.AssetFolder = trimmed
            self._assetCache = {}
        end
    end
end

function Library:_asset(key: string): string?
    if type(key) ~= "string" or key == "" then
        return nil
    end

    -- 1. Caller override: Library.AssetOverrides[key] = { image = ... } or string/number.
    local overrideOk, override = pcall(function()
        if type(Library.AssetOverrides) ~= "table" then
            return nil
        end
        return Library.AssetOverrides[key]
    end)
    if overrideOk and override ~= nil then
        local image: any = override
        if type(override) == "table" then
            image = override.image or override.id or override.assetId
        end
        if type(image) == "number" then
            image = "rbxassetid://" .. tostring(image)
        end
        if type(image) == "string" and image ~= "" then
            return image
        end
    end

    self._assetCache = self._assetCache or {}
    local cache = self._assetCache
    if cache[key] ~= nil then
        return cache[key] or nil
    end

    local image: string? = nil
    local spec = assetSpecFor(key)
    local file = spec and spec.file or nil

    -- 2. Manifest entry with a direct assetId wins over the local file.
    if type(spec) == "table" then
        local assetId = spec.assetId
        if type(assetId) == "string" and assetId ~= "" then
            image = assetId
        elseif type(assetId) == "number" then
            image = "rbxassetid://" .. tostring(assetId)
        end
    end

    -- 3. getcustomasset((Library.AssetFolder or "Assets") .. "/" .. file), pcall-guarded.
    if not image and type(file) == "string" and file ~= "" and type(getcustomasset) == "function" then
        local ok, resolved = pcall(function()
            local folder = Library.AssetFolder or "Assets"
            return getcustomasset(folder .. "/" .. file)
        end)
        if ok and type(resolved) == "string" and resolved ~= "" then
            image = resolved
        end
    end

    cache[key] = image or false
    return image
end

local function assetTintOf(key: string): string
    local spec = assetSpecFor(key)
    if type(spec) == "table" then
        return normalizeAssetTint(spec.tint)
    end
    if key == "logo" or key:match("^button_accent_") then
        return "accent"
    end
    if type(spec) == "table" and type(spec.file) == "string" and spec.file:match("^icons/") then
        return "subtext"
    end
    return "none"
end

local function resolveAsset(key: string): (string?, string)
    local image = Library:_asset(key)
    return image, assetTintOf(key)
end

local function assetTintColor(tint: string): Color3
    local key = ASSET_TINT_KEY[tint]
    if key then
        local value = themeColor(key)
        if typeof(value) == "Color3" then
            return value
        end
    end
    return Color3.new(1, 1, 1)
end

-- Builds an ImageLabel for a manifest key, or nil when the key is unresolved.
-- bind: optional (instance, property, themeKey) binder so tinted art follows theme changes.
local function createAssetImage(owner: any, parent: Instance, key: string, props: { [string]: any }?, bind: ((Instance, string, string) -> any)?): Instance?
    local image, tint = resolveAsset(key)
    if not image then
        return nil
    end
    local base: { [string]: any } = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Image = image,
        ImageColor3 = assetTintColor(tint),
        ImageTransparency = 0,
        ScaleType = Enum.ScaleType.Stretch,
    }
    local spec = assetSpecFor(key)
    local slice = type(spec) == "table" and spec.slice or nil
    if type(slice) == "table" then
        local l, t, r, b = tonumber(slice.l), tonumber(slice.t), tonumber(slice.r), tonumber(slice.b)
        if l and t and r and b then
            base.ScaleType = Enum.ScaleType.Slice
            base.SliceCenter = Rect.new(l, t, r, b)
            base.SliceScale = 1
        end
    end
    if props then
        for prop, value in pairs(props) do
            base[prop] = value
        end
    end
    local inst = owner:_new("ImageLabel", base, parent)
    local tintKey = ASSET_TINT_KEY[tint]
    if tintKey and bind then
        bind(inst, "ImageColor3", tintKey)
    end
    return inst
end

--==================================================================================
-- Icon glyphs (§8.4). Monochrome Unicode only — no emoji, no variation selectors.
-- Lucide-style names map to these glyphs; numeric / rbxassetid strings render as
-- ImageLabels; manifest icon keys win over the glyph when the asset pack resolves.
--==================================================================================

local ICON_GLYPHS: { [string]: string } = {
    settings = "⌘",
    gear = "⌘",
    home = "⌂",
    user = "◉",
    users = "◉",
    discord = "◉",
    eye = "◉",
    shield = "▢",
    lock = "⊘",
    key = "⊸",
    zap = "↯",
    bolt = "↯",
    star = "⋆",
    terminal = "▣",
    console = "▣",
    cpu = "▣",
    sliders = "≡",
    menu = "≡",
    package = "◈",
    box = "◈",
    gamepad = "◈",
    gift = "◈",
    search = "⌕",
    close = "×",
    x = "×",
    minimize = "—",
    minus = "—",
    plus = "+",
    check = "√",
    copy = "▤",
    clipboard = "▤",
    save = "▼",
    chevron = "▼",
    folder = "▥",
    file = "▥",
    database = "▥",
    refresh = "↺",
    reload = "↺",
    info = "ⓘ",
    alert = "!",
    warning = "!",
    heart = "ⓗ",
    flag = "◤",
    fire = "▲",
    sparkles = "◇",
    wand = "◇",
    globe = "◎",
    wifi = "◎",
    code = "‹›",
    music = "▷",
    image = "▦",
    sword = "†",
    crown = "▴",
    clock = "◷",
    trash = "⌫",
    edit = "⌁",
    link = "⇄",
    circle = "●",
    dot = "•",
    default = "◆",
}

local function isAssetIcon(icon: any): boolean
    if type(icon) == "number" then
        return true
    end
    if type(icon) == "string" then
        return icon:match("^%d+$") ~= nil or icon:match("^rbxassetid://%d+") ~= nil or icon:match("^rbxasset://") ~= nil
    end
    return false
end

local function normalizeAsset(icon: any): string
    if type(icon) == "number" then
        return "rbxassetid://" .. tostring(icon)
    end
    local text = tostring(icon)
    if text:match("^%d+$") then
        return "rbxassetid://" .. text
    end
    return text
end

local function glyphFor(icon: any): string
    if type(icon) == "string" and icon ~= "" then
        local found = ICON_GLYPHS[icon] or ICON_GLYPHS[icon:lower()]
        if found then
            return found
        end
    end
    return ICON_GLYPHS.default
end

-- Creates either an ImageLabel (asset icon) or a glyph TextLabel.
-- Returns: instance, isTextGlyph, tintKey ("Accent"|"Text"|"SubText"|nil)
local function createIcon(owner: any, parent: Instance, icon: any, size: number, props: { [string]: any }?)
    local base: { [string]: any } = {
        BackgroundTransparency = 1,
        Size = UDim2.fromOffset(size, size),
        AnchorPoint = Vector2.new(0.5, 0.5),
    }
    if props then
        for key, value in pairs(props) do
            base[key] = value
        end
    end
    local assetImage: string? = nil
    local tintKey: string? = nil
    if isAssetIcon(icon) then
        assetImage = normalizeAsset(icon)
        base.ImageColor3 = Color3.new(1, 1, 1)
    elseif type(icon) == "string" and icon ~= "" then
        local slug = icon:lower()
        local resolved = Library:_asset(slug)
        if resolved then
            assetImage = resolved
            tintKey = ASSET_TINT_KEY[assetTintOf(slug)] or "SubText"
            base.ImageColor3 = themeColor(tintKey)
        end
    end
    if assetImage then
        base.Image = assetImage
        local image = owner:_new("ImageLabel", base, parent)
        return image, false, tintKey
    end
    base.Text = glyphFor(icon)
    base.TextColor3 = themeColor("SubText")
    base.Font = FONT_MED
    base.TextSize = math.floor(size * 0.8)
    base.TextXAlignment = Enum.TextXAlignment.Center
    base.TextYAlignment = Enum.TextYAlignment.Center
    local label = owner:_new("TextLabel", base, parent)
    return label, true, "SubText"
end

--==================================================================================
-- Shared GUI + notification layer
--==================================================================================

function Library:_ensureGui(): Instance
    if self._gui and self._gui.Parent then
        return self._gui
    end

    local parent = resolveGuiParent()

    -- Anti-detection / reload hygiene: clear stale copies of this or earlier sessions.
    local ok, children = pcall(function()
        return parent:GetChildren()
    end)
    if ok then
        for _, child in ipairs(children) do
            if typeof(child) == "Instance" and child:IsA("ScreenGui") then
                local stale = child.Name == "Rayfield-Old" or child.Name == "Rayfield"
                if not stale then
                    local attrOk, attr = pcall(function()
                        return child:GetAttribute("RayfieldUI")
                    end)
                    stale = attrOk and attr == true
                end
                if stale then
                    pcall(function()
                        child:Destroy()
                    end)
                end
            end
        end
    end

    local gui = Instance.new("ScreenGui")
    gui.Name = self.SecureMode and randomName() or "Rayfield"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.DisplayOrder = 500
    gui:SetAttribute("RayfieldUI", true)

    if type(syn) == "table" and type(syn.protect_gui) == "function" then
        pcall(syn.protect_gui, gui)
    end

    local parented = pcall(function()
        gui.Parent = parent
    end)
    if not parented or gui.Parent == nil then
        local localPlayer = Players.LocalPlayer
        local playerGui = localPlayer and localPlayer:FindFirstChildOfClass("PlayerGui")
        if playerGui then
            local okFallback = pcall(function()
                gui.Parent = playerGui
            end)
            if not okFallback then
                gui:Destroy()
                error("[OllieUI] Could not parent ScreenGui to PlayerGui")
            end
        else
            gui:Destroy()
            error("[OllieUI] No writable GUI parent available")
        end
    end
    self._gui = gui
    self._guiMaid = Maid.new()
    self._notifMaid = Maid.new()
    self._notifOrder = 0
    self:_notifEnsureState()
    -- The GUI was rebuilt; stale toasts and queued records died with the old one.
    table.clear(self._notifActive)
    table.clear(self._notifQueue)
    table.clear(self._notifById)

    local layer = self:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        ZIndex = 400,
        Active = false,
    }, gui)

    local stack = self:_new("Frame", {
        Position = UDim2.new(1, -NOTIFY_EDGE, 0, NOTIFY_EDGE),
        AnchorPoint = Vector2.new(1, 0),
        Size = UDim2.new(0, NOTIFY_WIDTH, 1, -NOTIFY_EDGE * 2),
        BackgroundTransparency = 1,
        ZIndex = 400,
        Active = false,
    }, layer)

    self:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, NOTIFY_GAP),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, stack)

    self._notifLayer = layer
    self._notifStack = stack
    return gui
end

--==================================================================================
-- Notifications v2 (Stage 4B)
--   Types info/success/warning/error, custom Icon/Image, optional Progress bar,
--   update-by-Id, history ring buffer, active cap with queue, hover-paused timer.
--   Legacy fields Title/Content/Duration/Actions/Image and Dismiss/Close hold.
--==================================================================================

function Library:_notifEnsureState()
    if not self._notifActive then
        self._notifActive = {}
    end
    if not self._notifQueue then
        self._notifQueue = {}
    end
    if not self._notifById then
        self._notifById = {}
    end
    if not self._notifHistory then
        self._notifHistory = {}
    end
    if not self._notifMaxActive then
        self._notifMaxActive = 5
    end
    if not self._notifMaxHistory then
        self._notifMaxHistory = 50
    end
    if not self._notifSeq then
        self._notifSeq = 0
    end
end

-- Returns color channel key + default glyph for a notification type.
function Library:_notifStyle(typeName: any): (string, string)
    local t = tostring(typeName or "info"):lower()
    if t == "success" then
        return "Success", "check"
    elseif t == "warning" then
        return "Warning", "warning"
    elseif t == "error" or t == "danger" then
        return "Danger", "alert"
    end
    return "Accent", "info"
end

function Library:_notifDetach(rec: any)
    for i = #self._notifActive, 1, -1 do
        if self._notifActive[i] == rec then
            table.remove(self._notifActive, i)
        end
    end
    if rec.Id ~= nil and self._notifById[rec.Id] == rec then
        self._notifById[rec.Id] = nil
    end
    rec._mounted = false
end

function Library:_pumpNotifications()
    if self._destroyed then
        return
    end
    self:_notifEnsureState()
    local maxActive = self._notifMaxActive or 5
    while #self._notifActive < maxActive and #self._notifQueue > 0 do
        local nextRec = table.remove(self._notifQueue, 1)
        nextRec.Queued = false
        if not nextRec.Dismissed then
            self:_notifMount(nextRec)
        end
    end
end

function Library:_notifRecordHistory(rec: any)
    self:_notifEnsureState()
    local entry = {
        Id = rec.Id,
        Type = rec.Type,
        Title = rec.Title,
        Content = rec.Content,
        Timestamp = rec.Timestamp,
    }
    table.insert(self._notifHistory, 1, entry)
    local maxHistory = self._notifMaxHistory or 50
    while #self._notifHistory > maxHistory do
        table.remove(self._notifHistory)
    end
    rec._historyEntry = entry
end

function Library:_notifCreate(options: any, explicitId: string?): any
    self:_notifEnsureState()
    self._notifSeq = (tonumber(self._notifSeq) or 0) + 1
    local rec: any = {}
    rec.Id = explicitId or ("notif-" .. tostring(self._notifSeq))
    rec.Type = tostring(options.Type or "info"):lower()
    rec.Title = tostring(options.Title or "Notification")
    rec.Content = options.Content ~= nil and tostring(options.Content) or ""
    rec.Duration = options.Duration
    if rec.Duration == nil then
        rec.Duration = 5
    end
    rec.Actions = options.Actions
    rec.Image = options.Image
    rec.Icon = options.Icon
    rec._customIcon = (options.Image ~= nil and options.Image ~= "") or options.Icon ~= nil
    rec.Timestamp = os.time()
    rec.Queued = false
    rec.Dismissed = false
    rec._mounted = false
    rec._hovered = false
    rec._alive = false
    if type(options.Progress) == "number" then
        rec.Progress = math.clamp(options.Progress, 0, 1)
        rec.Indeterminate = false
    elseif options.Progress == true then
        rec.Progress = nil
        rec.Indeterminate = true
    else
        rec.Progress = nil
        rec.Indeterminate = false
    end
    rec.OnDismiss = options.OnDismiss

    local lib = self
    rec.Dismiss = function()
        if rec._dismissImpl then
            rec._dismissImpl()
            return
        end
        if rec.Dismissed then
            return
        end
        rec.Dismissed = true
        rec._alive = false
        rec.Queued = false
        for i = #lib._notifQueue, 1, -1 do
            if lib._notifQueue[i] == rec then
                table.remove(lib._notifQueue, i)
            end
        end
        lib:_notifDetach(rec)
        if type(rec.OnDismiss) == "function" then
            safeCall(rec.OnDismiss, rec)
        end
    end
    rec.Close = rec.Dismiss
    rec.SetTitle = function(a: any, b: any)
        local text = (a == rec) and b or a
        if rec.Dismissed then
            return
        end
        rec.Title = tostring(text or "")
        if rec._titleLabel and rec._titleLabel.Parent then
            rec._titleLabel.Text = rec.Title
        end
        if rec._historyEntry then
            rec._historyEntry.Title = rec.Title
        end
    end
    rec.SetContent = function(a: any, b: any)
        local text = tostring(((a == rec) and b or a) or "")
        if rec.Dismissed then
            return
        end
        local wasEmpty = rec.Content == ""
        local nowEmpty = text == ""
        rec.Content = text
        if rec._historyEntry then
            rec._historyEntry.Content = rec.Content
        end
        if rec._contentLabel and rec._contentLabel.Parent then
            rec._contentLabel.Text = text
            rec._contentLabel.Visible = not nowEmpty
            if wasEmpty ~= nowEmpty then
                local extra = nowEmpty and 0 or 20
                rec._contentLabel.Size = UDim2.new(1, -(rec._leftPad + 16), 0, nowEmpty and 0 or 18)
                if rec._relayout then
                    rec._relayout(extra)
                end
            end
        end
    end
    rec.SetProgress = function(a: any, b: any)
        local value
        if a == rec then
            value = b
        else
            value = a
        end
        if rec.Dismissed then
            return
        end
        if value == nil or value == false then
            rec.Progress = nil
            rec.Indeterminate = false
        elseif value == true then
            rec.Progress = nil
            rec.Indeterminate = true
        elseif type(value) == "number" then
            rec.Progress = math.clamp(value, 0, 1)
            rec.Indeterminate = false
        else
            return
        end
        if rec._applyProgress then
            rec._applyProgress()
        end
    end
    rec.SetType = function(a: any, b: any)
        local value
        if a == rec then
            value = b
        else
            value = a
        end
        if rec.Dismissed then
            return
        end
        rec.Type = tostring(value or "info"):lower()
        if rec._historyEntry then
            rec._historyEntry.Type = rec.Type
        end
        local colorKey, iconKey = lib:_notifStyle(rec.Type)
        rec._colorKey = colorKey
        local t = lib._theme
        local color = t[colorKey] or t.Accent
        if rec._accentBar and rec._accentBar.Parent then
            rec._accentBar.BackgroundColor3 = color
        end
        local iconObj = rec._iconObj
        if iconObj and iconObj.Parent then
            if rec._iconIsText then
                iconObj.TextColor3 = color
            else
                iconObj.ImageColor3 = color
            end
            if not rec._customIcon and iconObj:IsA("TextLabel") then
                iconObj.Text = ICON_GLYPHS[iconKey] or iconObj.Text
            end
        end
    end
    return rec
end

function Library:_notifMount(rec: any)
    if rec.Dismissed or rec._mounted then
        return
    end
    if self._destroyed then
        return
    end
    self:_ensureGui()
    local stack = self._notifStack
    if not stack then
        return
    end
    self:_notifEnsureState()
    local maxActive = self._notifMaxActive or 5
    if #self._notifActive >= maxActive then
        rec.Queued = true
        table.insert(self._notifQueue, rec)
        return
    end

    local lib = self
    local notifMaid = Maid.new()
    local bind = function(inst: Instance, prop: string, key: string)
        return lib:_bindTheme(inst, prop, key, notifMaid)
    end
    local theme = lib._theme
    local colorKey, defaultIcon = lib:_notifStyle(rec.Type)
    rec._colorKey = colorKey
    local typeColor = theme[colorKey] or theme.Accent

    local title = rec.Title
    local content = rec.Content
    local hasContent = content ~= ""
    local actions = rec.Actions
    local hasActions = type(actions) == "table" and #actions > 0
    local leftPad = 52
    local textWidth = NOTIFY_WIDTH - leftPad - 34
    local contentHeight = 0
    if hasContent then
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(content, 12, FONT, Vector2.new(textWidth, 1000))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            contentHeight = math.clamp(bounds.Y, 16, 68)
        else
            contentHeight = 34
        end
    end

    local cursor = 12
    local titleY = cursor
    cursor += 18
    local contentY = 0
    if hasContent then
        cursor += 4
        contentY = cursor
        cursor += contentHeight
    end
    local actionsY = 0
    if hasActions then
        cursor += 6
        actionsY = cursor
        cursor += 24
    end
    cursor += 10
    local toastHeight = cursor + 4

    local holder = lib:_new("Frame", {
        Size = UDim2.new(1, 0, 0, toastHeight),
        BackgroundTransparency = 1,
        LayoutOrder = lib._notifOrder,
        ZIndex = 401,
        ClipsDescendants = false,
    }, stack)
    lib._notifOrder += 1

    local card = lib:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        Position = UDim2.fromScale(1.15, 0),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 402,
        ClipsDescendants = false,
    }, holder)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_PANEL) }, card)
    local cardStroke = lib:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(card, "BackgroundColor3", "Elevated")
    bind(cardStroke, "Color", "Stroke")
    bind(cardStroke, "Transparency", "StrokeTransparency")

    local accentBar = lib:_new("Frame", {
        Size = UDim2.new(0, 3, 1, -16),
        Position = UDim2.new(0, 0, 0, 8),
        BackgroundColor3 = typeColor,
        BorderSizePixel = 0,
        ZIndex = 403,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_MICRO) }, accentBar)
    rec._accentBar = accentBar

    local iconSource = rec.Image
    if iconSource == nil or iconSource == "" then
        iconSource = rec.Icon
    end
    if iconSource == nil or iconSource == "" then
        iconSource = defaultIcon
    end
    local iconObj, iconIsText = createIcon(lib, card, iconSource, 26, {
        AnchorPoint = Vector2.new(0, 0),
        Position = UDim2.fromOffset(14, 13),
        ZIndex = 404,
    })
    iconObj.ZIndex = 404
    if iconIsText then
        iconObj.TextColor3 = typeColor
    else
        iconObj.ImageColor3 = typeColor
    end
    rec._iconObj = iconObj
    rec._iconIsText = iconIsText

    local titleLabel = lib:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, titleY),
        Size = UDim2.new(1, -(leftPad + 34), 0, 18),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 404,
    }, card)
    bind(titleLabel, "TextColor3", "Text")
    rec._titleLabel = titleLabel

    local contentLabel = lib:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, contentY),
        Size = UDim2.new(1, -(leftPad + 16), 0, hasContent and contentHeight or 0),
        BackgroundTransparency = 1,
        Text = content,
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Visible = hasContent,
        ZIndex = 404,
    }, card)
    bind(contentLabel, "TextColor3", "SubText")
    rec._contentLabel = contentLabel
    rec._leftPad = leftPad

    -- Type color follows theme refreshes and live SetType calls.
    lib:_listenTheme(notifMaid, function(t)
        local c = t[rec._colorKey] or t.Accent
        if accentBar and accentBar.Parent then
            accentBar.BackgroundColor3 = c
        end
        if iconObj and iconObj.Parent then
            if iconIsText then
                iconObj.TextColor3 = c
            else
                iconObj.ImageColor3 = c
            end
        end
    end)

    local actionRow = nil
    if hasActions then
        actionRow = lib:_new("Frame", {
            Position = UDim2.fromOffset(leftPad, actionsY),
            Size = UDim2.new(1, -(leftPad + 14), 0, 24),
            BackgroundTransparency = 1,
            ZIndex = 404,
        }, card)
        lib:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 6),
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, actionRow)
        rec._relayout = function(extra: number)
            holder.Size = UDim2.new(1, 0, 0, toastHeight + extra)
            if actionRow and actionRow.Parent then
                actionRow.Position = UDim2.fromOffset(leftPad, actionsY + extra)
            end
        end
        local function hoverFill(): Color3
            local current = lib._theme
            local light = (current.Background.R * 0.299 + current.Background.G * 0.587 + current.Background.B * 0.114) > 0.6
            return light and current.Background or current.Elevated
        end
        for index, action in ipairs(actions) do
            local btn = lib:_new("TextButton", {
                Size = UDim2.new(0, 0, 0, 24),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = theme.Interactive,
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                Text = tostring(action.Name or "Action"),
                Font = FONT_MED,
                TextSize = 11,
                TextColor3 = theme.Text,
                AutoButtonColor = false,
                LayoutOrder = index,
                ZIndex = 405,
            }, actionRow)
            lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, btn)
            lib:_new("UIPadding", {
                PaddingLeft = UDim.new(0, 10),
                PaddingRight = UDim.new(0, 10),
            }, btn)
            bind(btn, "BackgroundColor3", "Interactive")
            bind(btn, "TextColor3", "Text")
            notifMaid:Add(btn.MouseEnter:Connect(function()
                btn.BackgroundColor3 = hoverFill()
            end))
            notifMaid:Add(btn.MouseLeave:Connect(function()
                btn.BackgroundColor3 = themeColor("Interactive")
            end))
            notifMaid:Add(btn.MouseButton1Click:Connect(function()
                safeCall(action.Callback)
                rec:_dismissImpl()
            end))
        end
    end

    -- Progress track sits in the reserved bottom strip and hides when unused.
    local track = lib:_new("Frame", {
        Position = UDim2.new(0, leftPad, 1, -12),
        Size = UDim2.new(1, -(leftPad + 14), 0, 3),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 404,
        Visible = rec.Indeterminate or type(rec.Progress) == "number",
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_MICRO) }, track)
    bind(track, "BackgroundColor3", "Interactive")
    local fill = lib:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = typeColor,
        BorderSizePixel = 0,
        ZIndex = 405,
    }, track)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_MICRO) }, fill)
    notifMaid:Add(lib:_listenTheme(notifMaid, function(t)
        local c = t[rec._colorKey] or t.Accent
        if fill and fill.Parent then
            fill.BackgroundColor3 = c
        end
    end))
    local indetMaid = Maid.new()
    local indetKick = 0
    local function paintProgress()
        if not fill or not fill.Parent then
            return
        end
        if rec.Indeterminate then
            track.Visible = true
            fill.Position = UDim2.fromOffset(0, 0)
            fill.Size = UDim2.new(0.3, 0, 1, 0)
        elseif type(rec.Progress) == "number" then
            track.Visible = true
            fill.Position = UDim2.fromOffset(0, 0)
            fill.Size = UDim2.new(math.clamp(rec.Progress, 0, 1), 0, 1, 0)
        else
            track.Visible = false
            fill.Position = UDim2.fromOffset(0, 0)
            fill.Size = UDim2.new(0, 0, 1, 0)
        end
    end
    rec._applyProgress = function()
        if indetMaid then
            indetMaid:Destroy()
            indetMaid = Maid.new()
        end
        paintProgress()
        if rec.Indeterminate then
            local owner = indetMaid
            local still = false
            owner:Add(task.spawn(function()
                while rec._alive and not rec.Dismissed and rec.Indeterminate and owner == indetMaid and not still do
                    fill.Position = UDim2.new(-0.3, 0, 0, 0)
                    local tw = TweenService:Create(
                        fill,
                        TweenInfo.new(1.0, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut),
                        { Position = UDim2.new(1, 0, 0, 0) }
                    )
                    tw:Play()
                    task.wait(1.05)
                    if tw.PlaybackState == Enum.PlaybackState.Playing then
                        tw:Cancel()
                    end
                end
            end))
        end
    end
    -- Kick indeterminate animation when the toast mounts in that state.
    if rec.Indeterminate then
        local kick = task.spawn(function()
            task.wait(0)
            if rec._alive and not rec.Dismissed and rec.Indeterminate and rec._applyProgress then
                rec._applyProgress()
            end
        end)
        notifMaid:Add(kick)
    else
        paintProgress()
    end
    local _ = indetKick

    local closeBtn = lib:_new("TextButton", {
        Position = UDim2.new(1, -30, 0, 8),
        Size = UDim2.fromOffset(22, 22),
        BackgroundColor3 = theme.Interactive,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = ICON_GLYPHS.close,
        Font = FONT_MED,
        TextSize = 14,
        TextColor3 = theme.SubText,
        AutoButtonColor = false,
        ZIndex = 405,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, closeBtn)
    bind(closeBtn, "BackgroundColor3", "Interactive")
    bind(closeBtn, "TextColor3", "SubText")
    notifMaid:Add(closeBtn.MouseEnter:Connect(function()
        closeBtn.BackgroundTransparency = 0
        closeBtn.TextColor3 = themeColor("Text")
    end))
    notifMaid:Add(closeBtn.MouseLeave:Connect(function()
        closeBtn.BackgroundTransparency = 1
        closeBtn.TextColor3 = themeColor("SubText")
    end))
    notifMaid:Add(closeBtn.MouseButton1Click:Connect(function()
        rec:_dismissImpl()
    end))

    -- Hover pauses the auto-dismiss countdown.
    notifMaid:Add(card.MouseEnter:Connect(function()
        rec._hovered = true
    end))
    notifMaid:Add(card.MouseLeave:Connect(function()
        rec._hovered = false
    end))

    local function dismiss()
        if rec.Dismissed then
            return
        end
        rec.Dismissed = true
        rec._alive = false
        if rec.Queued then
            rec.Queued = false
            for i = #lib._notifQueue, 1, -1 do
                if lib._notifQueue[i] == rec then
                    table.remove(lib._notifQueue, i)
                end
            end
            lib:_notifDetach(rec)
            if type(rec.OnDismiss) == "function" then
                safeCall(rec.OnDismiss, rec)
            end
            return
        end
        lib:_notifDetach(rec)
        if indetMaid then
            indetMaid:Destroy()
        end
        local slideOut = TweenService:Create(
            card,
            TweenInfo.new(MOTION.ToastOut, Enum.EasingStyle.Quart, Enum.EasingDirection.In),
            { Position = UDim2.fromScale(1.2, 0) }
        )
        slideOut:Play()
        task.delay(MOTION.ToastOut + 0.02, function()
            notifMaid:Destroy()
        end)
        if type(rec.OnDismiss) == "function" then
            safeCall(rec.OnDismiss, rec)
        end
        lib:_pumpNotifications()
    end
    rec._dismissImpl = dismiss

    notifMaid:AddCleanup(function()
        rec._alive = false
        if holder and holder.Parent then
            holder:Destroy()
        end
    end)

    rec.Holder = holder
    rec.Card = card
    rec._mounted = true
    rec._alive = true
    table.insert(lib._notifActive, rec)
    if rec.Id ~= nil then
        lib._notifById[rec.Id] = rec
    end

    local slideIn = TweenService:Create(
        card,
        TweenInfo.new(MOTION.ToastIn, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
        { Position = UDim2.fromOffset(0, 0) }
    )
    notifMaid:Add(slideIn)
    slideIn:Play()

    local duration = tonumber(rec.Duration)
    if duration and duration > 0 then
        task.spawn(function()
            local remaining = duration
            while rec._alive and not rec.Dismissed and remaining > 0 do
                task.wait(0.05)
                if not rec._hovered then
                    remaining -= 0.05
                end
            end
            if rec._alive and not rec.Dismissed then
                dismiss()
            end
        end)
    end
end

function Library:Notify(options: any?)
    self:_notifEnsureState()
    if type(options) == "string" then
        options = { Content = options }
    end
    options = type(options) == "table" and options or {}
    self:_ensureGui()

    local explicitId = options.Id ~= nil and tostring(options.Id) or nil
    if explicitId then
        local existing = self._notifById[explicitId]
        if existing and not existing.Dismissed then
            if options.Title ~= nil then
                existing.SetTitle(existing, options.Title)
            end
            if options.Content ~= nil then
                existing.SetContent(existing, options.Content)
            end
            if options.Type ~= nil then
                existing.SetType(existing, options.Type)
            end
            if options.Progress ~= nil then
                existing.SetProgress(existing, options.Progress)
            end
            if options.Duration ~= nil then
                existing.Duration = options.Duration
            end
            return existing
        end
    end

    local rec = self:_notifCreate(options, explicitId)
    self:_notifRecordHistory(rec)
    if explicitId then
        self._notifById[explicitId] = rec
    end
    self:_notifMount(rec)
    return rec
end

function Library:GetNotificationHistory(): { any }
    self:_notifEnsureState()
    local out = {}
    for i, entry in ipairs(self._notifHistory) do
        out[i] = {
            Id = entry.Id,
            Type = entry.Type,
            Title = entry.Title,
            Content = entry.Content,
            Timestamp = entry.Timestamp,
        }
    end
    return out
end

function Library:ClearNotificationHistory()
    self:_notifEnsureState()
    table.clear(self._notifHistory)
end

function Library:DismissAllNotifications()
    self:_notifEnsureState()
    for i = #self._notifQueue, 1, -1 do
        local rec = table.remove(self._notifQueue, 1)
        if rec then
            rec.Queued = false
            if rec._dismissImpl then
                rec._dismissImpl()
            else
                rec.Dismissed = true
                self:_notifDetach(rec)
            end
        end
    end
    -- Dismiss iterates the live list via _notifDetach, so snapshot first.
    local snapshot = {}
    for i, rec in ipairs(self._notifActive) do
        snapshot[i] = rec
    end
    for _, rec in ipairs(snapshot) do
        if rec._dismissImpl then
            rec._dismissImpl()
        else
            rec.Dismissed = true
            self:_notifDetach(rec)
        end
    end
end

--==================================================================================
-- ConfigManager — schema-3 profiles in one atomic Config.json
--
--   {
--     SchemaVersion = 3,
--     Active = "pvp", Autoload = "pvp",
--     Profiles = {
--       pvp = { Flags, Theme, Layout, Favorites, Floating, Collapsed,
--               Subtabs, ActiveTab, ToggleKeybind }
--     },
--     Presets = { [name] = { Base, Overrides } }
--   }
--
-- v1/v2 flat files migrate to a "default" profile on first read. Corrupt files
-- are moved aside to Config.json.corrupt before defaults are restored. All
-- writes go through a unique temp file + rename (writeFileAtomic).
--==================================================================================

local function serializeValue(value: any): any
    local kind = typeof(value)
    if kind == "Color3" then
        return { __type = "Color3", R = value.R, G = value.G, B = value.B }
    elseif kind == "EnumItem" then
        return value.Name
    elseif type(value) == "table" then
        local out = {}
        for key, item in pairs(value) do
            local encoded = serializeValue(item)
            if encoded ~= nil then
                out[key] = encoded
            end
        end
        return out
    elseif type(value) == "boolean" or type(value) == "number" or type(value) == "string" then
        return value
    end
    return nil
end

local function deserializeValue(value: any): any
    if type(value) == "table" then
        if value.__type == "Color3" then
            return Color3.new(
                math.clamp(tonumber(value.R) or 0, 0, 1),
                math.clamp(tonumber(value.G) or 0, 0, 1),
                math.clamp(tonumber(value.B) or 0, 0, 1)
            )
        end
        local out = {}
        for key, item in pairs(value) do
            if key ~= "__type" then
                out[key] = deserializeValue(item)
            end
        end
        return out
    end
    return value
end

local function cleanProfileName(name: any): string?
    if type(name) ~= "string" then
        return nil
    end
    local clean = name:gsub("[%c]", " "):match("^%s*(.-)%s*$") or ""
    clean = clean:gsub("%s+", " ")
    if clean == "" then
        return nil
    end
    if #clean > 32 then
        clean = clean:sub(1, 32):match("^%s*(.-)%s*$") or clean:sub(1, 32)
    end
    return clean
end

--==================================================================================
-- Snapshot sanitization (Stage 5C)
--
-- Anything read from Config.json, a named profile, or the clipboard passes
-- through here before it can touch the UI: unknown keys are dropped, shapes
-- are checked, numbers are clamped and NaN/inf are rejected. A snapshot with
-- no recognizable section at all is rejected (nil) so ImportProfile can say so.
--==================================================================================

local SNAPSHOT_FLAG_LIMIT = 512
local SNAPSHOT_ID_LIMIT = 512
local SNAPSHOT_COL_LIMIT = 3
local SNAPSHOT_COLUMN_CARDS = 256

local function finiteNumber(value: any, min: number, max: number): number?
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return nil
    end
    return math.clamp(n, min, max)
end

local function sanitizeFlagValue(value: any, depth: number?): any
    local d = depth or 0
    local kind = typeof(value)
    if kind == "boolean" or kind == "string" then
        return value
    elseif kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then
            return nil
        end
        return value
    elseif kind == "Color3" then
        return { __type = "Color3", R = value.R, G = value.G, B = value.B }
    elseif type(value) == "table" and d < 4 then
        local out = {}
        local count = 0
        for key, item in pairs(value) do
            if count >= 256 then
                break
            end
            local keyKind = type(key)
            if keyKind == "string" or keyKind == "number" then
                local clean = sanitizeFlagValue(item, d + 1)
                if clean ~= nil then
                    out[key] = clean
                    count += 1
                end
            end
        end
        return out
    end
    return nil
end

local function sanitizeThemeState(raw: any): any?
    if type(raw) == "string" then
        return raw
    end
    if type(raw) ~= "table" then
        return nil
    end
    local base = type(raw.Base) == "string" and raw.Base or "Default"
    local overrides: any = {}
    if raw.Overrides ~= nil and type(raw.Overrides) ~= "table" then
        return nil
    end
    if type(raw.Overrides) == "table" then
        for key, value in pairs(raw.Overrides) do
            if type(key) == "string" then
                if THEME_COLOR_SET[key] and type(value) == "table" and value.__type == "Color3" then
                    overrides[key] = {
                        __type = "Color3",
                        R = finiteNumber(value.R, 0, 1) or 0,
                        G = finiteNumber(value.G, 0, 1) or 0,
                        B = finiteNumber(value.B, 0, 1) or 0,
                    }
                elseif THEME_NUMBER_KEYS[key] ~= nil then
                    local spec = THEME_NUMBER_KEYS[key]
                    local n = finiteNumber(value, spec[1], spec[2])
                    if n ~= nil then
                        overrides[key] = n
                    end
                end
            end
        end
    end
    return { Base = base, Overrides = overrides }
end

local function sanitizeIdList(raw: any): { string }
    local out: { string } = {}
    if type(raw) ~= "table" then
        return out
    end
    for _, id in ipairs(raw) do
        if #out >= SNAPSHOT_ID_LIMIT then
            break
        end
        if type(id) == "string" and #id > 0 and #id <= 128 then
            out[#out + 1] = id
        end
    end
    return out
end

local function sanitizeSnapshot(raw: any): any?
    if type(raw) ~= "table" then
        return nil
    end
    local out: any = {}
    local known = 0

    if type(raw.Flags) == "table" then
        local flags: any = {}
        local count = 0
        for flag, value in pairs(raw.Flags) do
            if count >= SNAPSHOT_FLAG_LIMIT then
                break
            end
            if type(flag) == "string" and #flag > 0 and #flag <= 128 then
                local clean = sanitizeFlagValue(value)
                if clean ~= nil then
                    flags[flag] = clean
                    count += 1
                end
            end
        end
        out.Flags = flags
        known += 1
    end

    local theme = sanitizeThemeState(raw.Theme)
    if theme ~= nil then
        out.Theme = theme
        known += 1
    end

    if type(raw.Layout) == "table" then
        local layout: any = {}
        local pages = 0
        for subId, cols in pairs(raw.Layout) do
            if pages >= 64 then
                break
            end
            if type(subId) == "string" and #subId > 0 and #subId <= 128 and type(cols) == "table" then
                local cleanCols: any = {}
                local colOut = 0
                for ci = 1, math.min(#cols, SNAPSHOT_COL_LIMIT) do
                    local col = cols[ci]
                    if type(col) == "table" then
                        local ids: { string } = {}
                        for i = 1, math.min(#col, SNAPSHOT_COLUMN_CARDS) do
                            local id = col[i]
                            if type(id) == "string" and #id > 0 and #id <= 128 then
                                ids[#ids + 1] = id
                            end
                        end
                        colOut += 1
                        cleanCols[colOut] = ids
                    end
                end
                layout[subId] = cleanCols
                pages += 1
            end
        end
        out.Layout = layout
        known += 1
    end

    if type(raw.Favorites) == "table" then
        out.Favorites = sanitizeIdList(raw.Favorites)
        known += 1
    end

    if type(raw.Floating) == "table" then
        local floating: any = {}
        local count = 0
        for cardId, pos in pairs(raw.Floating) do
            if count >= SNAPSHOT_ID_LIMIT then
                break
            end
            if type(cardId) == "string" and #cardId > 0 and #cardId <= 128 and type(pos) == "table" then
                floating[cardId] = {
                    X = finiteNumber(pos.X, -20000, 20000) or 0,
                    Y = finiteNumber(pos.Y, -20000, 20000) or 0,
                    W = finiteNumber(pos.W, FLOAT_MIN_WIDTH, FLOAT_MAX_WIDTH) or FLOAT_WIDTH,
                }
                count += 1
            end
        end
        out.Floating = floating
        known += 1
    end

    if type(raw.Collapsed) == "table" then
        local collapsed: any = {}
        local count = 0
        for cardId, state in pairs(raw.Collapsed) do
            if count >= SNAPSHOT_ID_LIMIT then
                break
            end
            if type(cardId) == "string" and #cardId > 0 and #cardId <= 128 and type(state) == "boolean" then
                collapsed[cardId] = state
                count += 1
            end
        end
        out.Collapsed = collapsed
        known += 1
    end

    if type(raw.Subtabs) == "table" then
        local subtabs: any = {}
        local count = 0
        for tabId, subId in pairs(raw.Subtabs) do
            if count >= SNAPSHOT_ID_LIMIT then
                break
            end
            if type(tabId) == "string" and type(subId) == "string" and #tabId > 0 and #tabId <= 128 and #subId > 0 and #subId <= 128 then
                subtabs[tabId] = subId
                count += 1
            end
        end
        out.Subtabs = subtabs
        known += 1
    end

    if type(raw.ActiveTab) == "string" and #raw.ActiveTab > 0 and #raw.ActiveTab <= 128 then
        out.ActiveTab = raw.ActiveTab
        known += 1
    end

    if type(raw.ToggleKeybind) == "string" and #raw.ToggleKeybind > 0 and #raw.ToggleKeybind <= 32 then
        out.ToggleKeybind = raw.ToggleKeybind
        known += 1
    end

    if type(raw.Ui) == "table" then
        local ui: any = {}
        if type(raw.Ui.KeybindOverlay) == "boolean" then
            ui.KeybindOverlay = raw.Ui.KeybindOverlay
        end
        out.Ui = ui
        known += 1
    end

    if known == 0 then
        return nil
    end
    return out
end

local ConfigManager = {}
ConfigManager.__index = ConfigManager

function ConfigManager.new(win: any)
    return setmetatable({ _win = win }, ConfigManager)
end

function Library:_configPath(): string
    local folder = self._config.FolderName
    if type(folder) ~= "string" or folder == "" then
        folder = DEFAULT_CONFIG_FOLDER
    end
    local fileName = self._config.FileName
    if type(fileName) ~= "string" or fileName == "" then
        fileName = DEFAULT_CONFIG_FILE
    end
    if not fileName:lower():match("%.json$") then
        fileName ..= ".json"
    end
    return folder .. "/" .. fileName
end

-- Reads Config.json once per session into memory. Missing, unreadable or
-- corrupt files silently yield an empty store (corrupt ones are backed up).
function Library:_loadConfigStore(force: boolean?): any
    if self._storeLoaded and not force then
        return self
    end
    self._storeLoaded = true
    self._profiles = {}
    self._themePresets = {}
    self._profileActive = nil
    self._profileAutoload = nil

    local raw: string? = nil
    if hasFileApi() then
        local path = self:_configPath()
        if fileExists(path) then
            local okRead, data = readFileSafe(path)
            if okRead and type(data) == "string" and data ~= "" then
                raw = data
            end
        end
    elseif type(self._memoryConfig) == "string" then
        raw = self._memoryConfig
    end
    if not raw then
        return self
    end

    local okDecode, decoded = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not okDecode or type(decoded) ~= "table" then
        if hasFileApi() then
            local path = self:_configPath()
            local moved = false
            if type(renamefile) == "function" then
                moved = pcall(renamefile, path, path .. ".corrupt")
            end
            if not moved then
                writeFileSafe(path .. ".corrupt", raw)
                deleteFileSafe(path)
            end
        end
        warn("[OllieUI] Config.json was corrupt — backed up to Config.json.corrupt and reset.")
        return self
    end

    if type(decoded.Profiles) == "table" then
        for name, snapshot in pairs(decoded.Profiles) do
            local clean = cleanProfileName(name)
            if clean and type(snapshot) == "table" then
                local safe = sanitizeSnapshot(snapshot)
                if safe ~= nil then
                    self._profiles[clean] = safe
                end
            end
        end
        if type(decoded.Presets) == "table" then
            for name, preset in pairs(decoded.Presets) do
                local cleanPreset = type(name) == "string" and type(preset) == "table" and sanitizeThemeState(preset) or nil
                if cleanPreset ~= nil then
                    self._themePresets[name] = cleanPreset
                end
            end
        end
        if type(decoded.Active) == "string" and self._profiles[decoded.Active] then
            self._profileActive = decoded.Active
        end
        if type(decoded.Autoload) == "string" and self._profiles[decoded.Autoload] then
            self._profileAutoload = decoded.Autoload
        end
    elseif type(decoded.Flags) == "table" or type(decoded.Theme) == "string" then
        -- Schema v1/v2: flat Flags + Theme string. Keep it as profile "default".
        local legacy: any = { Flags = type(decoded.Flags) == "table" and decoded.Flags or {} }
        if type(decoded.Theme) == "string" then
            legacy.Theme = { Base = decoded.Theme, Overrides = {} }
        end
        if type(decoded.ToggleKeybind) == "string" then
            legacy.ToggleKeybind = decoded.ToggleKeybind
        end
        local safeLegacy = sanitizeSnapshot(legacy)
        if safeLegacy ~= nil then
            self._profiles.default = safeLegacy
            self._profileActive = "default"
        end
    end

    local version = tonumber(decoded.SchemaVersion) or 1
    if version > CONFIG_SCHEMA_VERSION then
        warn(`[OllieUI] config schema v{version} is newer than supported v{CONFIG_SCHEMA_VERSION}; loading known fields`)
    end
    return self
end

function Library:_writeConfigFile(): boolean
    local payload: any = {
        SchemaVersion = CONFIG_SCHEMA_VERSION,
        Active = self._profileActive,
        Autoload = self._profileAutoload,
        Profiles = self._profiles,
        Presets = self._themePresets,
    }
    local okEncode, json = pcall(function()
        return HttpService:JSONEncode(payload)
    end)
    if not okEncode or type(json) ~= "string" then
        warn("[OllieUI] failed to encode configuration: " .. tostring(json))
        return false
    end
    if hasFileApi() then
        local folder = self._config.FolderName
        if type(folder) ~= "string" or folder == "" then
            folder = DEFAULT_CONFIG_FOLDER
        end
        ensureFolder(folder)
        return writeFileAtomic(self:_configPath(), json)
    end
    self._memoryConfig = json
    return true
end

function Library:_firstWindow(): any
    for _, win in ipairs(self._windows) do
        if not win.Destroyed then
            return win
        end
    end
    return nil
end

--==================================================================================
-- Per-window flag scoping (Stage 5C, R9)
--
-- Every window owns `_flags` and `_elementsByFlag`. Library.Flags and
-- Library._elementsByFlag mirror the first live window so single-window
-- scripts (Library.Flags.flag) behave exactly as before; a second window's
-- flags never overwrite the first window's state or snapshot.
--==================================================================================

function Library:_isPrimaryWindow(win: any): boolean
    if win == nil then
        return false
    end
    local first = self:_firstWindow()
    if first then
        return first == win
    end
    -- Window still under construction: it will be the first one.
    return #self._windows == 0
end

function Library:_setFlag(win: any, flag: string?, value: any)
    if flag == nil then
        return
    end
    if win then
        if type(win._flags) ~= "table" then
            win._flags = {}
        end
        win._flags[flag] = value
    end
    if win == nil or self:_isPrimaryWindow(win) then
        self.Flags[flag] = value
    end
end

function Library:_registerFlag(win: any, el: any)
    local flag = el and el.Flag
    if flag == nil then
        return
    end
    if win then
        if type(win._elementsByFlag) ~= "table" then
            win._elementsByFlag = {}
        end
        win._elementsByFlag[flag] = el
    end
    if win == nil or self:_isPrimaryWindow(win) then
        self._elementsByFlag[flag] = el
    end
end

function Library:_unregisterFlag(win: any, flag: any, el: any)
    if flag == nil then
        return
    end
    if win and type(win._elementsByFlag) == "table" and win._elementsByFlag[flag] == el then
        win._elementsByFlag[flag] = nil
    end
    if self._elementsByFlag[flag] == el then
        self._elementsByFlag[flag] = nil
    end
end

-- Re-points the library-level mirrors at the new first live window after the
-- previous primary window is destroyed.
function Library:_reprimaryWindow()
    table.clear(self.Flags)
    table.clear(self._elementsByFlag)
    local win = self:_firstWindow()
    if not win then
        return
    end
    if type(win._flags) == "table" then
        for flag, value in pairs(win._flags) do
            self.Flags[flag] = value
        end
    end
    if type(win._elementsByFlag) == "table" then
        for flag, el in pairs(win._elementsByFlag) do
            if not el._destroyed then
                self._elementsByFlag[flag] = el
            end
        end
    end
end

function Library:_syncConfigWindows()
    for _, win in ipairs(self._windows) do
        if not win.Destroyed and type(win._syncConfigUI) == "function" then
            win:_syncConfigUI()
        end
    end
end

-- Snapshots the live UI: element flags, theme customization, per-page card
-- layout (column assignment + order), favorites, collapsed cards, floating
-- panel positions, active subtabs and the toggle keybind.
function Library:_takeSnapshot(win: any): any
    local snapshot: any = {
        Flags = {},
        Theme = self:GetThemeState(),
        Layout = {},
        Favorites = {},
        Floating = {},
        Collapsed = {},
        Subtabs = {},
    }
    local flagSource = self.Flags
    if win and not self:_isPrimaryWindow(win) and type(win._flags) == "table" then
        flagSource = win._flags
    end
    for flag, value in pairs(flagSource) do
        local encoded = serializeValue(value)
        if encoded ~= nil then
            snapshot.Flags[flag] = encoded
        end
    end
    if win then
        if win.ToggleKey then
            snapshot.ToggleKeybind = win.ToggleKey.Name
        end
        if type(win._snapshotLayout) == "function" then
            snapshot.Layout = win:_snapshotLayout()
        end
        if type(win._snapshotFavorites) == "function" then
            snapshot.Favorites = win:_snapshotFavorites()
        end
        if type(win._snapshotFloating) == "function" then
            snapshot.Floating = win:_snapshotFloating()
        end
        if type(win._snapshotCollapsed) == "function" then
            snapshot.Collapsed = win:_snapshotCollapsed()
        end
        if type(win._snapshotSubtabs) == "function" then
            snapshot.Subtabs = win:_snapshotSubtabs()
        end
        if type(win._snapshotActiveTab) == "function" then
            snapshot.ActiveTab = win:_snapshotActiveTab()
        end
        if type(win._snapshotUi) == "function" then
            snapshot.Ui = win:_snapshotUi()
        end
    end
    return snapshot
end

-- Applies a stored snapshot to a window: flags through each element's
-- _silentSet (callbacks suppressed), theme through the live theme engine, then
-- the window's own layout/favorites/floating restore.
function Library:_applySnapshot(win: any, snapshot: any): boolean
    if type(snapshot) ~= "table" then
        return false
    end
    -- Defensive pass: even an in-memory snapshot may have been edited by hand
    -- or decoded from untrusted JSON. Bad shapes never reach the UI.
    local cleanSnapshot = sanitizeSnapshot(snapshot)
    if cleanSnapshot == nil then
        return false
    end
    snapshot = cleanSnapshot
    self._loadingConfig = true

    if type(snapshot.Theme) == "table" then
        self:ApplyThemeState(snapshot.Theme)
    elseif type(snapshot.Theme) == "string" and self.Themes[snapshot.Theme] then
        self:ChangeTheme(snapshot.Theme)
    end

    if type(snapshot.Flags) == "table" then
        local winRegistry = win and type(win._elementsByFlag) == "table" and win._elementsByFlag or nil
        local primary = win == nil or self:_isPrimaryWindow(win)
        for flag, rawValue in pairs(snapshot.Flags) do
            local value = deserializeValue(rawValue)
            local el = winRegistry and winRegistry[flag] or nil
            if el ~= nil and el._destroyed then
                el = nil
            end
            if el == nil and primary then
                el = self._elementsByFlag[flag]
                if el ~= nil and el._destroyed then
                    el = nil
                end
            end
            if el and type(el._silentSet) == "function" then
                local okSet, err = pcall(el._silentSet, value)
                if not okSet then
                    warn(`[OllieUI] config apply failed for flag "{tostring(flag)}": {tostring(err)}`)
                end
            else
                self:_setFlag(win, flag, value)
            end
        end
    end

    if win then
        if type(win._applySnapshotLayout) == "function" then
            win:_applySnapshotLayout(snapshot)
        end
        if type(snapshot.ToggleKeybind) == "string" then
            win:_applyToggleKeybindName(snapshot.ToggleKeybind)
        end
        if type(win._applySnapshotUi) == "function" then
            win:_applySnapshotUi(snapshot.Ui)
        end
    end

    self._loadingConfig = false
    if win and type(win._syncConfigUI) == "function" then
        win:_syncConfigUI()
    end
    return true
end

-- Debounced auto-save (1.2 s after the last mutation) into the active profile.
-- Remembers which window changed last so a two-window setup autosaves the
-- window the user actually touched, falling back to the first live window.
function Library:_scheduleSave(win: any?)
    if not self._config.Enabled or self._loadingConfig or self._destroyed then
        return
    end
    if win and not win.Destroyed then
        self._saveWindow = win
    end
    self._saveToken += 1
    local token = self._saveToken
    task.delay(1.2, function()
        if self._destroyed or token ~= self._saveToken then
            return
        end
        local target = self._saveWindow
        if not target or target.Destroyed then
            target = self:_firstWindow()
        end
        if target then
            local name = self._profileActive or "default"
            self:_saveProfile(name, target)
            if target._syncConfigUI then
                target:_syncConfigUI()
            end
        end
    end)
end

function Library:_saveProfile(name: string, win: any): boolean
    self:_loadConfigStore()
    self._profiles[name] = self:_takeSnapshot(win)
    self._profileActive = name
    return self:_writeConfigFile()
end

-- Public config surface -----------------------------------------------------------

function Library:SaveProfile(name: any, win: any?): (boolean, string)
    local clean = cleanProfileName(name)
    if not clean then
        return false, "Enter a config name first."
    end
    local target = win or self:_firstWindow()
    if not target then
        return false, "No window is open."
    end
    local ok = self:_saveProfile(clean, target)
    if target._syncConfigUI then
        target:_syncConfigUI()
    end
    return ok, ok and (`Saved "{clean}" to {self:_configPath()}`) or "Failed to write Config.json"
end

function Library:LoadProfile(name: any, win: any?): (boolean, string)
    local clean = cleanProfileName(name)
    if not clean then
        return false, "Pick or type a config name first."
    end
    self:_loadConfigStore()
    local snapshot = self._profiles[clean]
    if type(snapshot) ~= "table" then
        return false, (`No config named "{clean}"`)
    end
    local target = win or self:_firstWindow()
    if not target then
        return false, "No window is open."
    end
    self:_applySnapshot(target, snapshot)
    self._profileActive = clean
    self:_writeConfigFile()
    if target._syncConfigUI then
        target:_syncConfigUI()
    end
    return true, (`Loaded "{clean}"`)
end

function Library:DeleteProfile(name: any): (boolean, string)
    local clean = cleanProfileName(name)
    if not clean then
        return false, "Pick a config name first."
    end
    self:_loadConfigStore()
    if self._profiles[clean] == nil then
        return false, (`No config named "{clean}"`)
    end
    self._profiles[clean] = nil
    if self._profileActive == clean then
        self._profileActive = nil
    end
    if self._profileAutoload == clean then
        self._profileAutoload = nil
    end
    self:_writeConfigFile()
    self:_syncConfigWindows()
    return true, (`Deleted "{clean}"`)
end

function Library:RenameProfile(oldName: any, newName: any): (boolean, string)
    local from = cleanProfileName(oldName)
    local to = cleanProfileName(newName)
    if not from or not to then
        return false, "Both names are required."
    end
    if from == to then
        return false, "Names are identical."
    end
    self:_loadConfigStore()
    if self._profiles[from] == nil then
        return false, (`No config named "{from}"`)
    end
    if self._profiles[to] ~= nil then
        return false, (`"{to}" already exists`)
    end
    self._profiles[to] = self._profiles[from]
    self._profiles[from] = nil
    if self._profileActive == from then
        self._profileActive = to
    end
    if self._profileAutoload == from then
        self._profileAutoload = to
    end
    self:_writeConfigFile()
    self:_syncConfigWindows()
    return true, (`Renamed "{from}" to "{to}"`)
end

function Library:ListProfiles(): { string }
    self:_loadConfigStore()
    local out: { string } = {}
    for name in pairs(self._profiles) do
        out[#out + 1] = name
    end
    table.sort(out)
    return out
end

function Library:SetAutoloadProfile(name: any): (boolean, string)
    local clean = cleanProfileName(name)
    if not clean then
        return false, "Pick a config to autoload."
    end
    self:_loadConfigStore()
    if self._profiles[clean] == nil then
        return false, (`No config named "{clean}"`)
    end
    self._profileAutoload = clean
    self:_writeConfigFile()
    self:_syncConfigWindows()
    return true, (`"{clean}" will autoload on start`)
end

function Library:GetAutoloadProfile(): string?
    self:_loadConfigStore()
    return self._profileAutoload
end

function Library:GetActiveProfile(): string?
    self:_loadConfigStore()
    return self._profileActive
end

function Library:ExportProfile(name: any): (string?, string?)
    local clean = cleanProfileName(name or self._profileActive or "default")
    if not clean then
        return nil, "No config selected."
    end
    local win = self:_firstWindow()
    local snapshot = (win and self._profileActive == clean) and self:_takeSnapshot(win) or self._profiles[clean]
    if type(snapshot) ~= "table" then
        return nil, (`No config named "{clean}"`)
    end
    local ok, json = pcall(function()
        return HttpService:JSONEncode(snapshot)
    end)
    if not ok then
        return nil, "Failed to encode config."
    end
    return json, nil
end

function Library:ImportProfile(name: any, json: string): (boolean, string)
    local clean = cleanProfileName(name)
    if not clean then
        return false, "Enter a config name first."
    end
    if type(json) ~= "string" or json:match("^%s*$") then
        return false, "Paste config JSON first."
    end
    local ok, decoded = pcall(function()
        return HttpService:JSONDecode(json)
    end)
    if not ok or type(decoded) ~= "table" then
        return false, "That is not valid config JSON."
    end
    -- Reject anything that is not a recognizable profile; sanitize the rest.
    local cleanSnapshot = sanitizeSnapshot(decoded)
    if cleanSnapshot == nil then
        return false, "That JSON is not a MittensUI config profile."
    end
    self:_loadConfigStore()
    self._profiles[clean] = cleanSnapshot
    if not self:_writeConfigFile() then
        return false, "Failed to write Config.json"
    end
    self:_syncConfigWindows()
    return true, (`Imported "{clean}"`)
end

-- Legacy entry points (Rayfield-compatible) ---------------------------------------

function Library:SaveConfiguration(silent: boolean?): boolean
    local win = self:_firstWindow()
    if not win then
        return false
    end
    local name = self._profileActive or "default"
    local ok = self:_saveProfile(name, win)
    if win._syncConfigUI then
        win:_syncConfigUI()
    end
    if not silent then
        self:Notify({
            Title = "Configuration",
            Content = ok and (`Saved "{name}" to {self:_configPath()}`) or "Failed to write Config.json",
            Duration = ok and 3 or 5,
        })
    end
    return ok
end

function Library:LoadConfiguration(silent: boolean?): boolean
    self:_loadConfigStore()
    local name = self._profileAutoload or self._profileActive or "default"
    local snapshot = self._profiles[name]
    if type(snapshot) ~= "table" then
        -- Fall back to the only profile if there is exactly one.
        local names = self:ListProfiles()
        if #names == 1 then
            name = names[1]
            snapshot = self._profiles[name]
        end
    end
    local win = self:_firstWindow()
    if type(snapshot) ~= "table" or not win then
        if not silent then
            self:Notify({ Title = "Configuration", Content = (`No saved config at {self:_configPath()}`), Duration = 4 })
        end
        return false
    end
    local ok = self:_applySnapshot(win, snapshot)
    self._profileActive = name
    if not silent then
        self:Notify({
            Title = "Configuration",
            Content = ok and (`Loaded "{name}" from {self:_configPath()}`) or "Failed to load config.",
            Duration = ok and 3 or 5,
        })
    end
    return ok
end

-- Window-facing manager (Window.Config) --------------------------------------------

function ConfigManager:Save(name: any?, silent: boolean?): (boolean, string)
    local win = self._win
    local clean = cleanProfileName(name or (win._configNameInput and win._configNameInput.Value) or "")
    if not clean then
        return false, "Enter a config name first."
    end
    local ok, msg = Library:SaveProfile(clean, win)
    if not silent then
        Library:Notify({ Title = "Config Manager", Content = msg, Duration = ok and 3 or 5 })
    end
    return ok, msg
end

function ConfigManager:Load(name: any?, silent: boolean?): (boolean, string)
    local win = self._win
    local clean = cleanProfileName(name or win._configSelected or (win._configNameInput and win._configNameInput.Value) or "")
    if not clean then
        return false, "Pick or type a config name first."
    end
    local ok, msg = Library:LoadProfile(clean, win)
    if not silent then
        Library:Notify({ Title = "Config Manager", Content = msg, Duration = ok and 3 or 5 })
    end
    return ok, msg
end

function ConfigManager:Delete(name: any?, silent: boolean?): (boolean, string)
    local win = self._win
    local clean = cleanProfileName(name or win._configSelected or (win._configNameInput and win._configNameInput.Value) or "")
    if not clean then
        return false, "Pick a config name first."
    end
    local ok, msg = Library:DeleteProfile(clean)
    if not silent then
        Library:Notify({ Title = "Config Manager", Content = msg, Duration = ok and 3 or 5 })
    end
    return ok, msg
end

function ConfigManager:Rename(oldName: any?, newName: any?, silent: boolean?): (boolean, string)
    local win = self._win
    local from = cleanProfileName(oldName or win._configSelected or "")
    local to = cleanProfileName(newName or (win._configNameInput and win._configNameInput.Value) or "")
    if not from or not to then
        return false, "Pick a saved config and type the new name."
    end
    local ok, msg = Library:RenameProfile(from, to)
    if ok then
        win._configSelected = to
        if win._configNameInput then
            win:_setConfigNameText(to)
        end
    end
    if not silent then
        Library:Notify({ Title = "Config Manager", Content = msg, Duration = ok and 3 or 5 })
    end
    return ok, msg
end

function ConfigManager:List(): { string }
    return Library:ListProfiles()
end

function ConfigManager:GetActive(): string?
    return Library:GetActiveProfile()
end

function ConfigManager:GetAutoload(): string?
    return Library:GetAutoloadProfile()
end

function ConfigManager:SetAutoload(name: any?, silent: boolean?): (boolean, string)
    local win = self._win
    local clean = cleanProfileName(name or win._configSelected or (win._configNameInput and win._configNameInput.Value) or "")
    if not clean then
        return false, "Pick a saved config first."
    end
    local ok, msg = Library:SetAutoloadProfile(clean)
    if not silent then
        Library:Notify({ Title = "Config Manager", Content = msg, Duration = ok and 3 or 5 })
    end
    return ok, msg
end

function ConfigManager:Refresh(note: boolean?): (boolean, string)
    Library:_loadConfigStore(true)
    if self._win._refreshConfigList then
        self._win:_refreshConfigList()
    end
    if note then
        Library:Notify({ Title = "Config Manager", Content = "Reloaded Config.json from disk.", Duration = 3 })
    end
    return true, "reloaded"
end

function ConfigManager:Export(name: any?): string?
    local json = Library:ExportProfile(name or self._win._configSelected or self._win._configNameInput and self._win._configNameInput.Value)
    if json then
        copyToClipboard(json)
    end
    return json
end

function ConfigManager:Import(name: any?, json: string?): (boolean, string)
    return Library:ImportProfile(name or self._win._configNameInput and self._win._configNameInput.Value, json or "")
end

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

--==================================================================================
-- Element builders: shared helpers
--==================================================================================

local function formatNumber(n: number): string
    if math.abs(n - math.floor(n + 0.5)) < 1e-9 then
        local rounded = math.floor(n + 0.5)
        if rounded == 0 then
            return "0"
        end
        return tostring(rounded)
    end
    local text = string.format("%.4f", n)
    text = text:gsub("0+$", ""):gsub("%.$", "")
    if text == "-0" or text == "" then
        return "0"
    end
    return text
end

-- 9-slice plate over a control surface. bindKey keeps the tint on a theme token;
-- omit bindKey when the caller paints ImageColor3 from a live state (hover/toggle).
local function attachPlate(win: any, parent: Instance, key: string, props: { [string]: any }?, bindKey: string?)
    local plate = createAssetImage(win, parent, key, props)
    -- Plates default to a neutral tint in the manifest, so createAssetImage never
    -- fires its tint callback for them; bind the token here so theme switches land.
    if plate and bindKey then
        win:_bind(plate, "ImageColor3", bindKey)
    end
    return plate
end

-- Lifts a card between Elevated (rest) and Interactive (hover) on both the
-- procedural frame fill and the 9-slice plate when the asset pack resolves.
local function tintCard(card: Instance, plate: Instance?, key: string)
    local color = themeColor(key)
    card.BackgroundColor3 = color
    if plate then
        plate.ImageColor3 = color
    end
end

-- Flat Oasis-style control card: sits one step above the module card fill so
-- nested controls read as tiles, not cutouts. Returns (card, nil).
local function makeCard(win: any, tab: any, height: number, parentOverride: Instance?)
    local theme = Library._theme
    local parent = parentOverride or tab._page
    local card = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        LayoutOrder = win:_order(tab._page),
        ClipsDescendants = false,
        ZIndex = 6,
    }, parent)
    win:_corner(card, R_CARD)
    win:_stroke(card, 1)
    win:_bind(card, "BackgroundColor3", "Elevated")
    return card, nil
end

local function makeNameLabel(win: any, card: Instance, text: string, widthOffset: number?, headerHeight: number?)
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SPACE_3, 0),
        Size = headerHeight and UDim2.new(1, -(widthOffset or 24), 0, headerHeight) or UDim2.new(1, -(widthOffset or 24), 1, 0),
        BackgroundTransparency = 1,
        Text = text,
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Control,
        TextColor3 = themeColor("Text"),
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(label, "TextColor3", "Text")
    return label
end

local DESCRIPTION_EXTRA = 18

local function removeFromList(list: { any }?, target: any)
    if type(list) ~= "table" then
        return
    end
    for i = #list, 1, -1 do
        if list[i] == target then
            table.remove(list, i)
        end
    end
end

-- Fires the legacy `Callback` and every `OnChanged` listener on the element
-- with the same argument list, so old and new call sites stay in lockstep.
local function fireChange(el: any, opts: any, ...: any)
    if type(opts) == "table" and type(opts.Callback) == "function" then
        safeCall(opts.Callback, ...)
    end
    if el and el._listeners then
        for _, fn in ipairs(el._listeners) do
            safeCall(fn, ...)
        end
    end
end

local function initElement(el: any, win: any, tab: any, searchable: boolean?, opts: any)
    el._win = win
    el._tab = tab
    el._origin = el.Container and el.Container.Parent or tab._page
    el._searchable = (searchable ~= false) and tab._isUserTab == true and el.Container ~= nil
    el._destroyed = false
    el._listeners = {}
    el.Visible = true
    el.Disabled = false
    el.Description = ""

    local container = el.Container
    local baseHeight = 0
    if container and container:IsA("GuiObject") and container.Size.Y.Scale == 0 then
        baseHeight = container.Size.Y.Offset
    end
    el._baseHeight = baseHeight

    -- Disabled shade: an active overlay swallows pointer input so a disabled
    -- control cannot be clicked, dragged or focused. Button opts out and dims
    -- itself through its style painter instead.
    if container and el._veilEnabled ~= false then
        local veil = win:_new("Frame", {
            Name = "DisabledShade",
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = themeColor("Surface"),
            BackgroundTransparency = OPACITY.Disabled,
            BorderSizePixel = 0,
            Visible = false,
            Active = true,
            ZIndex = 40,
        }, container)
        win:_corner(veil, R_CARD)
        win:_bind(veil, "BackgroundColor3", "Surface")
        el._veil = veil
    end

    if container and el._descriptionEnabled ~= false then
        local descLabel = win:_new("TextLabel", {
            Name = "Description",
            Position = UDim2.new(0, 12, 0, math.max(0, baseHeight - 4)),
            Size = UDim2.new(1, -24, 0, 16),
            BackgroundTransparency = 1,
            Text = "",
            Font = FONT,
            TextSize = 11,
            TextColor3 = themeColor("SubText"),
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Visible = false,
            ZIndex = 9,
        }, container)
        win:_bind(descLabel, "TextColor3", "SubText")
        el._descLabel = descLabel
        if el._titleLabel then
            el._titleSize = el._titleLabel.Size
        end
    end

    local function layoutDescription(hasDesc: boolean)
        if not container or not el._descLabel then
            return
        end
        local extra = hasDesc and DESCRIPTION_EXTRA or 0
        local size = container.Size
        container.Size = UDim2.new(size.X.Scale, size.X.Offset, 0, baseHeight + extra)
        el._descLabel.Text = hasDesc and el.Description or ""
        el._descLabel.Visible = hasDesc
        el._descLabel.Position = UDim2.new(0, 12, 0, math.max(0, baseHeight - 4))
        if el._titleLabel and el._titleSize then
            if hasDesc then
                el._titleLabel.Size = UDim2.new(el._titleSize.X.Scale, el._titleSize.X.Offset, 0, baseHeight)
            else
                el._titleLabel.Size = el._titleSize
            end
        end
        if el._onDescription then
            el._onDescription(hasDesc, baseHeight, extra)
        end
    end

    el.SetVisible = function(self, visible: any)
        if self._destroyed then
            return self
        end
        self.Visible = visible ~= false
        if self.Container then
            self.Container.Visible = self.Visible
        end
        if self._onVisibilityChanged then
            self._onVisibilityChanged(self.Visible)
        end
        return self
    end

    el.SetDisabled = function(self, disabled: any)
        if self._destroyed then
            return self
        end
        self.Disabled = disabled == true
        if self._veil then
            self._veil.Visible = self.Disabled
        end
        if self._onDisabledChanged then
            self._onDisabledChanged(self.Disabled)
        end
        return self
    end

    el.SetDescription = function(self, text: any)
        if self._destroyed then
            return self
        end
        local value = text == nil and "" or tostring(text)
        self.Description = value
        local hasDesc = value ~= ""
        if self._layoutDescriptionCustom then
            self._layoutDescriptionCustom(hasDesc, value)
        else
            layoutDescription(hasDesc)
        end
        if self._win and type(self._win._invalidateSearchIndex) == "function" then
            self._win:_invalidateSearchIndex()
        end
        return self
    end

    el.OnChanged = function(self, fn: any)
        if self._destroyed or type(fn) ~= "function" then
            return self
        end
        table.insert(self._listeners, fn)
        return self
    end

    el.SetValue = function(self, ...: any)
        if type(self.Set) == "function" then
            self:Set(...)
        end
        return self
    end

    el.GetValue = function(self)
        if type(self.Get) == "function" then
            return self:Get()
        end
        return nil
    end

    el.Destroy = function(self)
        if self._destroyed then
            return
        end
        self._destroyed = true
        removeFromList(win._elements, self)
        removeFromList(tab._elements, self)
        Library:_unregisterFlag(win, self.Flag, self)
        if self.Container and self.Container.Parent then
            self.Container:Destroy()
        end
        table.clear(self._listeners)
        if win and type(win._invalidateSearchIndex) == "function" then
            win:_invalidateSearchIndex()
        end
    end
    table.insert(win._elements, el)
    table.insert(tab._elements, el)
    if type(win._invalidateSearchIndex) == "function" then
        win:_invalidateSearchIndex()
    end
    if el.Flag then
        Library:_registerFlag(win, el)
    end
    if tab._onElementAdded then
        tab:_onElementAdded(el)
    end
    if win.ActiveTab == tab then
        win:_updateTabCaption()
    end

    if opts then
        if type(opts.OnChanged) == "function" then
            table.insert(el._listeners, opts.OnChanged)
        end
        if opts.Visible == false then
            el:SetVisible(false)
        end
        if opts.Disabled == true then
            el:SetDisabled(true)
        end
        if opts.Description ~= nil then
            el:SetDescription(opts.Description)
        end
    end
    -- Hover tooltip: surfaces the live Description text (Stage 4B overlay layer).
    if container and type(win._attachTooltip) == "function" then
        el._tooltip = win:_attachTooltip(container, function()
            if el._destroyed then
                return ""
            end
            return el.Description
        end)
    end
    return el
end

--==================================================================================
-- Section / Divider / Label / Paragraph
--==================================================================================

function Elements.Section(win, tab, name: string)
    local theme = Library._theme
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    local accent = win:_new("Frame", {
        Position = UDim2.new(0, 2, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.fromOffset(5, 5),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, holder)
    win:_corner(accent, 2)
    win:_bind(accent, "BackgroundColor3", "Accent")
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(15, 0),
        Size = UDim2.new(1, -18, 1, 0),
        BackgroundTransparency = 1,
        Text = string.upper(tostring(name or "Section")),
        Font = FONT_BOLD,
        TextSize = TEXT_SIZE.Section - 1,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, holder)
    win:_bind(label, "TextColor3", "SubText")

    -- Fading hairline trailing the label: measures the text so the rule starts
    -- a fixed 12 px after the last glyph, never runs under it.
    local rule = win:_new("Frame", {
        Position = UDim2.new(0, 60, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.new(0, 0, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.1,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, holder)
    win:_bind(rule, "BackgroundColor3", "Stroke")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, rule)
    local RULE_FALLBACK = WINDOW_WIDTH - SIDEBAR_WIDTH - 20 - 16 - 14
    local function layoutRule(text: string)
        local width = 56
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, TEXT_SIZE.Section - 1, FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            width = bounds.X
        end
        -- The rule tracks the live holder width so it fits a two-column module
        -- card as cleanly as the old full-width page.
        local holderW = holder.AbsoluteSize.X
        local maxW = holderW > 32 and (holderW - 20) or RULE_FALLBACK
        local x = 15 + width + 12
        local remaining = maxW - x
        if remaining < 16 then
            rule.Visible = false
            return
        end
        rule.Visible = true
        rule.Position = UDim2.new(0, x, 0.5, 0)
        rule.Size = UDim2.new(0, remaining, 0, 1)
    end
    layoutRule(label.Text)
    win._maid:Add(holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if holder.Parent then
            layoutRule(label.Text)
        end
    end))

    table.insert(tab._decor, holder)
    local el: any = {
        Container = holder,
        Name = tostring(name or "Section"),
    }
    el._descriptionEnabled = false
    el.Set = function(self, newName: string)
        if self._destroyed then
            return
        end
        local text = tostring(newName or "")
        label.Text = string.upper(text)
        self.Name = text
        layoutRule(label.Text)
    end
    return initElement(el, win, tab, true)
end

function Elements.Divider(win, tab)
    local theme = Library._theme
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 9),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    local line = win:_new("Frame", {
        Position = UDim2.new(0, 4, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.new(1, -8, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.03,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, holder)
    win:_bind(line, "BackgroundColor3", "Stroke")
    table.insert(tab._decor, holder)
    local el: any = {
        Container = holder,
        Name = "Divider",
    }
    el._descriptionEnabled = false
    return initElement(el, win, tab, true)
end

function Elements.Label(win, tab, text: string, icon: any?)
    local theme = Library._theme
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local textX = 2
    if icon ~= nil then
        local iconObj, isText, tintKey = createIcon(Library, holder, icon, 16, {
            Position = UDim2.new(0, 10, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 7,
        })
        if isText then
            win:_bind(iconObj, "TextColor3", "SubText")
        elseif tintKey then
            win:_bind(iconObj, "ImageColor3", tintKey)
        end
        textX = 24
    end

    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(textX, 0),
        Size = UDim2.new(1, -(textX + 2), 1, 0),
        BackgroundTransparency = 1,
        Text = tostring(text or ""),
        Font = FONT,
        TextSize = TEXT_SIZE.Body,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, holder)
    win:_bind(label, "TextColor3", "Text")

    local current = tostring(text or "")
    local el: any = {
        Container = holder,
        Name = tostring(text or "Label"),
        _titleLabel = label,
        Set = function(self, value: string)
            if self._destroyed then
                return
            end
            local nextText = tostring(value or "")
            local changed = nextText ~= current
            current = nextText
            label.Text = current
            self.Name = current
            if changed then
                fireChange(self, nil, current)
            end
        end,
        Get = function()
            return current
        end,
    }
    return initElement(el, win, tab, true)
end

-- Card width (page 612 minus page padding 36) minus the card's own 24px inset.
-- Must match the live label width or wrapped paragraphs mis-size their cards.
local PARAGRAPH_TEXT_WIDTH = WINDOW_WIDTH - SIDEBAR_WIDTH - 20 - 16 - 24

local function measureWrapped(text: string, size: number, width: number): number
    if text == "" then
        return 0
    end
    local ok, bounds = pcall(function()
        return TextService:GetTextSize(text, size, FONT, Vector2.new(width, 10000))
    end)
    if ok and bounds and typeof(bounds) == "Vector2" then
        return math.max(16, math.ceil(bounds.Y))
    end
    return 32
end

function Elements.Paragraph(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Title or "")
    local content = tostring(opts.Content or "")
    local titleH = title ~= "" and 18 or 0

    local card = makeCard(win, tab, 14 + titleH + 18 + 14)
    local function liveContentWidth(): number
        local w = card.AbsoluteSize.X
        if w > 24 then
            return w - 24
        end
        return PARAGRAPH_TEXT_WIDTH
    end
    local contentH = measureWrapped(content, 12, liveContentWidth())
    local y = 12
    local titleLabel = nil
    if title ~= "" then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(12, y),
            Size = UDim2.new(1, -24, 0, titleH),
            BackgroundTransparency = 1,
            Text = title,
            Font = FONT_BOLD,
            TextSize = 13,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(titleLabel, "TextColor3", "Text")
        y += titleH + 4
    end
    local contentLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, y),
        Size = UDim2.new(1, -24, 0, contentH),
        BackgroundTransparency = 1,
        Text = content,
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 7,
    }, card)
    win:_bind(contentLabel, "TextColor3", "SubText")

    local descriptionText = ""
    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 7,
    }, card)
    win:_bind(descLabel, "TextColor3", "SubText")

    local el: any
    local function layoutParagraph()
        local hasDesc = descriptionText ~= ""
        local bodyH = 14 + titleH + ((titleH > 0 and contentH > 0) and 4 or 0) + contentH
        contentLabel.Size = UDim2.new(1, -24, 0, contentH)
        descLabel.Visible = hasDesc
        if hasDesc then
            descLabel.Text = descriptionText
            descLabel.Position = UDim2.fromOffset(12, bodyH + 2)
        end
        card.Size = UDim2.new(1, 0, 0, bodyH + 14 + (hasDesc and DESCRIPTION_EXTRA or 0))
    end
    layoutParagraph()

    el = {
        Container = card,
        Name = title ~= "" and title or (content ~= "" and content:sub(1, 24) or "Paragraph"),
        _descriptionEnabled = false,
        _layoutDescriptionCustom = function(hasDesc: boolean, text: string)
            descriptionText = hasDesc and text or ""
            layoutParagraph()
        end,
        Set = function(self, value: string)
            if self._destroyed then
                return
            end
            local nextContent = tostring(value or "")
            local changed = nextContent ~= content
            content = nextContent
            if title == "" then
                self.Name = content ~= "" and content:sub(1, 24) or "Paragraph"
            end
            contentH = measureWrapped(content, 12, liveContentWidth())
            contentLabel.Text = content
            layoutParagraph()
            if changed then
                fireChange(self, opts, content)
            end
        end,
        Get = function()
            return content
        end,
    }
    win._maid:Add(card:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if el._destroyed or not card.Parent then
            return
        end
        local h = measureWrapped(content, 12, liveContentWidth())
        if h ~= contentH then
            contentH = h
            layoutParagraph()
        end
    end))
    return initElement(el, win, tab, true, opts)
end

--==================================================================================
-- Stat
--==================================================================================

function Elements.Stat(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local card = makeCard(win, tab, 44)
    local title = tostring(opts.Name or "Stat")
    local nameLabel = makeNameLabel(win, card, title, 140)

    local trendText = opts.Trend and tostring(opts.Trend) or ""
    local trendLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(90, 16),
        BackgroundTransparency = 1,
        Text = trendText,
        Font = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.Accent,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(130, 18),
        BackgroundTransparency = 1,
        Text = tostring(opts.Value or ""),
        Font = FONT_CODE,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "Text")

    -- Value then delta, flush right: measure both strings so the pair reads as
    -- one figure with a delta and never overlaps when the value grows.
    local function measureStatText(text: string, size: number): number
        if text == "" then
            return 0
        end
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, size, FONT_CODE, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return bounds.X
        end
        return 0
    end
    local rowCompact = false
    local function layoutTrend()
        local valueW = measureStatText(valueLabel.Text, 13)
        local trendW = measureStatText(trendLabel.Text, 11)
        local trendBox = trendW > 0 and math.ceil(trendW) or 0
        local gap = trendBox > 0 and 8 or 0
        trendLabel.Visible = trendBox > 0
        trendLabel.Size = UDim2.fromOffset(math.max(1, trendBox), 16)
        local yScale = rowCompact and 0 or 0.5
        local yOffset = rowCompact and 22 or 0
        trendLabel.Position = UDim2.new(1, -12, yScale, yOffset)
        valueLabel.Position = UDim2.new(1, -(12 + trendBox + gap), yScale, yOffset)
        valueLabel.Size = UDim2.fromOffset(math.max(130, math.ceil(valueW) + 8), 18)
    end
    layoutTrend()

    local function paintTrend()
        if not trendLabel.Parent then
            return
        end
        local negative = trendText:sub(1, 1) == "-"
        trendLabel.TextColor3 = negative and themeColor("Danger") or themeColor("Accent")
    end
    paintTrend()
    win:_listen(paintTrend)

    local currentValue = valueLabel.Text
    local el: any = {
        Container = card,
        Name = title,
        _titleLabel = nameLabel,
        _onDescription = function(hasDesc: boolean)
            rowCompact = hasDesc
            layoutTrend()
        end,
        Set = function(self, value: any, trend: any?)
            if self._destroyed then
                return
            end
            local nextValue = tostring(value)
            local changed = nextValue ~= currentValue
            currentValue = nextValue
            valueLabel.Text = currentValue
            if trend ~= nil then
                trendText = tostring(trend)
                trendLabel.Text = trendText
                changed = true
                paintTrend()
            end
            layoutTrend()
            if changed then
                fireChange(self, opts, currentValue)
            end
        end,
        Get = function()
            return currentValue
        end,
    }
    return initElement(el, win, tab, true, opts)
end

--==================================================================================
-- ProgressBar
--==================================================================================

function Elements.ProgressBar(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Progress")
    local maxValue = tonumber(opts.MaxValue) or 100
    if maxValue <= 0 then
        maxValue = 100
    end
    local suffix = tostring(opts.Suffix or "")
    local current = math.clamp(tonumber(opts.CurrentValue) or 0, 0, maxValue)
    local flag = opts.Flag
    local percent = math.clamp(current / maxValue, 0, 1)

    local card = makeCard(win, tab, 56)
    local nameLabel = makeNameLabel(win, card, title, 148)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -12, 0, 9),
        Size = UDim2.fromOffset(130, 18),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "SubText")

    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 37),
        Size = UDim2.new(1, -24, 0, 6),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, 3)
    win:_bind(track, "BackgroundColor3", "Interactive")

    local fill = win:_new("Frame", {
        Size = UDim2.new(percent, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(fill, 3)
    win:_bind(fill, "BackgroundColor3", "Accent")

    local function paintLabel()
        valueLabel.Text = (`{formatNumber(current)} / {formatNumber(maxValue)}{suffix}`)
    end
    paintLabel()
    if flag then
        Library:_setFlag(win, flag, current)
    end

    local function setValue(value: any, silent: boolean)
        local numeric = tonumber(value)
        if numeric == nil then
            return
        end
        current = math.clamp(numeric, 0, maxValue)
        percent = math.clamp(current / maxValue, 0, 1)
        local targetSize = UDim2.new(percent, 0, 1, 0)
        if silent then
            Library:_cancelTween(fill, "size")
            fill.Size = targetSize
        else
            Library:_tween(fill, "size", TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = targetSize })
        end
        paintLabel()
        if flag then
            Library:_setFlag(win, flag, current)
        end
        if not silent then
            win:_notifyChanged()
        end
    end

    local el: any = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = nameLabel,
        Set = function(self, value: any)
            if self._destroyed then
                return
            end
            local before = current
            setValue(value, false)
            if current ~= before then
                fireChange(self, opts, current)
            end
        end,
        Get = function()
            return current
        end,
        _silentSet = function(value: any)
            setValue(value, true)
        end,
    }
    return initElement(el, win, tab, true, opts)
end

--==================================================================================
-- Console
--==================================================================================

function Elements.Console(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Console")
    local maxLines = math.max(1, math.floor(tonumber(opts.MaxLines) or 100))

    local card = makeCard(win, tab, 178)
    local nameLabel = makeNameLabel(win, card, title, 80, 38)

    local clearBtn = win:_new("TextButton", {
        Position = UDim2.new(1, -58, 0, 10),
        Size = UDim2.fromOffset(46, 24),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Text = "",
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Caption,
        TextColor3 = theme.Text,
        AutoButtonColor = false,
        ZIndex = 7,
    }, card)
    win:_corner(clearBtn, R_CHIP)
    win:_stroke(clearBtn, 1)
    local clearHovered = false
    local clearPressed = false
    win:_bind(clearBtn, "BackgroundColor3", "Elevated")
    local clearLabel = win:_new("TextLabel", {
        Position = UDim2.fromScale(0, 0),
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "Clear",
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Caption,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, clearBtn)
    win:_bind(clearLabel, "TextColor3", "Text")
    local function paintClear()
        if not clearBtn.Parent then
            return
        end
        local t = Library._theme
        local fill = clearPressed and t.Interactive:Lerp(t.Shadow, 0.12) or (clearHovered and t.Interactive or t.Elevated)
        clearBtn.BackgroundColor3 = fill
        clearBtn.TextColor3 = t.Text
        clearLabel.TextColor3 = t.Text
    end
    win:_listen(paintClear)
    paintClear()
    win._maid:Add(clearBtn.MouseEnter:Connect(function()
        clearHovered = true
        paintClear()
    end))
    win._maid:Add(clearBtn.MouseLeave:Connect(function()
        clearHovered = false
        clearPressed = false
        paintClear()
    end))
    win._maid:Add(clearBtn.MouseButton1Down:Connect(function()
        clearPressed = true
        paintClear()
    end))
    win._maid:Add(clearBtn.MouseButton1Up:Connect(function()
        clearPressed = false
        paintClear()
    end))

    local logFrame = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(12, 34),
        Size = UDim2.new(1, -24, 0, 130),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.Interactive,
        ClipsDescendants = true,
        ZIndex = 7,
    }, card)
    win:_corner(logFrame, 6)
    win:_bind(logFrame, "BackgroundColor3", "Input")
    win:_bind(logFrame, "ScrollBarImageColor3", "Interactive")
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 2),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, logFrame)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 6),
        PaddingBottom = UDim.new(0, 6),
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
    }, logFrame)

    local lines = {}
    local lineOrder = 0
    local VALID_COLOR_KEYS = {
        SubText = true, Text = true, Accent = true, Danger = true,
        Success = true, Warning = true,
    }
    local COLOR_ALIASES = {
        info = "SubText", warn = "Warning", warning = "Warning",
        error = "Danger", success = "Success", danger = "Danger",
        accent = "Accent", text = "Text", subtext = "SubText",
    }
    local function resolveColorKey(colorKey: any): string
        if type(colorKey) ~= "string" then
            return "SubText"
        end
        if VALID_COLOR_KEYS[colorKey] then
            return colorKey
        end
        local mapped = COLOR_ALIASES[colorKey:lower()]
        if mapped and VALID_COLOR_KEYS[mapped] then
            return mapped
        end
        return "SubText"
    end

    local function scrollToBottom()
        task.defer(function()
            if not logFrame.Parent then
                return
            end
            pcall(function()
                local canvasY = logFrame.AbsoluteCanvasSize.Y
                local windowY = logFrame.AbsoluteWindowSize.Y
                logFrame.CanvasPosition = Vector2.new(0, math.max(0, canvasY - windowY))
            end)
        end)
    end

    local function logLine(text: string, colorKey: string?)
        if not logFrame.Parent then
            return
        end
        local key = resolveColorKey(colorKey)
        local stamp = os.date("%H:%M:%S")
        local full = `[{stamp}] {text}`
        lineOrder += 1
        local label = win:_new("TextLabel", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Text = full,
            Font = FONT_CODE,
            TextSize = 11,
            TextColor3 = theme[key],
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            LayoutOrder = lineOrder,
            ZIndex = 8,
        }, logFrame)
        win:_bind(label, "TextColor3", key)
        table.insert(lines, label)
        while #lines > maxLines do
            local oldest = table.remove(lines, 1)
            if oldest and oldest.Parent then
                oldest:Destroy()
            end
        end
        scrollToBottom()
    end

    local function clearLines()
        for _, label in ipairs(lines) do
            if label.Parent then
                label:Destroy()
            end
        end
        table.clear(lines)
        if logFrame.Parent then
            logFrame.CanvasPosition = Vector2.new(0, 0)
        end
    end

    win._maid:Add(clearBtn.MouseButton1Click:Connect(clearLines))

    local function appendText(text: any, colorKey: string?)
        local raw = tostring(text or "")
        for piece in (raw .. "\n"):gmatch("(.-)\n") do
            if piece ~= "" then
                logLine(piece, colorKey)
            end
        end
    end

    local el: any = {
        Container = card,
        Name = title,
        _titleLabel = nameLabel,
        Log = function(self, text: any, colorKey: string?)
            if self._destroyed then
                return
            end
            appendText(text, colorKey)
        end,
        Set = function(self, text: any, colorKey: string?)
            if self._destroyed then
                return
            end
            appendText(text, colorKey)
        end,
        Clear = function(self)
            if self._destroyed then
                return
            end
            clearLines()
        end,
        Get = function(self)
            local out = {}
            if self._destroyed then
                return out
            end
            for _, line in ipairs(lines) do
                if line.Parent then
                    out[#out + 1] = line.Text
                end
            end
            return out
        end,
    }
    return initElement(el, win, tab, true, opts)
end

--==================================================================================
-- Button
--==================================================================================

function Elements.Button(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Button")
    local styleIn = type(opts.Style) == "string" and opts.Style:lower() or "default"
    local style = (styleIn == "primary" and "Primary") or (styleIn == "danger" and "Danger") or "Default"
    local disabled = opts.Disabled == true
    local currentTitle = title

    local btn = win:_new("TextButton", {
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    win:_corner(btn, R_CARD)
    local stroke = win:_stroke(btn, 1)

    -- Flat centered button: accent primary, elevated default, danger wash.
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 1, 0),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, btn)

    local el: any
    local iconObj: any = nil
    local function layoutLabel()
        if iconObj then
            label.Position = UDim2.fromOffset(32, 0)
            label.Size = UDim2.new(1, -44, 1, 0)
            label.TextXAlignment = Enum.TextXAlignment.Left
        else
            label.Position = UDim2.fromOffset(12, 0)
            label.Size = UDim2.new(1, -24, 1, 0)
            label.TextXAlignment = Enum.TextXAlignment.Center
        end
    end
    local function applyIcon(icon: any)
        if iconObj and iconObj.Parent then
            iconObj:Destroy()
        end
        iconObj = nil
        if icon ~= nil then
            local obj, isText, tintKey = createIcon(win, btn, icon, 14, {
                Position = UDim2.fromOffset(12, 17),
                AnchorPoint = Vector2.new(0, 0.5),
                ZIndex = 8,
            })
            iconObj = obj
            if isText then
                win:_bind(iconObj, "TextColor3", "SubText")
            elseif tintKey then
                win:_bind(iconObj, "ImageColor3", tintKey)
            else
                win:_bind(iconObj, "ImageColor3", "SubText")
            end
        end
        layoutLabel()
        el._titleSize = label.Size
        if el._descLabel and el._descLabel.Visible then
            label.Size = UDim2.new(label.Size.X.Scale, label.Size.X.Offset, 0, 34)
        end
    end

    local scale = win:_new("UIScale", { Scale = 1 }, btn)

    el = {
        Container = btn,
        Name = title,
        Callback = opts.Callback,
        _veilEnabled = false,
        _titleLabel = label,
        Set = function(self, value: any)
            self:SetText(value)
            return self
        end,
        SetText = function(self, value: any)
            if self._destroyed then
                return self
            end
            currentTitle = tostring(value or "")
            label.Text = currentTitle
            self.Name = currentTitle
            return self
        end,
        Get = function()
            return currentTitle
        end,
        SetIcon = function(self, icon: any)
            if self._destroyed then
                return self
            end
            applyIcon(icon)
            return self
        end,
    }

    local hovered = false
    local pressed = false

    local function blend(a: Color3, b: Color3, t: number): Color3
        return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
    end

    local function paint()
        if el._destroyed then
            return
        end
        local current = Library._theme
        local fill, textColor
        if style == "Primary" then
            textColor = current.OnAccent
            fill = current.Accent
            if hovered then
                fill = blend(fill, current.Text, 0.1)
            end
            if pressed then
                fill = blend(fill, current.Shadow, 0.18)
            end
        elseif style == "Danger" then
            textColor = current.Danger
            fill = current.Elevated
            if hovered then
                fill = blend(fill, current.Danger, 0.16)
            end
            if pressed then
                fill = blend(fill, current.Danger, 0.28)
            end
        else
            textColor = current.Text
            fill = current.Elevated
            if hovered then
                fill = current.Interactive
            end
            if pressed then
                fill = blend(current.Interactive, current.Shadow, 0.25)
            end
        end
        if disabled then
            textColor = current.SubText
        end
        btn.BackgroundColor3 = fill
        btn.BackgroundTransparency = disabled and OPACITY.Disabled or 0
        label.TextColor3 = textColor
        label.TextTransparency = disabled and OPACITY.Disabled or 0
        stroke.Color = style == "Danger" and current.Danger or current.Stroke
        stroke.Transparency = style == "Primary" and 1
            or (hovered and math.max(0, current.StrokeTransparency - 0.08) or current.StrokeTransparency)
    end
    win:_listen(paint)
    paint()
    applyIcon(opts.Icon)

    local function tweenScale(target: number, duration: number)
        Library:_tween(scale, "scale", TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = target })
    end
    el._onDisabledChanged = function(value: boolean)
        disabled = value
        hovered = false
        pressed = false
        paint()
        tweenScale(1, MOTION.Release)
    end

    win._maid:Add(btn.MouseEnter:Connect(function()
        if disabled then
            return
        end
        hovered = true
        paint()
    end))
    win._maid:Add(btn.MouseLeave:Connect(function()
        hovered = false
        pressed = false
        tweenScale(1, MOTION.Release)
        paint()
    end))
    win._maid:Add(btn.MouseButton1Down:Connect(function()
        if disabled then
            return
        end
        pressed = true
        tweenScale(PRESS_SCALE, MOTION.Press)
        paint()
    end))
    win._maid:Add(btn.MouseButton1Up:Connect(function()
        pressed = false
        tweenScale(1, MOTION.Release)
        paint()
    end))
    win._maid:Add(btn.MouseButton1Click:Connect(function()
        if el._destroyed or disabled then
            return
        end
        win:_notifyChanged()
        fireChange(el, opts)
    end))
    return initElement(el, win, tab, true, opts)
end

function Elements.Toggle(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Toggle")
    local flag = opts.Flag
    local value = opts.CurrentValue == true

    local card, cardPlate = makeCard(win, tab, 44)
    local nameLabel = makeNameLabel(win, card, title, 76)

    -- Oasis pill switch: 34x18 track, 12px knob, 3px inset.
    local track = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0.5, 0),
        Size = UDim2.fromOffset(34, 18),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, R_PANEL)
    local trackStroke = win:_stroke(track, 1)

    local knob = win:_new("Frame", {
        Position = UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = theme.Knob,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(knob, R_PANEL)
    win:_bind(knob, "BackgroundColor3", "Knob")

    local hit = win:_new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local hovered = false
    local pressed = false

    local function paintHover()
        if not card.Parent then
            return
        end
        local t = Library._theme
        if pressed then
            local base = t.Elevated
            local fill = Color3.new(
                base.R + (t.Interactive.R - base.R) * 0.5,
                base.G + (t.Interactive.G - base.G) * 0.5,
                base.B + (t.Interactive.B - base.B) * 0.5
            )
            card.BackgroundColor3 = fill
            if cardPlate then
                cardPlate.ImageColor3 = fill
            end
            return
        end
        tintCard(card, cardPlate, hovered and "Interactive" or "Elevated")
    end

    local function paint(animated: boolean)
        local t = Library._theme
        -- On light surfaces a white knob needs a deeper off-track to stay legible.
        local bgLum = t.Background.R * 0.299 + t.Background.G * 0.587 + t.Background.B * 0.114
        local offTrack = bgLum > 0.6 and t.Elevated:Lerp(t.SubText, 0.55) or t.Elevated
        local trackColor = value and t.Accent or offTrack
        local targetPos = UDim2.fromOffset(value and 19 or 3, 3)
        local targetStroke = value and 1 or t.StrokeTransparency
        if animated then
            local info = TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(track, "bg", info, { BackgroundColor3 = trackColor })
            Library:_tween(trackStroke, "transp", info, { Transparency = targetStroke })
            Library:_tween(knob, "pos", info, { Position = targetPos })
        else
            Library:_cancelTween(track, "bg")
            Library:_cancelTween(trackStroke, "transp")
            Library:_cancelTween(knob, "pos")
            track.BackgroundColor3 = trackColor
            trackStroke.Transparency = targetStroke
            knob.Position = targetPos
        end
    end

    paint(false)
    paintHover()
    win:_listen(function()
        paint(false)
        paintHover()
    end)

    if flag then
        Library:_setFlag(win, flag, value)
    end

    local el: any
    local function setValue(raw: any, silent: boolean)
        local newValue = raw == true
        local changed = newValue ~= value
        value = newValue
        paint(not silent)
        if flag then
            Library:_setFlag(win, flag, value)
        end
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, value)
        end
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = nameLabel,
        _onDescription = function(hasDesc: boolean)
            track.Position = hasDesc and UDim2.new(1, -SPACE_3, 0, 22) or UDim2.new(1, -SPACE_3, 0.5, 0)
        end,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false)
        end,
        Get = function()
            return value
        end,
        _silentSet = function(raw: any)
            setValue(raw, true)
        end,
    }
    initElement(el, win, tab, true, opts)

    win._maid:Add(hit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        hovered = true
        paintHover()
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        pressed = false
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Down:Connect(function()
        if el.Disabled then
            return
        end
        pressed = true
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Up:Connect(function()
        pressed = false
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setValue(not value, false)
    end))
    return el
end

--==================================================================================
-- Slider
--==================================================================================

function Elements.Slider(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Slider")
    local range = type(opts.Range) == "table" and opts.Range or { 0, 100 }
    local minValue = tonumber(range[1]) or 0
    local maxValue = tonumber(range[2]) or 100
    if maxValue <= minValue then
        maxValue = minValue + 1
    end
    local increment = tonumber(opts.Increment) or 1
    if increment <= 0 then
        increment = 1
    end
    local suffix = tostring(opts.Suffix or "")
    local flag = opts.Flag

    local function clampToStep(raw: any): number
        local numeric = math.clamp(tonumber(raw) or minValue, minValue, maxValue)
        local steps = math.floor((numeric - minValue) / increment + 0.5)
        local snapped = minValue + steps * increment
        if snapped > maxValue + 1e-9 then
            snapped = maxValue
        end
        snapped = math.floor(snapped * 1e9 + 0.5) / 1e9
        return math.clamp(snapped, minValue, maxValue)
    end

    local current = clampToStep(tonumber(opts.CurrentValue) or minValue)

    local card, cardPlate = makeCard(win, tab, 64)
    local nameLabel = makeNameLabel(win, card, title, 112)

    local valueLabel = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -SPACE_3, 0, SPACE_2),
        Size = UDim2.fromOffset(90, 18),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        AutoButtonColor = false,
        ZIndex = 8,
    }, card)
    win:_bind(valueLabel, "TextColor3", "SubText")

    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(SPACE_3, 40),
        Size = UDim2.new(1, -24, 0, 4),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, 2)
    win:_bind(track, "BackgroundColor3", "Interactive")

    local fill = win:_new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(fill, 2)
    win:_bind(fill, "BackgroundColor3", "Accent")

    -- Round white thumb with an accent ring; no bevel plates.
    local handle = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0, 42),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = theme.Knob,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, card)
    win:_corner(handle, R_PANEL)
    win:_bind(handle, "BackgroundColor3", "Knob")
    local handleRing = win:_new("UIStroke", {
        Thickness = 2,
        Color = theme.Accent,
        Transparency = 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, handle)

    local hit = win:_new("TextButton", {
        Position = UDim2.fromOffset(SPACE_3, 29),
        Size = UDim2.new(1, -24, 0, 30),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    -- Range captions under the track: tiny, quiet, always readable.
    local showRange = opts.ShowRange ~= false
    local minCaption: any = nil
    local maxCaption: any = nil
    if showRange then
        minCaption = win:_new("TextLabel", {
            Position = UDim2.fromOffset(SPACE_3, 48),
            Size = UDim2.new(0.5, -SPACE_3, 0, 10),
            BackgroundTransparency = 1,
            Text = `{formatNumber(minValue)}{suffix}`,
            Font = FONT,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(minCaption, "TextColor3", "SubText")
        maxCaption = win:_new("TextLabel", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -SPACE_3, 0, 48),
            Size = UDim2.new(0.5, -SPACE_3, 0, 10),
            BackgroundTransparency = 1,
            Text = `{formatNumber(maxValue)}{suffix}`,
            Font = FONT,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(maxCaption, "TextColor3", "SubText")
    end

    local hovered = false
    local dragging = false
    local function paintHover()
        if not card.Parent then
            return
        end
        tintCard(card, cardPlate, hovered and "Interactive" or "Elevated")
    end

    local function paint(animate: boolean)
        local t = Library._theme
        local percent = (current - minValue) / (maxValue - minValue)
        local targetSize = UDim2.new(percent, 0, 1, 0)
        local targetPos = UDim2.new(percent, 0, 0, 42)
        if animate then
            local info = TweenInfo.new(0.12, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(fill, "size", info, { Size = targetSize })
            Library:_tween(handle, "pos", info, { Position = targetPos })
        else
            Library:_cancelTween(fill, "size")
            Library:_cancelTween(handle, "pos")
            fill.Size = targetSize
            handle.Position = targetPos
        end
        local active = hovered or dragging
        handle.Size = active and UDim2.fromOffset(14, 14) or UDim2.fromOffset(12, 12)
        handleRing.Transparency = active and 0 or 0.25
        valueLabel.Text = `{formatNumber(current)}{suffix}`
    end

    paint(false)
    paintHover()
    win:_listen(function()
        paint(false)
        paintHover()
    end)

    if flag then
        Library:_setFlag(win, flag, current)
    end

    local el: any
    local function setValue(raw: any, silent: boolean)
        local snapped = clampToStep(raw)
        local changed = snapped ~= current
        current = snapped
        -- During a drag the handle must track the pointer on the same frame; a
        -- 0.12s tween per mouse move stacks and leaves the thumb trailing behind.
        paint(not silent and not dragging)
        if flag then
            Library:_setFlag(win, flag, current)
        end
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, current)
        end
    end

    local valueEdit: any = nil
    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _hit = hit,
        _titleLabel = nameLabel,
        _onDisabledChanged = function(value: boolean)
            if value then
                dragging = false
                hovered = false
                if valueEdit then
                    valueEdit:Destroy()
                    valueEdit = nil
                    valueLabel.Visible = true
                end
                paintHover()
                paint(false)
            end
        end,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false)
        end,
        Get = function()
            return current
        end,
        _silentSet = function(raw: any)
            setValue(raw, true)
        end,
    }
    initElement(el, win, tab, true, opts)

    local function updateFromInput(input: InputObject)
        if el.Disabled then
            return
        end
        local abs = hit.AbsolutePosition
        local width = hit.AbsoluteSize.X
        if width <= 0 then
            return
        end
        local percent = math.clamp((input.Position.X - abs.X) / width, 0, 1)
        setValue(clampToStep(minValue + (maxValue - minValue) * percent), false)
    end

    local function onSliderPointer(input: InputObject)
        if el._destroyed or el.Disabled then
            win._pointer:End(el)
            return
        end
        if not dragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            updateFromInput(input)
        end
    end

    local function onSliderPointerEnded(input: InputObject)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if dragging then
                dragging = false
                paint(false)
            end
            win._pointer:End(el)
        end
    end

    win._maid:Add(hit.InputBegan:Connect(function(input)
        if el.Disabled then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            paint(false)
            updateFromInput(input)
            win._pointer:Begin(el, { Changed = onSliderPointer, Ended = onSliderPointerEnded, Origin = hit })
        end
    end))
    win._maid:Add(hit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        hovered = true
        paintHover()
        paint(false)
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
        paint(false)
    end))

    -- Click the value readout to type an exact number; Enter/blur commits,
    -- junk input snaps back to the current value.
    local function closeValueEdit(commitEdit: boolean)
        if not valueEdit then
            return
        end
        local edit = valueEdit
        valueEdit = nil
        local raw = edit.Text
        edit:Destroy()
        if el._destroyed then
            return
        end
        valueLabel.Visible = true
        if commitEdit then
            local n = tonumber(raw)
            if n ~= nil then
                setValue(clampToStep(n), false)
            else
                paint(false)
            end
        end
        paint(false)
    end

    win._maid:Add(valueLabel.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled or valueEdit then
            return
        end
        dragging = false
        valueLabel.Visible = false
        local edit = win:_new("TextBox", {
            AnchorPoint = Vector2.new(1, 0),
            Position = valueLabel.Position,
            Size = valueLabel.Size,
            BackgroundColor3 = theme.Input,
            BorderSizePixel = 0,
            Text = formatNumber(current),
            Font = FONT_CODE,
            TextSize = 12,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Right,
            ClearTextOnFocus = false,
            ZIndex = 12,
        }, card)
        win:_corner(edit, R_CHIP)
        win:_stroke(edit, 1)
        win:_bind(edit, "BackgroundColor3", "Input")
        win:_bind(edit, "TextColor3", "Text")
        valueEdit = edit
        edit.FocusLost:Connect(function()
            closeValueEdit(true)
        end)
        task.defer(function()
            if edit.Parent then
                edit:CaptureFocus()
            end
        end)
    end))

    return el
end

--==================================================================================
-- Input
--==================================================================================

local function sanitizeNumericText(text: string): string
    local out = {}
    local hasDot = false
    local hasMinus = false
    for i = 1, #text do
        local ch = text:sub(i, i)
        if ch:match("%d") then
            out[#out + 1] = ch
        elseif ch == "." and not hasDot then
            hasDot = true
            out[#out + 1] = ch
        elseif ch == "-" and not hasMinus and #out == 0 then
            hasMinus = true
            out[#out + 1] = ch
        end
    end
    return table.concat(out)
end

function Elements.Input(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Input")
    local flag = opts.Flag
    local numbersOnly = opts.NumbersOnly == true
    local clearAfter = opts.RemoveTextAfterFocusLost == true
    local current = tostring(opts.CurrentValue or "")
    local minValue = tonumber(opts.Min)
    local maxValue = tonumber(opts.Max)
    if minValue and maxValue and maxValue < minValue then
        minValue, maxValue = maxValue, minValue
    end
    local showClear = opts.ClearButton ~= false

    -- Two-row tile: label on top, full-width field beneath. A side-by-side
    -- field would collide with the label inside a narrow column card.
    local card = makeCard(win, tab, 72)
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SPACE_3, 8),
        Size = UDim2.new(1, -24, 0, 18),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Control,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(titleLabel, "TextColor3", "Text")

    local box = win:_new("TextBox", {
        Position = UDim2.fromOffset(SPACE_3, 32),
        Size = UDim2.new(1, -24, 0, 30),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        Text = current,
        PlaceholderText = tostring(opts.PlaceholderText or ""),
        PlaceholderColor3 = theme.SubText,
        TextColor3 = theme.Text,
        Font = FONT,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        ZIndex = 8,
    }, card)
    if numbersOnly then
        box.Font = FONT_CODE
    end
    win:_corner(box, R_CHIP)
    local boxStroke = win:_stroke(box, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, showClear and 26 or 8),
    }, box)
    win:_bind(box, "BackgroundColor3", "Input")
    win:_bind(box, "TextColor3", "Text")
    win:_bind(box, "PlaceholderColor3", "SubText")

    local clearBtn: any = nil
    if showClear then
        clearBtn = win:_new("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -4, 0.5, 0),
            Size = UDim2.fromOffset(20, 20),
            BackgroundTransparency = 1,
            Text = "×",
            Font = FONT_MED,
            TextSize = 15,
            TextColor3 = theme.SubText,
            AutoButtonColor = false,
            Visible = current ~= "",
            ZIndex = 9,
        }, box)
        win:_bind(clearBtn, "TextColor3", "SubText")
    end

    local focused = false
    local function paintStroke()
        if not box.Parent then
            return
        end
        local t = Library._theme
        box.BackgroundColor3 = focused and t.Input:Lerp(t.Elevated, 0.5) or t.Input
        boxStroke.Color = focused and t.Accent or t.Stroke
        boxStroke.Transparency = focused and 0.15 or t.StrokeTransparency
    end
    win:_listen(paintStroke)
    paintStroke()
    win._maid:Add(box.Focused:Connect(function()
        focused = true
        paintStroke()
    end))
    win._maid:Add(box.FocusLost:Connect(function()
        focused = false
        paintStroke()
    end))

    if flag then
        Library:_setFlag(win, flag, current)
    end

    local el: any
    local function coerce(raw: any, validate: boolean): string
        local value = tostring(raw or "")
        if numbersOnly then
            value = sanitizeNumericText(value)
        end
        if minValue ~= nil or maxValue ~= nil then
            local n = tonumber(value)
            if n ~= nil then
                if minValue ~= nil then
                    n = math.max(minValue, n)
                end
                if maxValue ~= nil then
                    n = math.min(maxValue, n)
                end
                value = formatNumber(n)
            end
        end
        if validate and type(opts.Validate) == "function" then
            local ok, verdict = pcall(opts.Validate, value)
            if ok then
                if verdict == false then
                    return current
                elseif type(verdict) == "string" then
                    value = verdict
                end
            end
        end
        return value
    end

    local function setValue(raw: any, silent: boolean, clearVisual: boolean)
        local value = coerce(raw, not silent)
        local changed = value ~= current
        current = value
        if flag then
            Library:_setFlag(win, flag, current)
        end
        if silent then
            box.Text = current
        else
            if clearAfter and clearVisual then
                box.Text = ""
            else
                box.Text = current
            end
            if changed then
                win:_notifyChanged()
                fireChange(el, opts, current)
            end
        end
        if clearBtn then
            clearBtn.Visible = box.Text ~= ""
        end
    end

    if clearBtn then
        win._maid:Add(clearBtn.MouseEnter:Connect(function()
            if el.Disabled then
                return
            end
            clearBtn.TextColor3 = Library._theme.Text
        end))
        win._maid:Add(clearBtn.MouseLeave:Connect(function()
            clearBtn.TextColor3 = Library._theme.SubText
        end))
        win._maid:Add(clearBtn.MouseButton1Click:Connect(function()
            if el._destroyed or el.Disabled then
                return
            end
            box.Text = ""
            setValue("", false, true)
        end))
    end

    win._maid:Add(box.FocusLost:Connect(function()
        setValue(box.Text, false, true)
    end))

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _textBox = box,
        _onDisabledChanged = function(value: boolean)
            if value then
                focused = false
                pcall(function()
                    box:ReleaseFocus()
                end)
                paintStroke()
            end
        end,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false, false)
        end,
        Get = function()
            return current
        end,
        _silentSet = function(raw: any)
            setValue(raw, true, false)
        end,
    }
    return initElement(el, win, tab, true, opts)
end

--==================================================================================
-- Keybind
--==================================================================================

local function formatKeyName(name: string?): string
    if name == nil or name == "" or name == "None" then
        return "None"
    end
    local text = tostring(name):gsub("^%l", string.upper)
    text = text:gsub("(%l)(%u)", "%1 %2")
    text = text:gsub("MouseButton(%d)", "Mouse %1")
    return text
end

local function keyFromInput(input: InputObject): string?
    if input.KeyCode ~= Enum.KeyCode.Unknown then
        return input.KeyCode.Name
    end
    local ut = input.UserInputType
    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.MouseButton2 or ut == Enum.UserInputType.MouseButton3 then
        return ut.Name
    end
    return nil
end

-- Accepts a KeyCode EnumItem, a valid KeyCode name, or a mouse button name.
-- Anything else collapses to "None" so Set/config restores never poison state.
local function normalizeKeyName(raw: any): string
    if typeof(raw) == "EnumItem" then
        if raw.EnumType == Enum.KeyCode then
            return raw.Name
        end
        return "None"
    end
    if type(raw) == "number" then
        raw = tostring(raw)
    end
    if type(raw) ~= "string" or raw == "" then
        return "None"
    end
    if raw == "None" then
        return "None"
    end
    if raw == "MouseButton1" or raw == "MouseButton2" or raw == "MouseButton3" then
        return raw
    end
    local ok, item = pcall(function()
        return Enum.KeyCode[raw]
    end)
    if ok and item ~= nil then
        return raw
    end
    return "None"
end

local KEY_MODIFIERS = {
    LeftControl = true, RightControl = true,
    LeftShift = true, RightShift = true,
    LeftAlt = true, RightAlt = true,
}
local MODIFIER_ORDER = { "LeftControl", "RightControl", "LeftShift", "RightShift", "LeftAlt", "RightAlt" }

-- "LeftControl+K", "LeftControl + K" or {"LeftControl", "K"} all collapse to
-- the canonical "LeftControl+K". Unknown parts drop; nothing valid -> "None".
local function normalizeCombo(raw: any): string
    if type(raw) == "table" then
        local parts = {}
        for _, item in ipairs(raw) do
            local name = normalizeKeyName(item)
            if name ~= "None" then
                table.insert(parts, name)
            end
        end
        if #parts == 0 then
            return "None"
        end
        return table.concat(parts, "+")
    end
    if type(raw) == "string" and raw:find("+", 1, true) then
        local parts = {}
        for piece in raw:gmatch("[^+]+") do
            local trimmed = piece:match("^%s*(.-)%s*$")
            if trimmed ~= "" then
                local name = normalizeKeyName(trimmed)
                if name ~= "None" then
                    table.insert(parts, name)
                end
            end
        end
        if #parts == 0 then
            return "None"
        end
        return table.concat(parts, "+")
    end
    return normalizeKeyName(raw)
end

-- Splits a canonical combo into the main key and modifier list. A lone
-- modifier is legal and becomes the main key.
local function splitCombo(combo: string): (string?, { string })
    if combo == "" or combo == "None" then
        return nil, {}
    end
    local mods = {}
    local mainKey: string? = nil
    for part in combo:gmatch("[^+]+") do
        if KEY_MODIFIERS[part] then
            table.insert(mods, part)
        else
            mainKey = part
        end
    end
    if mainKey == nil then
        mainKey = table.remove(mods, #mods)
    end
    return mainKey, mods
end

local function formatCombo(combo: string): string
    if combo == "" or combo == "None" then
        return "None"
    end
    local pieces = {}
    for part in combo:gmatch("[^+]+") do
        table.insert(pieces, formatKeyName(part))
    end
    return table.concat(pieces, " + ")
end

function Elements.Keybind(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Keybind")
    local flag = opts.Flag
    local modeIn = type(opts.Mode) == "string" and opts.Mode:lower() or nil
    local mode: string
    if modeIn == "hold" then
        mode = "Hold"
    elseif modeIn == "toggle" then
        mode = "Toggle"
    elseif modeIn == "always" or modeIn == "press" then
        mode = "Always"
    elseif opts.HoldToInteract == true then
        mode = "Hold"
    else
        mode = "Always"
    end
    local keyName: string
    if opts.CurrentKeybind == nil or opts.CurrentKeybind == "" then
        keyName = "K"
    else
        keyName = normalizeCombo(opts.CurrentKeybind)
    end
    local capturing = false
    local toggleState = false
    local holdActive = false

    local card = makeCard(win, tab, 44)
    local nameLabel = makeNameLabel(win, card, title, 104)

    -- Flat keycap: sized to its glyphs with a 44px floor, no bevel plate.
    local keyBtn = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0.5, 0),
        Size = UDim2.fromOffset(44, 24),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Text = formatCombo(keyName),
        Font = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.Text,
        AutoButtonColor = false,
        ZIndex = 7,
    }, card)
    win:_corner(keyBtn, R_CHIP)
    local keyStroke = win:_stroke(keyBtn, 1)

    local function layoutChip()
        local text = keyBtn.Text
        local width = 0
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, 12, FONT_MED, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            width = bounds.X
        end
        local chipW = math.max(44, math.ceil(width) + 24)
        keyBtn.Size = UDim2.fromOffset(chipW, 24)
    end
    layoutChip()

    if flag then
        Library:_setFlag(win, flag, keyName)
    end

    local buttonHovered = false

    local function paintChip()
        if not keyBtn.Parent then
            return
        end
        local t = Library._theme
        if capturing then
            keyBtn.BackgroundColor3 = t.Accent
            keyBtn.TextColor3 = t.OnAccent
            keyStroke.Color = t.Accent
            keyStroke.Transparency = 1
        else
            keyBtn.BackgroundColor3 = buttonHovered and t.Interactive or t.Elevated
            keyBtn.TextColor3 = t.Text
            if mode == "Toggle" and toggleState then
                keyStroke.Color = t.Accent
                keyStroke.Transparency = 0.25
            else
                keyStroke.Color = t.Stroke
                keyStroke.Transparency = buttonHovered and math.max(0, t.StrokeTransparency - 0.1) or t.StrokeTransparency
            end
        end
    end

    local el: any
    local function setValue(raw: any, silent: boolean)
        local normalized = normalizeCombo(raw)
        local previous = keyName
        capturing = false
        if win._capturingKeybind == el then
            win._capturingKeybind = nil
        end
        keyName = normalized
        keyBtn.Text = formatCombo(keyName)
        layoutChip()
        paintChip()
        if flag then
            Library:_setFlag(win, flag, keyName)
        end
        if not silent then
            win:_notifyChanged()
            if previous ~= normalized then
                if type(opts.OnKeyChanged) == "function" then
                    safeCall(opts.OnKeyChanged, keyName)
                end
                fireChange(el, opts, keyName)
            end
        end
        if type(win.RefreshKeybindOverlay) == "function" then
            win:RefreshKeybindOverlay()
        end
    end

    local function startCapturing()
        if el._destroyed or el.Disabled then
            return
        end
        local previous = win._capturingKeybind
        if previous and previous ~= el and type(previous._stopCapture) == "function" then
            previous:_stopCapture()
        end
        capturing = true
        win._capturingKeybind = el
        keyBtn.Text = "Press a key"
        layoutChip()
        paintChip()
    end

    local function stopCapturing()
        capturing = false
        if win._capturingKeybind == el then
            win._capturingKeybind = nil
        end
        if el._destroyed then
            return
        end
        keyBtn.Text = formatCombo(keyName)
        layoutChip()
        paintChip()
    end

    local function heldModifiers(): { string }
        local held = {}
        for _, name in ipairs(MODIFIER_ORDER) do
            local ok, item = pcall(function()
                return Enum.KeyCode[name]
            end)
            if ok and item ~= nil then
                local down, isDown = pcall(function()
                    return UserInputService:IsKeyDown(item)
                end)
                if down and isDown then
                    table.insert(held, name)
                end
            end
        end
        return held
    end

    -- True when the pressed key is the combo's main key and every modifier
    -- in the combo is currently held down.
    local function comboMatches(pressed: string): boolean
        local mainKey, mods = splitCombo(keyName)
        if mainKey == nil or pressed ~= mainKey then
            return false
        end
        if #mods == 0 then
            return true
        end
        local held = heldModifiers()
        local heldSet = {}
        for _, name in ipairs(held) do
            heldSet[name] = true
        end
        for _, name in ipairs(mods) do
            if not heldSet[name] then
                return false
            end
        end
        return true
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        Mode = mode,
        _titleLabel = nameLabel,
        _chip = keyBtn,
        _onDescription = function(hasDesc: boolean)
            keyBtn.Position = hasDesc and UDim2.new(1, -SPACE_3, 0, 22) or UDim2.new(1, -SPACE_3, 0.5, 0)
        end,
        _onDisabledChanged = function(value: boolean)
            if value then
                if capturing then
                    stopCapturing()
                end
                buttonHovered = false
                if win._keybindHovered == el then
                    win._keybindHovered = nil
                end
                holdActive = false
                toggleState = false
                paintChip()
            end
            if type(win.RefreshKeybindOverlay) == "function" then
                win:RefreshKeybindOverlay()
            end
        end,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false)
        end,
        Get = function()
            return keyName
        end,
        _silentSet = function(raw: any)
            setValue(raw, true)
        end,
        _startCapture = function()
            startCapturing()
        end,
        _stopCapture = function()
            stopCapturing()
        end,
    }

    win:_listen(paintChip)
    paintChip()
    initElement(el, win, tab, true, opts)

    local baseDestroy = el.Destroy
    el.Destroy = function(self)
        if win._capturingKeybind == self then
            capturing = false
            win._capturingKeybind = nil
        end
        if win._keybindHovered == self then
            win._keybindHovered = nil
        end
        baseDestroy(self)
        if type(win.RefreshKeybindOverlay) == "function" then
            win:RefreshKeybindOverlay()
        end
    end

    win._maid:Add(keyBtn.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        buttonHovered = true
        win._keybindHovered = el
        paintChip()
    end))
    win._maid:Add(keyBtn.MouseLeave:Connect(function()
        buttonHovered = false
        if win._keybindHovered == el then
            win._keybindHovered = nil
        end
        paintChip()
    end))
    win._maid:Add(keyBtn.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        if capturing then
            stopCapturing()
        else
            startCapturing()
        end
    end))
    win._maid:Add(keyBtn.MouseButton2Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setValue("None", false)
    end))

    win._maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if el._destroyed then
            return
        end
        if capturing then
            if win._capturingKeybind ~= el then
                capturing = false
                return
            end
            -- A mouse press while the cursor sits on a keybind chip belongs to that
            -- chip (toggle capture / clear); never record it as the captured key.
            local ut = input.UserInputType
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.MouseButton2 or ut == Enum.UserInputType.MouseButton3 then
                local hoveredChip = win._keybindHovered
                if hoveredChip ~= nil and not hoveredChip._destroyed and hoveredChip._chip then
                    local chip = hoveredChip._chip
                    local abs = chip.AbsolutePosition
                    local size = chip.AbsoluteSize
                    local pt = input.Position
                    if chip.Parent and pt.X >= abs.X and pt.X <= abs.X + size.X and pt.Y >= abs.Y and pt.Y <= abs.Y + size.Y then
                        return
                    end
                end
                win._keybindHovered = nil
            end
            local pressed = keyFromInput(input)
            if input.KeyCode == Enum.KeyCode.Escape then
                stopCapturing()
                return
            end
            if pressed then
                if KEY_MODIFIERS[pressed] then
                    -- Wait for the non-modifier half of the chord.
                    local held = heldModifiers()
                    keyBtn.Text = #held > 0 and formatCombo(table.concat(held, "+")) or "Press a key"
                    layoutChip()
                    return
                end
                local held = heldModifiers()
                table.insert(held, pressed)
                setValue(table.concat(held, "+"), false)
            end
            return
        end
        if win._capturingKeybind ~= nil then
            return
        end
        if processed or buttonHovered or el.Disabled then
            return
        end
        if keyName == "None" or keyName == "" then
            return
        end
        local pressed = keyFromInput(input)
        if pressed == nil or not comboMatches(pressed) then
            return
        end
        if mode == "Toggle" then
            toggleState = not toggleState
            paintChip()
            win:_notifyChanged()
            fireChange(el, opts, toggleState)
        elseif mode == "Hold" then
            holdActive = true
            win:_notifyChanged()
            fireChange(el, opts, true)
        else
            win:_notifyChanged()
            fireChange(el, opts, true)
        end
    end))

    win._maid:Add(UserInputService.InputEnded:Connect(function(input)
        if el._destroyed or mode ~= "Hold" or not holdActive or capturing or win._capturingKeybind ~= nil then
            return
        end
        if keyName == "None" or keyName == "" then
            return
        end
        local pressed = keyFromInput(input)
        local mainKey = splitCombo(keyName)
        if pressed ~= nil and mainKey ~= nil and pressed == mainKey then
            holdActive = false
            win:_notifyChanged()
            fireChange(el, opts, false)
        end
    end))

    return el
end


--==================================================================================
-- Dropdown
--==================================================================================

function Elements.Dropdown(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Dropdown")
    local flag = opts.Flag
    local multiple = opts.MultipleOptions == true
    local MAX_VISIBLE_ROWS = 8
    local rowH = 30
    local listPad = SPACE_1
    local filterH = 32

    local optionsList: { string } = {}
    if type(opts.Options) == "table" then
        for _, item in ipairs(opts.Options) do
            optionsList[#optionsList + 1] = tostring(item)
        end
    end

    local headerH = 44
    local descExtra = 0

    local singleValue: string? = nil
    local selectedMap: { [string]: boolean } = {}

    if multiple then
        if type(opts.CurrentOption) == "table" then
            for _, item in ipairs(opts.CurrentOption) do
                local key = tostring(item)
                for _, option in ipairs(optionsList) do
                    if option == key then
                        selectedMap[option] = true
                    end
                end
            end
        elseif type(opts.CurrentOption) == "string" then
            for _, option in ipairs(optionsList) do
                if option == opts.CurrentOption then
                    selectedMap[option] = true
                end
            end
        end
    else
        for _, option in ipairs(optionsList) do
            if option == opts.CurrentOption then
                singleValue = option
                break
            end
        end
        if singleValue == nil and #optionsList > 0 then
            singleValue = optionsList[1]
        end
    end

    local card, cardPlate = makeCard(win, tab, headerH)
    local nameLabel = makeNameLabel(win, card, title, 120, headerH)

    local selectedLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -34, 0, headerH / 2),
        Size = UDim2.fromOffset(116, 18),
        BackgroundTransparency = 1,
        Text = "None",
        Font = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)

    local chevron, chevronIsText, chevronTintKey = createIcon(win, card, "chevron-down", 12, {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0, headerH / 2),
        ZIndex = 7,
    })
    local chevronTintable = chevronIsText or chevronTintKey ~= nil
    local function paintChevron(expandedNow: boolean, t: any)
        local image = Library:_asset(expandedNow and "chevron-up" or "chevron-down")
        if not chevronIsText and image then
            chevron.Image = image
        end
        if not chevronTintable then
            return
        end
        local tint = expandedNow and t.Accent or t.SubText
        if chevronIsText then
            chevron.TextColor3 = tint
        else
            chevron.ImageColor3 = tint
        end
    end

    -- Floating list: one step lifted off the card, hairline edge.
    local optionsFrame = win:_new("Frame", {
        Position = UDim2.fromOffset(SPACE_2, headerH),
        Size = UDim2.new(1, -16, 0, 0),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ClipsDescendants = true,
        ZIndex = 8,
    }, card)
    win:_corner(optionsFrame, R_CARD)
    win:_stroke(optionsFrame, 1)
    win:_bind(optionsFrame, "BackgroundColor3", "Elevated")

    -- Filter field appears only when the list is long enough to need it.
    local filterBox = win:_new("TextBox", {
        Position = UDim2.fromOffset(6, 6),
        Size = UDim2.new(1, -12, 0, 24),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Filter...",
        PlaceholderColor3 = theme.SubText,
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.Text,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        Visible = false,
        ZIndex = 12,
    }, optionsFrame)
    win:_corner(filterBox, R_CHIP)
    win:_stroke(filterBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
    }, filterBox)
    win:_bind(filterBox, "BackgroundColor3", "Input")
    win:_bind(filterBox, "TextColor3", "Text")
    win:_bind(filterBox, "PlaceholderColor3", "SubText")

    local listScroll = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(),
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = theme.SubText,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarImageTransparency = 0.4,
        ZIndex = 8,
    }, optionsFrame)
    win:_bind(listScroll, "ScrollBarImageColor3", "SubText")

    local headerHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, headerH),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local expanded = false
    local headerHovered = false
    local hoveredRow: number? = nil
    local rows = {}
    local rowConns: { any } = {}
    local onRowClick: ((any) -> ())? = nil
    local el: any
    local filterText = ""
    local showFilter = #optionsList > MAX_VISIBLE_ROWS
    local filtered: { string } = {}
    local listHeight = 0

    local function recomputeFiltered()
        filtered = {}
        local needle = filterText:lower()
        for _, option in ipairs(optionsList) do
            if needle == "" or option:lower():find(needle, 1, true) then
                filtered[#filtered + 1] = option
            end
        end
    end
    recomputeFiltered()

    local function relayout()
        local visibleRows = math.min(#filtered, MAX_VISIBLE_ROWS)
        local rowsH = visibleRows * rowH + listPad * 2
        local filterOffset = showFilter and filterH or 0
        listHeight = filterOffset + rowsH
        filterBox.Visible = showFilter
        optionsFrame.Position = UDim2.fromOffset(SPACE_2, headerH + descExtra)
        optionsFrame.Size = UDim2.new(1, -16, 0, listHeight)
        listScroll.Position = UDim2.fromOffset(0, filterOffset)
        listScroll.Size = UDim2.new(1, 0, 0, rowsH)
        listScroll.CanvasSize = UDim2.new(0, 0, 0, #filtered * rowH + listPad * 2)
        card.Size = UDim2.new(1, 0, 0, headerH + descExtra + (expanded and listHeight or 0))
    end

    local function getSelectedArray(): { string }
        local out = {}
        for _, option in ipairs(optionsList) do
            if selectedMap[option] then
                out[#out + 1] = option
            end
        end
        return out
    end

    local function getFlagValue(): any
        if multiple then
            return getSelectedArray()
        end
        return singleValue or "None"
    end

    local function displayText(): string
        if multiple then
            local arr = getSelectedArray()
            if #arr == 0 then
                return "None"
            end
            return table.concat(arr, ", ")
        end
        return singleValue or "None"
    end

    local function paint()
        if el and el._destroyed then
            return
        end
        local t = Library._theme
        local fill = (headerHovered or expanded) and t.Elevated or t.Surface
        card.BackgroundColor3 = fill
        if cardPlate then
            cardPlate.ImageColor3 = fill
        end
        selectedLabel.Text = displayText()
        local hasSelection = multiple and (#getSelectedArray() > 0) or (not multiple and singleValue ~= nil)
        selectedLabel.TextColor3 = hasSelection and t.Text or t.SubText
        paintChevron(expanded, t)
        for index, row in ipairs(rows) do
            local isSelected
            if multiple then
                isSelected = selectedMap[row.option] == true
            else
                isSelected = singleValue == row.option
            end
            row.button.BackgroundColor3 = t.Interactive
            row.button.BackgroundTransparency = (hoveredRow == index) and 0.45 or 1
            row.button.TextColor3 = isSelected and t.Accent or t.SubText
            row.tick.Visible = isSelected == true
        end
    end

    -- Rows are rebuilt whenever SetOptions swaps the list or the filter changes,
    -- so their connections live locally and die with the button.
    local function rebuildRows()
        for i = #rowConns, 1, -1 do
            rowConns[i]:Disconnect()
            rowConns[i] = nil
        end
        for i = #rows, 1, -1 do
            if rows[i].button and rows[i].button.Parent then
                rows[i].button:Destroy()
            end
            rows[i] = nil
        end
        hoveredRow = nil
        for index, option in ipairs(filtered) do
            local rowBtn = win:_new("TextButton", {
                Position = UDim2.fromOffset(0, listPad + (index - 1) * rowH),
                Size = UDim2.new(1, 0, 0, rowH),
                BackgroundColor3 = theme.Interactive,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = option,
                Font = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.SubText,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                AutoButtonColor = false,
                ZIndex = 9,
            }, listScroll)
            win:_new("UIPadding", {
                PaddingLeft = UDim.new(0, SPACE_4),
                PaddingRight = UDim.new(0, 26),
            }, rowBtn)
            local tick = win:_new("Frame", {
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -13, 0.5, 0),
                Size = UDim2.fromOffset(6, 6),
                BackgroundColor3 = theme.Accent,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 10,
            }, rowBtn)
            win:_corner(tick, R_PANEL)
            win:_bind(tick, "BackgroundColor3", "Accent")
            local row = { button = rowBtn, tick = tick, option = option }
            rows[index] = row
            rowConns[#rowConns + 1] = rowBtn.MouseEnter:Connect(function()
                hoveredRow = index
                paint()
            end)
            rowConns[#rowConns + 1] = rowBtn.MouseLeave:Connect(function()
                if hoveredRow == index then
                    hoveredRow = nil
                    paint()
                end
            end)
            rowConns[#rowConns + 1] = rowBtn.MouseButton1Click:Connect(function()
                if (el and el._destroyed) or el.Disabled or not onRowClick then
                    return
                end
                onRowClick(row, index)
            end)
        end
        relayout()
    end

    local function notifyChanged()
        local value = getFlagValue()
        if flag then
            Library:_setFlag(win, flag, value)
        end
        win:_notifyChanged()
        fireChange(el, opts, value)
    end

    local setExpanded: (boolean) -> ()

    onRowClick = function(row)
        if el._destroyed or el.Disabled then
            return
        end
        if multiple then
            selectedMap[row.option] = (not selectedMap[row.option]) or nil
            paint()
            notifyChanged()
        else
            singleValue = row.option
            setExpanded(false)
            paint()
            notifyChanged()
        end
    end

    setExpanded = function(nextExpanded: boolean)
        if el and el._destroyed then
            return
        end
        if nextExpanded and (el.Disabled or #optionsList == 0) then
            nextExpanded = false
        end
        if nextExpanded then
            local prev = win._openDropdown
            if prev and prev ~= el then
                win._openDropdown = nil
                if type(prev._collapse) == "function" then
                    prev._collapse()
                end
            end
        end
        if not nextExpanded and filterText ~= "" then
            filterText = ""
            filterBox.Text = ""
            recomputeFiltered()
            rebuildRows()
        end
        expanded = nextExpanded
        optionsFrame.Visible = expanded
        relayout()
        if expanded then
            win._openDropdown = el
        elseif win._openDropdown == el then
            win._openDropdown = nil
        end
        paint()
    end

    rebuildRows()

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = nameLabel,
        _onDescription = function(hasDesc: boolean)
            descExtra = hasDesc and DESCRIPTION_EXTRA or 0
            relayout()
        end,
        _onDisabledChanged = function(value: boolean)
            if value then
                headerHovered = false
                if expanded then
                    setExpanded(false)
                end
                paint()
            end
        end,
    }
    initElement(el, win, tab, true, opts)
    el._collapse = function()
        setExpanded(false)
    end
    el._expand = function()
        setExpanded(true)
    end

    local baseDestroy = el.Destroy
    el.Destroy = function(self)
        if win._openDropdown == self then
            win._openDropdown = nil
        end
        for i = #rowConns, 1, -1 do
            rowConns[i]:Disconnect()
            rowConns[i] = nil
        end
        baseDestroy(self)
    end

    win._maid:Add(headerHit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        headerHovered = true
        paint()
    end))
    win._maid:Add(headerHit.MouseLeave:Connect(function()
        headerHovered = false
        paint()
    end))
    win._maid:Add(headerHit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setExpanded(not expanded)
    end))
    win._maid:Add(filterBox:GetPropertyChangedSignal("Text"):Connect(function()
        if el._destroyed then
            return
        end
        local text = filterBox.Text or ""
        if text == filterText then
            return
        end
        filterText = text
        recomputeFiltered()
        rebuildRows()
        paint()
    end))

    local function setValue(raw: any, silent: boolean)
        if multiple then
            local newMap: { [string]: boolean } = {}
            if type(raw) == "table" then
                for _, item in ipairs(raw) do
                    newMap[tostring(item)] = true
                end
            elseif type(raw) == "string" then
                newMap[raw] = true
            end
            local changed = false
            for _, option in ipairs(optionsList) do
                local before = selectedMap[option] == true
                local after = newMap[option] == true
                if before ~= after then
                    changed = true
                end
                selectedMap[option] = after or nil
            end
            paint()
            local arr = getSelectedArray()
            if flag then
                Library:_setFlag(win, flag, arr)
            end
            if not silent and changed then
                win:_notifyChanged()
                fireChange(el, opts, arr)
            end
        else
            local candidate: string? = nil
            if type(raw) == "string" then
                candidate = raw
            elseif type(raw) == "number" then
                candidate = tostring(raw)
            end
            local value: string? = nil
            for _, option in ipairs(optionsList) do
                if option == candidate then
                    value = option
                    break
                end
            end
            if value == nil then
                value = singleValue or optionsList[1]
            end
            local changed = value ~= singleValue
            singleValue = value
            paint()
            if flag then
                Library:_setFlag(win, flag, singleValue or "None")
            end
            if not silent and changed then
                win:_notifyChanged()
                fireChange(el, opts, singleValue)
            end
        end
    end

    el.Set = function(self, raw: any)
        if self._destroyed then
            return
        end
        setValue(raw, false)
    end
    el.Get = function()
        return getFlagValue()
    end
    el._silentSet = function(raw: any)
        setValue(raw, true)
    end
    -- Swap the option list in place without firing the callback. Used by the
    -- settings tab when profile names or theme presets change under the header.
    el.SetOptions = function(self, list: { any }, selected: any?)
        if self._destroyed then
            return
        end
        local rebuilt: { string } = {}
        if type(list) == "table" then
            for _, item in ipairs(list) do
                rebuilt[#rebuilt + 1] = tostring(item)
            end
        end
        optionsList = rebuilt
        selectedMap = {}
        singleValue = nil
        showFilter = #optionsList > MAX_VISIBLE_ROWS
        if filterText ~= "" then
            filterText = ""
            filterBox.Text = ""
        end
        if multiple then
            local picks: { any } = {}
            if type(selected) == "table" then
                picks = selected
            elseif type(selected) == "string" then
                picks = { selected }
            end
            for _, item in ipairs(picks) do
                local key = tostring(item)
                for _, option in ipairs(optionsList) do
                    if option == key then
                        selectedMap[option] = true
                    end
                end
            end
        else
            for _, option in ipairs(optionsList) do
                if option == tostring(selected) then
                    singleValue = option
                    break
                end
            end
            if singleValue == nil and #optionsList > 0 then
                singleValue = optionsList[1]
            end
        end
        recomputeFiltered()
        rebuildRows()
        if expanded and #optionsList == 0 then
            setExpanded(false)
        else
            paint()
        end
        if flag then
            Library:_setFlag(win, flag, getFlagValue())
        end
    end

    if flag then
        Library:_setFlag(win, flag, getFlagValue())
    end
    paint()
    win:_listen(paint)
    return el
end


--==================================================================================
-- ColorPicker
--==================================================================================

local function hexToColor3(raw: string): Color3?
    local text = tostring(raw or ""):gsub("#", "")
    text = text:match("^%s*(.-)%s*$") or ""
    if #text == 3 then
        text = text:sub(1, 1):rep(2) .. text:sub(2, 2):rep(2) .. text:sub(3, 3):rep(2)
    end
    if #text ~= 6 or not text:match("^%x%x%x%x%x%x$") then
        return nil
    end
    local r = tonumber(text:sub(1, 2), 16) or 0
    local g = tonumber(text:sub(3, 4), 16) or 0
    local b = tonumber(text:sub(5, 6), 16) or 0
    return Color3.fromRGB(r, g, b)
end

local function colorsDiffer(a: Color3, b: Color3): boolean
    local eps = 1 / 510
    return math.abs(a.R - b.R) > eps or math.abs(a.G - b.G) > eps or math.abs(a.B - b.B) > eps
end

function Elements.ColorPicker(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Color Picker")
    local flag = opts.Flag

    local initialColor: Color3 = typeof(opts.Color) == "Color3" and opts.Color or Color3.fromRGB(124, 140, 248)
    local h, s, v = initialColor:ToHSV()
    local currentColor = Color3.fromHSV(h, s, v)
    local lastCommitted = currentColor

    local headerH = 44
    local pickerH = 214

    local card, cardPlate = makeCard(win, tab, headerH)
    -- 124 keeps the label 8 px clear of the 104 px swatch chip at the right edge.
    local nameLabel = makeNameLabel(win, card, title, 124, headerH)

    -- Neutral readout chip: colour lives in a 12 px square, hex in mono text.
    local SWATCH_W = 104
    local swatchChip = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -SPACE_3, 0, 22),
        Size = UDim2.fromOffset(SWATCH_W, 24),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, card)
    win:_corner(swatchChip, R_CHIP)
    win:_stroke(swatchChip, 1)
    win:_bind(swatchChip, "BackgroundColor3", "Input")
    local swatch = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 6),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = currentColor,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, swatchChip)
    win:_corner(swatch, R_MICRO)
    win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Shadow,
        Transparency = 0.45,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, swatch)
    local swatchLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(26, 0),
        Size = UDim2.fromOffset(56, 24),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 9,
    }, swatchChip)
    win:_bind(swatchLabel, "TextColor3", "Text")

    local chevron, chevronIsText, chevronTintKey = createIcon(win, card, "chevron-down", 11, {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -(SPACE_3 + 10), 0, 22),
        ZIndex = 9,
    })
    local chevronTintable = chevronIsText or chevronTintKey ~= nil
    local function paintChevron(expandedNow: boolean, t: any)
        local image = Library:_asset(expandedNow and "chevron-up" or "chevron-down")
        if not chevronIsText and image then
            chevron.Image = image
        end
        if not chevronTintable then
            return
        end
        local tint = expandedNow and t.Accent or t.SubText
        if chevronIsText then
            chevron.TextColor3 = tint
        else
            chevron.ImageColor3 = tint
        end
    end

    local headerHit = win:_new("TextButton", {
        Size = UDim2.new(1, 0, 0, headerH),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local picker = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH),
        Size = UDim2.new(1, 0, 0, pickerH),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 7,
    }, card)
    win:_corner(picker, R_PANEL)
    win:_stroke(picker, 1)
    win:_bind(picker, "BackgroundColor3", "Elevated")

    -- SV square (saturation X, value Y): hue base + white and black washes.
    local sv = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 10),
        Size = UDim2.new(1, -24, 0, 92),
        BackgroundColor3 = Color3.fromHSV(h, 1, 1),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 8,
    }, picker)
    win:_corner(sv, R_CHIP)
    win:_new("UIGradient", {
        Color = ColorSequence.new(Color3.new(1, 1, 1)),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, sv)
    local svShade = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BorderSizePixel = 0,
        ZIndex = 9,
    }, sv)
    win:_new("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(1, 0),
        }),
    }, svShade)

    local svMarker = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(s, 1 - v),
        Size = UDim2.fromOffset(12, 12),
        BackgroundTransparency = 1,
        ZIndex = 11,
    }, sv)
    win:_corner(svMarker, 6)
    win:_new("UIStroke", {
        Thickness = 2,
        Color = Color3.new(1, 1, 1),
        Transparency = 0.1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, svMarker)

    -- Hue spectrum bar: fixed slices, no gradients.
    local hueBar = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 108),
        Size = UDim2.new(1, -24, 0, 12),
        BackgroundColor3 = Color3.fromRGB(255, 0, 0),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 8,
    }, picker)
    win:_corner(hueBar, 6)
    local HUE_SLICES = 24
    for sliceIndex = 0, HUE_SLICES - 1 do
        win:_new("Frame", {
            Position = UDim2.fromScale(sliceIndex / HUE_SLICES, 0),
            Size = UDim2.fromScale(1 / HUE_SLICES + 0.002, 1),
            BackgroundColor3 = Color3.fromHSV((sliceIndex + 0.5) / HUE_SLICES, 1, 1),
            BorderSizePixel = 0,
            ZIndex = 8,
        }, hueBar)
    end

    local hueMarker = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 12, 0, 114),
        Size = UDim2.fromOffset(8, 16),
        BackgroundColor3 = theme.Knob,
        BorderSizePixel = 0,
        ZIndex = 12,
    }, picker)
    win:_corner(hueMarker, R_CHIP)
    win:_bind(hueMarker, "BackgroundColor3", "Knob")
    local hueStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Shadow,
        Transparency = 0.45,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, hueMarker)
    win:_bind(hueStroke, "Color", "Shadow")

    -- RGB row: three equal columns that stretch with the card width, so the
    -- picker fits a 2-column module card (~300 px) and a floating panel alike.
    local function makePickerLabel(parent: Instance, text: string, x: UDim, y: number, height: number)
        local label = win:_new("TextLabel", {
            Position = UDim2.new(x.Scale, x.Offset, 0, y),
            Size = UDim2.new(parent == picker and 1 or 1, 0, 0, height),
            BackgroundTransparency = 1,
            Text = text,
            Font = FONT_MED,
            TextSize = 11,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 8,
        }, parent)
        win:_bind(label, "TextColor3", "SubText")
        return label
    end

    local function makePickerBox(x: UDim2, width: UDim2, y: number, height: number, codeFont: boolean?)
        local box = win:_new("TextBox", {
            Position = x,
            Size = UDim2.new(width.Scale, width.Offset, 0, height),
            BackgroundColor3 = theme.Input,
            BorderSizePixel = 0,
            Text = "",
            Font = FONT,
            TextSize = 12,
            TextColor3 = theme.Text,
            ClearTextOnFocus = false,
            ZIndex = 8,
        }, picker)
        if codeFont then
            box.Font = FONT_CODE
        end
        win:_corner(box, R_CHIP)
        win:_stroke(box, 1)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 7),
            PaddingRight = UDim.new(0, 7),
        }, box)
        win:_bind(box, "BackgroundColor3", "Input")
        win:_bind(box, "TextColor3", "Text")
        return box
    end

    local function colX(index: number): UDim
        -- Columns start at 12 px + index * (W - 16) / 3.
        return UDim.new(index / 3, 12 - index * (16 / 3))
    end

    local rgbY = 130
    local colW = UDim.new(1 / 3, -(40 / 3))
    local rBox, gBox, bBox
    do
        local channels = { { "R", 0 }, { "G", 1 }, { "B", 2 } }
        local boxes = {}
        for _, ch in ipairs(channels) do
            local label = makePickerLabel(picker, ch[1], colX(ch[2]), rgbY, 14)
            label.Size = UDim2.new(1 / 3, -(40 / 3), 0, 14)
            label.TextXAlignment = Enum.TextXAlignment.Left
            boxes[ch[2]] = makePickerBox(UDim2.new(colX(ch[2]).Scale, colX(ch[2]).Offset, 0, rgbY + 16), colW, rgbY + 16, 26, false)
            boxes[ch[2]].TextXAlignment = Enum.TextXAlignment.Center
        end
        rBox, gBox, bBox = boxes[0], boxes[1], boxes[2]
    end

    local hexRowY = 178
    local hexLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, hexRowY),
        Size = UDim2.fromOffset(26, 26),
        BackgroundTransparency = 1,
        Text = "Hex",
        Font = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, picker)
    win:_bind(hexLabel, "TextColor3", "SubText")
    local hexBox = makePickerBox(UDim2.new(0, 40, 0, hexRowY), UDim.new(0, 92), hexRowY, 26, true)
    hexBox.TextXAlignment = Enum.TextXAlignment.Center

    local hsvLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -12, 0, hexRowY),
        Size = UDim2.new(0, 160, 0, 26),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, picker)
    win:_bind(hsvLabel, "TextColor3", "SubText")

    local svHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(12, 10),
        Size = UDim2.new(1, -24, 0, 92),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 13,
    }, picker)
    local hueHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(12, 102),
        Size = UDim2.new(1, -24, 0, 24),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 13,
    }, picker)

    local expanded = false
    local headerHovered = false
    local descExtra = 0
    local dragSV = false
    local dragHue = false
    local el: any

    local function relayoutPicker()
        picker.Position = UDim2.fromOffset(0, headerH + descExtra)
        card.Size = UDim2.new(1, 0, 0, headerH + descExtra + (expanded and pickerH or 0))
    end

    local function paintHeader()
        if el and el._destroyed then
            return
        end
        local t = Library._theme
        local fill = (headerHovered or expanded) and t.Interactive or t.Elevated
        card.BackgroundColor3 = fill
        if cardPlate then
            cardPlate.ImageColor3 = fill
        end
        paintChevron(expanded, t)
    end

    local function paint()
        local t = Library._theme
        local hueColor = Color3.fromHSV(h, 1, 1)
        sv.BackgroundColor3 = hueColor
        currentColor = Color3.fromHSV(h, s, v)
        svMarker.Position = UDim2.fromScale(s, 1 - v)
        local barWidth = hueBar.AbsoluteSize.X
        if barWidth <= 0 then
            barWidth = math.max(40, picker.AbsoluteSize.X - 24)
        end
        hueMarker.Position = UDim2.new(0, 12 + h * barWidth, 0, 114)
        swatch.BackgroundColor3 = currentColor
        local ri = math.clamp(math.floor(currentColor.R * 255 + 0.5), 0, 255)
        local gi = math.clamp(math.floor(currentColor.G * 255 + 0.5), 0, 255)
        local bi = math.clamp(math.floor(currentColor.B * 255 + 0.5), 0, 255)
        rBox.Text = tostring(ri)
        gBox.Text = tostring(gi)
        bBox.Text = tostring(bi)
        local hex = string.format("%02X%02X%02X", ri, gi, bi)
        hexBox.Text = hex
        swatchLabel.Text = hex
        swatchLabel.TextColor3 = t.Text
        hsvLabel.Text = string.format(
            "H:%d° S:%d%% V:%d%%",
            math.floor(h * 360 + 0.5) % 360,
            math.floor(s * 100 + 0.5),
            math.floor(v * 100 + 0.5)
        )
        hsvLabel.TextColor3 = t.SubText
        paintHeader()
    end

    local function commit(notify: boolean)
        local changed = colorsDiffer(lastCommitted, currentColor)
        lastCommitted = currentColor
        if flag then
            Library:_setFlag(win, flag, currentColor)
        end
        if notify and changed then
            win:_notifyChanged()
            fireChange(el, opts, currentColor)
        end
    end

    local function applyFromColor(color: Color3)
        local nh, ns, nv = color:ToHSV()
        if ns > 0 and nv > 0 then
            h = nh
        end
        s = ns
        v = nv
    end

    paint()
    if flag then
        Library:_setFlag(win, flag, currentColor)
    end
    lastCommitted = currentColor

    local function setExpanded(nextExpanded: boolean)
        if el and el._destroyed then
            return
        end
        if nextExpanded and el.Disabled then
            nextExpanded = false
        end
        if nextExpanded then
            local prev = win._openDropdown
            if prev and prev ~= el then
                win._openDropdown = nil
                if type(prev._collapse) == "function" then
                    prev._collapse()
                end
            end
        end
        expanded = nextExpanded
        picker.Visible = expanded
        relayoutPicker()
        if expanded then
            win._openDropdown = el
        elseif win._openDropdown == el then
            win._openDropdown = nil
        end
        paintHeader()
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _svHit = svHit,
        _hueHit = hueHit,
        _titleLabel = nameLabel,
        _onDescription = function(hasDesc: boolean)
            descExtra = hasDesc and DESCRIPTION_EXTRA or 0
            relayoutPicker()
        end,
        _onDisabledChanged = function(value: boolean)
            if value then
                dragSV = false
                dragHue = false
                headerHovered = false
                if expanded then
                    setExpanded(false)
                end
                paintHeader()
            end
        end,
    }
    initElement(el, win, tab, true, opts)
    el._collapse = function()
        setExpanded(false)
    end
    el._expand = function()
        setExpanded(true)
    end
    local baseDestroy = el.Destroy
    el.Destroy = function(self)
        if win._openDropdown == self then
            win._openDropdown = nil
        end
        baseDestroy(self)
    end

    local function resolveColor(color: any): Color3?
        if typeof(color) == "Color3" then
            return color
        end
        if type(color) == "string" then
            return hexToColor3(color)
        end
        return nil
    end

    el.Set = function(self, color: any)
        if self._destroyed then
            return
        end
        local resolved = resolveColor(color)
        if not resolved then
            return
        end
        applyFromColor(resolved)
        paint()
        commit(true)
    end
    el.Get = function()
        return currentColor
    end
    el._silentSet = function(color: any)
        local resolved = resolveColor(color)
        if not resolved then
            return
        end
        applyFromColor(resolved)
        paint()
        commit(false)
    end

    win:_listen(function()
        paint()
    end)

    win._maid:Add(headerHit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        headerHovered = true
        paintHeader()
    end))
    win._maid:Add(headerHit.MouseLeave:Connect(function()
        headerHovered = false
        paintHeader()
    end))
    win._maid:Add(headerHit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setExpanded(not expanded)
    end))

    -- Swatch chip doubles as a copy-hex button: click copies RRGGBB, label
    -- confirms for a beat, then restores the live hex readout.
    local copyHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 13,
    }, swatchChip)
    local copyResetToken = 0
    win._maid:Add(copyHit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        local ri = math.clamp(math.floor(currentColor.R * 255 + 0.5), 0, 255)
        local gi = math.clamp(math.floor(currentColor.G * 255 + 0.5), 0, 255)
        local bi = math.clamp(math.floor(currentColor.B * 255 + 0.5), 0, 255)
        local hex = string.format("%02X%02X%02X", ri, gi, bi)
        local copied = false
        if type(setclipboard) == "function" then
            local ok = pcall(setclipboard, hex)
            copied = ok
        end
        copyResetToken += 1
        local token = copyResetToken
        swatchLabel.Text = copied and "Copied" or hex
        task.delay(0.8, function()
            if token == copyResetToken and not el._destroyed and swatchLabel.Parent then
                paint()
            end
        end)
    end))

    local function updateSV(input: InputObject)
        local abs = sv.AbsolutePosition
        local size = sv.AbsoluteSize
        if size.X <= 0 or size.Y <= 0 then
            return
        end
        s = math.clamp((input.Position.X - abs.X) / size.X, 0, 1)
        v = 1 - math.clamp((input.Position.Y - abs.Y) / size.Y, 0, 1)
        paint()
        commit(true)
    end

    local function updateHue(input: InputObject)
        local abs = hueBar.AbsolutePosition
        local size = hueBar.AbsoluteSize
        if size.X <= 0 then
            return
        end
        h = math.clamp((input.Position.X - abs.X) / size.X, 0, 1)
        paint()
        commit(true)
    end

    local function onColorPointer(input: InputObject)
        if el._destroyed or el.Disabled then
            win._pointer:End(el)
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        if dragSV then
            updateSV(input)
        elseif dragHue then
            updateHue(input)
        end
    end

    local function onColorPointerEnded(input: InputObject)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragSV = false
            dragHue = false
            win._pointer:End(el)
        end
    end

    win._maid:Add(svHit.InputBegan:Connect(function(input)
        if el._destroyed or el.Disabled then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragSV = true
            updateSV(input)
            win._pointer:Begin(el, { Changed = onColorPointer, Ended = onColorPointerEnded, Origin = svHit })
        end
    end))
    win._maid:Add(hueHit.InputBegan:Connect(function(input)
        if el._destroyed or el.Disabled then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragHue = true
            updateHue(input)
            win._pointer:Begin(el, { Changed = onColorPointer, Ended = onColorPointerEnded, Origin = hueHit })
        end
    end))

    local function commitRGBBoxes()
        if el._destroyed or el.Disabled then
            paint()
            return
        end
        local r = tonumber(rBox.Text)
        local g = tonumber(gBox.Text)
        local b = tonumber(bBox.Text)
        if not r or not g or not b then
            paint()
            return
        end
        r = math.clamp(math.floor(r + 0.5), 0, 255)
        g = math.clamp(math.floor(g + 0.5), 0, 255)
        b = math.clamp(math.floor(b + 0.5), 0, 255)
        applyFromColor(Color3.fromRGB(r, g, b))
        paint()
        commit(true)
    end
    win._maid:Add(rBox.FocusLost:Connect(commitRGBBoxes))
    win._maid:Add(gBox.FocusLost:Connect(commitRGBBoxes))
    win._maid:Add(bBox.FocusLost:Connect(commitRGBBoxes))
    win._maid:Add(hexBox.FocusLost:Connect(function()
        if el._destroyed or el.Disabled then
            paint()
            return
        end
        local parsed = hexToColor3(hexBox.Text)
        if not parsed then
            paint()
            return
        end
        applyFromColor(parsed)
        paint()
        commit(true)
    end))

    return el
end

--==================================================================================
-- Stage 4A elements: Checkbox, RangeSlider, Segmented, ButtonRow, Group, Image, Code
-- Shares the Stage 3 lifecycle helper (initElement / fireChange) in 04_elements.luau.
-- Legacy option names stay: CurrentValue, Range, Increment, Suffix, Flag, Callback.
--==================================================================================

local function blendColors(a: Color3, b: Color3, t: number): Color3
    return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
end

--==================================================================================
-- Checkbox
--==================================================================================

function Elements.Checkbox(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Checkbox")
    local flag = opts.Flag
    local value = opts.CurrentValue == true

    local card = makeCard(win, tab, 40)
    local box = win:_new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, SPACE_3, 0.5, 0),
        Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(box, R_CHIP)
    local boxStroke = win:_stroke(box, 1)

    local checkObj, checkIsText = createIcon(win, box, "check", 12, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(12, 12),
        ZIndex = 8,
        Visible = false,
    })

    local nameLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(40, 0),
        Size = UDim2.new(1, -54, 1, 0),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Body,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(nameLabel, "TextColor3", "Text")

    local hit = win:_new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local hovered = false

    local function paintHover()
        local t = Library._theme
        card.BackgroundColor3 = hovered and blendColors(t.Elevated, t.Interactive, 0.5) or t.Elevated
    end

    local function paintCheckColor()
        local t = Library._theme
        if checkIsText then
            checkObj.TextColor3 = t.OnAccent
        else
            checkObj.ImageColor3 = t.OnAccent
        end
    end

    local function paint(animated: boolean)
        local t = Library._theme
        local fill = value and t.Accent or t.Input
        local strokeColor = value and blendColors(t.Accent, t.OnAccent, 0.22) or t.Stroke
        local strokeTrans = value and 0.5 or t.StrokeTransparency
        if animated then
            local info = TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(box, "bg", info, { BackgroundColor3 = fill })
            Library:_tween(boxStroke, "stroke", info, { Color = strokeColor, Transparency = strokeTrans })
        else
            Library:_cancelTween(box, "bg")
            Library:_cancelTween(boxStroke, "stroke")
            box.BackgroundColor3 = fill
            boxStroke.Color = strokeColor
            boxStroke.Transparency = strokeTrans
        end
        checkObj.Visible = value
        paintCheckColor()
    end

    local el: any

    local function setValue(nextValue: boolean, silent: boolean)
        if el._destroyed then
            return
        end
        local changed = nextValue ~= value
        value = nextValue
        paint(not silent)
        if flag then
            Library:_setFlag(win, flag, value)
        end
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, value)
        end
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = nameLabel,
        Set = function(self, nextValue: any)
            if self._destroyed then
                return
            end
            setValue(nextValue == true, false)
        end,
        _silentSet = function(nextValue: any)
            if el._destroyed then
                return
            end
            setValue(nextValue == true, true)
        end,
        Get = function(self)
            return value
        end,
    }

    win:_listen(function()
        paint(false)
        paintHover()
    end)

    win._maid:Add(hit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        hovered = true
        paintHover()
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
    end))
    win._maid:Add(hit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setValue(not value, false)
    end))

    initElement(el, win, tab, true, opts)
    if flag then
        Library:_setFlag(win, flag, value)
    end
    paint(false)
    paintHover()
    return el
end

--==================================================================================
-- RangeSlider
--==================================================================================

function Elements.RangeSlider(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Range Slider")
    local range = type(opts.Range) == "table" and opts.Range or { 0, 100 }
    local minValue = tonumber(range[1]) or 0
    local maxValue = tonumber(range[2]) or 100
    if maxValue <= minValue then
        maxValue = minValue + 1
    end
    local increment = tonumber(opts.Increment) or 1
    if increment <= 0 then
        increment = 1
    end
    local suffix = tostring(opts.Suffix or "")
    local flag = opts.Flag

    local function clampToStep(raw: any): number
        local numeric = math.clamp(tonumber(raw) or minValue, minValue, maxValue)
        local steps = math.floor((numeric - minValue) / increment + 0.5)
        local snapped = minValue + steps * increment
        if snapped > maxValue then
            snapped = minValue + math.floor((maxValue - minValue) / increment + 1e-9) * increment
        end
        return math.clamp(snapped, minValue, maxValue)
    end

    local initial = type(opts.CurrentValue) == "table" and opts.CurrentValue or opts.CurrentRange
    local lo = clampToStep(type(initial) == "table" and initial[1] ~= nil and initial[1] or minValue)
    local hi = clampToStep(type(initial) == "table" and initial[2] ~= nil and initial[2] or maxValue)
    if lo > hi then
        lo, hi = hi, lo
    end

    local card = makeCard(win, tab, 64)
    local nameLabel = makeNameLabel(win, card, title, 136)

    local valueLabel = win:_new("TextLabel", {
        Position = UDim2.new(1, -124, 0, 8),
        Size = UDim2.fromOffset(112, 18),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = TEXT_SIZE.Caption,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "SubText")

    local fill = win:_new("Frame", {
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    -- fill is parented to a track holder so Position/Size are relative to the track.
    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(SPACE_3, 40),
        Size = UDim2.new(1, -24, 0, 4),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, card)
    win:_corner(track, 2)
    win:_bind(track, "BackgroundColor3", "Interactive")
    fill.Parent = track
    win:_corner(fill, 2)
    win:_bind(fill, "BackgroundColor3", "Accent")

    local function makeHandle(): any
        local handle = win:_new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0, 0, 0, 42),
            Size = UDim2.fromOffset(12, 12),
            BackgroundColor3 = theme.Knob,
            BorderSizePixel = 0,
            ZIndex = 9,
        }, card)
        win:_corner(handle, R_MICRO + 3)
        win:_bind(handle, "BackgroundColor3", "Knob")
        local ring = win:_stroke(handle, 2)
        ring.Color = theme.Accent
        ring.Transparency = 0.25
        return handle, ring
    end
    local handleLo, ringLo = makeHandle()
    local handleHi, ringHi = makeHandle()

    local hit = win:_new("TextButton", {
        Position = UDim2.fromOffset(SPACE_3, 29),
        Size = UDim2.new(1, -24, 0, 30),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local hovered = false
    local dragging: string? = nil

    local function paintHover()
        local t = Library._theme
        card.BackgroundColor3 = (hovered or dragging ~= nil) and blendColors(t.Elevated, t.Interactive, 0.5) or t.Elevated
    end

    local function paint(animated: boolean)
        local t = Library._theme
        local span = maxValue - minValue
        local pLo = math.clamp((lo - minValue) / span, 0, 1)
        local pHi = math.clamp((hi - minValue) / span, 0, 1)
        local fillPos = UDim2.new(pLo, 0, 0, 0)
        local fillSize = UDim2.new(math.max(0, pHi - pLo), 0, 1, 0)
        local posLo = UDim2.new(pLo, 0, 0, 42)
        local posHi = UDim2.new(pHi, 0, 0, 42)
        if animated then
            local info = TweenInfo.new(0.12, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(fill, "range", info, { Position = fillPos, Size = fillSize })
            Library:_tween(handleLo, "pos", info, { Position = posLo })
            Library:_tween(handleHi, "pos", info, { Position = posHi })
        else
            Library:_cancelTween(fill, "range")
            Library:_cancelTween(handleLo, "pos")
            Library:_cancelTween(handleHi, "pos")
            fill.Position = fillPos
            fill.Size = fillSize
            handleLo.Position = posLo
            handleHi.Position = posHi
        end
        local loActive = dragging == "lo"
        local hiActive = dragging == "hi"
        handleLo.Size = UDim2.fromOffset(loActive and 14 or 12, loActive and 14 or 12)
        handleHi.Size = UDim2.fromOffset(hiActive and 14 or 12, hiActive and 14 or 12)
        ringLo.Transparency = loActive and 0 or 0.3
        ringHi.Transparency = hiActive and 0 or 0.3
        ringLo.Color = t.Accent
        ringHi.Color = t.Accent
        valueLabel.Text = formatNumber(lo) .. " – " .. formatNumber(hi) .. suffix
        paintHover()
    end

    local el: any

    local function setValue(newLo: any, newHi: any, silent: boolean)
        if el._destroyed then
            return
        end
        local nlo = clampToStep(newLo)
        local nhi = clampToStep(newHi)
        if nlo > nhi then
            nlo, nhi = nhi, nlo
        end
        local changed = nlo ~= lo or nhi ~= hi
        lo, hi = nlo, nhi
        paint((not silent) and dragging == nil)
        if flag then
            Library:_setFlag(win, flag, { lo, hi })
        end
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, { lo, hi })
        end
    end

    local function updateFromPointer(input: any, chosen: string)
        if el.Disabled then
            return
        end
        local width = hit.AbsoluteSize.X
        if width <= 0 then
            return
        end
        local pct = math.clamp((input.Position.X - hit.AbsolutePosition.X) / width, 0, 1)
        local v = clampToStep(minValue + (maxValue - minValue) * pct)
        if chosen == "lo" then
            if v > hi then
                v = hi
            end
            setValue(v, hi, false)
        else
            if v < lo then
                v = lo
            end
            setValue(lo, v, false)
        end
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _hit = hit,
        _titleLabel = nameLabel,
        Set = function(self, a: any, b: any)
            if self._destroyed then
                return
            end
            if type(a) == "table" then
                setValue(a[1] ~= nil and a[1] or lo, a[2] ~= nil and a[2] or hi, false)
            elseif a ~= nil and b ~= nil then
                setValue(a, b, false)
            elseif tonumber(a) ~= nil then
                local v = clampToStep(a)
                setValue(v, v, false)
            end
        end,
        _silentSet = function(raw: any)
            if el._destroyed then
                return
            end
            if type(raw) == "table" then
                setValue(raw[1] ~= nil and raw[1] or lo, raw[2] ~= nil and raw[2] or hi, true)
            elseif tonumber(raw) ~= nil then
                local v = clampToStep(raw)
                setValue(v, v, true)
            end
        end,
        Get = function(self)
            return { lo, hi }
        end,
    }

    win:_listen(function()
        paint(false)
    end)

    win._maid:Add(hit.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        hovered = true
        paintHover()
    end))
    win._maid:Add(hit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
    end))
    local function onRangePointer(input: any)
        if el._destroyed then
            win._pointer:End(el)
            return
        end
        if dragging == nil then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        updateFromPointer(input, dragging)
    end

    local function onRangePointerEnded(input: any)
        if dragging == nil then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = nil
            paint(false)
            if not el.Disabled and flag ~= nil then
                win:_notifyChanged()
            end
            win._pointer:End(el)
        end
    end

    win._maid:Add(hit.InputBegan:Connect(function(input: any)
        if el._destroyed or el.Disabled then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local width = math.max(1, hit.AbsoluteSize.X)
        local px = input.Position.X - hit.AbsolutePosition.X
        local span = maxValue - minValue
        local loX = ((lo - minValue) / span) * width
        local hiX = ((hi - minValue) / span) * width
        local pick: string
        if px <= loX then
            pick = "lo"
        elseif px >= hiX then
            pick = "hi"
        else
            pick = (px - loX) <= (hiX - px) and "lo" or "hi"
        end
        dragging = pick
        paint(false)
        updateFromPointer(input, pick)
        win._pointer:Begin(el, { Changed = onRangePointer, Ended = onRangePointerEnded, Origin = hit })
    end))

    initElement(el, win, tab, true, opts)
    if flag then
        Library:_setFlag(win, flag, { lo, hi })
    end
    paint(false)
    return el
end

--==================================================================================
-- Segmented control
--==================================================================================

function Elements.Segmented(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local hasTitle = opts.Name ~= nil and tostring(opts.Name) ~= ""
    local title = hasTitle and tostring(opts.Name) or "Segmented"
    local flag = opts.Flag

    local rawOptions = type(opts.Options) == "table" and opts.Options or {}
    local items = {}
    for i = 1, math.min(#rawOptions, 10) do
        local entry = rawOptions[i]
        if type(entry) == "table" then
            local value = entry.Value ~= nil and tostring(entry.Value) or tostring(entry.Name or entry.Label or entry.Text or "")
            local label = tostring(entry.Name or entry.Label or entry.Text or value)
            if value ~= "" then
                table.insert(items, { value = value, label = label })
            end
        else
            local text = tostring(entry)
            if text ~= "" then
                table.insert(items, { value = text, label = text })
            end
        end
    end
    if #items == 0 then
        items = { { value = "Option 1", label = "Option 1" }, { value = "Option 2", label = "Option 2" } }
    end

    local activeIndex = 1
    local wanted = opts.CurrentValue
    if wanted ~= nil then
        local wantedText = tostring(wanted)
        for i, item in ipairs(items) do
            if item.value == wantedText then
                activeIndex = i
                break
            end
        end
        if type(wanted) == "number" and items[wanted] and items[wanted].value ~= wantedText then
            activeIndex = math.clamp(math.floor(wanted), 1, #items)
        end
    end

    local count = #items
    local cardH = hasTitle and 74 or 44
    local trackY = hasTitle and 32 or 7
    local card = makeCard(win, tab, cardH)
    local titleLabel = nil
    if hasTitle then
        titleLabel = makeNameLabel(win, card, title, 24, 30)
    end

    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(SPACE_3, trackY),
        Size = UDim2.new(1, -24, 0, 30),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, card)
    win:_corner(track, R_CHIP)
    win:_stroke(track, 1)
    win:_bind(track, "BackgroundColor3", "Input")

    local indicator = win:_new("Frame", {
        Position = UDim2.new(0, 3, 0, 3),
        Size = UDim2.new(1 / count, -6 / count, 1, -6),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, track)
    win:_corner(indicator, R_CHIP - 1)
    win:_bind(indicator, "BackgroundColor3", "Accent")

    local function indicatorPos(index: number): UDim2
        local n = count
        local i = index - 1
        return UDim2.new(i / n, 3 - 6 * i / n, 0, 3)
    end

    local hoveredIndex: number? = nil
    local labelButtons: { any } = {}
    local labelTexts: { any } = {}

    local function paintLabels()
        local t = Library._theme
        for i, btn in ipairs(labelButtons) do
            local color
            if i == activeIndex then
                color = t.OnAccent
            elseif i == hoveredIndex then
                color = t.Text
            else
                color = t.SubText
            end
            btn.TextColor3 = color
        end
    end

    local function moveIndicator(animated: boolean)
        local target = indicatorPos(activeIndex)
        if animated then
            Library:_tween(indicator, "segPos", TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Position = target })
        else
            Library:_cancelTween(indicator, "segPos")
            indicator.Position = target
        end
    end

    for i, item in ipairs(items) do
        local btn = win:_new("TextButton", {
            Position = UDim2.new((i - 1) / count, 0, 0, 0),
            Size = UDim2.new(1 / count, 0, 1, 0),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 9,
        }, track)
        local label = win:_new("TextLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = item.label,
            Font = FONT_MED,
            TextSize = TEXT_SIZE.Caption,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 9,
        }, btn)
        labelButtons[i] = label
        labelTexts[i] = item.label

        win._maid:Add(btn.MouseEnter:Connect(function()
            if el.Disabled or el._destroyed then
                return
            end
            hoveredIndex = i
            paintLabels()
        end))
        win._maid:Add(btn.MouseLeave:Connect(function()
            if hoveredIndex == i then
                hoveredIndex = nil
                paintLabels()
            end
        end))
        win._maid:Add(btn.MouseButton1Click:Connect(function()
            if el.Disabled or el._destroyed then
                return
            end
            setValue(items[i].value, false, true)
        end))
    end

    local el: any

    local function setValue(raw: any, silent: boolean, animated: boolean)
        if el._destroyed then
            return
        end
        local found: number? = nil
        if type(raw) == "number" then
            if items[math.floor(raw)] then
                found = math.floor(raw)
            else
                raw = tostring(raw)
            end
        end
        if not found then
            local text = tostring(raw)
            for i, item in ipairs(items) do
                if item.value == text then
                    found = i
                    break
                end
            end
        end
        if not found then
            return
        end
        local changed = found ~= activeIndex
        activeIndex = found
        if flag then
            Library:_setFlag(win, flag, items[activeIndex].value)
        end
        moveIndicator(animated and not silent)
        paintLabels()
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, items[activeIndex].value)
        end
    end

    el = {
        Container = card,
        Name = title,
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = titleLabel,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setValue(raw, false, true)
        end,
        _silentSet = function(raw: any)
            if el._destroyed then
                return
            end
            setValue(raw, true, false)
        end,
        Get = function(self)
            return items[activeIndex].value
        end,
    }

    win:_listen(function()
        paintLabels()
    end)

    initElement(el, win, tab, true, opts)
    if flag then
        Library:_setFlag(win, flag, items[activeIndex].value)
    end
    indicator.Position = indicatorPos(activeIndex)
    paintLabels()
    return el
end

--==================================================================================
-- ButtonRow
--==================================================================================

function Elements.ButtonRow(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local specs = type(opts.Buttons) == "table" and opts.Buttons
        or type(opts.Actions) == "table" and opts.Actions
        or {}
    local items = {}
    for i = 1, math.min(#specs, 4) do
        local raw = specs[i]
        if type(raw) == "string" then
            table.insert(items, { name = raw })
        elseif type(raw) == "table" then
            table.insert(items, {
                name = tostring(raw.Name or raw.Text or raw.Label or ("Button " .. i)),
                style = raw.Style or raw.Variant,
                icon = raw.Icon,
                disabled = raw.Disabled == true,
                callback = raw.Callback or raw.OnClick,
                value = raw.Value,
            })
        end
    end
    if #items == 0 then
        items[1] = { name = "Button" }
    end

    local row = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(2, 38),
        Size = UDim2.new(1, -4, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 7,
    }, row)
    win:_bind(descLabel, "TextColor3", "SubText")

    local n = #items
    local gap = 6
    local handles = {}
    local buttons = {}
    local el: any

    local function paintButton(b: any)
        if not b.btn.Parent then
            return
        end
        local t = Library._theme
        local blocked = b.spec.disabled or el.Disabled
        local style = b.style
        local fill, text, strokeColor, strokeTrans
        if style == "Primary" then
            fill = t.Accent
            text = t.OnAccent
            strokeColor = t.Accent
            strokeTrans = 1
            if b.pressed then
                fill = blendColors(t.Accent, Color3.new(0, 0, 0), 0.14)
            elseif b.hovered then
                fill = blendColors(t.Accent, t.OnAccent, 0.1)
            end
        elseif style == "Danger" then
            fill = t.Elevated
            text = t.Danger
            strokeColor = t.Danger
            strokeTrans = 0.72
            if b.hovered then
                fill = blendColors(t.Elevated, t.Danger, 0.12)
                strokeTrans = 0.45
            end
            if b.pressed then
                fill = blendColors(t.Elevated, t.Danger, 0.2)
            end
        else
            fill = b.hovered and blendColors(t.Elevated, t.Interactive, 0.5) or t.Elevated
            if b.pressed then
                fill = t.Interactive
            end
            text = t.Text
            strokeColor = t.Stroke
            strokeTrans = t.StrokeTransparency
        end
        b.btn.BackgroundColor3 = fill
        b.btn.BackgroundTransparency = blocked and 0.5 or 0
        b.stroke.Color = strokeColor
        b.stroke.Transparency = blocked and 0.85 or strokeTrans
        b.label.TextColor3 = blocked and t.SubText or text
        b.label.TextTransparency = blocked and 0.45 or 0
        if b.icon then
            local col = blocked and t.SubText or text
            if b.iconIsText then
                b.iconObj.TextColor3 = col
            else
                b.iconObj.ImageColor3 = col
            end
            b.iconObj.ImageTransparency = blocked and 0.45 or 0
            b.iconObj.TextTransparency = blocked and 0.45 or 0
        end
    end

    local function paintAll()
        for _, b in ipairs(buttons) do
            paintButton(b)
        end
    end

    for i, spec in ipairs(items) do
        local styleIn = type(spec.style) == "string" and spec.style:lower() or "default"
        local style = (styleIn == "primary" and "Primary") or (styleIn == "danger" and "Danger") or "Default"

        local btn = win:_new("TextButton", {
            Position = UDim2.new((i - 1) / n, (i - 1) * gap - ((i - 1) * gap * (n - 1)) / n, 0, 0),
            Size = UDim2.new(1 / n, -(gap * (n - 1)) / n, 0, 34),
            BackgroundColor3 = theme.Elevated,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 7,
        }, row)
        win:_corner(btn, R_CARD)
        local stroke = win:_stroke(btn, 1)

        local hasIcon = spec.icon ~= nil
        local label = win:_new("TextLabel", {
            Position = hasIcon and UDim2.new(0, 16, 0, 0) or UDim2.new(0, 0, 0, 0),
            Size = hasIcon and UDim2.new(1, -28, 1, 0) or UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = spec.name,
            Font = FONT_MED,
            TextSize = TEXT_SIZE.Body,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, btn)

        local iconObj, iconIsText = nil, false
        if hasIcon then
            iconObj, iconIsText = createIcon(win, btn, spec.icon, 13, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 10, 0.5, 0),
                ZIndex = 8,
            })
        end

        local b: any = {
            btn = btn,
            stroke = stroke,
            label = label,
            spec = spec,
            style = style,
            icon = hasIcon,
            iconObj = iconObj,
            iconIsText = iconIsText,
            hovered = false,
            pressed = false,
        }
        table.insert(buttons, b)

        win._maid:Add(btn.MouseEnter:Connect(function()
            if el.Disabled or spec.disabled then
                return
            end
            b.hovered = true
            paintButton(b)
        end))
        win._maid:Add(btn.MouseLeave:Connect(function()
            b.hovered = false
            b.pressed = false
            paintButton(b)
        end))
        win._maid:Add(btn.MouseButton1Down:Connect(function()
            if el.Disabled or spec.disabled then
                return
            end
            b.pressed = true
            paintButton(b)
        end))
        win._maid:Add(btn.MouseButton1Up:Connect(function()
            b.pressed = false
            paintButton(b)
        end))
        win._maid:Add(btn.MouseButton1Click:Connect(function()
            if el._destroyed or el.Disabled or spec.disabled then
                return
            end
            win:_notifyChanged()
            if type(spec.callback) == "function" then
                safeCall(spec.callback)
            end
            fireChange(el, opts, spec.value ~= nil and spec.value or spec.name, i)
        end))

        local handle: any = {}
        handle.Name = spec.name
        handle.SetDisabled = function(self, state: boolean)
            spec.disabled = state == true
            if spec.disabled then
                b.hovered = false
                b.pressed = false
            end
            paintButton(b)
        end
        handle.SetText = function(self, text: any)
            spec.name = tostring(text or "")
            label.Text = spec.name
        end
        handle.GetText = function(self)
            return spec.name
        end
        handle.Trigger = function(self)
            if el._destroyed or el.Disabled or spec.disabled then
                return
            end
            win:_notifyChanged()
            if type(spec.callback) == "function" then
                safeCall(spec.callback)
            end
            fireChange(el, opts, spec.value ~= nil and spec.value or spec.name, i)
        end
        handle.Button = btn
        table.insert(handles, handle)
    end

    el = {
        Container = row,
        Name = tostring(opts.Name or "Button Row"),
        Callback = opts.Callback,
        Buttons = handles,
        _descriptionEnabled = false,
        _layoutDescriptionCustom = function(hasDesc: boolean, value: string)
            row.Size = UDim2.new(1, 0, 0, hasDesc and 52 or 34)
            descLabel.Visible = hasDesc
            descLabel.Text = hasDesc and value or ""
        end,
        GetButton = function(self, key: any)
            if type(key) == "number" then
                return handles[key]
            end
            local text = tostring(key)
            for _, handle in ipairs(handles) do
                if handle.Name == text then
                    return handle
                end
            end
            return nil
        end,
        _onDisabledChanged = function(disabled: boolean)
            if disabled then
                for _, b in ipairs(buttons) do
                    b.hovered = false
                    b.pressed = false
                end
            end
            paintAll()
        end,
    }

    win:_listen(paintAll)
    initElement(el, win, tab, true, opts)
    paintAll()
    return el
end

--==================================================================================
-- Group (collapsible in-card container with its own Create* factories)
--==================================================================================

local attachGroupFactories: (any) -> ()

function Elements.Group(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Name or "Group")
    local collapsed = opts.Collapsed == true
    local expanded = not collapsed

    local headerBase = 34
    local descExtra = 0
    local headerH = headerBase

    local card = makeCard(win, tab, headerH)

    local chevObj, chevIsText = createIcon(win, card, "chevron-down", 12, {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 10, 0, headerBase / 2),
        ZIndex = 8,
    })

    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(28, 0),
        Size = UDim2.new(1, -42, 0, headerBase),
        BackgroundTransparency = 1,
        Text = title,
        Font = FONT_MED,
        TextSize = TEXT_SIZE.Body,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, card)
    win:_bind(titleLabel, "TextColor3", "Text")

    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(28, 23),
        Size = UDim2.new(1, -42, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 8,
    }, card)
    win:_bind(descLabel, "TextColor3", "SubText")

    local headerHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, headerH),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local bodyClip = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Visible = expanded,
        ZIndex = 7,
    }, card)

    local bodyContent = win:_new("Frame", {
        Name = "Content",
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, bodyClip)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 6),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, bodyContent)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 6),
        PaddingLeft = UDim.new(0, 6),
        PaddingRight = UDim.new(0, 6),
    }, bodyContent)

    local hint = win:_new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        Text = "No controls in this group yet",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        LayoutOrder = 0,
        ZIndex = 8,
    }, bodyContent)
    win:_bind(hint, "TextColor3", "SubText")

    local ctx: any = {
        _page = bodyContent,
        _elements = tab._elements,
        _decor = tab._decor,
        _isUserTab = tab._isUserTab,
        _win = win,
        _destroyed = false,
    }
    local el: any
    ctx._onElementAdded = function(_, child: any)
        hint.Visible = false
        if el ~= nil then
            table.insert(el._children, child)
        end
        if type(tab._onElementAdded) == "function" then
            tab:_onElementAdded(child)
        end
    end

    local contentH = 0
    local layoutToken = 0

    local function applyLayout(animated: boolean)
        if not el then
            return
        end
        layoutToken += 1
        local token = layoutToken
        local hH = headerBase + descExtra
        local tb = expanded and contentH or 0
        local total = hH + tb
        headerHit.Size = UDim2.new(1, 0, 0, hH)
        bodyClip.Position = UDim2.fromOffset(0, hH)
        -- Tracked per-target so a second toggle or relayout replaces the
        -- in-flight collapse tween instead of stacking on Size (Stage 5C, R7).
        Library:_cancelTween(card, "collapseSize")
        Library:_cancelTween(bodyClip, "collapseSize")
        if animated and card.Parent ~= nil then
            bodyClip.Visible = true
            local info = TweenInfo.new(MOTION.Collapse, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(card, "collapseSize", info, { Size = UDim2.new(1, 0, 0, total) })
            Library:_tween(bodyClip, "collapseSize", info, { Size = UDim2.new(1, 0, 0, tb) })
            task.delay(MOTION.Collapse + 0.03, function()
                if token ~= layoutToken or el == nil or el._destroyed then
                    return
                end
                card.Size = UDim2.new(1, 0, 0, total)
                bodyClip.Size = UDim2.new(1, 0, 0, tb)
                bodyClip.Visible = expanded
            end)
        else
            card.Size = UDim2.new(1, 0, 0, total)
            bodyClip.Size = UDim2.new(1, 0, 0, tb)
            bodyClip.Visible = expanded
        end
    end

    local hovered = false
    local function paintHover()
        local t = Library._theme
        card.BackgroundColor3 = hovered and blendColors(t.Elevated, t.Interactive, 0.5) or t.Elevated
    end

    local function paintChevron()
        local t = Library._theme
        if chevIsText then
            chevObj.Text = expanded and "−" or "+"
        else
            local asset = Library:_asset(expanded and "chevron-down" or "chevron-right")
            if asset then
                chevObj.Image = asset
            end
        end
        local col = hovered and t.Text or t.SubText
        if chevIsText then
            chevObj.TextColor3 = col
        else
            chevObj.ImageColor3 = col
        end
    end

    local function setCollapsed(nextCollapsed: boolean, animated: boolean, notify: boolean)
        if el == nil or el._destroyed then
            return
        end
        nextCollapsed = nextCollapsed == true
        if collapsed == nextCollapsed then
            return
        end
        collapsed = nextCollapsed
        expanded = not collapsed
        paintChevron()
        applyLayout(animated)
        if notify and type(opts.OnCollapsedChanged) == "function" then
            safeCall(opts.OnCollapsedChanged, collapsed)
        end
        if notify and type(opts.Callback) == "function" then
            safeCall(opts.Callback, collapsed)
        end
    end

    el = {
        Container = card,
        Name = title,
        Callback = opts.Callback,
        _titleLabel = titleLabel,
        _ctx = ctx,
        _children = {},
        _descriptionEnabled = false,
        _layoutDescriptionCustom = function(hasDesc: boolean, value: string)
            descExtra = hasDesc and 14 or 0
            descLabel.Visible = hasDesc
            descLabel.Text = hasDesc and value or ""
            if hasDesc then
                titleLabel.Position = UDim2.fromOffset(28, 4)
                titleLabel.Size = UDim2.new(1, -42, 0, 20)
                chevObj.Position = UDim2.new(0, 10, 0, 14)
            else
                titleLabel.Position = UDim2.fromOffset(28, 0)
                titleLabel.Size = UDim2.new(1, -42, 0, headerBase)
                chevObj.Position = UDim2.new(0, 10, 0, headerBase / 2)
            end
            applyLayout(false)
        end,
        SetCollapsed = function(self, state: any)
            if self._destroyed then
                return
            end
            setCollapsed(state == true, true, false)
        end,
        Collapse = function(self)
            if self._destroyed then
                return
            end
            setCollapsed(true, true, false)
        end,
        Expand = function(self)
            if self._destroyed then
                return
            end
            setCollapsed(false, true, false)
        end,
        Toggle = function(self)
            if self._destroyed then
                return
            end
            setCollapsed(not collapsed, true, false)
        end,
        IsCollapsed = function(self)
            return collapsed
        end,
        Set = function(self, state: any)
            if self._destroyed then
                return
            end
            setCollapsed(state == true, true, false)
        end,
        Get = function(self)
            return collapsed
        end,
    }

    win:_listen(function()
        paintHover()
        paintChevron()
    end)

    win._maid:Add(headerHit.MouseEnter:Connect(function()
        hovered = true
        paintHover()
        paintChevron()
    end))
    win._maid:Add(headerHit.MouseLeave:Connect(function()
        hovered = false
        paintHover()
        paintChevron()
    end))
    win._maid:Add(headerHit.MouseButton1Click:Connect(function()
        if el._destroyed or el.Disabled then
            return
        end
        setCollapsed(not collapsed, true, true)
    end))
    win._maid:Add(bodyContent:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if el == nil or el._destroyed then
            return
        end
        local h = bodyContent.AbsoluteSize.Y
        if math.abs(h - contentH) > 0.25 then
            contentH = h
            applyLayout(false)
        end
    end))

    initElement(el, win, tab, true, opts)

    local baseDestroy = el.Destroy
    el.Destroy = function(self)
        if self._destroyed then
            return
        end
        layoutToken += 1
        if animTween then
            pcall(function()
                animTween:Cancel()
            end)
            animTween = nil
        end
        local children = self._children
        self._children = {}
        for i = #children, 1, -1 do
            local child = children[i]
            if child and type(child.Destroy) == "function" then
                child:Destroy()
            end
        end
        self._ctx._destroyed = true
        baseDestroy(self)
    end

    attachGroupFactories(el)
    paintChevron()
    applyLayout(false)
    task.defer(function()
        if el._destroyed then
            return
        end
        local h = bodyContent.AbsoluteSize.Y
        if h > 0.25 then
            contentH = h
            applyLayout(false)
        end
    end)
    return el
end

-- Group Create<Kind> factories: every element kind except Group itself, so
-- nesting a group inside a group cannot recurse without a bound.
function attachGroupFactories(el: any)
    if type(el) ~= "table" or type(el._ctx) ~= "table" then
        return
    end
    local kinds = type(Library._elementKinds) == "table" and Library._elementKinds or {}
    for _, kind in ipairs(kinds) do
        if kind ~= "Group" then
            el["Create" .. kind] = function(self: any, ...: any)
                if self._destroyed then
                    return nil
                end
                local builder = Elements[kind]
                if type(builder) ~= "function" then
                    return nil
                end
                return builder(self._win, self._ctx, ...)
            end
        end
    end
end

--==================================================================================
-- Image
--==================================================================================

function Elements.Image(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local caption = opts.Caption ~= nil and tostring(opts.Caption) or ""
    local title = opts.Name ~= nil and tostring(opts.Name) or ""
    local height = math.clamp(tonumber(opts.Height) or 150, 56, 360)
    local aspect = (opts.Aspect == "Crop" or opts.Aspect == "crop") and "Crop" or "Fit"

    local function normalizeAsset(raw: any): string?
        if typeof(raw) == "number" then
            return "rbxassetid://" .. tostring(math.floor(raw))
        end
        if type(raw) ~= "string" then
            return nil
        end
        local trimmed = raw:match("^%s*(.-)%s*$") or ""
        if trimmed == "" then
            return nil
        end
        if trimmed:match("^%d+$") then
            return "rbxassetid://" .. trimmed
        end
        return trimmed
    end

    local currentImage = normalizeAsset(opts.Image ~= nil and opts.Image or opts.AssetId ~= nil and opts.AssetId or opts.Asset)
    local currentCaption = caption

    local card = makeCard(win, tab, height)
    card.ClipsDescendants = true

    local imageFrame = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 7,
    }, card)
    win:_bind(imageFrame, "BackgroundColor3", "Input")

    local phIcon = createIcon(win, imageFrame, "image", 22, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, -10),
        Size = UDim2.fromOffset(22, 22),
        ZIndex = 8,
    })
    local phText = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0.5, 6),
        Size = UDim2.fromOffset(160, 16),
        BackgroundTransparency = 1,
        Text = "No image",
        Font = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, imageFrame)
    win:_bind(phText, "TextColor3", "SubText")

    local imageLabel = win:_new("ImageLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = "",
        ScaleType = aspect == "Crop" and Enum.ScaleType.Crop or Enum.ScaleType.Fit,
        ZIndex = 9,
    }, imageFrame)

    local captionLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SPACE_3, height + 4),
        Size = UDim2.new(1, -24, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 8,
    }, card)
    win:_bind(captionLabel, "TextColor3", "SubText")

    local el: any
    local descText = ""

    local function relayout(hasDesc: boolean, value: string)
        descText = value or ""
        local capH = currentCaption ~= "" and 24 or 0
        local descH = hasDesc and 18 or 0
        card.Size = UDim2.new(1, 0, 0, height + capH + descH)
        captionLabel.Visible = currentCaption ~= ""
        captionLabel.Position = UDim2.fromOffset(SPACE_3, height + 4)
        local descLabel = el and el._descLabel
        if descLabel then
            descLabel.Visible = hasDesc
            descLabel.Text = hasDesc and descText or ""
            descLabel.Position = UDim2.fromOffset(SPACE_3, height + capH + 2)
            descLabel.Size = UDim2.new(1, -24, 0, 16)
        end
    end

    local function paintImage()
        if currentImage then
            imageLabel.Image = currentImage
            imageLabel.Visible = true
        else
            imageLabel.Image = ""
            imageLabel.Visible = false
        end
        captionLabel.Text = currentCaption
        relayout(descText ~= "", descText)
    end

    local function setImage(raw: any, silent: boolean)
        if el._destroyed then
            return
        end
        local nextImage = normalizeAsset(raw)
        local changed = nextImage ~= currentImage
        currentImage = nextImage
        paintImage()
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, currentImage or "")
        end
    end

    el = {
        Container = card,
        Name = title ~= "" and title or (currentCaption ~= "" and currentCaption or "Image"),
        Callback = opts.Callback,
        _titleLabel = nil,
        _layoutDescriptionCustom = function(hasDesc: boolean, value: string)
            relayout(hasDesc, value or "")
        end,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setImage(raw, false)
        end,
        SetImage = function(self, raw: any)
            if self._destroyed then
                return
            end
            setImage(raw, false)
        end,
        SetCaption = function(self, text: any)
            if self._destroyed then
                return
            end
            currentCaption = text ~= nil and tostring(text) or ""
            captionLabel.Text = currentCaption
            relayout(descText ~= "", descText)
        end,
        Get = function(self)
            return currentImage or ""
        end,
    }

    initElement(el, win, tab, true, opts)
    paintImage()
    return el
end

--==================================================================================
-- Code viewer / editor
--==================================================================================

local function measureCodeLineHeight(): number
    local ok1, one = pcall(function()
        return TextService:GetTextSize("Ag", 12, FONT_CODE, Vector2.new(10000, 10000)).Y
    end)
    local ok2, two = pcall(function()
        return TextService:GetTextSize("Ag\nAg", 12, FONT_CODE, Vector2.new(10000, 10000)).Y
    end)
    if ok1 and ok2 and type(one) == "number" and type(two) == "number" and two > one then
        return two - one
    end
    return 15
end

local CODE_LINE_HEIGHT = measureCodeLineHeight()

function Elements.Code(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = opts.Name ~= nil and tostring(opts.Name) or ""
    local language = opts.Language ~= nil and tostring(opts.Language) or ""
    local editable = opts.Editable == true
    local showNumbers = opts.LineNumbers ~= false
    local showCopy = opts.CopyButton ~= false
    local bodyH = math.clamp(tonumber(opts.Height) or 150, 80, 360)
    local maxLines = math.floor(math.clamp(tonumber(opts.MaxLines) or 400, 10, 2000))
    local flag = opts.Flag
    local headerH = (title ~= "" or language ~= "" or showCopy) and 32 or 0
    local pad = 6
    local lineH = CODE_LINE_HEIGHT

    local rawCode = opts.Code
    if rawCode == nil then
        rawCode = opts.Text
    end
    if rawCode == nil then
        rawCode = opts.Lines
    end
    if type(rawCode) == "table" then
        rawCode = table.concat(rawCode, "\n")
    end
    local current = rawCode ~= nil and tostring(rawCode) or ""

    local card = makeCard(win, tab, headerH + bodyH + pad * 2)

    local titleLabel = nil
    local statusLabel = nil
    local copyBtn = nil
    local copyIcon = nil
    local copyIconIsText = false
    local statusIsCopy = false

    local function paintStatus()
        if not statusLabel then
            return
        end
        local t = Library._theme
        if statusIsCopy then
            statusLabel.Text = "COPIED"
            statusLabel.TextColor3 = t.Accent
        else
            statusLabel.Text = string.upper(language)
            statusLabel.TextColor3 = t.SubText
        end
    end

    if headerH > 0 then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(SPACE_3, 0),
            Size = UDim2.new(1, -100, 0, headerH),
            BackgroundTransparency = 1,
            Text = title,
            Font = FONT_MED,
            TextSize = TEXT_SIZE.Body,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, card)
        win:_bind(titleLabel, "TextColor3", "Text")

        statusLabel = win:_new("TextLabel", {
            Position = UDim2.new(1, -98, 0, 0),
            Size = UDim2.fromOffset(84, headerH),
            BackgroundTransparency = 1,
            Text = string.upper(language),
            Font = FONT_CODE,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, card)

        local hairline = win:_new("Frame", {
            Position = UDim2.new(0, 10, 0, headerH - 1),
            Size = UDim2.new(1, -20, 0, 1),
            BackgroundColor3 = theme.Stroke,
            BackgroundTransparency = 0.9,
            BorderSizePixel = 0,
            ZIndex = 8,
        }, card)
        win:_bind(hairline, "BackgroundColor3", "Stroke")

        if showCopy then
            copyBtn = win:_new("TextButton", {
                Position = UDim2.new(1, -30, 0, 4),
                Size = UDim2.fromOffset(24, 24),
                BackgroundColor3 = theme.Elevated,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 9,
            }, card)
            copyIcon, copyIconIsText = createIcon(win, copyBtn, "copy", 13, {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromScale(0.5, 0.5),
                ZIndex = 9,
            })
        end
    end

    local codeBg = win:_new("Frame", {
        Position = UDim2.fromOffset(8, headerH > 0 and headerH + 6 or 6),
        Size = UDim2.new(1, -16, 0, bodyH),
        BackgroundColor3 = theme.Input,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, card)
    win:_corner(codeBg, R_CHIP)
    win:_bind(codeBg, "BackgroundColor3", "Input")

    local scroll = win:_new("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.fromOffset(0, 0),
        ScrollingDirection = Enum.ScrollingDirection.XY,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.Interactive,
        ClipsDescendants = true,
        ZIndex = 7,
    }, codeBg)
    win:_bind(scroll, "ScrollBarImageColor3", "Interactive")

    local gutter = win:_new("TextLabel", {
        Position = UDim2.fromOffset(6, 6),
        Size = UDim2.fromOffset(26, 0),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextTransparency = 0.45,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 8,
        Visible = showNumbers,
    }, scroll)
    win:_bind(gutter, "TextColor3", "SubText")

    local textObj: any
    if editable then
        textObj = win:_new("TextBox", {
            Position = UDim2.fromOffset(10, 6),
            Size = UDim2.new(0, 200, 0, 0),
            BackgroundTransparency = 1,
            Text = "",
            Font = FONT_CODE,
            TextSize = 12,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextWrapped = false,
            MultiLine = true,
            ClearTextOnFocus = false,
            TextEditable = true,
            ZIndex = 8,
        }, scroll)
    else
        textObj = win:_new("TextLabel", {
            Position = UDim2.fromOffset(10, 6),
            Size = UDim2.new(0, 200, 0, 0),
            BackgroundTransparency = 1,
            Text = "",
            Font = FONT_CODE,
            TextSize = 12,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextWrapped = false,
            ZIndex = 8,
        }, scroll)
    end
    win:_bind(textObj, "TextColor3", "Text")

    local changing = false
    local refreshToken = 0
    local copyToken = 0

    local function splitLines(raw: string, cap: number): ({ string }, number)
        local out = {}
        local total = 0
        for line in (raw .. "\n"):gmatch("(.-)\n") do
            total += 1
            if total <= cap then
                out[total] = #line > 400 and (line:sub(1, 400) .. " …") or line
            end
        end
        if total == 0 then
            out[1] = ""
            total = 1
        end
        return out, total
    end

    local function refresh()
        if el and el._destroyed then
            return
        end
        local display: string
        local lineTotal: number
        if editable then
            display = current
            local _, nl = current:gsub("\n", "\n")
            lineTotal = math.min(nl + 1, 2000)
        else
            local lines, total = splitLines(current, maxLines)
            local hidden = total - #lines
            if hidden > 0 then
                lines[#lines + 1] = `-- … {hidden} more lines not shown`
            end
            display = table.concat(lines, "\n")
            lineTotal = #lines
        end
        if editable then
            if textObj.Text ~= display then
                changing = true
                textObj.Text = display
                changing = false
            end
        else
            textObj.Text = display
        end
        local digits = math.max(1, #tostring(lineTotal))
        local gutterW = showNumbers and (14 + digits * 7) or 0
        if showNumbers then
            local nums = {}
            for i = 1, lineTotal do
                nums[i] = tostring(i)
            end
            gutter.Text = table.concat(nums, "\n")
            gutter.Position = UDim2.fromOffset(6, 6)
            gutter.Size = UDim2.fromOffset(gutterW, lineTotal * lineH + 4)
            gutter.Visible = true
        else
            gutter.Visible = false
        end
        local textX = showNumbers and (6 + gutterW + 8) or 10
        local canvasY = math.max(bodyH - 2, lineTotal * lineH + 12)
        local textW = 240
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(display, 12, FONT_CODE, Vector2.new(100000, 100000))
        end)
        if ok and typeof(bounds) == "Vector2" then
            textW = bounds.X
        end
        textW = math.clamp(textW, 160, 6000)
        textObj.Position = UDim2.fromOffset(textX, 6)
        textObj.Size = UDim2.fromOffset(textW + 24, lineTotal * lineH + 12)
        scroll.CanvasSize = UDim2.fromOffset(math.max(codeBg.AbsoluteSize.X - 2, textX + textW + 24), canvasY)
    end

    local function setCode(raw: any, silent: boolean)
        if el._destroyed then
            return
        end
        local nextText
        if raw == nil then
            nextText = ""
        elseif type(raw) == "table" then
            nextText = table.concat(raw, "\n")
        else
            nextText = tostring(raw)
        end
        local changed = nextText ~= current
        current = nextText
        if flag then
            Library:_setFlag(win, flag, current)
        end
        refresh()
        if not silent and changed then
            win:_notifyChanged()
            fireChange(el, opts, current)
        end
    end

    el = {
        Container = card,
        Name = title ~= "" and title or (language ~= "" and ("Code " .. language) or "Code"),
        Flag = flag,
        Callback = opts.Callback,
        _titleLabel = titleLabel,
        Set = function(self, raw: any)
            if self._destroyed then
                return
            end
            setCode(raw, false)
        end,
        SetCode = function(self, raw: any)
            if self._destroyed then
                return
            end
            setCode(raw, false)
        end,
        _silentSet = function(raw: any)
            if el._destroyed then
                return
            end
            setCode(raw, true)
        end,
        Get = function(self)
            return current
        end,
        _onDisabledChanged = function(disabled: boolean)
            if editable then
                textObj.TextEditable = not disabled
                if disabled then
                    pcall(function()
                        textObj:ReleaseFocus()
                    end)
                end
            end
        end,
    }

    win:_listen(function()
        paintStatus()
    end)

    if editable then
        win._maid:Add(textObj:GetPropertyChangedSignal("Text"):Connect(function()
            if changing or el._destroyed then
                return
            end
            local nextText = textObj.Text
            if nextText == current then
                return
            end
            current = nextText
            if flag then
                Library:_setFlag(win, flag, current)
            end
            win:_notifyChanged()
            -- Debounced layout refresh: a long paste repaints once, not per character.
            refreshToken += 1
            local token = refreshToken
            task.delay(0.06, function()
                if token == refreshToken and not el._destroyed then
                    refresh()
                end
            end)
            fireChange(el, opts, current)
        end))
    end

    if copyBtn and copyIcon then
        win._maid:Add(copyBtn.MouseButton1Click:Connect(function()
            if el._destroyed then
                return
            end
            if copyToClipboard(current) then
                statusIsCopy = true
                paintStatus()
                if copyIconIsText then
                    copyIcon.TextColor3 = Library._theme.Accent
                else
                    copyIcon.ImageColor3 = Library._theme.Accent
                end
                copyToken += 1
                local token = copyToken
                task.delay(1.1, function()
                    if token ~= copyToken or el._destroyed then
                        return
                    end
                    statusIsCopy = false
                    paintStatus()
                    local col = statusLabel and statusLabel.TextColor3 or Library._theme.SubText
                    if copyIconIsText then
                        copyIcon.TextColor3 = Library._theme.SubText
                    else
                        copyIcon.ImageColor3 = Library._theme.SubText
                    end
                    _ = col
                end)
            end
        end))
    end

    initElement(el, win, tab, true, opts)
    if editable then
        textObj.TextEditable = not el.Disabled
    end
    if flag then
        Library:_setFlag(win, flag, current)
    end
    paintStatus()
    refresh()
    return el
end

--==================================================================================
-- Stage 4B: shared overlay & system layer
--   Tooltips, Context Menus, Dialogs/Confirm, Loading Overlay, Command Palette,
--   Keybind Overlay, Watermark. Everything lives on one GUI-level overlay root
--   above the windows and is bound to the live theme.
--==================================================================================

local OVERLAY = {
    RootZ = 450,
    Layers = {
        watermark = 1,
        keybinds = 2,
        menu = 3,
        modal = 4,
        palette = 5,
        tooltip = 6,
    },
    Width = 212,
    RowHeight = 30,
    SeparatorHeight = 9,
    DialogWidth = 400,
    PaletteWidth = 520,
    PaletteRow = 32,
    PaletteVisibleRows = 6,
}

-- Bind a theme property whose binding dies with a scoped Maid instead of the window.
function Library:_bindTo(win: any, maid: any, obj: Instance, prop: string, key: string)
    local target = self:_bindTheme(obj, prop, key)
    if maid then
        maid:AddCleanup(function()
            target.alive = false
        end)
    end
    return target
end

-- Radius registration that drops out of the live-radius table when the overlay closes.
function Window:_cornerIn(maid: any, parent: Instance, radius: number?)
    local corner = self:_corner(parent, radius)
    if maid then
        maid:AddCleanup(function()
            self._corners[corner] = nil
        end)
    end
    return corner
end

--==================================================================================
-- Shared overlay root + layers
--==================================================================================

function Library:_ensureOverlay(): any
    local gui = self:_ensureGui()
    if self._overlayLayers and self._overlayLayers.root and self._overlayLayers.root.Parent == gui then
        return self._overlayLayers
    end
    local root = self:_new("Frame", {
        Name = "OverlayRoot",
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = false,
        ZIndex = OVERLAY.RootZ,
    }, gui)
    local layers: any = { root = root }
    for name, z in pairs(OVERLAY.Layers) do
        layers[name] = self:_new("Frame", {
            Name = "Overlay_" .. name,
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Active = false,
            ZIndex = z,
        }, root)
    end
    self._overlayLayers = layers
    if type(UserInputService) == "table" and UserInputService.InputChanged then
        if self._guiMaid then
            self._guiMaid:Add(UserInputService.InputChanged:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                    self._pointer = Vector2.new(input.Position.X, input.Position.Y)
                end
            end))
        end
    end
    return layers
end

--==================================================================================
-- Tooltips
--==================================================================================

function Library:_ensureTooltipFrame(): Instance
    local layers = self:_ensureOverlay()
    if self._tooltipFrame and self._tooltipFrame.Parent then
        return self._tooltipFrame
    end
    local frame = self:_new("Frame", {
        Name = "Tooltip",
        Size = UDim2.fromOffset(120, 26),
        BackgroundColor3 = self._theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
        ZIndex = 2,
    }, layers.tooltip)
    self:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, frame)
    local stroke = self:_new("UIStroke", {
        Thickness = 1,
        Color = self._theme.Stroke,
        Transparency = self._theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)
    local label = self:_new("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(1, -20, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = self._theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = false,
        ZIndex = 3,
    }, frame)
    self._tooltipFrame = frame
    self._tooltipLabel = label
    self:_listenTheme(self._guiMaid, function(t)
        frame.BackgroundColor3 = t.Elevated
        stroke.Color = t.Stroke
        stroke.Transparency = t.StrokeTransparency
        label.TextColor3 = t.Text
    end)
    return frame
end

function Library:_hideTooltip()
    self._tooltipToken = (tonumber(self._tooltipToken) or 0) + 1
    if self._tooltipFrame then
        self._tooltipFrame.Visible = false
    end
end

function Library:_showTooltipNow(text: string, position: Vector2?)
    local frame = self:_ensureTooltipFrame()
    local label = self._tooltipLabel
    text = tostring(text or "")
    if text == "" then
        frame.Visible = false
        return
    end
    local ok, bounds = pcall(function()
        return TextService:GetTextSize(text, 11, FONT, Vector2.new(10000, 100))
    end)
    local width = 120
    if ok and bounds and typeof(bounds) == "Vector2" then
        width = math.clamp(math.ceil(bounds.X) + 22, 48, 300)
    end
    label.Text = text
    label.TextWrapped = width >= 300
    frame.Size = UDim2.fromOffset(width, label.TextWrapped and math.clamp(bounds and bounds.Y or 28, 26, 120) + 12 or 26)
    if label.TextWrapped then
        label.Size = UDim2.new(1, -20, 1, -12)
        label.Position = UDim2.fromOffset(10, 6)
        label.TextYAlignment = Enum.TextYAlignment.Top
    else
        label.Size = UDim2.new(1, -20, 1, 0)
        label.Position = UDim2.fromOffset(10, 0)
        label.TextYAlignment = Enum.TextYAlignment.Center
    end
    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local p = position or self._pointer
    if not p then
        local okPos, mouse = pcall(function()
            return UserInputService:GetMouseLocation()
        end)
        p = (okPos and mouse) or Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    local x = p.X + 14
    local y = p.Y + 20
    if x + frame.Size.X.Offset > vp.X - 8 then
        x = p.X - frame.Size.X.Offset - 10
    end
    if y + frame.Size.Y.Offset > vp.Y - 8 then
        y = p.Y - frame.Size.Y.Offset - 10
    end
    x = math.clamp(x, 8, math.max(8, vp.X - frame.Size.X.Offset - 8))
    y = math.clamp(y, 8, math.max(8, vp.Y - frame.Size.Y.Offset - 8))
    frame.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
    frame.Visible = true
end

function Library:_showTooltip(text: string, position: Vector2?, delay: number?)
    text = tostring(text or "")
    if text == "" then
        self:_hideTooltip()
        return
    end
    local token = (tonumber(self._tooltipToken) or 0) + 1
    self._tooltipToken = token
    local waitFor = tonumber(delay) or 0.28
    if waitFor <= 0 then
        self:_showTooltipNow(text, position)
        return
    end
    task.delay(waitFor, function()
        if self._tooltipToken == token and not self._destroyed then
            self:_showTooltipNow(text, position)
        end
    end)
end

-- Hover target helper used by Window:SetTooltip and initElement descriptions.
function Window:_attachTooltip(target: Instance, textOrFn: any)
    if not target or typeof(target) ~= "Instance" then
        return nil
    end
    local win = self
    local handle: any = { _active = true }
    local function resolve(): string
        if not handle._active then
            return ""
        end
        local value = textOrFn
        if type(value) == "function" then
            local ok, result = pcall(value)
            value = ok and result or ""
        end
        return value ~= nil and tostring(value) or ""
    end
    local function show()
        local text = resolve()
        if text ~= "" then
            local pos = Library._pointer
            if Library._activeWindow ~= win and #Library._windows == 1 then
                Library._activeWindow = win
            end
            Library:_showTooltip(text, pos)
        end
    end
    win._maid:Add(target.MouseEnter:Connect(show))
    win._maid:Add(target.MouseLeave:Connect(function()
        Library:_hideTooltip()
    end))
    win._maid:Add(target.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            Library:_hideTooltip()
        end
    end))
    handle.Remove = function()
        handle._active = false
        Library:_hideTooltip()
    end
    return handle
end

function Window:SetTooltip(target: Instance, textOrFn: any)
    if self.Destroyed then
        return nil
    end
    return self:_attachTooltip(target, textOrFn)
end

--==================================================================================
-- Context menus
--==================================================================================

function Window:CloseContextMenu()
    local menu = self._contextMenu
    if not menu then
        return
    end
    self._contextMenu = nil
    menu._closed = true
    pcall(function()
        menu._maid:Destroy()
    end)
end

function Window:ShowContextMenu(items: any, position: any?)
    if self.Destroyed then
        return nil
    end
    self:CloseContextMenu()
    Library:_hideTooltip()
    if type(items) ~= "table" or #items == 0 then
        return nil
    end
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end

    local entries = {}
    for _, item in ipairs(items) do
        if item == "-" or (type(item) == "table" and (item.Separator == true or item.Name == "-")) then
            entries[#entries + 1] = { separator = true }
        elseif type(item) == "table" then
            local name = item.Name or item.Text or item.Label
            if name ~= nil then
                entries[#entries + 1] = {
                    name = tostring(name),
                    icon = item.Icon,
                    hint = item.Hint,
                    danger = item.Danger == true,
                    disabled = item.Disabled == true,
                    callback = item.Callback,
                }
            end
        end
    end
    if #entries == 0 then
        maid:Destroy()
        return nil
    end
    local height = 8
    for _, entry in ipairs(entries) do
        height += entry.separator and OVERLAY.SeparatorHeight or OVERLAY.RowHeight
    end
    height += 4

    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local pos = position
    if type(pos) ~= "table" or pos.X == nil or pos.Y == nil then
        local okPos, mouse = pcall(function()
            return UserInputService:GetMouseLocation()
        end)
        pos = (okPos and mouse) or Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    local x = math.clamp(pos.X + 2, 8, math.max(8, vp.X - OVERLAY.Width - 8))
    local y = math.clamp(pos.Y + 2, 8, math.max(8, vp.Y - height - 8))

    local shadow = win:_new("Frame", {
        Position = UDim2.fromOffset(x, y + 4),
        Size = UDim2.fromOffset(OVERLAY.Width, height),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.55,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, layers.menu)
    win:_cornerIn(maid, shadow, R_CARD)
    bind(shadow, "BackgroundColor3", "Shadow")
    maid:Add(shadow)

    local panel = win:_new("Frame", {
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(OVERLAY.Width, height),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ClipsDescendants = false,
        Active = true,
        ZIndex = 2,
    }, layers.menu)
    win:_cornerIn(maid, panel, R_CARD)
    bind(panel, "BackgroundColor3", "Elevated")
    local panelStroke = win:_stroke(panel, 1)
    maid:Add(panel)
    maid:AddCleanup(function()
        win._contextMenu = nil
    end)

    local menu: any = {
        Frame = panel,
        _maid = maid,
        _closed = false,
    }
    local function close()
        if win._contextMenu == menu then
            win:CloseContextMenu()
        end
    end
    menu.Close = close
    win._contextMenu = menu

    local cursor = 6
    for order, entry in ipairs(entries) do
        if entry.separator then
            win:_new("Frame", {
                Position = UDim2.fromOffset(10, cursor + 4),
                Size = UDim2.new(1, -20, 0, 1),
                BackgroundColor3 = theme.Stroke,
                BackgroundTransparency = theme.StrokeTransparency + 0.02,
                BorderSizePixel = 0,
                ZIndex = 3,
            }, panel)
            cursor += OVERLAY.SeparatorHeight
        else
            local row = win:_new("TextButton", {
                Position = UDim2.fromOffset(5, cursor),
                Size = UDim2.new(1, -10, 0, OVERLAY.RowHeight),
                BackgroundColor3 = theme.Interactive,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 4,
            }, panel)
            win:_cornerIn(maid, row, R_CHIP)
            bind(row, "BackgroundColor3", "Interactive")
            local padLeft = 8
            if entry.icon ~= nil and entry.icon ~= false then
                local obj, isText = createIcon(win, row, entry.icon, 14, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(0, 10, 0.5, 0),
                    ZIndex = 5,
                })
                local tint = entry.disabled and "SubText" or (entry.danger and "Danger" or "SubText")
                bind(obj, isText and "TextColor3" or "ImageColor3", tint)
                padLeft = 31
            end
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(padLeft, 0),
                Size = UDim2.new(1, -(padLeft + (entry.hint and 58 or 10)), 1, 0),
                BackgroundTransparency = 1,
                Text = entry.name,
                Font = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
            }, row)
            local tintKey = entry.disabled and "SubText" or (entry.danger and "Danger" or "Text")
            bind(label, "TextColor3", tintKey)
            if entry.hint then
                local hint = win:_new("TextLabel", {
                    Position = UDim2.new(1, -52, 0, 0),
                    Size = UDim2.fromOffset(44, OVERLAY.RowHeight),
                    BackgroundTransparency = 1,
                    Text = tostring(entry.hint),
                    Font = FONT_CODE,
                    TextSize = 10,
                    TextColor3 = theme.SubText,
                    TextXAlignment = Enum.TextXAlignment.Right,
                    TextYAlignment = Enum.TextYAlignment.Center,
                    ZIndex = 5,
                }, row)
                bind(hint, "TextColor3", "SubText")
            end
            if entry.disabled then
                row.Active = false
            else
                maid:Add(row.MouseEnter:Connect(function()
                    row.BackgroundTransparency = 0
                end))
                maid:Add(row.MouseLeave:Connect(function()
                    row.BackgroundTransparency = 1
                end))
                maid:Add(row.MouseButton1Click:Connect(function()
                    close()
                    safeCall(entry.callback)
                end))
            end
            cursor += OVERLAY.RowHeight
        end
    end

    maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if menu._closed then
            return
        end
        local ut = input.UserInputType
        if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.MouseButton2 or ut == Enum.UserInputType.Touch then
            local px, py = input.Position.X, input.Position.Y
            local inside = px >= x and px <= x + OVERLAY.Width and py >= y and py <= y + height
            if not inside then
                close()
            end
        elseif ut == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode.Escape then
            close()
        end
    end))

    return menu
end

function Window:_showCardContextMenu(card: any, position: any?)
    if not card or card._destroyed then
        return nil
    end
    local items: any = {
        {
            Name = card._favorite and "Remove from Favorites" or "Add to Favorites",
            Icon = "star",
            Callback = function()
                card:SetFavorite(not card._favorite)
            end,
        },
        {
            Name = card._collapsed and "Expand Card" or "Collapse Card",
            Icon = card._collapsed and "chevron-down" or "chevron-right",
            Disabled = not card._collapsible,
            Callback = function()
                card:ToggleCollapsed()
            end,
        },
        {
            Name = card._floating and "Dock Panel" or "Pop Out Panel",
            Icon = "package",
            Disabled = not card._isUserTab,
            Callback = function()
                if card._floating then
                    card:Dock()
                else
                    card:PopOut()
                end
            end,
        },
        "-",
        {
            Name = "Copy Card ID",
            Icon = "copy",
            Callback = function()
                copyToClipboard(card.ID)
                Library:Notify({ Title = "Copied", Content = card.ID, Duration = 2, Type = "success" })
            end,
        },
    }
    return self:ShowContextMenu(items, position)
end

--==================================================================================
-- Modal dialogs + confirmation dialogs
--==================================================================================

function Window:Dialog(options: any)
    if self.Destroyed then
        return nil
    end
    if type(options) == "string" then
        options = { Content = options }
    end
    options = options or {}
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end

    self._modalZ = (tonumber(self._modalZ) or 20) + 4
    local zBase = self._modalZ
    local width = math.clamp(tonumber(options.Width) or OVERLAY.DialogWidth, 300, 640)
    local innerWidth = width - 36

    local titleText = tostring(options.Title or "Confirm")
    local contentText = tostring(options.Content or options.Body or options.Description or "")
    local hasContent = contentText ~= ""
    local contentHeight = 0
    if hasContent then
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(contentText, 12, FONT, Vector2.new(innerWidth, 1200))
        end)
        contentHeight = math.clamp((ok and bounds and bounds.Y) or 30, 16, 260)
    end

    local inputCfg = options.Input
    local hasInput = inputCfg == true or type(inputCfg) == "table"
    if inputCfg == true then
        inputCfg = {}
    end

    local buttons = {}
    if type(options.Buttons) == "table" and #options.Buttons > 0 then
        for _, b in ipairs(options.Buttons) do
            if type(b) == "string" then
                b = { Name = b }
            end
            if type(b) == "table" and (b.Name or b.Text or b.Label) then
                buttons[#buttons + 1] = {
                    name = tostring(b.Name or b.Text or b.Label),
                    style = b.Style or "default",
                    value = b.Value,
                    danger = b.Danger == true,
                    disabled = b.Disabled == true,
                    isConfirm = b.Confirm == true,
                    isCancel = b.Cancel == true,
                    callback = b.Callback,
                }
            end
        end
    end
    if #buttons == 0 then
        buttons[1] = { name = "OK", style = "primary", isConfirm = true }
    end

    local cursor = 16
    local titleY = cursor
    cursor += 22
    local contentY = 0
    if hasContent then
        cursor += 6
        contentY = cursor
        cursor += contentHeight
    end
    local inputY = 0
    if hasInput then
        cursor += 10
        inputY = cursor
        cursor += 34
    end
    cursor += 18
    local buttonsY = cursor
    cursor += 34 + 16
    local height = cursor

    local scrim = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = zBase,
    }, layers.modal)
    bind(scrim, "BackgroundColor3", "Background")
    maid:Add(scrim)

    local shadow = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 5),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.55,
        BorderSizePixel = 0,
        ZIndex = zBase + 1,
    }, scrim)
    win:_cornerIn(maid, shadow, R_SHEET)
    bind(shadow, "BackgroundColor3", "Shadow")

    local card = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = zBase + 2,
    }, scrim)
    win:_cornerIn(maid, card, R_SHEET)
    bind(card, "BackgroundColor3", "Elevated")
    win:_stroke(card, 1)
    local cardScale = win:_new("UIScale", { Scale = 0.96 }, card)

    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(18, titleY),
        Size = UDim2.new(1, -36, 0, 22),
        BackgroundTransparency = 1,
        Text = titleText,
        Font = FONT_BOLD,
        TextSize = 15,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = zBase + 3,
    }, card)
    bind(titleLabel, "TextColor3", "Text")

    local contentLabel = nil
    if hasContent then
        contentLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(18, contentY),
            Size = UDim2.new(1, -36, 0, contentHeight),
            BackgroundTransparency = 1,
            Text = contentText,
            Font = FONT,
            TextSize = 12,
            TextColor3 = theme.SubText,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            ZIndex = zBase + 3,
        }, card)
        bind(contentLabel, "TextColor3", "SubText")
    end

    local inputBox = nil
    if hasInput then
        inputBox = win:_new("TextBox", {
            Position = UDim2.fromOffset(18, inputY),
            Size = UDim2.new(1, -36, 0, 34),
            BackgroundColor3 = theme.Input,
            BorderSizePixel = 0,
            Text = tostring(inputCfg.Value or ""),
            PlaceholderText = tostring(inputCfg.Placeholder or inputCfg.PlaceholderText or ""),
            PlaceholderColor3 = theme.SubText,
            TextColor3 = theme.Text,
            Font = FONT,
            TextSize = 13,
            ClearTextOnFocus = false,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = zBase + 3,
        }, card)
        win:_corner(inputBox, R_CHIP)
        win:_stroke(inputBox, 1)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 10),
            PaddingRight = UDim.new(0, 10),
        }, inputBox)
        bind(inputBox, "BackgroundColor3", "Input")
        bind(inputBox, "TextColor3", "Text")
        bind(inputBox, "PlaceholderColor3", "SubText")
    end

    local primaryButton = nil
    local closed = false
    local handle: any = { Frame = card, Closed = false, Result = nil }

    local function inputValue(): any
        return inputBox and inputBox.Text or nil
    end

    local function closeVisuals()
        local fade = TweenService:Create(scrim, TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
        local shrink = TweenService:Create(cardScale, TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 0.96 })
        fade:Play()
        shrink:Play()
        task.delay(0.16, function()
            maid:Destroy()
        end)
    end

    local function removeFromDialogs()
        for i = #win._dialogs, 1, -1 do
            if win._dialogs[i] == handle then
                table.remove(win._dialogs, i)
            end
        end
    end

    local function finish(button: any, isCancel: boolean)
        if closed then
            return
        end
        closed = true
        handle.Closed = true
        if button then
            if button.value ~= nil then
                handle.Result = button.value
            else
                handle.Result = button.name
            end
        else
            handle.Result = nil
        end
        removeFromDialogs()
        Library:_hideTooltip()
        closeVisuals()
        if button and not button.isCancel and not isCancel then
            if type(button.callback) == "function" then
                safeCall(button.callback, inputValue())
            end
            if button.isConfirm or button.style == "primary" then
                safeCall(options.OnConfirm, inputValue(), handle)
            end
            safeCall(options.OnResult, handle.Result, inputValue(), handle)
        else
            if not isCancel then
                -- Explicit cancel button: still report its value.
                safeCall(options.OnResult, handle.Result, inputValue(), handle)
            end
            safeCall(options.OnCancel, handle)
        end
    end

    -- Buttons (right aligned, natural width clamped to the dialog width)
    local widths = {}
    local totalW = 0
    for i, b in ipairs(buttons) do
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(b.name, 12, FONT_MED, Vector2.new(400, 100))
        end)
        local w = math.clamp(math.ceil((ok and bounds and bounds.X) or 60) + 30, 84, 180)
        widths[i] = w
        totalW += w + (i > 1 and 8 or 0)
    end
    if totalW > innerWidth then
        local scaleDown = (innerWidth - (#buttons - 1) * 8) / math.max(1, totalW - (#buttons - 1) * 8)
        for i in ipairs(widths) do
            widths[i] = math.max(52, math.floor(widths[i] * scaleDown))
        end
    end
    local rowX = 18
    local accumulated = 0
    for i = 1, #buttons do
        accumulated += widths[i] + (i > 1 and 8 or 0)
    end
    local buttonStartX = width - 18 - accumulated
    local bx = buttonStartX
    for i, b in ipairs(buttons) do
        local button = win:_new("TextButton", {
            Position = UDim2.fromOffset(bx, buttonsY),
            Size = UDim2.fromOffset(widths[i], 34),
            BackgroundColor3 = theme.Interactive,
            BorderSizePixel = 0,
            Text = b.name,
            Font = FONT_MED,
            TextSize = 12,
            TextColor3 = theme.Text,
            AutoButtonColor = false,
            ZIndex = zBase + 4,
        }, card)
        win:_cornerIn(maid, button, R_CARD)
        local isPrimary = b.style == "primary"
        local isDanger = b.style == "danger" or b.danger
        if isPrimary then
            bind(button, "BackgroundColor3", "Accent")
            bind(button, "TextColor3", "OnAccent")
        elseif isDanger then
            bind(button, "BackgroundColor3", "Interactive")
            bind(button, "TextColor3", "Danger")
        else
            bind(button, "BackgroundColor3", "Interactive")
            bind(button, "TextColor3", "Text")
        end
        if not isPrimary then
            win:_stroke(button, 1)
        end
        if b.disabled then
            button.Active = false
            button.TextTransparency = 0.45
        else
            maid:Add(button.MouseEnter:Connect(function()
                local t = lib._theme
                if isPrimary then
                    button.BackgroundColor3 = t.Accent:Lerp(t.OnAccent, 0.12)
                elseif isDanger then
                    button.BackgroundColor3 = t.Danger:Lerp(t.Elevated, 0.82)
                else
                    button.BackgroundColor3 = t.Elevated
                end
            end))
            maid:Add(button.MouseLeave:Connect(function()
                local t = lib._theme
                if isPrimary then
                    button.BackgroundColor3 = t.Accent
                else
                    button.BackgroundColor3 = t.Interactive
                end
            end))
            maid:Add(button.MouseButton1Click:Connect(function()
                finish(b, false)
            end))
        end
        if isPrimary and primaryButton == nil and not b.disabled then
            primaryButton = { def = b, button = button }
        end
        bx += widths[i] + 8
    end

    if options.Dismissable ~= false then
        maid:Add(scrim.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                local abs = card.AbsolutePosition
                local size = card.AbsoluteSize
                local px, py = input.Position.X, input.Position.Y
                if px < abs.X or px > abs.X + size.X or py < abs.Y or py > abs.Y + size.Y then
                    finish(nil, true)
                end
            end
        end))
    end
    maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if closed or input.UserInputType ~= Enum.UserInputType.Keyboard then
            return
        end
        if input.KeyCode == Enum.KeyCode.Escape then
            if options.Dismissable ~= false then
                finish(nil, true)
            end
        elseif input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter then
            if primaryButton then
                finish(primaryButton.def, false)
            end
        end
    end))

    handle.Close = function()
        finish(nil, true)
    end
    handle.SetTitle = function(_, text: any)
        titleLabel.Text = tostring(text or "")
    end
    handle.SetContent = function(_, text: any)
        if contentLabel then
            contentLabel.Text = tostring(text or "")
        end
    end
    handle.SetValue = function(_, value: any)
        if inputBox then
            inputBox.Text = tostring(value or "")
        end
    end
    handle.GetValue = function()
        return inputBox and inputBox.Text or nil
    end

    self._dialogs[#self._dialogs + 1] = handle

    -- Entrance animation
    TweenService:Create(scrim, TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 0.5 }):Play()
    TweenService:Create(cardScale, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 1 }):Play()
    if inputBox and inputCfg.Focus ~= false then
        task.defer(function()
            if inputBox.Parent then
                pcall(function()
                    inputBox:CaptureFocus()
                end)
            end
        end)
    end
    return handle
end

function Window:Confirm(options: any)
    options = type(options) == "string" and { Title = "Confirm", Content = options } or (options or {})
    local confirmText = tostring(options.ConfirmText or options.Confirm or "Confirm")
    local cancelText = tostring(options.CancelText or options.Cancel or "Cancel")
    local confirmStyle = options.Style or options.ConfirmStyle or "primary"
    return self:Dialog({
        Title = options.Title or "Confirm",
        Content = options.Content or options.Body or options.Description,
        Width = options.Width,
        Dismissable = options.Dismissable,
        Input = options.Input,
        OnConfirm = options.OnConfirm,
        OnCancel = options.OnCancel,
        OnResult = options.OnResult,
        Buttons = {
            { Name = cancelText, Style = "default", Value = false, Cancel = true },
            { Name = confirmText, Style = confirmStyle, Value = true, Confirm = true, Danger = confirmStyle == "danger" },
        },
    })
end

--==================================================================================
-- Loading overlay
--==================================================================================

function Window:LoadingOverlay(options: any)
    if self.Destroyed then
        return nil
    end
    if type(options) == "string" then
        options = { Text = options }
    end
    options = type(options) == "table" and options or {}
    if self._loadingOverlayHandle then
        pcall(function()
            self._loadingOverlayHandle:Close()
        end)
    end
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end

    self._modalZ = (tonumber(self._modalZ) or 20) + 4
    local zBase = self._modalZ
    local width = 320
    local titleText = tostring(options.Title or "")
    local textText = tostring(options.Text or options.Content or "")
    local hasTitle = titleText ~= ""
    local hasText = textText ~= ""
    local height = 18 + (hasTitle and 22 or 0) + (hasText and 20 or 0) + 14 + 6 + 18
    local cardHeight = height

    local scrim = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = zBase,
    }, layers.modal)
    bind(scrim, "BackgroundColor3", "Background")
    maid:Add(scrim)

    local card = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, cardHeight),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = zBase + 2,
    }, scrim)
    win:_cornerIn(maid, card, R_SHEET)
    bind(card, "BackgroundColor3", "Elevated")
    win:_stroke(card, 1)
    local cardScale = win:_new("UIScale", { Scale = 0.97 }, card)

    local cursor = 18
    local titleLabel = nil
    if hasTitle then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(20, cursor),
            Size = UDim2.new(1, -40, 0, 22),
            BackgroundTransparency = 1,
            Text = titleText,
            Font = FONT_BOLD,
            TextSize = 14,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = zBase + 3,
        }, card)
        bind(titleLabel, "TextColor3", "Text")
        cursor += 22
    end
    local textLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(20, cursor),
        Size = UDim2.new(1, -40, 0, 18),
        BackgroundTransparency = 1,
        Text = textText,
        Font = FONT,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = hasText,
        ZIndex = zBase + 3,
    }, card)
    bind(textLabel, "TextColor3", "SubText")
    cursor += 20
    cursor += 14
    local trackY = cursor
    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(20, trackY),
        Size = UDim2.new(1, -40, 0, 4),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = zBase + 3,
    }, card)
    win:_cornerIn(maid, track, R_MICRO)
    bind(track, "BackgroundColor3", "Interactive")
    local fill = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = zBase + 4,
    }, track)
    win:_cornerIn(maid, fill, R_MICRO)
    bind(fill, "BackgroundColor3", "Accent")

    local alive = true
    local closed = false
    local indeterminate = options.Progress == nil
    local progressValue = tonumber(options.Progress) or 0
    local handle: any = { Frame = card, Closed = false }

    local function paintProgress()
        if closed and not alive then
            return
        end
        if indeterminate then
            fill.Size = UDim2.new(0.32, 0, 1, 0)
            fill.BackgroundTransparency = 0
        else
            fill.Position = UDim2.fromOffset(0, 0)
            fill.Size = UDim2.new(math.clamp(progressValue, 0, 1), 0, 1, 0)
        end
    end

    local function runIndeterminate()
        task.spawn(function()
            while alive and not closed and indeterminate do
                fill.Position = UDim2.new(-0.32, 0, 0, 0)
                local tw = TweenService:Create(
                    fill,
                    TweenInfo.new(1.05, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut),
                    { Position = UDim2.new(1, 0, 0, 0) }
                )
                tw:Play()
                local done = false
                local conn
                conn = tw.Completed:Connect(function()
                    done = true
                end)
                while alive and not closed and indeterminate and not done do
                    task.wait(0.05)
                end
                if conn then
                    conn:Disconnect()
                end
                if tw.PlaybackState == Enum.PlaybackState.Playing then
                    tw:Cancel()
                end
                if alive and not closed and indeterminate then
                    task.wait(0.08)
                end
            end
        end)
    end

    paintProgress()
    if indeterminate then
        runIndeterminate()
    end

    TweenService:Create(scrim, TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 0.45 }):Play()
    TweenService:Create(cardScale, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 1 }):Play()

    maid:AddCleanup(function()
        alive = false
        closed = true
        if win._loadingOverlayHandle == handle then
            win._loadingOverlayHandle = nil
        end
    end)

    local function close()
        if closed then
            return
        end
        closed = true
        handle.Closed = true
        alive = false
        local fade = TweenService:Create(scrim, TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
        local shrink = TweenService:Create(cardScale, TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 0.96 })
        fade:Play()
        shrink:Play()
        task.delay(0.16, function()
            maid:Destroy()
        end)
    end

    handle.Close = close
    handle.SetText = function(_, text: any)
        if closed then
            return
        end
        local value = tostring(text or "")
        textLabel.Text = value
        textLabel.Visible = value ~= ""
    end
    handle.SetTitle = function(_, text: any)
        if closed then
            return
        end
        local value = tostring(text or "")
        if titleLabel then
            titleLabel.Text = value
        else
            titleLabel = win:_new("TextLabel", {
                Position = UDim2.fromOffset(20, 18),
                Size = UDim2.new(1, -40, 0, 22),
                BackgroundTransparency = 1,
                Text = value,
                Font = FONT_BOLD,
                TextSize = 14,
                TextColor3 = lib._theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = zBase + 3,
            }, card)
            bind(titleLabel, "TextColor3", "Text")
        end
    end
    handle.SetProgress = function(_, value: any)
        if closed then
            return
        end
        if type(value) == "number" then
            local wasIndeterminate = indeterminate
            indeterminate = false
            progressValue = math.clamp(value, 0, 1)
            paintProgress()
            if wasIndeterminate then
                -- Stop the sliding loop on its next tick.
                fill.Position = UDim2.fromOffset(0, 0)
            end
        elseif value == nil or value == true then
            local wasIndeterminate = indeterminate
            indeterminate = true
            paintProgress()
            if not wasIndeterminate then
                runIndeterminate()
            end
        end
    end

    self._loadingOverlayHandle = handle
    return handle
end

--==================================================================================
-- Command Palette
--==================================================================================

function Window:RegisterCommand(command: any)
    if self.Destroyed or type(command) ~= "table" then
        return nil
    end
    local name = tostring(command.Name or command.Title or command.Label or ""):match("^%s*(.-)%s*$") or ""
    if name == "" then
        return nil
    end
    if not self._commands then
        self._commands = {}
        self._commandOrder = {}
    end
    if self._commands[name] == nil then
        table.insert(self._commandOrder, name)
    end
    self._commands[name] = {
        Name = name,
        Description = tostring(command.Description or command.Subtitle or ""),
        Icon = command.Icon,
        Category = tostring(command.Category or "Commands"),
        Keybind = command.Keybind,
        Callback = command.Callback,
    }
    return name
end

function Window:UnregisterCommand(name: string)
    if not self._commands then
        return false
    end
    if self._commands[name] == nil then
        return false
    end
    self._commands[name] = nil
    for i = #self._commandOrder, 1, -1 do
        if self._commandOrder[i] == name then
            table.remove(self._commandOrder, i)
        end
    end
    return true
end

function Window:_collectPaletteEntries(): { any }
    local entries = {}
    for _, tab in ipairs(self._tabs) do
        if not tab._destroyed then
            entries[#entries + 1] = {
                Name = "Open " .. tostring(tab.Name),
                Description = "Switch to the " .. tostring(tab.Name) .. " tab",
                Icon = tab.Icon or "file",
                Category = "Navigation",
                Callback = function()
                    self:SelectTab(tab)
                end,
            }
        end
    end
    entries[#entries + 1] = {
        Name = "Open Favorites",
        Description = "Show every starred module card",
        Icon = "star",
        Category = "Navigation",
        Callback = function()
            self:SelectFavorites()
        end,
    }
    if self._settingsTab then
        entries[#entries + 1] = {
            Name = "Open Settings",
            Description = "Theme editor, configuration and interface",
            Icon = "settings",
            Category = "Navigation",
            Callback = function()
                self:SelectSettings()
            end,
        }
    end
    entries[#entries + 1] = {
        Name = "Toggle Keybind Overlay",
        Description = "Show or hide the active keybind list",
        Icon = "key",
        Category = "Interface",
        Callback = function()
            self:SetKeybindOverlay(not self._keybindOverlayOn)
        end,
    }
    entries[#entries + 1] = {
        Name = "Close Window",
        Description = "Hide the main window (floating panels stay visible)",
        Icon = "close",
        Category = "Interface",
        Callback = function()
            self:Hide()
        end,
    }
    if self._commands then
        for _, name in ipairs(self._commandOrder) do
            local cmd = self._commands[name]
            if cmd then
                entries[#entries + 1] = cmd
            end
        end
    end
    return entries
end

function Window:CloseCommandPalette()
    local pal = self._palette
    if not pal then
        return
    end
    self._palette = nil
    pal._closed = true
    pcall(function()
        pal._maid:Destroy()
    end)
end

function Window:IsCommandPaletteOpen(): boolean
    return self._palette ~= nil
end

function Window:OpenCommandPalette(initialQuery: string?)
    if self.Destroyed then
        return nil
    end
    self:CloseCommandPalette()
    self:CloseContextMenu()
    Library:_hideTooltip()
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end
    local PANEL_W = OVERLAY.PaletteWidth
    local ROW_H = OVERLAY.PaletteRow
    local MAX_ROWS = OVERLAY.PaletteVisibleRows

    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    PANEL_W = math.clamp(vp.X - 32, 280, PANEL_W)

    local scrim = win:_new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 0.35,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Active = true,
        ZIndex = 1,
    }, layers.palette)
    bind(scrim, "BackgroundColor3", "Background")
    maid:Add(scrim)

    local panel = win:_new("Frame", {
        Position = UDim2.fromOffset(math.floor((vp.X - PANEL_W) / 2), 0),
        Size = UDim2.fromOffset(PANEL_W, 124),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 3,
    }, layers.palette)
    win:_cornerIn(maid, panel, R_PANEL)
    bind(panel, "BackgroundColor3", "Elevated")
    win:_stroke(panel, 1)
    maid:Add(panel)

    local searchIcon, searchIsText, searchTint = createIcon(win, panel, "search", 15, {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.fromOffset(16, 24),
        ZIndex = 4,
    })
    bind(searchIcon, searchIsText and "TextColor3" or "ImageColor3", "SubText")

    local box = win:_new("TextBox", {
        Position = UDim2.fromOffset(40, 8),
        Size = UDim2.new(1, -56, 0, 32),
        BackgroundTransparency = 1,
        Text = tostring(initialQuery or ""),
        PlaceholderText = "Type a command…",
        PlaceholderColor3 = theme.SubText,
        TextColor3 = theme.Text,
        Font = FONT,
        TextSize = 13,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 4,
    }, panel)
    bind(box, "TextColor3", "Text")
    bind(box, "PlaceholderColor3", "SubText")

    win:_new("Frame", {
        Position = UDim2.fromOffset(12, 48),
        Size = UDim2.new(1, -24, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.02,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)

    local list = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(8, 54),
        Size = UDim2.new(1, -16, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.Interactive,
        ScrollBarImageTransparency = 0.35,
        ClipsDescendants = true,
        Active = true,
        ZIndex = 4,
    }, panel)
    bind(list, "ScrollBarImageColor3", "Interactive")

    local footer = win:_new("TextLabel", {
        Position = UDim2.fromOffset(16, 0),
        Size = UDim2.new(1, -32, 0, 22),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 4,
    }, panel)
    bind(footer, "TextColor3", "SubText")

    local palette: any = {
        Frame = panel,
        SearchBox = box,
        List = list,
        _maid = maid,
        _closed = false,
        _rows = {},
        _results = {},
        _selected = 1,
        _query = "",
    }
    win._palette = palette

    local function fuzzyScore(query: string, text: string): number?
        if query == "" then
            return 1
        end
        local qi, ti, n, m = 1, 1, #query, #text
        local total, streak, first = 0, 0, nil
        while qi <= n and ti <= m do
            local qc = query:sub(qi, qi)
            local tc = text:sub(ti, ti)
            if qc == tc then
                if first == nil then
                    first = ti
                end
                streak += 1
                total += 1 + streak * 2
                if ti == 1 or text:sub(ti - 1, ti - 1):match("[%s_%-/%.]") then
                    total += 6
                end
                qi += 1
            else
                streak = 0
            end
            ti += 1
        end
        if qi <= n then
            return nil
        end
        return total - (first or 0) * 0.15 - (m - n) * 0.05
    end

    local paintSelection = function()
        for index, row in ipairs(palette._rows) do
            local selected = index == palette._selected
            row.button.BackgroundTransparency = selected and 0 or 1
            row.label.TextColor3 = selected and lib._theme.Accent or lib._theme.Text
        end
    end

    local executeIndex: any
    local refreshList: any

    executeIndex = function(index: number)
        local entry = palette._results[index]
        if not entry then
            return
        end
        win:CloseCommandPalette()
        local ok = pcall(entry.Callback)
        if not ok then
            warn("[OllieUI] command failed: " .. tostring(entry.Name))
        end
    end

    refreshList = function()
        local query = tostring(box.Text or ""):lower():match("^%s*(.-)%s*$") or ""
        palette._query = query
        local entries = win:_collectPaletteEntries()
        local scored = {}
        for order, entry in ipairs(entries) do
            local nameLower = tostring(entry.Name):lower()
            local descLower = tostring(entry.Description or ""):lower()
            local score = fuzzyScore(query, nameLower)
            if score == nil and descLower ~= "" then
                score = fuzzyScore(query, descLower)
                if score ~= nil then
                    score = score - 6
                end
            end
            if score ~= nil then
                scored[#scored + 1] = { entry = entry, score = score, order = order }
            end
        end
        if query == "" then
            table.sort(scored, function(a, b)
                return a.order < b.order
            end)
        else
            table.sort(scored, function(a, b)
                if math.abs(a.score - b.score) > 0.0001 then
                    return a.score > b.score
                end
                return a.order < b.order
            end)
        end
        local results = {}
        for i = 1, math.min(#scored, 40) do
            results[i] = scored[i].entry
        end
        palette._results = results
        palette._selected = 1

        for _, row in ipairs(palette._rows) do
            row.button:Destroy()
        end
        palette._rows = {}
        if palette._empty then
            palette._empty:Destroy()
            palette._empty = nil
        end
        for index, entry in ipairs(results) do
            local rowBtn = win:_new("TextButton", {
                Position = UDim2.fromOffset(0, (index - 1) * ROW_H),
                Size = UDim2.new(1, 0, 0, ROW_H),
                BackgroundColor3 = theme.Interactive,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 5,
            }, list)
            win:_cornerIn(maid, rowBtn, R_CHIP)
            bind(rowBtn, "BackgroundColor3", "Interactive")
            local iconObj, isText = createIcon(win, rowBtn, entry.Icon or "default", 15, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 12, 0.5, 0),
                ZIndex = 6,
            })
            bind(iconObj, isText and "TextColor3" or "ImageColor3", "SubText")
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(38, 0),
                Size = UDim2.new(0.62, -38, 1, 0),
                BackgroundTransparency = 1,
                Text = tostring(entry.Name),
                Font = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 6,
            }, rowBtn)
            bind(label, "TextColor3", "Text")
            local rightText = entry.Keybind and tostring(entry.Keybind) or tostring(entry.Category or "")
            local caption = win:_new("TextLabel", {
                Position = UDim2.new(1, -150, 0, 0),
                Size = UDim2.fromOffset(138, ROW_H),
                BackgroundTransparency = 1,
                Text = rightText,
                Font = FONT_CODE,
                TextSize = 10,
                TextColor3 = theme.SubText,
                TextXAlignment = Enum.TextXAlignment.Right,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 6,
            }, rowBtn)
            bind(caption, "TextColor3", "SubText")
            if entry.Description and entry.Description ~= "" then
                rowBtn.MouseEnter:Connect(function()
                    footer.Text = "↑↓ navigate  ·  Enter run  ·  Esc close    " .. tostring(entry.Description)
                end)
            end
            rowBtn.MouseButton1Click:Connect(function()
                executeIndex(index)
            end)
            palette._rows[index] = { button = rowBtn, label = label, entry = entry }
        end

        local listH = math.max(#results, 1) * ROW_H
        local shownRows = math.min(math.max(#results, 1), MAX_ROWS)
        local visibleH = shownRows * ROW_H
        list.CanvasSize = UDim2.new(0, 0, 0, listH)
        list.Size = UDim2.new(1, -16, 0, visibleH)
        list.CanvasPosition = Vector2.new(0, 0)
        local footerY = 54 + visibleH + 4
        footer.Position = UDim2.fromOffset(16, footerY)
        footer.Text = #results == 0
            and "No matching commands"
            or string.format("↑↓ navigate  ·  Enter run  ·  Esc close    %d result%s", #results, #results == 1 and "" or "s")
        panel.Size = UDim2.fromOffset(PANEL_W, footerY + 22 + 4)

        if #results == 0 then
            local empty = win:_new("TextLabel", {
                Position = UDim2.fromOffset(0, 4),
                Size = UDim2.new(1, 0, 0, ROW_H),
                BackgroundTransparency = 1,
                Text = "No commands match \"" .. tostring(box.Text or "") .. "\"",
                Font = FONT,
                TextSize = 12,
                TextColor3 = theme.SubText,
                TextXAlignment = Enum.TextXAlignment.Center,
                TextYAlignment = Enum.TextYAlignment.Center,
                ZIndex = 5,
            }, list)
            bind(empty, "TextColor3", "SubText")
            palette._empty = empty
        end
        paintSelection()
    end

    palette.Execute = function(_, index: number?)
        executeIndex(index or palette._selected)
    end
    palette.Refresh = function()
        refreshList()
    end

    local function moveSelection(delta: number)
        local count = #palette._results
        if count == 0 then
            return
        end
        palette._selected = ((palette._selected - 1 + delta) % count) + 1
        local rowH = ROW_H
        local top = (palette._selected - 1) * rowH
        local visible = list.Size.Y.Offset
        local pos = list.CanvasPosition.Y
        if top < pos then
            list.CanvasPosition = Vector2.new(0, top)
        elseif top + rowH > pos + visible then
            list.CanvasPosition = Vector2.new(0, top + rowH - visible)
        end
        paintSelection()
    end

    local function reposition()
        local vpx = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
        local ph = panel.Size.Y.Offset
        local px = math.floor((vpx.X - PANEL_W) / 2)
        local py = math.clamp(math.floor(vpx.Y * 0.1), 12, math.max(12, vpx.Y - ph - 12))
        panel.Position = UDim2.fromOffset(px, py)
    end

    refreshList()
    reposition()

    maid:Add(box:GetPropertyChangedSignal("Text"):Connect(function()
        if not palette._closed then
            refreshList()
            reposition()
        end
    end))
    maid:Add(scrim.MouseButton1Click:Connect(function()
        win:CloseCommandPalette()
    end))
    maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if palette._closed or input.UserInputType ~= Enum.UserInputType.Keyboard then
            return
        end
        local key = input.KeyCode
        if key == Enum.KeyCode.Escape then
            win:CloseCommandPalette()
        elseif key == Enum.KeyCode.Down then
            moveSelection(1)
        elseif key == Enum.KeyCode.Up then
            moveSelection(-1)
        elseif key == Enum.KeyCode.Return or key == Enum.KeyCode.KeypadEnter then
            executeIndex(palette._selected)
        end
    end))
    maid:Add(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
        if not palette._closed then
            reposition()
        end
    end))

    task.defer(function()
        if box.Parent and not palette._closed then
            pcall(function()
                box:CaptureFocus()
            end)
        end
    end)

    return palette
end

function Window:ToggleCommandPalette()
    if self._palette then
        self:CloseCommandPalette()
    else
        self:OpenCommandPalette()
    end
end

--==================================================================================
-- Keybind overlay
--==================================================================================

function Window:_collectKeybinds(): { any }
    local out = {}
    for _, el in ipairs(self._elements) do
        if el._chip and not el._destroyed and el.Visible ~= false and el.Disabled ~= true then
            local key = type(el.Get) == "function" and el:Get() or nil
            if type(key) == "string" and key ~= "" and key ~= "None" then
                out[#out + 1] = {
                    Name = tostring(el.Name or "Keybind"),
                    Key = key,
                    Mode = tostring(el.Mode or "Hold"),
                }
            end
        end
    end
    table.sort(out, function(a, b)
        return a.Name:lower() < b.Name:lower()
    end)
    return out
end

function Window:_refreshKeybindOverlay()
    local frame = self._keybindOverlay
    if not frame or not frame.Parent then
        return
    end
    local lib = Library
    local rowsHolder = self._keybindOverlayRows
    if not rowsHolder then
        return
    end
    if self._keybindOverlayRowMaid then
        self._keybindOverlayRowMaid:Destroy()
    end
    local rowMaid = Maid.new()
    self._keybindOverlayRowMaid = rowMaid
    for _, child in ipairs(rowsHolder:GetChildren()) do
        if child:IsA("GuiObject") then
            child:Destroy()
        end
    end
    local entries = self:_collectKeybinds()
    local shown = math.min(#entries, 14)
    for i = 1, shown do
        local entry = entries[i]
        local row = self:_new("Frame", {
            Position = UDim2.fromOffset(0, (i - 1) * 26),
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundTransparency = 1,
            ZIndex = 4,
        }, rowsHolder)
        local nameLabel = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, -92, 1, 0),
            BackgroundTransparency = 1,
            Text = entry.Name,
            Font = FONT,
            TextSize = 12,
            TextColor3 = lib._theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 5,
        }, row)
        lib:_bindTo(self, rowMaid, nameLabel, "TextColor3", "Text")
        local chip = self:_new("Frame", {
            Position = UDim2.new(1, -86, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
            Size = UDim2.fromOffset(86, 20),
            BackgroundColor3 = lib._theme.Input,
            BorderSizePixel = 0,
            ZIndex = 5,
        }, row)
        self:_cornerIn(rowMaid, chip, R_CHIP)
        lib:_bindTo(self, rowMaid, chip, "BackgroundColor3", "Input")
        local keyLabel = self:_new("TextLabel", {
            Position = UDim2.fromOffset(4, 0),
            Size = UDim2.new(1, -8, 1, 0),
            BackgroundTransparency = 1,
            Text = entry.Key,
            Font = FONT_CODE,
            TextSize = 10,
            TextColor3 = lib._theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 6,
        }, chip)
        lib:_bindTo(self, rowMaid, keyLabel, "TextColor3", "SubText")
    end
    if #entries == 0 then
        local empty = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundTransparency = 1,
            Text = "No active keybinds",
            Font = FONT,
            TextSize = 11,
            TextColor3 = lib._theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 5,
        }, rowsHolder)
        lib:_bindTo(self, rowMaid, empty, "TextColor3", "SubText")
    end
    local visibleRows = math.max(1, shown)
    local countLabel = self._keybindOverlayCount
    if countLabel then
        countLabel.Text = tostring(#entries)
    end
    rowsHolder.Size = UDim2.new(1, 0, 0, visibleRows * 26)
    local extra = #entries > shown and 18 or 0
    local moreLabel = self._keybindOverlayMore
    if moreLabel then
        moreLabel.Visible = extra > 0
        moreLabel.Text = string.format("+%d more", #entries - shown)
    end
    frame.Size = UDim2.fromOffset(272, 40 + visibleRows * 26 + extra + 10)
end

function Window:RefreshKeybindOverlay()
    if self._keybindOverlay then
        self:_refreshKeybindOverlay()
    end
end

function Window:SetKeybindOverlay(visible: boolean)
    if self.Destroyed then
        return
    end
    visible = visible == true
    local changed = (self._keybindOverlayOn == true) ~= visible
    self._keybindOverlayOn = visible
    if self._keybindOverlayToggle and type(self._keybindOverlayToggle._silentSet) == "function" then
        self._keybindOverlayToggle._silentSet(visible)
    end
    if not visible then
        if self._keybindOverlayRowMaid then
            self._keybindOverlayRowMaid:Destroy()
            self._keybindOverlayRowMaid = nil
        end
        if self._keybindOverlayMaid then
            self._keybindOverlayMaid:Destroy()
            self._keybindOverlayMaid = nil
        end
        if self._keybindOverlay then
            self._keybindOverlay:Destroy()
            self._keybindOverlay = nil
            self._keybindOverlayRows = nil
            self._keybindOverlayCount = nil
            self._keybindOverlayMore = nil
        end
    elseif self._keybindOverlay == nil or self._keybindOverlay.Parent == nil then
        local lib = Library
        local layers = lib:_ensureOverlay()
        local theme = lib._theme
        local kbMaid = Maid.new()
        self._keybindOverlayMaid = kbMaid
        local frame = self:_new("Frame", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -16, 0, 72),
            Size = UDim2.fromOffset(272, 92),
            BackgroundColor3 = theme.Elevated,
            BorderSizePixel = 0,
            ZIndex = 3,
        }, layers.keybinds)
        self:_cornerIn(kbMaid, frame, R_CARD)
        lib:_bindTo(self, kbMaid, frame, "BackgroundColor3", "Elevated")
        local frameStroke = self:_new("UIStroke", {
            Thickness = 1,
            Color = theme.Stroke,
            Transparency = theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, frame)
        lib:_bindTo(self, kbMaid, frameStroke, "Color", "Stroke")
        lib:_bindTo(self, kbMaid, frameStroke, "Transparency", "StrokeTransparency")
        self._keybindOverlay = frame

        local dot = self:_new("Frame", {
            Position = UDim2.fromOffset(12, 15),
            Size = UDim2.fromOffset(6, 6),
            BackgroundColor3 = theme.Accent,
            BorderSizePixel = 0,
            ZIndex = 4,
        }, frame)
        self:_cornerIn(kbMaid, dot, R_MICRO)
        lib:_bindTo(self, kbMaid, dot, "BackgroundColor3", "Accent")
        local title = self:_new("TextLabel", {
            Position = UDim2.fromOffset(24, 8),
            Size = UDim2.new(1, -92, 0, 20),
            BackgroundTransparency = 1,
            Text = "KEYBINDS",
            Font = FONT_BOLD,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, title, "TextColor3", "SubText")
        local count = self:_new("TextLabel", {
            Position = UDim2.new(1, -62, 0, 8),
            Size = UDim2.fromOffset(24, 20),
            BackgroundTransparency = 1,
            Text = "0",
            Font = FONT_CODE,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, count, "TextColor3", "SubText")
        self._keybindOverlayCount = count

        local closeBtn = self:_new("TextButton", {
            Position = UDim2.new(1, -32, 0, 6),
            Size = UDim2.fromOffset(22, 22),
            BackgroundColor3 = theme.Interactive,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = ICON_GLYPHS.close,
            Font = FONT_MED,
            TextSize = 14,
            TextColor3 = theme.SubText,
            AutoButtonColor = false,
            ZIndex = 5,
        }, frame)
        self:_cornerIn(kbMaid, closeBtn, R_CHIP)
        lib:_bindTo(self, kbMaid, closeBtn, "TextColor3", "SubText")
        lib:_bindTo(self, kbMaid, closeBtn, "BackgroundColor3", "Interactive")
        kbMaid:Add(closeBtn.MouseEnter:Connect(function()
            closeBtn.BackgroundTransparency = 0
            closeBtn.TextColor3 = lib._theme.Text
        end))
        kbMaid:Add(closeBtn.MouseLeave:Connect(function()
            closeBtn.BackgroundTransparency = 1
            closeBtn.TextColor3 = lib._theme.SubText
        end))
        kbMaid:Add(closeBtn.MouseButton1Click:Connect(function()
            self:SetKeybindOverlay(false)
        end))

        self:_new("Frame", {
            Position = UDim2.fromOffset(12, 32),
            Size = UDim2.new(1, -24, 0, 1),
            BackgroundColor3 = theme.Stroke,
            BackgroundTransparency = theme.StrokeTransparency + 0.02,
            BorderSizePixel = 0,
            ZIndex = 4,
        }, frame)

        local rowsHolder = self:_new("Frame", {
            Position = UDim2.fromOffset(12, 40),
            Size = UDim2.new(1, -24, 0, 26),
            BackgroundTransparency = 1,
            ZIndex = 4,
        }, frame)
        self._keybindOverlayRows = rowsHolder

        local more = self:_new("TextLabel", {
            Position = UDim2.new(0, 12, 1, -20),
            Size = UDim2.new(1, -24, 0, 16),
            BackgroundTransparency = 1,
            Text = "",
            Font = FONT,
            TextSize = 10,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            Visible = false,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, more, "TextColor3", "SubText")
        self._keybindOverlayMore = more

        self:_refreshKeybindOverlay()
    else
        self:_refreshKeybindOverlay()
    end
    if changed then
        self:_notifyChanged()
    end
end

function Window:ToggleKeybindOverlay()
    self:SetKeybindOverlay(not self._keybindOverlayOn)
end

function Window:_snapshotUi(): any
    return {
        KeybindOverlay = self._keybindOverlayOn == true,
    }
end

function Window:_applySnapshotUi(ui: any)
    if type(ui) ~= "table" then
        return
    end
    if type(ui.KeybindOverlay) == "boolean" then
        self:SetKeybindOverlay(ui.KeybindOverlay)
    end
end

--==================================================================================
-- Watermark
--==================================================================================

function Window:SetWatermark(options: any)
    if self.Destroyed then
        return nil
    end
    if self._watermark then
        pcall(function()
            self._watermark:Close()
        end)
        self._watermark = nil
    end
    if options == nil or options == false then
        return nil
    end
    if type(options) == "string" then
        options = { Text = options }
    end
    options = type(options) == "table" and options or {}
    local win = self
    local lib = Library
    local layers = lib:_ensureOverlay()
    local theme = lib._theme
    local maid = Maid.new()
    local function bind(obj: Instance, prop: string, key: string)
        return lib:_bindTo(win, maid, obj, prop, key)
    end

    local corner = tostring(options.Corner or "top-right"):lower()
    local textValue = tostring(options.Text or options.Name or win.Name or "MittensUI")
    local subValue = options.Subtext ~= nil and tostring(options.Subtext) or ""
    local showTime = options.ShowTime == true
    local showFps = options.ShowFps == true
    local iconKey = options.Icon
    if iconKey == nil then
        iconKey = win.Options and win.Options.Icon or "zap"
    end
    local accent = options.Accent ~= false

    local frame = win:_new("Frame", {
        Size = UDim2.fromOffset(140, 30),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.08,
        BorderSizePixel = 0,
        Active = false,
        ZIndex = 2,
    }, layers.watermark)
    win:_cornerIn(maid, frame, R_CHIP)
    bind(frame, "BackgroundColor3", "Elevated")
    win:_stroke(frame, 1)
    maid:Add(frame)

    local iconObj, iconIsText = nil, false
    if iconKey ~= nil and iconKey ~= false then
        iconObj, iconIsText = createIcon(win, frame, iconKey, 14, {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.fromOffset(16, 15),
            ZIndex = 3,
        })
        bind(iconObj, iconIsText and "TextColor3" or "ImageColor3", accent and "Accent" or "SubText")
    end

    local mainLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(iconObj and 28 or 12, 0),
        Size = UDim2.fromOffset(40, 30),
        BackgroundTransparency = 1,
        Text = textValue,
        Font = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 3,
    }, frame)
    bind(mainLabel, "TextColor3", "Text")

    local extraLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(40, 30),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_CODE,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 3,
    }, frame)
    bind(extraLabel, "TextColor3", "SubText")

    local frameAlive = true
    local frames = 0
    local fps = 0
    local lastFpsClock = os.clock()
    local alive = true
    local handle: any = { Frame = frame, Closed = false }

    local function measureText(text: string, size: number, font: any): number
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, size, font, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return math.ceil(bounds.X)
        end
        return #text * size * 0.58
    end

    local function paintExtra()
        local parts = {}
        if subValue ~= "" then
            parts[#parts + 1] = subValue
        end
        if showTime then
            parts[#parts + 1] = os.date("%H:%M:%S")
        end
        if showFps then
            parts[#parts + 1] = string.format("%d FPS", math.floor(fps + 0.5))
        end
        extraLabel.Text = table.concat(parts, "  ·  ")
    end

    local function layout()
        local leftX = iconObj and 28 or 12
        local mainW = measureText(mainLabel.Text, 12, FONT_BOLD)
        mainLabel.Position = UDim2.fromOffset(leftX, 0)
        mainLabel.Size = UDim2.fromOffset(mainW + 2, 30)
        local extraText = extraLabel.Text
        local extraW = extraText ~= "" and measureText(extraText, 10, FONT_CODE) or 0
        local extraX = leftX + mainW + (extraW > 0 and 8 or 0)
        extraLabel.Position = UDim2.fromOffset(extraX, 0)
        extraLabel.Size = UDim2.fromOffset(math.max(extraW, 1) + 2, 30)
        extraLabel.Visible = extraW > 0
        local totalW = extraX + extraW + 12
        frame.Size = UDim2.fromOffset(totalW, 30)
        local ax = corner:find("right") and 1 or 0
        local ay = corner:find("bottom") and 1 or 0
        frame.AnchorPoint = Vector2.new(ax, ay)
        frame.Position = UDim2.new(ax, ax == 0 and 12 or -12, ay, ay == 0 and 12 or -12)
    end

    paintExtra()
    layout()

    if showFps or showTime then
        maid:Add(RunService.RenderStepped:Connect(function()
            if not frameAlive then
                return
            end
            frames += 1
            local now = os.clock()
            if now - lastFpsClock >= 0.25 then
                fps = frames / (now - lastFpsClock)
                frames = 0
                lastFpsClock = now
                if frameAlive then
                    paintExtra()
                    layout()
                end
            end
        end))
    end

    maid:AddCleanup(function()
        alive = false
        frameAlive = false
        handle.Closed = true
        if win._watermark == handle then
            win._watermark = nil
        end
    end)

    handle.Close = function()
        if not frameAlive then
            return
        end
        frameAlive = false
        maid:Destroy()
    end
    handle.SetText = function(_, text: any)
        if not frameAlive then
            return
        end
        textValue = tostring(text or "")
        mainLabel.Text = textValue
        layout()
    end
    handle.SetSubtext = function(_, text: any)
        if not frameAlive then
            return
        end
        subValue = tostring(text or "")
        paintExtra()
        layout()
    end

    self._watermark = handle
    return handle
end

--==================================================================================
-- Overlay lifecycle
--==================================================================================

function Window:_closeOverlays()
    if self._contextMenu then
        self:CloseContextMenu()
    end
    if self._palette then
        self:CloseCommandPalette()
    end
    if self._dialogs then
        for i = #self._dialogs, 1, -1 do
            local dialog = self._dialogs[i]
            if dialog and not dialog.Closed then
                dialog.Closed = true
                if dialog.Close then
                    pcall(dialog.Close, dialog)
                end
            end
        end
        table.clear(self._dialogs)
    end
    if self._loadingOverlayHandle then
        pcall(function()
            self._loadingOverlayHandle:Close()
        end)
        self._loadingOverlayHandle = nil
    end
    if self._keybindOverlayRowMaid then
        self._keybindOverlayRowMaid:Destroy()
        self._keybindOverlayRowMaid = nil
    end
    if self._keybindOverlayMaid then
        self._keybindOverlayMaid:Destroy()
        self._keybindOverlayMaid = nil
    end
    if self._keybindOverlay then
        local frame = self._keybindOverlay
        self._keybindOverlay = nil
        self._keybindOverlayRows = nil
        self._keybindOverlayCount = nil
        self._keybindOverlayMore = nil
        if frame and frame.Parent then
            frame:Destroy()
        end
    end
    if self._watermark then
        local wm = self._watermark
        self._watermark = nil
        if wm.Close then
            pcall(wm.Close, wm)
        end
    end
    Library:_hideTooltip()
end

function Window:_initOverlayShortcuts()
    local win = self
    local lib = Library
    if not win._commands then
        win._commands = {}
        win._commandOrder = {}
    end
    if win._root then
        win._maid:Add(win._root.MouseEnter:Connect(function()
            lib._activeWindow = win
        end))
    end
    -- Ctrl+K opens the command palette for the active window.
    win._maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if win.Destroyed or win._sequence ~= "ready" or win._capturingKeybind ~= nil then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.Keyboard then
            return
        end
        -- Escape clears an active search while the search box holds focus.
        if input.KeyCode == Enum.KeyCode.Escape then
            local box = win._searchBox
            if box and box:IsFocused() then
                win:_clearSearchBox()
                win:_applySearch("")
                pcall(function()
                    box:ReleaseFocus()
                end)
            end
            return
        end
        if input.KeyCode ~= Enum.KeyCode.K and input.KeyCode ~= Enum.KeyCode.F then
            return
        end
        local ctrl = false
        pcall(function()
            ctrl = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
        end)
        if not ctrl then
            return
        end
        local active = lib._activeWindow
        if active == nil or active.Destroyed then
            active = win
        end
        if active ~= win and #lib._windows > 1 then
            return
        end
        if input.KeyCode == Enum.KeyCode.F then
            if win._searchShortcut ~= false then
                win:FocusSearch()
            end
            return
        end
        win:ToggleCommandPalette()
    end))
end

--==================================================================================
-- Window creation — frame, topbar, sidebar, page stack, favorites/search grids,
-- floating layer, mini bar, settings shell. Key gate + settings UI follow.
--==================================================================================

function Library:CreateWindow(options: WindowOptions?)
    options = options or {}
    local lib = self
    lib._destroyed = false
    lib.Destroyed = false

    local name = tostring(options.Name or "Rayfield")
    local icon = options.Icon or "zap"
    local loadingTitle = tostring(options.LoadingTitle or name)
    local loadingSubtitle = tostring(options.LoadingSubtitle or "OllieUI")
    local toggleKey = options.ToggleKeybind
    if typeof(toggleKey) ~= "EnumItem" or toggleKey.EnumType ~= Enum.KeyCode then
        toggleKey = Enum.KeyCode.RightShift
    end
    if options.SecureMode ~= nil then
        lib.SecureMode = options.SecureMode == true
    end
    if options.Theme ~= nil then
        lib:ChangeTheme(options.Theme)
    end

    local configOpts = options.ConfigurationSaving
    if type(configOpts) == "table" then
        lib._config.Enabled = configOpts.Enabled == true
        lib._config.FolderName = type(configOpts.FolderName) == "string" and configOpts.FolderName ~= "" and configOpts.FolderName or DEFAULT_CONFIG_FOLDER
        lib._config.FileName = type(configOpts.FileName) == "string" and configOpts.FileName ~= "" and configOpts.FileName or DEFAULT_CONFIG_FILE
    end

    local gui = lib:_ensureGui()
    local root = nil
    local win

    local winMaid = Maid.new()
    local winObj: any = {
        Name = name,
        Options = options,
        Tabs = {},
        Elements = {},
        Flags = lib.Flags,
        ToggleKey = toggleKey,
        ActiveTab = nil,
        State = "regular",
        Destroyed = false,
        _destroyed = false,
        _gui = gui,
        _root = nil,
        _maid = winMaid,
        _elements = {},
        -- Stage 5C: per-window flag state (see Library:_setFlag).
        _flags = {},
        _elementsByFlag = {},
        _orders = {},
        _allTabs = {},
        _tabs = {},
        _settingsTab = nil,
        _mode = "tab",
        _searchQuery = "",
        _searchRaw = "",
        _searchToken = 0,
        _suppressSearch = false,
        _favorites = {},
        _favoriteSet = {},
        _floatingPos = {},
        _panels = {},
        _floatZ = 200,
        _cards = {},
        _cardsById = {},
        _subsById = {},
        _tabById = {},
        _ids = {},
        _pageIds = {},
        _corners = {},
        _highlightStrokes = {},
        _sequence = "boot",
        _prevState = "regular",
        _config = lib._config,
        _lastUserTab = nil,
        -- Stage 4B overlay state
        _commands = nil,
        _commandOrder = nil,
        _dialogs = {},
        _palette = nil,
        _contextMenu = nil,
        _loadingOverlayHandle = nil,
        _keybindOverlay = nil,
        _keybindOverlayOn = false,
        _keybindOverlayMaid = nil,
        _keybindOverlayRows = nil,
        _keybindOverlayCount = nil,
        _keybindOverlayMore = nil,
        _keybindOverlayToggle = nil,
        _watermark = nil,
        _modalZ = 20,
        -- Stage 4C navigation + search state
        _sidebar = nil,
        _navIndicator = nil,
        _navIndicatorY = nil,
        _tabsFilterBox = nil,
        _tabsFilter = "",
        _sidebarFilterOpt = options.SidebarFilter == true,
        _tabSections = {},
        _currentSection = nil,
        _searchIndex = nil,
        _searchIndexDirty = true,
        _searchExpanded = {},
        _searchShortcut = options.SearchShortcut ~= false,
        _pillDrag = nil,
        -- No-op defaults; post-build stages override these when the matching
        -- chrome exists. Window creation with SettingsTab=false stays safe.
        _paintSettingsGear = function() end,
        _paintFavoritesButton = function() end,
    }
    win = setmetatable(winObj, Window)
    -- One shared pointer dispatcher per window (Stage 5A): drag surfaces register
    -- only while a pointer is down, so idle cost is zero global listeners.
    win._pointer = createPointerController(win)

    function win:_new(className: string, props: { [string]: any }?, parent: Instance?)
        return lib:_new(className, props, parent)
    end

    function win:_bind(obj: Instance, prop: string, key: string)
        return lib:_bindTheme(obj, prop, key, winMaid)
    end

    function win:_listen(fn)
        return lib:_listenTheme(winMaid, fn)
    end

    function win:_stroke(parent: Instance, thickness: number?)
        local s = lib:_new("UIStroke", {
            Thickness = thickness or 1,
            Color = lib._theme.Stroke,
            Transparency = lib._theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, parent)
        win:_bind(s, "Color", "Stroke")
        win:_bind(s, "Transparency", "StrokeTransparency")
        return s
    end

    -- Every corner registers here so the live radius slider can rescale the whole UI.
    function win:_corner(parent: Instance, radius: number?)
        local base = radius or R_CARD
        local c = lib:_new("UICorner", { CornerRadius = UDim.new(0, base) }, parent)
        local scale = (tonumber(lib._theme.Radius) or 8) / 8
        c.CornerRadius = UDim.new(0, math.clamp(math.floor(base * scale + 0.5), 0, 28))
        win._corners[c] = { base = base }
        return c
    end

    function win:_order(parent: Instance): number
        local n = (win._orders[parent] or 0) + 1
        win._orders[parent] = n
        return n
    end

    function win:_notifyChanged()
        if not lib._loadingConfig then
            lib:_scheduleSave(win)
        end
    end

    table.insert(lib._windows, win)
    -- Primary window keeps the legacy Library.Flags alias; extra windows get
    -- their own flag table so equal flag names never collide (Stage 5C, R9).
    if lib:_isPrimaryWindow(win) then
        win.Flags = lib.Flags
    else
        win.Flags = win._flags
    end

    local theme = lib._theme
    local viewport = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local availW = math.max(160, viewport.X - WINDOW_MARGIN * 2)
    local availH = math.max(160, viewport.Y - WINDOW_MARGIN * 2)
    local startW = math.min(WINDOW_WIDTH, availW)
    local startH = math.min(WINDOW_HEIGHT, availH)
    local startX = math.max(0, math.floor((viewport.X - startW) / 2))
    local startY = math.max(0, math.floor((viewport.Y - startH) / 2))

    local loading = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Visible = false,
        Active = true,
        ZIndex = 100,
    }, gui)
    win._loadingFrame = loading
    win:_bind(loading, "BackgroundColor3", "Background")

    local loadingGroup = win:_new("CanvasGroup", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        GroupTransparency = 0,
        ZIndex = 101,
    }, loading)

    local loadCard = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(360, 240),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 102,
    }, loadingGroup)
    win:_corner(loadCard, R_SHEET)
    win:_stroke(loadCard, 1)
    win:_bind(loadCard, "BackgroundColor3", "Elevated")
    local loadShadow = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 5),
        Size = UDim2.fromOffset(360, 240),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.6,
        BorderSizePixel = 0,
        ZIndex = 101,
    }, loadingGroup)
    win:_corner(loadShadow, R_SHEET)
    win:_bind(loadShadow, "BackgroundColor3", "Shadow")
    local loadIconBox = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0, 24),
        Size = UDim2.fromOffset(60, 60),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 103,
    }, loadCard)
    win:_corner(loadIconBox, R_SHEET)
    win:_stroke(loadIconBox)
    win:_bind(loadIconBox, "BackgroundColor3", "Interactive")
    local loadLogo, loadLogoIsText, loadLogoTintKey = createIcon(lib, loadIconBox, icon or "zap", 28, {
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = 104,
    })
    if loadLogoIsText then
        win:_bind(loadLogo, "TextColor3", "Accent")
    elseif loadLogoTintKey ~= nil then
        win:_bind(loadLogo, "ImageColor3", "Accent")
    end

    local loadTitle = win:_new("TextLabel", {
        Position = UDim2.new(0, 0, 0, 86),
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        Text = loadingTitle,
        Font = FONT_BOLD,
        TextSize = 21,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 103,
    }, loadCard)
    win:_bind(loadTitle, "TextColor3", "Text")

    local loadSub = win:_new("TextLabel", {
        Position = UDim2.new(0, 0, 0, 114),
        Size = UDim2.new(1, 0, 0, 18),
        BackgroundTransparency = 1,
        Text = loadingSubtitle,
        Font = FONT,
        TextSize = 13,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 103,
    }, loadCard)
    win:_bind(loadSub, "TextColor3", "SubText")

    local loadTrack = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 1, -18),
        Size = UDim2.fromOffset(160, 4),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ZIndex = 103,
    }, loadCard)
    win:_corner(loadTrack, 2)
    win:_bind(loadTrack, "BackgroundColor3", "Interactive")

    local loadFill = win:_new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 104,
    }, loadTrack)
    win:_corner(loadFill, 2)
    win:_bind(loadFill, "BackgroundColor3", "Accent")

    --==================================================================
    -- Main root + panel
    --==================================================================
    root = win:_new("Frame", {
        Name = name,
        Size = UDim2.fromOffset(startW, startH),
        Position = UDim2.fromOffset(startX, startY),
        AnchorPoint = Vector2.new(0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 10,
    }, gui)
    win._root = root
    win._rootScale = win:_new("UIScale", { Scale = 0.96 }, root)

    local shadow = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 8),
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.66,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, root)
    win:_corner(shadow, R_PANEL)
    win:_bind(shadow, "BackgroundColor3", "Shadow")
    win:_listen(function()
        local current = lib._theme
        local light = (current.Background.R * 0.299 + current.Background.G * 0.587 + current.Background.B * 0.114) > 0.6
        shadow.BackgroundTransparency = light and 0.84 or 0.66
    end)

    local panel = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 2,
    }, root)
    win:_corner(panel, R_PANEL)
    win:_stroke(panel, 1)
    win:_bind(panel, "BackgroundColor3", "Background")
    win:_bind(panel, "BackgroundTransparency", "WindowTransparency")
    win._panel = panel

    -- Faint top wash: BackgroundAlt fading to transparent, clipped to the panel radius.
    local wash = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 170),
        BackgroundColor3 = theme.BackgroundAlt or theme.Background,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 2,
    }, panel)
    win:_corner(wash, R_PANEL)
    win:_bind(wash, "BackgroundColor3", "BackgroundAlt")
    win:_new("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.74),
            NumberSequenceKeypoint.new(0.5, 0.9),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, wash)

    --==================================================================
    -- Global topbar: brand, subtitle, search, window controls
    --==================================================================
    local topbar = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, TOPBAR_HEIGHT),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, panel)

    local logoIcon, logoIsText, logoTintKey = createIcon(lib, topbar, icon or "zap", 20, {
        Position = UDim2.fromOffset(27, 26),
        ZIndex = 6,
    })
    if logoIsText then
        win:_bind(logoIcon, "TextColor3", "Accent")
    elseif logoTintKey ~= nil then
        win:_bind(logoIcon, "ImageColor3", "Accent")
    end

    local nameLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(48, 8),
        Size = UDim2.new(1, -360, 0, 20),
        BackgroundTransparency = 1,
        Text = name,
        Font = FONT_BOLD,
        TextSize = 15,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, topbar)
    win:_bind(nameLabel, "TextColor3", "Text")

    local subtitleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(48, 27),
        Size = UDim2.new(1, -360, 0, 14),
        BackgroundTransparency = 1,
        Text = tostring(options.Subtitle or "OllieUI"),
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, topbar)
    win:_bind(subtitleLabel, "TextColor3", "SubText")

    local topbarLine = win:_new("Frame", {
        Position = UDim2.fromOffset(12, TOPBAR_HEIGHT - 1),
        Size = UDim2.new(1, -24, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.08,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, topbar)
    win:_bind(topbarLine, "BackgroundColor3", "Stroke")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.1, 0),
            NumberSequenceKeypoint.new(0.9, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, topbarLine)

    local searchBox = win:_new("TextBox", {
        Position = UDim2.new(1, -284, 0, 12),
        Size = UDim2.fromOffset(190, 28),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Search features",
        PlaceholderColor3 = theme.SubText,
        TextColor3 = theme.Text,
        Font = FONT,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        ZIndex = 5,
    }, topbar)
    win:_corner(searchBox, R_CHIP)
    local searchStroke = win:_stroke(searchBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 28),
        PaddingRight = UDim.new(0, 26),
    }, searchBox)
    win:_bind(searchBox, "BackgroundColor3", "Elevated")
    win:_bind(searchBox, "TextColor3", "Text")
    win:_bind(searchBox, "PlaceholderColor3", "SubText")

    local searchIcon, searchIconIsText, searchIconTintKey = createIcon(lib, topbar, "search", 13, {
        Position = UDim2.new(1, -269, 0, 26),
        ZIndex = 6,
    })
    local searchIconTintable = searchIconIsText or searchIconTintKey ~= nil
    win._searchBox = searchBox

    local clearSearch = win:_new("TextButton", {
        Position = UDim2.new(1, -118, 0, 17),
        Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = theme.Interactive,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Visible = false,
        ZIndex = 6,
    }, topbar)
    win:_corner(clearSearch, R_MICRO)
    win:_bind(clearSearch, "BackgroundColor3", "Interactive")
    local clearIcon, clearIsText, clearTintKey = createIcon(lib, clearSearch, "close", 9, {
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 7,
    })
    local clearTintable = clearIsText or clearTintKey ~= nil
    local function paintClearIcon(color: Color3)
        if not clearTintable then
            return
        end
        if clearIsText then
            clearIcon.TextColor3 = color
        else
            clearIcon.ImageColor3 = color
        end
    end
    paintClearIcon(theme.SubText)
    winMaid:Add(clearSearch.MouseEnter:Connect(function()
        clearSearch.BackgroundTransparency = 0.35
        paintClearIcon(lib._theme.Text)
    end))
    winMaid:Add(clearSearch.MouseLeave:Connect(function()
        clearSearch.BackgroundTransparency = 1
        paintClearIcon(lib._theme.SubText)
    end))
    winMaid:Add(clearSearch.MouseButton1Click:Connect(function()
        searchBox.Text = ""
    end))

    local searchFocused = false
    local function paintSearchStroke()
        local current = lib._theme
        searchStroke.Color = searchFocused and current.Accent or current.Stroke
        searchStroke.Transparency = searchFocused and 0.2 or current.StrokeTransparency
        if searchIconTintable then
            local tint = searchFocused and current.Accent or current.SubText
            if searchIconIsText then
                searchIcon.TextColor3 = tint
            else
                searchIcon.ImageColor3 = tint
            end
        end
        paintClearIcon(current.SubText)
    end
    win:_listen(paintSearchStroke)
    winMaid:Add(searchBox.Focused:Connect(function()
        searchFocused = true
        paintSearchStroke()
    end))
    winMaid:Add(searchBox.FocusLost:Connect(function()
        searchFocused = false
        paintSearchStroke()
    end))
    winMaid:Add(searchBox:GetPropertyChangedSignal("Text"):Connect(function()
        clearSearch.Visible = searchBox.Text ~= ""
        if win._suppressSearch then
            return
        end
        local text = searchBox.Text
        if win._mode == "search" and text == win._searchRaw then
            return
        end
        win:_queueSearch(text)
    end))

    -- Window controls: flat 28px tiles, wash on hover, red wash on close.
    local function iconButton(iconKey: string, xOffset: number, dangerHover: boolean?)
        local btn = win:_new("TextButton", {
            Position = UDim2.new(1, xOffset, 0, 12),
            Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = theme.Interactive,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 6,
        }, topbar)
        win:_corner(btn, R_CHIP)
        win:_bind(btn, "BackgroundColor3", "Interactive")
        local iconObj, iconIsText, iconTintKey = createIcon(lib, btn, iconKey, 14, {
            Position = UDim2.fromScale(0.5, 0.5),
            ZIndex = 7,
        })
        local iconTintable = iconIsText or iconTintKey ~= nil
        local hovered = false
        local function paintIcon(color: Color3)
            if not iconTintable then
                return
            end
            if iconIsText then
                iconObj.TextColor3 = color
            else
                iconObj.ImageColor3 = color
            end
        end
        local function paint()
            local current = lib._theme
            if hovered and dangerHover then
                btn.BackgroundColor3 = current.Danger
                btn.BackgroundTransparency = 0.82
                paintIcon(current.Danger)
            else
                btn.BackgroundColor3 = current.Interactive
                btn.BackgroundTransparency = hovered and 0.3 or 1
                paintIcon(hovered and current.Text or current.SubText)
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

    local minBtn = iconButton("minimize", -74)
    winMaid:Add(minBtn.MouseButton1Click:Connect(function()
        win:Minimize()
    end))

    local closeBtn = iconButton("close", -42, true)
    winMaid:Add(closeBtn.MouseButton1Click:Connect(function()
        -- Close hides the main window; floating panels stay on screen.
        win:Hide()
    end))

    --==================================================================
    -- Sidebar: nav group label, tab list, profile footer
    --==================================================================
    local sidebar = win:_new("Frame", {
        Position = UDim2.fromOffset(0, TOPBAR_HEIGHT),
        Size = UDim2.new(0, SIDEBAR_WIDTH, 1, -TOPBAR_HEIGHT),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, panel)

    local sidebarEdge = win:_new("Frame", {
        Position = UDim2.new(0, SIDEBAR_WIDTH, 0, TOPBAR_HEIGHT + 12),
        Size = UDim2.new(0, 1, 1, -(TOPBAR_HEIGHT + 24)),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.1,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)
    win:_bind(sidebarEdge, "BackgroundColor3", "Stroke")
    win:_new("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.12, 0),
            NumberSequenceKeypoint.new(0.88, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, sidebarEdge)

    local sbHeader = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 6),
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 4,
    }, sidebar)
    local sbGroupLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(16, 0),
        Size = UDim2.new(1, -24, 1, 0),
        BackgroundTransparency = 1,
        Text = "NAVIGATION",
        Font = FONT_BOLD,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 5,
    }, sbHeader)
    win:_bind(sbGroupLabel, "TextColor3", "SubText")

    local filterBox = win:_new("TextBox", {
        Name = "TabFilter",
        Position = UDim2.fromOffset(8, 34),
        Size = UDim2.new(1, -16, 0, 26),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Filter tabs",
        PlaceholderColor3 = theme.SubText,
        TextColor3 = theme.Text,
        Font = FONT,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        Visible = false,
        ZIndex = 5,
    }, sidebar)
    win:_corner(filterBox, R_CHIP)
    win:_stroke(filterBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 8),
    }, filterBox)
    win:_bind(filterBox, "BackgroundColor3", "Elevated")
    win:_bind(filterBox, "TextColor3", "Text")
    win:_bind(filterBox, "PlaceholderColor3", "SubText")
    win._tabsFilterBox = filterBox
    win._sidebar = sidebar
    winMaid:Add(filterBox:GetPropertyChangedSignal("Text"):Connect(function()
        win._tabsFilter = filterBox.Text
        if type(win._applySidebarFilter) == "function" then
            win:_applySidebarFilter(filterBox.Text)
        end
    end))

    local tabsScroll = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(8, 34),
        Size = UDim2.new(1, -16, 1, -34 - 84),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.Interactive,
        ClipsDescendants = true,
        ZIndex = 4,
    }, sidebar)
    win:_bind(tabsScroll, "ScrollBarImageColor3", "Interactive")
    win._tabsScroll = tabsScroll
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 3),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, tabsScroll)
    winMaid:Add(tabsScroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
        if type(win._updateNavIndicator) == "function" then
            win:_updateNavIndicator(true)
        end
    end))

    local navIndicator = win:_new("Frame", {
        Name = "NavIndicator",
        Position = UDim2.fromOffset(5, 46),
        Size = UDim2.fromOffset(3, 16),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 6,
    }, sidebar)
    win:_corner(navIndicator, R_MICRO)
    win:_bind(navIndicator, "BackgroundColor3", "Accent")
    win._navIndicator = navIndicator

    local footer = win:_new("Frame", {
        Position = UDim2.new(0, 0, 1, -80),
        Size = UDim2.new(1, 0, 0, 80),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, sidebar)
    local footerLine = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.08,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, footer)
    win:_bind(footerLine, "BackgroundColor3", "Stroke")

    local localPlayer = Players.LocalPlayer
    local avatar = win:_new("Frame", {
        Position = UDim2.fromOffset(12, 24),
        Size = UDim2.fromOffset(32, 32),
        BackgroundColor3 = theme.Interactive,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 5,
    }, footer)
    win:_corner(avatar, 99)
    win:_stroke(avatar, 1)
    win:_bind(avatar, "BackgroundColor3", "Interactive")
    local avatarFallback, avatarFallbackIsText, avatarFallbackTintKey = createIcon(lib, avatar, "user", 14, {
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 6,
    })
    if avatarFallbackIsText then
        win:_bind(avatarFallback, "TextColor3", "SubText")
    elseif avatarFallbackTintKey ~= nil then
        win:_bind(avatarFallback, "ImageColor3", "SubText")
    end
    if localPlayer then
        task.spawn(function()
            local ok, content = pcall(function()
                return Players:GetUserThumbnailAsync(localPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
            end)
            if ok and type(content) == "string" and content ~= "" and not win.Destroyed and avatar.Parent then
                local picture = lib:_new("ImageLabel", {
                    Size = UDim2.fromScale(1, 1),
                    BackgroundTransparency = 1,
                    BorderSizePixel = 0,
                    Image = content,
                    ScaleType = Enum.ScaleType.Crop,
                    ZIndex = 7,
                }, avatar)
                if avatarFallback.Parent then
                    avatarFallback.Visible = false
                end
                winMaid:Add(picture)
            end
        end)
    end

    local profileName = win:_new("TextLabel", {
        Position = UDim2.fromOffset(50, 22),
        Size = UDim2.new(1, -88, 0, 16),
        BackgroundTransparency = 1,
        Text = localPlayer and tostring(localPlayer.DisplayName or localPlayer.Name) or "Player",
        Font = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, footer)
    win:_bind(profileName, "TextColor3", "Text")
    local profileHandle = win:_new("TextLabel", {
        Position = UDim2.fromOffset(50, 38),
        Size = UDim2.new(1, -88, 0, 13),
        BackgroundTransparency = 1,
        Text = localPlayer and ("@" .. tostring(localPlayer.Name)) or "@player",
        Font = FONT,
        TextSize = 10,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, footer)
    win:_bind(profileHandle, "TextColor3", "SubText")

    --==================================================================
    -- Content area: page header + scrolling pages
    --==================================================================
    local tabTitle = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 20, TOPBAR_HEIGHT + 10),
        Size = UDim2.new(0, 320, 0, 22),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT_BOLD,
        TextSize = 16,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, panel)
    win:_bind(tabTitle, "TextColor3", "Text")
    win._tabTitleLabel = tabTitle

    local tabCaption = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 20, TOPBAR_HEIGHT + 31),
        Size = UDim2.new(0, 320, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    }, panel)
    win:_bind(tabCaption, "TextColor3", "SubText")
    win._tabCaptionLabel = tabCaption

    local pageLine = win:_new("Frame", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 20, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT - 1),
        Size = UDim2.new(1, -(SIDEBAR_WIDTH + 40), 0, 1),
        BackgroundColor3 = theme.Stroke,
        BackgroundTransparency = theme.StrokeTransparency + 0.1,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)
    win:_bind(pageLine, "BackgroundColor3", "Stroke")

    local pagesHolder = win:_new("Frame", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT),
        Size = UDim2.new(1, -SIDEBAR_WIDTH, 1, -(TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        ZIndex = 4,
    }, panel)
    win._pagesHolder = pagesHolder

    --==================================================================
    -- Responsive chrome (Stage 5B): compact sidebar rail under COMPACT_WIDTH,
    -- compact topbar on narrow windows, plus viewport fit / position clamp.
    --==================================================================
    win._sidebarWidth = SIDEBAR_WIDTH
    win._compactSidebar = false
    win._compactTopbar = false
    win._userSized = false

    function win:_viewportSize(): Vector2
        local cam = workspace.CurrentCamera
        if cam then
            return cam.ViewportSize
        end
        return Vector2.new(1920, 1080)
    end

    function win:_applyResponsive()
        if win.Destroyed or not root then
            return
        end
        local w = root.Size.X.Offset
        if w <= 0 then
            w = WINDOW_WIDTH
        end
        local compact = w < COMPACT_WIDTH
        local sw = compact and SIDEBAR_COMPACT_WIDTH or SIDEBAR_WIDTH
        win._compactSidebar = compact
        win._sidebarWidth = sw

        sidebar.Size = UDim2.new(0, sw, 1, -TOPBAR_HEIGHT)
        sidebarEdge.Position = UDim2.new(0, sw, 0, TOPBAR_HEIGHT + 12)
        sbGroupLabel.Visible = not compact
        profileName.Visible = not compact
        profileHandle.Visible = not compact
        avatar.Position = UDim2.fromOffset(12, compact and 10 or 24)
        if win._settingsGear then
            local gear = win._settingsGear.button
            if compact then
                gear.AnchorPoint = Vector2.new(0.5, 0.5)
                gear.Position = UDim2.new(0.5, 0, 0, 62)
            else
                gear.AnchorPoint = Vector2.new(1, 0.5)
                gear.Position = UDim2.new(1, -8, 0, 40)
            end
        end

        local contentX = sw + 20
        local contentW = -(contentX + 20)
        tabTitle.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + 10)
        tabTitle.Size = UDim2.new(1, contentW, 0, 22)
        tabCaption.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + 31)
        tabCaption.Size = UDim2.new(1, contentW, 0, 14)
        pageLine.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT - 1)
        pageLine.Size = UDim2.new(1, contentW, 0, 1)
        pagesHolder.Position = UDim2.fromOffset(sw, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)
        pagesHolder.Size = UDim2.new(1, -sw, 1, -(TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT))

        local rowH = compact and 40 or METRICS.SidebarRow
        local iconY = compact and 20 or 17
        for _, tab in ipairs(win._tabs) do
            local btn = tab._sidebarButton
            if btn and btn.Parent then
                btn.Size = UDim2.new(1, 0, 0, rowH)
                if tab._sidebarIcon then
                    tab._sidebarIcon.Position = UDim2.fromOffset(20, iconY)
                end
                if tab._sidebarLabel then
                    tab._sidebarLabel.Visible = not compact
                end
            end
        end
        if win._favButton then
            win._favButton.Size = UDim2.new(1, 0, 0, rowH)
            if win._favIcon then
                win._favIcon.Position = UDim2.fromOffset(20, iconY)
            end
        end
        if win._favLabel then
            win._favLabel.Visible = not compact
        end

        local compactTop = w < 460
        win._compactTopbar = compactTop
        logoIcon.Visible = not compactTop
        nameLabel.Visible = not compactTop
        subtitleLabel.Visible = not compactTop
        if compactTop then
            searchBox.Position = UDim2.fromOffset(12, 12)
            searchBox.Size = UDim2.new(1, -96, 0, METRICS.SearchHeight)
            searchIcon.Position = UDim2.fromOffset(27, 26)
            clearSearch.Position = UDim2.new(1, -106, 0, 17)
        else
            searchBox.Position = UDim2.new(1, -284, 0, 12)
            searchBox.Size = UDim2.fromOffset(METRICS.SearchWidth, METRICS.SearchHeight)
            searchIcon.Position = UDim2.new(1, -269, 0, 26)
            clearSearch.Position = UDim2.new(1, -118, 0, 17)
        end
        if win._tbDrag then
            local dragW = compactTop and 0 or math.max(0, w - 284 - 12)
            win._tbDrag.Size = UDim2.new(0, dragW, 0, TOPBAR_HEIGHT)
        end

        if type(win._refreshSidebarFilter) == "function" then
            win:_refreshSidebarFilter()
        end
        if type(win._relayoutHome) == "function" then
            win:_relayoutHome()
        end
        if type(win._updateNavIndicator) == "function" then
            win:_updateNavIndicator(true)
        end
    end

    function win:_fitToViewport(center: boolean?)
        if win.Destroyed or not root then
            return
        end
        local vp = win:_viewportSize()
        local maxW = math.max(160, vp.X - WINDOW_MARGIN * 2)
        local maxH = math.max(160, vp.Y - WINDOW_MARGIN * 2)
        local minW = math.min(WINDOW_FIT_MIN_WIDTH, maxW)
        local minH = math.min(WINDOW_FIT_MIN_HEIGHT, maxH)
        local w, h
        if win._userSized and not center then
            local cur = root.Size
            w = math.clamp(cur.X.Offset, minW, math.min(2400, maxW))
            h = math.clamp(cur.Y.Offset, minH, math.min(1600, maxH))
        else
            w = math.clamp(math.min(WINDOW_WIDTH, maxW), minW, math.min(2400, maxW))
            h = math.clamp(math.min(WINDOW_HEIGHT, maxH), minH, math.min(1600, maxH))
        end
        root.Size = UDim2.fromOffset(w, h)
        local limX = math.max(0, vp.X - w)
        local limY = math.max(0, vp.Y - h)
        local px = root.Position.X.Offset
        local py = root.Position.Y.Offset
        if center then
            px = math.floor(limX / 2)
            py = math.floor(limY / 2)
        else
            px = math.clamp(px, 0, limX)
            py = math.clamp(py, 0, limY)
        end
        root.Position = UDim2.fromOffset(px, py)
        win:_applyResponsive()
        -- R13: resizing or a viewport change re-clamps every open floating panel.
        if type(win._panels) == "table" then
            for _, p in pairs(win._panels) do
                if p and not p._destroyed and type(p.ClampToViewport) == "function" then
                    p:ClampToViewport(false)
                end
            end
        end
    end

    win:_applyResponsive()

    local function bindViewportSize(cam)
        if win._viewportConn then
            pcall(function()
                win._viewportConn:Disconnect()
            end)
            win._viewportConn = nil
        end
        if cam then
            win._viewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
                if not win.Destroyed then
                    win:_fitToViewport(false)
                end
            end)
            winMaid:Add(win._viewportConn)
        end
    end
    bindViewportSize(workspace.CurrentCamera)
    winMaid:Add(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        bindViewportSize(workspace.CurrentCamera)
        if not win.Destroyed then
            win:_fitToViewport(false)
        end
    end))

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

    local function startLoading()
        if win.Destroyed then
            return
        end
        win._sequence = "loading"
        loading.Visible = true
        loading.BackgroundTransparency = 0
        loadingGroup.GroupTransparency = 0
        loadFill.Size = UDim2.new(0, 0, 1, 0)

        task.defer(function()
            if win.Destroyed then
                return
            end
            local barTween = TweenService:Create(
                loadFill,
                TweenInfo.new(1.25, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
                { Size = UDim2.new(1, 0, 1, 0) }
            )
            winMaid:Add(barTween)
            barTween:Play()
            task.delay(1.45, function()
                if win.Destroyed then
                    return
                end
                local fadeBg = TweenService:Create(
                    loading,
                    TweenInfo.new(0.35, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                    { BackgroundTransparency = 1 }
                )
                local fadeGroup = TweenService:Create(
                    loadingGroup,
                    TweenInfo.new(0.35, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                    { GroupTransparency = 1 }
                )
                winMaid:Add(fadeBg)
                winMaid:Add(fadeGroup)
                fadeBg:Play()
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

    local function buildKeyOverlay(): Frame
        local overlay = win:_new("Frame", {
            Size = UDim2.fromScale(1, 1),
            BackgroundColor3 = theme.Background,
            BackgroundTransparency = 0.72,
            BorderSizePixel = 0,
            Active = true,
            ZIndex = 200,
        }, gui)
        win:_bind(overlay, "BackgroundColor3", "Background")
        winMaid:Add(overlay)

        local cardShadow = win:_new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 5),
            Size = UDim2.fromOffset(380, 304),
            BackgroundColor3 = theme.Shadow,
            BackgroundTransparency = 0.6,
            BorderSizePixel = 0,
            ZIndex = 200,
        }, overlay)
        win:_corner(cardShadow, R_SHEET)
        win:_bind(cardShadow, "BackgroundColor3", "Shadow")

        local card = win:_new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.fromOffset(380, 304),
            BackgroundColor3 = theme.Elevated,
            BorderSizePixel = 0,
            ZIndex = 201,
        }, overlay)
        win:_corner(card, R_SHEET)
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
            Font = FONT_BOLD,
            TextSize = 18,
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
            Font = FONT,
            TextSize = 13,
            TextColor3 = theme.SubText,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 202,
        }, card)
        win:_bind(kSub, "TextColor3", "SubText")

        local keyBox = win:_new("TextBox", {
            Position = UDim2.new(0, 40, 0, 126),
            Size = UDim2.new(1, -80, 0, 36),
            BackgroundColor3 = theme.Input,
            BorderSizePixel = 0,
            Text = "",
            PlaceholderText = "Paste key",
            PlaceholderColor3 = theme.SubText,
            TextColor3 = theme.Text,
            Font = FONT_CODE,
            TextSize = 13,
            ClearTextOnFocus = false,
            ZIndex = 202,
        }, card)
        win:_corner(keyBox, R_CHIP)
        local keyStroke = win:_stroke(keyBox, 1)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 10),
            PaddingRight = UDim.new(0, 10),
        }, keyBox)
        win:_bind(keyBox, "BackgroundColor3", "Input")
        win:_bind(keyBox, "TextColor3", "Text")
        win:_bind(keyBox, "PlaceholderColor3", "SubText")

        local keyFocused = false
        local function paintKeyStroke()
            local current = lib._theme
            keyBox.BackgroundColor3 = keyFocused and current.Input:Lerp(current.Elevated, 0.5) or current.Input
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
            Font = FONT,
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
            Font = FONT,
            TextSize = 11,
            TextColor3 = theme.SubText,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 202,
        }, card)
        win:_bind(noteLabel, "TextColor3", "SubText")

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
                Size = UDim2.new(0, 0, 0, 32),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = primary and theme.Accent or theme.Interactive,
                BorderSizePixel = 0,
                Text = text,
                Font = FONT_MED,
                TextSize = 13,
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
                win:_bind(btn, "BackgroundColor3", "Interactive")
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
        end
    end
    if type(keySettings.Key) == "table" then
        for _, candidate in ipairs(keySettings.Key) do
            addKey(candidate)
        end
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

                local function submit()
                    local entered = tostring(win._keyBox.Text or ""):match("^%s*(.-)%s*$") or ""
                    if entered == "" then
                        win._keySetFeedback("Enter a key first.", true)
                        return
                    end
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
                                { BackgroundTransparency = 1 }
                            )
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
                        if remoteConfigured and not fetchedRemote then
                            win._keySetFeedback("Could not fetch remote keys — check your connection.", true)
                        else
                            win._keySetFeedback("Invalid key — try again.", true)
                        end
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

    --==================================================================
    -- Settings tab content: Live Theme Editor, Configuration, Interface
    -- Built through the regular element factory so every control gets
    -- theme bindings, stroke hairlines and Maid cleanup for free.
    --==================================================================
    function win:_buildSettings()
        local settingsTab = win._settingsTab
        if not settingsTab then
            return
        end
        win.Config = ConfigManager.new(win)
        win._themeUI = {}
        win._configNameInput = { Value = "" }
        win._configSelected = nil
        win._themeSelected = lib._themeIsCustom and "Custom" or lib._themeName

        ------------------------------------------------------------------
        -- Theme Editor
        ------------------------------------------------------------------
        local themeCard = settingsTab:CreateCard("Theme Editor", { Collapsible = false })
        local ui = win._themeUI

        local initialPresets = lib:ListThemePresets()
        if lib._themeIsCustom and not table.find(initialPresets, "Custom") then
            table.insert(initialPresets, "Custom")
        end
        ui.dropdown = themeCard:CreateDropdown({
            Name = "Theme Preset",
            Options = initialPresets,
            CurrentOption = win._themeSelected,
            Callback = function(choice: string)
                win._themeSelected = choice
                if choice == "Custom" then
                    return
                end
                if lib:ApplyThemePreset(choice) then
                    win:_syncThemeUI()
                end
            end,
        })

        ui.accent = themeCard:CreateColorPicker({
            Name = "Accent",
            Color = lib._theme.Accent,
            Callback = function(color: Color3)
                win:_setThemeChannel("Accent", color)
            end,
        })
        ui.background = themeCard:CreateColorPicker({
            Name = "Background",
            Color = lib._theme.Background,
            Callback = function(color: Color3)
                win:_setThemeChannel("Background", color)
            end,
        })
        ui.surface = themeCard:CreateColorPicker({
            Name = "Surface",
            Color = lib._theme.Surface,
            Callback = function(color: Color3)
                win:_setThemeChannel("Surface", color)
            end,
        })
        ui.border = themeCard:CreateColorPicker({
            Name = "Border",
            Color = lib._theme.Stroke,
            Callback = function(color: Color3)
                win:_setThemeChannel("Border", color)
            end,
        })
        ui.text = themeCard:CreateColorPicker({
            Name = "Text",
            Color = lib._theme.Text,
            Callback = function(color: Color3)
                win:_setThemeChannel("Text", color)
            end,
        })
        ui.transparency = themeCard:CreateSlider({
            Name = "Window Transparency",
            Range = { 0, 0.6 },
            Increment = 0.01,
            CurrentValue = lib._theme.WindowTransparency,
            Suffix = "",
            Callback = function(value: number)
                win:_setThemeChannel("Transparency", value)
            end,
        })
        ui.radius = themeCard:CreateSlider({
            Name = "Corner Radius",
            Range = { 2, 18 },
            Increment = 1,
            CurrentValue = lib._theme.Radius,
            Suffix = "px",
            Callback = function(value: number)
                win:_setThemeChannel("Radius", value)
            end,
        })
        win._themeResetChannel = "Accent"
        ui.resetChannel = themeCard:CreateDropdown({
            Name = "Reset Channel",
            Options = { "Accent", "Background", "Surface", "Border", "Text", "Transparency", "Radius" },
            CurrentOption = "Accent",
            Callback = function(choice: string)
                win._themeResetChannel = choice
            end,
        })
        themeCard:CreateButton({
            Name = "Reset Selected Channel",
            Callback = function()
                local channel = win._themeResetChannel or "Accent"
                if lib:ResetThemeChannel(channel) then
                    lib:Notify({ Title = "Theme", Content = (`Reset {channel} to theme default`), Duration = 3 })
                    win:_syncThemeUI()
                else
                    lib:Notify({ Title = "Theme", Content = (`{channel} is already at its theme default`), Duration = 3 })
                end
            end,
        })
        ui.themeExportInput = themeCard:CreateInput({
            Name = "Theme JSON",
            PlaceholderText = "Export fills this; paste JSON here to import",
            Callback = function(_value: string) end,
        })
        themeCard:CreateButton({
            Name = "Export Theme",
            Callback = function()
                local json = lib:ExportTheme()
                if json == nil then
                    lib:Notify({ Title = "Theme", Content = "Failed to encode theme.", Duration = 4 })
                    return
                end
                if ui.themeExportInput and not ui.themeExportInput._destroyed and type(ui.themeExportInput._silentSet) == "function" then
                    ui.themeExportInput._silentSet(json)
                end
                if type(setclipboard) == "function" then
                    pcall(setclipboard, json)
                end
                lib:Notify({ Title = "Theme", Content = "Theme JSON copied to clipboard.", Duration = 3 })
            end,
        })
        themeCard:CreateButton({
            Name = "Import Theme",
            Style = "primary",
            Callback = function()
                local raw = ""
                if ui.themeExportInput and not ui.themeExportInput._destroyed and type(ui.themeExportInput.Get) == "function" then
                    raw = tostring(ui.themeExportInput:Get() or "")
                end
                local ok, msg = lib:ImportTheme(raw)
                lib:Notify({ Title = "Theme", Content = msg, Duration = ok and 3 or 5 })
                if ok then
                    win:_syncThemeUI()
                end
            end,
        })

        ui.presetInput = { Value = "" }
        ui.presetInputEl = themeCard:CreateInput({
            Name = "Preset Name",
            PlaceholderText = "e.g. Midnight",
            Callback = function(value: string)
                ui.presetInput.Value = value
            end,
        })
        themeCard:CreateButton({
            Name = "Save Preset",
            Style = "primary",
            Callback = function()
                local typed = ui.presetInput.Value
                if type(ui.presetInputEl.Get) == "function" then
                    local live = tostring(ui.presetInputEl:Get() or "")
                    if live ~= "" then
                        typed = live
                    end
                end
                typed = tostring(typed or ""):match("^%s*(.-)%s*$") or ""
                if typed == "" then
                    lib:Notify({ Title = "Theme", Content = "Type a preset name first.", Duration = 3 })
                    return
                end
                if lib:SaveThemePreset(typed) then
                    win._themeSelected = typed
                    lib:Notify({ Title = "Theme", Content = (`Saved preset "{typed}"`), Duration = 3 })
                    win:_syncThemeUI()
                end
            end,
        })
        themeCard:CreateButton({
            Name = "Delete Preset",
            Style = "danger",
            Callback = function()
                local selected = tostring(win._themeSelected or "")
                if selected == "" or lib._themePresets[selected] == nil then
                    lib:Notify({ Title = "Theme", Content = "Only saved custom presets can be deleted.", Duration = 3 })
                    return
                end
                if lib:DeleteThemePreset(selected) then
                    win._themeSelected = lib._themeIsCustom and "Custom" or lib._themeName
                    lib:Notify({ Title = "Theme", Content = (`Deleted preset "{selected}"`), Duration = 3 })
                    win:_syncThemeUI()
                end
            end,
        })
        themeCard:CreateButton({
            Name = "Reset Theme",
            Callback = function()
                lib:ResetTheme()
                win._themeSelected = lib._themeName
                win:_syncThemeUI()
            end,
        })
        themeCard:CreateParagraph({
            Content = "Changes apply live to every card, border and floating panel. Reset a single channel from the dropdown above, or export/import the whole theme as JSON. Saved presets live beside your configs in Config.json.",
        })

        ------------------------------------------------------------------
        -- Configuration
        ------------------------------------------------------------------
        local configCard = settingsTab:CreateCard("Configuration", { Collapsible = false })
        win._configInputEl = configCard:CreateInput({
            Name = "Config Name",
            PlaceholderText = "e.g. pvp",
            Callback = function(value: string)
                win._configNameInput.Value = value
            end,
        })
        win._configDropdown = configCard:CreateDropdown({
            Name = "Saved Configs",
            Options = lib:ListProfiles(),
            CurrentOption = lib:GetActiveProfile(),
            Callback = function(choice: string)
                win._configSelected = choice
                win:_setConfigNameText(choice)
            end,
        })
        configCard:CreateButton({
            Name = "Save Config",
            Style = "primary",
            Callback = function()
                win.Config:Save(win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Load Config",
            Callback = function()
                win.Config:Load(win._configSelected or win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Rename Config",
            Callback = function()
                win.Config:Rename(win._configSelected, win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Delete Config",
            Style = "danger",
            Callback = function()
                win.Config:Delete(win._configSelected or win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Set Autoload",
            Callback = function()
                win.Config:SetAutoload(win._configSelected or win:_currentConfigName())
            end,
        })
        configCard:CreateButton({
            Name = "Reload From Disk",
            Callback = function()
                win.Config:Refresh(true)
            end,
        })
        configCard:CreateToggle({
            Name = "Auto-Save",
            CurrentValue = lib._config.Enabled == true,
            Callback = function(state: boolean)
                lib._config.Enabled = state == true
                if state then
                    lib:_loadConfigStore()
                    if lib._profileActive == nil then
                        lib._profileActive = "default"
                    end
                    lib:_scheduleSave()
                else
                    lib._saveToken += 1
                end
                win:_syncConfigUI()
            end,
        })
        win._configExportEl = configCard:CreateInput({
            Name = "Config JSON",
            PlaceholderText = "Export fills this; paste JSON here to import",
            Callback = function(_value: string) end,
        })
        configCard:CreateButton({
            Name = "Export Config",
            Callback = function()
                local target = win._configSelected or win:_currentConfigName()
                local json = win.Config:Export(target)
                if json == nil then
                    lib:Notify({ Title = "Config Manager", Content = "Pick or name an existing config first.", Duration = 4 })
                    return
                end
                if win._configExportEl and not win._configExportEl._destroyed and type(win._configExportEl._silentSet) == "function" then
                    win._configExportEl._silentSet(json)
                end
                lib:Notify({ Title = "Config Manager", Content = (`Exported "{target}" and copied to clipboard.`), Duration = 3 })
            end,
        })
        configCard:CreateButton({
            Name = "Import Config",
            Style = "primary",
            Callback = function()
                local raw = ""
                if win._configExportEl and not win._configExportEl._destroyed and type(win._configExportEl.Get) == "function" then
                    raw = tostring(win._configExportEl:Get() or "")
                end
                local name = win:_currentConfigName()
                if name == "" then
                    name = win._configSelected or "imported"
                end
                local ok, msg = win.Config:Import(name, raw)
                lib:Notify({ Title = "Config Manager", Content = msg, Duration = ok and 3 or 5 })
                win:_refreshConfigList()
            end,
        })
        win._configStatusLabel = configCard:CreateParagraph({
            Content = "Active: none  ·  Autoload: off",
        })
        configCard:CreateParagraph({
            Content = "Profiles store flags, favorites, column layout, floating positions, collapsed cards, active tab, toggle key and theme overrides in Config.json.",
        })

        ------------------------------------------------------------------
        -- Interface
        ------------------------------------------------------------------
        local interfaceCard = settingsTab:CreateCard("Interface", { Collapsible = false })
        win._settingsKeybindElement = interfaceCard:CreateKeybind({
            Name = "Toggle UI Keybind",
            CurrentKeybind = win.ToggleKey,
            Callback = function(_down: boolean) end,
            OnKeyChanged = function(keyName: string)
                win:_applyToggleKeybindName(keyName)
            end,
        })
        win._keybindOverlayToggle = interfaceCard:CreateToggle({
            Name = "Keybind Overlay",
            Description = "Show the active keybind list in the corner of the screen",
            CurrentValue = win._keybindOverlayOn == true,
            Callback = function(state: boolean)
                win:SetKeybindOverlay(state == true)
            end,
        })
        interfaceCard:CreateParagraph({
            Title = "Shortcuts",
            Content = "Drag any card header to reorder or move it between columns. Star a card to pin it to Favorites. Use the pop-out button on a card header to detach it as a floating panel.",
        })
        interfaceCard:CreateParagraph({
            Content = "Search filters cards across every tab and sub-tab and outlines matching controls. Close hides the window and leaves floating panels on screen.",
        })

        win:_syncConfigUI()
    end

    --==================================================================
    -- Settings UI, config autoload, first tab on screen
    --==================================================================
    if win.Config == nil then
        win.Config = ConfigManager.new(win)
    end
    if win._settingsTab then
        win:_buildSettings()
    end
    win:_initThemeEditor()

    -- Theme presets and named profiles live in Config.json; read the store on
    -- every window so the editor lists them even when auto-save is off.
    lib:_loadConfigStore()
    if lib._config.Enabled and lib._profileAutoload ~= nil then
        lib:LoadConfiguration(true)
    end
    win:_syncThemeUI()
    win:_syncConfigUI()
    win._userSized = false
    win:_fitToViewport(true)

    if win.ActiveTab == nil then
        win:_showTab(win._firstTab or win._settingsTab)
    end
    if type(win._initOverlayShortcuts) == "function" then
        win:_initOverlayShortcuts()
    end

    return win
end

--==================================================================================
-- Window API: view switching, favorites, search, theme/config glue, lifecycle
--==================================================================================

--==================================================================================
-- Theme editor glue
--==================================================================================

function Window:_applyRadius()
    if self.Destroyed then
        return
    end
    local scale = (tonumber(Library._theme.Radius) or DEFAULT_STYLE.Radius) / DEFAULT_STYLE.Radius
    for corner, info in pairs(self._corners) do
        if corner and corner.Parent then
            corner.CornerRadius = UDim.new(0, math.clamp(math.floor(info.base * scale + 0.5), 0, 30))
        end
    end
end

function Window:_setThemeChannel(channel: string, value: any)
    local lib = Library
    -- Family roots only: the theme engine derives OnAccent, AccentAlt, SubText
    -- and the surface tiers from these, so one override keeps every step in sync.
    if channel == "Accent" then
        if typeof(value) == "Color3" then
            lib:SetThemeOverrides({ Accent = value })
        end
    elseif channel == "Background" then
        if typeof(value) == "Color3" then
            lib:SetThemeOverrides({ Background = value })
        end
    elseif channel == "Surface" then
        if typeof(value) == "Color3" then
            lib:SetThemeOverrides({ Surface = value })
        end
    elseif channel == "Border" then
        if typeof(value) == "Color3" then
            lib:SetThemeOverrides({ Stroke = value })
        end
    elseif channel == "Text" then
        if typeof(value) == "Color3" then
            lib:SetThemeOverrides({ Text = value })
        end
    elseif channel == "Transparency" then
        local n = tonumber(value)
        if n then
            lib:SetThemeOverrides({ WindowTransparency = n })
        end
    elseif channel == "Radius" then
        local n = tonumber(value)
        if n then
            lib:SetThemeOverrides({ Radius = n })
        end
    end
end

function Window:_initThemeEditor()
    local win = self
    local lib = Library
    win.ThemeEditor = {
        Get = function()
            return lib:GetThemeState()
        end,
        ListPresets = function()
            return lib:ListThemePresets()
        end,
        SetColor = function(_, channel: string, color: Color3)
            win:_setThemeChannel(tostring(channel or ""), color)
        end,
        SetTransparency = function(_, value: number)
            win:_setThemeChannel("Transparency", value)
        end,
        SetRadius = function(_, value: number)
            win:_setThemeChannel("Radius", value)
        end,
        ApplyPreset = function(_, name: string)
            local ok = lib:ApplyThemePreset(tostring(name or ""))
            if ok then
                win:_syncThemeUI()
            end
            return ok
        end,
        SavePreset = function(_, name: string)
            return lib:SaveThemePreset(name)
        end,
        DeletePreset = function(_, name: string)
            local ok = lib:DeleteThemePreset(name)
            if ok then
                win:_syncThemeUI()
            end
            return ok
        end,
        Reset = function()
            lib:ResetTheme()
            win:_syncThemeUI()
        end,
        ResetChannel = function(_, channel: string)
            local ok = lib:ResetThemeChannel(channel)
            if ok then
                win:_syncThemeUI()
            end
            return ok
        end,
        Export = function()
            return lib:ExportTheme()
        end,
        Import = function(_, json: string)
            local ok, msg = lib:ImportTheme(json)
            if ok then
                win:_syncThemeUI()
            end
            return ok, msg
        end,
    }
end

function Window:_syncThemeUI()
    if self.Destroyed then
        return
    end
    local lib = Library
    local ui = self._themeUI
    if not ui then
        return
    end
    local selected = lib._themeIsCustom and "Custom" or lib._themeName
    self._themeSelected = selected

    local dropdown = ui.dropdown
    if dropdown and not dropdown._destroyed and type(dropdown.SetOptions) == "function" then
        local options = lib:ListThemePresets()
        if lib._themeIsCustom and not table.find(options, "Custom") then
            table.insert(options, "Custom")
        end
        dropdown:SetOptions(options, selected)
    end

    -- Element _silentSet hooks are dot-call (raw value, no self) so config
    -- apply and UI sync pass exactly one argument.
    local function silent(el: any, value: any)
        if el and not el._destroyed and type(el._silentSet) == "function" then
            el._silentSet(value)
        end
    end
    local t = lib._theme
    silent(ui.accent, t.Accent)
    silent(ui.background, t.Background)
    silent(ui.surface, t.Surface)
    silent(ui.border, t.Stroke)
    silent(ui.text, t.Text)
    silent(ui.transparency, t.WindowTransparency)
    silent(ui.radius, t.Radius)

    if self._mode == "search" and self._searchQuery ~= "" then
        self:_refreshSearchHighlights()
    end
end

--==================================================================================
-- Configuration panel glue
--==================================================================================

function Window:_currentConfigName(): string
    local live = ""
    local el = self._configInputEl
    if el and not el._destroyed and type(el.Get) == "function" then
        live = tostring(el:Get() or "")
    end
    if live == "" and self._configNameInput then
        live = tostring(self._configNameInput.Value or "")
    end
    return live:match("^%s*(.-)%s*$") or ""
end

function Window:_setConfigNameText(text: any)
    local clean = tostring(text or "")
    if self._configNameInput then
        self._configNameInput.Value = clean
    end
    local el = self._configInputEl
    if el and not el._destroyed and type(el._silentSet) == "function" then
        el._silentSet(clean)
    end
end

function Window:_refreshConfigList()
    local lib = Library
    local dropdown = self._configDropdown
    if dropdown and not dropdown._destroyed and type(dropdown.SetOptions) == "function" then
        dropdown:SetOptions(lib:ListProfiles(), lib:GetActiveProfile() or self._configSelected)
    end
end

function Window:_syncConfigUI()
    if self.Destroyed then
        return
    end
    local lib = Library
    self:_refreshConfigList()
    local label = self._configStatusLabel
    if label and not label._destroyed and type(label.Set) == "function" then
        local active = lib:GetActiveProfile() or "none"
        local autoload = lib:GetAutoloadProfile() or "off"
        local autosave = lib._config.Enabled and "on" or "off"
        label:Set(`Active: {active}  ·  Autoload: {autoload}  ·  Auto-save: {autosave}`)
    end
end

function Window:_applyToggleKeybindName(name: string)
    if self.Destroyed then
        return
    end
    local key: any = nil
    pcall(function()
        key = Enum.KeyCode[name]
    end)
    local el = self._settingsKeybindElement
    if key == nil or key == Enum.KeyCode.Unknown then
        if el and not el._destroyed and type(el._silentSet) == "function" then
            el._silentSet(self.ToggleKey.Name)
        end
        return
    end
    self.ToggleKey = key
    if el and not el._destroyed and type(el._silentSet) == "function" then
        el._silentSet(key.Name)
    end
    self:_notifyChanged()
end

--==================================================================================
-- Favorites + search layout adoption
--==================================================================================

function Window:_adoptInto(card: any, layout: any)
    if not card or card._destroyed or card._floating or not layout then
        return
    end
    if card._adoptedBy == layout then
        return
    end
    local prev = card._adoptedBy
    if prev then
        for ci = 1, 3 do
            local list = prev.cols[ci]
            for i = #list, 1, -1 do
                if list[i] == card then
                    table.remove(list, i)
                end
            end
        end
    end
    card._adoptedBy = layout
    card._viewLayout = layout
    card.frame.Parent = layout.layer
    if card._placeholder then
        card._placeholder.Parent = layout.layer
    end
    if layout == self._searchLayout and card.SetSourceCaption then
        local sub = card._sub
        local tab = sub and sub._tab
        local source = ""
        if tab and sub then
            source = `{tab.Name} › {sub.Name}`
        elseif sub then
            source = tostring(sub.Name or "")
        end
        card:SetSourceCaption(source)
    end
    local ci = layout:_shortestColumn()
    table.insert(layout.cols[ci], card)
end

function Window:_releaseAdoption()
    local touched = {}
    local layouts = { self._favLayout, self._searchLayout }
    for _, layout in ipairs(layouts) do
        if layout then
            for ci = 1, 3 do
                local list = layout.cols[ci]
                for i = #list, 1, -1 do
                    local card = table.remove(list, i)
                    if card then
                        card._adoptedBy = nil
                        local home = card._layout
                        card._viewLayout = home
                        if card.SetSourceCaption and not card._destroyed then
                            card:SetSourceCaption(nil)
                        end
                        if home and home.layer and not card._destroyed then
                            card.frame.Parent = home.layer
                            if card._placeholder then
                                card._placeholder.Parent = home.layer
                            end
                            touched[home] = true
                        end
                    end
                end
            end
            layout:Relayout(false)
        end
    end
    for home in pairs(touched) do
        if home.scroll and home.scroll.Parent then
            home:Relayout(not self.Destroyed)
        end
    end
end

function Window:_rebuildFavorites()
    if self.Destroyed then
        return
    end
    local layout = self._favLayout
    if not layout then
        return
    end
    self:_releaseAdoption()
    if self._mode == "favorites" then
        local count = 0
        for _, card in ipairs(self._cards) do
            if not card._destroyed and card._favorite and not card._floating then
                self:_adoptInto(card, layout)
                count += 1
            end
        end
        layout:Relayout(true)
        if self._favEmpty then
            self._favEmpty.Visible = count == 0
        end
    end
    self:_updateHeader()
end

function Window:_onFavoriteChanged(card: any, on: boolean)
    if not card or self.Destroyed then
        return
    end
    local id = card.ID
    if on then
        if not self._favoriteSet[id] then
            self._favoriteSet[id] = true
            self._favorites[#self._favorites + 1] = id
        end
    else
        if self._favoriteSet[id] then
            self._favoriteSet[id] = nil
            for i = #self._favorites, 1, -1 do
                if self._favorites[i] == id then
                    table.remove(self._favorites, i)
                end
            end
        end
    end
    if self._mode == "favorites" then
        self:_rebuildFavorites()
    else
        self:_updateHeader()
    end
    self:_notifyChanged()
end

function Window:_removeFavoriteId(id: string)
    if not id or self.Destroyed then
        return
    end
    local had = self._favoriteSet[id] == true
    if had then
        self._favoriteSet[id] = nil
        for i = #self._favorites, 1, -1 do
            if self._favorites[i] == id then
                table.remove(self._favorites, i)
            end
        end
    end
    if self._mode == "favorites" then
        self:_rebuildFavorites()
    elseif self._mode == "search" then
        self:_queueSearchRefresh()
    elseif had then
        self:_updateHeader()
    end
end

--==================================================================================
-- Search
--==================================================================================

function Window:_setElementHighlight(el: any, on: boolean)
    if not el or el._destroyed or not el.Container or not el.Container.Parent then
        return
    end
    local entry = self._highlightStrokes[el]
    if on then
        if not entry then
            local existing = el.Container:FindFirstChildOfClass("UIStroke")
            if existing then
                entry = {
                    stroke = existing,
                    created = false,
                    thickness = existing.Thickness,
                }
            else
                local stroke = self:_new("UIStroke", {
                    Thickness = 1.5,
                    Color = Library._theme.Accent,
                    Transparency = 0.05,
                    ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                }, el.Container)
                entry = { stroke = stroke, created = true }
            end
            self._highlightStrokes[el] = entry
        end
        local stroke = entry.stroke
        if stroke and stroke.Parent then
            stroke.Color = Library._theme.Accent
            stroke.Transparency = 0.05
            stroke.Thickness = 1.5
        end
    elseif entry then
        local stroke = entry.stroke
        if entry.created then
            if stroke then
                stroke:Destroy()
            end
        elseif stroke and stroke.Parent then
            -- Restore the shared card hairline; element painters re-assert any
            -- state-specific stroke (focused input, toggled row) on their own.
            stroke.Color = Library._theme.Stroke
            stroke.Transparency = Library._theme.StrokeTransparency
            stroke.Thickness = entry.thickness or 1
        end
        self._highlightStrokes[el] = nil
    end
end

function Window:_clearHighlights()
    for el in pairs(self._highlightStrokes) do
        self:_setElementHighlight(el, false)
    end
    table.clear(self._highlightStrokes)
end

function Window:_refreshSearchHighlights()
    if self.Destroyed or self._mode ~= "search" or self._searchQuery == "" then
        return
    end
    local q = self._searchQuery
    self:_clearHighlights()
    for _, card in ipairs(self._cards) do
        if not card._destroyed and card._adoptedBy == self._searchLayout then
            for _, el in ipairs(card._elements) do
                if not el._destroyed and el.Container then
                    local name = tostring(el.Name or ""):lower()
                    local desc = tostring(el.Description or ""):lower()
                    if (name ~= "" and name:find(q, 1, true) ~= nil)
                        or (desc ~= "" and desc:find(q, 1, true) ~= nil) then
                        self:_setElementHighlight(el, true)
                    end
                end
            end
        end
    end
end

-- Precomputed search corpus. Rebuilt lazily after cards, elements or
-- descriptions change; searches then run against one lowercase string per card.
function Window:_invalidateSearchIndex()
    self._searchIndex = nil
    self._searchIndexDirty = true
end

function Window:_buildSearchIndex(): { any }
    local entries = {}
    for _, card in ipairs(self._cards) do
        if not card._destroyed then
            local sub = card._sub
            local tab = sub and sub._tab
            local parts = { tostring(card.Title or ""):lower() }
            if card.Description and card.Description ~= "" then
                parts[#parts + 1] = tostring(card.Description):lower()
            end
            if sub then
                parts[#parts + 1] = tostring(sub.Name or ""):lower()
            end
            if tab then
                parts[#parts + 1] = tostring(tab.Name or ""):lower()
            end
            local els = {}
            for _, el in ipairs(card._elements or {}) do
                if not el._destroyed and el.Container then
                    local name = tostring(el.Name or ""):lower()
                    local desc = tostring(el.Description or ""):lower()
                    if name ~= "" or desc ~= "" then
                        els[#els + 1] = { el = el, name = name, desc = desc }
                        if name ~= "" then
                            parts[#parts + 1] = name
                        end
                        if desc ~= "" then
                            parts[#parts + 1] = desc
                        end
                    end
                end
            end
            entries[#entries + 1] = {
                card = card,
                text = table.concat(parts, "\n"),
                elements = els,
            }
        end
    end
    self._searchIndex = entries
    self._searchIndexDirty = false
    return entries
end

function Window:_getSearchIndex(): { any }
    if self._searchIndexDirty or self._searchIndex == nil then
        return self:_buildSearchIndex()
    end
    return self._searchIndex
end

-- Cards collapsed before a search opened are expanded while they match and
-- collapsed again once they drop out of the result set or search closes.
function Window:_restoreSearchExpanded(keep: { [string]: boolean }?)
    local expanded = self._searchExpanded or {}
    for id in pairs(expanded) do
        if not (keep and keep[id]) then
            local card = self._cardsById[id]
            if card and not card._destroyed and not card._collapsed then
                card:SetCollapsed(true, true)
            end
        end
    end
    local nextMap = {}
    if keep then
        for id, value in pairs(keep) do
            nextMap[id] = value
        end
    end
    self._searchExpanded = nextMap
end

function Window:_clearSearchBox()
    local box = self._searchBox
    if not box then
        return
    end
    -- Cancels any debounced search still in flight for the old text.
    self._searchToken += 1
    if box.Text ~= "" then
        self._suppressSearch = true
        box.Text = ""
        self._suppressSearch = false
    end
end

function Window:_queueSearch(text: string?)
    self._searchToken += 1
    local token = self._searchToken
    local pending = tostring(text or "")
    task.delay(SEARCH_DEBOUNCE, function()
        if self.Destroyed or token ~= self._searchToken then
            return
        end
        self:_applySearch(pending)
    end)
end

function Window:_queueSearchRefresh()
    self._searchToken += 1
    local token = self._searchToken
    task.delay(SEARCH_DEBOUNCE, function()
        if self.Destroyed or token ~= self._searchToken then
            return
        end
        if self._mode == "search" then
            self:_applySearch(self._searchRaw)
        end
    end)
end

function Window:_applySearch(query: string?)
    if self.Destroyed then
        return
    end
    local raw = tostring(query or ""):match("^%s*(.-)%s*$") or ""
    local q = raw:lower()
    local wasSearch = self._mode == "search"

    if q == "" then
        -- Empty queries only mean "close search" while search is actually open.
        -- Deferred Text-changed signals from clearing the box must not tear
        -- down Favorites or tab views.
        if not wasSearch then
            return
        end
        self:_restoreSearchExpanded(nil)
        self:_releaseAdoption()
        self:_clearHighlights()
        self._searchQuery = ""
        self._searchRaw = ""
        self._searchResultsCount = 0
        if wasSearch then
            self._mode = "tab"
            if self._searchScroll then
                self._searchScroll.Visible = false
            end
            if self._searchEmpty then
                self._searchEmpty.Visible = false
            end
            for _, tab in ipairs(self._tabs) do
                if tab._page then
                    tab._page.Visible = tab == self.ActiveTab
                end
                if tab._paintSidebar then
                    tab._paintSidebar(false)
                end
            end
            self:_paintFavoritesButton()
            self:_paintSettingsGear()
        end
        self:_updateNavIndicator(false)
        self:_updateHeader()
        return
    end

    if not wasSearch then
        if self._favScroll then
            self._favScroll.Visible = false
        end
        if self._favEmpty then
            self._favEmpty.Visible = false
        end
    end
    self._mode = "search"
    self._searchRaw = raw
    self._searchQuery = q

    for _, tab in ipairs(self._tabs) do
        if tab._page then
            tab._page.Visible = false
        end
        if tab._paintSidebar then
            tab._paintSidebar(false)
        end
    end
    if self._favScroll then
        self._favScroll.Visible = false
    end
    if self._favEmpty then
        self._favEmpty.Visible = false
    end
    if self._searchScroll then
        self._searchScroll.Visible = true
    end
    self:_paintFavoritesButton()
    self:_paintSettingsGear()

    self:_releaseAdoption()
    self:_clearHighlights()
    local layout = self._searchLayout
    local matched = 0
    local matchedIds: { [string]: boolean } = {}
    if layout then
        local entries = self:_getSearchIndex()
        for _, entry in ipairs(entries) do
            local card = entry.card
            if not card._destroyed and not card._floating and card._viewLayout == card._layout then
                if entry.text:find(q, 1, true) ~= nil then
                    local hits = {}
                    for _, info in ipairs(entry.elements) do
                        if not info.el._destroyed and info.el.Container then
                            if (info.name ~= "" and info.name:find(q, 1, true) ~= nil)
                                or (info.desc ~= "" and info.desc:find(q, 1, true) ~= nil) then
                                hits[#hits + 1] = info.el
                            end
                        end
                    end
                    matched += 1
                    matchedIds[card.ID] = true
                    if card._collapsed then
                        self._searchExpanded[card.ID] = true
                        card:SetCollapsed(false, true)
                    end
                    self:_adoptInto(card, layout)
                    for _, el in ipairs(hits) do
                        self:_setElementHighlight(el, true)
                    end
                end
            end
        end
        self:_restoreSearchExpanded(matchedIds)
        layout:Relayout(true)
    end
    self._searchResultsCount = matched
    if self._searchScroll then
        self._searchScroll.CanvasPosition = Vector2.new(0, 0)
    end
    if self._searchEmpty then
        self._searchEmpty.Text = `No modules match "{raw}".`
        self._searchEmpty.Visible = matched == 0
    end
    self:_updateNavIndicator(false)
    self:_updateHeader()
end

--==================================================================================
-- Tab / view switching
--==================================================================================

function Window:_paintAllSidebars()
    for _, tab in ipairs(self._tabs) do
        if tab._paintSidebar then
            tab._paintSidebar(false)
        end
    end
end

function Window:_showTab(tab: any)
    if self.Destroyed or not tab or tab._destroyed then
        return
    end
    self:_clearSearchBox()
    if self._mode ~= "tab" then
        if self._mode == "search" then
            self:_restoreSearchExpanded(nil)
        end
        self:_releaseAdoption()
        self:_clearHighlights()
    end
    self._mode = "tab"
    self._searchQuery = ""
    self._searchRaw = ""
    self._searchResultsCount = 0
    if self._searchScroll then
        self._searchScroll.Visible = false
    end
    if self._searchEmpty then
        self._searchEmpty.Visible = false
    end
    if self._favScroll then
        self._favScroll.Visible = false
    end
    if self._favEmpty then
        self._favEmpty.Visible = false
    end

    self.ActiveTab = tab
    for _, candidate in ipairs(self._tabs) do
        local isActive = candidate == tab
        candidate._active = isActive
        if candidate._page then
            candidate._page.Visible = isActive
        end
        if isActive then
            local sub = candidate._activeSub
            if sub and sub._page then
                sub._page.Visible = true
                sub._layout:Relayout(false)
            end
        end
        if candidate._paintSidebar then
            candidate._paintSidebar(false)
        end
    end
    self:_paintFavoritesButton()
    self:_paintSettingsGear()
    self:_updateHeader()
    self:_updateNavIndicator(false)
    self:_notifyChanged()
end

function Window:_selectTab(tab: any)
    self:_showTab(tab)
end

function Window:_tabCaptionText(tab: any): string
    if not tab then
        return ""
    end
    if tab == self._settingsTab then
        return "Appearance, interface and configuration"
    end
    local sub = tab._activeSub or tab._subs[1]
    local count = 0
    if sub then
        for _, card in ipairs(sub._cards) do
            if not card._destroyed then
                count += 1
            end
        end
    end
    local subName = sub and sub.Name or ""
    if count == 0 then
        return subName ~= "" and `{subName} · No modules yet` or "No modules yet"
    elseif count == 1 then
        return `{subName} · 1 module`
    end
    return `{subName} · {count} modules`
end

function Window:_updateHeader()
    if self.Destroyed then
        return
    end
    local title = ""
    local caption = ""
    if self._mode == "favorites" then
        title = "Favorites"
        local count = 0
        for _, card in ipairs(self._cards) do
            if not card._destroyed and card._favorite then
                count += 1
            end
        end
        if count == 0 then
            caption = "Star any module card to pin it here"
        elseif count == 1 then
            caption = "1 starred module"
        else
            caption = `{count} starred modules`
        end
    elseif self._mode == "search" then
        title = "Search"
        local count = self._searchResultsCount or 0
        local raw = self._searchRaw
        if count == 0 then
            caption = `No results for "{raw}"`
        elseif count == 1 then
            caption = `1 result for "{raw}"`
        else
            caption = `{count} results for "{raw}"`
        end
    else
        local tab = self.ActiveTab
        title = tab and tab.Name or ""
        caption = self:_tabCaptionText(tab)
    end
    if self._tabTitleLabel then
        self._tabTitleLabel.Text = title
    end
    if self._tabCaptionLabel then
        self._tabCaptionLabel.Text = caption
    end
end

function Window:_updateTabCaption()
    if self.Destroyed or self._mode ~= "tab" then
        return
    end
    if self._tabCaptionLabel and self.ActiveTab then
        self._tabCaptionLabel.Text = self:_tabCaptionText(self.ActiveTab)
    end
end

function Window:_relayoutHome()
    if self.Destroyed then
        return
    end
    for _, sub in pairs(self._subsById) do
        if sub._layout and sub._layout.scroll and sub._layout.scroll.Parent then
            sub._layout:Relayout(true)
        end
    end
    if self._favLayout and self._favScroll and self._favScroll.Visible then
        self._favLayout:Relayout(true)
    end
    if self._searchLayout and self._searchScroll and self._searchScroll.Visible then
        self._searchLayout:Relayout(true)
    end
end

--==================================================================================
-- Layout / state snapshots (read by ConfigManager via Library:_takeSnapshot)
--==================================================================================

-- Per-window flag access (Stage 5C, R9). `win.Flags` / `win:GetFlag()` read
-- this window's own values; the primary window's values also stay mirrored on
-- `Library.Flags` for single-window scripts.
function Window:GetFlag(flag: string): any
    if self.Destroyed or type(flag) ~= "string" then
        return nil
    end
    if type(self._flags) == "table" and self._flags[flag] ~= nil then
        return self._flags[flag]
    end
    if Library:_isPrimaryWindow(self) then
        return Library.Flags[flag]
    end
    return nil
end

function Window:SetFlag(flag: string, value: any)
    if self.Destroyed or type(flag) ~= "string" or flag == "" then
        return
    end
    Library:_setFlag(self, flag, value)
end

function Window:GetFlags(): { [string]: any }
    local out: { [string]: any } = {}
    if self.Destroyed then
        return out
    end
    if type(self._flags) == "table" then
        for flag, value in pairs(self._flags) do
            out[flag] = value
        end
    end
    if Library:_isPrimaryWindow(self) then
        for flag, value in pairs(Library.Flags) do
            if out[flag] == nil then
                out[flag] = value
            end
        end
    end
    return out
end

-- Returns live FloatingPanel handles keyed by card ID (Stage 4E).
function Window:GetFloatingPanels(): { [string]: any }
    local out = {}
    for id, panel in pairs(self._panels) do
        if panel and not panel._destroyed then
            out[id] = panel
        end
    end
    return out
end

function Window:_snapshotLayout(): { [string]: any }
    local out = {}
    for subId, sub in pairs(self._subsById) do
        if sub._isUserTab and sub._layout then
            out[subId] = sub._layout:Snapshot()
        end
    end
    return out
end

function Window:_snapshotFavorites(): { string }
    local out = {}
    local seen = {}
    for _, card in ipairs(self._cards) do
        if not card._destroyed and card._favorite and not seen[card.ID] then
            seen[card.ID] = true
            out[#out + 1] = card.ID
        end
    end
    return out
end

function Window:_snapshotFloating(): { [string]: any }
    local out = {}
    for _, card in ipairs(self._cards) do
        if not card._destroyed and card._panel and not card._panel._destroyed then
            local pos = self._floatingPos[card.ID]
            if type(pos) ~= "table" then
                local panelObj = card._panel._panel
                if panelObj then
                    pos = { X = panelObj.Position.X.Offset, Y = panelObj.Position.Y.Offset }
                end
            end
            if type(pos) == "table" then
                local panel = card._panel
                out[card.ID] = {
                    X = tonumber(pos.X) or 0,
                    Y = tonumber(pos.Y) or 0,
                    W = tonumber(pos.W) or (panel and panel._width) or FLOAT_WIDTH,
                }
            end
        end
    end
    return out
end

function Window:_snapshotCollapsed(): { [string]: boolean }
    local out = {}
    for _, card in ipairs(self._cards) do
        if not card._destroyed and card._collapsed then
            out[card.ID] = true
        end
    end
    return out
end

function Window:_snapshotSubtabs(): { [string]: string }
    local out = {}
    for _, tab in ipairs(self._tabs) do
        if tab._activeSub and tab._activeSub.ID then
            out[tab.ID] = tab._activeSub.ID
        end
    end
    return out
end

function Window:_snapshotActiveTab(): string?
    if self.ActiveTab and not self.ActiveTab._destroyed then
        return self.ActiveTab.ID
    end
    return nil
end

function Window:_applySnapshotLayout(snapshot: any)
    if self.Destroyed or type(snapshot) ~= "table" then
        return
    end

    -- Column assignment + card order per page
    if type(snapshot.Layout) == "table" then
        for subId, cols in pairs(snapshot.Layout) do
            local sub = self._subsById[subId]
            if sub and sub._layout and type(cols) == "table" then
                sub._layout:ApplyLayout(cols)
            end
        end
    end

    -- Favorites
    if type(snapshot.Favorites) == "table" then
        local want = {}
        for _, id in ipairs(snapshot.Favorites) do
            if type(id) == "string" then
                want[id] = true
            end
        end
        self._favoriteSet = {}
        self._favorites = {}
        for _, card in ipairs(self._cards) do
            if not card._destroyed then
                local isFav = want[card.ID] == true
                if card._favorite ~= isFav then
                    card._favorite = isFav
                    if card._paintStar then
                        card._paintStar(false)
                    end
                end
                if isFav then
                    self._favoriteSet[card.ID] = true
                    self._favorites[#self._favorites + 1] = card.ID
                end
            end
        end
    end

    -- Collapsed cards
    if type(snapshot.Collapsed) == "table" then
        for cardId, state in pairs(snapshot.Collapsed) do
            local card = self._cardsById[cardId]
            if card and not card._destroyed then
                card:SetCollapsed(state == true, true)
            end
        end
    end

    -- Floating panels (spawn, move, dock)
    if type(snapshot.Floating) == "table" then
        for _, card in ipairs(self._cards) do
            if not card._destroyed then
                local pos = snapshot.Floating[card.ID]
                if type(pos) == "table" then
                    local x = tonumber(pos.X) or 0
                    local y = tonumber(pos.Y) or 0
                    local w = tonumber(pos.W)
                    if card._floating and card._panel and not card._panel._destroyed then
                        if w then
                            card._panel:SetWidth(w, false)
                        end
                        card._panel:SetPosition(x, y, false)
                    else
                        card:SetFloating(true, { X = x, Y = y, W = w })
                    end
                elseif card._floating then
                    card:SetFloating(false)
                end
            end
        end
    end

    -- Active sub-tabs
    if type(snapshot.Subtabs) == "table" then
        for tabId, subId in pairs(snapshot.Subtabs) do
            local tab = self._tabById[tabId]
            local sub = self._subsById[subId]
            if tab and sub and tab._subs and table.find(tab._subs, sub) then
                tab:_selectSub(sub, true)
            end
        end
    end

    -- Active top-level tab
    if type(snapshot.ActiveTab) == "string" then
        local tab = self._tabById[snapshot.ActiveTab]
        if tab and not tab._destroyed and (self._mode == "tab" or self._mode == "search") then
            self:_showTab(tab)
        elseif tab and not tab._destroyed then
            for _, candidate in ipairs(self._tabs) do
                candidate._page.Visible = candidate == tab
            end
            self.ActiveTab = tab
            self:_updateHeader()
        end
    end
end

--==================================================================================
-- Public Window methods
--==================================================================================

function Window:CreateTab(name: string, icon: any?): any
    if self.Destroyed then
        return nil
    end
    local tab = createTab(self, tostring(name or "Tab"), icon, { UserTab = true })
    local adoptFirst = self.ActiveTab == nil
        or (self._settingsTab ~= nil and self.ActiveTab == self._settingsTab and #self.Tabs == 1)
    if adoptFirst and self._mode == "tab" then
        self:_showTab(tab)
    end
    self:_updateTabCaption()
    return tab
end

function Window:SelectTab(tab: any)
    if self.Destroyed then
        return
    end
    if type(tab) == "string" then
        local wanted = tab:lower()
        local found: any = nil
        for _, candidate in ipairs(self._tabs) do
            if candidate.ID == tab or candidate.Name:lower() == wanted then
                found = candidate
                break
            end
        end
        tab = found
    end
    if tab then
        self:_showTab(tab)
    end
end

function Window:SelectFavorites()
    if self.Destroyed or self._mode == "favorites" then
        return
    end
    self:_clearSearchBox()
    if self._mode == "search" then
        self:_restoreSearchExpanded(nil)
    end
    self:_releaseAdoption()
    self:_clearHighlights()
    self._searchQuery = ""
    self._searchRaw = ""
    self._searchResultsCount = 0
    self._mode = "favorites"
    for _, tab in ipairs(self._tabs) do
        if tab._page then
            tab._page.Visible = false
        end
        if tab._paintSidebar then
            tab._paintSidebar(false)
        end
    end
    if self._searchScroll then
        self._searchScroll.Visible = false
    end
    if self._searchEmpty then
        self._searchEmpty.Visible = false
    end
    if self._favScroll then
        self._favScroll.Visible = true
        self._favScroll.CanvasPosition = Vector2.new(0, 0)
    end
    self:_paintFavoritesButton()
    self:_paintSettingsGear()
    self:_rebuildFavorites()
    self:_updateNavIndicator(false)
    self:_notifyChanged()
end

function Window:SelectSettings()
    if self.Destroyed or self._settingsTab == nil then
        return
    end
    self:_showTab(self._settingsTab)
end

function Window:SetSearch(query: string?)
    if self.Destroyed then
        return
    end
    local text = tostring(query or "")
    self._searchToken += 1
    if self._searchBox and self._searchBox.Text ~= text then
        self._suppressSearch = true
        self._searchBox.Text = text
        self._suppressSearch = false
    end
    self:_applySearch(text)
end

function Window:FocusSearch()
    if self.Destroyed or not self._searchBox then
        return
    end
    if self.State == "hidden" or self.State == "minimized" then
        self:Restore()
    end
    pcall(function()
        self._searchBox:CaptureFocus()
    end)
end

--==================================================================================
-- Navigation chrome (Stage 4C): sliding indicator, sidebar filter, tab sections
--==================================================================================

function Window:_updateNavIndicator(instant: boolean?)
    if self.Destroyed then
        return
    end
    local ind = self._navIndicator
    local sidebar = self._sidebar
    if not ind or not sidebar then
        return
    end
    local tab = self.ActiveTab
    local btn = tab and tab._sidebarButton
    if self._mode ~= "tab" or not btn or not btn.Visible or not btn.Parent or not sidebar.Parent then
        ind.Visible = false
        self._navIndicatorY = nil
        return
    end
    -- AbsolutePosition is in scaled screen pixels while Position offsets are
    -- pre-scale, so divide by the sidebar's UIScale factor before comparing.
    local scale = 1
    if sidebar.Size.X.Offset > 0 and sidebar.AbsoluteSize.X > 0 then
        scale = sidebar.AbsoluteSize.X / sidebar.Size.X.Offset
    end
    if scale <= 0.01 then
        scale = 1
    end
    local relY = (btn.AbsolutePosition.Y - sidebar.AbsolutePosition.Y) / scale
    local rowH = btn.AbsoluteSize.Y / scale
    local target = UDim2.fromOffset(5, math.floor(relY + (rowH - 16) / 2 + 0.5))
    local targetY = target.Y.Offset
    ind.Visible = true
    if instant or self._navIndicatorY == nil or math.abs(self._navIndicatorY - targetY) < 1 then
        Library:_cancelTween(ind, "navPos")
        ind.Position = target
    else
        Library:_tween(ind, "navPos", TweenInfo.new(MOTION.SubTabFade, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
            Position = target,
        })
    end
    self._navIndicatorY = targetY
    -- AbsolutePosition of freshly laid-out rows settles one frame after a
    -- view switch; re-measure once without tweening so the bar lands exactly.
    if instant ~= true then
        task.spawn(function()
            task.wait()
            if not self.Destroyed then
                self:_updateNavIndicator(true)
            end
        end)
    end
end

function Window:_refreshSidebarFilter()
    if self.Destroyed or not self._sidebar or not self._tabsFilterBox then
        return
    end
    local userCount = 0
    for _, tab in ipairs(self._tabs) do
        if tab._isUserTab then
            userCount += 1
        end
    end
    if self._compactSidebar then
        self._tabsFilterBox.Visible = false
        local scrollCompact = self._tabsScroll
        if scrollCompact then
            scrollCompact.Position = UDim2.fromOffset(8, 34)
            scrollCompact.Size = UDim2.new(1, -16, 1, -118)
        end
        return
    end
    local show = self._sidebarFilterOpt == true or userCount > 6
    self._tabsFilterBox.Visible = show
    local scroll = self._tabsScroll
    if not scroll then
        return
    end
    if show then
        scroll.Position = UDim2.fromOffset(8, 66)
        scroll.Size = UDim2.new(1, -16, 1, -150)
    else
        scroll.Position = UDim2.fromOffset(8, 34)
        scroll.Size = UDim2.new(1, -16, 1, -118)
    end
end

function Window:_applySidebarFilter(query: string?)
    if self.Destroyed then
        return
    end
    local q = tostring(query or ""):match("^%s*(.-)%s*$") or ""
    q = q:lower()
    for _, tab in ipairs(self._tabs) do
        local btn = tab._sidebarButton
        if btn and not tab._destroyed then
            if tab == self._settingsTab then
                btn.Visible = true
            elseif q == "" then
                btn.Visible = true
            else
                local matches = tostring(tab.Name or ""):lower():find(q, 1, true) ~= nil
                if not matches then
                    for _, sub in ipairs(tab._subs or {}) do
                        if tostring(sub.Name or ""):lower():find(q, 1, true) ~= nil then
                            matches = true
                            break
                        end
                    end
                end
                btn.Visible = matches
            end
        end
    end
    for _, section in ipairs(self._tabSections or {}) do
        local label = section._label
        if label and label.Parent then
            if q ~= "" then
                label.Visible = false
            else
                label.Visible = section.Hidden ~= true
            end
        end
    end
    self:_updateNavIndicator(true)
end

function Window:CreateTabSection(name: string): any
    if self.Destroyed or not self._tabsScroll then
        return nil
    end
    local win = self
    local label = win:_new("TextLabel", {
        Name = "TabSection",
        Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        Text = tostring(name or "Section"):upper(),
        Font = FONT_BOLD,
        TextSize = 10,
        TextColor3 = Library._theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Bottom,
        TextTruncate = Enum.TextTruncate.AtEnd,
        LayoutOrder = win:_order(win._tabsScroll),
        ZIndex = 5,
    }, win._tabsScroll)
    Library:_bindTheme(label, "TextColor3", "SubText", win._maid)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 3),
    }, label)
    local section: any = {
        Name = tostring(name or "Section"),
        Hidden = false,
        _win = win,
        _label = label,
    }
    function section:Show()
        self.Hidden = false
        if self._label and self._label.Parent then
            self._label.Visible = true
        end
        return self
    end
    function section:Hide()
        self.Hidden = true
        if self._label and self._label.Parent then
            self._label.Visible = false
        end
        return self
    end
    function section:Destroy()
        if self._label then
            self._label:Destroy()
            self._label = nil
        end
    end
    win._tabSections[#win._tabSections + 1] = section
    win._currentSection = section
    return section
end

-- One shared pointer controller per window: drags the active tab's pill strip
-- horizontally when the pointer moves past a small threshold.
function Window:_ensurePillDrag()
    if self._pillDragBound then
        return
    end
    self._pillDragBound = true
    local win = self
    win._maid:Add(UserInputService.InputChanged:Connect(function(input)
        local d = win._pillDrag
        if not d or not d.tab or d.tab._destroyed then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local down = false
        pcall(function()
            down = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
        end)
        if not down then
            return
        end
        local dx = input.Position.X - d.x
        if math.abs(dx) > 5 then
            d.moved = true
        end
        if d.moved then
            local strip = d.tab._strip
            if strip and strip.Parent then
                local maxScroll = math.max(0, strip.AbsoluteCanvasSize.X - strip.AbsoluteSize.X)
                strip.CanvasPosition = Vector2.new(math.clamp(d.canvas - dx, 0, maxScroll), 0)
            end
        end
    end))
    win._maid:Add(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local d = win._pillDrag
        if d and d.moved and d.tab and not d.tab._destroyed then
            d.tab._pillDragMoved = os.clock()
        end
        win._pillDrag = nil
    end))
end

function Window:Resize(width: number?, height: number?)
    if self.Destroyed or not self._root then
        return
    end
    local w = math.clamp(tonumber(width) or WINDOW_WIDTH, WINDOW_FIT_MIN_WIDTH, 2400)
    local h = math.clamp(tonumber(height) or WINDOW_HEIGHT, WINDOW_FIT_MIN_HEIGHT, 1600)
    self._root.Size = UDim2.fromOffset(w, h)
    self._userSized = true
    if type(self._fitToViewport) == "function" then
        -- Clamps to the viewport and runs the responsive chrome pass (Stage 5B).
        self:_fitToViewport(false)
    else
        self:_relayoutHome()
    end
end

function Window:SetSize(width: number?, height: number?)
    self:Resize(width, height)
end

function Window:GetSize(): Vector2
    if self.Destroyed or not self._root then
        return Vector2.zero
    end
    return Vector2.new(self._root.Size.X.Offset, self._root.Size.Y.Offset)
end

function Window:GetPosition(): Vector2
    if self.Destroyed or not self._root then
        return Vector2.zero
    end
    return Vector2.new(self._root.Position.X.Offset, self._root.Position.Y.Offset)
end

function Window:SetPosition(x: number?, y: number?): Vector2
    if self.Destroyed or not self._root then
        return Vector2.zero
    end
    local vp = type(self._viewportSize) == "function" and self:_viewportSize() or Vector2.new(1920, 1080)
    local w = self._root.Size.X.Offset
    local h = self._root.Size.Y.Offset
    local px = math.clamp(tonumber(x) or 0, 0, math.max(0, vp.X - w))
    local py = math.clamp(tonumber(y) or 0, 0, math.max(0, vp.Y - h))
    self._root.Position = UDim2.fromOffset(px, py)
    return Vector2.new(px, py)
end

function Window:Show()
    self:Restore()
end

function Window:Hide()
    if self.Destroyed or self.State == "hidden" then
        return
    end
    self._prevState = self.State == "minimized" and "minimized" or "regular"
    self.State = "hidden"
    if self._root then
        self._root.Visible = false
    end
    if self._miniBar then
        self._miniBar.Visible = false
    end
end

function Window:Minimize()
    if self.Destroyed or self._sequence == "destroyed" then
        return
    end
    if self.State == "minimized" then
        return
    end
    if self.State == "hidden" then
        self._prevState = "minimized"
        return
    end
    local root = self._root
    if self._miniBar then
        local abs = root and root.AbsolutePosition or Vector2.zero
        self._miniBar.Position = UDim2.fromOffset(abs.X, abs.Y)
        self._miniBar.Visible = true
    end
    if root then
        root.Visible = false
    end
    self.State = "minimized"
end

function Window:Restore()
    if self.Destroyed then
        return
    end
    if self.State == "hidden" then
        self._prevState = "regular"
    end
    if self._miniBar then
        self._miniBar.Visible = false
    end
    if self._root then
        self._root.Visible = true
    end
    self.State = "regular"
    if self._miniBar then
        -- hidden-state helper stays minimizable again from the regular layout
        self._miniBar.Visible = false
    end
end

function Window:Toggle()
    if self.Destroyed or self._sequence ~= "ready" then
        return
    end
    if self.State == "hidden" then
        local prev = self._prevState or "regular"
        self.State = prev
        if self._root then
            self._root.Visible = prev == "regular"
        end
        if self._miniBar then
            self._miniBar.Visible = prev == "minimized"
        end
    else
        self:Hide()
    end
end

function Window:ChangeTheme(themeNameOrTable: any): boolean
    return Library:ChangeTheme(themeNameOrTable)
end

function Window:Notify(options: any?)
    return Library:Notify(options)
end

function Window:Destroy()
    if self.Destroyed then
        return
    end
    if #Library._windows <= 1 then
        Library:Destroy()
    else
        Library:_destroyWindow(self)
    end
end

--==================================================================================
-- Library destruction
--==================================================================================

function Library:_destroyWindow(win: any)
    if not win or win.Destroyed then
        return
    end
    win.Destroyed = true
    win._destroyed = true
    win._sequence = "destroyed"
    win._openDropdown = nil
    win._capturingKeybind = nil
    win._keybindHovered = nil
    win._searchToken = (tonumber(win._searchToken) or 0) + 1

    for _, tab in ipairs(win._tabs) do
        tab._destroyed = true
    end
    for _, tab in ipairs(win._allTabs) do
        tab._destroyed = true
    end
    for _, card in ipairs(win._cards) do
        card._destroyed = true
    end
    local winRegistry = type(win._elementsByFlag) == "table" and win._elementsByFlag or nil
    for _, el in ipairs(win._elements) do
        el._destroyed = true
        if el.Flag then
            if winRegistry and winRegistry[el.Flag] == el then
                winRegistry[el.Flag] = nil
            end
            if self._elementsByFlag[el.Flag] == el then
                self._elementsByFlag[el.Flag] = nil
            end
        end
        if el._listeners then
            table.clear(el._listeners)
        end
    end
    table.clear(win._elements)
    table.clear(win._cards)
    table.clear(win._cardsById)
    table.clear(win._panels)
    if winRegistry then
        table.clear(winRegistry)
    end
    if type(win._flags) == "table" then
        table.clear(win._flags)
    end

    if type(win._closeOverlays) == "function" then
        win:_closeOverlays()
    end
    if win._maid then
        win._maid:Destroy()
    end

    local function destroySafe(obj: any)
        if obj and typeof(obj) == "Instance" and obj.Parent then
            pcall(function()
                obj:Destroy()
            end)
        end
    end
    destroySafe(win._keyOverlay)
    destroySafe(win._loadingFrame)
    destroySafe(win._miniBar)
    destroySafe(win._floatLayer)
    destroySafe(win._root)

    local index = table.find(self._windows, win)
    if index then
        table.remove(self._windows, index)
    end
    self:_sweepTweens()
    self:_reprimaryWindow()
end

function Library:Destroy(full: boolean?)
    for i = #self._windows, 1, -1 do
        self:_destroyWindow(self._windows[i])
    end
    table.clear(self._windows)

    if self._guiMaid then
        self._guiMaid:Destroy()
        self._guiMaid = nil
    end
    if self._gui then
        if self._gui.Parent then
            pcall(function()
                self._gui:Destroy()
            end)
        end
        self._gui = nil
    end

    if self._notifMaid then
        self._notifMaid:Destroy()
        self._notifMaid = nil
    end
    self._notifStack = nil
    self._notifLayer = nil
    if self._notifActive then
        table.clear(self._notifActive)
    end
    if self._notifQueue then
        table.clear(self._notifQueue)
    end
    if self._notifById then
        table.clear(self._notifById)
    end
    if self._notifHistory then
        table.clear(self._notifHistory)
    end
    self._tooltipFrame = nil
    self._tooltipLabel = nil
    self._overlayLayers = nil
    self._activeWindow = nil
    self._pointer = nil

    table.clear(self._elementsByFlag)
    table.clear(self._themeBindings)
    table.clear(self._themeListeners)
    table.clear(self.Flags)
    self:_sweepTweens()
    self._saveWindow = nil
    self._saveToken = (tonumber(self._saveToken) or 0) + 1
    self._discordRemembered = false
    self._destroyed = true
    self.Destroyed = true

    -- R12 reinit contract: Destroy() tears down every window, GUI tree, tween
    -- and binding and leaves the library ready for a fresh CreateWindow.
    -- Destroy(true) additionally drops the cached config store, named
    -- profiles, autoload selection, theme presets, and theme overrides.
    if full == true then
        self._profiles = {}
        self._profileActive = nil
        self._profileAutoload = nil
        self._storeLoaded = false
        self._themePresets = {}
        self._baseThemeName = "Default"
        self._themeOverrides = {}
        self:_recomputeTheme()
        self._config = {
            Enabled = false,
            FolderName = DEFAULT_CONFIG_FOLDER,
            FileName = DEFAULT_CONFIG_FILE,
        }
    end
end

-- Full teardown that re-arms the library in one call: same as Destroy(true),
-- then clears the destroyed flag so CreateWindow can be called immediately.
function Library:Reset()
    self:Destroy(true)
    self._destroyed = false
    self.Destroyed = false
    self._loadingConfig = false
    self._saveToken = (tonumber(self._saveToken) or 0) + 1
end

return Library
