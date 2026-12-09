"""Build AetherGuide_Guidance/Data.lua: generic facts from QuestieDB's Forever data
for the in-play guidance features (no routes, nothing from the paid packs).

    python3 tools/guidance_data.py --questiedb /path/to/QuestieDB
    python3 tools/build_modules.py          # then rebuild Modules/

What it writes (all positions are uiMap percent, as QuestieDB has them):
  mailboxes   map -> {x, y, x, y, ...}            mailbox objects QuestieDB knows
  zoneLevels  map -> {low, high, quests}          the narrowest level band holding 80% of
                                                  the zone's quests (no class, profession,
                                                  reputation or repeatable quests); zones
                                                  wider than 25 levels (cities) are left out
  questMobs   quest -> {npc, ...}                 creatures a quest asks you to kill,
                                                  or that drop the items it asks for
  escorts     quest -> true                       escort quests (by their objective text)
  wanderers   npc -> {map, waitX, waitY, path,    quest givers that walk a path, where
                     name, quests}                they start it, and their quests
  gather      map -> {[node] = {kind, points}}    herb and ore nodes; points packed
                                                  4 characters each (see Gathering.lua)
Needs lupa (pip install lupa).
"""
import argparse
import pathlib
import re
from lupa import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "AetherGuide_Guidance" / "Data.lua"

QK = {"name": 1, "questLevel": 5, "requiredClasses": 7, "requiredSkill": 18, "requiredMinRep": 19, "specialFlags": 24, "objectivesText": 8, "objectives": 10, "zoneOrSort": 17, "questFlags": 23}
NK = {"name": 1, "spawns": 7, "waypoints": 8, "questStarts": 10, "questEnds": 11}
OK = {"name": 1, "spawns": 4}
IK = {"npcDrops": 2}

HERBS = ["Peacebloom", "Silverleaf", "Earthroot", "Mageroyal", "Briarthorn", "Stranglekelp", "Bruiseweed",
         "Wild Steelbloom", "Grave Moss", "Kingsblood", "Liferoot", "Fadeleaf", "Goldthorn", "Khadgar's Whisker",
         "Wintersbite", "Firebloom", "Purple Lotus", "Arthas' Tears", "Sungrass", "Blindweed", "Ghost Mushroom",
         "Gromsblood", "Golden Sansam", "Dreamfoil", "Mountain Silversage", "Plaguebloom", "Icecap", "Black Lotus"]
ORE = re.compile(r"^(?!Ooze Covered)(.* Vein|.* Deposit)$")
ESCORT = re.compile(r"escort", re.I)
ESCORT_FLAGGED = re.compile(r"^(Protect|Keep .* safe|Lead |Show .* the way|Follow |Ensure .* arrive|Help .* (escape|get back))"
                            r"|safely", re.I)
NOT_ESCORT = re.compile(r"during the attack|from the .* attack", re.I)
B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"


def tbl(v):
    """Lua table -> dict (keys as in Lua) recursively."""
    if v is None or isinstance(v, (int, float, str, bool)):
        return v
    return {k: tbl(x) for k, x in v.items()}


def seq(d):
    return [d[k] for k in sorted(d)] if isinstance(d, dict) else (d or [])


def load(root):
    root = pathlib.Path(root)
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute("""
        QuestieLoader = { modules = {} }
        function QuestieLoader:ImportModule(n)
            self.modules[n] = self.modules[n] or { private = {} }
            return self.modules[n]
        end
    """)
    for f in ["data/Forever/foreverQuestDB.lua", "data/Forever/foreverNpcDB.lua",
              "data/Forever/foreverObjectDB.lua", "data/Forever/foreverItemDB.lua",
              "support/Forever/Zones/areaIdToUiMapId.lua"]:
        lua.execute((root / f).read_text())
    g = lua.globals()
    q = g.QuestieLoader.modules["QuestieDB"]
    ev = lua.eval("function(s) return load(s)() end")
    zone = g.QuestieLoader.modules["ZoneDB"].private
    a2m = {}
    for name in ("areaIdToUiMapId", "areaIdToUiMapIdOverride"):
        src = zone[name]
        if src:
            t = ev(src) if isinstance(src, str) else src
            a2m.update({int(k): int(v) for k, v in t.items()})
    return ({int(k): tbl(v) for k, v in ev(q.questData).items()},
            {int(k): tbl(v) for k, v in ev(q.npcData).items()},
            {int(k): tbl(v) for k, v in ev(q.objectData).items()},
            {int(k): tbl(v) for k, v in ev(q.itemData).items()}, a2m)


def points(spawns, a2m):
    """{uiMap: [(x, y), ...]} from QuestieDB's {area: {{x, y}, ...}}."""
    out = {}
    for area, pts in (spawns or {}).items():
        m = a2m.get(int(area))
        if not m:
            continue
        for p in seq(pts):
            p = seq(p)
            if len(p) >= 2 and isinstance(p[0], (int, float)) and p[0] >= 0 and p[1] >= 0:
                out.setdefault(m, []).append((round(p[0], 2), round(p[1], 2)))
    return out


def pack(pts):
    s = []
    for x, y in pts:
        a, b = min(4095, int(x / 100 * 4096)), min(4095, int(y / 100 * 4096))
        s.append(B64[a // 64] + B64[a % 64] + B64[b // 64] + B64[b % 64])
    return "".join(s)


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def num(v):
    return ("%.2f" % v).rstrip("0").rstrip(".")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--questiedb", required=True)
    args = ap.parse_args()
    quests, npcs, objects, items, a2m = load(args.questiedb)
    L = ["-- Generated by tools/guidance_data.py from QuestieDB's Forever data; don't edit.",
         "-- Reference facts for the in-play guidance features. See THIRD_PARTY_NOTICES.txt.",
         "local G=AetherGuide.GuidanceData or {};AetherGuide.GuidanceData=G"]

    # Mailboxes.
    mail = {}
    for o in objects.values():
        if o.get(OK["name"]) == "Mailbox":
            for m, pts in points(o.get(OK["spawns"]), a2m).items():
                mail.setdefault(m, set()).update(pts)
    L.append("G.mailboxes={")
    for m in sorted(mail):
        L.append(" [%d]={%s}," % (m, ",".join("%s,%s" % (num(x), num(y)) for x, y in sorted(mail[m]))))
    L.append("}")

    # Zone levels from the levels of the quests given in each zone.
    lv = {}
    for qd in quests.values():
        z, l = qd.get(QK["zoneOrSort"]), qd.get(QK["questLevel"])
        if any(qd.get(QK[k]) for k in ("requiredClasses", "requiredSkill", "requiredMinRep", "specialFlags")):
            continue
        if isinstance(z, int) and z > 0 and isinstance(l, int) and 0 < l <= 63 and a2m.get(z):
            lv.setdefault(a2m[z], []).append(l)
    L.append("G.zoneLevels={")
    for m in sorted(lv):
        ls = sorted(lv[m])
        n = len(ls)
        if n < 5:
            continue
        k = max(1, int(round(n * 0.8)))
        i = min(range(n - k + 1), key=lambda j: (ls[j + k - 1] - ls[j], j))
        lo, hi = ls[i], ls[i + k - 1]
        if hi - lo > 25:
            continue
        L.append(" [%d]={%d,%d,%d}," % (m, lo, hi, len(ls)))
    L.append("}")

    # Creatures for each quest: kill objectives, kill credit, and who drops its items.
    L.append("G.questMobs={")
    for qid in sorted(quests):
        obj = quests[qid].get(QK["objectives"]) or {}
        ids = []
        for o in seq(obj.get(1)):
            o = seq(o)
            if o and isinstance(o[0], int):
                ids.append(o[0])
        for o in seq(obj.get(5)):
            o = seq(o)
            if o:
                ids.extend(i for i in seq(o[0]) if isinstance(i, int))
                if len(o) > 1 and isinstance(o[1], int):
                    ids.append(o[1])
        for o in seq(obj.get(3)):
            o = seq(o)
            if o and isinstance(o[0], int):
                drops = [d for d in seq((items.get(o[0]) or {}).get(IK["npcDrops"])) if isinstance(d, int)]
                if 0 < len(drops) <= 8:
                    ids.extend(drops)
        ids = sorted(set(i for i in ids if i in npcs and npcs[i].get(NK["spawns"])))
        if ids:
            L.append(" [%d]={%s}," % (qid, ",".join(map(str, ids))))
    L.append("}")

    # Escort quests.
    esc = []
    for qid, qd in quests.items():
        text = " ".join(t for t in seq(qd.get(QK["objectivesText"])) if isinstance(t, str))
        flagged = (qd.get(QK["questFlags"]) or 0) & 2
        if (ESCORT.search(text) or (flagged and ESCORT_FLAGGED.search(text))) and not NOT_ESCORT.search(text):
            esc.append(qid)
    L.append("G.escorts={%s}" % ",".join("[%d]=true" % q for q in sorted(esc)))

    # Quest givers and takers who walk a path (at least ~1.5% of the map across).
    L.append("G.wanderers={")
    for nid in sorted(npcs):
        n = npcs[nid]
        if not (n.get(NK["questStarts"]) or n.get(NK["questEnds"])) or not n.get(NK["waypoints"]):
            continue
        spawn = points(n.get(NK["spawns"]), a2m)
        for area, paths in n[NK["waypoints"]].items():
            m = a2m.get(int(area))
            if not m or m not in spawn:
                continue
            pts = []
            for p in seq(paths):
                for xy in seq(p):
                    xy = seq(xy)
                    if len(xy) >= 2 and xy[0] >= 0 and xy[1] >= 0:
                        pts.append((xy[0], xy[1]))
            if len(pts) < 2:
                continue
            xs, ys = [p[0] for p in pts], [p[1] for p in pts]
            if max(max(xs) - min(xs), max(ys) - min(ys)) < 1.5:
                continue
            step = max(1, len(pts) // 40)
            pts = pts[::step]
            wx, wy = spawn[m][0]
            quests = sorted(set(q for q in seq(n.get(NK["questStarts"])) + seq(n.get(NK["questEnds"])) if isinstance(q, int)))
            L.append(" [%d]={%d,%s,%s,{%s},%s,{%s}}," % (nid, m, num(wx), num(wy),
                                                 ",".join("%s,%s" % (num(x), num(y)) for x, y in pts),
                                                 lua_str(n.get(NK["name"]) or ""), ",".join(map(str, quests))))
            break
    L.append("}")

    # Herb and ore nodes.
    gather = {}
    for o in objects.values():
        name = o.get(OK["name"]) or ""
        kind = "herb" if name in HERBS else ("ore" if ORE.match(name) else None)
        if not kind:
            continue
        for m, pts in points(o.get(OK["spawns"]), a2m).items():
            gather.setdefault(m, {}).setdefault((name, kind), set()).update(pts)
    L.append("G.gather={")
    for m in sorted(gather):
        parts = ["[%s]={%s,%s}" % (lua_str(n), lua_str(k), lua_str(pack(sorted(p))))
                 for (n, k), p in sorted(gather[m].items())]
        L.append(" [%d]={%s}," % (m, ",".join(parts)))
    L.append("}")
    OUT.write_text("\n".join(L) + "\n", encoding="utf-8")
    print("wrote", OUT, "mail maps", len(mail), "zones", len(lv), "escorts", len(esc), "gather maps", len(gather))


if __name__ == "__main__":
    main()
