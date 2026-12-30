# OllieUI — Sapphire Edition Design Spec

Status: normative for the Sapphire Edition skin of `MittensUI.luau`.
Scope: `MittensUI.luau` (single-file Roblox Luau library), `Example.luau` (API tour), `docs/` (spec), `Assets/` (optional icon/plate pack).
Reference: OasisUI (surface hierarchy, flat cards, topbar search, sidebar navigation, compact controls), reworked around this library's existing Rayfield-compatible API.

> **OasisUI parity pass (Stage 8).** The shipped numbers and tokens now come from OasisUI and are listed in `docs/OASIS_PARITY.md` §6 plus the constants at the top of `src/01a_services_themes.luau`. Where this document still shows an older Sapphire value (920×580 window, 168 px sidebar, Gotham fonts, 34 px sidebar rows, LayoutOrder-sorted Settings, 0.88 stroke, dark `OnAccent`, 820 px third column), the parity ledger and the code are authoritative: 780×520 (min 560×380), 164 px sidebar (56 px compact rail below 680), 50 px topbar, 30 px tab rows, pinned 94 px sidebar bottom block with Settings slot + 42 px user card, Ubuntu/RobotoMono fonts, two columns only, `StrokeTransparency 0.55`, accent-derived `OnAccent`, `Surface 12,12,16`, `Elevated 24,25,32`, `Interactive 33,34,43`, `Input 17,18,24`, `Success 74,200,122`, `Warning 244,182,62`.

---

## 1. Direction

**Sapphire Edition is a quiet, dense, desktop-class panel.** Deep navy-black surfaces, one royal-blue signal colour, hairline borders, flat 8 px cards, a full-width topbar, and a compact 164 px sidebar. The interface should read as a finished developer tool: high information density without clutter, every control on the same grid, accent used only for state.

Design principles, in priority order:

1. **API is frozen.** Every public method, option, flag, theme name, and element handle from the original library keeps working. The redesign changes skin, layout, and layout constants only.
2. **Tokens first.** Colours come from the active theme; spacing, radii, type sizes, notifications, and motion use named constants at the top of the file.
3. **Flat by default.** Surfaces are distinguished by value steps (`Background` → `Surface` → `Elevated` → `Interactive`) and hairline strokes, not gradients, bevels, or glass. Gradients exist only as faded rules and the two colour-picker washes.
4. **One signal colour.** `Accent` marks the active tab, selections, ON state, focus, primary actions, progress, and the logo mark.
5. **Legible first.** Body text stays at 11 px or larger; core text pairs are checked for contrast (§4.3).
6. **Calm motion.** Motion confirms state changes only. No bounce, elastic, looping, or ambient animation.

---

## 2. Public surface

Unchanged contracts:

| Surface | Contract |
|---|---|
| `Library:CreateWindow(options)` | `Name, Icon, LoadingTitle, LoadingSubtitle, ToggleKeybind, Theme, SettingsTab, SecureMode, KeySystem, KeySettings, Discord, ConfigurationSaving` honoured; `Subtitle` added as an optional string |
| `Library:Notify(options)` | v2: `Title, Content, Duration` (nil → 5 s, `<= 0` persistent), `Type` (`info`/`success`/`warning`/`error`), `Icon`, `Image`, `Progress` (`0..1` or `true` indeterminate), `Id` (update in place), `Actions`, `OnDismiss`. Returns handle with `Holder`, `Card`, `Id`, `Type`, `Dismiss`, `Close`, `SetTitle`, `SetContent`, `SetProgress`, `SetType`. Active cap 5 with FIFO queue; hover pauses timer. `Library:GetNotificationHistory()` (newest-first, cap 50), `ClearNotificationHistory()`, `DismissAllNotifications()` |
| `Window` overlays | `SetTooltip(target, text\|fn, delay?)` → `{Remove}`; `ShowContextMenu(items, position?)` / `CloseContextMenu()`; `Dialog(options)` / `Confirm(options)` → handle `{Frame, Closed, Result, Close, SetTitle, SetContent, SetValue, GetValue}`; `LoadingOverlay(options)` → `{Frame, Closed, Close, SetTitle, SetText, SetProgress(n\|true\|nil)}`; `RegisterCommand(options)` / `UnregisterCommand(name)` / `OpenCommandPalette(query?)` / `CloseCommandPalette()` / `ToggleCommandPalette()` / `IsCommandPaletteOpen()`; `SetKeybindOverlay(bool)` / `ToggleKeybindOverlay()` / `RefreshKeybindOverlay()`; `SetWatermark(options\|string\|false)` → `{Frame, Closed, Close, SetText, SetSubtext}` |
| `Library:ChangeTheme(name\|table)` | built-in names `Default`, `Slate`, `Light`, `Amethyst`, `Ember`, `Emerald`, `Crimson`, `Nord`, `Mocha`, `Sunset`, `Cream`; custom tables merge onto `Themes.Default`; returns `boolean` |
| `Library:GetTheme()` | active theme name |
| `Library:SaveConfiguration(silent?)`, `Library:LoadConfiguration(silent?)` | schema version `3`; named profiles with flags, theme, layout, favorites, floating panels (see `docs/ARCHITECTURE.md`) |
| `Library:Destroy()` | full teardown of windows, elements, notifications, listeners, tweens, and the ScreenGui |
| `Library.Flags` | live map of flagged element values |
| `Library.Themes.Default / .Slate / .Light / .Amethyst / .Ember / .Emerald / .Crimson / .Nord / .Mocha / .Sunset / .Cream` | built-ins carry the full semantic set: 17 colour keys (§4.1), `StrokeTransparency`, `WindowTransparency`, `Radius`, `Name`; optional fields are filled by `normalizeTheme` |
| `Window` | `CreateTab`, `ChangeTheme`, `Minimize`, `Restore`, `Toggle`, `Notify`, `Destroy`; fields `Destroyed`, `ActiveTab`, `Tabs`, `Elements`, `Flags`, `State` |
| `Tab` | `CreateSection`, `CreateDivider`, `CreateLabel`, `CreateParagraph`, `CreateStat`, `CreateProgressBar`, `CreateConsole`, `CreateButton`, `CreateToggle`, `CreateSlider`, `CreateRangeSlider`, `CreateDropdown`, `CreateInput`, `CreateKeybind`, `CreateColorPicker`, `CreateCheckbox`, `CreateSegmented`, `CreateButtonRow`, `CreateGroup`, `CreateImage`, `CreateCode` |
| Elements | return `Container`, `Name`, `Flag`, `Callback` where applicable; `Get` / `Set` on Toggle, Slider, Dropdown, Input, Keybind, ColorPicker, ProgressBar, Stat, Console, Label, Paragraph; every element also carries the uniform lifecycle surface below |

Uniform element lifecycle (Stage 3, additive):

| Method / option | Contract |
|---|---|
| `el:SetVisible(bool)` | toggles `Container.Visible`; `opts.Visible` applied at creation |
| `el:SetDisabled(bool)` | sets `el.Disabled`, shows the 0.45 surface veil (Buttons dim their own painter instead) and blocks pointer input; `opts.Disabled` applied at creation |
| `el:SetDescription(text?)` | 11 px `SubText` sub-row under the title; grows the card by 18 px and calls the element's relayout hook (Toggle moves its track, Dropdown/ColorPicker reposition panels, Stat/Keybind move the right column); `""`/`nil` removes it |
| `el:OnChanged(fn)` / `opts.OnChanged` | registers a listener called with the same arguments as the legacy `Callback`; multiple allowed; `Set` (programmatic) and user interaction both fire it once |
| `el:SetValue(...)` / `el:GetValue()` | aliases for `Set` / `Get` on every element |
| `el:Destroy()` | removes the element from window/tab registries and flag map, destroys the container, and clears listeners; idempotent |

Additive, optional surface (all default off / degrade silently):

- `WindowOptions.Subtitle: string?` — topbar subtitle; default `"OllieUI"`.
- `ButtonOptions.Style: "Default" | "Primary" | "Danger"` and `ButtonOptions.Disabled: boolean?`.
- `Theme.AccentAlt`, `Theme.BackgroundAlt` — optional; derived from `Accent` / `Background` when omitted.
- `Theme.Success`, `Theme.Warning` — status tokens alongside `Danger`; filled from the base palette when a custom table omits them.
- `Library.Tokens` — read-only design tokens: `TextSize`, `Opacity`, `Metrics`, `Space`, `Radius`, `Motion` (same tables the library builds with, for developers writing custom controls).
- `Library.ThemeColorKeys` / `Library.ThemeNumberKeys` — accepted override keys (`Radius`, `WindowTransparency`, `StrokeTransparency` with their clamp ranges).
- `Library:SetThemeOverrides`, `GetThemeOverrides`, `GetThemeState`, `ApplyThemeState`, `ResetTheme`, `SaveThemePreset`, `DeleteThemePreset`, `ApplyThemePreset`, `ListThemePresets` — theme editor primitives (§11).
- `Library.Assets`, `Library.AssetOverrides`, `Library.AssetFolder`, `Library:SetAssetFolder(path)` — optional asset resolution (§8).
- Search empty state text (`No elements match "<query>".`) and result count caption (`N results for "<query>"`).

Single-file rule: all library logic stays in `MittensUI.luau`; no sibling `require` and no network calls except the optional key-system HttpGet.

---

## 3. Copy and labels

Short, technical, sentence case for controls, uppercase for group captions. No emoji, no exclamation marks, no marketing adjectives.

| Where | Text |
|---|---|
| Sidebar group caption | `NAVIGATION` |
| Section captions | user text rendered uppercase |
| Search placeholder | `Search features` |
| Empty search | `No elements match "<query>".` |
| Search caption | `1 result for "<query>"` / `N results for "<query>"` |
| Keybind capture | `Press a key` |
| Empty dropdown | `None` |
| Notification fallback title | `Notification` |
| Window default name | `OllieUI` (window options override) |

---

## 4. Colour

### 4.1 Built-in palettes

Hex values are exact; RGB triplets in parentheses. All eleven palettes carry the same 17 colour tokens; `Shadow` is `#000000` everywhere and `StrokeTransparency` is 0.55 on every shipped preset. Style tokens are filled or clamped by `normalizeTheme`.

**Default — "Sapphire" (deep navy-black + royal blue)**

| Token | RGB / Hex | Role |
|---|---|---|
| Background | `#060609` (6,6,9) | window panel, loading screen |
| BackgroundAlt | `#24262E` (36,38,46) | faint top wash (fades to transparent) |
| Surface | `#0D0E13` (13,14,19) | cards, mini bar |
| Elevated | `#191B23` (25,27,35) | card hover, buttons, inputs, toasts |
| Interactive | `#22232C` (34,35,44) | hover, tracks, chips, scrollbars, search |
| Input | `#12141B` (18,20,27) | text fields, console body |
| Text | `#E8E9F0` (232,233,240) | primary type |
| SubText | `#9A9CAE` (154,156,174) | secondary type, placeholders, icons |
| Accent | `#4E84FF` (78,132,255) | signal blue |
| AccentAlt | `#8CCDFF` (140,205,255) | secondary accent |
| OnAccent | `#0C0C0E` (12,12,14) | type/icons on Accent (luminance-derived) |
| Knob | `#FFFFFF` (255,255,255) | toggle knob, slider handle |
| Stroke | `#585C6E` (88,92,110) | hairline border colour |
| StrokeTransparency | `0.88` | hairline transparency at rest |
| Danger | `#EC5858` (236,88,88) | destructive/error accents, negative trends |
| Success | `#45C283` (69,194,131) | positive trends, success notices |
| Warning | `#E5AC4E` (229,172,78) | caution notices |
| Shadow | `#000000` (0,0,0) | window/loading shadow |

**Slate — "Obsidian" (greyscale graphite + silver)**

| Token | RGB / Hex | Token | RGB / Hex |
|---|---|---|---|
| Background | `#050506` (5,5,6) | SubText | `#9A9CAE` (154,156,174) |
| BackgroundAlt | `#303034` (48,48,52) | Accent | `#DEDEE4` (222,222,228) |
| Surface | `#0C0D0F` (12,13,15) | AccentAlt | `#787882` (120,120,130) |
| Elevated | `#18191C` (24,25,28) | OnAccent | `#0C0C0E` (12,12,14) |
| Interactive | `#222329` (34,35,41) | Knob | `#FFFFFF` |
| Input | `#131417` (19,20,23) | Stroke / Transp. | `#5C5C64` (92,92,100) / `0.88` |
| Text | `#E8E9F0` (232,233,240) | Danger | `#EC5858` (236,88,88) |
| Success / Warning | `#45C283` (69,194,131) / `#E5AC4E` (229,172,78) | Shadow | `#000000` |

**Light — "Paper" (cool white + cobalt)**

| Token | RGB / Hex | Token | RGB / Hex |
|---|---|---|---|
| Background | `#EEF0F5` (238,240,245) | SubText | `#5C6274` (92,98,116) |
| BackgroundAlt | `#FFFFFF` | Accent | `#2A58DC` (42,88,220) |
| Surface | `#FFFFFF` | AccentAlt | `#74A8FF` (116,168,255) |
| Elevated | `#ECEEF4` (236,238,244) | OnAccent | `#FFFFFF` |
| Interactive | `#E2E5EE` (226,229,238) | Knob | `#FFFFFF` |
| Input | `#F4F6FA` (244,246,250) | Stroke / Transp. | `#B0B6C6` (176,182,198) / `0.55` |
| Text | `#181A22` (24,26,34) | Danger | `#BD3434` (189,52,52) |
| Success / Warning | `#147644` (20,118,68) / `#8A5A00` (138,90,0) | Shadow | `#000000` |

**Additional presets (Stage 9.1)** — RGB triplets; every preset clears Text/Surface ≥ 7, SubText/Surface ≥ 4.5, Accent/Elevated ≥ 3, OnAccent/Accent ≥ 3, and all three status colours on Elevated ≥ 4.5, verified live by `tests/MittensThemesTest.luau`.

| Preset | Surface | Elevated | Text | Accent | Danger / Success / Warning |
|---|---|---|---|---|---|
| Amethyst | (15,12,24) | (27,22,42) | (234,230,246) | (154,110,255) | (240,92,118) / (72,200,146) / (246,190,84) |
| Ember | (20,14,12) | (34,24,20) | (244,232,224) | (255,122,54) | (240,86,86) / (94,200,124) / (250,192,76) |
| Emerald | (11,19,16) | (20,34,28) | (226,242,234) | (44,196,124) | (238,94,94) / (92,214,142) / (242,190,80) |
| Crimson | (17,11,14) | (29,19,24) | (244,228,232) | (236,74,106) | (246,96,96) / (76,198,140) / (246,186,86) |
| Nord | (18,23,29) | (30,38,47) | (230,238,246) | (102,196,226) | (236,96,112) / (88,204,154) / (240,192,92) |
| Mocha | (19,15,12) | (32,25,20) | (242,232,220) | (216,164,96) | (238,92,88) / (90,196,132) / (240,190,86) |
| Sunset | (17,12,23) | (29,20,38) | (242,230,246) | (246,104,176) | (244,94,104) / (80,200,146) / (246,190,90) |
| Cream | (255,250,242) | (238,230,218) | (38,32,26) | (148,78,20) | (178,46,44) / (20,116,66) / (132,86,6) |

### 4.2 Usage rules

- `Accent` is used for: logo glyph, active tab icon + left indicator, toggle ON track, slider fill, progress fill, input focus stroke, section marker dot, keybind listening chip, selected dropdown row tick/text, key-gate primary button, danger close hover, link-style notifications.
- Card rest fill is `Elevated`; card hover is the card shifting to `Elevated`/lighter step (`Surface` → `Elevated`, or `Interactive` where the builder reads better). Track/chip rest is `Elevated`; hover is `Interactive`.
- A thin top wash (`BackgroundAlt`, 170 px tall, 74% → 100% transparent) sits over the panel background. Do not stack washes or gradients elsewhere.
- `Danger` only on negative `Stat` trend, close-button hover, danger-styled buttons, and error/danger notification accents. `Success` and `Warning` are status accents only (positive trends, success/warning notices, validation states); never used as decoration.
- `OnAccent` is always chosen from `Accent` luminance: white wins whenever it clears 3:1 (Sapphire, Light, Amethyst, Ember, Crimson, Sunset, Cream); genuinely light accents fall back to dark ink (Slate, Emerald, Nord, Mocha). Never hand-set `OnAccent` in a custom theme — `normalizeTheme` recomputes it.
- Light themes get lighter shadow transparency (0.84) than dark themes (0.66).

### 4.3 Measured contrast (WCAG 2.1 relative luminance)

Values are computed from the palettes above by the same sRGB relative-luminance formula the theme engine uses.

| Pair | Default | Slate | Light | Floor |
|---|---|---|---|---|
| Text on Background | 16.71 | 16.83 | 15.23 | ≥ 7 |
| Text on Surface | 15.92 | 16.06 | 17.36 | ≥ 7 |
| Text on Elevated | 14.19 | 14.52 | 14.96 | ≥ 7 |
| Text on Interactive | 12.90 | 12.94 | 13.79 | ≥ 7 |
| Text on Input | 15.19 | 15.21 | 16.04 | ≥ 7 |
| SubText on Background | 7.46 | 7.51 | 5.33 | ≥ 4.5 |
| SubText on Surface | 7.11 | 7.17 | 6.08 | ≥ 4.5 |
| SubText on Elevated | 6.33 | 6.48 | 5.24 | ≥ 4.5 |
| SubText on Interactive | 5.76 | 5.77 | 4.83 | ≥ 4.5 |
| SubText on Input | 6.78 | 6.79 | 5.62 | ≥ 4.5 |
| Accent on Background | 5.85 | 15.21 | 5.22 | ≥ 4.5 |
| Accent on Surface | 5.57 | 14.51 | 5.95 | ≥ 4.5 |
| Accent on Elevated | 4.96 | 13.12 | 5.13 | ≥ 4.5 |
| Accent on Interactive | 4.51 | 11.69 | 4.73 | ≥ 4.5 |
| Accent on Input | 5.32 | 13.75 | 5.50 | ≥ 4.5 |
| OnAccent on Accent | 5.65 | 14.59 | 5.95 | ≥ 4.5 |
| Danger on Elevated | 4.99 | 5.11 | 4.89 | ≥ 4.5 |
| Success on Elevated | 7.61 | 7.78 | 4.89 | ≥ 4.5 |
| Warning on Elevated | 8.46 | 8.66 | 5.11 | ≥ 4.5 |

All standard pairs clear 4.5:1; `OnAccent` on `Accent` is now a measured ≥ 4.5:1 pair on every palette, so 12–13 px labels are safe without a minimum-size exception. Two floors are enforced in code, not just by palette choice:

- `normalizeTheme` recomputes `OnAccent = readableInk(Accent)` (white vs `#0C0C0E`, whichever contrasts more).
- `SubText` is blended toward `Text` (or the readable ink, whichever reaches the floor with less movement) via binary search until it clears 4.5:1 on `Surface`; stock values are untouched because they already pass.

Any palette edit re-runs the table.

### 4.4 Theme engine contract

- **Accepted keys.** Only `Library.ThemeColorKeys` (`Color3`) and `Library.ThemeNumberKeys` (numbers) are read from `ChangeTheme(table)`, `SetThemeOverrides`, `ApplyThemeState`, and saved config. Unknown keys and wrong types are dropped; a partial with zero valid keys returns `false` and leaves the theme untouched.
- **Clamps.** `Radius` rounds then clamps to 2–18; `WindowTransparency` to 0–0.6; `StrokeTransparency` to 0–1. Out-of-range numbers are clamped, not rejected.
- **Resolution.** `normalizeTheme` fills every field from the requested table, then `Themes.Default`, then hard fallbacks; missing `OnAccent`/`SubText` derivation always runs after merging, so a malformed config can never produce unreadable ink.
- **Family derivation.** Overriding a family root derives its children unless the same call supplies them explicitly: `Accent` → `AccentAlt` (35% toward white); `Background` → `BackgroundAlt` (12% toward the light/dark step); `Text` → `SubText` (42% toward the base background); `Surface` → `Elevated` (+6%), `Interactive` (+11%), `Input` (+3%) stepping toward white on dark surfaces and toward black on light surfaces. `SetThemeOverrides` clears earlier child overrides when a root changes without its child in the same call, so stale picks do not survive an editor move.
- **Presets and configs** store overrides only, never derived fields; loading runs them back through the same validation, so `GetThemeState()` → `ApplyThemeState()` is lossless for valid state and safe for hostile state.

---

## 5. Typography

| Constant | Font | Use |
|---|---|---|
| `FONT` | Ubuntu Regular (`FontFace`) | body, labels, paragraphs, inputs, notification content, captions |
| `FONT_MED` | Ubuntu Medium (`FontFace`) | card labels, buttons, tab labels, chips, dropdown options, profile name |
| `FONT_BOLD` | Ubuntu SemiBold (`FontFace`) | window name, page title, section captions, card titles, toast title, loading title, stat values |
| `FONT_CODE` | RobotoMono (`FontFace`) | numeric readouts, slider values, stat values, progress values, console lines, keybind names/capture, hex boxes |

`FontFace` objects are assigned directly (`FontFace = FONT` etc.); text measurement uses the matching `FONT_ENUM.*` enum.

Type scale: `LoadingTitle 21`, `PageTitle 16`, `Title 14`, `Control/Body 13`, `Section/Tab 12` (section captions render at 11 px uppercase, window title 15), `Caption 11`, `Footer 10`. Nothing below 10 px; minimum body text 11 px.

- Numeric readouts use `FONT_CODE` so digits do not jitter.
- Single-line labels truncate `AtEnd`; wrapped copy belongs in `Paragraph` or notification content.
- No fake letter-spacing.

---

## 6. Space, shape, depth

### 6.1 Geometry

| Constant | Value | Notes |
|---|---|---|
| `WINDOW_WIDTH` | 780 | panel width (default; minimum 560, `Window:Resize` up to 2400) |
| `WINDOW_HEIGHT` | 520 | panel height (minimum 380, `Window:Resize` up to 1600) |
| `SIDEBAR_WIDTH` / `SIDEBAR_COMPACT_WIDTH` | 164 / 56 | tab rail; compact rail below `COMPACT_WIDTH = 680` |
| `TOPBAR_HEIGHT` | 50 | brand, search, window controls |
| `PAGE_HEADER_HEIGHT` | 12 | header offset; normal tabs show no page title/caption |
| `ELEMENT_GAP` | 6 | page list spacing |
| `CARD_GAP` | 10 | column + card spacing inside a tab |
| `CARD_PAD_X` / `CARD_PAD_BOTTOM` | 12 / 12 | module card inner padding (header top 11 / bottom 10 / gap 3, options top 2 / gap 9) |
| `COLUMN_3_MIN_WIDTH` / `COLUMN_1_MAX_WIDTH` | 1e9 / 0 | two columns always; one column only below 300 px page width |
| `SUBTAB_HEIGHT` / `SUBTAB_PAGE_OFFSET` | 30 / 38 | sub-tab strip and page offset; `SEARCH_DEBOUNCE` 0.05 s |
| `FLOAT_WIDTH` / `MIN` / `HEADER_HEIGHT` / `PAD` | 260 / 180 / 34 / 10 | floating card panel (max 560) |
| `SPACE_1..5` | 4, 8, 12, 16, 20 | 4-pt grid |
| `NOTIFY_WIDTH` / `GAP` / `EDGE` | 300 / 8 / 14 | toast stack |
| page padding | column padding 1 top / 6 right / 14 bottom / 1 left | scrolling pages |
| `METRICS` (via `Library.Tokens.Metrics`) | Row 44, CardHeader 38, Button 34, SidebarRow 34 (UI row 30), IconButton 28, Chip 24, Search 190×28 (UI 200×28), Toggle 34×18 (UI 30×16, knob 10), HeaderTitleX 10, RowLabelX 12, RowRightX −12 | shared control measures |
| `TEXT_SIZE` (via `Library.Tokens.TextSize`) | LoadingTitle 21, PageTitle 16, Title 14, Control/Body 13, Section/Tab 12, Caption 11, Footer 10 | type scale (§5) |

### 6.2 Radii

| Token | Value | Applied to |
|---|---|---|
| `R_MICRO` | 4 | colour swatch, keycap pills, question chips |
| `R_CHIP` | 6 | search box, icon buttons, chips, inputs, keycaps, dropdown panel, picker |
| `R_CARD` | 8 | cards, buttons, dropdown options frame, console |
| `R_PANEL` | 12 | window panel, shadow, mini bar, toggle/hue track pills, picker, loading shadow overlap |
| `R_SHEET` / `R_WINDOW` | 12 / 12 | loading card, key-gate card, Discord card / main window panel |

Toggle knobs and slider handles use round radii (`R_PANEL` on small circles). No other radius literals.

### 6.3 Surfaces and borders

- **Panel**: `Background`, `R_PANEL`, 1 px `Stroke` at `StrokeTransparency`; shadow offset 8 px down, `Shadow` at transparency 0.66 dark / 0.84 light.
- **Cards**: flat `Surface` fill at rest, `Elevated` on hover, 1 px hairline stroke; radius `R_CARD`; no per-card shadow.
- **Top wash**: `BackgroundAlt` over the top 170 px, clipped to panel corners, gradient transparency 0.74 → 0.9 → 1.
- **Rules**: topbar underline, sidebar vertical edge, page underline, and section trailing rules use 1 px `Stroke` lines with transparent gradient ends. Full-width dividers use a flat 1 px `Stroke` line.
- **Focus**: search box, inputs, and key-gate field swap stroke to `Accent` at ~0.2 transparency; no glow.
- **No blur, no glass, no inner shadows, no multi-layer shadows.**

### 6.4 Interaction states

Every interactive control has a hover state, a press state where it is a button/tile (buttons scale to `PRESS_SCALE = 0.985` on `MouseButton1Down`, releasing back to 1), and disabled state (`OPACITY.Disabled = 0.45` transparency, `SubText` label) where supported. Opacity tokens live in `Library.Tokens.Opacity`: `Disabled 0.45`, `Hint 0.6`, `Focus 0.2`, `HairlineHoverDelta 0.08`. Hit targets: full-row cards (44 px tall), icon tiles 28×28, slider full-width drag bar, dropdown header full-width, notification actions 24 px tall.

---

## 7. Component anatomy

### 7.1 Window chrome

- **Root**: 780×520 centered in the viewport (minimum 560×380), hidden until loading/key flow completes; appears with `UIScale` 0.94 → 1.0 over `MOTION.Show` (0.30 s Quint Out). `Window:Resize(width?, height?)` resizes the panel in place within 560–2400 × 380–1600, clamps to the viewport and re-runs column relayout.
- **Topbar** (0..52): left logo glyph 20 px (`Icon` option or `"zap"`) at x=27, window `Name` 15 px `FONT_BOLD`, `Subtitle` 11 px `SubText`; right: search field 190×28 (`Elevated`, `R_CHIP`, search icon left, clear button when non-empty, placeholder `Search features`), minimize tile 28×28 at −74, close tile 28×28 at −42 (close hovers to `Danger` wash). Topbar bottom hairline fades at both ends.
- **Sidebar** (x=0..164 below topbar): no group caption (hidden); scrolling tab list at y=0 height `(1,0,1,-94)`, row gap 3; tab row 30 px `R_CARD` (`Elevated` @ 0.15 selected / 0.60 hover / 1.0 idle), icon 15 px at x 12 + label 13 px `FONT_MED` at x 36; selected row `Text` label + `Accent` icon, idle `TextDim` label + `TextMuted` icon, hover `Text` + `TextDim`, with a 3×16 `Accent` sliding indicator on the left. Compact rail (under 680 px wide): 56 px wide, row labels hidden, icons centred at x 10.5 / y 7.5.
- **Sidebar bottom block** (94 px pinned at the bottom, padding 6/10/10/10, gap 6): a 30 px Settings row (`_sidebarSettingsSlot`) above the 42 px `UserCard` (`Elevated` @ 0.40 idle / 0.25 hover, `R_CARD`) with a 28 px round avatar (local player headshot via `GetUserThumbnailAsync`, falling back to a `user` icon), display name 12 px SemiBold, `@username` 10 px `TextMuted`. In compact mode the card stays visible, name/handle hide, avatar moves to x 7 → x 4.
- **Page header**: title 16 px bold at x=`SIDEBAR_WIDTH+20`, caption 11 px `SubText` (`N elements` or search count), hairline at bottom.
- **Pages**: scrolling area fills the rest of the window; scrollbar 4 px `Interactive`.
- **Search view**: replaces pages while a query is active; adopts matching module cards (including across tabs and sub-tabs, matching titles, descriptions, tab/sub-tab names, and control names/descriptions) into the dedicated search grid, shows `Search` as the title, result count as caption, and an inline empty-state label with no illustration when nothing matches. Collapsed matched cards expand for the result and collapse again on clear/exit; each adopted card shows a 10 px `Accent`-muted source caption `Tab › SubTab` above its title. Matching controls get the accent highlight outline. Clearing search returns every card home, restores collapsed state, and restores the active page title/caption. `Ctrl+F` focuses the box, `Esc` clears it.
- **Sub-tab strip**: pills are auto-width text buttons in a horizontal scrolling strip with 13 px side padding and 6 px gap; optional 12 px icon left of the label. Active pill is `Accent` fill with `OnAccent` bold label; inactive pills are transparent with `SubText`, hover washes `Interactive`; state changes tween with `MOTION.SubTabFade` (0.18 s). Pointer drag scrolls the strip past a 5 px threshold.
- **Sidebar navigation chrome**: the active-tab bar is a sliding 3×16 `Accent` `R_MICRO` indicator positioned at the active row's vertical centre and tweened between rows. When a window has more than 6 user tabs (or `SidebarFilter = true`), a 26 px filter field appears at the top of the sidebar and the tab list shifts down 32 px; matching is case-insensitive on tab and sub-tab names and section captions hide while filtering. `CreateTabSection` captions are 10 px bold uppercase `SubText` rows with 22 px height.
- **Mini bar**: 256×52 `Surface` gradient plate, `R_PANEL`, hairline; 32 px gradient accent chip with 18 px white logo, bold 13 px name with 10 px `TextMuted` "Minimized" status, restore and close tiles 28×28. Fixed to the horizontal centre of the top edge and re-pinned whenever the viewport changes.
- **Loading screen**: full-bleed `Background`; centered 360×240 `Elevated` card `R_SHEET`, hairline + shadow; 60×60 `Interactive` icon plate `R_SHEET`; 21 px bold title, 11 px subtitle, progress track and `Accent` fill. Sequence timing unchanged.
- **Key gate overlay**: dim backdrop, centered ~380 px `Elevated` card `R_SHEET` with hairline + shadow, 18 px bold title, 12 px subtitle/note, `Input`-style key field with `Accent` focus hairline, primary accent button, optional Discord secondary.
- **Discord modal**: same card language as key gate; invite box, primary accent copy/continue button, neutral continue button.
- **Settings tab**: built from the standard elements (`Dropdown` for theme, toggles/sliders for interface and configuration, persistence section); no bespoke chrome. Includes the local-player profile footer.

### 7.2 Notifications (toasts)

- Card width 300 (`NOTIFY_WIDTH`), `R_CARD`, `Elevated` at 0.04 transparency; stack gap 8 px, right/top edge 14 px. Type accent layers: a diagonal type-coloured gradient wash fading into the surface, a 2 px top hairline gradient fading at both ends, and a 1 px border tinted 65% toward the type colour (hover brightens it to 0.05 transparency and pauses the timer). No left side rail — the card keeps a clean left edge around the tinted icon chip.
- Top-right of screen, above the UI; stacking order newest on top; slide-in from right `Quart Out 0.45 s`, slide-out `Quart In 0.35 s`.
- Left icon sits in a 30×30 type-tinted chip (`R_CHIP`, 0.82 transparency) with a matching tinted stroke; title at x 52, 13 px bold `Text`; content 12 px `SubText` wrapped, clamped height; toasts without content drop the content block and shrink to title + actions + padding; close tile 22×22 top-right with `R_CHIP` hover wash.
- `Actions`: row of 24 px chips, `R_CHIP`, rest `Interactive`, hover tuned by surface lightness (light themes darken, dark themes lift to `Elevated`), 11 px `FONT_MED` label, padding 10; click runs callback and dismisses.
- `Duration > 0` auto-dismisses (default 5 s); `Duration <= 0` persists until closed/action. Hovering the card pauses the countdown.
- `Type` maps to a semantic accent color and default glyph: `info` → `Accent`/`info`, `success` → `Success`/`check`, `warning` → `Warning`/`warning`, `error` → `Danger`/`alert`. The wash, hairline, icon chip, border, progress track/fill, and glyph all follow the type color and repaint on theme changes and live `SetType`.
- `Progress`: `0..1` renders a 3 px determinate bar in the reserved bottom strip with a type-coloured gradient fill over a 0.72-transparency tinted track; `true` renders an indeterminate looping fill; `nil`/`false` hides the strip. `SetProgress` updates live.
- `Id`: re-calling `Notify` with the same `Id` updates the existing toast and history entry in place instead of spawning a duplicate. At most 5 toasts are active; further notifications queue FIFO and mount when a slot frees. Prompt dismissal slides out and pumps the queue.

### 7.3 Buttons

- 34 px tall, full width, `R_CARD`, centered 12 px `FONT_MED` label, 1 px hairline.
- `Default`: rest `Elevated`; hover `Interactive`; pressed darkens toward `Shadow`; hairline brightens on hover.
- `Primary`: fill `Accent`, text `OnAccent`, no stroke; hover blends 10% toward `Text`; pressed blends 18% toward `Shadow`.
- `Danger`: fill `Elevated`, `Danger` label and stroke; hover blends fill 16% toward `Danger`.
- `Disabled`: 0.45 transparency on fill and label, `SubText` label, no interaction.
- Press scales the whole button to 0.985 over 0.08 s `Quart Out`, release returns over 0.10 s.
- Console `Clear` chip: 46×24, `R_CHIP`, same neutral states.

### 7.4 Inputs and controls

All single-line controls sit on a 44 px flat card (`Surface`, `R_CARD`, hairline, `Elevated` on hover, label at x=12 in 13 px `FONT_MED` or regular per builder, right control cluster inset 12 px).

| Element | Anatomy |
|---|---|
| **Toggle** | 34×18 pill track (`R_PANEL`), 12 px knob inset 3, travel x=3 → 19. Off: track `Elevated` + hairline, knob `Knob` (on light themes the off track deepens 55% toward `SubText` so the white knob stays legible); on: track `Accent`, no visible stroke; 0.16 s `Quart Out` tween. Full card is the hit target. |
| **Slider** | 64 px card; label left, clickable value readout right in 12 px `FONT_CODE` `SubText` with suffix (click opens an inline `Input`-toned numeric editor; Enter/blur snaps to the step, junk snaps back); track 4 px tall `Interactive` inside a 30 px drag area, fill `Accent`, handle 12 px circle `Knob` with accent ring; 10 px min/max captions below the track (`ShowRange = false` hides them); drag moves the handle on the same frame with no tween; `Set` clamps and snaps to `Increment`. |
| **Dropdown** | 44 px header card; selected value right-aligned 12 px `FONT_MED` `Text` or `SubText` when `None`, chevron 11 px rotates/updates on expand; when the list has more than 8 options a 30 px filter field with live `Text` filtering appears above the list; expanded panel `Elevated`, `R_CARD`, hairline, inner padding 4, rows 30 px with hover `Interactive`, capped at 8 visible rows in a `ScrollingFrame`; the card grows in place to fit and the page scrolls any overflow; selected row uses `Accent` text plus a 6×6 `Accent` dot at the right edge; `MultipleOptions` toggles the dot per row and shows a comma-joined selection; `Set` accepts only listed options (unknown values keep the current selection); `SetOptions` rebuilds the list, resets the filter, and does not fire callbacks; opening one closes the previous. |
| **Input** | 72 px two-row card; label on top, full-width TextBox beneath (`Input` fill, `R_CHIP`, hairline), 12 px text, placeholder `SubText`; focus swaps stroke to `Accent`; optional 20 px clear button (`ClearButton = false` hides it) shows when text is non-empty and clears + fires on click; `NumbersOnly` sanitizes digits, `Min`/`Max` clamp numeric values via `formatNumber`; `Validate(value)` may return `false` (reject, keep previous) or a string (transform); `RemoveTextAfterFocusLost` clears the displayed text on blur while keeping the value. |
| **Keybind** | 44 px card; keycap chip right, 24 px tall, min width 44 px and auto-sized to text, `R_CHIP`, `FONT_MED` 12 px; rest `Elevated`, hover `Interactive` + stronger hairline; capturing state `Accent` fill, `OnAccent` text, label `Press a key`; left click captures next key/mouse button, right click clears (`None`); a mouse press while the cursor is over a keybind chip is never recorded as a key, so mouse buttons are bound by clicking anywhere off a chip; `Set`/`CurrentKeybind` accept an `Enum.KeyCode`, enum key name, `MouseButton1..3`, `"LeftControl + K"` strings, or a table of parts; canonical combos join with `+` (`"LeftControl+K"`), unknown parts drop, nothing valid becomes `"None"`. `Mode = "Always"` (default, legacy: fires `true` on press), `"Hold"` (fires `true` while held, `false` on release; legacy `HoldToInteract = true` maps here), `"Toggle"` (alternating `true`/`false`; active state shows an accent stroke); capture waits out modifier-only presses, then records held modifiers plus the main key; `OnKeyChanged(combo)` fires on key changes; `OnChanged` receives the new combo. Capture is owned by `win._capturingKeybind`. |
| **ColorPicker** | 44 px card; right swatch chip 104×24 `R_CHIP` (`Input` fill, hairline) containing a 12×12 rounded swatch (`R_MICRO`), 11 px uppercase hex label, and 11 px chevron; clicking the chip copies `RRGGBB` to the clipboard when available and briefly shows `Copied`; label width leaves 8 px clear of the chip; expanded panel `Elevated` fills the card at 214 px tall: 236×140 SV square (`R_CHIP`) built from base hue + white/black `UIGradient` washes, 236×12 hue bar clipped to its radius with a rainbow gradient, white-ringed markers; right column holds R/G/B fields, Hex field, and `H:%d° S:%d%% V:%d%%` readout; a rounded preview tile fills the right column below the fields; `Set` and `_silentSet` accept `Color3` or a hex string (`#RRGGBB`/`RRGGBB`); invalid input is ignored and the UI repaints the current value; opening one picker/dropdown closes the previous; disabled collapses and blocks editing; description repositions the whole panel by 18 px. |
| **Stat** | 44 px card; name left; delta and value flush right: trend sits at the right edge -12 in `FONT_CODE` 11 px (`+`-prefixed positive trends in `Accent`, `-`-prefixed negative in `Danger`), value sits immediately left of the trend with an 8 px gap in `FONT_CODE` 13 px `Text`; widths are measured with `TextService:GetTextSize` so long values never overlap the trend. |
| **ProgressBar** | 44 px card; name left, value readout `FONT_CODE` 11 px `SubText` right; track 4 px `Interactive`, fill `Accent`, clamped 0..1; `Set` tweens 0.15 s `Quart Out`. |
| **Console** | Card with header row (name + `Clear` chip) and recessed `Input`-toned log body, `R_CARD`, `FONT_CODE` 11 px; line kinds: `Text` (default), `Accent`, `SubText`, `Danger`; `MaxLines` bounded; auto-scrolls to newest; `Log(text, kind)`, `Clear()`. |
| **Section** | 26 px row; 5×5 `Accent` dot (`R_MICRO`-adjacent 2 px radius) at left, uppercase label 11 px `FONT_BOLD` `SubText` at x=15, trailing 1 px hairline starting 12 px after measured text and fading to transparent. |
| **Divider** | 9 px row, 1 px `Stroke` line inset 4 px each side at `StrokeTransparency + 0.03`. |
| **Label** | 26 px row, 13 px `FONT` `Text`; optional 16 px icon at x=10 with text shifted to x=24; `info` is a plain label (no special chip art). |
| **Paragraph** | Oasis auto-height box (`Elevated` @ 0.35, `R_CHIP`, no stroke), padding top 9 / right 10 / bottom 10 / left 32 with icon else 10, gap 3; icon 14 `Accent` at (11,10); title 12 px SemiBold `Text` (accepts `Title` or `Name`); body 11 px `TextDim` wrapped RichText. Height is measured against the live content width so wrapped text never over- or under-sizes the box; `SetContent` aliases `Set`. |
| **Checkbox** | 40 px card; 18×18 box at x=12 (`R_CHIP`, `Input` fill, hairline; `Accent` fill + check icon 12 px `OnAccent` when on); label at x=40 in 13 px `FONT_MED`; full card is the hit target with hover wash; 0.14 s `Quart Out` fill tween; `Set`/`Get` boolean, `Flag` writes bool, `_silentSet` for config. |
| **RangeSlider** | 64 px card; label left, readout `lo – hi` + suffix right in `FONT_CODE` 11 px `SubText`; 4 px `Interactive` track with `Accent` fill between two 12 px `Knob` handles ringed in `Accent`; 30 px hit area; pointer picks the nearest handle and drags live with no tween; `Range`, `Increment`, `Suffix`, `CurrentValue = { lo, hi }`; values snap, clamp, and swap if inverted; `Set({lo,hi})` / `Set(lo,hi)` / `Get()` returns `{ lo, hi }`; flag holds a table `{lo, hi}`. |
| **Segmented** | Named variant 74 px card (title 32 px + 30 px pill strip) or unlabeled 44 px card; track `Input` fill `R_CHIP` hairline; sliding `Accent` indicator tweened 0.16 s `Quart Out`; labels 11 px `FONT_MED`, active `OnAccent`, hover `Text`; `Options` are strings or `{ Name, Value }`; `Set` accepts value string or 1-based index, invalid input is ignored; flag holds the value string. |
| **ButtonRow** | Transparent 34 px row of 1–4 equal-width buttons (`gap 6`, `R_CARD`, hairline) using the button style set: `Primary` (`Accent`/`OnAccent`), `Danger` (`Danger` label + stroke wash), `Default` (`Elevated`/`Interactive`); optional 13 px icon at x=10; `Buttons` array entries accept `Name/Text/Label`, `Style`, `Icon`, `Disabled`, `Callback`, `Value`; exposes `el.Buttons` handles with `Trigger`, `SetDisabled`, `SetText`, `GetText`, and `el:GetButton(indexOrName)`; description adds a custom 18 px row (total 52 px). |
| **Group** | Collapsible in-card container (`Elevated`, `R_CARD`, hairline, clipped); 34 px header (48 px with description): chevron at x=10 (`chevron-down` expanded / `chevron-right` collapsed), title at x=28 `FONT_MED` 13 px; body clip hosts a `UIListLayout` stack (padding 6, inner side padding 6) with an empty-state hint until the first child is created; collapse/expand tweens card and body over `MOTION.Collapse` `Quart Out`; `Create<Kind>` factories on the group (every element except Group) register children in the page's `_elements` and `Library._elementsByFlag`; `Collapse`, `Expand`, `Toggle`, `SetCollapsed`, `IsCollapsed`; destroying the group destroys its children first. |
| **Image** | Card clipped to `R_CARD`; `Height` (56–360 px) image well filled `Input` with `Fit` or `Crop` (`Aspect = "crop"`); placeholder icon + `No image` label until an asset resolves (`Image`/`AssetId`/`Asset` accept number, digit string, or `rbxassetid://`); optional 24 px caption row below; `SetImage`, `SetCaption`, `Set`/`Get`; description grows the card by 18 px below the caption. |
| **Code** | Card with optional 32 px header (title left, uppercase language caption, 24×24 copy chip with brief `COPIED` status) and a recessed `Input`-toned scroller (`Height` 80–360 px, 4 px scrollbar); line-number gutter `FONT_CODE` 12 px `SubText`; body `TextLabel` or editable multi-line `TextBox` (`Editable = true`, `ClearTextOnFocus = false`, debounced relayout); long lines clipped at 400 chars, display capped at `MaxLines` (400) with an explicit `-- … N more lines not shown` marker; `SetCode`/`GetCode`/`Set`/`Get`; editable text changes update the value and fire `OnChanged`; `SetDisabled` blocks editing and releases focus. |

### 7.5 Layout rules

- One page = a `UIListLayout` vertical stack with `ELEMENT_GAP = 8` and page padding (8, 16, 16, 20). `Section` and `Divider` participate in the same list via LayoutOrder.
- Every card in a page shares the same width (`UDim2.new(1, 0, ...)`) and 12 px side inset is handled by page padding, never per-card margins.
- Minimum card height is 44 px; controls never overflow the card vertically.
- Tab switching swaps the visible page instantly and updates page title/caption; optional 0.10 s fade only.
- Settings tab is appended last regardless of creation order.

---

## 8. Assets, icons, and fallback

- `Assets/` is an optional pack: `Assets/assets.json` plus PNG plates/icons. Resolution order for a slot: `Library.AssetOverrides[slot]` → `Library.Assets[slot]` → `assets.json` entry → `getcustomasset((Library.AssetFolder or "Assets") .. "/" .. file)` → `nil`.
- Sapphire Edition draws its surfaces procedurally (flat fills, radii, strokes, gradients only as allowed in §6.3). The 9-slice plate helpers (`attachPlate`, `createAssetImage`) remain available but are not attached to cards/buttons in this skin.
- Icons use `createIcon`: resolved image when a pack icon exists, otherwise a monochrome `ICON_GLYPHS` fallback from a non-emoji geometric set (BMP arrows, geometric shapes, technical symbols; no codepoints ≥ U+1F000, no variation selectors, no ZWJ). Default fallback glyph is `◆`.
- `Assets/build_assets.py`, `Assets/assets.json`, and `Assets/icons/*.png` remain in the tree as the optional pack.
- No code path may error when `Assets/` is absent.

---

## 9. Motion

| Interaction | Duration | Easing |
|---|---|---|
| Window show scale 0.96 → 1 | 0.18 s | Quart Out |
| Page switch fade (optional) | 0.10 s | Linear |
| Press scale 0.985 | 0.08 s down / 0.10 s release | Quart Out |
| Toggle knob + track | 0.16 s | Quart Out |
| Slider fill/handle (`Set`) | 0.12 s | Quart Out |
| Progress `Set` | 0.20 s | Quart Out |
| Toast in | 0.35 s | Quart Out |
| Toast out | 0.22 s | Quart In |

Banned: `Back`, `Elastic`, `Bounce` easing; loops, pulses, shimmer, floating, animated gradients; card lift/translate on hover; ripples. Tweens go through the window maid and are cancelled on destroy.

---

## 10. Accessibility and input

- Contrast floors per §4.3 (with the documented Default accent-fill note).
- Every control is reachable by mouse/touch; sliders also support drag beyond the track; TextBoxes show a visible focus stroke.
- State is never colour-only: active tab has indicator + fill + icon tint; selected dropdown row has dot + text colour; toggles change knob position; stats carry sign prefix.
- Keyboard capture listens on `UserInputService.InputBegan` with a bounded capture state and always clears the capturing flag on release, window close, or destroy.
- Window drag handles: topbar title region (300×52) and sidebar header row (26 px, never covering the tab list); drag clamps to keep at least 80 px visible horizontally and the topbar on-screen vertically.
- `ToggleKeybind` (default `RightShift`) swaps between the main window and the 256×52 top-centre mini bar: an open main window minimizes to the mini bar, and pressing again restores the main window (the mini bar's own close tile still hides it).
- ScreenGui uses `IgnoreGuiInset = true`, high `DisplayOrder`, `ResetOnSpawn = false`, and cleans up on `Destroy`.

---

## 11. Configuration and lifecycle

- `CONFIG_SCHEMA_VERSION = 3`; saved payload: `{ SchemaVersion, Active, Autoload, Profiles, Presets }`. Each profile holds `Flags`, `Theme` (`Base` + `Overrides`), `Layout` (ordered card IDs per column, per sub-tab), `Favorites`, `Floating` (card ID → panel position), `Collapsed`, `Subtabs`, `ActiveTab`, and `ToggleKeybind`. v1/v2 flat files migrate to a `default` profile on first read.
- `Color3` values serialize as `{ __type = "Color3", R, G, B }`; enum values serialize by name; nested tables preserved.
- Auto-save debounces 1.2 s after the last flagged change; manual `SaveProfile(name)` / `SaveConfiguration()` writes immediately; `silent = true` suppresses the notification.
- Writes are atomic where the executor supports it (temp file then rename); missing file loads false cleanly; corrupt file is backed up to `<file>.corrupt` and defaults stay in place with a notification.
- Loading a profile applies theme, toggle keybind, layout, favorites, floating panels, collapsed cards, and flagged element values through silent setters so callbacks do not fire; `Library.Flags` and the UI are restored together. `Window.Config` (`ConfigManager`) exposes `Save`, `Load`, `Delete`, `Rename`, `List`, `GetActive`, `GetAutoload`, `SetAutoload`, `Refresh`, `Export`, `Import`.
- `Library:Destroy()` closes every window, runs window maids (disconnecting inputs, theme listeners, cancelling tweens), clears `_windows`, `_elementsByFlag`, and flags, destroys the ScreenGui, and leaves no stray connections.
- `ChangeTheme` rebinds every theme-bound property immediately; custom tables are validated field-by-field (unknown keys and wrong types dropped, numbers clamped), merged onto the chosen `Base` palette (default `Default`), and passed through `normalizeTheme` so omitted fields (`AccentAlt`, `BackgroundAlt`, `Success`, `Warning`, `OnAccent`, `SubText`) resolve safely (§4.4); theme changes are not tweened. `Window`'s theme channels now submit family roots only (`Accent`, `Background`, `Surface`, `Stroke`, `Text`, `WindowTransparency`, `Radius`) and rely on this derivation instead of hand-computing child colours.
- `Window:Minimize()` / `Restore()` swap between the main panel and mini bar; `Window:Toggle()` toggles full state (including the mini bar); `ToggleKeybind` calls `_toggleKeybindMain()`, which minimizes an open main window to the mini bar and restores the main window from minimized or hidden.
- Theme Editor v2 (Stage 4D): per-channel reset maps editor channels to override families (Accent → Accent/AccentAlt/OnAccent, Background → Background/BackgroundAlt, Surface → Surface/Elevated/Interactive/Input, Border → Stroke, Text → Text/SubText, Transparency → WindowTransparency, Radius → Radius) and removes only that family's overrides before recompute. `ExportTheme()` returns the `GetThemeState()` JSON; `ImportTheme(json)` rejects empty/malformed JSON and JSON missing both `Base` and `Overrides`, then applies through `ApplyThemeState` validation. Config export/import copies the profile JSON to the clipboard when `setclipboard` exists and writes/parses through `ExportProfile` / `ImportProfile`.

---

## 12. Files and verification

| File | Role |
|---|---|
| `MittensUI.luau` | single-file library (Sapphire Edition) |
| `Example.luau` | full API tour; three tabs, every element, theme cycle, notifications, config, destroy |
| `docs/DESIGN.md` | this spec |
| `docs/ARCHITECTURE.md` | module-card architecture: ModuleCard, ColumnLayout, SubTab, Favorites, FloatingPanel, ThemeEditor, ConfigManager |
| `src/` + `tools/build_lib.py` | source fragments and single-file builder (`python tools/build_lib.py` → `MittensUI.luau`) |
| `tools/compile_check.luau` | Lune syntax gate |
| `tools/verify_ui.py` | legacy Bench Edition harness (dead: targets retired `Rayfield.luau`; not part of the gate) |
| `tools/slice_window.py`, `tools/extract_fragments.py` | stale one-off scripts that can overwrite fragments; do not run |
| `Assets/` | optional plate/icon pack and build script |

Gate for any change:

```bash
lune run tools/compile_check.luau -- MittensUI.luau Example.luau
```

Live checks: load `Example.luau`, walk every tab and element, expand dropdown and colour picker, search with matches and empty query, minimize/restore, switch Default/Slate/Light and a custom theme missing `AccentAlt`/`BackgroundAlt`, save/load config, fire a notification with actions, and destroy cleanly.

---

## 13. Definition of done

1. `MittensUI.luau` and `Example.luau` compile clean via the Lune command above.
2. Public API from §2 intact; `Example.luau` runs without code changes to its API usage.
3. Built-in themes expose all 17 colour keys + `Name` + style tokens; custom theme merge works with missing optionals, hostile values are dropped/clamped, and `OnAccent`/`SubText` contrast floors (§4.3) hold after any override, import, or config load.
4. No emoji codepoints, no TODO/stub/placeholder comments, no runtime errors when `Assets/` is absent.
5. Radii, fonts, spacing, and motion come from named constants; no inline font/magic colour assignments outside the theme tables.
6. Every component in §7 renders on the shared 44 px card grid with consistent hover/press/focus states.
7. Search, minimize/restore, notifications, config round-trip, theme switching, and destroy all verified live.
8. Stage 4C live harness (`MittensStage4CTest.luau`, 79 pass / 0 fail): pill icons/labels/active tween, theme repaint, auto and forced sidebar filter, sub-tab name matching, tab sections, cached search index, description/control/cross-tab/sub-tab matches, expanded-collapsed restore, source captions, `SetDescription` index invalidation, nav indicator centring, `FocusSearch`, 120-card fixture timing (index 1.2 ms, single search 1.4 ms, broad 120-card search 50.5 ms), and destroy cleanup.
9. Stage 4D live harness (`MittensStage4DTest.luau`, 44 pass / 0 fail): `ThemeEditor` channel reset (single family cleared, siblings kept, aliases, no-op false), theme JSON export/import (valid round-trip, malformed/empty/shapeless rejection, base palette switch), Settings UI wiring (reset dropdown, theme/config JSON inputs), ConfigManager export → delete → import under a new name → load restores flags, bad config JSON rejected, destroy cleanup. Test run also caught and fixed a dot-call bug in `Library:ImportProfile` (`_writeConfigFile` needed `self:`).
