"""One-time extraction of reusable sections from the pre-refactor MittensUI.luau.

Kept for provenance; the fragments under src/ are the editable source of truth
from here on and are assembled by tools/build_lib.py.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "MittensUI.luau"
OUT = ROOT / "src"
OUT.mkdir(exist_ok=True)

lines = SRC.read_text(encoding="utf-8").splitlines()


def grab(start: int, end: int) -> str:
    """1-based inclusive line range."""
    return "\n".join(lines[start - 1 : end]) + "\n"


(OUT / "01a_services_themes.luau").write_text(grab(99, 518), encoding="utf-8")
(OUT / "01c_assets_icons.luau").write_text(grab(688, 1152), encoding="utf-8")
(OUT / "01d_gui_notifications.luau").write_text(grab(1154, 1506), encoding="utf-8")
print("extracted", len(lines), "lines")
