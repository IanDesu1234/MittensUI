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
