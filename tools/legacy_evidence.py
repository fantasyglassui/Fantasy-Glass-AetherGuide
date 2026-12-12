#!/usr/bin/env python3
"""Acceptance evidence for the 250 Legacy (8.0) proposals (9.0, 9059).

For each id 8001-8250 in docs/8.0-PLAN.md it finds the tests that exercise
it and whether they pass now:

  named       a test file that names the id (in a comment or a test's name)
  phase test  a test file whose header says it tests the id's phase
              ("-- 8.1 phase 18, ...")
  module      when neither: a test file that loads a source file whose
              comments name the id

and writes one row per id to docs/9.0-CERTIFICATION-EVIDENCE.md (between
its 9059 marks). An id is "certified" only when a named or phase test
exercises it, every such test passes, and it is not in LIMITED below: a
capability that is partial in WoW: Forever, depends on something outside
AetherGuide, or can only be judged in the live client is listed with why
and never counted as certified. "module only" (only a test of the file it
lives in) isn't counted either.

  python3 tools/legacy_evidence.py            run the tests, print the table
  python3 tools/legacy_evidence.py --write    ... and write it to the evidence file
  python3 tools/legacy_evidence.py --check    (no tests run) the evidence file's
                                              table matches what the repo says now
"""
import concurrent.futures
import pathlib
import re
import subprocess
import sys
import datetime

ROOT = pathlib.Path(__file__).resolve().parent.parent
PLAN = ROOT / "docs" / "8.0-PLAN.md"
DOC = ROOT / "docs" / "9.0-CERTIFICATION-EVIDENCE.md"
BEGIN, END = "<!-- 9059:begin -->", "<!-- 9059:end -->"

# Not certified, whatever the tests say: (kind, why).
LIMITED = {
    8043: ("partial", "sums up fights from the combat log, which WoW: Forever closes to add-ons; the journal says so and stays off"),
    8048: ("partial", "built on the combat journal (8043), so it has nothing to report in WoW: Forever"),
    8149: ("external", "the in-game import and export are tested; the reviewed guide library is on the website, outside these tests"),
    8150: ("external", "finding Fantasy Glass UI is tested with a stand-in; the real add-on is a separate product"),
    8132: ("client-only", "the floating inspector follows the mouse over the game's own frames; only its logic runs offline"),
    8140: ("client-only", "text size, contrast and keyboard use have to be judged in the game window (certification line 13)"),
    8225: ("client-only", "item icons and the map picture come from the game's art; offline only the choice of what to show is tested"),
    8244: ("client-only", "the tour opens and walks through real windows; offline only its stops and order are tested"),
}

ID_RE = re.compile(r"(?<![\d.])(8\d{3})(?![\d.])")


def plan_ids():
    text = PLAN.read_text(encoding="utf-8")
    ids, phase_of, titles = [], {}, {}
    phase = None
    for line in text.splitlines():
        m = re.match(r"^## Phase (\d+):", line)
        if m:
            phase = int(m.group(1))
            continue
        m = re.match(r"^- \[[x ]\] (8\d{3}) ([^:]+):", line)
        if m:
            i = int(m.group(1))
            ids.append(i)
            phase_of[i] = phase
            titles[i] = m.group(2).strip()
    return ids, phase_of, titles


def mapping():
    ids, phase_of, titles = plan_ids()
    idset = set(ids)
    # (this table's own test names ids without exercising them)
    tests = sorted(p for p in (ROOT / "tests").glob("*_test.lua") if p.name != "legacy_evidence_test.lua")
    named, phase_tests, loads = {}, {}, {}
    for t in tests:
        rel = f"tests/{t.name}"
        text = t.read_text(encoding="utf-8", errors="replace")
        for line in text.splitlines():
            if "--" in line or "test(" in line:
                for m in ID_RE.findall(line):
                    if int(m) in idset:
                        named.setdefault(int(m), set()).add(rel)
        head = "\n".join(text.splitlines()[:6])
        for m in re.finditer(r"8\.[0-3] phase (\d+)", head):
            phase_tests.setdefault(int(m.group(1)), set()).add(rel)
        loads[rel] = set(re.findall(r'"([A-Za-z0-9_]+\.lua)"', text))
    sources = {}
    for f in sorted(ROOT.glob("*.lua")):
        for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
            if "--" not in line:
                continue
            for m in ID_RE.findall(line[line.index("--"):]):
                if int(m) in idset:
                    sources.setdefault(int(m), set()).add(f.name)
    rows = []
    for i in ids:
        direct = sorted(named.get(i, set()))
        phase = sorted(phase_tests.get(phase_of[i], set()) - set(direct))
        module = []
        if not direct and not phase:
            module = sorted(t for t, files in loads.items() if files & sources.get(i, set()))
        rows.append({"id": i, "title": titles[i], "phase": phase_of[i], "named": direct, "phaseTests": phase,
                     "module": module, "sources": sorted(sources.get(i, set()))})
    return rows


def run_tests(files):
    def one(f):
        try:
            p = subprocess.run(["lua5.1", f], cwd=ROOT, capture_output=True, text=True, timeout=600)
            return f, p.returncode == 0
        except subprocess.TimeoutExpired:
            return f, False
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:
        return dict(ex.map(one, sorted(files)))


def status(row, passing):
    evidence = row["named"] + row["phaseTests"]
    if row["id"] in LIMITED:
        return LIMITED[row["id"]][0]
    if not evidence:
        return "module only" if row["module"] else "no test"
    if all(passing.get(t) for t in evidence):
        return "certified"
    return "failing"


def table(rows, passing):
    counts = {}
    for r in rows:
        r["status"] = status(r, passing)
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    order = ["certified", "partial", "external", "client-only", "module only", "failing", "no test"]
    summary = ", ".join(f"{counts[k]} {k}" for k in order if counts.get(k))
    lines = [
        "## 9059 Legacy (8.0) acceptance evidence",
        "",
        f"Made by `python3 tools/legacy_evidence.py --write` on {datetime.date.today().isoformat()}; "
        "tests/legacy_evidence_test.lua checks this table still matches the repo (`--check`).",
        "Tests: named = the test names the id; phase = the phase's own test file (its header says so); "
        "module = only a test of the file the id lives in. Pass = the test file passes now (`lua5.1 <file>`, exit code 0).",
        "Certified = a named or phase test exercises it and every one passes. Partial (limited in WoW: Forever), "
        "external (depends on something outside AetherGuide) and client-only (judged only in the live client) "
        "are never counted as certified, whatever their tests say.",
        "",
        f"**{len(rows)} proposals: {summary}.**",
        "",
        "| Id | Proposal | Tests | Pass | Status |",
        "|---|---|---|---|---|",
    ]
    for r in rows:
        tests = [f"{t} (named)" for t in r["named"]] + [f"{t} (phase)" for t in r["phaseTests"]] + [f"{t} (module)" for t in r["module"]]
        shown = r["named"] + r["phaseTests"] + r["module"]
        ok = sum(1 for t in shown if passing.get(t))
        st = r["status"]
        if r["id"] in LIMITED:
            st += ": " + LIMITED[r["id"]][1]
        lines.append(f"| {r['id']} | {r['title']} | {', '.join(tests) or '-'} | {ok} of {len(shown)} | {st} |")
    lines.append("")
    return "\n".join(lines)


def section(doc):
    i, j = doc.find(BEGIN), doc.find(END)
    return doc[i + len(BEGIN):j] if i >= 0 and j > i else None


def write(text):
    doc = DOC.read_text(encoding="utf-8") if DOC.exists() else ""
    block = f"{BEGIN}\n{text}\n{END}"
    i, j = doc.find(BEGIN), doc.find(END)
    doc = doc[:i] + block + doc[j + len(END):] if i >= 0 and j > i else doc + ("\n" if doc else "") + block + "\n"
    DOC.write_text(doc, encoding="utf-8")


def check():
    doc = DOC.read_text(encoding="utf-8") if DOC.exists() else ""
    sec = section(doc)
    if sec is None:
        print("BAD: no 9059 section in", DOC.relative_to(ROOT))
        return 1
    rows = {r["id"]: r for r in mapping()}
    problems, seen, counted = [], set(), {}
    for line in sec.splitlines():
        m = re.match(r"^\| (8\d{3}) \| (.*?) \| (.*?) \| (\d+) of (\d+) \| ([^:|]+?)(?::.*)? \|$", line)
        if not m:
            continue
        i = int(m.group(1))
        if i in seen:
            problems.append(f"{i} is listed twice")
        seen.add(i)
        r = rows.get(i)
        if not r:
            problems.append(f"{i} isn't a Legacy proposal")
            continue
        want = [f"{t} (named)" for t in r["named"]] + [f"{t} (phase)" for t in r["phaseTests"]] + [f"{t} (module)" for t in r["module"]]
        got = [] if m.group(3) == "-" else m.group(3).split(", ")
        if got != want:
            problems.append(f"{i}: the table lists {got}, the repo says {want}")
        for t in got:
            if not (ROOT / t.split(" ")[0]).exists():
                problems.append(f"{i}: {t} doesn't exist")
        st = m.group(6).strip()
        counted[st] = counted.get(st, 0) + 1
        if i in LIMITED and st != LIMITED[i][0]:
            problems.append(f"{i} is {LIMITED[i][0]}, not {st}")
        if st == "certified" and (not (r["named"] or r["phaseTests"]) or m.group(4) != m.group(5)):
            problems.append(f"{i} is certified without a passing named or phase test")
    missing = sorted(set(rows) - seen)
    if missing:
        problems.append(f"ids with no row: {missing}")
    m = re.search(r"\*\*(\d+) proposals: (.*?)\.\*\*", sec)
    if not m:
        problems.append("no summary line")
    else:
        said = {k: int(n) for n, k in re.findall(r"(\d+) ([a-z -]+?)(?:,|$)", m.group(2))}
        if said != counted:
            problems.append(f"the summary says {said}, the rows say {counted}")
    for p in problems:
        print("BAD:", p)
    if problems:
        print("Run python3 tools/legacy_evidence.py --write to bring the table up to date.")
    print("legacy evidence:", "FAIL" if problems else f"ok ({len(seen)} proposals)")
    return 1 if problems else 0


def main():
    if "--check" in sys.argv:
        sys.exit(check())
    rows = mapping()
    files = set()
    for r in rows:
        files.update(r["named"] + r["phaseTests"] + r["module"])
    passing = run_tests(files)
    text = table(rows, passing)
    print(text)
    if "--write" in sys.argv:
        write(text)


if __name__ == "__main__":
    main()
