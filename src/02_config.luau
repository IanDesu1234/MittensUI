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
