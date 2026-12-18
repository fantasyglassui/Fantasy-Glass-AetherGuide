#!/usr/bin/env python3
"""Review sheets for the translations (5.0 #132).

Each language goes out as a spreadsheet (CSV) a native speaker can fill in,
and comes back into Locales/<locale>.lua with only the rows they marked
"changed" touched. translations/reviewed.json remembers which strings a
person has checked, so the game and the website can say how much of each
language is reviewed and how much is still machine-written.

    python3 tools/translations.py export [deDE ...]      # translations/<locale>.csv
    python3 tools/translations.py import translations/deDE.csv [--dry-run]
    python3 tools/translations.py status [--json]        # reviewed share and review state per language
    python3 tools/translations.py check [deDE ...]       # translations whose %s or |c codes differ from English
    python3 tools/translations.py counts                 # rewrite TranslationCounts.lua
    python3 tools/translations.py review [deDE frFR ruRU] # translations/review/<locale>.csv for a native speaker

The sheet's columns: key, english, translation, status, note.
  key          a short id for the English text; don't change it
  english      the English text (read only)
  translation  the text in your language; edit it here
  status       what you did with the row:
                 changed  you fixed the translation: it's written back
                 ok       the translation is right as it is
                 (leave "machine", "missing" or "reviewed" alone to skip a row)
  note         anything for the next reviewer; kept in reviewed.json

A line break inside a text is written as \\n in the sheet.

Review files (10.0, 10-704; docs/TRANSLATION-REVIEW.md) are the same sheet
with three more columns a reviewer reads but doesn't change, and sorted by
how much players see a string (Modern Glass pages and the tracker first):
  where        the first files and lines that show it
  limit        about how many characters fit where it shows (blank: it wraps)
  visibility   1 Glass pages and tracker, 2 settings and commands,
               3 the rest of the add-on, 4 not found in the code (data)
They import like any sheet: python3 tools/translations.py import translations/review/deDE.csv

Rows are refused (and nothing in them is written) when the translation's
%s %d %.0f %% placeholders or its |c colour, |r, |T picture and |H link codes
don't match the English, when it is empty, when the English text has changed
since the sheet was made, or when the translation was edited but the status
isn't "changed". The good rows still go in; the refused ones are listed, and
the command ends with an error so nothing slips by.
"""
import argparse
import csv
import hashlib
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LOCALES = ROOT / "Locales"
SHEETS = ROOT / "translations"
REVIEWED = SHEETS / "reviewed.json"
COUNTS = ROOT / "TranslationCounts.lua"
LANGS = ["deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "koKR", "zhCN", "zhTW"]
NAMES = {
    "deDE": "German", "frFR": "French", "esES": "Spanish (Spain)", "esMX": "Spanish (Latin America)",
    "ptBR": "Portuguese (Brazil)", "ruRU": "Russian", "koKR": "Korean", "zhCN": "Chinese (simplified)",
    "zhTW": "Chinese (traditional)",
}
COLUMNS = ["key", "english", "translation", "status", "note"]

# One entry per line: ["English"] = "translation", (or = true in enUS).
STR = r'"(?:[^"\\]|\\.)*"'
ENTRY = re.compile(r'^(\s*\[)(' + STR + r')(\]\s*=\s*)(' + STR + r'|true)(.*)$')

_ESC = {"n": "\n", "t": "\t", "r": "\r", "a": "\a", "b": "\b", "f": "\f", "v": "\v",
        "\\": "\\", '"': '"', "'": "'", "\n": "\n"}


def unquote(lit):
    """A Lua double-quoted string literal to its text."""
    body, out, i = lit[1:-1], [], 0
    while i < len(body):
        c = body[i]
        if c != "\\":
            out.append(c)
            i += 1
            continue
        n = body[i + 1]
        if n.isdigit():
            m = re.match(r"\d{1,3}", body[i + 1:]).group(0)
            out.append(chr(int(m)))
            i += 1 + len(m)
            continue
        out.append(_ESC.get(n, n))
        i += 2
    return "".join(out)


def quote(text):
    """Text to a Lua double-quoted string literal."""
    s = text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")
    return '"' + s + '"'


def read_locale(code):
    """{english: text} for a language (the last line wins, like in the game)."""
    out = {}
    for line in (LOCALES / f"{code}.lua").read_text(encoding="utf-8").splitlines():
        m = ENTRY.match(line)
        if m:
            out[unquote(m.group(2))] = True if m.group(4) == "true" else unquote(m.group(4))
    return out


def english():
    """The English strings, in file order."""
    return list(read_locale("enUS"))


def key_of(text):
    return hashlib.sha1(text.encode("utf-8")).hexdigest()[:10]


def mark(en, tr):
    """What reviewed.json keeps for a reviewed string: it stops counting when either text changes."""
    return hashlib.sha1((en + "\0" + tr).encode("utf-8")).hexdigest()[:10]


# --- what has to match English ------------------------------------------------

FORMAT = re.compile(r"%(?:%|[-+#0]*\d*(?:\.\d+)?[cdiouxXeEfgGqs])")
CODES = re.compile(r"\|c[0-9a-fA-F]{8}|\|r|\|T[^|]*\|t|\|H[^|]*\|h|\|h|\|n")


def placeholders(text):
    return FORMAT.findall(text)


def codes(text):
    """The |c, |r, |T, |H codes, sorted (word order can move them, but each must be there)."""
    return sorted(c.lower() if c.startswith("|c") else c for c in CODES.findall(text))


def problems(en, tr):
    """Why a translation can't go in, or [] when it can."""
    out = []
    if tr.strip() == "":
        return ["the translation is empty"]
    a, b = placeholders(en), placeholders(tr)
    if a != b:
        out.append("placeholders don't match English: English has %s, the translation has %s (keep them, in the same order)"
                   % (" ".join(a) or "none", " ".join(b) or "none"))
    a, b = codes(en), codes(tr)
    if a != b:
        out.append("colour or picture codes don't match English: English has %s, the translation has %s"
                   % (" ".join(a) or "none", " ".join(b) or "none"))
    if tr.count("|c") != tr.count("|r") and en.count("|c") == en.count("|r"):
        out.append("a |c colour is opened without |r to close it")
    return out


# --- reviewed.json -------------------------------------------------------------

def load_reviewed():
    if REVIEWED.exists():
        return json.loads(REVIEWED.read_text(encoding="utf-8"))
    return {}


def save_reviewed(data):
    SHEETS.mkdir(exist_ok=True)
    clean = {code: dict(sorted(v.items())) for code, v in sorted(data.items()) if v}
    REVIEWED.write_text(json.dumps(clean, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def is_reviewed(rev, en, tr):
    r = rev.get(en)
    return isinstance(r, dict) and isinstance(tr, str) and r.get("mark") == mark(en, tr)


def stats(code, keys=None, rev=None):
    """{total, translated, reviewed, machine} for a language."""
    keys = keys if keys is not None else english()
    rev = (rev if rev is not None else load_reviewed()).get(code, {})
    tr = read_locale(code)
    translated = reviewed = 0
    for en in keys:
        t = tr.get(en)
        if isinstance(t, str) and t != "":
            translated += 1
            if is_reviewed(rev, en, t):
                reviewed += 1
    return {"total": len(keys), "translated": translated, "reviewed": reviewed, "machine": translated - reviewed}


# --- export ------------------------------------------------------------------------

def to_cell(text):
    return text.replace("\n", "\\n")


def from_cell(text):
    return (text or "").replace("\r\n", "\n").replace("\\n", "\n")


def export(code):
    keys, tr, rev = english(), read_locale(code), load_reviewed().get(code, {})
    SHEETS.mkdir(exist_ok=True)
    path = SHEETS / f"{code}.csv"
    with open(path, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.writer(f)
        w.writerow(COLUMNS)
        for en in keys:
            t = tr.get(en)
            t = t if isinstance(t, str) else ""
            status = "missing" if t == "" else ("reviewed" if is_reviewed(rev, en, t) else "machine")
            note = rev.get(en, {}).get("note", "") if isinstance(rev.get(en), dict) else ""
            w.writerow([key_of(en), to_cell(en), to_cell(t), status, note])
    return path


# --- review files (10-704) ------------------------------------------------------------

REVIEW = SHEETS / "review"
REVIEW_COLUMNS = COLUMNS + ["where", "limit", "visibility"]
# Files whose text players see most: the Modern Glass pages (drawn by the
# Concept A code) and the trackers.
VISIBLE = re.compile(r"^(Glass|ConceptA|UI\.lua$|Tracker|Arrow|ZoneShop\.lua$|Welcome\.lua$|StepTips\.lua$)")
LIT = r'"((?:[^"\\]|\\.)*)"'
USE_L = re.compile(r'\bL\[' + LIT + r'\]')
USE_SETTING = re.compile(r'\b(?:label|tooltip|help)\s*=\s*' + LIT)


def toc_sources():
    """The engine's Lua files, in TOC order (language files left out)."""
    out = []
    for line in (ROOT / "AetherGuide.toc").read_text(encoding="utf-8").splitlines():
        line = line.split("[", 1)[0].strip().replace("\\", "/")
        if line and not line.startswith("#") and line.endswith(".lua") and not line.startswith("Locales"):
            out.append(line)
    return out


def usages():
    """{english: [(file, line, rank)]}: where each string is used, and how visible that place is."""
    out = {}
    for rel in toc_sources():
        p = ROOT / rel
        if not p.exists() or rel.startswith("Modules/"):
            continue
        visible = bool(VISIBLE.match(rel))
        for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            for lit in USE_L.findall(line):
                out.setdefault(unquote('"' + lit + '"'), []).append((rel, n, 1 if visible else 3))
            for lit in USE_SETTING.findall(line):
                out.setdefault(unquote('"' + lit + '"'), []).append((rel, n, 1 if visible else 2))
            if "RegisterSlash" in line:
                for lit in USE_L.findall(line):
                    out.setdefault(unquote('"' + lit + '"'), []).append((rel, n, 2))
    return out


def limits():
    """{english: characters}: about how many fit where a label has a fixed room."""
    import importlib.util
    spec = importlib.util.spec_from_file_location("locale_lengths", ROOT / "tools" / "locale_lengths.py")
    ll = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ll)
    out = {}
    for p in sorted(ROOT.glob("*.lua")):
        text = p.read_text(encoding="utf-8")
        for w, k in ll.BUTTON.findall(text):
            n = int((int(w) - 8) * ll.SHRINK / ll.PX)
            en = unquote('"' + k + '"')
            out[en] = min(out.get(en, n), n)
    for en in ll.rail_labels():
        n = int(ll.RAIL_ROOM * ll.RAIL_SHRINK / ll.RAIL_PX)
        out[en] = min(out.get(en, n), n)
    return out, ll


def review_rows(code, keys=None, tr=None, rev=None, uses=None, lim=None):
    """The review file's rows for a language, most visible first."""
    keys = keys if keys is not None else english()
    tr = tr if tr is not None else read_locale(code)
    rev = rev if rev is not None else load_reviewed().get(code, {})
    uses = uses if uses is not None else usages()
    if lim is None:
        lim, ll = limits()
    else:
        ll = None
    rows = []
    for i, en in enumerate(keys):
        t = tr.get(en)
        t = t if isinstance(t, str) else ""
        status = "missing" if t == "" else ("reviewed" if is_reviewed(rev, en, t) else "machine")
        note = rev.get(en, {}).get("note", "") if isinstance(rev.get(en), dict) else ""
        u = uses.get(en, [])
        rank = min((r for _, _, r in u), default=4)
        seen, where = set(), []
        for f, n, r in sorted(u, key=lambda x: (x[2], x[0], x[1])):
            if f not in seen and len(where) < 3:
                seen.add(f)
                where.append(f"{f}:{n}")
        limit = lim.get(en)
        if limit is None and ll is not None and 0 < len(en) <= ll.SHORT:
            # A short label: much longer than this may spill out of its place (tools/locale_lengths.py).
            limit = int(max(ll.RATIO * len(en), len(en) + ll.SLACK))
        rows.append((rank, i, [key_of(en), to_cell(en), to_cell(t), status, note, " ".join(where),
                               "" if limit is None else str(limit), str(rank)]))
    rows.sort(key=lambda r: (r[0], r[1]))
    return [r[2] for r in rows]


def export_review(code):
    REVIEW.mkdir(parents=True, exist_ok=True)
    path = REVIEW / f"{code}.csv"
    with open(path, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.writer(f)
        w.writerow(REVIEW_COLUMNS)
        for row in review_rows(code):
            w.writerow(row)
    return path


# --- import ------------------------------------------------------------------------

def read_sheet(path):
    with open(path, encoding="utf-8-sig", newline="") as f:
        rows = list(csv.reader(f))
    if not rows:
        raise SystemExit(f"{path} is empty.")
    head = [h.strip().lower() for h in rows[0]]
    missing = [c for c in COLUMNS[:4] if c not in head]
    if missing:
        raise SystemExit(f"{path}: the first row must be the column names {', '.join(COLUMNS)}; missing {', '.join(missing)}.")
    out = []
    for n, row in enumerate(rows[1:], 2):
        if not any(cell.strip() for cell in row):
            continue
        row = row + [""] * (len(head) - len(row))
        out.append((n, {h: row[i] for i, h in enumerate(head)}))
    return out


def plan_import(code, rows, keys=None, current=None, rev=None):
    """Sort the sheet's rows into changes, reviews and refusals (no files touched).

    Returns (changes {english: new}, reviews {english: note}, refused [(row, english, reasons)])."""
    keys = keys if keys is not None else english()
    current = current if current is not None else read_locale(code)
    rev = rev if rev is not None else {}
    by_key = {key_of(en): en for en in keys}
    changes, reviews, refused = {}, {}, []
    for n, row in rows:
        key = row.get("key", "").strip()
        status = row.get("status", "").strip().lower()
        en_sheet = from_cell(row.get("english", ""))
        new = from_cell(row.get("translation", ""))
        note = (row.get("note") or "").strip()
        en = by_key.get(key)
        old = current.get(en) if en else None
        old = old if isinstance(old, str) else ""
        if status not in ("changed", "ok"):
            if en and new != old and new.strip() != "":
                refused.append((n, en, ['the translation was edited but its status is "%s": set it to "changed" to keep the edit'
                                        % (status or "empty")]))
            continue
        if not en:
            refused.append((n, en_sheet, ["no English text with key %s any more: export a fresh sheet" % (key or "(empty)")]))
            continue
        if en_sheet != en:
            refused.append((n, en, ["the English text changed since this sheet was made: export a fresh sheet"]))
            continue
        if status == "ok":
            if new != old:
                refused.append((n, en, ['the translation was edited but its status is "ok": set it to "changed" to keep the edit']))
                continue
            why = problems(en, old)
            if why:
                refused.append((n, en, why + ['the current translation has this problem, so fix it and mark the row "changed"']))
                continue
            reviews[en] = note
            continue
        why = problems(en, new)
        if why:
            refused.append((n, en, why))
            continue
        if new != old:
            changes[en] = new
        reviews[en] = note
    return changes, reviews, refused


def write_locale(code, changes):
    """Put new translations into Locales/<code>.lua, touching only those lines."""
    path = LOCALES / f"{code}.lua"
    lines = path.read_text(encoding="utf-8").split("\n")
    seen = set()
    for i, line in enumerate(lines):
        m = ENTRY.match(line)
        if not m:
            continue
        en = unquote(m.group(2))
        if en in changes:
            lines[i] = m.group(1) + m.group(2) + m.group(3) + quote(changes[en]) + m.group(5)
            seen.add(en)
    new = [en for en in changes if en not in seen]
    if new:
        while lines and lines[-1] == "":
            lines.pop()
        lines += ["", "-- Added from a reviewed sheet (tools/translations.py).",
                  f'AetherGuide:RegisterLocale("{code}", {{']
        lines += [f"    [{quote(en)}] = {quote(changes[en])}," for en in new]
        lines += ["})", ""]
    path.write_text("\n".join(lines), encoding="utf-8")


def code_from(path, given):
    if given:
        return given
    stem = pathlib.Path(path).stem
    for code in LANGS:
        if stem.lower().startswith(code.lower()):
            return code
    raise SystemExit(f"Can't tell the language from the file name {path}: add --locale deDE (or another code).")


def do_import(path, code, dry):
    if code not in LANGS:
        raise SystemExit(f"{code} isn't one of {', '.join(LANGS)}.")
    data = load_reviewed()
    rev = data.setdefault(code, {})
    changes, reviews, refused = plan_import(code, read_sheet(path), rev=rev)
    for n, en, why in refused:
        short = en if len(en) <= 60 else en[:57] + "..."
        print(f"REFUSED row {n} ({short!r}):")
        for w in why:
            print(f"    {w}")
    print(f"{code}: {len(changes)} translations changed, {len(reviews)} strings marked reviewed, {len(refused)} rows refused.")
    if dry:
        print("Dry run: nothing written.")
        return 1 if refused else 0
    if changes:
        write_locale(code, changes)
    tr = read_locale(code)
    for en, note in reviews.items():
        entry = {"mark": mark(en, tr[en])}
        if note:
            entry["note"] = note
        rev[en] = entry
    save_reviewed(data)
    write_counts()
    return 1 if refused else 0


# --- counts for the game -----------------------------------------------------------

def review_state(s):
    """A language's native review state (9.0 9054): "not started" until a
    person has checked a string, "reviewed" once every string is, else
    "in review"."""
    if s["reviewed"] <= 0:
        return "not started"
    if s["reviewed"] >= s["total"] and s["total"] > 0:
        return "reviewed"
    return "in review"


def counts_lua():
    keys, rev = english(), load_reviewed()
    lines = ["-- AetherGuide/TranslationCounts.lua",
             "-- Generated by tools/translations.py: how many strings a person has reviewed",
             "-- in each language (translations/reviewed.json). Don't edit by hand.",
             "local ADDON_NAME, NS = ...",
             "local E = AetherGuide",
             "if not E then return end",
             "E.TRANSLATION_REVIEWED = {"]
    for code in LANGS:
        lines.append(f"    {code} = {stats(code, keys, rev)['reviewed']},")
    lines += ["}", ""]
    return "\n".join(lines)


def write_counts():
    COUNTS.write_text(counts_lua(), encoding="utf-8")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("export")
    p.add_argument("locales", nargs="*")
    p = sub.add_parser("import")
    p.add_argument("sheet")
    p.add_argument("--locale")
    p.add_argument("--dry-run", action="store_true")
    p = sub.add_parser("status")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("check")
    p.add_argument("locales", nargs="*")
    p = sub.add_parser("review")
    p.add_argument("locales", nargs="*")
    p = sub.add_parser("counts")
    p.add_argument("--check", action="store_true")
    a = ap.parse_args()

    if a.cmd == "export":
        for code in a.locales or LANGS:
            if code not in LANGS:
                raise SystemExit(f"{code} isn't one of {', '.join(LANGS)}.")
            print(f"Wrote {export(code).relative_to(ROOT)}")
    elif a.cmd == "review":
        for code in a.locales or ["deDE", "frFR", "ruRU"]:
            if code not in LANGS:
                raise SystemExit(f"{code} isn't one of {', '.join(LANGS)}.")
            print(f"Wrote {export_review(code).relative_to(ROOT)}")
    elif a.cmd == "import":
        sys.exit(do_import(a.sheet, code_from(a.sheet, a.locale), a.dry_run))
    elif a.cmd == "status":
        keys, rev = english(), load_reviewed()
        out = {}
        for code in LANGS:
            s = stats(code, keys, rev)
            out[code] = {"reviewed": s["reviewed"], "machine": s["machine"], "english": s["total"] - s["translated"],
                         "total": s["total"], "state": review_state(s)}
            if not a.json:
                print(f"{code}  {s['reviewed']:5d} reviewed  {s['machine']:5d} machine-written  "
                      f"{s['total'] - s['translated']:5d} still English  (of {s['total']})  native review: {out[code]['state']}")
        if a.json:
            print(json.dumps(out, indent=1, sort_keys=True))
    elif a.cmd == "check":
        keys, bad = english(), 0
        for code in a.locales or LANGS:
            tr = read_locale(code)
            for en in keys:
                t = tr.get(en)
                if isinstance(t, str) and t != "":
                    for w in problems(en, t):
                        print(f"{code} {key_of(en)} {en[:50]!r}: {w}")
                        bad += 1
        print(f"{bad} problems")
        sys.exit(1 if bad else 0)
    elif a.cmd == "counts":
        if a.check:
            if not COUNTS.exists() or COUNTS.read_text(encoding="utf-8") != counts_lua():
                raise SystemExit("TranslationCounts.lua is out of date: run python3 tools/translations.py counts")
            print("TranslationCounts.lua is up to date.")
            return
        write_counts()
        print(f"Wrote {COUNTS.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
