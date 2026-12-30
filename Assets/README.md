# OllieUI Bench Edition — Asset Pack

9-slice plates are rebuilt by `Assets/build_assets.py` (Python 3 + Pillow). Deterministic: no network, no external art. The script rewrites the 18 tintable plates, leaves `assets.json`, `logo.png`, `icons/` and `contact_sheet.png` untouched, then mirrors the PNG tree to Real's live Workspace.

```bash
python Assets/build_assets.py                 # rebuild plates + mirror to Real Workspace
python Assets/build_assets.py --no-mirror     # rebuild plates in place only
```

Mirror targets resolve from `%LOCALAPPDATA%\Real` by default (both, kept flat-tree: `Assets/*.png` + `Assets/icons/*.png`):

- `%LOCALAPPDATA%\Real\workspace\Assets\`
- `%LOCALAPPDATA%\Real\data\Workspace\Assets\`

## Style

Precision workshop instrument: machined plates, 3px corner radius, bevel shading on the outer 1–2 px rim only. Every plate's flat face is pure white `#FFFFFF` RGBA, because the theme multiplies it via `ImageColor3` (`tintable: true`) — any grey baked into the face would darken every theme token and break the Light theme. State changes are separate images (idle / hover / press), never tint alone. No text, no drop shadows, no gradients, no glass.

## Manifest — `assets.json`

DESIGN.md §8.1: `version: 1`, `basePath: "Assets/"`, `assets` map. Each entry: `{ file, w, h, slice: {l,t,r,b} | null, tintable }`. Plate keys are the §8.2 canonical names; icon keys are bare names with `file: "icons/<name>.png"`. `slice` is the uniform 9-slice inset in px; Roblox `SliceCenter = Rect(l, t, w - r, h - b)`.

## Plates (19 canonical keys)

| Key | File | px | Slice {l,t,r,b} | SliceCenter | Tintable | Bytes | Use |
|---|---|---|---|---|---|---|---|
| `button_idle` | `button_idle.png` | 96×40 | {12,12,12,12} | Rect(12,12,84,28) | yes | 0.4 KB | default neutral button plate, rest |
| `button_hover` | `button_hover.png` | 96×40 | {12,12,12,12} | Rect(12,12,84,28) | yes | 0.4 KB | default neutral button plate, hover |
| `button_press` | `button_press.png` | 96×40 | {12,12,12,12} | Rect(12,12,84,28) | yes | 0.4 KB | default neutral button plate, pressed (inverted bevel, darker face) |
| `button_accent_idle` | `button_accent_idle.png` | 96×40 | {12,12,12,12} | Rect(12,12,84,28) | yes | 0.4 KB | Primary button plate, rest; bright white base for Accent tinting |
| `button_accent_hover` | `button_accent_hover.png` | 96×40 | {12,12,12,12} | Rect(12,12,84,28) | yes | 0.4 KB | Primary button plate, hover |
| `button_accent_press` | `button_accent_press.png` | 96×40 | {12,12,12,12} | Rect(12,12,84,28) | yes | 0.4 KB | Primary button plate, pressed (inverted bevel) |
| `tab_idle` | `tab_idle.png` | 160×40 | {10,10,10,10} | Rect(10,10,150,30) | yes | 0.4 KB | sidebar tab plate, rest |
| `tab_hover` | `tab_hover.png` | 160×40 | {10,10,10,10} | Rect(10,10,150,30) | yes | 0.4 KB | sidebar tab plate, hover |
| `tab_active` | `tab_active.png` | 160×40 | {10,10,10,10} | Rect(10,10,150,30) | yes | 0.5 KB | sidebar tab plate, active: bright left accent notch + brighter face |
| `tile_idle` | `tile_idle.png` | 40×40 | {10,10,10,10} | Rect(10,10,30,30) | yes | 0.4 KB | square chrome icon button, rest |
| `tile_hover` | `tile_hover.png` | 40×40 | {10,10,10,10} | Rect(10,10,30,30) | yes | 0.4 KB | square chrome icon button, hover |
| `tile_press` | `tile_press.png` | 40×40 | {10,10,10,10} | Rect(10,10,30,30) | yes | 0.4 KB | square chrome icon button, pressed |
| `field` | `field.png` | 96×36 | {10,10,10,10} | Rect(10,10,86,26) | yes | 0.4 KB | recessed input well: inner top shadow, bright bottom lip, dark face |
| `card` | `card.png` | 96×48 | {12,12,12,12} | Rect(12,12,84,36) | yes | 0.6 KB | brushed panel card with hairline edge |
| `toggle_track_off` | `toggle_track_off.png` | 44×22 | {11,11,11,11} | Rect(11,11,33,11) | yes | 0.3 KB | chamfered rectangular toggle track, off |
| `toggle_track_on` | `toggle_track_on.png` | 44×22 | {11,11,11,11} | Rect(11,11,33,11) | yes | 0.3 KB | chamfered rectangular toggle track, on; bright face for Accent tinting |
| `toggle_knob` | `toggle_knob.png` | 20×20 | null | — | yes | 1.1 KB | knurled toggle knob, bright grey for Knob tinting |
| `slider_thumb` | `slider_thumb.png` | 14×24 | null | — | yes | 0.4 KB | vertical knurled slider grip, bright for tinting |
| `logo` | `logo.png` | 64×64 | null | — | yes | 1.3 KB | bench mark: hexagonal bolt nut with three lens cut-outs, white on transparent |

### Roblox usage

- 9-slice: `ImageLabel/ImageButton.ScaleType = Enum.ScaleType.Slice`, `SliceCenter = Rect(l, t, w - r, h - b)`, `ImageColor3` = theme token, `BackgroundTransparency = 1`.
- Button states: `button_idle` / `button_hover` / `button_press` tinted from `Interactive`→`Elevated` family; `button_accent_idle` / `_hover` / `_press` tinted `Accent`.
- `button_press` and `button_accent_press` have an inverted bevel (dark top, light bottom) and darker face; content offset is handled in code.
- `tab_idle` / `tab_hover` / `tab_active` (160×40): `tab_active` carries the bright 3px left accent notch and brighter face; tint `tab_active` from `Interactive`/`Accent` as the theme dictates.
- `tile_*` (40×40): minimize, close, toast close, console Clear icon buttons.
- `field` (96×36): recessed input well — tint with `Input`; text in `Text`.
- `card` (96×48): brushed panel card / notification / modal sheet — tint with `Elevated` or `Surface`.
- `toggle_track_off` / `toggle_track_on` (44×22, chamfered rectangle — never a pill); `toggle_track_on` is bright for `Accent` tinting. `toggle_knob` (20×20, knurled disc) tinted `Knob`.
- `slider_thumb` (14×24, vertical knurled grip) tinted `Knob` or `Accent`.
- `logo` (64×64): white hex-bolt three-lens bench mark; tint `Accent` in sidebar header, loading card and minimized bar.

## Icons

69 icons, all `icons/<name>.png`, 64×64, white `#FFFFFF` line art on transparent, ~3.6px stroke at 4× supersample, geometric line style. Key = name, `file = icons/<name>.png`, `slice: null`, `tintable: true`. Tint with `SubText` at rest, `Text` on hover, `Accent` when active.

Canonical 52 (§8.2): `home`, `sliders`, `star`, `settings`, `zap`, `shield`, `terminal`, `folder`, `search`, `close`, `minimize`, `plus`, `check`, `chevron-down`, `info`, `alert`, `flag`, `copy`, `refresh`, `user`, `lock`, `key`, `eye`, `globe`, `code`, `trash`, `edit`, `link`, `clock`, `cpu`, `database`, `package`, `discord`, `sparkles`, `heart`, `gamepad`, `image`, `music`, `sword`, `crown`, `gift`, `wifi`, `dot`, `wand`, `circle`, `menu`, `file`, `save`, `fire`, `bolt`, `console`, `default`

Extra additive keys: `bench`, `box`, `caliper`, `chevron`, `chevron-right`, `chevron-up`, `clipboard`, `gear`, `hammer`, `minus`, `reload`, `screwdriver`, `users`, `warning`, `worklamp`, `wrench`, `x`

- `bolt` → same artwork as `zap`
- `box` → same artwork as `package`
- `chevron` → same artwork as `chevron-down`
- `clipboard` → same artwork as `copy`
- `gear` → same artwork as `settings`
- `minus` → same artwork as `minimize`
- `reload` → same artwork as `refresh`
- `warning` → same artwork as `alert`
- `x` → same artwork as `close`

## Preview

`contact_sheet.png` shows every plate and icon on the dark Bench background (`#111312`, top half) and the light Daylight background (`#EFEAD9`, bottom half); accent plates are shown tinted. verify_ui exempts `contact_sheet.png` from the manifest/orphan check.

## Pack checks (run by the generator on every build)

- Every rebuilt plate's centre pixel must be pure white `(255, 255, 255)`; `toggle_knob.png` carries a 1 px darker rim so the knob still reads on a white track.
- Plate dimensions and corner shapes match the slice insets in `assets.json`.
- Icons: 64×64, white-only RGB where visible, non-empty, transparent background and corners.
- Regenerate with `python Assets/build_assets.py`; edit the generator, never the PNGs.
