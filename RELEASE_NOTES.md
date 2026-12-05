# AetherGuide 3.6.0

### Added
* Dungeon walkthroughs follow bosses by the game's own encounter IDs, so a kill counts even if you're on another guide. Forever's eight new dungeons have boss lists, and there's a new walkthrough for The Hall of Thanes.
* `/ag dungeonroute`: a floor diagram for the dungeon you're in, with previous and next floors, your current area and landmarks.
* Dungeon loot: each boss shows its listed drops, what you've seen drop from it, and what the game reports for the fight.
* Crafting guides from 1 to 300 for Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking and Tailoring, each step saying what to make and what each craft uses. Cooking 1-300 with fish recipes, and longer First Aid guides.
* `/ag routeverify pass` or `/ag routeverify fail <note>`: mark whether the step you're on works.

### Fixed
* 85 boss IDs were wrong, so some bosses didn't tick off when killed. All 221 are checked against the game's encounter list.
* Coming back from a walkthrough reloads your route if it wasn't loaded, and keeps your place if it can't load yet.
* Old-style profession windows: learned recipes are recognized, and `/ag saverecipes` keeps each recipe's reagents.
* The quest-hub focus check uses far less time each frame.
* If your free AetherGuide is older than 3.6, the paid content now tells you to update it.
* All new text is in all nine languages.
