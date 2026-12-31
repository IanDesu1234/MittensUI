# MittensUI / OllieUI — Sapphire Edition

A dark-slate, modular UI library for Roblox (Luau) with a Rayfield-compatible API. Ships as a single-file drop-in built from readable source fragments.

![Sapphire Edition](Assets/logo.png)

## Features

### Layout and navigation
- **Module cards** — every tab page is a responsive masonry grid of self-contained cards with a draggable header, collapse arrow, favorite star, maximize toggle, and pop-out button. Maximizing a card expands it across the full grid width while other cards keep flowing beneath it; any number of cards can be maximized at once.
- **Two-column grid** — two columns by default (no third column), dropping to one column below 300 px page width, with live card-height measurement and one automatic re-pack on measured heights.
- **Drag and drop** — drag a card by its header to reorder within a column or move it between columns, with a hairline drop indicator and tweened snap.
- **Sub-tabs** — `Tab:CreateSubTab(name, icon)` adds a horizontally scrolling pill strip under the tab title with its own card grid; pills support icons, pointer drag-to-scroll, and a tweened active state.
- **Navigation chrome** — a sliding accent indicator tracks the active sidebar row; a tab filter appears past 6 tabs or with `SidebarFilter = true` (hidden while the sidebar collapses to a 56 px icon rail below 680 px window width); `Window:CreateTabSection(name)` adds sidebar group captions with `Show` / `Hide` / `Destroy`.
- **Favorites** — star cards anywhere; the sidebar Favorites view gathers them live with the same controls and state.
- **Pinned mini bar** — minimizing shows a compact gradient bar with an accent icon chip, title/status stack, and restore/close tiles, fixed to the horizontal centre of the top edge and re-pinned when the viewport changes. The toggle keybind minimizes an open main window to the mini bar and restores it on the next press; the mini bar's close tile hides it.

### Controls and overlays
- **Elements** — button, toggle, slider, range slider, dropdown, input, keybind, color picker, checkbox, segmented, button row, group, image, code, label, paragraph, stat, progress bar, console, divider, and section.
- **Floating panels** — pop a card out into a compact draggable HUD panel that stays visible when the main window is hidden or minimized; resize grip (220–560 px), edge/sibling snapping with tween, Z-layer focus, viewport re-clamp, maximize/restore to a full-viewport scrolled panel, grid/cascade tiling via `Window:ArrangeFloatingPanels`, dock-back button, and persisted size/position/maximized state.
- **Overlay systems** — shared z-layered overlay root for tooltips, context menus (right-click card headers / touch long-press), modal dialogs and confirms, loading overlays, a fuzzy command palette (`Ctrl+K`), a toggleable keybind overlay, and an optional watermark with FPS/time.
- **Loading modal** — compact 420×280 centred card (never a fullscreen sheet) with gradient logo tile, accent hairline, state title/status/caption, and a progress track that switches between an indeterminate sweep and real determinate progress. States: `INITIALIZING` → `LOADING` → `READY` → reveal, plus `ERROR` with retry. `KeySystem` gates run before the card; when omitted, `LoadingTitle` / `LoadingSubtitle` fall back to the standard state copy. See [Loading screen and future access verification](#loading-screen-and-future-access-verification).
- **Notifications v2** — typed toasts (`info` / `success` / `warning` / `error`) with type-tinted accent layers: gradient wash, fading top accent hairline, tinted hover border, 30×30 icon chip, gradient progress bar, and hover-washed close tile. Supports custom icons/images, determinate or indeterminate progress, update-by-`Id`, a 5-toast active cap with queueing, hover-paused timers, and a 50-entry history.
- **Live search** — the top search bar queries a precomputed lowercase index of card titles, descriptions, tab/sub-tab names, and control names + descriptions across all tabs and sub-tabs, highlights matches, expands collapsed matches and restores them afterwards, and captions each result with its `Tab › SubTab`. `Ctrl+F` / `Window:FocusSearch()` focuses the box, `Esc` clears it; `SearchShortcut = false` disables the hotkey.

### Themes, config, and lifecycle
- **Live Theme Editor v2 + 11 built-in themes** — `Default` (Sapphire), `Slate`, `Light`, `Amethyst`, `Ember`, `Emerald`, `Crimson`, `Nord`, `Mocha`, `Sunset`, and `Cream`. Includes a theme-preset dropdown, accent/background/surface/border/text pickers, transparency and corner-radius sliders, per-channel reset, JSON export/import, and saveable presets. Updates apply live to every card, border, and floating panel.
- **Config Manager** — schema-3 `Config.json` with named profiles storing flags, favorites, card layout/order, theme, floating panel positions/maximized state, collapsed cards, maximized cards, active views, and toggle keybind.
- **Clean teardown** — `Library:Destroy()` disconnects listeners, destroys floating panels, closes overlays, and cancels tweens via a per-window Maid. Every element owns a scoped Maid, so destroying a `SubTab`, `Tab`, or element releases its own connections, tweens, tooltips, and theme/flag registry entries without touching siblings.
- **Multi-window and responsiveness** — each window owns its flag state (`Window:GetFlag/SetFlag/GetFlags`; `Library.Flags` mirrors the first live window), fits the viewport with resize grips and a 320×280 minimum, collapses the sidebar to a 56 px rail below 680 px window width, and drops the card grid to one column below 300 px page width. Transient animations are tracked per `(target, channel)` so rapid interactions never stack tweens or grow the window Maid.

## Quick start

Paste into an executor with HTTP access:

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
| `Window` | `CreateTab`, `CreateTabSection`, `SelectTab`, `SelectFavorites`, `SelectSettings`, `SetSearch`, `FocusSearch`, `Resize`, `SetSize`, `GetSize`, `SetPosition`, `GetPosition`, `GetFlag`, `SetFlag`, `GetFlags`, `Show`, `Hide`, `Minimize`, `Restore`, `Toggle`, `ChangeTheme`, `Notify`, `Destroy`, `Config` (ConfigManager), `ThemeEditor`, `ArrangeFloatingPanels(mode?)`, `GetFloatingPanels`, `SetLoadingStatus`, `SetLoadingProgress`, `GetLoadingState`, `GetAccessState`, `CompleteLoading`, `FailLoading`, `RetryLoading` |
| `Window` options | `Name` (default `"Rayfield"`), `Icon` (default `"zap"`), `LoadingTitle`, `LoadingSubtitle` (optional overrides; omitted = standard state copy), `AccessConfig = { Enabled = false, Provider = nil }`, `Subtitle`, `Tags`/`Tag`, `ToggleKeybind` (default `RightShift`), `SecureMode`, `Theme`, `ConfigurationSaving = { Enabled, FolderName (default "RayfieldConfigs"), FileName (default "Config.json") }`, `KeySystem`, `KeySettings = { Key, Title, Subtitle, Note, SaveKey, FileName, GrabKeyFromSite, HttpGet }`, `Discord = { Enabled, Invite, RememberJoins }`, `SettingsTab = false` (hides the built-in Settings tab), `SidebarFilter = true` (always shows the tab filter on non-compact sidebars), `SearchShortcut = false` (disables `Ctrl+F`) |
| `TabSection` | `Show`, `Hide`, `Destroy` (`Name`, `Hidden`) |
| `Window` overlays | `SetTooltip`, `ShowContextMenu`, `CloseContextMenu`, `Dialog`, `Confirm`, `LoadingOverlay`, `RegisterCommand`, `UnregisterCommand`, `OpenCommandPalette`, `CloseCommandPalette`, `ToggleCommandPalette`, `IsCommandPaletteOpen`, `SetKeybindOverlay`, `ToggleKeybindOverlay`, `RefreshKeybindOverlay`, `SetWatermark` |
| `Tab` | `CreateSubTab`, `CreateCard`, `SetDefaultSubTabTitle`, `SelectSubTab(target, silent?)` (SubTab handle, name, or 1-based index), `Destroy`, plus every element builder |
| `SubTab` / `ModuleCard` | Every element builder; `SubTab:Destroy`; `ModuleCard:SetTitle`, `SetCollapsed`, `ToggleCollapsed`, `SetFavorite`, `SetSourceCaption`, `IsFavorite`, `IsCollapsed`, `IsFloating`, `IsMaximized`, `SetMaximized`, `ToggleMaximized`, `Maximize`, `Restore`, `PopOut`, `Dock`, `Destroy` |
| Elements | `GetValue`, `SetValue`, `SetVisible`, `SetDisabled`, `SetDescription`, `OnChanged`, `Destroy` where the element holds a value/state; `Code:GetCode`; interaction callbacks never fire on destroyed elements |
| `Window:GetFloatingPanels()` → `FloatingPanel` | `GetWidth`, `SetWidth(w, animate?)`, `SetSize(width?, height?, animate?)`, `GetPosition`, `SetPosition(x, y, animate?)`, `GetSize`, `IsMaximized`, `SetMaximized(state, animate?)`, `ToggleMaximized`, `Snap(animate?)`, `ClampToViewport(animate?)`, `Focus`, `Destroy` |
| `Window.Config` | `Save`, `Load`, `Delete`, `Rename`, `List`, `GetActive`, `GetAutoload`, `SetAutoload`, `Refresh`, `Export`, `Import` |
| `Window.ThemeEditor` | `Get` (current editor state: colors, radius, transparency), `SetColor`, `SetRadius`, `SetTransparency`, `ResetChannel`, `Export`, `Import`, `SavePreset`, `ApplyPreset`, `DeletePreset`, `ListPresets`, `Reset` |

Element builders on `Tab`, `SubTab`, and `ModuleCard`:

`CreateSection`, `CreateDivider`, `CreateLabel`, `CreateParagraph`, `CreateStat`, `CreateProgressBar`, `CreateConsole`, `CreateButton`, `CreateToggle`, `CreateSlider`, `CreateRangeSlider`, `CreateDropdown`, `CreateInput`, `CreateKeybind`, `CreateColorPicker`, `CreateCheckbox`, `CreateSegmented`, `CreateButtonRow`, `CreateGroup`, `CreateImage`, `CreateCode`.

`CreateGroup` exposes `Create<Kind>` for every element kind except `Group` itself (no unbounded nesting), so a group can hold a self-contained set of controls.

## Loading screen and future access verification

The create-time loading card is a compact, centred modal on the shared ScreenGui. Its three concerns are kept separate: the card builds the visuals, the controller owns the state machine, and the optional access stage runs a caller-supplied provider.

### States

| State | Title | Status | Notes |
|---|---|---|---|
| `initializing` | `MittensUI` | `Initializing library...` | Indeterminate sweep |
| `loading` | `Preparing your experience...` | `Loading components...` | Indeterminate sweep unless real progress is supplied |
| `ready` | `Welcome to MittensUI` | `Successfully initialized.` | Bar completes, card fades, interface reveal tween runs; state stays `ready` |
| `error` | `Unable to load` | Caller message | Retry button shown unless disabled; never auto-dismisses |

`LoadingTitle` overrides the initializing/loading title. `LoadingSubtitle` is shown as the small caption line under the status. Neither replaces the state status copy.

### Progress and status API

```lua
local Window = Library:CreateWindow({ Name = "MittensUI" })

-- Real progress only: 0..1. Out-of-range values clamp; nil restores the indeterminate sweep.
Window:SetLoadingProgress(0.35)
Window:SetLoadingStatus("Loading components...", { Title = "Preparing your experience..." })

-- Optional custom caption / tone ("normal" | "success" | "error").
Window:SetLoadingStatus("Loading modules...", { Tone = "normal", Caption = "3 of 8 modules" })

-- Jump straight to READY, show an error with retry, or retry the active failure.
Window:CompleteLoading()
Window:FailLoading("Could not reach the module host.", {
    Retry = function() print("retry pressed") end,
})
Window:RetryLoading()

local snapshot = Window:GetLoadingState()
-- { State, Title, Status, Caption, Progress, Tone, Error, Access = { Enabled, Status, Message, Attempt } }
```

Percentages are only printed after `SetLoadingProgress` receives a real number. With no measured progress the bar loops an indeterminate accent segment and shows no percent text.

### Optional access extension point (disabled by default)

Current releases are free and unrestricted: `Library.AccessConfig = { Enabled = false, Provider = nil }` and no verification runs unless a caller explicitly opts in with `AccessConfig = { Enabled = true, Provider = function(context) ... end }` on a window (or on `Library.AccessConfig` for the default). When disabled or omitted, no provider is called, no access state is entered, and no access copy is rendered.

```lua
AccessConfig = {
    Enabled = false,          -- must be literally true to run anything
    Provider = nil,           -- function(context) -> boolean | table (called only when Enabled == true)
}
```

Provider contract (architecture only — no backend, endpoint, key, or secret exists in the library):

- Receives `{ Window, Library, Attempt }`. May yield.
- Returns `true` for granted, `false` for denied, or a table `{ Status = "granted" | "denied" | "failed" | "offline", Message = "...", Retryable = true? }`.
- Thrown errors and unknown return values fail closed as `failed`.
- `denied` defaults to non-retryable; `failed` and `offline` default to retryable (`Retry verification`).
- Results arriving after a retry, destroy, or newer attempt are ignored.

Access states are presentation only — a visual state is not security enforcement. Any real policy check for a future release belongs on a server you control; never ship private keys or secrets in client source.

| Access status | Title | Default status copy | Retry by default |
|---|---|---|---|
| `verifying` | `Verifying access...` | `Checking your access...` | — |
| `granted` | `Access granted.` | `Access granted.` | — (continues to `INITIALIZING`) |
| `denied` | `Access denied.` | `Access to this experience was denied.` | No |
| `failed` | `Verification failed.` | `Access could not be verified. Please try again.` | Yes |
| `offline` | `Connection unavailable.` | `Could not reach the verification service.` | Yes |

`Window:GetAccessState()` returns `{ Enabled, Status, Message, Attempt }`.

## Repository layout

```
MittensUI.luau   built single-file library (ship this)
Example.luau     full API tour
src/             source fragments (source of truth)
Assets/          optional icon/plate pack + assets.json manifest
```

The single-file `MittensUI.luau` is generated from the ordered `src/` fragments; edit those and re-bundle rather than hand-editing the generated file. Icons resolve through `Assets/assets.json` when present, and an embedded base64 PNG pack hydrates missing icon files through `writefile` + `getcustomasset` on first use, so sidebar and header icons render even when the executor workspace has no `Assets/` folder. Rayfield/Lucide icon aliases are canonicalized before lookup.

