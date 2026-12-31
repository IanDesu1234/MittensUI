--!nonstrict
--[[
    MittensUI / OllieUI — Oasis-inspired Modular UI Library (v3)
    Single-file Luau for Roblox client executors and Roblox Studio.
    Built from the src/ fragments — edit those, never this generated file.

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
      Library.Themes.Default / .Slate / .Light / .Amethyst / .Ember / .Emerald
        / .Crimson / .Nord / .Mocha / .Sunset / .Cream

    New modular surface (OasisUI-inspired architecture):
      Tab:CreateSubTab(name, icon)         -> SubTab (own card grid + pill strip)
      Tab:SelectSubTab(subOrName, silent?) -> show a sub-tab by handle/name/index
      Tab:CreateCard(title, opts)          -> ModuleCard (also SubTab:CreateCard)
      Tab:SetDefaultSubTabTitle(title)     -> names the tab-level card grid
      ModuleCard:Create<Element>(options)  -> Element      (same builders as Tab)
      ModuleCard:SetTitle / SetCollapsed / SetFavorite / SetSourceCaption / PopOut / Dock / Destroy
      Tab:Destroy / SubTab:Destroy         -> unregister from window, sidebar, search
      Window:SelectTab / SelectFavorites / SelectSettings / SetSearch / Resize
      Window.Config                        -> ConfigManager (named profiles)
      Window.ThemeEditor                   -> live theme editor state
      Element:GetValue / SetValue / SetVisible / SetDisabled / SetDescription
              / OnChanged / Destroy        -> uniform element surface (Stage 3)
      Window:SetLoadingStatus(status, opts) / SetLoadingProgress(0..1 | nil)
      Window:GetLoadingState() / GetAccessState() / CompleteLoading()
      Window:FailLoading(message, opts) / RetryLoading()
      Window options: LoadingTitle, LoadingSubtitle, AccessConfig = { Enabled = false, Provider = nil }
        (access verification is opt-in and disabled by default; no backend ships here)

    Architecture:
      ModuleCard      self-contained card: header (title, collapse, star, pop-out)
                      + body of element cards; draggable by header.
      ColumnLayout    responsive 2-column masonry per page (1 column below
                      300 px page width); card heights are measured from live
                      body size; drag/drop reorders with a hairline drop
                      indicator and tweened snap.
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

--==================================================================================
-- Library core state + theme engine
--==================================================================================

local DEFAULT_STYLE = {
    WindowTransparency = 0.06,
    Radius = 8,
    StrokeTransparency = 0.55,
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

    -- OnAccent follows Accent luminance. Oasis Sapphire keeps white ink on its
    -- blue accent (contrast ~3.5), so white wins whenever it clears 3:1; only
    -- genuinely light accents (yellow, pale) fall back to dark ink.
    local whiteInk = Color3.fromRGB(255, 255, 255)
    out.OnAccent = if contrastRatio(out.Accent, whiteInk) >= 3.0 then whiteInk else readableInk(out.Accent)
    -- SubText must clear 4.5:1 on cards; nudge it toward Text only when needed.
    out.SubText = ensureContrast(out.SubText, out.Surface, 4.5, out.Text)
    if source.AccentAlt == nil then
        out.AccentAlt = out.Accent:Lerp(Color3.fromRGB(255, 255, 255), 0.35)
    end
    if source.BackgroundAlt == nil then
        out.BackgroundAlt = out.Background:Lerp(surfaceLift(out.Background), 0.12)
    end
    -- Oasis parity aliases. TextDim mirrors SubText; the rest follow their
    -- family unless the palette defines them explicitly (Sapphire does).
    out.TextDim = out.SubText
    out.TextMuted = if typeof(source.TextMuted) == "Color3" then source.TextMuted else out.SubText:Lerp(out.Background, 0.36)
    out.Divider = if typeof(source.Divider) == "Color3" then source.Divider else out.Background:Lerp(out.Stroke, 0.55)
    out.SurfaceHover = if typeof(source.SurfaceHover) == "Color3" then source.SurfaceHover else out.Surface:Lerp(out.Text, 0.04)
    out.ElevatedHover = if typeof(source.ElevatedHover) == "Color3" then source.ElevatedHover else out.Elevated:Lerp(out.Text, 0.05)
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
    -- Optional future access-verification hook. Disabled by default: every user
    -- loads normally. A future integration sets Enabled = true and Provider.
    AccessConfig = { Enabled = false, Provider = nil },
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
    ["cat"] = { file = "icons/cat.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["bot"] = { file = "icons/bot.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["leaf"] = { file = "icons/leaf.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["handshake"] = { file = "icons/handshake.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["egg"] = { file = "icons/egg.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["circle-dollar-sign"] = { file = "icons/circle-dollar-sign.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["paw-print"] = { file = "icons/paw-print.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["maximize"] = { file = "icons/maximize.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["restore"] = { file = "icons/restore.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["external-link"] = { file = "icons/external-link.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["keyboard"] = { file = "icons/keyboard.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["layout-grid"] = { file = "icons/layout-grid.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["pin"] = { file = "icons/pin.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["picture-in-picture"] = { file = "icons/picture-in-picture.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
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

-- Common Rayfield / Lucide icon names mapped onto canonical manifest keys.
-- Resolved before every lookup so legacy tab names find their asset entry.
local ICON_ALIASES: { [string]: string } = {
    house = "home",
    bot = "bot",
    ["shopping-cart"] = "package",
    ["shopping-bag"] = "package",
    handshake = "handshake",
    leaf = "leaf",
    sprout = "leaf",
    tree = "leaf",
    egg = "egg",
    pet = "cat",
    ["circle-dollar-sign"] = "circle-dollar-sign",
    ["dollar-sign"] = "crown",
    ["badge-dollar-sign"] = "crown",
    coins = "crown",
    layers = "box",
    shirt = "box",
    pawprint = "paw-print",
    cat = "cat",
    flame = "fire",
    pickaxe = "sword",
    keyround = "key",
    ["log-out"] = "link",
    ["arrow-right"] = "link",
    ["panel-top"] = "menu",
    ["circle-help"] = "info",
    ["message-circle"] = "globe",
    settings2 = "settings",
    user2 = "user",
    users2 = "users",
    ["file-text"] = "file",
    ["folder-open"] = "folder",
    ["refresh-cw"] = "refresh",
    ["rotate-cw"] = "refresh",
    ["trash-2"] = "trash",
    ["edit-3"] = "edit",
    ["slash"] = "close",
    ["x-circle"] = "close",
    ["check-circle"] = "check",
    ["map-pin"] = "pin",
    ["badge"] = "star",
    ["expand"] = "maximize",
    ["maximize-2"] = "maximize",
    ["minimize-2"] = "restore",
    ["unmaximize"] = "restore",
    ["external"] = "external-link",
    ["open-in-new"] = "external-link",
    ["grid"] = "layout-grid",
    ["pip"] = "picture-in-picture",
}

local function canonicalIconKey(key: any): string
    local cur = tostring(key or ""):lower()
    for _ = 1, 3 do
        local nxt = ICON_ALIASES[cur]
        if type(nxt) ~= "string" or nxt == cur then
            break
        end
        cur = nxt
    end
    return cur
end

-- Inline icon pack: base64 PNGs embedded so the generated bundle is self-contained
-- and hydrates Assets/icons through writefile + getcustomasset on first use.
local ICON_PACK_B64: { [string]: string } = {
    ["alert"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFdklEQVR42u2bT2gdVRTGf3Pfe6mKjUSkxG1CDYK4SEFBaA0Ugzs3rQhq210XuqhEEVuiiAQsWCqlFrKrLrqw3RRB6M7q1rgSLNUWd1Ww1rSiad6bOW6+i5fb12Te/MmflzdwmXnz957vnO/MPd+dl5gZW3lxbPFlAMAAgAEA67okalsSAAeY2rr1o7mOAGTAQ9r+R5FgWyECnIydBq6ovbBekZCs8UDI870F/Ao8rt9/AE8AiwEt+jICPO9fAnYAHaANPAZ8JFq4fo2ARMY1gB+BnTLYcz8DngKual/WbxHggBR4W8anASVMCfmUtpN+iwAf+mPAD8DDkQN8BDSAl4Hz2k77JQI8AB8Aw+K+A77SviQwdg4YipJmfYuZ1d0aWu82s46ZtbW+a2ZPm1nTzK6ZWap9ZmZHo2tra3Ubn5iZM7MhM1uQcd7Is8F5B7RvWUAsmtl4cP2mBcB78FBk4J9mNirjmjrvW52zpPUXura5WQHw3hsxsxsyfFnGvaFzhsyspe1JGR/SZHfdVFgL758OQj8zsyuB14m8fDaiyYKOOQG6aQDwHd4VeLMto6aD855V89eMih7doqWxmQDwnf0m8uj54PgZ+385E0TBm13yxUhdUVCn8ftkiI+Av5TZMbPndKyjZmb2jAxsmdn3oosH7nRdUeBqqvYeAY5HI7xPgWs6ngLL0Shwu7bbwExQO6TAYWBXHcVS1QD44etbGva2VfpeB07qOMBPwN/BbxeMBFvAZeCC6oNU6xN11AmuhmJnDDiibS9+vKtaPwmASu4TPUTXNDR0fh7Yp/s2NiIAvqw9Lgp4z3lv5i1uPGWuizYN7QvvXVmd4CoOfe+lTuC5mQJ6n/fySQHREp3GRK/KosBVmPhCnnovzgMLek4vAocHa1FUCBPiEQGRVtF/VyH3fabuCIxbwGwB4+MouCAa+YQYvmGS9QbA1/mjgabn988KhDJytzdyJqLVPqnKpangKgj/DPgYGFHnWlJ95kt4P0yITjSajxLiKUVFqUhwFYT+JPBKwEnP005Fkx1ZEFG/yegOMCHalRocuZLe9yO8bQH3zwHfBZwtLVrpWbeA94I+Z6LdaJlJFVdiSi0FXgV2ByO+28CHOWTttEtkWI4oOCd6tQT4iOiXFaWBK8H7YeD9gJNO2fnaCtz3z3tSynAaDX5Wi4LlaJSZin6TRV+LriBomd7P4/LEEPAz8EmQqFYDcSiaMLmd47XYFL3OBblgWzBiTOpWhX1NvlOlaih07M9Zsjq1WA9wOQRQ//xxCaehcHKgiIZYtNb/MhI6LhWs10NFqNc+HA36kJrZL2Y23KtwUuTB05HQ0TaziQISdvM+23nE1oYE1auRI+Z6dUQRff9KBWpNknPfas7YHznjbq/O6PWBxyK97kYBvc6ft9fMLqrtLQHCpTJ07CXxjZrZzSjxHOzR+/68Kbt3merxXr5fE10S8nTee/XS6Vizv6xONAp47WvRaEkt0z4K3m+uy9zDUJ7IdDmFjj3A68Gsbqax+Zp8xJBjhHiiS53wTq46IQfCTt7uNrHZKPgKq4IC8T0PRvnppmi7YkIsc2NXcOa2qiRYiaNWe9c+2mViczaY2HQFW2MFI4q0ltZTwYRLW/3esxIIvSQXP1nJBm+f3SdZd43Wbt8I+ST3InAxKDKcvu27HkhhG2nxhdCwqkMLCqhDwOfdpPkYAH+T7fpcbUeUSRM2x2LBWwLgd5Xgd2LtoblK/Z1UOQuzDtHQCOy0PB9Le2HjDvCahMjhTfy/gkw6w2HZdI9Qs9p3gg8CD6z1x4sV0iABloB/i3wo6TbASK/KOdCsyJeiSZ8AYEX/MGGD/wwNABgAMABgAMAAgAEAfbv8B+k//SIsA51EAAAAAElFTkSuQmCC",
    ["bench"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADuklEQVR42u2bv2sUQRTHP7O3KfzBJdEYQVCMKIRYqGghdoJaiY2FIIIQAv4FEXsrxUL/AsXCP0BFWwOCoIUWgo2NgiBqiNGgJtm7scgbHMbdu93bX7ncDAzZnZ25efN9P+bNexOltWaQS8CAFw/AoAMQVjiXsgBXCX2MQWpbz+USNehGMKyI8wDbgFsy5/sYKdDAfiACZoF5Ryr6FoAAaAG3gUspx2hgGmjI2A1hBJUsZrkDV5elz4EquF+lBLSBd8JRgEXgjQWMBiaA3dJ/RdqV9b3vADA6vuq0N4BXwBmnfRa46ahBywGxbwCwuTYmhm3S+r4J2C4LM6pxyPo+BIwIWAuy+FIkoYxt0BA6BtwHjsv7NqtPBCw540ac7z/k+RMwA7wsQxLKACCQ+gQ47SzKBqnhjOv0/QtwGPhctHEMSuB+G2gCJ0S025a6mdpIUEf3uxZgxoGD8h70gw3QsqVtkednwFxKETYqtBe4bL1H/boLKOCpY+HTlKMCQFskQvXzYWirJd7dOGm8v9GNdhrUVi2iXyUABJZhyyr2dvktXE3j15s+SzG/bde09KhO84YpXNisXI7z/iaBkykPN6bPEQfMqAdjqGMcs1R+gBkwBQyLH5/FCA0Dr8W50TkNWFuYcQ54npExu2RLfpHFETITXAeuiZQspHRFlbVXN62F96rT9p6/JJKVhY6mSNRj4LwlmToJALP4KeCtpf/9HDuMhInTwF1XDcMEIzYsz6uOYYob004QSVXCLpLGjrn0tKTPzji6klRAAw+Bsxsk9PcROAZ866YCNkJDwAVgn9U+BlwRRI1qzImrW9qZvUPpRI9R30XggRyo/rcfWussVWmt5/VaWZG/VzP+RpE1Cz0qrj3sYkkbjlUdjdHtLG5u0TGHtPS0kmxI2MXoRM6EUcI+HcWc6asAIDc9PjfoAfAAeAA8AB4ADwD+fkABNz+CCgFVReUIigBgWbyvlRoY+DNv8DQPAOacMAOcKjuN3YH+Zp74Q1hA4mNCqjeCg2oE/7AW969SBZKCr5UCEEnU6A5wo4oLTXQPv9ciAb9YC5tTU8RX160CJnNbR0RoaD3YAE3FCc2cyRa/C3gAPAC9A6DWGf2qagBWY7I/dd63z01PkBHpPcBmK+evK75mUzg9WQFosnbNNZKqgO81ApCfngx5uEDya4/0v/JBaz0u7arivGAh9GS5KmtnjS8CO4B7wNeaYgGF0FPEXWFVsyHMRU/Y4wSNblnXihfcMz3K/+us9wQ9AB6AQS5/AUUSll9jDk8jAAAAAElFTkSuQmCC",
    ["bolt"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEFUlEQVR42u2bu2sUURTGf/NYJb4FjQiiJkEbJWAnKDZi4T9goRbaGBUD0UJBsRECFgEFHxBBBLXx0dj66LXwjSD4QBALNfhAE6LZ3Wux58CwrNk72Zk7k9lcWNhsdpk53/3O+b5z7x3PGEM7D582HzMA5PB+ApcXDHMUvAdU25UBAWCAfcAlmRjPCeo5UAFfZn418Br4DnQBf+T/psgM8ORVAq4Ds4FnwLh8boqeAgFQAU4AmyTg8XapAQFQBjYAx4G/MutPXN6bnyH1FYTLkgImC2UKMyx8FeCMMKAS0X9T9BTQvN8KDNQFjyv5ywoArexzgWF5Xx/wRJEBUM0/B/TIe7/uXh65TAU/A+rvAPaKAjTy/YVkgC8z2imzX53k2l5RAVDqdwoYuehDfIeGZ6/Qv9Kk5XUKTNrNkFK/G3gOdET8f3ToTfwG1gEfI6yZ1gxQ2RsW6TOT5LgnBfBnUVRAq/6AmJ6KxWqP59qd+ikHvwEYkvc21zJFsMJK8ZI0OkEMeSu5lsEwxap/UhhQtriO1oZP1FaC4jRGnjAsFwD4EvBG6fErlqu8GugHYHS6yqAnAMyhtqzV3cTxNWLAD+Cp5fWq8puXwFFREJMlAKHM/gXgoCX1kxhvgV5JndhFNCkAtOpvA+7GoH4jJlRjfG8M2Ay8mqpxChNudK41MTs2aWQDXBmYBRyR4IOpFkI/wUbnPLAsRt5PdVRk4m5LuoWtqECrKRDt8W84yHstfCPSM4y0uqXmJzDzyyx6/KQBOAh8TaJhanW2DHBV8r8c2eOzcYpxh7LrotBfVScTH6DUPwacdiB1yq4XUvXH5DOTtRVeAXyTmwksZ35ezOuqtleAPcAvS6Y58wGLLKhtIvl6B9gSwyso9Q8DZ5OiflIMUPsat27Elbx7EnyQZPBJMcDDfmVoIfAGWGJhmLS6j4jV/ZLGKZIkNNvE+F5JXraFLwT6gc+tuL28LIsDrAEWRPS8GfWvADfTCj6LrbHlFic/VFHey+ynujrsOz4PsL5J2qjkTQC7IosjZroDoAEstqj6ATAIPJQ0qBZha0wB6J1EOTTvHwCnktb7PNSAkrhA/rMz5Imr7KuTwWkPgGp3h6hAIwB03+AA8M7VtphLALRvmN2goCn1b4nkhWlJXtYAdAoLog5Qu7x3wP7I4SmKeESmq4GkKc37JP+9Ip4S09leVQeAdnmnpPKHrmffFQAa8Mq6ohhSOxA1mKbVzRMAPXV/jwI7Izs6pogAaE7Pp3YcPro40i9+P8jiQQnXDAhkLUAN0S3p9MKsqO+SAQBrqW2aIr39IZdmJw8AlCKLL7vTWt3Jsw/YLgEPAffzQH3XACwFHlPbR/DzErzrh6ZU672sJC+vT421zZOjXrsDYGaeHc7h+AfjoyXfDgQtLwAAAABJRU5ErkJggg==",
    ["bot"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFVklEQVR4nOWaS6gcRRSGv6npm2tuIooSH1EJwcdCEHwsXOjOKCiCG6P4WPggUaKI6MKFG12LYIwRFyriE3ygoAsRFcSVC1GCqCCKBiNBUSE+bszMdEnBf+Qwdt/uvnPnlf6h6JnurqpzTp069Z+q7sQYaTMCLUeg5Qi0HIGWI9ByBFqOQMsRaDmyMbR5EnAJsB7oVhi7A/wIfAjkHAUGOAd4HzijYb2HgYdkpHxep0AXuE/KD4BYo+S63gOcqN/JK+bSAB1gUb8HFcXet5IMcbIMwLwaoA+8CPwKrNP0KivDo5z+x6MhBnwA7ASulULDBrY5fiVwHDOAzhqnw3WD2GfA+Xo31fkNuBT4atLekK1xe7na9MufR5oaR3SdCWQj1g8F8zkqHpS93y8Z4a5KUw+w1WSiBsh0LVO0DMu6DisY9cxWiKZYkBEG4zZAR6Nkip+p9bvM5YsEPQQsufbQlLhYLLKJB/SAg2KTpk9/XEGw4wS7HrgTOF3ChwZtJAE3yxiGNHq/SKEmBsjlOd8Ae4F3JYsRrTUzQFBnxwOPAtuBY5ktpJXkOeBB4B9HsEY2QFBDaaSfBG7X/VE4e5HH1B61AhijTPUfB+519+OoBsjktrvkZoOS6D9t5E6mHcAzdWJCVtGoLVtprl+nez5hSb8PMz0kOY4ZkjXpdJPiwYFKchZjXKlkul4dY+zHGHOVnsoDFfXHXZZijHskm5evL5m9DoUl1LAwbqnrObb3DvCEs35nwiX1+beC3keSL5eMXcnsdShEqOlq3QLWtU/R1u5PoyAZ9g3J4WUeWzocnTGmecA4EhUOI3Y898jG2HZw7fudoHHXnQkDdOSWKfVtulcwSt01NUBQIDHiUxfGvjaLkKR1+i3gkwZ1twK3Sr5Xgc8b9O/l9zrkTQyQiVQYyUlLCw0U2AQ8ppwBbZHdBnzsBCoSOBfp2qtts4RrgJu1i9TEE2zJNh0KWWEoUaKvxOcijcYW96zKAJYmb1fnfwJnAVcVUNYiWc6T8suqey6wTc/qbJvb8y2S/UINSL+oblbQQOrkFiUUG2VJIxULNfNtn+ouSun1zkNWUmLRvbNO3rKxgQGs77uBG/Q/EaanlMxVGuBsYI/r1KPTcIm09y1Hr5Pr23tWt9twybV6m1QMj+gI7uuqKXCBlLfAYac38wYjSLZVtqSpWOkBX+had5trVuG9CBnCdFvRA74EblQqeUSlKRHx6fLwvXHW9Rg4+Q8oHnw//FIoqfyKlqMNCkppPcclP1WwQLng+ujVnEo9V9e80JOiKpiMOyT7BumS+MT/ECoa66wy+KVA84Lznm+BN/W8LKjZ+v4p8IYMMdBp0dtO3rrxqJbsGWsLi+C/A3foW4FTgdeA76RA2XSyY7KDIk2JR5wAvAT8NC46nK11g26EEgl63t2vs0trJOmQ9vSa1J25bBB31GUfTDTxorCKujNlgDhCGjtK3YltiIQZ2Ro3bxmrB8QCN1ye8md2nlbboWvjQ5ZQ8dx3YAejVmdbze+BxlX6uqaE6QoXOyzulJ1EN/KAqOt+sanNzrqXAbv1XdDhKXhDrs9s7lLa7oPnz1o6vQ6rOhoLLpV9WhS5N5Tu/qDRmIYB0m7TaU55k+11pfR/VfGHrEYnXblTGunLRU4GjqbaZsm0YMobkUoc4mUpX7b79B9CjQ7sJOg9bXNZHMiHUs5pFVPe5v9unVpltchTrHcG11FZiDHuijH+EWcPyzHG+yWjyVupW2eVX4hs1RciKSacMgFGWQQ7md6vZOlZJU7Dsk70O8G5Q6DlCLQcgZYj0HIEWo5AyxFoOcK0BZg2/gWMhXXN3WEjSwAAAABJRU5ErkJggg==",
    ["box"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE10lEQVR42u2bO2wcVRSG/5ldGysUVgLYUozoEEWsIEJhCUFluYUGpFSIuKNHECmgmEdDgyigQjYFEqGioQtJmlBEFBQ8xEtCIkpADhGEIhCvd+ej4Iw4uuxr3ivvXmnk8XjG9/z/PefMedyJAE3ziDXlY0bAtBPQbnDuyC0AkpJGhGjICcZ9ALck9Q66CUSmdYmkRUnbkj6R9LCBb9UuE1DHEQFt9/sx4FP+G1eBDff3tj1TuWx1gG+58yXgdWDPgN9x5wDngNU6iagSeGyHgDlgE7hmQLv8f3Ts556RtDSAxIknIFT3DeCKA5qCvwG8ADwDfNPn79eMtLk+hE4kASHwVVNp3MqmK70DHHX3zgMvA7t9NORKlf6hDjvvODDngbXgOf/sipHTCUirzD/UZedfAScD4NEQ7Vkzsir3D1Xb+a6p9vyYdhwFgE4aeZX5h6rtfCXnSnlAlfqHLMDz2nkRW83rH1rjakRWge4CTuW087LMbZh/eA1YLlMDIjvuA94Dvu0TwGS18yJEDPMP6fgV+Bg44eTJTUA64Y6bYB/oWSDzLvBAHRHbAP9wCDgNfG8y7Ts5fwAW3CL2/X+jMq80V35QUlfSvmVrkaTvJL0p6aqrLdSR0yc2f0vSX5LeknTR1RcSyyyXJR1yGAqlwx0DGLtJnpD0k6Q3JC0ZQZhgVabvsQGMJW3aAjzvrqXkdEeBz0JA5M57Acgzkr4wYeacIHFFdYRE0oaky1ZPWLZr7SEyl1YQaUn6TNKLkn5zVZwVE+ayCZc4oaISgGMruirpnKTzktZMM9PxtqR3Ms83hsMRcMk5l4t27f6K4/Ysccdjdt8Zd/134LB7g+R6C/Qj4FIgXNlxe5H84tW6COiXyRWN24vkF+n5Vp0ExCXG7UXzi3aTBBSN28vILyaCgDx5/T1G3GbB/GJiCMia118Hvi6hjpCbgKqaEAQB0UeSHpX0iqQbFj8g6aikY64jhKT3JZ2wCLNj9yZVhdlxDXF7YiA6BuoRA3nbgHft3guSHreI8roLonoHoTnaczH6LwZyV9JpW/U/JT1lyU07IObA9AbTcHbeiPjbhbtIWnCJDgd5f0Di/ENIUDLbIDEjYEbAjIAZARNOQFRCpaeK0cojU5zhHZ6Orh29igugWYH3JO0NkLkwAWk83rU4fcs2OaXv81ZD2pvWJPctunzOhd/ROBoRj1kNvu1KzoclnZX0uU2a1LzDy1eIe5LWLY/Ytv4FJgdGTFS0KBpZm+lL13nxxYoLwHqGAmju1DVIsR8KOlZ3gl1nz5bRGgsnPw5sD5h0x4QaVQDNQ4Dv9i4CZ4FbAxZjA7i77PZ4yOK6TRZWem6ZcIvuuVYBAsLnN60PCJDYgV3bHCFzYQ2ICgjkV3AcAsLSWlbCo6q3yGRRydA/zI0gYG5MOx/X5CrdJNXKIWy6SiEB97qVy0pq1OQ2uazqeqSPBvzhyMxjVhOxUXJc//Aj8LSRkY6bwJMDSujjONaJ2io7rn+42accXomdN7VZeph/6AzZLF26nTe5XX6Uf+g506jMzpv+XqCf3Z4Cfg4aoFtV2fmwo+5vhlquT3Bc0oeSjkh6SdIHTXw7VDcBviHTNbALlm226+4JNElA+OVYPG2fzYX1Bqbxw8lGgc+qwjMC/h3/AFd6UK/AFoI4AAAAAElFTkSuQmCC",
    ["caliper"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADP0lEQVR42u2bz4rUQBDGf51EL667roiPoAhe9KDi3bfwKIjibV9Fds+KvoI3vS2oi39OioInUWQPK8gg6kzSHrYampDMpJOeSfckDU2HmUwy9XVV9ddfJUprzZBbwsDbCMAIwAjASloqPbiWreAeCsitYx0jAGb2CkfDtfTr8tmrGEPAzGBuGdSkFzLuAi+l78o9g8k9qiERMjP42QHYHLgKPLdCIAWuAQdynIccAmaWHgL35PhnwzhWMp4UT0hkLIDNGHKAmZ0bYnwuRmx3TIZJCLPukgQ18M86z47teZ6grHPSGu8IGgCT7T8CE+DsHIOiblmD5U9ZoKTADvBuQRIzHnAaeCKjjp0IGQP2HdbzDJiWfh89E9ywqO0iDzgTWsz7AKCwDF8EQM64GRoBGAEYAYgYgLxi+dJDAMB8fkmWvbxEhgbjAUp2dPZm5tcQADC7v9fAnkV89oA3Ie7qlkGEzIboPvAId0lL1bBAVeo6dCaoLMObiiFKAJxWfD+Ta8wsLyxCBkBbiS93EEK3ga0KL9iSPUIGHInxvXmC8lgcNUacAx5zrCZRsSGaiMgC8A24I7mmF0/wCYBRe58Btxx+dwhcAX504BlJQw9dGhNUluB5U/5IUWOMLZ3PgPPARUs01S26ke1V35UhDfwFTlkSGnM0wUTO25Cc0TYMLrQtvPgKAWUlvi8yaocZmciK4ZoM7fsiPOWBSxUrFAB8eF7RpvCSEUbLG0jt82oNqpSHgqoO41B89bES5X0DoFucuwO8d6gXzpPdVZ8AKLmmdhBYUyFC+y2ZbCfZPfNs/G8hNJvyx9IKrlGUKLbmuOiaOiyD3mT3xKPbK+APcBv4Dpyoub5hjKlQ4rvAB7nG1CI1TXswj8iYTc2BUNvLQoieSozmVmntrdz7K/DJyuDRPyOkZXYPgRc1MVourQW/HW7jCWZtropRu7Q269P4ZfIAXSqh1ZXWCk8EqrVqHWtdwJtqHXthpLNqHSsA3lTrLOLZ76paRw9AW9V67QBwUa3XEgC6UOKxPL4ipSfY8npC4EQldg8IvryehE5UYiqN0eB9g+DeGFkFAKokWOqhvTTViaisSwiMzwmOAIwAhNn+A3xnITx0r1chAAAAAElFTkSuQmCC",
    ["cat"] = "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",
    ["check"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADfElEQVR42u2avWtTURjGfzeJVpyMRZ0zVnBrhQiCQ0EQRwXRQQVTBxf/hILubiLp4ijSrTiIrn7Q4lJ3h472QyeFNjePg+8Lh5C2N8m9aZKeA5d7c+9Ncp7ffc95zvsmiSSOcytxzFsEEAFEABFABBABRAARQAQQAUyOnnIvb6hMmPi2HSeAjlMEuPgZoJ5V/KQAqJj458A68BlYAU5aJCQHvlvSOG8V29/S/5ZK2rXjh3atfNBnjHMElIEWMAc0g/Hv7UIwH+zbkjGtCPmYrwHfgGoAoARsALPAlgf6JM0B3udp4K2JT4Nrm8BV23PYhDhuADyc28Abe8qtQMc2cNMioJzFDUpjJr5s4pvAvIl3oSXgDrBqzpBOmg1WTPAi0AjEp6ZjAfgY3JetjZndNczi9iS1bS9JLzruy7yNgwv4U64Dn4LzqT3tJXv6HvY9CRp1AC5+FngPnLG5oG3XvgJXgrV/z2JGGYB7fdW8vmavZeK/A9eA34EzTEw67HZ32p58zSLBneAXcA/YCSJiKPWAnvPtAe3upS113esF/AGuWwSUs9pdHgA8JNNDM6x81vivgPuB3TmEJ8BaL16fhw0mtp+RVA/OJQXZ3ePA7sL9U7t+Iq/vzHJTyfbPglRzxcSXcoTQmdp2en2zX68fBICLv2idUZcOlXOA4Dn7nKQdy+tD8cs5fldPALxjdevIrnVsN0cIDrlm4r2w0bLjVUlVu6+U9yozawcTC3sF4vOIBBc1LWnNPq9lACTpp6TzHaCGDsDH+kkT221y6gdCEoj60DHuU0lbki5nKWsVDaBzxs8DQhJMZs0u4iVpvohJr18A3ulyThDcxhb3mfEbwxDfK4C8IBSW2g4DwKAQQldpB1s3r09GFUC/EPz+WUnbgde73X0pYHFVGIBeIXg4VyX96OL165LOFuX1RQHICmHJrp+yRY17va8sdyRdKtru9tsG/XVYQXVmwc55wdKLk48shZ2y1DYNUtu/eaa2RWaDg0SC+7qCce+ryQfDnPGLGAJZIbSC8V5YanvUAA6DoKJT2362IoqiiY3x1H7BaQB7NldMAcvA7aDsdaRV2aKqwklQrHwH3LDzGzYRbg5azBx1ACGECnAXOAe8DsSPRD3+KH4XGBnxw/qXWBKU0tNREj/O/xCJf5SMACKACCACiAAigAggAogAIoDB2j/NhbXpUJrsrAAAAABJRU5ErkJggg==",
    ["chevron-down"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACF0lEQVR42u3aMW7bMBgF4EdL8RpkMAr0BuneoScIkCN0Sgb7Iu2e3VPuEPQS7SnaMRmy15Zfhv4CBMJ1RJn8acCPgCDFgsX/fSQFSHEgiXNuM5x5E4AABCAAAQhAAAIQgAAEIAABCEAAAkj5XnNiOSbV007sbGfHAQBPIPzkelJnQLDOrgF8sc6CbTVas6eetEZy7Daz/TeSf/mvPZEMdi4kXCvH1tr+e1TP3GoZVU9q+E8kd9bZxvZrO9c4IvThl1bDboBwP6jn3WvNEqY+AFza8cam3wbAEsAaQGdLqvRyaAFso34xmP4fopqzLoFg04wDcc+ZEI/81kZ/a3//JrkosQQwWOtzCzsM74Hwv/B93z9JfhzUitwAiGQ9EcaEv4ruV0UAeoTGESElfJN6/alFeSEUG/ljATwQioc/FqAkgkv4HAAlENzC5wLIieAaPidADgT38LkBjkG4qBG+BMAUhHmt8KUAUhFAclUjfEmAsQgPJO/suPMOTxKh8K/Egj0id/bourRH2dbe5MyiR9nOzv0CcAPgNXrlVeTZumSjFd8AWNlnMUL/am7rHd4DYAxClZH3BDiEsLFz8xrhARS/B+y7J/Rvln8AuLXP/wD4DODZkDq3gir8VLZHaAF8BbAA8AjgxXPkawIcgnEvpq0cuBncBKuMxCnNAP13WAACEIAABCAAAQhAAAIQgAAEIAABCMCjvQEUlAItcDRJKwAAAABJRU5ErkJggg==",
    ["chevron-right"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACNUlEQVR42u2bP07DMBSHPyfNzIQ4A8wwcAIkxILYYKYX4QDMhIUzAOIICKlTJU7QEZA4QEjN0GfJqlgi/Oc1tSUrURLF/X15duOfX4y1lm0uFVteCoACoAAoAAqAAqAAiHbvWjuASUTxS9k3gN2mCDAifh84FvFG6ugBVCL4BpgDr8CTB0YdBBNwMuTC/gB4F7E/0s3ugamMCUtNXaIKHPoAO7LfieAOuAZaoJc2zRgBOHFvwDPQSAS4rUoIoccAN+BdSNg3XjfQCcFaG7oaqVhrW7sq3dq2lfO1d22WGuvGRsSphxDz5hsBIXYD6iGkaEQ1hFQNqYWQMtxUQkg96KiDkOOvRxWEXC8gaiCQ8S1MBYScAIZCqGJAyA1gKAQTGkJIQ+S/XkIls8RWZo1LOeZmky/AufgLhDJVtNjiVgTX4hzdyvGliO+AU+BKrq3GuC7gC5uvPWG3v7fmPqnyBP9bGnnSU+DO6wK9RMYCOAS+xtgFJp536MQ7U7UGZmKxf4YUH3NhZOhv+Msu6+XcDDgBvtcWXEYxBgwRX4cWnxvA0Cffj2l1OGvY5wagRnwOAKrEpwagTnxKACrFpwKgVnwKAKrFxwagXnxMABshPhaAelPEx8oR6lnlCKkXHztHyHoZY7VG8bFzhHovT0il+BiOkEuTewTO5NgCOAI+BEYP40yT86OgAS6BXeBBnBxVTz61J6g2XXYSUXDtpc+pzRU25bM5yvcCBUABUAAUAAVAAbCl5RfV1tm5vL2AswAAAABJRU5ErkJggg==",
    ["chevron-up"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAB0UlEQVR42u3aMU4CQRQG4H/YxZaYiJ5Bb+AJvAOdhV5ELyE0egZCbUehlUewtrAXl9/CN8lmEwmDMG+Uf5LNTsLCvv9jINm3G0hin0cPez4EIAABCEAAAhCAAAQgAAEIQAACEIAAPM5feRZQO4df2jwA4D6tgMrCnwI4t/DBtn8PUANoANwCeAEwBzBtrYS8CCRzbrXtr/g9liQXNh/baxXJkKsmz/CfBkCSH14I3uEbm9NrJXiHj6PxQvAKH4M+krzrhM+K4Bn+ieTAjpl4IXiGP7Rj+rYfeyB4h+9ZqMoLwTt8fJ8bQgnhXRFKCe+GUFJ4F4TSwmdHKDF8VoRSw2dDKDn8Jgi9VITUYqrM4TdBCCkIKUXEQDeZw6cgzEgepCCkhj9rXcouW9fyuw6/DkJsqlx2VuvKbd2eYOzTDWzeAFhYc/MZwAWA906ndycdPPv8CsA1gIn1GBdWEwCcdGreWk8w/sFMW42MV5LHKeJbXAlxpc069QxTfgIh4VHZKNoHMAIwBHAP4C3DN/9TPcFWwAjAEYAHq2ft+wwpAKsKKemB46R66g1PEG9nNQWE/1U921gBujkqAAEIQAACEIAABCAAAQhAAAIQgAAE8JfGF9Dn/WxEniMlAAAAAElFTkSuQmCC",
    ["chevron"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACF0lEQVR42u3aMW7bMBgF4EdL8RpkMAr0BuneoScIkCN0Sgb7Iu2e3VPuEPQS7SnaMRmy15Zfhv4CBMJ1RJn8acCPgCDFgsX/fSQFSHEgiXNuM5x5E4AABCAAAQhAAAIQgAAEIAABCEAAAkj5XnNiOSbV007sbGfHAQBPIPzkelJnQLDOrgF8sc6CbTVas6eetEZy7Daz/TeSf/mvPZEMdi4kXCvH1tr+e1TP3GoZVU9q+E8kd9bZxvZrO9c4IvThl1bDboBwP6jn3WvNEqY+AFza8cam3wbAEsAaQGdLqvRyaAFso34xmP4fopqzLoFg04wDcc+ZEI/81kZ/a3//JrkosQQwWOtzCzsM74Hwv/B93z9JfhzUitwAiGQ9EcaEv4ruV0UAeoTGESElfJN6/alFeSEUG/ljATwQioc/FqAkgkv4HAAlENzC5wLIieAaPidADgT38LkBjkG4qBG+BMAUhHmt8KUAUhFAclUjfEmAsQgPJO/suPMOTxKh8K/Egj0id/bourRH2dbe5MyiR9nOzv0CcAPgNXrlVeTZumSjFd8AWNlnMUL/am7rHd4DYAxClZH3BDiEsLFz8xrhARS/B+y7J/Rvln8AuLXP/wD4DODZkDq3gir8VLZHaAF8BbAA8AjgxXPkawIcgnEvpq0cuBncBKuMxCnNAP13WAACEIAABCAAAQhAAAIQgAAEIAABCMCjvQEUlAItcDRJKwAAAABJRU5ErkJggg==",
    ["circle-dollar-sign"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAALM0lEQVR4nOVbC4xdVRVd776ZaTv90A8FoVbbGVoxUKF+0Rr8VSQhtloTTRoNAlFCokEQ4y9GrQ2IRKMg+CfxBwk/SWrAID+pVRRDCiJtaAmWb4HWFmxLOzNvltnN2nFzeu59970ZRTM7Obnv3fNfZ+999t7n3AZJTGQqMMGpwASnAhOcesa5vQaAVKn0AegFMAPAMQDmAJgOoAngBQB7ADwJ4AkAewEMKzFp14j/qwA0NDgf4DQA8wC8C8ByAMsAHFGjne0ANgL4M4BbAWwGsFuAeD/jCkRjjLtAQ2LU0v8jAbwFwNkA3pOUrdORT9DpaQBXA7hWYPxD7417RscDiMYYAIirYWx9CoDzALxB71uJnnEO8Q5ZMXnnqGZ4fwuASwH8CcCO0LYB0T2R7CY1w++TSd7If9MQyRbJUZIj+t8pjaqe1R9O2lhH8m2h/54u53AwdcMBpjdGpMiM1b8KoF9y2kxEwv47bQPwjJLJ9YGQ15TeMBE6GsBAyLO+IE4YlULdD+AbAK6QmJiiHeqGARodAtCriQ5o4h8Wq7YEzKh+WzmjBwHco/RXAI8BeDQAlJIBMAhgqZLpk1crbyj04aJxE4CvqP3uQGB9dunV8wSSd4kdh8Xu/tvpDyQ/TXJpph0DvY/kpCRFsfL0WpLnq70oYi4iRg+RPFXl+zoVAdQs6HK2hOS9YcKjyeQfJ/lJkgOhbiHwmvrdUOrVxHvDu0LlvLy3MUjyPJLbAwixX3v/vm50AmoqPBvcYpJ/zEzeFJXRL5MV7wl12/VRlHBKM5nQ60hem/TrIOwg+d5OQUCNgVmaQ/KazOT9aWw6I6mTa89X2speSvJOkl8O5cvAim3OUh0G8XMwniS5rBMQUJHpg7XfX1JnLn8+cfu/KuGWdtxkzxuCTFu7F3ZY355nloDwF3Grc1DXABR6Lid5QJP2/d2V0MoEsDqAzif5bMK+mxNF264d/+0gxDEZXRYUYuW40GbyR5FcnyDsz9UdDrYRFNr2ZPW21uSAXLoggNnS+Oz5oWQu2VSU7I5uXq4E8Fbtr81g7KwBcFWJ/f6iXTb8bgTfoayc7++5lJK/uxzAT4KNAPXxWQCv0LuiE2+woQHNB3BBKOcGjnlp36uwxaNLbC7wAgAnAHgZgEkA5gKYmkxitvqanjGSRlVvPYDbQj7Vv7nUlwB4u4yolhbMDKn3y38o9xdYzrrnBEXnrLWX5LtrsKvVP4XkHRxf+nhGpv3/R0juT3yRR0m+skoXoGQCttXcH5SLK6vvynhxg6ZMU38+DHo4yKWnHKVlYnKnyKy+aRl9ZWk2yevDorlCPKNKDxQljHEigCXB5zbZ3AXgBjkxzRJ31t6fBeBCsWEr+O4jSq1MXfcnRipST0ldl3GLFVwvkShCv+fIWastAk2SVwT0HcmfkpxSsvr+f6EsMt82x5NsLJ8oET3ngiNJ/ibhPKPjyzigJ4PJZGn/Iqy+uZ+/F7ruEaYraOVXKTjiLqzR8wBuVLjLaBaA1VKEFOcYd/1IfbVK2t4C4MclUSB3k801/p2iUY2Qd5o800OVIQ9FxdBiMHyM7iN5bBvl1y+vLZXfi5Ny02Wy+qoabaq551cZNT3KXx7ad911m3RXLQ44WUg1wvMhAFuDXOWoR9uQB0Ss7MOyF4oQNJmfBEqg1ZtUwl1xlSNn5fKhkJnFHo7yNQbwRnF2DMIcpKJEARaJYbJJneeUn1Mjo2x2SXwKKcVcyNsHGfOHNNiYcvVSAAzAfyr6FGlaEmWqBGAwDMomtU+r7+/KyAB6XL+de44T+q7Jq1aRmmTceTo9uHGr8e/67wtm6VW5Cj2Zd3Z4EWlHaLAqAntA1pp3ZAOZAuAinRHcJW54eejXFdUk9XuY2vHYYafk2+QWxR1nhoVM53WQcgCYqRrpBbFyO7KV/QWAjyX2t03+azr1cY1uLBkBsDJ3Bx3TEgDfB/ADcUbu1KmMdolzDQCnw3MFi8w7UxaRfEB1yE50fpYcXFBAH6YBzcj0W2j7nCm/YK7E59sA7pD8Onh1qJXhVuv/ECoy71LPKx5mVFFDLP45ABvUtsskNSBPOYr5UQ8skx0xP+xK7Sg3Xosa1wJgOFOmDvIua08BWCFOeE557gZXtRXzHTwXrSUKw/fWXIxY38kWp5YO2J3ogaaUFDoAwezy0wGcJJ1wvLbIhlZiYdL3kBSXA3V4kFk/iDlDru3GGvpgSmZue+sCsC0BYJbY794O2a8pxWYpksn4AzJUXFk+IpCiMXaRDkaiUfYBAPe1sUWg06VU5n2LfhEVmXdmvSEBYFFFNKdKERUCuU/KtU+nP6kl6GX6tXq2ZV4sTe59FjLSqrjRyw6oP9c3FMilFSI9GFjZTdrBDragKO9IXOEqd9jzPAK0QxcnPB9a1TIujONdGPp2Rfy3uiKwPnPhYZE4YXebI2nf/nL5/i53fue7xFDoc564xSdh73dWbMmFQBzUeB0USCdtqwvA/WK9/rCKxnpvBnBzG4eopU4XaDDpmf9ohTM0N9gIrwkxwngRYkOFs+TjehOAxaFOQ4s6XBeA5+VTnxomNUca/aY2omADX6vrMLmIESWbrqAcYAuYXqe8ZjCL3fhxY+zmIJ5pxHlEZZfJ0hwJ5daVAse8z/3REKdzn/oekseEQ8y03pTkFHc8IkBUoNPjkc02sQA7ud4Sxt7S+Ac6iQkSwO1B3ptCc6m4wlcgpckSkwNaraqUo5jvcn8ghMTXBhFLOcsV6wrpgHip4tYQjarFARCil4WoSuSCwZJzN4sIbQyr5xHlNEJUFiuMdWKZ69qEtpvh6P6RsPoeyzwtOedsGxZv6HliMmhvcG1FiMqOx+8muW+M7P8cyd/quLu/RoisLyyY3y3yg9IjqsJpaNPopYELfGVGFHfzaGxaf7Ji99N1DO5ppp4G7NNh1Y0eVt5s1ZuWxPDKYoH+flWQ97hYq9vFElGSUYQAqa1GGiS109xFbYKkZclC508lAGzpsI04RlN8T4T2hsNtstntACjKVIOeDyiY4eEqD3ha1Oc72u7c5K3roY0G1zSaqgiXq+q0NarDzx/K9o8308zz+6YMIA/vl8yUlQgbcnNJ/jqIgisZV1Bzk/JV8urcckuQd+OsS2pyU9yC7Z7B7WE88W7hZ0L5ru4HIBnQ6wPbpvcE1omt0wFWyayd4Fypuwdrash6Cs5xJDckYuSLc42u9FRd1akNAELHppF3lnCCHaS+I9TprdN5Rp7L8uLNkRU69Y2THwrb9LF1r8ewg2ty3tjpJPeUcIJtfV8kuSABoiczwXhXMHctplC9mGcT+3qwEXx7Hg6nS0vH+5YYwoC90bNI7i7hBOoS5dkk5yVt9Cn1hCt0nvydl4n1bLc5N9xPzNkmZoCdFECvOy90clU2Xo1fqXu6R2t3cKdqJGjyOxXYWK9osTlZdWmOokFmWr9THh7kLvcGD7FHt0Y+pR2r6mgtPyl2dlfY7wCMaHBr9EGED8gB8nLQlyCbFWnaqucOnTd4SKxfW+pi2fILFQg1IBA8uyIB+VsKnT/WzeTH8r2AByqNA85UxNYH5/t9CoTTTgUo/ais0OCnKegSKU58NPw2IL8A4Ffh8kTVwel/5IOJZjA+jF3PBfBB/Y8c4dGeup/o+KTjBxkO6n4FS68K55Vj+miiMQYA0s5nKHJ0vnSEUy7+Vzqekt/PArgSwM91Uh0PSMb2zQ/H/uWor5YDMVUh71W6CWJX5LqhfVKkVys+8Uxg87F/KjOOADilK9JQkGS2FOYy+RADOvSYKtnfo7RTq7tJH0D4zhGDqJ0ckP7XAfi/pAITnApMcCpe6gG81PQvSAp3LGkaEYYAAAAASUVORK5CYII=",
    ["circle"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFjklEQVR42u2bS4gcVRSGv6rumRBMMowJ+CAbjfERUTQmBoIJionBhYKgAVGJiouIuhDcuciAuHDrTheiC1GCG0EwxFcSEckEhWRUHCe6CIoEkzGOGuNMd/9uzsXDpSbT1V1VPZq6UPR0ddV9/Odxz/nPnUQSF3JLucBbDUANQA1ADUANQA3ABdyaAxw7ib7r/wxAYtqW2EIFdBZ4plMFKEnJoXBYVDvjtxH7LUzgTMYzjXnAWvQAJDb5llvIemAzsBVYCVxv90M7DvwKfA4cAo4Av5cNRBkANJzELwGeBHYC1+Xs50fgfeBl4KuMvhclAE2T+gjwLLDbQAhOruWk2IjebTvtabodahZ4E3gJmHRmU8zEJRVxJZJS+3uHpEn92+YkzUpqqfvWsXdm3b0zkp5xY6ZFzL0IDUjs6gB7gDG738rYaX4CDgMTwDGzeYAh4FZgDbApMpe4n71mVtOmDZ1BaoCX/KsmqZaktkk+aMC7ku6VtLyLPpuSNlt/J62PdtTnuKTRIjShXwAa0eJnTX3b9v1DSZsy3mnap7+arr9wXS7pNWcGbWcW45JWmhCSQQDQtM+xaPGhjUWLbnQ50aBVTXdvp6TTDoSgCR9EgqgMgDDgnbboOaemf0t6PFp4PyY2ZH9vlHQiQxP29ANCP3Y/Ium4s/vg5R+154YK2mF8XzdKOuXMrGVA3NKrP+hH+mPOybUitR8ucPExCNvc4oMpHKgKgOBwVkn6JbLHQ/Zbsx+n1CUIL0Y7jiTd0Ysp9Or49jjptyWdlbS+yABlAfNbYcFWx/mCj6NtuasrLyHSBpYAD7twNAU+Ar608La0zM2NNwO84oIwAVuAa2z8rteVB4AQg98AXOkmg5tMFa1tY71l2WLIOpvA3XnXlRcAgNtcjt8AfgYOlp23R1qQ2LiHXBiOpdq52KU058AAt9tnGPQzJwlVzGXui75vBJY5LSkcgARYFd3/Zh6Or2wtAPg6Gns5sLQMVjio2QhwdZTPHx0AqRnG+j7yA8tcJpmWQYsnlrr6dmoAZG4A4DdgzmlAmpfo7aUu0MmgwAZZ10gWmF/hGhAveGjAdY2kH4GkOR3gDDAVIb1+AE4wzHut+aWwJf/h5qeiNSAxR3M6GmDtAJxgAHuNc9AJcM7RbCorEDocTWILMFxREBQ7wW2RNk4Af0YFl8IDoYPO1jomhZsqdIhB4suA7dE6Pi0zFwgofwGcdOFwCjxRoQmEiPMe4DIzy3BvX9mhcMP23vecCQi4D7g0SpDKzgh3Rw76WxNOkqt6lDMfD7n2tZLORYTI6yVQYfMRIrsyqLhdVRAifoA3IkqsLen+EkEI415hvGAAvyPpO0lLTEBJ2QCEQa6SNOOk0JE0LWlDCSCExY9IOpJBjz/QKzPc74SecjWBwM2dkHSzAyEpSO1HrQ6giBDdWzUtHvOD72SAMG1FUv9skpP7azqfs9YqQTEL/YOki3tR/SIACATkaDS5tqsOvWBq680nlMBSxzIn5ymPPWY2Hzs9b27poGqDqVPP8UgTAhCTkp6TtDpHvyskPWK1RWXY/LRViuiz8lRIeTyUqEeNqNzhyEu5/HwGOAB8YqXxKUteQla3zsjWrRbiro4OToQgaAp4yI7QNF35fKAnRHydfgx43ibXcfxcTFT8ZclLeH8kg/0NYW0Isd8GnraErJjjMiUULbCS+P7o1MesBU/znRZpRc/4SvOEpAeLPh1ShA843xaJpO0GxNw8C56LHFvcjlmleTiKQQqbb1nH5NIogVoH3GWp8wZT91jlz9p11LK6/ZZ6d8o6IVbFQclGxonPpcBFBkp8TnDGkq2F+vjPAOA1IpAU7RzPln5ctioAsuisNCPNVdWHpgcBAPX/C9QA1ADUANQA1ADUANQALIb2D9AQR2yEauSwAAAAAElFTkSuQmCC",
    ["clipboard"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADTUlEQVR42u2bvWsUQRiHn7k9z/iVKIqNYCFiL2JhpWAh8W9QTISIlSgEEU1hoZ2FpZgiamFnJxY2lhaCnYWHUSzsTMSIYHLZfS3uXRyWmNuv2d3LzcByx7E3O/Ps+/HbmXeNiDDKrcWINw9g1AG0K7yWyXi+bCUAARDm+E/kGoSpMAvsAMZ0QmbAXRfg51awAKPHbeAKsCuFK4hay0vgJrDk0iXKsgDzHxNeB+4A93L2+xo4r98jF3GiKIBABxFtYvZfgAM5ss46sA04AbzfBHwrR3wpxQXsC09YVmCsu7NP/T4Y4PubwT2sEFsW6LivHzoGk9ca8lpAPJizwDXgVAKmPdHxgnrjl1pDcpICfATmgYUEeKcA4snPAI8bomfmgasKIXQJIM7nZ4A31sUCRxNL4zZrQAeYA+5n1Rx5AETAK+Cc5X/PgUW1DjuXjwE31D1aGWNAqNdbAL4m+o7jzpS6mADLwDFLP6SbmIikPYx+7hWRJfnXng743xM9ryciYcqjp//pDuj7sp63qp+n9fcg7bzaBcRN3Lp6pzpALxErBJgFDgKTGePMB2Bav7cTqTY2824i6AZ1KMGODqan0TrZvquYOQnszmD+b7VPo36+kVrsFBVG7ZICVRqV+K5AunX2xFjF06DkNM9owOSHbj0gBL8i5AF4AB4AW3pR1FhQDW6ySdRkANLUaF8FAAH2Aw+0308lWoEAR1VpzupCSOMAhMBD4EIFN+2iD4INtIAAuA78AY6o2ZYFOFJ3+gzcSvGMUAsAQ38Nf4ZqdpoanQbF4UaLT4NeCY6AErRVnwwTAK8ES1CCSdW37HJ3uOlKMFZ9gSvL8kGwgUowqfqMy8XRYVWCjIISND4NeiXoAXgAwwDA1Dh+U1cQlEQ5W9uq6qLCBZGwju1xk1iRmVAI61S/0bqz4A50JgCxslvRB53j+ts0/XK1RdeqLVGhMg7ctcb1W8eRafMkb5XYFP3ipbUNqjSqbqvAduAZcMl1lZgdOB9ZsrdXo5I19KtPJulvmEiWWJAHgF2ROUe/QPFQTQBWgBfWuoGpolLUBiHAHo0HQQ0AusC3xHgqrxavW/sXerOkjPcFTI2KUopmHeNfnPTPAh6AB+ABeACj2/4CeUTGo3qOmMwAAAAASUVORK5CYII=",
    ["clock"] = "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",
    ["close"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACoklEQVR42u2aTW7bMBCFHyU72yDNYeIbJMfIxslxsgtc5R4Fuii6zc8qB8gVkr0j6XUzQglCbi1SMxQQEiAo2IZn3meKFh/HkcRXbhW+eCsACoACoAAoAAqAAqAAiGm19NwtKQ8X+SjsAHDk2rol57GKDEwAFxL0UUYYgnDSe8kDAJ7ilJBTeiX9nn/bTt6rSbqJ3xfbVzL6edx7+R39XVOC1jJuJGBL8lOuG0MIaxlvvTxaud4Euf63pyyClMXnE8AWQAOgk4XVKU39lRdvB6CVePG3XsQt4GTak+ReRouZMEz7rffL914OPyWm2i2AIEATiNeEcEj8EPOZ5LnEc5oABgi1IYRjxJ95MxTaACwhqIpPAWABQV18KgBNCCbi5wCgAcFM/FwA5oRgKn5OAHNAMBc/N4AUCOsc4jUAxEA4ySVeC8BUCCB5k0O8JoBjIdyRvJbrzlo8yWhHaIpxUckusZFdXCu7ut6z5IYkOnnvBcAlgA/5TA/F7aVmoyRfA7iR17ae+N7zJntr8VaucAjhTl4fIAwiHYBfAK6sxFva4vRivY4YGBQAbwDeZSbY+ItGHt46WO2HBa/z7KxOxgdLj9HSwNyOiGcg3txjtBYf/s//Jvnd0FkyBXDMs/2pfOYhF4Sc4s+C9aHJASG3+CqDx6gKIHZLmw3CEsRnhbAU8dkgLEl8FghY6KGFGYQ5Hm+1nBwTCLHiayMbSx1CTFLVyPm8ppMzBUKlfTgaVohYeXj/grD3KlWcdYWIfz6v7eGNQdgHP8DkCpFUS6wHsDaysQ7Za21SRcoMRVI/SH7Tdm8PzIRdapFUiivsl8nBysPz3OZhVmxkfMpZKIlMxZJZCyVrz8vP1ZLz0D4YKdXiBUABUAAUAAVAAVAAFABLbX8ASHq6PsCKLHUAAAAASUVORK5CYII=",
    ["code"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAC10lEQVR42u2av24UMRDGx3uXhi4gHoAHoONE6CgQEj0PQHMKdJSUeQO66HQ0VFS8AfRAoKKjgAdAEBoasn++NGMxsvZy3t3Zm5VuLFnnRHeznp/HY39rBwC0z6WgPS8OwAE4AAfgAByAA3AADsAB6JcZ16nYaS1hJDEUiAgtbSs7G8t8ROfv8t+fBthK7RT8Pz0QADTrjD9P8b+cAii45tqJ30/tEIC5Zp81nY8de8gdLgFU3D5KAOVAPOLfVsLOsTaEQjHhVUR0i4jeEFEtwlVrWlVEtCKix9w+mMoUiKF9COAzj1TNEQAAKwBh4BSo2GYN4BzAQisSNJ0/E52Nzq/F90JP28diStXclhBmVgDiKN0QzpfC+Q9i5MPAvPKSbV6IfKACoa/zQTz0XUvSOwNwvUf2b3tOhLBuec5PADeHQBjq/HqD84dJGNNACMVYz9PojFymvio73wb9tSYEzXA8B3BbIzFtyTnXNuScCKHTtOvSgQP+fD5mVu656lxw+63oQ9AEEEd+mThfA/ituS4rLr1ZELqM/FJscmJtANzbofNtEH5cAWG+DULuyD9JdmRx3i8NnE81wx2egimEVc6U3Jb0CMAjAH+Tkbd2PoWwEBDkNvzZtpUhdy/eiDoV59MoXXA+SiFcKcdz5Wgjwv9FkhtoQhDui2htcuR40eMNzbcJvtuMsvs7Ef1j+UxZcryjHG0A/NnxstdlRfjSVY6by9ER9gR1FzluLket5bi5HLWW4+Zy1FqOm8tRazluLket5bi5HLWW4+Zy1FqOm8tRazluLket5bi5HLWW49py9JfoZKl4OhyleKktx7Uz9AORpBrF0+FGrDQnmnJc63S45MsW74noKbcbRblb82nwKyI6YfvVvl2QWA04aN1Yte8IBa6N0hUZYjuBiD52etHhl6TsLknFEZqJ+WttZ+cR4BclHYADcAAOwAE4AAfgAByAA5h2uQQkSrBqUa8QJgAAAABJRU5ErkJggg==",
    ["console"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEM0lEQVR42u2bS4gUVxSGv9td7YNEgg8kMZtkEYgoJoIKIZssAlklS0eiIfiWWelKCGQ2cRdEA1kYg5MHZJFlsgkuBBFMokHMKguVYEhW4iCjGZ1HVZ0s+i+4FJOpqu7SvnbXhWLooqvr3v+e85//nHvGmRmjPFqM+GgAaABoAGgAaABoAGgAGN0R9fGsC2wt9qQAaOtlaWAAOM0tqQKGq5ALuBzSz3n33IB33gH3cq6d1mkBzlv4PuB9YEufLlQ3CLeAn4BTwHRZEMpYQLa7a4DvgHcC57UbwAfA1TIglAEgixTngbeBeWBZoIufA5YDd2Shd7SBaa8AZKSyF5j0XvAAOCdTC4H8WsAY8Io3x2+BD701/I/zmC11tczMmdklM0vNLDazKTPbUfDcIK61ZnZN80zMbFr30BoWfa5VgGwqtt/ohZmv5F/LRYIhXCuAKeBjzTMBngU2FQm+qKSJ+d/LGDYB4oCigANmctwV1SWFLQdaGiABmiy0kjqM+pSczgMx7VWODlIORzW8MOlFgQ1DNmgSR18D3wCrtfj2qGSDCfAZsEefNwK7gZv63XiU6gEzwHbgV/2NA8oTHhsAEXBUmuAZYFYucR7Y+bSA0Orz2SnlB5MSIwvigu+BgwKhHWDxpBYAUj3/ANgPfAF0BEIMnFVqmhUoWsPIAaknkY/o6sj0F+QiZz3x5IaRBDMt0JYV7Af+9azhIHARWBtiLbFOs0y005PAW8BtfZ4D3gROh+gKrcckRf8A7uZKaW7YzwUiWcFW4Bdgm1wgS1UncoAMFQCZ8tsBXABek+l3gN+AN4A/PeIcCins1+JjutXi08AqiaIVwGXgXbola7805WeRrqJ71Xom0e/JkGnxh4Ezup+Z/ZfAuCeGkiWyyKfSAkyh7XNgl5f8dGQJxzw3SxYpsX8KrAOulbSCl/TcBPB7Xal3PwDEWugu4BGwUvcPaffbmmCa45wEOEm3YotcpMp4VRwzWwep1kWCK+XnY1p8VHBGt6EHQsx+a72szAbtAm1J3VgTOglcL6gFZMXL48DzwIsViDAFHgIfAfdDcAGn+L43B0pcsAgE1Ot0S+5WAoDsO7Nyt9rCaVTTqUxVZs92716PbpuGogN6DWf9ZIZpCGHQDaqjo+55lT0ZcrmJm9cpEsLIQm5cNcq1ShDPfeAvT4KOqew1J/MP4ZrX/MY9QB7RrVAvaW1RCWRj4AeJj3m65e8LwCcCxwZoCc4j4gN0i7ELCstXgX+KSLOoPyB7wSqFrpe98/cQx4InkrZLZi8JQFQy/k4L3R+BF7yXhZbZdmSx42UWX6VLLPuhDcAJ4D2vxhfKmAF+ptsjcKWwM6SHNjkfzTXA5sDOAW8Bf+dae2rtE/SVXxIoB7iipqh+AVhMAhNQg0Rlleia/xqjaZdvAGgAaABoAGgAaABoABjN8R+JBf/t9K9WfgAAAABJRU5ErkJggg==",
    ["copy"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADTUlEQVR42u2bvWsUQRiHn7k9z/iVKIqNYCFiL2JhpWAh8W9QTISIlSgEEU1hoZ2FpZgiamFnJxY2lhaCnYWHUSzsTMSIYHLZfS3uXRyWmNuv2d3LzcByx7E3O/Ps+/HbmXeNiDDKrcWINw9g1AG0K7yWyXi+bCUAARDm+E/kGoSpMAvsAMZ0QmbAXRfg51awAKPHbeAKsCuFK4hay0vgJrDk0iXKsgDzHxNeB+4A93L2+xo4r98jF3GiKIBABxFtYvZfgAM5ss46sA04AbzfBHwrR3wpxQXsC09YVmCsu7NP/T4Y4PubwT2sEFsW6LivHzoGk9ca8lpAPJizwDXgVAKmPdHxgnrjl1pDcpICfATmgYUEeKcA4snPAI8bomfmgasKIXQJIM7nZ4A31sUCRxNL4zZrQAeYA+5n1Rx5AETAK+Cc5X/PgUW1DjuXjwE31D1aGWNAqNdbAL4m+o7jzpS6mADLwDFLP6SbmIikPYx+7hWRJfnXng743xM9ryciYcqjp//pDuj7sp63qp+n9fcg7bzaBcRN3Lp6pzpALxErBJgFDgKTGePMB2Bav7cTqTY2824i6AZ1KMGODqan0TrZvquYOQnszmD+b7VPo36+kVrsFBVG7ZICVRqV+K5AunX2xFjF06DkNM9owOSHbj0gBL8i5AF4AB4AW3pR1FhQDW6ySdRkANLUaF8FAAH2Aw+0308lWoEAR1VpzupCSOMAhMBD4EIFN+2iD4INtIAAuA78AY6o2ZYFOFJ3+gzcSvGMUAsAQ38Nf4ZqdpoanQbF4UaLT4NeCY6AErRVnwwTAK8ES1CCSdW37HJ3uOlKMFZ9gSvL8kGwgUowqfqMy8XRYVWCjIISND4NeiXoAXgAwwDA1Dh+U1cQlEQ5W9uq6qLCBZGwju1xk1iRmVAI61S/0bqz4A50JgCxslvRB53j+ts0/XK1RdeqLVGhMg7ctcb1W8eRafMkb5XYFP3ipbUNqjSqbqvAduAZcMl1lZgdOB9ZsrdXo5I19KtPJulvmEiWWJAHgF2ROUe/QPFQTQBWgBfWuoGpolLUBiHAHo0HQQ0AusC3xHgqrxavW/sXerOkjPcFTI2KUopmHeNfnPTPAh6AB+ABeACj2/4CeUTGo3qOmMwAAAAASUVORK5CYII=",
    ["cpu"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEp0lEQVR42u2bz4vdVBTHP8nkTfvGOj9qcSEudKeIYuum6kYREf8FkbYWRRdaunDZhZuC+BeIFaVddCeIgu7UiigqYpdaKApS/En19flrmpdcF3MuHi5J3k1yM5PH5EB4Mzl5Nyffe35877l5kTGG3Swxu1wGAAYAdrkkHY4dOf+bwPowRu72KtClB+wFxvJ3DlxzZrGtvrc5wIJ6Ergsx0VgTc6PWuqjRfGAFWBD3ScKrO89AJly2bQD/UJUgajCbdvqBx4wANBjAKICt40Kjrr63gOwJIeRJKYllfNpC30k4/cyCcZidCY1e8WZvZvkfgkwa6A/AExFF4UiRaGocCxs7RHgBHA/sE8xOSNMLlfGj4Xt+ehzYAJ8A7wOvKFCwuw0APbhnwFeU+dzOcq8rY3+DPCcgJDtJABLYsBDwIfKmCW6k+vAMnAKOK1s6AyAZA4AOfAO8JgYEgHnhcPHARcwa8AxYFXGvArcKaFTFQpZpQ3GmBDHb+Z/ORtozKLjuNxjUz4Pth0zqajjNhGdkE9T0qQYAzeIJ8TAJfGMZSldsSpvdSuUzS/WzS85IXYS+K6kKlh7z8o1sZNTvMrgGHjZ0+CZ3GRZjE3lcyb6jRIQKTF84pS8TMbWpOiIh12fKpBq8wAD/F7DeB2LsTzAAeAccLgGAABXgKeBLxTHqJNPrEembYiQkZmoCpNYElPZ+OeBRxskvf3Au8C9wM8l1/ypGGJZCMyaAGAHm4gBccXsrQFfA+sF5Wo/8ICqDr7U27r8zcBdwI8FmT0GngA+KYlva+9UfSeoB+jYNxXf35QkaYCPgAslBttZvA04qv6vmsGJhGina4GRR6XwaY9HwPvAK3Ouv08AsNm/KmfsEfuqyFDVBHkBMK98/VIjOe1zFjxFrHKjxgReFfvS0B7gywOQBcuKyrrzMvNMzUxR3Gc1lvEvAN/3jQdsh9iJONqWB8SePKCzrakOJfcJ4a55QNfSax5Q5nG6beYmQd823cLwAFf+qUh0mZpVX1kIHqDBuQN4uKRu23MHnfHNIvOASO5h1OrtCPVa66NF5QEJ8DfwkyTJtKwWlzy4zRM/LCoPWAL+BZ4E3gZuqdkvvA48L53gkTPLwXhAF/2ASCW1CPhSKsndnsnSltYrwLcyRt5gd2hb+gFWVh1PSJQLx8CvwAcNQnSkFkVFpWyqzu0IDzDiHRcVCGty01lV/fWU1BljRYG8LAn1wk7zgD+kWXlIrn9KXPey475tN1pXgZeUV/0FfN6WB/jsC0RzPChlq1//ptq06FI2pf6fkySYzPEysx1bYwCvsrU9hip5ev+uqAMUe+qtCycqsT4us29osVALAYB+yFPAs8CtHc3+NeAt4EUhQVEfNkdd8rQO3AMcV3V6KnxgqrpBxxQr9NV/JeWRUFvkId8PMFKuJsDHwINONn/PKUmHG+qTBnsE2/aGSKY4wNjxjnU5v7eFPg758F29Jmd7e3kBOJl6iCb6PPS7QsNbYgMADD+Y6Eo0uck70PcegD3Kw24sSF5t9b39xYglKLeztdFpV2+fOS88NNUPP5lZlBCIHbfNAusHDxjK4ADAAMAAQFv5Dydfn/xgHDSaAAAAAElFTkSuQmCC",
    ["crown"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAElUlEQVR42u2az4scRRTHP9Uz2TUEjbt4yDEeNAdBISLqKfHkvyAIwZtHMSL4A2ERvIRcFC96iHo0EDx5EGFjDjHsRnMwKIoKelE0ZDf+WHXnR389+Aoe7UxP9UzP7OxuFxTVU1Xz6r1vvR9VrztIYj+XjH1eGgAaABoA9ndp7+DawW1ADuxIOAo7FAYzE3pU357UgGCCBuBh61tzfdrLPiAzAe8DLgNXrF62Ps2ap1mbQGZadwU4DvScJl4DHrW+fC9qQMsEO+6Eb1vtuf7c5s4VAMHqtNbO3Dp1+ZlQFwAts01NuDN9W+8acNF5/dyePwXW7bk/oaYl85slMn7Iar+GnekAP7n4H+09rjGpJlTiNxsxFoCzwDdWzxYOMFV3pg+cBJ40wb0PeAA4PYEPGI9fSYNqy9oz+n85U5iTWltWL0nKJfUl/SBpzZ67km5IOiIpSMoq0h6L30HEgrV3GEO9Qt2QdLgwN5XBU8bUP9aelnS/PW9b+25FgD2/GwP4vWFjA/lNdYJRvVrALaBbMYIIWABecqr/PXAO+AK4YONd4AngmHOaqWsA/GY8RrUfywlG7/k78I5zVnGsAyy6o2vquf95E6xr9F81MAPwovmBYLTfqOgMg/H7q+MzXrDO2Vhr4DG7RLWiDV411exblaR1SUuFecPUM9jcm6aSuaTPJC2amrdt7psFUziRYArBjb/t+MzteVPS7WXmmgLAx0YsMt+pAEIrQbgUkEKi8N0CABuSlicF4KIDQAVBykCIv+8xxrr2n48G7Gx8frngJE8N0YJBwm87/jwAS5MCsOqIrkv6xH7/PQKEyOB5m9cxwY4NmBvD3oKkr20Xe5K+s4iTOQEGCR8B+1HSBw6IWgGQpA8lHTL1HAZCyzF4skKIGxYqVwrmMkz4W5LulfTMNAG4ZH3LJvQwEA7Y/+OhJ/WQUzws+f9lJcJvSHrExl6bJgCrjtDSEBDusvGnhuxkO+HAVNSc99ycQcI/5HhemTYAcYfLQLhb0le2i8NseRQI551n75rveL1E+IPWzgQAr44ehLhjN53wZd68bN0YPXqOplwY9sK3nWZVAiCr4X6/CTwOXLXjbAdYdifKz4H3XUZoVIm3wW+Bt9wtctlOiwcKa7Zdam3mKbG8BITcGHsO2HZH1FS6AXgF+MX6OiZsbcLXlRMsgnDdQGjb5WTNpcJTixzNddOCBeCvOoWvMyka1XbTkh1fAj8Dz9ruj5PvjyCsOHpP1yl83S9Gok+4btmd24CtiqpfBBXLIXp6WV3CTyMtnruk5lZN9Iv08nl/NebzBPkc0pvJu0HNOb3m+4AGgAaABoAGgAaAMcJgfOGQzelmZlVfrFYFoFd4oztPpWPtdt0AyJ3CHgRW51Sb44XrqLVJF7B2hU9b+sAS8NguMO2+M4cwLgDxj1tzbPdlmxa1t1sGQnuE6seszFHgMP99dBB2AQBHgDuBF4A/ym6RqZ/JtYCDwJ+7KLotunzERN8JevR2ixnkqZ/fpmpAmPa1dAoRgbqiwG4SvDK/zV2gAaABoAGgAaABoAGgAaABoAFgn5Z/AXq0+eQJBdzvAAAAAElFTkSuQmCC",
    ["database"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE60lEQVR42u2by4scVRTGf1XVY4wxM47jazHuFDGgiGJEBPEJ4iLowoUIQWOCCIJmowsXunGniBs3EcG/QEEMOhIEIYhR1Gg0klEQIoOKziRqNJPurs/FnEsORb+qqqt6zNSFyy2qqu/ju+eex9enIkls5BKzwUsDQAPABi+tCYwZDXmucwWAyCQsLDjNtMOkMnaA+DreSY7RDPoFdwdMNgGm7XnkFhkBp4F/B4yROBC1XgAIC+9m7l8CbANuBOaAW0zirrDaq/wNLFqfh4Hfgc+Ao8BSZozEQEgnCUDiJpXYIh8EbgeuAWbGJF3/AD8Bh4B3gI+AP924hSWiDACxDXw58CTwkO14VqFFFeiXn4H3gdeAI04SVRcAYfG7gZeAy/q817Wd+tHaINonByjl7dYmBugWYHOf988ArwPPAu0iIOQFIJx32cBPZJ7/ZWf2Y+AT4DjwC7BScKdnTGFeDVxvR+tmYD4jYQeBB4DlES2Nk1EpT42sfV5r5Yy1RyTtljQ/4Hex1daQmrh3e/U1LWmHpAUb+7S1H+RcC5LIu/jNtshfJXUkpZL2SzrfvRdnFhIVmVgGuMT16Z+/kAHhLkkzPd7rW+McDpOAp4FvgYvdkVgy+x10Q+zMU1nnJfSTOnFPnGJdzFiCd4GvgK0jep25PcEL7Ex2bKEd4FG7fhX4psf5izMxh3K4yh5I7wPMmwJ+xs0lsvnN5bE8eQHwHl7kJOMxYKfZ6QVTgl+b8uuWdVaAWeAq4DbgDuBO24istMisQWWxQOTE8DfgAPCwE8NbrWKmbsmsQAAjmMETGZMVrqecGWyZxg+Ln+0zp/02xq5Rxb6IFWhZ+6LOlj8knSfpbkkfSmqr3nJY0h6b13Pu/rKk2YzV6ltbJWOArSYFB8xpud9c4RvsPPYqaY+4weuLpM+zjim994C3gU9dP1smFQ6nLij5zurLwJXAtSbCN5li2uYiwakBfQan6Qe7PgR8AXwPHMuAt8m8wXSSfEDXeYghKjxudSHj1cU5osGVISY5HRJ2106IpG4nYqcwg3Y+6Xb4aE5+wRMinf8DI5QOsO/REE2dOrPWPZc4QU2C82tY4QaABoBKARim0Kjpf4ZoUgC014FSK2Ut4pLIz5l3lwxwYauS3OAQzQ5wuysDoANcCHxp3GDHeYQtR1pEYxTzxPoOhGwHeMQI16eKSmIZP6AFXGTExJQjRDo1ESKPA3vdfw+alCMUrRNCpFZPcD0TIjSESEOINIRIQ4g0hEhDiDSESBMONwDUAEAyYT4gKjuHVskzvVJhHtCofATAal0SEOxv27zAN1hLh6NmEIIluRTYZxFpmjHFlUjAJhePR6zlBgjYY/fb1JfhmprXudOZz9g2Jhq3BARvbx+wg7MZIV3W8gG7LkurDkKkbWPOWbtq9/cC9wCnRja5BXN33nK5OackvSnpuj7vxj2SoAbV7Lu9Irp5yw9akrRqc1ksko+UN00u7OyMxeHbneh1BxAiVEyILAP3AZ+blLSrTJQMvvk08IopoF6lLkLkoJEhx5x+oqo8QS/W4fpey9mbBCGyS9KUzSMpspYyucJByQXEJ0mIxEU5gXGky/fK1h5GiCRjIkSSst8OjPODCU+IqE/e77gJEa2nL0ayYGQJkbTEFyiVfTYT1fjlaBFChIYQafiABoAGgAaACst/aDyax4QkUPEAAAAASUVORK5CYII=",
    ["default"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACRElEQVR42u2bPW7bQBBG335SWgNKqvQB4sqdDBhJHfe+gy+VC7hyG8A3COLSEOADuLZLNyKZQktkYYiSIpE7sxYXYEnuvMf9H2xomoZjLuLIyyhgFGBfwrELaCwlyPCvt9DTKEHHIqCFb4Bb4AH4BNTA5L0LCLHOGvgJXAGnwC9gBlS5Y5IBfBXhr4FlfM6BuyihzhmXjOGn8VkCcwsJMoYnGQhNJMgBvKkEOYE3kyBH8CYS5Aw+uwQ5hM8qQU7hs0mQY/gsEuQcfnAJKgB+UAkqBH4wCSoIfhAJKgy+dwkqEL5XCSoUvjcJKhi+FwkqHP5gCXoH8NskTPYV0J7elgC/ScLGg1ZtydbUBcF3SfgYOdYmX0JHejwAH4AbVkfXpcCnpYrN/xH4ATzxLxO1sQW0pibAGeWWluMrcNKVglNHrg7gFfgO3CfNqpTSzgAvwDdgkSRkduoCJC/MYl+aF9IVUvjL+APXwm+bBdopJP2Q95awDn7aBb/LOqDq+OCyIPjloSvBugAJe8eooSvwDP+/u0GPEg6OSbkr9AS/74mQBwm9xSDrAKzrlpdArOqUt4By1yWvgeWqQ94DHFqwnP+lwVuXHPfTLOOLnA5W2QZXOZyusk6vcjZnZ19byNGqzWR1KSdLV7Oldch4a2zdGWOVZJ9MNlcy3sFNooBnq51lMLg3mLaE38AX4AL4Y3G2EIwuTrYSPrNKXS1ia6hyBxIMb46GJAmjTUfXDJxIxPi2WLCCx0GWp3mbrBxvjo4CRgFZy1+avmpJOqKkNQAAAABJRU5ErkJggg==",
    ["discord"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFnklEQVR42u2bTWgdVRTHfzN5iUrbxOAnGi0qtFUXwUKlpIsoROvG2pXiQlChLlwV1CriQiniyo+uBAsuFBdulEoRE6oGtQW/2lKkpgULCiqK2IRsbPIyfxc5Fy/XmTd33psYIXNheC/z7pxz7v+ce+//nDtJJLGWW8oabw0ADQANAA0ADQANAA0AlVrrfwpc0o1tacWBA7SBrFuFK+BAZ4M82wbqBiAxoe8AzwA3Bwr/SzD8QWeeDSPAo8BhYGPs+JLIXKAPWALeBe4HFoBvgPeBD4HTAVh9ZlRW46DTHJkjwF3AbmAcGAJ+AW4AFs1JnZukmKvPPu+V1Ja0pH9aW9JRSU9KuiV4LpHUkpRG6ol5dkTSI5IOSZrz7MjMlpetXytGT2wEJIbmNebtQfOEvLUBi5IvCyKjl+Z7+g7T7+v0I2WXTYO+4LeepgBeCH5qRiyZEpWA8R7wOfAd8FdEWCamazNwO3AfcGfBoFPPOQkwa+E/692vZQr4IbXPQm5R/24uDMPfDklaX3EKvBDIaNuV5eht2+dhmzrRU65VIQwdmkfM430F3nP33Qr9NvCE3R/2vFWkI7HrJeBP4Hlgg+ftMtvkLcLUOQX87fAUsMmUdNpqMluV1wWhqpK1xoEwD1wBXBThnEVgFJjxpms0uamyDlwAjkYCkNoC1m0biujjbDhnV1Jl++2WuHzgeSxm6vRyxQAAMGn8pI8u6G1sc8q+BubMQyoBIoEVZ4YCPg7WgxWJANkzPwPfBqCsRnP2zAKfVA3/bgBwaF8NbPEMWM0MMAPWAzu6safqLuBW10ngbo8MrWZzi+BvlqTNVpkKVdBye+sDkYPPrE/W4+DKZKTW5ypgf9UoqEqFZVng1g4AZN4+Hu4EaYWBV5HhBnEBuBH4NZYKpxW9v93IRtZh8I6xzVjeMOPx+6xCSFeRkZhDLgYe8mymrlzA5QH7O+QBLkU+LmlCUr89029/Hw/6qWYZLh+YtlwgKh+IBcAJ+yhQ5hueSTopaTjnOez+Seu3VDD4XmS4JOl3SYNeTaFnAJyQDZJ+CpSFxo9b34FAhvt7PAKAXmRkFp3bgkJO4VVlF+gPcvJwzs4Ax+z7QtBnwe4fK0hW6pCBV5MYXAkipIIFyK20P1pG1qktWr9wn65DRh5lrx2Adgeuv9GipCyKNubkCHXICLlDbQC4vXcOOJODsAvFLcBYQV2+ZffHrF+YRufJCBO1gRIZzs554PvYSEgrkqATJWnqAav6LHjeSSxyhoFXInS9allmO/Dwgsk4UFIV+gE4XzcRcoKmchiaD9CopaUTwQHGZcC0McjMC1P/ciW02yzdvt709Ns1YbJHCxih8/a0yamVCCV2XSLpXMlW5tpbHokZkLRb0hcqb6et8DrobX1PFegIdbcl3ZrDH3o+F/BPh54FXjSUWwWLkCtMPg68Hvw+ZmXurcCl5uVF4Cvz/KRxetd22BnDug4U1+UlU8DOKjXBqic1qXnlbAEjDMvjknRQ0lAXJ0NI2uvR7qxEV1vS5irer0KFQ1q63ZsGWQS3PyNpj6TrInQMSdol6UgOzc1rC/a5N5b9dTsFwqmwB3jDvicdFlQ/bZ637O6EldbPe1vcNuAmW+xGvGeLzgMcL+kHDgKPxR6H9VIR8vf1tgcC3sqblKwLsfWATv19YNzg0wqV5J4B8EHYCbxpB6d4+3ee5/xzxKRgq01zoknesy2PFzwNvNbt4HsFwJ8OVwLPAQ/bMVZoeBm/KCufp4H3p4B9LB+4dj34OgAgmHfXAg8C9xhhubymwqej4Z+xfNZ4Kkc3qwWAf6S9FBxrbbKSdS9tieX3DP4I9CV1nEkkNb8uX/QqS10g1/3qTe0A5EVFXbX/FTE0af5hguZN0QaABoAGgAaABoAGgAaABoAGgAaABoAGgDXX/gYtIkrfgNA45gAAAABJRU5ErkJggg==",
    ["dot"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACqklEQVR42u2ZPYvVQBSGnyR3kSsIuoroWsh2WlnZaCeKhW5roZWN/gUbf4kgCCJbaCUoImipsJYW6trLKiLqgh97k2PzDgwhuuzeTDbXnIFAbobMnfPknTPnnMnMjCG3nIE3B+AAHIADcAAOwAE4AAfgAByAA3AADsABDK+NdvC/s9pvGwKADChkbFnrK9Rf6epmQh3WBIua0QWwR/e/gB+1vqoLVYw6lHoJHAQuABeBY8Bh9X0H3gBPgYfA28hHpVWDmaW88uj+ppmt2ebtp5ndNrP9eq9IOceUSyB8vXngHnBezydSRRapw6IrqHIVuAKsNCyf3vuAYNg88Bg4CWzIuGwzUQrSHPBF4FZSLYdUAIKnfwKclfFzWxyj1DgfgRPAWrRL9DoQCnK9MYXxYZyJHOedVDtC2woI8j4gr763tta304ISzgDP2/YHeSLpL2n925TGxw7y6izkAkFOS9HE24CaSQFjff2sjwCCgxoDx/U7b2lc07Ja/Ese0SsFjIFDLU/UgF3AQt8BpM7sbBbqARuK7dveXSbAtz4DMI0XEhtrKWgJO8nXKEmq+qqAMN6zyHlN20JavAKs6z+srwDCl7mvHL+tyWbAXY2f99kHVNq33wPLGn/SQhS4CjwQiLLvyVAIffdJtouRIdtRUwacAl6myAjzhFvVZ+CSUtpii0ooo0DquowvUqTDqeKAsBReKZ//oFpAJRBN9b5QKJ1ECc814JbeLWexJBbKWQtm9qih/FXqqmrPX5vZab07mtWSGA2FzXPAZSU2R2p+4RPwQs5uGfidshTWdVk8q/mH3cDRKGdYB94p2KGzinDH5wJEX7z8h1py9dv/djDStFVmDREfQzgbtJ06C/TTYQfgAByAA3AADsABOAAH4AAcgANwAA7AAQwewB+ex0PVShlM/wAAAABJRU5ErkJggg==",
    ["edit"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADdUlEQVR42u2bP2sUQRjGf7t3F42CGtPZiGAhiBjQCGIRRCWC2Ghr65fwG9imM4mFWKnRxkIUu1QaDVrYaBEQTBn/EGIuXu6x8B0YlrvE291LZpMZGHYyO3t7z+9937n5l0QSuzml7PIUAUQAEUAEEAFEABFABLBrUz3w75d4RhLQLv0FAc8FEhO9Wd2ODIHUxA4B94HnwIiJr+10D3Buvw7MADetfgE4A3y3++2d6AG++EkT3wRWgWPAS/OKdlnfPSQPcG7vxN8G/gANu+/Kc8B4WZ6QBmT5dkZ80wQvAvNWbgKjpXqCpO3OqeUhSY/0L63ZdUnSaUmDkuas7rdd39oz7jNyvX+7xSeSalaeMWFNSeuSFiSd89oOmehuEGpVA+CLnzRBqwZAkp7avYbXbjMIaVUAdBLv3N4vT3vC6h0gOFjzkkbyQAjJ8pK0aJb36yY9Ye65w5JeS2p7ED5bX5FYDhLARuKXJJ21e9NWt5KBULOQQNK9jBf8kHTAe09wADYTP+rFvN8mCwFJU5lQ+SXpVsgh8L/i613aOggTln3LL3m/FkF2gr2I77WT7PZ8MADyiO/07IQnvDTxkvo6FM5ObNzwdo+N48dtXF8HWj18bqPg81syFC5i+c1CoBTL9zME+iF+tR/i+wGgUuLLBlA58WUCqKT4sgBUVnwZANIqiy8KwJ9wVFJ8EQCJWX/YW8ZqVk18EQDuyz+oquWLAHCuPyzpp6SW5cqJzwvACRizxUvn+netfqAq4vNOhhK7Xsusyb/wJj9bNTEqngr87r/35uffJB3sshwVpOXzhoATd0TSsoWAJD3rsDafmKhgxecJAbc1fQXYD6zZ37Pm4nXLbh+/FaTbFzgh4nZSL3qLEy3gle3TNb22R63ddeCGwQpKfB4AbRNx3vOID8AnYNgOMVwFxoCTwD5vZ3cgNPG9AnBb0aeA497O7F7gCXDJdmx9b3Fb2g1gJTTxeQFcsHLLricsO0u7PiDx1u+WgTuhie8VgDuIcNnKsg6ullmwXAE+Wr8wa+UVy2lI4nsFkHgiU28Q1AK+AG/sMNM74OsGHhTWmZwejsikZvUR4CFwCJgCHhuAVgZWLXO2L8jzeHnPCNWAQYvt7BhBIVq6TAC+K9e9/qCS/32V1wOSkN16K84KK54WjwAigAggAogAIoAIoOrpL/VNfsO0IGIOAAAAAElFTkSuQmCC",
    ["egg"] = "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",
    ["external-link"] = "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",
    ["eye"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAD60lEQVR42u2azWudRRTGf++9SYxirQ24CCiCEpHGFpSikJUQQ9d2WRR0Y5eFUuiyuOqiu66kGwWhq0L/gOhOQrFgMZiFSsGiFoptGj/TNLl53DyDh/F970fTJDR3Bg6ZzMf5eOacM/PO3EoSw1xaDHkpABQACgAFgAJAAaAAUAAoABQACgAFgKEsIzssrzI1Ab8JyLQzCm3zfUArGNsZwLAKaAdQNh8nANIqU6P4s6YPgBvAhNuXgZeBz4AVU12oPnLveNQAtDKjnwfmgMPADDAFjANPNsxfBe4DPwILwCIwD/zSRcauA1AFpQTsB14Eztr4fdl42ciqpn28pv1Pg/AxcBP4vUbmwxdJW6GR7P8zkn6TtK7/yn1Jqxq8rHpuKuvmfaaHDgPRw3pAFZB/xqszA7wZYn8DGA0r+g/wAPgS+C4kOUKSfA2YBcaAp4JnrHvHSrnga4fIWeCPGp22NQTaVnYM+Aj4EHjDfRs1W+vnwA/AJeCeqVs5YDoOvAK8n/VHGd8AnwIXDW7SbVtCoJLUdn1C0qXgng9MkvS3pAVJ70o60sDrCUmHJM2ZDrmtbuwR81ow71yerMuEx7eta192DWJ8qp+WdDfEZVTksqQXJLXC+HYwbkzSKUnfStoI8zbcdspjEkjtwKdl3pcz4FO+uWvd6nTeEgBJif0WEJNSx/XvJR2rmdcKYLwu6WpmdFrJCMZVjyXMb2e8j1mmrENMuqetKzXzBgYgMXhO0lKDwAtBYJWtfqoflrQcdoWmkvqWPYcaflVYkAsNC7JknXuC0M34JPglSVfMeC0Y/6ukozVgkYExLul6ZuBPks5LmjGdd1scc91zWzXuHGUdtS4JhDXXr1j3riA0GT/qv29LWgkum1z1K0mTYR+uupwRTmaGzUt62n3TJtw2n4092WWvr0L7pHXK9VyxDdGmngBUgemNkGwS00+C4HaPxDlqd9y0e950tn5V0rXgvtfcNuExHc9ZMo+qjzAdsW4xv8g2TDUlxia3n5N0KzDbdP1EQ6w38TmYgXfO7YvBZVNILbrvXGbEwZpcUCcvGXciS7SSdMc2/Y9PvmKVpH2SbgcGHSvyXg+Xr1uV2ZA7JOktu7yyRJrq0x4T58z2mdFjSByX9FeWsG/btirqv9duhNKx9mdgrebDqudJMIbAnT0UArf6CYE8CU49xkmwkyXByX6TYNkGa5DdCwehVjkKl4+h8jm8JQD27IXI0F+J7cal6BfAkq+4D7jvnq/Sp4F3dvJStFyL7+LDSDu88LTsujv+MFKexsrjaHkeV/mBRPmNUAGgAFAAKAAUAAoABYACQAGgAFAAKAAUAIar/AuF544rvVCznwAAAABJRU5ErkJggg==",
    ["file"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAC/klEQVR42u2bPYvUQBjHf5ON7imCngparuI1FoIefgBBtFDwC2ghYm8hKIJoYyMWfgJ7v4EWCmIpoq0i2it6oJ5o3sbinoFxWe42yUx2YmYg7LJsJsnv+T8vmTxRWmuGPBIGPiKACCACGPZIW+6vLIjK4Xlp67PyCUD1IA0qC0gwCjDW3gfcB/YDrx2qYCJz3wbeAiOgDEkB5oQeAZc9Wv8TsAqsiatVoQRBQ20FKIDMoYUqmSsHDgFPgWX5PQktCGYyRylQ1lr4rNlvB7BkqeykQDjrQwkusoBxiZfAhRYAzAXfkK2Q3zKfEFKHasrl5NqOX1OAt/uEkDhOV0qsphps26z9jSJeAS8Ewm8LgrOY4DqoaEebAfoFOCcpdskHhNBL4V3AOnBG1OAcQugAKnGN78B54I1AyGZAGP0vANRUms0lI3wGTgBPBMo0hLLJ9aQBAvhjWX8FuGsZKwPeA6cFQiEQngFXRCG1skNIAEzwOyoXVkoleGfGf0tL9gVwHHgMHBOAc9ciIbqAFsOMtyiaRlbarIADwM66RVgaWMBTwDWJ9IflYpJNyuaJbIkoQfc5BpiT/wpcnXOfW8C9NgsyaaBZINnCmqlYfBzSvYBLJZRzuEvlYqUorgoTV4W9+7KLFWNtSV/3BYD2tZAZOgATwfcCD+QYH1qoQANHJOpfB765fAbhC0ABPAQuejDYJan+8hgEA1VAnZK2znwfgZvyvQwdgK5Z0jbNCr1Ig9rhfDENDqUQ8lb4RAX0oBCaVfjgSwmhF0J24VPGu8GBFEKzCp+qbwB8F0IMoRBSMQ0Sl8QigAggAuhPFjBRP+nIcImLtUGXAArriY3vkfFvL8HCANi3ravAc7ptoJ7IZ+OG6rYARlZr6zJwagFuXFruoLruFl/v0O83M4JRY14XQtpC+oqNdvYJsBt45/iliXnHQWCP3Dj9oGaPkIsXJkZsNDj/XGAmG4saO39jxKadLLC1hqa9wy4UoHwuWfk+fhrSQ4pFHD/eC0QAEcCwx1/pUPSJfmsnYAAAAABJRU5ErkJggg==",
    ["fire"] = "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",
    ["flag"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADbElEQVR42u2bvWsUQRiHn/3QGNIEBZFgEbWKhYpY2ApW9oqIoHYaVCxEwUK0ECwUFcHYSQotov4HwUr8KCQxggh+YGvEqMGg3O2Hxf0GliOCuzu3ub2bgWH3Du6W95l5f+8778x6aZrSz82nz5sD4ACUa556XwLwgVQ96DcAHpDI8CEgrutM8EuM/C7gNfAeOKbvaqcpXs48wIzyGuANsEWfU2Ar8E4QkroACAv8JgVWAYMyNAJWA6PAB7lFXKENaeaadBqAmeaLwFtgRLMiBeYFI6qTC4Qlfhu0hcLTwOcMkKraKLAWuAjM5nXB0IaO6HpkhQdzDNgG/MkzCCH1bVHGLT1gWNr0O09ItgngF9DssAtkDRvOgAiBG9KmXCJsA4BJiA4BTzscBgNBfgDsAxqKQNPAVT07rkoE29tP4HsFU/+kjG9qyn8FDgu6X2UUWO6/vA7lAYGm+k7gVub/PWAc+FL0uaHlhCTbbfp9qjXHPY2ymfo3gUeyI+rVeoAZ2dsKc8b4WeBs2Rnn1yBRi4ADWnA1ZPCS8o647IzrZgC+jN8ETGSW3AFwCpjTfdKLJTET79cBU0p1E6n+Q2lBaENs/S4e/QS4rrpDQwbPAcdtRppu14CRtnR3HliwmW12KwBj8Hngm1Q/AvYClzLpb88CMFndDHAwM+IxcAHYLQh+L7tALNGbBi7rPtL1voSxdFner8GSNwCuAC+BAQniZuCuIAW9DMAkOU2tNhcyK8L9So6iMhDqkAonErxPwAkZm7alx3FRW2wC8DvYU0WCKWBS97EWSJOCUkgPbAJY0mg1dbXZY/k+wFHgmcSwAewArhWdBTaLoneAHx3WA1PxMRHALJbOqBr1OG+W6BU4IWLS1CfAHhtKXCJMZsF8BLbTqgrzv5linc8HBOqh7Fgvt0irdgHzwJkOu8C/2gZaFeJztKrClW+MGADjwIsVKpoMSITJWx+wWRMcEv2qN0ejzLogWcmiqAlZXsXb416Rke+FrTHyqL07JeYAOAAOgAPgADgADoAD4AA4ANYAeP0OoGlzUVIXAGaPbhDYmDE6qetLE36J0+IjmVq8OUDd8wDM6zGLtErRTdUUJoBXRQ4qUrMXJtpdYYxWQfJ5XUXQK/HmaLYG5/WLCLLMIYagrsZjoSaYgMsEHQAHoMbtLwNK78xFLF9KAAAAAElFTkSuQmCC",
    ["folder"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACcklEQVR42u2aPW8UMRCGH99uCNAkfEgg0aQAqhSR8gvyC2jTUiCloIcG0dNAGZCgoUXkByS6JikTQZpIQSko6FMkIN3H3lDcrLCiKPuBvdrVzUiWi907249fz9jjdSLCLFuPGTcDYAAMgAEwAAbAABgAA2AAZtTSku85D5ar8P/i1ZM2AnANngadB6QzCshn+w7wBrgLHFRQwRJwG3gNfFcVTbqkgATIgE/A0/9o5wR47KlAuuIE844+AsbAUIGUtQwYAA+B9zr7SRed4FDfzRTKacGazp8tAvMK7xlwBLwD5oBR16JAviR2gSclASwDWwpiALwFfgFfFEwWYUyVIk9ao4GRKqCM7QLrwLYONgM+AD+B/S4p4OLsupIePQV2gA1gU+HdAr4CH/U/QjtEP/J8K+yniFxVelr35Z/1LzwrKonWm/r7gTRjP0Tkuog4LZf2r4mt8ESVsAHsAdcitzXWpXYPuFmksLQBALkzcsBz4DPwoMa2uswu84Y6V6cgJIYPqDszDjgEVoAF7VwoAPmG7YWW0nDTBh2ueA7pNFIbf5qIAiGUECOajevsMpsGQKRzgNQ9Y1hGyAAYAANgAAyAATAABsAAGAADYAAMAHY9ToWr8l7LJrJXJ9lSB8CYaWanTbe8Q60HsQCIl9JaBfotU3KeFV7ykq0SEkCig8+Y3uystXhZZ95ycKE+kPjdwnV/1WTlqh0VQUhLSN8Br1ReC8BxpMxuKLvP9Db6JXBGwd1glW+EEqY3L+cdiGzzqtpgH0n5FNu+DCaX9DnIV2IuYl4/dEQgdBTowsBr9dPOAgbAABgAA2AADIABMACzan8BA+VmvhW6N68AAAAASUVORK5CYII=",
    ["gamepad"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEmklEQVR42u2aS2hdRRzGf+fcm8S0pNj4ioq0VRSrCzcWXUmVFhHtzoUPELJREMGFEcUiuo61FgQ3ikVTSha6EBdqgyL4aCEIgijVaNxUsJj6TG0e997Phd/geEzuzbl53Ehm4M85Z2bOzH++8398M/dmktjIJWeDlwRAAiABkABIACQAEgAJgARAAiABkABIACQAEgAbr1RXYIysw2tQJwDIgIonr3cYgIr1aVjKLaSNM8FKYdEVoG+NrSEoPQucK+jSKGMV1TZMvQ5cDNwJ3AVcC1zaoa//B3ASGAPeBr6OYltjJS0gHvBp4BGDsJ7KLHAUeBw4s4Cltg1AWHy/J7jd9XNA9zpZ/LwXnAMTwP3A+FJAaAVAMPt+4B1gl5Hucf0PwKfACT9vsltpheJBGCf3IgG6XC9gG3ATsNNtM8B5wC/+UOMt3UFSM6lIyiWN6e9yztcpSYOS+iR1Szoo6XlJWYvxVkOqkvZI+sy6zfh6WtKAdcoXe7/V4pH0VGHgcUlXR/2O6p8yYoV6fF2OdBncLkmHvKDTvg9t1UiPPkmvFnR9z22lAcgsF0k6I6lmmZK0w3163eeI2+YlfdRqwhISPsCw/luGC32qkd7H3WfW11sLff8leZNcL2Cf/b/muiHge/uZXHfS16r9tGqpRCSlHaJVB7YAg76PZdBtdfetRTo/YG6Q+3mwnb1AiIz7fN8D/AiMRsFmxhPXCtG45gwRlF2rX1/rBmECeN8fIQNuA3ojsFoSoUArex1dw0sfeoLXDNx3rt8dvXsN8KzvrzIYQ8DPJXl7sK7fgcPO7XE57LbA/LIoY2TAMZO0OnAhsAP4KurXNAuESN4v6dfI7x6V9ILKl5FmPthCcutzQNIpy4EoslcKMSM87/bcc77uWUyHaomdVqMDBCfMOQQ84/uzBd02R/WVRXRVO3uBeXPt8/18HfCYg8/2yF2228QwAfk8mnASeDJyq+Xs+M4WArSA54B7XD8KPOG5tkX61ewupYhQSGPHJDVsRhOLpLf9kbmPrSLhCam5WXo86LaRqG5K0paCe7dMg6H+A6M4B1wJ3OK2bku+wHu5LStfRhps5o7N0uO9wBXA3mhbPA5MR2lxSWkwmOsb5v4huh4yB5iPzHpnlA67o4OJxhqmwTzKGsPAJdYnA45Yl7wMD2h4wG/tW122ghuAl9w2G00cyM9k9FxZBQnWNw28vgDZGnBMqLvfBPBmRKxKbYZCqrlA0mSBY38s6fooXrxo6V7jjdB+SV9I+jOKVXVLQ9LNrah5q+1w2EreaHKxNdoOzwHv+jTmhE19c5SKVrMEl9wK3A3c4WO5emQRDwIvtzoTWMqBSBhgF/CWj79qUcBbD0WR29aAh734aoGqt30kFkC4DHjFiMccvNGhhWcFLvMl8BDwyVIWX/ZUOD5Z2Qvc543G5Wtk9ouVn4DjDnajds3KUo/ryx6LZ4WcvMmsa6BDi58GvgF+W+RDrcrvAkRfvM76+Ykvb4d3ZMv8s3QWSadKYzlkq7oC0Vfp1+EEQAIgAZAASAAkABIACYAEQAIgAZAASAAkABIACYD/UfkLxcfST9lbPZgAAAAASUVORK5CYII=",
    ["gear"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE80lEQVR42u2bz2seRRjHP7PvmkChSFKwCDkpeCkec8hFikFLPGjw4KG3liR/gYeCl/bPqHjRo4cSPahVLKIHD71VcvHgSVAKptpAocnuPh7yPDiM+2P2x5u02R1Y3n13Z+b5MTPP95nnmXUiwphLwsjLpIBJAZMCJgWMuqSnRNdVPJexKEDGPANS4LwqwXkKccABkJ1VBcyAHFgDvqhQwHvAT17dMzkDXgCWat49tygwi+xP9Mor7mN4nj1rMyDxpmwCFBEo4Lwl4GqQIaRTtKBzIjMgVUZ2gMt6n9YInjTw4xroXFZaxRADmA7QPgO2gNvAP8BbwH3vnQmeAk+BJzX9PdFlYMJKQGcV2AVe1PefBHQ6ALJI1yvV3205Lof6uy8iq/puQURmXpvEq5/Lf8Xut7WO1Z9pH2if+wGt7YCX1ldX4Y3JLWUkE5HCE8RXAiKyIiIfisgDfV/I/4s9e6B1V7z2vvC51s30/1bA09wVYCO6owwcBQL5SrgmIp+KyGNpXx5r22uB8L7CjvR+J+At+nIdQmKJrs03gc+BZV2PSQB1oTHLtE6T4S0qDFzYp9HcBz4A7un7VsjgOsYEDYJWgbvq2JQpwQzZLBLmQoFzDznKhH8EXFGj2wkWXY+gqG+ZTQnSQdAuGykXCN8ZCfr4AZkSvq+M/NnCm+sjvCit3sIP4QhlwIIycqPFNMy1ra33LHLzY1P/htJc6Lt7HMITzHRKbrYYwZmOnBnFVJ/FzqBNpdl76+x6JkZsxF8B9oDFmoiPbyS/A74CftH/rwPvqBdJiUENAylPgUvAb733BC3xP7wWRcSJyC3PISorht9/ichGDY0NrRNivl+Mxi2lvVjB29z8gDI0+B14qWL0bVo/AjZ07RositfGYG8V+FpRxVX0B/AQWOm7DNIW9daC+ha1eQO42DBtE+CqZ7gOK+iYQb2q0FqUKMCcnYvAR8CPJRGkDPg5RjlNM8BGZhn4QxlsU3Jl7h6wHglZVud79TbzDgGQQ+Bl9RJdnWFNWuDvgWo+9+CraDBARvhOSwfJaZumCHLIh/F2EOuPpC0tftLS2zMF77WAOKu3FzFISYWXmEyZoTkooKi56tqgmB0b97N6l4I+huKpkwIcx8mMxIv+JhHbWxP4/ZZ7BNE2NCgt5MN4Ox+7TGP9gCYYvFkDg/b8CvBtBAweAm97MFjX5815w+CZd4SSlomP8FpUpm/XRGNMgAvAN6qE3NsB+vcbWudCw57CKc1ceSjjbdoMnYQC/BjhHd2m1nluEnk+wDV4lrtqJF3f7NBQmSFRpmIhriogEguVu14C5VTjAX5c8Es1hLFC9AmJPQTeHSIkNvqg6OjD4kkPo7eukLVUkxix2J/z1nyMy515CdVZyZbWhF1SHta9uMPcFWDMvKpxgqxkdGyKXgc+0+1pGknPgqQH2va69hVafFPqsvLSbflNydEpPS5DKMFmwt+e8D5TFr1FRNZqFLCmdSzaHNJZVRr+yKd9ZEgHSIqkHJ/USIBfK2BJPFtxrqa/c97aloo03Cbw2iCnQwY6JGVp7489I5bVQFtTgEMa6PygVzJEZmioU2KFl9oqWnh0EvyPzQ26oQ5SDnlQMm8Boy7YMM0ioj9EhMiei5OiR4rrZUdlj06aGXcKX409U4el3dg/m5s+mGDkH0xMmaFJAZMCJgVMChhz+RdPWGfyC8vM1gAAAABJRU5ErkJggg==",
    ["gift"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAD4UlEQVR42u2bz2tUMRDHP+9HpWoVtdSDBxEP4kVBRMWTbQ9F/Q8s/rh58uShBz14UfDq31DxrCBYLQt6FL2rKAqKIELV+lu7+8bDTiCG7XbzXrb7oBkI2ZeXySbfSSYzmbxERFjLlLLGKQIQAVjjlK9C+6Ip0dTsA09pSvq0CySai8e7Mjy1nAGJ1dEzwDiwE3gLPARmO9QrwxOGRCRkSjSNisicdKY5fZ84yYcnWJ9DA5CKSC4i89rxP85AzPO81ss0+fCkdQUg13xaO/xb84aIXNHcLp+2eH158joCkGk+KyKFpoZTp2G9m7XKfXmyUP0OaQcY5bTb2r7mNB91nhOtR0keqaMhZLaq19Y+flzzBedZtB4leZJBAZB0SakjsSVgEmgAVzSf1HJXsr486Qp96cs26LPu7qnSWnI0unm+F4inW1972i59LcH1wLBlpro6INV8VI2XI0DLqpMBj9XYWXAsPB+eYpn/N/liSFPYTKtLwHlg4zLTLLGAaWont3eo91GByh1L0IdnOYtQFLy7wIwC1lVprgRApg1eBq6W0DHNEuZ3M5DJ/gA4ob+LMgAYKY8Ar3SKGlDqTKIgDgGHgSeWIL2RFW1onTXwh8AjnZJFTQZtlsQu4Jz1vDmENyjOQO8D12sq/UMKgNETrVB2QOLohbrSUJd+VzoPsBXFHmCi27oaAJm+HOiwIwVZAuYPUuCsprpT5SVgBr4I3NHfhaUT6pxy4CXw1DKcSs0Aw3hRDZQpC7ii4i6QOgJoVpR2ZjlNz1QZ/lhpt+rVEhRgA/Ae2NLr+hoAFTrgcd2q85WAzT0QHnaU4SO1CXztAVN/HDimZb+BG5pX2f/FmV0Swhs0XtVWEflkeWkzFU9jZqy2Fiq2dVDb+av5RK8ebJVj8RGdQbnn+jX1RxxJjgGfPY++ze60dRBxgcIauK8Ca3ZYNk1NPgAY768VY4MRgAhABCACEAGIAEQAIgARgAhABCACsEreYKruaOZ5YSGzAqlueVbCHa4kyCoA/CrpirYsftut/VKhre+rBYAtmb2Uiw+Y+nv5P6BxEvhW8kDEjQdI6PC4ANuAN8Cm0NdUAlJLQZkC5nsRjs+h6E/gA+2A41KA4GhqrWEJcCxuH42/6/UyVa+RoZT2ie1p4DawI1CcsLA6PxRgBvwFLgDPexWQzxUZsxTGgH0VrqqZaXkNOKplX4FT1rG4lNBNKe24xQsfPeJ7RyjknYD9wC3VLTPAzYC2TdHP6/JJIAPKKKxh2iGsLNDtkKIO3wv4Smpgt02SAX8217cPIeryyYyPYRWdoQhABCACEAGIAEQAVpf+AXuEDkP/zZ6VAAAAAElFTkSuQmCC",
    ["globe"] = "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",
    ["hammer"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAC+klEQVR42u2bPa/TMBSGnzi9VIKpEgMzM0ICgcQIKgsrA0gsSEj3igk2Jn4BA1dihB/AAH+AgY+NLwl2pvsTGBiANjksx5IV0lsnbRzHjaXI7b1t4vexc/z6OM1EhF0uhh0vI4ARwAhgBLDTZdLz9TPthEzfC1BqHaYBPfoAo2LrSg4UKY8AKz4DrgDXgD3gO/AO+BUMgoiEPozWF0Tko/xfjkTkln5m0nV7Qt8CtufPAx+Amb4vnZiQ6+sD4IWO0mUqMcCowE/ARWChQ98tNgjmISCEnAZzFXdZxRc14m2bjP7/ObCv4idDB2Cnurn2sHhMj51D6MMITRt6hE4hhARge/yristigBAyCFrBp4AfwBmFYjzhlV0ExtAjwKjJeahA1sWCzkdC6BhQaC++0p7MG3j/biD04ARdh7ev7m8pIqX4lVI/L/r9jRxjXwCigdAngDoIZWgIfQNARPa0PhCRQg8JBSEGAIjIVOvHzu2wCYTc99omkrTcH+A0cENnhKxFVsnODnf1tYk9I+Quj2fAG10olU7jC2d5vK7YJfVv4BxwpHDKWJOideKXlTblLc53Erjt6zJNZOInFXf40nGRvmZJgOuVUREVgHXiba7wPnBH66yhYzwRqxO0+cCZiHzRyL04JppPG5ole66nvlNizOInxzjGYsV0aM93yXc6jF38Ksdov7/UY+Gc47CJFxiC+CqEeyLyc8UtcOhcM4shLe4T8JokOexmyVngpkb7PeAb8Br47MwEvWeEti3eZ9us8W5SVwC6El9NnYtjeKTNVloXALoWH3VafFDitw1gcOK3CWCQ4rcFYLDitwFg0OI3BTB48ZsASEJ8WwDJiG8DICnxTQFMUhPfBIBRMUmJ9wVg83Fz4G1K4n0WQ3Z5eRV4X8nVD158k1vgkQr+m5L4No/KiorMUhDfZAQ8UdFTFZuEeN+EiM2xzYEH+rdnGhCDPdXd96OydYlG47P1lEoMkJqNyoIESjb+cJLxR1MjgBHACGAEsLPlH3MgNEJUhBnGAAAAAElFTkSuQmCC",
    ["handshake"] = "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",
    ["heart"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE4klEQVR42u2bzascRRDAf90zKwGNiCBBURMRPXgQzEFMDiISPSti3l+gEN4l61+Qg/A0ISYQPSS55CYRRA+eFEQ9GPHyQEQIKEYNPpQQ0Ciat7tTHqYaimHfzvfMrpmCYWZ7pmuraqqr62uciHArg+cWh0EAgwAGAQwCaBJc5rz0uJsQQATESpgoTtHfsd5fRty1BeCVgBkwVcJuBxI9i47PlOCoJOOuIO6oDh+uoiMUGAdYA+4GDgLPAt8BjwFfAd8Al4CPzTxRRnYSqjO4nwcOAI8DTxncnwJfAteBi3NoKg4iUvaI9fyoiJySYvC1iBw3ONwcvHbsuM4pAqeUFktb4aPMw05EIr0+LCLXlICZiExEZKrX9jwRkcQQ+7aI7Fcc3uAO1/v1mQBJDu6ZPndNaUJpdG0IIBB50hA4KfiWpiKyrdebIjJSfE4Pr2Ob+sy2zikCloaTc4TbiADCmz9iGEqkPNzU8+eK0+sR6Zh9pgwkRmBHMjTXFkBAtGHeThXmrTaIiIzNf4wz96SiEIKWbRQVQt4u4My++yPwoNmPq4KotY6BJ3RsU7e1qKajk+j8n4GHDO07MhkX8L5i4B1gr9l363p0gck3dxiv45vMlNazwLr+lip+QJDcncBvwC4j0WWGQOO/wB7gz0Va4Av43vfnSbGmyiYtCWGmtC+MH4qs5TeMG+paCMbaCMiCy/x6HQGEe98bqa4a3JVHu89Rz5H63qzA2p+3fPcY21VKAEGNdgFPrmDyJAhgr4keXRkBiG53N4B3dWy2QgIIhvVb4A+TR6hkBHevcMZrog5WrYTI3ytoAzAe5kLaFzlCXlXpHt0Jdq+IIAJDN4BHgN8NL6U0ICDabshN7doIOuBmnW3QGsJjGeOyCgbwmNIeVY0FrLp74AfggSXfEgPzvwAPm99S1QiKibAuLtpOlmj9e6V1VoTeolnhSKX5HvCSXkdLxnxg+H3gsHlxjaTFgxW9F/jJ5BHckln+qXp/W4ssf5XCSHjjW5pkcC2GyFVDX6e0bRmNbbQyFLJB54GxasF0CQQwVVrGSlupAknZylAocU2Bc8ArhoA+mT8PvKrXpTSzSmnMmWixTyFkmQ8WX7qoDTqTZ/sMeLqhhGnZ5fgF8IyhRbqqDouJsQ+ZtTfpKMILtuhQHebraEDWUxTSCvBzLWtCwP0JaeXY1U3X+YZS0B54GThjNKHJuCExb/6M/pfPK3q0VR4np7R9VNqDozkl9tJH3LAP7oHTwB3Aa3qu08GRqNr/BbyluOMm6wmuhVbZ4Ii8AHyQWSpVlhfAi8CHlbtAOm6TS/QtfaTe2fWctpidcIjOHSuuuI18hGuxWToYqAOk/TxFNcE+c5C0x8i1FXf4loOUkTKwpus4z00Vs+bXdO6o1aCroV1g0THS83qBJohwbz0zt7WjCwFYRk4sEEIYO9EV80U6RJouVXnS7o371KB5Y/Q88CtpF0rSVUHWd9y0IKTNlFfn9Adc1XvSptHrs1s89BdcBjYy4avXscsm1O4EXMffDIW44TbSttd9On6FtAy/bXwA/o/fCwT1/ge4YDTggo65rvOMroevxkK2dh9p6x2kLW1XimZym4S4p+qNU6N3yRhA10fpzfX83WBs8nu9gBs+nGQpyti9qyA9l7SGz+YGAQwCGATQC/wHeBgJEPt1ex4AAAAASUVORK5CYII=",
    ["home"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEdklEQVR42u2aP4jmRBjGf5PkU1BUditPCy3c7VXuLLURESysrhIUcRHtLFTQZhtBUPBs9s4VwS0trAS5Q+wEzwXFSvAPlirIriJy532b5LW4d/A1JLv5O8neZiB8k3yTzPs8M/POO8+MExFOcoo44WkmYCZgJmDUFOs1WkpGrNsBmcnLSSHA6a8AD2n+K+2NEpqIaKRuL8AWcFmvLSBXe1zQ1ggcCC2AA+AJ4BMzBGLgReC85vNQPSEaAfwG8DGQav2R5reAC0pKFMw2ERn6ciISa35D/kt5IZ9qftu8Gw1tXwjwHsSmAsz0EnPvfw80/5GIrOh78XElIDLGbyuwVIH61n5aRB4QkT/M/56E3RAkDAmeAvhloeU3TJnTIrJvSFgaElaHJGEI8N7QFRG5aED5Vt8XkbNaJtELEblfRL7RMgem/A9KECKymDoBFvxuCZh9Aybp4b1JEeBBrFWA2DuiJeuQ8FjfJPQFfmHG8l6FQ1urMZa977hNRD4wJJT5jsVUCEgqHFlbb17mQNPC9LlhvufGJMCDP1sA77vtxZZTWWSIeKcQP3gSNk1ZNwYBZdFdZqawrhFdWQRZjCO2SwKuwQmwhj1/hGFxD+HsogbRSVuiu0R3FyrGZy9ds+ZQ837mi7ZRY9foLtWFTN63c6rpbLOuoXNT8MXpyYNf9j091ZhufzEryabTbSMCkooAxYO/KiIPDxGlHeF8T4nIj2pD1iDg+t8V1RBMUmAVuAScVlEjMfreFaPpZQEkjEzr/xX42Qiqsf7nbT2jtsZtFSGn0tTjwJcKPiv5oANu1bKhUq713lRh8wrwGfCcUZgaEeDFyS3gU2DdVBpVGBQ6FRXk3NiWA7cD7yuGSqxRhWqbaxd6QRnMTQWXgHdDq7c1lObPgXNqo7c3Uwxn9D5uK4qKjrsd4EngtwnucjngJeAVtVXaqsJ+zOwamToG3gOeAf7RMT+1lCgJb6m67O0+r1hKnXRyiJNBtfod/fBllbbTQN6+rU9ItNt/aHadWm+NOfMB13LryjpO1wAMLTdI8gq7WxEgxnFkHVomG6E31LI7qRl4dNkEXQXe1rp+qtELBLhPh9rLwF6hVzQJmEbdHfZO5xzwVIeWfNZEecdyb9CfA7jWoBWv6TtrLVt/EucDfFf/zozHP4FvDykvwL3APdo4yxvhgMTNJlr7Gnj0iPKvAW80nDUmTYAU6otMuFq0JTWE3ZBHZMQAz0vm7/wkHJFhPiY3EzATMBMwEzAhEaGv7ySFpWdSQrIzsUBeYUud8pFZ9o5CgCvM7b+XlEn192/zbGmedy1PIVR2IQlYmuDlFuBNrktllLTSI+bZOrBZIVI0Ke/v141YexDiqKxflu7oEjfjukxWNxxuqgi5mut+B3wPPGgaQoZ0gqf03UWDIeMaDjHXoFEi4K4G9rQeAqKGvQrcCdwdatXG4RrgFeB14K8KBzvIafEIuMOQwkhKsNNufzXkcflopO2w3m3q0gMc09sXCBoIyRwKzwTMBMwEzAQc8/QvVJd85iTAYYIAAAAASUVORK5CYII=",
    ["image"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEkElEQVR42u2bS4gcVRSGv6p+jCAxjiJZuBLRjQkoODHiwgQZRsGVZikYIkMCgrhwI0TJRreCIOqMD4zgKnEjCIqgGx8wS5OFg1Fc+Ng4IREl/TxZzH/xcOnuqequ7q5kquByq+/j1D1/ncc9p24nZsZuvlJ2+VUBUAFQAVABUAFQAVABsHuv+pjzkpLyY9MGoKaH9EsKQCKp7mWekCMWSB3je50UJCV58wlwya3JipSAwPxjwAvAwxOozzRB+AlYBz50L8YmlYDA/Cqwdp3YtnXgpEDoTQJATQQOA187YrUSM98GmsAp4DXHw9gA9IHPgRURSoBPgIuSjrIkFPYCx4BbtKYt4F7g8khVMLNhJVF9q5n9bf9fH42YM+9yXGtsqX5U7bVhc+oZXYu39JuSjCbQGWAvgnr0Zugug5hvRp6pNo2NUFMP6wDdiPnuCNc5bQ/Q09pybYzqBe22AqP3AU+p7VPgwgxBmMlOcCc3+RbQUPsrwPNySWlZd49pQczvB94V8x2Vhtr2a0x6owIAcFR1YLzhDOTRMkeeVT5gwvlBr8+qjlXA9/VvVABS4DxwYoAKnFBfaY1gEV4ggLAOfDdnNzgXADwIF1RmvRGaOwAehNT9LjXzTCGpMYjpxIFSunRafQY5Oovi8STnlnWqAE5zH5Bq8YvA+8BnwP1ioj4GgCG6TK4HAEII3Zd3OA48Kc9wu6LG2hgAPiBA0jID4FPTa8DTQAu4CtwFfA8sqb+RE8AvgH1FgpBOmflVbYgWgJt0f48YOajf9YwAtoA7gI9dGrxUAAxivqW3/KfEv6G2ReArvdmuk4RRAC5o7DJwWmMmN+IZcoKLZrblcoKn1V6Pxoa825rGXVW9ZWYPqu89tbUdvVVHbxiNf8ysY2Y91WZmyy7fF+Ydiegf2SknWAQAOzG/pL6G6hfV13HMvOGeG9O4ZGYHzOykS3j2zewvM9un5zfmBUBW5uvRQlYdvQDCmyoxjYNuPWej/i8jcGcKQCMn80S/Vxzd1gBAYulJtJaLkoBWtJ5k1gA0x2A+BmHJfXNoOaZGSc8hM+tGKvS4+pbzApCO6TlStj9BeWu/wPbX2RVgQxa6O4RGV/0bwCHgR6W0m8B/Q2gEq/8D8JLu+3KJZ4A9mjt1L/Cq2j8Y480Pk4QDZnbezP4ws2cySk9sD85JOqauAi+b2esFMB9K6hZ5c9Q2bF1pZA+CKnyj+37RAAQ97bv78NDLQh4zW3B+OU9pOKabGcYH+/OIW1fPvaRwf7gIG5BEgctt0sca8BvwkPQS2YLeGKXjwtx2hvFtjf0WeE52YFCoPNG3wRBwXAF+jiKxcPDgbW1rl0cYvGmfB/oF+BW42xlFA/5l+8TIyIx01gMSx9g+dtIWaGmRAQnFfhtsyyOdAZ6d9ICED5jekcvziJYhxeUzRqHeAJ6QW7ZRGagsAPjDRqfYPntzZ0lznFeAc9onbGVJv+U5JheI7ZE9KOM5oU3g9zy5xyTnf4ZqeQ4hzumqOWNI0QDEOkcJjWAum5RU/xqj+jxeAVABUAFQAVABUAFQAbA7r2uR0IbwmJyveAAAAABJRU5ErkJggg==",
    ["info"] = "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",
    ["key"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEAUlEQVR42u2aS4gcVRSGv6rqSTtKYhxBUXyBJuBOF74QH0GzceVOUCMadCFkL+4GwYVrkaCBBBURF+5cSJBA8B1EUGNwoVm4EBETEzQ63T1dv5u/4FD0s6Z7Hsy9cLlVc+tW1fnq3P+ce3sySWznkrPNSwKQACQACUACkAAkAAlAApAAJAAJQAKQACQACUACsN1Ka43w6gAFlG63RMkabIoWExhZbBUQ03hA5tr3+e3APcDNPr8AfAF8G67JDWLzFkmT1Cwc75d0XFJPg8v3kg5KWvD1+YTP2JA6jfG7JB0Jhq5K6obzXg3KZ5L2bnYI4zSgcvtF4ARwN7BaE8CLnuu7w7gusAM4DzwM/LBZp0M+QX8JvG7jO9aNEjgGPArsAW61HiwDf9j4DrAEvAdcGYBuGQ0o3O6zS3cklZLOSbp/xLjrJZ3ymBW3y+5b8JRaj1oEGxppQO56wob3DOG+YEwRHpgH4VuS9LOkvrXiT0k7N2ieZ000oHL9PcCZEDKPAQeBBaA3xKmqvgPAO0EPXgXeBP5dJy3Y6/brJolQy2L3PHDERiwADwGf1/KBQcIJsBM4C1xtg3PgP2DF18wrSarufZXPDwOHfFxOmwhVSc4OJzo/+SajxEw29h/gR+DBkCIvuq6LvPmZL9oTv3KG2p8GQPxK5Qi3H1RKe04s/QH3nfSL5jXwMdUe1DeTVPiC2x6wyx5x0Q/sj3nhy8I8zOaw8iwm7DsMnBr2zq0xX/5kOG4BjwPfjQFQ9d0L3BBE8A3gw0FuOIGhfeBZ4Bn/7W/gabcM6HvKU/CSjW+UB2SS2pLOOAz2Hc6uqcX0eH2MvSedA3SdD9y0xnD2ckizz0lqTdg3MgzmY7LADvCaXbhnRf/IbS/MzdzHfde3LH5V9PgA+NWeUExZ224Xa9Nsd7jm8iF9rXF6k48RsRx437G0bYPuAr4EngshrgSuAPYDnwAvGFAL+At4xS+2GiBNW8sBglrVldr0jX2NRVB+6S7wJPCNY2vHCdJRL3ZO+0G3ATd6bMfAMIxfGsz9YfnFsKSnDIu3bFaLocoLzgKPeLOjHVZ8S3b1fTa+5zFtw3miofANKt0h4RnguhAK5ffIZrkhkoc9gWVJv2t4WZF0NOwFFGsUv2r82xbiUtJ5rzcqkbtT0mlJv0k6MM0exDR7gnE9fy3wGPBAbUvsU+BjZ4zM6MtX9zhujcHedYtDXeURhXOPS/PcFM3G5ADxpTWjRU8VYe4A3vW0e8nHeZimZZN9yKzhv8pmwUjVdo/KOa72Rn3lrEGa3RjARu1elbPebc622D9LN/rK8/plaEN28NJvgwlAApAAJAAJQAKQACQACUACkAAkAAlAApAAJABrLP8DxuKrtvflgvsAAAAASUVORK5CYII=",
    ["keyboard"] = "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",
    ["layout-grid"] = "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",
    ["leaf"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAI3UlEQVR4nOVaaaxdVRX+zrn3vUcrVUoASxUqRKiIAwRSjBLRVisqYBQTQY0QcUB/VGs0hB/GITjH6YdBIagQjNIfzAqKGBywcYgNNkgtg3WAIiAt1rbv3fvu/cxqvpUsd/e57w6H9/p8K9k5955h7f2taa+99i5IYiFTiQVOJRY4lVjg1MT8p+UALgRwOoACwG8AfAfAX/v6muR8bA1dzyL5GPenSZIXkSxm4lXMw1mgAaADYC2A7wM41PQo7Tt15d5vBnBjL2bFPBOAgbQBnwrgegBHZcAbOagHALwEwOR8D4JFAPYiANf1AO/v27PjAKzsxbjE/CDK9F8L4EcAjg3gXdv/BjAdvnHBrK0Q0j46EAVQZP4/C8B6ALdI890A3lobwHsA/DjDb3VPnJzbaF6Elj4bI7mU5Jkk71F075Ds6rdfp0lepm/Wk5wKs4G98xTJiaoxNDE7VBWk0gg8AWAxgMMAvAbAewGcrGdm3s0kyrcAXAHgMv3fCGAKwHjg+Uy5zH25gTUxO4ErN9UY2IMALALwDA3yFQBeBeCM8N60/L8Z/N7A7gLwZQCf0n+7/1sAuwEsSfp62WwKoMiAPlggF2vefgGAEwC8EMCLATw/4eHBLAKPEf9hAB9THuB5QVOWsRXAsoTfKgDfzSmiWTNwhE4OUZp6CoBXaj5+qTSfUjvwKAXKeRWB9w4AdwP4MIAHA3h/19rvZEmN8N2pyYxRuwCKwPwIAb0IwFsDGGiwrQDKm4/DeRTJ9XEAfwbwVSVAPvY47fm3myTQ2O/xEqxZSO0CKNS5+fLLZZqv07NpDcZ9tFSLmigrguW/ADwG4B4AVwO4XffHxTeCR+D5J/Vp8SUGQnOLfzwdAiCA5wJYJ/CQlhuJKUeA6awwpURmp4DfC+BnAG7VfaMxadB4V1FD6W9OOCfULYBCjG2a+oqi96QGOh580rUPAdgpULv0++/SmoH+I4CHkj7G5ToeJ6rI44XxfQrA0oSPucEddQmgUIdm8lcpqk8Fs/N52ge0TW2zwJqW7gfwZIb3mL7rhpgx6Nhslnhecv/o3MvNAZmnK7KrNYW1FN3jPG0R+9fK3W/OmZ+062Cp60ya7kVudY9knh1ehwAKdbACwOUC3w4m76Z+tzK0a8K3LiAHyyG02y9tD1bodGQdAqCAfF4W0JbJOviWylEf19TlgunIRWaLdmTm/DQ52kfDWMAFAM4ToIlwf0o5uTUI/NOl4Spy0HsyAohBcejl8Arl3q2gXWja+azAj2s6mm3wkaYrFlojCaCh1dmyJM00894A4NNyh+mQns4V5fqPidFQAjgSwMVhdeZ+/6B83hOV/dLNA4QsUx1aAA2Vo2wlhwB+L4BvKHkpDgDN9yJT0NACmFDw6yaLjK1KhMbm2Of7AdseRQBLtKaOOX1LCxQrQBxotDSDbfco0+CJ8qHpZK7dMITpl0lpy76ta3OiCLWIVABPDCuAUgseX9g47VRu38isvqrI1/DRXSpL1kOQ1xeWZ/huqxrQTNRUvc7TYGf8l5AGz0Re9GhrNjlPAfUuAHeGd+qwBKrMlpIpa2gLeHamk219DtqDZls7uJ8EsEb33ql6/43qZ9RZpCPtH5EZ7x+GDYKFCpqRukp9ZwLva3lr79KMsUbf79aS9VwlKeniZVDy5ffqilngl6MEQQ44mEao29sy9FIA79YOj6fRnkyhpuSpVHx5R5L2uvat8DKUALqqsKSdWYk7JS+DtaT1swB8BMCr9bwj8F6zs0B6QyihDesCHpfMok7LVKg3jFIV7mYKDIUWRv67KQBTAmH1tw8CeIt80jXs75iG/gngo6r7ZSu2A5DPROsymyJt7SZnrbjZB3NjvCXZzipUYoorv2mVwy3Cv16//ftmqOsZ+N8DuESFz1FnAK9AWc3vbUmJ3YR6W8/jMuxvE/MkbTa2w6bkoySP1fNzSF5F8t6wMdlRY7JheQ3JlckG6SgbrOO6XhvG5v0bndarD/TZie3SPqIOvJM9JG8meb2eRfJdXBNYS/e2k3y/eMVzPqO0pq7nktyd7ArbrvGtM/WDPjtaTPIHiWRT6ibAo9a/TfLkwK8O8A2140luzWyZU5bbkw/66KjU9Q3BDVJtO/BWAvyHJM8meUiGXx3gzfxvS8C7gr7UDy/0Cd58dmPiAr3oBpJvIrmsZq272Td0vTZjhab9LSQPq0MAkBnd3wdoO6/3TZKrSR6eCHHUQBdPjaACPGV9JoAz+uWJGbR/DMmHEhNzKee0Hr+vOvoyTLOxHKTf5vO3VxyONPrAILxR8aCQmf0i8asIPhXCkyS/qG/LMD2N0oqEz/kk70tMPoL/zKCuhh4dX5KA9w7NzO6sCIj2/CaSzxGfCZnrIJbgwh8LMehETbc7MuD36vo1zVYDCRkVD5Yn86p3uIvkWgG8Tvc96sfg+ADJdQmosRDAGgJXhv9NvROFtVIJ1sMZ4N2g+c+RPHgYK0OFBr6QAWVAPxTeO4rkXXrWyrxvidImkpeSPHqAQVn0vkB+vj2jBHc/t8z1vY7BzdSKfVL4X1qkhUq6qPi5SuNe+/dN0it1P26VxcrRpFaTj+v4ymZtXlpJHfrmUOXyq8RzSVKDiKdCvQplu83vA/CTkQop3F8qnvBEMndYo+ful26qy5TpuSVUZYpOZrb/kTvt0u+9Fd9Fc4/rEHOLFTUEWeRuXp4ZyGYB9tw7bYtIXiyzzwmin+QpB7ojc/d7loydrv5QRyszRnFS8r+joyVVBx4hc75C335PJSlf4/s6v+p7vx/PDnSTI3N3yM2s/Sq4z+jE/aWyI2OyFybm36tNaNoyS3oio91OpuXIAugnxKs2jfcTBFtJUdGC2NtVuhqkctNUMDtFmluls0TpQQULao+q6LJJx+I26l57gD2HoajICOBvOpLuZOZ2DoCfjlC58VqhV27Tmp27iu8UzRqVmXtfT/5v0QZGesBxEPLTXpMS6B61vWpT0vas7y4XGQswOh/AG3U89Vs6sfl/SUWFABYMlVjgVGKBUznXA5hr+i9Hj/7kTzh3aQAAAABJRU5ErkJggg==",
    ["link"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFLklEQVR42u2by4scVRTGf9WPic+ZhWBMFlFURNQ4MZq4cycSkaioJOpCYdxofOBEF/4BupEI4sIHiSBuDKijOGIyRBHBjQuFceED48KFiXGhiSZmerrrc3MuHIrunqruqpoaUheK6um6VV33u+fxne/eiSRxLrcG53irAagBqAGoAagBqAHIr0V2rJnWymHAAcQYkAM2ANGrMgDRGEywYYP27WI7/5Oi75q2gKbNbATcBewErgWuNiv4BfgBmAMO2eCblbQGSVmPhp23SPpKK7cFSdfZPc0Rfq/QI6sLhFm8GzgIrAM6QLtP8Iutbxs4A9wPfGZ/L6/FGBAGvx342tynA0wAp4HDwI8GxPXA7cD5wJIBtQTcWzkQUppKZKZ/gaRFM+0lO38q6YY+90yb+fu+ZyXtsOvtKrhA2o4tOz/mBiJJH7o+TevXcr7ekDRXZRCyBL5I0heSYkldSX9IujQBEAlAIjtXFoS05o+kSUknXHR/dcjgk8BVFoRGSrYHsB6YcoTm+xS0N7Y+sWWBjyxodiwwzgE7LCC2qHgt0LZMEFon5X1pQegmnl8ZAEKe/NMobpj1K9y1PEDYZmm2WUUAIuAv4Df33T1mFUpZAQ4CIfCE1403qMyKspGBBHWBj+3lOsBNwDM2a60RLOEB4BPHJm8GHnZ1Q6WIUIjmmyT9bWmwI6knaSZFNuiXIpF0maXTrj3rc/utRpWyQJi5hrnAbGKG9gMzZiFpLSFYzXHgXXteA9gCTJbpBlmyQAhQbwOvmP937ftRQAgp9jv3/ElLt7J3a9oRVUUSC5aw10CYsBcfFYQIOJvQJ9YbED13qCj9Miv5kAuKe+3zrOME++18wJ7dXQH8LrDBPVsWaDvAUeBn4H1gvjBRZcTgEblAts9R3K59nnEUNxoiqtwq6SerL3ru/mQ74irO5moUQ+OAEKrEEN0n7Pvdrm88YOCxqx3OFFE7jCOKelW4B+xz7hCC1xNGcJLtNuBLZ/aYO3zgRJVp4A7gwkJFlRxQXMkSDkl6SNJ2SbdIuk/SUbvWdTP8fJ9nb5Z0uMgqMi9f6gdCbGRJQ8w7tIPmGm07Wo5YFSqq5MmqPAiz5rOhLTu2F86xpP8kveSCYlS2qFIEvQyDuVHSAUnH+sx+cI+XEwMtXVQpimP7VHWJ+f9OSU8n0t2D1redshZZCYRWVQAIL53M2dckLGCXDayVoSBbCYRmEcXQKC12y2ctS4ungX8drb08Z1Fla1ZRpYz9AbIcHwMnnKgCsMvR8SgHEN4AzssAaqkbJJpGXOadqLIVeCpjAZUUVeYdCNuA3XatVRYRyiqqXCnplMWBZUuH44gqG0yuD+l1wa1krWoMGFRK/wo8ZxYRNlWMI6ocA95zoso0cJGzlErtEQoB6i2nJ+Qhqiw6kKdMU0gVV1ZjMcKLKuPoCb4tJdYv1pW1R2jUrJCXqBKet8nN+EnLNqTKBqu4MDmuqBK5oukbR7MXh9xTKhPME4SGW3ZvJJbg9ySW7F/MklGqsE9nEAg9+7xnyL2PWt9QbZ6SdFWiKCtUEcpzg+UwZekI8I6lUNm65COmGMkI1gTwuLHB9OJphXZsDRJVloaIKh0nrLw5oACrvAsMAuHZhKjSTRxy7vKCuz8qUxQtcsEmBjYDTwJ3AhsT23KPAwvAa8C3jvSorK2yZRRPwY+nLNdvtL9/t6rypOMz3bL3CpdlCdGQgNa0GY9XY7N02VkiSpi5spp7VajwqPRZ9X+M1ADUANQA1ADUANQA5Nr+B2Ov2f+JsN//AAAAAElFTkSuQmCC",
    ["lock"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEIElEQVR42u2bTYgcRRTHf909MxLD7mrAQ1gwiBjEm+QQPBkUSbwKam7ZFQJCQITInhYiAS9B8KoGCXoQPHgNgRwi5JYseNFD1nycBBWT6IZgdndm/jnsK3g0s5uemf6Ydaqg6Jqqnvr4z6tX7/9eTSKJaU4pU54iABGACEAEIAIQAYgARAAiABGAKU2tBsdOcp81DQAkTup6ubbM2nt1gpHUSIez3KIzYMbK68B/O7y76yUgLKgDHAeOAIeB/db+AFgBrgLfA3+5LVLtLySpypxISq38vqRf9OT0p6Rl10da5RyrXnxi5S/cAh/tsHjfdknSvqpBqFIHZEAf+Ao4CXRNrDMT+SvAz/buAeAtYN7phKeA68DbwH3bCtotWyCz55kBv+xZSfMDvjMjaVHS37nvXM71OfFbIIjrIUkbktYldSXdlXQ0B1LLsl/cS5Ku50A4VRUIVQGQSvrJJr9uz/esveN0Q15ntK38gqQHBlxX0j1Jz+X0ykQCEH79g5I2LUvSD1bfLtBHeOdUDsAFq2+VOee0Im7xjtkYMkV4zhRgv0AfXevnG+APoG39vGv1/UkmQ0FLv2HPNnAb+NUBkDwhh3mtA5dc/WGzHDWARzQOQOasvT3Ay67tMvDIFq+CuWvPa9bHJjAHvGj1qY03EaZw6uz2OWCfPUPaAzw7pPiGd485yWoDzwN3zC4I5EpNkqEw0TeBj4DXbKKzOem6PwJrlAHn05pJxw3gPHBhXM4wDgBh8SeBrwcosjIkrbsNZQ7pPPCho9G1ARD2+xEzaXuuvq60YexyGfhsVAo9DgB94CJw1AZOjMreMumoimTMAQu2zQTcAw4C/460FUZkeUh6xszbkL6tmFr7/EHOSHp9VFO5NaZ7y+/HVZOMjh1bRVxjG/a5447JIltvNedXzCbBI9SxyW0OUF7bpb32fDiEoRU8S6U4VNMKrMAiYybA53ac3bByMsR8tFu9wkGEzwGnXf1p2wJLdTpE6w6MhLN6Fli0ss+L1tYr09af5MBIukOQ5H8ZGpOJ95ozYfuOH1ywtqzOwEjdscGeLXAJ+NGxyBWrS+vc/00FR4O4r7i6f6YxOrx3EnRRkwD4WGCfKQqPBwX3irMYO9N4P0Bu/N+aOg5bFV542C4Fx+jHTuMvDeE1LhWoVon2f9f6K3qO3zVezxCMLtvmcoWaACDJTXrOQOgyuo1Q9J2ncwuvlQ4Ht/QacBN41eoWjdndGlKch/U/zAKfunk8tHFHOk3G9QkumAm70YAmDyH074ATdfsEvQ3xJVueYQp4gsrUXQkl3B8YBwDvj19myz09XxMAa8YlPmHLKZo0ERfIBzFmTB/U4RpfBX4vIzpU1hWZrG4W51zzmpR7gkmN3EJlnTJJ/N8g8bZ4BCACEAGIAEQApjU9BuTIcWk19bw+AAAAAElFTkSuQmCC",
    ["maximize"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFRElEQVR4nOWbS4gdRRSGv67pMc6MjwiioAvBhYIKrlwIEsGtIIi6EXRh4ttofIyaxFd8xDGoaMKIGoSIKIGIC1e6EREXiojgRhduFHxsJjFOMhPJdB8pOAdOOt1z+15n5lbn/lBUd91+/adOnXPqVN1MRBhlBEYcgRFHYMSRkx4yIBqmKeBy4Gw9D/pbVnN9r2f9BfzQBQFk+sEXAfuBK/W8F8le+Bd4Gthz0s2SlhcYB44DnwA3rvCzDwNXAz91wQZcqj1fruAzJ4BzUx8CovXPwGWqDb2GgPHo1ZlF040poVAim4H1wHWr/cKctCBa/gBuA85bpveDq7cAt6rGRDvSWQEYMhVCLL1wN7ABWBqET06a8H6/2j6m7dFAPgZsB87Qc3OjRVtuOemizgMEbY8EHwWeVPKFCsYMZmtege7ANCKSfRh4SqNEI184f/+hHpenigCCI/+QRnXrddwbeaungd1631KbB3eJfHSPzwLnOKNnQjgGPA/s1WO6bgN8B0Xy9wE7asjHehF4EXhVr1/HKSCA4MbxPcBLTu09+aPAy8Au5wmO9/uSlMlvAmaUfFEhPw/sBF7R38Zbhs5Ja0BwEeEdwGvAWc7QefIzSt7ihtY9n6oAMkf+duDNip83DfhHiRv5zF3TFwLpwNRWNK6frSE/tgz5NpCUBWAfeBPwjqbEygr5eTV2sbAMeS9MX+cpC0CA64F9St6HvpH8Ee31XY5QU8+XjrB5hnXqMSpvFUmhxNTcFSJyUERKLRGF1vMisl1EchEZ01L3nKD1hSLyhZyIL0XkzOo9JEI+1rMislhD/oiIbBORcSVuJHuVC0TkgIj8KCL7ReT8uuty0kHM3J7uzqP6LwAvAK87dW+TJ4wq/ydwS6XNvMwJLxk27IPeB37T8yUdr8848v0kSb3Ri8FR3uQFskTS4tYz1wD3ayrsPeCAm9GtyodmiQiAOvVsaFtRBNKBEfXLX6veOznpYU1VMl+Dd2RugsMKr/YkbwNCDeG6tqEhLPNb3VJ0v70ey13A7+riLGmRju2R+nAyd8dNYWdTsWgtRm5bNZIzHBWRHZWwdagl1MikVN97iU5Kij40wXLz0bZs09S1zepi+6TO9pJBqGm7GPgc+Az4DrjTXZe1IH+apq0fV8Je5UsNb9OBnKwWX1dmUXMicm0PVcpVpSdEZKequp/QFDrJOSwiG9wEaOiFmkbRj40ffUzPN7qPzhrIT4rIjCO/VKkj+RsanjG0ktcphfMAYy6hUIdcbcSELlhs1uOiJpOzEfh0LcLbfpDXtFXJ+iCmem+h4zySf6CBfMzh3Qt8/D/c6qohDHif5eanGnrelqv+VsF85N6VTO8PKgBPPlr7BzWRsVTJ2x/SVdwPUiU/iABs8WFKffwWTTZWV2wO6irtPperTyb8HVQAY0piUoOcR9TnV1ds5oCtmtCw2CBJ8v3MBo3ghJKf1lRTHfmoGe92gXw/AljUnp/WbSmhgXzM4b3dFfJtBGBuK67JP6G97xcrCjfmnwPe6hL5pnyA1ARFcU5wlVu49BpwSF3hnq6RbyMAD4sIbYtaUD8fd228oZpgW9R8wJOc6xtEAIXbq2Pk53RPzu4270lVEHnL68yXWw/bQuWsusK6hUoTluUCkkTe5/Wlur/vlfAmPS+XCZri/vxv3M7vztqAQbGgEePeyobGTgtAWqp2qVr2q/79ZSG1IZEPeJ/lCnrBDGapscR8alPiUNP27SC7rRpgW1h+0bS4ucqkBXCzGrmVEsBXaixJbfyntjo8FARGHIERRxj2Bwwb/wGRY1DLuO7p/QAAAABJRU5ErkJggg==",
    ["menu"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAABCUlEQVR42u2XQQrCMBAAp9ajFz/hD0R9kuBzBJ+k4g/8hBevGi9bKCK2pT00dPaSFFKanWaTTJFSYsoxY+IhAAEIQAACEIAABCAAAUw05h3GltG+M/mprzaDi5Y2WAC5aWOrObddAQnYRP8+8sRX0V6HKIFqOR2BffQfI10R1ZyW8XwCDk1l+68EyqijLXCO/iw+NOZIkXAJ7IBLLZdem2CdZBpx3Xd7oWET/FUCuUTvEviONbDIJPkncPMYHPgYLDMDMOhFSBcQgAC0QW1QG9QGtUFtUBvUBrVBbVAb1AUEIABtUBvUBrVBbVAb1Aa1QW1QG9QGdQEBCEAAAhCAAAQgAAEIQADZxQcGwJZHLepT4wAAAABJRU5ErkJggg==",
    ["minimize"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAA/ElEQVR42u3ZMQrCMBSA4b/W0cVLeANRjyR4HMEjqXgDL+HiqnF5hSIOrVh40v8tSYfQ5Gte0pCqlMKYY8LIQwABBBBAAAEEEEAAAQQQQAABBBBAAAEEEEAAAQQQYDQx/aJNHeUz6cd89GlU9bwbrIDsl4m9+th3BhRgFfVrsoEvojwPkQLN9NoD26jfksyIpg/zeD4Au65p2iUF6sirNXCM+iRenClKDLgGNsCp1fefLoJt2ZIo779r2HER/JQCWePnKfAeS2CWdPB34OI2OPA2WCcHGPRHyLOAAAIIIIAAAggggAACCCCAAAIIIIAAAggggAACCCCAAH8aLz90NGsbE4vWAAAAAElFTkSuQmCC",
    ["minus"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAA/ElEQVR42u3ZMQrCMBSA4b/W0cVLeANRjyR4HMEjqXgDL+HiqnF5hSIOrVh40v8tSYfQ5Gte0pCqlMKYY8LIQwABBBBAAAEEEEAAAQQQQAABBBBAAAEEEEAAAQQQYDQx/aJNHeUz6cd89GlU9bwbrIDsl4m9+th3BhRgFfVrsoEvojwPkQLN9NoD26jfksyIpg/zeD4Au65p2iUF6sirNXCM+iRenClKDLgGNsCp1fefLoJt2ZIo779r2HER/JQCWePnKfAeS2CWdPB34OI2OPA2WCcHGPRHyLOAAAIIIIAAAggggAACCCCAAAIIIIAAAggggAACCCCAAH8aLz90NGsbE4vWAAAAAElFTkSuQmCC",
    ["music"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADOElEQVR42u2bv2sUQRTHP7O7MWCEGKuQRhAVjBiIoKRREAU7C/+E2FkI/iWmstTOQvwDTBGwsJHgLwIKsRBRtFBQIQiS7I3FvsHHsHe3l927m73MwHBz7Oztvu9735k335kz1loOckk44CUCEAGIAEQAIgARgAjAwS1ZC9/ZeN/tpANgVLQaYK/RHw9sLWC8aoHc6zMNHJb2LrDTxgjwvQrQkep7JAXmgLPAMrAKLMi9z4Eb0u6EBoDp4lntVd+7s2LcGWAJOCftBblGSf9gB0HbY6ByXl0EzgPH5XMRONZldnIR4rydNjEeDBOAI8CUtOcH8KqLDOtFTqKA0deCA8B56BFwSYyZ6+NVlJEuQlqfB8wCRwfw6sQlQntqwEtretWqGSJtCwD+nF7VUF2NmirTSUuFrTfvJ15eoMsP4D2wDVwGTrYNAG1sL6/+AT4Bn4FN4CXwRQz/LX3WgVNtA6DM2O/AO+Aj8AbYAj4AX0sSJPeuFjjUNgoY4Kd4tJtXy6bSRNGj0yNVDh6ARIy+3uWaTpGtokunzzK4VRTI1FSYlyRBEy+IWJUIjd3oKIlFACIAEYAIQAQgfFnceIsj03QWGDIATlXKK2yMTBwAzngDrABXKLTFt8BT4O8kA+CMXwbuCwC6bFNsjNimIiELiKvO+CVgg0JI9UXT0/zXF9MQAGiaq1PAQzF+V74nnooczBjQJFfdKnGFYoMkV3sK3abtRhZWWSBcdX2uKk2gyj0z4wBgmFydrtDHbY9tAbfr5gf7zQR9riYCphM+BpWuXN/NCjK6o9068FqeNzIAnHEXKnDVDMBVZ9QG8E3uz/tsuD72dMORADAsrlp5lx3gjlKR9wSIXNodibI1FS35OBZDw+BqLv2fALcoFGOtJbr2GnC3zqGIOoPgoFzNFFezCvv5bt//AfAMuAlcE5q9EnBeyHM74zgj5AyekaluXr10mQiaARcpZPFBwjXt0TetG/Z1KDAqruZqZkm9dmPGFxZZu5+ayOeqtfaXLS/3VF+zz+cMvdY5Jue8caIPV4P+T07dc4Ij42qoAPgbmVa1gzc+xJOiURWOAEQAIgARgAhABCACEAEYVfkHPzm4DFk9dRsAAAAASUVORK5CYII=",
    ["package"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE10lEQVR42u2bO2wcVRSG/5ldGysUVgLYUozoEEWsIEJhCUFluYUGpFSIuKNHECmgmEdDgyigQjYFEqGioQtJmlBEFBQ8xEtCIkpADhGEIhCvd+ej4Iw4uuxr3ivvXmnk8XjG9/z/PefMedyJAE3ziDXlY0bAtBPQbnDuyC0AkpJGhGjICcZ9ALck9Q66CUSmdYmkRUnbkj6R9LCBb9UuE1DHEQFt9/sx4FP+G1eBDff3tj1TuWx1gG+58yXgdWDPgN9x5wDngNU6iagSeGyHgDlgE7hmQLv8f3Ts556RtDSAxIknIFT3DeCKA5qCvwG8ADwDfNPn79eMtLk+hE4kASHwVVNp3MqmK70DHHX3zgMvA7t9NORKlf6hDjvvODDngbXgOf/sipHTCUirzD/UZedfAScD4NEQ7Vkzsir3D1Xb+a6p9vyYdhwFgE4aeZX5h6rtfCXnSnlAlfqHLMDz2nkRW83rH1rjakRWge4CTuW087LMbZh/eA1YLlMDIjvuA94Dvu0TwGS18yJEDPMP6fgV+Bg44eTJTUA64Y6bYB/oWSDzLvBAHRHbAP9wCDgNfG8y7Ts5fwAW3CL2/X+jMq80V35QUlfSvmVrkaTvJL0p6aqrLdSR0yc2f0vSX5LeknTR1RcSyyyXJR1yGAqlwx0DGLtJnpD0k6Q3JC0ZQZhgVabvsQGMJW3aAjzvrqXkdEeBz0JA5M57Acgzkr4wYeacIHFFdYRE0oaky1ZPWLZr7SEyl1YQaUn6TNKLkn5zVZwVE+ayCZc4oaISgGMruirpnKTzktZMM9PxtqR3Ms83hsMRcMk5l4t27f6K4/Ysccdjdt8Zd/134LB7g+R6C/Qj4FIgXNlxe5H84tW6COiXyRWN24vkF+n5Vp0ExCXG7UXzi3aTBBSN28vILyaCgDx5/T1G3GbB/GJiCMia118Hvi6hjpCbgKqaEAQB0UeSHpX0iqQbFj8g6aikY64jhKT3JZ2wCLNj9yZVhdlxDXF7YiA6BuoRA3nbgHft3guSHreI8roLonoHoTnaczH6LwZyV9JpW/U/JT1lyU07IObA9AbTcHbeiPjbhbtIWnCJDgd5f0Di/ENIUDLbIDEjYEbAjIAZARNOQFRCpaeK0cojU5zhHZ6Orh29igugWYH3JO0NkLkwAWk83rU4fcs2OaXv81ZD2pvWJPctunzOhd/ROBoRj1kNvu1KzoclnZX0uU2a1LzDy1eIe5LWLY/Ytv4FJgdGTFS0KBpZm+lL13nxxYoLwHqGAmju1DVIsR8KOlZ3gl1nz5bRGgsnPw5sD5h0x4QaVQDNQ4Dv9i4CZ4FbAxZjA7i77PZ4yOK6TRZWem6ZcIvuuVYBAsLnN60PCJDYgV3bHCFzYQ2ICgjkV3AcAsLSWlbCo6q3yGRRydA/zI0gYG5MOx/X5CrdJNXKIWy6SiEB97qVy0pq1OQ2uazqeqSPBvzhyMxjVhOxUXJc//Aj8LSRkY6bwJMDSujjONaJ2io7rn+42accXomdN7VZeph/6AzZLF26nTe5XX6Uf+g506jMzpv+XqCf3Z4Cfg4aoFtV2fmwo+5vhlquT3Bc0oeSjkh6SdIHTXw7VDcBviHTNbALlm226+4JNElA+OVYPG2fzYX1Bqbxw8lGgc+qwjMC/h3/AFd6UK/AFoI4AAAAAElFTkSuQmCC",
    ["paw-print"] = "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",
    ["picture-in-picture"] = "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",
    ["pin"] = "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",
    ["plus"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAB8klEQVR42u2bW0rEMBSGvzbFJ2/jIgQX4G1Jgm9uRcYNuBdviI+CO/BJkHlSM/FhTiEMFcdeJsX8B0Iz09KUL+ckOX/aIoRAzlaSuQmAAAiAAAiAAKQzZyWZVQnbLgAf1UNuAAJwbPW7nEKgtDIFbq1Mo//X64ZrzgWcuf0JcBOFgAOOgIfomn89CAbgI6rPge0cQmBux2dgFs0A5Tp7fQwe4GzkX54VtBASAAEQAAEQAAEQAAEQAAFgtIKIW0ps/qoC/bTuL5ZK2870QwIoOmZttfjw2XDuy85/tbx3K3mt6iBjvXQAsdPQyzvAxHqyjXft00JeW1URqt3rEjiz+lsLMbO+vmQhgMQQZuYZbe85sd9XwPmqYboKgCYZq0yVv//inXN73lMWWuOv8lrVUdkJHSRx1xDDoaVEXgwtijaFwFit9xBYtkNgs0PPB2ALuLajN2+4AJ46qsIzFsryYLJ4Xzs4FfAK7Nm0V9kYc9fTjtOg06Dr4eF2G+J2M9or7LLW8EOvBH0PAPwPA6vvoQ3lAgIgAAIgAAIgAAIgAAIgAOMF4BsytpADgLq9A8v+fJQIuZw8oAA2onoJvOcAoBZU71lIV3X+fwU8pnhbrEj80VTyV2VTAoilq2xflnbrVoDGFgJaCAmAAAiAAAiAAKSzbxT1fyopEmY/AAAAAElFTkSuQmCC",
    ["refresh"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFZUlEQVR42u1aS4gdRRQ93e+9qBN1FEdCghgkJuKHKKOTYGQQFzEI4k7ELERHh4C4cOPChSi4dDFZuIo4fhAFceFKZcaFooYYcTEJiQsTAxrFmIxOZPKZ9+nj5hRcin6f/r7E6YKiX9fr7lv31K37rYAkVnMLscpbBUAFQAVABUAFQAVABcDqbfUh0g68e/7fAQjVqR7FABJqvDQwgoJjgV5MjRpAAGApJY1aF0CHDkANQMfc3wHgYQCTAG4AcKeeceJ/DMAhAC8DWBxwW/g0kjeSefdAHSTXkJwiuZ9ki4O1d/VurQ+NUL93k5zU7zDpfPNm3k56iuRhw1ibZHMAAOb7AGDHX9E7X6cFoF6AyG8AMAtgl8ZXAFyh/2sAfgVwXOK+ZPTB47p/SbqDPWhcA2AvgCnt/ZsBjAA43+PdQrdAXdcJkn9oVVbMqv5J8g2SO0iOdPnG1X3E3v23meRBQyMieY7kxjRSkKfYT5D8WxO7qOsSyVdJrvPeCQWa7ejCQGD+f4Dkor7tdEpH14cG0B25A+Amuy2G+W9JbvGkJDQKspfytGOOoWnDdNtIlxt7wZPGwgFwzKwjecpjfp+ZSL0H04Mq1Bl9NzIr7gPwZtkA1ATCvMf8WzGrl8aUguT1JL8woh7FWA0nDV+WqQMcY095zB8wNjrMKFn3GGXXy3w6iThC8sqk0pbGE3RBTEOmbItM0zkA4wBO6JkoQ4A0AuAkgOuMR9gx8YQfRAUAlgFsAvBXElMYpgxqCGA3gNsANBVUzQD4RbY6SuuY6noBwB4ArwvkQDQc7bZ51oE9IgCS8ZVBRA8aETxFcqyPls+y3XbIjzjSZRs4PfB0UkUYplj9SCu/VSsRAngfwBkvusvDs6xL9PfLQ7xbAdU72iIw4TW0HQvNBzgAHpF729L9J4ld0P6t44XUgQCfV78RwAKA9YbupK5RUSkxR+hBowh/A3A4KeGENDtiPpBkrAFwGsB3BqQWgPeKzgk6jTtmxk6kCkKygRGJ3lEjycsAPkyaXgsTmqhIkZvdawtdcnxFA0FDuyWTuS0pX2FKW90w94tDAMC1MzHpt1LS4pGnrYfVaj3mVagEWMKNIQLQ6ANIrgA4BfgvgJ/N+HiBFqCfyzxuGF8282JREuBs8aIZ2yizVGZhw9HabPi4AOCfogFwz/+gaxvArQBuEdGySm2RHLFJM3ZUAVlYJADuw5+ZYkcDwKMl1hrdPt+q4KflzSksUgl2tA1+VOTnlNCzWpGoJHNIAM97LvKnaXRRmHIFmgA+MGnv2wE8IeK1guuLkfb+k2K8DuAbVZbCxMo4Q+VnjORphaIdksdIrlX4GhRQcQLJhq4fe6n3VBnhPFJir3kpsVlvokUw/4zH/Fdpq0JZAHB5v1GSx5WsdBPaYyYc5Mz8BMllZYKbut47DAAswe0CwNb+pnPIDNsCSrfaw4tpRT+vwogtWrgcvUtPzZjJhwl0Q2Ced2PPkTzrif6+rMznVRqreyC0TbHiAMmdMaDVdbW9HsPMXSQ/Mrk/n/nMOci8i6PTZrIXze85ko+RvHbAb91P8m3DcNPk/+3KZ9YxeZ4Qqcsu71LScr1scsc4TL8D+F4ptEPGd28ombEJwHb5FfDebysxutc7a4RL6YSIE+ENMokrMeI7SGt5BdA5KVvknXovwlmpeXt41igw25pejyt6znk6pJb3fIs6JOXSUy61fROAnQqa7lNecdR757z6AoDPFdz85Lns0eV2TM4FK/Yk11UA1urUmI0bjinZcrYHkJfdOcG4Q5KdAZ+NysgylQVAXDor7JLqLnVCwwAA1WnxCoAKgAqACoAKgAqACoAKgEug/QeYMTQsggYVUwAAAABJRU5ErkJggg==",
    ["reload"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFZUlEQVR42u1aS4gdRRQ93e+9qBN1FEdCghgkJuKHKKOTYGQQFzEI4k7ELERHh4C4cOPChSi4dDFZuIo4fhAFceFKZcaFooYYcTEJiQsTAxrFmIxOZPKZ9+nj5hRcin6f/r7E6YKiX9fr7lv31K37rYAkVnMLscpbBUAFQAVABUAFQAVABcDqbfUh0g68e/7fAQjVqR7FABJqvDQwgoJjgV5MjRpAAGApJY1aF0CHDkANQMfc3wHgYQCTAG4AcKeeceJ/DMAhAC8DWBxwW/g0kjeSefdAHSTXkJwiuZ9ki4O1d/VurQ+NUL93k5zU7zDpfPNm3k56iuRhw1ibZHMAAOb7AGDHX9E7X6cFoF6AyG8AMAtgl8ZXAFyh/2sAfgVwXOK+ZPTB47p/SbqDPWhcA2AvgCnt/ZsBjAA43+PdQrdAXdcJkn9oVVbMqv5J8g2SO0iOdPnG1X3E3v23meRBQyMieY7kxjRSkKfYT5D8WxO7qOsSyVdJrvPeCQWa7ejCQGD+f4Dkor7tdEpH14cG0B25A+Amuy2G+W9JbvGkJDQKspfytGOOoWnDdNtIlxt7wZPGwgFwzKwjecpjfp+ZSL0H04Mq1Bl9NzIr7gPwZtkA1ATCvMf8WzGrl8aUguT1JL8woh7FWA0nDV+WqQMcY095zB8wNjrMKFn3GGXXy3w6iThC8sqk0pbGE3RBTEOmbItM0zkA4wBO6JkoQ4A0AuAkgOuMR9gx8YQfRAUAlgFsAvBXElMYpgxqCGA3gNsANBVUzQD4RbY6SuuY6noBwB4ArwvkQDQc7bZ51oE9IgCS8ZVBRA8aETxFcqyPls+y3XbIjzjSZRs4PfB0UkUYplj9SCu/VSsRAngfwBkvusvDs6xL9PfLQ7xbAdU72iIw4TW0HQvNBzgAHpF729L9J4ld0P6t44XUgQCfV78RwAKA9YbupK5RUSkxR+hBowh/A3A4KeGENDtiPpBkrAFwGsB3BqQWgPeKzgk6jTtmxk6kCkKygRGJ3lEjycsAPkyaXgsTmqhIkZvdawtdcnxFA0FDuyWTuS0pX2FKW90w94tDAMC1MzHpt1LS4pGnrYfVaj3mVagEWMKNIQLQ6ANIrgA4BfgvgJ/N+HiBFqCfyzxuGF8282JREuBs8aIZ2yizVGZhw9HabPi4AOCfogFwz/+gaxvArQBuEdGySm2RHLFJM3ZUAVlYJADuw5+ZYkcDwKMl1hrdPt+q4KflzSksUgl2tA1+VOTnlNCzWpGoJHNIAM97LvKnaXRRmHIFmgA+MGnv2wE8IeK1guuLkfb+k2K8DuAbVZbCxMo4Q+VnjORphaIdksdIrlX4GhRQcQLJhq4fe6n3VBnhPFJir3kpsVlvokUw/4zH/Fdpq0JZAHB5v1GSx5WsdBPaYyYc5Mz8BMllZYKbut47DAAswe0CwNb+pnPIDNsCSrfaw4tpRT+vwogtWrgcvUtPzZjJhwl0Q2Ced2PPkTzrif6+rMznVRqreyC0TbHiAMmdMaDVdbW9HsPMXSQ/Mrk/n/nMOci8i6PTZrIXze85ko+RvHbAb91P8m3DcNPk/+3KZ9YxeZ4Qqcsu71LScr1scsc4TL8D+F4ptEPGd28ombEJwHb5FfDebysxutc7a4RL6YSIE+ENMokrMeI7SGt5BdA5KVvknXovwlmpeXt41igw25pejyt6znk6pJb3fIs6JOXSUy61fROAnQqa7lNecdR757z6AoDPFdz85Lns0eV2TM4FK/Yk11UA1urUmI0bjinZcrYHkJfdOcG4Q5KdAZ+NysgylQVAXDor7JLqLnVCwwAA1WnxCoAKgAqACoAKgAqACoAKgEug/QeYMTQsggYVUwAAAABJRU5ErkJggg==",
    ["restore"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFXElEQVR4nO2bbailUxTHf88+z4ya8TbDjHxREkkxpaYoFCESX7xMlEGTlwzhgxQuM6SJkJrxHgqNmMIH+SDmk5caUUxdIS51M17iamY05jrnLG2tXcue5+3ce8bdzz3+tdv3PM/e8+z/2mvvvfZaazIRYZThGHE4RhyOEYdj/iHT+iBgE9AFJoCrChtLWptgZgh4+MENMsDQdznwAnA20NFnO4ELgA9T1gAB+qZIJJAqBKLLgOeB84EFytGXA4HT406OtGb+OGAL8D3wAXCK0YCshnxfZ/5pJW81Jwh0ap+eIpJCcSLil+PH8m+Mi8gJ2qZT0jfXvstFZIuI9E3x6Gn9rogsjvuTAPlQThSRP8ygp/XvswzRMvLLRGSz9isi/4mIHFn0XUc6OEx37KDuvWhtx8i1je/3MHCZWSaZqrzn9wVwCbCjaBk50kFW8ltqyD8IXKFcJCL/jZKfMO+TFUBTBPJLgAeA1aolonwC+e9UK8bNc9osANFjzS+TQ4D7gGtUIDH5SdWKT80JQdsFsEDJHwysA67VZ72I/A9q9X1ktIU2C0B0Xe8FFgP3AjcAC5Vcxwhhhwpmq5IPm2qrBbBQa2/JjQFrgQMM+a7WPwI3Am83Jd8WAexRLfDkb1HygXRPyf4M3Aq8aZYF80UAi4DrDPlAOgjhF+B24FXzvPEFKiddhLHdDKyM1nxX3/8K3AW8qL/DBWrgj6SIYAGep7VE5H/TDfFZQ770uGujAAK65krb1zHvBjYAT+qykJIlXSuUnPQRxhjU25u196vDAz0eq5BVLYuc9iDM/pd65J0bXZqK2k9oKRVCTnuQmz0h7At12Krm8mSZABzpoFJVo5ndW1P+BKaBM4F7jJmctAZ0dUOjRhCZsQ6b4KSql4404El9q2s7jCsbUtlW+WFJwy0e1P8i4FHgcPN8puirL+BiFWzhEssSEQDmnPee3WPVph/YsFFk6gEer7sUZQkJoM4NNhOUeoJSFcB/DseIww2pzSCYzcY2dOQN19DxwBHavmMuJ1lDIQWT9WvgqyZrMwUBZOqA3Kwxuk7FDNbNqpgI7ZheZJpafvsVWckmGGboEeC2Iautt8vP0EvKnMPVvD81itPPpgSV99Gco0gEruR5UIvPtP5LLxnTNaVfY5ai7crifcnsAaLCWQ8cA5wzxG8msfabbIKiNrT3yB5dMWsdoyU+YHGp8dslj7zinZggoy91WAWsMFGaViCveR8cCUWEgh0wrT779Xpshj7BIZm0JuQN2hR5VkOsvad++zElH1S/SnBJwc2iTyDvZ36pId81UdrXTNt5IQCntZ/hmzRGvyQi7+tdKhyfsUXBnVzaKABnDJq1mp1xaAH53zVi83pK530Z8gHJi4agN2gqakx+Sslv1N/zYg9whrw/5x9S8jZKa2N1G002R9nal7ZoQGZOgOv1crSoIEobyG8y1+VWIG9osq4BHlO/fb8gRL3OkA/HYxWS8AVQMVOW/NXA4yYK64z625kP2Vp15Jq0SeIy5HEl8EyUhxfUf0oNoCdmEJ/vtWEJrAKeU7LhOhvU3x91dwJPmTy8fkM3tzRNYJorAWTAhcBLBeSdurXuMJpRlZZi831DultH9400IPtmUK8QkV0i0jVZ16HeKSJrTPr6Py61ghJS232q+3aT/u7/nfdMivxcZ6hT9PBuEdlTQH63iKyO8vubpsG/LyKTIvKypq1nA/TfryUvUIqfIpd3pvF2n4H5SmQY1cH33Q6cFj1LxhDKCrzCPiPzHeBkc6b70+CNGcbu4v8IlcwRWOUW90K4XIMhbwGfpzbwYSH7Pzg64nCMONxcD2Cu8TdfEJrKB+fawAAAAABJRU5ErkJggg==",
    ["save"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAD0klEQVR42u2bv08UQRTHP7t7CBLgREgkMSaAwcKOIDWxwn/Dwt7ERgsipfEPsFIrY2JjbyGFRhNRo6XGqI0tUoj8uNvbsbg3Ydwct7N7s8stty+ZzN3x8mbmO2/erxk8pRSDTD4DThUAFQAVABUAA021FLyeAZjXhU9Z8CRRXIYy+sglAF4J4wDPAKQQDdC7MAXcB6aBj112+KL033uYV1zGrIy/BnwGAqBVlAbowR4D1495938CS8C2HMeoCCOoEVoAQqDRBf1IeMIedqiTDAUcAHPAC2BS+PwijWBD+FsyoW3jPOr+NDAi/GGMx/Zsd5Khf2sCywLCqhNNUEolNV/6DXVIr5RSk0qps9JPS3+vC09S6yTjtfw2r5TalN/2pN+Uv5lzTN1qGXFrCvpx2rXgSaLdmNZtS1uVnV8G9l1pgt+DK/LEQHrAkPH9KJ6k1k3GKQOE93IcTBAy2wS/x2ClU7PhSWpxGaEA4xyEMoXCLZmvDQjBSc0FIksQWrZrK2MydBQIBwLCS2DR9jj4OcfstQzNzwjCsHiNReCZgKKSkjI/h0WbLiw0+qS2L/1OBk24BnwQTxIB54BRmwCs5hiAA2NyC8B6ikhQ+/EVY3HKAoQh4DfwHLgi44W2GaMrAPRgl40Yfg64m1FeQwA4ZTm2J+EyaWsRrjVAGWe5F9IL/2a5oMyFkppDy+wBN+Usz8uk/B5k/QDuyOcIjr8kZnMEtoAbJ7UmmKZuqBzJilyWv4qyAS2qsngFwMDaALL44pSGthQA+Dm4riAP+1LLaed1KFu3SUgsorx9YM/1pUgeAOidXwYeAecdHIeIdp1wnfbdhFPtquVwZTUCPAEuOZQ9BTwE3gJfXILg52CoRoEZmaCrnQoF4AuuDWweNkAXMTW4t4BPKY2Y1qZx0aZx+d4sixcwd+gN8K6H+TVjJfLSxAGaxmT3s2jAmTwWXTQAkbHwtAC0qlC4AqACoAKg7EYwfgucxo16JwGA0AiO0qa+zbICYGZsddoXllni93q/xgG6+Ol38N2BIVcBT2Un06SynlFWnzDS6yHpA0OWnodXJABhl2Rni/ZV1YRMcsyRRjWBXzJmg/9vkeDwWi43AJQR2S0BG134xh2+6tTa1gIedABdjzEbe7HmHIDACGsngaskv+jAcUlsxfIVibXHSfNU9m+Hc5804aIpiB0ZzwUAWq3WRM3qwNcifHQGmpEM8jbwx8bzpH0tHtC+ht6Bvg3shkVbnT+XN9H0+/j9UKqyfFoN8PK8pHBYiVJ5xQH9/t8VqsoGKwAqACoAKgAqAOzpHxSL9ofcXzR/AAAAAElFTkSuQmCC",
    ["screwdriver"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADWklEQVR42u2bv2sUQRTHP/vjbFQw/sDOv0AiIgFtLASJlZV/gkmhtY36J9iLSWUp2KqIItoImkILBbEStEhjgoii7O0+i3sDz+V2b5PbZHcmN7AM2UzCfb7zZt6b9+YiEWEvt5g93mYC7HUB0gCZIjOxBVC7yUWBbYLRGOBYhQjeAhx8BCwA+4G3wK8KYYLaAxzHYeAV8AZ4AXxQMaSKNYQlEJkZfg2cBXL9OQU2gTPAFx1XhGQBkVnjKwqfAYnCZ8AccKXKCuIA4HOFvwoMgUFpXAEcCG0TjFUAB7+k8GkJPNGxj8077wWwbq0O3ln3sm6K492hiPj0RNrPicgDGbVM/m+59hsisqjj46r/mXq42x8FHql7q5r5TWARWNPfD0M4CyTa31L4vw3gB3XwPnqBApjXvsnMZ6GcBp0ZLwAnzWcX9QQAv5uavW9ewMI/1cBGTGDjlsY1Y/ZZKMfhcfCFsYBNYB24A9xvava+CDAO3sb4q8BN4IdCx03N3gcBmsAvlzxEHkpKrCl8Yj5/HkpKbCvwE9NdvlnArsP3SYBO4PsiQGfwfRCgU/iuBegcvksBegHflQC9gd+NOKBcpkr6BL+TdQGbsS233sDvlAC2DHUQOK2AH4ETfYKH9pOikT4DEbktIl9NsnJDRH6axKVLZq7o3yYm6blrT5sWYEtUL4HzpVy82wtsMqO7mW/ZC9gS1T2FzwxobMAd5N2u4dvyAuUS1VJFiSoqWcBq6R0+XpGpgk8nZHYT4LKp5+OjANuBx8z4AI8vSU0D7zbLta7Nf7txwDTwuZr/Z+AUo+qOV3vANPCFyeFfB/4Y7+DFEpgW3uXxLwHPa0LlXrrBtuBd6SrpA3xTC4jM+m0DftAX+CYCRMZS2oDfcumqyyXg3FUKPNPwdlr4IfhzWdrF9jdMbB8UfF0c4E51h9RnH2m4ZLyCrwNy7+eBY6HCN4HaR/OrK97B1wngkhifGN22rgtXvYWvE0A0WPkGPNRxWUVsD/DdR/hJhyEXpx8H3mtfGOuITGx/UcPbQd/8/DR7gANdVzf4RMen+iSMMr0utk98g296HLZp7nPABRXgnYqSTfpaiu8CUEpqMuYGZ46nbasJkaSUyCy6Ps/3tTQ2++LkTICZADMBvGj/AKkb+cEh474zAAAAAElFTkSuQmCC",
    ["search"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEiElEQVR42u2bTYscVRSGn+pqowiZjJOg62xUooImxvgBQQyCuhMJii6UwWSj+Qsi+gN0GcYPDIgg6NIsjBtdCE5MQAkqqIuYKIof+MGY6e6qft2cC8dLT3dPV1V39UxduFR3VXf1uc8999x73ludSGI7lxbbvDQAGgANgAZAA6AB0ABoAGzb0q74/olBTqLzstqfNYCkolwgHbOBAVDfPj/3AFqudwF2A7cA+4Fd1uAesAp8A1yKoOXzPAR8Ax4EngfuMwiDyhrwJfA68DbQnQkESWXUth33S/pQ/y89SVck/Wv1iqRu9JkLkh63e7QkJSXZNbKW2fhlSX9bg3JJHTsOKx0DFMor04ZQNAa0gQw4BqzYuZ65cphivwY+Ay7a+0XgXosLqZ3LLD6kwGvAcbt3XnlwLEAvtePT1nuZ1VDekXSP85C47pP0kvOAzA2Nk9Fv1G4IBBe9XdKauXpo/O+SnhgAq+2qd+9Dks47CAHI8jQgFAGApI/N2K5B+EPSQRcb0iFjueW84zpJZ13QzCX9KWm3fT+pE4DQIw8McP2jdm3HBEF0r6R/rPFhKLxYtRcUAXDajFy347t2/qoCM8lzzqP6kn6WtMuuJXUAEIzYY+4ePCCXdMCuT9JbiQ2JayT95IaCJB2p0gtaE2aPN9l0ltnU9T1wwa5NspKTTYPrwBk3NQIccnnDzNPhYMRd9joY+QnQKZheh3ufid4fdJBqowcsRUZdLKGXwr1+iGxbqiOAfIPeK0tDGPZbtQDQi4xdLNGmxajHe3UCEIz63KXAAIftXnkJPX9/1PPnqpTvJgXwleXzbVNzbgX2FjS0b0AfirSKc3WKAX37zo+W5YXp6mpg2YxsTSim9IEjNsXmBmAN+NT9di2ywbAgeSZau3ck3RGt7MbNK1qSrpX0na0AO3bvU3VcCodV2w5J37qlqyR9IWnJQUjGhImktxzQvr2+OUq+apMNBsMfc0aHhGhV0o0DUuHUVe8hC5LeiBKrvqQXppEOF1kHpMD7wKsuGOa2clsFTgALdi6zY+7et4GHgbMWP3KnJOU2KywUiCuVy+JBwspMDjvmJKwQwS8DH9lS2Utih0053ucCadhASVywfQ846oKk6qYKJ258nnRyWDcSOzcq+QCFOIviyoobCkkdVWGfAj8r6ZcBkvi6NahrET6WxnsmfrwcNb5XNYQyaQZPuN4ac2kMD/hL0puSbrPv7jRhxTe+Ughlb435nZ2dljbfDRwYsDV23gLg5Uhix8WUzJ1vO8m8vJhQwdSSbHIhlDrvabnhtDINT6hSc0+iNUDLNbAdNXyjmFI5BKa1B1cgsFYKoa4ApgahzgCmAqHuACqHMA8AKoUwLwAqgzBPADYLYayHLOYNwGYhjNxZruoxOab0/GE+ZNl8GnjUyeraSk+KyqnIxy1H8I3vAY8AT40SVOb5UdmNIPRcQnbDqJ2reR0C8XAIKtIH1vNhj/FO4LdhQ2ArAPAQ2sCTwB7gFPCrnddW9oBRYDTLp8Vn0eDUKdea1dPiNH+YaAA0ABoADYA5KP8Bk+iVg1dtuKIAAAAASUVORK5CYII=",
    ["settings"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE80lEQVR42u2bz2seRRjHP7PvmkChSFKwCDkpeCkec8hFikFLPGjw4KG3liR/gYeCl/bPqHjRo4cSPahVLKIHD71VcvHgSVAKptpAocnuPh7yPDiM+2P2x5u02R1Y3n13Z+b5MTPP95nnmXUiwphLwsjLpIBJAZMCJgWMuqSnRNdVPJexKEDGPANS4LwqwXkKccABkJ1VBcyAHFgDvqhQwHvAT17dMzkDXgCWat49tygwi+xP9Mor7mN4nj1rMyDxpmwCFBEo4Lwl4GqQIaRTtKBzIjMgVUZ2gMt6n9YInjTw4xroXFZaxRADmA7QPgO2gNvAP8BbwH3vnQmeAk+BJzX9PdFlYMJKQGcV2AVe1PefBHQ6ALJI1yvV3205Lof6uy8iq/puQURmXpvEq5/Lf8Xut7WO1Z9pH2if+wGt7YCX1ldX4Y3JLWUkE5HCE8RXAiKyIiIfisgDfV/I/4s9e6B1V7z2vvC51s30/1bA09wVYCO6owwcBQL5SrgmIp+KyGNpXx5r22uB8L7CjvR+J+At+nIdQmKJrs03gc+BZV2PSQB1oTHLtE6T4S0qDFzYp9HcBz4A7un7VsjgOsYEDYJWgbvq2JQpwQzZLBLmQoFzDznKhH8EXFGj2wkWXY+gqG+ZTQnSQdAuGykXCN8ZCfr4AZkSvq+M/NnCm+sjvCit3sIP4QhlwIIycqPFNMy1ra33LHLzY1P/htJc6Lt7HMITzHRKbrYYwZmOnBnFVJ/FzqBNpdl76+x6JkZsxF8B9oDFmoiPbyS/A74CftH/rwPvqBdJiUENAylPgUvAb733BC3xP7wWRcSJyC3PISorht9/ichGDY0NrRNivl+Mxi2lvVjB29z8gDI0+B14qWL0bVo/AjZ07RositfGYG8V+FpRxVX0B/AQWOm7DNIW9daC+ha1eQO42DBtE+CqZ7gOK+iYQb2q0FqUKMCcnYvAR8CPJRGkDPg5RjlNM8BGZhn4QxlsU3Jl7h6wHglZVud79TbzDgGQQ+Bl9RJdnWFNWuDvgWo+9+CraDBARvhOSwfJaZumCHLIh/F2EOuPpC0tftLS2zMF77WAOKu3FzFISYWXmEyZoTkooKi56tqgmB0b97N6l4I+huKpkwIcx8mMxIv+JhHbWxP4/ZZ7BNE2NCgt5MN4Ox+7TGP9gCYYvFkDg/b8CvBtBAweAm97MFjX5815w+CZd4SSlomP8FpUpm/XRGNMgAvAN6qE3NsB+vcbWudCw57CKc1ceSjjbdoMnYQC/BjhHd2m1nluEnk+wDV4lrtqJF3f7NBQmSFRpmIhriogEguVu14C5VTjAX5c8Es1hLFC9AmJPQTeHSIkNvqg6OjD4kkPo7eukLVUkxix2J/z1nyMy515CdVZyZbWhF1SHta9uMPcFWDMvKpxgqxkdGyKXgc+0+1pGknPgqQH2va69hVafFPqsvLSbflNydEpPS5DKMFmwt+e8D5TFr1FRNZqFLCmdSzaHNJZVRr+yKd9ZEgHSIqkHJ/USIBfK2BJPFtxrqa/c97aloo03Cbw2iCnQwY6JGVp7489I5bVQFtTgEMa6PygVzJEZmioU2KFl9oqWnh0EvyPzQ26oQ5SDnlQMm8Boy7YMM0ioj9EhMiei5OiR4rrZUdlj06aGXcKX409U4el3dg/m5s+mGDkH0xMmaFJAZMCJgVMChhz+RdPWGfyC8vM1gAAAABJRU5ErkJggg==",
    ["shield"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFP0lEQVR42u2bz4scRRTHP90zs6yadbMqCrIQJP5ARWVdoySneBBBQaOIUcwtiIdc8wd4EDz4F6gEvEYCRhElGFARcdcfEQ8Rkw0GISQI4pKJ+bEzO/085BV5FvOje6a6a8xsQTPT1T1V733r++q9elWTiAiTXFImvGwAMOkA1CODn+h3AbJJACAxrOv0eJYpINeNCSRATS9RxTvAFuAA8Amw3TwTlatehXxJSW4wMRRfN/UzwJPAXv2c0foMWAI+AD4Hzpjf1Mw7Mu4A1LoofTOwE9gFPAXMG7tvm1F25tgEvgIOA1+UDUYIAFK9OkaoGvAE8ALwilEaoAVM9WjLf3ZBgTikoDS9+UtGBWNYAJxdd7zOd6jSzwL351DsILAKvAjsHgDUGWXEYeAIsOaBkQ3jSYoA4Ozad1kPAM+o4jtM/boBahC1+5lKNzB+Az4FPgKWjUfpJWPvIiLDXPMisl9EvhWRdblWWt59W995XX9j26iZq+49mxGR50TkYxFpyn/Lmnd/XETeEZGHh9ElDwNcsHIr8DZwD7CgI4Yxg7q5X9bR+Qz4tct80Y2uvWKEeWXELmVIv35/BM4CbwHHTF8jMaCmnweGHIlE20gKjIz7TVqAebacEJHpPH3mYUBq/PSifp/KYYu1YSemHl4myzH3uHlnTQOtv/ReQjKgIyKXRGS3iEx579a7jFrIK9E+/JHdLiIrIpIZNuZiQJpz9gc4bUbkkrqwFtDwAqAyFzWifdhwuQZ8B6wYWc8CV8x9kLVAYiabm4CHtK7TJR6oomTabwZsAu4qazHkFFsyHU8Dt+mzhLjFeYI7Td1SXv2KMKDjATI7RnmNGR2IzJMxKANWNIR1fnfRM42YGa37FAS3CPs5LxBFAGgqwqkJT8eltLzBWA2dEHH0squxR82cEKskHhvRJfbF0AxIlP4rpn6c5gAXHjeAf4CTIQHoNhEC3AHcENkTOAW3eDImoU3AvbfsLVKmI/j/bgDcbeqOA+fNsjgoA2wau2PW+kSeBzJPJwnNANfgKbPo2KwLklgbLE7xWeBBU3+qiHsuKvhpT4BkDBggHhP/KBOAy17GdyFiMOT6vFfXAm0TrwTfGHE2dkI7aOj9XEQWuH43GXkAfioSDqdD5P0t3W6M7AUSlcEqPFUGA5yvb+ok4zp73qSkk0j2/yrXUuOFgqCiDEjV/s+psi1NkL7hrRGqKG5PYgF4Sb+nmgQZnAYbMi2eaoppUVPVbU1MNkVkqz4rMx3mJ0wbInLMS9Du9dJ4A6+inbuG92mHV/TzaNGOR7jcHsKbngwfDiPDKAIc9QTYVwEIru0FTYW3NEn7p4jcrgxMywbAmcJWYwrtCkyhH/VfHhb8UUeiSlPoRf2D3vNKALBKVmEKwakfAoCqTKEU6ocAII8p1MeV+qEAyGMK9XGkfkgAepnCBRF5bASKOuXmROQX3fcLRv2QAPQzhd9VAQqOVGLaPKRtXfYCnhDmRRlu6htP4O8LgmCVf88D9Hwo6pcBgDOFR0TkpDdb5wWhm/KujaaI7AntYkMHK065W1TpIkzoN/J/i8jjZQRZZcbrcwVAGKT8tpB2XzYARUGIpnyZANgRHgRCI5byZQOQB4RZff5+DOWrAGAQCF+KyLuxlM97TC7UQYZM0+hHgG3e8de2prZXgaeBHzTJuf5//b9AERBcKrty5asGwAfha66eNIOrx+52Vq18jE3NTFPaq8BrupV9TlPrlSsfgwE+E2p6xuBiroPN1xEAeAqnsc4axQTAP3DBpP1xksgbqxt/nd0AAPgXN3ZlXuJjaLgAAAAASUVORK5CYII=",
    ["sliders"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAC3ElEQVR42u2azWoUQRDHfz3rB4KLKJKIgiy+gUcvHvTk1asQDCj4AIIiUfCiB19AFFT07MGX8KKC50TwYiCiGIygJmamPFgDzbi7GXf6a90uaOZjm56Zf1dX149aIyLMshXMuGUBsgBZgCxAFiALkAXIAmQBPJnRNnMC9HRs0Wb0XnJmPMBQAVR6fkCv1y2PkP/ZA+qPPwu8AFaAd8BLYNHyBjNNHmAsoYa9uFi/bQOXgQcjxnoIXLHGE09iiHWsxvcUcdnOyB/b1mbbph6XHD+zUxvnAfXMHALuAYeBN0NmbKC/XQduA+fVEwrgKfBZvaKv/T8Cp4CbwNyIMbvaQN/7FvC2EZdae0BPj0+kna2JyLo184+tsS7qvVJEtkTkvYSxZRHZJyJG21/f2SYIHtVjtUO/eWC/db1mnX9obJEDz7Gtdus5YPe4nWfXDoMY4BpwBDg2IhBWwA9dApeA00CpwW4F+ATcsXKCDeACcBc47ikQVsB34IY+b+QSaJsHFLqnN19WrOj/Tbe6R8AWsKcxxiawF3gGLKj4fQ8C1OP91InpvA0WLdwfdbUSuK9BD+CX5WkGeAWcA75qXwmQ51QuMkHzjzOwpEugXjYbwHPgKvDFyghNoFgQNBWuP64PnNSgtwysOkiHTdsPi8kCdaQvh9yrJnz5XiOrq7PTMlUBmim0tIwjweGq8Lz+Sm1VqnDlAoZ8Ba4ucBUNhqYOrlzAEB5AZlK4mgdeAyeAg6FhyLW5gKugMOTausBVUBjCA8h0hSsJBUM+dgBXcBUchlybC7iKAkM+vGJSuJKYqbArkPEJV0EEcAEyruEqmAAuQcYVXAWDIdcg4wKuvMNQKlWiJGBoKqpErmEolSrRIEZlKMUqUTQYil0ligZDqVSJqhgwlEqVKAkYSqVKFB2GYleJosOQV5BJuTIUBGSmRQBvIDNNApD/K5wFyAJkAbIAWYAsQBYgC5AFSMt+A7gAg3VjhBqmAAAAAElFTkSuQmCC",
    ["sparkles"] = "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",
    ["star"] = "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",
    ["sword"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAD8UlEQVR42u2bz4scRRTHP90z2RxNJJKTIHowJhKICJqDHrwoXj0oSjCIWc0PxLMeRLxGgnhy9+QfIAghR1FQAolkIZCLigFv/vYmutvdXw/7Ch9Fz3T3arare7ug6Jnq6pn5fOvVe6+rejJJ7OWSs8fLJMAkwCTAJMBYy8zq0jIfGXRmg1oB5V6ygMwGUwYu4A3gQhNnPoIpHMALYAV4BfgK+AB4zgk0qimQG1Rp5n4YOAW8DDxsfSrg3bH5gNxGu7L3R4DngbMmAsCmOb8vgS/smnIsAgTw48CbwIvAfmsrDDZ4/zUnWrXQeQzkZihAnAfOAMfc4JVuSlR2/AY4AfxtfTQGJxhC3H12LAxs5pyc7PX7wF92TmMIg5WN+Ifm3cOIe+8ua/8N+NQ5yVHkAfuALeB14C0TZFYjUmYi/eoc5nKzGoAPmJu5nzHHpii2V+79n8ADwM9Nc38oFhDDlzXwYToI+AT4qe3op24BdfC5gy9tGmwA9wMHgAeB71xEYKiJUBN8YX1uAE8ALwD3At82xf0hWEBb+K+Bp4E/olCprl82dPjcwZc7+cKhw1eMYEWoF/hUBOgNPgUBeoXvW4De4fsUIAn4vgRIBr4PAZKC320BkoPfTQGShN8tAZKF7ypA3mavbUjwXe4F8mjlRR2WsZKFb2sBYXHhIeCkW3nNGj43efjtRTNpWc3t+J6kTW2Xy5IyO5ctuCaX9I71LyVV+rds2fG6pIPR9+x6bQN/1AGEH79m52aRCDO77m3XP1n4JgFmdjxpP3rTYDYXiJA5AX6UVNjoh1KkBt8kAM7MLzsRFlnCir1+rQZ+K0X4NgKEub5isB4mFgFJq9G8L12/26nBtxEAZ94sEeGSpNM18KHckvRoNLUGIwBufteJ4EErq+HcNUlPSdqf2siH2mVZPHMPG6xZjK+i+J27tnjZup84/z+mwnKbkqvApWh7KncblJ8Bzxj8vMtOTcoChOwv3A/crEmJQ5b4PfC7wZddNytSygRZMHfrvH0R+YT1BclSUnXe4V5gBjwCPAlcdOYuZ0mVe3rjVTu3atdWSVpCy5E/Julq5O19JPhc0kcNeUKeoiW0EWBF0g2Xzsamfl3SXdZ/vUGELDUR2twLPB7BBPjS4vzd1m9fQ7J0xcRMSoT8Pzy0lAPnnLcvXIhcd21zWxt4Fngp8hlJh8GwiLFhNQAFqA3glkEXNXnCuoMP29aHm57dHYoTvGptWU2I9G1X3DU/SLontSnQJhXOXILzmLVdc21akjTN2X6c9RDwMfDLTp7iuJOl7b1AXR6/k9w+Sy0X2MnNEB2SGp86J5kSZ9M/R5n+NTYJMAkwCbB3yz8NYa/bwUrHwQAAAABJRU5ErkJggg==",
    ["terminal"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACXklEQVR42u2bQY7TQBBFnzvOjs1cghugCSeAM7BnEBISN2GFwkzYcAskLgAzs5otd0BsWJHYxYJvqWUFZLftJO1USaV2Encl9Vzu7qp2CjPjnCVw5uIAHIADcAAOwAE4AAfgAByAA3AAfWQhzV7KhD4FUEXHdm4RYMAlsNJxIZ09gCBdA9+Ar8C1IIRcIRQdK0ILhf1KjldyvAQ+Alc6p87tlkgdBE0Ob4GXwEZQsouErgAa526BG135HbBUmy8EM+uqhZkFHW/sr2xb7UafL3Q+p659OxRybjYQUjrNCkJqx9lAGNJ5FhCGGsgewhhGsoYwlqFsIYxprA+EcCoQxja4D0Kl9rfa69ai6qjaNRnqWy8IWha/A95Gy+6dltFPlVEuotrCbEpiFtl9OPXscAoAS2WJV8CnKCK2uvpflFSFY1/9KQCUUYp8o/pAEWWO98CLKFJmFQHlntS4qR+Wcv4Z8OOUaolhQufDHud/6v16TmNAts6PASBr54cCyN75IQCWc3A+dWfoX9XgFOeb7bV6pAtZTbUvEH9RDbzSpsgQ56eYCnvbLBMor4HXI4R9s8UG8H2g44/V3h5yZyi0VnhdnW9AvhdI1C8lIpo+F3r9AXjT67bqmDY2Ke5KKe1OamZ2Z2YXUZ7f105tw6WOfs+q9V3/1b47Q3ei3Dwf8Bl4PnC0r2V/l6jVoEE0sZBwGZGmZ3EjSNc2vqwj+5MVROJ7tRiY2T0BHo00A/zSWDTpNNiev6tDTllT2CyO/I+RsZ8zqg4VAfhjcg7AATgAB+AAHIADcAAOwAE4gJzlD2QaH8iNPP4/AAAAAElFTkSuQmCC",
    ["trash"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEoElEQVR42u2bTY8URRjHf9XTIywRlhcNIB7cBBc4oKBRvoB37iYe+AiEw5Jw8GhiQjgSDwIhfAK+AAcghhB5uRBXPXrdIMLyMjvdxWGeik8q3dPVO9XTvdmupDPTPU9XPfWv571qjLWW7dwStnnrAegB6AHoAdjWLW24f6NANjXfteozb4zB7R4HpA2uPMAB4GfgI+D3mlLwGbAf+BF4LJKUbxUJGAAZcA04N2NffwFfAO881ei0EXRMfg6MgZEAEtpyeS8DDgK7Yk98XkZwJGNkMoHnogZ2iupYYAHYIffjpia/GQBMTTE0SiXuAmcrAHCqsyJXXe9Rl79aAGgjlASqlmZ+LBIQMsabgudJBXgo/gahKpfWQDaXjheAVwE67CbtWhao+/57FngZ6AFSUZ31ALCCvYBblW+AG8AisBoomqeAffL9OfAkAGgrLnBJgfGbB0pZOwTsBS4B10NcZxUAbpI7gadi1bdCy4GTwLMqENJAlzYEPpb7jSmuNC/4zWwipNUhtC3pV/NnvQVLRVIrjWgaMPkB8B9wHvgF+KAiAGKG32O9dxV4IEBlMSJBp5vHgCPKKJ4GLot+psAFCVsHNQOfOjzsBm7JJ8BNsU1uzFfAw9hu0Aqaq3K59trzu/cF+abzF62GfwB3SsCKGgfkSqcd2h96NLvltyYlYK+n1ztlvFR5iqypSDD3/LopCH2zAiaqjFoInQNg5K1uonjJ5pULOAZeCOo6/S2jzwL7zSokYFG8kpVna21kgw6AP8VDOCC/8lyPkesA8CtwWwynP3YInetzWVTNifujWdLkNEI6baaEu048rwA/yLPjKr83ysBW0ZXFGoO26wGmQDL8+30ywbL8PpSuaAzTJgDWi9GHJf0/UN6hKL8PpfPHsIE5QiM2IBEj+Ew9/7ZETIeBKzaNzt2fUbR6/LyLEkBNAxVC1wkJ6EqzbdsAvORoYw6THnnS0BoAbuC/1bNPpWI088pMUY+j6tk/Uj4zXQSAOQNg21KBoacCTe+1bcQs6yeRdoGoWfycpWWxosBYAKx5pbPFGBFaiQroUpceuxUbYL1kZCxJynIDADgd36P6R6pPrQFQpoc5zfr9vGs2IGpyMkOBpjUA/D7GFRljaGZZNmHbFQnQRZGXU4oifvRmA6M8WwDMstiBKMWQWAC8EN9cVBazivFcRYimpK8yOve5KEBbzwu0ej4gJA447BU7N0rEvYouajUoFgCmIBr0s7UV4BMmZ35WRGX0nl0VnS1QkSj8pxEm/0Zi8hNerK5d1mPgSyY1/PWC1ayiS9WRG7fyb2XcVm2ABoACAPzi6HrFmFV0RxXd6xgAxDojNCyx5HqFTYDvrqIbTVG9Th2SSiOf60sLXKuJkXnGAmDsWeZxZEDHBaKedQEAt8r3gO/k+9fAT/x/sDFmMvS92qR9Cvw7q6SlkfKAJWHC7RhfbLgekDM5D7Qg3qDVihDiu5MYRikw8EqYlN9aN4I6gDnE5PRI0xlhLi7wEpON2ZlUIOZh6URiddsgAK7vtwWHKVsFIGm4ENLYmDElwDD/XaFOnRa3/Z+megB6AHoAegC2WHsPEB1m70lsH7cAAAAASUVORK5CYII=",
    ["user"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEoklEQVR42u2aTYhcRRDHf/3eZldIsmpWDeiyHpQE4gd62OhBIWKCYS9ePCjqIUIu3oK3gB838RC8eJPgSVhFD14kkSCCBz+iosSAiV4Ma8zGbJSFaGZ3Zv8eUg1FMyuZmdczO85raF6/nup+Xf+q7uqqmiCJUS4FI15qAGoAagBqAGoAagBqAEa3jA3gmwEoAVmNfQFoub7+LKbPV+HSmOyVZug0INizBWwH5oBHgTut/1fgc+BjYNHR55eOpNw1uPbLkha1flk0mnZjs9TcWyBKchvwLvCEva8A4wmt7zsOPAtczq0JuQGIh91xYC/QACbst9+As9beAdxh7UhzwgALWc+EjOpV2vOwqfdVey5JOiBp0tFOWt9SQns4mavymnPfB0m3GlNNq5ckzTq6wmp8nzWaSL9kc4Rc50GRWfXnbP83re8l4KSpeADWrAbrO2k0pY3ZZnPI+obmJhgPlr3WngAWgA+MkZXkYJP1lUazYGNkc2Q7CHMDMOMswRngSnIDTMfIaM44KzIzjACMvDMUpX7OSW4nsNnd+9uNCUaz00n9XDLnUAFwwtoNYBp4ymz6eMJQsL6W0UzbmGBzZAOgNoMZD8EC+AM44szaFHAMOABMOjM4aX3HjCaazSM2R5HrEBz5q/DIO0O5zWBc+BKwH3gFuNiGeazvotHstzHZYwL9igj5AMeGCoiMfEgsDCA9PtJB0TovUANAnRjhP+72+r8CEEzbgjG5tg6zhdPKeE0e6kOwdAmRtNyUALTchq5woTMNkwaUtujI0FbgMWA3MAvcDNydjLkA/A6cAr43X2ChzZzayBoQnMQA9gHP2HO6w7mWgc+AD4F58xWiVqxtxHiA9+v3SfokSXs1JK3p+kpKe0rSC5I2VZ0nqEoD4vV1CngLeNr6V+23eLD9DZwG/gK+Nr8/lvtt/D32JHGPAb4CXgS+s+3b3AgaMOaiOWdNYiuSWk6aH1nmZ+Y65puS9KSkdyRdcFoQs0XLpg3+2wPLDJWO+cu2wH8cCEcl3dsmXFbY4n0tk22EpO2SXnUZ5YYD5GAV26GKPb/bMR+l9K2khxKgxtowuF48sUwYu13Sezb3qsULKwGhF+aDpNucdCLzRyVtdSpa9Bhc9Wp+yL7RNCAk6fFeQOhV9d9PmH+7DU1VFibOd9Bth5akXyTd6ISSHYC4kD3JvvzC7e8iU7g9msE3E+Bf6xb0bsxgDFF/CuwxU9QC7gN+zhzRCc6knrZo8hrwJ7ALuNSpU1V0ecV92JhfNXs83wfmI2MxcvS6tZvALZZX6DiNXnTpws6596vAG87Ty11a9q15yytMuP8idHxN7hSAOPmsc6Z+sko/3Fcn5QbXMklRELuALe4PF5UDEJ2cLfaxWL50qbB+B1S+sXbT3OsdnSZSu1n0BNdyeTGwMT6AaFKMKD9ia2gCm5wPEXLFA2Kqu+lc35kBhtXuMiHeYO7zD4k7XrkzFO3785LOS/pR0oPO/tOnGi89D9gazkt6ro1bntUd3mwWoMVgS2kacKUbS9QtAN7cFH06/bOsoxcNCIMKZVe5jrEKUt+DLqozQzUANQA1AN2WfwHk6n2LI/F4CwAAAABJRU5ErkJggg==",
    ["users"] = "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",
    ["wand"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAElUlEQVR42u2bS4gcVRSGv3r0GB846WiYJDiCuMhMSIioAV8ZoyAuFHEjgmanWQqusslGSJZu3LgwLtyKkIVufICPRGWMIASV6EaJohgVJJgYmemu38X8BZeip3uq25mq6umCS9+uW/dW/eec+59zz62KJLGZj5hNfoyDAKLNLgA1XQDJCFqMgammCiD171HgpUAYaxUawDHg1ChY4hrM393AE66rhNlHwGPAQ8AWIBvGkuKKTD4NgNwJzAYCaQ2whMhgbwRuB64F9gxLiFUIoAt0XB4E5oBpYMFty/4d9MwHgZsM+uCweNINBj8FPA/MAPcbdMttHwCngc+Ai8DrwFIft/dIUD8EvDKMR6jCArYC+4FbCgpIfG6/r+lnQTFwX3DuAHC928pNA0lVlkOSliQtuz7o+thlt6R/JWWSupI6ku52W1LmGeKK3F9iLX4MfAdcAj6x9tKCZUQBcSYmwAPANdZ45vP3uF68R+2mQCcw4wj4Cvg5eJ5OACL2vM6JcxmYB54OXGHuPp9yWxzcIysINaqaBHv58++BCwUC6wT1bcADwMPAvcBdgZsM3eUC8LXHex84A3xp4XZW9ak1WA7nZq3AU7wA7LCnmAPahT5ZD+tVDw1ftUA+BP4GTgK/hEFXHdYC3cLDJ2b4fQ6Q2iOMvcWxwh22nnYxYIoakBCZtxUsWDB7getWufYf4BvgW0+BRZOs6jwF+i12ekWEs8CrXgdkAXmeAQ4HhNprvKwojLrmA7ouiSPFnMVbBvhmMI/z6fOW21qB28w9TTeYarXyAoNcdDeI7uRzsdl9yWBlzS66LRuwlmhERij3DPMmLwVML+BH4AcLJjazn3efrOkpsdQaPAGcAz4H3gkyP4m1/27Q5zxwJQicGiuA1EHLEWd7Ukd/jwPPGlxOaKeDfovD4olrCv61YB7nGp0JmBzgLHDZ7R8NnSCteDWYl9S/R7RydLzS6/j/BUnbJUVBiSWdk3RV0rT7R2XvndZU87kHSM34TwJ/BN4g7/OF65cCD9AoC1hN88v+f1ZSO8gFUND0jKS5YbUvqdJIcC2afxT4y8TXZYy2xsqAj/uAjwoYorIpsSosoCz4jDHaHF0v8LnWdwI3l9ojaADhlRn7ZUmnXE/q5AbX2+zzFeE+Jz9aaybNBms+8tgt/98q6bLHv9XnpnxNVFVafD01ryBTfAPwojdHEuA5n1vyNZVkhNaT8ATs8th7nTXeEQCNgN+AT50iOwn82msHOm6wq5NT5retkjhtu21b30VSw9h+tbJL0nGPn0k64XMD+zYZfE6CaQ8SnA2epy8JNl3z4b0jSe9JumjPEG9kHFCH8FbeGrtiz5Bs1FqgDuBzdt9p8H+u9Z2jUQVQq4XNRi+G6gi+9HI4HTPNb8g7Qo03+1EEkIwT+LICyIEeHxfwZbxADmiPFxcK3thMmgq+jAXkzDodbDcvNx182Tgg33h8m5W9OoCfWHll7ff1TF3XRQC5FbSAZ4DtwBvesWmc5v/PUDga9asNavDRQlnASeENr8Ye0eSzOSafzU0EMBHARAATAUwEMBHAJj3+A543orU1IzNaAAAAAElFTkSuQmCC",
    ["warning"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFdklEQVR42u2bT2gdVRTGf3Pfe6mKjUSkxG1CDYK4SEFBaA0Ugzs3rQhq210XuqhEEVuiiAQsWCqlFrKrLrqw3RRB6M7q1rgSLNUWd1Ww1rSiad6bOW6+i5fb12Te/MmflzdwmXnz957vnO/MPd+dl5gZW3lxbPFlAMAAgAEA67okalsSAAeY2rr1o7mOAGTAQ9r+R5FgWyECnIydBq6ovbBekZCs8UDI870F/Ao8rt9/AE8AiwEt+jICPO9fAnYAHaANPAZ8JFq4fo2ARMY1gB+BnTLYcz8DngKual/WbxHggBR4W8anASVMCfmUtpN+iwAf+mPAD8DDkQN8BDSAl4Hz2k77JQI8AB8Aw+K+A77SviQwdg4YipJmfYuZ1d0aWu82s46ZtbW+a2ZPm1nTzK6ZWap9ZmZHo2tra3Ubn5iZM7MhM1uQcd7Is8F5B7RvWUAsmtl4cP2mBcB78FBk4J9mNirjmjrvW52zpPUXura5WQHw3hsxsxsyfFnGvaFzhsyspe1JGR/SZHfdVFgL758OQj8zsyuB14m8fDaiyYKOOQG6aQDwHd4VeLMto6aD855V89eMih7doqWxmQDwnf0m8uj54PgZ+385E0TBm13yxUhdUVCn8ftkiI+Av5TZMbPndKyjZmb2jAxsmdn3oosH7nRdUeBqqvYeAY5HI7xPgWs6ngLL0Shwu7bbwExQO6TAYWBXHcVS1QD44etbGva2VfpeB07qOMBPwN/BbxeMBFvAZeCC6oNU6xN11AmuhmJnDDiibS9+vKtaPwmASu4TPUTXNDR0fh7Yp/s2NiIAvqw9Lgp4z3lv5i1uPGWuizYN7QvvXVmd4CoOfe+lTuC5mQJ6n/fySQHREp3GRK/KosBVmPhCnnovzgMLek4vAocHa1FUCBPiEQGRVtF/VyH3fabuCIxbwGwB4+MouCAa+YQYvmGS9QbA1/mjgabn988KhDJytzdyJqLVPqnKpangKgj/DPgYGFHnWlJ95kt4P0yITjSajxLiKUVFqUhwFYT+JPBKwEnP005Fkx1ZEFG/yegOMCHalRocuZLe9yO8bQH3zwHfBZwtLVrpWbeA94I+Z6LdaJlJFVdiSi0FXgV2ByO+28CHOWTttEtkWI4oOCd6tQT4iOiXFaWBK8H7YeD9gJNO2fnaCtz3z3tSynAaDX5Wi4LlaJSZin6TRV+LriBomd7P4/LEEPAz8EmQqFYDcSiaMLmd47XYFL3OBblgWzBiTOpWhX1NvlOlaih07M9Zsjq1WA9wOQRQ//xxCaehcHKgiIZYtNb/MhI6LhWs10NFqNc+HA36kJrZL2Y23KtwUuTB05HQ0TaziQISdvM+23nE1oYE1auRI+Z6dUQRff9KBWpNknPfas7YHznjbq/O6PWBxyK97kYBvc6ft9fMLqrtLQHCpTJ07CXxjZrZzSjxHOzR+/68Kbt3merxXr5fE10S8nTee/XS6Vizv6xONAp47WvRaEkt0z4K3m+uy9zDUJ7IdDmFjj3A68Gsbqax+Zp8xJBjhHiiS53wTq46IQfCTt7uNrHZKPgKq4IC8T0PRvnppmi7YkIsc2NXcOa2qiRYiaNWe9c+2mViczaY2HQFW2MFI4q0ltZTwYRLW/3esxIIvSQXP1nJBm+f3SdZd43Wbt8I+ST3InAxKDKcvu27HkhhG2nxhdCwqkMLCqhDwOfdpPkYAH+T7fpcbUeUSRM2x2LBWwLgd5Xgd2LtoblK/Z1UOQuzDtHQCOy0PB9Le2HjDvCahMjhTfy/gkw6w2HZdI9Qs9p3gg8CD6z1x4sV0iABloB/i3wo6TbASK/KOdCsyJeiSZ8AYEX/MGGD/wwNABgAMABgAMAAgAEAfbv8B+k//SIsA51EAAAAAElFTkSuQmCC",
    ["wifi"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE9klEQVR42u2bQWhcRRjHf+/tNqmlaoogtfZiqYK1ikRMMNFiKauI4E20IEIVKQhiQE9eFDyJWFAEwYLoyVS89GARETxoTVUMaEWtemmRag9ibNrabrL79+A3+DG8TfLSt5u1mYFhJ/Pmzcz3m2+++WbmJZPEag45qzwkAAlAApAAJAAJQAKQACQACUACkAAkAAlAApAArLpQX6F2sw75uhQBZKZpQei2xU4amVmUlesqlKyLh6I1+211eHaFEy4DzgN/L1BPV2DUuzTabSd4DbgNuAO4DrgZuAbYGL07C/wCnLDfI8CXlu9hVAqiSg2oRaM9BuwBxoEbl1nnrwbhHeBDoFk1iCoAhDnbBgaAR4DHDUAI8xZzK7NQmDeQWVT2R+AA8AZwytmM9koC8KO+G3gO2B4JMhi98xdw2tTch402NYai/DDqAcYp4HXgJWCuQPN6BiA0vAl4BXjYdTh39mUW+MTiNPA9cLbA4AXDuNUg3gU0gM1uiWw6oF8AT9tvbs/LCyOpbMwk1Sx9r6ST+jfMS2rqv3BY0hOSNneoJ49iUZnLJT0g6aCkC66dkJ6TNOH6lZWVZzkAQtzrhL3g0kckNQqErRu4bJFYc2V9HdslvRu12bb0m/YOZSGUHflc0mWS9lvDLSf8aUlPSVoTaUrm3g2C5QtoVgyqFsG4T9IxpwFzlv7MNKaUJpQBEDrxakHj05KGC6YITpi4vislbZA0ZLFTm5nTolDvVZIOFEyJ16K+LhrLOELBwIw6K78WeAuYMGNXd9a/Zu8EC70NGAF2AFvsb9/+z7bufwp8DnwdOVM+/QfwEHAUeNHaxOovt6cooQG5jcYuSTNGfLJAQ+J0Q9JHTluWGr6V9Jikgaj9WBsmrfyM9S1bwKhetBEMHdgiaWdkG4jm9y4TPIS2pPOLgGhZmXmXd9RAxHD9XN9pfSptBJfjB3Tyvnz+C8Dzbqq0I6/uT3OEzji13gZsiDZRLffee8CTpv6dnJ/ynuEyl8A8UvMw6iOSPi5YISTpB0kvSxoz41dkFLdJetZ8iBCazr/4yd4nUvNaGbWvyg+IbcOIpHOu00GNj0naI2mww7LayRFqOJhyEM5ZW9lyha4aQHBA9lkHZ52Dst9G1pddyBkKvoKfxxNO+Fn73Re1vaIAggaMRhqwNxI8c+pa5BvE+V6td7i6z1pblWhAVecB4QjrduB+4JDt4/2+PStYo4fchqnVwZgF3yLU/QHwlWuzbw5E4g55IbzVbtjW+Sbgesv7zfb7B4FJt6Nsd7DuWWWnQhVMgaJNT17gO2ySdGgJDtB3ksYLLH1R3fTLFFjMZ2gAb9vZQctUerDg4CMD1tjz3cD7F3vgsZKnwmHOrzen52oTMjg2Z4BvTNitwLUOxADwO3CDc5b0f70Z8pcgAybQM3ZQeidwt6UfBGYcoHyBC5TqQsU2oMgmBKfmhKTjku5xz8ecZxfKHbeyjQI7UHnsNgAf10lab+lb7OQohCnLw8qs61W/um0Ei5bEtcBhYNjt4+t2YDpuN0SVHHn30+1w24TMgFud8HXn6Azbs8zy2pfa9fhSj63Vy1viXgJoWXvTFuvuxqju8vNurvv98IFEE3gUmHJTYMrymj3/UEG9/5+hzG2ORt0tjyr18fsYQCcLn/fK8PUDAP8tAb34EqQfAZC+EksAEoAEIAFIABKABGAlwz+lDTaOv0oTewAAAABJRU5ErkJggg==",
    ["worklamp"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEp0lEQVR42u2bPWwcRRTHfzN7jvlwUCwLARVfAQmKAAURQgiBxIeEREAipsCOoHHoEkKRIlRUVEAKKkuED9MEhYaCDhoKBElKBFLS0EAXg0hMHN/upLg3ytPodu9ub/Z2j9uVRutb786++c/7+L83s8Y5xywflhk/Zh6ATo3vNmoCHJDVIkTrA+qZeQMsAZ8C3wKP1SVPHRqQACnwJXBIrl0A9gHbyiT+txrgB7coQKTAHcAtkxx4nQD4d/4s2pAA3ToGX3cYnAv8wszxANcSoRaA2WCCidi4U79dH/CT4F7vF7rTDICVMKcP/3sr8Ad/97l3qjXACr9fBu4Bzin+nwJPBBHhJeBf9dz9wG7gY6UNblqYoGd7y8DXY/Z1Ejim+pwKALx9nxWefy2I+/2ccJgNZspk7gX+CnxJY6NAIsI/DjwiAs/Lu8IWyqKbN895YEX13fgw6O11WYExbl8HlW9otAl4Fb0N+B24KwhpZQ4/6CdV/pA2VQN8f0/J4LMIPD+Tfl+rIm+oigmu5Di2cWR8FbhZZt80EQCjcvsDEZ2Wt/0HgGdzWGQjAPCDPQAsRJ6pLNCsRjpBD+ZPwH4BIImYOhvgMvBgTE5gI9Pe+4BHRbCkAvNaAJ6PyQls5NlfBXZVnNS8GZMTxDIBIzPyG7BXhS4qqCKlwEPAxRhA2EjOzwFPiwlkFYbXVCjyaiz5Ywr6VlV0tY+8K7FMzUZ0Ts9VlbBU6WxtpNj/ilDfdAIlbm9ia02IAl7d32CyS2sAL8cgXDaCOu4FnolNUSdFuW0E7TkoSco1Eaxb0Ebx9t0BLeXG4mpWZ1H0qszKfAVqPkjubWqsCndl4J8Ad9Or4p4vsMebgCOiLXlFEn/9c+CPHL7vJArsBt4et1o86f0Bl+gti+cB4D38fnoFVaZlXSApqNb4awuisoMQdyJXp6D85RRgrglMMC1wXDsi6CbwnQDSzenD0tstcl5+bxc4wLRJ6XCYFCWBNniV/0CAmBNgNHBelvckotgh+m1cTdDlzI4vjl4EXgT+FBD8oDoCwmHgTB/VD/s1TasI+TW/PcCHcu1dmW1ts5483S7J0wsCxDngM+DXYPBG7Sf6SP4+BvwTrejqnIvR5uT8hbtxbMi1JLjXFvQT/s8/u6H6PaP+Z8aV3UaKJDuSnKwCV4YwEytUdkPanaquUHRcobc+sK6cpqlTAzpyXpPZ2ZbzL865JZlRM8SsnsrRFiN9LDnnTsu9/8l5PYYmlB24UWrvB39VDX5R3UcOAF8553ak/VhgHrqPdXnHVh8Q7CQBYIjB2wFac0JpwPcDnrEKuDwQKKMJZWbeiEqe6qP2i0M4Og/A+wqAH4Z4zvQBwZvD6QKTK2ydknt+TorD26K3xfWsxPfNEeqCrgTHyMRZHpZra+IYXxfydGjU1eNxo0DZwZdd5Q1B+Aa4dZLJkGd0R1Up6p0Sgw9zeTciCE7VBS8r4mVGJUedkttbLwmT07OZjdjHwyop2lVyIjYDOSaWDuvPXcqmpE69/0IJs3Ax5OiMmfSUrSR70/F9HC+jvmPK0X4z1KSvxrK6ts+3X41B+71AC0ALQAvA7B7XAZeUJoEGI9FtAAAAAElFTkSuQmCC",
    ["wrench"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADlUlEQVR42u2bS2vUUBTHf0lmLK6kLtyq6KIoFitUXUllEB/UD+BCFyIuRV248wu4sQriwpV714KKrW60+AS1IvgNBFtX0kcmx4XnwiFkStJ55WZyYcgQbjL39z/3nnPuSSYQEUa5hYx4qwWoBagFqAWoBRjl1ij5+AI1UpA6L0Cix+5+oKSJkANv9/2HSihAqNYFiIAjwEFgtwqzDHwFvgC/9ZxUZQlEavUmcBG4DhzK6LcKHFMxKiOAg58CHiqgXe+xjncZOKszwM4Wr5eAA5kGngHjCuwcYFvhV4DTwHsjmPc+wMFPAq8MfEPPu1Bt4Rvax/s8wIW3bcDjDvBrwDxwJid8VtgsrQ9woe4CcDgD/g1wFVgy/eOcEcSLJRCo9T8DE8abh8AicFI9fmSc4WbGjIHjwB/gR54IEQ7Z+gIcUHgnSAD8BS4pfENnSR74KV0usyayUGYB0EQnUMBEv78FfipAnCN8xhpBXgDbVVTy5AdlyAP2ZAx20cyGPD7Ehk8B9ucVoAy7waxBrhVYQvsM/LqZTd5sh5czwuKkwkmOsc8q/IZZ8yup+5VSAAf3wYzFWfUEsEO/hx2ih/Pw500/d8+PPgjgpuk34JcZSwLsAu6aPX9TrRup34rU4peBlvaJzD3m8/oARGSYn0iPt+V/i1PHeyLS7HDtFRFZFZG2iCTmmgURCUQkzDOGYSdCLn7vBb4DY2baumxwCXiioTHW7fE54JSxcmCyyBngdd7N0jAFcGnrTuApcDRjzbc3SWbErPMNXSZzwI0iO8VhCeDgxzWETad2fu1UqEuM40tMycxWjh7pviEqUi8MSwIfG1gxDi8d0yWV37t+cwofFi6WDtjpOcc0LiLv1Glt6DFRhyYiclNEHojIumzenotIy9w7KDqmQS6BTpZvmGkeqSUf6TUTWgeY1KIoutP7BCzodpluqkODEqAofFPPtftdPh+EAEXhbcUnTPmGdBZY+ppgN/DePxssPXw/BfACvl8CeAPfDwG8gu+1AN7B91IAL+F7JYC38L0QwGv4bgXwHr4bASoBv1UBKgO/FQEaVYIvKoB7NF0Z+CICuNJUC3hZFfi822FXbZnRKoyt1noNX3QJ3FLg9arAb/XxuChk4Dt80RlwR6HHzPM5r+GLlMRcDa4FXNNz99UhRoN4p7cM7wpnvXDU9ZuaPvkAyXhO18bzFtT/G6T+y0wtQC1ALUAtQC3AqLZ/lA0NccdEuJUAAAAASUVORK5CYII=",
    ["x"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAACoklEQVR42u2aTW7bMBCFHyU72yDNYeIbJMfIxslxsgtc5R4Fuii6zc8qB8gVkr0j6XUzQglCbi1SMxQQEiAo2IZn3meKFh/HkcRXbhW+eCsACoACoAAoAAqAAqAAiGm19NwtKQ8X+SjsAHDk2rol57GKDEwAFxL0UUYYgnDSe8kDAJ7ilJBTeiX9nn/bTt6rSbqJ3xfbVzL6edx7+R39XVOC1jJuJGBL8lOuG0MIaxlvvTxaud4Euf63pyyClMXnE8AWQAOgk4XVKU39lRdvB6CVePG3XsQt4GTak+ReRouZMEz7rffL914OPyWm2i2AIEATiNeEcEj8EPOZ5LnEc5oABgi1IYRjxJ95MxTaACwhqIpPAWABQV18KgBNCCbi5wCgAcFM/FwA5oRgKn5OAHNAMBc/N4AUCOsc4jUAxEA4ySVeC8BUCCB5k0O8JoBjIdyRvJbrzlo8yWhHaIpxUckusZFdXCu7ut6z5IYkOnnvBcAlgA/5TA/F7aVmoyRfA7iR17ae+N7zJntr8VaucAjhTl4fIAwiHYBfAK6sxFva4vRivY4YGBQAbwDeZSbY+ItGHt46WO2HBa/z7KxOxgdLj9HSwNyOiGcg3txjtBYf/s//Jvnd0FkyBXDMs/2pfOYhF4Sc4s+C9aHJASG3+CqDx6gKIHZLmw3CEsRnhbAU8dkgLEl8FghY6KGFGYQ5Hm+1nBwTCLHiayMbSx1CTFLVyPm8ppMzBUKlfTgaVohYeXj/grD3KlWcdYWIfz6v7eGNQdgHP8DkCpFUS6wHsDaysQ7Za21SRcoMRVI/SH7Tdm8PzIRdapFUiivsl8nBysPz3OZhVmxkfMpZKIlMxZJZCyVrz8vP1ZLz0D4YKdXiBUABUAAUAAVAAVAAFABLbX8ASHq6PsCKLHUAAAAASUVORK5CYII=",
    ["zap"] = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEFUlEQVR42u2bu2sUURTGf/NYJb4FjQiiJkEbJWAnKDZi4T9goRbaGBUD0UJBsRECFgEFHxBBBLXx0dj66LXwjSD4QBALNfhAE6LZ3Wux58CwrNk72Zk7k9lcWNhsdpk53/3O+b5z7x3PGEM7D582HzMA5PB+ApcXDHMUvAdU25UBAWCAfcAlmRjPCeo5UAFfZn418Br4DnQBf+T/psgM8ORVAq4Ds4FnwLh8boqeAgFQAU4AmyTg8XapAQFQBjYAx4G/MutPXN6bnyH1FYTLkgImC2UKMyx8FeCMMKAS0X9T9BTQvN8KDNQFjyv5ywoArexzgWF5Xx/wRJEBUM0/B/TIe7/uXh65TAU/A+rvAPaKAjTy/YVkgC8z2imzX53k2l5RAVDqdwoYuehDfIeGZ6/Qv9Kk5XUKTNrNkFK/G3gOdET8f3ToTfwG1gEfI6yZ1gxQ2RsW6TOT5LgnBfBnUVRAq/6AmJ6KxWqP59qd+ikHvwEYkvc21zJFsMJK8ZI0OkEMeSu5lsEwxap/UhhQtriO1oZP1FaC4jRGnjAsFwD4EvBG6fErlqu8GugHYHS6yqAnAMyhtqzV3cTxNWLAD+Cp5fWq8puXwFFREJMlAKHM/gXgoCX1kxhvgV5JndhFNCkAtOpvA+7GoH4jJlRjfG8M2Ay8mqpxChNudK41MTs2aWQDXBmYBRyR4IOpFkI/wUbnPLAsRt5PdVRk4m5LuoWtqECrKRDt8W84yHstfCPSM4y0uqXmJzDzyyx6/KQBOAh8TaJhanW2DHBV8r8c2eOzcYpxh7LrotBfVScTH6DUPwacdiB1yq4XUvXH5DOTtRVeAXyTmwksZ35ezOuqtleAPcAvS6Y58wGLLKhtIvl6B9gSwyso9Q8DZ5OiflIMUPsat27Elbx7EnyQZPBJMcDDfmVoIfAGWGJhmLS6j4jV/ZLGKZIkNNvE+F5JXraFLwT6gc+tuL28LIsDrAEWRPS8GfWvADfTCj6LrbHlFic/VFHey+ynujrsOz4PsL5J2qjkTQC7IosjZroDoAEstqj6ATAIPJQ0qBZha0wB6J1EOTTvHwCnktb7PNSAkrhA/rMz5Imr7KuTwWkPgGp3h6hAIwB03+AA8M7VtphLALRvmN2goCn1b4nkhWlJXtYAdAoLog5Qu7x3wP7I4SmKeESmq4GkKc37JP+9Ip4S09leVQeAdnmnpPKHrmffFQAa8Mq6ohhSOxA1mKbVzRMAPXV/jwI7Izs6pogAaE7Pp3YcPro40i9+P8jiQQnXDAhkLUAN0S3p9MKsqO+SAQBrqW2aIr39IZdmJw8AlCKLL7vTWt3Jsw/YLgEPAffzQH3XACwFHlPbR/DzErzrh6ZU672sJC+vT421zZOjXrsDYGaeHc7h+AfjoyXfDgQtLwAAAABJRU5ErkJggg==",
}

local B64_LOOKUP: { [string]: number } = {}
do
    local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i = 1, #alphabet do
        B64_LOOKUP[alphabet:sub(i, i)] = i - 1
    end
end

local function decodeBase64(text: string): string
    local out = {}
    local n = 0
    local acc, bits = 0, 0
    for i = 1, #text do
        local value = B64_LOOKUP[text:sub(i, i)]
        if value then
            acc = bit32.bor(bit32.lshift(acc, 6), value)
            bits += 6
            if bits >= 8 then
                bits -= 8
                n += 1
                out[n] = string.char(bit32.band(bit32.rshift(acc, bits), 255))
                if bits > 0 then
                    acc = bit32.band(acc, bit32.lshift(1, bits) - 1)
                else
                    acc = 0
                end
            end
        end
    end
    return table.concat(out)
end

local function ensureFolder(folder: string): ()
    if type(makefolder) ~= "function" then
        return
    end
    local built = ""
    for part in string.gmatch(folder, "[^/\\]+") do
        built = built == "" and part or (built .. "/" .. part)
        pcall(makefolder, built)
    end
end

local function hydrateEmbeddedIcon(file: string): string?
    local base = type(file) == "string" and file:match("^icons/([^/]+)%.png$") or nil
    local packed = base and ICON_PACK_B64[base] or nil
    if not packed then
        return nil
    end
    if type(writefile) ~= "function" or type(getcustomasset) ~= "function" then
        return nil
    end
    local bytes = decodeBase64(packed)
    local folder = tostring(Library.AssetFolder or "Assets"):gsub("[/\\]+$", "")
    local rel = folder .. "/" .. file
    local dir = rel:match("^(.*)/[^/]+$")
    if dir then
        ensureFolder(dir)
    end
    if pcall(writefile, rel, bytes) then
        local ok, resolved = pcall(getcustomasset, rel)
        if ok and type(resolved) == "string" and resolved ~= "" then
            return resolved
        end
    end
    -- Flat workspace-root fallback for executors that reject nested writefile paths.
    local flat = "mittens_icon_" .. base .. ".png"
    if pcall(writefile, flat, bytes) then
        local ok, resolved = pcall(getcustomasset, flat)
        if ok and type(resolved) == "string" and resolved ~= "" then
            return resolved
        end
    end
    return nil
end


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
    local canonical = canonicalIconKey(key)
    local ok, spec = pcall(function()
        return loadAssetSpecs()[canonical]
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
    key = canonicalIconKey(key)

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

    -- 4. Embedded icon pack: write the PNG into the workspace and resolve it.
    if not image and type(file) == "string" and file ~= "" then
        image = hydrateEmbeddedIcon(file)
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
    link = "\u{21c4}",
    circle = "\u{25cf}",
    dot = "\u{2022}",
    ["circle-dollar-sign"] = "\u{25cf}",
    egg = "\u{25cf}",
    cat = "\u{25cf}",
    bot = "\u{25cf}",
    leaf = "\u{25cf}",
    handshake = "\u{25cf}",
    ["paw-print"] = "\u{25cf}",
    maximize = "\u{2197}",
    restore = "\u{2199}",
    ["external-link"] = "\u{2197}",
    keyboard = "\u{2328}",
    ["layout-grid"] = "\u{25a6}",
    pin = "\u{25c6}",
    ["picture-in-picture"] = "\u{25a3}",
    default = "\u{2022}",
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
        local lower = canonicalIconKey(icon)
        local found = ICON_GLYPHS[lower]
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
        local slug = canonicalIconKey(icon)
        local resolved = Library:_asset(slug)
        if not resolved then
            slug = "default"
            resolved = Library:_asset(slug)
        end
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
    base.FontFace = FONT_MED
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
        if rec._applyAccent then
            rec._applyAccent()
        end
        local iconObj = rec._iconObj
        if iconObj and iconObj.Parent and not rec._customIcon and iconObj:IsA("TextLabel") then
            iconObj.Text = ICON_GLYPHS[iconKey] or iconObj.Text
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

    local BODY_TOP = 11
    local BODY_BOTTOM = 13
    local TITLE_H = 18
    local BODY_GAP = 3
    local leftPad = 52

    local title = rec.Title
    local content = rec.Content
    local hasContent = content ~= ""
    local actions = rec.Actions
    local hasActions = type(actions) == "table" and #actions > 0

    local holder = lib:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        LayoutOrder = lib._notifOrder,
        ZIndex = 401,
        ClipsDescendants = false,
    }, stack)
    lib._notifOrder += 1

    local card = lib:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        Position = UDim2.fromOffset(330, 0),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.04,
        BorderSizePixel = 0,
        ZIndex = 402,
        ClipsDescendants = false,
    }, holder)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, card)
    local cardStroke = lib:_new("UIStroke", {
        Thickness = 1,
        Color = typeColor:Lerp(theme.Stroke, 0.35),
        Transparency = 0.30,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(card, "BackgroundColor3", "Elevated")

    -- Type-coloured wash: top-left glow that fades to the elevated surface.
    local wash = lib:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = typeColor,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 402,
        Active = false,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, wash)
    lib:_new("UIGradient", {
        Rotation = 18,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.80),
            NumberSequenceKeypoint.new(0.45, 0.92),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, wash)

    -- Top edge accent hairline, fading at both ends.
    local topStrip = lib:_new("Frame", {
        Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(1, -24, 0, 2),
        BackgroundColor3 = typeColor,
        BorderSizePixel = 0,
        ZIndex = 404,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 1) }, topStrip)
    local topGrad = lib:_new("UIGradient", {
        Color = ColorSequence.new(typeColor, typeColor:Lerp(Color3.new(1, 1, 1), 0.35)),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.22, 0),
            NumberSequenceKeypoint.new(0.78, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, topStrip)

    -- Icon sits inside a type-tinted chip so the accent carries the status.
    local iconChip = lib:_new("Frame", {
        Position = UDim2.fromOffset(14, 11),
        Size = UDim2.fromOffset(30, 30),
        BackgroundColor3 = typeColor,
        BackgroundTransparency = 0.82,
        BorderSizePixel = 0,
        ZIndex = 404,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CHIP) }, iconChip)
    local chipStroke = lib:_new("UIStroke", {
        Thickness = 1,
        Color = typeColor,
        Transparency = 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, iconChip)

    local iconSource = rec.Image
    if iconSource == nil or iconSource == "" then
        iconSource = rec.Icon
    end
    if iconSource == nil or iconSource == "" then
        iconSource = defaultIcon
    end
    local iconObj, iconIsText = createIcon(lib, iconChip, iconSource, 16, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 405,
    })
    iconObj.ZIndex = 405
    if iconIsText then
        iconObj.TextColor3 = typeColor
    else
        iconObj.ImageColor3 = typeColor
    end
    rec._iconObj = iconObj
    rec._iconIsText = iconIsText

    local titleLabel = lib:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, BODY_TOP),
        Size = UDim2.new(1, -(leftPad + 30), 0, TITLE_H),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 404,
    }, card)
    bind(titleLabel, "TextColor3", "Text")
    rec._titleLabel = titleLabel

    local textWidth = NOTIFY_WIDTH - leftPad - 30
    local contentHeight = 0
    if hasContent then
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(content, 12, FONT_ENUM.FONT, Vector2.new(textWidth, 1000))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            contentHeight = math.max(14, math.ceil(bounds.Y))
        else
            contentHeight = 16
        end
    end

    local contentLabel = lib:_new("TextLabel", {
        Position = UDim2.fromOffset(leftPad, BODY_TOP + TITLE_H + BODY_GAP),
        Size = UDim2.new(1, -(leftPad + 30), 0, contentHeight),
        BackgroundTransparency = 1,
        Text = content,
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.TextDim or theme.SubText,
        TextWrapped = true,
        RichText = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Visible = hasContent,
        ZIndex = 404,
    }, card)
    bind(contentLabel, "TextColor3", "TextDim")
    rec._contentLabel = contentLabel
    rec._leftPad = leftPad

    local track, fill, fillGrad, paintAccent
    local function updateStroke()
        local t = lib._theme
        local c = t[rec._colorKey] or t.Accent
        if cardStroke and cardStroke.Parent then
            cardStroke.Color = c:Lerp(t.Stroke, rec._hovered and 0.15 or 0.35)
            cardStroke.Transparency = rec._hovered and 0.05 or 0.30
        end
    end
    paintAccent = function(t)
        t = t or lib._theme
        local c = t[rec._colorKey] or t.Accent
        local light = c:Lerp(Color3.new(1, 1, 1), 0.35)
        local seq = ColorSequence.new(c, light)
        wash.BackgroundColor3 = c
        topStrip.BackgroundColor3 = c
        topGrad.Color = seq
        iconChip.BackgroundColor3 = c
        chipStroke.Color = c
        if iconObj and iconObj.Parent then
            if iconIsText then
                iconObj.TextColor3 = c
            else
                iconObj.ImageColor3 = c
            end
        end
        if track and track.Parent then
            track.BackgroundColor3 = c
        end
        if fill and fill.Parent then
            fill.BackgroundColor3 = c
        end
        if fillGrad then
            fillGrad.Color = seq
        end
        updateStroke()
    end
    rec._applyAccent = function()
        paintAccent(lib._theme)
    end
    rec._wash = wash
    rec._topStrip = topStrip
    rec._iconChip = iconChip
    rec._chipStroke = chipStroke
    rec._cardStroke = cardStroke
    lib:_listenTheme(notifMaid, function(t)
        paintAccent(t)
    end)

    local actionRow = nil
    if hasActions then
        actionRow = lib:_new("Frame", {
            Position = UDim2.fromOffset(leftPad, BODY_TOP),
            Size = UDim2.new(1, -(leftPad + 30), 0, 24),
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
        for index, action in ipairs(actions) do
            local style = action.Style ~= nil and string.lower(tostring(action.Style)) or nil
            local danger = action.Danger == true or style == "danger"
            local primary = not danger and (style == "primary" or (style == nil and index == 1))
            local bgKey = danger and "Danger" or (primary and "Accent" or "ElevatedHover")
            local fgKey = (danger or primary) and "OnAccent" or "Text"
            local btn = lib:_new("TextButton", {
                Size = UDim2.new(0, 0, 0, 22),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = theme[bgKey],
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                Text = tostring(action.Name or "Action"),
                FontFace = FONT_MED,
                TextSize = 11,
                TextColor3 = theme[fgKey],
                AutoButtonColor = false,
                LayoutOrder = index,
                ZIndex = 405,
            }, actionRow)
            lib:_new("UICorner", { CornerRadius = UDim.new(0, 5) }, btn)
            lib:_new("UIPadding", {
                PaddingLeft = UDim.new(0, 10),
                PaddingRight = UDim.new(0, 10),
            }, btn)
            bind(btn, "BackgroundColor3", bgKey)
            bind(btn, "TextColor3", fgKey)
            notifMaid:Add(btn.MouseEnter:Connect(function()
                local t = lib._theme
                btn.BackgroundColor3 = t[bgKey]:Lerp(t.Text, 0.12)
            end))
            notifMaid:Add(btn.MouseLeave:Connect(function()
                btn.BackgroundColor3 = themeColor(bgKey)
            end))
            notifMaid:Add(btn.MouseButton1Click:Connect(function()
                safeCall(action.Callback)
                rec:_dismissImpl()
            end))
        end
    end

    -- Progress bar: 3px strip inset at the bottom, type-tinted with a gradient fill.
    track = lib:_new("Frame", {
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 10, 1, -4),
        Size = UDim2.new(1, -20, 0, 3),
        BackgroundColor3 = typeColor,
        BackgroundTransparency = 0.72,
        BorderSizePixel = 0,
        ZIndex = 405,
        Visible = rec.Indeterminate or type(rec.Progress) == "number",
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 2) }, track)
    fill = lib:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = typeColor,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 406,
    }, track)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 2) }, fill)
    fillGrad = lib:_new("UIGradient", {
        Color = ColorSequence.new(typeColor, typeColor:Lerp(Color3.new(1, 1, 1), 0.35)),
    }, fill)
    local indetMaid = Maid.new()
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
            owner:Add(task.spawn(function()
                while rec._alive and not rec.Dismissed and rec.Indeterminate and owner == indetMaid do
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

    local closeBtn = lib:_new("TextButton", {
        Position = UDim2.new(1, -30, 0, 8),
        Size = UDim2.fromOffset(22, 22),
        BackgroundColor3 = theme.ElevatedHover,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = ICON_GLYPHS.close,
        FontFace = FONT_MED,
        TextSize = 13,
        TextColor3 = theme.TextMuted,
        AutoButtonColor = false,
        ZIndex = 406,
    }, card)
    lib:_new("UICorner", { CornerRadius = UDim.new(0, 5) }, closeBtn)
    bind(closeBtn, "BackgroundColor3", "ElevatedHover")
    bind(closeBtn, "TextColor3", "TextMuted")
    notifMaid:Add(closeBtn.MouseEnter:Connect(function()
        closeBtn.BackgroundTransparency = 0
        closeBtn.TextColor3 = themeColor("Text")
    end))
    notifMaid:Add(closeBtn.MouseLeave:Connect(function()
        closeBtn.BackgroundTransparency = 1
        closeBtn.TextColor3 = themeColor("TextMuted")
    end))
    notifMaid:Add(closeBtn.MouseButton1Click:Connect(function()
        rec:_dismissImpl()
    end))
    rec._closeBtn = closeBtn

    -- Hover pauses the auto-dismiss countdown and brightens the tinted border.
    notifMaid:Add(card.MouseEnter:Connect(function()
        rec._hovered = true
        updateStroke()
    end))
    notifMaid:Add(card.MouseLeave:Connect(function()
        rec._hovered = false
        updateStroke()
    end))

    local function measureContent(text: string): number
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, 12, FONT_ENUM.FONT, Vector2.new(textWidth, 1000))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return math.max(14, math.ceil(bounds.Y))
        end
        return 16
    end

    -- Manual vertical flow: 11 top, title 18, gap 3, content, gap 3, actions 24, 13 bottom.
    local function syncLayout()
        local cursor = BODY_TOP + TITLE_H
        if hasContent then
            cursor += BODY_GAP
            contentHeight = measureContent(contentLabel.Text)
            contentLabel.Position = UDim2.fromOffset(leftPad, cursor)
            contentLabel.Size = UDim2.new(1, -(leftPad + 30), 0, contentHeight)
            contentLabel.Visible = true
            cursor += contentHeight
        else
            contentLabel.Visible = false
            contentLabel.Size = UDim2.new(1, -(leftPad + 30), 0, 0)
        end
        if actionRow and actionRow.Parent then
            cursor += BODY_GAP
            actionRow.Position = UDim2.fromOffset(leftPad, cursor)
            cursor += 24
        end
        cursor += BODY_BOTTOM
        holder.Size = UDim2.new(1, 0, 0, cursor)
        card.Size = UDim2.new(1, 0, 0, cursor)
    end
    rec._syncLayout = syncLayout
    rec._relayout = function()
        if rec._syncLayout then
            rec._syncLayout()
        end
    end
    syncLayout()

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
        local outTime = (MOTION and tonumber(MOTION.ToastOut)) or 0.35
        local slideOut = TweenService:Create(
            card,
            TweenInfo.new(outTime, Enum.EasingStyle.Quint, Enum.EasingDirection.In),
            { Position = UDim2.fromOffset(330, 0) }
        )
        slideOut:Play()
        task.delay(outTime + 0.02, function()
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
    rec._track = track
    rec._fill = fill
    rec._fillGrad = fillGrad
    rec._mounted = true
    rec._alive = true
    table.insert(lib._notifActive, rec)
    if rec.Id ~= nil then
        lib._notifById[rec.Id] = rec
    end

    local inTime = (MOTION and tonumber(MOTION.ToastIn)) or 0.45
    local slideIn = TweenService:Create(
        card,
        TweenInfo.new(inTime, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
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
                    M = pos.M == true,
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

    if type(raw.Maximized) == "table" then
        out.Maximized = sanitizeIdList(raw.Maximized)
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
        -- Rayfield compatibility: the primary Library.Flags mirror holds the
        -- element itself, so `Library.Flags[flag].CurrentValue` reads live.
        local el = self._elementsByFlag[flag]
        if el ~= nil and not el._destroyed then
            el._flagMirror = true
            el.CurrentValue = value
            self.Flags[flag] = el
        else
            self.Flags[flag] = value
        end
    end
end

function Library:_registerFlag(win: any, el: any)
    local flag = el and el.Flag
    if flag == nil then
        return
    end
    el._flagMirror = true
    if win then
        if type(win._elementsByFlag) ~= "table" then
            win._elementsByFlag = {}
        end
        win._elementsByFlag[flag] = el
    end
    if win == nil or self:_isPrimaryWindow(win) then
        self._elementsByFlag[flag] = el
        local current = nil
        if win and type(win._flags) == "table" then
            current = win._flags[flag]
        end
        if current ~= nil then
            el.CurrentValue = current
        end
        self.Flags[flag] = el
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
    if self.Flags[flag] == el then
        self.Flags[flag] = nil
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
                el._flagMirror = true
                local current = type(win._flags) == "table" and win._flags[flag] or nil
                if current ~= nil then
                    el.CurrentValue = current
                end
                self._elementsByFlag[flag] = el
                self.Flags[flag] = el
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
        Maximized = {},
        Subtabs = {},
    }
    local flagSource = self.Flags
    if win and type(win._flags) == "table" then
        flagSource = win._flags
    end
    for flag, value in pairs(flagSource) do
        if type(value) == "table" and value._flagMirror then
            value = value.CurrentValue
        end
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
        if type(win._snapshotMaximized) == "function" then
            snapshot.Maximized = win:_snapshotMaximized()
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
-- ColumnLayout — Oasis two-column grid (one column only under 300px page width)
--==================================================================================

-- Oasis page column padding: 1 top, 6 right, 14 bottom, 1 left (Page.lua).
local COL_PAD_TOP = 1
local COL_PAD_RIGHT = 6
local COL_PAD_BOTTOM = 14
local COL_PAD_LEFT = 1
local COL_SINGLE_MIN_WIDTH = 300
local EASE_CARD = TweenInfo.new(MOTION.Collapse, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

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
    -- Oasis pages hold two columns of 50%-5; the single-column fallback only
    -- kicks in when the page itself is narrower than 300px.
    local wanted = if width < COL_SINGLE_MIN_WIDTH then 1 else 2
    if wanted ~= self.colCount then
        self:_rebalance(wanted)
    end
    local colW = (width - CARD_GAP * (wanted - 1)) / wanted
    return wanted, colW, 0, width
end

function ColumnLayout:_colX(ci: number, colW: number): number
    return (ci - 1) * (colW + CARD_GAP)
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
    if animate and (target.Position ~= pos or target.Size ~= size) then
        local tween = TweenService:Create(target, EASE_CARD, { Position = pos, Size = size })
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
    local top = COL_PAD_TOP
    local cardW = math.max(1, colW - COL_PAD_LEFT - COL_PAD_RIGHT)
    local fullW = math.max(1, colW * count + CARD_GAP * (count - 1) - COL_PAD_LEFT - COL_PAD_RIGHT)
    local ys: { [number]: number } = {}
    local idx: { [number]: number } = {}
    for ci = 1, count do
        ys[ci] = top
        idx[ci] = 1
    end
    local maxY = top
    while true do
        local pickCi: number? = nil
        local pickY = math.huge
        for ci = 1, count do
            local list = self.cols[ci]
            if idx[ci] <= #list then
                local cy = ys[ci]
                if cy < pickY then
                    pickY = cy
                    pickCi = ci
                end
            end
        end
        if not pickCi then
            break
        end
        local ci = pickCi
        local card = self.cols[ci][idx[ci]]
        idx[ci] += 1
        if card._floating then
            local ph = card._placeholder
            if ph then
                ph.Visible = true
                self:_place(ph, UDim2.fromOffset(self:_colX(ci, colW) + COL_PAD_LEFT, ys[ci]), UDim2.fromOffset(cardW, CARD_PLACEHOLDER_HEIGHT), animate)
            end
            ys[ci] += CARD_PLACEHOLDER_HEIGHT + CARD_GAP
            if ys[ci] > maxY then
                maxY = ys[ci]
            end
        elseif card._viewLayout == self and not card._destroyed then
            if card._placeholder then
                card._placeholder.Visible = false
            end
            local h = card:_layoutHeight()
            if card._maximized then
                -- Full-width module: span both columns at the lowest current
                -- column edge, then push every column below it.
                local spanY = top
                for j = 1, count do
                    if ys[j] > spanY then
                        spanY = ys[j]
                    end
                end
                self:_place(card.frame, UDim2.fromOffset(COL_PAD_LEFT, spanY), UDim2.fromOffset(fullW, h), animate)
                local nextY = spanY + h + CARD_GAP
                for j = 1, count do
                    ys[j] = nextY
                end
                if nextY > maxY then
                    maxY = nextY
                end
            else
                self:_place(card.frame, UDim2.fromOffset(self:_colX(ci, colW) + COL_PAD_LEFT, ys[ci]), UDim2.fromOffset(cardW, h), animate)
                ys[ci] += h + CARD_GAP
                if ys[ci] > maxY then
                    maxY = ys[ci]
                end
            end
        end
    end
    local canvasH = math.max(maxY - CARD_GAP + COL_PAD_BOTTOM, self.scroll.AbsoluteSize.Y)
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
    col = math.clamp(col, 1, self.colCount)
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
    local y = COL_PAD_TOP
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
    local x = self:_colX(ci, colW) + COL_PAD_LEFT
    local cardW = math.max(1, colW - COL_PAD_LEFT - COL_PAD_RIGHT)
    self.indicator.Position = UDim2.fromOffset(x, math.max(0, y - 6))
    self.indicator.Size = UDim2.fromOffset(cardW, 2)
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
    local id = uniqueName(sub.ID .. ":" .. slugify(title), win._ids)

    local keyText: string? = nil
    if opts.Keybind ~= nil and opts.Keybind ~= false and opts.Keybind ~= "" then
        if type(opts.Keybind) == "table" then
            local rawKey = opts.Keybind.Key or opts.Keybind[1]
            if rawKey ~= nil and rawKey ~= "" then
                keyText = tostring(rawKey)
            end
        else
            keyText = tostring(opts.Keybind)
        end
    elseif opts.Key ~= nil and opts.Key ~= false and opts.Key ~= "" then
        keyText = tostring(opts.Key)
    end

    local theme = Library._theme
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
        _maximized = false,
        _adoptedBy = nil,
        _destroyed = false,
        _bodyHeight = 0,
        _headerHeight = CARD_HEADER_HEIGHT,
        _dragOrigin = nil,
        _panel = nil,
        _sourceLabel = nil,
        _icon = opts.Icon,
        _keybind = keyText,
        _risky = opts.Risky == true,
        _locked = opts.Locked == true,
        _enabled = opts.Enabled == true or opts.Active == true,
        _hovered = false,
        _description = nil,
    }, ModuleCard)

    local frame = win:_new("Frame", {
        Name = "Card_" .. id,
        Size = UDim2.new(1, 0, 0, CARD_HEADER_HEIGHT),
        BackgroundColor3 = theme.Surface,
        BackgroundTransparency = SURFACE_TRANSPARENCY,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, sub._layout.layer)
    win:_corner(frame, R_CARD)
    win:_bind(frame, "BackgroundColor3", "Surface")

    -- Oasis card outline: state driven (hover / accent for enabled cards) and
    -- tweened over 0.12s rather than theme-bound directly.
    local frameStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency or 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)

    -- Header ----------------------------------------------------------------------
    -- Auto-height stack: padding 11/12/10/12, gap 3, title row 18, description,
    -- 11px divider strip, 18px footer row.
    local header = win:_new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Active = true,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, frame)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 11),
        PaddingRight = UDim.new(0, 12),
        PaddingBottom = UDim.new(0, 10),
        PaddingLeft = UDim.new(0, 12),
    }, header)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, 3),
    }, header)

    local titleRow = win:_new("Frame", {
        Name = "TitleRow",
        Size = UDim2.new(1, 0, 0, 18),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = 1,
        ZIndex = 8,
    }, header)

    local titleX = 0
    local iconObj: Instance? = nil
    local iconIsText = false
    if opts.Icon ~= nil and opts.Icon ~= "" then
        iconObj, iconIsText = createIcon(win, titleRow, opts.Icon, 15, {
            Position = UDim2.fromOffset(0, 1.5),
            AnchorPoint = Vector2.new(0, 0),
            ZIndex = 9,
        })
        paintIcon(iconObj, iconIsText, theme.Accent)
        titleX = 21
    end

    local hasCollapse = card._collapsible
    local hasStar = card._isUserTab and opts.Favorite ~= false
    local hasPop = card._isUserTab
    local hasMax = opts.Maximizable ~= false
    local rightCount = (hasCollapse and 1 or 0) + (hasStar and 1 or 0) + (hasPop and 1 or 0) + (hasMax and 1 or 0)
    local rightWidth = 0
    if hasCollapse then
        rightWidth += 16
    end
    if hasStar then
        rightWidth += 14
    end
    if hasPop then
        rightWidth += 14
    end
    if hasMax then
        rightWidth += 14
    end
    if rightCount > 1 then
        rightWidth += 4 * (rightCount - 1)
    end

    -- Fixed fill width: AutomaticSize.X + TextTruncate truncated short titles to
    -- "Quick..." on first render, because the auto-measure ran before the font face loaded.
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(titleX, 0),
        Size = UDim2.new(1, -(titleX + (rightCount > 0 and rightWidth + 6 or 0)), 1, 0),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 9,
    }, titleRow)
    win:_new("UISizeConstraint", { MaxSize = Vector2.new(190, 18) }, titleLabel)
    local descShown = card.Description ~= ""

    -- Right action cluster: gap 4, 14px star/pop icons, 16px chevron.
    local right = win:_new("Frame", {
        Name = "Actions",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(0, 18),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, titleRow)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Padding = UDim.new(0, 4),
    }, right)

    local function makeHeaderButton(iconKey: string, size: number, iconSize: number, order: number, onClick: any): (TextButton, Instance, boolean)
        local btn = win:_new("TextButton", {
            Size = UDim2.fromOffset(size, size),
            LayoutOrder = order,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 10,
        }, right)
        local obj, isText = createIcon(win, btn, iconKey, iconSize, {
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

    local function setIconAlpha(obj: Instance?, isText: boolean, alpha: number)
        if not obj then
            return
        end
        if isText then
            obj.TextTransparency = alpha
        else
            obj.ImageTransparency = alpha
        end
    end

    -- Description -----------------------------------------------------------------
    local description = win:_new("TextLabel", {
        Name = "Description",
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = card.Description,
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Visible = descShown,
        LayoutOrder = 2,
        ZIndex = 8,
    }, header)
    win:_bind(description, "TextColor3", "TextMuted")
    card._description = description

    -- Divider strip: 11px tall, 1px Divider rule fading at both ends ---------------
    local dividerStrip = win:_new("Frame", {
        Name = "Divider",
        Size = UDim2.new(1, 0, 0, 11),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = 3,
        ZIndex = 8,
    }, header)
    local rule = win:_new("Frame", {
        Name = "Rule",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(1, 24, 0, 1),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, dividerStrip)
    win:_bind(rule, "BackgroundColor3", "Divider")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.65),
            NumberSequenceKeypoint.new(0.5, 0),
            NumberSequenceKeypoint.new(1, 0.65),
        }),
    }, rule)

    -- Footer row: key pill left, 16px collapse chevron right ----------------------
    local footer = win:_new("Frame", {
        Name = "Footer",
        Size = UDim2.new(1, 0, 0, 18),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = 4,
        ZIndex = 8,
    }, header)
    if keyText ~= nil then
        local keyPill = win:_new("Frame", {
            Name = "KeyPill",
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 0, 0.5, 0),
            Size = UDim2.fromOffset(0, 18),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = theme.Elevated,
            BackgroundTransparency = ELEVATED_TRANSPARENCY,
            BorderSizePixel = 0,
            ZIndex = 9,
        }, footer)
        win:_corner(keyPill, R_MICRO)
        win:_bind(keyPill, "BackgroundColor3", "Elevated")
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 7),
            PaddingRight = UDim.new(0, 7),
        }, keyPill)
        local pillStroke = win:_new("UIStroke", {
            Thickness = 1,
            Color = theme.Stroke,
            Transparency = 0.7,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, keyPill)
        win:_bind(pillStroke, "Color", "Stroke")
        local keyLabel = win:_new("TextLabel", {
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = keyText,
            FontFace = FONT_BOLD,
            TextSize = 10,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 10,
        }, keyPill)
        win:_bind(keyLabel, "TextColor3", "Text")
        card._keyPill = keyPill
        card._keyLabel = keyLabel
    end

    -- Footer collapse chevron (16px, right-aligned).
    local footerCollapseBtn: TextButton? = nil
    local footerCollapseObj: Instance? = nil
    local footerCollapseIsText = false
    if hasCollapse then
        footerCollapseBtn = win:_new("TextButton", {
            Name = "FooterCollapse",
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.fromOffset(16, 16),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 9,
        }, footer)
        footerCollapseObj, footerCollapseIsText = createIcon(win, footerCollapseBtn, "chevron-up", 16, {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            ZIndex = 10,
        })
        footerCollapseBtn.MouseButton1Click:Connect(function()
            if not card._destroyed then
                card:SetCollapsed(not card._collapsed)
            end
        end)
    end
    card._footerCollapseBtn = footerCollapseBtn
    card._footerCollapseObj = footerCollapseObj
    card._footerCollapseIsText = footerCollapseIsText

    -- Collapse / expand arrow ------------------------------------------------------
    if hasCollapse then
        local function paintCollapse()
            local collapsed = card._collapsed
            local function paintOne(obj: Instance?, isText: boolean)
                if not obj then
                    return
                end
                if isText then
                    obj.Text = collapsed and "+" or "−"
                else
                    local asset = Library:_asset(collapsed and "chevron-down" or "chevron-up")
                    if asset then
                        obj.Image = asset
                    end
                end
                paintIcon(obj, isText, themeColor("TextMuted"))
                setIconAlpha(obj, isText, 0)
            end
            paintOne(card._collapseObj, card._collapseIsText)
            paintOne(card._footerCollapseObj, card._footerCollapseIsText)
        end
        local collapseBtn, collapseObj, collapseIsText = makeHeaderButton("chevron-up", 16, 16, 4, function()
            card:SetCollapsed(not card._collapsed)
        end)
        card._collapseBtn, card._collapseObj, card._collapseIsText = collapseBtn, collapseObj, collapseIsText
        card._paintCollapse = paintCollapse
        paintCollapse()
    end

    -- Favorite star ----------------------------------------------------------------
    if hasStar then
        local starHovered = false
        local function paintStar()
            if not card._starObj then
                return
            end
            local t = Library._theme
            local on = card._favorite
            local shown = on or card._hovered
            local col = on and t.Warning or (starHovered and t.Text or t.TextMuted)
            paintIcon(card._starObj, card._starIsText, col)
            setIconAlpha(card._starObj, card._starIsText, shown and 0 or 1)
        end
        local starBtn, starObj, starIsText = makeHeaderButton("star", 14, 14, 1, function()
            card:SetFavorite(not card._favorite)
        end)
        card._starBtn, card._starObj, card._starIsText = starBtn, starObj, starIsText
        card._paintStar = paintStar
        starBtn.MouseEnter:Connect(function()
            starHovered = true
            paintStar()
        end)
        starBtn.MouseLeave:Connect(function()
            starHovered = false
            paintStar()
        end)
        paintStar()
    end

    -- Maximize (inline full-width span) ---------------------------------------------
    if hasMax then
        local maxHovered = false
        local function paintMax()
            if not card._maxObj then
                return
            end
            local t = Library._theme
            local on = card._maximized
            local shown = card._hovered or on
            if card._maxIsText then
                card._maxObj.Text = on and "-" or "+"
            else
                local asset = Library:_asset(on and "restore" or "maximize")
                if asset then
                    card._maxObj.Image = asset
                end
            end
            paintIcon(card._maxObj, card._maxIsText, on and t.Accent or (maxHovered and t.Text or t.TextMuted))
            setIconAlpha(card._maxObj, card._maxIsText, shown and 0 or 1)
        end
        local maxBtn, maxObj, maxIsText = makeHeaderButton("maximize", 14, 14, 2, function()
            card:ToggleMaximized()
        end)
        card._maxBtn, card._maxObj, card._maxIsText = maxBtn, maxObj, maxIsText
        card._paintMax = paintMax
        maxBtn.MouseEnter:Connect(function()
            maxHovered = true
            paintMax()
        end)
        maxBtn.MouseLeave:Connect(function()
            maxHovered = false
            paintMax()
        end)
        paintMax()
    end

    -- Pop-out ----------------------------------------------------------------------
    if hasPop then
        local popHovered = false
        local function paintPop()
            if not card._popObj then
                return
            end
            local t = Library._theme
            local shown = card._hovered or card._floating
            paintIcon(card._popObj, card._popIsText, popHovered and t.Text or t.TextMuted)
            setIconAlpha(card._popObj, card._popIsText, shown and 0 or 1)
        end
        local popBtn, popObj, popIsText = makeHeaderButton("external-link", 14, 14, 3, function()
            if card._floating then
                card:SetFloating(false)
            else
                card:SetFloating(true)
            end
        end)
        card._popBtn, card._popObj, card._popIsText = popBtn, popObj, popIsText
        card._paintPop = paintPop
        popBtn.MouseEnter:Connect(function()
            popHovered = true
            paintPop()
        end)
        popBtn.MouseLeave:Connect(function()
            popHovered = false
            paintPop()
        end)
        paintPop()
    end

    -- Body -------------------------------------------------------------------------
    local body = win:_new("Frame", {
        Name = "Body",
        Position = UDim2.fromOffset(0, CARD_HEADER_HEIGHT),
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, frame)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, CARD_PAD_X),
        PaddingRight = UDim.new(0, CARD_PAD_X),
        PaddingBottom = UDim.new(0, CARD_PAD_BOTTOM),
        PaddingTop = UDim.new(0, CARD_OPTIONS_PAD_TOP),
    }, body)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, CARD_OPTIONS_GAP),
    }, body)

    local sourceLabel = win:_new("TextLabel", {
        Name = "SourceCaption",
        Size = UDim2.new(1, 0, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_MED,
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

    -- Default icon for pop-out floats / placeholders.
    local fallbackIcon: Instance? = nil
    local fallbackIconIsText = false

    card._page = body
    card._options = body
    card._frame = frame
    card.frame = frame
    card._header = header
    card._titleLabel = titleLabel
    card._body = body
    card._frameStroke = frameStroke
    card._sourceLabel = sourceLabel
    card._favorite = opts.Favorited == true
    card._iconObj = iconObj
    card._iconIsText = iconIsText
    card._headerHeight = 74 + (descShown and 17 or 0)

    -- Stroke paint -----------------------------------------------------------------
    local function paintStroke(animate: boolean?)
        if card._destroyed then
            return
        end
        local t = Library._theme
        local col: Color3
        local transparency: number
        if card._enabled then
            col = t.Accent
            transparency = math.clamp((t.StrokeTransparency or 0.55) + 0.10, 0.35, 0.75)
        else
            local base = t.StrokeTransparency or 0.55
            col = t.Stroke
            transparency = card._hovered and math.max(0, base - 0.15) or base
        end
        if animate == true then
            Library:_tween(frameStroke, "cardStroke", TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                Color = col,
                Transparency = transparency,
            })
        else
            Library:_cancelTween(frameStroke, "cardStroke")
            frameStroke.Color = col
            frameStroke.Transparency = transparency
        end
    end
    card._paintStroke = paintStroke
    paintStroke(false)

    local function paintTitle()
        local t = Library._theme
        if card._locked then
            titleLabel.TextColor3 = t.TextDim or t.SubText
        elseif card._risky then
            titleLabel.TextColor3 = t.Danger
        else
            titleLabel.TextColor3 = t.Text
        end
        if iconObj then
            paintIcon(iconObj, iconIsText, t.Accent)
        end
    end
    paintTitle()

    local function refreshReveal()
        if card._paintStar then
            card._paintStar()
        end
        if card._paintPop then
            card._paintPop()
        end
    end
    -- _favorite is assigned after the star block was built, so paint once with it set.
    refreshReveal()

    frame.MouseEnter:Connect(function()
        if card._hovered or card._destroyed then
            return
        end
        card._hovered = true
        paintStroke(true)
        refreshReveal()
    end)
    frame.MouseLeave:Connect(function()
        if not card._hovered or card._destroyed then
            return
        end
        card._hovered = false
        paintStroke(true)
        refreshReveal()
    end)

    win:_listen(function()
        if not card._destroyed then
            paintStroke(false)
            paintTitle()
            if card._paintCollapse then
                card._paintCollapse()
            end
            if card._paintMax then
                card._paintMax()
            end
            refreshReveal()
        end
    end)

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

    -- Placeholder shown in the home grid while the card floats ----------------------
    local placeholder = win:_new("Frame", {
        Name = "FloatingSlot",
        Size = UDim2.fromOffset(100, CARD_PLACEHOLDER_HEIGHT),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 4,
    }, sub._layout.layer)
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
        FontFace = FONT_MED,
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

    -- Header/body measurement tracking ----------------------------------------------
    local function onHeaderResized()
        if card._destroyed then
            return
        end
        local h = header.AbsoluteSize.Y
        if h < 1 then
            return
        end
        if math.abs(h - card._headerHeight) > 0.25 then
            card._headerHeight = h
            if not card._floating then
                body.Position = UDim2.fromOffset(0, h)
            end
            if card._floating then
                if card._panel then
                    card._panel:_syncSize(true)
                end
            elseif card._collapsed then
                if card._layout then
                    card._layout:ScheduleRelayout()
                end
            else
                card:_refreshHeight()
            end
        end
    end
    header:GetPropertyChangedSignal("AbsoluteSize"):Connect(onHeaderResized)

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
        layout:ShowIndicator(localPos.X + grabOffset.X + 1, localPos.Y + card.frame.AbsoluteSize.Y / 2)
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
    local headerH = self._headerHeight or CARD_HEADER_HEIGHT
    if self._collapsed then
        return headerH
    end
    return headerH + math.max(0, self._bodyHeight)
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
    if self._panel and self._panel._paintCollapseBtn then
        self._panel._paintCollapseBtn()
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
                -- Delayed re-fit: once the clipped body is gone the card snaps to
                -- the measured header while the frame height tween has settled.
                if self._layout and not self._floating then
                    self._layout:ScheduleRelayout()
                elseif self._panel then
                    self._panel:_syncSize(false)
                end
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
        if self._paintPop then
            self._paintPop()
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
        self.frame.BackgroundTransparency = SURFACE_TRANSPARENCY
        if self._frameStroke then
            self._frameStroke.Enabled = true
        end
        if self._paintStroke then
            self._paintStroke(false)
        end
        if self._header then
            self._header.Visible = true
        end
        self._body.Position = UDim2.fromOffset(0, self._headerHeight or CARD_HEADER_HEIGHT)
        self._body.Visible = not self._collapsed
        if self._popBtn then
            self._popBtn.Visible = true
        end
        if self._paintPop then
            self._paintPop()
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

function ModuleCard:IsMaximized(): boolean
    return self._maximized == true
end

function ModuleCard:SetMaximized(state: boolean, silent: boolean?): ()
    if self._destroyed then
        return
    end
    state = state == true
    if self._maximized == state then
        return
    end
    self._maximized = state
    if self._paintMax then
        self._paintMax()
    end
    if not self._floating and self._layout then
        self._layout:Relayout(true)
    end
    if not silent then
        self._win:_notifyChanged()
    end
end

function ModuleCard:ToggleMaximized(): ()
    self:SetMaximized(not self._maximized)
end

function ModuleCard:Maximize(): ()
    self:SetMaximized(true)
end

function ModuleCard:Restore(): ()
    self:SetMaximized(false)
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
    if self._frameStroke then
        Library:_cancelTween(self._frameStroke, "cardStroke")
    end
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
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.TextMuted,
        ScrollBarImageTransparency = 0.4,
        ClipsDescendants = true,
        Active = true,
        Visible = false,
        ZIndex = 5,
    }, tab._subHolder)
    win:_bind(page, "ScrollBarImageColor3", "TextMuted")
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
    if self._destroyed then
        return
    end
    self._destroyed = true
    local win = self._win
    local tab = self._tab
    for i = #self._cards, 1, -1 do
        local card = self._cards[i]
        self._cards[i] = nil
        if card and type(card.Destroy) == "function" then
            card:Destroy()
        end
    end
    if self._pill then
        self._pill:Destroy()
        self._pill = nil
    end
    if win and type(win._subsById) == "table" then
        win._subsById[self.ID] = nil
    end
    if tab then
        for i = #tab._subs, 1, -1 do
            if tab._subs[i] == self then
                table.remove(tab._subs, i)
            end
        end
        if tab._activeSub == self then
            tab._activeSub = nil
        end
        if tab._defaultSub == self then
            tab._defaultSub = nil
        end
        if tab._implicitCard ~= nil and tab._implicitCard._destroyed then
            tab._implicitCard = nil
        end
        if not tab._destroyed then
            if tab._activeSub == nil and #tab._subs > 0 then
                tab:_selectSub(tab._subs[1], true)
            end
            tab:_refreshStrip()
            if win then
                if win.ActiveTab == tab then
                    win:_updateHeader()
                    if type(win._updateTabCaption) == "function" then
                        win:_updateTabCaption()
                    end
                end
            end
        end
    end
    if self._page then
        self._page:Destroy()
        self._page = nil
    end
end

--==================================================================================
-- Tab construction — sidebar entry, sub-tab strip, page holder
--==================================================================================

-- Sidebar tabs created without an explicit icon (for example Rayfield-style
-- CreateTab("Pets")) get a readable default instead of the generic circle.
local TAB_ICON_FALLBACKS: { [string]: string } = {
    main = "home",
    home = "home",
    dashboard = "home",
    shops = "circle-dollar-sign",
    shop = "circle-dollar-sign",
    store = "circle-dollar-sign",
    pets = "cat",
    pet = "cat",
    eggs = "egg",
    egg = "egg",
    automation = "bot",
    auto = "bot",
    farm = "bot",
    loadouts = "save",
    loadout = "save",
    plants = "leaf",
    plant = "leaf",
    garden = "leaf",
    inventory = "box",
    items = "box",
    event = "gift",
    events = "gift",
    trader = "handshake",
    trade = "handshake",
    trading = "handshake",
    shaders = "sparkles",
    shader = "sparkles",
    visuals = "sparkles",
    misc = "code",
    miscellaneous = "code",
    other = "code",
    settings = "settings",
    config = "settings",
    favorites = "star",
}

local function resolveTabIcon(name: string, icon: any?): any
    if type(icon) == "string" and icon ~= "" then
        return icon
    end
    if icon ~= nil and type(icon) ~= "string" then
        return icon
    end
    local key = tostring(name or ""):lower():match("^%s*(.-)%s*$") or ""
    if TAB_ICON_FALLBACKS[key] then
        return TAB_ICON_FALLBACKS[key]
    end
    for token, mapped in pairs(TAB_ICON_FALLBACKS) do
        if #token >= 4 and key:find(token, 1, true) then
            return mapped
        end
    end
    return "circle"
end

createTab = function(win: any, name: string, icon: any, opts: any?): any
    opts = opts or {}
    local lib = Library
    local theme = lib._theme
    local isUser = opts.UserTab ~= false
    local resolvedIcon = resolveTabIcon(name, icon)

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
    -- Oasis Tab.lua sub-tab bar: Padding(0, 2, 0, 2), horizontal list gap 4.
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 2),
        PaddingRight = UDim.new(0, 2),
        PaddingTop = UDim.new(0, 0),
        PaddingBottom = UDim.new(0, 0),
    }, strip)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        Padding = UDim.new(0, 4),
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
        Icon = resolvedIcon,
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

    -- Sidebar entry: Oasis tab row — 30px, r7, Elevated wash, icon at x12,
    -- 13px Medium label at x36.
    local btn = win:_new("TextButton", {
        Name = "Tab_" .. tab.ID,
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = win:_order(win._tabsScroll),
        ZIndex = 4,
    }, win._tabsScroll)
    win:_corner(btn, 7)
    tab._section = win._currentSection

    local iconSize = 15
    local iconObj, iconIsText = createIcon(win, btn, resolvedIcon, iconSize, {
        Position = UDim2.fromOffset(12, 7.5),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = 5,
    })
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(36, 0),
        Size = UDim2.new(1, -44, 1, 0),
        BackgroundTransparency = 1,
        Text = name,
        FontFace = FONT_MED,
        TextSize = 13,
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
        iconObj.Position = UDim2.fromOffset(12.5, 12.5)
    end

    tab._paintSidebar = function(hovered: boolean?)
        if tab._destroyed or not btn.Parent then
            return
        end
        local t = lib._theme
        local active = win._mode == "tab" and win.ActiveTab == tab
        local hover = hovered == true or tab._hovered
        btn.BackgroundColor3 = t.Elevated
        btn.BackgroundTransparency = active and ELEVATED_TRANSPARENCY or (hover and 0.60 or 1)
        local dim = t.TextDim or t.SubText
        local muted = t.TextMuted or t.SubText
        if active then
            paintIcon(iconObj, iconIsText, t.Accent)
        else
            paintIcon(iconObj, iconIsText, hover and dim or muted)
        end
        label.TextColor3 = (active or hover) and t.Text or dim
        label.FontFace = FONT_MED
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
    local offset = show and SUBTAB_PAGE_OFFSET or 0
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
        sub._page.Position = UDim2.fromOffset(0, 10)
        Library:_tween(sub._page, "subSelect", TweenInfo.new(MOTION.PageFade, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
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
    if sub._pillLabel then
        sub._pillLabel.Text = clean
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
    -- Oasis sub-tab chip: 26px tall, r6, auto width, 11px side padding
    -- (9px on the icon side), 6 gap.
    local hasIcon = sub.Icon ~= nil and sub.Icon ~= ""
    local pill = win:_new("TextButton", {
        Name = "Pill_" .. sub.ID,
        Size = UDim2.new(0, 0, 0, 26),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = table.find(self._subs, sub) or #self._subs,
        ZIndex = 7,
    }, strip)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, hasIcon and 9 or 11),
        PaddingRight = UDim.new(0, 11),
    }, pill)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 6),
    }, pill)
    win:_corner(pill, R_CHIP)
    local pillStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, pill)

    local iconObj: Instance? = nil
    local iconIsText = false
    if hasIcon then
        local o, isText = createIcon(win, pill, sub.Icon, 13, {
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
        FontFace = FONT_MED,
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
    sub._pillStroke = pillStroke
    sub._pillHovered = false
    sub._pillTween = nil
    sub._pillStrokeTween = nil

    sub._paintPill = function(animate: boolean?)
        if self._destroyed or sub._destroyed or not pill.Parent then
            return
        end
        local t = Library._theme
        local active = self._activeSub == sub
        local hover = sub._pillHovered == true
        local dim = t.TextDim or t.SubText
        local muted = t.TextMuted or t.SubText
        local bg = t.Elevated
        local bgTrans = if active then ELEVATED_TRANSPARENCY else (if hover then 0.60 else 1)
        local strokeColor = if active then t.Accent else t.Stroke
        local strokeTrans = if active then 0.55 else 1
        -- Oasis Tab.lua chip label: Text when selected, TextDim on hover, TextMuted otherwise.
        local labelColor = if active then t.Text elseif hover then dim else muted
        -- Oasis chip icon: Accent when selected, TextMuted otherwise (no hover swap).
        local iconColor = if active then t.Accent else muted

        label.TextColor3 = labelColor
        if iconObj then
            paintIcon(iconObj, iconIsText, iconColor)
        end
        if sub._pillTween then
            pcall(function()
                sub._pillTween:Cancel()
            end)
            sub._pillTween = nil
        end
        if sub._pillStrokeTween then
            pcall(function()
                sub._pillStrokeTween:Cancel()
            end)
            sub._pillStrokeTween = nil
        end
        if animate == true then
            local info = TweenInfo.new(MOTION.SubTab, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            local tw = TweenService:Create(pill, info, {
                BackgroundColor3 = bg,
                BackgroundTransparency = bgTrans,
            })
            tw:Play()
            sub._pillTween = tw
            local st = TweenService:Create(pillStroke, info, {
                Color = strokeColor,
                Transparency = strokeTrans,
            })
            st:Play()
            sub._pillStrokeTween = st
        else
            pill.BackgroundColor3 = bg
            pill.BackgroundTransparency = bgTrans
            pillStroke.Color = strokeColor
            pillStroke.Transparency = strokeTrans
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
        sub._paintPill(true)
    end))
    win._maid:Add(pill.MouseLeave:Connect(function()
        sub._pillHovered = false
        sub._paintPill(true)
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

-- Public sub-tab selection (Stage V4): accepts a SubTab handle, its display
-- name, or a 1-based index. Returns the Tab for chaining; unknown targets are
-- ignored so stale handles cannot switch a destroyed page.
function Tab:SelectSubTab(target: any, silent: boolean?): any
    if self._destroyed or self._win.Destroyed then
        return self
    end
    local found: any = nil
    if type(target) == "table" then
        for _, sub in ipairs(self._subs) do
            if sub == target then
                found = sub
                break
            end
        end
    elseif type(target) == "number" then
        found = self._subs[target]
    elseif type(target) == "string" then
        local wanted = target:lower()
        for _, sub in ipairs(self._subs) do
            if tostring(sub.Name or ""):lower() == wanted then
                found = sub
                break
            end
        end
    end
    if found == nil or found._destroyed then
        return self
    end
    self:_selectSub(found, silent == true)
    return self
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

local function removeTableRef(list: any, item: any)
    if type(list) ~= "table" then
        return
    end
    for i = #list, 1, -1 do
        if list[i] == item then
            table.remove(list, i)
        end
    end
end

function Tab:Destroy(): ()
    if self._destroyed then
        return
    end
    self._destroyed = true
    local win = self._win
    local subs = self._subs
    self._subs = {}
    for i = #subs, 1, -1 do
        local sub = subs[i]
        if sub then
            sub:Destroy()
        end
    end
    if self._sidebarButton then
        self._sidebarButton:Destroy()
        self._sidebarButton = nil
    end
    if self._page then
        self._page:Destroy()
        self._page = nil
    end
    if win then
        removeTableRef(win._tabs, self)
        removeTableRef(win._allTabs, self)
        removeTableRef(win.Tabs, self)
        if type(win._tabById) == "table" then
            win._tabById[self.ID] = nil
        end
        if win._firstTab == self then
            win._firstTab = nil
            for _, candidate in ipairs(win._tabs) do
                if candidate._isUserTab and not candidate._destroyed then
                    win._firstTab = candidate
                    break
                end
            end
        end
        if win._settingsTab == self then
            win._settingsTab = nil
        end
        if not win.Destroyed then
            if win.ActiveTab == self then
                local replacement = nil
                for _, candidate in ipairs(win._tabs) do
                    if not candidate._destroyed and candidate._isUserTab then
                        replacement = candidate
                        break
                    end
                end
                if replacement == nil then
                    for _, candidate in ipairs(win._tabs) do
                        if not candidate._destroyed then
                            replacement = candidate
                            break
                        end
                    end
                end
                win.ActiveTab = nil
                if replacement ~= nil and type(win._showTab) == "function" then
                    win:_showTab(replacement)
                else
                    if type(win._updateHeader) == "function" then
                        win:_updateHeader()
                    end
                    if type(win._updateTabCaption) == "function" then
                        win:_updateTabCaption()
                    end
                end
            end
            if type(win._refreshSidebarFilter) == "function" then
                win:_refreshSidebarFilter()
            end
            if type(win._applySidebarFilter) == "function" then
                win:_applySidebarFilter(win._tabsFilter or "")
            end
            if type(win._updateNavIndicator) == "function" then
                win:_updateNavIndicator(true)
            end
            if type(win._invalidateSearchIndex) == "function" then
                win:_invalidateSearchIndex()
            end
            if not win._loadingConfig and type(win._notifyChanged) == "function" then
                win:_notifyChanged()
            end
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

-- Oasis Panel: default 260x320, min resize 180x120, collapse settles at the
-- 34px header strip. Width comes from FLOAT_WIDTH in the shared constants.
local FLOAT_DEFAULT_HEIGHT = 320
local FLOAT_MIN_HEIGHT = 120
local FLOAT_MAX_MARGIN = 10
local EASE_FLOAT = TweenInfo.new(MOTION.Float, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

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
        Size = UDim2.fromOffset(initW, FLOAT_DEFAULT_HEIGHT),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = math.min(theme.WindowTransparency or 0, 0.15),
        BorderSizePixel = 0,
        Active = true,
        ZIndex = z,
        Visible = true,
    }, win._floatLayer)
    win:_corner(panel, R_PANEL)
    Library:_bindTheme(panel, "BackgroundColor3", "Background", panelMaid)
    Library:_listenTheme(panelMaid, function(t)
        panel.BackgroundTransparency = math.min(t.WindowTransparency or 0, 0.15)
    end)
    local stroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency or 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, panel)
    Library:_bindTheme(stroke, "Color", "Stroke", panelMaid)
    Library:_bindTheme(stroke, "Transparency", "StrokeTransparency", panelMaid)

    local header = win:_new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, FLOAT_HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Active = true,
        BorderSizePixel = 0,
        ZIndex = z + 1,
    }, panel)

    local headerIcon, headerIconIsText = createIcon(win, header, card._icon or "package", 15, {
        Position = UDim2.fromOffset(12, (FLOAT_HEADER_HEIGHT - 15) / 2),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = z + 2,
    })
    paintIcon(headerIcon, headerIconIsText, theme.Accent)

    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(34, 0),
        Size = UDim2.new(1, -118, 0, FLOAT_HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Text = card.Title,
        FontFace = FONT_BOLD,
        TextSize = 13,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = z + 2,
    }, header)
    Library:_bindTheme(titleLabel, "TextColor3", "Text", panelMaid)

    -- Header actions: 22x22 r5 buttons, 12px icons, gap 2, anchored 8px from right.
    local actions = win:_new("Frame", {
        Name = "Actions",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0, FLOAT_HEADER_HEIGHT / 2),
        Size = UDim2.fromOffset(0, 22),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = z + 2,
    }, header)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Padding = UDim.new(0, 2),
    }, actions)

    local self: any
    local maxObjRef: any = nil
    local function makeActionButton(iconKey: string, order: number, onClick: any): (TextButton, Instance, boolean)
        local btn = win:_new("TextButton", {
            Size = UDim2.fromOffset(22, 22),
            LayoutOrder = order,
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = z + 3,
        }, actions)
        win:_corner(btn, 5)
        local obj, isText = createIcon(win, btn, iconKey, 12, {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            ZIndex = z + 4,
        })
        paintIcon(obj, isText, theme.TextDim or theme.SubText)
        btn.MouseEnter:Connect(function()
            btn.BackgroundTransparency = 0.30
            paintIcon(obj, isText, themeColor("Text"))
        end)
        btn.MouseLeave:Connect(function()
            btn.BackgroundTransparency = 1
            if obj == maxObjRef and self and self._maximized then
                paintIcon(obj, isText, themeColor("Accent"))
            else
                paintIcon(obj, isText, Library._theme.TextDim or Library._theme.SubText)
            end
        end)
        btn.MouseButton1Click:Connect(function()
            if not panel.Parent then
                return
            end
            onClick()
        end)
        return btn, obj, isText
    end

    local collapseBtn: TextButton? = nil
    local collapseObj: Instance? = nil
    local collapseIsText = false
    if card._collapsible ~= false then
        collapseBtn, collapseObj, collapseIsText = makeActionButton("chevron-up", 1, function()
            card:SetCollapsed(not card._collapsed)
        end)
    end
    local maxBtn, maxObj, maxIsText = makeActionButton("maximize", 2, function()
        self:ToggleMaximized()
    end)
    maxObjRef = maxObj
    local dockBtn, dockIcon, dockIsText = makeActionButton("home", 3, function()
        win._floatingPos[card.ID] = { X = panel.Position.X.Offset, Y = panel.Position.Y.Offset, W = self._width }
        card:SetFloating(false)
    end)

    -- Fading hairline divider at y34, inset 10px each side.
    local hairline = win:_new("Frame", {
        Position = UDim2.fromOffset(10, FLOAT_HEADER_HEIGHT),
        Size = UDim2.new(1, -20, 0, 1),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = z + 2,
    }, panel)
    Library:_bindTheme(hairline, "BackgroundColor3", "Divider", panelMaid)
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.65),
            NumberSequenceKeypoint.new(0.5, 0),
            NumberSequenceKeypoint.new(1, 0.65),
        }),
    }, hairline)

    -- Resize grip: 14x14, six 2px dots in the bottom-right corner.
    local grip = win:_new("TextButton", {
        Name = "ResizeGrip",
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -2, 1, -2),
        Size = UDim2.fromOffset(FLOAT_GRIP, FLOAT_GRIP),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = z + 3,
    }, panel)
    local dotOffsets = {
        Vector2.new(10, 2),
        Vector2.new(6, 6), Vector2.new(10, 6),
        Vector2.new(2, 10), Vector2.new(6, 10), Vector2.new(10, 10),
    }
    local gripDots: { Frame } = {}
    for _, off in ipairs(dotOffsets) do
        local dot = win:_new("Frame", {
            Position = UDim2.fromOffset(off.X, off.Y),
            Size = UDim2.fromOffset(2, 2),
            BackgroundColor3 = theme.TextMuted or theme.SubText,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            ZIndex = z + 4,
        }, grip)
        Library:_bindTheme(dot, "BackgroundColor3", "TextMuted", panelMaid)
        gripDots[#gripDots + 1] = dot
    end

    -- Body: starts at y35, padding 10 top / 12 right / 12 bottom / 12 left, gap 9.
    local body = win:_new("ScrollingFrame", {
        Name = "Body",
        Position = UDim2.fromOffset(0, FLOAT_HEADER_HEIGHT + 1),
        Size = UDim2.new(1, 0, 0, 0),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.Accent,
        ScrollBarImageTransparency = 0.35,
        VerticalScrollBarInset = Enum.ScrollBarInset.None,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = z + 1,
    }, panel)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, FLOAT_PAD),
        PaddingRight = UDim.new(0, 12),
        PaddingBottom = UDim.new(0, 12),
        PaddingLeft = UDim.new(0, 12),
    }, body)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, CARD_OPTIONS_GAP),
    }, body)

    self = setmetatable({
        _win = win,
        _card = card,
        _panel = panel,
        _header = header,
        _titleLabel = titleLabel,
        _icon = headerIcon,
        _iconIsText = headerIconIsText,
        _actions = actions,
        _dockBtn = dockBtn,
        _maxBtn = maxBtn,
        _maxObj = maxObj,
        _maxIsText = maxIsText,
        _maximized = false,
        _restore = nil,
        _fixedHeight = nil,
        _collapseBtn = collapseBtn,
        _collapseObj = collapseObj,
        _collapseIsText = collapseIsText,
        _body = body,
        _stroke = stroke,
        _hairline = hairline,
        _grip = grip,
        _gripDots = gripDots,
        _z = z,
        _width = initW,
        _height = nil,
        _posTween = nil,
        _sizeTween = nil,
        _destroyed = false,
        _maid = panelMaid,
    }, FloatingPanel)

    function self._paintCollapseBtn()
        if not collapseObj then
            return
        end
        local collapsed = card._collapsed == true
        if collapseIsText then
            collapseObj.Text = collapsed and "+" or "−"
        else
            local asset = Library:_asset(collapsed and "chevron-down" or "chevron-up")
            if asset then
                collapseObj.Image = asset
            end
        end
    end
    self._paintCollapseBtn()

    function self._paintMaxBtn()
        if not maxObj then
            return
        end
        local on = self._maximized == true
        if maxIsText then
            maxObj.Text = on and "-" or "+"
        else
            local asset = Library:_asset(on and "restore" or "maximize")
            if asset then
                maxObj.Image = asset
            end
        end
        paintIcon(maxObj, maxIsText, on and themeColor("Accent") or (Library._theme.TextDim or Library._theme.SubText))
    end
    self._paintMaxBtn()

    Library:_listenTheme(panelMaid, function(t)
        paintIcon(headerIcon, headerIconIsText, t.Accent)
        if collapseObj then
            paintIcon(collapseObj, collapseIsText, t.TextDim or t.SubText)
        end
        if maxObj then
            paintIcon(maxObj, maxIsText, self._maximized and t.Accent or (t.TextDim or t.SubText))
        end
    end)

    -- Position: stored config wins, else a cascaded spot near the top-right.
    local px, py
    if type(storedPos) == "table" and tonumber(storedPos.X) and tonumber(storedPos.Y) then
        px, py = tonumber(storedPos.X), tonumber(storedPos.Y)
    elseif type(win._floatingPos[card.ID]) == "table" then
        px, py = win._floatingPos[card.ID].X, win._floatingPos[card.ID].Y
    else
        local count = 0
        for _ in pairs(win._panels) do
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
    local resizeStartH = FLOAT_DEFAULT_HEIGHT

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
            local startY = panel.Position.Y.Offset
            local maxW = math.max(120, math.min(FLOAT_MAX_WIDTH, viewport.X - FLOAT_EDGE - startX))
            local minW = math.min(FLOAT_MIN_WIDTH, maxW)
            local dx = input.Position.X - resizeStartPos.X
            local dy = input.Position.Y - resizeStartPos.Y
            local nw = math.clamp(resizeStartW + dx, minW, maxW)
            local maxH = math.max(FLOAT_MIN_HEIGHT, viewport.Y - startY)
            local nh = math.clamp(resizeStartH + dy, FLOAT_MIN_HEIGHT, maxH)
            if math.abs(nw - self._width) > 0.25 or math.abs(nh - (self._height or 0)) > 0.25 then
                self._width = nw
                self._height = nh
                self._fixedHeight = nh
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
        if self._destroyed or self._maximized then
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
        if self._destroyed or self._maximized then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            resizing = true
            self:Focus()
            resizeStartPos = Vector2.new(input.Position.X, input.Position.Y)
            resizeStartW = self._width
            resizeStartH = panel.AbsoluteSize.Y
            if resizeStartH <= 0 then
                resizeStartH = FLOAT_DEFAULT_HEIGHT
            end
            refreshViewport()
            win._pointer:Begin(grip, { Changed = onPanelPointer, Ended = onPanelPointerEnded, Origin = grip })
        end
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
    if self._hairline then
        self._hairline.ZIndex = z + 2
    end
    if self._icon then
        self._icon.ZIndex = z + 2
    end
    self._titleLabel.ZIndex = z + 2
    if self._actions then
        self._actions.ZIndex = z + 2
    end
    if self._collapseBtn then
        self._collapseBtn.ZIndex = z + 3
    end
    if self._collapseObj then
        self._collapseObj.ZIndex = z + 4
    end
    self._dockBtn.ZIndex = z + 3
    if self._maxBtn then
        self._maxBtn.ZIndex = z + 3
        for _, child in ipairs(self._maxBtn:GetChildren()) do
            if child:IsA("GuiObject") then
                child.ZIndex = z + 4
            end
        end
    end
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
        h = FLOAT_DEFAULT_HEIGHT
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
    if self._destroyed or not self._panel or self._maximized then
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
    local panel = self._panel
    local viewport = panelViewport(self._win)
    local maximized = self._maximized == true
    local targetH
    if card._collapsed then
        targetH = FLOAT_HEADER_HEIGHT
    elseif maximized then
        local m = FLOAT_MAX_MARGIN
        self._width = math.max(120, viewport.X - m * 2)
        targetH = math.max(FLOAT_MIN_HEIGHT, viewport.Y - m * 2)
    else
        local contentH = FLOAT_HEADER_HEIGHT + 1 + FLOAT_PAD + bodyH + 12
        if self._fixedHeight then
            targetH = math.max(FLOAT_MIN_HEIGHT, self._fixedHeight)
        else
            local floorH = math.max(FLOAT_MIN_HEIGHT, self._height or FLOAT_DEFAULT_HEIGHT)
            targetH = math.max(contentH, floorH)
        end
    end
    local w = math.min(self._width, math.max(120, viewport.X))
    local target = UDim2.fromOffset(w, targetH)
    if maximized then
        local m = FLOAT_MAX_MARGIN
        panel.Position = UDim2.fromOffset(math.min(m, math.max(0, (viewport.X - w) / 2)), m)
    else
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
    end
    if self._body then
        local bodyHeight = math.max(0, targetH - FLOAT_HEADER_HEIGHT - 1)
        self._body.Size = UDim2.new(1, 0, 0, bodyHeight)
    end
    if self._grip then
        self._grip.Visible = not maximized
    end
    if animate then
        if self._sizeTween then
            pcall(function() self._sizeTween:Cancel() end)
        end
        self._sizeTween = TweenService:Create(panel, EASE_FLOAT, { Size = target })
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
    if self._maximized then
        return self._width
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

function FloatingPanel:SetSize(width: number?, height: number?, animate: boolean?): Vector2
    if self._destroyed or not self._panel then
        return Vector2.zero
    end
    if self._maximized then
        self:SetMaximized(false, false)
    end
    local viewport = panelViewport(self._win)
    local maxW = math.max(120, math.min(FLOAT_MAX_WIDTH, viewport.X - FLOAT_EDGE * 2))
    local minW = math.min(FLOAT_MIN_WIDTH, maxW)
    local w = math.clamp(tonumber(width) or self._width, minW, maxW)
    self._width = w
    if height ~= nil then
        local maxH = math.max(FLOAT_MIN_HEIGHT, viewport.Y)
        self._fixedHeight = math.clamp(tonumber(height) or FLOAT_DEFAULT_HEIGHT, FLOAT_MIN_HEIGHT, maxH)
        self._height = self._fixedHeight
    else
        self._fixedHeight = nil
    end
    local panel = self._panel
    local x = math.clamp(panel.Position.X.Offset, 0, math.max(0, viewport.X - w))
    panel.Position = UDim2.fromOffset(x, panel.Position.Y.Offset)
    self:_syncSize(animate == true)
    self:_storePos()
    return Vector2.new(self._width, panel.AbsoluteSize.Y)
end

function FloatingPanel:IsMaximized(): boolean
    return self._maximized == true
end

function FloatingPanel:SetMaximized(state: boolean, animate: boolean?): ()
    if self._destroyed or not self._panel then
        return
    end
    state = state == true
    if self._maximized == state then
        return
    end
    local win = self._win
    local panel = self._panel
    if state then
        if self._card and self._card._collapsed then
            self._card:SetCollapsed(false)
        end
        self._restore = {
            X = panel.Position.X.Offset,
            Y = panel.Position.Y.Offset,
            W = self._width,
            H = panel.AbsoluteSize.Y > 0 and panel.AbsoluteSize.Y or (self._height or FLOAT_DEFAULT_HEIGHT),
            Fixed = self._fixedHeight,
        }
        self._maximized = true
        if self._posTween then
            pcall(function() self._posTween:Cancel() end)
            self._posTween = nil
        end
        self._paintMaxBtn()
        self:_syncSize(animate == true)
    else
        local r = self._restore or {
            X = panel.Position.X.Offset,
            Y = panel.Position.Y.Offset,
            W = FLOAT_WIDTH,
            H = FLOAT_DEFAULT_HEIGHT,
            Fixed = nil,
        }
        self._maximized = false
        self._restore = nil
        local viewport = panelViewport(win)
        local maxW = math.max(120, viewport.X)
        self._width = math.clamp(tonumber(r.W) or FLOAT_WIDTH, math.min(FLOAT_MIN_WIDTH, maxW), math.max(FLOAT_MIN_WIDTH, math.min(FLOAT_MAX_WIDTH, maxW)))
        self._height = tonumber(r.H) or FLOAT_DEFAULT_HEIGHT
        self._fixedHeight = r.Fixed
        local x = math.clamp(tonumber(r.X) or 0, 0, math.max(0, viewport.X - self._width))
        local y = math.clamp(tonumber(r.Y) or 0, 0, math.max(0, viewport.Y - 40))
        if self._posTween then
            pcall(function() self._posTween:Cancel() end)
            self._posTween = nil
        end
        panel.Position = UDim2.fromOffset(x, y)
        win._floatingPos[self._card.ID] = { X = x, Y = y, W = self._width }
        self._paintMaxBtn()
        self:_syncSize(animate == true)
    end
    win:_notifyChanged()
end

function FloatingPanel:ToggleMaximized(): ()
    self:SetMaximized(not self._maximized)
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
    if self._maximized then
        return self:GetPosition()
    end
    local panel = self._panel
    local viewport = panelViewport(self._win)
    local w = self._width
    local h = panel.AbsoluteSize.Y
    if h <= 0 then
        h = FLOAT_DEFAULT_HEIGHT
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
    if self._maximized then
        self:_syncSize(animate == true)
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

-- Runs an element builder with win._maid forwarding into a private scope maid.
-- The returned element owns that scope and destroys it on element Destroy()
-- (Stage 9 / V4 P0): connections, theme bindings, theme listeners and tooltip
-- hooks no longer pile up in win._maid for the lifetime of the window.
function runScopedElementBuild(win: any, builder: any, ...: any): any
    local baseMaid = type(win) == "table" and win._maid or nil
    if baseMaid == nil then
        return builder(...)
    end
    local prev = baseMaid._capture
    local scope = Maid.new()
    baseMaid._capture = scope
    local ok, result = pcall(builder, ...)
    baseMaid._capture = prev
    if not ok then
        scope:Destroy()
        error(result, 0)
    end
    if type(result) == "table" then
        if result._scopeMaid == nil then
            result._scopeMaid = scope
        else
            scope:Destroy()
        end
    else
        scope:Destroy()
    end
    return result
end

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
            return runScopedElementBuild(win, Elements[kind], win, card, ...)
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

-- Oasis-style element row shell: transparent frame (no fill, no stroke). The
-- title sits left and the control right; fixed height keeps the module card's
-- auto-Y body sizing unchanged.
local function makeCard(win: any, tab: any, height: number, parentOverride: Instance?)
    local parent = parentOverride or tab._page
    local card = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = win:_order(tab._page),
        ClipsDescendants = false,
        ZIndex = 6,
    }, parent)
    return card, nil
end

local function makeNameLabel(win: any, card: Instance, text: string, widthOffset: number?, headerHeight: number?)
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = headerHeight and UDim2.new(1, -(widthOffset or 0), 0, headerHeight) or UDim2.new(1, -(widthOffset or 0), 1, 0),
        BackgroundTransparency = 1,
        Text = text,
        FontFace = FONT_MED,
        TextSize = 12,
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
        win:_corner(veil, R_CHIP)
        win:_bind(veil, "BackgroundColor3", "Surface")
        el._veil = veil
    end

    if container and el._descriptionEnabled ~= false then
        local descLabel = win:_new("TextLabel", {
            Name = "Description",
            Position = UDim2.new(0, 0, 0, math.max(0, baseHeight - 4)),
            Size = UDim2.new(1, 0, 0, 16),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT,
            TextSize = 11,
            TextColor3 = themeColor("TextMuted"),
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Visible = false,
            ZIndex = 9,
        }, container)
        win:_bind(descLabel, "TextColor3", "TextMuted")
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
        el._descLabel.Position = UDim2.new(0, 0, 0, math.max(0, baseHeight - 4))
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
        if self.Container then
            removeFromList(tab._decor, self.Container)
        end
        Library:_unregisterFlag(win, self.Flag, self)
        if self._tooltip and type(self._tooltip.Remove) == "function" then
            pcall(self._tooltip.Remove, self._tooltip)
        end
        self._tooltip = nil
        -- Per-element scope maid (Stage 9): disconnect input listeners and
        -- release theme bindings/listeners at element teardown, not window close.
        if self._scopeMaid then
            self._scopeMaid:Destroy()
            self._scopeMaid = nil
        end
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
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, -2, 1, 0),
        BackgroundTransparency = 1,
        Text = string.upper(tostring(name or "Section")),
        FontFace = FONT_BOLD,
        TextSize = TEXT_SIZE.Footer,
        TextColor3 = themeColor("TextMuted"),
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, holder)
    win:_bind(label, "TextColor3", "TextMuted")

    -- Fading hairline trailing the label: measures the text so the rule starts
    -- a fixed 10 px after the last glyph, never runs under it.
    local rule = win:_new("Frame", {
        Position = UDim2.new(0, 60, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.new(0, 0, 0, 1),
        BackgroundColor3 = themeColor("Divider"),
        BorderSizePixel = 0,
        ZIndex = 6,
    }, holder)
    win:_bind(rule, "BackgroundColor3", "Divider")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, rule)
    -- Oasis default card content width: (590 - 10) / 2 - 7 - 2*12 = 259.
    local RULE_FALLBACK = (WINDOW_WIDTH - SIDEBAR_WIDTH - 26 - CARD_GAP) / 2 - 7 - 2 * CARD_PAD_X
    local function layoutRule(text: string)
        local width = 56
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, TEXT_SIZE.Footer, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            width = bounds.X
        end
        -- The rule tracks the live holder width so it fits a two-column module
        -- card as cleanly as the old full-width page.
        local holderW = holder.AbsoluteSize.X
        local maxW = holderW > 32 and holderW or RULE_FALLBACK
        local x = width + 10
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

function Elements.Divider(win, tab, opts: any?)
    local caption = ""
    if type(opts) == "string" then
        caption = opts
    elseif type(opts) == "table" then
        caption = tostring(opts.Caption or opts.Text or opts.Title or opts.Name or "")
    end
    local hasCaption = caption ~= ""
    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, hasCaption and 16 or 7),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local function makeLine(flip: boolean)
        local line = win:_new("Frame", {
            Position = UDim2.new(0, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundColor3 = themeColor("Divider"),
            BorderSizePixel = 0,
            ZIndex = 7,
        }, holder)
        win:_bind(line, "BackgroundColor3", "Divider")
        win:_new("UIGradient", {
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, flip and 0 or 1),
                NumberSequenceKeypoint.new(1, flip and 1 or 0),
            }),
        }, line)
        return line
    end

    if not hasCaption then
        local single = makeLine(false)
        local grad = single:FindFirstChildOfClass("UIGradient")
        if grad then
            grad.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1),
                NumberSequenceKeypoint.new(0.5, 0),
                NumberSequenceKeypoint.new(1, 1),
            })
        end
    else
        local left = makeLine(false)
        local right = makeLine(true)
        local capLabel = win:_new("TextLabel", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = caption,
            FontFace = FONT_BOLD,
            TextSize = TEXT_SIZE.Footer,
            TextColor3 = themeColor("TextMuted"),
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 8,
        }, holder)
        win:_bind(capLabel, "TextColor3", "TextMuted")
        local function layout()
            local capW = 40
            local ok, bounds = pcall(function()
                return TextService:GetTextSize(caption, TEXT_SIZE.Footer, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
            end)
            if ok and bounds and typeof(bounds) == "Vector2" then
                capW = bounds.X
            end
            local holderW = holder.AbsoluteSize.X
            local w = holderW > 0 and holderW or 280
            local gap = 8
            local half = math.floor(w * 0.5)
            local capHalf = math.ceil(capW * 0.5) + gap
            left.Position = UDim2.new(0, 0, 0.5, 0)
            left.Size = UDim2.new(0, math.max(0, half - capHalf), 0, 1)
            right.Position = UDim2.new(0, half + capHalf, 0.5, 0)
            right.Size = UDim2.new(0, math.max(0, w - (half + capHalf)), 0, 1)
        end
        layout()
        win._maid:Add(holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
            if holder.Parent then
                layout()
            end
        end))
    end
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
    -- The 4th arg is the legacy icon; a table carries Oasis Label options.
    local opts = type(icon) == "table" and icon or nil
    if opts then
        icon = opts.Icon
    end
    local textSize = opts and tonumber(opts.Size) or 12
    local rich = not (opts and opts.RichText == false)
    local titleColor = theme.TextDim or theme.SubText
    local valueColor = theme.Text
    if opts then
        if typeof(opts.Color) == "Color3" then
            titleColor = opts.Color
        elseif type(opts.Color) == "string" and typeof(theme[opts.Color]) == "Color3" then
            titleColor = theme[opts.Color]
        end
        if typeof(opts.ValueColor) == "Color3" then
            valueColor = opts.ValueColor
        elseif type(opts.ValueColor) == "string" and typeof(theme[opts.ValueColor]) == "Color3" then
            valueColor = theme[opts.ValueColor]
        end
    end

    local holder = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local textX = 0
    if icon ~= nil then
        local iconObj, isText, tintKey = createIcon(Library, holder, icon, 14, {
            Position = UDim2.new(0, 7, 0, 9),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 7,
        })
        if isText then
            win:_bind(iconObj, "TextColor3", "TextMuted")
        elseif tintKey then
            win:_bind(iconObj, "ImageColor3", tintKey)
        end
        textX = 18
    end

    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(textX, 0),
        Size = UDim2.new(1, -textX, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = tostring(text or ""),
        FontFace = FONT,
        TextSize = textSize,
        TextColor3 = titleColor,
        RichText = rich,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 7,
    }, holder)

    local valueText: string? = opts and opts.Value ~= nil and tostring(opts.Value) or nil
    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.new(0, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = valueText or "",
        FontFace = FONT_BOLD,
        TextSize = textSize,
        TextColor3 = valueColor,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        Visible = valueText ~= nil,
        ZIndex = 7,
    }, holder)

    local current = tostring(text or "")
    local el: any

    local function layout()
        if el and el._destroyed then
            return
        end
        local w = holder.AbsoluteSize.X
        if w <= 0 then
            w = 300
        end
        local reserve = 0
        if valueText and valueText ~= "" then
            local vw = 40
            local ok, bounds = pcall(function()
                return TextService:GetTextSize(valueText, textSize, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
            end)
            if ok and bounds and typeof(bounds) == "Vector2" then
                vw = math.ceil(bounds.X)
            end
            vw = math.min(vw, math.floor(w * 0.6))
            valueLabel.Size = UDim2.new(0, vw, 0, 16)
            valueLabel.Visible = true
            reserve = vw + 8
        else
            valueLabel.Visible = false
        end
        label.Size = UDim2.new(1, -(textX + reserve), 0, 0)
    end

    local function syncHeight()
        if el and el._destroyed then
            return
        end
        local th = math.max(20, math.ceil(label.AbsoluteSize.Y))
        if math.abs(holder.Size.Y.Offset - th) > 0.5 then
            holder.Size = UDim2.new(1, 0, 0, th)
        end
    end

    el = {
        Container = holder,
        Name = tostring(text or "Label"),
        _titleLabel = label,
        Set = function(self, value: any)
            if self._destroyed then
                return
            end
            if type(value) == "table" then
                if value.Title ~= nil then
                    value = value.Title
                elseif value.Text ~= nil then
                    value = value.Text
                end
            end
            local nextText = tostring(value or "")
            local changed = nextText ~= current
            current = nextText
            label.Text = current
            self.Name = current
            if changed then
                fireChange(self, opts, current)
            end
        end,
        Get = function()
            return current
        end,
    }
    layout()
    win._maid:Add(holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
    win._maid:Add(label:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncHeight))
    local result = initElement(el, win, tab, true)
    result.SetValue = function(self, value: any)
        if self._destroyed then
            return self
        end
        valueText = value == nil and "" or tostring(value)
        valueLabel.Text = valueText
        layout()
        return self
    end
    result.SetValueColor = function(self, color: any)
        if self._destroyed then
            return self
        end
        if typeof(color) == "Color3" then
            valueLabel.TextColor3 = color
        elseif type(color) == "string" and typeof(Library._theme[color]) == "Color3" then
            valueLabel.TextColor3 = Library._theme[color]
        end
        return self
    end
    return result
end

-- Oasis paragraph box: padding top 9 / right 10 / bottom 10, left 32 with icon else 10.
-- Oasis paragraph text width: card content 259 minus the box's 10px side pads = 239.
local PARAGRAPH_TEXT_WIDTH = (WINDOW_WIDTH - SIDEBAR_WIDTH - 26 - CARD_GAP) / 2 - 7 - 2 * CARD_PAD_X - 20

local function measureWrapped(text: string, size: number, width: number): number
    if text == "" then
        return 0
    end
    local ok, bounds = pcall(function()
        return TextService:GetTextSize(text, size, FONT_ENUM.FONT, Vector2.new(width, 10000))
    end)
    if ok and bounds and typeof(bounds) == "Vector2" then
        return math.max(16, math.ceil(bounds.Y))
    end
    return 32
end

function Elements.Paragraph(win, tab, opts: any)
    local theme = Library._theme
    opts = opts or {}
    local title = tostring(opts.Title or opts.Name or "")
    local content = tostring(opts.Content or "")
    local hasIcon = opts.Icon ~= nil
    local padTop, padRight, padBottom = 9, 10, 10
    local padLeft = hasIcon and 32 or 10
    local gap = 3
    local titleH = title ~= "" and 17 or 0

    local card = makeCard(win, tab, padTop + titleH + 18 + padBottom)
    card.BackgroundColor3 = theme.Elevated
    card.BackgroundTransparency = 0.35
    win:_corner(card, R_CHIP)
    win:_bind(card, "BackgroundColor3", "Elevated")
    if hasIcon then
        local iconObj, isText, tintKey = createIcon(Library, card, opts.Icon, 14, {
            Position = UDim2.fromOffset(11 + 7, 10 + 7),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 7,
        })
        if isText then
            win:_bind(iconObj, "TextColor3", "Accent")
        elseif tintKey then
            win:_bind(iconObj, "ImageColor3", tintKey)
        end
    end
    local function liveContentWidth(): number
        local w = card.AbsoluteSize.X
        if w > (padLeft + padRight) then
            return w - padLeft - padRight
        end
        return PARAGRAPH_TEXT_WIDTH
    end
    local contentH = measureWrapped(content, 11, liveContentWidth())
    local y = padTop
    -- Title label is always built (hidden while empty) so Rayfield-style
    -- Paragraph:Set({ Title = ..., Content = ... }) can add a title later.
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(padLeft, padTop),
        Size = UDim2.new(1, -(padLeft + padRight), 0, titleH),
        BackgroundTransparency = 1,
        Text = title,
        Visible = title ~= "",
        FontFace = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(titleLabel, "TextColor3", "Text")
    if title ~= "" then
        y += titleH + gap
    end
    local contentLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(padLeft, y),
        Size = UDim2.new(1, -(padLeft + padRight), 0, contentH),
        BackgroundTransparency = 1,
        Text = content,
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = themeColor("TextDim"),
        RichText = true,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 7,
    }, card)
    win:_bind(contentLabel, "TextColor3", "TextDim")

    local descriptionText = ""
    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(padLeft, 0),
        Size = UDim2.new(1, -(padLeft + padRight), 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = themeColor("TextMuted"),
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 7,
    }, card)
    win:_bind(descLabel, "TextColor3", "TextMuted")

    local el: any
    local function layoutParagraph()
        local hasDesc = descriptionText ~= ""
        local hasTitle = titleH > 0
        titleLabel.Visible = hasTitle
        titleLabel.Text = title
        titleLabel.Size = UDim2.new(1, -(padLeft + padRight), 0, titleH)
        contentLabel.Position = UDim2.fromOffset(padLeft, padTop + (hasTitle and (titleH + gap) or 0))
        local bodyH = padTop + titleH + ((hasTitle and contentH > 0) and gap or 0) + contentH + padBottom
        contentLabel.Size = UDim2.new(1, -(padLeft + padRight), 0, contentH)
        descLabel.Visible = hasDesc
        if hasDesc then
            descLabel.Text = descriptionText
            descLabel.Position = UDim2.fromOffset(padLeft, bodyH + 2)
        end
        card.Size = UDim2.new(1, 0, 0, bodyH + (hasDesc and DESCRIPTION_EXTRA or 0))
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
        Set = function(self, value: any)
            if self._destroyed then
                return
            end
            local nextTitle = title
            local nextContent = content
            if type(value) == "table" then
                -- Rayfield compatibility: Paragraph:Set({ Title = ..., Content = ... }).
                if value.Title ~= nil or value.Name ~= nil then
                    nextTitle = tostring(value.Title or value.Name or "")
                end
                if value.Content ~= nil then
                    nextContent = tostring(value.Content or "")
                elseif value.Desc ~= nil then
                    nextContent = tostring(value.Desc or "")
                end
            else
                nextContent = tostring(value or "")
            end
            local changed = nextContent ~= content or nextTitle ~= title
            title = nextTitle
            content = nextContent
            titleH = title ~= "" and 17 or 0
            if title ~= "" then
                self.Name = title
            else
                self.Name = content ~= "" and content:sub(1, 24) or "Paragraph"
            end
            contentH = measureWrapped(content, 11, liveContentWidth())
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
    el.SetContent = function(self, text: any)
        return self:Set(text)
    end
    win._maid:Add(card:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if el._destroyed or not card.Parent then
            return
        end
        local h = measureWrapped(content, 11, liveContentWidth())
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
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(90, 16),
        BackgroundTransparency = 1,
        Text = trendText,
        FontFace = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.Accent,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(130, 18),
        BackgroundTransparency = 1,
        Text = tostring(opts.Value or ""),
        FontFace = FONT_CODE,
        TextSize = 12,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "TextDim")

    -- Value then delta, flush right: measure both strings so the pair reads as
    -- one figure with a delta and never overlaps when the value grows.
    local function measureStatText(text: string, size: number): number
        if text == "" then
            return 0
        end
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, size, FONT_ENUM.FONT_CODE, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return bounds.X
        end
        return 0
    end
    local rowCompact = false
    local function layoutTrend()
        local valueW = measureStatText(valueLabel.Text, 12)
        local trendW = measureStatText(trendLabel.Text, 11)
        local trendBox = trendW > 0 and math.ceil(trendW) or 0
        local gap = trendBox > 0 and 8 or 0
        trendLabel.Visible = trendBox > 0
        trendLabel.Size = UDim2.fromOffset(math.max(1, trendBox), 16)
        local yScale = rowCompact and 0 or 0.5
        local yOffset = rowCompact and 22 or 0
        trendLabel.Position = UDim2.new(1, 0, yScale, yOffset)
        valueLabel.Position = UDim2.new(1, -(trendBox + gap), yScale, yOffset)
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

    local card = makeCard(win, tab, 50)
    local nameLabel = makeNameLabel(win, card, title, 140, 20)

    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.fromOffset(130, 20),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(valueLabel, "TextColor3", "TextDim")

    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 28),
        Size = UDim2.new(1, 0, 0, 6),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, 99)
    win:_bind(track, "BackgroundColor3", "Elevated")

    local customFill = typeof(opts.Color) == "Color3" and opts.Color or nil
    local fill = win:_new("Frame", {
        Size = UDim2.new(percent, 0, 1, 0),
        BackgroundColor3 = customFill or theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(fill, 99)
    if not customFill then
        win:_bind(fill, "BackgroundColor3", "Accent")
    end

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
            Library:_tween(fill, "size", TweenInfo.new(MOTION.Float, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = targetSize })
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
    local nameLabel = makeNameLabel(win, card, title, 56, 24)

    local clearBtn = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 1),
        Size = UDim2.fromOffset(46, 22),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        FontFace = FONT_MED,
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
        FontFace = FONT_MED,
        TextSize = 11,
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
        local fill = clearPressed and t.Elevated:Lerp(t.Shadow, 0.12) or (clearHovered and t.ElevatedHover or t.Elevated)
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
        Position = UDim2.fromOffset(0, 28),
        Size = UDim2.new(1, 0, 0, 140),
        BackgroundColor3 = theme.Background,
        BackgroundTransparency = 0.25,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = theme.Divider,
        ClipsDescendants = true,
        ZIndex = 7,
    }, card)
    win:_corner(logFrame, 6)
    win:_stroke(logFrame, 1)
    win:_bind(logFrame, "BackgroundColor3", "Background")
    win:_bind(logFrame, "ScrollBarImageColor3", "Divider")
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 2),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, logFrame)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 8),
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 10),
    }, logFrame)

    local lines = {}
    local lineOrder = 0
    local VALID_COLOR_KEYS = {
        SubText = true, TextDim = true, Text = true, Accent = true, Danger = true,
        Success = true, Warning = true,
    }
    local COLOR_ALIASES = {
        info = "TextDim", warn = "Warning", warning = "Warning",
        error = "Danger", success = "Success", danger = "Danger",
        accent = "Accent", text = "Text", subtext = "TextDim",
    }
    local function resolveColorKey(colorKey: any): string
        if type(colorKey) ~= "string" then
            return "TextDim"
        end
        if VALID_COLOR_KEYS[colorKey] then
            return colorKey
        end
        local mapped = COLOR_ALIASES[colorKey:lower()]
        if mapped and VALID_COLOR_KEYS[mapped] then
            return mapped
        end
        return "TextDim"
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
            FontFace = FONT_CODE,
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
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)
    win:_corner(btn, R_CHIP)
    local stroke = win:_stroke(btn, 1)

    -- Oasis button: full-width h30 r6, 12 SemiBold, centered icon + label group.
    local label = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 1, 0),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, btn)

    local el: any
    local iconObj: any = nil
    local iconIsText = false
    local function layoutLabel()
        if iconObj then
            local tw = 0
            local ok, bounds = pcall(function()
                return TextService:GetTextSize(label.Text, 12, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
            end)
            if ok and bounds and typeof(bounds) == "Vector2" then
                tw = bounds.X
            end
            local bw = btn.AbsoluteSize.X
            if bw <= 0 then
                bw = 200
            end
            local total = 14 + 6 + tw
            local x = math.max(8, math.floor((bw - total) * 0.5))
            iconObj.Position = UDim2.new(0, x, 0.5, 0)
            iconObj.AnchorPoint = Vector2.new(0, 0.5)
            label.Position = UDim2.new(0, x + 14 + 6, 0, 0)
            label.Size = UDim2.new(1, -(x + 14 + 6 + 8), 1, 0)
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
        iconIsText = false
        if icon ~= nil then
            local obj, isText, tintKey = createIcon(win, btn, icon, 14, {
                Position = UDim2.fromOffset(12, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                ZIndex = 8,
            })
            iconObj = obj
            iconIsText = isText == true
            -- Colour is owned by paint() so style/hover/disabled states land.
            if not iconIsText then
                local startColor = style == "Primary" and theme.OnAccent or (style == "Danger" and theme.Danger or theme.TextDim or theme.SubText)
                iconObj.ImageColor3 = startColor
            end
        end
        layoutLabel()
        el._titleSize = label.Size
        if el._descLabel and el._descLabel.Visible then
            label.Size = UDim2.new(label.Size.X.Scale, label.Size.X.Offset, 0, 30)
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
            layoutLabel()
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
        local fill, textColor, iconColor, bgTransp
        if style == "Primary" then
            textColor = current.OnAccent
            iconColor = current.OnAccent
            fill = current.Accent
            bgTransp = hovered and 0 or 0.08
            if pressed then
                fill = blend(fill, current.Shadow, 0.18)
            end
        elseif style == "Danger" then
            textColor = current.Danger
            iconColor = current.Danger
            fill = hovered and current.ElevatedHover or current.Elevated
            bgTransp = 0.15
            if pressed then
                fill = blend(fill, current.Danger, 0.28)
            end
        else
            textColor = current.Text
            iconColor = current.TextDim or current.SubText
            fill = hovered and current.ElevatedHover or current.Elevated
            bgTransp = 0.15
            if pressed then
                fill = blend(fill, current.Shadow, 0.25)
            end
        end
        if disabled then
            textColor = current.SubText
            iconColor = current.SubText
        end
        btn.BackgroundColor3 = fill
        btn.BackgroundTransparency = disabled and math.min(1, bgTransp + 0.35) or bgTransp
        label.TextColor3 = textColor
        label.TextTransparency = disabled and OPACITY.Disabled or 0
        if iconObj and iconObj.Parent then
            if iconIsText then
                iconObj.TextColor3 = iconColor
                iconObj.TextTransparency = disabled and OPACITY.Disabled or 0
            else
                iconObj.ImageColor3 = iconColor
                iconObj.ImageTransparency = disabled and OPACITY.Disabled or 0
            end
        end
        stroke.Color = style == "Danger" and current.Danger or current.Stroke
        stroke.Transparency = style == "Primary" and 1
            or (style == "Danger" and 0.6)
            or (current.StrokeTransparency + 0.1)
    end
    win:_listen(paint)
    paint()
    applyIcon(opts.Icon)
    win._maid:Add(btn:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutLabel))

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

    -- Oasis pill switch: 30x16 track, 10px knob, 3px inset.
    local track = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, -8),
        Size = UDim2.fromOffset(30, 16),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(track, 99)
    local trackStroke = win:_stroke(track, 1)

    local knob = win:_new("Frame", {
        Position = UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(10, 10),
        BackgroundColor3 = theme.SubText,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(knob, 99)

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
        -- Row shell is transparent; hover leaves the switch itself unchanged.
    end

    local function paint(animated: boolean)
        local t = Library._theme
        local trackColor = value and t.Accent or t.Elevated
        local knobColor = value and t.OnAccent or (t.TextDim or t.SubText)
        local targetPos = UDim2.fromOffset(value and 17 or 3, 3)
        local targetStroke = value and 1 or t.StrokeTransparency
        if animated then
            local info = TweenInfo.new(0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(track, "bg", info, { BackgroundColor3 = trackColor })
            Library:_tween(trackStroke, "transp", info, { Transparency = targetStroke })
            Library:_tween(knob, "pos", info, { Position = targetPos })
            Library:_tween(knob, "bg", info, { BackgroundColor3 = knobColor })
        else
            Library:_cancelTween(track, "bg")
            Library:_cancelTween(trackStroke, "transp")
            Library:_cancelTween(knob, "pos")
            Library:_cancelTween(knob, "bg")
            track.BackgroundColor3 = trackColor
            trackStroke.Transparency = targetStroke
            knob.Position = targetPos
            knob.BackgroundColor3 = knobColor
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
            track.Position = hasDesc and UDim2.new(1, 0, 0, 14) or UDim2.new(1, 0, 0.5, -8)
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

    local showRange = opts.ShowRange ~= false
    local showButtons = opts.Buttons == true
    local trackY = 26
    local valueBox: any = nil
    local card, cardPlate = makeCard(win, tab, showRange and 64 or 46)
    local nameLabel = makeNameLabel(win, card, title, 112, 20)

    -- Oasis value box: h20 r5, min width 34, 11 SemiBold Text, editable.
    valueBox = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.fromOffset(34, 20),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        AutoButtonColor = false,
        ZIndex = 8,
    }, card)
    win:_corner(valueBox, 5)
    win:_stroke(valueBox, 1)
    win:_bind(valueBox, "BackgroundColor3", "Elevated")
    win:_bind(valueBox, "TextColor3", "Text")
    local valueLabel = valueBox

    local hit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, trackY),
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    -- Oasis rail: h4 pill, Elevated @0.15, Accent -> AccentAlt gradient fill.
    local railLeft = showButtons and 22 or 0
    local railRight = showButtons and -22 or 0
    local track = win:_new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, railLeft, 0.5, 0),
        Size = UDim2.new(1, railRight - railLeft, 0, 4),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, hit)
    win:_corner(track, 99)
    win:_bind(track, "BackgroundColor3", "Elevated")

    local fill = win:_new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, track)
    win:_corner(fill, 99)
    win:_bind(fill, "BackgroundColor3", "Accent")
    local fillGradient = win:_new("UIGradient", {
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, fill)

    -- Oasis knob: 12x12 circle, Text fill, Accent 2px ring, UIScale 0.85 -> 1 -> 1.15.
    local handle = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0, trackY + 8),
        Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = theme.Text,
        BorderSizePixel = 0,
        ZIndex = 12,
    }, card)
    win:_corner(handle, 99)
    win:_bind(handle, "BackgroundColor3", "Text")
    local handleRing = win:_new("UIStroke", {
        Thickness = 2,
        Color = theme.Accent,
        Transparency = 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, handle)
    win:_bind(handleRing, "Color", "Accent")
    local handleScale = win:_new("UIScale", { Scale = 0.85 }, handle)

    -- Optional 16x16 minus/plus steppers inside the track row (opts.Buttons).
    local minusBtn: any = nil
    local plusBtn: any = nil
    if showButtons then
        local function makeStepper(icon: string, anchorX: number)
            local btn = win:_new("TextButton", {
                AnchorPoint = Vector2.new(anchorX, 0.5),
                Position = UDim2.new(anchorX, 0, 0.5, 0),
                Size = UDim2.fromOffset(16, 16),
                BackgroundTransparency = 1,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 11,
            }, hit)
            local glyph, isText, tintKey = createIcon(win, btn, icon, 14, {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromScale(0.5, 0.5),
                ZIndex = 11,
            })
            local function tint(key: string)
                local color = themeColor(key)
                if isText then
                    glyph.TextColor3 = color
                else
                    glyph.ImageColor3 = color
                end
            end
            tint("TextMuted")
            win._maid:Add(btn.MouseEnter:Connect(function()
                if el and not el.Disabled then
                    tint("Text")
                end
            end))
            win._maid:Add(btn.MouseLeave:Connect(function()
                tint("TextMuted")
            end))
            return btn
        end
        minusBtn = makeStepper("minus", 0)
        plusBtn = makeStepper("plus", 1)
    end

    -- Range captions under the track: tiny, quiet, always readable.
    local minCaption: any = nil
    local maxCaption: any = nil
    if showRange then
        minCaption = win:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 46),
            Size = UDim2.new(0.5, 0, 0, 12),
            BackgroundTransparency = 1,
            Text = `{formatNumber(minValue)}{suffix}`,
            FontFace = FONT,
            TextSize = 10,
            TextColor3 = themeColor("TextMuted"),
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(minCaption, "TextColor3", "TextMuted")
        maxCaption = win:_new("TextLabel", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, 0, 0, 46),
            Size = UDim2.new(0.5, 0, 0, 12),
            BackgroundTransparency = 1,
            Text = `{formatNumber(maxValue)}{suffix}`,
            FontFace = FONT,
            TextSize = 10,
            TextColor3 = themeColor("TextMuted"),
            TextXAlignment = Enum.TextXAlignment.Right,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 7,
        }, card)
        win:_bind(maxCaption, "TextColor3", "TextMuted")
    end

    local hovered = false
    local valueHovered = false
    local dragging = false
    local function paintHover()
        if not card.Parent then
            return
        end
        valueBox.BackgroundColor3 = valueHovered and themeColor("ElevatedHover") or themeColor("Elevated")
        local scale = dragging and 1.15 or (hovered and 1.0 or 0.85)
        Library:_tween(handleScale, "scale", TweenInfo.new(0.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = scale })
    end

    local function paint(animate: boolean)
        local t = Library._theme
        local percent = (current - minValue) / (maxValue - minValue)
        local targetSize = UDim2.new(percent, 0, 1, 0)
        local targetPos = UDim2.new(percent, 0, 0, trackY + 8)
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
        fillGradient.Color = ColorSequence.new(t.Accent, t.AccentAlt)
        local text = `{formatNumber(current)}{suffix}`
        valueBox.Text = text
        local textW = 24
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, 11, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            textW = math.ceil(bounds.X)
        end
        valueBox.Size = UDim2.fromOffset(math.max(34, textW + 14), 20)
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
        local abs = track.AbsolutePosition
        local width = track.AbsoluteSize.X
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

    win._maid:Add(valueLabel.MouseEnter:Connect(function()
        if el.Disabled then
            return
        end
        valueHovered = true
        paintHover()
    end))
    win._maid:Add(valueLabel.MouseLeave:Connect(function()
        valueHovered = false
        paintHover()
    end))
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
            BackgroundColor3 = theme.ElevatedHover,
            BorderSizePixel = 0,
            Text = formatNumber(current),
            FontFace = FONT_BOLD,
            TextSize = 11,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            ClearTextOnFocus = false,
            ZIndex = 12,
        }, card)
        win:_corner(edit, 5)
        local editStroke = win:_stroke(edit, 1)
        editStroke.Color = theme.Accent
        editStroke.Transparency = 0.2
        win:_bind(edit, "BackgroundColor3", "ElevatedHover")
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

    if minusBtn then
        win._maid:Add(minusBtn.MouseButton1Click:Connect(function()
            if el._destroyed or el.Disabled then
                return
            end
            setValue(clampToStep(current - increment), false)
        end))
    end
    if plusBtn then
        win._maid:Add(plusBtn.MouseButton1Click:Connect(function()
            if el._destroyed or el.Disabled then
                return
            end
            setValue(clampToStep(current + increment), false)
        end))
    end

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

    -- Oasis input row: title line on top, field beneath (h28, or h72 multiline).
    local multiline = opts.Multiline == true
    local fieldH = multiline and 72 or 28
    local fieldY = 26
    local fieldBottom = fieldY + fieldH
    local baseCardH = fieldBottom + 6
    local icon = opts.Icon
    local card = makeCard(win, tab, baseCardH)
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 7,
    }, card)
    win:_bind(titleLabel, "TextColor3", "Text")

    if icon ~= nil then
        local iconObj, isText, tintKey = createIcon(win, card, icon, 13, {
            Position = UDim2.fromOffset(9 + 6.5, fieldY + fieldH * 0.5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            ZIndex = 9,
        })
        if isText then
            win:_bind(iconObj, "TextColor3", "TextMuted")
        elseif tintKey then
            win:_bind(iconObj, "ImageColor3", tintKey)
        end
    end

    local box = win:_new("TextBox", {
        Position = UDim2.fromOffset(0, fieldY),
        Size = UDim2.new(1, 0, 0, fieldH),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = current,
        PlaceholderText = tostring(opts.PlaceholderText or opts.Placeholder or ""),
        PlaceholderColor3 = themeColor("TextMuted"),
        TextColor3 = theme.Text,
        FontFace = FONT_MED,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = multiline and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
        TextWrapped = multiline,
        ClearTextOnFocus = false,
        ZIndex = 8,
    }, card)
    if numbersOnly then
        box.FontFace = FONT_CODE
    end
    win:_corner(box, R_CHIP)
    local boxStroke = win:_stroke(box, 1)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, multiline and 6 or 0),
        PaddingBottom = UDim.new(0, multiline and 6 or 0),
        PaddingLeft = UDim.new(0, icon ~= nil and 28 or 10),
        PaddingRight = UDim.new(0, showClear and 26 or 10),
    }, box)
    win:_bind(box, "BackgroundColor3", "Elevated")
    win:_bind(box, "TextColor3", "Text")
    win:_bind(box, "PlaceholderColor3", "TextMuted")

    local clearBtn: any = nil
    if showClear then
        clearBtn = win:_new("TextButton", {
            AnchorPoint = Vector2.new(1, multiline and 0 or 0.5),
            Position = multiline and UDim2.new(1, -8, 0, fieldY + 4) or UDim2.new(1, -8, 0, fieldY + fieldH * 0.5),
            Size = UDim2.fromOffset(18, 18),
            BackgroundTransparency = 1,
            Text = "×",
            FontFace = FONT_MED,
            TextSize = 14,
            TextColor3 = theme.SubText,
            AutoButtonColor = false,
            Visible = current ~= "",
            ZIndex = 9,
        }, card)
        win:_bind(clearBtn, "TextColor3", "TextMuted")
    end

    -- Error label (h12, 10 Danger) sits between the field and the description.
    local errorLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, fieldBottom + 2),
        Size = UDim2.new(1, 0, 0, 12),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.Danger,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 9,
    }, card)
    win:_bind(errorLabel, "TextColor3", "Danger")
    local errorExtra = 0

    local el: any
    local function applyLayout()
        if el and el._destroyed then
            return
        end
        local hasDesc = (el and el.Description or "") ~= ""
        card.Size = UDim2.new(1, 0, 0, baseCardH + errorExtra + (hasDesc and DESCRIPTION_EXTRA or 0))
        errorLabel.Visible = errorLabel.Text ~= ""
        if el and el._descLabel then
            el._descLabel.Position = UDim2.new(0, 0, 0, math.max(0, baseCardH + errorExtra - 4))
        end
    end
    local function setError(text: string?)
        local value = text == nil and "" or tostring(text)
        errorLabel.Text = value
        errorExtra = value ~= "" and 14 or 0
        applyLayout()
    end

    local focused = false
    local hovered = false
    local function paintStroke(animated: boolean)
        if not box.Parent then
            return
        end
        local t = Library._theme
        box.BackgroundColor3 = hovered and t.ElevatedHover or t.Elevated
        local targetColor = focused and t.Accent or t.Stroke
        local targetTrans = focused and 0.2 or (t.StrokeTransparency + 0.1)
        if animated then
            local info = TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(boxStroke, "focusColor", info, { Color = targetColor })
            Library:_tween(boxStroke, "focusTransp", info, { Transparency = targetTrans })
        else
            Library:_cancelTween(boxStroke, "focusColor")
            Library:_cancelTween(boxStroke, "focusTransp")
            boxStroke.Color = targetColor
            boxStroke.Transparency = targetTrans
        end
    end
    win:_listen(function()
        paintStroke(false)
    end)
    paintStroke(false)
    win._maid:Add(box.Focused:Connect(function()
        focused = true
        paintStroke(true)
    end))
    win._maid:Add(box.FocusLost:Connect(function()
        focused = false
        paintStroke(true)
    end))
    win._maid:Add(box.MouseEnter:Connect(function()
        if el and el.Disabled then
            return
        end
        hovered = true
        paintStroke(false)
    end))
    win._maid:Add(box.MouseLeave:Connect(function()
        hovered = false
        paintStroke(false)
    end))

    if flag then
        Library:_setFlag(win, flag, current)
    end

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
                    setError(opts.ErrorMessage or "Invalid value")
                    return current
                elseif type(verdict) == "string" then
                    value = verdict
                end
            end
        end
        setError("")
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
            clearBtn.TextColor3 = Library._theme.TextMuted or Library._theme.SubText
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
    local result = initElement(el, win, tab, true, opts)
    result._layoutDescriptionCustom = function()
        applyLayout()
    end
    result.SetError = function(self, text: any)
        if self._destroyed then
            return self
        end
        setError(text)
        return self
    end
    result.SetPlaceholder = function(self, text: any)
        if self._destroyed then
            return self
        end
        box.PlaceholderText = tostring(text or "")
        return self
    end
    if opts.Error ~= nil then
        setError(opts.Error)
    end
    return result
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

    -- Oasis key pill: h20, r4, min-width 30, pad 0,7, 10 SemiBold, optional mode glyph.
    local keyBtn = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(30, 20),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 7,
    }, card)
    win:_corner(keyBtn, R_MICRO)
    local keyStroke = win:_stroke(keyBtn, 1)

    local keyLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 7, 0.5, 0),
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = formatCombo(keyName),
        FontFace = FONT_BOLD,
        TextSize = 10,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, keyBtn)
    win:_bind(keyLabel, "TextColor3", "Text")

    local modeLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 9,
        TextColor3 = theme.Accent,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        Visible = false,
        ZIndex = 8,
    }, keyBtn)
    win:_bind(modeLabel, "TextColor3", "Accent")

    local function measureText(text: string, size: number): number
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(text, size, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            return math.ceil(bounds.X)
        end
        return 0
    end

    local function layoutChip()
        local textW = measureText(keyLabel.Text, 10)
        local glyphW = modeLabel.Visible and measureText(modeLabel.Text, 9) or 0
        local gap = glyphW > 0 and 4 or 0
        local inner = textW + gap + glyphW
        local chipW = math.max(30, inner + 14)
        keyBtn.Size = UDim2.fromOffset(chipW, 20)
        local startX = math.max(7, math.floor((chipW - inner) * 0.5))
        keyLabel.Position = UDim2.new(0, startX, 0.5, 0)
        modeLabel.Position = UDim2.new(0, startX + textW + gap, 0.5, 0)
    end

    if flag then
        Library:_setFlag(win, flag, keyName)
    end

    local buttonHovered = false

    local function paintChip()
        if not keyBtn.Parent then
            return
        end
        local t = Library._theme
        local hasKey = keyName ~= nil and keyName ~= "" and keyName ~= "None"
        local showMode = not capturing and hasKey and mode ~= "Always"
        modeLabel.Visible = showMode
        modeLabel.Text = showMode and mode:sub(1, 1) or ""
        layoutChip()
        keyBtn.BackgroundColor3 = buttonHovered and t.ElevatedHover or t.Elevated
        keyBtn.BackgroundTransparency = math.min(t.ElevatedTransparency or 0.15, 0.2)
        keyLabel.TextColor3 = (capturing or hasKey) and t.Text or t.TextMuted
        if capturing then
            keyStroke.Color = t.Accent
            keyStroke.Transparency = 0
        elseif mode == "Toggle" and toggleState then
            keyStroke.Color = t.Accent
            keyStroke.Transparency = 0.25
        else
            keyStroke.Color = t.Stroke
            keyStroke.Transparency = buttonHovered and math.max(0, t.StrokeTransparency - 0.05) or (t.StrokeTransparency + 0.15)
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
        keyLabel.Text = formatCombo(keyName)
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
        keyLabel.Text = "Press a key"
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
        keyLabel.Text = formatCombo(keyName)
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
            keyBtn.Position = hasDesc and UDim2.new(1, 0, 0, 12) or UDim2.new(1, 0, 0.5, 0)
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
                    keyLabel.Text = #held > 0 and formatCombo(table.concat(held, "+")) or "Press a key"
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
    local rowH = 26
    local rowGap = 4
    local listPad = 5
    local filterH = 36

    local optionsList: { string } = {}
    if type(opts.Options) == "table" then
        for _, item in ipairs(opts.Options) do
            optionsList[#optionsList + 1] = tostring(item)
        end
    end

    local titleH = 20
    local fieldY = 26
    local fieldH = 28
    local headerH = fieldY + fieldH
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
    local nameLabel = makeNameLabel(win, card, title, 120, titleH)

    -- Oasis dropdown: title line on top, full-width field (h28 r6) beneath.
    local headerHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, fieldY),
        Size = UDim2.new(1, 0, 0, fieldH),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)
    win:_corner(headerHit, R_CHIP)
    local fieldStroke = win:_stroke(headerHit, 1)

    local selectedLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(1, -54, 1, 0),
        BackgroundTransparency = 1,
        Text = "None",
        FontFace = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 11,
    }, headerHit)

    local badge = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -28, 0.5, 0),
        Size = UDim2.fromOffset(0, 16),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 12,
    }, headerHit)
    win:_corner(badge, 99)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 5),
        PaddingRight = UDim.new(0, 5),
    }, badge)
    local badgeLabel = win:_new("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 10,
        TextColor3 = theme.OnAccent,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 13,
    }, badge)
    win:_bind(badge, "BackgroundColor3", "Accent")
    win:_bind(badgeLabel, "TextColor3", "OnAccent")

    local chevron, chevronIsText, chevronTintKey = createIcon(win, headerHit, "chevron-down", 14, {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        ZIndex = 11,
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
        local tint = expandedNow and t.Accent or (t.TextMuted or t.SubText)
        if chevronIsText then
            chevron.TextColor3 = tint
        else
            chevron.ImageColor3 = tint
        end
    end

    -- Inline list styled like the Oasis popup: Elevated r8, pad 5, gap 4 rows h26 r5.
    local optionsFrame = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH + 6),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ClipsDescendants = true,
        ZIndex = 8,
    }, card)
    win:_corner(optionsFrame, R_CARD)
    local optionsStroke = win:_stroke(optionsFrame, 1)
    win:_bind(optionsFrame, "BackgroundColor3", "Elevated")

    -- Filter field appears only when the list is long enough to need it.
    local filterBox = win:_new("TextBox", {
        Position = UDim2.fromOffset(5, 5),
        Size = UDim2.new(1, -10, 0, 26),
        BackgroundColor3 = theme.ElevatedHover,
        BackgroundTransparency = 0.55,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Search...",
        PlaceholderColor3 = theme.TextMuted,
        FontFace = FONT_MED,
        TextSize = 12,
        TextColor3 = theme.Text,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        Visible = false,
        ZIndex = 12,
    }, optionsFrame)
    win:_corner(filterBox, 5)
    win:_stroke(filterBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 8),
    }, filterBox)
    win:_bind(filterBox, "BackgroundColor3", "ElevatedHover")
    win:_bind(filterBox, "TextColor3", "Text")
    win:_bind(filterBox, "PlaceholderColor3", "TextMuted")

    local listScroll = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(),
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.TextMuted,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarImageTransparency = 0.4,
        ZIndex = 8,
    }, optionsFrame)
    win:_bind(listScroll, "ScrollBarImageColor3", "TextMuted")

    local emptyLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, listPad),
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        Text = "No results",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        Visible = false,
        ZIndex = 9,
    }, optionsFrame)
    win:_bind(emptyLabel, "TextColor3", "TextMuted")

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
        local isEmpty = #filtered == 0
        local rowsH = isEmpty and 24 or (visibleRows * rowH + math.max(0, visibleRows - 1) * rowGap)
        rowsH = rowsH + listPad * 2
        local filterOffset = showFilter and filterH or 0
        listHeight = filterOffset + rowsH
        filterBox.Visible = showFilter
        emptyLabel.Visible = isEmpty
        optionsFrame.Position = UDim2.fromOffset(0, headerH + descExtra + 6)
        optionsFrame.Size = UDim2.new(1, 0, 0, listHeight)
        listScroll.Position = UDim2.fromOffset(0, filterOffset)
        listScroll.Size = UDim2.new(1, 0, 0, rowsH)
        listScroll.CanvasSize = UDim2.new(0, 0, 0, isEmpty and 0 or (#filtered * (rowH + rowGap) - rowGap + listPad * 2))
        card.Size = UDim2.new(1, 0, 0, headerH + descExtra + (expanded and (6 + listHeight) or 0))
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
        local active = headerHovered or expanded
        headerHit.BackgroundColor3 = active and t.ElevatedHover or t.Elevated
        headerHit.BackgroundTransparency = 0.15
        fieldStroke.Color = expanded and t.Accent or t.Stroke
        fieldStroke.Transparency = expanded and 0.2 or (active and math.max(0, t.StrokeTransparency - 0.1) or (t.StrokeTransparency + 0.1))
        optionsStroke.Transparency = math.max(0, t.StrokeTransparency - 0.15)
        optionsFrame.BackgroundColor3 = t.Elevated
        selectedLabel.Text = displayText()
        local selectedCount = multiple and #getSelectedArray() or 0
        local hasSelection = multiple and (selectedCount > 0) or (not multiple and singleValue ~= nil)
        selectedLabel.TextColor3 = hasSelection and t.Text or (t.TextMuted or t.SubText)
        local many = multiple and selectedCount > 0
        badge.Visible = many
        badgeLabel.Text = many and tostring(selectedCount) or ""
        selectedLabel.Size = UDim2.new(1, many and -76 or -54, 1, 0)
        paintChevron(expanded, t)
        for index, row in ipairs(rows) do
            local isSelected
            if multiple then
                isSelected = selectedMap[row.option] == true
            else
                isSelected = singleValue == row.option
            end
            row.button.BackgroundColor3 = t.ElevatedHover
            row.button.BackgroundTransparency = (hoveredRow == index) and 0 or (isSelected and 0.55 or 1)
            row.button.TextColor3 = isSelected and t.Text or (t.TextDim or t.SubText)
            row.tick.Visible = isSelected == true
            if row.tickIsText then
                row.tick.TextColor3 = t.Accent
            else
                row.tick.ImageColor3 = t.Accent
            end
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
                Position = UDim2.fromOffset(5, listPad + (index - 1) * (rowH + rowGap)),
                Size = UDim2.new(1, -10, 0, rowH),
                BackgroundColor3 = theme.ElevatedHover,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = option,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.TextDim,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                AutoButtonColor = false,
                ZIndex = 9,
            }, listScroll)
            win:_corner(rowBtn, 5)
            win:_new("UIPadding", {
                PaddingLeft = UDim.new(0, 26),
                PaddingRight = UDim.new(0, 8),
            }, rowBtn)
            local tick, tickIsText = createIcon(win, rowBtn, "check", 12, {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0, 13, 0.5, 0),
                Visible = false,
                ZIndex = 10,
            })
            if tickIsText then
                tick.TextColor3 = theme.Accent
            else
                tick.ImageColor3 = theme.Accent
            end
            local row = { button = rowBtn, tick = tick, tickIsText = tickIsText == true, option = option }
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
    -- Rayfield compatibility: Dropdown:Refresh(list) swaps the option list in
    -- place and keeps the current selection where it still exists in the list.
    el.Refresh = function(self, list: { any }, selected: any?)
        if self._destroyed then
            return
        end
        local keep = selected
        if keep == nil then
            if multiple then
                keep = getSelectedArray()
            else
                keep = singleValue
            end
        end
        self:SetOptions(list, keep)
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

    local titleH = 20
    local fieldY = 26
    local fieldH = 28
    local headerH = fieldY + fieldH
    local pickerH = 218

    local card, cardPlate = makeCard(win, tab, headerH)
    local nameLabel = makeNameLabel(win, card, title, 124, titleH)

    -- Oasis field: full-width h28 r6 with a 32x18 colour swatch and hex readout.
    local swatchChip = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, fieldY),
        Size = UDim2.new(1, 0, 0, fieldH),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)
    win:_corner(swatchChip, R_CHIP)
    local fieldStroke = win:_stroke(swatchChip, 1)
    local swatch = win:_new("Frame", {
        Position = UDim2.fromOffset(10, 5),
        Size = UDim2.fromOffset(32, 18),
        BackgroundColor3 = currentColor,
        BorderSizePixel = 0,
        ZIndex = 11,
    }, swatchChip)
    win:_corner(swatch, 5)
    win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Shadow,
        Transparency = 0.45,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, swatch)
    local swatchLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(50, 0),
        Size = UDim2.new(1, -100, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 11,
    }, swatchChip)
    win:_bind(swatchLabel, "TextColor3", "Text")

    local chevron, chevronIsText, chevronTintKey = createIcon(win, swatchChip, "chevron-down", 14, {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        ZIndex = 11,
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
        local tint = expandedNow and t.Accent or (t.TextMuted or t.SubText)
        if chevronIsText then
            chevron.TextColor3 = tint
        else
            chevron.ImageColor3 = tint
        end
    end

    local headerHit = swatchChip

    local picker = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH + 6),
        Size = UDim2.new(1, 0, 0, pickerH),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 7,
    }, card)
    win:_corner(picker, R_CARD)
    local pickerStroke = win:_stroke(picker, 1)
    win:_bind(picker, "BackgroundColor3", "Elevated")

    -- SV square (saturation X, value Y): hue base + white and black washes.
    local sv = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 8),
        Size = UDim2.new(1, -16, 0, 132),
        BackgroundColor3 = Color3.fromHSV(h, 1, 1),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 8,
    }, picker)
    win:_corner(sv, 5)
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
        Size = UDim2.fromOffset(10, 10),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 11,
    }, sv)
    win:_corner(svMarker, 99)
    win:_new("UIStroke", {
        Thickness = 1,
        Color = Color3.new(0, 0, 0),
        Transparency = 0.35,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, svMarker)

    -- Hue spectrum bar: fixed slices, no gradients. h10 pill at y148.
    local hueBar = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 148),
        Size = UDim2.new(1, -16, 0, 10),
        BackgroundColor3 = Color3.fromRGB(255, 0, 0),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 8,
    }, picker)
    win:_corner(hueBar, 99)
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
        Position = UDim2.new(0, 8, 0, 153),
        Size = UDim2.fromOffset(6, 14),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 12,
    }, picker)
    win:_corner(hueMarker, 99)
    win:_new("UIStroke", {
        Thickness = 1,
        Color = Color3.new(0, 0, 0),
        Transparency = 0.35,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, hueMarker)

    -- Inputs row h24: hex flex field + R/G/B 34px fields, matching Oasis popup.
    local function makePickerBox(x: UDim2, widthScale: number, widthOffset: number, anchorX: number)
        local box = win:_new("TextBox", {
            AnchorPoint = Vector2.new(anchorX, 0),
            Position = x,
            Size = UDim2.new(widthScale, widthOffset, 0, 24),
            BackgroundColor3 = theme.Elevated,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            Text = "",
            FontFace = FONT_MED,
            TextSize = 11,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            ClearTextOnFocus = false,
            ZIndex = 8,
        }, picker)
        win:_corner(box, 5)
        win:_stroke(box, 1)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 4),
            PaddingRight = UDim.new(0, 4),
        }, box)
        win:_bind(box, "BackgroundColor3", "Elevated")
        win:_bind(box, "TextColor3", "Text")
        return box
    end

    local rgbY = 166
    local hexBox = makePickerBox(UDim2.new(0, 8, 0, rgbY), 1, -130, 0)
    local rBox = makePickerBox(UDim2.new(1, -118, 0, rgbY), 0, 34, 1)
    local gBox = makePickerBox(UDim2.new(1, -80, 0, rgbY), 0, 34, 1)
    local bBox = makePickerBox(UDim2.new(1, -42, 0, rgbY), 0, 34, 1)

    local hsvLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -8, 0, 196),
        Size = UDim2.new(1, -16, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, picker)
    win:_bind(hsvLabel, "TextColor3", "TextMuted")

    local svHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(8, 8),
        Size = UDim2.new(1, -16, 0, 132),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 13,
    }, picker)
    local hueHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(8, 141),
        Size = UDim2.new(1, -16, 0, 24),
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
        picker.Position = UDim2.fromOffset(0, headerH + descExtra + 6)
        card.Size = UDim2.new(1, 0, 0, headerH + descExtra + (expanded and (6 + pickerH) or 0))
    end

    local function paintHeader()
        if el and el._destroyed then
            return
        end
        local t = Library._theme
        local active = headerHovered or expanded
        headerHit.BackgroundColor3 = active and t.ElevatedHover or t.Elevated
        headerHit.BackgroundTransparency = 0.15
        fieldStroke.Color = expanded and t.Accent or t.Stroke
        fieldStroke.Transparency = expanded and 0.2 or (active and math.max(0, t.StrokeTransparency - 0.1) or (t.StrokeTransparency + 0.1))
        pickerStroke.Transparency = math.max(0, t.StrokeTransparency - 0.15)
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
            barWidth = math.max(40, picker.AbsoluteSize.X - 16)
        end
        hueMarker.Position = UDim2.new(0, 8 + h * barWidth, 0, 153)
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
        hsvLabel.TextColor3 = t.TextMuted or t.SubText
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
        Position = UDim2.fromOffset(10, 5),
        Size = UDim2.fromOffset(32, 18),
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
    local nameLabel = makeNameLabel(win, card, title, 30, 40)

    -- Oasis checkbox: flat row, title left, 16x16 r4 box right-aligned.
    local box = win:_new("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -2, 0.5, 0),
        Size = UDim2.fromOffset(16, 16),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, card)
    win:_corner(box, R_MICRO)
    local boxStroke = win:_stroke(box, 1)

    local checkObj, checkIsText = createIcon(win, box, "check", 12, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(12, 12),
        ZIndex = 8,
        Visible = false,
    })
    local checkScale = win:_new("UIScale", { Scale = 0.6 }, checkObj)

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
        if value then
            return
        end
        box.BackgroundColor3 = hovered and t.ElevatedHover or t.Elevated
        box.BackgroundTransparency = 0.15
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
        local fill = value and t.Accent or (hovered and t.ElevatedHover or t.Elevated)
        local strokeColor = value and t.Accent or t.Stroke
        local strokeTrans = value and 0.2 or (t.StrokeTransparency + 0.15)
        if animated then
            local info = TweenInfo.new(0.14, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            Library:_tween(box, "bg", info, { BackgroundColor3 = fill, BackgroundTransparency = value and 0 or 0.15 })
            Library:_tween(boxStroke, "stroke", info, { Color = strokeColor, Transparency = strokeTrans })
        else
            Library:_cancelTween(box, "bg")
            Library:_cancelTween(boxStroke, "stroke")
            box.BackgroundColor3 = fill
            box.BackgroundTransparency = value and 0 or 0.15
            boxStroke.Color = strokeColor
            boxStroke.Transparency = strokeTrans
        end
        checkObj.Visible = value
        local scaleInfo = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
        local targetScale = value and 1 or 0.6
        if animated then
            Library:_tween(checkScale, "checkScale", scaleInfo, { Scale = targetScale })
        else
            Library:_cancelTween(checkScale, "checkScale")
            checkScale.Scale = targetScale
        end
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

    local trackY = 26
    local card = makeCard(win, tab, 46)
    local nameLabel = makeNameLabel(win, card, title, 148, 20)

    -- Oasis value pill: h20 r5, right-aligned on the title line.
    local valueLabel = win:_new("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.fromOffset(72, 20),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 7,
    }, card)
    win:_corner(valueLabel, 5)
    win:_stroke(valueLabel, 1)
    win:_bind(valueLabel, "BackgroundColor3", "Elevated")
    win:_bind(valueLabel, "TextColor3", "Text")

    local hit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, trackY),
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local track = win:_new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        Size = UDim2.new(1, 0, 0, 4),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, hit)
    win:_corner(track, 99)
    win:_bind(track, "BackgroundColor3", "Elevated")

    local fill = win:_new("Frame", {
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, track)
    win:_corner(fill, 99)
    win:_bind(fill, "BackgroundColor3", "Accent")
    local fillGradient = win:_new("UIGradient", {
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, fill)

    local function makeHandle(): any
        local handle = win:_new("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0, 0, 0, trackY + 8),
            Size = UDim2.fromOffset(12, 12),
            BackgroundColor3 = theme.Text,
            BorderSizePixel = 0,
            ZIndex = 12,
        }, card)
        win:_corner(handle, 99)
        win:_bind(handle, "BackgroundColor3", "Text")
        local ring = win:_new("UIStroke", {
            Thickness = 2,
            Color = theme.Accent,
            Transparency = 0,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, handle)
        win:_bind(ring, "Color", "Accent")
        local scale = win:_new("UIScale", { Scale = 0.85 }, handle)
        return handle, ring, scale
    end
    local handleLo, ringLo, scaleLo = makeHandle()
    local handleHi, ringHi, scaleHi = makeHandle()

    local hovered = false
    local dragging: string? = nil

    local function paintHover()
        if not card.Parent then
            return
        end
        local active = hovered or dragging ~= nil
        local target = dragging ~= nil and 1.15 or (active and 1.0 or 0.85)
        local info = TweenInfo.new(0.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
        Library:_tween(scaleLo, "scale", info, { Scale = target })
        Library:_tween(scaleHi, "scale", info, { Scale = target })
    end

    local function paint(animated: boolean)
        local t = Library._theme
        local span = maxValue - minValue
        local pLo = math.clamp((lo - minValue) / span, 0, 1)
        local pHi = math.clamp((hi - minValue) / span, 0, 1)
        local fillPos = UDim2.new(pLo, 0, 0, 0)
        local fillSize = UDim2.new(math.max(0, pHi - pLo), 0, 1, 0)
        local posLo = UDim2.new(pLo, 0, 0, trackY + 8)
        local posHi = UDim2.new(pHi, 0, 0, trackY + 8)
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
        fillGradient.Color = ColorSequence.new(t.Accent, t.AccentAlt)
        valueLabel.Text = formatNumber(lo) .. " – " .. formatNumber(hi) .. suffix
        local tw = 36
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(valueLabel.Text, 11, FONT_ENUM.FONT_BOLD, Vector2.new(10000, 100))
        end)
        if ok and bounds and typeof(bounds) == "Vector2" then
            tw = math.ceil(bounds.X)
        end
        valueLabel.Size = UDim2.fromOffset(math.max(34, tw + 14), 20)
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
    local trackH = 26
    local cardH = hasTitle and (trackH + trackH) or trackH
    local trackY = hasTitle and trackH or 0
    local card = makeCard(win, tab, cardH)
    local titleLabel = nil
    if hasTitle then
        titleLabel = makeNameLabel(win, card, title, 0, 20)
    end

    -- Oasis segmented track: h26 r6, Elevated @0.15, stroke, pad 3, gap 3.
    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(0, trackY),
        Size = UDim2.new(1, 0, 0, trackH),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, card)
    win:_corner(track, R_CHIP)
    win:_stroke(track, 1)
    win:_bind(track, "BackgroundColor3", "Elevated")

    local indicator = win:_new("Frame", {
        Position = UDim2.new(0, 3, 0, 3),
        Size = UDim2.new(1 / count, -6 / count, 1, -6),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, track)
    win:_corner(indicator, R_MICRO)
    win:_bind(indicator, "BackgroundColor3", "Accent")

    local function indicatorPos(index: number): UDim2
        local n = count
        local i = index - 1
        return UDim2.new(i / n, 3 - 6 * i / n, 0, 3)
    end

    local hoveredIndex: number? = nil
    local labelButtons: { any } = {}
    local labelTexts: { any } = {}
    local chipBgs: { any } = {}
    -- Forward-declared: the chip handlers below close over both before they exist.
    local el: any
    local setValue: any

    local function paintLabels()
        local t = Library._theme
        for i, btn in ipairs(labelButtons) do
            local color
            if i == activeIndex then
                color = t.OnAccent
            elseif i == hoveredIndex then
                color = t.Text
            else
                color = t.TextDim or t.SubText
            end
            btn.TextColor3 = color
        end
        for i, chip in ipairs(chipBgs) do
            if i == activeIndex then
                chip.BackgroundTransparency = 1
            else
                chip.BackgroundTransparency = (i == hoveredIndex) and 0.55 or 1
            end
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
        local chip = win:_new("Frame", {
            Position = indicatorPos(i),
            Size = UDim2.new(1 / count, -6 / count, 1, -6),
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ZIndex = 7,
        }, track)
        win:_corner(chip, R_MICRO)
        win:_bind(chip, "BackgroundColor3", "ElevatedHover")
        chipBgs[i] = chip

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
            FontFace = FONT_BOLD,
            TextSize = 11,
            TextColor3 = theme.TextDim or theme.SubText,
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

    setValue = function(raw: any, silent: boolean, animated: boolean)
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
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = win:_order(tab._page),
        ZIndex = 6,
    }, tab._page)

    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 34),
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 7,
    }, row)
    win:_bind(descLabel, "TextColor3", "TextMuted")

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
        local fill, text, iconColor, strokeColor, strokeTrans, bgTransp
        if style == "Primary" then
            text = t.OnAccent
            iconColor = t.OnAccent
            fill = t.Accent
            bgTransp = b.hovered and 0 or 0.08
            if b.pressed then
                fill = blendColors(t.Accent, t.Shadow, 0.18)
            end
            strokeColor = t.Accent
            strokeTrans = 1
        elseif style == "Danger" then
            text = t.Danger
            iconColor = t.Danger
            fill = b.hovered and t.ElevatedHover or t.Elevated
            bgTransp = 0.15
            if b.pressed then
                fill = blendColors(fill, t.Danger, 0.28)
            end
            strokeColor = t.Danger
            strokeTrans = 0.6
        else
            fill = b.hovered and t.ElevatedHover or t.Elevated
            bgTransp = 0.15
            if b.pressed then
                fill = blendColors(fill, t.Shadow, 0.25)
            end
            text = t.Text
            iconColor = t.TextDim or t.SubText
            strokeColor = t.Stroke
            strokeTrans = t.StrokeTransparency + 0.1
        end
        b.btn.BackgroundColor3 = fill
        b.btn.BackgroundTransparency = blocked and math.min(1, bgTransp + 0.35) or bgTransp
        b.stroke.Color = strokeColor
        b.stroke.Transparency = blocked and 0.85 or strokeTrans
        b.label.TextColor3 = blocked and t.SubText or text
        b.label.TextTransparency = blocked and OPACITY.Disabled or 0
        if b.icon then
            local col = blocked and t.SubText or iconColor
            if b.iconIsText then
                b.iconObj.TextColor3 = col
                b.iconObj.TextTransparency = blocked and OPACITY.Disabled or 0
            else
                b.iconObj.ImageColor3 = col
                b.iconObj.ImageTransparency = blocked and OPACITY.Disabled or 0
            end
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
            Size = UDim2.new(1 / n, -(gap * (n - 1)) / n, 0, 30),
            BackgroundColor3 = theme.Elevated,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 7,
        }, row)
        win:_corner(btn, R_CHIP)
        local stroke = win:_stroke(btn, 1)

        local hasIcon = spec.icon ~= nil
        local label = win:_new("TextLabel", {
            Position = hasIcon and UDim2.new(0, 16, 0, 0) or UDim2.new(0, 0, 0, 0),
            Size = hasIcon and UDim2.new(1, -28, 1, 0) or UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = spec.name,
            FontFace = FONT_BOLD,
            TextSize = 12,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, btn)

        local iconObj, iconIsText = nil, false
        if hasIcon then
            iconObj, iconIsText = createIcon(win, btn, spec.icon, 14, {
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
            row.Size = UDim2.new(1, 0, 0, hasDesc and 50 or 30)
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

    local headerBase = 22
    local descExtra = 0
    local headerH = headerBase

    local card = makeCard(win, tab, headerH)

    -- Oasis group header: h22 r5, Elevated on hover, chevron 13 at x9.
    local headerBg = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, headerBase),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, card)
    win:_corner(headerBg, 5)
    win:_bind(headerBg, "BackgroundColor3", "Elevated")

    local chevObj, chevIsText = createIcon(win, card, "chevron-down", 13, {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 9, 0, headerBase / 2),
        ZIndex = 8,
    })

    if opts.Icon ~= nil then
        local groupIcon, groupIconIsText, groupIconTint = createIcon(win, card, opts.Icon, 13, {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 20, 0, headerBase / 2),
            ZIndex = 8,
        })
        if groupIconIsText then
            win:_bind(groupIcon, "TextColor3", "Accent")
        elseif not groupIconTint then
            win:_bind(groupIcon, "ImageColor3", "Accent")
        end
    end

    local titleX = opts.Icon ~= nil and 39 or 20
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(titleX, 0),
        Size = UDim2.new(1, -(titleX + 10), 0, headerBase),
        BackgroundTransparency = 1,
        Text = title,
        FontFace = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.TextDim or theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 8,
    }, card)
    win:_bind(titleLabel, "TextColor3", "TextDim")

    local descLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(titleX, headerBase),
        Size = UDim2.new(1, -(titleX + 8), 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 8,
    }, card)
    win:_bind(descLabel, "TextColor3", "TextMuted")

    local headerHit = win:_new("TextButton", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, headerH),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 10,
    }, card)

    local bodyClip = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH + 6),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Visible = expanded,
        ZIndex = 7,
    }, card)

    -- Vertical Divider rail at x8 with children indented to x18.
    local rail = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 0),
        Size = UDim2.new(0, 1, 1, 0),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, bodyClip)
    win:_bind(rail, "BackgroundColor3", "Divider")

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
        Padding = UDim.new(0, 8),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, bodyContent)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 2),
        PaddingBottom = UDim.new(0, 4),
        PaddingLeft = UDim.new(0, 18),
        PaddingRight = UDim.new(0, 0),
    }, bodyContent)

    local hint = win:_new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        Text = "No controls in this group yet",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        LayoutOrder = 0,
        ZIndex = 8,
    }, bodyContent)
    win:_bind(hint, "TextColor3", "TextMuted")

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
        local total = hH + (expanded and (6 + contentH) or 0)
        headerHit.Size = UDim2.new(1, 0, 0, headerBase)
        bodyClip.Position = UDim2.fromOffset(0, hH + 6)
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
        if not headerBg.Parent then
            return
        end
        local t = Library._theme
        headerBg.BackgroundColor3 = t.Elevated
        local target = hovered and (t.ElevatedTransparency or 0.15) or 1
        Library:_tween(headerBg, "hoverBg", TweenInfo.new(0.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = target })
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
        local col = hovered and t.Text or (t.TextMuted or t.SubText)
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
                return runScopedElementBuild(self._win, builder, self._win, self._ctx, ...)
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
    card.BackgroundColor3 = theme.Elevated
    card.BackgroundTransparency = 0
    win:_corner(card, R_CHIP)
    win:_stroke(card, 1)
    win:_bind(card, "BackgroundColor3", "Elevated")

    local imageFrame = win:_new("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 7,
    }, card)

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
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 8,
    }, imageFrame)
    win:_bind(phText, "TextColor3", "TextMuted")

    local imageLabel = win:_new("ImageLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = "",
        ScaleType = aspect == "Crop" and Enum.ScaleType.Crop or Enum.ScaleType.Fit,
        ZIndex = 9,
    }, imageFrame)

    local captionLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(10, height + 6),
        Size = UDim2.new(1, -20, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 8,
    }, card)
    win:_bind(captionLabel, "TextColor3", "TextMuted")

    local el: any
    local descText = ""

    local function relayout(hasDesc: boolean, value: string)
        descText = value or ""
        local capH = currentCaption ~= "" and 22 or 0
        local descH = hasDesc and 18 or 0
        card.Size = UDim2.new(1, 0, 0, height + capH + descH)
        captionLabel.Visible = currentCaption ~= ""
        captionLabel.Position = UDim2.fromOffset(10, height + 4)
        local descLabel = el and el._descLabel
        if descLabel then
            descLabel.Visible = hasDesc
            descLabel.Text = hasDesc and descText or ""
            descLabel.Position = UDim2.fromOffset(0, height + capH)
            descLabel.Size = UDim2.new(1, 0, 0, 16)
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
        return TextService:GetTextSize("Ag", 11, FONT_ENUM.FONT_CODE, Vector2.new(10000, 10000)).Y
    end)
    local ok2, two = pcall(function()
        return TextService:GetTextSize("Ag\nAg", 11, FONT_ENUM.FONT_CODE, Vector2.new(10000, 10000)).Y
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
    local headerH = (title ~= "" or language ~= "" or showCopy) and 24 or 0
    local pad = 10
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
    card.BackgroundColor3 = theme.Background
    card.BackgroundTransparency = 0.2
    win:_corner(card, R_CHIP)
    win:_stroke(card, 1)
    win:_bind(card, "BackgroundColor3", "Background")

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
            statusLabel.TextColor3 = t.TextMuted or t.SubText
        end
    end

    if headerH > 0 then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(10, 0),
            Size = UDim2.new(1, -70, 0, headerH),
            BackgroundTransparency = 1,
            Text = title,
            FontFace = FONT_BOLD,
            TextSize = 11,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, card)
        win:_bind(titleLabel, "TextColor3", "TextMuted")

        statusLabel = win:_new("TextLabel", {
            Position = UDim2.new(1, -62, 0, 0),
            Size = UDim2.fromOffset(40, headerH),
            BackgroundTransparency = 1,
            Text = string.upper(language),
            FontFace = FONT_MED,
            TextSize = 10,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 8,
        }, card)

        if showCopy then
            copyBtn = win:_new("TextButton", {
                Position = UDim2.new(1, -28, 0, 2),
                Size = UDim2.fromOffset(20, 20),
                BackgroundColor3 = theme.Elevated,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 9,
            }, card)
            win:_corner(copyBtn, R_MICRO)
            copyIcon, copyIconIsText = createIcon(win, copyBtn, "copy", 13, {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromScale(0.5, 0.5),
                ZIndex = 9,
            })
            if copyIconIsText then
                win:_bind(copyIcon, "TextColor3", "TextMuted")
            else
                win:_bind(copyIcon, "ImageColor3", "TextMuted")
            end
        end
    end

    local codeBg = win:_new("Frame", {
        Position = UDim2.fromOffset(0, headerH),
        Size = UDim2.new(1, 0, 0, bodyH),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, card)

    local scroll = win:_new("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.fromOffset(0, 0),
        ScrollingDirection = Enum.ScrollingDirection.XY,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = theme.TextMuted,
        ClipsDescendants = true,
        ZIndex = 7,
    }, codeBg)
    win:_bind(scroll, "ScrollBarImageColor3", "TextMuted")

    local gutter = win:_new("TextLabel", {
        Position = UDim2.fromOffset(10, 8),
        Size = UDim2.fromOffset(26, 0),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_CODE,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextTransparency = 0.45,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 8,
        Visible = showNumbers,
    }, scroll)
    win:_bind(gutter, "TextColor3", "TextMuted")

    local textObj: any
    if editable then
        textObj = win:_new("TextBox", {
            Position = UDim2.fromOffset(10, 8),
            Size = UDim2.new(0, 200, 0, 0),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT_CODE,
            TextSize = 11,
            TextColor3 = theme.TextDim,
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
            Position = UDim2.fromOffset(10, 8),
            Size = UDim2.new(0, 200, 0, 0),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT_CODE,
            TextSize = 11,
            TextColor3 = theme.TextDim,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextWrapped = false,
            ZIndex = 8,
        }, scroll)
    end
    win:_bind(textObj, "TextColor3", "TextDim")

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
        local gutterW = showNumbers and (12 + digits * 6) or 0
        if showNumbers then
            local nums = {}
            for i = 1, lineTotal do
                nums[i] = tostring(i)
            end
            gutter.Text = table.concat(nums, "\n")
            gutter.Position = UDim2.fromOffset(10, 8)
            gutter.Size = UDim2.fromOffset(gutterW, lineTotal * lineH + 4)
            gutter.Visible = true
        else
            gutter.Visible = false
        end
        local textX = showNumbers and (10 + gutterW + 10) or 10
        local canvasY = math.max(bodyH - 2, lineTotal * lineH + 16)
        local textW = 240
        local ok, bounds = pcall(function()
            return TextService:GetTextSize(display, 11, FONT_ENUM.FONT_CODE, Vector2.new(100000, 100000))
        end)
        if ok and typeof(bounds) == "Vector2" then
            textW = bounds.X
        end
        textW = math.clamp(textW, 160, 6000)
        textObj.Position = UDim2.fromOffset(textX, 8)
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
        GetCode = function(self)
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
                    local col = statusLabel and statusLabel.TextColor3 or Library._theme.TextMuted
                    if copyIconIsText then
                        copyIcon.TextColor3 = Library._theme.TextMuted
                    else
                        copyIcon.ImageColor3 = Library._theme.TextMuted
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
    Width = 184,
    CardMenuWidth = 190,
    RowHeight = 26,
    SeparatorHeight = 7,
    DialogWidth = 340,
    PaletteWidth = 520,
    PaletteRow = 32,
    PaletteVisibleRows = 6,
    KeybindWidth = 210,
    KeybindRowHeight = 17,
    WatermarkHeight = 28,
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
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Visible = false,
        Active = false,
        ZIndex = 2,
    }, layers.tooltip)
    self:_new("UICorner", { CornerRadius = UDim.new(0, 5) }, frame)
    local stroke = self:_new("UIStroke", {
        Thickness = 1,
        Color = self._theme.Stroke,
        Transparency = 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)
    local label = self:_new("TextLabel", {
        Position = UDim2.fromOffset(8, 5),
        Size = UDim2.new(1, -16, 1, -10),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = self._theme.TextDim or self._theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        ZIndex = 3,
    }, frame)
    self._tooltipFrame = frame
    self._tooltipLabel = label
    self:_listenTheme(self._guiMaid, function(t)
        frame.BackgroundColor3 = t.Elevated
        stroke.Color = t.Stroke
        label.TextColor3 = t.TextDim or t.SubText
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
        return TextService:GetTextSize(text, 11, FONT_ENUM.FONT, Vector2.new(224, 1000))
    end)
    local textW, textH = 120, 14
    if ok and bounds and typeof(bounds) == "Vector2" then
        textW = math.clamp(math.ceil(bounds.X), 1, 224)
        textH = math.clamp(math.ceil(bounds.Y), 14, 1000)
    end
    label.Text = text
    label.TextWrapped = true
    label.TextYAlignment = Enum.TextYAlignment.Top
    local width = math.clamp(textW + 16, 24, 240)
    local height = math.clamp(textH + 10, 24, 1010)
    label.Size = UDim2.new(1, -16, 1, -10)
    label.Position = UDim2.fromOffset(8, 5)
    frame.Size = UDim2.fromOffset(width, height)
    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local p = position or self._pointer
    if not p then
        local okPos, mouse = pcall(function()
            return UserInputService:GetMouseLocation()
        end)
        p = (okPos and mouse) or Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    local x = p.X + 14
    local y = p.Y + 18
    if y + height > vp.Y - 6 then
        y = p.Y - height - 8
    end
    x = math.clamp(x, 6, math.max(6, vp.X - width - 6))
    y = math.clamp(y, 6, math.max(6, vp.Y - height - 6))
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
    local waitFor = tonumber(delay) or 0.5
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

function Window:ShowContextMenu(items: any, position: any?, opts: any?)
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

    local menuOpts: any = type(opts) == "table" and opts or {}
    local menuWidth = tonumber(type(opts) == "number" and opts or menuOpts.Width) or OVERLAY.Width
    menuWidth = math.clamp(menuWidth, 120, 320)
    local menuTitle = menuOpts.Title
    if menuTitle ~= nil then
        menuTitle = tostring(menuTitle)
        if menuTitle == "" then
            menuTitle = nil
        end
    end

    local entries = {}
    for _, item in ipairs(items) do
        if item == "-" or (type(item) == "table" and (item.Separator == true or item.Name == "-")) then
            entries[#entries + 1] = { separator = true }
        elseif type(item) == "table" then
            local name = item.Name or item.Title or item.Text or item.Label
            if name ~= nil then
                entries[#entries + 1] = {
                    name = tostring(name),
                    icon = item.Icon,
                    hint = item.Hint,
                    checked = item.Checked,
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

    -- Panel height is known before build so the menu can clamp against the viewport.
    local contentHeight = menuTitle and 20 or 0
    local itemCount = menuTitle and 1 or 0
    for _, entry in ipairs(entries) do
        contentHeight += entry.separator and OVERLAY.SeparatorHeight or OVERLAY.RowHeight
        itemCount += 1
    end
    local height = 8 + contentHeight + math.max(0, itemCount - 1) * 1

    local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local pos = position
    if type(pos) ~= "table" or pos.X == nil or pos.Y == nil then
        local okPos, mouse = pcall(function()
            return UserInputService:GetMouseLocation()
        end)
        pos = (okPos and mouse) or Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    local x = math.clamp(pos.X + 2, 8, math.max(8, vp.X - menuWidth - 8))
    local y = math.clamp(pos.Y + 2, 8, math.max(8, vp.Y - height - 8))

    local shadow = win:_new("Frame", {
        Position = UDim2.fromOffset(x, y + 4),
        Size = UDim2.fromOffset(menuWidth, height),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.62,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, layers.menu)
    win:_cornerIn(maid, shadow, R_CARD)
    bind(shadow, "BackgroundColor3", "Shadow")
    maid:Add(shadow)

    local panel = win:_new("Frame", {
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(menuWidth, height),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ClipsDescendants = false,
        Active = true,
        ZIndex = 2,
    }, layers.menu)
    win:_cornerIn(maid, panel, R_CARD)
    bind(panel, "BackgroundColor3", "Elevated")
    local panelStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 0.40,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, panel)
    bind(panelStroke, "Color", "Stroke")
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 4),
        PaddingLeft = UDim.new(0, 4),
        PaddingRight = UDim.new(0, 4),
    }, panel)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, 1),
    }, panel)
    local panelScale = win:_new("UIScale", { Scale = 0.96 }, panel)
    local scaleTween = TweenService:Create(panelScale, TweenInfo.new(0.14, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Scale = 1 })
    maid:Add(scaleTween)
    scaleTween:Play()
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

    local layoutOrder = 0
    if menuTitle then
        layoutOrder += 1
        local titleLabel = win:_new("TextLabel", {
            LayoutOrder = layoutOrder,
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            Text = menuTitle,
            FontFace = FONT_BOLD,
            TextSize = 11,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 5,
        }, panel)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 6),
            PaddingRight = UDim.new(0, 6),
        }, titleLabel)
        bind(titleLabel, "TextColor3", "TextMuted")
    end
    for _, entry in ipairs(entries) do
        layoutOrder += 1
        if entry.separator then
            local holder = win:_new("Frame", {
                LayoutOrder = layoutOrder,
                Size = UDim2.new(1, 0, 0, OVERLAY.SeparatorHeight),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                ZIndex = 3,
            }, panel)
            local line = win:_new("Frame", {
                Position = UDim2.new(0, 4, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                Size = UDim2.new(1, -8, 0, 1),
                BackgroundColor3 = theme.Divider,
                BorderSizePixel = 0,
                ZIndex = 4,
            }, holder)
            bind(line, "BackgroundColor3", "Divider")
        else
            local row = win:_new("TextButton", {
                LayoutOrder = layoutOrder,
                Size = UDim2.new(1, 0, 0, OVERLAY.RowHeight),
                BackgroundColor3 = theme.ElevatedHover,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 4,
            }, panel)
            win:_cornerIn(maid, row, 5)
            bind(row, "BackgroundColor3", "ElevatedHover")
            local padLeft = 8
            if entry.icon ~= nil and entry.icon ~= false then
                local obj, isText = createIcon(win, row, entry.icon, 14, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(0, 8, 0.5, 0),
                    ZIndex = 5,
                })
                local tint = entry.disabled and "TextDim" or (entry.danger and "Danger" or "TextDim")
                bind(obj, isText and "TextColor3" or "ImageColor3", tint ~= "TextDim" and tint or "TextDim")
                if entry.disabled then
                    if isText then
                        obj.TextTransparency = 0.6
                    else
                        obj.ImageTransparency = 0.6
                    end
                end
                padLeft = 30
            end
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(padLeft, 0),
                Size = UDim2.new(1, -(padLeft + 28), 1, 0),
                BackgroundTransparency = 1,
                Text = entry.name,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
            }, row)
            local tintKey = entry.danger and "Danger" or "Text"
            bind(label, "TextColor3", tintKey)
            if entry.disabled then
                label.TextTransparency = 0.6
            end
            if entry.checked ~= nil then
                local check, checkIsText = createIcon(win, row, "check", 13, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(1, -21, 0.5, 0),
                    ZIndex = 6,
                })
                bind(check, checkIsText and "TextColor3" or "ImageColor3", "Accent")
                if checkIsText then
                    check.TextTransparency = entry.checked and 0 or 1
                else
                    check.ImageTransparency = entry.checked and 0 or 1
                end
            elseif entry.hint ~= nil then
                local hint = win:_new("TextLabel", {
                    Position = UDim2.new(1, -68, 0, 0),
                    Size = UDim2.fromOffset(60, OVERLAY.RowHeight),
                    BackgroundTransparency = 1,
                    Text = tostring(entry.hint),
                    FontFace = FONT,
                    TextSize = 11,
                    TextColor3 = theme.TextMuted,
                    TextXAlignment = Enum.TextXAlignment.Right,
                    TextYAlignment = Enum.TextYAlignment.Center,
                    TextTruncate = Enum.TextTruncate.AtEnd,
                    ZIndex = 5,
                }, row)
                bind(hint, "TextColor3", "TextMuted")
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
        end
    end

    maid:Add(UserInputService.InputBegan:Connect(function(input, processed)
        if menu._closed then
            return
        end
        local ut = input.UserInputType
        if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.MouseButton2 or ut == Enum.UserInputType.Touch then
            local px, py = input.Position.X, input.Position.Y
            local inside = px >= x and px <= x + menuWidth and py >= y and py <= y + height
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
            Icon = "external-link",
            Disabled = not card._isUserTab,
            Callback = function()
                if card._floating then
                    card:Dock()
                else
                    card:PopOut()
                end
            end,
        },
        {
            Name = card._floating
                and ((card._panel and card._panel:IsMaximized()) and "Restore Panel" or "Maximize Panel")
                or (card._maximized and "Restore Card" or "Maximize Card"),
            Icon = ((card._floating and card._panel and card._panel:IsMaximized()) or (not card._floating and card._maximized))
                and "restore" or "maximize",
            Callback = function()
                if card._floating and card._panel and not card._panel._destroyed then
                    card._panel:ToggleMaximized()
                else
                    card:ToggleMaximized()
                end
            end,
        },
        {
            Name = "Tile Floating Modules",
            Icon = "layout-grid",
            Disabled = next(self._panels) == nil,
            Callback = function()
                self:ArrangeFloatingPanels("grid")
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
    return self:ShowContextMenu(items, position, { Width = OVERLAY.CardMenuWidth })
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
    local width = math.clamp(tonumber(options.Width) or OVERLAY.DialogWidth, 280, 520)
    local innerWidth = width - 32

    local titleText = tostring(options.Title or "Confirm")
    local contentText = tostring(options.Content or options.Body or options.Description or "")
    local hasContent = contentText ~= ""

    -- Input fields: legacy single Input plus Oasis-style Inputs list.
    local fieldSpecs = {}
    local function pushField(cfg: any)
        if cfg == true then
            cfg = {}
        end
        if type(cfg) ~= "table" then
            return
        end
        fieldSpecs[#fieldSpecs + 1] = {
            title = cfg.Title ~= nil and tostring(cfg.Title) or nil,
            placeholder = tostring(cfg.Placeholder or cfg.PlaceholderText or ""),
            value = tostring(cfg.Value ~= nil and cfg.Value or cfg.Default or ""),
            multiline = cfg.Multiline == true,
            height = tonumber(cfg.Height),
            monospace = cfg.Monospace == true or cfg.Mono == true,
            readonly = cfg.ReadOnly == true,
            maxLength = tonumber(cfg.MaxLength),
            focus = cfg.Focus,
            changed = cfg.Changed,
        }
    end
    if options.Input == true or type(options.Input) == "table" then
        pushField(options.Input == true and {} or options.Input)
    end
    if type(options.Inputs) == "table" then
        for _, group in ipairs(options.Inputs) do
            if type(group) == "table" and group.Title == nil and type(group[1]) == "table" then
                for _, sub in ipairs(group) do
                    pushField(sub)
                end
            else
                pushField(group)
            end
        end
    end

    local optionSpec: any = nil
    if type(options.Options) == "table" then
        local values = {}
        for _, v in ipairs(options.Options.Values or {}) do
            if type(v) == "table" then
                values[#values + 1] = {
                    title = tostring(v.Title or v.Name or v.Value or ""),
                    value = v.Value ~= nil and v.Value or v.Title or v.Name,
                    icon = v.Icon,
                }
            else
                values[#values + 1] = { title = tostring(v), value = v }
            end
        end
        if #values > 0 then
            optionSpec = {
                title = options.Options.Title ~= nil and tostring(options.Options.Title) or nil,
                values = values,
                maxVisible = math.max(1, tonumber(options.Options.MaxVisible) or 5),
                empty = tostring(options.Options.Empty or "No options"),
                callback = options.Options.Callback,
                selected = 1,
            }
            local default = options.Options.Default
            if default ~= nil then
                for i, v in ipairs(values) do
                    if v.value == default then
                        optionSpec.selected = i
                        break
                    end
                end
            end
        end
    end

    local toggleSpecs = {}
    if type(options.Toggles) == "table" then
        for _, t in ipairs(options.Toggles) do
            if type(t) == "table" then
                toggleSpecs[#toggleSpecs + 1] = {
                    title = tostring(t.Title or t.Name or ""),
                    value = t.Default == true,
                    callback = t.Callback,
                }
            end
        end
    end

    local buttons = {}
    if type(options.Buttons) == "table" and #options.Buttons > 0 then
        for _, b in ipairs(options.Buttons) do
            if type(b) == "string" then
                b = { Name = b }
            end
            if type(b) == "table" and (b.Name or b.Title or b.Text or b.Label) then
                buttons[#buttons + 1] = {
                    name = tostring(b.Name or b.Title or b.Text or b.Label),
                    style = string.lower(tostring(b.Style or "default")),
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

    -- Scrim: pure black fading to 0.45, no click-to-dismiss.
    local scrim = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = zBase,
    }, layers.modal)
    maid:Add(scrim)

    local card = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = zBase + 2,
    }, scrim)
    win:_cornerIn(maid, card, R_PANEL)
    bind(card, "BackgroundColor3", "Elevated")
    local cardStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(cardStroke, "Color", "Stroke")
    bind(cardStroke, "Transparency", "StrokeTransparency")
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 16),
        PaddingBottom = UDim.new(0, 16),
        PaddingLeft = UDim.new(0, 16),
        PaddingRight = UDim.new(0, 16),
    }, card)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Top,
        Padding = UDim.new(0, 10),
    }, card)
    local cardScale = win:_new("UIScale", { Scale = 0.94 }, card)

    -- Header
    local header = win:_new("Frame", {
        LayoutOrder = 1,
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = zBase + 3,
    }, card)
    local headerPad = 0
    if options.Icon ~= nil and options.Icon ~= false then
        local iconObj, iconIsText = createIcon(win, header, options.Icon, 18, {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 0, 0.5, 0),
            ZIndex = zBase + 4,
        })
        bind(iconObj, iconIsText and "TextColor3" or "ImageColor3", "Accent")
        headerPad = 26
    end
    local titleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(headerPad, 0),
        Size = UDim2.new(1, -headerPad, 1, 0),
        BackgroundTransparency = 1,
        Text = titleText,
        FontFace = FONT_BOLD,
        TextSize = 15,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = zBase + 3,
    }, header)
    bind(titleLabel, "TextColor3", "Text")

    local contentLabel = win:_new("TextLabel", {
        LayoutOrder = 2,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = contentText,
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.TextDim or theme.SubText,
        TextWrapped = true,
        RichText = true,
        Visible = hasContent,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = zBase + 3,
    }, card)
    bind(contentLabel, "TextColor3", "TextDim")

    local handle: any = { Frame = card, Closed = false, Result = nil }
    local boxes = {}
    local boxSpecs = {}
    local primaryButton: any = nil
    local closed = false
    local finish: any = nil
    local openFade: any = nil
    local openScale: any = nil
    local refreshOptionRows: any = nil

    local function inputValue(): any
        return boxes[1] and boxes[1].Text or nil
    end

    -- Input fields
    if #fieldSpecs > 0 then
        local inputWrap = win:_new("Frame", {
            LayoutOrder = 3,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ZIndex = zBase + 3,
        }, card)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 8),
        }, inputWrap)

        local innerY = 1080
        if win._root and win._root.Parent then
            local okAbs, abs = pcall(function()
                return win._root.AbsoluteSize
            end)
            if okAbs and abs and abs.Y > 0 then
                innerY = abs.Y
            end
        end

        local order = 0
        for index, spec in ipairs(fieldSpecs) do
            if spec.title then
                order += 1
                local cap = win:_new("TextLabel", {
                    LayoutOrder = order,
                    Size = UDim2.new(1, 0, 0, 14),
                    BackgroundTransparency = 1,
                    Text = spec.title,
                    FontFace = FONT_MED,
                    TextSize = 11,
                    TextColor3 = theme.TextDim or theme.SubText,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    ZIndex = zBase + 3,
                }, inputWrap)
                bind(cap, "TextColor3", "TextDim")
            end
            order += 1
            local fieldHeight = 30
            if spec.multiline then
                fieldHeight = math.clamp(spec.height or 160, 60, math.max(60, innerY - 170))
            end
            local field = win:_new("Frame", {
                LayoutOrder = order,
                Size = UDim2.new(1, 0, 0, fieldHeight),
                BackgroundColor3 = theme.Surface,
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                ZIndex = zBase + 3,
            }, inputWrap)
            win:_cornerIn(maid, field, R_CARD)
            bind(field, "BackgroundColor3", "Surface")
            local fieldStroke = win:_new("UIStroke", {
                Thickness = 1,
                Color = theme.Stroke,
                Transparency = theme.StrokeTransparency,
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            }, field)
            bind(fieldStroke, "Color", "Stroke")
            bind(fieldStroke, "Transparency", "StrokeTransparency")

            local box = win:_new("TextBox", {
                Position = spec.multiline and UDim2.fromOffset(8, 6) or UDim2.fromOffset(10, 0),
                Size = spec.multiline and UDim2.new(1, -16, 1, -12) or UDim2.new(1, -20, 1, 0),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = spec.value,
                PlaceholderText = spec.placeholder,
                PlaceholderColor3 = theme.TextMuted,
                TextColor3 = theme.Text,
                FontFace = spec.monospace and FONT_CODE or FONT_MED,
                TextSize = 12,
                ClearTextOnFocus = false,
                MultiLine = spec.multiline,
                TextWrapped = spec.multiline,
                TextEditable = not spec.readonly,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = spec.multiline and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
                ZIndex = zBase + 4,
            }, field)
            if spec.maxLength then
                box.MaxLength = spec.maxLength
            end
            bind(box, "TextColor3", "Text")
            bind(box, "PlaceholderColor3", "TextMuted")
            maid:Add(box.Focused:Connect(function()
                fieldStroke.Color = lib._theme.Accent
                fieldStroke.Transparency = 0
            end))
            maid:Add(box.FocusLost:Connect(function(enterPressed)
                fieldStroke.Color = lib._theme.Stroke
                fieldStroke.Transparency = lib._theme.StrokeTransparency
                if enterPressed and not spec.multiline and primaryButton then
                    finish(primaryButton.def, false)
                end
            end))
            if type(spec.changed) == "function" then
                maid:Add(box:GetPropertyChangedSignal("Text"):Connect(function()
                    if not closed then
                        safeCall(spec.changed, box.Text, handle)
                    end
                end))
            end
            boxes[#boxes + 1] = box
            boxSpecs[#boxSpecs + 1] = spec
        end
    end

    -- Option picker rows
    if optionSpec then
        local optWrap = win:_new("Frame", {
            LayoutOrder = 4,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            ZIndex = zBase + 3,
        }, card)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 4),
        }, optWrap)
        if optionSpec.title then
            local cap = win:_new("TextLabel", {
                LayoutOrder = 1,
                Size = UDim2.new(1, 0, 0, 14),
                BackgroundTransparency = 1,
                Text = optionSpec.title,
                FontFace = FONT_MED,
                TextSize = 11,
                TextColor3 = theme.TextDim or theme.SubText,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = zBase + 3,
            }, optWrap)
            bind(cap, "TextColor3", "TextDim")
        end
        local values = optionSpec.values
        local visibleCount = math.min(#values, optionSpec.maxVisible)
        local listHeight = visibleCount * 26 + math.max(0, visibleCount - 1) * 2 + 6
        local list = win:_new("ScrollingFrame", {
            LayoutOrder = 2,
            Size = UDim2.new(1, 0, 0, listHeight),
            BackgroundColor3 = theme.Surface,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            ScrollBarThickness = 4,
            ScrollBarImageColor3 = theme.TextMuted,
            ScrollingDirection = Enum.ScrollingDirection.Y,
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            ZIndex = zBase + 3,
        }, optWrap)
        win:_cornerIn(maid, list, R_CARD)
        bind(list, "BackgroundColor3", "Surface")
        bind(list, "ScrollBarImageColor3", "TextMuted")
        local listStroke = win:_new("UIStroke", {
            Thickness = 1,
            Color = theme.Stroke,
            Transparency = theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, list)
        bind(listStroke, "Color", "Stroke")
        win:_new("UIPadding", {
            PaddingTop = UDim.new(0, 3),
            PaddingBottom = UDim.new(0, 3),
            PaddingLeft = UDim.new(0, 3),
            PaddingRight = UDim.new(0, 3),
        }, list)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 2),
        }, list)
        local optionRows = {}
        local function refreshOptions()
            for i, rowData in ipairs(optionRows) do
                local selected = (optionSpec.selected == i)
                rowData.row.BackgroundTransparency = selected and 0.55 or 1
                if rowData.checkIsText then
                    rowData.check.TextTransparency = selected and 0 or 1
                else
                    rowData.check.ImageTransparency = selected and 0 or 1
                end
            end
        end
        refreshOptionRows = refreshOptions
        for i, value in ipairs(values) do
            local row = win:_new("TextButton", {
                LayoutOrder = i,
                Size = UDim2.new(1, 0, 0, 26),
                BackgroundColor3 = theme.ElevatedHover,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = zBase + 4,
            }, list)
            win:_cornerIn(maid, row, 5)
            bind(row, "BackgroundColor3", "ElevatedHover")
            if value.icon ~= nil and value.icon ~= false then
                local iconObj, iconIsText = createIcon(win, row, value.icon, 13, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(0, 10, 0.5, 0),
                    ZIndex = zBase + 5,
                })
                bind(iconObj, iconIsText and "TextColor3" or "ImageColor3", "TextDim")
            end
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(26, 0),
                Size = UDim2.new(1, -52, 1, 0),
                BackgroundTransparency = 1,
                Text = value.title,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = zBase + 5,
            }, row)
            bind(label, "TextColor3", "Text")
            local check, checkIsText = createIcon(win, row, "check", 12, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(1, -14, 0.5, 0),
                ZIndex = zBase + 5,
            })
            bind(check, checkIsText and "TextColor3" or "ImageColor3", "Accent")
            optionRows[i] = { row = row, check = check, checkIsText = checkIsText }
            maid:Add(row.MouseEnter:Connect(function()
                if optionSpec.selected ~= i then
                    row.BackgroundTransparency = 0
                end
            end))
            maid:Add(row.MouseLeave:Connect(function()
                if optionSpec.selected ~= i then
                    row.BackgroundTransparency = 1
                end
            end))
            maid:Add(row.MouseButton1Click:Connect(function()
                if closed then
                    return
                end
                optionSpec.selected = i
                refreshOptions()
                safeCall(optionSpec.callback, value.value, i, handle)
            end))
        end
        refreshOptions()
    end

    -- Toggles
    if #toggleSpecs > 0 then
        local toggleWrap = win:_new("Frame", {
            LayoutOrder = 5,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            ZIndex = zBase + 3,
        }, card)
        win:_new("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 6),
        }, toggleWrap)
        local togglePainters = {}
        for i, spec in ipairs(toggleSpecs) do
            local row = win:_new("TextButton", {
                LayoutOrder = i,
                Size = UDim2.new(1, 0, 0, 30),
                BackgroundColor3 = theme.Surface,
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = zBase + 3,
            }, toggleWrap)
            win:_cornerIn(maid, row, R_CARD)
            bind(row, "BackgroundColor3", "Surface")
            local rowStroke = win:_new("UIStroke", {
                Thickness = 1,
                Color = theme.Stroke,
                Transparency = theme.StrokeTransparency,
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            }, row)
            bind(rowStroke, "Color", "Stroke")
            bind(rowStroke, "Transparency", "StrokeTransparency")
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(10, 0),
                Size = UDim2.new(1, -60, 1, 0),
                BackgroundTransparency = 1,
                Text = spec.title,
                FontFace = FONT_MED,
                TextSize = 12,
                TextColor3 = theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                ZIndex = zBase + 4,
            }, row)
            bind(label, "TextColor3", "Text")
            local track = win:_new("Frame", {
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.fromOffset(30, 16),
                BackgroundColor3 = theme.Elevated,
                BackgroundTransparency = 0,
                BorderSizePixel = 0,
                ZIndex = zBase + 4,
            }, row)
            win:_cornerIn(maid, track, 8)
            local knob = win:_new("Frame", {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 3, 0.5, 0),
                Size = UDim2.fromOffset(10, 10),
                BackgroundColor3 = theme.TextDim or theme.SubText,
                BorderSizePixel = 0,
                ZIndex = zBase + 5,
            }, track)
            win:_cornerIn(maid, knob, 5)
            local function paint()
                local t = lib._theme
                if spec.value then
                    track.BackgroundColor3 = t.Accent
                    knob.BackgroundColor3 = t.OnAccent
                    knob.Position = UDim2.new(0, 17, 0.5, 0)
                else
                    track.BackgroundColor3 = t.Elevated
                    knob.BackgroundColor3 = t.TextDim or t.SubText
                    knob.Position = UDim2.new(0, 3, 0.5, 0)
                end
            end
            paint()
            togglePainters[#togglePainters + 1] = paint
            maid:Add(row.MouseButton1Click:Connect(function()
                if closed then
                    return
                end
                spec.value = not spec.value
                paint()
                safeCall(spec.callback, spec.value, handle)
            end))
        end
        lib:_listenTheme(maid, function()
            for _, paint in ipairs(togglePainters) do
                paint()
            end
        end)
    end

    local errorLabel = win:_new("TextLabel", {
        LayoutOrder = 6,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.Danger,
        TextWrapped = true,
        Visible = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = zBase + 3,
    }, card)
    bind(errorLabel, "TextColor3", "Danger")

    local function removeFromDialogs()
        for i = #win._dialogs, 1, -1 do
            if win._dialogs[i] == handle then
                table.remove(win._dialogs, i)
            end
        end
    end

    local function closeVisuals()
        if openFade then
            pcall(openFade.Cancel, openFade)
            openFade = nil
        end
        if openScale then
            pcall(openScale.Cancel, openScale)
            openScale = nil
        end
        local fade = TweenService:Create(scrim, TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
        local shrink = TweenService:Create(cardScale, TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 0.94 })
        fade:Play()
        shrink:Play()
        task.delay(0.16, function()
            maid:Destroy()
        end)
    end

    finish = function(button: any, isCancel: boolean)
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

    -- Buttons: right aligned, auto width (min 72), h30, r8, 12 SemiBold.
    local buttonRow = win:_new("Frame", {
        LayoutOrder = 7,
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = zBase + 3,
    }, card)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 8),
    }, buttonRow)

    local primaryCandidate = nil
    for i, b in ipairs(buttons) do
        local isPrimary = b.style == "primary"
        local isDanger = b.style == "danger" or b.danger
        local bgKey, fgKey = "ElevatedHover", "Text"
        if isPrimary then
            bgKey, fgKey = "Accent", "OnAccent"
        elseif isDanger then
            bgKey, fgKey = "Danger", "OnAccent"
        end
        local button = win:_new("TextButton", {
            LayoutOrder = i,
            Size = UDim2.new(0, 72, 0, 30),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = theme[bgKey],
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            Text = b.name,
            FontFace = FONT_BOLD,
            TextSize = 12,
            TextColor3 = theme[fgKey],
            AutoButtonColor = false,
            ZIndex = zBase + 4,
        }, buttonRow)
        win:_cornerIn(maid, button, R_CARD)
        win:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 14),
            PaddingRight = UDim.new(0, 14),
        }, button)
        bind(button, "BackgroundColor3", bgKey)
        bind(button, "TextColor3", fgKey)
        if b.disabled then
            button.Active = false
            button.TextTransparency = 0.45
        else
            maid:Add(button.MouseEnter:Connect(function()
                local t = lib._theme
                button.BackgroundColor3 = t[bgKey]:Lerp(t.Text, 0.1)
            end))
            maid:Add(button.MouseLeave:Connect(function()
                button.BackgroundColor3 = lib._theme[bgKey]
            end))
            maid:Add(button.MouseButton1Click:Connect(function()
                finish(b, false)
            end))
            if b.isConfirm then
                primaryCandidate = { def = b, button = button }
            elseif isPrimary and primaryCandidate == nil then
                primaryCandidate = { def = b, button = button }
            end
        end
    end
    primaryButton = primaryCandidate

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
        local value = tostring(text or "")
        contentLabel.Text = value
        contentLabel.Visible = value ~= ""
    end
    handle.SetValue = function(_, a: any, b: any)
        if b == nil then
            if boxes[1] then
                boxes[1].Text = tostring(a or "")
            end
            return
        end
        local box = boxes[tonumber(a) or 1]
        if box then
            box.Text = tostring(b or "")
        end
    end
    handle.GetValue = function(_, index: any)
        local box = boxes[tonumber(index) or 1]
        return box and box.Text or nil
    end
    handle.SetError = function(_, text: any)
        local value = text ~= nil and tostring(text) or ""
        errorLabel.Text = value
        errorLabel.Visible = value ~= ""
    end
    handle.GetOption = function(_, index: any)
        if not optionSpec then
            return nil
        end
        local i = tonumber(index) or optionSpec.selected
        local v = optionSpec.values[i]
        return v and v.value or nil
    end
    handle.SetOption = function(_, index: any)
        if not optionSpec then
            return
        end
        local i = math.clamp(tonumber(index) or 1, 1, #optionSpec.values)
        optionSpec.selected = i
        if refreshOptionRows then
            refreshOptionRows()
        end
    end
    handle.GetToggle = function(_, index: any)
        local i = tonumber(index) or 1
        local spec = toggleSpecs[i]
        return spec and spec.value or false
    end
    handle.SetToggle = function(_, index: any, value: any)
        local i = tonumber(index) or 1
        local spec = toggleSpecs[i]
        if spec then
            spec.value = value == true
        end
    end

    self._dialogs[#self._dialogs + 1] = handle

    -- Entrance animation
    openFade = TweenService:Create(scrim, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 0.45 })
    openScale = TweenService:Create(cardScale, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
    openFade:Play()
    openScale:Play()

    for index, box in ipairs(boxes) do
        local spec = boxSpecs[index]
        if not spec.readonly and (spec.focus == true or (spec.focus == nil and index == 1)) then
            task.defer(function()
                if box.Parent then
                    pcall(function()
                        box:CaptureFocus()
                    end)
                end
            end)
            break
        end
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
        Icon = options.Icon,
        Width = options.Width,
        Input = options.Input,
        Inputs = options.Inputs,
        Options = options.Options,
        Toggles = options.Toggles,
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
    local height = 16 + (hasTitle and 20 or 0) + (hasTitle and hasText and 6 or 0) + (hasText and 16 or 0) + 12 + 4 + 16
    local cardHeight = height

    local scrim = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = zBase,
    }, layers.modal)
    maid:Add(scrim)

    local card = win:_new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, cardHeight),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = zBase + 2,
    }, scrim)
    win:_cornerIn(maid, card, R_PANEL)
    bind(card, "BackgroundColor3", "Elevated")
    local cardStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, card)
    bind(cardStroke, "Color", "Stroke")
    bind(cardStroke, "Transparency", "StrokeTransparency")
    local cardScale = win:_new("UIScale", { Scale = 0.96 }, card)

    local cursor = 16
    local titleLabel = nil
    if hasTitle then
        titleLabel = win:_new("TextLabel", {
            Position = UDim2.fromOffset(16, cursor),
            Size = UDim2.new(1, -32, 0, 20),
            BackgroundTransparency = 1,
            Text = titleText,
            FontFace = FONT_BOLD,
            TextSize = 15,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = zBase + 3,
        }, card)
        bind(titleLabel, "TextColor3", "Text")
        cursor += 20
        if hasText then
            cursor += 6
        end
    end
    local textLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(16, cursor),
        Size = UDim2.new(1, -32, 0, 16),
        BackgroundTransparency = 1,
        Text = textText,
        FontFace = FONT,
        TextSize = 12,
        TextColor3 = theme.TextDim or theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = hasText,
        ZIndex = zBase + 3,
    }, card)
    bind(textLabel, "TextColor3", "TextDim")
    cursor += 16 + 12
    local trackY = cursor
    local track = win:_new("Frame", {
        Position = UDim2.fromOffset(16, trackY),
        Size = UDim2.new(1, -32, 0, 4),
        BackgroundColor3 = theme.Elevated,
        BorderSizePixel = 0,
        ZIndex = zBase + 3,
    }, card)
    win:_cornerIn(maid, track, 2)
    bind(track, "BackgroundColor3", "Elevated")
    local fill = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = zBase + 4,
    }, track)
    win:_cornerIn(maid, fill, 2)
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

    TweenService:Create(scrim, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 0.45 }):Play()
    TweenService:Create(cardScale, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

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
        local fade = TweenService:Create(scrim, TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
        local shrink = TweenService:Create(cardScale, TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 0.96 })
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
                Position = UDim2.fromOffset(16, 16),
                Size = UDim2.new(1, -32, 0, 20),
                BackgroundTransparency = 1,
                Text = value,
                FontFace = FONT_BOLD,
                TextSize = 15,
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
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Active = true,
        ZIndex = 1,
    }, layers.palette)
    maid:Add(scrim)

    local panel = win:_new("Frame", {
        Position = UDim2.fromOffset(math.floor((vp.X - PANEL_W) / 2), 0),
        Size = UDim2.fromOffset(PANEL_W, 124),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 3,
    }, layers.palette)
    win:_cornerIn(maid, panel, R_PANEL)
    bind(panel, "BackgroundColor3", "Elevated")
    local panelStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 0.40,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, panel)
    bind(panelStroke, "Color", "Stroke")
    maid:Add(panel)

    local searchField = win:_new("Frame", {
        Position = UDim2.fromOffset(8, 8),
        Size = UDim2.new(1, -16, 0, 32),
        BackgroundColor3 = theme.Surface,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)
    win:_cornerIn(maid, searchField, R_CHIP)
    bind(searchField, "BackgroundColor3", "Surface")
    local searchStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = theme.StrokeTransparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, searchField)
    bind(searchStroke, "Color", "Stroke")
    bind(searchStroke, "Transparency", "StrokeTransparency")

    local searchIcon, searchIsText, searchTint = createIcon(win, searchField, "search", 14, {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.fromOffset(10, 16),
        ZIndex = 5,
    })
    bind(searchIcon, searchIsText and "TextColor3" or "ImageColor3", "TextMuted")

    local box = win:_new("TextBox", {
        Position = UDim2.fromOffset(30, 0),
        Size = UDim2.new(1, -40, 1, 0),
        BackgroundTransparency = 1,
        Text = tostring(initialQuery or ""),
        PlaceholderText = "Type a command…",
        PlaceholderColor3 = theme.TextMuted,
        TextColor3 = theme.Text,
        FontFace = FONT_MED,
        TextSize = 12,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 5,
    }, searchField)
    bind(box, "TextColor3", "Text")
    bind(box, "PlaceholderColor3", "TextMuted")

    local list = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(8, 46),
        Size = UDim2.new(1, -16, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.TextMuted,
        ScrollBarImageTransparency = 0.35,
        ClipsDescendants = true,
        Active = true,
        ZIndex = 4,
    }, panel)
    bind(list, "ScrollBarImageColor3", "TextMuted")

    local footer = win:_new("TextLabel", {
        Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -24, 0, 16),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 4,
    }, panel)
    bind(footer, "TextColor3", "TextMuted")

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
                BackgroundColor3 = theme.ElevatedHover,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 5,
            }, list)
            win:_cornerIn(maid, rowBtn, R_CHIP)
            bind(rowBtn, "BackgroundColor3", "ElevatedHover")
            local iconObj, isText = createIcon(win, rowBtn, entry.Icon or "default", 14, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 12, 0.5, 0),
                ZIndex = 6,
            })
            bind(iconObj, isText and "TextColor3" or "ImageColor3", "TextDim")
            local label = win:_new("TextLabel", {
                Position = UDim2.fromOffset(34, 0),
                Size = UDim2.new(0.62, -34, 1, 0),
                BackgroundTransparency = 1,
                Text = tostring(entry.Name),
                FontFace = FONT_MED,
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
                FontFace = FONT_BOLD,
                TextSize = 10,
                TextColor3 = theme.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Right,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 6,
            }, rowBtn)
            bind(caption, "TextColor3", "TextMuted")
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
        local footerY = 46 + visibleH + 4
        footer.Position = UDim2.fromOffset(12, footerY)
        footer.Text = #results == 0
            and "No matching commands"
            or string.format("↑↓ navigate  ·  Enter run  ·  Esc close    %d result%s", #results, #results == 1 and "" or "s")
        panel.Size = UDim2.fromOffset(PANEL_W, footerY + 16 + 8)

        if #results == 0 then
            local empty = win:_new("TextLabel", {
                Position = UDim2.fromOffset(0, 4),
                Size = UDim2.new(1, 0, 0, ROW_H),
                BackgroundTransparency = 1,
                Text = "No commands match \"" .. tostring(box.Text or "") .. "\"",
                FontFace = FONT,
                TextSize = 12,
                TextColor3 = theme.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Center,
                TextYAlignment = Enum.TextYAlignment.Center,
                ZIndex = 5,
            }, list)
            bind(empty, "TextColor3", "TextMuted")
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
    local kbWidth = tonumber(frame:GetAttribute("KbWidth")) or OVERLAY.KeybindWidth
    local rowH = OVERLAY.KeybindRowHeight
    local gap = 6
    local y = 0

    local function addCaption(text: string)
        local caption = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, y),
            Size = UDim2.new(1, 0, 0, 14),
            BackgroundTransparency = 1,
            Text = string.upper(text),
            FontFace = FONT_BOLD,
            TextSize = 9,
            TextColor3 = lib._theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 5,
        }, rowsHolder)
        lib:_bindTo(self, rowMaid, caption, "TextColor3", "TextMuted")
        y += 18
    end

    local function addRow(entry: any)
        local row = self:_new("Frame", {
            Position = UDim2.fromOffset(0, y),
            Size = UDim2.new(1, 0, 0, rowH),
            BackgroundTransparency = 1,
            ZIndex = 4,
        }, rowsHolder)
        local nameLabel = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, -112, 1, 0),
            BackgroundTransparency = 1,
            Text = entry.Name,
            FontFace = FONT_MED,
            TextSize = 11,
            TextColor3 = lib._theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 5,
        }, row)
        lib:_bindTo(self, rowMaid, nameLabel, "TextColor3", "Text")

        local modeLabel = self:_new("TextLabel", {
            Position = UDim2.new(1, -40, 0, 0),
            Size = UDim2.fromOffset(40, rowH),
            BackgroundTransparency = 1,
            Text = entry.Mode,
            FontFace = FONT,
            TextSize = 10,
            TextColor3 = lib._theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 5,
        }, row)
        lib:_bindTo(self, rowMaid, modeLabel, "TextColor3", "TextMuted")

        local pill = self:_new("Frame", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -46, 0.5, 0),
            Size = UDim2.new(0, 0, 0, 15),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = lib._theme.Elevated,
            BackgroundTransparency = 0.2,
            BorderSizePixel = 0,
            ZIndex = 5,
        }, row)
        self:_cornerIn(rowMaid, pill, R_MICRO)
        self:_new("UIPadding", {
            PaddingLeft = UDim.new(0, 5),
            PaddingRight = UDim.new(0, 5),
        }, pill)
        local keyLabel = self:_new("TextLabel", {
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = entry.Key,
            FontFace = FONT_BOLD,
            TextSize = 10,
            TextColor3 = lib._theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 6,
        }, pill)
        local active = false
        local function paintPill()
            local t = lib._theme
            pill.BackgroundColor3 = active and t.Accent or t.Elevated
            pill.BackgroundTransparency = active and 0.75 or 0.2
            keyLabel.TextColor3 = active and t.Accent or t.TextMuted
        end
        paintPill()
        lib:_listenTheme(rowMaid, function()
            paintPill()
        end)

        local keyName = tostring(entry.Key or ""):match("([^+]+)$")
        keyName = keyName and keyName:match("^%s*(.-)%s*$") or ""
        if keyName ~= "" then
            local lowerKey = string.lower(keyName)
            rowMaid:Add(UserInputService.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.Keyboard and string.lower(input.KeyCode.Name) == lowerKey then
                    active = true
                    paintPill()
                end
            end))
            rowMaid:Add(UserInputService.InputEnded:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.Keyboard and string.lower(input.KeyCode.Name) == lowerKey then
                    active = false
                    paintPill()
                end
            end))
        end
        y += rowH + gap
    end

    local groupModes = self._keybindOverlayGroup == true
    local lastMode = nil
    for i = 1, shown do
        local entry = entries[i]
        if groupModes and entry.Mode ~= lastMode then
            addCaption(entry.Mode)
            lastMode = entry.Mode
        end
        addRow(entry)
    end

    local contentHeight = 0
    if shown > 0 then
        contentHeight = math.max(0, y - gap)
    else
        local empty = self:_new("TextLabel", {
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, 0, 0, 16),
            BackgroundTransparency = 1,
            Text = "No active keybinds",
            FontFace = FONT,
            TextSize = 11,
            TextColor3 = lib._theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 5,
        }, rowsHolder)
        lib:_bindTo(self, rowMaid, empty, "TextColor3", "TextMuted")
        contentHeight = 16
    end

    local countLabel = self._keybindOverlayCount
    if countLabel then
        countLabel.Text = tostring(#entries)
    end
    rowsHolder.Size = UDim2.new(1, 0, 0, contentHeight)
    local extraH = #entries > shown and 16 or 0
    local moreLabel = self._keybindOverlayMore
    if moreLabel then
        moreLabel.Visible = extraH > 0
        moreLabel.Position = UDim2.fromOffset(10, 40 + contentHeight + 2)
        moreLabel.Text = string.format("+%d more", #entries - shown)
    end
    frame.Size = UDim2.fromOffset(kbWidth, 40 + contentHeight + extraH + 9)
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
        self._keybindOverlayGroup = (self.Options and (self.Options.KeybindOverlayGroup == true or self.Options.KeybindGroup == true)) or false
        local kbWidth = OVERLAY.KeybindWidth
        if self.Options then
            local customWidth = tonumber(self.Options.KeybindOverlayWidth or self.Options.KeybindWidth)
            if customWidth then
                kbWidth = math.clamp(customWidth, 160, 340)
            end
        end
        local frame = self:_new("Frame", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -16, 0, 72),
            Size = UDim2.fromOffset(kbWidth, 92),
            BackgroundColor3 = theme.Surface,
            BackgroundTransparency = 0.12,
            BorderSizePixel = 0,
            ZIndex = 3,
        }, layers.keybinds)
        frame:SetAttribute("KbWidth", kbWidth)
        self:_cornerIn(kbMaid, frame, R_CARD)
        lib:_bindTo(self, kbMaid, frame, "BackgroundColor3", "Surface")
        local frameStroke = self:_new("UIStroke", {
            Thickness = 1,
            Color = theme.Stroke,
            Transparency = theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, frame)
        lib:_bindTo(self, kbMaid, frameStroke, "Color", "Stroke")
        lib:_bindTo(self, kbMaid, frameStroke, "Transparency", "StrokeTransparency")
        self._keybindOverlay = frame

        local keyIcon, keyIconIsText = createIcon(self, frame, "keyboard", 13, {
            AnchorPoint = Vector2.new(0, 0),
            Position = UDim2.fromOffset(10, 11),
            ZIndex = 4,
        })
        lib:_bindTo(self, kbMaid, keyIcon, keyIconIsText and "TextColor3" or "ImageColor3", "Accent")

        local title = self:_new("TextLabel", {
            Position = UDim2.fromOffset(30, 8),
            Size = UDim2.new(1, -120, 0, 18),
            BackgroundTransparency = 1,
            Text = "Keybinds",
            FontFace = FONT_BOLD,
            TextSize = 12,
            TextColor3 = theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, title, "TextColor3", "Text")
        local count = self:_new("TextLabel", {
            Position = UDim2.new(1, -66, 0, 8),
            Size = UDim2.new(0, 40, 0, 18),
            BackgroundTransparency = 1,
            Text = "0",
            FontFace = FONT_BOLD,
            TextSize = 10,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Right,
            TextYAlignment = Enum.TextYAlignment.Center,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, count, "TextColor3", "TextMuted")
        self._keybindOverlayCount = count

        local closeBtn = self:_new("TextButton", {
            Position = UDim2.new(1, -22, 0, 6),
            Size = UDim2.fromOffset(16, 16),
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = ICON_GLYPHS.close,
            FontFace = FONT_MED,
            TextSize = 12,
            TextColor3 = theme.TextMuted,
            AutoButtonColor = false,
            ZIndex = 5,
        }, frame)
        self:_cornerIn(kbMaid, closeBtn, R_MICRO)
        lib:_bindTo(self, kbMaid, closeBtn, "TextColor3", "TextMuted")
        lib:_bindTo(self, kbMaid, closeBtn, "BackgroundColor3", "ElevatedHover")
        kbMaid:Add(closeBtn.MouseEnter:Connect(function()
            closeBtn.BackgroundTransparency = 0
            closeBtn.TextColor3 = lib._theme.Text
        end))
        kbMaid:Add(closeBtn.MouseLeave:Connect(function()
            closeBtn.BackgroundTransparency = 1
            closeBtn.TextColor3 = lib._theme.TextMuted
        end))
        kbMaid:Add(closeBtn.MouseButton1Click:Connect(function()
            self:SetKeybindOverlay(false)
        end))

        local hairline = self:_new("Frame", {
            Position = UDim2.fromOffset(10, 34),
            Size = UDim2.new(1, -20, 0, 1),
            BackgroundColor3 = theme.Stroke,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, hairline, "BackgroundColor3", "Stroke")
        self:_new("UIGradient", {
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.65),
                NumberSequenceKeypoint.new(0.5, 0.1),
                NumberSequenceKeypoint.new(1, 0.65),
            }),
        }, hairline)

        local rowsHolder = self:_new("Frame", {
            Position = UDim2.fromOffset(10, 40),
            Size = UDim2.new(1, -20, 0, 17),
            BackgroundTransparency = 1,
            ZIndex = 4,
        }, frame)
        self._keybindOverlayRows = rowsHolder

        local more = self:_new("TextLabel", {
            Position = UDim2.fromOffset(10, 60),
            Size = UDim2.new(1, -20, 0, 14),
            BackgroundTransparency = 1,
            Text = "",
            FontFace = FONT,
            TextSize = 10,
            TextColor3 = theme.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            Visible = false,
            ZIndex = 4,
        }, frame)
        lib:_bindTo(self, kbMaid, more, "TextColor3", "TextMuted")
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
        Size = UDim2.fromOffset(140, OVERLAY.WatermarkHeight),
        BackgroundColor3 = theme.Surface,
        BackgroundTransparency = 0.12,
        BorderSizePixel = 0,
        Active = false,
        ZIndex = 2,
    }, layers.watermark)
    win:_cornerIn(maid, frame, 7)
    bind(frame, "BackgroundColor3", "Surface")
    local frameStroke = win:_new("UIStroke", {
        Thickness = 1,
        Color = theme.Stroke,
        Transparency = 0.55,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, frame)
    lib:_bindTo(win, maid, frameStroke, "Color", "Stroke")
    maid:Add(frame)

    local iconObj, iconIsText = nil, false
    if iconKey ~= nil and iconKey ~= false then
        iconObj, iconIsText = createIcon(win, frame, iconKey, 14, {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 12, 0, OVERLAY.WatermarkHeight / 2),
            ZIndex = 3,
        })
        if accent then
            if iconIsText then
                iconObj.TextColor3 = Color3.new(1, 1, 1)
            else
                iconObj.ImageColor3 = Color3.new(1, 1, 1)
            end
            local gradient = win:_new("UIGradient", {
                Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, theme.Accent),
                    ColorSequenceKeypoint.new(1, theme.AccentAlt),
                }),
            }, iconObj)
            lib:_listenTheme(maid, function(t)
                gradient.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, t.Accent),
                    ColorSequenceKeypoint.new(1, t.AccentAlt),
                })
            end)
        else
            lib:_bindTo(win, maid, iconObj, iconIsText and "TextColor3" or "ImageColor3", "TextDim")
        end
    end

    local richLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(40, OVERLAY.WatermarkHeight),
        BackgroundTransparency = 1,
        RichText = true,
        Text = "",
        FontFace = FONT_MED,
        TextSize = 11,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 3,
    }, frame)
    bind(richLabel, "TextColor3", "Text")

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

    local function escapeRich(text: string): string
        local out = text:gsub("&", "&amp;")
        out = out:gsub("<", "&lt;")
        out = out:gsub(">", "&gt;")
        return out
    end

    local function hexColor(color: Color3): string
        return string.format(
            "#%02x%02x%02x",
            math.clamp(math.floor(color.R * 255 + 0.5), 0, 255),
            math.clamp(math.floor(color.G * 255 + 0.5), 0, 255),
            math.clamp(math.floor(color.B * 255 + 0.5), 0, 255)
        )
    end

    local function buildMarkup(): (string, number)
        local t = lib._theme
        local titleColor = accent and t.Accent or t.Text
        local chunks = {
            "<b><font color=\"" .. hexColor(titleColor) .. "\">" .. escapeRich(textValue) .. "</font></b>",
        }
        local totalW = measureText(textValue, 11, FONT_ENUM.FONT_BOLD)
        local separator = "<font color=\"" .. hexColor(t.TextMuted) .. "\"> | </font>"
        local separatorW = measureText(" | ", 11, FONT_ENUM.FONT_MED)
        local extras = {}
        if subValue ~= "" then
            extras[#extras + 1] = subValue
        end
        if showTime then
            extras[#extras + 1] = os.date("%H:%M:%S")
        end
        if showFps then
            extras[#extras + 1] = string.format("%d FPS", math.floor(fps + 0.5))
        end
        for _, extra in ipairs(extras) do
            chunks[#chunks + 1] = separator .. escapeRich(extra)
            totalW += separatorW + measureText(extra, 11, FONT_ENUM.FONT_MED)
        end
        return table.concat(chunks, ""), totalW
    end

    local function layout()
        local markup, textW = buildMarkup()
        richLabel.Text = markup
        local leftX = 12
        if iconObj then
            iconObj.Position = UDim2.new(0, 12, 0, OVERLAY.WatermarkHeight / 2)
            leftX = 12 + 14 + 8
        end
        richLabel.Position = UDim2.fromOffset(leftX, 0)
        richLabel.Size = UDim2.fromOffset(math.max(1, textW) + 4, OVERLAY.WatermarkHeight)
        local totalW = leftX + textW + 12
        frame.Size = UDim2.fromOffset(math.ceil(totalW), OVERLAY.WatermarkHeight)
        local ax = corner:find("right") and 1 or 0
        local ay = corner:find("bottom") and 1 or 0
        frame.AnchorPoint = Vector2.new(ax, ay)
        frame.Position = UDim2.new(ax, ax == 0 and 12 or -12, ay, ay == 0 and 12 or -12)
    end

    layout()
    lib:_listenTheme(maid, function()
        layout()
    end)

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
        layout()
    end
    handle.SetSubtext = function(_, text: any)
        if not frameAlive then
            return
        end
        subValue = tostring(text or "")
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

--==================================================================================
-- Window creation — frame, topbar, sidebar, page stack, favorites/search grids,
-- floating layer, mini bar, settings shell. Key gate + settings UI follow.
--==================================================================================

export type WindowConfigurationOptions = {
    Enabled: boolean?,
    FolderName: string?,
    FileName: string?,
}

export type WindowDiscordOptions = {
    Enabled: boolean?,
    Invite: string?,
    RememberJoins: boolean?,
}

export type KeySettings = {
    Key: (string | { string })?,
    Title: string?,
    Subtitle: string?,
    Note: string?,
    SaveKey: boolean?,
    FileName: string?,
    GrabKeyFromSite: boolean?,
    HttpGet: { [string]: any }?,
}

export type AccessConfig = {
    Enabled: boolean?,
    Provider: ((any) -> any)?,
}

export type WindowOptions = {
    Name: string?,
    Icon: string?,
    LoadingTitle: string?,
    LoadingSubtitle: string?,
    AccessConfig: AccessConfig?,
    Subtitle: string?,
    ToggleKeybind: (EnumItem | string)?,
    ToggleUIKeybind: (EnumItem | string)?,
    SecureMode: boolean?,
    Theme: (string | { [string]: any })?,
    SidebarFilter: boolean?,
    SearchShortcut: boolean?,
    SettingsTab: boolean?,
    KeySystem: boolean?,
    KeySettings: KeySettings?,
    Discord: WindowDiscordOptions?,
    ConfigurationSaving: WindowConfigurationOptions?,
}

function Library:CreateWindow(options: WindowOptions?)
    options = options or {}
    local lib = self
    lib._destroyed = false
    lib.Destroyed = false

    local name = tostring(options.Name or "Rayfield")
    local icon = options.Icon or "zap"
    -- Backward-compatible optional overrides. When omitted, the card shows the
    -- standard state copy (MittensUI / Initializing library..., etc.).
    local loadingTitle = options.LoadingTitle ~= nil and tostring(options.LoadingTitle) or nil
    local loadingSubtitle = options.LoadingSubtitle ~= nil and tostring(options.LoadingSubtitle) or ""
    -- Rayfield compatibility: ToggleKeybind (and its ToggleUIKeybind alias) may
    -- arrive as a KeyCode EnumItem or as the key's name ("H", "RightShift").
    local function resolveToggleKey(raw: any): any
        if typeof(raw) == "EnumItem" and raw.EnumType == Enum.KeyCode then
            return raw
        end
        if type(raw) == "string" and raw ~= "" then
            local name = raw
            if #name == 1 then
                name = string.upper(name)
            end
            local enumLib: any = Enum.KeyCode
            local okEnum, code = pcall(function()
                return enumLib[name]
            end)
            if okEnum and typeof(code) == "EnumItem" then
                return code
            end
        end
        return nil
    end
    local toggleKey = resolveToggleKey(options.ToggleKeybind) or resolveToggleKey(options.ToggleUIKeybind)
    if toggleKey == nil then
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

    -- Loading is a compact centred card, not a fullscreen sheet.
    local loadingUi = MittensLoading.buildCard(win, lib, gui, {
        Icon = icon,
        Caption = loadingSubtitle,
    })
    local loading = loadingUi.Frame
    win._loadingFrame = loading
    local loadingController = MittensLoading.newController(win, lib, loadingUi, {
        Title = loadingTitle,
        Caption = loadingSubtitle,
        AccessConfig = options.AccessConfig,
    })
    win._loadingController = loadingController
    win._access = loadingController.access
    -- Handle aliases kept for inspection/tests (SecureMode renames instances).
    win._loadingCard = loadingUi.Card
    win._loadingTitleLabel = loadingUi.Title
    win._loadingStatusLabel = loadingUi.Status
    win._loadingRetryButton = loadingUi.Retry
    win._loadingTrack = loadingUi.Track
    win._loadingFill = loadingUi.Fill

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

    -- Subtle drop shadow under the rounded shell.
    local shadow = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 6),
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Shadow,
        BackgroundTransparency = 0.72,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, root)
    win:_corner(shadow, R_WINDOW)
    win:_bind(shadow, "BackgroundColor3", "Shadow")
    win:_listen(function()
        local current = lib._theme
        local light = (current.Background.R * 0.299 + current.Background.G * 0.587 + current.Background.B * 0.114) > 0.6
        shadow.BackgroundTransparency = light and 0.86 or 0.72
    end)

    -- Oasis root panel: radius 12, window transparency .06, 45 deg BackgroundAlt -> Background gradient.
    local panel = win:_new("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 2,
    }, root)
    win:_corner(panel, R_WINDOW)
    win:_stroke(panel, 1)
    win:_bind(panel, "BackgroundTransparency", "WindowTransparency")
    win._panel = panel

    local panelGradient = win:_new("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, theme.BackgroundAlt or theme.Background),
            ColorSequenceKeypoint.new(0.55, theme.Background),
            ColorSequenceKeypoint.new(1, theme.Background),
        }),
    }, panel)
    local function paintPanel()
        local current = lib._theme
        local gradientOn = current.Gradient ~= false
        panelGradient.Enabled = gradientOn
        panelGradient.Rotation = tonumber(current.GradientRotation) or 45
        panel.BackgroundColor3 = gradientOn and Color3.new(1, 1, 1) or current.Background
        panelGradient.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, current.BackgroundAlt or current.Background),
            ColorSequenceKeypoint.new(0.55, current.Background),
            ColorSequenceKeypoint.new(1, current.Background),
        })
    end
    paintPanel()
    win:_listen(paintPanel)

    --==================================================================
    -- Global topbar: brand, subtitle, search, window controls
    --==================================================================
    local topbar = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, TOPBAR_HEIGHT),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, panel)

    -- Logo: 22px at (16, 14) with an Accent -> AccentAlt 45 deg gradient.
    local logoIcon, logoIsText, logoTintKey = createIcon(lib, topbar, icon or "zap", 22, {
        Position = UDim2.fromOffset(16, 14),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = 6,
    })
    local logoGradient = win:_new("UIGradient", {
        Rotation = 45,
        Color = ColorSequence.new(theme.Accent, theme.AccentAlt),
    }, logoIcon)
    local function paintLogo()
        local current = lib._theme
        logoGradient.Color = ColorSequence.new(current.Accent, current.AccentAlt)
        if logoIsText then
            logoIcon.TextColor3 = Color3.new(1, 1, 1)
        elseif logoTintKey ~= nil then
            logoIcon.ImageColor3 = Color3.new(1, 1, 1)
        end
    end
    paintLogo()
    win:_listen(paintLogo)

    -- Heading row: title 15 SemiBold auto-X + optional tag pill.
    local heading = win:_new("Frame", {
        Position = UDim2.fromOffset(48, 8),
        Size = UDim2.new(0, 0, 0, 18),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        ClipsDescendants = false,
        ZIndex = 6,
    }, topbar)
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 6),
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, heading)

    local nameLabel = win:_new("TextLabel", {
        LayoutOrder = 1,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = name,
        FontFace = FONT_BOLD,
        TextSize = 15,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, heading)
    win:_bind(nameLabel, "TextColor3", "Text")

    local rawOpts: any = options
    local rawTags = rawOpts.Tags
    if type(rawTags) ~= "table" then
        rawTags = rawOpts.Tag ~= nil and { rawOpts.Tag } or nil
    end
    if type(rawTags) == "table" then
        for index, entry in ipairs(rawTags) do
            local tag = type(entry) == "string" and { Text = entry } or (type(entry) == "table" and entry or nil)
            if tag then
                local custom = typeof(tag.Color) == "Color3" and tag.Color or nil
                local chip = win:_new("Frame", {
                    LayoutOrder = 1 + index,
                    AutomaticSize = Enum.AutomaticSize.X,
                    Size = UDim2.new(0, 0, 0, 16),
                    BackgroundColor3 = custom or theme.Elevated,
                    BackgroundTransparency = custom and 0 or ELEVATED_TRANSPARENCY,
                    BorderSizePixel = 0,
                    ZIndex = 6,
                }, heading)
                win:_corner(chip, R_MICRO)
                win:_new("UIPadding", {
                    PaddingLeft = UDim.new(0, 6),
                    PaddingRight = UDim.new(0, 6),
                }, chip)
                if not custom then
                    win:_bind(chip, "BackgroundColor3", "Elevated")
                end
                local tagLabel = win:_new("TextLabel", {
                    Size = UDim2.new(0, 0, 1, 0),
                    AutomaticSize = Enum.AutomaticSize.X,
                    BackgroundTransparency = 1,
                    Text = tostring(tag.Text or tag.Title or ""),
                    FontFace = FONT_BOLD,
                    TextSize = 10,
                    TextColor3 = custom and theme.OnAccent or theme.TextDim,
                    TextXAlignment = Enum.TextXAlignment.Center,
                    TextYAlignment = Enum.TextYAlignment.Center,
                    ZIndex = 7,
                }, chip)
                if not custom then
                    win:_bind(tagLabel, "TextColor3", "TextDim")
                end
            end
        end
    end

    local subtitleLabel = win:_new("TextLabel", {
        Position = UDim2.fromOffset(48, 27),
        Size = UDim2.fromOffset(260, 14),
        BackgroundTransparency = 1,
        Text = tostring(options.Subtitle or "OllieUI"),
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, topbar)
    win:_bind(subtitleLabel, "TextColor3", "TextMuted")

    local topbarLine = win:_new("Frame", {
        Position = UDim2.fromOffset(12, TOPBAR_HEIGHT),
        Size = UDim2.new(1, -24, 0, 1),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, topbar)
    win:_bind(topbarLine, "BackgroundColor3", "Divider")
    win:_new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.15, 0),
            NumberSequenceKeypoint.new(0.85, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, topbarLine)

    -- Search: 200x28 r7 shell, sits left of the two 28px window buttons.
    -- Right edge geometry: close [-12..-40], minimize [-44..-72], gap 4, search [-76..-276].
    local searchFrame = win:_new("Frame", {
        Name = "Search",
        Position = UDim2.new(1, -276, 0, 11),
        Size = UDim2.fromOffset(200, 28),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = ELEVATED_TRANSPARENCY,
        BorderSizePixel = 0,
        ZIndex = 5,
    }, topbar)
    win._searchFrame = searchFrame
    win:_corner(searchFrame, 7)
    win:_bind(searchFrame, "BackgroundColor3", "Elevated")
    local searchStroke = win:_stroke(searchFrame, 1)
    local searchIcon, searchIconIsText, searchIconTintKey = createIcon(lib, searchFrame, "search", 13, {
        Position = UDim2.new(0, 9, 0.5, -6.5),
        AnchorPoint = Vector2.new(0, 0),
        ZIndex = 6,
    })
    local searchIconTintable = searchIconIsText or searchIconTintKey ~= nil
    local function paintSearchIcon(color: Color3)
        if not searchIconTintable then
            return
        end
        if searchIconIsText then
            searchIcon.TextColor3 = color
        else
            searchIcon.ImageColor3 = color
        end
    end

    local searchBox = win:_new("TextBox", {
        Position = UDim2.fromOffset(28, 0),
        Size = UDim2.new(1, -58, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Search features",
        PlaceholderColor3 = theme.TextMuted,
        TextColor3 = theme.Text,
        FontFace = FONT_MED,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        ZIndex = 6,
    }, searchFrame)
    win:_bind(searchBox, "TextColor3", "Text")
    win:_bind(searchBox, "PlaceholderColor3", "TextMuted")
    win._searchBox = searchBox

    local clearSearch = win:_new("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        Size = UDim2.fromOffset(12, 12),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Visible = false,
        ZIndex = 7,
    }, searchFrame)
    local clearIcon, clearIsText, clearTintKey = createIcon(lib, clearSearch, "close", 10, {
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 7,
    })
    local clearTintable = clearIsText or clearTintKey ~= nil
    local clearHovered = false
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
    local function paintClear()
        local current = lib._theme
        paintClearIcon(clearHovered and current.Text or current.TextMuted)
    end
    paintClear()
    win:_listen(paintClear)
    winMaid:Add(clearSearch.MouseEnter:Connect(function()
        clearHovered = true
        paintClear()
    end))
    winMaid:Add(clearSearch.MouseLeave:Connect(function()
        clearHovered = false
        paintClear()
    end))
    winMaid:Add(clearSearch.MouseButton1Click:Connect(function()
        searchBox.Text = ""
    end))

    local searchFocused = false
    local function applySearchStroke(animate: boolean)
        local current = lib._theme
        local goals = searchFocused
            and { Color = current.Accent, Transparency = 0.30 }
            or { Color = current.Stroke, Transparency = current.StrokeTransparency + 0.1 }
        if animate then
            lib:_tween(searchStroke, "focus", TweenInfo.new(0.15, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), goals)
        else
            lib:_cancelTween(searchStroke, "focus")
            searchStroke.Color = goals.Color
            searchStroke.Transparency = goals.Transparency
        end
        paintSearchIcon(searchFocused and current.Accent or current.TextMuted)
    end
    applySearchStroke(false)
    win:_listen(function()
        applySearchStroke(false)
        paintClear()
    end)
    winMaid:Add(searchBox.Focused:Connect(function()
        searchFocused = true
        applySearchStroke(true)
    end))
    winMaid:Add(searchBox.FocusLost:Connect(function()
        searchFocused = false
        applySearchStroke(true)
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

    -- Window controls: 28x28 r6 tiles in the actions strip, hover ElevatedHover @ 0.30.
    local function iconButton(iconKey: string, xOffset: number, dangerHover: boolean?)
        local btn = win:_new("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, xOffset, 0.5, 0),
            Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = theme.ElevatedHover,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 6,
        }, topbar)
        win:_corner(btn, R_CHIP)
        win:_bind(btn, "BackgroundColor3", "ElevatedHover")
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
                btn.BackgroundColor3 = current.ElevatedHover
                btn.BackgroundTransparency = hovered and 0.30 or 1
                paintIcon(hovered and current.Text or current.TextDim)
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

    local minBtn = iconButton("minimize", -44)
    winMaid:Add(minBtn.MouseButton1Click:Connect(function()
        win:Minimize()
    end))

    local closeBtn = iconButton("close", -12, true)
    winMaid:Add(closeBtn.MouseButton1Click:Connect(function()
        -- Close hides the main window; floating panels stay on screen.
        win:Hide()
    end))

    --==================================================================
    -- Sidebar: nav group label, tab list, profile footer
    --==================================================================
    local sidebar = win:_new("Frame", {
        Position = UDim2.fromOffset(0, TOPBAR_HEIGHT + 1),
        Size = UDim2.new(0, SIDEBAR_WIDTH, 1, -(TOPBAR_HEIGHT + 1)),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, panel)

    -- Vertical divider at x=sidebarWidth, Oasis Window.lua sideDivider:
    -- Position (SidebarWidth, TOP+12), Size (1, -(TOP+24)), fades to nothing at both ends.
    local sidebarEdge = win:_new("Frame", {
        Position = UDim2.new(0, SIDEBAR_WIDTH, 0, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT),
        Size = UDim2.new(0, 1, 1, -(TOPBAR_HEIGHT + 24)),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, panel)
    win:_bind(sidebarEdge, "BackgroundColor3", "Divider")
    win:_new("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.15, 0),
            NumberSequenceKeypoint.new(0.85, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, sidebarEdge)

    -- Drag strip only; the old "NAVIGATION" group label is gone (tab list starts at top).
    local sbHeader = win:_new("Frame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 8),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 4,
    }, sidebar)
    local sbGroupLabel = win:_new("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        Visible = false,
        ZIndex = 5,
    }, sbHeader)

    -- Filter box (only shown when TabFilter is enabled): 26px r6 shell at (10, 8).
    local filterBox = win:_new("TextBox", {
        Name = "TabFilter",
        Position = UDim2.fromOffset(10, 8),
        Size = UDim2.new(1, -20, 0, 26),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = ELEVATED_TRANSPARENCY,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "Filter tabs",
        PlaceholderColor3 = theme.TextMuted,
        TextColor3 = theme.Text,
        FontFace = FONT_MED,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ClearTextOnFocus = false,
        Visible = false,
        ZIndex = 6,
    }, sidebar)
    win:_corner(filterBox, R_CHIP)
    win:_stroke(filterBox, 1)
    win:_new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 8),
    }, filterBox)
    win:_bind(filterBox, "BackgroundColor3", "Elevated")
    win:_bind(filterBox, "TextColor3", "Text")
    win:_bind(filterBox, "PlaceholderColor3", "TextMuted")
    win._tabsFilterBox = filterBox
    win._sidebar = sidebar
    winMaid:Add(filterBox:GetPropertyChangedSignal("Text"):Connect(function()
        win._tabsFilter = filterBox.Text
        if type(win._applySidebarFilter) == "function" then
            win:_applySidebarFilter(filterBox.Text)
        end
    end))

    local tabsScroll = win:_new("ScrollingFrame", {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 1, -94),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = theme.TextMuted,
        ScrollBarImageTransparency = 0.4,
        ClipsDescendants = true,
        ZIndex = 4,
    }, sidebar)
    win:_bind(tabsScroll, "ScrollBarImageColor3", "TextMuted")
    win._tabsScroll = tabsScroll
    win:_new("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 3),
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    }, tabsScroll)
    win:_new("UIPadding", {
        PaddingTop = UDim.new(0, 10),
        PaddingBottom = UDim.new(0, 10),
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 10),
    }, tabsScroll)
    winMaid:Add(tabsScroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
        if type(win._updateNavIndicator) == "function" then
            win:_updateNavIndicator(true)
        end
    end))

    -- 06_api positions the indicator at x=5 inside its parent; a 5px shim lands it on the row's left edge.
    local navShim = win:_new("Frame", {
        Position = UDim2.fromOffset(5, 0),
        Size = UDim2.new(0, 0, 0, 0),
        BackgroundTransparency = 1,
        ZIndex = 6,
    }, sidebar)
    local navIndicator = win:_new("Frame", {
        Name = "NavIndicator",
        Position = UDim2.fromOffset(5, 46),
        Size = UDim2.fromOffset(3, 16),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 6,
    }, navShim)
    win:_corner(navIndicator, 2)
    win:_bind(navIndicator, "BackgroundColor3", "Accent")
    win._navIndicator = navIndicator

    -- Sidebar bottom: 30px pinned Settings row above a 42px user card, 6/10 side
    -- margins (Oasis Window.lua SidebarBottom: height 94, padding 6/10/10/10, gap 6).
    local footer = win:_new("Frame", {
        Name = "SidebarBottom",
        Position = UDim2.new(0, 0, 1, -94),
        Size = UDim2.new(1, 0, 0, 94),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, sidebar)
    win._sidebarBottom = footer
    local settingsSlot = win:_new("Frame", {
        Name = "SettingsSlot",
        Position = UDim2.fromOffset(10, 6),
        Size = UDim2.new(1, -20, 0, 30),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, footer)
    win._sidebarSettingsSlot = settingsSlot
    local userCard = win:_new("TextButton", {
        Name = "UserCard",
        Position = UDim2.fromOffset(10, 42),
        Size = UDim2.new(1, -20, 0, 42),
        BackgroundColor3 = theme.Elevated,
        BackgroundTransparency = 0.40,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 5,
    }, footer)
    win:_corner(userCard, R_CARD)
    win:_bind(userCard, "BackgroundColor3", "Elevated")
    local userCardHovered = false
    local function paintUserCard()
        userCard.BackgroundTransparency = userCardHovered and 0.25 or 0.40
    end
    win:_listen(paintUserCard)
    winMaid:Add(userCard.MouseEnter:Connect(function()
        userCardHovered = true
        paintUserCard()
    end))
    winMaid:Add(userCard.MouseLeave:Connect(function()
        userCardHovered = false
        paintUserCard()
    end))
    win._userCard = userCard

    local localPlayer = Players.LocalPlayer
    local avatar = win:_new("Frame", {
        Position = UDim2.fromOffset(7, 7),
        Size = UDim2.fromOffset(28, 28),
        BackgroundColor3 = theme.ElevatedHover,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 6,
    }, userCard)
    win:_corner(avatar, 99)
    win:_bind(avatar, "BackgroundColor3", "ElevatedHover")
    local avatarFallback, avatarFallbackIsText, avatarFallbackTintKey = createIcon(lib, avatar, "user", 14, {
        Position = UDim2.fromScale(0.5, 0.5),
        ZIndex = 7,
    })
    if avatarFallbackIsText then
        win:_bind(avatarFallback, "TextColor3", "TextMuted")
    elseif avatarFallbackTintKey ~= nil then
        win:_bind(avatarFallback, "ImageColor3", "TextMuted")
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
                    ZIndex = 8,
                }, avatar)
                if avatarFallback.Parent then
                    avatarFallback.Visible = false
                end
                winMaid:Add(picture)
            end
        end)
    end

    local profileName = win:_new("TextLabel", {
        Position = UDim2.fromOffset(42, 7),
        Size = UDim2.new(1, -48, 0, 15),
        BackgroundTransparency = 1,
        Text = localPlayer and tostring(localPlayer.DisplayName or localPlayer.Name) or "Player",
        FontFace = FONT_BOLD,
        TextSize = 12,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, userCard)
    win:_bind(profileName, "TextColor3", "Text")
    local profileHandle = win:_new("TextLabel", {
        Position = UDim2.fromOffset(42, 22),
        Size = UDim2.new(1, -48, 0, 12),
        BackgroundTransparency = 1,
        Text = localPlayer and ("@" .. tostring(localPlayer.Name)) or "@player",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 6,
    }, userCard)
    win:_bind(profileHandle, "TextColor3", "TextMuted")

    --==================================================================
    -- Content area: page header + scrolling pages
    --==================================================================
    -- Oasis has no in-content page heading; keep the objects (06_api updates their
    -- text for search/favorites) but hidden for normal tab mode.
    local tabTitle = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, TOPBAR_HEIGHT + 14),
        Size = UDim2.new(0, 320, 0, 22),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT_BOLD,
        TextSize = 16,
        TextColor3 = theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 5,
    }, panel)
    win:_bind(tabTitle, "TextColor3", "Text")
    win._tabTitleLabel = tabTitle

    local tabCaption = win:_new("TextLabel", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, TOPBAR_HEIGHT + 35),
        Size = UDim2.new(0, 320, 0, 14),
        BackgroundTransparency = 1,
        Text = "",
        FontFace = FONT,
        TextSize = 11,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Visible = false,
        ZIndex = 5,
    }, panel)
    win:_bind(tabCaption, "TextColor3", "TextMuted")
    win._tabCaptionLabel = tabCaption

    local pageLine = win:_new("Frame", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT - 1),
        Size = UDim2.new(1, -(SIDEBAR_WIDTH + 28), 0, 1),
        BackgroundColor3 = theme.Divider,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 4,
    }, panel)
    win:_bind(pageLine, "BackgroundColor3", "Divider")

    -- Oasis Window.lua Content: Position (SidebarWidth + 14, TOP + 12),
    -- Size (1, -SidebarWidth - 26) — 178..768 / 590 wide at 780.
    local pagesHolder = win:_new("Frame", {
        Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT),
        Size = UDim2.new(1, -(SIDEBAR_WIDTH + 26), 1, -(TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)),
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

        sidebar.Position = UDim2.fromOffset(0, TOPBAR_HEIGHT + 1)
        sidebar.Size = UDim2.new(0, sw, 1, -(TOPBAR_HEIGHT + 1))
        sidebarEdge.Position = UDim2.new(0, sw, 0, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)
        sbGroupLabel.Visible = false
        userCard.Visible = true
        profileName.Visible = not compact
        profileHandle.Visible = not compact
        avatar.Position = UDim2.fromOffset(compact and 4 or 7, 7)

        local contentX = sw + 14
        local contentW = -(contentX + 14)
        tabTitle.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + 14)
        tabTitle.Size = UDim2.new(1, contentW, 0, 22)
        tabCaption.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + 35)
        tabCaption.Size = UDim2.new(1, contentW, 0, 14)
        pageLine.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT - 1)
        pageLine.Size = UDim2.new(1, contentW, 0, 1)
        -- Content gutter follows the rail: x = sw + 14, width = 1, -(sw + 26).
        pagesHolder.Position = UDim2.fromOffset(contentX, TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT)
        pagesHolder.Size = UDim2.new(1, -(sw + 26), 1, -(TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT))

        -- Compact topbar (< 460): brand hides, search fills the left of the actions strip.
        local compactTop = w < 460
        win._compactTopbar = compactTop
        logoIcon.Visible = not compactTop
        heading.Visible = not compactTop
        nameLabel.Visible = not compactTop
        subtitleLabel.Visible = not compactTop
        if compactTop then
            searchFrame.Position = UDim2.fromOffset(12, 11)
            searchFrame.Size = UDim2.new(1, -96, 0, 28)
        else
            searchFrame.Position = UDim2.new(1, -276, 0, 11)
            searchFrame.Size = UDim2.fromOffset(200, 28)
        end
        if win._tbDrag then
            local dragW = compactTop and 0 or math.max(0, w - 288)
            win._tbDrag.Size = UDim2.new(0, dragW, 0, TOPBAR_HEIGHT)
        end

        if type(win._refreshSidebarFilter) == "function" then
            win:_refreshSidebarFilter()
        else
            win:_layoutSidebarList()
        end
        win:_oasisStyleTabRows()
        if type(win._relayoutHome) == "function" then
            win:_relayoutHome()
        end
        if type(win._updateNavIndicator) == "function" then
            win:_updateNavIndicator(true)
        end
    end

    -- Sidebar row geometry for the compact rail. 03_layout already builds Oasis rows
    -- (h30, r7, icon 15 at x12, label 13 at x36); favorites in 05b matches that layout,
    -- so here we only hide labels and centre the icons when the rail collapses.
    function win:_oasisStyleTabRows()
        local compact = win._compactSidebar == true
        local function styleRow(btn, icon, label)
            if not btn or not btn.Parent then
                return
            end
            if btn.Size.Y.Offset ~= 30 or btn.Size.X.Scale ~= 1 then
                btn.Size = UDim2.new(1, 0, 0, 30)
            end
            if icon then
                -- icon anchors are (0, 0) at 15px: x=12 in full mode; centred in the 36px compact rail row (10.5).
                icon.Position = compact and UDim2.fromOffset(10.5, 7.5) or UDim2.fromOffset(12, 7.5)
            end
            if label then
                if label.Position.X.Offset ~= 36 then
                    label.Position = UDim2.fromOffset(36, 0)
                end
                if label.Size.X.Offset ~= -44 then
                    label.Size = UDim2.new(1, -44, 1, 0)
                end
                label.Visible = not compact
            end
        end
        for _, tab in ipairs(win._tabs or {}) do
            if tab._sidebarButton and tab._sidebarButton.Parent then
                styleRow(tab._sidebarButton, tab._sidebarIcon, tab._sidebarLabel)
            end
        end
        if win._favButton and win._favButton.Parent then
            styleRow(win._favButton, win._favIcon, win._favLabel)
        end
    end

    -- 06_api computes tabsScroll geometry for the old layout; override with Oasis numbers.
    function win:_layoutSidebarList()
        local compact = win._compactSidebar == true
        if compact then
            filterBox.Visible = false
            tabsScroll.Position = UDim2.fromOffset(0, 4)
            tabsScroll.Size = UDim2.new(1, 0, 1, -98)
        elseif filterBox.Visible then
            tabsScroll.Position = UDim2.fromOffset(0, 40)
            tabsScroll.Size = UDim2.new(1, 0, 1, -134)
        else
            tabsScroll.Position = UDim2.fromOffset(0, 0)
            tabsScroll.Size = UDim2.new(1, 0, 1, -94)
        end
    end

    local baseRefreshFilter = win._refreshSidebarFilter
    if type(baseRefreshFilter) == "function" then
        win._refreshSidebarFilter = function(self)
            baseRefreshFilter(self)
            win:_layoutSidebarList()
        end
    end
    local baseUpdateNav = win._updateNavIndicator
    if type(baseUpdateNav) == "function" then
        win._updateNavIndicator = function(self, instant)
            win:_oasisStyleTabRows()
            return baseUpdateNav(self, instant)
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
        if type(win._positionMiniBar) == "function" then
            win:_positionMiniBar()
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

    -- Mini bar mirrors the Oasis window shell (r12, Background @ WindowTransparency)
    -- with a compact icon chip and title/subtitle stack. It is pinned to the
    -- horizontal centre of the top edge and re-pinned on every viewport change.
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
        Size = UDim2.new(1, -86, 0, 18),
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
        Size = UDim2.new(1, -86, 0, 14),
        BackgroundTransparency = 1,
        Text = "Minimized",
        FontFace = FONT,
        TextSize = 10,
        TextColor3 = theme.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 11,
    }, miniBar)
    win:_bind(miniSub, "TextColor3", "TextMuted")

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

    -- Pinned top-centre at true screen coordinates. ScreenGui.AbsolutePosition
    -- reports the negative topbar inset (-58, -58) for wrapper-parented GUIs
    -- even though content offset (0, 0) renders at the physical top-left of the
    -- screen, so do not compensate with parentAbs here or the bar drops below
    -- the Roblox topbar row.
    function win:_positionMiniBar(): Vector2
        local vp = type(win._viewportSize) == "function" and win:_viewportSize() or Vector2.new(1920, 1080)
        local offset = Vector2.new(math.floor(math.max(0, (vp.X - MINI_W) / 2)), 0)
        win._miniPos = offset
        miniBar.Position = UDim2.fromOffset(offset.X, offset.Y)
        return offset
    end

    function win:_clampMiniBar()
        win:_positionMiniBar()
    end

    --==================================================================
    -- Dragging (topbar title area + sidebar header)
    --==================================================================
    local dragState = { active = false, start = Vector2.zero, origin = Vector2.zero }

    local function onWindowDrag(input: InputObject)
        if not dragState.active or win.State ~= "regular" or not root.Visible then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        -- Drag in Position-offset space: content offset maps 1:1 to physical
        -- screen pixels (ScreenGui.AbsolutePosition reports a misleading negative
        -- inset, so never seed or clamp with it). Keep the window fully on screen.
        local dx = input.Position.X - dragState.origin.X
        local dy = input.Position.Y - dragState.origin.Y
        local absSize = root.AbsoluteSize
        local vp = type(win._viewportSize) == "function" and win:_viewportSize()
            or (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize)
            or Vector2.new(1920, 1080)
        local maxX = math.max(0, vp.X - absSize.X)
        local maxY = math.max(0, vp.Y - absSize.Y)
        local newX = math.clamp(dragState.start.X + dx, 0, maxX)
        local newY = math.clamp(dragState.start.Y + dy, 0, maxY)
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
            local pos = root.Position
            dragState.start = Vector2.new(pos.X.Offset, pos.Y.Offset)
            dragState.origin = Vector2.new(input.Position.X, input.Position.Y)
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
            win:_toggleKeybindMain()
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

    -- Loading + optional access stage run through the loading controller built
    -- with the card in 05a. startLoading is called once (no key gate, gate
    -- skipped/warned, or key accepted) and guards against duplicate starts.
    local function startLoading()
        if win.Destroyed or loadingController == nil then
            return
        end
        loadingController:Start()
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
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            ZIndex = 301,
        }, dim)
        lib:_new("UICorner", { CornerRadius = UDim.new(0, R_PANEL) }, card)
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
            Position = UDim2.fromOffset(24, 22),
            Size = UDim2.new(1, -48, 0, 20),
            BackgroundTransparency = 1,
            Text = "Join our Discord",
            FontFace = FONT_BOLD,
            TextSize = 15,
            TextColor3 = lib._theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 302,
        }, card)
        lib:_bindTheme(dTitle, "TextColor3", "Text", promptMaid)

        local dBody = lib:_new("TextLabel", {
            Position = UDim2.fromOffset(24, 50),
            Size = UDim2.new(1, -48, 0, 36),
            BackgroundTransparency = 1,
            Text = "Updates, support and early builds live in the server. Copy the invite below.",
            FontFace = FONT,
            TextSize = 12,
            TextColor3 = lib._theme.TextDim,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            ZIndex = 302,
        }, card)
        lib:_bindTheme(dBody, "TextColor3", "TextDim", promptMaid)

        local inviteBox = lib:_new("Frame", {
            Position = UDim2.fromOffset(24, 98),
            Size = UDim2.new(1, -48, 0, 34),
            BackgroundColor3 = lib._theme.Surface,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            ZIndex = 302,
        }, card)
        lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, inviteBox)
        local inviteStroke = lib:_new("UIStroke", {
            Thickness = 1,
            Color = lib._theme.Stroke,
            Transparency = lib._theme.StrokeTransparency,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, inviteBox)
        lib:_bindTheme(inviteBox, "BackgroundColor3", "Surface", promptMaid)
        lib:_bindTheme(inviteStroke, "Color", "Stroke", promptMaid)
        lib:_bindTheme(inviteStroke, "Transparency", "StrokeTransparency", promptMaid)
        local inviteLabel = lib:_new("TextLabel", {
            Position = UDim2.fromOffset(12, 0),
            Size = UDim2.new(1, -24, 1, 0),
            BackgroundTransparency = 1,
            Text = invite,
            FontFace = FONT_CODE,
            TextSize = 12,
            TextColor3 = lib._theme.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 303,
        }, inviteBox)
        lib:_bindTheme(inviteLabel, "TextColor3", "Text", promptMaid)

        local function closePrompt()
            promptMaid:Destroy()
        end

        local copyBtn = lib:_new("TextButton", {
            Position = UDim2.fromOffset(24, 152),
            Size = UDim2.fromOffset(190, 34),
            BackgroundColor3 = lib._theme.Accent,
            BorderSizePixel = 0,
            Text = "Copy Invite & Continue",
            FontFace = FONT_MED,
            TextSize = 12,
            TextColor3 = lib._theme.OnAccent,
            AutoButtonColor = false,
            ZIndex = 303,
        }, card)
        lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, copyBtn)
        lib:_bindTheme(copyBtn, "BackgroundColor3", "Accent", promptMaid)
        lib:_bindTheme(copyBtn, "TextColor3", "OnAccent", promptMaid)
        promptMaid:Add(copyBtn.MouseEnter:Connect(function()
            copyBtn.BackgroundColor3 = lib._theme.Accent:Lerp(lib._theme.Text, 0.12)
        end))
        promptMaid:Add(copyBtn.MouseLeave:Connect(function()
            copyBtn.BackgroundColor3 = lib._theme.Accent
        end))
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
            BackgroundColor3 = lib._theme.ElevatedHover,
            BorderSizePixel = 0,
            Text = "Continue",
            FontFace = FONT_MED,
            TextSize = 12,
            TextColor3 = lib._theme.Text,
            AutoButtonColor = false,
            ZIndex = 303,
        }, card)
        lib:_new("UICorner", { CornerRadius = UDim.new(0, R_CARD) }, continueBtn)
        lib:_bindTheme(continueBtn, "BackgroundColor3", "ElevatedHover", promptMaid)
        lib:_bindTheme(continueBtn, "TextColor3", "Text", promptMaid)
        promptMaid:Add(continueBtn.MouseEnter:Connect(function()
            continueBtn.BackgroundColor3 = lib._theme.ElevatedHover:Lerp(lib._theme.Text, 0.10)
        end))
        promptMaid:Add(continueBtn.MouseLeave:Connect(function()
            continueBtn.BackgroundColor3 = lib._theme.ElevatedHover
        end))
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
        local mirrored = Library.Flags[flag]
        if type(mirrored) == "table" and mirrored._flagMirror then
            return mirrored.CurrentValue
        end
        return mirrored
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
                if type(value) == "table" and value._flagMirror then
                    out[flag] = value.CurrentValue
                else
                    out[flag] = value
                end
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

-- Tiles every open floating module into the viewport: "grid" (default) splits
-- the screen into an even grid, "cascade" stacks them with a small offset.
function Window:ArrangeFloatingPanels(mode: string?): number
    if self.Destroyed then
        return 0
    end
    local panels = {}
    for _, panel in pairs(self._panels) do
        if panel and not panel._destroyed and panel._panel then
            panels[#panels + 1] = panel
        end
    end
    if #panels == 0 then
        return 0
    end
    table.sort(panels, function(a, b)
        return tostring(a._card.ID) < tostring(b._card.ID)
    end)
    local vp = panelViewport(self)
    if mode == "cascade" then
        local step = 26
        for i, panel in ipairs(panels) do
            panel:SetMaximized(false, false)
            panel:SetSize(math.min(FLOAT_WIDTH, vp.X - FLOAT_EDGE * 2), nil, false)
            local x = math.clamp(FLOAT_EDGE + (i - 1) * step, 0, math.max(0, vp.X - panel:GetWidth()))
            local y = math.clamp(FLOAT_EDGE + (i - 1) * step, 0, math.max(0, vp.Y - 60))
            panel:SetPosition(x, y, false)
        end
        return #panels
    end
    local cols = math.max(1, math.ceil(math.sqrt(#panels)))
    local rows = math.max(1, math.ceil(#panels / cols))
    local gap = 10
    local margin = FLOAT_MAX_MARGIN
    local usableW = math.max(120, vp.X - margin * 2 - gap * (cols - 1))
    local usableH = math.max(FLOAT_MIN_HEIGHT, vp.Y - margin * 2 - gap * (rows - 1))
    local cellW = math.max(FLOAT_MIN_WIDTH, usableW / cols)
    local cellH = math.max(FLOAT_MIN_HEIGHT, usableH / rows)
    for i, panel in ipairs(panels) do
        panel:SetMaximized(false, false)
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        panel:SetSize(cellW, cellH, false)
        panel:SetPosition(margin + col * (cellW + gap), margin + row * (cellH + gap), false)
    end
    return #panels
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
                    M = panel and panel:IsMaximized() == true or false,
                }
            end
        end
    end
    return out
end

function Window:_snapshotMaximized(): { string }
    local out = {}
    for _, card in ipairs(self._cards) do
        if not card._destroyed and card:IsMaximized() then
            out[#out + 1] = card.ID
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

    -- Maximized module cards
    if type(snapshot.Maximized) == "table" then
        local wantMax = {}
        for _, id in ipairs(snapshot.Maximized) do
            if type(id) == "string" then
                wantMax[id] = true
            end
        end
        for _, card in ipairs(self._cards) do
            if not card._destroyed then
                card:SetMaximized(wantMax[card.ID] == true, true)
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
                        card._panel:SetMaximized(false, false)
                        if w then
                            card._panel:SetWidth(w, false)
                        end
                        card._panel:SetPosition(x, y, false)
                    else
                        card:SetFloating(true, { X = x, Y = y, W = w })
                    end
                    if card._panel and not card._panel._destroyed and pos.M == true then
                        card._panel:SetMaximized(true, false)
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
        FontFace = FONT_BOLD,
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
    if self._pointer then
        if self._miniBar then
            self._pointer:End(self._miniBar)
        end
        if self._tbDrag then
            self._pointer:End(self._tbDrag)
        end
        if self._sbDrag then
            self._pointer:End(self._sbDrag)
        end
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
    if self._pointer then
        if self._miniBar then
            self._pointer:End(self._miniBar)
        end
        if self._tbDrag then
            self._pointer:End(self._tbDrag)
        end
        if self._sbDrag then
            self._pointer:End(self._sbDrag)
        end
    end
    if self._miniBar then
        if type(self._positionMiniBar) == "function" then
            self:_positionMiniBar()
        end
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
    if self._pointer then
        if self._miniBar then
            self._pointer:End(self._miniBar)
        end
        if self._tbDrag then
            self._pointer:End(self._tbDrag)
        end
        if self._sbDrag then
            self._pointer:End(self._sbDrag)
        end
    end
    if self._miniBar then
        self._miniBar.Visible = false
    end
    if self._root then
        self._root.Visible = true
    end
    self.State = "regular"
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

-- Toggle keybind swaps between the main window and the top-centre mini bar:
-- an open main window minimizes to the mini bar, and a minimized (or hidden)
-- window restores the main panel.
function Window:_toggleKeybindMain()
    if self.Destroyed or self._sequence ~= "ready" then
        return
    end
    if self.State == "regular" then
        self:Minimize()
    else
        self:Restore()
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
    -- Stop the loading controller before its frame goes away: pending stage
    -- timers and provider callbacks check the token / Destroyed flag and bail.
    local loadingController = win._loadingController
    if type(loadingController) == "table" then
        loadingController.state = "done"
        loadingController.completed = true
        loadingController.token = (tonumber(loadingController.token) or 0) + 1
        loadingController.finishing = nil
        for _, key in ipairs({ "slideTween", "progressTween", "fadeTween" }) do
            local tween = loadingController[key]
            loadingController[key] = nil
            if tween then
                pcall(function()
                    tween:Cancel()
                end)
            end
        end
    end
    win._loadingController = nil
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
        if el._tooltip and type(el._tooltip.Remove) == "function" then
            pcall(el._tooltip.Remove, el._tooltip)
        end
        el._tooltip = nil
        if el._scopeMaid then
            pcall(el._scopeMaid.Destroy, el._scopeMaid)
            el._scopeMaid = nil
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
