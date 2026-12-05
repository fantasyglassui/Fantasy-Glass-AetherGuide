# AetherGuide 3.5 offline developer build

This ZIP contains the complete AetherGuide and AetherGuide_Content addon folders. It incorporates the route-verification checkpoint and the changes below. The in-game addon version metadata follows the supplied 3.5 baseline.

## Merge or test

For a clean development install, extract both addon folders into the same Interface/AddOns directory. Keep DevelopmentChecks outside AddOns. For a selective merge, use Merge-from-original.tsv for AetherGuide-3.5-complete.zip or Merge-from-checkpoint.tsv for the earlier route-verification checkpoint. Each line identifies the operation and relative path. Review the corresponding files against your working copy if it has newer edits. All tests can run without recorded sessions or a network connection.

With Python 3 and a Lua 5.1 or 5.4 interpreter installed, run from the extracted ZIP root:

```sh
python DevelopmentChecks/verify.py --lua lua --benchmark
```

Pass the executable path after `--lua` if the interpreter has a different name. The default run skips the benchmark. Both runtimes can also run the three Lua scripts directly from the AetherGuide folder.

## Dungeons

- Boss tracking uses 221 instance-scoped encounter identities and 29 alternate IDs. The reference check matches every one to the pinned client data extract. The crosswalk corrects 85 existing IDs and adds IDs to 78 roster entries. Eight further entries retain their creature death trigger. Existing per-character boss progress uses stable roster positions.
- Creature IDs are documented for 226 of the 229 roster entries. The Ravasaur Hunters and Deathless Guardians are group encounters, and Mana Wraith has an encounter record. An encounter event can track those fights without assigning the kill to one creature.
- Published items cover 228 of 229 entries, with 1,520 encounter/item associations. Magmatus and War Handler Ashka each have three documented drops. The encounter list shows the player-facing creature name alongside the client encounter name where they differ.
- The loot panel distinguishes items listed in the reference, items seen on a boss corpse, and items reported by the client for the encounter. Repeated events and overlapping sources count once. Group encounter messages can refer to another party member. The addon stores the item and encounter without the recipient name.
- Returning from a walkthrough loads the original route pack on demand and resumes its saved step. A temporarily unavailable pack leaves the saved return intact. Tests cover combat deferral, unsupported events, leaving the instance and choosing another route manually.
- The floor viewer has previous and next controls within a multi-floor route. All 76 floor views render through the actual selection callbacks in the UI fixture. Across 38 route variants and 71 distinct floors, the source comparison checks 127 paths, all 297 stops and 6,481 original vertices. Maximum distance from a source vertex to the simplified path was 0.003005 in normalized floor coordinates. The nine Forever-specific routes are approximate.

## Crafting

The seven 1–300 guides cover Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking, Tailoring and fish-based Cooking. All 65 stages match the source ledger for spell ID, skill interval and ingredients per craft. Rank-cap transitions and both faction First Aid guides have separate progression checks. A skill target advances on reported profession rank.

On clients with legacy profession windows, learned-recipe steps now recognize recipe spell links in both trade and enchanting windows. /ag saverecipes saves stable spell IDs and reagent counts. Tests cover opening and updating a window, switching professions, closing the window, and viewing another player's or a guild's recipes. Localized profession names retain both current skill and trained cap.

## Route validation and timing

The addon compiles under standalone Lua 5.1.5 and Lua 5.4, and both addon TOCs resolve. All 333 guides and 62,255 steps validate and round-trip through the production route codec. The offline scan checks 61,922 adjacent step pairs. It found 320 eligible non-overlapping quest windows with measurable endpoints, 76 with a shorter straight-line ordering, and 11 proposals with at least 50 estimated yards saved on the dry-ground graph. The optional quest-hub setting still rechecks live eligibility, quest state, location, combat and route edits. Ten thousand non-hub checks made zero player-position queries.

Standalone Lua 5.1.5 timing on the same host, with the same 11 shipping quest hubs and simulated player state:

| Workload | Checkpoint | This build |
| --- | ---: | ---: |
| Active check | 172.02 µs | 20.33 µs |
| First activation | 199.58 µs | 207.32 µs |

Values are medians of seven batch averages measured with os.clock. Active batches contain 550 checks, and cold batches contain 110 activations. The active path takes about 88% less CPU time. Taking a snapshot at activation costs about 8 µs extra in this run. The checks also invalidate in-place edits to nested endpoint fields and changes in the player's quest state.

## Verification boundaries

Mana Wraith in City of Dalaran has no item association in the checked sources. A missing entry is an unknown drop list. Floor-data comparisons measure fidelity to the published schematic. Collision, live travel times, server loot and in-game FPS remain unmeasured in this build. The calibration tests exercise the timer interface with fixtures. Their printed FPS values are simulated.

Sources, data-build information and the crafting ledger are included in this folder. The addon’s third-party notices cover the route and encounter data.

## In this repository

These checks run against a built release (the `AetherGuide` and
`AetherGuide_Content` folders side by side), not this repository's layout:
build a test zip, unzip it, copy this folder next to the two add-on folders as
`DevelopmentChecks`, then run the command above. The encounter and crafting data
they check live in the campaign repository under `tools/data/dungeons` and
`tools/data/professions`.
