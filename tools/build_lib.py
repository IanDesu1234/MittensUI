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
    # Guard: every fragment needs a unique numeric prefix and the header/api
    # bookends must exist, so a misnamed file cannot silently reorder the build.
    seen_prefixes = {}
    for part in parts:
        prefix = part.name.split("_", 1)[0]
        if not prefix[:1].isdigit():
            raise SystemExit(f"fragment without numeric prefix: {part.name}")
        if prefix in seen_prefixes:
            raise SystemExit(f"duplicate fragment prefix {prefix}: {seen_prefixes[prefix]} and {part.name}")
        seen_prefixes[prefix] = part.name
    for required in ("00_header.luau", "06_api.luau"):
        if required not in {part.name for part in parts}:
            raise SystemExit(f"missing required fragment: {required}")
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
