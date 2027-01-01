# AetherGuide 11.0.2 Remastered for Forever

Build `v11.0.2` targets Forever, interface 16001. Install both folders from the same download. Keep a backup of the previous pair and saves.

## Public objective announcements

The default is **public /say**. The message begins with `[AetherGuide]`. Version 11.0.2 preserves accented and non-Latin quest text when cleaning chat messages. Nearby players can see the quest title, objective and available count without having the add-on. The announcement appears when an unfinished objective in your quest log becomes complete. Partial progress, logging in and reloading do not announce existing credit. Check your privacy preferences before questing.

- Choose **Tools → Settings → Objective announcements**, or type `/ag announce` to see the current mode.
- `/ag announce say` uses normal speaking range. `/ag announce yell` uses a wider local range. Neither is a server-wide channel.
- `/ag announce off` stops public announcements. Streamer mode and turning off Chat helpers also pause them. Disable overlapping announcements in other add-ons to avoid duplicates.
- The game controls chat delivery. If a send is restricted, use `/ag announce post` to prepare the latest message, review the channel and press Enter if you want to send it. Check chat first to avoid repeating an already delivered line.

Messages are paced and the queue is bounded. Excess messages or pending updates from an old area may be discarded. The add-on keeps no saved announcement history.

## Find a guide

Choose **Guides** on the tracker or dashboard. Select a category such as **Dungeons** or **Professions**. The highlighted category controls the list. Use **All guides**, **In progress** or **Favorites** to change views. Your character determines which guides are available.

Enter a name or zone and press Enter to search across categories. **Filters** opens pack and level options. **Clear filters** removes those limits. Choose a row to inspect a guide. If needed, use **Load to preview**. Your active guide and saved step stay in place until you select or resume a guide.

## What changes for players

- **Journey** keeps leveling at the center. Preview route changes and return to a saved chapter after a gathering trip or group activity. At level 60, you can choose a new goal and keep unfinished chapters.
- **Atlas and Character** bring travel choices, class milestones, role comparisons, talents and training into the guide. Check travel costs before agreeing to a different route.
- **Workshop and Economy** track project materials and protected savings. Bank stock, observed listings and unsold loot need separate review before you treat them as available materials or spendable gold.
- **Group and endgame tools** show preparations and reported group progress separately from your character’s credit. Your own quest log and completed objectives determine personal progress.
- **Studio and Collections** let you review shared guides, plan collection goals and choose whether to hide spoilers. Review imports before using them. Old sharing settings do not authorize new broadcasts.
- **Fantasy Glass** is the default theme. Parchment and Minimal offer the same main controls. FantasyGlassUI is optional.

This version reduces the work involved in opening chapters and saving route layouts. Individual client performance remains under review.

## Install or update the two folders

1. Exit Forever normally before making a backup so the files on disk reflect your last session. Keep the current `AetherGuide` and `AetherGuide_Content` folders together **outside** `Interface\AddOns`.
2. Also copy the matching AetherGuide saved variables from the account and character `SavedVariables` folders under `_forever_\WTF\Account`. Include any `.bak` companions. Keep the directory structure so each character gets its own files back. A clean installation may have none.
3. Extract the two folders from `AetherGuide-v11.0.2-Remastered-Merge.zip` directly into `_forever_\Interface\AddOns`. On unmodified 11.0.1, 11.0.0, RC11 and Guides Preview 1 installations, merge both folders and replace matching files. For an older or customized installation, move the previous two folders to your backup first. Leave unrelated add-ons and saves in place.
4. Check the two manifest locations. There should be no extra wrapper directory.

```text
_forever_\Interface\AddOns\AetherGuide\AetherGuide.toc
_forever_\Interface\AddOns\AetherGuide_Content\AetherGuide_Content.toc
```

5. Enable both add-ons. Start Forever and run `/ag files`. A clean check reports both names, `v11.0.2` and 45 bundled modules. If already installed and enabled, `/reload` refreshes the interface. A reload cannot fix a missing or mismatched folder.
6. Open `/ag journey`. Check the active chapter, next objective, paused detour and profile. Check another character separately. Use `/ag resume` to return to a paused place. Review materials, savings and drafts before changing them.

Offline checks use simulated characters. Check existing progress after updating, especially if your previous installation was customized. Keep newer saves with the version that created them.

## Rewards and controls

Multi-choice rewards start in manual mode. A legacy auto-pick setting alone does not authorize automatic selection in v11. Use `/ag rewards plan` to review recommendations. **Running `/ag rewards` alone toggles automatic picking.** Leave it off if you want to choose each reward yourself.

| Command | Use |
| --- | --- |
| `/ag files` | Check the engine and content together. |
| `/ag compat` and `/ag features` | Inspect compatibility and unavailable capabilities. |
| `/ag keys` | Review bindings before changing them. |
| `/ag changes` and `/ag changes issues` | Review changes and client-specific issues. |
| `/ag savedata preview` | Inspect proposed data changes before taking action. |
| `/ag sharing` and `/ag sharing confirm` | List sharing settings carried over from before, and confirm them for this session. Turning a sharing option on again also confirms it. |
| `/ag repair` | Repair damaged saved data. It also works while AetherGuide is paused. |

## Limits and recovery

**An objective is unavailable.** Some pickups depend on faction, quest order, escort state or dungeon hand-ins. Both complete 1–60 journeys and 25 specific pickup cases still need client confirmation. Check the actual quest log and NPC. Keep the current checkpoint and avoid claiming completion or following an uncertain direction. A missing signal cannot establish eligibility.

**The guide pauses on loading or near a quest pickup.** Earlier tests showed variable startup times for Dashboard and Studio, and a slower return to Westfall step 88 with hints enabled. Actual client performance can vary. If it recurs, note the view, guide, step and hint setting. Avoid repeatedly clicking through the same action.

**A folder or module is outdated.** Stop relying on the route. Check for a nested directory and replace the two folders from the same download. Recheck `/ag files`. If the client cannot report all optional add-ons, use `/ag features` to inspect available functionality.

**To roll back**, exit normally and keep the newer folders and saves in a separate location. Restore the older folders **and their own matching saved files** from the same backup. Verify both characters, the chapter and the paused return before continuing. Rollback can remove local progress since the backup. It cannot undo server-side quest credit, purchases, trades or a character death.

For a written issue report, include the build, client, faction, guide, step, expected result, observed result and whether the issue repeats. Remove character names, account details, chat, personal pins and raw saves. No recording is needed.
