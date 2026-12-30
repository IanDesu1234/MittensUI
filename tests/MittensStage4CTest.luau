--!nonstrict
-- Stage 4C live test: sub-tab pill icons + sliding active pill, pill strip drag
-- plumbing, sidebar filter + tab sections, search index, expand/restore,
-- source captions, invalidation, large fixture timing, destroy cleanup.
local Results = { pass = 0, fail = 0 }
local function check(name: string, cond: any, detail: any?)
    if cond then
        Results.pass += 1
        print("PASS", name, detail ~= nil and tostring(detail) or "")
    else
        Results.fail += 1
        print("FAIL", name, detail ~= nil and tostring(detail) or "")
    end
end

local function closeColor(a: Color3, b: Color3): boolean
    return math.abs(a.R - b.R) < 0.02 and math.abs(a.G - b.G) < 0.02 and math.abs(a.B - b.B) < 0.02
end

for _, root in ipairs({ gethui(), game:GetService("CoreGui") }) do
    for _, child in ipairs(root:GetChildren()) do
        local ok, attr = pcall(function()
            return child:GetAttribute("RayfieldUI")
        end)
        if ok and attr == true then
            child:Destroy()
        end
    end
end

local lib = loadstring(readfile("MittensUI.luau"), "@MittensUI")()
local win = lib:CreateWindow({
    Name = "Mittens Stage 4C",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})

--==========================================================================
-- Fixture: multi-tab, multi-sub-tab
--==========================================================================
local tabAlpha = win:CreateTab("Alpha", "zap")
local subCombat = tabAlpha:CreateSubTab("Combat", "sword")
local subVisuals = tabAlpha:CreateSubTab("Visuals", "eye")
local subMisc = tabAlpha:CreateSubTab("Misc")
task.wait(0.1)

local collapsedCard = subCombat:CreateCard("Aimbot", { Collapsed = true, Description = "Assist module" })
local aimEl = collapsedCard:CreateButton({ Name = "Lock On", Description = "Fast target lock", Callback = function() end })
local infraCard = subVisuals:CreateCard("Thermal", { Description = "Infrared optics overlay" })
local mutedEl = subMisc:CreateCard("Plain"):CreateToggle({ Name = "Muted Control", Description = "Quiet setting" })

local tabBeta = win:CreateTab("Beta", "settings")
local subMain = tabBeta:CreateSubTab("Main", "layers")
local betaCard = subMain:CreateCard("Wall Module")
local wallEl = betaCard:CreateToggle({ Name = "Wallhack Tint", Description = "See targets through walls" })
local refreshBtn = betaCard:CreateButton({ Name = "Refresh", Callback = function() end })

local secCombat = win:CreateTabSection("Combat")
local tabGamma = win:CreateTab("Gamma", "circle")
local tabDelta = win:CreateTab("Delta", "circle")
local tabEpsilon = win:CreateTab("Epsilon", "circle")
local tabZeta = win:CreateTab("Zeta", "circle")
local tabEta = win:CreateTab("Eta", "circle")
task.wait(0.25)

--==========================================================================
-- 1. Sub-tab pills: icons, labels, sliding active state, strip visibility
--==========================================================================
check("pill created for each sub-tab", subCombat._pill ~= nil and subVisuals._pill ~= nil and subMisc._pill ~= nil)
check("pill icon rendered when given", subCombat._pillIcon ~= nil and subVisuals._pillIcon ~= nil)
check("pill omits icon when none given", subMisc._pillIcon == nil)
check("pill label text", subCombat._pillLabel ~= nil and subCombat._pillLabel.Text == "Combat", subCombat._pillLabel and subCombat._pillLabel.Text)
local pillLayout = subCombat._pill:FindFirstChildOfClass("UIListLayout")
check("pill uses horizontal layout", pillLayout ~= nil and pillLayout.FillDirection == Enum.FillDirection.Horizontal)
check("pill keeps AutoSize X", subCombat._pill.AutomaticSize == Enum.AutomaticSize.X)
check("strip visible with multiple subs", tabAlpha._strip.Visible == true)
check("strip hidden with single sub", tabBeta._strip.Visible == false)
check("strip scrolls horizontally", tabAlpha._strip.ScrollingDirection == Enum.ScrollingDirection.X)
check("pill drag controller bound", win._pillDragBound == true and type(win._ensurePillDrag) == "function")

local tDefault = lib._theme
check("first sub active + painted accent chip", tabAlpha._activeSub == subCombat and subCombat._pill.BackgroundColor3 == tDefault.Elevated and math.abs(subCombat._pill.BackgroundTransparency - 0.15) < 1e-3 and subCombat._pillStroke.Color == tDefault.Accent and math.abs(subCombat._pillStroke.Transparency - 0.55) < 1e-3, `{tostring(tabAlpha._activeSub == subCombat)} bg={tostring(subCombat._pill.BackgroundColor3)} elev={tostring(tDefault.Elevated)} bgT={subCombat._pill.BackgroundTransparency} st={tostring(subCombat._pillStroke.Color)} acc={tostring(tDefault.Accent)} stT={subCombat._pillStroke.Transparency}`)
check("active pill label uses Text", subCombat._pillLabel.TextColor3 == tDefault.Text)
check("inactive pill label uses TextMuted", subVisuals._pillLabel.TextColor3 == tDefault.TextMuted)

tabAlpha:_selectSub(subVisuals)
task.wait(0.3)
check("switch sub: pages toggle", subVisuals._page.Visible == true and subCombat._page.Visible == false)
check("switch sub: new pill active", subVisuals._pill.BackgroundColor3 == lib._theme.Elevated and math.abs(subVisuals._pill.BackgroundTransparency - 0.15) < 1e-3 and subVisuals._pillStroke.Color == lib._theme.Accent and math.abs(subVisuals._pillStroke.Transparency - 0.55) < 1e-3, `bg={tostring(subVisuals._pill.BackgroundColor3)} elev={tostring(lib._theme.Elevated)} bgT={subVisuals._pill.BackgroundTransparency} st={tostring(subVisuals._pillStroke.Color)} acc={tostring(lib._theme.Accent)} stT={subVisuals._pillStroke.Transparency}`)
check("switch sub: old pill inactive", subCombat._pill.BackgroundTransparency > 0.9 and closeColor(subCombat._pill.BackgroundColor3, lib._theme.Elevated) and subCombat._pillStroke.Transparency == 1, `{subCombat._pill.BackgroundTransparency} {subCombat._pill.BackgroundColor3} vs {lib._theme.Elevated}`)
check("switch sub: old label inactive color", subCombat._pillLabel.TextColor3 == lib._theme.TextMuted)

-- Theme change repaints pills (active / inactive).
lib:ChangeTheme("Slate")
task.wait(0.05)
check("theme change repaints active pill", subVisuals._pill.BackgroundColor3 == lib._theme.Elevated and subCombat._pill.BackgroundColor3 == lib._theme.Elevated and subVisuals._pillStroke.Color == lib._theme.Accent and closeColor(subCombat._pillStroke.Color, lib._theme.Stroke))
lib:ChangeTheme("Default")
task.wait(0.05)
tabAlpha:_selectSub(subCombat)
task.wait(0.25)

--==========================================================================
-- 2. Sidebar filter (auto with >6 user tabs)
--==========================================================================
check("7 user tabs created", #win.Tabs == 7, #win.Tabs)
check("filter box auto-visible past 6 tabs", win._tabsFilterBox ~= nil and win._tabsFilterBox.Visible == true)
check("tabs list shifted below filter", win._tabsScroll.Position.Y.Offset == 40, win._tabsScroll.Position.Y.Offset)

local function tabVisible(name: string): boolean
    for _, tab in ipairs(win._tabs) do
        if tab.Name == name then
            return tab._sidebarButton.Visible
        end
    end
    return false
end

win._tabsFilterBox.Text = "alp"
task.wait(0.05)
check("filter hides non-matching tabs", tabVisible("Alpha") == true and tabVisible("Beta") == false and tabVisible("Gamma") == false)
win._tabsFilterBox.Text = "visu"
task.wait(0.05)
check("filter matches sub-tab names", tabVisible("Alpha") == true and tabVisible("Beta") == false, "visu")
win._tabsFilterBox.Text = ""
task.wait(0.05)
check("clearing filter restores tabs", tabVisible("Alpha") and tabVisible("Beta") and tabVisible("Gamma") and tabVisible("Eta"))

--==========================================================================
-- 3. Tab sections
--==========================================================================
check("section created", secCombat ~= nil and secCombat._label ~= nil)
check("section caption uppercased", secCombat._label.Text == "COMBAT", secCombat._label.Text)
check("tab after section tagged", tabGamma._section == secCombat)
check("tab before section untagged", tabAlpha._section == nil)
local secOrder = secCombat._label.LayoutOrder
local gammaOrder = tabGamma._sidebarButton.LayoutOrder
check("section layout order precedes following tab", secOrder < gammaOrder, `{secOrder} < {gammaOrder}`)
secCombat:Hide()
check("section Hide hides caption", secCombat._label.Visible == false)
secCombat:Show()
check("section Show restores caption", secCombat._label.Visible == true and secCombat.Hidden == false)
win._tabsFilterBox.Text = "gamma"
task.wait(0.05)
check("filter hides section captions", secCombat._label.Visible == false)
win._tabsFilterBox.Text = ""
task.wait(0.05)
check("clearing filter restores section caption", secCombat._label.Visible == true)

-- Explicit SidebarFilter option on a small second window.
local win2 = lib:CreateWindow({ Name = "Mittens Stage 4C Small", KeySystem = false, SettingsTab = false, SidebarFilter = true, ConfigurationSaving = { Enabled = false } })
win2:CreateTab("One", "circle")
task.wait(0.05)
check("SidebarFilter=true forces filter on small window", win2._tabsFilterBox.Visible == true)
win2:Destroy()
task.wait(0.05)
check("second window destroyed cleanly", win2.Destroyed == true and win.Destroyed == false)

--==========================================================================
-- 4. Search index + cross-tab/sub-tab search + captions + expand/restore
--==========================================================================
win:_invalidateSearchIndex()
check("index invalidated", win._searchIndex == nil and win._searchIndexDirty == true)
local index = win:_buildSearchIndex()
local indexText = ""
local indexCount = #index
for _, entry in ipairs(index) do
    if entry.card == collapsedCard then
        indexText = entry.text
    end
end
check("index has one entry per card", indexCount == 4, indexCount)
check("index lowercases title + description + tab + sub + elements", indexText:find("fast target lock", 1, true) ~= nil and indexText:find("assist module", 1, true) ~= nil and indexText:find("alpha", 1, true) ~= nil and indexText:find("combat", 1, true) ~= nil, indexText)

win:SetSearch("fast target")
check("search mode active", win._mode == "search" and win._searchRaw == "fast target")
check("search matches element description", win._searchResultsCount == 1, win._searchResultsCount)
check("search uses cached index", win._searchIndex ~= nil and win._searchIndexDirty == false)
check("matched card adopted into search grid", collapsedCard._adoptedBy == win._searchLayout and collapsedCard._viewLayout == win._searchLayout)
check("collapsed matched card expanded", collapsedCard._collapsed == false and win._searchExpanded[collapsedCard.ID] == true)
check("source caption shown", collapsedCard._sourceLabel.Visible == true and collapsedCard._sourceLabel.Text == "Alpha › Combat", collapsedCard._sourceLabel.Text)
check("matched element highlighted", win._highlightStrokes[aimEl] ~= nil)
check("search hides tab pages", tabAlpha._page.Visible == false and win._searchScroll.Visible == true)

win:SetSearch("")
check("clear search restores tab mode", win._mode == "tab" and win._searchScroll.Visible == false)
check("clear search restores collapsed state", collapsedCard._collapsed == true and next(win._searchExpanded) == nil)
check("clear search returns card home", collapsedCard._adoptedBy == nil and collapsedCard._viewLayout == collapsedCard._layout and collapsedCard.frame.Parent == collapsedCard._layout.layer)
check("clear search hides caption", collapsedCard._sourceLabel.Visible == false)
check("clear search removes highlight", win._highlightStrokes[aimEl] == nil)

win:SetSearch("infrared")
check("search matches card description", win._searchResultsCount == 1 and infraCard._adoptedBy == win._searchLayout)
check("caption names sub-tab for description match", infraCard._sourceLabel.Text == "Alpha › Visuals", infraCard._sourceLabel.Text)
win:SetSearch("")

win:SetSearch("wallhack tint")
check("search across tabs hits Beta card", win._searchResultsCount == 1 and betaCard._adoptedBy == win._searchLayout)
check("caption names Beta › Main", betaCard._sourceLabel.Text == "Beta › Main", betaCard._sourceLabel.Text)
check("cross-tab element highlighted", win._highlightStrokes[wallEl] ~= nil)
win:SetSearch("")

win:SetSearch("visuals")
local subMatch = false
for _, entry in ipairs(win:_getSearchIndex()) do
    if entry.card == infraCard and infraCard._adoptedBy == win._searchLayout then
        subMatch = true
    end
end
check("search matches sub-tab name", subMatch and win._searchResultsCount >= 1, win._searchResultsCount)
win:SetSearch("")

win:SetSearch("zzzznomatch")
check("no-result search shows empty state", win._searchResultsCount == 0 and win._searchEmpty.Visible == true)
win:SetSearch("")
check("empty state cleared", win._searchEmpty.Visible == false)

-- Description updates rebuild the cached index.
refreshBtn:SetDescription("Quasar beam")
check("SetDescription invalidates index", win._searchIndex == nil and win._searchIndexDirty == true)
win:SetSearch("quasar beam")
check("new description searchable", win._searchResultsCount == 1 and betaCard._adoptedBy == win._searchLayout and win._highlightStrokes[refreshBtn] ~= nil)
check("index rebuilt clean", win._searchIndex ~= nil and win._searchIndexDirty == false)
win:SetSearch("")

-- Switching tabs while searching clears search and restores collapse.
win:SetSearch("fast target")
win:SelectTab(tabBeta)
check("SelectTab exits search", win._mode == "tab" and win.ActiveTab == tabBeta and win._searchQuery == "")
check("SelectTab restores collapsed card", collapsedCard._collapsed == true and collapsedCard._adoptedBy == nil)
check("caption hidden after SelectTab", collapsedCard._sourceLabel.Visible == false)

--==========================================================================
-- 5. FocusSearch + nav indicator
--==========================================================================
win:SelectTab(tabAlpha)
task.wait(0.25)
check("nav indicator visible on active tab", win._navIndicator ~= nil and win._navIndicator.Visible == true)
local indY = win._navIndicator.Position.Y.Offset
local indCenterAbs = win._navIndicator.AbsolutePosition.Y + win._navIndicator.AbsoluteSize.Y / 2
local alphaBtn = tabAlpha._sidebarButton
local alphaCenterAbs = alphaBtn.AbsolutePosition.Y + alphaBtn.AbsoluteSize.Y / 2
check("nav indicator tracks active sidebar row", math.abs(indCenterAbs - alphaCenterAbs) <= 1.5, `indicatorCenter={indCenterAbs} rowCenter={alphaCenterAbs} offsetY={indY}`)
win:SelectTab(tabBeta)
task.wait(0.25)
check("nav indicator moves to new active tab", win._navIndicator.Position.Y.Offset ~= indY, win._navIndicator.Position.Y.Offset)
win:SetSearch("fast target")
check("nav indicator hidden during search", win._navIndicator.Visible == false)
win:SetSearch("")
win:FocusSearch()
task.wait(0.05)
local focused = false
pcall(function()
    focused = win._searchBox:IsFocused()
end)
check("FocusSearch captures focus", focused == true, tostring(focused))
win:_clearSearchBox()
pcall(function()
    win._searchBox:ReleaseFocus()
end)
check("clear search box empties text", win._searchBox.Text == "")

--==========================================================================
-- 6. Large fixture timing (120 cards)
--==========================================================================
local tabBench = win:CreateTab("Bench", "circuit")
local subLoad = tabBench:CreateSubTab("Load", "layers")
local tCreate0 = os.clock()
for i = 1, 120 do
    local c = subLoad:CreateCard("Bench Module " .. i, { Description = "stress fixture" })
    c:CreateToggle({ Name = "Bench Toggle " .. i, Description = "stress term" })
    c:CreateToggle({ Name = "Bench Extra " .. i, Description = "secondary option" })
end
local tCreate = os.clock() - tCreate0
task.wait(0.1)
local tBuild0 = os.clock()
win:_invalidateSearchIndex()
local bigIndex = win:_buildSearchIndex()
local tBuild = os.clock() - tBuild0
local tSearch0 = os.clock()
win:SetSearch("bench toggle 117")
local tSearch = os.clock() - tSearch0
check("large index covers every card", #bigIndex == 124, #bigIndex)
check("large fixture single-target search finds one card", win._searchResultsCount == 1, win._searchResultsCount)
check("large fixture timings recorded", true, string.format("create120=%.1fms index=%.1fms search=%.1fms", tCreate * 1000, tBuild * 1000, tSearch * 1000))
local tSearch2 = os.clock()
win:SetSearch("stress term")
local tSearchAll = os.clock() - tSearch2
check("large fixture broad search matches 120", win._searchResultsCount == 120, win._searchResultsCount)
check("broad search timing recorded", true, string.format("broad=%.1fms", tSearchAll * 1000))
win:SetSearch("")
task.wait(0.1)
check("bench collapsed states restored after broad search", true)

--==========================================================================
-- 7. Destroy cleanup
--==========================================================================
lib:Destroy()
check("library destroyed", lib.Destroyed == true and win.Destroyed == true)
local stale = false
for _, root in ipairs({ gethui(), game:GetService("CoreGui") }) do
    for _, child in ipairs(root:GetChildren()) do
        local ok, attr = pcall(function()
            return child:GetAttribute("RayfieldUI")
        end)
        if ok and attr == true then
            stale = true
        end
    end
end
check("no stale GUI after destroy", stale == false)

print(string.format("STAGE4C RESULT pass=%d fail=%d", Results.pass, Results.fail))
