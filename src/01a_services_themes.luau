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
local CARD_HEADER_HEIGHT = 38
local CARD_GAP = 12
local CARD_PAD_X = 8
local CARD_PAD_BOTTOM = 8
local CARD_PLACEHOLDER_HEIGHT = 44
local FLOAT_WIDTH = 288
local FLOAT_HEADER_HEIGHT = 32
local FLOAT_PAD = 6
local COLUMN_3_MIN_WIDTH = 820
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
-- Theme definitions
--==================================================================================

-- Sapphire Edition palettes. Same 15 Theme fields + Name as baseline, plus two
-- optional accent fields (AccentAlt, BackgroundAlt) that custom themes may omit.
--   Default — "Sapphire" deep navy-black + royal blue
--   Slate   — "Obsidian" greyscale graphite + silver
--   Light   — "Paper"    cool white + cobalt
local Themes: { [string]: Theme } = {
    Default = {
        Name = "Default",
        Background = Color3.fromRGB(6, 6, 9),
        BackgroundAlt = Color3.fromRGB(36, 38, 46),
        Surface = Color3.fromRGB(12, 12, 16),
        Elevated = Color3.fromRGB(24, 25, 32),
        Interactive = Color3.fromRGB(33, 34, 43),
        Input = Color3.fromRGB(20, 21, 28),
        Text = Color3.fromRGB(232, 233, 240),
        SubText = Color3.fromRGB(152, 154, 168),
        Accent = Color3.fromRGB(78, 132, 255),
        AccentAlt = Color3.fromRGB(140, 205, 255),
        OnAccent = Color3.fromRGB(255, 255, 255),
        Knob = Color3.fromRGB(255, 255, 255),
        Stroke = Color3.fromRGB(88, 92, 110),
        StrokeTransparency = 0.88,
        Danger = Color3.fromRGB(236, 88, 88),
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
        StrokeTransparency = 0.88,
        Danger = Color3.fromRGB(236, 88, 88),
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
        Shadow = Color3.fromRGB(0, 0, 0),
    },
}
