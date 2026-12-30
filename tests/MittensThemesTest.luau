--!nonstrict
-- Focused live harness: built-in theme preset registry, per-palette contrast,
-- live switching, and Settings dropdown wiring.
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

local builtins = {
    "Default", "Slate", "Light", "Amethyst", "Ember",
    "Emerald", "Crimson", "Nord", "Mocha", "Sunset", "Cream",
}
local listed = lib:ListThemePresets()
for _, name in ipairs(builtins) do
    check("built-in " .. name .. " registered", lib.Themes[name] ~= nil and table.find(listed, name) ~= nil)
end
check("at least 11 built-in presets", #builtins >= 11, #builtins)

local seenAccents: { [string]: boolean } = {}
for _, name in ipairs(builtins) do
    local ok = lib:ChangeTheme(name)
    local th = lib._theme
    check(name .. " switches", ok == true and lib:GetTheme() == name and lib._themeIsCustom == false, lib:GetTheme())
    check(name .. " full semantic set", typeof(th.Background) == "Color3" and typeof(th.AccentAlt) == "Color3" and typeof(th.Knob) == "Color3" and th.Name == name)
    check(name .. " Text/Surface contrast >= 7", contrast(th.Text, th.Surface) >= 7.0, string.format("%.2f", contrast(th.Text, th.Surface)))
    check(name .. " SubText/Surface contrast >= 4.5", contrast(th.SubText, th.Surface) >= 4.5, string.format("%.2f", contrast(th.SubText, th.Surface)))
    check(name .. " OnAccent/Accent contrast >= 3", contrast(th.OnAccent, th.Accent) >= 3.0, string.format("%.2f", contrast(th.OnAccent, th.Accent)))
    check(name .. " Accent/Elevated contrast >= 3", contrast(th.Accent, th.Elevated) >= 3.0, string.format("%.2f", contrast(th.Accent, th.Elevated)))
    check(name .. " status colours on Elevated >= 4.5", contrast(th.Success, th.Elevated) >= 4.5 and contrast(th.Warning, th.Elevated) >= 4.5 and contrast(th.Danger, th.Elevated) >= 4.5,
        string.format("%.2f/%.2f/%.2f", contrast(th.Success, th.Elevated), contrast(th.Warning, th.Elevated), contrast(th.Danger, th.Elevated)))
    local key = string.format("%.3f,%.3f,%.3f", th.Accent.R, th.Accent.G, th.Accent.B)
    check(name .. " accent unique", seenAccents[key] == nil, key)
    seenAccents[key] = true
end

check("unknown theme rejected", lib:ChangeTheme("NoSuchTheme") == false)
lib:ChangeTheme("Default")

-- Settings dropdown should expose every built-in preset and apply live.
local win = lib:CreateWindow({
    Name = "Mittens Themes",
    Icon = "palette",
    KeySystem = false,
    SettingsTab = true,
    ConfigurationSaving = { Enabled = false },
})
local waitReady = 0
while win._sequence ~= "ready" and waitReady < 4 do
    task.wait(0.1)
    waitReady += 0.1
end
win:SelectSettings()
task.wait(0.15)
local ui = win._themeUI
check("theme preset dropdown exists", ui ~= nil and ui.dropdown ~= nil and not ui.dropdown._destroyed)
local allListed = true
for _, name in ipairs(builtins) do
    ui.dropdown:Set(name)
    task.wait(0.03)
    if ui.dropdown:Get() ~= name or lib:GetTheme() ~= name then
        allListed = false
        check("dropdown could not apply " .. name, false, tostring(lib:GetTheme()))
    end
end
check("dropdown lists and applies every built-in", allListed)
lib:ChangeTheme("Default")
task.wait(0.05)
check("restore Default", lib:GetTheme() == "Default" and lib._baseThemeName == "Default")

lib:Destroy()
print("THEMES_RESULT", "pass=" .. Results.pass, "fail=" .. Results.fail)
getgenv().ThemeResults = Results
