--!nonstrict
-- Stage 4D live test: Theme Editor v2 channel reset + JSON export/import,
-- Config JSON export/import via ConfigManager and Settings UI wiring.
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
    return math.abs(a.R - b.R) < 0.01 and math.abs(a.G - b.G) < 0.01 and math.abs(a.B - b.B) < 0.01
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
    Name = "Mittens Stage 4D",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = true,
    ConfigurationSaving = { Enabled = false },
})
local tab = win:CreateTab("Main", "home")
local card = tab:CreateCard("Flag Card")
card:CreateToggle({ Name = "Alpha Flag", Flag = "s4d_alpha", CurrentValue = false })
win:SelectSettings()
task.wait(0.15)

--==========================================================================
-- 1. ThemeEditor API surface
--==========================================================================
local te = win.ThemeEditor
check("ThemeEditor exposed", type(te) == "table")
check("ThemeEditor.ResetChannel exposed", type(te.ResetChannel) == "function")
check("ThemeEditor.Export exposed", type(te.Export) == "function")
check("ThemeEditor.Import exposed", type(te.Import) == "function")
check("Library.ResetThemeChannel exposed", type(lib.ResetThemeChannel) == "function")
check("Library.ExportTheme exposed", type(lib.ExportTheme) == "function")
check("Library.ImportTheme exposed", type(lib.ImportTheme) == "function")

local defaultAccent = lib.Themes.Default.Accent
local defaultSurface = lib.Themes.Default.Surface

--==========================================================================
-- 2. Channel reset
--==========================================================================
local newAccent = Color3.fromRGB(255, 90, 120)
te:SetColor("Accent", newAccent)
check("SetColor applies accent override", closeColor(lib._theme.Accent, newAccent) and lib._themeIsCustom == true)
check("reset unknown channel returns false", lib:ResetThemeChannel("Nope") == false)
check("reset Accent returns true", te:ResetChannel("Accent") == true)
check("Accent back to base default", closeColor(lib._theme.Accent, defaultAccent))
check("Accent override key removed", lib._themeOverrides.Accent == nil)
check("reset again without override returns false", lib:ResetThemeChannel("Accent") == false)

te:SetColor("Surface", Color3.fromRGB(30, 40, 55))
te:SetColor("Border", Color3.fromRGB(90, 100, 120))
te:SetRadius(14)
check("multiple channel overrides stored", lib._themeOverrides.Surface ~= nil and lib._themeOverrides.Stroke ~= nil and lib._themeOverrides.Radius == 14)
check("reset Surface", lib:ResetThemeChannel("Surface") == true)
check("Surface restored, siblings kept", closeColor(lib._theme.Surface, defaultSurface) and lib._themeOverrides.Surface == nil and lib._themeOverrides.Elevated == nil and lib._themeOverrides.Stroke ~= nil and lib._themeOverrides.Radius == 14)
check("reset Radius via alias returns true", te:ResetChannel("Radius") == true and lib._theme.Radius == 8, tostring(lib._theme.Radius))
check("reset alias Stroke clears Border", te:ResetChannel("Stroke") == true and lib._themeOverrides.Stroke == nil)
check("all overrides cleared -> not custom", lib._themeIsCustom == false and next(lib._themeOverrides) == nil)

--==========================================================================
-- 3. Theme JSON export / import
--==========================================================================
te:SetColor("Accent", newAccent)
te:SetRadius(12)
te:SetTransparency(0.25)
local exported = te:Export()
check("Export returns JSON string", type(exported) == "string" and #exported > 20)
check("Export contains Base + Overrides", exported:find("Overrides", 1, true) ~= nil and exported:find("Base", 1, true) ~= nil)
local okBad, msgBad = te:Import("{not json")
check("Import rejects malformed JSON", okBad == false and type(msgBad) == "string" and msgBad ~= "")
local okEmpty, msgEmpty = te:Import("")
check("Import rejects empty input", okEmpty == false and msgEmpty ~= "")
local okShape, _ = te:Import('{"hello":"world"}')
check("Import rejects JSON without Base/Overrides", okShape == false)

te:Reset()
check("Reset cleared custom state", closeColor(lib._theme.Accent, defaultAccent) and lib._theme.Radius == 8, tostring(lib._theme.Radius))
local okImport, msgImport = te:Import(exported)
check("Import restores exported theme", okImport == true and closeColor(lib._theme.Accent, newAccent), msgImport)
check("Import restores radius and transparency", lib._theme.Radius == 12 and math.abs(lib._theme.WindowTransparency - 0.25) < 0.001)

local slateJson = '{"Base":"Slate","Overrides":{}}'
local okSlate, _ = lib:ImportTheme(slateJson)
check("ImportTheme applies base palette", okSlate == true and lib._baseThemeName == "Slate" and lib._themeIsCustom == false)
check("Export after Slate base reports Slate", lib:ExportTheme():find('"Base":"Slate"', 1, true) ~= nil)
lib:ApplyThemeState({ Base = "Default", Overrides = {} })
task.wait(0.05)
check("theme reset to Default for UI checks", lib._baseThemeName == "Default" and closeColor(lib._theme.Accent, defaultAccent))

--==========================================================================
-- 4. Settings UI wiring
--==========================================================================
local ui = win._themeUI
check("reset channel dropdown created", ui.resetChannel ~= nil and not ui.resetChannel._destroyed)
check("theme JSON input created", ui.themeExportInput ~= nil and not ui.themeExportInput._destroyed)
check("config JSON input created", win._configExportEl ~= nil and not win._configExportEl._destroyed)

-- Selecting a dropdown option records the channel the reset button will use.
ui.resetChannel:Set("Border")
task.wait(0.05)
check("dropdown Set updates reset channel field", win._themeResetChannel == "Border", win._themeResetChannel)
te:SetColor("Border", Color3.fromRGB(120, 130, 150))
check("reset on selected channel clears override", lib:ResetThemeChannel(win._themeResetChannel) == true and lib._themeOverrides.Stroke == nil)

--==========================================================================
-- 5. Config export / import through ConfigManager
--==========================================================================
lib.Flags.s4d_alpha = true
local saveOk, saveMsg = win.Config:Save("s4d_source")
check("Save named config", saveOk == true, saveMsg)
task.wait(0.05)
local cfgJson = win.Config:Export("s4d_source")
check("Export config returns JSON", type(cfgJson) == "string" and #cfgJson > 40)
local delOk = win.Config:Delete("s4d_source")
check("Delete source config", delOk == true)
task.wait(0.05)
local impOk, impMsg = win.Config:Import("s4d_copy", cfgJson)
check("Import config under new name", impOk == true, impMsg)
task.wait(0.05)
local profiles = lib:ListProfiles()
local hasCopy = table.find(profiles, "s4d_copy") ~= nil
local hasSource = table.find(profiles, "s4d_source") ~= nil
check("Imported profile listed, deleted source gone", hasCopy and not hasSource, table.concat(profiles, ","))

lib.Flags.s4d_alpha = false
task.wait(0.05)
local loadOk = win.Config:Load("s4d_copy")
task.wait(0.1)
check("Loading imported profile restores flag", loadOk == true and lib.Flags.s4d_alpha == true, tostring(lib.Flags.s4d_alpha))

local okBadCfg, msgBadCfg = win.Config:Import("broken_cfg", "{nope")
check("Import config rejects bad JSON", okBadCfg == false and msgBadCfg ~= "")

--==========================================================================
-- 6. Destroy cleanup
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

print(string.format("STAGE4D RESULT pass=%d fail=%d", Results.pass, Results.fail))
