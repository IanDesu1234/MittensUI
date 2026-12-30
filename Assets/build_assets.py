"""Rebuild the tintable 9-slice plates for OllieUI Bench Edition.

The plates are multiplied by theme colours (ImageColor3), so their flat face
MUST be pure white. Shading lives only on the outer 1-2 px rim (bevel), where
it reads as a physical edge without shifting the theme token.

Run:
    python Assets/build_assets.py              # rebuild + mirror to Real Workspace
    python Assets/build_assets.py --no-mirror  # rebuild in place only

Icons, logo.png, assets.json and contact_sheet.png are left untouched.
"""

from __future__ import annotations

import os
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent
WORKSPACE_ROOT = Path(os.environ.get("LOCALAPPDATA", Path.home() / "AppData" / "Local")) / "Real"
SS = 4  # supersample factor for clean antialiased corners

# file: (w, h, shape, bevel profile)
# profile keys -> top/bottom edge darkening factor (1.0 = pure white face)
PLATES = {
    "button_idle.png": (96, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.86}),
    "button_hover.png": (96, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.93}),
    "button_press.png": (96, 40, ("rrect", 3), {"top": 0.86, "bottom": 1.00}),
    "button_accent_idle.png": (96, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.86}),
    "button_accent_hover.png": (96, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.93}),
    "button_accent_press.png": (96, 40, ("rrect", 3), {"top": 0.86, "bottom": 1.00}),
    "tab_idle.png": (160, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.88}),
    "tab_hover.png": (160, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.92}),
    "tab_active.png": (160, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.88}),
    "tile_idle.png": (40, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.88}),
    "tile_hover.png": (40, 40, ("rrect", 3), {"top": 1.00, "bottom": 0.92}),
    "tile_press.png": (40, 40, ("rrect", 3), {"top": 0.86, "bottom": 1.00}),
    "field.png": (96, 36, ("rrect", 3), {"top": 0.82, "bottom": 1.00, "well": True}),
    "card.png": (96, 48, ("rrect", 4), {"top": 1.00, "bottom": 0.90}),
    "toggle_track_off.png": (44, 22, ("chamfer", 4), {"top": 1.00, "bottom": 0.86}),
    "toggle_track_on.png": (44, 22, ("chamfer", 4), {"top": 1.00, "bottom": 0.86}),
    "toggle_knob.png": (20, 20, ("circle", 0), {"ring": 0.82}),
    "slider_thumb.png": (14, 24, ("rrect", 3), {"top": 1.00, "bottom": 0.86}),
}


def shape_mask(w: int, h: int, shape: tuple, scale: int = SS) -> Image.Image:
    """Return an L-mode antialiased mask at 1x size."""
    W, H = w * scale, h * scale
    mask = Image.new("L", (W, H), 0)
    draw = ImageDraw.Draw(mask)
    kind, param = shape
    if kind == "rrect":
        r = param * scale
        draw.rounded_rectangle((0, 0, W - 1, H - 1), radius=r, fill=255)
    elif kind == "chamfer":
        c = param * scale
        pts = [
            (c, 0), (W - 1 - c, 0), (W - 1, c), (W - 1, H - 1 - c),
            (W - 1 - c, H - 1), (c, H - 1), (0, H - 1 - c), (0, c),
        ]
        draw.polygon(pts, fill=255)
    elif kind == "circle":
        draw.ellipse((0, 0, W - 1, H - 1), fill=255)
    else:
        raise ValueError(shape)
    return mask.resize((w, h), Image.Resampling.LANCZOS)


def build_plate(name: str, w: int, h: int, shape: tuple, prof: dict) -> Image.Image:
    mask = shape_mask(w, h, shape)
    face = Image.new("L", (w, h), 255)
    px = face.load()

    top = prof.get("top", 1.0)
    bottom = prof.get("bottom", 1.0)
    ring = prof.get("ring")
    well = prof.get("well", False)

    if ring is not None:
        # 1 px darker rim on discs so a white knob still reads on a light track.
        inner = shape_mask(w, h, ("circle", 0))
        inner_px = inner.load()
        for y in range(h):
            for x in range(w):
                if x == 0 or y == 0 or x == w - 1 or y == h - 1:
                    px[x, y] = int(255 * ring)
                elif inner_px[x, y] < 200:
                    px[x, y] = int(255 * 0.95)
        return _compose(face, mask)

    # Edge bevels: only the outer rows are shaded so the 9-slice centre stays flat.
    for x in range(w):
        if top < 1.0:
            px[x, 0] = int(255 * top)
            if h > 6:
                px[x, 1] = int(255 * min(1.0, top + (1.0 - top) * 0.45))
        if bottom < 1.0:
            px[x, h - 1] = int(255 * bottom)
            if h > 6:
                px[x, h - 2] = int(255 * min(1.0, bottom + (1.0 - bottom) * 0.45))
    if well:
        # Recessed well: slightly darker side walls too.
        for y in range(h):
            px[0, y] = min(px[0, y], int(255 * 0.92))
            px[w - 1, y] = min(px[w - 1, y], int(255 * 0.92))

    return _compose(face, mask)


def _compose(face: Image.Image, mask: Image.Image) -> Image.Image:
    img = Image.new("RGBA", face.size, (255, 255, 255, 0))
    src = face.load()
    dst = img.load()
    m = mask.load()
    for y in range(face.size[1]):
        for x in range(face.size[0]):
            a = m[x, y]
            if a:
                v = src[x, y]
                dst[x, y] = (v, v, v, a)
    return img


def mirror(target: Path) -> None:
    target.mkdir(parents=True, exist_ok=True)
    for name in PLATES:
        shutil.copy2(ROOT / name, target / name)
    for extra in ("logo.png",):
        if (ROOT / extra).exists():
            shutil.copy2(ROOT / extra, target / extra)
    icons_src = ROOT / "icons"
    icons_dst = target / "icons"
    if icons_src.exists():
        icons_dst.mkdir(parents=True, exist_ok=True)
        for icon in icons_src.glob("*.png"):
            shutil.copy2(icon, icons_dst / icon.name)


def main() -> int:
    total = 0
    for name, (w, h, shape, prof) in PLATES.items():
        img = build_plate(name, w, h, shape, prof)
        path = ROOT / name
        img.save(path, "PNG", optimize=True)
        total += path.stat().st_size
        # contract checks: flat white centre
        c = img.getpixel((w // 2, h // 2))
        if name not in ("toggle_knob.png",) and c[:3] != (255, 255, 255):
            print(f"FAIL {name}: centre is {c}, expected pure white")
            return 1
    print(f"rebuilt {len(PLATES)} plates, {total / 1024:.1f} KB")

    if "--no-mirror" not in sys.argv:
        targets = [
            WORKSPACE_ROOT / "workspace" / "Assets",
            WORKSPACE_ROOT / "data" / "Workspace" / "Assets",
        ]
        for t in targets:
            if t.parent.exists():
                mirror(t)
                print(f"mirrored -> {t}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
