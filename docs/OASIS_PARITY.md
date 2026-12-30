# OasisUI Parity Spec (1:1 visual + interaction target)

Reference clone: `C:\Users\ADMIN\AppData\Local\Temp\opencode\OasisUI\src`
MittensUI source fragments: `src\*.luau` (built into `MittensUI.luau` by `python tools/build_lib.py`).

Hard rules for every implementation pass:

- Edit only your assigned `src\*.luau` fragments. Never edit `MittensUI.luau` directly.
- Never rename or remove existing public methods, fields, window/tab/card/element object fields, or callbacks. Tests and `06_api.luau` read them (`_frame`, `_body`, `_header`, `_collapsed`, `_subs`, `_activeSub`, `_sidebarButton`, `_pill`, `_strip`, `_layout`, `_searchBox`, `_navIndicator`, `_tabTitleLabel`, `_tabCaptionLabel`, `_elements`, `Container`, `_baseHeight`, `_veil`, `_descLabel`, `_tooltip`, ...).
- Do not run `tools/build_lib.py` (shared output file — the lead builds). You may syntax-check your fragments:
  `lune run tools/compile_check.luau -- src/your_file.luau`
- Fonts are `FontFace` objects now: assign `FontFace = FONT | FONT_MED | FONT_BOLD | FONT_CODE`. For `TextService:GetTextSize` use `FONT_ENUM.FONT | FONT_ENUM.FONT_MED | FONT_ENUM.FONT_BOLD | FONT_ENUM.FONT_CODE`.
- Do not introduce new globals/dependencies. Reuse helpers already present in earlier fragments.
- Keep everything bounded (loops, text measurement caches, no RenderStepped loops where a tween or event works).
- Report: files modified, summary of changes, anything you could not implement, tests run.

## Already applied in `01a_services_themes.luau` / `01b_library_core.luau` (lead)

### Theme tokens (resolved in `Library._theme`)

| key | Sapphire |
|---|---|
| Accent | 78,132,255 |
| AccentAlt | 140,205,255 |
| Background | 6,6,9 |
| BackgroundAlt | 36,38,46 |
| Surface | 12,12,16 |
| SurfaceHover | 20,20,26 (alias, derived) |
| Elevated | 24,25,32 |
| ElevatedHover | 33,34,43 (alias, derived) |
| Interactive (legacy alias of hover) | 33,34,43 |
| Input | 17,18,24 |
| Stroke | 88,92,110 |
| Divider | 52,54,66 (alias) |
| Text | 232,233,240 |
| SubText / TextDim | 152,154,168 (alias TextDim) |
| TextMuted | 98,100,114 (alias) |
| OnAccent | 255,255,255 (dark on light accents) |
| Success / Warning / Danger | 74,200,122 / 244,182,62 / 236,88,88 |

Style defaults: `WindowTransparency 0.06`, `StrokeTransparency 0.55`, `Radius 8`.
Bindable keys: all of the above exist on `Library._theme`, so `win:_bind(obj, prop, "Divider" | "TextMuted" | "TextDim" | "SurfaceHover" | "ElevatedHover")` works.
Tint constants available in fragments: `SURFACE_TRANSPARENCY = 0.30`, `ELEVATED_TRANSPARENCY = 0.15`, `WINDOW_TRANSPARENCY = 0.06`.

### Fonts

- `FONT` Ubuntu Regular, `FONT_MED` Ubuntu Medium, `FONT_BOLD` Ubuntu SemiBold, `FONT_CODE` RobotoMono.
- `FONT_ENUM.*` for TextService measurement.

### Constants (in `01a`)

- Window `780×520`, min `560×380`, `SIDEBAR_WIDTH 164`, `TOPBAR_HEIGHT 50`, `PAGE_HEADER_HEIGHT 12`, `SIDEBAR_COMPACT_WIDTH 56`, `COMPACT_WIDTH 680`.
- `CARD_GAP 10`, `CARD_PAD_X 12`, `CARD_PAD_BOTTOM 12`, `CARD_OPTIONS_PAD_TOP 2`, `CARD_OPTIONS_GAP 9`.
- `SUBTAB_HEIGHT 30`, `SUBTAB_PAGE_OFFSET 38`.
- `FLOAT_WIDTH 260`, `FLOAT_MIN_WIDTH 180`, `FLOAT_HEADER_HEIGHT 34`, `FLOAT_PAD 10`.
- `COLUMN_3_MIN_WIDTH 1e9`, `COLUMN_1_MAX_WIDTH 0` — pages are always 2 columns (Oasis).
- `NOTIFY_WIDTH 300`, `NOTIFY_GAP 8`, `NOTIFY_EDGE 14`.
- `R_MICRO 4`, `R_CHIP 6`, `R_CARD 8`, `R_PANEL 12`, `R_SHEET 12`, `R_WINDOW 12`.
- `MOTION`: Show .30, Hover .18, Press .08, Release .14, PageFade .30, ToastIn .45, ToastOut .35, Collapse .28, SubTab .15, Float .25, SubTabFade .15.
- `ELEMENT_GAP 6`, `SPACE_*` unchanged (4/8/12/16/20).

## 1. Window shell (owner: `05a_window.luau`, `05b_views.luau`, `05c_minibar.luau`)

Oasis `Components/Window.lua` is the source of truth. Key targets:

- Root panel: `Background` with transparency `0.06` (`WindowTransparency`), radius `12` (`R_WINDOW`), 1px stroke `Stroke` @ 0.55. When gradient: 45° `BackgroundAlt → Background(0.55) → Background` (see `Window.lua`). Keep shadow subtle.
- Topbar height **50**.
  - Logo **22px** at `(16, 14)`, gradient tint `Accent → AccentAlt` (prefer `UIGradient` on text icon or a gradient-tinted image; if the icon set is raster, tint Accent and add gradient where possible).
  - Title **15 SemiBold** at `(48, 8)`, auto-X, animated `Accent → AccentAlt` gradient allowed; keep `nameLabel` field name.
  - Version/tag pill (optional, `options.Tag` / version) h16 r4 pad6 text 10 SemiBold.
  - Subtitle **11** `TextMuted` at `(48, 27)` (bind `TextMuted`).
  - Actions strip right at `(-12, center)`, gap 4: icon buttons **28×28 r6**, icon 14, hover bg `ElevatedHover` @ 0.30 (not `Interactive`); keep minimize/close and click behavior; close hover Danger wash allowed.
  - Search: **200×28 r7**, bg `Elevated` @ 0.15, stroke `Stroke` @ 0.65 unfocused → `Accent` @ 0.30 focused tween 0.15s; icon 13 at (9, center); text 12 `FONT_MED`; padding left 28 right 30; placeholder "Search features" `TextMuted`; clear 12px `TextMuted` right -8.
  - Top divider 1px at y50, x12, width `(1,-24)`, `Divider` color, horizontal gradient fade 1→0→0→1. Keep `topbarLine`.
- Sidebar: width **164** (already constant), frame from y51 (position `(0, TOPBAR_HEIGHT+1)`), transparent. Vertical divider 1px at x=164, y=62, height `(1,-62)`(bottom inset 0?) — Oasis: `x=164 y=62`, 1px `Divider` (or Stroke@0.55) fading at ends. Remove the "NAVIGATION" group header from layout (keep object or hide it; tab list starts at y padding 10, gap 3).
  - Tab list scroll `x 10 px total padding` (use UIPadding 10,10,10,...), list gap **3**.
  - Tab row **h30 r7**, bg `Elevated`: selected trans 0.15, hover 0.60, idle 1.0. Selected indicator 3px full-height (height 16? — Oasis: 3px wide rounded, h16, Accent) at left. Icon **15** at x12: selected `Accent`, hover `TextDim`, idle `TextMuted`. Label **13 Medium** at x36: selected `Text`, hover `Text`, idle `TextDim`? (Oasis idle label uses TextDim/test; use TextDim→Text hover, selected Text SemiBold optional). Badge h16 pill 10 Bold.
  - Section labels: 10 Bold `TextMuted`, height 22.
  - Sidebar bottom block (Oasis `Window.lua` SidebarBottom): **94 px** pinned at the bottom, padding 6/10/10/10, gap 6 — a 30 px Settings slot on top of the 42 px user card.
  - User card footer: h**42** r8 bg `Elevated` @ 0.40 idle / 0.25 hover, avatar **28** circle, name 12 SemiBold, handle 10 `TextMuted`. Keep `_profile*` fields used elsewhere. The Settings tab row is reparented into the bottom slot (`_sidebarSettingsSlot`), so it is pinned above the user card and never scrolls with the tab list.
  - Resize grip at bottom-right 16×16 with 2×2px dots (exists in 05c — restyle to 6 dots).
- Page area: no visible page title/caption for normal tabs (Oasis has none). Hide `tabTitle`, `tabCaption`, `pageLine` for normal tab mode (keep objects and update logic for search/favorites if needed: in Oasis search just shows results cards; favorites view can keep a heading). Content holder at `(sidebarWidth + 0? , 62)` — Oasis `Content` inset: x `SidebarWidth`, y **62**, size `(1, -SidebarWidth, 1, -62)`. Card column scroll handles its own padding (`1,6,14,1`). Keep `_pagesHolder` field; pages position y = 62 (`TOPBAR_HEIGHT + PAGE_HEADER_HEIGHT`).
- Keep compact topbar logic (narrow viewport) working; adjust search offsets to the new width.
- `05b_views.luau`: favorites sidebar row must match tab row (h30 r7, icon 15 at x12, label x36 13 Medium, etc.); "Favorites" section header restyled like Oasis section labels. Floating layer unchanged. Empty state icon 28 + 12 `TextMuted`.
- `05c_minibar.luau`: keep behavior; restyle pill to `Window`-like: `Background`, r12, stroke, accent gradient logo, 13 SemiBold title, 28×28 r6 icon tiles hover `ElevatedHover` @ 0.30. Drag area height 50. Resize handle hit sizes unchanged.

## 2. Cards / Tabs / SubTabs / Columns / Floating panels (owner: `03_layout.luau`)

Oasis `Components/Module.lua`, `Page.lua`, `Panel.lua`, `Window.lua` (tab/subtab strips).

### ColumnLayout

- 2 columns always: `Metrics` → inner = width − 12 (padding 1 left + 6 right? Oasis page columns fill page; each column padding top1 right6 bottom14 left1, gap 10). Column x positions: col1 x=0, col2 x=0.5 width+5; width `0.5,-5` each. Horizontal page padding: left 14, right 8 via column padding; total scroll padding `(1, 6, 14, 1)` per column. Concretely: columns each 50%−5 at x 0 / 50%+5; each ScrollingFrame has UIPadding top 1, right 6, bottom 14, left 1 (left column left 14? Oasis Content already has no extra inset; page columns span full content width, padding 1/6/14/1 only). Available inner width = page width − 14 (card visual gap between left edge and first card ~1-14 px). Keep drop indicator, rebalance, auto-pack, snapshot logic intact. `_metrics` returns wanted=2 unless width < 280 (then 1) — keep 1-col only below 300px page width.
- `CARD_GAP=10`.

### ModuleCard

- Card: width 100%, auto height; bg `Surface` @ **0.30**, radius `ElementRadius` (8 px), stroke 1px:
  - disabled: `Stroke` @ 0.55, hover 0.40 (tween 0.12s);
  - enabled: `Accent` @ `clamp(0.55+0.10, 0.35, 0.75)` = 0.65 (tween 0.2s).
  - Card does not tint bg on hover. Keep `_frame`, `_header`, `_body`, `_titleLabel`, `_frameStroke`.
- Header: padding **top 11, right 12, bottom 10, left 12**; vertical gap **3**.
  - Line 1 height **18**, horizontal gap 6, centered:
    - icon **15×15** `Accent` when card has icon (map existing icon lookup);
    - title **13 SemiBold**, max width 190 (truncate), color `Text` (Danger if `Risky` option, `TextDim` when Locked; keep API if exists);
    - right cluster gap **4**: star 14 (`Warning` when fav else `TextMuted`, visible on hover/fav; existing `_starButton` on user cards), pop-out 14, collapse chevron **16×16** (`TextMuted`, chevron-down when collapsed, chevron-up when open) — keep existing button names/fields; bell optional.
  - Line 2: description **11** `TextMuted`, wrapped, auto-Y, only when present and descriptions enabled (keep `_description`).
  - Toggle/section footer: when card collapses/expands, body header includes divider strip h**11** with 1px `Divider` line, horizontal gradient fade 0.6→0→0.6. Keep simple: line inside header/body top.
  - Footer row h**18**: left KeyPill if keybind exists (h18 r4 pad 0,7 10 SemiBold `Elevated`@0.15, stroke `Stroke`@0.70); right cluster gap 8: tiny collapse/expand chevron 16 optional.
- Body: padding **top 2, right 12, bottom 12, left 12**, vertical list gap **9**; body frame clipped with existing height tween 0.28s Quint Out (keep measured-height auto-pack). Content inside cards are element rows (transparent, no own cards — see §3: existing element builders draw their own `makeCard` frame; the element pass makes element containers transparent rows; card body just stacks them with gap 9).
- Card header hit: single button; right-click long-press context menu unchanged. Document card fields preserved.

### Tabs & SubTabs

- Sidebar tab rows per §1 (window agent owns 05a, but `createTab` builds the sidebar row in 03_layout → this file owns tab row geometry): h**30**, r7, bg `Elevated` trans selected 0.15 / hover 0.60 / idle 1.0, icon 15 at x12, label 13 Medium at x36, keep `_sidebarButton`, `_sidebarIcon`, `_sidebarLabel`. Active state: label `Text`, icon `Accent`; idle label `TextDim`, icon `TextMuted`; hover label `Text`, icon `TextDim`. Remove per-tab tween-heavy behavior only if it conflicts; keep existing tween dedupe (Stage 5C tests tween manager).
- Sub-tab strip: height **30** (constant SUBTAB_HEIGHT), horizontal scroll, padding left 14 right 10, list gap **6**, no top/bottom padding; page offset **38** (`SUBTAB_PAGE_OFFSET`).
- Sub-tab chip: h**26**, r6, auto-width, padding 0/11/0/11, gap for icon 5; bg `Elevated` trans selected 0.15 / hover 0.60 / idle 1.0; stroke `Accent` @ 0.55 selected else `Stroke` @ 1.0 (invisible idle); icon 13, label **12 Medium**; selected label `Text`, idle `TextDim`, hover `Text`. Keep `_pill`, `_strip`, `_subs`, `_activeSub`, drag-strip behavior, tween dedupe, `_pillHovered`.
- Page transition: slide y +10→0 over 0.30s Quint Out + fade.
- Keep subHolder/page offset logic using `SUBTAB_PAGE_OFFSET` when strips visible (even a single sub-tab? Oasis shows subtab strip only when >1; page offset 38 when strip visible, 0 otherwise — keep existing visibility rule).

### FloatingPanel

- Default **260×320**, min resize **180×120**, `Background` @ min(WindowTransparency, 0.15) = 0.06, r12, stroke 0.55.
- Header **34** high: icon 15 `Accent` at x12 (title x becomes 34), title **13 SemiBold** `Text`; actions right at `(-8, center)`, gap 2: **22×22 r5** buttons, icon 12 `TextDim`, hover bg `ElevatedHover` @ 0.30; dock/close order keep existing dock button; keep `_panel`, `GetWidth`, etc.
- Divider 1px `Divider` at y34, x10 width `(1,-20)`, gradient fade 15%.
- Body: y35, padding **10,12,12,12**, gap **9**; scrollbar 2px `TextMuted` @ 0.4. Resize grip 14×14 six 2px dots bottom-right.
- Collapse tween 0.25s to height 34.
- Preserve snap/clamp/dock/add-card/auto-pack logic and fields tests read.

## 3. Elements (owner: `04_elements.luau`, `04b_elements_stage4.luau`)

Oasis element rows are **not cards**. Each element renders a transparent row inside a module card:

- Row shell: transparent frame width 100% auto-Y; vertical content gap 6; top line min height **20** (grow with description), horizontal gap 8, top-aligned.
  - Left block: title line horizontal gap 5: title **12 Medium** `Text`, truncate, max width 220; optional info icon 11×11 `TextMuted`; description **11** `TextMuted` wrapped auto-Y under title (gap 1).
  - Right cluster: horizontal gap **6**, right-aligned, vertically centered, auto-X.
  - If existing code uses `makeCard` for elements, keep `Container`/`_baseHeight`/`_veil`/`_descLabel` fields and all sizing logic working, but render the row transparent (no bg/fill/stroke on the row container; no card-level padding), using title-left / control-right layout per Oasis `Row.lua`. Where a full-width control belongs in the Oasis design (`Below` rows: Slider, RangeSlider, Input/Dropdown field, Segmented, ProgressBar, Button, Code, etc.) keep it under the label spanning full row width.
  - Keep `initElement` API (`SetVisible`, `SetDisabled`, `SetDescription`, `OnChanged`, `SetValue`, `GetValue`, `Destroy`, tooltip).
- Shared values:
  - Field box: h**28**, r**6**, bg `Elevated` → hover `ElevatedHover` (trans 0.15), stroke `Stroke` @ 0.65 → focused `Accent` @ 0.20 (0.15s); value text **12 Medium** `Text`; placeholder `TextMuted`.
  - Inline field (toggle input): h22 r5, width 96, text 11 Medium.
  - Toggle: switch track **30×16** pill, on `Accent` / off `Elevated` with `Stroke` stroke; knob **10×10** circle, on `OnAccent` / off `TextDim`; x 3 → right −13 (i.e. x=17); tween 0.22s. (Legacy `METRICS.ToggleWidth` remains 34 for token API but UI uses 30.)
  - Checkbox: box **16×16** r4, icon 12 `OnAccent`; off bg `Elevated` + stroke, on bg `Accent`; check scale 0.6→1 Back 0.18s.
  - Button: full-width h**30** r6 **12 SemiBold**, icon 14 gap 6, press scale 0.95/0.08 → 1/0.14. Styles: Default bg `Elevated`@0.15→hover `ElevatedHover`@0.15, stroke `Stroke`@0.65, text `Text`, icon `TextDim`; Primary bg `Accent`@0.08→hover@0, text/icon `OnAccent`; Danger bg `Elevated`@0.15 stroke `Danger`@0.6 text/icon `Danger`; keep Confirm arm behavior (bg Danger@0, text OnAccent).
  - ButtonRow: h30, gap 6, equal split.
  - Slider: title row + right value box (h**20** r5, min w 34, pad 7, 11 SemiBold `Text`, editable unless Input=false); below: track row h16 gap 6 with minus/plus steppers 16×16 `TextMuted`→`Text`; rail h**4** rfull `Elevated`@0.15; fill gradient `Accent→AccentAlt`; knob **12×12** circle bg `Text`, stroke `Accent` 2px, UIScale 0.85→1.0 hover→1.15 drag. Keep min/max captions (10px TextMuted), right-click reset menu if exists, numeric Set/Get/OnChanged.
  - RangeSlider: same; two knobs; two value boxes 20h with "–" between.
  - Dropdown: field h28 r6 full width (or `(1,-34)` with Action), display text 12 Medium x10; chevron 14 at right −8; multi badge h16 pill Accent 10 Bold; if existing expanded inline list is kept (Mittens API), restyle to popup styling: bg `Elevated`, r8, stroke 0.40, padding 5, gap 4, option rows h26 r5 (38 with desc), hover `ElevatedHover` @ 0, selected @ 0.55, check 12 `Accent` x13, option text 12 Medium x26 (`Text` selected / `TextDim`), icon 14 `TextDim` x26 → text x46, search field h26 r5, multi actions "Select all"/"Clear" 11 SemiBold Accent, empty "No results" 11 TextMuted. Keep existing open/close behavior & fields.
  - Input: field h28 r6 (multiline default 72), left inset 10 (28 with icon), icon 13 `TextMuted` at (9, center), text 12 Medium, clear x 12 right −8; error label 10 `Danger` h12; keep API.
  - Keybind: pill h**20** (row) / 18 (card header) / 22 (button); pill min-width 30, r4, pad 0,7, bg `Elevated`@0.15→hover `ElevatedHover`, stroke 0.70, text 10 SemiBold; capturing stroke `Accent`@0; mode glyph 9 Bold `Accent`; context menu width 160 title "Keybind".
  - ColorPicker: inline swatch 32×18 r5 (28×16 in card header) bg `Elevated` stroke; popup width 236 r8 pad 8 gap 8; SV 132 r5, hue 10px bar, alpha 10px bar, inputs row h24 (hex flex, R/G/B 34, A% 38; field r5 text 11 Medium), tools row h22 (icon buttons 22×22 r5 bg `ElevatedHover`@0.4, icon 12), preview h22 r5 stroke. Keep existing Get/Set/OnChanged/hex parsing.
  - Segmented: track h**26** r6 bg `Elevated`@0.15 stroke 0.55 padding 3 gap 3; chips equal fill r4 text **11 SemiBold**; selected bg `Accent`@0 text `OnAccent`; idle bg `ElevatedHover`@1 hover@0.3 text `TextDim`; tween hover 0.1 selection 0.15. Keep `Container.Size` layout expectations adjusted (header title row then track; card-less row).
  - Label: title 12 `TextDim` (or given color/size), wrapped, RichText; right value 12 SemiBold `Text` (ValueColor) right-aligned, max width logic keep.
  - Paragraph: box bg `Elevated`@0.35 r6 auto-Y, padding top 9 right 10 bottom 10 left 32 with icon else 10, gap 3; icon 14 `Accent` at (11,10); title 12 SemiBold `Text`; body 11 `TextDim` RichText. Keep container height fields.
  - Divider: width 100%, h**16** with caption / **7** without; centered horizontal gap 8, 1px `Divider` lines gradient fade; caption 10 SemiBold `TextMuted`.
  - ProgressBar: label row title 12 Medium + right 11 SemiBold `TextDim` (percent/format); rail h**6** pill `Elevated` opaque; fill `Accent` (or `Def.Color`), tween 0.25s. (Console / Stat: keep existing behavior but align titles to 12 Medium `Text`, values 12 code `TextDim`; console box bg `Background`@0.25 r6 stroke 0.55, scrollbar 3, text 11 mono `TextDim`.)
  - Section: 10 Bold `TextMuted` uppercase label with fading rule? Keep current section header concept; restyle to divider/caption parity (10 SemiBold `TextMuted`).
  - Group: transparent frame gap 6; header h22 r5 bg `Elevated`@1→hover@0.15 tween 0.1; chevron 13 at x9; optional icon 13 `Accent` at x20 shifting text to 39 else 20; title 12 SemiBold `TextDim`; count 10 `TextMuted` right; body with 1px `Divider` vertical rail at x8 and children at x18 gap 8 padding top2 bottom4. Keep collapse API/field names.
  - Image: full width, height default 120, bg `Elevated` opaque, r6, Crop; caption 11 `TextMuted`.
  - Code: width 100%, auto-Y/height, bg `Background`@0.2, r6, stroke `Stroke`@0.55 → hover `Accent` tween; padding 0,10,10,10; head h24 title 11 SemiBold `TextMuted`, icons 13 `TextMuted` copy/open (+check 1.2s); body 11 RobotoMono (`FONT_CODE`) `TextDim`, nowrap; overflow label 10 Medium `TextMuted` "+ N more line(s)". Keep copy dialog/full view behavior.
  - Preserve all existing element fields/methods and factories. Do not drop legacy element kinds.

## 4. Overlays / notifications (owner: `04c_overlays_stage4b.luau`, `01d_gui_notifications.luau`, `05d_keygate.luau`, `05e_discord.luau`)

- Tooltip: bg `Elevated` opacity 1, r5, stroke `Stroke` 0.55, padding 5/8, text 11 `TextDim`, max width 240, offset +14/+18, flip above, clamp 6; delay 0.5s; keep current API (`_attachTooltip`, `SetTooltip`).
- ContextMenu/Popup: width **184** default (cards 190, keybind 160, slider 150), padding 4, gap 1, bg `Elevated` opaque r8, stroke `Stroke` @ 0.40, shadow subtle; title 11 SemiBold `TextMuted` h20 pad x6; separator h7 with 1px `Divider` x4; rows h**26** r5 bg `ElevatedHover` trans 0 hover / 1 idle, icon 14 `TextDim`/`Danger` at x8, label 12 Medium x30 (x8 no icon) `Text`/`Danger`, disabled transp 0.6, checked 13 `Accent` right −21, hint 11 `TextMuted` width 60 right −68. Open scale 0.96→1 0.14s. Keep all fields/methods.
- Dialog/Confirm: width clamp(opts.Width or **340**, min 280, max 520); shade Black? Oasis black @ 0.45 tween 0.18 over window root, not dismiss on click; card centred `Elevated` r12 stroke 0.55 padding 16 all gap 10, UIScale 0.94→1 0.2s Back; header h20 icon 18 `Accent` (title x 26), title 15 SemiBold; content 12 `TextDim` wrapped; inputs field h30 bg `Surface` r8 stroke, text 12, multiline height min(Height or 160, inner.Y−170); option pick rows h26 r5; toggle rows h30 bg `Surface` r8; error 11 `Danger`; button row h30 gap 8 right aligned: auto width min 72 pad x14 r8, 12 SemiBold — Primary bg Accent text OnAccent, Secondary bg ElevatedHover text Text, Danger bg Danger text OnAccent; hover lerp toward Text 10%; Enter submits, Esc closes; keep `Dialog`, `Confirm` signatures and `_dialogs`.
- LoadingOverlay: restyle card to `Elevated` r12, width 320, title 15 SemiBold, body 12 `TextDim`, track h4 `Elevated` rail + Accent fill; keep behavior.
- Command Palette: panel width min(vp.X−32, 520), bg `Elevated` r12 stroke 0.40, scrim Background? Oasis-like rgba(0,0,0,0.45); search box h32 r6 bg `Surface`/`ElevatedHover`; rows h32 text 12 Medium; section labels 10 SemiBold `TextMuted`; footer chips 10 `TextMuted`. Keep all methods/fields (`_palette`, commands API).
- Keybind overlay: width **210** default (opts width), auto height, bg `Surface`@0.12, r8, stroke 0.55, padding 8/10/9/10, gap 4; header h18: keyboard icon 13 `Accent`, "Keybinds" 12 SemiBold x20, counter 10 SemiBold `TextMuted` right; hairline gradient; rows h17 gap 6: name 11 Medium (`Text` active / `TextMuted` inactive), key pill h15 r4 pad 5 text 10 Bold (inactive bg `Elevated`@0.2 text `TextMuted`; active bg `Accent`@0.75 text `Accent`), mode 10 `TextMuted` (Full/Short/Hidden); grouped captions 9 Bold `TextMuted`; empty state 11 `TextMuted`. Keep `_keybindOverlay*` fields and `RefreshKeybindOverlay`, `SetKeybindOverlay`, `ToggleKeybindOverlay`.
- Watermark: auto-X, h**28**, bg `Surface`@0.12, r7, stroke 0.55, padding x 10/12, gap 8; logo 14 gradient Accent→AccentAlt; text 11 Medium RichText, parts separated by `TextMuted |`; title bold Accent. Keep `SetWatermark` API/fields.
- Notifications (`01d_gui_notifications.luau`): stack top-right or per existing setting; width **300**, corner inset **14**, gap **8**. Card: bg `Elevated` @ min(ElevatedTransparency, 0.08)=0.08, r8, stroke 0.55, auto height; **3px accent bar** x9 y9 height `(1,-18)` r2 (no circle badge); icon **16** at (21,12) tinted; body padding top 11 right 30 bottom 13 left 46 gap 3; title 13 SemiBold h18; content 12 `TextDim` wrapped; buttons row h24 gap 6, buttons h22 r5 pad x10 text 11 Medium (Primary Accent/OnAccent, Danger, Secondary ElevatedHover/Text); close x 12 at (1,-22, 13) `TextMuted`; progress h2 at bottom `(0,10,1,-3)` width `(1,-20)` r1 tint @ 0.35. Slide in from side * 330 over 0.45s Quint Out; out 0.35s Quint In. Keep notification API (`Notify`, history, ids, `_notifActive`, etc.).
- Key gate (`05d`): restyle card r12 `Elevated` stroke, title 15 SemiBold, subtitle 12 `TextDim`, input field h36 r8 `Surface`, button h34 r8 Accent 12 SemiBold. Keep lock/validate API.
- Discord prompt (`05e`): r12 card, r8 fields, modern buttons; keep remap toggle.

## 5. Live verification

After integration: build, compile check, sync `MittensUI.luau` to `C:\Users\ADMIN\AppData\Local\Real\workspace\`, run `visual_review.luau` + test harnesses in the client, screenshot, compare against OasisUI.

## 6. Applied parity ledger (Stage 8)

The whole of §1–§4 landed in the working tree on top of `203782c`:

- **Design tokens (`01a`, `01b`)** — Oasis Sapphire palette and `FONT`/`FONT_MED`/`FONT_BOLD`/`FONT_CODE` FontFace objects, geometry/motion/radii/notification constants listed at the top of this document, theme aliases (`Divider`, `TextDim`, `TextMuted`, `SurfaceHover`, `ElevatedHover`) resolvable through `win:_bind`.
- **Window shell (`05a`, `05b`, `05c`)** — 780×520 (min 560×380) 12 px radius panel with gradient wash, 50 px topbar with centred brand block, 200×28 search box, 28×28 action tiles, 164 px sidebar with 1 px edge divider, fading topbar/page rules, 12 px page header offset, floating-layer pass-through.
- **Sidebar bottom block (final layout)** — `SidebarBottom` frame at `(0,0,1,-94)` size `(1,0,0,94)`; `_sidebarSettingsSlot` ("SettingsSlot") at `(10,6)` size `(1,-20,0,30)`; `UserCard` at `(10,42)` size `(1,-20,0,42)`; the Settings tab's `_sidebarButton` is reparented into the slot (LayoutOrder 0, size `(1,0,0,30)`) so Settings is pinned above the user card. The legacy gear button in `05c` was removed; tabs list sits at y 0 with size `(1,0,1,-94)` (compact rail `(0,4)` `(1,0,1,-98)`; filter visible `(0,40)` `(1,0,1,-134)`).
- **Responsive chrome** — compact rail below `COMPACT_WIDTH = 680` at 56 px: rows stay 30 px, labels hidden, icons centred at x 10.5; user card stays visible with name/handle hidden and avatar at x 4 (36 px card width); compact topbar below 460 px.
- **Tabs, subtabs, cards, columns (`03_layout`)** — Oasis 30 px sidebar rows (r7, icon 15 at x12, label 13 Medium at x36, 3×16 accent indicator), 30 px sub-tab strip with 26 px chips (r6, 12 Medium), 0.30 s page fade/slide, card header/body padding and 11 px divider strip, 10 px card gap, 0.5/−5 two-column grid with 1/6/14/1 column padding, floating panel 260 default / 180 min / 560 max, 34 px header, 0.25 s collapse, snap and stack renumbering.
- **Elements (`04_elements`, `04b`)** — Oasis transparent rows, 28 px fields (r6), 30×16 toggle, 16 px checkbox, 30 px buttons, 4 px slider rail with gradient fill, popup-style dropdown options, 20 px keybind pills, 236 px colour picker popup, 26 px segmented track, Paragraph 9/10/10/10–32/3 layout (r6), 16/7 px dividers, 6 px progress rail, background Console box, Group with divider rail, Image/Code Oasis surfaces.
- **Bug fix (`04b`, Segmented)** — `local el: any` / `local setValue: any` declared before the builder closures; the assignment was previously hitting a forward-reference to a not-yet-declared local, which broke segment selection callbacks.
- **Input compatibility (`04_elements`)** — `Elements.Input` now reads `opts.PlaceholderText or opts.Placeholder` (Oasis Input and `visual_review.luau` pass `Placeholder`) and exposes `SetPlaceholder(text)`; `Elements.Paragraph` also accepts `opts.Name` as a title alias and exposes `SetContent(text)`.
- **Overlays (`04c`, `01d`, `05d`, `05e`)** — Oasis tooltip, context menu, dialog/confirm, loading overlay, command palette, keybind overlay, watermark, notification stack (300 wide, 8 gap, 14 inset, 3 px accent bar, 0.45/0.35 s slide), key gate and Discord card.
- **Tests updated to Oasis numbers** — Stage 2/4A/4C/4E/5B/5C/6 harnesses; all 11 live harnesses green (838 pass / 0 fail) after rebuild.
