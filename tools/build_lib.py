"""Concatenate UI LIBRARY/src/*.luau (sorted by name) into MittensUI.luau.

Fragments are the source of truth; the single file is generated.
Run from anywhere:  python tools/build_lib.py
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
OUT = ROOT / "MittensUI.luau"


def main() -> int:
    parts = sorted(SRC.glob("*.luau"))
    if not parts:
        raise SystemExit("no fragments in src/")
    chunks = []
    for part in parts:
        text = part.read_text(encoding="utf-8")
        chunks.append(text.replace("\r\n", "\n").rstrip("\n") + "\n")
    body = "\n".join(chunks)
    OUT.write_text(body, encoding="utf-8", newline="\n")
    print(f"build_lib: {len(parts)} fragments -> {OUT.name} ({len(body)} bytes, {body.count(chr(10))} lines)")
    for part in parts:
        print(f"  - {part.name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
