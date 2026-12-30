# MittensUI v3 — Oasis-Inspired Modular Architecture

Status: normative for the module-card architecture of `MittensUI.luau`.
Companion: `docs/DESIGN.md` covers colour, type, spacing, and component anatomy.
This document covers how the new surfaces are built and how they fit together.

Source layout: `src/*.luau` fragments are the source of truth. `tools/build_lib.py`
concatenates them in sorted order into the single-file `MittensUI.luau`.
`tools/compile_check.luau` (Lune) is the compile gate.

---

## 0. Overview

```
Library
 ├─ Window (per CreateWindow)
 │   ├─ _root            main panel: topbar, sidebar, page header, page host
 │   ├─ _floatLayer      sibling layer under the same ScreenGui (z 200+)
 │   ├─ _maid            every listener, tween, and instance owned by the window
 │   ├─ Tab (per CreateTab)
 │   │   ├─ _strip       sub-tab pill row (only when >1 sub-tab exists)
 │   │   └─ SubTab      named page with its own ColumnLayout
 │   │       └─ ColumnLayout
 │   │           └─ ModuleCard (title, collapse, star, pop-out, element body)
 │   ├─ _favLayout       Favorites view; adopts starred cards live
 │   ├─ _searchLayout    Search results; adopts matching cards live
 │   ├─ ConfigManager    Window.Config — named schema-3 profiles
 │   └─ ThemeEditor      Window.ThemeEditor — live channel setters + presets
 └─ Library:Destroy()    closes windows, panels, tweens, listeners, GUI
```

Three views share one page host: a tab (with sub-tabs), Favorites, and Search.
Only one is visible at a time; `Window._mode` is `"tab"`, `"favorites"`, or
`"search"`. The Settings "tab" is a reserved entry in the same page host.

---

## 1. `ColumnLayout`

File: `src/03_layout.luau`

A masonry grid over one `ScrollingFrame`. Each page (every `SubTab`,
`_favLayout`, `_searchLayout`) owns one instance.

State:
- `cols[1..3]` — ordered `ModuleCard` lists per column.
- `colCount` — live 2 or 3.
- `layer` — positioned parent for cards and placeholders.
- `indicator` — 2 px accent hairline shown while dragging.
- `_tweens[target]` — per-target tween bookkeeping; a new placement cancels
  the previous tween before starting the next.
- `_order` — cards in creation order, used by the height-aware auto pack.
- `_userArranged` — set by drag, `MoveCard`, or `ApplyLayout`; locks the
  layout so auto packing never overrides a manual or saved arrangement.
- `_autoPackToken` — cancels a pending auto-pack when the layout is touched.

Geometry (`ColumnLayout:_metrics`, Oasis parity — see `docs/OASIS_PARITY.md`):
- Two columns always: x = 0 and x = 50% + 5, each width `0.5, -5` with 10 px
  between. `COLUMN_3_MIN_WIDTH = 1e9` disables the third column and
  `COLUMN_1_MAX_WIDTH = 0` disables the automatic one-column break; the grid
  drops to one column only when the page width is under 300 px.
- `CARD_GAP = 10`, `CARD_HEADER_HEIGHT = 38`, `CARD_PAD_X = 12`,
  `CARD_PAD_BOTTOM = 12`, `CARD_PLACEHOLDER_HEIGHT = 44`. Column padding is
  1/6/14/1 (top/right/bottom/left).
- Untouched layouts place cards greedily by measured height (`_assignColumns`);
  because body heights arrive one frame after `AddCard`, `_scheduleAutoPack`
  re-packs once at 60 ms on the live heights (Settings: Theme Editor 1007 px
  left, Configuration + Interface 1078 px right instead of a 1366 px canvas).
- Any drag, `MoveCard`, or `ApplyLayout` marks the layout user-arranged; from
  then on column switches (`_rebalance`) flatten column-major and redeal
  round-robin so reading order survives a 2↔3 transition.
- Card height is measured live from the card body (`card:_layoutHeight()`),
  so collapse, element add/remove, and wrapped labels relayout correctly.

Key methods:
- `Relayout(animate, dragged?)` — walks each column top-down, positions
  floating placeholders and visible cards, updates `CanvasSize`.
- `ScheduleRelayout()` — deferred, coalesced relayout (used by content
  changes such as text wrap or element add).
- `AddCard` / `RemoveCard` / `InsertCard` / `MoveCard` — structural edits;
  `MoveCard` is the same path drag-and-drop ends on.
- `_scheduleAutoPack` / `_autoPack` — one-shot measured-height packing for
  untouched layouts; skipped after drag, `MoveCard`, or `ApplyLayout`.
- `DropTarget(px, py)` — nearest column centre + insertion index + hairline Y.
- `ShowIndicator` / `HideIndicator` — drag feedback.
- `ApplyLayout(cols)` — restores ordered card IDs per column; cards not in
  the snapshot are appended to the shortest column; unknown IDs are ignored.
- `Snapshot()` — ordered card IDs per column, the persisted layout format.

Drag flow (header drag on `ModuleCard`): the card is lifted out of its column,
placed under the pointer with a raised ZIndex, the drop hairline follows the
nearest insertion gap, and on release `MoveCard` inserts it and tweens every
affected card to its new slot with `EASE_MOTION` (Quint Out, 0.20 s). A
cancelled drag returns the card to its origin slot. Drag is enabled only when
the card is in a home tab/sub-tab layout; cards adopted by Favorites or
Search are not draggable there.

`Relayout` skips cards whose `_viewLayout ~= self`, so a card adopted by
Favorites is invisible to its home layout until released. Every home layout
keeps its own `cols` array untouched while the card is away.

---

## 2. `ModuleCard`

File: `src/03_layout.luau` (class), element factories in `src/04_elements.luau`

A self-contained card: header bar + auto-height body of element rows.

Header (38 px):
- Title label (`SetTitle`).
- Optional collapse arrow (`SetCollapsed`, `ToggleCollapsed`, `IsCollapsed`).
  Collapse tweens the frame height to `CARD_HEADER_HEIGHT` with
  `EASE_COLLAPSE` (Quart Out, 0.20 s), hides the body, and relayouts the
  owning column. Expand reverses it, then schedules a relayout once the body
  height is measurable.
- Favorite star (`SetFavorite`, `IsFavorite`) — paints accent when active and
  emits `Window:_onFavoriteChanged(card)`.
- Pop-out button (`PopOut`, `Dock`, `IsFloating`) — detaches the card into a
  `FloatingPanel` (see §5).

Body and sizing:
- Element builders are attached to the card by the shared `ELEMENT_KINDS`
  loop (`CreateSection`, `CreateDivider`, `CreateLabel`, `CreateParagraph`,
  `CreateStat`, `CreateProgressBar`, `CreateConsole`, `CreateButton`,
  `CreateToggle`, `CreateSlider`, `CreateDropdown`, `CreateInput`,
  `CreateKeybind`, `CreateColorPicker`). Every element created on a card
  calls `card:_onElementAdded`, which schedules a relayout.
- `_bodyHeight` is tracked from body `AbsoluteSize.Y`; `_layoutHeight()`
  returns header + body (or header only when collapsed).

Identity:
- `card.ID` is `<tabId>/<subId>:<slug>` (e.g. `main/alpha:core-controls`),
  stable across sessions and unique within the window. Config layout,
  favorites, floating positions, and collapsed state are all keyed by `ID`.

Lifecycle:
- `Destroy()` disconnects listeners via the window maid, removes the card
  from its layout, destroys its placeholder, frame, and any floating panel.

---

## 3. `SubTab` and `Tab`

File: `src/03_layout.luau`

`Tab` is the sidebar navigation entry; it owns:
- `_subs` — ordered `SubTab` list.
- `_defaultSub` — implicit "General" sub-tab created lazily when a legacy
  `Tab:Create<Element>` or `Tab:CreateCard` call needs a page.
- `_strip` — horizontal pill row shown under the page header once a tab has
  more than one sub-tab (`SUBTAB_HEIGHT = 44`).
- `_activeSub`, `_pageHost` — currently visible sub-tab.

`SubTab` is a named page with its own `ColumnLayout`:
- `SubTab.new(win, tab, name, icon)` builds the scroll frame, layer, and
  layout, hidden by default.
- `SubTab:CreateCard(title, opts)` creates a `ModuleCard` in its layout.
- `SubTab:Create<Element>` places the element on the sub-tab's default card
  so the legacy positional API keeps working inside nested pages.

Tab methods:
- `CreateSubTab(name, icon)` — appends a sub-tab, builds its pill, refreshes
  the strip, and keeps the current page visible when a sub-tab is already
  active. The first sub-tab becomes active immediately.
- `CreateCard(title, opts)` — creates a card on the current/default sub-tab.
- `SetDefaultSubTabTitle(title)` — renames the implicit default sub-tab.
- `_selectSub(sub, instant?)` — swaps the visible page with a short fade
  (`MOTION.SubTabFade = 0.15 s`), repaints pill states, updates the header.
- Pill states: active = accent fill + `OnAccent` bold text; idle = transparent
  with hover wash (`MOTION.Hover = 0.08 s`).

Legacy compatibility: every `Tab:Create<Element>` call lands on the default
card of the default sub-tab, so existing scripts render identically without
calling any new API.

---

## 4. Favorites and Search adoption

File: `src/06_api.luau`

Both views reuse real cards instead of cloning controls, so live state stays
in sync everywhere.

Adoption:
- `_adoptInto(card, layout)` — refuses destroyed/floating cards, removes the
  card from any previous adopted layout, sets `card._adoptedBy = layout` and
  `card._viewLayout = layout`, reparents the frame and placeholder to the
  target layout's layer, and inserts the card into the layout's shortest
  column.
- `_releaseAdoption()` — walks `_favLayout` and `_searchLayout`, clears the
  card's `_adoptedBy`, restores `_viewLayout` to its home layout, reparents
  frame and placeholder home, and clears the adopted layout's columns.
- Home layouts skip adopted cards during relayout (`card._viewLayout ~= self`),
  so the home `cols` arrays remain intact and the card returns to its saved
  slot when released.

Favorites:
- The sidebar Favorites button calls `Window:SelectFavorites()`.
- `_rebuildFavorites()` adopts every starred card across all tabs and
  sub-tabs into `_favLayout`, hides home pages, shows the favorites scroll,
  and relayouts.
- `_onFavoriteChanged(card)` fires on `SetFavorite`: while in Favorites view
  the card is adopted or released immediately; outside it, only the sidebar
  badge/list is refreshed.
- Unstarring from Favorites releases the card home and removes it from
  `_favLayout`. Re-starring in the same view re-adopts it.
- Favorites cards keep live controls, pop-out, collapse, and star state.

Search:
- The topbar search box and `Window:SetSearch(query)` funnel into
  `_queueSearch` (debounced `SEARCH_DEBOUNCE = 0.05 s`).
- `_applySearch(query)` scores cards by title, sub-tab, tab, and element
  names/flags; matching cards are adopted into `_searchLayout`, and matching
  elements get an accent highlight stroke via `_setElementHighlight`.
- Empty query while not in search mode is ignored — this prevents deferred
  `TextChanged` signals from clearing the box from tearing down Favorites or
  tab views. `_clearSearchBox()` bumps `_searchToken` before clearing.
- Clearing search releases adopted cards home, clears highlights, and
  restores the active tab/sub-tab view. The tab caption shows the result
  count while searching.

---

## 5. `FloatingPanel`

File: `src/03_layout.luau`

A draggable HUD panel that hosts a detached `ModuleCard`:
- Lives in `win._floatLayer`, a sibling of `win._root` under the same
  ScreenGui, not inside the main window. `Window:Hide()`, `Minimize()`, and
  `Restore()` only touch `_root`/minibar, so floating panels remain visible
  while the main window is closed or minimized.
- Dimensions (Stage 4E): default `FLOAT_WIDTH = 288`, resizable between
  `FLOAT_MIN_WIDTH = 220` and `FLOAT_MAX_WIDTH = 560` via the bottom-right
  14 px grip, `FLOAT_HEADER_HEIGHT = 32`, `FLOAT_PAD = 6`. Height follows the
  card body: `32 + 6 + bodyHeight + 6`, clamped to the viewport bottom;
  animated with `EASE_COLLAPSE`.
- Header: card title + dock button. Drag on the header moves the panel;
  pointer delta is applied to the offset position and clamped to the
  viewport. On release the panel snaps (within `FLOAT_SNAP_DIST = 14`) to
  screen margins (`FLOAT_EDGE = 8`), sibling panel edges, or flush positions
  beside a sibling, tweened with `EASE_SNAP` (`MOTION.Snap`, Quart Out).
- Layer management: `Focus()` raises the panel above siblings (`win._floatZ`
  starts at 200 and increments on any press); when `_floatZ` passes 4000 the
  whole stack is renumbered to 201..N so ZIndex stays bounded.
- Viewport changes: the first panel binds a single `Camera.ViewportSize`
  listener on the window maid that calls `ClampToViewport` on every open
  panel (width clamped to the viewport, position pulled back on screen).
- Public API: `GetWidth`, `SetWidth(width, animate?)`, `GetPosition`,
  `SetPosition(x, y, animate?)`, `GetSize`, `Snap(animate?)`,
  `ClampToViewport(animate?)`, `Focus()`, `Destroy()`. `Window:GetFloatingPanels()`
  returns live panels keyed by card ID. `FloatingPanel:Destroy()` (non-silent)
  docks its card first; `ModuleCard:SetFloating(false)` nulls `_panel` before
  the silent teardown so no recursion occurs.
- Persistence: `win._floatingPos[card.ID]` stores `{ X, Y, W }`; snapshots
  carry `W` too and `Window:_applySnapshotLayout` restores position and width
  (or re-spawns the panel with `SetFloating(true, { X, Y, W })`).
- The detached card hides its own header (`_header.Visible = false`), pins
  its body to the top of the card frame, makes the card frame transparent
  with its stroke disabled, and sizes the frame to the body only. The home
  layout shows a 44 px placeholder in the card's slot.

`ModuleCard:SetFloating(state, storedPos?)`:
- `true` — creates `FloatingPanel.new(win, card, storedPos)`, hides the card
  header, shows the placeholder, relayouts home.
- `false` — destroys the panel, restores card header/body/frame stroke and
  opacity, reparents the card home, hides the placeholder, relayouts.
- The panel stores its position in `win._floatingPos[card.ID]` so config
  snapshots can persist it.

Teardown ordering: `FloatingPanel:Destroy` reparents the card frame to
`win._floatLayer` before destroying the panel frame. Destroying a Roblox
container locks the `Parent` of every descendant; reparenting first keeps the
card movable so Dock and `Library:Destroy` work cleanly.

---

## 6. `ThemeEditor`

Files: `src/06_api.luau` (window glue), `src/01b_library_core.luau`
(theme state), `src/05f_settings.luau` (Settings UI)

State lives on the Library (`Theme` machinery), not on individual windows:
- `Library._theme` is the resolved theme table; `_themeIsCustom` flags
  customization; `_themeName` tracks the base.
- `Library:SetThemeOverrides(patch)` merges overrides, recomputes derived
  tokens, and calls `_refreshTheme()` → `_syncThemeWindows()` → every window's
  `_syncThemeUI()`. All bound UI properties update live, including cards,
  borders, and floating panels.
- `Library:GetThemeState()` returns `{ Base, Overrides }`;
  `Library:ResetTheme()` clears overrides.
- `Library:SaveThemePreset(name)`, `ApplyThemePreset(name)`,
  `DeleteThemePreset(name)`, `ListThemePresets()` — named presets stored in
  `Config.json` under `Presets`.

Channels (`Window:_setThemeChannel(channel, value)`):
- `Accent` → `Accent` and `AccentAlt`.
- `Background` → `Background` and `BackgroundAlt`.
- `Surface` → `Surface`, plus derived `Elevated`, `Interactive`, `Input`.
- `Border` → `Stroke`.
- `Text` → `Text` and derived `SubText`.
- `Transparency` → `WindowTransparency` clamped 0–0.6.
- `Radius` → `Radius` clamped 2–18; `Window:_applyRadius()` rescales every
  registered corner (`self._corners`) from its base radius.

`Window.ThemeEditor` programmatic surface:
- `Get() -> { Base, Overrides }`
- `SetColor(channel, Color3)` — channel names above (`Accent`, `Background`,
  `Surface`, `Border`, `Text`).
- `SetTransparency(number)`, `SetRadius(number)`
- `SavePreset(name) -> boolean`, `ApplyPreset(name) -> boolean`,
  `DeletePreset(name) -> boolean`, `ListPresets() -> { string }`
- `Reset()`

Settings UI wiring (`src/05f_settings.luau`):
- Theme dropdown (built-ins + saved presets + `Custom` when overridden).
- Five colour pickers (accent, background, surface, border, text) call
  `win:_setThemeChannel`.
- Transparency and corner radius sliders call `win:_setThemeChannel`.
- Preset name input with Save / Apply / Delete / Reset actions.
- `_syncThemeUI()` writes current values back into the controls through
  element `_silentSet(rawValue)` hooks. Those hooks are dot-call (one raw
  value, no `self`); config apply and UI sync both pass exactly one argument,
  so callbacks never fire during a sync.

---

## 7. `ConfigManager`

Files: `src/02_config.luau` (store/profiles), `src/06_api.luau` (snapshots)

One atomic `Config.json` holds every profile and every theme preset:

```json
{
  "SchemaVersion": 3,
  "Active": "pvp",
  "Autoload": "pvp",
  "Profiles": {
    "pvp": {
      "Flags": { "aim_enabled": true },
      "Theme": { "Base": "Default", "Overrides": { "Accent": { "__type": "Color3", "R": 1, "G": 0.5, "B": 0.2 } } },
      "Layout": {
        "main/alpha": [
          ["main/alpha:core-controls", "main/alpha:cosmetic"],
          ["main/alpha:telemetry", "main/alpha:compact"],
          []
        ]
      },
      "Favorites": ["main/alpha:core-controls", "main/alpha:telemetry"],
      "Floating": { "main/alpha:core-controls": { "X": 320, "Y": 140 } },
      "Collapsed": { "main/alpha:core-controls": false },
      "Subtabs": { "main": "alpha" },
      "ActiveTab": "main",
      "ToggleKeybind": "RightShift"
    }
  },
  "Presets": {
    "Sunset": { "Base": "Default", "Overrides": { } }
  }
}
```

Notes on the shape:
- `Layout` keys are sub-tab IDs (e.g. `main/alpha`); each value is the
  `Snapshot()` array of ordered card IDs per column.
- `Favorites` is an array of card IDs. `Floating` maps card ID to panel offset
  position. `Collapsed` maps card ID to `true` for collapsed cards only.
- `Color3` values encode as `{ __type = "Color3", R, G, B }`; enums encode by
  name; nested tables/strings/numbers/booleans pass through.

Store behavior:
- `CONFIG_SCHEMA_VERSION = 3`. Missing/unreadable files yield an empty store.
- Corrupt JSON is moved aside to `<file>.corrupt` (rename, or copy + delete
  where rename is unavailable) and defaults are restored with a warning.
- Schema v1/v2 flat files (`Flags` + `Theme` string) migrate into a `default`
  profile on first read. Newer schema versions load known fields with a
  warning.
- Writes go through `writeFileAtomic` (unique temp file + rename). Without a
  file API the JSON string is kept in `_memoryConfig`.
- Profile names are trimmed, control characters stripped, capped at 32 chars.
- Default path: `<FolderName>/<FileName>` from the window's
  `ConfigurationSaving` options, `.json` appended if missing.

Snapshot capture (`Library:_takeSnapshot(win)`):
`Flags` (serialized), `Theme` (`GetThemeState()`), `Layout`
(`win:_snapshotLayout()`), `Favorites` (`win:_snapshotFavorites()`),
`Floating` (`win:_snapshotFloating()`), `Collapsed`
(`win:_snapshotCollapsed()`), `Subtabs`, `ActiveTab`, `ToggleKeybind`.

Apply (`Library:_applySnapshot(snapshot, win)`):
- Applies theme state, flags via element `_silentSet` (no callbacks), layout
  via `ColumnLayout:ApplyLayout`, favorites via `SetFavorite` + rebuild,
  floating panels via `ModuleCard:SetFloating(true, pos)` / `Dock()` for
  cards not floating in the snapshot, collapsed state via `SetCollapsed`,
  active sub-tab and tab, and toggle keybind name.
- Suspends debounced saves while applying (`_loadingConfig`).

Auto-save: `Library:_scheduleSave()` bumps `_saveToken` and schedules a
1.2 s delayed write; any newer change invalidates the older token. Disabled,
loading, or destroyed states skip scheduling. The active profile (or
`"default"`) is written and the Settings config UI syncs on completion.

`Window.Config` (`ConfigManager`) surface:
- `Save(name?) -> boolean, string` — snapshot the first live window and write
  the named profile; sets it active. Without a name, uses the field text.
- `Load(name) -> boolean, string` — apply a stored profile to the window.
- `Delete(name) -> boolean, string` — removes a profile; clears active /
  autoload if they pointed to it.
- `Rename(old, new) -> boolean, string` — rejects missing sources and
  duplicate targets; updates active / autoload pointers.
- `List() -> { string }`, `GetActive()`, `GetAutoload()`,
  `SetAutoload(name) -> boolean, string`
- `Export(name) -> string?` / `Import(name, json) -> boolean, string`
- `Refresh()` — re-reads the store from disk.

`Library` compatibility wrappers: `SaveConfiguration(silent?)`,
`LoadConfiguration(silent?)`, `SaveProfile(name)`, `LoadProfile(name)`,
`DeleteProfile(name)`, `RenameProfile(old, new)`, `ListProfiles()`,
`SetAutoloadProfile(name)`, `GetAutoloadProfile()`, `GetActiveProfile()`,
`ExportProfile(name)`, `ImportProfile(name, json)`.

Settings Configuration card (`src/05f_settings.luau`): profile dropdown,
profile name input, Save / Load / Delete / Rename buttons, autoload toggle,
autosave toggle (disables auto-save and persists immediately), and a status
label (`Active: … · Autoload: … · Auto-save: …`) refreshed by
`_syncConfigUI()`.

---

## 8. Lifecycle and cleanup

- Every window owns `win._maid`. Signal connections, tweens, and created
  instances that must be torn down are attached to it.
- Window-level teardown (`Window:Destroy`) docks/destroys floating panels,
  destroys every card, layout, tab, and sub-tab, then destroys the window's
  GUI containers.
- `Library:Destroy()` sets `Destroyed`, bumps `_saveToken` to cancel pending
  autosaves, destroys every window through `_destroyWindow`, clears
  `_windows`, `_elementsByFlag`, and `Flags`, and tears down the shared
  ScreenGui.
- Floating panel teardown reparents the card out before destroying the panel
  container so Roblox's Parent lock never strands the card.

Motion constants are centralised in `src/01a_services_themes.luau` (`MOTION`,
`EASE_MOTION`, `EASE_SNAP`, `EASE_COLLAPSE`); all layout and float motion
uses Quint/Quart Out between 0.14 s and 0.22 s.

### 8.1 Overlay layer and notifications v2 (Stage 4B)

- `Library:_ensureOverlay()` builds a single `OverlayRoot` above the window GUI
  and z-layered `Frame` buckets for tooltip, keybinds, menu, modal, palette and
  tooltip surfaces (`OVERLAY.Layers`). Pointer position is tracked once in the
  shared GUI maid.
- Tooltips, context menus, dialogs/confirms, loading overlays, the command
  palette, keybind overlay, and watermark live in
  `src/04c_overlays_stage4b.luau`. Every transient surface binds theme updates
  to its own `Maid` via `Library:_bindTo` / `Window:_cornerIn` so repeated
  open/close cycles leave no stale theme listeners.
- Card headers open the built-in context menu on right-click or touch
  long-press (Favorite, Collapse, Pop-out/Dock, Copy ID); `Window:ShowContextMenu`
  accepts custom items and separators.
- Command palette entries come from the window's tabs plus `RegisterCommand`
  callbacks; fuzzy scoring ranks name matches above description matches.
- Keybind overlay collects live `Keybind` elements, refreshes on key change,
  and persists its on/off state through snapshot `Ui.KeybindOverlay`.
- Dialog and confirm buttons stack in `_modalZ`; Escape/Enter are wired to each
  dialog and scrim clicks dismiss when allowed. `Window:_closeOverlays()` runs
  during destroy.
- Notifications v2 in `src/01d_gui_notifications.luau`: `_notifActive` (cap 5),
  `_notifQueue`, `_notifById` for in-place updates, `_notifHistory` ring buffer
  (cap 50), type→theme styling, determinate/indeterminate progress, and
  hover-paused timers. `Library:Destroy` clears all four state tables.

### 8.2 Navigation, sub-tab pills and search index (Stage 4C)

- **Pill strip** (`src/03_layout.luau` `Tab:_makePill` / `Tab:_selectSub`):
  each pill is a `TextButton` with `AutomaticSize.X`, a `UIListLayout`
  (horizontal, 6 px gap), 13 px side padding, optional 12 px icon and an
  auto-width `TextLabel`. `_paintPill(animate)` tweens `BackgroundColor3` and
  `BackgroundTransparency` with `MOTION.SubTabFade`; `_selectSub` assigns
  `_activeSub` first so repaint order is deterministic. Pointer drag is handled
  by one `UserInputService` pair per window in `Window:_ensurePillDrag`; a
  moved drag stamps `tab._pillDragMoved` and suppresses the following click for
  0.3 s. The strip scrolls horizontally (`ScrollingDirection.X`).
- **Sidebar filter and sections** (`src/05a_window.luau`, `src/06_api.luau`):
  `TabFilter` TextBox at the top of the sidebar; `_refreshSidebarFilter` shows it
  when `SidebarFilter = true` or user tabs exceed 6. The Oasis layout in `05a`
  (`_layoutSidebarList`) places the list at y=0 with height `(1,0,1,-94)` for the
  94 px sidebar bottom block (Settings slot + user card), shifts it to y=40 with
  height `(1,0,1,-134)` while the filter is visible, and hides the filter in
  compact mode (list at y=34, height `(1,0,1,-118)`), so `SidebarFilter = true`
  only takes effect on non-compact sidebars. `_applySidebarFilter` hides non-matching tab buttons
  (case-insensitive, tab + sub-tab names) and section captions, with the
  Settings tab always visible. `Window:CreateTabSection(name)` returns a handle
  with `Show`/`Hide`/`Destroy`; tabs created after it carry `tab._section`.
- **Sliding indicator** (`Window:_updateNavIndicator`): 3×16 accent bar in the
  sidebar. `AbsolutePosition` is scaled-screen pixels while `Position` offsets
  are pre-scale, so the target row centre is divided by the sidebar's measured
  scale factor before tweening; a one-frame `task.spawn` re-measure lands the
  bar exactly after a view switch.
- **Search index** (`_invalidateSearchIndex` / `_buildSearchIndex` /
  `_getSearchIndex`): lazily built lowercase corpus per card containing title,
  description, tab name, sub-tab name, and each live control's name and
  description. Element registration, `SetDescription`, `Destroy`, and card
  create/destroy invalidate it. `_applySearch` matches
  against the corpus, adopts hits into `_searchLayout`, expands collapsed hits
  (`_searchExpanded` map) and restores them via `_restoreSearchExpanded` when
  they drop out or search closes. `_adoptInto` sets the card's `SourceCaption`
  (`Tab › SubTab`) only while adopted by the search layout; `_releaseAdoption`
  clears it.
- **Shortcuts** (`src/04c_overlays_stage4b.luau` `_initOverlayShortcuts`):
  `Ctrl+K` toggles the command palette, `Ctrl+F` calls `Window:FocusSearch()`
  unless `SearchShortcut = false`, and `Esc` while the search box is focused
  clears the query, releases focus, and exits search.
- **Destroy**: `Library._destroyed` and `Library.Destroyed` are both set;
  window destroy restores search state, clears pill-drag references, and the
  shared `win._maid` disconnects the pill-drag listeners.

### 8.3 Theme Editor v2 and config JSON UI (Stage 4D)

- **Channel reset** (`Library:ResetThemeChannel`, `src/01b_library_core.luau`):
  `THEME_CHANNEL_KEYS` maps editor channels to override families. Reset deletes
  only that family's keys, recomputes the theme, refreshes bindings, and syncs
  windows; a channel with no override returns `false` and changes nothing.
  `Stroke` and `WindowTransparency` are accepted as aliases.
- **Theme JSON** (`Library:ExportTheme` / `ImportTheme`): export encodes
  `GetThemeState()` (`Base` + `Overrides`); import trims, rejects empty input,
  invalid JSON, and objects with neither `Overrides` table nor `Base` string,
  then applies through `ApplyThemeState` (which validates every key and clamps
  numbers). `Window.ThemeEditor` exposes `ResetChannel`, `Export`, `Import`.
- **Settings UI** (`src/05f_settings.luau`): "Reset Channel" dropdown + "Reset
  Selected Channel" button (selection stored in `win._themeResetChannel`),
  `Theme JSON` input with `Export Theme` (fills input, guarded clipboard copy)
  and `Import Theme` buttons, and `Config JSON` input with `Export Config`
  (uses `ConfigManager:Export`, fills input) and `Import Config` (uses
  `ConfigManager:Import` under the typed name or selected profile).
- **Bug fix**: `Library:ImportProfile` called `self._writeConfigFile()` as a dot
  call, crashing on import because `self` was nil inside the method; changed to
  `self:_writeConfigFile()`.

### 8.4 Floating panels v2 (Stage 4E)

- Constants in `src/01a_services_themes.luau`: `FLOAT_MIN_WIDTH = 220`,
  `FLOAT_MAX_WIDTH = 560`, `FLOAT_GRIP = 14`, `FLOAT_SNAP_DIST = 14`,
  `FLOAT_EDGE = 8`.
- `src/03_layout.luau`: FloatingPanel section rewritten around a `_width`
  field; added resize grip (drag changes width, height re-syncs), header drag
  with release snap (`_snapTarget` checks screen margins, sibling edges,
  flush-beside and abutting positions on both axes), `_setZ` + stack
  renumbering in `Focus()`, viewport listener (`win._floatViewportBound`
  once per window), and the public panel API listed in §5.
- `src/06_api.luau`: `_snapshotFloating` includes `W`;
  `_applySnapshotLayout` applies `W` via `SetWidth(w, false)` /
  `SetPosition(x, y, false)` or re-spawns with `W`; added
  `Window:GetFloatingPanels()`.
- `src/03_layout.luau` (`ModuleCard:SetFloating(false)`): takes the panel
  reference and clears `self._panel` before silent destruction;
  `FloatingPanel:Destroy()` without `silent` routes through
  `card:SetFloating(false)` so calling Destroy on a panel docks its card.

### 8.5 Performance, reliability and responsiveness (Stages 5A–5C)

- **5A — pointer controller and scroll locks (`src/01b_library_core.luau`).**
  One shared `PointerController` per window installs a single
  `InputChanged` / `InputEnded` pair; drag surfaces (cards, sliders, range
  sliders, panels, resize grips, pill strip) register only for the duration
  of a press through `win._pointer`. On touch, the nearest ancestor
  `ScrollingFrame` is locked with a ref count while a drag is active so the
  page does not scroll under the control.
- **5B — responsive chrome and viewport fit (`src/05a_window.luau`,
  `src/05c_minibar.luau`, `src/03_layout.luau`, `src/06_api.luau`).**
  `win:_viewportSize()`, `win:_applyResponsive()` and `win:_fitToViewport(center?)`
  size the window to the viewport (margins, minimum 320×280), switch the
  sidebar to a 56 px compact rail below `COMPACT_WIDTH = 680` (rows stay 30 px,
  labels hide, icons centre at x 10.5; the user card stays visible with the
  avatar at x 4 and name/handle hidden), keep the Oasis two-column grid
  (`COLUMN_1_MAX_WIDTH = 0`, `COLUMN_3_MIN_WIDTH = 1e9`; one column only below
  300 px page width), and bind `workspace.CurrentCamera.ViewportSize`
  plus `CurrentCamera` changes once per window. Resize grips on the right,
  bottom and corner edges drive `Window:Resize` / `SetSize`; `SetPosition`,
  `GetSize` and `GetPosition` complete the window geometry API.
- **5C — per-window flags (R9).** Every window owns `win._flags` and
  `win._elementsByFlag`. `Library:_setFlag` / `_registerFlag` /
  `_unregisterFlag` write the window table and mirror to `Library.Flags` /
  `_elementsByFlag` only while the window is the first live window; destroying
  the primary window runs `Library:_reprimaryWindow()` to rebuild the mirrors
  from the next window. `Window:GetFlag/SetFlag/GetFlags` expose the scoped
  state. Snapshots read the window's own flags and `_applySnapshot` looks up
  the window registry first.
- **5C — tracked tween manager (R7).** `Library:_tween(target, channel, info, goals)`
  keeps one tween per `(target, channel)` in a weak-keyed table, cancels the
  previous tween on that channel, and `Library:_cancelTween` / `_sweepTweens`
  clear channels or every tween under a torn-down root. Element and layout
  transitions (sub-tab page, floating pop-in, nav indicator, toggle, slider,
  checkbox, range, segmented, button scale, nav pill) route through it so
  transient animations never accumulate in `win._maid`.
- **5C — config sanitization.** `sanitizeSnapshot` in `src/02_config.luau`
  runs on config-store load, `ImportProfile`, and `_applySnapshot`: unknown
  keys are dropped, theme bases and color/number overrides are allowlisted and
  clamped, layout columns are capped and compacted, floating positions and
  widths are clamped, favorites/subtabs/keybind are bounded, and a snapshot
  with no recognizable section is rejected.
- **5C — teardown contract (R12).** `Library:Destroy(full?)` keeps preferences
  by default (theme overrides, presets, named profiles, config cache) so a
  new window reuses them; `Destroy(true)` clears profiles, autoload, theme
  presets, overrides, and config back to defaults. `Library:Reset()` performs
  the full teardown and re-arms the library so `CreateWindow` can be called
  immediately.

---

## 9. Verification log

Gate: `lune run tools/compile_check.luau -- MittensUI.luau Example.luau` →
`all 2 file(s) compiled clean`.

Live client checks (executor, place 126884695634066, TestHarness script):

| Area | Result |
|---|---|
| Sub-tabs | Created `Alpha` / `Beta` under `Main`; pill strip switches pages; new sub-tab does not steal focus |
| Multi-column grid | 2 columns default, 3 columns at wide width; masonry heights from live card sizes |
| Card header | Collapse tween 369 → 38 px, expand restores; title/star/pop-out present |
| Drag & reorder | `MoveCard` moves between columns; `Snapshot` reflects order; `ApplyLayout` restores by ID; `DropTarget` + indicator geometry verified |
| Favorites | Starred cards adopted (2 cards → cols 1,1,0); unstar releases home; re-star re-adopts; returning to tab releases all home |
| Floating panel | `PopOut` creates 288 px panel, header hidden on card, card reparented to panel body; stays visible with main window hidden; `Dock` restores header/body/stroke/placeholder |
| Theme editor | `SetColor` / `SetRadius` / `SetTransparency` update both overrides and `_themeUI` controls; `SavePreset` / `ApplyPreset` / `Reset` round-trip |
| Config manager | Save/Load round-trips flags, favorites, theme, layout, collapsed state; Rename, bad-rename rejection, Autoload, Delete verified; float position restored after load |
| Auto-save | Debounced write 1.2 s after a toggle change; file contains the new flag value |
| Destroy | `Library:Destroy()` removes ScreenGui, floating panel, and window references; `Destroyed = true` |

Stage 3 + 4A live harness (Stage 3: 84 pass / 0 fail; Stage 4A: 75 pass / 0
fail): uniform lifecycle setters, keybind combos, dropdown filter, slider
editor, color picker hex, console levels, plus Checkbox / RangeSlider /
Segmented / ButtonRow / Group / Image / Code creation, Set/Get, Destroy,
search marking, and snapshot round-trip.

Stage 4B live harness (`MittensStage4BTest.luau`, 89 pass / 0 fail):

| Area | Result |
|---|---|
| Overlay layers | `OverlayRoot` + tooltip / menu / modal / palette / keybind buckets created on demand |
| Tooltips | delayed + immediate show, measured width, theme follow, handle `Remove` |
| Context menus | custom rows + separators, callbacks fire and close, empty returns nil, card menu has 4 rows and toggles Favorite |
| Dialogs / Confirm | input value, SetTitle/SetContent/SetValue, confirm/cancel callbacks, confirm cancel returns `false`, Close |
| Loading overlay | SetTitle/SetText/SetProgress (number, indeterminate, nil), Close clears handle |
| Command palette | Register/Unregister, fuzzy find, execute runs callback + closes, live text filtering, built-in entries |
| Keybind overlay | collects live keybinds, rows + count, snapshot `Ui.KeybindOverlay` round-trip, settings toggle synced |
| Watermark | corner anchoring (anchor + offset), text/subtext/FPS/time, resize on subtext, string form, replace/close |
| Notifications v2 | typed styling, history record/cap/clear, update-by-Id keeps one history entry, progress numeric/indeterminate/false, live SetType, actions dismiss, queue cap 5 + pump, queued Dismiss, `DismissAllNotifications`, legacy string notify |
| Destroy cleanup | keybind overlay, palette, dialogs, loading, watermark, context menu, active notifications all closed; GUI stale check false |

Stage 4C live harness (`MittensStage4CTest.luau`, 79 pass / 0 fail):

| Area | Result |
|---|---|
| Sub-tab pills | icon present when supplied, omitted otherwise, label text, horizontal layout, AutoSize X; strip visible for multiple subs, hidden for one, X scrolling |
| Active pill | first sub painted accent/OnAccent, switching subs tweens active/inactive fills and label colours, theme change repaints pills |
| Sidebar filter | filter auto-shows past 6 user tabs and shifts the list to y=40 (height `(1,0,1,-134)`); narrows by tab and sub-tab name; clearing restores y=0 / `(1,0,1,-94)`; `SidebarFilter = true` forces it on a small window |
| Tab sections | caption uppercased, following tabs tagged, LayoutOrder precedes tab rows, `Hide`/`Show`, captions hidden while filtering |
| Search index | invalidation on `SetDescription`, one entry per card, corpus includes title/description/tab/sub/control text, cached after first search |
| Search results | matches element description, card description, cross-tab control, sub-tab name; empty state; source captions `Tab › SubTab`; collapsed hit expanded then restored; highlight cleared on exit |
| Nav indicator | visible on active tab, centred on the active row (±1.5 px), moves on tab switch, hidden during search |
| Focus + destroy | `FocusSearch` captures focus, `_clearSearchBox` empties text, `Library:Destroy` sets `Destroyed` and leaves no stale GUI |
| Large fixture | 120 cards / 240 controls: index build 1.2 ms, single search 1.4 ms, broad 120-match search 50.5 ms |

Stage 4D live harness (`MittensStage4DTest.luau`, 44 pass / 0 fail):

| Area | Result |
|---|---|
| ThemeEditor API | `ResetChannel`, `Export`, `Import` exposed on `Window.ThemeEditor`; library-level `ResetThemeChannel`, `ExportTheme`, `ImportTheme` present |
| Channel reset | override applied → reset returns true and base colour restored; second reset returns false; resetting Surface clears its tiers and keeps Border/Radius; Radius alias resets radius; Stroke alias clears border; unknown channel false |
| Theme JSON | export JSON contains `Base` + `Overrides`; malformed, empty, and Base/Overrides-less JSON rejected; reset then import restores accent, radius, transparency; importing `{"Base":"Slate","Overrides":{}}` switches palette and re-export reports Slate |
| Settings UI | reset-channel dropdown and theme/config JSON inputs created; dropdown `Set("Border")` updates `win._themeResetChannel` and resets that channel |
| Config JSON | save → export → delete → import as new name → load restores flag; deleted source absent and imported profile listed; malformed config JSON rejected |
| Destroy cleanup | `Library:Destroy` sets both `Destroyed` flags and leaves no stale GUI |

Stage 4E live harness (`MittensStage4ETest.luau`, 40 pass / 0 fail):

| Area | Result |
|---|---|
| Panel creation | `PopOut` creates and registers a FloatingPanel, card frame reparented into panel body, resize grip present, viewport listener bound, default width 288 |
| Width API | below-min clamps to 220, above-max clamps to 560, width applies to panel Size, persisted in `_floatingPos.W`, `GetSize` reports it |
| Position API | negative clamps to 0,0; right edge clamps to viewport − width; bottom clamps to header-visible line; `Snap` magnetises to right margin; far position unchanged |
| Sibling snap | second panel snaps flush beside sibling and aligns top edges |
| Z layers | `Focus` raises z above sibling and keeps header/title/grip chrome consistent; renumber after `_floatZ = 4000` resets the stack below 250 with the focused panel on top |
| Viewport clamp | panel moved off-screen is pulled back on screen |
| Snapshot | snapshot carries X/Y/W; Dock restores header/layout; `_applySnapshotLayout` respawns panel at stored X/Y/W and resizes/moves an existing floating panel |
| Collapse sync | collapsing a floating card shrinks the panel height and expanding restores it |
| Independent destroy | `panel:Destroy()` docks its card, clears `_panel`, removes it from `_win._panels` and `GetFloatingPanels` |
| Destroy cleanup | `Library:Destroy` sets both Destroyed flags and leaves no stale GUI |

Stage 5 live harnesses: `MittensStage5ATest.luau` 55 pass / 0 fail,
`MittensStage5BTest.luau` 84 pass / 0 fail, `MittensStage5CTest.luau`
89 pass / 0 fail.

| Area (Stage 5) | Result |
|---|---|
| Shared pointer / scroll lock (5A) | one controller per window; drag start locks the nearest ScrollingFrame on touch, ref-counted; drag end releases it; direct drags register and unregister cleanly |
| Responsive chrome (5B) | 1280×720 keeps 780×520 centered; viewport matrix clamps to fit with margins; compact sidebar below 680 wide switches to a 56 px rail with 30 px rows, hidden labels and centred icons; two columns always under Oasis parity (one column only below 300 px page width; no third column) |
| Resize API (5B) | `Window:Resize/SetSize/GetPosition/SetPosition/GetSize` clamp to 320×280 minimum and viewport bounds; resize grips present |
| Window flag scoping (5C) | two windows with the same flag keep independent values and elements; secondary writes never touch `Library.Flags` or the primary window; `GetFlag/SetFlag/GetFlags` read own state |
| Re-primary (5C) | destroying the first window promotes the second; `Library.Flags` and `_elementsByFlag` mirror the new primary; old flags gone |
| Destroy / Reset (5C) | `Destroy()` preserves theme overrides, presets, and profiles; re-create reuses them; `Reset()` clears overrides/presets/profiles/config and `CreateWindow` works after |
| Config sanitization (5C) | malformed/non-object/unrelated/empty/blank imports rejected; unknown keys dropped; theme colors clamped 0..1, radius clamped 18, transparency clamped 0; layout capped/compacted; floating X clamped 20000 and W clamped 560; favorites/subtabs/keybind filtered; store load drops junk profiles and sanitizes presets |
| Tween manager (5C) | `_tween(target, channel, …)` replaces and cancels the prior channel tween, separate channels coexist, `_cancelTween` clears one or all, `_sweepTweens(root)` cancels window tweens, destroyed target returns nil; 25 rapid checkbox/segmented/range updates add no window maid entries and settle to final values |
| Panel clamp on fit (5C) | `_fitToViewport` re-clamps an open floating panel back inside the live viewport |
| Live regressions | Stage 5B 84/0, Stage 5A 55/0, Stage 4E 40/0 after Stage 5C edits |

Not yet re-verified after the final rebuild: full drag gesture with real mouse
input (drop target geometry and move path are verified programmatically); the
pill-strip pointer drag controller is bound and threshold-tested programmatically
but no physical mouse drag was driven through the client.
