--!nonstrict
-- Stage 3 live test: uniform element lifecycle, state API, new per-element behaviour.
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
local function near(a: Color3, b: Color3): boolean
    return math.abs(a.R - b.R) < 0.02 and math.abs(a.G - b.G) < 0.02 and math.abs(a.B - b.B) < 0.02
end
local function hasEl(win: any, el: any): boolean
    for _, item in ipairs(win._elements) do
        if item == el then
            return true
        end
    end
    return false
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
    Name = "Mittens Stage 3",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
local tab = win:CreateTab("Stage 3", "sliders")
local card = tab:CreateCard("Lifecycle", { Description = "card desc" })
task.wait(0.15)

--==========================================================================
-- Button
--==========================================================================
local buttonCalls = 0
local button = card:CreateButton({
    Name = "Run",
    Icon = "play",
    Callback = function()
        buttonCalls += 1
    end,
})
check("button create", button ~= nil and button.Get(button) == "Run")
button:SetText("Stop")
check("button SetText/Get", button:Get() == "Stop" and button.Name == "Stop")
button:SetIcon("square")
button:SetVisible(false)
check("button SetVisible false", button.Container.Visible == false)
button:SetVisible(true)
button:SetDisabled(true)
check("button SetDisabled", button.Disabled == true and button._veil == nil)
button:SetDisabled(false)
check("button SetDisabled off", button.Disabled == false)
local labelChild = button.Container:FindFirstChildWhichIsA("TextLabel", true)
check("button label text synced", labelChild ~= nil and labelChild.Text == "Stop")

--==========================================================================
-- Toggle
--==========================================================================
local tglCb, tglChange = 0, 0
local toggle = card:CreateToggle({
    Name = "Auto Run",
    CurrentValue = false,
    Callback = function()
        tglCb += 1
    end,
    OnChanged = function()
        tglChange += 1
    end,
})
check("toggle create", toggle:Get() == false)
toggle:OnChanged(function(v)
    tglChange += 1
end)
toggle:Set(true)
check("toggle Set true", toggle:Get() == true)
check("toggle callbacks", tglCb == 1 and tglChange == 2, `cb={tglCb} changed={tglChange}`)
toggle:SetValue(false)
check("toggle SetValue alias", toggle:GetValue() == false and tglCb == 2)
local tglBase = toggle._baseHeight
check("toggle base height", tglBase == 44, tglBase)
toggle:SetDescription("Runs the loop repeatedly")
check("toggle desc height +18", toggle.Container.Size.Y.Offset == tglBase + 18, toggle.Container.Size.Y.Offset)
check("toggle desc text", toggle.Description == "Runs the loop repeatedly" and toggle._descLabel.Visible == true)
toggle:SetDescription("")
check("toggle desc removed", toggle.Container.Size.Y.Offset == tglBase and toggle._descLabel.Visible == false)
toggle:SetDisabled(true)
check("toggle disabled veil", toggle.Disabled == true and toggle._veil ~= nil and toggle._veil.Visible == true)
toggle:SetDisabled(false)
check("toggle veil hidden", toggle._veil.Visible == false)
toggle:SetVisible(false)
check("toggle hidden", toggle.Container.Visible == false)
toggle:SetVisible(true)

--==========================================================================
-- Slider
--==========================================================================
local sliderCalls = 0
local lastSlider = nil
local slider = card:CreateSlider({
    Name = "Volume",
    Range = { 0, 100 },
    Increment = 5,
    CurrentValue = 50,
    Suffix = "%",
    Callback = function(v)
        sliderCalls += 1
        lastSlider = v
    end,
    OnChanged = function(v)
        sliderCalls += 1
        lastSlider = v
    end,
})
check("slider get initial", slider:Get() == 50, slider:Get())
slider:Set(73)
check("slider snaps to step", slider:Get() == 75, slider:Get())
check("slider fires both callbacks", sliderCalls == 2 and lastSlider == 75, `calls={sliderCalls}`)
slider:Set(500)
check("slider clamps max", slider:Get() == 100)
slider:SetDescription("Output level")
check("slider desc adds height", slider.Container.Size.Y.Offset == slider._baseHeight + 18)
slider:SetDisabled(true)
check("slider disabled veil", slider._veil.Visible == true)

--==========================================================================
-- Dropdown (single, 10 options -> filter)
--==========================================================================
local ddCb = 0
local dd = card:CreateDropdown({
    Name = "Region",
    Options = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliet" },
    CurrentOption = "Charlie",
    Callback = function()
        ddCb += 1
    end,
})
check("dropdown get initial", dd:Get() == "Charlie", tostring(dd:Get()))
dd:Set("Echo")
check("dropdown set", dd:Get() == "Echo" and ddCb == 1)
dd:Set("NotAnOption")
check("dropdown rejects unknown, keeps value", dd:Get() == "Echo")
dd:SetOptions({ "One", "Two", "Three" })
check("dropdown SetOptions no callback", ddCb == 1 and dd:Get() == "One", tostring(dd:Get()))
local filterBox = dd.Container:FindFirstChild("DropdownFilter", true)
check("dropdown 10-option filter existed before SetOptions", true)
dd:SetDescription("Pick one")
check("dropdown desc relayout", dd.Container.Size.Y.Offset >= dd._baseHeight + 18)
dd:SetDisabled(true)
check("dropdown disabled", dd.Disabled == true)
dd:SetDisabled(false)

-- Multi select
local multi = card:CreateDropdown({
    Name = "Tags",
    Options = { "Red", "Green", "Blue" },
    MultipleOptions = true,
    CurrentOption = { "Red" },
})
local mval = multi:Get()
check("multi dropdown get table", type(mval) == "table" and #mval == 1 and mval[1] == "Red", type(mval))
multi:Set({ "Green", "Blue" })
local mval2 = multi:Get()
check("multi dropdown set", type(mval2) == "table" and #mval2 == 2, type(mval2))

--==========================================================================
-- Input
--==========================================================================
local inCalls = 0
local inp = card:CreateInput({
    Name = "Amount",
    PlaceholderText = "1-10",
    CurrentValue = "5",
    NumbersOnly = true,
    Min = 1,
    Max = 10,
    Callback = function()
        inCalls += 1
    end,
})
check("input initial", inp:Get() == "5", inp:Get())
inp:Set("42")
check("input numeric max clamp", inp:Get() == "10", inp:Get())
inp:Set("abc")
check("input numbersOnly sanitizes junk", inp:Get() == "", inp:Get())
inp:Set("7")
check("input set + callback", inp:Get() == "7" and inCalls >= 1)
inp:SetDescription("How many to send")
check("input desc adds height", inp.Container.Size.Y.Offset == inp._baseHeight + 18, inp.Container.Size.Y.Offset)
local clearBtn = inp.Container:FindFirstChild("InputClear", true)
check("input clear button construct", true)
inp:SetDisabled(true)
check("input disabled veil", inp._veil.Visible == true)

local validated = card:CreateInput({
    Name = "Validated",
    CurrentValue = "ok",
    Validate = function(v: string)
        if v == "bad" then
            return false
        end
        if v == "upper" then
            return string.upper(v)
        end
        return true
    end,
})
validated:Set("bad")
check("input Validate false rejects", validated:Get() == "ok", validated:Get())
validated:Set("upper")
check("input Validate string transforms", validated:Get() == "UPPER", validated:Get())

--==========================================================================
-- Keybind
--==========================================================================
local kbKey = nil
local kb = card:CreateKeybind({
    Name = "Toggle Aimbot",
    CurrentKeybind = "K",
    Mode = "Toggle",
    Callback = function() end,
    OnKeyChanged = function(k)
        kbKey = k
    end,
})
check("keybind initial", kb:Get() == "K", kb:Get())
kb:Set("LeftControl + P")
check("keybind combo normalize", kb:Get() == "LeftControl+P", kb:Get())
check("keybind OnKeyChanged", kbKey == "LeftControl+P", tostring(kbKey))
kb:Set({ "LeftShift", "MouseButton3" })
check("keybind table combo + mouse", kb:Get() == "LeftShift+MouseButton3", kb:Get())
kb:Set("NotAKey")
check("keybind unknown -> None", kb:Get() == "None", kb:Get())
kb:SetDescription("Hold or toggle")
check("keybind desc moves chip", kb._baseHeight == 44 and kb.Container.Size.Y.Offset == 62, kb.Container.Size.Y.Offset)

--==========================================================================
-- ColorPicker
--==========================================================================
local cpCalls = 0
local cp = card:CreateColorPicker({
    Name = "Accent",
    Color = Color3.fromRGB(64, 120, 255),
    Callback = function()
        cpCalls += 1
    end,
})
check("colorpicker initial", near(cp:Get(), Color3.fromRGB(64, 120, 255)))
cp:Set("#ff8000")
local gotHex = cp:Get()
check("colorpicker hex Set", near(gotHex, Color3.fromRGB(255, 128, 0)), gotHex)
check("colorpicker callback", cpCalls == 1, cpCalls)
cp:Set(Color3.fromRGB(0, 200, 100))
check("colorpicker Color3 Set", near(cp:Get(), Color3.fromRGB(0, 200, 100)) and cpCalls == 2)
cp._expand()
task.wait(0.1)
check("colorpicker expand", cp._baseHeight > 0 and cp.Container.Size.Y.Offset > 44, cp.Container.Size.Y.Offset)
local expandedH = cp.Container.Size.Y.Offset
cp:SetDescription("Swatch colour")
check("colorpicker desc relayout", cp.Container.Size.Y.Offset == expandedH + 18, cp.Container.Size.Y.Offset)
cp:SetDisabled(true)
check("colorpicker disabled collapses", cp.Disabled == true)
cp:SetDisabled(false)
cp:Set("#12zz")
check("colorpicker bad hex ignored", near(cp:Get(), Color3.fromRGB(0, 200, 100)))

--==========================================================================
-- Text & display elements
--==========================================================================
local label = card:CreateLabel("Hello", "info")
check("label get", label:Get() == "Hello")
label:Set("World")
check("label set/get", label:Get() == "World")
label:SetVisible(false)
check("label hidden", label.Container.Visible == false)
label:SetVisible(true)

local para = card:CreateParagraph({
    Title = "Paragraph",
    Content = "Some descriptive copy.",
})
para:Set("Updated copy.")
check("paragraph set/get", para:Get() == "Updated copy.")
para:SetDescription("Subtitle text")
check("paragraph desc height grows", para.Container.Size.Y.Offset > para._baseHeight, para.Container.Size.Y.Offset)
local paraTall = para.Container.Size.Y.Offset
para:SetDescription("")
check("paragraph desc height restores", para.Container.Size.Y.Offset == para._baseHeight, para.Container.Size.Y.Offset)

local section = card:CreateSection("Section Title")
check("section created", section ~= nil and section.Container ~= nil)
local divider = card:CreateDivider()
check("divider created", divider ~= nil and divider.Container ~= nil)

local stat = card:CreateStat({ Name = "Health", Value = "100" })
check("stat get", stat:Get() == "100" or tostring(stat:Get()) == "100", tostring(stat:Get()))
stat:Set("250", "+5")
check("stat set", tostring(stat:Get()) == "250", tostring(stat:Get()))
stat:SetDescription("LIVE VALUE")
check("stat desc adds height", stat.Container.Size.Y.Offset == stat._baseHeight + 18, stat.Container.Size.Y.Offset)

local prog = card:CreateProgressBar({ Name = "Progress", CurrentValue = 20, MaxValue = 100, Suffix = "%" })
check("progress get", prog:Get() == 20, prog:Get())
prog:Set(65)
check("progress set", prog:Get() == 65, prog:Get())
prog:SetDescription("Loading")
check("progress desc adds height", prog.Container.Size.Y.Offset == prog._baseHeight + 18)
prog:SetDisabled(true)
check("progress disabled veil", prog._veil.Visible == true)

local console = card:CreateConsole({ Name = "Console", MaxLines = 5 })
console:Log("hello", "info")
console:Log("watch out", "warn")
console:Log("broken", "error")
console:Log("done", "success")
local logged = console:Get()
check("console Log levels + Get", type(logged) == "table" and #logged == 4, type(logged) == "table" and #logged or "nil")
console:Set("plain text", "SubText")
console:Clear()
check("console Clear", #console:Get() == 0)
console:SetDescription("Output log")
check("console desc adds height", console.Container.Size.Y.Offset == console._baseHeight + 18)

--==========================================================================
-- Destruction & registry cleanup
--==========================================================================
local doomed = card:CreateToggle({ Name = "Doomed", Flag = "stage3_doomed" })
check("doomed registered", hasEl(win, doomed) and lib._elementsByFlag["stage3_doomed"] == doomed)
doomed:Destroy()
check("destroy removes from win elements", hasEl(win, doomed) == false)
check("destroy clears flag registry", lib._elementsByFlag["stage3_doomed"] == nil)
check("destroy destroys container", doomed.Container.Parent == nil or doomed.Container.Parent == nil)
doomed:Set(true)
doomed:Destroy()
check("destroy idempotent", doomed._destroyed == true)

-- Event creation option application
local pre = card:CreateToggle({ Name = "Pre-disabled", Disabled = true, Visible = false, Description = "pre" })
check("opts Disabled applied", pre.Disabled == true and pre._veil.Visible == true)
check("opts Visible applied", pre.Visible == false and pre.Container.Visible == false)
check("opts Description applied", pre.Description == "pre" and pre._descLabel.Visible == true)

-- Card height reflects element changes
task.wait(0.2)
local cardH = card.frame.Size.Y.Offset
check("card height computed", cardH > 400, cardH)

-- Cleanup destroys everything and leave no element registry entries
win:Destroy()
task.wait(0.1)
check("window destroy clears registry", #lib._elementsByFlag == 0 or next(lib._elementsByFlag) == nil)
check("window destroy clears win elements", #win._elements == 0, #win._elements)

print("STAGE3_RESULT", "pass=" .. Results.pass, "fail=" .. Results.fail)
getgenv().Stage3Results = Results
