# Fantasy Glass: AetherGuide

[![AetherGuide: the questing guide for WoW: Forever, level 1 to 60. Visit the website.](media/banner.png)](https://aetherguide.fantasyglassui.com/)

> A translucent glass questing and leveling guide for WoW: Forever. Free step-by-step routes for every starting zone, including Zephras Isle.

**Fantasy Glass: AetherGuide** is a questing and leveling guide for World of Warcraft: Forever, built to match the Fantasy Glass UI look.

## Free Starter Routes (Levels 1–12)

Step-by-step routes for every race, including the class quests for your class along the way:

- **Zephras Isle** (Skyborne)
- **Elwynn Forest**
- **Dun Morogh**
- **Teldrassil**
- **Durotar**
- **Mulgore**
- **Tirisfal Glades**

## Features

- Step-by-step tracker with a direction arrow, distance and live quest objectives
- Automatic waypoints and numbered map pins for upcoming steps
- Auto-accept and auto-turn-in for the current step's quests (hold **Shift** to pause)
- Picks the best quest reward for your class when there's a choice (turn off in settings or with `/ag rewards`)
- Saves your progress on every guide, per character
- Suggests the right route when you enter a new zone
- Upcoming-steps drawer, **Skip** button, and reminders for quest items and your Hearthstone
- Glass theme settings: opacity, scale, border tint, compact mode and layout profiles
- Syncs with Fantasy Glass UI's theme automatically
- Route recorder and `AG1:` import/export for sharing your own routes

## Commands

| Command | What it does |
|---|---|
| `/ag` | Show or hide the tracker |
| `/ag config` | Open the settings window |
| `/ag import` | Import an `AG1:` route string |
| `/ag export` | Export the active route |
| `/ag skip` | Skip the current step |
| `/ag lock` | Lock or unlock the tracker position |
| `/ag inspect` | Open the step inspector |
| `/ag validate` | Check all loaded routes for problems |
| `/ag auto` | Toggle auto-accept and auto-turn-in |
| `/ag rewards` | Toggle automatic quest reward picks |
| `/ag reset` | Reset the tracker and minimap button positions |
| `/ag rec start [title]` | Start recording a route |
| `/ag rec stop` | Stop recording |
| `/ag rec load` | Load and save the recorded route |
| `/ag help` | Every command, by topic (`/ag help <topic>`, `/ag help all`) |
| `/ag rewards plan` | The reward plan for the rest of your route |

---

*AetherGuide is not affiliated with or endorsed by Blizzard Entertainment.*

## Writing routes

A route is a table passed to `AetherGuide:RegisterGuide`. Each step has an `action`, a map ID and coordinates (`zoneMapId`, `x`, `y`), and an optional `note`.

| Action | Finishes when | Extra fields |
|---|---|---|
| `ACCEPT` | the quest is in your log | `questId` |
| `COMPLETE` | the quest's objectives are done, or with `objective = "Okra"`, just the objective with that name | `questId`, optional `objective` |
| `TURNIN` | the quest is turned in | `questId`, optional `reward` or `rewardByClass` |
| `TRAVEL` | you're within `radius` yards of the spot (default 25) | optional `radius` |
| `FLY` | you open a flight master's map (learns the flight path) | |
| `HEARTH` | you bind (`hearth = "SET"`) or use your Hearthstone | optional `hearth` |
| `TRAIN` | you close a trainer window | |
| `GRIND` | you reach `level` | `level` |
| `BUY` | you have `count` of `itemId` in your bags | `itemId`, optional `count` |

Any step can be limited to some characters with `class`, `race` or `faction`, each a single value or a list: `class = "WARLOCK"`, `race = { "Orc", "Troll" }`. Class names are `WARRIOR`, `PALADIN`, `HUNTER`, `ROGUE`, `PRIEST`, `SHAMAN`, `MAGE`, `WARLOCK`, `DRUID`; races use the game's file names (`Human`, `NightElf`, `Scourge` and so on). Steps that don't apply are skipped automatically.

`rewardByClass = { WARRIOR = 2, MAGE = 1, DEFAULT = 3 }` sets the quest reward when there's a choice. Without it, the engine scores each choice from its stats for the player's class (skipping armor and weapons the class can't use) and takes the best, or the most valuable if none has useful stats. Players can turn that off.

Mark a step you haven't checked in game with `placeholder = true`; `/ag validate` lists them.

## Help and community

Ask questions, report bugs (`/ag bug` copies a report) and suggest ideas on [our Discord](https://discord.gg/qeSMwQWyPR), shared with Fantasy Glass UI and Warcrest.

## Thanks

Thanks to the [Questie](https://github.com/Questie/Questie) team: the routes are planned with facts from their quest database, used with their permission. Questie's name and logo are theirs, and AetherGuide isn't made or endorsed by the Questie team.

The Zephras Isle starter route is built from facts in [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings)' Forever database (MIT licence): Zephras Isle isn't in QuestieDB yet.

## Development

```
AetherGuide.toc + *.lua      ← engine (the AetherGuide add-on)
AetherGuide_Starter/         ← free starter routes (a separate add-on)
.pkgmeta                     ← packager layout
.github/workflows/           ← checks and release
tests/                       ← syntax/TOC checks and engine tests
site/                        ← the website (GitHub Pages)
worker/                      ← the campaign download service; setup guide in worker/README.md
```

Every push and pull request runs `tests/check.sh`, which compiles each Lua file and makes sure each TOC lists files that exist and every Lua file is listed in a TOC, and `tests/engine_test.lua`, which tests the step logic against a stand-in WoW API. Run them locally with `bash tests/check.sh` and `lua5.1 tests/engine_test.lua`.

### Releasing

1. Update `CHANGELOG.md`.
2. Push a tag, e.g. `git tag v1.15.0 && git push origin v1.15.0`.
3. The release workflow builds `AetherGuide` and `AetherGuide_Starter`, attaches the zip to a GitHub release and uploads it to CurseForge (project 1839545). It needs a `CF_API_KEY` repository secret.
