"""9.0 certification line 04: QuestieDB's requirements on the experimental 1-60 drafts.

The four AetherGuide_Experimental routes were written by the retired RouteGenerator
(tools/RouteStudio, whose inputs aren't kept), so they're corrected in place, from
QuestieDB's Forever data only, the way the campaign writes its routes
(tools/generate.py add_requirements in the campaign repo):

- an either-or pickup (QuestieDB exclusiveTo) gets excl = { ... }, so the tracker
  closes the other once one is taken instead of offering a quest the game refuses;
- a quest QuestieDB gives to the other side only gets faction = "<that side>", so the
  route never offers it (the step stays, so the route metrics keep their counts);
- a pickup taken before a quest it needs is handed in (every preQuestGroup quest;
  preQuestSingle when all of them are in the route) moves, with its objectives and
  hand-in when they came earlier, to just after that hand-in.

Nothing is added: no quest, NPC or place. Run from the repo root, then rebuild Modules/:

    python3 tools/experimental_requirements.py --questiedb /path/to/QuestieDB [--check]
    python3 tools/build_modules.py
"""
import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import quest_facts as qf  # noqa: E402  (QuestieDB reader: text only, nothing run)

FILES = ["alliance-beam.lua", "alliance-xp.lua", "horde-beam.lua", "horde-xp.lua"]
STEP = re.compile(r'^(\s*)\{ action = "([A-Z_]+)".*\},\s*$')
QID = re.compile(r'\bquestId = (\d+)')
SIDE_OF = {"A": "Alliance", "H": "Horde"}


def requirements(quests, qid):
    qd = quests.get(qid) or {}
    group = qf.ints(qd.get(qf.QK["preQuestGroup"]))
    single = qf.ints(qd.get(qf.QK["preQuestSingle"]))
    excl = qf.ints(qd.get(qf.QK["exclusiveTo"]))
    side = qf.side_of(qd.get(qf.QK["requiredRaces"]))
    return group, single, excl, side


def fix_file(path, quests):
    text = path.read_text(encoding="utf-8")
    faction = re.search(r'\["faction"\] = "(\w+)"', text).group(1)
    lines = text.split("\n")
    start = next(i for i, l in enumerate(lines) if l.strip() == "steps = {")
    end = next(i for i in range(start + 1, len(lines)) if lines[i].strip() == "},")
    steps = lines[start + 1:end]
    changes = {"excl": 0, "side": 0, "moved": 0}

    def info(line):
        m, q = STEP.match(line), QID.search(line)
        return (m.group(2) if m else None), (int(q.group(1)) if q else None)

    # Sides and either-or quests.
    in_route = {info(l)[1] for l in steps if info(l)[1]}
    for k, line in enumerate(steps):
        action, q = info(line)
        if not q or q not in quests:
            continue
        _, _, excl, side = requirements(quests, q)
        if side and SIDE_OF[side] != faction and "faction = " not in line:
            line = line.rstrip()[:-3].rstrip() + ', faction = "%s" },' % SIDE_OF[side]
            changes["side"] += 1
        if action == "ACCEPT" and "excl = " not in line:
            keep = [x for x in excl if x in quests and (not requirements(quests, x)[3] or SIDE_OF[requirements(quests, x)[3]] == faction)]
            if keep and any(x in in_route for x in keep):
                line = line.rstrip()[:-3].rstrip() + ", excl = { %s } }," % ", ".join(str(x) for x in sorted(keep))
                changes["excl"] += 1
        steps[k] = line

    # Pickups after the hand-ins they need.
    for _ in range(len(steps)):
        turnin = {}
        for k, line in enumerate(steps):
            action, q = info(line)
            if action == "TURNIN" and q and q not in turnin and 'faction = "' not in line:
                turnin[q] = k
        moved = False
        for k, line in enumerate(steps):
            action, q = info(line)
            if action != "ACCEPT" or not q or q not in quests or 'faction = "' in line:
                continue
            group, single, _, _ = requirements(quests, q)
            need = [p for p in group if p in turnin]
            if single and all(p in turnin for p in single):
                need.append(min(single, key=lambda p: turnin[p]))
            if not need:
                continue
            at = max(turnin[p] for p in need)
            if k > at:
                continue
            block = [j for j in range(k, at + 1) if info(steps[j])[1] == q]
            rest = [steps[j] for j in range(len(steps)) if j not in block]
            target = rest.index(steps[at]) + 1
            steps = rest[:target] + [steps[j] for j in block] + rest[target:]
            changes["moved"] += 1
            moved = True
            break
        if not moved:
            break
    new = "\n".join(lines[:start + 1] + steps + lines[end:])
    return new, text, changes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--questiedb", required=True)
    ap.add_argument("--check", action="store_true", help="fail if a file would change")
    args = ap.parse_args()
    quests = qf.load(args.questiedb)[0]
    stale = False
    for name in FILES:
        path = ROOT / "AetherGuide_Experimental" / name
        new, old, changes = fix_file(path, quests)
        if new != old:
            stale = True
            if not args.check:
                path.write_text(new, encoding="utf-8")
        print(name, "either-or pickups", changes["excl"], "other side", changes["side"], "pickups moved", changes["moved"],
              "(would change)" if args.check and new != old else "")
    if args.check and stale:
        sys.exit(1)


if __name__ == "__main__":
    main()
