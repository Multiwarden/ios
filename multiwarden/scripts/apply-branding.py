#!/usr/bin/env python3
"""Multiwarden: puts the Multiwarden branding and theme into Bitwarden's iOS files.

iOS has no way to layer one asset catalog over another, so unlike Android the branding is
written into Bitwarden's own files. This script is the single source of those edits, and it
only ever writes the same result, so run it again after every upstream sync:

    python3 multiwarden/scripts/apply-branding.py          apply
    python3 multiwarden/scripts/apply-branding.py --check  fail if anything is not applied (CI)

It does three things:

1. Copies every file under multiwarden/ios/ over the file at the same path (app icons,
   Icon Composer glyphs, logos). multiwarden/branding/generate-ios-assets.mjs draws them.
2. Recolours every colour set (light and dark): Bitwarden's slate greys become the zinc scale
   and its blues the Multiwarden indigo, the same palette as Multiwarden for Android, the
   browser extension and the desktop app. The Icon Composer icons' colours change the same way.
3. Recolours the blues in Bitwarden's PDF illustrations and icons (needs `pip install pikepdf`;
   skipped with a warning without it).
"""

from __future__ import annotations

import json
import re
import shutil
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OVERLAY = ROOT / "multiwarden" / "ios"
CHECK = "--check" in sys.argv

# Bitwarden blues -> Multiwarden indigo (the table the browser extension, desktop app and
# Android use for illustrations).
BLUES = {
    "175ddc": "4c46dd",
    "2a70f4": "5e5feb",
    "418bfb": "7472ee",
    "1a41ac": "3f38c2",
    "0d43af": "3f38c2",
    "1252a3": "3f38c2",
    "0c3276": "34309c",
    "020f66": "1c1a48",
    "162455": "1c1a48",
    "6f9df1": "8a86f2",
    "6baefa": "8a86f2",
    "65abff": "8a86f2",
    "79a1e9": "a9a8f7",
    "8ec5ff": "a9a8f7",
    "aac3ef": "cacafb",
    "bedbff": "cacafb",
    "dbe5f6": "e2e2fd",
    "dbeafe": "e2e2fd",
    "eef6ff": "f0f0fe",
}

# Bitwarden slate greys -> zinc (Multiwarden for Android's PrimitiveColors).
GREYS = {
    "fafbfd": "fafafa",
    "f3f6f9": "f4f4f5",
    "e6e9ef": "e4e4e7",
    "d3d9e3": "d4d4d8",
    "96a3bb": "a1a1aa",
    "8898b5": "a1a1aa",
    "7f8fad": "8e8e96",
    "5a6d91": "71717a",
    "79808e": "71717a",
    "657185": "52525b",
    "525b6a": "52525b",
    "303946": "3f3f46",
    "202733": "27272a",
    "1a222e": "1f1f23",
    "121a27": "18181b",
    "1b2029": "18181b",
}

COLORS = {**BLUES, **GREYS}

# Colour sets and Icon Composer icons of the Password Manager app (not the Authenticator).
COLOR_ROOTS = [
    "Bitwarden",
    "BitwardenResources",
    "BitwardenShared",
    "BitwardenActionExtension",
    "BitwardenAutoFillExtension",
    "BitwardenShareExtension",
    "BitwardenWatchApp",
    "BitwardenWatchWidgetExtension",
]
PDF_ROOTS = ["BitwardenResources", "BitwardenShared"]

changed: list[str] = []


def write(path: Path, data: bytes) -> None:
    if path.exists() and path.read_bytes() == data:
        return
    changed.append(str(path.relative_to(ROOT)))
    if not CHECK:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)


# 1. Overlay files.
for source in sorted(OVERLAY.rglob("*")):
    if source.is_file():
        write(ROOT / source.relative_to(OVERLAY), source.read_bytes())


# 2. Colour sets.
def component(value) -> int:
    text = str(value)
    if text.lower().startswith("0x"):
        return int(text, 16)
    number = float(text)
    return round(number * 255) if "." in text and number <= 1 else int(number)


def recolor_components(components: dict) -> bool:
    hex_value = "%02x%02x%02x" % tuple(
        component(components[key]) for key in ("red", "green", "blue")
    )
    new = COLORS.get(hex_value)
    if not new:
        return False
    for key, start in (("red", 0), ("green", 2), ("blue", 4)):
        components[key] = "0x" + new[start : start + 2].upper()
    return True


for top in COLOR_ROOTS:
    for contents in sorted((ROOT / top).rglob("*.colorset/Contents.json")):
        text = contents.read_text()
        data = json.loads(text)
        dirty = False
        for color in data.get("colors", []):
            components = color.get("color", {}).get("components")
            if components and recolor_components(components):
                dirty = True
        if dirty:
            new_text = json.dumps(data, indent=2, separators=(",", " : ")) + "\n"
            write(contents, new_text.encode())


# Icon Composer icons: colours are written like "srgb:0.09020,0.36471,0.86275,1.00000".
def recolor_icon_json(text: str) -> str:
    def replace(match: re.Match) -> str:
        r, g, b, a = (float(part) for part in match.group(1).split(","))
        hex_value = "%02x%02x%02x" % (round(r * 255), round(g * 255), round(b * 255))
        new = COLORS.get(hex_value)
        if not new:
            return match.group(0)
        rgb = [int(new[i : i + 2], 16) / 255 for i in (0, 2, 4)]
        return "srgb:" + ",".join(f"{value:.5f}" for value in [*rgb, a])

    return re.sub(r"srgb:([0-9.]+,[0-9.]+,[0-9.]+,[0-9.]+)", replace, text)


for top in COLOR_ROOTS:
    for icon_json in sorted((ROOT / top).rglob("*.icon/icon.json")):
        text = icon_json.read_text()
        write(icon_json, recolor_icon_json(text).encode())


# 3. PDF illustrations and icons: colours are operators like "0.090196 0.364706 0.862745 rg".
PDF_COLOR = re.compile(rb"(?<![\d.])(\d*\.?\d+) (\d*\.?\d+) (\d*\.?\d+) (rg|RG|scn|SCN|sc|SC)\b")


def recolor_stream(data: bytes) -> bytes:
    def replace(match: re.Match) -> bytes:
        try:
            rgb = [float(match.group(i)) for i in (1, 2, 3)]
        except ValueError:
            return match.group(0)
        if any(value > 1 for value in rgb):
            return match.group(0)
        hex_value = "%02x%02x%02x" % tuple(round(value * 255) for value in rgb)
        new = BLUES.get(hex_value)
        if not new:
            return match.group(0)
        values = [int(new[i : i + 2], 16) / 255 for i in (0, 2, 4)]
        numbers = b" ".join(b"%.6f" % value for value in values)
        return numbers + b" " + match.group(4)

    return PDF_COLOR.sub(replace, data)


try:
    import pikepdf
except ImportError:
    pikepdf = None
    print("apply-branding: pikepdf is not installed, so PDF illustrations were not checked "
          "(pip install pikepdf)", file=sys.stderr)

if pikepdf is not None:
    for top in PDF_ROOTS:
        for pdf_path in sorted((ROOT / top).rglob("*.imageset/*.pdf")):
            with pikepdf.open(pdf_path) as pdf:
                dirty = False
                for obj in pdf.objects:
                    if not isinstance(obj, pikepdf.Stream):
                        continue
                    if obj.get("/Subtype") in ("/Image", "/XML"):
                        continue
                    try:
                        data = obj.read_bytes()
                    except pikepdf.PdfError:
                        continue
                    new = recolor_stream(data)
                    if new != data:
                        obj.write(zlib.compress(new, 9), filter=pikepdf.Name.FlateDecode)
                        dirty = True
                if dirty:
                    if CHECK:
                        changed.append(str(pdf_path.relative_to(ROOT)))
                    else:
                        temp = pdf_path.with_suffix(".tmp.pdf")
                        pdf.save(temp, deterministic_id=True)
                        dirty_path = pdf_path
            if dirty and not CHECK:
                shutil.move(temp, dirty_path)
                changed.append(str(pdf_path.relative_to(ROOT)))

if CHECK:
    if changed:
        print("Multiwarden branding is not applied to:\n", file=sys.stderr)
        for path in changed:
            print(f"  - {path}", file=sys.stderr)
        print("\nRun: python3 multiwarden/scripts/apply-branding.py", file=sys.stderr)
        sys.exit(1)
    print("Multiwarden branding and theme are applied.")
else:
    print(f"apply-branding: updated {len(changed)} file(s)")
    for path in changed:
        print(f"  {path}")
