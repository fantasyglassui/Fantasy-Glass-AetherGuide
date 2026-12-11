#!/usr/bin/env python3
"""Does it fit in every language (5.0 #134)? Short English labels (buttons,
tabs, setting names: 24 characters or fewer) whose translation is much
longer can spill out of their button or window. This lists translations
over RATIO times the English length (and more than 8 characters longer).

    python3 tools/locale_lengths.py           # list them
    python3 tools/locale_lengths.py --check   # fail when there are more than
                                              # tools/locale_lengths_known.txt allows
    python3 tools/locale_lengths.py --write   # record today's count
"""
import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
KNOWN = ROOT / "tools" / "locale_lengths_known.txt"
RATIO, SHORT, SLACK = 1.9, 24, 8
PAIR = re.compile(r'^\s*\["((?:[^"\\]|\\.)*)"\]\s*=\s*"((?:[^"\\]|\\.)*)"', re.M)


def width(s):
    # East Asian characters are about twice as wide as Latin ones.
    return sum(2 if ord(c) > 0x2E80 else 1 for c in s)


def scan():
    out = []
    for p in sorted((ROOT / "Locales").glob("*.lua")):
        if p.name == "enUS.lua":
            continue
        for en, tr in PAIR.findall(p.read_text(encoding="utf-8")):
            if 0 < len(en) <= SHORT and width(tr) > RATIO * len(en) and width(tr) - len(en) > SLACK:
                out.append((p.stem, en, tr))
    return out


# Buttons with a fixed width (6.0 final #34). A label longer than its button
# shrinks (Theme.lua FitFontSize, down to 8 of 10 points, so 1.25 times as much
# fits) and past that is cut with "...". This lists translations that would be
# cut: they have to be shortened, or the button widened. PX is how wide one
# width unit of GameFontHighlightSmall is.
PX, SHRINK = 5.5, 1.25
BUTTON = re.compile(r'(?:make|CreateGlassButton|Btn|Button)\(\s*[A-Za-z_.]+\s*,\s*(\d+)\s*,\s*\d+\s*,\s*L\["((?:[^"\\]|\\.)*)"\]')
SIDE = re.compile(r'Button\("[a-z]+",\s*L\["((?:[^"\\]|\\.)*)"\]')
SIDE_WIDTH = 130  # SidePanel.lua: SP.WIDTH - 20


def unq(k):
    return k.replace('\\"', '"').replace("\\\\", "\\")


def scan_buttons():
    """[(file, width, english, locale, translation)] that wouldn't fit even shrunk."""
    spots = []
    for p in sorted(ROOT.glob("*.lua")):
        text = p.read_text(encoding="utf-8")
        for w, k in BUTTON.findall(text):
            spots.append((p.name, int(w), unq(k)))
        if p.name == "SidePanel.lua":
            for k in SIDE.findall(text):
                spots.append((p.name, SIDE_WIDTH, unq(k)))
    tr = {}
    for p in sorted((ROOT / "Locales").glob("*.lua")):
        if p.name != "enUS.lua":
            tr[p.stem] = {unq(en): t for en, t in PAIR.findall(p.read_text(encoding="utf-8"))}
    out = []
    for f, w, en in spots:
        for code, table in tr.items():
            t = table.get(en)
            if t and width(t) * PX > (w - 8) * SHRINK:
                out.append((f, w, en, code, t))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--write", action="store_true")
    a = ap.parse_args()
    found = scan()
    cut = scan_buttons()
    for f, w, en, code, t in cut:
        print(f"  {f}: a {w}-wide button \"{en}\" would be cut in {code}: \"{t}\"")
    print(f"{len(cut)} button labels that don't fit their button (allowed 0)")
    if a.write:
        KNOWN.write_text(f"{len(found)}\n", encoding="utf-8")
        print(f"wrote {KNOWN.name}: {len(found)}")
        return
    allowed = int(KNOWN.read_text().strip()) if KNOWN.exists() else 0
    if not a.check or len(found) > allowed:
        for loc, en, tr in found[-40:]:
            print(f"  {loc}: \"{en}\" -> \"{tr}\"")
    print(f"{len(found)} long translations of short labels (allowed {allowed})")
    sys.exit(1 if a.check and (len(found) > allowed or cut) else 0)


if __name__ == "__main__":
    main()
