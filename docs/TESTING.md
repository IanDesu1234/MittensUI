# MittensUI — Testing

Runtime verification for MittensUI happens inside a live Roblox client through Real's
execution tools. Every harness is a standalone Luau file in `tests/`; the library under test
is always the built `MittensUI.luau` at the repository root, loaded from disk, never a copy
typed into the harness.

## How to run

1. Build and compile-check the library:

   ```bash
   python tools/build_lib.py
   lune run tools/compile_check.luau -- MittensUI.luau Example.luau
   ```

2. Copy `MittensUI.luau` and `Example.luau` into Real's workspace folder
   (`%LOCALAPPDATA%\Real\workspace\`), together with the harness you want to run.
3. Execute the harness inside an injected Roblox client:

   ```lua
   local src = readfile("C:/Users/<user>/AppData/Local/Real/workspace/MittensStage6Test.luau")
   local fn, err = loadstring(src, "@MittensStage6Test")
   if not fn then
       warn("COMPILE ERROR: " .. tostring(err))
       return
   end
   fn()
   ```

4. Read the console for `PASS` / `FAIL` lines and the final `STAGE<N> RESULT pass=<p> fail=<f>` line.

Harnesses clean up after themselves (windows destroyed, `RayfieldConfigs` test files removed)
and stub `win._viewportSize` where a fixed viewport is needed.

## Coverage matrix

| Stage | Harness | Checks | Focus |
|---|---|---|---|
| 2 | `MittensStage2Test.luau` | 61 / 0 | Design tokens, palette contrast, theme engine, validation/clamping, theme state import/export primitives |
| 3 | `MittensStage3Test.luau` | 84 / 0 | Shared element lifecycle (`SetVisible`, `SetDisabled`, `SetDescription`, `OnChanged`, `SetValue`/`GetValue`, `Destroy`), keybind combos, dropdown filter, slider editor, input validation, color picker hex, console levels |
| 4A | `MittensStage4ATest.luau` | 75 / 0 | Checkbox, RangeSlider, Segmented, ButtonRow, Group nesting, Image, Code; config snapshot round-trips |
| 4B | `MittensStage4BTest.luau` | 89 / 0 | Overlay layer, tooltips, context menus, dialogs/confirms, loading overlay, command palette, keybind overlay, watermark, notifications v2 |
| 4C | `MittensStage4CTest.luau` | 79 / 0 | Sub-tab pills, sidebar indicator, tab filter, tab sections, search index + highlights + restore, `Ctrl+F`/`Esc` |
| 4D | `MittensStage4DTest.luau` | 44 / 0 | Theme channel reset, theme JSON export/import, config profile export/import |
| 4E | `MittensStage4ETest.luau` | 40 / 0 | Floating panels v2: resize clamp, snapping, Z focus, viewport clamp, position/size persistence, panel API |
| 5A | `MittensStage5ATest.luau` | 55 / 0 | Shared pointer controller, touch scroll locks, panel-scoped maid |
| 5B | `MittensStage5BTest.luau` | 84 / 0 | Responsive chrome, resize grips, 320×280 minimum, window size/position API |
| 5C | `MittensStage5CTest.luau` | 89 / 0 | Multi-window flag scoping, `Destroy(full)`/`Reset`, snapshot sanitization, tween manager, panel clamp on fit |
| 6 | `MittensStage6Test.luau` | 138 / 0 | Public API contract, full element interaction sweep, viewport matrix, timing, config/theme/floating panel, multi-window, `Example.luau` smoke, lifecycle cycles |
| V4 | `MittensV4Test.luau` | 75 / 0 | Per-element maid scope, tooltip teardown, registry/theme-listener no-growth over 60 create/destroy cycles, destroyed-element callback guards, `Code:GetCode`, `Tab:SelectSubTab`, SubTab/Tab destroy + repromotion, tab teardown/recreate, library destroy/reload |
| V4.1 | `MittensMiniSliderTest.luau` | 61 / 0 | Slider + RangeSlider knob z-order above the hit subtree; mini bar pinned top-centre with no drag plate, renders at true screen top (offset Y 0 relative to GUI origin), re-centred on viewport change, restore/hide/toggle; toggle keybind minimizes the open main window to the mini bar and restores the main window on the next press; main window drag has no mouse-down jump, tracks cursor 1:1, clamps fully on screen, and releases cleanly |
| V4.2 | `MittensNotificationTest.luau` | 38 / 0 | Notification accent layers (wash, top hairline gradient, left rail confirmed absent, tinted border, 30×30 tinted icon chip, gradient progress fill, 22×22 close tile); live `SetType` and `SetProgress`; theme switch repaints all accents; hover brightens border and pauses timer |
| V4.3 | `MittensThemesTest.luau` | 104 / 0 | All 11 built-in theme presets registered and listed; per-preset Text/SubText/Accent/OnAccent/status contrast floors; unique accents; unknown theme rejected; Settings dropdown lists and applies every built-in live |

## Stage 6 harness detail

`tests/MittensStage6Test.luau` is the acceptance suite for the finished framework.

1. **API contract** — method presence on `Library`, `Window`, `Window.Config`, `Window.ThemeEditor`,
   `Tab`, `SubTab`, `ModuleCard`, and the element base surface.
2. **Element sweep** — every element type created and driven through `Set`/`Get`/`SetValue`/`SetDisabled`/
   `SetVisible`/`SetDescription`/`OnChanged`/`Destroy`; legacy `Tab:CreateToggle` without a card.
3. **Viewport matrix** — `win._viewportSize` stubbed to `1280×720`, `960×540`, `800×420`, `667×375`,
   `360×640`: expected window size, centering/clamping, compact sidebar state, column count, search
   reachability. Column count is 2 at 1100/1000/700/540 px (Oasis two-column parity) and drops to
   1 only below 300 px page width (Stage 5B asserts both).
4. **Scale timing** — 20 controls build, 5 consecutive searches; both measured with `os.clock()` and
   asserted under 2 seconds.
5. **Config / theme / floating panel** — save/load/list/rename/delete a profile, `ThemeEditor`
   `SetColor`/`Reset` against `GetThemeOverrides()`, card favorite/collapse, pop-out, panel width and
   position API, dock-back.
6. **Multi-window** — two live windows, per-window flag isolation, `Library.Flags` mirror, destroying
   the secondary window.
7. **`Example.luau` smoke** — compiles with an injected library, runs to completion, window ready,
   tabs/settings present, four favourited cards, Favorites view, search across subtabs and clear,
   tab switching, card pop-out/dock, config round-trip, ThemeEditor live change/reset.
8. **Lifecycle** — three create/build/destroy cycles with zero leftover Rayfield screens,
   `Destroy(true)` wiping profiles, autoload, presets and overrides, `Destroy()` re-arm, `Reset()`.

### Stage 6 fixes found by the harness

- `SubTab._defaultCard` field collided with the `SubTab:_defaultCard()` method when legacy
  `Tab:CreateToggle` ran; field renamed `_implicitCard`.
- `ModuleCard.new` with `Favorited = true` now registers the card in the window's favorite set at
  construction (`Window._favoriteSet` / `_favorites`), so favorites persist and count before any
  star click.
- `FloatingPanel` now resolves its viewport through `win:_viewportSize()` (same source as the
  window fit and responsive logic) with camera fallback, so resize/snap/clamp follow viewport
  overrides and screen changes consistently.

## Stage 7 visual review

`visual_review.luau` (not a repo harness; run from Real's workspace) builds a representative
window at the live viewport (`1280×649` in this client), forces `win._viewportSize` to the
measured screen size, and exercises Dashboard/Overview, Settings, Favorites, Search,
collapsed cards, the floating Session panel, and a `667×375` compact viewport.

- Fixed card header geometry: pop-out/star/collapse buttons now claim 24 px slots from the
  right edge inward, so all three sit inside the card instead of the pop-out clipping 14 px.
- Fixed untouched layouts arriving round-robin with unmeasured (0 px) heights: columns
  now re-pack once on measured heights 60 ms after build; manual drags and saved layouts
  lock their arrangement.
- Confirmed rendered states: Settings columns 1007 px / 1078 px (was 1366 px tall),
  Overview 350 px / 476 px (was 621 px), Favorites shows both starred cards with live
  controls, Search shows the `Appearance` card with `UI Scale` outlined in Accent, the
  floating Session panel docks from its top-right button, and the compact sidebar rail
  renders all icons at 667 px.

## Stage 8 OasisUI parity pass

Full rebuild + compile gate + all 11 live harnesses re-run after the parity
changes (tokens/fonts, window shell, pinned sidebar bottom block with Settings
row + user card, compact rail, tabs/subtabs/cards/columns, elements, overlays,
notification stack, Input `Placeholder`/`SetPlaceholder`, Paragraph `Name`/
`SetContent`, Segmented forward-reference fix):

| Harness | Result |
|---|---|
| Stage 2 | 61 / 0 |
| Stage 3 | 84 / 0 |
| Stage 4A | 75 / 0 |
| Stage 4B | 89 / 0 |
| Stage 4C | 79 / 0 |
| Stage 4D | 44 / 0 |
| Stage 4E | 40 / 0 |
| Stage 5A | 55 / 0 |
| Stage 5B | 84 / 0 |
| Stage 5C | 89 / 0 |
| Stage 6 | 138 / 0 |

Total: **838 pass / 0 fail**. Compile gate: `MittensUI.luau` (724,718 bytes
source, 527,063 bytes bytecode) and `Example.luau` compile clean. Render
review confirmed Dashboard, Controls (Webhook URL placeholder now visible),
Extras, Settings, compact 640×440 rail, and the command palette in the live
client.

## Stage 9 / V4 lifecycle pass

`tests/MittensV4Test.luau` was added and the full suite re-run after the V4 changes
(per-element scope Maid, element/tab/sub-tab teardown, theme registry pruning,
`Tab:SelectSubTab`, `Code:GetCode`):

| Harness | Result |
|---|---|
| Stage 2 | 61 / 0 |
| Stage 3 | 84 / 0 |
| Stage 4A | 75 / 0 |
| Stage 4B | 89 / 0 |
| Stage 4C | 79 / 0 |
| Stage 4D | 44 / 0 |
| Stage 4E | 40 / 0 |
| Stage 5A | 55 / 0 |
| Stage 5B | 84 / 0 |
| Stage 5C | 89 / 0 |
| Stage 6 | 138 / 0 |
| V4 | 75 / 0 |

Total: **913 pass / 0 fail**. The V4 harness waits 2 s after window creation before
sampling Maid baselines so the window's own async startup work (loading fade tween,
avatar thumbnail) is not counted as element growth.

## Latest live run

- Toggle keybind minimizes the open main window to the mini bar and restores the main window on the next press: all 15 harnesses green, **1116 pass / 0 fail** (`MittensMiniSliderTest` 61 / 0, `MittensNotificationTest` 38 / 0, `MittensThemesTest` 104 / 0; zero `FAIL` lines in the run window).
- Earlier notification left rail removed + 8 new built-in theme presets run: 15 harnesses, **1108 pass / 0 fail** (`MittensNotificationTest` 38 / 0, `MittensThemesTest` 104 / 0).
- Earlier custom accent notifications run: 14 harnesses, **1007 pass / 0 fail** (`MittensNotificationTest` 41 / 0).
- Earlier slider knob + pinned top-centre mini bar + main window drag run: 13 harnesses, **966 pass / 0 fail** (`MittensMiniSliderTest` 53 / 0).
- Stage 9 / V4 acceptance: all 12 harnesses green, **913 pass / 0 fail** (`V4_RESULT pass=75 fail=0`).
- Compile gate: `MittensUI.luau`, `Example.luau`, `tests/MittensV4Test.luau`,
  `tests/MittensMiniSliderTest.luau`, `tests/MittensNotificationTest.luau`, and
  `tests/MittensThemesTest.luau` compile clean with `lune run tools/compile_check.luau`.
- Tooling note: `tools/verify_ui.py`, `tools/slice_window.py`, and `tools/extract_fragments.py`
  are legacy/unsafe one-off scripts; the active gate is `tools/build_lib.py` +
  `tools/compile_check.luau`.
