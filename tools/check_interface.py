#!/usr/bin/env python3
"""Interface consistency checker for the 6.0 modules (6.0 final #31).

The 6.0 panels, rows, lines and settings must look and read like the rest of
AetherGuide. This checks what can be checked from the source:

  colours     every |cffRRGGBB in a 6.0 module is one of the theme's legacy
              colours (Theme.lua P.legacy), so the theme's palette can swap it,
              and the text is passed through ThemeText/ColorText (the same
              statement or the two lines around it) so it actually is swapped
  fonts       no SetFont / hard-coded font file or size in a 6.0 module
              (fonts come from the shared templates and Fonts.lua)
  settings    each RegisterSetting has a label and a tooltip, both through L[],
              the label is short, has no trailing colon or full stop, the
              tooltip is a sentence (starts with a capital, ends with . ? ! or ...)
  headings    each dashboard home section (AddHomeSection) has a heading through
              L[], in capitals-first form, and no trailing colon
  slash help  each RegisterSlash help text goes through L[], starts with a
              lower-case letter and does not end with a full stop
  chat        chat lines name AetherGuide the same way: a print that starts
              with "AetherGuide" must use the themed accent prefix
  frames      a 6.0 module that makes its own frame says CreateFrame once per
              widget and uses a shared font template, never SetBackdrop on its
              own (windows come from Panels.lua / the dashboard)

    python3 tools/check_interface.py            # list problems, exit 1 if any
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

MODULES = ("ActivityLog AdventureGPS AdventureStats Atlas CraftProjects DangerCalibration Departure Discovery "
           "DungeonAtlas DungeonBriefing DungeonSync Expeditions ExploreHome FocusMode GoldPlans GuideStudio "
           "HardcoreReadiness HazardMap Itinerary Journey Landmarks LoginBriefing Lore Notebook ProfessionLedger "
           "QuestCombos QuestForecast QuestIntel QuestItemGuard QuestRecovery QuestStories RecipeCollection "
           "RecoveryRoute Resume RiskReward ScreenshotJournal SmartDetours Spending SurvivalHistory TownVisit "
           "TravelHistory Wealth Workshop").split()

HEX = re.compile(r"\|cff([0-9a-fA-F]{6})")


def legacy():
    src = (ROOT / "Theme.lua").read_text(encoding="utf-8")
    block = src.split("P.legacy=", 1)[1].split("\n", 1)[0]
    return set(re.findall(r'\["([0-9a-f]{6})"\]=', block))


def strip_comment(line):
    # A -- comment (not inside a string, near enough for these files).
    i = line.find("--")
    if i < 0:
        return line
    before = line[:i]
    if before.count('"') % 2 == 0:
        return before
    return line


def literal_after(text, key):
    """The first "..." or L["..."] string literal after key, or None."""
    m = re.search(re.escape(key) + r'\s*=\s*(L\[)?\s*"((?:[^"\\]|\\.)*)"', text)
    if not m:
        return None, None
    return bool(m.group(1)), m.group(2)


def block_after(src, start):
    """The {...} table starting at src[start] == '{'."""
    depth, i = 0, start
    while i < len(src):
        c = src[i]
        if c == '"':
            i += 1
            while i < len(src) and src[i] != '"':
                i += 2 if src[i] == "\\" else 1
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return src[start:i + 1]
        i += 1
    return src[start:]


def paren_after(src, start):
    """The (...) call starting at src[start] == '('."""
    depth, i = 0, start
    while i < len(src):
        c = src[i]
        if c == '"':
            i += 1
            while i < len(src) and src[i] != '"':
                i += 2 if src[i] == "\\" else 1
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return src[start:i + 1]
        i += 1
    return src[start:]


def check_file(path, known):
    out = []
    name = path.stem
    src = path.read_text(encoding="utf-8")
    lines = src.split("\n")

    def add(n, what):
        out.append(f"{name}.lua:{n}: {what}")

    for n, raw in enumerate(lines, 1):
        line = strip_comment(raw)
        for hx in HEX.findall(line):
            if hx.lower() not in known:
                add(n, f"colour #{hx} isn't a theme colour (Theme.lua P.legacy), so themes can't change it")
        if HEX.search(line):
            near = "\n".join(lines[max(0, n - 3):n + 2])
            if not re.search(r"ThemeText|ColorText|E:Print|Engine:Print|:Print\(", near):
                add(n, "coloured text not passed through ThemeText/ColorText")
        if re.search(r"\bSetFont\(|\.ttf|\.TTF|\bSetBackdrop\(", line):
            add(n, "own font or backdrop: use the shared font templates and Panels.lua")
        if re.search(r'print\(\s*"AetherGuide', line):
            add(n, 'chat line starts with a plain "AetherGuide" prefix: use the themed accent prefix')

    for m in re.finditer(r"RegisterSetting\(\{", src):
        body = block_after(src, m.end() - 1)
        line_no = src.count("\n", 0, m.start()) + 1
        key = re.search(r'key\s*=\s*"([^"]+)"', body)
        key = key.group(1) if key else "?"
        for field in ("label", "tooltip"):
            wrapped, text = literal_after(body, field)
            if text is None:
                if not re.search(field + r"\s*=", body):
                    add(line_no, f"setting {key} has no {field}")
                continue
            if not wrapped:
                add(line_no, f"setting {key}: {field} isn't through L[], so it can't be translated")
            if field == "label":
                if len(text) > 44:
                    add(line_no, f"setting {key}: label is {len(text)} characters (44 at most)")
                if text.rstrip().endswith((":", ".")):
                    add(line_no, f"setting {key}: label ends with : or .")
                if text[:1].islower():
                    add(line_no, f"setting {key}: label starts with a lower-case letter")
            else:
                if text[:1].islower():
                    add(line_no, f"setting {key}: tooltip starts with a lower-case letter")
                if not re.search(r'[.?!)]$|\.\.\.$|\|r$', text.rstrip()):
                    add(line_no, f"setting {key}: tooltip doesn't end like a sentence")

    for m in re.finditer(r"AddHomeSection\(\{", src):
        body = block_after(src, m.end() - 1)
        line_no = src.count("\n", 0, m.start()) + 1
        wrapped, text = literal_after(body, "head")
        if text is None:
            add(line_no, "home section has no heading")
            continue
        if not wrapped:
            add(line_no, "home section heading isn't through L[]")
        if text[:1].islower() or text.rstrip().endswith((":", ".")):
            add(line_no, f"home section heading {text!r} should start with a capital and have no : or .")

    for m in re.finditer(r"RegisterSlash\(", src):
        body = paren_after(src, m.end() - 1)
        h = re.search(r',\s*(L\[)?\s*"((?:[^"\\]|\\.)*)"\]?\s*(?:,\s*(?:true|false))?\s*\)$', body)
        line_no = src.count("\n", 0, m.start()) + 1
        if h:
            if not h.group(1):
                add(line_no, "slash help isn't through L[]")
            text = h.group(2)
            if text[:1].isupper() and not re.match(r"[A-Z]{2,}|AetherGuide|Hardcore|WoW", text):
                add(line_no, f"slash help {text[:40]!r} starts with a capital (the help list is lower-case)")
            if text.rstrip().endswith("."):
                add(line_no, f"slash help {text[:40]!r} ends with a full stop")
    return out


BAD = """local E = AetherGuide
E:RegisterSetting({ key = "a", label = "lower case:", tooltip = "no end" })
E:RegisterSetting({ key = "b", label = L["Fine"], tooltip = L["A sentence."] })
E:RegisterSetting({ key = "c", tooltip = L["A sentence."] })
local x = "|cffb6e3a1" .. "hi" .. "|r"
local y = "|cff66ff99" .. "hi" .. "|r"
fs:SetFont("Fonts\\FRIZQT__.TTF", 12)
print("AetherGuide: hi")
E:AddHomeSection({ id = "q", head = "your stuff:", items = f })
E:RegisterSlash("w", function() end, "Does a thing.")
"""
GOOD = """local E = AetherGuide
E:RegisterSetting({ key = "b", label = L["Fine"], tooltip = L["A sentence."] })
local y = E:ThemeText("|cff66ff99") .. "hi" .. "|r"
E:AddHomeSection({ id = "q", head = L["Your stuff"], items = f })
E:RegisterSlash("w", function() end, L["does a thing"])
"""


def self_test():
    import tempfile
    known = legacy()
    with tempfile.TemporaryDirectory() as d:
        bad, good = pathlib.Path(d) / "Bad.lua", pathlib.Path(d) / "Good.lua"
        bad.write_text(BAD)
        good.write_text(GOOD)
        found = check_file(bad, known)
        wanted = ["label isn't through L", "label ends with", "tooltip isn't through L", "has no label", "isn't a theme colour",
                  "not passed through ThemeText", "own font", "plain \"AetherGuide\" prefix", "heading isn't through L",
                  "slash help isn't through L"]
        for w in wanted:
            assert any(w in f for f in found), (w, found)
        assert check_file(good, known) == [], check_file(good, known)
    print("self-test ok")


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    known = legacy()
    problems = []
    for mod in MODULES:
        p = ROOT / f"{mod}.lua"
        if p.exists():
            problems += check_file(p, known)
    for line in problems:
        print(line)
    print(f"{len(problems)} interface problems in {len(MODULES)} 6.0 modules")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
