#!/usr/bin/env python3
"""Before and after check for route files (8.0 #127, repo side).

Plays two revisions of the same route files with the route simulator
(tests/simulate.lua, the engine's own model: every step done by a pretend
character, the engine choosing what comes next) and compares each route
chain: steps played, steps stuck, quests handed in, the level it ends at,
and the walking between steps on the same map.

Usage, from the engine repo root:
  python3 tools/route_regression.py --before OLD.lua ... --after NEW.lua ...
  python3 tools/route_regression.py --rev REV FILE.lua ...
      (before: each file as it was at git revision REV of its own repo,
       for example the campaign repo's dev/8.0-packs; after: as it is now)
Options: --json (machine output), --no-fail (exit 0 even when worse).
Exit code 1 when a route chain gets worse: it disappears, gets more stuck
steps, hands in fewer quests, or ends at a lower level. Walking that grows
by more than --walk-percent (default 10) is reported but doesn't fail.

Needs lua5.1. Standard library only.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FIELDS = ("played", "stuck", "turnins", "wanted", "level", "walked", "by_hand")


def parse_tsv(text):
    """Simulator lines -> {route: {field: int}}."""
    out = {}
    for line in text.splitlines():
        parts = line.rstrip("\n").split("\t")
        if len(parts) != len(FIELDS) + 1:
            continue
        try:
            out[parts[0]] = {f: int(float(v)) for f, v in zip(FIELDS, parts[1:])}
        except ValueError:
            continue
    return out


def simulate(files, lua="lua5.1"):
    """Play the files; returns the per-route results and the simulator's last line."""
    with tempfile.NamedTemporaryFile("r", suffix=".tsv", delete=False) as tmp:
        path = tmp.name
    try:
        env = dict(os.environ, SIM_TSV=path)
        proc = subprocess.run([lua, "tests/simulate.lua"] + [os.path.abspath(f) for f in files],
                              cwd=ROOT, env=env, capture_output=True, text=True)
        with open(path, encoding="utf-8") as fh:
            rows = parse_tsv(fh.read())
        lines = [l for l in proc.stdout.splitlines() if l.strip()]
        return rows, (lines[-1] if lines else proc.stderr.strip()), proc.returncode
    finally:
        os.unlink(path)


def files_at(rev, files, into):
    """Write each file as it was at git revision rev into the folder `into`.
    Files that didn't exist then are left out. Returns the paths written."""
    out = []
    for n, f in enumerate(files):
        f = os.path.abspath(f)
        top = subprocess.run(["git", "-C", os.path.dirname(f), "rev-parse", "--show-toplevel"],
                             capture_output=True, text=True)
        if top.returncode != 0:
            raise SystemExit("not in a git repository: %s" % f)
        rel = os.path.relpath(f, top.stdout.strip()).replace(os.sep, "/")
        show = subprocess.run(["git", "-C", top.stdout.strip(), "show", "%s:%s" % (rev, rel)],
                              capture_output=True)
        if show.returncode != 0:
            continue
        dest = os.path.join(into, "%03d_%s" % (n, os.path.basename(f)))
        with open(dest, "wb") as fh:
            fh.write(show.stdout)
        out.append(dest)
    return out


def compare(before, after, walk_percent=10):
    """Per route: what changed and whether it got worse. Pure."""
    report = []
    for route in sorted(set(before) | set(after)):
        a, b = before.get(route), after.get(route)
        row = {"route": route, "before": a, "after": b, "worse": [], "notes": []}
        if a and not b:
            row["worse"].append("gone")
        elif b and not a:
            row["notes"].append("new")
        else:
            if b["stuck"] > a["stuck"]:
                row["worse"].append("stuck %d > %d" % (a["stuck"], b["stuck"]))
            if b["turnins"] < a["turnins"]:
                row["worse"].append("quests handed in %d > %d" % (a["turnins"], b["turnins"]))
            if b["level"] < a["level"]:
                row["worse"].append("ends at level %d > %d" % (a["level"], b["level"]))
            if a["walked"] > 0 and b["walked"] > a["walked"] * (1 + walk_percent / 100.0):
                row["notes"].append("walking %d > %d" % (a["walked"], b["walked"]))
            elif b["walked"] < a["walked"]:
                row["notes"].append("walking %d > %d (shorter)" % (a["walked"], b["walked"]))
            if b["played"] != a["played"]:
                row["notes"].append("steps played %d > %d" % (a["played"], b["played"]))
        report.append(row)
    return report


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--before", nargs="+", default=[])
    ap.add_argument("--after", nargs="+", default=[])
    ap.add_argument("--rev", help="git revision for the before files")
    ap.add_argument("files", nargs="*", help="with --rev: the files to compare")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--no-fail", action="store_true")
    ap.add_argument("--walk-percent", type=float, default=10)
    ap.add_argument("--lua", default="lua5.1")
    args = ap.parse_args(argv)
    with tempfile.TemporaryDirectory() as tmp:
        if args.rev:
            if not args.files:
                ap.error("--rev needs the files to compare")
            before_files, after_files = files_at(args.rev, args.files, tmp), args.files
        else:
            if not args.before or not args.after:
                ap.error("give --before and --after files, or --rev and files")
            before_files, after_files = args.before, args.after
        before, last_a, code_a = simulate(before_files, args.lua) if before_files else ({}, "", 0)
        after, last_b, code_b = simulate(after_files, args.lua)
    report = compare(before, after, args.walk_percent)
    worse = [r for r in report if r["worse"]]
    if args.json:
        print(json.dumps({"routes": report, "before": last_a, "after": last_b, "worse": len(worse)}, indent=1))
    else:
        print("before: %s" % last_a)
        print("after:  %s" % last_b)
        for r in report:
            if r["worse"] or r["notes"]:
                mark = "WORSE" if r["worse"] else "     "
                print("%s %-45s %s" % (mark, r["route"], "; ".join(r["worse"] + r["notes"])))
        print("%d route chains, %d worse" % (len(report), len(worse)))
    if code_b != 0 and not args.no_fail:
        return 1
    return 1 if worse and not args.no_fail else 0


if __name__ == "__main__":
    sys.exit(main())
