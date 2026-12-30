# MittensUI / OllieUI — Sapphire Edition

A dark-slate, OasisUI-inspired modular UI library for Roblox (Luau), Rayfield-compatible.
Single-file drop-in, built from source fragments.

![Sapphire Edition](Assets/logo.png)

## Highlights

- **Module Cards** — every tab page is a responsive masonry grid of self-contained cards with a draggable header, collapse arrow, favorite star, and pop-out button.
- **Multi-column layout** — 2-column masonry pages (Oasis parity; no third column), dropping to 1 column below 300 px page width, with live card-height measurement and one automatic re-pack on measured heights.
- **Drag-and-drop** — drag a card by its header to reorder within a column or move it between columns; hairline drop indicator and tweened snap.
- **Sub-tabs** — `Tab:CreateSubTab(name, icon)` adds a horizontally scrolling pill strip under the tab title with its own card grid; pills support icons, pointer drag-to-scroll, and a tweened active state.
- **Navigation chrome** — a sliding accent indicator tracks the active sidebar row; a tab filter appears automatically past 6 tabs or with `SidebarFilter = true` (hidden while the sidebar is in its compact icon-rail mode below 680 px window width); `Window:CreateTabSection(name)` adds sidebar group captions (`Show` / `Hide` / `Destroy`).
- **Favorites** — star cards anywhere; the sidebar Favorites view gathers them live (same controls, same state).
- **Floating panels v2** — pop a card out into a compact draggable HUD panel that stays visible when the main window is hidden or minimized; resize grip (220–560 px), edge/sibling snapping with tween, Z-layer focus + bounded renumbering, viewport re-clamp on screen-size changes, dock-back button, and size/position persisted in config snapshots.
- **Live Theme Editor v2 + 11 built-in themes** — `Default` (Sapphire), `Slate`, `Light`, `Amethyst`, `Ember`, `Emerald`, `Crimson`, `Nord`, `Mocha`, `Sunset`, and `Cream` (warm light). Settings tab with theme-preset dropdown plus accent/background/surface/border/text pickers, transparency and corner-radius sliders, per-channel reset (Accent, Background, Surface, Border, Text, Transparency, Radius), theme JSON export/import, and saveable presets; updates every card, border, and floating panel live.
- **Config Manager** — schema-3 `Config.json` with named profiles storing flags, favorites, card layout/order, theme, floating panel positions, collapsed cards, active views, and toggle keybind. Debounced auto-save, atomic writes, corrupt-file backup, v1/v2 migration, plus Config JSON export/import (`Window.Config:Export` / `Import` and the Settings buttons).
- **Live Search** — the top search bar searches a precomputed lowercase index of card titles, descriptions, tab/sub-tab names, and control names + descriptions across all tabs and sub-tabs, highlights matching controls, expands collapsed matches and restores them afterwards, and captions each result with its source `Tab › SubTab`. `Ctrl+F` (or `Window:FocusSearch()`) focuses the box, `Esc` clears it; `SearchShortcut = false` disables the hotkey.
- **Overlay systems** — shared z-layered overlay root for tooltips, context menus (right-click card headers / touch long-press), modal dialogs + confirms, loading overlays, a fuzzy Command Palette (`Ctrl+K`), a toggleable keybind overlay, and an optional watermark with FPS/time.
- **Notifications v2** — typed toasts (`info`/`success`/`warning`/`error`) with type-tinted accent layers: gradient wash across the card, fading top accent hairline, tinted border that brightens on hover, 30×30 tinted icon chip, gradient progress bar, and hover-washed 22×22 close tile (no side rail). Also supports custom icons and images, determinate or indeterminate progress, update-by-`Id`, a 5-toast active cap with queueing, hover-paused timers, and a 50-entry history (`GetNotificationHistory` / `ClearNotificationHistory`).
- **Clean teardown** — `Library:Destroy()` disconnects listeners, destroys floating panels, closes overlays, and cancels tweens via a per-window Maid; every element owns a scoped Maid, so element `Destroy` (or destroying a `SubTab`/`Tab`) releases its own connections, tweens, tooltip, and theme/flag registry entries without touching siblings. `Library:Destroy(true)` / `Library:Reset()` also clear profiles, presets, and theme overrides.
- **Multi-window & responsiveness** — each window owns its own flag state (`Window:GetFlag/SetFlag/GetFlags`; `Library.Flags` mirrors the first live window), fits the viewport with resize grips and a 320×280 minimum, collapses the sidebar to a 56 px icon rail below 680 px window width, and drops the card grid to one column below 300 px page width. Transient animations are tracked per `(target, channel)` so rapid interactions never stack tweens or grow the window Maid.

- **Pinned mini bar** — minimizing shows a compact gradient bar with an accent icon chip, title/status stack, and restore/close tiles, fixed to the horizontal centre of the top edge and re-pinned when the viewport changes. The toggle keybind minimizes an open main window to the mini bar and restores it on the next press; the mini bar's close tile hides it.

## Quick start

```lua
local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/IanDesu1234/MittensUI/main/MittensUI.luau"))()

local Window = Library:CreateWindow({
    Name = "MittensUI",
    Icon = "zap",
    ToggleKeybind = "RightShift",
    ConfigurationSaving = {
        Enabled = true,
        FolderName = "MittensUI",
        FileName = "Config.json",
    },
})

local Tab = Window:CreateTab("Main", "home")
local Sub = Tab:CreateSubTab("Alpha", "sliders")
local Card = Sub:CreateCard("Core Controls")

Card:CreateToggle({
    Name = "Enable Feature",
    Flag = "enabled",
    CurrentValue = true,
    Callback = function(value) print("enabled =", value) end,
})

Card:CreateSlider({
    Name = "Speed",
    Flag = "speed",
    Range = { 1, 100 },
    CurrentValue = 25,
})
```

Legacy Rayfield-style calls keep working unchanged:

```lua
local Tab = Window:CreateTab("Legacy", "layers")
Tab:CreateSection("General")
Tab:CreateToggle({ Name = "Auto Run", Flag = "auto_run", CurrentValue = false })
```

`Example.luau` is a full API tour: tabs, sub-tabs, module cards, every element type, themes, theme presets, favorites, search, and config.

## Public surface

| Surface | Methods |
|---|---|
| `Library` | `CreateWindow`, `Notify`, `GetNotificationHistory`, `ClearNotificationHistory`, `DismissAllNotifications`, `ChangeTheme`, `GetTheme` (returns theme name string), `GetThemeOverrides`, `SetAssetFolder`, `SaveConfiguration`, `LoadConfiguration`, `Destroy(full?)`, `Reset`, `SetThemeOverrides`, `ResetTheme`, `ResetThemeChannel`, `GetThemeState`, `ApplyThemeState`, `ExportTheme`, `ImportTheme`, `SaveThemePreset`, `ApplyThemePreset`, `DeleteThemePreset`, `ListThemePresets`, `GetActiveProfile`, `SetAutoloadProfile`, `GetAutoloadProfile`, `SaveProfile`, `LoadProfile`, `DeleteProfile`, `RenameProfile`, `ListProfiles`, `ExportProfile`, `ImportProfile` |
| `Window` | `CreateTab`, `CreateTabSection`, `SelectTab`, `SelectFavorites`, `SelectSettings`, `SetSearch`, `FocusSearch`, `Resize`, `SetSize`, `GetSize`, `SetPosition`, `GetPosition`, `GetFlag`, `SetFlag`, `GetFlags`, `Show`, `Hide`, `Minimize`, `Restore`, `Toggle`, `ChangeTheme`, `Notify`, `Destroy`, `Config` (ConfigManager), `ThemeEditor` |
| `Window` options | `Name` (default `"Rayfield"`), `Icon` (default `"zap"`), `LoadingTitle`, `LoadingSubtitle` (default `"OllieUI"`), `Subtitle`, `Tags`/`Tag`, `ToggleKeybind` (default `RightShift`), `SecureMode`, `Theme`, `ConfigurationSaving = { Enabled, FolderName (default "RayfieldConfigs"), FileName (default "Config.json") }`, `KeySystem`, `KeySettings = { Key, Title, Subtitle, Note, SaveKey, FileName, GrabKeyFromSite, HttpGet }`, `Discord = { Enabled, Invite, RememberJoins }`, `SettingsTab = false` (hides the built-in Settings tab), `SidebarFilter = true` (always shows the tab filter on non-compact sidebars), `SearchShortcut = false` (disables `Ctrl+F`). Legacy defaults kept for Rayfield compatibility. |
| `TabSection` | `Show`, `Hide`, `Destroy` (`Name`, `Hidden`) |
| `Window` overlays | `SetTooltip`, `ShowContextMenu`, `CloseContextMenu`, `Dialog`, `Confirm`, `LoadingOverlay`, `RegisterCommand`, `UnregisterCommand`, `OpenCommandPalette`, `CloseCommandPalette`, `ToggleCommandPalette`, `IsCommandPaletteOpen`, `SetKeybindOverlay`, `ToggleKeybindOverlay`, `RefreshKeybindOverlay`, `SetWatermark` |
| `Tab` | `CreateSubTab`, `CreateCard`, `SetDefaultSubTabTitle`, `SelectSubTab(target, silent?)` (SubTab handle, name, or 1-based index), `Destroy`, plus every element builder |
| `SubTab` / `ModuleCard` | Every element builder; `SubTab:Destroy`; `ModuleCard:SetTitle`, `SetCollapsed`, `ToggleCollapsed`, `SetFavorite`, `SetSourceCaption`, `IsFavorite`, `IsCollapsed`, `IsFloating`, `PopOut`, `Dock`, `Destroy` |
| Elements | `GetValue`, `SetValue`, `SetVisible`, `SetDisabled`, `SetDescription`, `OnChanged`, `Destroy` where the element holds a value/state; `Code:GetCode`; interaction callbacks never fire on destroyed elements |
| `Window:GetFloatingPanels()` → `FloatingPanel` | `GetWidth`, `SetWidth(w, animate?)`, `GetPosition`, `SetPosition(x, y, animate?)`, `GetSize`, `Snap(animate?)`, `ClampToViewport(animate?)`, `Focus`, `Destroy` |
| `Window.Config` | `Save`, `Load`, `Delete`, `Rename`, `List`, `GetActive`, `GetAutoload`, `SetAutoload`, `Refresh`, `Export`, `Import` |
| `Window.ThemeEditor` | `Get` (returns the current editor state table: colors, radius, transparency), `SetColor`, `SetRadius`, `SetTransparency`, `ResetChannel`, `Export`, `Import`, `SavePreset`, `ApplyPreset`, `DeletePreset`, `ListPresets`, `Reset` |

Element builders on `Tab`, `SubTab`, and `ModuleCard`:
`CreateSection`, `CreateDivider`, `CreateLabel`, `CreateParagraph`, `CreateStat`, `CreateProgressBar`, `CreateConsole`, `CreateButton`, `CreateToggle`, `CreateSlider`, `CreateRangeSlider`, `CreateDropdown`, `CreateInput`, `CreateKeybind`, `CreateColorPicker`, `CreateCheckbox`, `CreateSegmented`, `CreateButtonRow`, `CreateGroup`, `CreateImage`, `CreateCode`.

`CreateGroup` exposes `Create<Kind>` for every element kind except `Group` itself (no unbounded nesting), so a group can hold a self-contained set of controls.

## Repository layout

```
MittensUI.luau        built single-file library (ship this)
Example.luau          full API tour
src/                  source fragments (source of truth)
  00_header.luau
  01a_services_themes.luau
  01b_library_core.luau
  01c_assets_icons.luau
  01d_gui_notifications.luau
  02_config.luau
  03_layout.luau
  04_elements.luau
  04b_elements_stage4.luau
  04c_overlays_stage4b.luau
  05a_window.luau ... 05g_finish.luau
  06_api.luau
tools/build_lib.py    concatenates src/*.luau -> MittensUI.luau
tools/compile_check.luau  Lune compile gate
tests/                live Roblox harnesses per stage (Stage 2 – Stage 6) + V4 lifecycle harness
docs/DESIGN.md        visual spec (colour, type, spacing, components)
docs/ARCHITECTURE.md  module-card architecture breakdown
docs/TESTING.md       live harness coverage and how to run them
docs/IMPROVEMENT_PLAN.md  audit, roadmap and verification log
Assets/               optional icon/plate pack
```

## Build

Edit fragments in `src/`, then:

```bash
python tools/build_lib.py
lune run tools/compile_check.luau -- MittensUI.luau Example.luau
```

## Documentation

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — `ModuleCard`, `ColumnLayout`, `SubTab`, Favorites/Search adoption, `FloatingPanel`, `ThemeEditor`, `ConfigManager`.
- [`docs/DESIGN.md`](docs/DESIGN.md) — Sapphire Edition design spec.
- [`docs/TESTING.md`](docs/TESTING.md) — live harness coverage matrix, Stage 6 acceptance detail, and how to run tests.
- [`docs/IMPROVEMENT_PLAN.md`](docs/IMPROVEMENT_PLAN.md) — Stage 1 audit, roadmap, and verification log.

## Credits

Architecture inspired by [OasisUI](https://github.com/Mold53/OasisUI). Built on the existing MittensUI / OllieUI Rayfield-compatible codebase.
