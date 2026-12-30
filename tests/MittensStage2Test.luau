--!nonstrict
-- Stage 2 live test: tokens, palette, auto-contrast, validation, theme editor.
local Results = { pass = 0, fail = 0 }
local function check(name: string, cond: boolean, detail: any?)
    if cond then
        Results.pass += 1
        print("PASS", name, detail ~= nil and tostring(detail) or "")
    else
        Results.fail += 1
        print("FAIL", name, detail ~= nil and tostring(detail) or "")
    end
end

local function lin(v: number): number
    return if v <= 0.04045 then v / 12.92 else ((v + 0.055) / 1.055) ^ 2.4
end
local function lum(c: Color3): number
    return 0.2126 * lin(c.R) + 0.7152 * lin(c.G) + 0.0722 * lin(c.B)
end
local function contrast(a: Color3, b: Color3): number
    local la, lb = lum(a), lum(b)
    local hi, lo = math.max(la, lb), math.min(la, lb)
    return (hi + 0.05) / (lo + 0.05)
end
local function near(a: Color3, b: Color3): boolean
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

-- Tokens exposed
local T = lib.Tokens
check("tokens table", type(T) == "table" and type(T.Opacity) == "table" and type(T.Metrics) == "table")
check("tokens values", T.Metrics.Row == 44 and T.Metrics.Button == 34 and T.Opacity.Disabled == 0.45)
check("tokens motion/radius", T.Motion.SubTab == 0.18 and T.Radius.Card == 8 and #T.Space == 5)
check("theme key lists", type(lib.ThemeColorKeys) == "table" and #lib.ThemeColorKeys == 17 and lib.ThemeNumberKeys.Radius ~= nil)

-- Default palette / auto contrast
local th = lib._theme
check("sapphire has status colours", typeof(th.Success) == "Color3" and typeof(th.Warning) == "Color3")
-- Oasis parity: Sapphire accent keeps white ink (contrast ~3.5, W3C large-text AA).
check("default OnAccent white ink", near(th.OnAccent, Color3.fromRGB(255, 255, 255)), th.OnAccent)
check("default OnAccent contrast >= 3.0", contrast(th.OnAccent, th.Accent) >= 3.0, contrast(th.OnAccent, th.Accent))

-- Palettes
lib:ChangeTheme("Light")
th = lib._theme
check("light OnAccent white", near(th.OnAccent, Color3.fromRGB(255, 255, 255)))
check("light Success contrast", contrast(th.Success, th.Elevated) >= 4.5, contrast(th.Success, th.Elevated))
check("light Warning contrast", contrast(th.Warning, th.Elevated) >= 4.5, contrast(th.Warning, th.Elevated))
check("light SubText contrast", contrast(th.SubText, th.Surface) >= 4.5, contrast(th.SubText, th.Surface))
lib:ChangeTheme("Slate")
th = lib._theme
check("slate OnAccent dark", near(th.OnAccent, Color3.fromRGB(12, 12, 14)))
check("slate Success contrast", contrast(th.Success, th.Elevated) >= 4.5, contrast(th.Success, th.Elevated))
lib:ChangeTheme("Default")

-- Custom accent auto-contrast
check("bright accent override applied", lib:SetThemeOverrides({ Accent = Color3.fromRGB(255, 224, 96) }))
th = lib._theme
check("bright accent -> dark ink", near(th.OnAccent, Color3.fromRGB(12, 12, 14)))
check("bright accent contrast >= 4.5", contrast(th.OnAccent, th.Accent) >= 4.5, contrast(th.OnAccent, th.Accent))
check("bright accent derives AccentAlt", th.AccentAlt ~= th.Accent)
check("deep accent override", lib:SetThemeOverrides({ Accent = Color3.fromRGB(20, 40, 120) }))
th = lib._theme
check("deep accent -> white ink", near(th.OnAccent, Color3.fromRGB(255, 255, 255)))
check("deep accent contrast >= 4.5", contrast(th.OnAccent, th.Accent) >= 4.5, contrast(th.OnAccent, th.Accent))

-- Validation
check("unknown key rejected", lib:SetThemeOverrides({ NotAKey = 1 }) == false)
check("wrong type rejected", lib:SetThemeOverrides({ Accent = "red" }) == false)
check("bad number rejected", lib:SetThemeOverrides({ Radius = "big" }) == false)
check("nil rejected", lib:SetThemeOverrides(nil) == false)
check("radius clamped high", lib:SetThemeOverrides({ Radius = 99 }) == true and lib._theme.Radius == 18, lib._theme.Radius)
check("radius clamped low", lib:SetThemeOverrides({ Radius = -5 }) == true and lib._theme.Radius == 2, lib._theme.Radius)
check("radius rounds", lib:SetThemeOverrides({ Radius = 9.6 }) and lib._theme.Radius == 10, lib._theme.Radius)
check("transparency clamped", lib:SetThemeOverrides({ WindowTransparency = 5 }) and lib._theme.WindowTransparency == 0.6, lib._theme.WindowTransparency)
check("stroke transparency clamped", lib:SetThemeOverrides({ StrokeTransparency = -2 }) and lib._theme.StrokeTransparency == 0, lib._theme.StrokeTransparency)

-- Surface family derivation + SubText contrast guard
lib:ResetTheme()
check("surface override", lib:SetThemeOverrides({ Surface = Color3.fromRGB(240, 241, 245) }))
th = lib._theme
check("light surface steps darker", lum(th.Elevated) < lum(th.Surface) and lum(th.Interactive) < lum(th.Elevated) and lum(th.Input) < lum(th.Surface))
check("light surface SubText clamped >= 4.5", contrast(th.SubText, th.Surface) >= 4.5, contrast(th.SubText, th.Surface))
check("surface override keeps OnAccent safe", contrast(th.OnAccent, th.Accent) >= 3.0)
lib:ResetTheme()
check("dark surface override", lib:SetThemeOverrides({ Surface = Color3.fromRGB(26, 30, 44) }))
th = lib._theme
check("dark surface steps lighter", lum(th.Elevated) > lum(th.Surface) and lum(th.Interactive) > lum(th.Elevated))
check("dark surface SubText ok", contrast(th.SubText, th.Surface) >= 4.5, contrast(th.SubText, th.Surface))
check("background override derives wash", lib:SetThemeOverrides({ Background = Color3.fromRGB(30, 20, 40) }) and th ~= nil and lib._theme.BackgroundAlt ~= Color3.fromRGB(30, 20, 40))

-- Custom theme table validation
lib:ChangeTheme("Default")
local okTheme = lib:ChangeTheme({
    Base = "Default",
    Accent = Color3.fromRGB(255, 210, 80),
    Stroke = "not-a-color",
    Radius = 12,
    UnknownField = 42,
})
th = lib._theme
check("custom table accepted", okTheme == true)
check("custom table fills status colours", typeof(th.Success) == "Color3" and typeof(th.Warning) == "Color3")
check("custom table accent contrast", contrast(th.OnAccent, th.Accent) >= 4.5, contrast(th.OnAccent, th.Accent))
check("custom table drops bad stroke", typeof(th.Stroke) == "Color3" and th.Stroke ~= "not-a-color")
check("custom table radius", th.Radius == 12)

-- ApplyThemeState with hostile data
lib:ChangeTheme("Default")
local applied = lib:ApplyThemeState({
    Base = "Default",
    Overrides = {
        Radius = 999,
        Accent = { __type = "Color3", R = 4, G = 4, B = 4 },
        Stroke = "bad",
        Success = { __type = "Color3", R = -1, G = 2, B = 0.5 },
    },
})
th = lib._theme
check("theme state accepted", applied == true)
check("theme state radius clamped", th.Radius == 18, th.Radius)
check("theme state channels clamped", th.Accent.R >= 0 and th.Accent.R <= 1 and th.Success.G <= 1 and th.Success.R == 0)
check("theme state OnAccent safe", contrast(th.OnAccent, th.Accent) >= 4.5, contrast(th.OnAccent, th.Accent))
check("bad theme state rejected", lib:ApplyThemeState("nope") == false)

-- Window + theme editor sync + config round trip
lib:ChangeTheme("Default")
local win = lib:CreateWindow({
    Name = "Mittens Stage 2",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = true,
    ConfigurationSaving = {
        Enabled = true,
        FolderName = "MittensStage2",
        FileName = "Config.json",
    },
})
local tab = win:CreateTab("Overview", "layers")
local card = tab:CreateCard("Palette Preview")
card:CreateButton({ Name = "Primary Action", Style = "Primary", Callback = function() end })
card:CreateButton({ Name = "Danger Action", Style = "Danger", Callback = function() end })
card:CreateToggle({ Name = "Enabled", CurrentValue = true })
card:CreateSlider({ Name = "Intensity", Range = { 0, 100 }, CurrentValue = 64 })
card:CreateProgressBar({ Name = "Progress", CurrentValue = 72, MaxValue = 100 })
card:CreateInput({ Name = "Label", PlaceholderText = "Type here" })
card:CreateDropdown({ Name = "Mode", Options = { "Balanced", "Turbo" }, CurrentOption = "Balanced" })

task.wait(2.2)
win:SelectSettings()
task.wait(0.2)

-- Drive editor through the public ThemeEditor surface
win.ThemeEditor:SetColor("Accent", Color3.fromRGB(255, 210, 80))
th = lib._theme
local ui = win._themeUI
check("editor accent applied", near(th.Accent, Color3.fromRGB(255, 210, 80)))
check("editor accent OnAccent dark", near(th.OnAccent, Color3.fromRGB(12, 12, 14)))
check("editor state custom", lib._themeIsCustom == true and win._themeSelected == "Custom", win._themeSelected)
check("editor picker synced", ui and ui.accent and not ui.accent._destroyed and near(ui.accent.Get(ui.accent), Color3.fromRGB(255, 210, 80)))
win.ThemeEditor:SetColor("Surface", Color3.fromRGB(240, 241, 245))
th = lib._theme
check("editor light surface SubText safe", contrast(th.SubText, th.Surface) >= 4.5, contrast(th.SubText, th.Surface))
check("editor surface picker synced", ui and ui.surface and near(ui.surface.Get(ui.surface), Color3.fromRGB(240, 241, 245)))

-- Save profile stores the custom theme, reload restores safe derived tokens
local config = win.Config
local savedName = "stage2_live"
check("config save", config:Save(savedName) == true)
lib:ChangeTheme("Slate")
task.wait(0.1)
check("config load", config:Load(savedName) == true)
th = lib._theme
task.wait(0.1)
check("config theme restored", near(th.Accent, Color3.fromRGB(255, 210, 80)) and near(th.Surface, Color3.fromRGB(240, 241, 245)))
check("config theme contrast safe", contrast(th.OnAccent, th.Accent) >= 4.5 and contrast(th.SubText, th.Surface) >= 4.5)
check("config theme picker re-synced", ui and ui.accent and near(ui.accent.Get(ui.accent), Color3.fromRGB(255, 210, 80)))

-- Reset returns to stock palette
win.ThemeEditor:Reset()
th = lib._theme
check("reset restores default", lib._themeName == "Default" and near(th.Background, Color3.fromRGB(6, 6, 9)))
check("reset OnAccent derived", contrast(th.OnAccent, th.Accent) >= 3.0)
check("reset picker synced", ui and ui.accent and near(ui.accent.Get(ui.accent), th.Accent))

print("STAGE2_RESULT", "pass=" .. Results.pass, "fail=" .. Results.fail)
getgenv().Stage2Results = Results
