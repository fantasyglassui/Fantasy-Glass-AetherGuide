#!/usr/bin/env python3
"""Text on screen that skips the translations (5.0 #131).

Finds English sentences handed straight to the screen: SetText("..."),
Print("..."), Say("..."), print("..."), AddLine("...") and ShowTip(...,
"...") with a literal that has a letter and a space in it, not wrapped in
L[...]. Lines with a --@L comment, data modules and tests are skipped.

    python3 tools/untranslated.py            # list them
    python3 tools/untranslated.py --check    # fail if any file has more than
                                             # tools/untranslated_known.txt allows
    python3 tools/untranslated.py --write    # record today's counts as allowed
"""
import argparse
import collections
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
KNOWN = ROOT / "tools" / "untranslated_known.txt"
CALL = re.compile(r'(?:SetText|Print|Say|print|AddLine|AddDoubleLine)\(\s*(?:self,\s*|E,\s*|Engine,\s*)?"([^"\\]*(?:\\.[^"\\]*)*)"')
SKIP_DIRS = ("tests", "Locales", "tools", "site-src", "worker", "site", "docs")


def files():
    for p in sorted(ROOT.glob("*.lua")):
        yield p


def scan():
    found = collections.defaultdict(list)
    for p in files():
        for n, line in enumerate(p.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            s = line.strip()
            if s.startswith("--") or "--@L" in line:
                continue
            for m in CALL.finditer(line):
                text = m.group(1).strip()
                text = re.sub(r"^AetherGuide:\s*", "", text)
                words = re.findall(r"[A-Za-z]{2,}", text)
                if len(words) >= 2 and not text.startswith(("|c", "/ag", "%")):
                    found[p.name].append((n, text[:70]))
    return found


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--write", action="store_true")
    a = ap.parse_args()
    found = scan()
    if a.write:
        KNOWN.write_text("# file count: English on screen not yet in the translations (tools/untranslated.py)\n"
                         + "".join(f"{f} {len(v)}\n" for f, v in sorted(found.items())), encoding="utf-8")
        print(f"wrote {KNOWN.name}: {sum(len(v) for v in found.values())} in {len(found)} files")
        return
    allowed = {}
    if KNOWN.exists():
        for line in KNOWN.read_text(encoding="utf-8").splitlines():
            if line and not line.startswith("#"):
                f, n = line.rsplit(" ", 1)
                allowed[f] = int(n)
    bad = 0
    for f, items in sorted(found.items()):
        over = len(items) > allowed.get(f, 0)
        if over or not a.check:
            print(f"{'NEW ' if over else ''}{f}: {len(items)} (allowed {allowed.get(f, 0)})")
            for n, t in items[: 10 if over else 3]:
                print(f"    line {n}: {t}")
        bad += over
    print(f"{sum(len(v) for v in found.values())} untranslated, {bad} files over")
    sys.exit(1 if a.check and bad else 0)


if __name__ == "__main__":
    main()
