--!nonstrict
-- MittensUI V4 live harness: lifecycle teardown, per-element maid scope,
-- Tab/SubTab destruction, destroyed-element callback guards, Code:GetCode.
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

local function hasItem(list: any, item: any): boolean
    if type(list) ~= "table" then
        return false
    end
    for _, v in ipairs(list) do
        if v == item then
            return true
        end
    end
    return false
end

local function liveBindings(lib: any): number
    local n = 0
    for _, b in ipairs(lib._themeBindings) do
        if b.alive then
            n += 1
        end
    end
    return n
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
    Name = "Mittens V4 Lifecycle",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
local tabA = win:CreateTab("Alpha", "home")
local tabB = win:CreateTab("Beta", "settings")
local card = tabA:CreateCard("Lifecycle", { Description = "teardown checks" })
-- Wait for window-owned async setup (loading fade tween, avatar thumbnail) so
-- the maid baselines below cover a settled window, not startup work.
task.wait(2)

--==========================================================================
-- Per-element scope maid + tooltip + theme registry cleanup
--==========================================================================
local maidBaseline = #win._maid._tasks
local bindBaseline = liveBindings(lib)
local elementsBaseline = #card._elements

local sliderCb = 0
local slider = card:CreateSlider({
    Name = "Probe Slider",
    Flag = "v4_probe_slider",
    Min = 0,
    Max = 100,
    CurrentValue = 25,
    Callback = function()
        sliderCb += 1
    end,
})
check("slider created with scope maid", slider ~= nil and slider._scopeMaid ~= nil)
check("scope maid captured its connections", slider._scopeMaid ~= nil and #slider._scopeMaid._tasks > 0, slider._scopeMaid and #slider._scopeMaid._tasks)
check("capture cleared after build", win._maid._capture == nil)
check("slider registered", hasItem(win._elements, slider) and hasItem(card._elements, slider))
local bindWithSlider = liveBindings(lib)
check("slider added live theme bindings", bindWithSlider > bindBaseline, bindWithSlider - bindBaseline)
local tip = slider._tooltip
check("slider tooltip attached", tip ~= nil and tip._active == true)

sliderCb = 0
slider:SetValue(60)
check("slider SetValue fires callback live", sliderCb == 1 and slider:GetValue() == 60, sliderCb)

slider:Destroy()
check("destroy removes from element registries", (not hasItem(win._elements, slider)) and (not hasItem(card._elements, slider)))
check("destroy clears flag registry", lib._elementsByFlag["v4_probe_slider"] == nil and win._elementsByFlag["v4_probe_slider"] == nil)
check("destroy releases scope maid", slider._scopeMaid == nil)
check("destroy restores window maid baseline", #win._maid._tasks == maidBaseline, #win._maid._tasks - maidBaseline)
check("destroy retires theme bindings", liveBindings(lib) == bindBaseline, liveBindings(lib) - bindBaseline)
check("destroy deactivates tooltip", tip ~= nil and tip._active == false)
check("destroy removes container", slider.Container.Parent == nil)
check("element list back to baseline", #card._elements == elementsBaseline)

sliderCb = 0
slider:SetValue(90)
slider:SetVisible(false)
slider:SetDisabled(true)
slider:SetDescription("after destroy")
slider:OnChanged(function()
    sliderCb += 1
end)
task.wait(0.05)
check("destroyed element ignores API calls and callbacks", sliderCb == 0 and slider:GetValue() == 60, sliderCb)
check("destroyed element GetValue stays intact", slider:GetValue() == 60)
slider:Destroy()
check("double destroy safe", slider._destroyed == true)

-- Theme repaint must not resurrect or error on retired entries.
lib:SetThemeOverrides({ Accent = Color3.fromRGB(255, 120, 40) })
task.wait(0.05)
local afterOverride = liveBindings(lib)
lib:ResetTheme()
task.wait(0.05)
check("theme repaint skips retired bindings", liveBindings(lib) == afterOverride and afterOverride == bindBaseline, afterOverride)

--==========================================================================
-- Repeated create/destroy stress (bounded window maid and theme registry)
--==========================================================================
local stressBaseline = #win._maid._tasks
local stressBind = liveBindings(lib)
for i = 1, 60 do
    local s = card:CreateSlider({
        Name = "Stress " .. i,
        Flag = "v4_stress_" .. i,
        Min = 0,
        Max = 100,
        CurrentValue = i % 100,
    })
    s:Destroy()
end
task.wait(0.05)
check("60 create/destroy: window maid does not grow", #win._maid._tasks == stressBaseline, #win._maid._tasks - stressBaseline)
check("60 create/destroy: live theme bindings do not grow", liveBindings(lib) == stressBind, liveBindings(lib) - stressBind)
check("60 create/destroy: flags unregistered", lib._elementsByFlag["v4_stress_60"] == nil and win._elementsByFlag["v4_stress_1"] == nil)
check("60 create/destroy: capture still cleared", win._maid._capture == nil)
-- Dead registry entries may remain in the backing arrays; confirm the theme
-- engine prunes them on repaint instead of iterating them forever.
local rawBefore = #lib._themeBindings
lib:SetThemeOverrides({ Accent = Color3.fromRGB(90, 200, 255) })
task.wait(0.05)
lib:ResetTheme()
task.wait(0.05)
check("theme repaint prunes dead bindings", #lib._themeBindings < rawBefore and liveBindings(lib) == stressBind, rawBefore .. " -> " .. #lib._themeBindings)

--==========================================================================
-- Code:GetCode + edit sync
--==========================================================================
local codeCb = 0
local code = card:CreateCode({
    Name = "Getter Probe",
    Language = "lua",
    Code = "print('one')",
    Flag = "v4_code_probe",
    Callback = function()
        codeCb += 1
    end,
})
check("Code GetCode reads initial content", code:GetCode() == "print('one')" and code:Get() == "print('one')", code:GetCode())
code:SetCode("print('two')")
check("Code SetCode updates GetCode + fires callback", code:GetCode() == "print('two')" and codeCb == 1, codeCb)
code:Destroy()
codeCb = 0
code:SetCode("print('three')")
check("destroyed Code ignores SetCode", codeCb == 0 and code:GetCode() == "print('two')")

--==========================================================================
-- SubTab destruction
--==========================================================================
local tabC = win:CreateTab("Gamma", "star")
local sub1 = tabC:CreateSubTab("One", "circle")
local sub2 = tabC:CreateSubTab("Two", "circle")
local sub3 = tabC:CreateSubTab("Three", "circle")
task.wait(0.05)
check("sub-tabs registered", hasItem(tabC._subs, sub1) and hasItem(tabC._subs, sub2) and hasItem(tabC._subs, sub3))
check("sub-tab ids indexed", win._subsById[sub1.ID] == sub1 and win._subsById[sub2.ID] == sub2 and win._subsById[sub3.ID] == sub3)
check("sub-tabs have pills", sub1._pill ~= nil and sub2._pill ~= nil and sub3._pill ~= nil)
local selRet = tabC:SelectSubTab("Two")
check("SelectSubTab by name switches page", selRet == tabC and tabC._activeSub == sub2 and sub2._page.Visible == true)
tabC:SelectSubTab(3, true)
check("SelectSubTab by index + silent switches page", tabC._activeSub == sub3 and sub3._page.Visible == true)
tabC:SelectSubTab("Does Not Exist")
check("SelectSubTab unknown target ignored", tabC._activeSub == sub3)
tabC:SelectSubTab(sub1, true)
check("SelectSubTab by handle switches page", tabC._activeSub == sub1 and sub1._page.Visible == true)
task.wait(0.05)

local pill2 = sub2._pill
sub2:Destroy()
check("destroyed inactive sub removed from tab", (not hasItem(tabC._subs, sub2)) and #tabC._subs == 2, #tabC._subs)
check("destroyed sub removed from window index", win._subsById[sub2.ID] == nil)
check("destroyed sub pill destroyed", pill2.Parent == nil and sub2._pill == nil)
check("destroyed sub page destroyed", sub2._page == nil)
check("active sub unchanged after inactive destroy", tabC._activeSub == sub1)
sub2:Destroy()
check("sub destroy idempotent", sub2._destroyed == true)

local pill1 = sub1._pill
sub1:Destroy()
check("active sub destruction promotes next sub", tabC._activeSub == sub3, tabC._activeSub and tabC._activeSub.Name)
check("promoted sub page visible", sub3._page.Visible == true)
check("promoted sub pill painted active", sub3._pill ~= nil and sub3._pill.BackgroundTransparency < 1 and sub3._pillLabel.TextColor3 == lib._theme.Text, sub3._pill and sub3._pill.BackgroundTransparency)
check("destroyed active sub pill destroyed", pill1.Parent == nil)
check("destroyed active sub index cleared", win._subsById[sub1.ID] == nil)
check("sub holder state refreshed", #tabC._subs == 1)
sub3:Destroy()
check("last sub destroyed leaves empty list", #tabC._subs == 0 and tabC._activeSub == nil)
check("all sub indexes cleared", win._subsById[sub3.ID] == nil)

--==========================================================================
-- Tab destruction
--==========================================================================
local tabC2 = win:CreateTab("Gamma2", "star")
local c2sub = tabC2:CreateSubTab("Only", "circle")
task.wait(0.05)
check("tab registered in all lists", hasItem(win._tabs, tabC2) and hasItem(win.Tabs, tabC2) and hasItem(win._allTabs, tabC2) and win._tabById[tabC2.ID] == tabC2)
local c2btn = tabC2._sidebarButton
local c2page = tabC2._page
local c2subPill = c2sub._pill
tabC2:Destroy()
check("tab destroy removes from win._tabs", not hasItem(win._tabs, tabC2))
check("tab destroy removes from win.Tabs", not hasItem(win.Tabs, tabC2))
check("tab destroy removes from win._allTabs", not hasItem(win._allTabs, tabC2))
check("tab destroy clears id index", win._tabById[tabC2.ID] == nil)
check("tab destroy destroys sidebar button and page", c2btn.Parent == nil and c2page.Parent == nil)
check("tab destroy destroys owned subs and pills", c2sub._destroyed == true and c2subPill.Parent == nil and win._subsById[c2sub.ID] == nil)
tabC2:Destroy()
check("tab destroy idempotent", tabC2._destroyed == true)

-- Destroy the inactive tab B while tab A is active.
local tabsBefore = #win._tabs
local bPage = tabB._page
win:SelectTab(tabA)
task.wait(0.05)
tabB:Destroy()
check("inactive tab destroy shrinks win._tabs", #win._tabs == tabsBefore - 1 and not hasItem(win._tabs, tabB))
check("inactive tab destroy keeps ActiveTab", win.ActiveTab == tabA and win._tabById[tabB.ID] == nil)
check("inactive tab page destroyed", bPage.Parent == nil)
check("inactive tab destroy keeps first tab", win._firstTab == tabA, win._firstTab and win._firstTab.Name)

-- Destroy the active tab A; the next live tab must be adopted.
local aPage = tabA._page
win:SelectTab(tabA)
task.wait(0.05)
tabA:Destroy()
check("active tab destroy promotes remaining tab", win.ActiveTab ~= nil and win.ActiveTab ~= tabA and win.ActiveTab._destroyed ~= true, win.ActiveTab and win.ActiveTab.Name)
check("promoted tab page visible", win.ActiveTab ~= nil and win.ActiveTab._page.Visible == true)
check("active tab remove clears id + lists", win._tabById[tabA.ID] == nil and not hasItem(win._tabs, tabA) and not hasItem(win.Tabs, tabA))
check("active tab page destroyed", aPage.Parent == nil)
check("first tab recomputed", win._firstTab == tabC and win._firstTab ~= tabA, win._firstTab and win._firstTab.Name)

-- Destroy every remaining tab, then create a fresh one.
for i = #win._tabs, 1, -1 do
    win._tabs[i]:Destroy()
end
task.wait(0.05)
check("all tabs destroyed leaves none registered", #win._tabs == 0 and #win.Tabs == 0 and #win._allTabs == 0)
check("no stale ActiveTab after all destroyed", win.ActiveTab == nil)
check("settings tab untouched (disabled)", win._settingsTab == nil)
local delta = win:CreateTab("Delta", "folder")
task.wait(0.05)
check("CreateTab works after full teardown", delta ~= nil and win.ActiveTab == delta and hasItem(win._tabs, delta) and win._tabById[delta.ID] == delta)
check("fresh tab has sidebar + page", delta._sidebarButton ~= nil and delta._page ~= nil)

--==========================================================================
-- Window destroy + re-create
--==========================================================================
win:Destroy()
task.wait(0.1)
local leftover = false
for _, root in ipairs({ gethui(), game:GetService("CoreGui") }) do
    for _, child in ipairs(root:GetChildren()) do
        local ok, attr = pcall(function()
            return child:GetAttribute("RayfieldUI")
        end)
        if ok and attr == true then
            leftover = true
        end
    end
end
check("window destroy leaves no RayfieldUI screen", leftover == false)
check("library window list empty", #lib._windows == 0)

local lib2 = loadstring(readfile("MittensUI.luau"), "@MittensUIRe")()
local win2 = lib2:CreateWindow({
    Name = "Mittens V4 Re",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
local reTab = win2:CreateTab("Again", "home")
local reCard = reTab:CreateCard("Re", {})
local reToggle = reCard:CreateToggle({ Name = "Re Toggle", Flag = "v4_re", CurrentValue = true })
check("recreated library/window works", reToggle:GetValue() == true and lib2.Flags.v4_re == true)
reToggle:Destroy()
reToggle:SetValue(false)
check("recreated element destroy clean", reToggle._destroyed == true and reToggle:GetValue() == true)
lib2:Destroy()
task.wait(0.1)
check("second library destroy clean", #lib2._windows == 0)

print(string.format("V4_RESULT pass=%d fail=%d", Results.pass, Results.fail))
getgenv().V4Results = Results
