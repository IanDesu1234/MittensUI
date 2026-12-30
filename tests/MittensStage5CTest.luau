--!nonstrict
-- Stage 5C live harness: R9 multi-window flag scoping, R12 Destroy(full)/Reset,
-- config snapshot sanitization, R7 tracked tween manager, R13 panel clamp on fit.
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

local TEST_FILE = "Stage5C_harness.json"
local TEST_PATH = "RayfieldConfigs/" .. TEST_FILE
local LOAD_FILE = "Stage5C_store.json"
local LOAD_PATH = "RayfieldConfigs/" .. LOAD_FILE
if type(delfile) == "function" then
    pcall(delfile, TEST_PATH)
    pcall(delfile, LOAD_PATH)
end

local function waitReady(w: any)
    local waits = 0
    while w._sequence ~= "ready" and waits < 6 do
        task.wait(0.1)
        waits += 0.1
    end
    return w._sequence == "ready"
end

local lib = loadstring(readfile("MittensUI.luau"), "@MittensUI")()
local configOpts = { Enabled = false, FolderName = "RayfieldConfigs", FileName = TEST_FILE }
local wA = lib:CreateWindow({ Name = "Mittens 5C A", Icon = "zap", KeySystem = false, SettingsTab = false, ConfigurationSaving = configOpts })
local tabA = wA:CreateTab("Main", "home")
local cardA = tabA:CreateCard("Alpha", { Description = "first card" })
local elA = cardA:CreateToggle({ Name = "Shared Toggle", Flag = "s5c_shared", CurrentValue = false })
local elAOnly = cardA:CreateToggle({ Name = "Only A", Flag = "s5c_only_a", CurrentValue = false })

local wB = lib:CreateWindow({ Name = "Mittens 5C B", Icon = "zap", KeySystem = false, SettingsTab = false, ConfigurationSaving = configOpts })
local tabB = wB:CreateTab("Main", "home")
local cardB = tabB:CreateCard("Beta", { Description = "second card" })
local elB = cardB:CreateToggle({ Name = "Shared Toggle", Flag = "s5c_shared", CurrentValue = true })
task.wait(0.35)
for _, w in ipairs({ wA, wB }) do
    local waits = 0
    while w._sequence ~= "ready" and waits < 5 do
        task.wait(0.1)
        waits += 0.1
    end
end
check("both windows ready", wA._sequence == "ready" and wB._sequence == "ready", wA._sequence .. "/" .. wB._sequence)

--==========================================================================
-- 1. R9: per-window flag scoping
--==========================================================================
check("primary window Flags aliases Library.Flags", wA.Flags == lib.Flags)
check("secondary window Flags is its own table", wB.Flags == wB._flags and wB.Flags ~= lib.Flags)
check("Library.Flags holds primary value", lib.Flags.s5c_shared == false, lib.Flags.s5c_shared)
check("B owns its own initial value", wB:GetFlag("s5c_shared") == true, wB:GetFlag("s5c_shared"))
elB:Set(false)
check("B toggle write stays on B", wB:GetFlag("s5c_shared") == false and elB:Get() == false)
check("B write does not touch primary mirror", lib.Flags.s5c_shared == false and wA:GetFlag("s5c_shared") == false)
check("B write does not touch A element", elA:Get() == false)
elA:Set(true)
check("A toggle write updates primary mirror", lib.Flags.s5c_shared == true and wA:GetFlag("s5c_shared") == true)
check("A write does not touch B element", wB:GetFlag("s5c_shared") == false and elB:Get() == false)
check("unique flag invisible to other window", wB:GetFlag("s5c_only_a") == nil)
wB:SetFlag("s5c_manual", 42)
check("Window:SetFlag writes own table only", wB:GetFlag("s5c_manual") == 42 and lib.Flags.s5c_manual == nil)
local flagsB = wB:GetFlags()
check("Window:GetFlags lists B flags", flagsB.s5c_manual == 42 and flagsB.s5c_shared == false and flagsB.s5c_only_a == nil)
local flagsA = wA:GetFlags()
check("Window:GetFlags lists A flags", flagsA.s5c_shared == true and flagsA.s5c_only_a == false and flagsA.s5c_manual == nil)

--==========================================================================
-- 2. Snapshot scoping
--==========================================================================
local snapA = lib:_takeSnapshot(wA)
local snapB = lib:_takeSnapshot(wB)
check("A snapshot captures A flags", snapA.Flags.s5c_shared == true and snapA.Flags.s5c_only_a == false)
check("A snapshot excludes B-only flags", snapA.Flags.s5c_manual == nil)
check("B snapshot captures B flags", snapB.Flags.s5c_shared == false and snapB.Flags.s5c_manual == 42)
check("B snapshot excludes A-only flags", snapB.Flags.s5c_only_a == nil)

-- Apply B's snapshot with shared=true / manual=99 to B: only B changes.
local patched = { Flags = { s5c_shared = true, s5c_manual = 99 }, Theme = snapB.Theme }
local applied = lib:_applySnapshot(wB, patched)
check("_applySnapshot accepted cleaned snapshot", applied == true)
check("B elements updated from snapshot", elB:Get() == true and wB:GetFlag("s5c_shared") == true and wB:GetFlag("s5c_manual") == 99)
check("A untouched by B snapshot apply", elA:Get() == true and lib.Flags.s5c_shared == true and lib.Flags.s5c_manual == nil)

-- Snapshot carrying only A's unique flag applied to B must not touch A.
local cross = lib:_applySnapshot(wB, { Flags = { s5c_only_a = true } })
check("cross-window snapshot applied safely", cross == true and wB:GetFlag("s5c_only_a") == true and elA:Get() == true and lib.Flags.s5c_only_a == false)

--==========================================================================
-- 3. Re-primary after destroying the first window
--==========================================================================
wA:SetFlag("s5c_reprimary", "fromA")
wB:SetFlag("s5c_shared", false)
wA:Destroy()
task.wait(0.1)
check("destroying first window keeps second alive", wA.Destroyed == true and wB.Destroyed == false and #lib._windows == 1)
check("second window becomes primary", lib:_firstWindow() == wB)
check("Library.Flags mirrored from new primary", lib.Flags.s5c_shared == false and lib.Flags.s5c_reprimary == nil and lib.Flags.s5c_manual == 99)
check("Library._elementsByFlag mirrored from new primary", lib._elementsByFlag.s5c_shared == elB and lib._elementsByFlag.s5c_only_a == nil)
check("new primary GetFlag reads own state", wB:GetFlag("s5c_shared") == false)

--==========================================================================
-- 4. R12: Destroy() default preserves prefs; Destroy(true)/Reset wipe
--==========================================================================
lib:SetThemeOverrides({ Accent = Color3.fromRGB(200, 100, 50), Radius = 12 })
wB:SetFlag("s5c_before_destroy", "keep")
lib:SaveProfile("t5c_profile", wB)
check("profile saved", lib._profiles["t5c_profile"] ~= nil)
local okPreset = lib:SaveThemePreset("t5c_preset")
check("theme preset saved", okPreset == true and lib._themePresets["t5c_preset"] ~= nil)

lib:Destroy()
check("Destroy() tears down windows", lib.Destroyed == true and #lib._windows == 0 and wB.Destroyed == true)
check("Destroy() keeps theme overrides", lib._themeOverrides.Accent ~= nil and lib._themeOverrides.Radius == 12)
check("Destroy() keeps named profiles", lib._profiles["t5c_profile"] ~= nil and lib._profiles["t5c_profile"].Flags.s5c_before_destroy == "keep")
check("Destroy() keeps theme presets", lib._themePresets["t5c_preset"] ~= nil)

local wC = lib:CreateWindow({ Name = "Mittens 5C C", Icon = "zap", KeySystem = false, SettingsTab = false, ConfigurationSaving = configOpts })
local tabC = wC:CreateTab("Main", "home")
local cardC = tabC:CreateCard("Gamma", { Description = "third card" })
local elC = cardC:CreateToggle({ Name = "C Toggle", Flag = "s5c_c", CurrentValue = false })
check("re-create after Destroy() works", waitReady(wC) and wC.Destroyed == false and lib.Destroyed == false, wC._sequence)
check("theme override survives re-create", lib._themeOverrides.Radius == 12 and math.abs(lib._theme.Radius - 12) < 0.01, lib._theme.Radius)

lib:Reset()
check("Reset() clears theme overrides", next(lib._themeOverrides) == nil and lib._baseThemeName == "Default")
check("Reset() restores default theme accent", math.abs(lib._theme.Radius - 8) < 0.01 and lib._theme.Accent == lib.Themes.Default.Accent)
check("Reset() clears presets and profiles", next(lib._themePresets) == nil and next(lib._profiles) == nil and lib._profileActive == nil and lib._profileAutoload == nil)
check("Reset() resets config to defaults", lib._config.Enabled == false and lib._config.FolderName == "RayfieldConfigs" and lib._config.FileName == "Config.json")
check("Reset() re-arms library", lib.Destroyed == false and lib._destroyed == false and lib._storeLoaded == false)
local wD = lib:CreateWindow({ Name = "Mittens 5C D", Icon = "zap", KeySystem = false, SettingsTab = false, ConfigurationSaving = configOpts })
local tabD = wD:CreateTab("Main", "home")
local cardD = tabD:CreateCard("Delta", { Description = "fourth card" })
local elD = cardD:CreateToggle({ Name = "D Toggle", Flag = "s5c_d", CurrentValue = false })
check("CreateWindow after Reset works", waitReady(wD) and wD.Destroyed == false and elD ~= nil, wD._sequence)

--==========================================================================
-- 5. Config import validation + sanitization
--==========================================================================
local okBad1, msgBad1 = lib:ImportProfile("t5c_bad", "{not json")
check("ImportProfile rejects malformed JSON", okBad1 == false, msgBad1)
local okBad2, msgBad2 = lib:ImportProfile("t5c_bad", "\"just a string\"")
check("ImportProfile rejects non-object JSON", okBad2 == false, msgBad2)
local okBad3, msgBad3 = lib:ImportProfile("t5c_bad", "{\"junk\":123}")
check("ImportProfile rejects unrelated JSON", okBad3 == false, msgBad3)
local okBad4, msgBad4 = lib:ImportProfile("t5c_bad", "{}")
check("ImportProfile rejects empty object", okBad4 == false, msgBad4)
local okBad5, msgBad5 = lib:ImportProfile("t5c_bad", "   ")
check("ImportProfile rejects blank input", okBad5 == false, msgBad5)
check("rejected imports not stored", lib._profiles["t5c_bad"] == nil)

local longKey = string.rep("K", 40)
local dirty = {
    JunkTop = { 1, 2, 3 },
    Flags = {
        s5c_clean = true,
        s5c_nested = { a = 1, b = { c = "x" } },
    },
    Theme = {
        Base = "Slate",
        Overrides = {
            Accent = { __type = "Color3", R = 2, G = -1, B = 0.5 },
            Radius = 999,
            WindowTransparency = -5,
            BogusColor = { __type = "Color3", R = 1, G = 1, B = 1 },
        },
    },
    Layout = { s5c_tab = { { "card1", "card2" }, "not-a-column", { "card3" }, { "card4" }, { "card5" } } },
    Favorites = { "card1", 7, "card2", true },
    Floating = { cardA = { X = 1e9, Y = "abc", W = 9999 }, bad = "nope" },
    Collapsed = { card1 = true, card2 = "yes" },
    Subtabs = { tab1 = "sub1", tab2 = 5 },
    ActiveTab = "tab1",
    ToggleKeybind = longKey,
}
local okImport, msgImport = lib:ImportProfile("t5c_valid", game:GetService("HttpService"):JSONEncode(dirty))
check("ImportProfile accepts valid dirty profile", okImport == true, msgImport)
local stored = lib._profiles["t5c_valid"]
check("imported profile exists", stored ~= nil)
if stored then
    local flagDump = {}
    for k, v in pairs(stored.Flags) do
        flagDump[#flagDump + 1] = tostring(k) .. "=" .. typeof(v)
    end
    print("INFO stored flag keys", table.concat(flagDump, ","), "nested:", tostring(stored.Flags.s5c_nested and stored.Flags.s5c_nested.b and stored.Flags.s5c_nested.b.c))
    check("unknown top-level key dropped", stored.JunkTop == nil)
    check("valid flags kept", stored.Flags.s5c_clean == true and stored.Flags.s5c_nested ~= nil and stored.Flags.s5c_nested.b ~= nil and stored.Flags.s5c_nested.b.c == "x")
    local okNumeric = lib:_applySnapshot(wD, { Flags = { [1] = "non-string dropped", s5c_num_safe = true } })
    check("numeric flag key dropped by sanitizer", okNumeric == true and wD._flags[1] == nil and wD:GetFlag("s5c_num_safe") == true)
    check("theme base kept from allowlist", stored.Theme.Base == "Slate")
    check("theme accent clamped 0..1", stored.Theme.Overrides.Accent.R == 1 and stored.Theme.Overrides.Accent.G == 0 and stored.Theme.Overrides.Accent.B == 0.5)
    check("theme radius clamped to 18", stored.Theme.Overrides.Radius == 18, stored.Theme.Overrides.Radius)
    check("theme transparency clamped to 0", stored.Theme.Overrides.WindowTransparency == 0, stored.Theme.Overrides.WindowTransparency)
    check("unknown theme override dropped", stored.Theme.Overrides.BogusColor == nil)
    local cols = stored.Layout.s5c_tab
    check("layout keeps valid columns compactly", cols ~= nil and cols[1][1] == "card1" and cols[1][2] == "card2" and cols[2] ~= nil and cols[2][1] == "card3", cols and (tostring(#cols) .. " cols"))
    check("layout bad and overflow columns dropped", cols ~= nil and #cols == 2)
    check("favorites keep strings only", #stored.Favorites == 2 and stored.Favorites[1] == "card1" and stored.Favorites[2] == "card2")
    check("floating X clamped 20000", stored.Floating.cardA.X == 20000, stored.Floating.cardA.X)
    check("floating Y bad -> 0", stored.Floating.cardA.Y == 0, stored.Floating.cardA.Y)
    check("floating W clamped 560", stored.Floating.cardA.W == 560, stored.Floating.cardA.W)
    check("floating bad entry dropped", stored.Floating.bad == nil)
    check("collapsed keeps booleans only", stored.Collapsed.card1 == true and stored.Collapsed.card2 == nil)
    check("subtabs keep string pairs", stored.Subtabs.tab1 == "sub1" and stored.Subtabs.tab2 == nil)
    check("toggle keybind over 32 dropped", stored.ToggleKeybind == nil)
end

-- Load the sanitized profile: clamped theme reaches the live theme engine.
local okLoad, msgLoad = lib:LoadProfile("t5c_valid", wD)
check("LoadProfile succeeds", okLoad == true, msgLoad)
check("clamped theme applied live", lib._baseThemeName == "Slate" and math.abs(lib._theme.Radius - 18) < 0.01, lib._theme.Radius)
check("live accent is clamped red", math.abs(lib._theme.Accent.R - 1) < 0.01 and math.abs(lib._theme.Accent.G) < 0.01 and math.abs(lib._theme.Accent.B - 0.5) < 0.01)

-- Export/import round-trip preserves the window's own flags.
local exported = lib:ExportProfile("t5c_valid")
check("ExportProfile returns JSON", type(exported) == "string" and #exported > 10)
local okRe, msgRe = lib:ImportProfile("t5c_roundtrip", exported or "")
check("round-trip import succeeds", okRe == true, msgRe)
check("round-trip profile stored", lib._profiles["t5c_roundtrip"] ~= nil)

-- Config store sanitization: garbage profiles / presets in the file are dropped.
if type(writefile) == "function" then
    local store = {
        SchemaVersion = 3,
        Profiles = {
            good = { Flags = { a = 1 }, Floating = { c = { X = 1e9, Y = 5, W = 10 } } },
            junk = { Nope = true },
            badshape = "not a table",
        },
        Presets = {
            okPreset = { Base = "Slate", Overrides = { Radius = 999 } },
            badPreset = { Base = "Slate", Overrides = "nope" },
        },
    }
    local wrote = pcall(writefile, LOAD_PATH, game:GetService("HttpService"):JSONEncode(store))
    if wrote then
        lib._config.FolderName = "RayfieldConfigs"
        lib._config.FileName = LOAD_FILE
        lib:_loadConfigStore(true)
        check("store loaded", lib._profiles.good ~= nil)
        check("store drops junk profile", lib._profiles.junk == nil and lib._profiles.badshape == nil)
        check("store sanitizes good profile", lib._profiles.good and lib._profiles.good.Flags.a == 1 and lib._profiles.good.Floating.c.X == 20000 and lib._profiles.good.Floating.c.W == 220)
        check("store sanitizes presets", lib._themePresets.okPreset ~= nil and lib._themePresets.okPreset.Overrides.Radius == 18 and lib._themePresets.badPreset == nil)
    else
        print("INFO could not write store test file; skipping store checks")
    end
end

--==========================================================================
-- 6. R7: tracked tween manager cancels per target+channel
--==========================================================================
local frame = Instance.new("Frame")
frame.Parent = wD._root
local info = TweenInfo.new(1.5, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
lib:_tween(frame, "pos", info, { Position = UDim2.fromOffset(100, 0) })
local firstTw = lib._tweens[frame] and lib._tweens[frame].pos
check("_tween registers tween by target+channel", firstTw ~= nil and firstTw.PlaybackState == Enum.PlaybackState.Playing or firstTw ~= nil, firstTw and tostring(firstTw.PlaybackState))
lib:_tween(frame, "pos", info, { Position = UDim2.fromOffset(200, 0) })
local secondTw = lib._tweens[frame] and lib._tweens[frame].pos
check("_tween replaces channel bucket", secondTw ~= nil and secondTw ~= firstTw)
check("previous tween cancelled", firstTw ~= nil and firstTw.PlaybackState == Enum.PlaybackState.Cancelled, firstTw and tostring(firstTw.PlaybackState))
lib:_tween(frame, "size", info, { Size = UDim2.fromOffset(50, 50) })
local bucket = lib._tweens[frame]
check("separate channels coexist", bucket ~= nil and bucket.pos ~= nil and bucket.size ~= nil)
lib:_cancelTween(frame, "pos")
check("_cancelTween clears one channel", lib._tweens[frame] ~= nil and lib._tweens[frame].pos == nil and lib._tweens[frame].size ~= nil)
lib:_cancelTween(frame)
check("_cancelTween all clears bucket", lib._tweens[frame] == nil)
frame:Destroy()
check("_tween on destroyed target returns nil", lib:_tween(frame, "x", info, { Position = UDim2.fromOffset(1, 1) }) == nil)

-- Sweep cancels tweens under a window root.
local f2 = Instance.new("Frame")
f2.Parent = wD._root
lib:_tween(f2, "pos", info, { Position = UDim2.fromOffset(10, 10) })
local tw2 = lib._tweens[f2] and lib._tweens[f2].pos
lib:_sweepTweens(wD._root)
check("_sweepTweens cancels window tweens", tw2 ~= nil and tw2.PlaybackState == Enum.PlaybackState.Cancelled and lib._tweens[f2] == nil)

-- Rapid toggle paints do not grow the window maid.
local be = cardD:CreateCheckbox({ Name = "Check", Flag = "s5c_check", CurrentValue = false })
local seg = cardD:CreateSegmented({ Name = "Seg", Options = { "One", "Two", "Three" }, CurrentValue = "One" })
local rng = cardD:CreateRangeSlider({ Name = "Range", Min = 0, Max = 100, CurrentValue = 10, CurrentValue2 = 90 })
task.wait(0.1)
local tasksBefore = #wD._maid._tasks
for i = 1, 25 do
    be:Set(i % 2 == 0)
    seg:Set(i % 2 == 0 and "Two" or "Three")
    rng:Set(i, 100 - i)
end
check("repeated element paints do not grow window maid", #wD._maid._tasks == tasksBefore, #wD._maid._tasks .. " vs " .. tasksBefore)
local rngFinal = rng:Get()
check("checkbox/segmented/range still settle to final state", be:Get() == false and seg:Get() == "Three" and rngFinal[1] == 25 and rngFinal[2] == 75, tostring(be:Get()) .. "/" .. tostring(seg:Get()) .. "/" .. tostring(rngFinal[1]) .. "/" .. tostring(rngFinal[2]))

--==========================================================================
-- 7. R13: _fitToViewport clamps open floating panels
--==========================================================================
cardD:PopOut()
task.wait(0.15)
local panel = cardD._panel
check("floating panel opened", panel ~= nil and not panel._destroyed)
if panel then
    local liveVP = (type(wD._viewportSize) == "function" and wD:_viewportSize()) or (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
    panel:SetPosition(liveVP.X - 100, liveVP.Y - 60, false)
    local beforeX = panel:GetPosition().X
    wD:_fitToViewport(false)
    local after = panel:GetPosition()
    -- A sub-panel-wide viewport clamps the panel to origin instead of negative.
    local maxPanelX = math.max(0, liveVP.X - panel:GetWidth())
    local maxPanelY = math.max(0, liveVP.Y - 40)
    check("_fitToViewport clamped panel inside live viewport", after.X <= maxPanelX + 0.5 and after.Y <= maxPanelY + 0.5, "beforeX=" .. beforeX .. " after=" .. after.X .. "," .. after.Y)
end

--==========================================================================
-- 8. Cleanup
--==========================================================================
lib:Destroy(true)
if type(delfile) == "function" then
    pcall(delfile, TEST_PATH)
    pcall(delfile, LOAD_PATH)
end
print("STAGE5C RESULT pass=" .. Results.pass .. " fail=" .. Results.fail)
