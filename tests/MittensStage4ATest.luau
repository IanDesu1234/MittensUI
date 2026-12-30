--!nonstrict
-- Stage 4A live test: Checkbox, RangeSlider, Segmented, ButtonRow, Group, Image, Code.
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
    Name = "Mittens Stage 4A",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
local tab = win:CreateTab("Stage 4A", "sliders")
local card = tab:CreateCard("New Elements", { Description = "card desc" })
task.wait(0.15)

--==========================================================================
-- Checkbox
--==========================================================================
local cbChanges = {}
local checkbox = card:CreateCheckbox({
    Name = "Enable ESP",
    CurrentValue = false,
    Flag = "s4_checkbox",
    Callback = function(v)
        table.insert(cbChanges, v)
    end,
})
check("checkbox create", checkbox ~= nil and checkbox:Get() == false)
checkbox:Set(true)
check("checkbox Set true", checkbox:Get() == true and lib.Flags.s4_checkbox == true and #cbChanges == 1 and cbChanges[1] == true)
checkbox:Set(true)
check("checkbox same value no event", #cbChanges == 1)
local cbListener = 0
checkbox:OnChanged(function()
    cbListener += 1
end)
checkbox:Set(false)
checkbox._silentSet(true)
check("checkbox OnChanged + silent", cbListener == 1 and checkbox:Get() == true and cbListener == 1)
checkbox:SetDescription("Extra description line")
local cbH = checkbox.Container.Size.Y.Offset
check("checkbox description grows card", cbH == 58, cbH)
checkbox:SetDescription("")
check("checkbox description clears", checkbox.Container.Size.Y.Offset == 40)
checkbox:SetVisible(false)
check("checkbox visible off", checkbox.Container.Visible == false)
checkbox:SetVisible(true)
checkbox:SetDisabled(true)
check("checkbox disabled veil", checkbox.Disabled == true and checkbox._veil ~= nil and checkbox._veil.Visible == true)
checkbox:SetDisabled(false)
check("checkbox disabled off", checkbox._veil.Visible == false)
checkbox:Destroy()
check("checkbox destroy removes from window", not hasEl(win, checkbox) and checkbox._destroyed == true)

--==========================================================================
-- RangeSlider
--==========================================================================
local rsChanges = {}
local range = card:CreateRangeSlider({
    Name = "FOV Range",
    Range = { 0, 100 },
    Increment = 5,
    Suffix = "°",
    Flag = "s4_range",
    CurrentValue = { 20, 80 },
    Callback = function(lo, hi)
        table.insert(rsChanges, { lo, hi })
    end,
})
local rv = range:Get()
check("range create", type(rv) == "table" and rv[1] == 20 and rv[2] == 80, rv[1] .. "-" .. rv[2])
range:Set({ 10, 90 })
check("range Set table", range:Get()[1] == 10 and range:Get()[2] == 90 and #rsChanges == 1)
range:Set(95, 30)
local swapped = range:Get()
check("range Set lo/hi swaps", swapped[1] == 30 and swapped[2] == 95)
range:Set({ -50, 250 })
local clamped = range:Get()
check("range clamps", clamped[1] == 0 and clamped[2] == 100)
range:Set({ 13, 47 })
local snapped = range:Get()
check("range snaps to increment", snapped[1] == 15 and snapped[2] == 45, snapped[1] .. "-" .. snapped[2])
check("range flag table", type(lib.Flags.s4_range) == "table" and lib.Flags.s4_range[1] == 15 and lib.Flags.s4_range[2] == 45)
range._silentSet({ 25, 75 })
check("range silent set", range:Get()[1] == 25 and range:Get()[2] == 75 and #rsChanges == 4, #rsChanges)
range:SetDescription("desc")
check("range description grows", range.Container.Size.Y.Offset == 82, range.Container.Size.Y.Offset)
range:Destroy()
check("range destroy", not hasEl(win, range))

--==========================================================================
-- Segmented
--==========================================================================
local segChanges = {}
local seg = card:CreateSegmented({
    Name = "Mode",
    Options = { "Low", "Balanced", "High" },
    CurrentValue = "Balanced",
    Flag = "s4_seg",
    Callback = function(v)
        table.insert(segChanges, v)
    end,
})
check("seg create default", seg:Get() == "Balanced" and lib.Flags.s4_seg == "Balanced")
seg:Set("High")
check("seg Set value", seg:Get() == "High" and #segChanges == 1 and segChanges[1] == "High")
seg:Set(1)
check("seg Set index", seg:Get() == "Low" and #segChanges == 2)
seg:Set("nonexistent")
check("seg invalid Set ignored", seg:Get() == "Low" and #segChanges == 2)
seg._silentSet("Balanced")
check("seg silent set", seg:Get() == "Balanced" and #segChanges == 2)
seg:SetDescription("seg desc")
check("seg named description grows", seg.Container.Size.Y.Offset == 92, seg.Container.Size.Y.Offset)
seg:Destroy()
check("seg destroy", not hasEl(win, seg))

local segNoName = card:CreateSegmented({
    Options = { { Name = "Alpha", Value = "a" }, { Name = "Beta", Value = "b" } },
    CurrentValue = "b",
})
check("seg no-name compact + table options", segNoName:Get() == "b" and segNoName.Container.Size.Y.Offset == 44, segNoName.Container.Size.Y.Offset)
segNoName:Destroy()

--==========================================================================
-- ButtonRow
--==========================================================================
local rowCalls = {}
local rowChanges = 0
local row = card:CreateButtonRow({
    Buttons = {
        { Name = "Save", Style = "primary", Callback = function() table.insert(rowCalls, "save") end },
        { Name = "Delete", Style = "danger", Callback = function() table.insert(rowCalls, "delete") end },
        { Name = "Cancel", Callback = function() table.insert(rowCalls, "cancel") end },
    },
    Callback = function() rowChanges += 1 end,
})
check("row create", row ~= nil and #row.Buttons == 3 and row:GetButton("Save") ~= nil and row:GetButton(2) ~= nil)
check("row height 34", row.Container.Size.Y.Offset == 34)
row:GetButton("Save").Trigger()
row:GetButton(2).Trigger()
check("row triggers callbacks", #rowCalls == 2 and rowCalls[1] == "save" and rowCalls[2] == "delete" and rowChanges == 2)
row:GetButton("Cancel"):SetDisabled(true)
row:GetButton("Cancel").Trigger()
check("row per-button disabled blocks trigger", #rowCalls == 2)
row:GetButton("Cancel"):SetDisabled(false)
row:SetDisabled(true)
row:GetButton(1).Trigger()
check("row whole disabled blocks trigger", #rowCalls == 2)
row:SetDisabled(false)
row:GetButton(1):SetText("Commit")
check("row SetText/GetText", row:GetButton(1):GetText() == "Commit")
row:SetDescription("row desc")
check("row description grows to 52", row.Container.Size.Y.Offset == 52)
row:SetDescription("")
check("row description clears to 34", row.Container.Size.Y.Offset == 34)
row:Destroy()
check("row destroy", not hasEl(win, row))

--==========================================================================
-- Group
--==========================================================================
local group = card:CreateGroup({ Name = "Module Settings" })
check("group create", group ~= nil and group:IsCollapsed() == false)
check("group empty height 34", group.Container.Size.Y.Offset == 34, group.Container.Size.Y.Offset)
local gToggle = group:CreateToggle({ Name = "Group Toggle", CurrentValue = true, Flag = "s4_gtoggle" })
local gCheck = group:CreateCheckbox({ Name = "Group Check", CurrentValue = false, Flag = "s4_gcheck" })
local gRange = group:CreateRangeSlider({ Name = "Group Range", Range = { 0, 50 }, CurrentValue = { 5, 25 } })
task.wait(0.15)
check("group children created", gToggle ~= nil and gCheck ~= nil and gRange ~= nil and #group._children == 3)
check("group expands for children", group.Container.Size.Y.Offset > 60, group.Container.Size.Y.Offset)
check("group child flags registered", lib.Flags.s4_gtoggle == true and lib.Flags.s4_gcheck == false, tostring(lib.Flags.s4_gtoggle) .. "/" .. tostring(lib.Flags.s4_gcheck))
gCheck:Set(true)
check("group child Set works", gCheck:Get() == true and lib.Flags.s4_gcheck == true)
check("group has no nested group factory", group.CreateGroup == nil)
local expandedH = group.Container.Size.Y.Offset
group:Collapse()
task.wait(0.3)
check("group collapse", group:IsCollapsed() == true and math.abs(group.Container.Size.Y.Offset - 34) < 1, group.Container.Size.Y.Offset)
group:Expand()
task.wait(0.3)
check("group expand restores height", group:IsCollapsed() == false and math.abs(group.Container.Size.Y.Offset - expandedH) < 1, group.Container.Size.Y.Offset, expandedH)
local collapseCalls = 0
group.Callback = function()
    collapseCalls += 1
end
local headerBtn = group.Container:FindFirstChildWhichIsA("TextButton", true)
check("group header button exists", headerBtn ~= nil)
group:SetDescription("group desc")
check("group description grows header", group.Container.Size.Y.Offset == expandedH + 14, group.Container.Size.Y.Offset)
group:SetDescription("")
local elementsBefore = #win._elements
group:Destroy()
check("group destroy removes children + self", not hasEl(win, group) and not hasEl(win, gCheck) and #win._elements == elementsBefore - 4, elementsBefore .. "->" .. #win._elements)

--==========================================================================
-- Image
--==========================================================================
local imgChanges = 0
local image = card:CreateImage({
    Name = "Banner",
    Image = 123456,
    Caption = "Preview",
    Height = 120,
    Callback = function()
        imgChanges += 1
    end,
})
check("image create normalizes asset id", image:Get() == "rbxassetid://123456")
check("image height", image.Container.Size.Y.Offset == 120 + 24 + 0, image.Container.Size.Y.Offset)
local imgLabel = nil
for _, d in ipairs(image.Container:GetDescendants()) do
    if d:IsA("ImageLabel") and d.Size.X.Scale == 1 and d.Size.Y.Scale == 1 and d.Position == UDim2.new(0, 0, 0, 0) then
        imgLabel = d
    end
end
check("image label visible with image", imgLabel ~= nil and imgLabel.Visible == true and imgLabel.Image == "rbxassetid://123456")
image:SetImage("rbxassetid://987")
check("image SetImage", image:Get() == "rbxassetid://987" and imgChanges == 1)
image:SetImage(nil)
check("image cleared shows placeholder", image:Get() == "" and imgLabel.Visible == false)
image:SetCaption("New caption")
check("image SetCaption", image.Container.Size.Y.Offset == 144)
image:SetImage(555)
check("image numeric SetImage", image:Get() == "rbxassetid://555")
image:SetDescription("img desc")
check("image description grows", image.Container.Size.Y.Offset == 120 + 24 + 18, image.Container.Size.Y.Offset)
image:Destroy()
check("image destroy", not hasEl(win, image))

--==========================================================================
-- Code
--==========================================================================
local codeChanges = {}
local code = card:CreateCode({
    Name = "Loader",
    Language = "luau",
    Code = { "local a = 1", "local b = 2", "print(a + b)" },
    Height = 110,
    Callback = function(v)
        table.insert(codeChanges, v)
    end,
})
check("code create joins lines", code:Get() == "local a = 1\nlocal b = 2\nprint(a + b)")
local gutter = nil
local textObj = nil
for _, d in ipairs(code.Container:GetDescendants()) do
    if d:IsA("TextLabel") and d.TextXAlignment == Enum.TextXAlignment.Right and d.TextSize == 12 and d.Text ~= "Loader" then
        gutter = d
    end
    if d:IsA("TextLabel") and d.Text:find("local a = 1", 1, true) then
        textObj = d
    end
end
check("code gutter numbered", gutter ~= nil and gutter.Text == "1\n2\n3", gutter and gutter.Text or "nil")
check("code body rendered", textObj ~= nil and textObj.Text:find("print%(a %+ b%)") ~= nil)
code:SetCode("x = 1\ny = 2")
check("code SetCode", code:Get() == "x = 1\ny = 2" and #codeChanges == 1)
code._silentSet("z = 3")
check("code silent set", code:Get() == "z = 3" and #codeChanges == 1)
local lines = {}
for i = 1, 450 do
    lines[i] = "line " .. i
end
code:SetCode(lines)
local codeText = code.Container:FindFirstChildWhichIsA("ScrollingFrame", true)
local bodyLabel = nil
for _, d in ipairs(codeText:GetChildren()) do
    if d:IsA("TextLabel") and d.Text:find("line 1", 1, true) then
        bodyLabel = d
    end
end
check("code caps at 400 lines with marker", bodyLabel ~= nil and bodyLabel.Text:find("50 more lines", 1, true) ~= nil)
code:SetDescription("code desc")
check("code description grows card", code.Container.Size.Y.Offset == 32 + 110 + 12 + 18, code.Container.Size.Y.Offset)
code:Destroy()
check("code destroy", not hasEl(win, code))

local editableCode = card:CreateCode({
    Name = "Script Editor",
    Editable = true,
    Code = "print('hi')",
})
local box = editableCode.Container:FindFirstChildWhichIsA("TextBox", true)
check("editable code uses TextBox", box ~= nil and box.TextEditable == true and box.MultiLine == true)
editableCode:SetDisabled(true)
check("editable code disabled blocks editing", box.TextEditable == false)
editableCode:SetDisabled(false)
check("editable code enabled again", box.TextEditable == true)
local editChanges = 0
editableCode:OnChanged(function()
    editChanges += 1
end)
box.Text = "print('bye')"
task.wait(0.12)
check("editable code text change updates Get + OnChanged", editableCode:Get() == "print('bye')" and editChanges == 1, editableCode:Get())
editableCode:Destroy()
check("editable code destroy", not hasEl(win, editableCode))

--==========================================================================
-- Search pass over new elements + cleanup
--==========================================================================
local searchTarget = card:CreateCheckbox({ Name = "Searchable Zebra", CurrentValue = true })
local searchableCount = 0
for _, el in ipairs(win._elements) do
    if el._searchable == true then
        searchableCount += 1
    end
end
check("elements marked searchable", searchableCount >= 1 and searchTarget._searchable == true, searchableCount)
win:SetSearch("Searchable Zebra")
task.wait(0.25)
check("search mode active", win._mode == "search")
win:SetSearch("")
task.wait(0.25)
check("search cleared", win._mode ~= "search")
searchTarget:Destroy()

--==========================================================================
-- Config snapshot round trip for new flag types
--==========================================================================
local cfgCb, cfgRangeCb, cfgSegCb = 0, 0, 0
local cfgCheck = card:CreateCheckbox({ Name = "Cfg Check", CurrentValue = false, Flag = "s4_cfg_check", Callback = function() cfgCb += 1 end })
local cfgRange = card:CreateRangeSlider({ Name = "Cfg Range", Range = { 0, 100 }, CurrentValue = { 10, 40 }, Flag = "s4_cfg_range", Callback = function() cfgRangeCb += 1 end })
local cfgSeg = card:CreateSegmented({ Name = "Cfg Seg", Options = { "A", "B", "C" }, CurrentValue = "A", Flag = "s4_cfg_seg", Callback = function() cfgSegCb += 1 end })
cfgCheck:Set(true)
cfgRange:Set({ 20, 60 })
cfgSeg:Set("B")
local snap = lib:_takeSnapshot(win)
check("snapshot carries new flags", type(snap) == "table" and type(snap.Flags) == "table" and snap.Flags.s4_cfg_check == true and type(snap.Flags.s4_cfg_range) == "table" and snap.Flags.s4_cfg_seg == "B")
local beforeCb = cfgCb + cfgRangeCb + cfgSegCb
cfgCheck:Set(false)
cfgRange:Set({ 0, 5 })
cfgSeg:Set("C")
local okApply = lib:_applySnapshot(win, snap)
task.wait(0.05)
check("snapshot apply restores new elements silently", okApply == true and cfgCheck:Get() == true and cfgRange:Get()[1] == 20 and cfgRange:Get()[2] == 60 and cfgSeg:Get() == "B" and (cfgCb + cfgRangeCb + cfgSegCb) == beforeCb + 3, beforeCb .. "->" .. (cfgCb + cfgRangeCb + cfgSegCb))

print("STAGE4A RESULT pass=" .. Results.pass .. " fail=" .. Results.fail)
lib:Destroy()
task.wait(0.1)
print("STAGE4A DONE")
