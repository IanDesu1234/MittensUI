#!/usr/bin/env python3
"""OllieUI Bench Edition verification harness.

Run from the workspace root (the milestone check does exactly this):

    python tools/verify_ui.py

Checks the normative contract in docs/DESIGN.md (sections 2-9, 13):
  artifacts  - required files exist and the design spec is populated
  compile    - Lune parses Rayfield.luau and Example.luau cleanly
  api        - public surface frozen, Example calls resolve, every element exercised
  geometry   - baseline geometry constants kept; radius literals on the Bench scale
  themes     - 3 built-ins, exact section 4.1 palettes, section 4.3 contrast floors
  typography - the four font constants kept, every Font assignment uses them,
               numeric readouts set in FONT_CODE
  icons      - no emoji codepoints; ICON_GLYPHS matches section 8.4 mapping/allowlist
  copy       - banned placeholder strings gone, Bench copy present
  resolver   - Library:_asset lookup, opt-ins and state keys present (section 8.3)
  assets     - Assets/assets.json canonical manifest, RGBA PNG checks via Pillow,
               RGBA/alpha/white-icon pixel checks, ASSET_MANIFEST mirror, Real workspace
               mirror, required pack files (build_assets.py, README.md, contact_sheet.png)
  hygiene    - no UIGradient, banned easings, TODO/FIXME/lorem/placeholder residue

Exit code 0 only when every check passes. Stdlib + Pillow (image RGBA/alpha/pixels);
Python 3.8+.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAYFIELD = ROOT / "Rayfield.luau"
EXAMPLE = ROOT / "Example.luau"
DESIGN = ROOT / "docs" / "DESIGN.md"
ASSETS = ROOT / "Assets"
MANIFEST = ASSETS / "assets.json"
COMPILE_CHECK = ROOT / "tools" / "compile_check.luau"

# ---------------------------------------------------------------------------
# Normative contract (docs/DESIGN.md)
# ---------------------------------------------------------------------------

IGNORED_ASSET_NAMES = {"readme.md", "license", "license.md", "license.txt"}

REQUIRED_LIBRARY_METHODS = {
    "CreateWindow",
    "Notify",
    "ChangeTheme",
    "SaveConfiguration",
    "LoadConfiguration",
    "Destroy",
    "GetTheme",
}

REQUIRED_WINDOW_METHODS = {
    "CreateTab",
    "Minimize",
    "Restore",
    "Toggle",
    "ChangeTheme",
    "Notify",
    "Destroy",
}

REQUIRED_TAB_METHODS = {
    "CreateSection",
    "CreateDivider",
    "CreateLabel",
    "CreateParagraph",
    "CreateStat",
    "CreateProgressBar",
    "CreateConsole",
    "CreateButton",
    "CreateToggle",
    "CreateSlider",
    "CreateDropdown",
    "CreateInput",
    "CreateKeybind",
    "CreateColorPicker",
}

GEOMETRY_CONSTANTS = {
    "CONFIG_SCHEMA_VERSION": 2,
    "WINDOW_WIDTH": 660,
    "WINDOW_HEIGHT": 480,
    "SIDEBAR_WIDTH": 180,
    "ELEMENT_GAP": 8,
}

THEME_FIELDS = (
    "Background",
    "Surface",
    "Elevated",
    "Interactive",
    "Input",
    "Text",
    "SubText",
    "Accent",
    "OnAccent",
    "Knob",
    "Stroke",
    "Danger",
    "Shadow",
)
COLOR_FIELDS = THEME_FIELDS
REQUIRED_THEME_NAMES = {"Default", "Slate", "Light"}

EXPECTED_THEMES = {
    "Default": {
        "Background": "#0f1110",
        "Surface": "#151816",
        "Elevated": "#1b1f1c",
        "Interactive": "#252a26",
        "Input": "#0c0e0d",
        "Text": "#ece8df",
        "SubText": "#9c9a8e",
        "Accent": "#e8a33d",
        "OnAccent": "#1a1206",
        "Knob": "#f2ede0",
        "Stroke": "#f4efe2",
        "StrokeTransparency": 0.88,
        "Danger": "#e2685f",
        "Shadow": "#000000",
    },
    "Slate": {
        "Background": "#0e1013",
        "Surface": "#14171b",
        "Elevated": "#1b1f25",
        "Interactive": "#262c34",
        "Input": "#0b0d10",
        "Text": "#e9ebee",
        "SubText": "#9aa2ae",
        "Accent": "#7fb2d9",
        "OnAccent": "#08131c",
        "Knob": "#eef1f4",
        "Stroke": "#ffffff",
        "StrokeTransparency": 0.88,
        "Danger": "#e06c75",
        "Shadow": "#000000",
    },
    "Light": {
        "Background": "#e9e6de",
        "Surface": "#f3f1ea",
        "Elevated": "#fbfaf5",
        "Interactive": "#e1ded4",
        "Input": "#edebe3",
        "Text": "#1c1b17",
        "SubText": "#5c5a50",
        "Accent": "#a64b12",
        "OnAccent": "#fff8ef",
        "Knob": "#ffffff",
        "Stroke": "#000000",
        "StrokeTransparency": 0.86,
        "Danger": "#b3261e",
        "Shadow": "#000000",
    },
}

CONTRAST_PAIRS = (
    ("Text", "Background", 7.0),
    ("Text", "Surface", 7.0),
    ("Text", "Elevated", 7.0),
    ("Text", "Interactive", 7.0),
    ("SubText", "Background", 4.5),
    ("SubText", "Surface", 4.5),
    ("SubText", "Elevated", 4.5),
    ("Accent", "Background", 4.5),
    ("Accent", "Surface", 4.5),
    ("Accent", "Elevated", 4.5),
    ("OnAccent", "Accent", 4.5),
    ("Danger", "Elevated", 4.5),
)

RETIRED_ACCENTS = ("#7C8CF8", "#8B7CF6", "#4F6BFF")

ALLOWED_RADII = {2.0, 3.0, 4.0, 6.0, 10.0, 14.0}

# DESIGN.md section 8.4 glyph table (normative; all entries in BMP).
GLYPH_GROUPS = [
    (("settings", "gear"), "\u2318"),
    (("home",), "\u2302"),
    (("user", "users", "discord", "eye"), "\u25c9"),
    (("shield",), "\u25a2"),
    (("lock",), "\u2298"),
    (("key",), "\u22b8"),
    (("zap", "bolt"), "\u21af"),
    (("star",), "\u22c6"),
    (("terminal", "console", "cpu"), "\u25a3"),
    (("sliders", "menu"), "\u2261"),
    (("package", "box", "gamepad", "gift"), "\u25c8"),
    (("search",), "\u2315"),
    (("close", "x"), "\u00d7"),
    (("minimize", "minus"), "\u2014"),
    (("plus",), "+"),
    (("check",), "\u221a"),
    (("copy", "clipboard"), "\u25a4"),
    (("save", "chevron"), "\u25bc"),
    (("folder", "file", "database"), "\u25a5"),
    (("refresh", "reload"), "\u21ba"),
    (("info",), "\u24d8"),
    (("alert", "warning"), "!"),
    (("heart",), "\u24d7"),
    (("flag",), "\u25e4"),
    (("fire",), "\u25b2"),
    (("sparkles", "wand"), "\u25c7"),
    (("globe", "wifi"), "\u25ce"),
    (("code",), "\u2039\u203a"),
    (("music",), "\u25b7"),
    (("sword",), "\u2020"),
    (("crown",), "\u25b4"),
    (("clock",), "\u25f7"),
    (("trash",), "\u232b"),
    (("edit",), "\u2301"),
    (("link",), "\u21c4"),
    (("image",), "\u25a6"),
    (("circle",), "\u25cf"),
    (("dot",), "\u2022"),
    (("default",), "\u25c6"),
]
EXPECTED_GLYPHS = {key: glyph for keys, glyph in GLYPH_GROUPS for key in keys}
BASELINE_ICON_KEYS = set(EXPECTED_GLYPHS)
# Section 14 held value: settings glyph may be U+2318 or U+2261.
GLYPH_ALTS = {"settings": {"\u2318", "\u2261"}, "gear": {"\u2318", "\u2261"}}
GLYPH_ALLOWLIST = set("".join(EXPECTED_GLYPHS.values()))
ALLOWED_ASCII_GLYPHS = set("+!")

EXPECTED_FONTS = {
    "FONT": "Enum.Font.Gotham",
    "FONT_MED": "Enum.Font.GothamMedium",
    "FONT_BOLD": "Enum.Font.GothamBold",
    "FONT_CODE": "Enum.Font.Code",
}
READOUT_ELEMENTS = ("Stat", "ProgressBar", "Console", "Slider", "Keybind")

BANNED_COPY = ("Search...", "Paste your key here...", "Press a key...")
REQUIRED_BENCH_COPY = ("Filter elements", "Paste key", "Press a key", "OLLIEUI / BENCH")

# DESIGN.md section 8.2 canonical keys: key -> (w, h, slice tuple or None).
CANONICAL_PLATES = {
    "button_idle": (96, 40, (12, 12, 12, 12)),
    "button_hover": (96, 40, (12, 12, 12, 12)),
    "button_press": (96, 40, (12, 12, 12, 12)),
    "button_accent_idle": (96, 40, (12, 12, 12, 12)),
    "button_accent_hover": (96, 40, (12, 12, 12, 12)),
    "button_accent_press": (96, 40, (12, 12, 12, 12)),
    "tab_idle": (160, 40, (10, 10, 10, 10)),
    "tab_hover": (160, 40, (10, 10, 10, 10)),
    "tab_active": (160, 40, (10, 10, 10, 10)),
    "tile_idle": (40, 40, (10, 10, 10, 10)),
    "tile_hover": (40, 40, (10, 10, 10, 10)),
    "tile_press": (40, 40, (10, 10, 10, 10)),
    "field": (96, 36, (10, 10, 10, 10)),
    "card": (96, 48, (12, 12, 12, 12)),
    "toggle_track_off": (44, 22, (11, 11, 11, 11)),
    "toggle_track_on": (44, 22, (11, 11, 11, 11)),
    "toggle_knob": (20, 20, None),
    "slider_thumb": (14, 24, None),
    "logo": (64, 64, None),
}
CANONICAL_ICONS = (
    "home", "sliders", "star", "settings", "zap", "shield", "terminal", "folder",
    "search", "close", "minimize", "plus", "check", "chevron-down", "info", "alert",
    "flag", "copy", "refresh", "user", "lock", "key", "eye", "globe", "code",
    "trash", "edit", "link", "clock", "cpu", "database", "package", "discord",
    "sparkles", "heart", "gamepad", "image", "music", "sword", "crown", "gift",
    "wifi", "dot", "wand", "circle", "menu", "file", "save", "fire", "bolt",
    "console", "default",
)
ICON_SLUG_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")
STATE_IMAGE_GROUPS = (
    ("button_idle", "button_hover", "button_press"),
    ("button_accent_idle", "button_accent_hover", "button_accent_press"),
    ("tab_idle", "tab_hover", "tab_active"),
    ("tile_idle", "tile_hover", "tile_press"),
)

MAX_ASSET_BYTES = 200 * 1024
MAX_PACK_BYTES = 2 * 1024 * 1024

SLOP_RE = re.compile(
    r"\b(TODO|FIXME|HACK|XXX|lorem ipsum|coming soon|not implemented|placeholder stub)\b",
    re.IGNORECASE,
)
PLACEHOLDER_RE = re.compile(r"\bplaceholder\b", re.IGNORECASE)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


class Report:
    def __init__(self):
        self.rows = []

    def add(self, section, ok, detail):
        self.rows.append((section, bool(ok), str(detail)))

    def failures(self):
        return [row for row in self.rows if not row[1]]


def read_text(path):
    return Path(path).read_text(encoding="utf-8-sig", errors="replace")


def strip_lua_comments(source):
    """Replace Lua comments with spaces while preserving strings and line count."""
    out = []
    i = 0
    n = len(source)
    while i < n:
        c = source[i]
        if c == "-" and source.startswith("--", i):
            long_comment = re.match(r"--\[(=*)\[", source[i:])
            if long_comment:
                close = "]" + long_comment.group(1) + "]"
                end = source.find(close, i + long_comment.end())
                end = n if end == -1 else end + len(close)
            else:
                end = source.find("\n", i)
                end = n if end == -1 else end
            out.append(re.sub(r"[^\n]", " ", source[i:end]))
            i = end
            continue
        if c == "[":
            long_string = re.match(r"\[(=*)\[", source[i:])
            if long_string:
                close = "]" + long_string.group(1) + "]"
                end = source.find(close, i + long_string.end())
                end = n if end == -1 else end + len(close)
                out.append(source[i:end])
                i = end
                continue
        if c in ('"', "'", "`"):
            quote = c
            start = i
            i += 1
            while i < n:
                ch = source[i]
                if ch == "\\" and i + 1 < n:
                    i += 2
                    continue
                i += 1
                if ch == quote:
                    break
            out.append(source[start:i])
            continue
        out.append(c)
        i += 1
    return "".join(out)


def brace_pairs(source):
    """Map opening brace index -> closing brace index, skipping strings/comments."""
    pairs = {}
    stack = []
    i = 0
    n = len(source)
    while i < n:
        c = source[i]
        if c == "-" and source.startswith("--", i):
            long_comment = re.match(r"--\[(=*)\[", source[i:])
            if long_comment:
                close = "]" + long_comment.group(1) + "]"
                end = source.find(close, i + long_comment.end())
                i = n if end == -1 else end + len(close)
            else:
                end = source.find("\n", i)
                i = n if end == -1 else end
            continue
        if c == "[":
            long_string = re.match(r"\[(=*)\[", source[i:])
            if long_string:
                close = "]" + long_string.group(1) + "]"
                end = source.find(close, i + long_string.end())
                i = n if end == -1 else end + len(close)
                continue
        if c in ('"', "'", "`"):
            quote = c
            i += 1
            while i < n:
                ch = source[i]
                if ch == "\\" and i + 1 < n:
                    i += 2
                    continue
                i += 1
                if ch == quote:
                    break
            continue
        if c == "{":
            stack.append(i)
        elif c == "}":
            if stack:
                pairs[stack.pop()] = i
        i += 1
    return pairs


def find_named_table(source, name):
    """Return the text of `local <name> ... = { ... }` or None."""
    match = re.search(r"local\s+" + re.escape(name) + r"\b[^=\n]*=\s*\{", source)
    if not match:
        return None
    eq_idx = source.find("=", match.start())
    open_idx = source.find("{", eq_idx) if eq_idx != -1 else -1
    if open_idx == -1:
        return None
    close_idx = brace_pairs(source).get(open_idx)
    if close_idx is None:
        return None
    return source[open_idx : close_idx + 1]


def normalize_hex(raw):
    raw = raw.strip()
    if raw.startswith("#"):
        raw = raw[1:]
    if re.fullmatch(r"[0-9a-fA-F]{3}", raw):
        raw = "".join(ch * 2 for ch in raw)
    if re.fullmatch(r"[0-9a-fA-F]{6}", raw):
        return "#" + raw.lower()
    return None


def hex_to_rgb(hex_color):
    h = hex_color.lstrip("#")
    return tuple(int(h[i : i + 2], 16) / 255.0 for i in (0, 2, 4))


def luminance(hex_color):
    channels = []
    for c in hex_to_rgb(hex_color):
        channels.append(c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4)
    r, g, b = channels
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def parse_themes(source):
    """Find theme tables owning Name + Background + Accent; smallest wins."""
    pairs = brace_pairs(source)
    candidates = []
    for open_idx, close_idx in pairs.items():
        body = source[open_idx : close_idx + 1]
        if len(body) > 5000:
            continue
        name_match = re.search(r'\bName\s*=\s*"([^"]+)"', body)
        if not name_match:
            continue
        colors = {}
        for tok in COLOR_FIELDS:
            m = re.search(
                r"\b" + tok + r'\s*=\s*Color3\.fromHex\(\s*["\'](#[0-9A-Fa-f]{3,6})["\']\s*\)',
                body,
            )
            if m:
                colors[tok] = normalize_hex(m.group(1))
        st = re.search(r"\bStrokeTransparency\s*=\s*([0-9.]+)", body)
        if st:
            colors["StrokeTransparency"] = float(st.group(1))
        if sum(1 for f in ("Background", "Surface", "Elevated", "Text", "SubText", "Accent") if f in colors) >= 5:
            candidates.append((len(body), name_match.group(1), colors))
    themes = {}
    for _, name, colors in sorted(candidates, key=lambda item: item[0]):
        if name not in themes:
            themes[name] = colors
    return themes


def extract_methods(source):
    stripped = strip_lua_comments(source)
    methods = {"Library": set(), "Window": set(), "Tab": set()}
    for cls, name in re.findall(r"\bfunction\s+(Library|Window|Tab)[:.](\w+)\s*\(", stripped):
        methods[cls].add(name)
    return methods


def forbidden_emoji_codepoints(text):
    """DESIGN 8.4 / 13.4 hard bans plus the emoji-presentation block.

    U+1F000 and above, U+FE0F, U+200D are banned outright. Dingbats /
    misc-symbols U+2600-U+27BF are banned except the geometric check U+2713.
    """
    bad = set()
    for ch in text:
        cp = ord(ch)
        if cp >= 0x1F000 or cp in (0xFE0F, 0x200D):
            bad.add(cp)
        elif 0x2600 <= cp <= 0x27BF and cp != 0x2713:
            bad.add(cp)
    return bad


def fmt_cp(cp):
    return "U+%04X" % cp


def decode_lua_string(raw):
    def repl_u(match):
        try:
            return chr(int(match.group(1), 16))
        except Exception:  # noqa: BLE001
            return match.group(0)

    out = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", repl_u, raw)
    out = re.sub(r"\\x([0-9A-Fa-f]{2})", lambda m: chr(int(m.group(1), 16)), out)
    return out


def parse_number_tables(stripped):
    """Resolve simple `local T = { Key = 8, ... }` numeric tables plus scalar constants."""
    consts = {}
    table_consts = {}
    for match in re.finditer(
        r"^local\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*number\s*)?=\s*(-?[0-9]+(?:\.[0-9]+)?)\s*(?:$|--)",
        stripped,
        flags=re.MULTILINE,
    ):
        consts[match.group(1)] = float(match.group(2))
    for match in re.finditer(
        r"^local\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::[^=\n]+)?=\s*\{([^{}]*)\}",
        stripped,
        flags=re.MULTILINE,
    ):
        table_name, body = match.group(1), match.group(2)
        fields = dict(re.findall(r"([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)", body))
        if fields:
            for key, value in fields.items():
                table_consts["%s.%s" % (table_name, key)] = float(value)
    return consts, table_consts


# ---------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------


def check_artifacts(rep):
    required = [
        ("Rayfield.luau", RAYFIELD),
        ("Example.luau", EXAMPLE),
        ("docs/DESIGN.md", DESIGN),
        ("tools/compile_check.luau", COMPILE_CHECK),
        ("tools/verify_ui.py", Path(__file__).resolve()),
        ("Assets/ directory", ASSETS),
    ]
    for label, path in required:
        exists = path.exists()
        detail = "%s %s" % (label, "present" if exists else "MISSING")
        if exists and path.is_file():
            size = path.stat().st_size
            detail += " (%d bytes)" % size
            if size == 0:
                exists = False
                detail = "%s is empty" % label
        rep.add("artifacts", exists, detail)

    if DESIGN.is_file():
        doc = read_text(DESIGN)
        doc_ok = True
        why = []
        if len(doc.strip()) < 500:
            doc_ok = False
            why.append("too short (<500 chars)")
        if not re.search(r"\bBench\b", doc, flags=re.IGNORECASE):
            doc_ok = False
            why.append("does not name Bench Edition")
        hexes = {normalize_hex(m) for m in re.findall(r"#[0-9a-fA-F]{3,6}\b", doc)}
        hexes.discard(None)
        if len(hexes) < 6:
            doc_ok = False
            why.append("only %d distinct hex tokens" % len(hexes))
        if not re.search(r"typograph|font", doc, flags=re.IGNORECASE):
            doc_ok = False
            why.append("no typography section")
        if not re.search(r"antipattern|anti-pattern|audit|slop", doc, flags=re.IGNORECASE):
            doc_ok = False
            why.append("no anti-slop audit section")
        rep.add(
            "artifacts",
            doc_ok,
            "docs/DESIGN.md populated (%s)"
            % (", ".join(why) if why else "%d hex tokens" % len(hexes)),
        )


def check_compile(rep):
    lune = shutil.which("lune") or shutil.which("lune.exe")
    if not lune:
        rep.add("compile", False, "lune executable not found on PATH")
        return
    if not COMPILE_CHECK.is_file():
        rep.add("compile", False, "tools/compile_check.luau missing")
        return
    try:
        proc = subprocess.run(
            [lune, "run", str(COMPILE_CHECK)],
            cwd=str(ROOT),
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=90,
        )
    except Exception as exc:  # noqa: BLE001
        rep.add("compile", False, "could not run lune: %s" % exc)
        return
    output = (proc.stdout or "") + (proc.stderr or "")
    ok = proc.returncode == 0 and "compile-check: all" in output
    summary = " | ".join(line.strip() for line in output.strip().splitlines() if line.strip())
    rep.add("compile", ok, "exit=%d; %s" % (proc.returncode, summary[:700]))


def check_api(rep, rayfield_source, example_source):
    methods = extract_methods(rayfield_source)
    for cls, required in (
        ("Library", REQUIRED_LIBRARY_METHODS),
        ("Window", REQUIRED_WINDOW_METHODS),
        ("Tab", REQUIRED_TAB_METHODS),
    ):
        missing = sorted(required - methods[cls])
        rep.add(
            "api",
            not missing,
            "%s: %d methods; missing: %s"
            % (cls, len(methods[cls]), ", ".join(missing) if missing else "none"),
        )

    stripped = strip_lua_comments(rayfield_source)
    flags_ok = bool(
        re.search(r"\bLibrary\.Flags\s*=", stripped)
        or re.search(r"\bFlags\s*=\s*\{\s*\}", stripped)
    )
    rep.add(
        "api",
        flags_ok,
        "public Library.Flags table present" if flags_ok else "Library.Flags table missing",
    )
    themes_pub = bool(
        re.search(r"\bLibrary\.Themes\s*=", stripped)
        or re.search(r"\bThemes\s*=\s*(?:Themes\b|\{)", stripped)
    )
    rep.add(
        "api",
        themes_pub,
        "public Library.Themes table present" if themes_pub else "Library.Themes table missing",
    )

    themes = parse_themes(rayfield_source)
    missing_themes = sorted(REQUIRED_THEME_NAMES - set(themes))
    rep.add(
        "api",
        not missing_themes,
        "public themes "
        + (
            "present: %s" % ", ".join(sorted(themes))
            if not missing_themes
            else "missing: " + ", ".join(missing_themes)
        ),
    )

    req_hits = re.findall(r"(?<![A-Za-z0-9_.:])require\s*\(", stripped)
    rep.add(
        "api",
        not req_hits,
        "single-file: no require() in Rayfield.luau" if not req_hits else "Rayfield.luau calls require() (%d)" % len(req_hits),
    )

    code = strip_lua_comments(example_source)
    lib_calls = set(re.findall(r"\bLibrary:([A-Za-z_][A-Za-z0-9_]*)\s*\(", code))
    win_calls = set(re.findall(r"\bWindow:([A-Za-z_][A-Za-z0-9_]*)\s*\(", code))
    missing_lib = sorted(lib_calls - methods["Library"])
    missing_win = sorted(win_calls - methods["Window"])
    rep.add(
        "api",
        not missing_lib and not missing_win,
        "Example calls resolve"
        + ("; missing Library:%s" % missing_lib if missing_lib else "")
        + ("; missing Window:%s" % missing_win if missing_win else ""),
    )

    create_calls = set(re.findall(r":(Create[A-Z][A-Za-z0-9_]*)\s*\(", code))
    missing_create = sorted(create_calls - methods["Tab"] - methods["Window"] - methods["Library"])
    rep.add(
        "api",
        not missing_create,
        "Example Create* calls "
        + ("all implemented" if not missing_create else "missing: %s" % ", ".join(missing_create)),
    )

    unused_example = sorted(REQUIRED_TAB_METHODS - create_calls)
    rep.add(
        "api",
        not unused_example,
        "Example exercises every tab element"
        + (
            "; missing: %s" % ", ".join(unused_example)
            if unused_example
            else " (%d/%d)" % (len(REQUIRED_TAB_METHODS), len(REQUIRED_TAB_METHODS))
        ),
    )


def check_geometry(rep, rayfield_source):
    stripped = strip_lua_comments(rayfield_source)
    consts, table_consts = parse_number_tables(stripped)

    for name, expected in GEOMETRY_CONSTANTS.items():
        actual = consts.get(name)
        rep.add(
            "geometry",
            actual == float(expected),
            "%s = %s (expected %s)"
            % (name, ("%g" % actual) if actual is not None else "missing", "%g" % expected),
        )

    notify_width = consts.get("NOTIFY_WIDTH")
    rep.add(
        "geometry",
        notify_width == 320.0,
        "NOTIFY_WIDTH = %s (expected 320)"
        % (("%g" % notify_width) if notify_width is not None else "missing"),
    )

    bad = []
    checked = 0
    pattern = re.compile(r"CornerRadius\s*=\s*UDim\.new\(\s*([0-9.]+)\s*,\s*([^)]+?)\s*\)")
    for match in pattern.finditer(stripped):
        scale = float(match.group(1))
        offset_expr = match.group(2).strip()
        if scale != 0.0:
            checked += 1
            continue
        value = None
        if re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", offset_expr):
            value = float(offset_expr)
        elif offset_expr in consts:
            value = consts[offset_expr]
        elif offset_expr in table_consts:
            value = table_consts[offset_expr]
        else:
            m = re.fullmatch(r"([A-Za-z_][A-Za-z0-9_.]*)\s+or\s+([0-9]+(?:\.[0-9]+)?)", offset_expr)
            if m:
                if m.group(1) in consts:
                    value = consts[m.group(1)]
                elif m.group(1) in table_consts:
                    value = table_consts[m.group(1)]
                else:
                    value = float(m.group(2))
            else:
                continue
        checked += 1
        if value != 0.0 and value not in ALLOWED_RADII:
            line_no = stripped.count("\n", 0, match.start()) + 1
            bad.append("line %d: %s -> %g" % (line_no, offset_expr, value))

    rep.add(
        "geometry",
        not bad,
        "all %d resolved CornerRadius literals on the {2,3,4,6,10,14} scale" % checked
        if not bad
        else "off-scale corner radii: " + "; ".join(bad[:8]),
    )


def check_themes(rep, rayfield_source):
    themes = parse_themes(rayfield_source)
    if len(themes) < 3:
        rep.add("themes", False, "found %d theme table(s): %s" % (len(themes), ", ".join(sorted(themes)) or "none"))
        return

    for name in ("Default", "Slate", "Light"):
        colors = themes.get(name)
        if not colors:
            rep.add("themes", False, "%s theme table missing" % name)
            continue

        missing = [f for f in THEME_FIELDS if not colors.get(f)]
        if "StrokeTransparency" not in colors:
            missing.append("StrokeTransparency")
        if missing:
            rep.add("themes", False, "%s: missing tokens %s" % (name, ", ".join(missing)))
            continue

        expected = EXPECTED_THEMES[name]
        mismatches = []
        for field in COLOR_FIELDS:
            actual = colors.get(field)
            if actual != expected[field]:
                mismatches.append("%s=%s (want %s)" % (field, actual, expected[field]))
        st = colors.get("StrokeTransparency")
        if st is None or abs(st - expected["StrokeTransparency"]) > 1e-9:
            mismatches.append("StrokeTransparency=%s (want %s)" % (st, expected["StrokeTransparency"]))
        rep.add(
            "themes",
            not mismatches,
            "%s palette exact (DESIGN 4.1)" % name
            if not mismatches
            else "%s off-spec: %s" % (name, "; ".join(mismatches[:6])),
        )

        problems = []
        ratios = []
        for fg_field, bg_field, floor in CONTRAST_PAIRS:
            fg = colors.get(fg_field)
            bg = colors.get(bg_field)
            if not fg or not bg:
                continue
            ratio = contrast(fg, bg)
            ratios.append("%s/%s %.2f" % (fg_field, bg_field, ratio))
            if ratio + 1e-9 < floor:
                problems.append("%s on %s %.2f:1 < %.1f:1" % (fg_field, bg_field, ratio, floor))
        rep.add(
            "themes",
            not problems,
            "%s contrast: %s"
            % (name, ("FAIL " + "; ".join(problems)) if problems else "all 12 section-4.3 pairs pass (" + ", ".join(ratios[:3]) + ", ...)"),
        )

        if name == "Default":
            rep.add("themes", luminance(colors["Background"]) < 0.2, "Default is dark (%s)" % colors["Background"])
        if name == "Light":
            rep.add("themes", luminance(colors["Background"]) > 0.5, "Light is light (%s)" % colors["Background"])

    type_match = re.search(r"export\s+type\s+Theme\s*=\s*\{([\s\S]*?)\n\}", rayfield_source)
    if type_match:
        body = type_match.group(1)
        missing_fields = [f for f in list(COLOR_FIELDS) + ["StrokeTransparency"] if not re.search(r"\b" + f + r"\s*:", body)]
        rep.add(
            "themes",
            not missing_fields,
            "export type Theme carries every token" if not missing_fields else "export type Theme missing: %s" % ", ".join(missing_fields),
        )
    else:
        rep.add("themes", False, "export type Theme not found")

    lower = rayfield_source.lower()
    hits = [hexv for hexv in RETIRED_ACCENTS if hexv.lower() in lower]
    rep.add(
        "themes",
        not hits,
        "no retired indigo accents remain" if not hits else "retired accent hexes still in Rayfield.luau: " + ", ".join(hits),
    )


def check_typography(rep, rayfield_source):
    stripped = strip_lua_comments(rayfield_source)

    for name, expected in EXPECTED_FONTS.items():
        match = re.search(r"^local\s+" + name + r"\s*=\s*([^\n]+)$", stripped, flags=re.MULTILINE)
        actual = match.group(1).strip() if match else None
        rep.add(
            "typography",
            actual == expected,
            "%s = %s (expected %s)" % (name, actual if actual is not None else "missing", expected),
        )

    font_consts = set(re.findall(r"^local\s+(FONT[A-Za-z0-9_]*)\s*=", stripped, flags=re.MULTILINE))
    extra = sorted(font_consts - set(EXPECTED_FONTS))
    rep.add(
        "typography",
        not extra,
        "only the four font constants defined" if not extra else "extra font constants: " + ", ".join(extra),
    )

    stray_enum = []
    for line_no, line in enumerate(stripped.splitlines(), 1):
        if "Enum.Font." not in line:
            continue
        if not re.match(r"^local\s+FONT(?:_MED|_BOLD|_CODE)?\s*=\s*Enum\.Font\.[A-Za-z]+\s*$", line.strip()):
            stray_enum.append("line %d: %s" % (line_no, line.strip()[:70]))
    rep.add(
        "typography",
        not stray_enum,
        "Enum.Font.* only in the four FONT_* definitions"
        if not stray_enum
        else "inline Enum.Font usage: " + "; ".join(stray_enum[:6]),
    )

    bad_font_assign = []
    for match in re.finditer(r"\bFont\s*=\s*([^,\n;]+)", stripped):
        rhs = match.group(1).strip()
        line_no = stripped.count("\n", 0, match.start()) + 1
        line_start = stripped.rfind("\n", 0, match.start()) + 1
        line = stripped[line_start : stripped.find("\n", match.start())]
        if re.match(r"^\s*local\s+FONT", line):
            continue
        if "Enum.Font." in rhs or not re.match(r"^(FONT|FONT_MED|FONT_BOLD|FONT_CODE)\b", rhs):
            bad_font_assign.append("line %d: %s" % (line_no, line.strip()[:70]))
    rep.add(
        "typography",
        not bad_font_assign,
        "every Font assignment uses FONT/FONT_MED/FONT_BOLD/FONT_CODE"
        if not bad_font_assign
        else "Font assignment off the constants: " + "; ".join(bad_font_assign[:6]),
    )

    missing_readouts = []
    for element in READOUT_ELEMENTS:
        builder = re.search(r"\bfunction\s+Elements\." + element + r"\s*\(", stripped)
        method = re.search(r"\bfunction\s+Tab\.Create" + element + r"\s*\(", stripped)
        anchor = builder or method
        if not anchor:
            missing_readouts.append("%s (builder not found)" % element)
            continue
        next_fn = re.search(r"\nfunction\s+", stripped[anchor.end() :])
        end = anchor.end() + (next_fn.start() if next_fn else len(stripped) - anchor.end())
        region = stripped[anchor.start() : end]
        if "FONT_CODE" not in region:
            missing_readouts.append(element)
    rep.add(
        "typography",
        not missing_readouts,
        "readouts on FONT_CODE (Stat, ProgressBar, Console, Slider, Keybind)"
        if not missing_readouts
        else "readouts not on FONT_CODE: " + ", ".join(missing_readouts),
    )


def check_icons(rep, rayfield_source, example_source="", manifest_text=""):
    for label, text in (
        ("Rayfield.luau", rayfield_source),
        ("Example.luau", example_source),
        ("Assets/assets.json", manifest_text),
    ):
        bad_cps = forbidden_emoji_codepoints(text)
        rep.add(
            "icons",
            not bad_cps,
            "no emoji/hidden-joiner codepoints in %s" % label
            if not bad_cps
            else "%s has forbidden codepoints: %s" % (label, ", ".join(fmt_cp(cp) for cp in sorted(bad_cps)[:12])),
        )

    table = find_named_table(rayfield_source, "ICON_GLYPHS")
    if not table:
        rep.add("icons", False, "ICON_GLYPHS table not found")
        return
    entries = {
        key: decode_lua_string(raw)
        for key, raw in re.findall(r'([A-Za-z_][A-Za-z0-9_]*)\s*=\s*"((?:[^"\\]|\\.)*)"', table)
    }
    rep.add("icons", bool(entries), "ICON_GLYPHS parsed: %d entries" % len(entries))

    missing_keys = sorted(BASELINE_ICON_KEYS - set(entries))
    rep.add(
        "icons",
        not missing_keys,
        "every baseline icon key still resolves"
        if not missing_keys
        else "missing baseline icon keys: " + ", ".join(missing_keys),
    )

    disallowed = []
    for key, value in entries.items():
        for ch in value:
            cp = ord(ch)
            if cp < 128:
                if ch not in ALLOWED_ASCII_GLYPHS:
                    disallowed.append("%s=%r" % (key, value))
                    break
            elif ch not in GLYPH_ALLOWLIST:
                disallowed.append("%s=%s" % (key, fmt_cp(cp)))
                break
        else:
            if key == "code":
                if value != "\u2039\u203a":
                    disallowed.append("code=%r (want U+2039 U+203A)" % value)
            elif len(value) != 1:
                disallowed.append("%s has %d codepoints" % (key, len(value)))
    rep.add(
        "icons",
        not disallowed,
        "ICON_GLYPHS values within the section 8.4 allowlist"
        if not disallowed
        else "glyphs outside allowlist/multi-codepoint: " + "; ".join(disallowed[:8]),
    )

    wrong = []
    for key, expected in EXPECTED_GLYPHS.items():
        if key not in entries:
            continue
        actual = entries[key]
        if key in GLYPH_ALTS:
            if actual not in GLYPH_ALTS[key]:
                wrong.append("%s=%s (want U+2318 or U+2261)" % (key, " ".join(fmt_cp(ord(c)) for c in actual)))
        elif actual != expected:
            wrong.append(
                "%s %s != expected %s"
                % (key, " ".join(fmt_cp(ord(c)) for c in actual), " ".join(fmt_cp(ord(c)) for c in expected))
            )
    rep.add(
        "icons",
        not wrong,
        "ICON_GLYPHS matches DESIGN 8.4 mapping"
        if not wrong
        else "glyph mapping mismatches: " + "; ".join(wrong[:10]),
    )


def has_lua_string_literal(source, text):
    return re.search(r'(["\'])' + re.escape(text) + r"\1", source) is not None


def check_copy(rep, rayfield_source):
    present_banned = [token for token in BANNED_COPY if has_lua_string_literal(rayfield_source, token)]
    rep.add(
        "copy",
        not present_banned,
        "baseline placeholder copy removed" if not present_banned else "banned copy still present: " + ", ".join(present_banned),
    )
    missing_new = [token for token in REQUIRED_BENCH_COPY if not has_lua_string_literal(rayfield_source, token)]
    rep.add(
        "copy",
        not missing_new,
        "Bench copy present (Filter elements / Paste key / Press a key / OLLIEUI / BENCH)"
        if not missing_new
        else "missing Bench copy: " + ", ".join(missing_new),
    )


def check_resolver(rep, rayfield_source):
    stripped = strip_lua_comments(rayfield_source)
    fn = re.search(r"\bfunction\s+Library\s*:\s*_asset\s*\(", stripped)
    rep.add(
        "resolver",
        bool(fn),
        "Library:_asset present" if fn else "Library:_asset(key) not found (DESIGN 8.3 / 13.9)",
    )

    opt_ins = [
        ("Library.AssetOverrides", r"\bLibrary\.AssetOverrides\b|\bAssetOverrides\b"),
        ("Library.AssetFolder", r"\bLibrary\.AssetFolder\b|\bAssetFolder\b"),
        ("Library:SetAssetFolder", r"\bfunction\s+Library\s*:\s*SetAssetFolder\s*\("),
    ]
    for label, pat in opt_ins:
        rep.add("resolver", bool(re.search(pat, stripped)), "%s present" % label)

    checks = [
        ("override first", r"AssetOverrides[\s\S]{0,400}?\[\s*key\s*\]|AssetOverrides\s*\[\s*key\s*\]"),
        ("assets.json manifest", r"assets\.json|ASSET_MANIFEST|manifest"),
        ("AssetFolder or \"Assets\"", r"\(\s*Library\.AssetFolder\s+or\s+\"Assets\"\s*\)|AssetFolder\s+or\s+\"Assets\""),
        ("getcustomasset", r"\bgetcustomasset\b"),
        ("type(getcustomasset) guard", r"type\s*\(\s*getcustomasset\s*\)\s*==\s*\"function\""),
        ("pcall", r"\bpcall\s*\("),
        ("per-key cache", r"[Cc]ache|_resolved|_assetCache"),
    ]
    missing = [label for label, pat in checks if not re.search(pat, stripped)]
    rep.add(
        "resolver",
        not missing,
        "resolver order/guards present (override, manifest, AssetFolder, getcustomasset, type guard, pcall, cache)"
        if not missing
        else "resolver missing: " + ", ".join(missing),
    )

    if fn:
        window = stripped[max(0, fn.start() - 3000) : fn.start() + 7000]
        guarded = bool(
            re.search(r"pcall\s*\(\s*function[\s\S]{0,1400}?getcustomasset", window)
            or re.search(r"pcall\s*\(\s*getcustomasset", window)
            or re.search(r"pcall\s*\(\s*function[\s\S]{0,1400}?AssetOverrides", window)
        )
        rep.add("resolver", guarded, "resolver steps wrapped in pcall")

    setter = re.search(r"function\s+Library\s*:\s*SetAssetFolder\s*\(", stripped)
    if setter:
        setter_tail = stripped[setter.start() : setter.start() + 900]
        assigns = bool(re.search(r"Library\.AssetFolder\s*=\s*path\b|self\.AssetFolder\s*=\s*", setter_tail))
        validates = bool(
            re.search(r"type\s*\(\s*path\s*\)\s*~=\s*\"string\"", setter_tail)
            or re.search(r"type\s*\(\s*path\s*\)\s*==\s*\"string\"", setter_tail)
        ) and bool(
            re.search(r"path\s*~=\s*\"\"", setter_tail)
            or re.search(r"#\s*path\s*>\s*0", setter_tail)
            or re.search(r"trimmed\s*~=\s*\"\"", setter_tail)
        )
        rep.add(
            "resolver",
            assigns and validates,
            "SetAssetFolder assigns valid path and ignores invalid/empty",
        )

    overrides_default = bool(
        re.search(r"AssetOverrides\s*=\s*\{\s*\}", stripped)
        or re.search(r"AssetOverrides\s*=\s*\{\s*\}\s*,", stripped)
    )
    folder_default = bool(re.search(r"AssetFolder\s*=\s*nil\b", stripped)) or bool(
        re.search(r"AssetFolder\s*=\s*false\b", stripped)
    )
    rep.add(
        "resolver",
        overrides_default,
        "Library.AssetOverrides defaults to an empty table" if overrides_default else "Library.AssetOverrides has no empty-table default",
    )
    rep.add(
        "resolver",
        folder_default,
        "Library.AssetFolder defaults to nil" if folder_default else "Library.AssetFolder has no nil default",
    )

    for group in STATE_IMAGE_GROUPS:
        absent = [key for key in group if not re.search(r'["\']' + re.escape(key) + r'["\']', stripped)]
        rep.add(
            "resolver",
            not absent,
            "state keys wired: %s" % " / ".join(group)
            if not absent
            else "state image keys not wired: " + ", ".join(absent),
        )


def validate_png(path):
    data = path.read_bytes()
    if len(data) == 0:
        return None, "zero bytes"
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        return None, "bad PNG signature"
    width, height = struct.unpack(">II", data[16:24])
    if width == 0 or height == 0:
        return None, "PNG has zero dimension"
    return (width, height), "%dx%d, %d bytes" % (width, height, len(data))


def parse_slice(value, w, h):
    """Return (tuple_or_None, error_or_None)."""
    if value is None:
        return None, None
    if not isinstance(value, dict):
        return None, "slice must be null or {l,t,r,b} object"
    keys = ("l", "t", "r", "b")
    for k in keys:
        v = value.get(k)
        if isinstance(v, bool) or not isinstance(v, int):
            return None, "slice.%s must be an integer (got %r)" % (k, v)
    l, t, r, b = (value[k] for k in keys)
    if l < 0 or t < 0 or r < 0 or b < 0:
        return None, "slice insets must be >= 0"
    if l >= w or r >= w or t >= h or b >= h:
        return None, "slice insets must be < corresponding dimension (%dx%d)" % (w, h)
    return (l, t, r, b), None


def parse_lua_table_entries(table_text):
    """Parse `{ key = { ... }, ... }` into {key: entry_block_text}."""
    pairs = brace_pairs(table_text)
    close = pairs.get(0)
    entries = {}
    if close is None:
        return entries
    i = 1
    n = close
    while i < n:
        while i < n and table_text[i] in " \t\r\n,":
            i += 1
        if i >= n:
            break
        eq = table_text.find("=", i, n)
        if eq == -1:
            break
        key_part = table_text[i:eq].strip()
        open_brace = table_text.find("{", eq + 1, n)
        if open_brace == -1:
            break
        if table_text[eq + 1 : open_brace].strip():
            break
        close_brace = pairs.get(open_brace)
        if close_brace is None:
            break
        match = re.fullmatch(
            r'(?:\[\s*["\'](.+?)["\']\s*\]|([A-Za-z_][A-Za-z0-9_]*))', key_part
        )
        if match:
            key = match.group(1) or match.group(2)
            entries[key] = table_text[open_brace : close_brace + 1]
        i = close_brace + 1
    return entries


def lua_literal(value):
    esc = re.escape(str(value))
    return "(?:\"" + esc + "\"|'" + esc + "')"


def load_pil():
    try:
        from PIL import Image  # noqa: F401
        return Image
    except Exception:  # noqa: BLE001
        return None


def check_manifest_mirror(rep, rayfield_source, manifest_entries):
    """DESIGN 8.1 / Orchestrator: ASSET_MANIFEST in Rayfield mirrors assets.json."""
    table_text = find_named_table(rayfield_source, "ASSET_MANIFEST")
    if not table_text:
        rep.add("assets", False, "Rayfield.luau ASSET_MANIFEST table not found (must mirror Assets/assets.json)")
        return
    mirrored = parse_lua_table_entries(table_text)
    expected_keys = set(manifest_entries)
    missing = sorted(expected_keys - set(mirrored))
    extra = sorted(set(mirrored) - expected_keys)
    problems = []
    if missing:
        problems.append("missing keys (%d): %s" % (len(missing), ", ".join(missing[:8])))
    if extra:
        problems.append("extra non-manifest keys (%d): %s" % (len(extra), ", ".join(extra[:8])))

    for key in sorted(expected_keys & set(mirrored)):
        entry = manifest_entries[key]
        block = mirrored[key]
        file_name = entry.get("file")
        if not isinstance(file_name, str) or not re.search(r"\bfile\s*=\s*" + lua_literal(file_name), block):
            problems.append("%s: file %r not mirrored" % (key, file_name))
        w, h = entry.get("w"), entry.get("h")
        if not re.search(r"\bw\s*=\s*%d\b" % w, block) or not re.search(r"\bh\s*=\s*%d\b" % h, block):
            problems.append("%s: dims %sx%s not mirrored" % (key, w, h))
        sl = entry.get("slice")
        if sl is None:
            if not re.search(r"\bslice\s*=\s*(?:nil|false)\b", block):
                problems.append("%s: slice nil not mirrored" % key)
        elif isinstance(sl, dict):
            for k in ("l", "t", "r", "b"):
                v = sl.get(k)
                if not isinstance(v, int) or not re.search(r"\b%s\s*=\s*%d\b" % (k, v), block):
                    problems.append("%s: slice.%s=%r not mirrored" % (key, k, v))
        if entry.get("tintable") is True and not re.search(r"\btintable\s*=\s*true\b", block):
            problems.append("%s: tintable=true not mirrored" % key)

    rep.add(
        "assets",
        not problems,
        "Rayfield ASSET_MANIFEST mirrors assets.json (keys, files, dims, slices, tintable)"
        if not problems
        else "ASSET_MANIFEST mismatch (%d): %s" % (len(problems), "; ".join(problems[:8])),
    )


def check_workspace_mirror(rep, declared_paths):
    """Assets copied to the Real workspace so live smoke can resolve them."""
    local_app = os.environ.get("LOCALAPPDATA")
    if not local_app:
        rep.add("assets", False, "LOCALAPPDATA not set; cannot verify Real workspace Assets mirror")
        return
    mirror = Path(local_app) / "Real" / "workspace" / "Assets"
    if not mirror.is_dir():
        rep.add("assets", False, "Real workspace Assets mirror missing: %s" % mirror)
        return
    problems = []
    mirror_manifest = mirror / "assets.json"
    if not mirror_manifest.is_file():
        problems.append("assets.json missing")
    elif MANIFEST.is_file() and mirror_manifest.read_bytes() != MANIFEST.read_bytes():
        problems.append("assets.json differs from workspace manifest")
    missing = []
    stale = []
    for rel in sorted(declared_paths):
        src = ASSETS / rel
        dst = mirror / rel
        if not dst.is_file():
            missing.append(rel)
        elif src.is_file() and src.read_bytes() != dst.read_bytes():
            stale.append(rel)
    if missing:
        problems.append("%d missing (%s)" % (len(missing), ", ".join(missing[:6])))
    if stale:
        problems.append("%d stale (%s)" % (len(stale), ", ".join(stale[:6])))
    rep.add(
        "assets",
        not problems,
        "Real workspace Assets mirror matches workspace (%d files)" % len(declared_paths)
        if not problems
        else "Real workspace Assets mirror out of date: " + "; ".join(problems),
    )


def check_assets(rep, rayfield_source, manifest_text=""):
    if not ASSETS.is_dir():
        rep.add("assets", False, "Assets/ directory missing")
        return

    for label, rel in (
        ("Assets/assets.json", "assets.json"),
        ("Assets/build_assets.py", "build_assets.py"),
        ("Assets/README.md", "README.md"),
        ("Assets/contact_sheet.png", "contact_sheet.png"),
    ):
        path = ASSETS / rel
        ok = path.is_file() and path.stat().st_size > 0
        rep.add("assets", ok, "%s %s" % (label, "present (%d bytes)" % path.stat().st_size if ok else "MISSING"))

    pngs = sorted(p for p in ASSETS.rglob("*.png"))
    all_files = sorted(p for p in ASSETS.rglob("*") if p.is_file() and p.name.lower() not in IGNORED_ASSET_NAMES)
    rep.add(
        "assets",
        len(pngs) > 0,
        "Assets/ holds %d PNG file(s), %d file(s) total" % (len(pngs), len(all_files)),
    )

    if not MANIFEST.is_file():
        rep.add("assets", False, "Assets/assets.json manifest MISSING (DESIGN 8.1)")
        return
    try:
        manifest = json.loads(read_text(MANIFEST))
    except Exception as exc:  # noqa: BLE001
        rep.add("assets", False, "Assets/assets.json invalid JSON: %s" % exc)
        return

    rep.add("assets", isinstance(manifest, dict), "manifest parsed as a JSON object")
    if not isinstance(manifest, dict):
        return
    rep.add("assets", manifest.get("version") == 1, "manifest version == 1 (got %r)" % (manifest.get("version"),))
    base_path = manifest.get("basePath")
    rep.add("assets", base_path == "Assets/", "manifest basePath == 'Assets/' (got %r)" % (base_path,))

    entries = manifest.get("assets")
    if not isinstance(entries, dict):
        legacy = manifest.get("slots")
        if isinstance(legacy, dict):
            rep.add(
                "assets",
                False,
                "manifest uses legacy 'slots' (%d entries); DESIGN 8.1 requires 'assets' keyed by section 8.2 keys" % len(legacy),
            )
        else:
            rep.add("assets", False, "manifest 'assets' object missing (DESIGN 8.1)")
        return

    missing_plates = sorted(set(CANONICAL_PLATES) - set(entries))
    rep.add(
        "assets",
        not missing_plates,
        "all %d canonical plate/state keys present" % len(CANONICAL_PLATES)
        if not missing_plates
        else "missing canonical plate/state keys (%d): %s" % (len(missing_plates), ", ".join(missing_plates[:10])),
    )
    missing_icons = sorted(set(CANONICAL_ICONS) - set(entries))
    rep.add(
        "assets",
        not missing_icons,
        "all %d canonical icon keys present under icons/" % len(CANONICAL_ICONS)
        if not missing_icons
        else "missing canonical icon keys (%d): %s" % (len(missing_icons), ", ".join(missing_icons[:10])),
    )

    Image = load_pil()
    rep.add(
        "assets",
        Image is not None,
        "Pillow available for image validation" if Image is not None else "Pillow (PIL) missing: pip install pillow",
    )

    actual_paths = {
        p.relative_to(ASSETS).as_posix(): p for p in ASSETS.rglob("*") if p.is_file()
    }
    problems = []
    total_bytes = 0
    declared_paths = set()
    rgba_count = 0
    for key, entry in entries.items():
        if not isinstance(key, str):
            problems.append("%r: key is not a string" % (key,))
            continue
        if not isinstance(entry, dict):
            problems.append("%s: entry is not an object" % key)
            continue
        is_plate = key in CANONICAL_PLATES
        if not is_plate and not ICON_SLUG_RE.fullmatch(key):
            problems.append("%s: not a canonical plate key or lowercase icon slug" % key)
            continue

        file_name = entry.get("file")
        if not isinstance(file_name, str) or not file_name:
            problems.append("%s: file missing" % key)
            continue
        if "\\" in file_name or file_name.startswith("/") or ".." in file_name.split("/"):
            problems.append("%s: file %r must be Assets/-relative slash-separated" % (key, file_name))
            continue
        declared_paths.add(file_name)
        if file_name not in actual_paths:
            problems.append("%s: file %s missing under Assets/ (exact case)" % (key, file_name))
            continue
        if not is_plate and file_name != "icons/%s.png" % key:
            problems.append("%s: icon file must be icons/%s.png (got %s)" % (key, key, file_name))
        if is_plate and not file_name.endswith(".png"):
            problems.append("%s: plate file must be .png" % key)

        path = actual_paths[file_name]
        size = path.stat().st_size
        total_bytes += size
        if size > MAX_ASSET_BYTES:
            problems.append("%s: %d bytes > 200 KB cap" % (file_name, size))

        dims, info = validate_png(path)
        if dims is None:
            problems.append("%s: %s" % (file_name, info))
            continue

        w, h = entry.get("w"), entry.get("h")
        if isinstance(w, bool) or isinstance(h, bool) or not isinstance(w, int) or not isinstance(h, int) or w <= 0 or h <= 0:
            problems.append("%s: w/h must be positive integers (got %r/%r)" % (key, w, h))
            continue
        if dims != (w, h):
            problems.append("%s: PNG is %dx%d, manifest says %dx%d" % (file_name, dims[0], dims[1], w, h))
            continue

        slice_tuple, slice_err = parse_slice(entry.get("slice"), w, h)
        if slice_err:
            problems.append("%s: %s" % (file_name, slice_err))
            continue

        if "tintable" in entry and not isinstance(entry.get("tintable"), bool):
            problems.append("%s: tintable must be boolean" % key)

        if is_plate:
            exp_w, exp_h, exp_slice = CANONICAL_PLATES[key]
            if (w, h) != (exp_w, exp_h):
                problems.append("%s: dims %dx%d, section 8.2 says %dx%d" % (key, w, h, exp_w, exp_h))
            if exp_slice is None:
                if slice_tuple is not None:
                    problems.append("%s: slice must be null" % key)
            elif slice_tuple != exp_slice:
                problems.append("%s: slice %r, section 8.2 says %r" % (key, slice_tuple, exp_slice))
        else:
            if (w, h) != (64, 64):
                problems.append("%s: icon is %dx%d, expected 64x64" % (key, w, h))
            if slice_tuple is not None:
                problems.append("%s: icon slice must be null" % key)
            if entry.get("tintable") is False:
                problems.append("%s: icon tintable must be true" % key)

        if Image is None:
            continue
        try:
            with Image.open(path) as im:
                im.load()
                if im.size != (w, h):
                    problems.append("%s: PIL reads %dx%d, manifest says %dx%d" % (file_name, im.size[0], im.size[1], w, h))
                    continue
                if im.mode != "RGBA":
                    problems.append("%s: PNG mode %s, expected RGBA" % (file_name, im.mode))
                    continue
                rgba_count += 1
                rgba = im.convert("RGBA")
                raw = rgba.tobytes()
                alpha_max = max(raw[3::4]) if raw else 0
                if alpha_max == 0:
                    problems.append("%s: alpha channel is empty (all transparent)" % file_name)
                    continue
                if not is_plate:
                    alphas = set(raw[3::4])
                    if len(alphas) < 2:
                        problems.append("%s: icon alpha does not vary (flat alpha %d)" % (file_name, alpha_max))
                    bad_px = 0
                    for i in range(0, len(raw), 4):
                        a = raw[i + 3]
                        if a == 0:
                            continue
                        r, g, b = raw[i], raw[i + 1], raw[i + 2]
                        if min(r, g, b) < 240 or max(r, g, b) - min(r, g, b) > 12:
                            bad_px += 1
                    if bad_px:
                        problems.append("%s: %d visible icon pixel(s) not white-ish on transparent" % (file_name, bad_px))
        except Exception as exc:  # noqa: BLE001
            problems.append("%s: PIL failed to open: %s" % (file_name, exc))

    rep.add(
        "assets",
        not problems,
        "manifest assets valid (keys, files, RGBA PNGs, dims, alpha, white icons, slices, tintable)"
        if not problems
        else "%d manifest problem(s): %s" % (len(problems), "; ".join(problems[:10])),
    )
    if Image is not None:
        rep.add(
            "assets",
            rgba_count == len(entries) and len(entries) > 0,
            "all %d manifest PNGs are RGBA (%d verified)" % (len(entries), rgba_count),
        )

    rep.add(
        "assets",
        total_bytes <= MAX_PACK_BYTES,
        "declared pack size %.1f KB <= 2048 KB" % (total_bytes / 1024.0),
    )

    orphans = []
    for p in pngs:
        rel = p.relative_to(ASSETS).as_posix()
        if p.name.lower().startswith("preview") or p.name.lower() == "contact_sheet.png":
            continue
        if rel not in declared_paths:
            orphans.append(rel)
    rep.add(
        "assets",
        not orphans,
        "every PNG under Assets/ is referenced by the manifest"
        if not orphans
        else "unreferenced PNG(s) (%d): %s" % (len(orphans), ", ".join(orphans[:10])),
    )

    referenced = sum(
        1 for key in entries if re.search(r'["\']' + re.escape(key) + r'["\']', rayfield_source)
    )
    rep.add(
        "assets",
        referenced >= len(CANONICAL_PLATES),
        "Rayfield.luau references %d/%d manifest asset keys" % (referenced, len(entries)),
    )

    check_manifest_mirror(rep, rayfield_source, entries)
    check_workspace_mirror(rep, declared_paths)


def check_hygiene(rep, rayfield_source, example_source):
    stripped = strip_lua_comments(rayfield_source)

    rep.add(
        "hygiene",
        "UIGradient" not in stripped,
        "no UIGradient in Rayfield.luau" if "UIGradient" not in stripped else "UIGradient found in Rayfield.luau code",
    )

    banned_easing = sorted(set(re.findall(r"Enum\.EasingStyle\.(Back|Elastic|Bounce)\b", stripped)))
    rep.add(
        "hygiene",
        not banned_easing,
        "no Back/Elastic/Bounce easing" if not banned_easing else "banned easing: " + ", ".join(banned_easing),
    )

    problems = []
    for label, source in (("Rayfield.luau", rayfield_source), ("Example.luau", example_source)):
        for idx, line in enumerate(source.splitlines(), 1):
            match = SLOP_RE.search(line)
            if match:
                problems.append("%s:%d %s" % (label, idx, match.group(0)))
    rep.add(
        "hygiene",
        not problems,
        "no TODO/FIXME/lorem/placeholder residue" if not problems else "; ".join(problems[:6]),
    )

    comment_hits = []
    for label, source in (("Rayfield.luau", rayfield_source), ("Example.luau", example_source)):
        for idx, line in enumerate(source.splitlines(), 1):
            stripped_line = re.sub(r'"(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\'', "", line)
            comment_pos = stripped_line.find("--")
            if comment_pos == -1:
                continue
            comment = stripped_line[comment_pos:]
            if PLACEHOLDER_RE.search(comment):
                comment_hits.append("%s:%d" % (label, idx))
    rep.add(
        "hygiene",
        not comment_hits,
        "no 'placeholder' stub comments" if not comment_hits else "placeholder comments: " + ", ".join(comment_hits[:6]),
    )


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:  # noqa: BLE001
        pass
    rep = Report()
    print("OllieUI Bench Edition verification")
    print("root: %s" % ROOT)
    print("")

    check_artifacts(rep)
    check_compile(rep)

    rayfield_source = read_text(RAYFIELD) if RAYFIELD.is_file() else ""
    example_source = read_text(EXAMPLE) if EXAMPLE.is_file() else ""
    manifest_text = read_text(MANIFEST) if MANIFEST.is_file() else ""

    if rayfield_source:
        check_api(rep, rayfield_source, example_source)
        check_geometry(rep, rayfield_source)
        check_themes(rep, rayfield_source)
        check_typography(rep, rayfield_source)
        check_icons(rep, rayfield_source, example_source, manifest_text)
        check_copy(rep, rayfield_source)
        check_resolver(rep, rayfield_source)
        check_assets(rep, rayfield_source, manifest_text)
        check_hygiene(rep, rayfield_source, example_source)
    else:
        for section in ("api", "geometry", "themes", "typography", "icons", "copy", "resolver", "assets", "hygiene"):
            rep.add(section, False, "Rayfield.luau missing")

    current_section = None
    for section, ok, detail in rep.rows:
        if section != current_section:
            print("[%s]" % section)
            current_section = section
        print("  %s  %s" % ("PASS" if ok else "FAIL", detail))

    failed = rep.failures()
    print("")
    print("RESULT: %d passed, %d failed" % (len(rep.rows) - len(failed), len(failed)))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
