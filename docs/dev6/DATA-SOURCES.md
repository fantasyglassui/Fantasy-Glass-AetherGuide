# DEV5 data provenance and distribution notes

This package was built from the user's Combined DEV4 archive and their uploaded local-data.zip. It converts the existing V4 reference projection into native Lua tables and packed strings; it does not execute downloaded source. The data are separate load-on-demand packs. All are reference-only, not live-reviewed. Original addon MIT license remains with the core; do not assume that license covers the third-party-derived data.

| Reference | Git blob ID | Use |
| --- | --- | --- |
| https://github.com/Questie/QuestieDB/blob/master/data/Forever/foreverNpcDB.lua | 7940d463751b2e0ecffed4f63a7f75c807140e1e | NPC classification, levels, mapped spawns, quest associations, service and risk records |
| https://github.com/Jweyant/forever-xp/blob/main/gamedata/quests.json | 1fcb6684dd1cecfea439a421f5537f0a0c4de5b9 | V4 route generation, quest verification, corrections |
| https://github.com/Methodologist/MacQuest/blob/main/SpeedLevel/Data/TerrainHi.lua | 8bb2cb2a5fc7d09a3e0cffb70d310212e43aa8d8 | Derived region masks, reciprocal connectivity, border candidate regions; no absolute heights |
| https://github.com/tyler3497/forever-quests/blob/main/data/zones.json | 310aaebe7cb1ff4e8dca9b76ffe7ef08300824fc | Zone mappings |
| https://github.com/openmap-world/openmap/tree/main/OpenMap/Data/Forever | FlightData.lua 4562d9fed2eba128c1c9f10467a795cc6339dcf2; Places.lua 1891d4d7a6ae585625d9c3e9e08040f0175a311b | Numeric transport projection from client build 1.60.1.70245; source projection verified in V4, not live timing |

The supplied V4 manifest describes QuestieDB-derived material, and MacQuest and forever-quests as GPL-3.0; see the included GPL-3 license text and upstream repositories. The exact licensing and redistribution permissions for each dataset and generated derivative should be confirmed with upstream maintainers before public distribution. DEV5 is supplied for private development and testing, not as a license clearance for publishing. The separate developer tools contain the data conversion script and reproducible input references. No upstream terrain extractor code or flight polylines are bundled in the runtime data packs.
