"""Build AetherGuide_Risk/Patrols.lua: elite monsters that patrol, from QuestieDB.

QuestieDB's Forever NPC data lists a patrol path ("waypoints") for some NPCs.
This keeps the elite ones (rank 1 elite, 2 rare elite, 3 boss) on zones the
conversion maps to a uiMap, with their level, which faction they're friendly
to, and their path cut down to at most 16 points (map %, one decimal).

    python3 tools/patrol_data.py --questiedb /home/claude/qdb
"""
import argparse, json, pathlib, subprocess, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "AetherGuide_Risk" / "Patrols.lua"
KEEP_RANKS = {1, 2, 3}
MAX_POINTS = 16

DUMP = r'''
QuestieLoader = { ImportModule = function() return QuestieDB end }
QuestieDB = {}
dofile(arg[1])
local data = QuestieDB.npcData
if type(data) == "string" then data = assert(loadstring(data))() end
local function esc(s) return (tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"')) end
for id, n in pairs(data) do
  local wp = n[8]
  if type(wp) == "table" and KEEP[n[6] or 0] then
    local zones = {}
    for zone, paths in pairs(wp) do
      local ps = {}
      for _, path in ipairs(paths) do
        local pts = {}
        for _, p in ipairs(path) do pts[#pts + 1] = "[" .. p[1] .. "," .. p[2] .. "]" end
        ps[#ps + 1] = "[" .. table.concat(pts, ",") .. "]"
      end
      zones[#zones + 1] = '"' .. zone .. '":[' .. table.concat(ps, ",") .. "]"
    end
    print(('{"id":%d,"name":"%s","min":%d,"max":%d,"rank":%d,"friendly":"%s","zones":{%s}}'):format(
      id, esc(n[1]), n[4] or 0, n[5] or 0, n[6] or 0, esc(n[13] or ""), table.concat(zones, ",")))
  end
end
'''

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--questiedb", required=True)
    a = ap.parse_args()
    q = pathlib.Path(a.questiedb)
    conv = json.loads((q / "data/Forever/conversion.json").read_text())
    area_to_map = {t["area_id"]: t["ui_map_id"] for t in conv["geometry"]["transforms"]}
    with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False) as f:
        f.write("KEEP = {" + ",".join(f"[{r}]=true" for r in KEEP_RANKS) + "}\n" + DUMP)
        script = f.name
    out = subprocess.run(["lua5.1", script, str(q / "data/Forever/foreverNpcDB.lua")], capture_output=True, text=True, check=True).stdout
    rows = []
    for line in out.splitlines():
        n = json.loads(line)
        pts = []
        for zone, paths in n["zones"].items():
            mid = area_to_map.get(int(zone))
            if not mid:
                continue
            for path in paths:
                for x, y in path:
                    pts.append((mid, x, y))
        if not pts:
            continue
        step = max(1, -(-len(pts) // MAX_POINTS))
        pts = pts[::step][:MAX_POINTS]
        path = ";".join(f"{m},{x:.1f},{y:.1f}" for m, x, y in pts)
        rows.append((n["id"], n["name"], n["min"], n["max"], n["rank"], n["friendly"], path))
    rows.sort()
    lines = ["-- AetherGuide_Risk/Patrols.lua: built by tools/patrol_data.py from QuestieDB (don't edit).",
             "-- Elite monsters with a patrol path: name, levels, rank (1 elite, 2 rare elite, 3 boss),",
             "-- the faction they're friendly to, and points along the path (uiMap, x, y in %).",
             "local R=AetherGuide.ReferenceWorld", "R.patrols={}"]
    for i, name, lo, hi, rank, fr, path in rows:
        nm = name.replace("\\", "\\\\").replace('"', '\\"')
        lines.append(f'R.patrols[{i}]={{name="{nm}",minLevel={lo},maxLevel={hi},rank={rank},friendly="{fr}",path="{path}"}}')
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(rows)} patrols written to {OUT.relative_to(ROOT)}")

if __name__ == "__main__":
    main()
