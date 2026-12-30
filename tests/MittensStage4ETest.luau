--!nonstrict
-- Stage 4E live test: Floating panels v2 — resize grip, snapping to screen edges
-- and sibling panels, Z-layer focus + renumber, viewport clamping, size
-- persistence in snapshots, and independent panel destruction.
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

local lib = loadstring(readfile("MittensUI.luau"), "@MittensUI")()
local win = lib:CreateWindow({
    Name = "Mittens Stage 4E",
    Icon = "zap",
    KeySystem = false,
    SettingsTab = false,
    ConfigurationSaving = { Enabled = false },
})
local tab = win:CreateTab("Main", "home")
local cardA = tab:CreateCard("Alpha", { Description = "first card" })
cardA:CreateToggle({ Name = "Alpha Toggle", Flag = "s4e_alpha", CurrentValue = false })
local cardB = tab:CreateCard("Beta", { Description = "second card" })
cardB:CreateSlider({ Name = "Beta Slider", Flag = "s4e_beta", Min = 0, Max = 100, CurrentValue = 25 })
task.wait(0.15)

local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
print("INFO viewport", vp.X, vp.Y)

--==========================================================================
-- 1. Pop out / API surface
--==========================================================================
check("card starts docked", cardA:IsFloating() == false and cardA._panel == nil)
cardA:PopOut()
task.wait(0.1)
local panel = cardA._panel
check("PopOut creates FloatingPanel", cardA:IsFloating() == true and panel ~= nil and not panel._destroyed)
check("GetFloatingPanels lists panel", win:GetFloatingPanels()[cardA.ID] == panel)
check("panel registered in _panels", win._panels[cardA.ID] == panel)
check("card frame reparented into panel body", cardA.frame.Parent == panel._body)
check("default width is 288", panel:GetWidth() == 288 and math.abs(panel._panel.Size.X.Offset - 288) < 0.5, panel:GetWidth())
check("resize grip exists on panel", panel._grip ~= nil and panel._grip.Parent == panel._panel)
check("viewport listener bound", win._floatViewportBound == true)

--==========================================================================
-- 2. Width API + clamps
--==========================================================================
check("SetWidth below min clamps to 220", panel:SetWidth(80, false) == 220, panel:GetWidth())
check("SetWidth above max clamps to 560", panel:SetWidth(9999, false) == 560, panel:GetWidth())
check("SetWidth to 360 applies", panel:SetWidth(360, false) == 360 and math.abs(panel._panel.Size.X.Offset - 360) < 0.5, panel._panel.Size.X.Offset)
check("width persisted in _floatingPos", win._floatingPos[cardA.ID].W == 360)
check("GetSize reports width", panel:GetSize().X == 360)

--==========================================================================
-- 3. Position API + clamps + Snap to screen edge
--==========================================================================
panel:SetPosition(-500, -500, false)
check("SetPosition clamps negative to 0,0", panel:GetPosition() == Vector2.zero, panel:GetPosition())
panel:SetPosition(vp.X + 500, vp.Y + 500, false)
local clampedPos = panel:GetPosition()
check("SetPosition clamps right edge", math.abs(clampedPos.X - (vp.X - 360)) < 0.5, clampedPos.X)
check("SetPosition clamps bottom to header visible", math.abs(clampedPos.Y - (vp.Y - 40)) < 0.5, clampedPos.Y)

local rightEdge = vp.X - 360 - 8
panel:SetPosition(rightEdge - 6, 100, false)
local snapped = panel:Snap(false)
check("Snap magnetises to right margin", math.abs(snapped.X - rightEdge) < 0.5, snapped.X)
check("Snap far position unchanged", panel:SetPosition(120, 180, false).X == 120 and panel:Snap(false).X == 120)

--==========================================================================
-- 4. Sibling snapping + Z layers
--==========================================================================
cardB:PopOut()
task.wait(0.1)
local panelB = cardB._panel
check("second panel created", panelB ~= nil and panelB ~= panel and win:GetFloatingPanels()[cardB.ID] == panelB)
panelB:SetWidth(300, false)
panelB:SetPosition(40, 60, false)
panel:SetPosition(40 + 300 + 8 + 5, 60, false)
local siblingSnap = panel:Snap(false)
check("Snap parks flush beside sibling", math.abs(siblingSnap.X - (40 + 300 + 8)) < 0.5, siblingSnap.X)
check("Snap aligns top edges with sibling", math.abs(siblingSnap.Y - 60) < 0.5, siblingSnap.Y)

panelB:Focus()
task.wait(0.03)
local zB = panelB._z
panel:Focus()
task.wait(0.03)
check("Focus raises z above sibling", panel._z > zB and panel._panel.ZIndex > panelB._panel.ZIndex, panel._z .. " vs " .. zB)
check("Focus kept all panel chrome z consistent", panel._header.ZIndex == panel._z + 1 and panel._titleLabel.ZIndex == panel._z + 2 and panel._grip.ZIndex == panel._z + 3)

win._floatZ = 4000
panelB:Focus()
task.wait(0.03)
check("Z renumber resets runaway stack", win._floatZ < 250 and panelB._z == win._floatZ and panel._z < 250, "floatZ=" .. tostring(win._floatZ) .. " b=" .. panelB._z .. " a=" .. panel._z)
check("Z renumber keeps focused panel on top", panelB._panel.ZIndex > panel._panel.ZIndex)

--==========================================================================
-- 5. Viewport clamp
--==========================================================================
panel._panel.Position = UDim2.fromOffset(vp.X + 200, vp.Y + 200)
panel:ClampToViewport(false)
local afterClamp = panel:GetPosition()
check("ClampToViewport brings panel back on screen", afterClamp.X <= vp.X - panel:GetWidth() + 0.5 and afterClamp.Y <= vp.Y - 40 + 0.5, afterClamp)

--==========================================================================
-- 6. Snapshot round-trip (position + width)
--==========================================================================
panel:SetPosition(52, 74, false)
panel:SetWidth(333, false)
local snap = win:_snapshotFloating()
check("snapshot stores pos + size", snap[cardA.ID] ~= nil and snap[cardA.ID].X == 52 and snap[cardA.ID].Y == 74 and snap[cardA.ID].W == 333, snap[cardA.ID] and (snap[cardA.ID].X .. "," .. snap[cardA.ID].Y .. " w=" .. snap[cardA.ID].W))

cardA:Dock()
task.wait(0.08)
check("Dock clears floating state and panel", cardA:IsFloating() == false and cardA._panel == nil and win._panels[cardA.ID] == nil)
check("Docked card returns to layout layer", cardA.frame.Parent == cardA._layout.layer)
check("Docked card header visible again", cardA._header.Visible == true)

win:_applySnapshotLayout({
    Floating = {
        [cardA.ID] = { X = 44, Y = 66, W = 322 },
        [cardB.ID] = { X = 400, Y = 120, W = 280 },
    },
})
task.wait(0.1)
check("snapshot apply respawns card panel", cardA:IsFloating() == true and cardA._panel ~= nil)
local restoredA = cardA._panel
check("snapshot apply restores width", restoredA:GetWidth() == 322 and math.abs(restoredA._panel.Size.X.Offset - 322) < 0.5, restoredA:GetWidth())
check("snapshot apply restores position", math.abs(restoredA:GetPosition().X - 44) < 0.5 and math.abs(restoredA:GetPosition().Y - 66) < 0.5, restoredA:GetPosition())
check("snapshot apply resizes existing panel B", panelB:GetWidth() == 280 and math.abs(panelB:GetPosition().X - 400) < 0.5, panelB:GetWidth())

--==========================================================================
-- 7. Collapse keeps panel height in sync
--==========================================================================
local fullH = restoredA:GetSize().Y
cardA:SetCollapsed(true, true)
task.wait(0.3)
local collapsedH = restoredA:GetSize().Y
check("collapsed floating card shrinks panel", collapsedH < fullH, tostring(collapsedH) .. " < " .. tostring(fullH))
cardA:SetCollapsed(false, true)
task.wait(0.3)
check("expanded floating card restores panel height", restoredA:GetSize().Y > collapsedH, restoredA:GetSize().Y)

--==========================================================================
-- 8. Independent panel destruction docks its card
--==========================================================================
restoredA:Destroy()
task.wait(0.05)
check("panel:Destroy() docks its card", cardA:IsFloating() == false and cardA._panel == nil and restoredA._destroyed == true)
check("panel removed from window maps", win._panels[cardA.ID] == nil and win:GetFloatingPanels()[cardA.ID] == nil)

--==========================================================================
-- 9. Destroy cleanup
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

print(string.format("STAGE4E RESULT pass=%d fail=%d", Results.pass, Results.fail))
