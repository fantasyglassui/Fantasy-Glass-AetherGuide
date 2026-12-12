# The AetherGuide guide format

A guide is a Lua table handed to `AetherGuide:RegisterGuide{ ... }` (in a route
pack) or to `AetherGuide.API.RegisterGuide(owner, guide)` (from another add-on;
see [API.md](API.md)). This page lists every field AetherGuide reads, and how to
check a guide in the game and outside it.

The format's version is `AetherGuide.ROUTE_SCHEMA_VERSION` (2). A route pack
checks it can run with `if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end`
at the top of each file.

## A small guide

```lua
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end

AetherGuide:RegisterGuide({
    id = "mypack_elwynn_1_6",          -- unique, stays the same between versions
    title = "Elwynn Forest (1-6)",
    category = "My guides",
    faction = "Alliance",
    minLevel = 1,
    maxLevel = 6,
    nextGuideId = "mypack_elwynn_6_10",
    steps = {
        { action = "ACCEPT", questId = 783, zoneMapId = 1429, x = 48.2, y = 42.1,
          note = "Accept A Threat Within from Deputy Willem." },
        { action = "TURNIN", questId = 783, zoneMapId = 1429, x = 48.9, y = 41.6,
          note = "Turn it in to Marshal McBride inside the abbey." },
        { action = "TRAVEL", zoneMapId = 1429, x = 42.1, y = 65.9, note = "Run to Goldshire." },
    },
})
```

## Checking a guide

- **Outside the game:** `lua5.1 tools/validate_guide.lua MyGuide.lua [more.lua ...]`
  (add `--errors-only` to leave out warnings and notes). It runs each file in a
  closed box (no files, no programs), collects every `RegisterGuide`, and prints
  each problem with its step. It exits with 0 when no guide has an error and 1
  when one has, so it fits a build script.
- **In the game:** `/ag extensions check <guide id>` (or the guide you're on), or
  `AetherGuide.API.ValidateGuide(guide)` from code. In the game the shared guide
  checks (a step with no place, a quest taken twice, a long walk back...) are
  added as warnings and notes.

Both use the same rules as AetherGuide's import and export, so a guide that has
no errors also loads, exports and shares.

- **Error**: the guide won't load, export or share. Every broken step is listed,
  not only the first.
- **Warning**: it loads, but something is likely wrong (an unknown class name, a
  step id used twice, a placeholder spot, a guide that names itself as next).
- **Note**: worth a look (a field AetherGuide doesn't read, which is often a
  typo; a quest step with no note; no level range).

## Working outside the game

An authoring tool outside the game (an editor, a generator, a spreadsheet
export) can round-trip a guide with the add-on through the share text, the one
line `/ag import` reads and `/ag studio publish` and the editor's Share give:

```
lua5.1 tools/validate_guide.lua --ag2 MyGuide.lua > routes.txt      # guide files to share text
lua5.1 tools/validate_guide.lua --from-ag2 routes.txt > MyGuide.lua # share text to guide files
```

`--ag2` prints one line of share text for each guide without an error (the
report goes to stderr). `--from-ag2` prints a guide file for each line of share
text. Nothing is lost on the way: every field, the steps' `stepId`s and every
number exactly, so a guide edited in the game and brought back gives the same
share text again. Keep `stepId` on your steps: a player following the guide
keeps their place when steps are added, removed or moved around them.

What ships in the add-on and what doesn't:

| In the add-on | Outside it (not shipped) |
|---|---|
| `/ag import`, the editor's Share, `/ag studio publish` (share text in and out) | `tools/validate_guide.lua` (checks, `--ag2`, `--from-ag2`) |
| `/ag studio` (checks, fixes, what changed, batch edits, before and after) | `tools/RouteStudio` (the route studio for Windows, Python) |
| `AetherGuide.API.ValidateGuide` and `RegisterGuide` | the campaign repository's data and studio tools |
| the community library list (`CommunityLibrary.lua`) | the community library website (`site-src/community`) |

## Guide fields

| Field | Kind | Meaning |
|---|---|---|
| `id` | text, required | Unique, at most 200 characters, no `|` or line breaks. Progress is saved under it, so keep it the same between versions. |
| `title` | text, required | What players see. |
| `steps` | list, required | The steps, in order (at least one, at most 20,000). |
| `faction` | `"Alliance"`, `"Horde"` or `"Both"` | Who it's for (default `"Both"`). |
| `category` | text | Where it's listed. The levelling categories (`"Starter Zones (Free)"`, `"Complete Campaign (12-60)"`, ...) can be picked by themselves; any other category is only followed on purpose. |
| `minLevel`, `maxLevel` | 1-255 | The level range. Without one the guide can't be suggested for a level. |
| `nextGuideId` | text | The guide that follows this one. |
| `kind` | text | `"walkthrough"` (a dungeon walkthrough), `"class"`, `"endgame"`, `"experimental"`... Side guides are never picked by themselves. |
| `pack`, `purpose`, `autoSelect` | text, text, true/false | Which pack it's from and what it's for; set by AetherGuide when left out. |
| `choices` | list | Route choices: `{ { group = "20-25", text = "Where to go at 20", options = { { id = "darkshore", text = "Darkshore" }, ... } } }`. The first option is the default. Steps pick one with `choice`. |
| `repeatable` | true/false | Content done again and again: it starts over from step 1 when finished. |
| `instanceId`, `mapIds`, `bosses`, `tips`, `entrance`, `wing`, `encounterRoster` | | Walkthroughs: the dungeon it's for, its bosses `{ name, npcId, encounterId, where }` and tips `{ text }`. |
| `summary`, `description`, `blurb`, `version`, `author` | text | Shown in the guide list. |
| `notes_deDE` (any locale) | map | Translated step notes: `{ [step number or noteKey] = "text" }`. |
| `protected` | true/false | A route that can't be edited or shared. |
| `x_...` | anything | Your own data: fields starting with `x_` are never flagged. |

Feature fields read by single features (`raidSize`, `eventTitle`, `rewards`,
`talentBuilds`, `advice`, `escapes`, `reputationFactionId`, `repQuests`,
`tameables`, `flips`, `worldBosses`, `dungeon`) belong to the packs that use them.

## Step fields

### What and where

| Field | Kind | Meaning |
|---|---|---|
| `action` | text, required, upper case | What to do (see Actions below). |
| `questId` | whole number | The quest. Required on `ACCEPT`, `COMPLETE`, `TURNIN`, `HANDIN` and `ATTUNE`. |
| `zoneMapId` | whole number | The game's map id (`C_Map`). Needed with `x` and `y`. |
| `x`, `y` | number | The spot as map percent, 0-100 (`x = 0.5` is half a percent). |
| `coordUnit` | `"percent"` or `"normalized"` | `"normalized"` gives `x` and `y` as 0-1. |
| `gameWaypoint` | true/false | On a quest step: follow the game's own quest marker. A quest step can leave out `x` and `y` with this. |
| `radius` | number | How close counts as "there", in yards. |

A step without a spot points nowhere rather than guessing: only quest steps
with `gameWaypoint`, `BOSS` steps with a `bossIndex`, and the profession and
event actions may leave it out.

### Words

| Field | Meaning |
|---|---|
| `note` | The step's text. Plain words; quest steps without one show only the quest name. |
| `title`, `questTitle` | A short headline; the quest's name when the game doesn't know it yet. |
| `noteTpl`, `noteArgs`, `noteKey`, `note_deDE` | Notes in the player's language (see 2.0-LOCALIZATION.md). |
| `warn` | A danger warning ("Elite ogres walk this road."), shown once as "Careful: ...". |
| `picture` | A key for a picture of the spot. |

### Who and when

| Field | Meaning |
|---|---|
| `class`, `race`, `faction` | Only for these (one value or a list). Classes in upper case (`"WARRIOR"`), races as the game names them (`"NightElf"`). |
| `choice` | Only when this route choice is picked (an option id from `guide.choices`). |
| `profession`, `minSkill` | Only for characters with the profession; under `minSkill` the step waits. |
| `rep = { factionId, standing }` | Only with at least this reputation (standing 1-8, 5 = Friendly). |
| `pre`, `preNeed`, `excl` | Quests needed first (`preNeed` of them; 1 = any one), and quests that close this one off. |
| `minLevel`, `level` | The level needed; `level` on a `GRIND` step is the level to reach. |
| `optional` | The step can be skipped without breaking the route. |
| `oneTime` | Done once per character, even in a repeatable guide. |

### Quests and objectives

| Field | Meaning |
|---|---|
| `objective`, `objectiveType`, `objectiveSlot` | Which quest objective a `COMPLETE` step is about. |
| `mobs`, `mobIds`, `objects`, `objectIds` | The creatures and objects that count for it (names and ids). |
| `item`, `itemName` | The item a quest starts from, or a key. |
| `object`, `objectName` | A quest started by clicking something in the world. |
| `reward`, `rewardByClass` | Which quest reward to take: an index, or `{ WARRIOR = 2, DEFAULT = 1 }`. |
| `gossipOptionId` | The dialogue option to pick. |
| `groupSize`, `group`, `elite` | A group quest, and for how many players. |
| `dungeon`, `instanceId`, `bossIndex`, `walkthroughClear` | Inside a dungeon; a walkthrough's boss; the last step of a walkthrough. |
| `underwater` | The objective is underwater: the step says how long your breath lasts. |
| `npcId`, `npcName` | The person the step is about. |

### Items, travel and professions

| Field | Meaning |
|---|---|
| `itemId`, `count` | The item and how many (`BUY`, `ACQUIRE`, `EQUIP`, `GATHER`, `CRAFT`, `HANDIN` need `itemId`). |
| `vendor = { food, water, ammo, reagents }` | A vendor the route passes, for shopping. |
| `hearth` | On a `HEARTH` step, `"SET"` to set your Hearthstone there. |
| `learn` | On a `FLY` step: learn the flight path. |
| `skillName`, `skillTarget`, `skillCap`, `stageTarget`, `recipeId`, `loopStart`, `eventQuests` | Profession and event steps (see Actions). |
| `factionId`, `standing`, `repGoal`, `repReward`, `repTurnins`, `sells`, `luck`, `rewardItems`, `weaponSkills` | Reputation, collections and weapon skill steps. |
| `stepId` | A stable id for the step (unique in the guide) so checks and notes follow it through edits. |
| `verified`, `confidence` | How sure the author is of the step: `verified = true`, or a confidence 0-1. |
| `x_...` | Your own data. |

## Actions

| Action | Meaning | Needs |
|---|---|---|
| `ACCEPT` | Take a quest | `questId` |
| `COMPLETE` | Do a quest's objectives | `questId` |
| `TURNIN` | Hand a quest in | `questId` |
| `TRAVEL` | Go to a spot | a spot |
| `FLY` | Take a flight (or learn the path) | a spot |
| `HEARTH` | Use or set your Hearthstone | |
| `TRAIN` | Visit your class trainer | |
| `GRIND` | Kill until a level | `level` |
| `BUY` | Buy an item | `itemId` |
| `ACQUIRE`, `EQUIP` | Get or put on an item | `itemId` |
| `REPUTATION` | Reach a standing | `factionId`, optional `standing` 1-8 |
| `ATTUNE` | An attunement quest | `questId` |
| `INSTANCE`, `BOSS` | Enter a dungeon; a boss in a walkthrough | `bossIndex` for a walkthrough boss |
| `CHECKLIST`, `ENCHANT` | Things to check or enchant | |
| `LEARN_PROFESSION`, `TRAIN_RANK` | Learn a profession; train its next rank | `skillName`; `skillCap` for `TRAIN_RANK` |
| `SKILL_TARGET`, `GATHER_LOOP` | Raise a skill; a gathering loop | `skillName`, `skillTarget` |
| `GATHER`, `CRAFT` | Gather or make an item | `itemId` |
| `LEARN_RECIPE` | Learn a recipe | `recipeId` |
| `EVENT_WAIT` | Wait for a world event | `eventQuests` |
| `HANDIN` | A repeatable hand-in | `itemId`, `questId` |

## Facts, not guesses

Put in only what you know: a spot you saw, a quest id from the game. Leave a
field out rather than guess it; AetherGuide follows the game's quest marker
when a quest step has no spot, and shows how sure it is of every step.
