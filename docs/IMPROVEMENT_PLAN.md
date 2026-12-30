# MittensUI — Stage 1 Audit & Improvement Plan

Snapshot date: 2026-12-30 · Repo: `IanDesu1234/MittensUI` @ `f088f4b` (branch `main`)
Method: full static read of `src/*.luau` (13 fragments, 10,370 built lines / 352 KB),
`Example.luau` (570 lines), `tools/build_lib.py`, `tools/compile_check.luau`, `README.md`,
`docs/DESIGN.md`, `docs/ARCHITECTURE.md`, plus a feature-by-feature comparison against the
cloned `Mold53/OasisUI` reference (`README.md`, `src/Components`, `src/Elements`).

No claim in this document is from a new runtime test. Runtime facts come from the verification
log in `docs/ARCHITECTURE.md` (theme editor sync, config round-trip, favorites, collapse,
`MoveCard`/`Snapshot`/`ApplyLayout`, floating dock, destroy cleanup). Items below are marked
**static** when they come from reading the source.

---

## Status log

- **Stage 9 / V4 — reliability and lifecycle pass (this commit)**: audit + implementation over
  `src/*.luau`, docs, and tooling. Confirmed bugs fixed:
  - Per-element connections, tweens and tooltips all landed in `win._maid`, so creating and
    destroying elements grew the window Maid forever (`Maid:Add` now forwards into
    `baseMaid._capture`; `runScopedElementBuild` in `03_layout.luau` wraps every element and
    group factory in a private scope Maid owned by the element).
  - `Destroy()` released the container but not its scope, tooltip, or flag/theme registry entries
    (`04_elements.luau` base `Destroy` now destroys `_scopeMaid`, deactivates the tooltip, clears
    list membership; `06_api.luau` window teardown also releases per-element scopes and tooltips).
  - `_refreshTheme` left dead `_themeBindings`/`_themeListeners` entries behind after repeated
    theme overrides (`01b_library_core.luau` now compacts dead entries on refresh; stress test
    measured 852 -> 72 entries).
  - `SubTab:Destroy` left the pill, cards, `_subsById`, `tab._subs`, `_activeSub`/`_defaultSub`
    stale; `Tab:Destroy` left `win._tabs`/`_allTabs`/`_tabById`/`_firstTab` and the active page
    pointing at destroyed tabs. Both now unregister fully, promote the next surviving tab/sub-tab,
    and refresh sidebar/filter/search/change notifications.
  - Destroyed elements could still fire callbacks; interaction entry points now guard `_destroyed`.
  - Public API gaps: `Tab:SelectSubTab(target, silent?)` (handle, name, or 1-based index),
    `Code:GetCode()`, exported `WindowOptions` type in `05a_window.luau`, header surface updated.
    `Example.luau` no longer calls private `_selectSub` (uses `SelectSubTab("Overview", true)`).
  - Docs drift fixed: README claimed 3 columns at >=820 px and one column "on small screens";
    actual layout is Oasis two-column parity (one column below 300 px page width). README also
    now documents window options + legacy defaults (`Name = "Rayfield"`, `LoadingSubtitle =
    "OllieUI"`, `FolderName = "RayfieldConfigs"`), `SidebarFilter` being hidden on compact
    sidebars, the profile/theme APIs, and uniform element methods. `TESTING.md` Stage 5B count
    corrected 83 -> 84, viewport matrix wording corrected, V4 harness row added;
    `ARCHITECTURE.md` sidebar-filter compact geometry corrected; `DESIGN.md` tool notes updated.
  - New live harness `tests/MittensV4Test.luau` (75 checks): scope Maid capture, tooltip teardown,
    60-cycle create/destroy with no window Maid/theme-listener/flag growth, theme pruning, destroyed
    callback guards, `Code:GetCode`, `Tab:SelectSubTab` by handle/name/index/silent/unknown,
    SubTab/Tab destroy + repromotion, full tab teardown + recreation, `Library:Destroy()` and fresh
    library reload.
  - Build/verification: `python tools/build_lib.py` (18 fragments); compile gate clean on
    `MittensUI.luau`, `Example.luau`, `tests/MittensV4Test.luau`; full live suite re-run:
    Stage 2 61/0, 3 84/0, 4A 75/0, 4B 89/0, 4C 79/0, 4D 44/0, 4E 40/0, 5A 55/0, 5B 84/0,
    5C 89/0, 6 138/0, V4 75/0 — **913 pass / 0 fail**.
  - Tooling audit (not run; documented only): `tools/verify_ui.py` targets the retired
    `Rayfield.luau` path and is dead; `tools/slice_window.py` and
    `tools/extract_fragments.py` are stale one-off scripts that can overwrite fragments; only
    `tools/build_lib.py` and `tools/compile_check.luau` are part of the build gate.
- **Stage 8 — OasisUI parity pass (uncommitted → parity commit)**: full visual + interaction
  parity rebuild against `docs/OASIS_PARITY.md` §1–§6 — Oasis tokens/fonts/geometry/motion,
  780×520 window shell, 50 px topbar, 164 px sidebar with pinned 94 px bottom block
  (`SidebarBottom`: 30 px Settings slot + 42 px user card), 30 px tab rows, two-column grid,
  Oasis card/sub-tab/element/overlay/notification styling, compact rail below 680 px.
  Fixes: Segmented forward-reference closure (`04b`), Input `Placeholder` alias +
  `SetPlaceholder` and Paragraph `Name` alias + `SetContent` (`04_elements`).
  Compile gate clean; all 11 live harnesses green (838 pass / 0 fail): Stage 2 61/0,
  3 84/0, 4A 75/0, 4B 89/0, 4C 79/0, 4D 44/0, 4E 40/0, 5A 55/0, 5B 84/0, 5C 89/0, 6 138/0.
  Docs: `OASIS_PARITY.md` §6, `ARCHITECTURE.md`, `DESIGN.md`, `TESTING.md`.
- **Stage 7 — done** (this commit): rendered-interface review across Dashboard, Settings,
  Favorites, Search, collapsed cards, floating panel, and compact 667 px viewport. Fixes:
  card header action slots now claim 24 px slots from the right edge inward (star and
  pop-out no longer clipped at `xOffset`); untouched column layouts pack on measured card
  heights once after build (`_scheduleAutoPack` / `_autoPack`), balancing Settings to
  1007 px vs 1078 px (was 1366 px) and Overview to 350 px vs 476 px (was 621 px). Docs:
  `ARCHITECTURE.md` §1, `TESTING.md`. Compile gate clean; live regressions: Stage 6 138/0,
  Stage 5B 83/0, Stage 5A 55/0, Stage 4E 40/0, Stage 4C 79/0, Stage 4A 75/0.
- **Stage 2 — done** (`2255b48`): tokens (`Library.Tokens`), refined palettes, contrast-aware theme
  engine, validation/clamping, theme state import/export primitives. Live harness: 61 pass / 0 fail.
- **Stage 4A — done** (this commit): seven new elements in `src/04b_elements_stage4.luau`
  (`Checkbox`, `RangeSlider`, `Segmented`, `ButtonRow`, `Group` with nested `Create<Kind>`
  factories, `Image`, `Code` with read-only and editable modes), registered in
  `ELEMENT_KINDS` (`src/03_layout.luau`) and `Library._elementKinds`, each using the Stage 3
  lifecycle (`Set`/`Get`/`_silentSet`/`OnChanged`/`SetDisabled`/`SetVisible`/`SetDescription`/
  `Destroy`). Live harness (`MittensStage4ATest.luau`): **75 pass / 0 fail**, including config
  snapshot round-trip of table/bool/string flags and group collapse/expand + child cleanup.
- **Stage 6 — done** (this commit): `tests/` harnesses for Stages 2–6, new
  `MittensStage6Test.luau` (138 checks, 0 fail), `docs/TESTING.md`. Harness-driven fixes:
  `SubTab._implicitCard` field collision with the legacy-card method, `Favorited = true` cards
  registered in the window favorite set at construction, `FloatingPanel` viewport resolved through
  `win:_viewportSize()`. Regressions green: 5C 89/0, 5B 83/0, 5A 55/0, 4E 40/0.
- **Stage 3 — done** (`51489a6`): shared element lifecycle (`SetVisible`, `SetDisabled`,
  `SetDescription`, `OnChanged`, `SetValue`/`GetValue`, `Destroy`, creation options `Visible`,
  `Disabled`, `Description`, `OnChanged`), disabled veil, description sub-rows with per-element
  relayout; Keybind rewrite (combo capture, `Mode`, Hold/Toggle/Always); Dropdown rewrite (filter over
  8 options, capped scroll list, row cleanup); Slider numeric editor + range captions; Input
  `Validate`/`Min`/`Max`/clear button; ColorPicker hex copy, hex-string `Set`, disabled guards;
  Console levels + `Set`/`Get`. Live harness (`MittensStage3Test.luau`): **84 pass / 0 fail**,
  including fixes for `SettingsTab = false` crash, `TextBox.TextChanged` invalid event, missing
  `Console:Set`, and window-destroy registry leak.

## 0. Verdict in one paragraph

MittensUI v3 is a working, coherent Oasis-style framework: modular cards, two/three-column
layout, sub-tabs, favorites, floating panels, schema-3 config profiles, a live theme editor,
search with highlights, notifications with actions, and a clean fragment build. It is not yet
a *premium* framework: the element API is inconsistent (six different state shapes, three
elements with no read/write at all), the layout has no narrow-screen path, the main window
cannot be moved or resized, per-instance global input listeners do not scale, and most of the
systems a mature UI layer needs (command palette, dialogs, context menus, tooltips, keybind
list, watermark, notification history/types) simply do not exist yet. Nothing needs a rewrite;
every gap below fits the current architecture.

---

## 1. What already exists (do not rebuild)

| Area | State | Notes |
|---|---|---|
| Build pipeline | Solid | `src/*.luau` sorted → `MittensUI.luau`; `compile_check.luau` Lune gate; 13 fragments |
| Theme engine | Solid core | 3 palettes (`Default`/`Slate`/`Light`), global property bindings + listeners, radius tracking across windows, override merging |
| Config manager | Solid core | Schema 3, atomic writes, corrupt-file quarantine, v1/v2 migration, `Config.json` profiles: Flags, Theme, Layout, Favorites, Floating, Collapsed, Subtabs, ActiveTab, ToggleKeybind; debounced autosave; export/import methods |
| Layout | Working | `ColumnLayout` 2/3 columns, `ModuleCard` drag to reorder/move with drop indicator, collapse, collapse state persisted |
| Sub-tabs | Working | `Tab:CreateSubTab(name, icon)` pill strip; active sub-tab persisted |
| Favorites | Working | Star → live card adoption into `_favLayout`; release restores home layout; persisted by ID |
| Floating panels | Working core | Drag by header, dock button, focus/z-order, remembered position, pop-out tween, visible while window hidden |
| Search | Working | Debounced top-bar search across cards, adoption into search layout, matching element outline highlight, empty state, clear |
| Theme editor | Working core | 5 colour channels (Accent/Background/Surface/Border/Text), window transparency, corner radius, presets saved in `Config.json`, reset, live apply |
| Notifications | Working core | Title/content/image/actions/duration, slide-in/out, theme bindings, stack |
| Elements (14) | Working | Section, Divider, Label, Paragraph, Stat, ProgressBar, Console (with `Log`/`Clear`), Button (styles, disabled), Toggle, Slider, Dropdown (single **and** `MultipleOptions`), Input (`NumbersOnly`, placeholder, clear-on-blur), Keybind (`HoldToInteract`), ColorPicker (HSV square, hue, RGB, hex) |
| Window shell | Working | Topbar, search box, tab sidebar (scrolls, icons, labels), profile footer, page header, Favorites entry, Settings tab, minimize-to-mini-bar, hide, toggle keybind, loading screen, key gate, Discord prompt |
| Icons | Working | Asset pack + glyph fallback + tint; `createIcon`/`createAssetImage` |
| Docs | Partial | `DESIGN.md`, `ARCHITECTURE.md`, `README.md` exist; some values have drifted (§6) |

---

## 2. Confirmed defects and architectural weaknesses

Severity: **P0** = user-visible breakage / scaling blocker, **P1** = real cost or missing foundation,
**P2** = polish or cleanup. All are static findings unless noted.

### 2.1 Reliability & performance

| ID | Sev | Finding | Location | Why it matters | Fix |
|---|---|---|---|---|---|
| R1 | P0 | **Per-card global input listeners.** Every user card registers two `UserInputService` connections (`InputChanged`, `InputEnded`) on `win._maid`. 100 cards = 200 handlers invoked on every mouse/touch move; they are only freed when the window dies, not when the card is destroyed. | `src/03_layout.luau:755-808` | Frame cost scales with card count. | One window-level pointer controller: cards subscribe a small state table; controller runs only while a pointer is down/dragging. |
| R2 | P0 | **Per-panel listener leak.** `FloatingPanel.new` adds two global UIS connections to `win._maid`; `FloatingPanel:Destroy()` never disconnects them. Each pop-out/dock cycle leaves two closures (holding the destroyed panel and card) alive until window destroy. | `src/03_layout.luau:1669-1691`, `1753-1772` | Leaks on every pop-out cycle; repeated cycles add handlers. | Move panel drag/resize onto the shared pointer controller, or a panel-local `Maid` destroyed with the panel. |
| R3 | P0 | **Per-slider global listeners.** Each `Slider` adds 2 `UserInputService` connections to `win._maid` (`InputChanged`, `InputEnded`), which survive `el.Destroy()` and stay for the window lifetime. | `src/04_elements.luau:1317-1332` | Same scaling problem as R1; every pointer move checks every slider ever created. | Shared pointer controller with an active-drag id; release on destroy. |
| R4 | P0 | **Touch drag conflicts with scrolling.** Card drag, floating panel drag, slider drag, and color-picker SV/hue drag never disable the parent `ScrollingFrame`. On touch, a drag gesture scrolls the page instead of moving the control (or fights it). | `src/03_layout.luau:700-719`, `1656-1691`; `src/04_elements.luau:1310-1332`, ColorPicker SV/hue handlers | Mobile/touch dragging is unreliable or broken. | `win:_lockScroll(true/false)` while a drag is active on touch (restore on end/cancel via `InputEnded` for all input types); verify with touch simulation where available. |
| R5 | P1 | **Element destruction leaves stale registry entries.** Base `Destroy` destroys the container and clears `_elementsByFlag`, but never removes the element from `win._elements` / `tab._elements`, and per-element theme listeners/bindings only die when the **window** maid is cleaned. Loops guard `_destroyed`, so it is not a crash — it is retained memory and linear scans over dead entries (search, theme repaint). | `src/04_elements.luau:87-98` | Large dynamic UIs leak memory until window close. | Element-local maid or unsubscribe list; remove from both arrays on destroy; card refresh. |
| R6 | P1 | **Dismissed notifications snap the stack.** `dismiss()` slides the card out, then `notifMaid:Destroy()` destroys the holder; the `UIListLayout` jumps the remaining toasts up instantly. No cap on visible toasts. | `src/01d_gui_notifications.luau:227-241`, `324-344` | Visual jank and unbounded stack growth under bursts. | Animate holder height + layout transition (or `UIScale`/size tween), cap visible count with a queue, history ring buffer. |
| R7 | P2 | **Untracked tweens.** `Tab:_selectSub` creates a page transition tween without storing or cancelling it; rapid pill clicks can stack tweens on the same property. Panel/popout tweens and element value tweens are also not tracked. | `src/03_layout.luau:1357-1361`, `1647-1649`; `src/04_elements.luau` (`TweenService:Create` sites) | Transient jitter under fast interaction; no single cancel point on destroy. | Central tween helper: cancel previous tween per target+property, cancel all on destroy (Maid tracking). |
| R8 | P1 | **Search is O(cards × elements) per keystroke with per-node allocation.** `_applySearch` and `_refreshSearchHighlights` walk every card and element, `tostring(...):lower()` each time, and only match card titles and element names. No precomputed haystack, no cached tokenization. | `src/06_api.luau:420-591` | Noticeable on large interfaces; descriptions, sub-tab names, and tags do not match at all. | Index entry per card once (lowercase title + description + sub-tab name + element names) invalidated on add/remove; search walks index; expand collapsed matching cards during search and restore after. |
| R9 | P1 | **Global, window-agnostic state in a multi-window library.** `Library.Flags`, `Library._elementsByFlag`, theme, config autoload, and all save/load/export operations target `_firstWindow()`. Two windows with the same `Flag` overwrite each other; saving from window B snapshots window A; loading applies theme/config to window A only. | `src/01b_library_core.luau`, `src/02_config.luau:311-331`, `475-515`; `Window` APIs in `src/06_api.luau` | "Multiple windows can coexist" holds visually, not functionally. | Keep `Library.Flags` for Rayfield compatibility, but resolve flags per window first, then library; pass the calling window into config operations; document scoping. |
| R10 | P2 | **`_ensureGui` destroys any ScreenGui tagged `RayfieldUI`.** Correct for re-exec reload hygiene, wrong if two separate libraries are loaded intentionally. | `src/01d_gui_notifications.luau:12-33` | Acceptable trade-off; must be documented as "one live instance per place". | Document; optional `options.KeepExistingGui` escape hatch. |
| R11 | P2 | **`ConfigManager:Export` bypasses the clipboard helper.** Uses a bare global `setclipboard` while `src/01a_services_themes.luau:261` already has a guarded multi-executor `copyToClipboard`. | `src/02_config.luau:667-673` | Fails silently in executors that expose `writeclipboard`/`Clipboard` only. | Call `copyToClipboard`; add paste-box fallback in Settings UI. |
| R12 | P2 | **Reinit semantics are implicit.** `Library:Destroy()` clears flags, windows, GUI and theme registries, but leaves `_profiles`, `_profileActive`, `_profileAutoload`, `_baseThemeName`, `_themeOverrides`, `_config.Enabled` intact; `CreateWindow` resets `_destroyed = false`. Re-creating a window after full `Destroy` inherits old theme/config state. | `src/06_api.luau:1188-1221`, `src/05a_window.luau:6-24` | Undocumented behavior; "reinit idempotent" needs a defined contract. | Define and document: window re-create keeps user preferences; add `Library:Reset()` (or `Destroy(true)`) for a full wipe; test both. |
| R13 | P2 | **`Window:Resize` does not reconcile dependent layout.** Resizes root and relayouts home only; panels are not re-clamped, `_colCount` recalculation relies on scroll size change, search/favorites layouts are not relaid out until next open, `_metrics` has no 1-column mode. | `src/06_api.luau:1023-1033`; `src/03_layout.luau:100-141` | Resized/small viewports leave overlapping or clipped UI. | Recompute all active layouts, re-clamp floating panels, switch column count by content width, add fit-to-viewport. |
| R14 | P2 | **Docs drift.** `DESIGN.md §6.1` lists window `780×520`; constants are `920×580` (`src/01a_services_themes.luau:45-47`). `§4.1` lists `StrokeTransparency 0.82`; themes ship `0.88`. Section 2 API list predates methods added since. | `docs/DESIGN.md` | Designers/developers cannot trust the spec. | Sync in Stage 2; make DESIGN.md the token source of truth checked against constants. |

### 2.2 Responsive, window, navigation gaps (static)

| ID | Sev | Finding | Why it matters |
|---|---|---|---|
| U1 | P0 | **No one-column layout.** `ColumnLayout` only ever builds 2 or 3 columns (`_metrics` / `_rebalance`). At the 660 px minimum window, content is ~456 px → two ~222 px columns, which is below the width the 44 px control rows were designed for. | Phones and split-screen are cramped or broken. Add a 1-column threshold driven by content width. |
| U2 | P0 | **Window is fixed-size and immovable.** `05a_window.luau` has no drag handling and no resize handles (grep: zero `InputBegan`/`InputChanged` in the fragment). `Window:Resize` is programmatic only. Panel is centered at fixed 920×580 regardless of viewport. | On a 1280×720 phone (or 667×375), the window overflows the screen with no recovery. Window dragging is table stakes for a desktop HUD library. |
| U3 | P0 | **No viewport adaptation.** `ViewportSize` is read at panel creation/drag time only. No `ViewportSize` change listener to clamp window/panels, no compact sidebar, no fit-to-viewport scaling. | Rotating a device or resizing a Studio viewport strands floating panels off-screen and can push window controls off-screen. |
| U4 | P1 | **Sub-tab strip cannot overflow.** Pill strip is a fixed `Frame` with a horizontal `UIListLayout` (`03_layout.luau:1190-1201`). Many sub-tabs run off the right edge. | Navigation becomes unreachable with 4-6+ sub-tabs in a narrow window. Make it a horizontal `ScrollingFrame` (wheel + drag scroll). |
| U5 | P1 | **Sub-tab `icon` parameter is accepted and stored but never rendered** (`Tab:CreateSubTab(name, icon)`; `SubTab.Icon` set; `_makePill` only sets text). | Silent API lie; icons are listed as a requirement. |
| U6 | P1 | **No keyboard shortcut for search.** No `Ctrl+F` handler anywhere (grep for `KeyCode.F`/`LeftControl` = 0). Top-bar search is mouse-only; clicking the box is the only path. | Power users and keyboard accessibility. |
| U7 | P1 | **No sidebar hierarchy beyond flat tabs + Favorites + Settings.** No section captions, no tab filter, no active-tab motion (instant background/text swap only), no overflow indicator. | Large tab sets become hard to scan; the brief asks for hierarchy, searchable navigation, active-tab animation. |
| U8 | P1 | **Touch targets and long-press.** Sidebar rows 34 px, card header 38 px, top-bar icon buttons 28×28; right-click affordances don't exist (nothing maps long-press to context menu). | Miss-taps on phones; no path to future card/row context menus on touch. |

### 2.3 Element API consistency (static)

Current method surface (from source):

| Element | `Set` | `Get` | `_silentSet` | Special | Missing |
|---|---|---|---|---|---|
| Button | — | — | — | `Disabled` option only | runtime `SetDisabled`, `SetText`, icons, `OnChanged` |
| Toggle | yes | yes | yes | Flag | disabled, visible, description, `OnChanged`, keybind |
| Slider | yes | yes | yes | Flag, Increment, Suffix | disabled, visible, description, `OnChanged`, editable value, min/max labels |
| Dropdown | yes | yes | yes | `SetOptions`, `MultipleOptions` | disabled/visible/description, search filter, height cap, icons/descriptions |
| Input | yes | yes | yes | `NumbersOnly` | disabled/visible/description, validation, multiline, `OnChanged` |
| Keybind | yes | yes | yes | `HoldToInteract` | modes beyond boolean, combos, mouse side buttons, disabled/visible/description, `OnChanged` |
| ColorPicker | yes | yes | yes | HSV + RGB + hex | alpha, copy/paste hex, disabled/visible/description, `OnChanged` |
| Label | yes (text) | — | — | icon arg | `Get`, visibility |
| Paragraph | yes (content) | — | — | Title | visibility |
| Stat | yes (value, trend) | — | — | signed trend colour | visibility |
| ProgressBar | yes | — | yes | Flag, CurrentValue, MaxValue | `Get`, smooth tween, description |
| Console | `Log`, `Clear` | — | — | levels via `colorKey` | `Get` lines, disabled, structured levels |
| Section / Divider | — | — | — | — | visibility (Divider/Section collapse on search? no) |

Cross-cutting omissions:

- No `SetVisible`, `SetDisabled`, `SetDescription`, `OnChanged`, or uniform `SetValue`/`GetValue` aliases anywhere
  (grep = 0 across `src`). No `Visible = false`, `Disabled = true`, or `Description = "..."` options.
- No tooltips (`tooltip`/`Tooltip` grep = 0) for descriptions, disabled reasons, or truncated values.
- No `Locked`/`DependsOn` gating (Oasis uses Locked + tooltip; useful once descriptions exist).
- `Destroy` exists on the base but is not clean (R5) and some elements (Label/Paragraph/Stat/Console) hold no
  per-element connections, which is fine, while others register window-level ones that outlive them (R3).
- Button press scale exists; Toggle/Slider/Dropdown/Input all have their own hover/paint functions with
  slightly different timing and colour choices (no shared state helper).

### 2.4 Floating panels, notifications, theme editor, config UI, missing systems

| System | Exists | Missing (vs brief / Oasis) |
|---|---|---|
| Floating panels | drag, focus/z, dock, remembered XY, pop-in tween, on-screen while main window hidden | resize handles + min/max, collapse to header, independent close/destroy button, edge snapping, size/collapsed persistence, viewport re-clamp, touch scroll lock, public panel API (`CreatePanel`/`Window:GetPanels`) |
| Notifications | title, content, image, actions, duration, slide in/out, auto-dismiss | types (info/success/warning/error), default per-type icon/colour, progress bar + `SetProgress`, update-in-place by `Id`, pause on hover, queue cap, history (`GetNotificationHistory`/clear), position/duration settings, consistent layout animation (R6) |
| Theme editor | 5 colour channels, transparency, radius, presets, live apply, reset | per-channel reset (API + UI), theme/preset export/import (clipboard + paste fallback), preset rename/preview swatches, auto-contrast for `OnAccent`/derived colours, validation of override tables, independent control of secondary tokens (AccentAlt, OnAccent, Danger, Stroke transparency) or a documented subset |
| Config manager UI | Save, Load, Rename, Delete, Set Autoload, Reload from Disk, Auto-Save toggle, named dropdown, status line | Export/Import buttons + paste field in Settings (API already exists), config validation feedback, active-profile handling on multi-window (R9) |
| Navigation | tabs with icons, Favorites entry, Settings gear, sub-tab pills, top-bar search | sub-tab icons rendered, scrollable pill strip, active-tab indicator animation, sidebar filter (searchable nav), sidebar sections, Ctrl+F, expand-on-search, search over sub-tab names + descriptions, tab reorder? (optional) |
| Command Palette | — | full system missing |
| Context Menus | — | full system missing (card/row right-click + long-press) |
| Modal / Confirmation Dialogs | — | full system missing (input, Enter submit, Escape close, danger styling) |
| Loading Overlay | window loading screen + key gate only | public overlay with progress/text/handle (`Window:LoadingOverlay`) |
| Keybind List Overlay | — (note: `05d_keygate.luau` is a start-up key gate, **not** a keybind list) | full system missing |
| Watermark | — | full system missing |
| Tooltips | — | full system missing |
| Window | topbar, minimize→mini bar, hide, toggle key, programmatic resize, loading | drag, resize handles, fit-to-viewport, compact sidebar, position/size persistence, close/hide/minimize behavior options |

---

## 3. Gap comparison with OasisUI (what is worth porting, what is not)

| Oasis capability | MittensUI today | Decision |
|---|---|---|
| Module cards w/ description, key pill, right-click menu, risky tint | title + header buttons only | Add optional `Description`, `Icon`, `Risky`, context menu in Stage 4B |
| 1 or 2 columns, layout saved per page | 2/3 columns, layout saved | Add 1-column responsive + optional `Columns` hint |
| Favorites mirrors | Yes | Keep; add expand-in-search behavior |
| Search with tab name, auto-expand, row highlight | Partial (adoption + highlight, no auto-expand, no tab name label on result cards) | Upgrade in Stage 4C/5 |
| Keybinds with modes/combos/mouse/controller | Keyboard single-key + `HoldToInteract` | Extend keybind element (modes, combos, mouse buttons); controller optional P2 |
| Elements list (Checkbox, RangeSlider, ButtonRow, Segmented, Group, Image, Code, Log, Spacer) | Missing except Console/ProgressBar/Label/Paragraph/Divider | Add the useful ones (Stage 4A); Console is the log viewer — extend, do not duplicate |
| Element states (Locked/Visible/DependsOn + tooltip) | None | Add `Visible`/`Disabled`/`Description` everywhere; `Locked` + tooltip where it adds value |
| Panels: drag/collapse/resize/close/per-panel scale | Drag/focus/dock only | Add resize/collapse/close/snap/persist |
| Theme editor: 9 colours, transparencies, radius, font, screen fit, animation speed, gradient/blur | 5 colours, 1 transparency, radius | Add per-channel reset, import/export, preview, auto-contrast, screen fit/scale, density; skip decorative gradient/blur (brief forbids glow/gradient excess) |
| Config import/export UI, autoload, auto-save | API yes; UI lacks export/import | Add UI + clipboard helper |
| Keybind list overlay, watermark, dialogs, context menus, tooltips, command palette | None | Add all as opt-in systems (Stage 4B) |
| Notification types/progress/history/id-update | Basic | Upgrade (Stage 4B) |
| Window drag/resize/fit/small-screen/touch | Fixed size, no drag | Add (Stage 4D/5) |
| Font/scale/screen-fit settings | Fixed 4-font token set | Add Scale + Compact sidebar; avoid bundling new fonts beyond Roblox built-ins |
| Streamer mode, custom user card, gui reload | Hash name secure mode, profile footer with local avatar | Keep current; optional user override in Stage 7 if cheap |

Not porting: Oasis' blur/gradient glass, animated title gradients, controller support (unless time allows),
parallel module maintenance, its Monge/other dependencies.

---

## 4. Design-system audit (Stage 2 scope)

Already present and worth keeping: 4 font tokens, named type scale, 4-pt spacing scale, radius scale
(3/6/8/12/14), motion table, 3 palettes with measured contrast table in `DESIGN.md`, strict "no glow /
no blur / flat surfaces / hairline strokes" direction which matches the brief.

What needs work:

1. **Token coverage.** Colours lack semantic `Success`/`Warning` and a `Focus` ring token; opacity/disabled
   values exist only in prose (`0.45`); component metrics (row heights 44/38/34/26, icon button 28, etc.) are
   scattered literals rather than named constants. Add `MOTION`, `OPACITY`, `METRICS`, `TYPE` tables and route
   builders through them.
2. **Palette refinement (Sapphire).** Current Default is close but slightly cold/flat on surfaces: Background
   `#060609`, Surface `#0C0C10` (very low separation), Elevated `#181920`, Interactive `#21222B`,
   Input `#14151C`, Stroke `#585C6E` at 0.88. Proposal: raise surface separation by 1–2 RGB steps, keep the
   royal accent `#4E84FF` (contrast on Surface ~5.9:1), verify all pairs in the contrast table, add readable
   `Success #3FB96A` / `Warning #E0A43A` / `Danger #EC5858` (adjust Light variants for ≥4.5:1 on their surfaces).
3. **Custom theme safety.** When a user picks a light accent, white `OnAccent` text becomes unreadable.
   Compute `OnAccent` from accent luminance (white vs `#0C0C0E`), derive `AccentAlt`/`Knob` consistently, and
   clamp derived `SubText` to stay above 4.5:1 on `Surface`. Validate override types in `SetThemeOverrides`.
4. **Component alignment.** Card header is 38 px, card rows 44 px, buttons 34 px, inputs 44 px, sidebar rows
   34 px. Standardise a metrics table (e.g. `ROW = 44`, `HEADER = 40`, `BUTTON = 36`, `CHIP = 26`,
   `SIDEBAR_ROW = 36`, touch min 40) and apply through builders; the goal is visual rhythm, not bigger chrome.
5. **Theme previews.** Preset dropdown is text-only. Add a palette swatch strip in the Theme Editor card
   reflecting the live theme (Background/Surface/Elevated/Accent/Text/Danger) and rendered preview swatches of
   a preset on hover/selection if cheap.
6. **Docs sync.** Fix the drift in §2.1 R14 and update §7 anatomy when elements gain states/descriptions.

---

## 5. Prioritised roadmap (Stages 2–7)

Each stage is a separate build → compile gate → live-test → docs → commit/push. No stage removes or renames an
existing public API; new options are additive and default to current behavior.

### Stage 2 — Design system & tokens (S)
- New/extended token tables in `01a`/`01b`: semantic colours, opacity, metrics, component heights, motion.
- Refine Sapphire/Slate/Light palettes + auto-contrast derivation (`OnAccent`, `AccentAlt`, `SubText` clamp).
- `SetThemeOverrides` validation; `Theme` type check.
- Update `docs/DESIGN.md` to match code; add a token reference table.
- **Verify:** compile gate; contrast script/table recompute; live theme switch screenshots (3 themes).
- **Why:** every later component inherits these decisions; fixing palette/tokens once avoids per-component
  drift.

### Stage 3 — Existing component improvements (L)
- Shared element lifecycle helper: element-local maid, registry removal, `_recalculate` hook, uniform methods
  on every element: `SetValue`/`GetValue` (aliases), `Set`/`Get` kept, `SetVisible`, `SetDisabled`,
  `SetDescription`, `OnChanged`, `Destroy`; options `Visible`, `Disabled`, `Description`, `OnChanged`.
- Apply to all 14 existing elements; visible/disabled visuals per spec; descriptions render as 11 px subtext
  row (auto card height); disabled blocks input and dims 0.45.
- Polish:
  - Button: runtime disable, icon, text setter, consistent press/hover/paint.
  - Toggle: disabled/visible/desc, OnChanged, optional inline key pill (later in 4B if not now).
  - Slider: editable numeric value + step handling, min/max captions, disabled, smooth fill.
  - Dropdown: filter field when > 8 options, max list height with scroll, disabled, descriptions/icons optional,
    keep multi-select API unchanged.
  - Input: validation (`Validate` callback / numeric min-max), disabled, clear button, OnChanged.
  - Keybind: `Mode = "Hold" | "Toggle" | "Always"` (backwards compatible with `HoldToInteract`), combos
    (`Ctrl/Shift/Alt + key`), mouse buttons 3/4 capture, disabled/visible/desc.
  - ColorPicker: copy hex (clipboard helper), paste/apply hex on Enter, disabled/visible/desc, OnChanged,
    close-on-outside behavior preserved.
  - Label/Paragraph/Stat/ProgressBar/Console: Get/Set parity, smooth progress tween, console levels
    (`info`/`warn`/`error`/`success`) while keeping `colorKey` strings.
- **Verify:** compile; live harness covering every element's Set/Get/visible/disabled/OnChanged/Destroy;
  screenshots.
- **Why:** the brief ranks component polish before expansion; consistent state handling is the foundation
  every new component reuses.

### Stage 4 — Feature expansion (split into commits)

**4A — Missing components (M):**
- `Checkbox` (independent square check, row 36–40 px, same state API; distinct from Toggle).
- `RangeSlider` (two handles, fill, `Range`, `Increment`, `CurrentValue = {lo, hi}`, Flag table, Set/Get).
- `Segmented` (2–5 mutually exclusive pills, equal-width, value string).
- `ButtonRow` (up to 3 equal-width buttons per row, per-button style/disabled/callback, wraps if narrow? no —
  equal shrink with truncation).
- `Group` (collapsible in-card sub-list with its own `Create*` factory surface; children parented to group body;
  card auto-height includes group; search highlights children; config flags work; collapsed state via option).
- `Image` (asset id/rbxthumb, bounded height, aspect fit/crop, caption, rounded clip, fallback placeholder).
- `Code` (bounded monospace viewer with line numbers, copy button, optional editable mode + `SetCode`/`GetCode`).
- Console becomes the documented Log Viewer (add `Get`, levels, capped history); no duplicate `Log` element.
- **Verify:** compile; live creation/Set/Get/Destroy for each; config save/load of new flags; search matches.

**4B — Overlay & system layer (L):**
- Shared overlay layer (single z-managed root in GUI for tooltips, context menus, dialogs, palette, loading).
- Tooltips (auto on descriptions/disabled/locked controls; hover + tap).
- Context Menus (`Window:ShowContextMenu(items, position?)` + right-click on card headers/long-press on touch
  with built-in actions: favorite, collapse, pop-out/dock, copy ID; public custom items).
- Modal Dialogs + Confirmation Dialogs (`Window:Dialog`, `Window:Confirm`; input, Enter/Escape, danger style).
- Loading Overlay (`Window:LoadingOverlay` handle: SetText/SetProgress/Close).
- Command Palette (`Window:RegisterCommand`, `Window:OpenCommandPalette`, `Ctrl+K` default; scores fuzzy
  matches; includes built-in navigation + registered commands).
- Keybind List Overlay (reads Keybind elements with Flag/Name/Mode; toggleable; settings row; saves on/off in
  config).
- Watermark (`Window:SetWatermark`: text, subtext, icon, optional FPS/time, corner; off by default).
- Notifications v2 (types, icons, progress, update-by-id, history ring buffer + APIs, queue cap, pause on
  hover, animated remove).
- **Verify:** live harness per system + destroy cleanup; no lingering overlay on `Library:Destroy`.

**4C — Navigation & search upgrade (M):**
- Sub-tab pill icons rendered; pill strip horizontal scroll/drag; active-tab indicator bar tween in sidebar
  and sliding pill active state.
- Sidebar filter field (appears with >6 tabs or when enabled), tab section captions (`Window:CreateTabSection`)
  optional.
- Search: precomputed lowercase index (title + description + sub-tab + element names/descriptions), `Ctrl+F`
  focus + `Esc` clear (option `SearchShortcut = false` disables), expand collapsed matched cards and restore
  after, show source tab/sub-tab caption on adopted result cards.
- **Verify:** search across multi-tab/sub-tab fixture; keyboard shortcut; large fixture (100+ cards) timing
  check.

**4D — Theme editor v2 & Config UI (M):**
- Theme editor: per-channel reset (`ThemeEditor:ResetChannel`, loop content), palette preview swatches, export
  theme JSON + import via clipboard/paste field, auto-contrast on accent change, preset delete/overwrite
  guard, invalid-import rejection.
- Settings Configuration: Export/Import buttons + paste Input, status toasts; use `copyToClipboard`.
- **Verify:** live export→import round-trip, channel reset, auto-contrast measurements, preset persistence.

**4E — Window & floating panels v2 (M):**
- Window drag by topbar (threshold, clamped to viewport, touch-safe), resize from right/bottom/corner edges
  with min size, `Window:SetSize`/`Resize` parity, position/size persistence option (not in config schema
  unless stored per window; start with session state + optional config field).
- FloatingPanel v2: resize handles (min 220×120, viewport clamp), collapse body, close/destroy button (dock
  button remains), edge snapping (8 px, 12 px threshold), focus on any pointer-down, size + collapsed state in
  `_floatingPos` snapshot, viewport change re-clamp, shared pointer controller (fixes R2).
- **Verify:** live drag/resize/snap/dock/pop-out cycles; leak check (listener count in `win._maid`); config
  round-trip of size/position; screenshot.

### Stage 5 — Performance, reliability, responsiveness (M/L)
- Shared window pointer controller replacing R1/R2/R3 listeners; scroll lock for touch drags (R4);
  drag handling for card/slider/panel/color picker/window.
- Element-local cleanup + registry removal (R5); tracked tween manager (R7, R6); notification stack animation.
- Search index cache + invalidation (R8).
- Responsive layout: `ColumnLayout` 1-column threshold from actual content width; column count re-evaluated on
  scroll `AbsoluteSize` and viewport change; compact window mode (sidebar collapses to icon rail under 760 px
  content; window auto-fits viewport on open + `ViewportSize` change clamps panels); min 320×280 fit; touch
  target pass (≥40 px rows on touch/compact).
- Multi-window scoping (R9), clipboard helper (R11), reinit contract + `Destroy(full)`/`Reset` (R12), config
  import validation/sanitization (reject bad shapes, clamp numbers, ignore unknown keys), `Resize`
  reconciliation (R13).
- **Verify:** large fixture perf (card/slider counts, frame timing via `real_profile-frames` if available),
  viewport resize test, touch simulation via `send-input` if supported, destroy/re-create cycles, config
  corrupt/import tests.
- **Why:** these are the issues that make a library feel fragile at scale or on phones, even when every
  feature exists.

### Stage 6 — Testing (M)
- Compile gate on every stage (already required).
- Live harness rewrite: `Example.luau` becomes an API tour covering every element + system, plus a
  standalone smoke script with assertions (Set/Get round-trips, callbacks firing once, config round-trip,
  theme change propagation, favorites/search, dialogs, palette, floating resize, destroy cleanup).
- Responsive pass at 1280×720, 960×540, 800×420, 667×375 viewports (screenshots).
- Record results honestly in `docs/ARCHITECTURE.md` §9 / new `docs/TESTING.md`; anything untestable in the
  live client (e.g. real phone) is named as simulated/static.

### Stage 7 — Final polish & docs (S/M)
- Visual review of screenshots: alignment, spacing, hierarchy, hover/active/disabled states, docking and
  palette offsets; fix inconsistencies.
- README refresh: public surface, quick start, new systems, mobile notes; `Example.luau` final; `DESIGN.md`
  §7 anatomy updated for every component and system; `ARCHITECTURE.md` for pointer controller, overlay layer,
  responsive rules.
- Final verification log; commit & push.

---

## 6. Highest-impact improvements (why these first)

1. **One-column responsive layout + viewport fit + window drag/resize.** Without it the library is broken on
   phones and small viewports and fixed on desktop. Nothing else matters if the window does not fit.
2. **Uniform element state API + clean lifecycle.** `SetVisible/SetDisabled/SetDescription/OnChanged/SetValue/
   GetValue/Destroy` across all elements turns 14 ad-hoc controls into one predictable contract and is the
   foundation for tooltips, gating, config apply, search dimming, and every new component.
3. **Shared pointer controller + scroll lock.** Removes O(N) global listeners, fixes the floating-panel leak,
   and makes touch dragging work for sliders, cards, panels, window, and color pickers.
4. **Floating panel v2 (resize/collapse/close/snap/persist).** Turns a pop-out convenience into a real HUD
   system; currently it is the most visible half-finished system.
5. **Missing core components (Checkbox, RangeSlider, Segmented, ButtonRow, Group, Image, Code).** These are
   standard expectations for a general-purpose Roblox UI library; Console already covers Log.
6. **Notifications v2 (types/progress/icons/history/queue/update-by-id).** Cheap to build on the existing
   toast, high perceived polish, needed by every other system for feedback.
7. **Overlay systems (tooltips, context menus, dialogs, loading overlay, command palette, keybind list,
   watermark).** These are what separate a "component dump" from a framework; a shared overlay layer keeps
   them cheap and consistent.
8. **Theme editor v2 (auto-contrast, channel reset, import/export, previews) + Config UI export/import.**
   Custom themes currently can silently break readability; presets cannot be shared.
9. **Navigation & search upgrade (sub-tab icons + scroll, active indicator, nav filter, Ctrl+F, indexed
   search with expand-on-search).** Fixes a silently ignored API parameter and makes large interfaces
   navigable.
10. **Design token consolidation + docs sync.** Low effort, prevents drift across every future component.

---

## 7. Non-goals / guardrails

- No rewrite of the build pipeline or the fragment architecture; new code lands in existing fragments or new
  `src/0x*.luau` fragments in the same style.
- No new external dependencies; only Roblox services and existing executor helpers (`copyToClipboard`,
  `writeFileAtomic`).
- No removal or renaming of existing public methods/options. New behaviour is opt-in or additive; legacy
  Rayfield signatures keep delegating to the default sub-tab/card.
- No duplicate Console/Log element; Console is extended and documented as the log viewer.
- No decorative gradients/blur/glow/over-rounded corners; flat surfaces, hairline strokes, 3–14 px radii stay.
- Generated file `MittensUI.luau` is rebuilt only via `python tools/build_lib.py`.
- Every stage ends with the compile gate and a recorded verification note; no test claim without a run.

---

## 8. Verification log

- **Stage 1:** repository audit + plan (this document); commit `b602328`.
- **Stage 2:** design tokens, refined palettes, contrast-aware theme engine; commit `2255b48`.
- **Stage 3:** uniform element lifecycle, keybind combos, dropdown filter, slider editor, input
  validation, color picker hex, console levels; live harness 84 pass / 0 fail; commit `51489a6`.
- **Stage 4A:** Checkbox, RangeSlider, Segmented, ButtonRow, Group, Image, Code; compile gate clean;
  live harness 75 pass / 0 fail; commit `089dea8`.
- **Stage 4B:** shared overlay layer, tooltips, context menus, dialogs/confirms, loading overlay,
  command palette, keybind overlay, watermark, notifications v2; compile gate clean; live harness
  `MittensStage4BTest.luau` 89 pass / 0 fail (run after fixing three code bugs: colon-call in
  `_ensureGui`, `SetProgress(false)` `and/or` bug, queued-toast `Dismiss`); covered in
  `docs/ARCHITECTURE.md` §8.1 and §9.
- **Stage 4C:** sub-tab pill icons + sliding active tween + horizontal drag-to-scroll strip,
  sliding sidebar active indicator, sidebar tab filter (>6 tabs or `SidebarFilter = true`),
  `CreateTabSection`, precomputed lowercase search index over titles/descriptions/tab/sub-tab/
  control names + descriptions, expand collapsed matches and restore after, `Tab › SubTab`
  source captions on search results, `Ctrl+F` / `Esc` shortcuts, `Library.Destroyed`; compile gate
  clean; live harness `MittensStage4CTest.luau` **79 pass / 0 fail**; covered in
  `docs/ARCHITECTURE.md` §8.2 and §9.
- **Stage 4D:** Theme Editor v2 (`ResetThemeChannel`, `ExportTheme`, `ImportTheme`,
  `Window.ThemeEditor.ResetChannel/Export/Import`), Settings UI for channel reset + theme JSON
  export/import, Config JSON export/import buttons, fixed `ImportProfile` dot-call crash;
  compile gate clean; live harness `MittensStage4DTest.luau` **44 pass / 0 fail**; covered in
  `docs/ARCHITECTURE.md` §8.3 and §9.
- **Stage 4E:** Floating panels v2 — resize grip (220–560 px clamp), screen-margin + sibling
  snapping with `EASE_SNAP` tween, Z-layer focus and renumbering, single viewport listener
  re-clamping every panel, `{X, Y, W}` persistence in `_floatingPos` and config snapshots,
  `FloatingPanel` public API (`GetWidth/SetWidth/GetPosition/SetPosition/GetSize/Snap/ClampToViewport/Focus/Destroy`),
  `Window:GetFloatingPanels()`, public `Destroy()` docks its card; compile gate clean; live
  harness `MittensStage4ETest.luau` **40 pass / 0 fail**; covered in `docs/ARCHITECTURE.md` §5, §8.4 and §9.
- **Stage 5A:** shared per-window pointer controller, touch scroll locks, panel-scoped maid;
  compile gate clean; live harness `MittensStage5ATest.luau` **55 pass / 0 fail**; commit `e1a8b13`.
- **Stage 5B:** responsive chrome (compact sidebar rail, 1-column threshold, fit-to-viewport),
  resize grips, 320×280 minimum, `Window:SetSize/SetPosition/GetSize/GetPosition`;
  compile gate clean; live harness `MittensStage5BTest.luau` **83 pass / 0 fail**; commit `65aa9ab`.
- **Stage 5C:** per-window flag scoping + re-primary (R9), `Destroy(full?)` / `Reset()` reinit
  contract (R12), config snapshot sanitization, tracked tween manager (R7), floating panel clamp on
  fit (R13); compile gate clean; live harness `MittensStage5CTest.luau` **89 pass / 0 fail**;
  regressions Stage 5B 83/0, Stage 5A 55/0, Stage 4E 40/0; covered in `docs/ARCHITECTURE.md`
  §8.5 and §9.
- **Stage 6:** full API contract, element interaction sweep, viewport matrix (1280×720, 960×540,
  800×420, 667×375, 360×640, plus 1100 px → 3 columns and 540 px → 1 column), build/search timing,
  config/theme/floating panel integration, multi-window isolation, `Example.luau` smoke, and three
  create/destroy cycles; compile gate clean; live harness `MittensStage6Test.luau`
  **138 pass / 0 fail**. Harness also exposed and fixed: `SubTab._implicitCard` field/method
  collision breaking legacy `Tab:CreateToggle`, `Favorited = true` cards not entering the window
  favorite registry, and `FloatingPanel` bypassing `win:_viewportSize()`. Regressions re-run after
  the fixes: Stage 5C 89/0, Stage 5B 83/0, Stage 5A 55/0, Stage 4E 40/0. Harness usage and
  coverage matrix documented in `docs/TESTING.md`.
- **Stage 7:** live visual review at `1280×649` (real viewport) of Dashboard/Overview,
  Settings (Theme Editor, Configuration, Interface), Favorites, Search results with
  highlight, collapsed cards, floating Session panel, and the compact `667×375` viewport.
  Fixes: card header actions claim slots from the right edge inward (`claimHeaderSlot`),
  ending the 14 px clipping of the pop-out button; untouched column layouts re-pack on
  measured heights after build (`_assignColumns`, `_scheduleAutoPack`, `_autoPack`), with
  drag, `MoveCard`, and `ApplyLayout` locking manual/saved placement. Result: Settings
  columns 1007 px vs 1078 px (was 1007 vs 1366), Overview columns 350 px vs 476 px (was
  621 vs 205). Favorited stars paint Accent (`4E84FF`) from construction. Compile gate
  clean (`MittensUI.luau`, `Example.luau`); live regressions: Stage 6 138/0, Stage 5B
  83/0, Stage 5A 55/0, Stage 4E 40/0, Stage 4C 79/0, Stage 4A 75/0. Docs updated:
  `ARCHITECTURE.md` §1, `TESTING.md`.
