"""Build AetherGuide_QuestFacts/Data.lua: what QuestieDB's Forever data
documents about each quest's objectives, for the quest completion helpers
(QuestMastery.lua, 8.1 phase 04). Generic reference facts: no routes, nothing
from the paid packs, no drop rates, timers or positions that the data doesn't
have.

    python3 tools/quest_facts.py --questiedb /path/to/QuestieDB
    python3 tools/build_modules.py          # then rebuild Modules/

What it writes (positions are uiMap percent, as QuestieDB has them):
  questFacts   quest -> { k = {npc, ...}         creatures to kill
                          c = {npc, ...}         creatures that give kill credit
                          o = {object, ...}      objects to use
                          i = {item, ...}        items to collect
                          r = {faction, value}   a standing to reach
                          sp = {spell, ...}      spells to cast
                          t = {"text", map, x, y}  a place to reach (exploration)
                          x = {quest, ...}       quests it rules out (exclusiveTo)
                          nx = quest             doing or taking that quest closes this one
                          bc = quest             it's an optional lead-in to that quest
                          s = item               the item the quest giver hands you
                          n = {item, ...}        items it needs that aren't objectives
                          e = {npc, ...}         elite creatures among the objectives
                          ic = {[item]=count}    how many of an objective item the quest wants,
                                                  where its objective text says so without doubt }
  questItems   item -> { "name", {npc droppers}, {objects}, {vendors}, {container items} }
               for the items quests ask for or need (not the ones the quest giver hands you)
               (at most 8 of each, lowest ids first: the data has no drop rates)
  questObjects object -> { "name", map, x, y, spots }
  escortPaths  quest -> { npc, map, {x, y, ...} }  the escorted NPC's documented walk
  escortFoes   quest -> { npc, ... }              hostile creatures documented within
                                                  ESCORT_NEAR map units of the start or path
  questRep     quest -> { r = {faction, amount, ...}  reputation it gives (a negative amount
                                                  lowers that faction: an opposing effect)
                          p = 1                  repeatable
                          mn = {faction, standing}  it needs this standing first (1-8)
                          mx = {faction, standing}  it stops being offered at this standing
                          lv = level, rl = level  quest level and the level it needs
                          sd = "A" or "H"         one side only (from the races it allows)
                          g = {map, x, y}         where the first quest giver stands }
               for every quest with a reputation reward or a standing it needs (8.2 phase 20)
  questLinks   quest -> "side|all of|one of"     every quest the data has: its side (A, H or
                                                  empty; from its races, else from givers friendly
                                                  to one side only), preQuestGroup and
                                                  preQuestSingle, so the guide checks know a
                                                  quest with none (9.0)
QuestieDB's files are read as text (the Lua tables are parsed here, never
run), so this needs nothing beyond Python 3.
"""
import argparse
import pathlib
import re

ESCORT = re.compile(r"escort", re.I)
ESCORT_FLAGGED = re.compile(r"^(Protect|Keep .* safe|Lead |Show .* the way|Follow |Ensure .* arrive|Help .* (escape|get back))"
                            r"|safely", re.I)
NOT_ESCORT = re.compile(r"during the attack|from the .* attack", re.I)


# ---------------------------------------------------------------------------
# A reader for the Lua table literals QuestieDB keeps in its [[return {...}]]
# strings: tables, [key] = value, numbers, strings, true/false/nil, comments.
# Positional entries are keyed 1, 2, ... (nil holes stay out), like Lua.
# ---------------------------------------------------------------------------
_TOKEN = re.compile(r"""\s+|--\[\[.*?\]\]|--[^\n]*|(?P<str>"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*')"""
                    r"""|(?P<num>-?(?:0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+))"""
                    r"""|(?P<name>[A-Za-z_][A-Za-z0-9_]*)|(?P<p>[{}\[\]=,;])""", re.S)
_ESC = {"n": "\n", "t": "\t", "\\": "\\", '"': '"', "'": "'", "\n": "\n"}


def _tokens(text):
    pos, n = 0, len(text)
    while pos < n:
        m = _TOKEN.match(text, pos)
        if not m:
            raise ValueError("can't read the data at %d: %r" % (pos, text[pos:pos + 30]))
        pos = m.end()
        if m.group("str"):
            raw = m.group("str")[1:-1]
            yield ("v", re.sub(r"\\(\d{1,3}|.)", lambda e: chr(int(e.group(1))) if e.group(1).isdigit()
                               else _ESC.get(e.group(1), e.group(1)), raw, flags=re.S))
        elif m.group("num"):
            t = m.group("num")
            yield ("v", int(t, 16) if t.lower().startswith(("0x", "-0x")) else
                   (int(t) if re.fullmatch(r"-?\d+", t) else float(t)))
        elif m.group("name"):
            w = m.group("name")
            if w not in ("true", "false", "nil"):
                raise ValueError("unexpected name %r in the data" % w)
            yield ("v", {"true": True, "false": False, "nil": None}[w])
        elif m.group("p"):
            yield ("p", m.group("p"))


def parse_lua(text):
    toks = list(_tokens(text))
    i = 0

    def value():
        nonlocal i
        kind, v = toks[i]
        if kind == "v":
            i += 1
            return v
        if v != "{":
            raise ValueError("expected a value, found %r" % v)
        i += 1
        out, n = {}, 0
        while toks[i] != ("p", "}"):
            if toks[i] == ("p", "["):
                i += 1
                k = value()
                assert toks[i] == ("p", "]"), "expected ]"
                i += 1
                assert toks[i] == ("p", "="), "expected ="
                i += 1
                v2 = value()
                if v2 is not None:
                    out[k] = v2
            else:
                n += 1
                v2 = value()
                if v2 is not None:
                    out[n] = v2
            if toks[i] in (("p", ","), ("p", ";")):
                i += 1
        i += 1
        return out

    return value()


def long_strings(text):
    """{name: parsed table} for every `X.name = [[return {...}]]` in a file."""
    out = {}
    for m in re.finditer(r"([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\[\[return\s*(.*?)\]\]", text, re.S):
        out[m.group(1)] = parse_lua(m.group(2))
    return out


def load(root):
    root = pathlib.Path(root)
    got = {}
    for f in ["data/Forever/foreverQuestDB.lua", "data/Forever/foreverNpcDB.lua",
              "data/Forever/foreverObjectDB.lua", "data/Forever/foreverItemDB.lua",
              "support/Forever/Zones/areaIdToUiMapId.lua"]:
        got.update(long_strings((root / f).read_text(encoding="utf-8")))
    a2m = {}
    for name in ("areaIdToUiMapId", "areaIdToUiMapIdOverride"):
        a2m.update({int(k): int(v) for k, v in (got.get(name) or {}).items()})
    return got["questData"], got["npcData"], got["objectData"], got["itemData"], a2m


class gd:  # the helpers tools/guidance_data.py has, without its Lua runtime
    ESCORT, ESCORT_FLAGGED, NOT_ESCORT = ESCORT, ESCORT_FLAGGED, NOT_ESCORT

    @staticmethod
    def seq(d):
        return [d[k] for k in sorted(d)] if isinstance(d, dict) else (d or [])

    @staticmethod
    def points(spawns, a2m):
        out = {}
        for area, pts in (spawns or {}).items():
            m = a2m.get(int(area))
            if not m:
                continue
            for p in gd.seq(pts):
                p = gd.seq(p)
                if len(p) >= 2 and isinstance(p[0], (int, float)) and p[0] >= 0 and p[1] >= 0:
                    out.setdefault(m, []).append((round(p[0], 2), round(p[1], 2)))
        return out

    @staticmethod
    def lua_str(s):
        return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'

    @staticmethod
    def num(v):
        return ("%.2f" % v).rstrip("0").rstrip(".")

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "AetherGuide_QuestFacts" / "Data.lua"

QK = {"name": 1, "startedBy": 2, "requiredLevel": 4, "questLevel": 5, "requiredRaces": 6, "objectivesText": 8, "triggerEnd": 9, "objectives": 10, "sourceItemId": 11,
      "preQuestGroup": 12, "preQuestSingle": 13, "exclusiveTo": 16, "requiredMinRep": 19, "requiredMaxRep": 20, "requiredSourceItems": 21,
      "nextQuestInChain": 22, "questFlags": 23, "specialFlags": 24, "reputationReward": 26,
      "breadcrumbForQuestId": 27}
NK = {"name": 1, "minLevel": 4, "maxLevel": 5, "rank": 6, "spawns": 7, "waypoints": 8, "friendlyToFaction": 13}
OK = {"name": 1, "spawns": 4}
IK = {"name": 1, "npcDrops": 2, "objectDrops": 3, "itemDrops": 4, "vendors": 14}
MAX_SOURCES = 8
ESCORT_NEAR = 4.0      # map units around an escort's start and documented path
MAX_FOES = 6


def ints(v):
    return [x for x in gd.seq(v) if isinstance(x, int)]


def first_ids(groups):
    """Objective groups {{id, text?, icon?}, ...} -> [id, ...]."""
    out = []
    for o in gd.seq(groups):
        o = gd.seq(o)
        if o and isinstance(o[0], int) and o[0] not in out:
            out.append(o[0])
    return out


def lua_list(v):
    return "{" + ",".join(str(x) for x in v) + "}"


def quest_record(qd, npcs, a2m):
    rec = {}
    obj = qd.get(QK["objectives"]) or {}
    kill = first_ids(obj.get(1))
    if kill:
        rec["k"] = kill
    credit = []
    for o in gd.seq(obj.get(5)):
        o = gd.seq(o)
        if len(o) > 1 and isinstance(o[1], int):
            credit.append(o[1])
        elif o:
            credit.extend(ints(o[0])[:1])
    if credit:
        rec["c"] = sorted(set(credit))
    objs = first_ids(obj.get(2))
    if objs:
        rec["o"] = objs
    its = first_ids(obj.get(3))
    if its:
        rec["i"] = its
    rep = gd.seq(obj.get(4))
    if len(rep) >= 2 and all(isinstance(x, int) for x in rep[:2]):
        rec["r"] = rep[:2]
    spells = first_ids(obj.get(6))
    if spells:
        rec["sp"] = spells
    trig = qd.get(QK["triggerEnd"])
    if isinstance(trig, dict):
        text = trig.get(1) if isinstance(trig.get(1), str) else ""
        pts = gd.points(trig.get(2), a2m)
        if pts:
            m = sorted(pts)[0]
            x, y = pts[m][0]
            rec["t"] = (text, m, x, y)
    excl = ints(qd.get(QK["exclusiveTo"]))
    if excl:
        rec["x"] = sorted(set(excl))
    nx = qd.get(QK["nextQuestInChain"])
    if isinstance(nx, int) and nx > 0:
        rec["nx"] = nx
    bc = qd.get(QK["breadcrumbForQuestId"])
    if isinstance(bc, int) and bc > 0:
        rec["bc"] = bc
    s = qd.get(QK["sourceItemId"])
    if isinstance(s, int) and s > 0:
        rec["s"] = s
    need = ints(qd.get(QK["requiredSourceItems"]))
    if need:
        rec["n"] = sorted(set(need))
    elite = [n for n in kill + rec.get("c", []) if n in npcs and (npcs[n].get(NK["rank"]) or 0) in (1, 2, 3)]
    if elite:
        rec["e"] = sorted(set(elite))
    return rec


# ---------------------------------------------------------------------------
# How many of each objective item (9.0, the guide's "Items to buy" page).
# QuestieDB's objectives have no counts; its objective text does ("needs 8
# Goretusk livers", "a cask of Merlot"). A count is taken only when exactly
# one number goes with the item's name (plural or singular, in full or by its
# last words) and no other objective of the quest could be meant: the same
# rule as the campaign's tools/objective_counts.py, plus "a"/"an" for one.
# ---------------------------------------------------------------------------
NUM = {"a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
       "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
       "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40,
       "fifty": 50}
NUMRE = r"(\d+|" + "|".join(sorted(NUM, key=len, reverse=True)) + r")"
MEASURE = (r"(?:(?:pieces?|helpings?|globes?|vials?|samples?|bundles?|portions?|handfuls?|chunks?|loads?|sets?|"
           r"bunches?|clumps?|piles?|bottles?|flasks?|sprigs?|strands?|units?|bolts?|bars?|stacks?|batches?|lumps?|"
           r"bags?|pinches?|scoops?|measures?|shards?|scraps?)\s+of\s+(?:the\s+)?)?")
IRREGULAR = {"mage": ["magi", "mages"], "man": ["men"], "woman": ["women"], "tooth": ["teeth"], "foot": ["feet"],
             "mouse": ["mice"], "goose": ["geese"]}


def _plurals(word):
    low = word.lower()
    for end, forms in IRREGULAR.items():
        if low.endswith(end):
            return [word[:len(word) - len(end)] + (f if word[-len(end)].islower() else f.capitalize()) for f in forms]
    if re.search(r"[^aeiou]y$", low):
        return [word[:-1] + "ies", word + "s"]
    if low.endswith("fe"):
        return [word[:-2] + "ves", word + "s"]
    if low.endswith("f"):
        return [word[:-1] + "ves", word + "s"]
    if re.search(r"(s|x|z|ch|sh)$", low):
        return [word + "es", word]
    return [word + "s", word + "es"]


def name_forms(name):
    """(words dropped from the front, text) for each way the text may write `name`."""
    words = name.replace("-", " ").split(" ")
    out = []
    for start in range(len(words)):
        ws = words[start:]
        if start and (ws[0].lower() in ("of", "the") or words[start - 1].lower() == "of"):
            continue
        if "of" in ws[1:]:
            i = ws.index("of")
            out += [(start, " ".join(ws[:i - 1] + [p] + ws[i:])) for p in _plurals(ws[i - 1])]
        out += [(start, " ".join(ws[:-1] + [p])) for p in _plurals(ws[-1])]
        out.append((start, " ".join(ws)))
    return out


def count_hits(text, name):
    """{(span start, count)} for the fullest way the text names `name`."""
    text = text.replace("-", " ")
    best, found = None, set()
    for start, form in name_forms(name):
        if best is not None and start > best:
            break
        pat = (r"(?<![\w])" + NUMRE + r"\s+" + MEASURE + r"(?:of\s+(?:the\s+)?)?" + re.escape(form)
               + r"(?![\w'])(?!\s+(?-i:[A-Z])[a-z])")
        hits = set()
        for m in re.finditer(pat, text, re.I):
            word = m.group(1).lower()
            hits.add((m.start(), int(word) if word.isdigit() else NUM[word]))
        if hits:
            best = start
            found |= hits
    return found


def item_counts(qd, npcs, objects, items):
    """{item: count} for the quest's objective items whose count the text gives without doubt."""
    obj = qd.get(QK["objectives"]) or {}
    named = []
    for idx, table in ((1, npcs), (2, objects), (3, items)):
        for oid in first_ids(obj.get(idx)):
            name = (table.get(oid) or {}).get(1)
            if isinstance(name, str) and name:
                named.append((idx, oid, name))
    if not any(idx == 3 for idx, _, _ in named):
        return {}
    text = " ".join(t for t in gd.seq(qd.get(QK["objectivesText"])) if isinstance(t, str))
    hits = {(idx, oid): count_hits(text, name) for idx, oid, name in named}
    out = {}
    for (idx, oid), h in hits.items():
        counts = {c for _, c in h}
        if idx != 3 or len(counts) != 1:
            continue
        spans = {s for s, _ in h}
        if any(k != (idx, oid) and spans & {s for s, _ in v} for k, v in hits.items()):
            continue    # the same words could mean another objective
        n = counts.pop()
        if n > 0:
            out[oid] = n
    return out


# Playable race bits (requiredRaces); the Skyborne use bits 32 and 33.
ALLIANCE_MASK = 1 | 4 | 8 | 64 | (1 << 32)
HORDE_MASK = 2 | 16 | 32 | 128 | (1 << 33)
# QuestieDB's requiredMinRep/MaxRep are points from the start of Neutral; where each standing starts.
REP_STARTS = [(42000, 8), (21000, 7), (9000, 6), (3000, 5), (0, 4), (-3000, 3), (-6000, 2)]


def standing_from_raw(raw):
    for start, num in REP_STARTS:
        if raw >= start:
            return num
    return 1


def side_of(mask):
    if not isinstance(mask, int) or mask == 0:
        return None
    if not mask & HORDE_MASK and mask & ALLIANCE_MASK:
        return "A"
    if not mask & ALLIANCE_MASK and mask & HORDE_MASK:
        return "H"
    return None


def rep_record(qd, npcs, a2m):
    """What a quest documents about reputation, or {} (8.2 phase 20)."""
    rec = {}
    pairs = []
    for e in gd.seq(qd.get(QK["reputationReward"])):
        e = gd.seq(e)
        if len(e) >= 2 and isinstance(e[0], int) and isinstance(e[1], int) and e[1] != 0:
            pairs.extend([e[0], e[1]])
    if pairs:
        rec["r"] = pairs
    for key, field in (("mn", "requiredMinRep"), ("mx", "requiredMaxRep")):
        v = gd.seq(qd.get(QK[field]))
        if len(v) >= 2 and isinstance(v[0], int) and isinstance(v[1], int):
            # The max is the last point allowed: the standing after it is where it stops.
            rec[key] = [v[0], standing_from_raw(v[1] + (1 if key == "mx" else 0))]
    if not rec:
        return rec
    sf = qd.get(QK["specialFlags"])
    if isinstance(sf, int) and sf & 1:
        rec["p"] = 1
    for key, field in (("lv", "questLevel"), ("rl", "requiredLevel")):
        v = qd.get(QK[field])
        if isinstance(v, int) and v > 0:
            rec[key] = v
    side = side_of(qd.get(QK["requiredRaces"]))
    if side:
        rec["sd"] = side
    starters = gd.seq(qd.get(QK["startedBy"]))
    for nid in ints(starters[0] if starters else None):
        n = npcs.get(nid)
        pts = gd.points(n.get(NK["spawns"]), a2m) if n else {}
        if pts:
            m = max(sorted(pts), key=lambda k: len(pts[k]))
            rec["g"] = (m, pts[m][0][0], pts[m][0][1])
            break
    return rec


def giver_side(qd, npcs):
    """A or H when every NPC that offers the quest is friendly to that side
    only (and nothing else offers it), else None."""
    raw = qd.get(QK["startedBy"])
    raw = raw if isinstance(raw, dict) else {i + 1: v for i, v in enumerate(raw or [])}
    givers = ints(raw.get(1))
    others = any(ints(raw.get(k)) for k in (2, 3))
    sides = {(npcs.get(n) or {}).get(NK["friendlyToFaction"]) or "" for n in givers}
    if givers and not others and len(sides) == 1 and next(iter(sides)) in ("A", "H"):
        return next(iter(sides))
    return None


def links_record(qd, npcs):
    """"side|all of|one of": the side (A, H or empty: from the races it allows,
    else from its givers when they're friendly to one side only; empty when
    the two disagree) and the prerequisites, preQuestGroup (every one) and
    preQuestSingle (any one)."""
    races, givers = side_of(qd.get(QK["requiredRaces"])), giver_side(qd, npcs)
    # Races and givers for different sides: the data doesn't settle it.
    side = "" if races and givers and races != givers else (races or givers or "")
    group = ",".join(str(q) for q in sorted(set(ints(qd.get(QK["preQuestGroup"])))))
    single = ",".join(str(q) for q in sorted(set(ints(qd.get(QK["preQuestSingle"])))))
    return "%s|%s|%s" % (side, group, single)


def render_rep(q, rec):
    parts = []
    for key in ("r", "mn", "mx"):
        if key in rec:
            parts.append("%s=%s" % (key, lua_list(rec[key])))
    for key in ("p", "lv", "rl"):
        if key in rec:
            parts.append("%s=%d" % (key, rec[key]))
    if "sd" in rec:
        parts.append('sd="%s"' % rec["sd"])
    if "g" in rec:
        m, x, y = rec["g"]
        parts.append("g={%d,%s,%s}" % (m, gd.num(x), gd.num(y)))
    return " [%d]={%s}," % (q, ",".join(parts))


def render_quest(q, rec):
    parts = []
    for key in ("k", "c", "o", "i", "r", "sp", "x", "n", "e"):
        if key in rec:
            parts.append("%s=%s" % (key, lua_list(rec[key])))
    if rec.get("ic"):
        parts.append("ic={%s}" % ",".join("[%d]=%d" % (i, n) for i, n in sorted(rec["ic"].items())))
    if "t" in rec:
        text, m, x, y = rec["t"]
        parts.append("t={%s,%d,%s,%s}" % (gd.lua_str(text), m, gd.num(x), gd.num(y)))
    for key in ("nx", "bc", "s"):
        if key in rec:
            parts.append("%s=%d" % (key, rec[key]))
    return " [%d]={%s}," % (q, ",".join(parts))


def escort_ids(quests):
    out = []
    for qid, qd in quests.items():
        text = " ".join(t for t in gd.seq(qd.get(QK["objectivesText"])) if isinstance(t, str))
        flagged = (qd.get(QK["questFlags"]) or 0) & 2
        if (gd.ESCORT.search(text) or (flagged and gd.ESCORT_FLAGGED.search(text))) and not gd.NOT_ESCORT.search(text):
            out.append(qid)
    return sorted(out)


def npc_path(n, a2m):
    """(map, [(x, y), ...]) of an NPC's documented waypoints, or None."""
    for area, paths in sorted((n.get(NK["waypoints"]) or {}).items()):
        m = a2m.get(int(area))
        if not m:
            continue
        pts = []
        for p in gd.seq(paths):
            for xy in gd.seq(p):
                xy = gd.seq(xy)
                if len(xy) >= 2 and isinstance(xy[0], (int, float)) and xy[0] >= 0 and xy[1] >= 0:
                    pts.append((round(xy[0], 2), round(xy[1], 2)))
        if len(pts) >= 2:
            step = max(1, len(pts) // 40)
            return m, pts[::step]
    return None


def hostile(n):
    side = n.get(NK["friendlyToFaction"]) or ""
    return side == "" and (n.get(NK["minLevel"]) or 0) > 0


def foes_near(spots, npcs, a2m, skip):
    """Hostile creatures with a documented spawn near any of spots [(map, x, y)]."""
    found = {}
    for nid, n in npcs.items():
        if nid in skip or not hostile(n):
            continue
        for m, pts in gd.points(n.get(NK["spawns"]), a2m).items():
            hits = 0
            for x, y in pts:
                for sm, sx, sy in spots:
                    if sm == m and abs(sx - x) <= ESCORT_NEAR and abs(sy - y) <= ESCORT_NEAR:
                        hits += 1
                        break
            if hits:
                found[nid] = found.get(nid, 0) + hits
    ranked = sorted(found, key=lambda i: (-found[i], i))
    return ranked[:MAX_FOES]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--questiedb", required=True)
    args = ap.parse_args()
    quests, npcs, objects, items, a2m = load(args.questiedb)
    out = ["-- Generated by tools/quest_facts.py from QuestieDB's Forever data; don't edit.",
           "-- What the data documents about quest objectives, for the quest completion helpers.",
           "-- See THIRD_PARTY_NOTICES.txt.",
           "local G=AetherGuide.QuestFactsData or {};AetherGuide.QuestFactsData=G"]

    recs = {}
    for qid in sorted(quests):
        rec = quest_record(quests[qid], npcs, a2m)
        counts = item_counts(quests[qid], npcs, objects, items)
        if counts:
            rec["ic"] = counts
        if rec:
            recs[qid] = rec
    out.append("G.questFacts={")
    out.extend(render_quest(q, recs[q]) for q in sorted(recs))
    out.append("}")

    want_items, want_objects = set(), set()
    for rec in recs.values():
        want_items.update(rec.get("i", []))
        want_items.update(rec.get("n", []))
        want_objects.update(rec.get("o", []))
    out.append("G.questItems={")
    for iid in sorted(want_items):
        it = items.get(iid)
        if not it:
            continue
        drops = sorted(set(d for d in ints(it.get(IK["npcDrops"])) if d in npcs))[:MAX_SOURCES]
        objs = sorted(set(ints(it.get(IK["objectDrops"]))))[:MAX_SOURCES]
        vend = sorted(set(d for d in ints(it.get(IK["vendors"])) if d in npcs))[:MAX_SOURCES]
        boxes = sorted(set(ints(it.get(IK["itemDrops"]))))[:MAX_SOURCES]
        want_objects.update(objs)
        out.append(" [%d]={%s,%s,%s,%s,%s}," % (iid, gd.lua_str(it.get(IK["name"]) or ""), lua_list(drops),
                                              lua_list(objs), lua_list(vend), lua_list(boxes)))
    out.append("}")

    out.append("G.questObjects={")
    for oid in sorted(want_objects):
        o = objects.get(oid)
        if not o:
            continue
        pts = gd.points(o.get(OK["spawns"]), a2m)
        name = gd.lua_str(o.get(OK["name"]) or "")
        if pts:
            m = max(sorted(pts), key=lambda k: len(pts[k]))
            x, y = pts[m][0]
            count = sum(len(v) for v in pts.values())
            out.append(" [%d]={%s,%d,%s,%s,%d}," % (oid, name, m, gd.num(x), gd.num(y), count))
        else:
            out.append(" [%d]={%s}," % (oid, name))
    out.append("}")

    paths, foes = {}, {}
    for qid in escort_ids(quests):
        qd = quests[qid]
        starters = [n for n in ints((qd.get(QK["startedBy"]) or {}).get(1)) if n in npcs]
        spots = []
        for nid in starters:
            p = npc_path(npcs[nid], a2m)
            if p and qid not in paths:
                paths[qid] = (nid, p[0], p[1])
                spots.extend((p[0], x, y) for x, y in p[1])
            for m, pts in gd.points(npcs[nid].get(NK["spawns"]), a2m).items():
                spots.extend((m, x, y) for x, y in pts[:3])
        if spots:
            near = foes_near(spots, npcs, a2m, set(starters))
            if near:
                foes[qid] = near
    out.append("G.escortPaths={")
    for qid in sorted(paths):
        nid, m, pts = paths[qid]
        out.append(" [%d]={%d,%d,{%s}}," % (qid, nid, m, ",".join("%s,%s" % (gd.num(x), gd.num(y)) for x, y in pts)))
    out.append("}")
    out.append("G.escortFoes={")
    out.extend(" [%d]=%s," % (q, lua_list(foes[q])) for q in sorted(foes))
    out.append("}")
    reps = {}
    for qid in sorted(quests):
        rec = rep_record(quests[qid], npcs, a2m)
        if rec:
            reps[qid] = rec
    out.append("G.questRep={")
    out.extend(render_rep(q, reps[q]) for q in sorted(reps))
    out.append("}")
    # Every quest QuestieDB has, with its side and prerequisites, so the guide
    # checks can tell a quest it lists with none from one it doesn't have.
    out.append("G.questLinks={")
    out.extend(' [%d]="%s",' % (q, links_record(quests[q], npcs)) for q in sorted(quests))
    out.append("}")
    OUT.write_text("\n".join(out) + "\n", encoding="utf-8")
    print("wrote", OUT, "quests", len(recs), "items", len(want_items), "objects", len(want_objects),
          "escort paths", len(paths), "escort foes", len(foes), "reputation", len(reps))


if __name__ == "__main__":
    main()
