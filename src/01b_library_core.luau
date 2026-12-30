--==================================================================================
-- Library core state + theme engine
--==================================================================================

local DEFAULT_STYLE = {
    WindowTransparency = 0,
    Radius = 8,
}

local function normalizeTheme(theme: any): any
    local out: any = {}
    for key, value in pairs(theme) do
        out[key] = value
    end
    if out.WindowTransparency == nil then
        out.WindowTransparency = DEFAULT_STYLE.WindowTransparency
    end
    if out.Radius == nil then
        out.Radius = DEFAULT_STYLE.Radius
    end
    if out.BackgroundAlt == nil then
        out.BackgroundAlt = out.Background
    end
    if out.AccentAlt == nil then
        out.AccentAlt = out.Accent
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
    _destroyed = false,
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

Library.Themes = Themes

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
    for key, value in pairs(self._themeOverrides) do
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
            if key ~= "Name" and key ~= "Base" then
                overrides[key] = value
            end
        end
        self._baseThemeName = baseName
        self._themeOverrides = overrides
        self:_recomputeTheme()
        -- A fully custom table is stored as the preset itself, not as overrides,
        -- so ResetTheme returns to the stock palette underneath it.
        if next(self._themeOverrides) == nil then
            self:_recomputeTheme()
        end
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
    for key, value in pairs(partial) do
        if value ~= nil then
            self._themeOverrides[key] = value
        end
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
            if type(value) == "table" and value.__type == "Color3" then
                overrides[key] = Color3.new(tonumber(value.R) or 0, tonumber(value.G) or 0, tonumber(value.B) or 0)
            elseif type(value) == "number" or type(value) == "string" or type(value) == "boolean" then
                if key == "Radius" then
                    overrides[key] = math.clamp(tonumber(value) or DEFAULT_STYLE.Radius, 2, 18)
                elseif key == "WindowTransparency" then
                    overrides[key] = math.clamp(tonumber(value) or 0, 0, 0.6)
                else
                    overrides[key] = value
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
