# AetherGuide Route Studio V4 — Forever reference-data integration

This cumulative private development build retains the original DEV3 playable AddOns and all original 112 recipes. V4 changes live in Development/AetherGuide-RouteStudio. Corrected and optimized Lua files are **DRAFTS**, outside the game TOCs. Do not copy all of v4-results into AddOns. You can review the 21 proposed edits in corrections.tsv, then manually merge only the changed files from manual-merge-overlay-DRAFT; back up your live installation first. Original archives are unchanged.

## Results
- All eight uploaded data files passed the exact SHA-256 values from the prior audit. The uploaded terrain snapshot was decoded into 47 graphs with 463,980 regions and 2,377,612 reciprocal directed links; 143 source-side map-gate lists are preserved, but not paired across maps. Water regions are excluded from walking queries. Links are coarse region connectivity, not collision-checked paths. No absolute heights or safe Hardcore corridors can be recovered from the compressed reference.
- All 7 below-reference level requirements raised; 14 explicit NPC waypoint discrepancies adjusted. The post-audit finds 0 below-reference minimums, 254 remaining static coordinate discrepancies, 52 faction review findings and 3,609 pending server waypoints. Remaining prerequisite and faction conflicts are not automatically changed because the quest source has flattened prerequisite semantics and incomplete restrictions. The corrections are reference-backed, not independently confirmed in a game client.
- 10,119 NPC records, 1,528 service candidates; 1,039 can be placed unambiguously on a dry terrain region. 2,317 quests have objective risk review records; 413 have one or more named NPC associations. 46 have elite candidates. This is not an exhaustive combat-risk database. No automatic promotion to reviewed or low-risk; the Hardcore gate remains unchanged.
- Transport source: OpenMap client-derived Forever tables (build 1.60.1.70245). 69 flight nodes, 290 directed flight legs, 25 boat/zeppelin/airship legs. 59 nodes have at least one faction-compatible nearby NPC candidate within 100 yards; 4 flight edges need special access review. Projection records were compared to the remotely inspected source with FNV-1a checksums (all matched; this is a transcription check, not cryptographic integrity of raw local Lua). No actual flight availability, timing, unlock state, ship schedule or dock access has been measured.
- Four earlier 1–60 reference drafts were updated using 1,272 turn-in waypoint changes across four drafts (323 per Alliance draft, 313 per Horde draft), with 7 conservative local batch reorderings in XP strategies. Changes preserve turn-in order, quest selection, stable step IDs and known prerequisite ordering. comparison.json reports actual terrain region-distance estimates, not live time. Starting XP model, race/quest exclusions and event availability remain unverified; these drafts are not recommended playable leveling routes. Same-map region distance is used when possible; unknown travel is modeled as 300 seconds, assumed walk speed 7 yards/s, quest duration 180 seconds. Zero real travel observations were supplied. The source-only network is not treated as reviewed transport.
- 81 Python tests, 33 engine regressions, 88 Lua syntax checks; all 112 corrected staging guides passed native route validation and AG2 round trip; all four optimized drafts passed native schema and AG2 tests. These tests ran offline on Linux with simulated game APIs. Windows UTF-8 fixes are included but no Windows client run was performed here.

## Windows setup and using the results

Open PowerShell in Development\AetherGuide-RouteStudio. Python 3.10+ with Tkinter is required for the editor. Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Test-RouteStudio.ps1
```

The previous Windows encoding problem is corrected with explicit UTF-8 and a scoped PYTHONUTF8 setting. You do not need to download your local-data files again. Extract your existing local-data.zip into this Route Studio directory if you wish to reproduce the build. A fresh output directory is required:

```powershell
py -3 forever_v4.py --data .\local-data --audit .\v4-audit-inputs --recipes .\recipes\dev3-routes.json --out .\v4-rebuild
```

The optional SciPy accelerator makes terrain scoring faster (`py -3 -m pip install scipy`); the standard-library A* fallback remains available. Existing results are in v4-results. You can query region connectivity and nearby candidate vendors without rebuilding:

```powershell
py -3 terrain_route.py --terrain .\v4-results\terrain --map 1436 --from 56.33 47.52 --to 56.55 52.64
py -3 reference_advice.py --world .\v4-results\reference-world.json --terrain .\v4-results\terrain --quest 12 --map 1436 --x 56.3 --y 47.5 --kind vendor --faction Alliance
py -3 reference_advice.py --world .\v4-results\reference-world.json --terrain .\v4-results\terrain --flight-from 2 --flight-to 4 --known 2 4 --faction Alliance
```

Open v4-results/corrected-recipes-DRAFT.json or v4-results/optimized-drafts.json through RouteStudio.bat. The latter includes four alternative complete-range draft guides; do not add them to a game TOC until reviewed. Terrain region representative points are for development inspection, not collision-checked waypoints. Do not use this data as a guarantee of Hardcore safety.

## Collect actual travel measurements (still required)

The merged DEV3 AddOns already contains the passive Calibration.lua module. Use a normal (non-Hardcore) character. Start `/agcal start`. At the beginning of a walk use `/agcal mark travel-start walk`; when you reach the destination use `/agcal mark travel-end walk`. For flight use `flight` in both commands, and for ships use `ship`, `zeppelin` or `airship` consistently. Include waiting time if you want to model it, and avoid unrelated pauses. Play normally. At the end, `/agcal stop`, then `/reload`. Sessions must be complete, at least 60 seconds, and match the expected XP curve. Close the game before copying the SavedVariables file. Back up your files first.

From Route Studio PowerShell, replace the example path with your actual AetherGuide.lua SavedVariables path:

```powershell
py -3 travel_observations.py --savedvariables "C:\YOUR-WOW\WTF\Account\YOUR-ACCOUNT\SavedVariables\AetherGuide.lua" --out .\my-observations
```

This writes travel-observations.json and calibration-report.json. Review both for private information before sharing. The latter includes weighted measured XP/hour when valid sessions exist. Build-specific, directed, exactly matching endpoint travel observations can replace modeled times; observations with mixed travel modes for the same pair are excluded. Supply the recorded build string (replace BUILD) and a new output directory:

```powershell
py -3 forever_v4.py --data .\local-data --audit .\v4-audit-inputs --recipes .\recipes\dev3-routes.json --out .\v4-calibrated --observations .\my-observations\travel-observations.json --client-build BUILD
```

The pipeline does not assume a live observation is proof that any future route is safe. Use `/ag verifyquest` and `/ag verifyquest export` at quest stages for live waypoint data. Absolute terrain elevation, collision objects, bridge interiors, complete map-crossing links, ship waits, and live service availability remain separate review tasks.

## Source provenance and licensing

- Forever XP quest reference: https://github.com/Jweyant/forever-xp/blob/main/gamedata/quests.json, blob `1fcb6684dd1cecfea439a421f5537f0a0c4de5b9` (user supplied exact snapshot).
- QuestieDB Forever NPC reference: https://github.com/Questie/QuestieDB/blob/master/data/Forever/foreverNpcDB.lua, blob `7940d463751b2e0ecffed4f63a7f75c807140e1e` (user supplied exact snapshot).
- MacQuest terrain format: https://github.com/Methodologist/MacQuest/blob/main/tools/terrain_extract.py, blob `ba5213986e8dba2343e8a849b94d0e654a6dee70`; terrain data blob `8bb2cb2a5fc7d09a3e0cffb70d310212e43aa8d8`, user supplied. Graph conversion code is new, using the documented format. No raw game assets included.
- OpenMap flight and transport references: https://github.com/openmap-world/openmap/tree/main/OpenMap/Data/Forever, FlightData.lua blob `4562d9fed2eba128c1c9f10467a795cc6339dcf2`, Places.lua blob `1891d4d7a6ae585625d9c3e9e08040f0175a311b`. Data projection includes factual endpoint topology and numeric values, not original code or flight polylines. See transport-projection-verification.json.

The archive is for your private development use. Verify all upstream licensing and attribution requirements before redistributing any derived world data, routes or generated assets. No original raw database snapshots are bundled; use your local-data.zip.
