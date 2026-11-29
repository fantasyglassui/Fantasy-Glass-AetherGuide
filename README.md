# Fantasy Glass: AetherGuide

> A translucent glass questing and leveling guide for WoW: Forever. Free step-by-step routes for every starting zone, including Zephras Isle.

**Fantasy Glass: AetherGuide** is a questing and leveling guide for World of Warcraft: Forever, built to match the Fantasy Glass UI look.

## Free Starter Routes (Levels 1–12)

Step-by-step routes for every race:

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
| `/ag config` | Open glass theme settings |
| `/ag import` | Import an `AG1:` route string |
| `/ag export` | Export the active route |
| `/ag skip` | Skip the current step |
| `/ag lock` | Lock or unlock the tracker position |
| `/ag inspect` | Open the step inspector |
| `/ag validate` | Check all loaded routes for problems |
| `/ag auto` | Toggle auto-accept and auto-turn-in |
| `/ag reset` | Reset the tracker and minimap button positions |
| `/ag rec start [title]` | Start recording a route |
| `/ag rec stop` | Stop recording |
| `/ag rec load` | Load and save the recorded route |

---

*AetherGuide is not affiliated with or endorsed by Blizzard Entertainment.*

## Development

```
AetherGuide.toc + *.lua      ← engine (the AetherGuide add-on)
AetherGuide_Starter/         ← free starter routes (a separate add-on)
.pkgmeta                     ← packager layout
.github/workflows/           ← checks and release
tests/check.sh               ← syntax and TOC checks
```

Every push and pull request runs `tests/check.sh`, which compiles each Lua file and makes sure each TOC lists files that exist and every Lua file is listed in a TOC.

### Releasing

1. Update `CHANGELOG.md`.
2. Push a tag, e.g. `git tag v1.15.0 && git push origin v1.15.0`.
3. The release workflow builds `AetherGuide` and `AetherGuide_Starter`, attaches the zip to a GitHub release and uploads it to CurseForge (project 1839545). It needs a `CF_API_KEY` repository secret.
