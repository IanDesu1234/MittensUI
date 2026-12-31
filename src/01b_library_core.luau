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
