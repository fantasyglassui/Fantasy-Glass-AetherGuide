# Data sources

Made by `python3 tools/data_sources.py`; don't edit by hand. Where every piece of
outside data in AetherGuide comes from, the version it was made from and its licence.
The engine's own code is MIT (LICENSE); the data folders with a LICENSE-GPL-3.txt are
GPL-3.0 and carry a THIRD_PARTY_NOTICES.txt. Older notes: docs/dev6/DATA-SOURCES.md.

## Sources

| Source | Upstream file | Version | Licence |
| --- | --- | --- | --- |
| [QuestieDB](https://github.com/Questie/QuestieDB) | data/Forever/ (foreverNpcDB.lua and the Forever quest and object data) | foreverNpcDB.lua blob 7940d463751b2e0ecffed4f63a7f75c807140e1e; later rebuilds not pinned | Used with the Questie team's permission (campaign notice); check upstream before reuse |
| [forever-xp](https://github.com/Jweyant/forever-xp) | gamedata/quests.json | blob 1fcb6684dd1cecfea439a421f5537f0a0c4de5b9 | Used with permission |
| [MacQuest](https://github.com/Methodologist/MacQuest) | SpeedLevel/Data/TerrainHi.lua | blob 8bb2cb2a5fc7d09a3e0cffb70d310212e43aa8d8 | GPL-3.0 |
| [forever-quests](https://github.com/tyler3497/forever-quests) | data/zones.json | blob 310aaebe7cb1ff4e8dca9b76ffe7ef08300824fc | GPL-3.0 |
| [OpenMap](https://github.com/openmap-world/openmap) | OpenMap/Data/Forever (FlightData.lua, Places.lua) | FlightData.lua blob 4562d9fed2eba128c1c9f10467a795cc6339dcf2; Places.lua blob 1891d4d7a6ae585625d9c3e9e08040f0175a311b; client build 1.60.1.70245 | Used with permission |
| [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) | Forever contributor database | Not pinned (campaign repo tools/packs) | MIT |
| WoW: Forever game data | Quest names and levels from the game | The client build the campaign tools ran against | Game data, names only |
| Published item records for Forever's new dungeons | Per-dungeon list in DevelopmentChecks/SOURCES.md (not in this repo) | Not pinned | Used with permission |
| Polestar / Leffe navigation maps (DEV14 Kalimdor pack) | Navigation maps, format 5, 2026-11-16, supplied with DEV14; only map coverage and AetherGuide's own candidate coordinates kept | Format 5, 2026-11-16 | Used with permission |
| AetherGuide (own work) | Made by AetherGuide's own tools from its guides and the data above | This repository | MIT (LICENSE) |

## Data files

144 files. Modules/ files are built from the AetherGuide_* folders (tools/build_modules.py).

| File | Sources | Shipped under | Notice |
| --- | --- | --- | --- |
| AdaptiveCatalog.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Check.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Battlegrounds.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Alt.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Campaign.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Dungeon.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Duo.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Gather.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Group.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Hardcore.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Hardcoreduo.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Healer.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Nogrind.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Pvp.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Quiet.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Runs.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Campaign_Speed.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_DungeonsAndClasses.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Endgame.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Explorer.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_ForeverExtras.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Gold.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_MountsPets.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Professions.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_Treasure.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Content/Modules/AetherGuide_WorldEvents.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Experimental/alliance-beam.lua | forever-xp, MacQuest | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Experimental/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Experimental/alliance-xp.lua | forever-xp, MacQuest | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Experimental/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Experimental/horde-beam.lua | forever-xp, MacQuest | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Experimental/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Experimental/horde-xp.lua | forever-xp, MacQuest | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Experimental/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Guidance/Data.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Guidance/THIRD_PARTY_NOTICES.txt |
| AetherGuide_NPC/Data.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_NPC/THIRD_PARTY_NOTICES.txt |
| AetherGuide_QuestFacts/Data.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_QuestFacts/THIRD_PARTY_NOTICES.txt |
| AetherGuide_QuestNames/QuestNames.lua | QuestieDB, WoW: Forever game data | MIT (engine LICENSE) | - |
| AetherGuide_Rewards/GuideRewardIndex.lua | forever-xp | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Rewards/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Rewards/RewardCandidates.lua | forever-xp | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Rewards/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Risk/Data.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Risk/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Risk/Patrols.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Risk/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Services/Data.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Services/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Starter/Alliance_DunMorogh.lua | QuestieDB | MIT (engine LICENSE) | - |
| AetherGuide_Starter/Alliance_Elwynn.lua | QuestieDB | MIT (engine LICENSE) | - |
| AetherGuide_Starter/Alliance_Teldrassil.lua | QuestieDB | MIT (engine LICENSE) | - |
| AetherGuide_Starter/GuideChecks.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| AetherGuide_Starter/Horde_Durotar.lua | QuestieDB | MIT (engine LICENSE) | - |
| AetherGuide_Starter/Horde_Mulgore.lua | QuestieDB | MIT (engine LICENSE) | - |
| AetherGuide_Starter/Horde_Tirisfal.lua | QuestieDB | MIT (engine LICENSE) | - |
| AetherGuide_Starter/Journey_Skyborne.lua | AllTheThings | MIT (engine LICENSE) | - |
| AetherGuide_Starter/Skyborne_ZephrasIsle.lua | AllTheThings | MIT (engine LICENSE) | - |
| AetherGuide_Terrain01/Gates.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain01/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain01/Map1411.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain01/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain01/Map1412.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain01/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain01/Map1413.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain01/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain01/Map1416.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain01/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain01/Map1417.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain01/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain01/Map1418.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain01/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain02/Gates.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain02/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain02/Map1419.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain02/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain02/Map1420.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain02/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain02/Map1421.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain02/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain02/Map1422.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain02/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain02/Map1423.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain02/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain02/Map1424.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain02/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain03/Gates.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain03/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain03/Map1425.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain03/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain03/Map1426.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain03/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain03/Map1427.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain03/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain03/Map1428.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain03/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain03/Map1429.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain03/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain03/Map1430.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain03/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain04/Gates.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain04/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain04/Map1431.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain04/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain04/Map1432.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain04/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain04/Map1433.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain04/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain04/Map1434.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain04/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain04/Map1435.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain04/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain04/Map1436.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain04/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain05/Gates.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain05/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain05/Map1437.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain05/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain05/Map1438.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain05/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain05/Map1439.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain05/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain05/Map1440.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain05/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain05/Map1441.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain05/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain05/Map1442.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain05/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain06/Gates.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain06/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain06/Map1443.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain06/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain06/Map1444.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain06/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain06/Map1445.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain06/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain06/Map1446.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain06/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain06/Map1447.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain06/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain06/Map1448.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain06/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain07/Gates.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain07/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain07/Map1449.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain07/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain07/Map1450.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain07/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain07/Map1451.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain07/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain07/Map1452.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain07/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain07/Map1453.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain07/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain07/Map1454.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain07/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain08/Gates.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain08/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain08/Map1456.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain08/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain08/Map1457.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain08/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain08/Map2482.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain08/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain08/Map2521.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain08/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Terrain08/Map2548.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Terrain08/THIRD_PARTY_NOTICES.txt |
| AetherGuide_TerrainEvidence/Evidence.lua | AetherGuide (own work), MacQuest, Polestar / Leffe navigation maps (DEV14 Kalimdor pack) | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_TerrainEvidence/THIRD_PARTY_NOTICES.txt |
| AetherGuide_Transport/Data.lua | OpenMap | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_Transport/THIRD_PARTY_NOTICES.txt |
| AetherGuide_VendorItems/Data.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | AetherGuide_VendorItems/THIRD_PARTY_NOTICES.txt |
| CampaignEligibility.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| CampaignEvidence.lua | AllTheThings, AetherGuide (own work) | MIT (engine LICENSE) | - |
| CampaignReadiness.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| CampaignSources.lua | AllTheThings | MIT (engine LICENSE) | - |
| CommunityLibrary.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| DungeonLoot.lua | Published item records for Forever's new dungeons | MIT (engine LICENSE) | - |
| GuideGatheringMetrics.lua | AetherGuide (own work), MacQuest | MIT (engine LICENSE) | - |
| GuideMapDimensions.lua | MacQuest | MIT (engine LICENSE) | - |
| GuidePointReference.lua | forever-xp, QuestieDB | MIT (engine LICENSE) | - |
| GuideReference.lua | forever-xp | MIT (engine LICENSE) | - |
| GuideReferenceForever.lua | AllTheThings, QuestieDB | MIT (engine LICENSE) | - |
| GuideRouteMetrics.lua | AetherGuide (own work), MacQuest | MIT (engine LICENSE) | - |
| Modules/AetherGuide_Experimental.lua | forever-xp, MacQuest | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Experimental/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Guidance.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Guidance/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_NPC.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_NPC/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_QuestFacts.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_QuestFacts/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_QuestNames.lua | QuestieDB, WoW: Forever game data | MIT (engine LICENSE) | - |
| Modules/AetherGuide_Rewards.lua | forever-xp | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Rewards/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Risk.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Risk/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Services.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Services/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Starter.lua | QuestieDB, AetherGuide (own work), AllTheThings | MIT (engine LICENSE) | - |
| Modules/AetherGuide_Terrain01.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Terrain01/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Terrain02.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Terrain02/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Terrain03.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Terrain03/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Terrain04.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Terrain04/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Terrain05.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Terrain05/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Terrain06.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Terrain06/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Terrain07.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Terrain07/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Terrain08.lua | MacQuest, forever-quests | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Terrain08/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_TerrainEvidence.lua | AetherGuide (own work), MacQuest, Polestar / Leffe navigation maps (DEV14 Kalimdor pack) | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_TerrainEvidence/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_Transport.lua | OpenMap | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_Transport/THIRD_PARTY_NOTICES.txt |
| Modules/AetherGuide_VendorItems.lua | QuestieDB | GPL-3.0 (LICENSE-GPL-3.txt) | Modules/AetherGuide_VendorItems/THIRD_PARTY_NOTICES.txt |
| ReferenceManifest.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| SavedShapes.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| StudioDesk.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| TranslationCounts.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
| TripCraft.lua | AetherGuide (own work) | MIT (engine LICENSE) | - |
