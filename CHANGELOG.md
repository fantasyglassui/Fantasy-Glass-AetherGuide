# Changelog

## v11.0.2
* **Objective announcements:** when an unfinished objective in your quest log becomes complete, AetherGuide says so in public /say, starting with `[AetherGuide]`. Logging in, reloading and partial progress announce nothing. `/ag announce say`, `yell` or `off` changes it, or use **Tools → Settings → Objective announcements**. Streamer mode and turning off Chat helpers pause it.
* **Chat restrictions:** if the game blocks a send, AetherGuide never retries; `/ag announce post` prepares the latest message for you to send.
* **Text:** accented and non-Latin quest text is kept intact in announcements.

## v11.0.0
* **Remastered:** AetherGuide 11.0.0 Remastered for Forever. Open **Guides** on the tracker or dashboard to browse by category (Dungeons, Professions...), with All guides, In progress and Favorites views, search across categories, filters and a preview before you load a guide.
* **Journey:** leveling stays at the center. Preview route changes, pause for a gathering trip or group activity and return to your saved chapter with `/ag resume`; at level 60 choose a new goal and keep unfinished chapters (`/ag journey`).
* **Atlas and Character:** travel choices and costs, class milestones, role comparisons, talents and training in the guide.
* **Workshop and Economy:** project materials and protected savings, with bank stock, observed listings and unsold loot reviewed separately.
* **Group and endgame:** preparations and reported group progress shown apart from your own quest credit.
* **Studio and Collections:** review shared guides, plan collection goals and hide spoilers. Old sharing settings do not authorize new broadcasts.
* **Looks:** Fantasy Glass is the default theme; Parchment and Minimal offer the same main controls.
* **Rewards:** duplicate hand-ins are ignored, and multi-choice rewards start in manual mode (`/ag rewards plan` to review).
* **Sharing:** a group or guild sharing option sends only after you turn it on in this session; `/ag sharing` lists options carried over from before and `/ag sharing confirm` confirms them.
* **Saved data:** damaged saved values are repaired and set aside at login, as before; only saved data from a newer AetherGuide pauses the add-on. `/ag repair` works while paused.
* **What's new:** players updating from 10.x see What's new in 11.0 once.
* **Checks:** `/ag files` checks that the engine and content folders match; `/ag compat`, `/ag features`, `/ag keys` and `/ag savedata preview` help after an update.

## v10.1.3
* **Fix:** no more "script ran too long" error from the "Worth doing now" line under the step. Its suggestions are now gathered in the background, a few at a time, and monster data loads in small pieces instead of all at once.

## v10.1.2
* **Fix:** no more "script ran too long" error when the guide moves to a new step. The water tip and the "rules out" line for a quest no longer do their slow setup during the step change: they are worked out in the background and appear a moment later.

## v10.1.1
* **Fix:** no more "Unknown palette role: warning" error when the arrow can't take you straight to the next step. The arrow and its distance show in the warning colour again, and follow the colour-blind palettes.

## v10.1.0
* **Free:** the add-on, the 12–60 campaign and every guide pack are free, in one download from CurseForge. The in-game help and the guide list say so instead of pointing to a store.
* **New logo:** cut like a Fantasy Glass gem, in the game's add-on list and on the website.

## v10.0.1
* **Small map marks everywhere:** herb and ore nodes, the best kill spot and wanderers are small round dots instead of big squares; the gathering heat and hardcore incidents are dots too; places, map secrets, recipe vendors, boats, the safe spot and hazards keep their pin size on screen. Every map mark now stays the same size at any zoom.

## v10.0.0
* **Map marks:** small round marks that keep their size on screen at any zoom. Vendors and trainers (Off / Only when I search / Always, `/ag map`), the guide's steps (only the next 15 by default, overlapping marks merged with a count, step numbers in the tooltip), quest objective marks instead of the green heatmap squares (Off / Current step / All my quests) and smaller item-start markers. In big cities only the nearest of each kind until you zoom in.
* **Objective spots:** 250 "do the objectives" steps that pointed at the quest giver now point where the objective is done (Murkdeep, the Cliffspring River, Riverglades, Mount Hyjal, Shen'dralas and more), with notes that say what to do.
* **New players:** a short tour of the Glass look, a start-here choice on first login, picking up where a character already is, help for each Glass page, settings in Basic and Advanced, and a "What's new" card.
* **Shopping:** what each vendor sells, bank items counted in every buy list, "remind me at the next town", vendor rows grouped by town with the ones on your way marked (click one for a waypoint), the zone list when you arrive, and food and ammo top-ups that can suggest only.
* **Map and travel:** dungeon entrance maps in the catalog, a route preview over the zone's own art, an arrow size option, and flight tips and "time left" that count the wait, the walk and the ground.
* **Group play:** shared progress on kill and collect steps, a "catch up" tip for whoever is behind, a group shopping list for the next zone, and "Level together" with duo sync.
* **Faster and easier to read:** login is quicker than 8.0 again (the classic tracker is built only when used, and each client loads only its own language), German and Russian text checked to fit at 1280x720, and a plain step line for text-to-speech (`/ag speak` and a key to read the step aloud).
* **Polish:** keyboard use in the tracker's menu, Today fits at 1.5x text, the guide list opens at your chapter, real per-step times in the pace log, and the leftover Concept A look removed (Modern Glass replaces it).

## v9.0.0
* **Modern Glass:** the new default look for the dashboard (Today, Guides, Tools) and the tracker; `/ag glass on|off` switches between it and the classic look. Guide sections with place names, short chapter names and descriptions, rounded pictures, one blue action per page.
* **Tracker:** smaller; one danger line per risk; the arrow and distance above it ("Arrow above the tracker"); a menu to unlock, snap, reset and resize it; a shopping list when the guide enters a new zone (`/ag shoplist zone`).
* **Buying:** every buy list (Items to buy, town visits, `/ag quest items`, `/ag inventory`, recipe and crafting lists) shows Need / Have / Missing and a vendor or the Auction House with the last price seen; quest item counts now come with the quest data.
* **Hints (advice only, each a setting):** bag space before a zone, turn-ins in one place, time left at your pace, hearthstone and flight tips, a ready-for-a-dungeon card, and your group's steps on duo and group routes.
* **Accessibility:** text up to 1.5x on every Glass page, keyboard navigation, contrast checked for every colour pair, high contrast for the Glass look; a short paste-ready summary on top of `/ag bug`.
* **Campaign content:** the owner's route work (directions, objective counts, corrected positions and order), confirmed in game.
* **9.0:** 260 items on the roadmap page (9001-9300): 60 corrections to the 8.0 Legacy features (9001-9060) and 200 new ones (9101-9300). Anything that records your play or shares it is off until you turn it on, stays on your computer and is capped in size.
* **Corrections:** confidence worked out by the kind of record, empty and broken records refused, caches cleared when a guide or the data changes, providers that can't replace each other by accident, shopping plans for unknown recipes marked as incomplete, and guide drafts checked before they can be approved or published.
* **Guide reliability:** what backs each step and where it came from (`/ag report evidence`), step reports you can export without your name, issues grouped across reports, and a fix tried on a copy first (`/ag report fix`); contradictions, objective numbers, coordinate units and the hand-off between guides are checked (`/ag studio quality`).
* **Steadier and quicker:** big data modules load a piece at a time, dependencies first; a guide pack that doesn't fit the others isn't loaded; a feature that keeps failing turns itself off and the dashboard offers to turn it back on; `/ag perf live` measures your logins, memory, CPU and frame times; `/ag features api` copies which parts of the game's interface your client has.
* **Playing:** the experience of the hand-ins ahead (`/ag pace range`), campaign checkpoints that keep your place when the route changes (`/ag campaign checkpoints`), dungeon entrances and floors, materials set aside for your projects (`/ag reserve`), fishing and gathering tools (`/ag fishing`), careful Hardcore plans (`/ag risk lock`, `/ag hazards`), reputation and collection accuracy (`/ag reps`, `/ag collect`) and endgame plans for your role (`/ag endgame`).
* **Your data:** its size, how long history is kept, your progress to export or bring back and a dry run before an upgrade (`/ag savedata`); settings by section, sealed so a damaged copy shows (`/ag settings export`).
* **Community and support:** shared routes keep their author, licence and the game build they're for, untrusted routes are previewed without running anything, and a review and its history are kept (`/ag studio community`); known issues and help after an update (`/ag changes issues`, `/ag changes migrate`); a minimal bug report you see before you send it (`/ag bug minimal`).
* Certification: every module the add-on and the content ship runs under each client the tests describe, every guide registers, and saved variables from 7.0 and 8.0 (also damaged ones) upgrade with progress and settings kept (docs/9.0-CERTIFICATION-EVIDENCE.md). Fixed: listing old add-on folders at login no longer fails when the client gives no add-on count.

## v8.0.0
* **Legacy:** 250 new features in four parts, listed on the roadmap page (8001-8250): 8.0 Foundation, 8.1 Mastery, 8.2 World Progression and 8.3 Living Adventure. Anything that records your play or shares it is off until you turn it on, stays on your computer and is capped in size.
* **Guides you can trust:** one record for each quest, NPC, item and place, merged from every source, with how sure it is; guide checks and scores; the studio repairs, compares and publishes guides (`/ag studio`); the chapters of the guide you're on (`/ag chapters`).
* **Leveling:** the Leveling Lab simulates routes and compares ways to level (`/ag lab`); your rested XP and a good place to stop (`/ag rested`); route intelligence (`/ag route`).
* **Your class and safety:** class lessons and tools (`/ag academy`), enemies and how to get ready (`/ag combat`), how risky the next stretch is on Hardcore (`/ag risk`).
* **Professions and supplies:** the workshop (`/ag workshop`), your bags by purpose and supplies before a trip (`/ag inventory`), the best order for your errands in town (`/ag town`).
* **Help and setup:** your setup, tours, help and what's new in one place (`/ag setup`); more about any step, with game words explained (`/ag explain`); workflows that run several commands in one go (`/ag flow`).
* **Other add-ons:** a documented API (docs/API.md) lets other add-ons add facts, suggestions, home rows and guides; see and turn them off with `/ag extensions`.
* Changed: the version is the same everywhere: the add-on says 8.0.0 (it said 7.0.2), and `/ag version` and the bug report also give the exact build you have installed (a test build such as 8.0.0-test13 has its own).
* Fixed: the quest facts data folder was packaged twice (as its own folder and inside AetherGuide); it now ships only inside AetherGuide, like the other data.

## v7.0.2
* Fixed: the bug report showed the race and class as "nil".
* Fixed: the bug report showed "Campaign 4.5.0" for the 7.0 content. It now shows the content folder's version, with the campaign routes' own version beside it.
* Changed: when the game blocks something AetherGuide does, the bug report now says which of AetherGuide's files made the call, the version and how long ago, so a block the game calls UNKNOWN() can be traced. The chat message no longer says "in combat" when you weren't.

## v7.0.1
* Fixed: an error loop after logging in ("C stack overflow"). Reading the game's calendar for world events set off the calendar's own update, which read it again; the calendar is now read once a minute at most and never while a read is running.
* Fixed: the Talents button on the dashboard's class card did nothing on some game clients. It now tries every way the game opens the talent window, and says to press N when it can't.
* Fixed: an error about a "secret" value while going the wrong way (navigation): the game hides the player's speed on newer clients.

## v7.0.0
* **Ascension:** 100 new features in ten areas, listed on the roadmap page (7001-7100). Anything that records your play or shares it with your group is off until you turn it on, stays on your computer and is capped in size. Estimates are marked as estimates.
* **What to do next:** the Adventure Director ranks everything worth doing now (your route, quests near you, dungeons, training, goals, farms, errands) and says why (`/ag next`). Also: what holds you back and how to fix it (`/ag blockers`), guides you started (`/ag continue`), a campaign from your own guides (`/ag mycampaign`), strategies compared (`/ag simulate`), two choices side by side (`/ag decide`), your week ahead (`/ag calendar`), and goals split into milestones and play sessions (`/ag goals milestones`, `/ag goals sessions`).
* **Quests:** everything about a quest on one card (`/ag quest`), a map of how quests link (`/ag chain graph`), quests that rule each other out (`/ag clashes`), a quest log plan (`/ag tidy plan`), reputation from each hand-in (`/ag questrep`), the XP ahead (`/ag xprate next`), chains that lead to upgrades (`/ag questrewards chains`), an objective heatmap (`/ag combos heat`), a route through every quest left in a zone (`/ag mastery route`) and help when a quest fails (`/ag recover failed`).
* **The world:** a world encyclopedia (`/ag places`), a town directory (`/ag directory`), completion by continent and level band (`/ag regions`), world events explained (`/ag events about`), an exploration passport (`/ag passport`), caves, water and hidden ways (`/ag terrain`), gathering compared by zone (`/ag resources`), where to explore next (`/ag discover`), themed expeditions (`/ag expedition themes`) and world feats (`/ag worldfeats`).
* **Your character:** a development tree, every way to an item, power over time, abilities, talent builds compared, gear sets, resistance gear, preparation checklists, alts side by side and an achievement portfolio (`/ag character`).
* **Reputation and collections:** a reputation center with routes and rewards (`/ag reps`), mounts, pets and rare drops with goals, routes and a forecast (`/ag collect`), an equipment journal (`/ag wishlist journal`) and a recipe atlas (`/ag collection`).
* **Dungeons and raids:** your own dungeon plan (`/ag dungeonplan list`), everything about an instance in one place (`/ag instance`), boss preparation (`/ag encounter prep`), readiness for each role (`/ag role ready`), what to bring (`/ag briefing bring`), a loot plan (`/ag wishlist plan`), your runs over time (`/ag runs timeline`, `/ag runs stats`), a raid journal (`/ag raidjournal`) and group preparation sharing (`/ag groupsync prep`).
* **Market:** every price says how sure it is, from how new it is and how often you've seen it. Also: gold to make (`/ag market`), a balance sheet (`/ag wealth sheet`), a crafting portfolio (`/ag crafts portfolio`), materials your goals still need, merchant and auction gaps (`/ag prices vendor`), break-even (`/ag investment breakeven`), a farming mix (`/ag farmroutes mix`) and price replay (`/ag prices replay`).
* **Your story:** an adventure chronicle with a biography, anniversaries and a replay (`/ag chronicle`), a memory book (`/ag memories`), zone stories (`/ag lore stories`), your own feats and campaigns (`/ag feats`), a legacy across characters (`/ag legacy`) and statistics cards for chat (`/ag card`).
* **Route studio:** quest chains, batch edits, templates, merging two routes, side-by-side differences, summaries, test players, a reference check, translations and publishing with revisions (`/ag studio`).
* **Interface:** one search for guides, quests, NPCs, items, recipes, settings and commands, with a Knowledge Center (`/ag know`); rate or dismiss suggestions (`/ag suggestions`); rules for notices (`/ag rules`); dashboard workspaces and a tracker for each activity (`/ag workspace`, `/ag tracker auto`); Getting started and tutorials (`/ag tour start`).
* All new text is translated into the nine languages the add-on supports.

## v6.0.0
* **Odyssey:** 80 new features in ten areas, listed on the roadmap page (6001-6080). Anything that records your play is off until you turn it on, stays on your computer and is capped in size.
* **Navigation:** turn-by-turn directions with landmarks you can see (`/ag gps`), the next steps and zones of your route (`/ag journey`), detours worth taking (`/ag nearby`), the quickest way back after leaving the route (`/ag return`), trips through several stops (`/ag trip`), where you've travelled if you turn it on (`/ag travels`), and pins named by the nearest landmark (`/ag pins near`).
* **Quests:** how quests link (`/ag links`), quests you can take right now near you (`/ag radar`) and the ones your route doesn't use (`/ag hidden`), rewards compared with what you wear before you take a quest (`/ag questrewards`), getting an abandoned quest back (`/ag recover`), a warning before you sell, bank or destroy a quest item, quests to do together (`/ag combos`) and short story summaries (`/ag story`).
* **Exploration:** a discovery journal (`/ag journal`), the exploration atlas and zone mastery (`/ag atlas`, `/ag mastery`), treasure expeditions and scenic routes (`/ag expedition`, `/ag scenic`), the rares of each zone with their drops (`/ag rares zone`), adventure challenges (`/ag challenges start`) and the story of each zone (`/ag lore`).
* **Hardcore:** a readiness score for the next stretch (`/ag readiness`), an escape checklist (`/ag escapeprep`), survival history and a journey journal (`/ag survival`, `/ag hcjournal`), dangerous places near you on the map (`/ag hazards`), the safest way back after a death or a run (`/ag saferoute`), risk against reward for each quest ahead (`/ag riskreward`) and danger advice that learns from how you play (`/ag mydanger`).
* **Professions:** recipe trees down to raw materials (`/ag tree`), crafting projects with materials set aside (`/ag project`, `/ag reserve`), make or buy (`/ag makeorbuy`), every way to get a material (`/ag ways`), recipe collection and milestones (`/ag collection`, `/ag unlocks`), and what a profession has cost you (`/ag investment`). Everything is on one page: `/ag workshop`.
* **Gold:** your wealth in one place (`/ag wealth`), what to sell, vendor or keep (`/ag sellplan`), where your gold goes (`/ag expenses`), an investment journal (`/ag invest`), a gold goal plan (`/ag goldgoal`), opportunity cost (`/ag oppcost`), farming routes compared (`/ag farmroutes`) and a price calendar from your scans (`/ag pricecal`).
* **Dungeons:** a dungeon atlas floor by floor (`/ag dungeonatlas`), boss cards (`/ag encounter`), a briefing before you go in (`/ag briefing`), a quest and objective checklist (`/ag checklist`), what to do after a run (`/ag afterrun`), group guide sync (`/ag groupsync`), and more about each run if you turn it on (`/ag runs`).
* **Your play:** an activity timeline, XP and travel efficiency, guide pace and your year in review (`/ag activity`), when you'll reach a level (`/ag forecast`) and your personal bests (`/ag records`). The adventure log is off until you turn it on and stays on your computer.
* **Guide studio:** place steps on the map, drag steps to reorder them, branches for faction, class or choices, a test run of a draft (`/ag tryroute`), earlier versions of your routes and step-by-step compare (`/ag versions`), and a recorder that turns your play into a route (`/ag rec`).
* **Comfort:** a login briefing and a daily briefing (`/ag brief`, `/ag today`), a departure checklist (`/ag depart`), a town visit plan (`/ag town`), a personal notebook (`/ag notebook`), picking up where you were after a disconnect (`/ag resume`), a screenshot journal (`/ag screenshots`) and focus mode (`/ag focus`).
* **Route review:** `/ag review` now reviews the whole guide: its steps, quests, travel and danger, then your pace (`/ag review pace` for the pace alone).
* **Recipes:** a recipe counts as known only when the game showed it (your profession window, or learning it). Recipes only the Professions pack knows are still planned with, but shown as not confirmed.
* Fixed: the arrow's lookahead, the way back, the closer step, the journey ahead, route lines and other route helpers no longer show the old route for a few seconds after you skip steps, change a route choice or setting, load a pack, level up or change zone.
* All new text is translated into the nine languages the add-on supports.

## v5.0.0
* **Dashboard 2.0:** a home screen built around what you're doing now, with panels you can pick and move, one search box for every guide, setting, command and tool, a progress timeline and one list for all notices. Every setting now lives in the dashboard; the old settings window is gone.
* **Side panel:** shows the tools for what you're doing (questing, a dungeon, crafting or travel). **Minimal mode** shows only the step and the arrow, and the tracker's size, layout and behaviour are yours to choose.
* **Smarter routes:** the next guide is picked from your level, place, gear and what you've done; routes skip what's now too low, recover missed quests, offer checked replacement quests and plan for the time you have. Each step says how sure it is: checked, played in game or written by hand.
* **Travel:** walking, flights, boats and zeppelins planned as one network, real paths round cliffs and water, flight path and Hearthstone advice, whether a flight is worth the gold, more floor-by-floor directions indoors, and a nudge when you're heading the wrong way.
* **Safety:** danger ratings for quests from real evidence, dangerous elites and patrols named where they walk, safer travel, what to bring, a gear check, escape routes, and careful, balanced or bolder advice on Hardcore (Hardcore style).
* **Your class:** leveling tips for your class and spec (`/ag classtips`), why each talent is picked, a training planner, quest reward comparison, weapon skills and a character overview.
* **Plans:** playstyle profiles, several goals at once, your own goals (`/ag goals`), a session planner, time predictions from your own pace, reminders you choose, and a welcome back after a break that says what changed.
* **Professions and gold:** checked 1-300 guides, where every recipe comes from, cheaper recipe swaps, one shopping list, profit from your own auction scans, price history and how fresh a price is, farming sessions and gold an hour.
* **Dungeons:** full walkthroughs from the door to the last boss, boss tactics and notes by role, dungeon plans, an attunement helper and a raid ready check.
* **Under the hood:** loading spread out so logging in doesn't stutter, a feature that breaks turns itself off instead of taking the rest down, damaged saved data is repaired, settings check their own values, clashes with other add-ons are handled, and `/ag perf` shows memory by part.
* **Accessibility:** better contrast, text scaling, keyboard control and signals that don't rely on colour, and a closer match to Fantasy Glass UI when you have it.
* **Settings:** Quiet chat is now Chat helpers (one switch for every chat tip; your choice carries over). Three pairs of near-duplicate settings are merged into one each, and the route-maker commands moved to `/ag help routemaker`.
* Class tips and talent reasons are translated into all nine languages, along with all new text.

## v4.5.0
* **Dashboard:** "For you" shows your next three steps, picks for the time you have, your favorite and recent guides and a Right now column. Replay guides you finished, filter guides by tags, list guides you can finish in under an hour, and open it with its own key in Key Bindings.
* **Your build:** pick your class's spec from the dashboard's Your build card in one click; each build says whether it's for tanking, healing or damage.
* **Start anywhere:** start a route where it fits your level, from any level, and keep the quests already in your log.
* **The arrow:** a ring that fills as you finish objectives, a pulse when you arrive, red near danger, floor hints, and the way back to your body after a death.
* **While questing:** kill credit and quest loot left behind, hand-ins at one quest giver counted, chain progress, quest XP per minute, missed pickups and a full quest log warning. Busy zones are learned as you play and named under the step.
* **Travel:** walk or fly advice, when to wait for your Hearthstone, mount reminders, boat times on the map and when swimming is shorter.
* **Safety:** a danger score and patrol warnings under the step, and death reports (`/ag deaths`). On Hardcore characters: a safe spot for each step, a low health sound, an overpull warning and a buddy check, on by themselves for Hardcore only. Settings has a new Safety and hardcore section, and a Professions section.
* **Comfort:** lite mode, safe mode, reduced motion, colour-blind palettes, a dyslexia-friendly font, sound cues and a left-handed layout. `/ag help` lists every command by topic.
* **Class trainer visits** are a setting (Trainer visits, off at first).
* **Faster:** about a third less time spent on each step, and much less while you stand still.
* **Safer:** settings shared as text are checked before they're used, saved data that's damaged no longer causes errors, and crafting queues and prices reject bad data instead of giving wrong totals.
* Fixed: errors from hidden ("secret") values on nameplates and zone crowds; party messages are checked and rate limited.
* Translations cleaned up in all nine languages, with the game's own fonts on Russian, Korean and Chinese clients.

## v4.0.0
* **Dashboard:** the gear opens one window for all your guides. It opens on "For you": carry on with the guide you're on, or start one of a few picks for your level (the next zone, class quests you can take now, a dungeon whose quests are in your log) in one click. Search looks through every guide, the kinds are listed down the side, and hovering a guide shows its zones, length and next steps before you start it. Your characters and what each should do next, and the settings, are a click away. `/ag dashboard`. A setting keeps the old gear.
* **Report a wrong step:** the note button on the tracker card saves what's wrong with a step, with where you were. `/ag report show` gives them to you as text to send us. Nothing is sent by itself. `/ag report pace` shows how long each zone of a guide really took you.
* **"Show Coming up":** a switch on the dashboard turns the list of next steps under the tracker on and off.
* **Talents:** pick a spec for your class (`/ag spec`, or the Spec button on the talent window). The talent window marks the next talent to take and numbers the ones after it, and the level-up reminder names it. Needs the Dungeons and classes pack.
* **Forever's class quests:** the class quests WoW: Forever added (Skyborne druids, hunters and shamans, and new ones for every class) are in the starter routes, and only show for the races that can take them.
* **Class quests:** the free starter guides now include the level 10-12 class quests that leave the starting zone (warrior stances, Call of Fire, The Tome of Divinity, priest race spells, The Hunter's Path, The Slaughtered Lamb).
* **While you quest:** a one-line summary of each quest, the best place to kill what a quest needs, monster respawn times learned as you play, herbs and ore near your route, up/down and cave entrance hints, a mail reminder at mailboxes, quest rewards shown when you point at them, escort and wandering quest giver helpers, boat and zeppelin times learned from your rides, training gold you'll need, zone levels on the world map.
* **Campaign helpers:** grinding spots, quest banking, quest chains drawn on the map, a catch-up after a break, a reward planner, rested XP planning, detours around busy areas, time-to-level estimates for your class (`/ag grind`, `/ag bank`, `/ag chain`, `/ag back`, `/ag rewards`, `/ag rested`, `/ag eta`).
* **Routes:** preview a shared route before you load it, and compare two routes side by side.
* **Dungeons:** run history with bosses and loot, a loot wishlist, a dungeon set collector, gear upgrades by dungeon, boss cards for your role, tank tips, speed medals with your guild's best times.
* **Raids and endgame:** raid tactics for your role and their loot, world boss sightings, quest rewards learned in game.
* **Professions:** materials for any recipe and who has them, prices you've seen (`/ag craftprices`), crafting cooldowns, gathering heat maps, recipe vendors on the map, a Lockpicking skill line.
* **Gold:** auction price history from your own scans (`/ag prices`), what sells better on another auction house, crafting profit, a spending planner, a bag planner, vendors' limited stock, rare timers, wanted-drop alerts, writ and crate planners.
* **PvP and events:** honor per hour by level bracket and queue wait, a PvP rank planner, battleground plans, event countdowns from the game calendar, drop luck counts.
* **Exploring:** unexplored areas on the world map, notes for each zone (read aloud if you like), self-found and no-death challenges.
* **Guilds:** a guild progress board, a race board, leveling events, raid sign-ups, shared routes and step tips, all in game.
* **Hardcore:** when a fight goes badly, where to run; escape hints for your class.
* **Comfort:** settings search and explanations, tracker fonts, quiet chat, streamer mode, hide in cut scenes, gamepad mode, a word for every icon, the same date and time format everywhere, a note to yourself for bug reports, clearer error messages, `/ag fix` for missing data, tidier saved data, a faster guide menu, sharper borders on large screens.
* **Your guide, your way:** `/ag why` says why a step was skipped or is waiting; `/ag undo` and `/ag history`; your own step notes, bookmarks and map pins (`/ag note`, `/ag mark`, `/ag pin`, or Ctrl-click the map); favourite and recent guides; `/ag pause`; a settings backup to share (`/ag settings export`).
* **Around you:** a death helper, an away pause for your pace, hand-in previews and a running-low warning, spell rank reminders, a target button for the creature a step needs, the minimap button menu, a stuck helper, Hearthstone bind advice, your quest log in route order, a breath warning, flight time left, follow the leader in a group and "What now?" (`/ag now`).
* **Plans and records:** all your characters at a glance (`/ag alts`), a session goal, a level-up card, lockouts and a weekly recap (`/ag goal`, `/ag resets`, `/ag week`), loot and milestones for the session, a daily tip, time to reach the step.
* **Tracker:** fade in combat, hide in chosen places, meters, snapping to other windows, reset one window, the arrow's own size, sound options, the in-game changelog (`/ag changes`).
* **Endgame helpers:** raid readiness (`/ag ready`), the attunement tracker, farm comparison (`/ag farms`), the pre-run quest checklist (`/ag prerun`).
* **Arrow:** a "Show the arrow" setting.
* **Dungeon walkthroughs:** a quest you don't have no longer holds the walkthrough up (it comes back if you pick the quest up). With no quests left, it shows the next boss to clear until they're all down or you leave.
* Fixed: errors from hidden ("secret") values in 16 places, such as world boss sightings, and from events the Forever client doesn't have ("Attempt to register unknown event").
* All new text is translated into the nine languages the add-on supports.

## v3.6.6
* Fixed: pointing at some creatures gave an error from the quest tooltip ("Secret values are only allowed during untainted execution"). The quest lines still show.

## v3.6.5
* Fixed: picking a guide whose step uses a quest item could give an error ("Cannot anchor protected frames to regions"), and the item button by the arrow didn't appear.

## v3.6.4
* Fixed: in compact mode, pointing at the tracker's top bar gave an error ("bad argument #5 to 'SetText'") instead of showing the note and objectives.

## v3.6.3
* The tracker's new look: the step sits in a rounded bar on top (the quest mark, the quest's name and what to do), with the minimize button, the gear and Next. Under it, a rounded card holds the guide's name and "34 of 212", the progress line, the note, the objectives, what's next, and Back, Skip and Steps. No more square boxes: buttons, chips and the arrow's distance are rounded too.
* Compact mode is just the top bar. Point at it for the note and objectives.
* The arrow no longer has a Next button beside it (Next is on the tracker's top bar). You can turn it back on in Settings, Map and arrow.
* Click the quest mark for a map waypoint (it replaces the Pin button). Import and Export moved off the tracker: `/ag import`, `/ag export`.
* Turning off "Use Fantasy Glass UI's colors" always goes to Gold trim, even if an old blue theme was saved.
## v3.6.2
* New setting, "Use Fantasy Glass UI's colors" (Settings, Tracker and display): turn it off to give the tracker AetherGuide's own Gold trim look (or the theme you picked with `/ag theme`) instead of your Fantasy Glass UI theme's colors. `/ag fgui` switches it too.
* Fixed: hovering one of the "what's next" steps above the tracker's buttons gave an error ("bad argument #5 to 'SetText'") on newer game builds.

## v3.6.1
* Fixed: entering a dungeon completes the "go to the entrance" step, even if you picked up a quest on the way or the game can't measure the distance outside.
* Fixed: going back into a dungeon after a full clear, or after two hours away, starts a fresh run. A quick step outside or a UI reload keeps your progress, and bosses you kill while still in combat from entering count.
* Fixed: on an older AetherGuide, the paid content no longer loads part-way: it just asks you to update the free add-on.

## v3.6.0
* New: dungeon walkthroughs follow bosses by the game's own encounter IDs, so a kill counts even if you're on another guide. Forever's eight new dungeons have boss lists, and there's a new walkthrough for The Hall of Thanes.
* New: `/ag dungeonroute`: a floor diagram for the dungeon you're in, with previous and next floors, your current area and landmarks.
* New: dungeon loot: each boss shows its listed drops, what you've seen drop from it, and what the game reports for the fight.
* New: crafting guides from 1 to 300 for Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking and Tailoring, each step saying what to make and what each craft uses. Cooking 1-300 with fish recipes, and longer First Aid guides.
* New: `/ag routeverify pass` or `/ag routeverify fail <note>`: mark whether the step you're on works.
* Fixed: 85 boss IDs were wrong, so some bosses didn't tick off when killed. All 221 are checked against the game's encounter list.
* Fixed: coming back from a walkthrough reloads your route if it wasn't loaded, and keeps your place if it can't load yet.
* Fixed: in old-style profession windows, learned recipes are recognized, and `/ag saverecipes` keeps each recipe's reagents.
* Fixed: the quest-hub focus check uses far less time each frame.
* Fixed: if your free AetherGuide is older than 3.6, the paid content now tells you to update it.
* All new text is in all nine languages.

## v3.5.0
* The activity center (`/ag adventure`) has new pages: group progress (who in your group has the quest you're on, and the next few), battlegrounds, exploration, treasure and rares, gold farming (record your runs with `/ag farmrecord` to see gold an hour), mounts and pets, world events (what's on the calendar today), travel (nearest vendor, trainer, flight master and innkeeper) and gear.
* Guide check (`/ag guidecheck`): what the guide you're on needs, what's coming up, quest rewards ahead that may be upgrades, and quests that may need a closer look.
* Skill-up planner for crafting (`/ag recipeplan`): the recipes you know that still give skill, best first, with how many your bags can make. Crafting guides now have a step for each rank (75, 150, 225, 300).
* Quest-hub focus (Settings, Quests; off by default): at a checked quest hub, the arrow takes its quests in the shortest order.
* Extra step hints: a quest's level, quests usually done first, and when just getting somewhere doesn't finish a step.
* Faster logins: the campaign loads only the route family you're on ("Load the campaign only when needed", now on by default), and the terrain data is about half the size.
* With smart order off, Next takes you to your first unfinished step instead of past it.
* Dungeon drops you see (`/ag observedloot`, `/ag lootnotes`), event times and your event hand-ins (`/ag eventhistory`).
* Two folders instead of seventeen: the free add-on is one folder, `AetherGuide`, with the reference data and starter routes inside it, loaded only when needed. Everything you buy comes as one more, `AetherGuide_Content`, with exactly what you own. AetherGuide lists old folders you can delete.
* A new look, Gold trim: dark glass with a gold edge, the guide name in the game's quest-title lettering, a gold progress line and Next button. If you'd picked your own theme or colors, you keep them.
* The arrow has its own window: a ring with the arrow and the distance, Next beside it, and the step's quest item when it has one. Drag it anywhere, right-click it to lock it (or `/ag arrow lock`, `/ag arrow reset`). It turns green with a check when you're there.
* The next three steps show above the tracker's buttons; a quest you're on shows its count ("Harvest Watcher 6/15").
* A gear on the tracker opens settings, and the minus button turns the tracker into a slim bar with the step, the gear and Next. The settings window and the guide menu have the new look.
* The header shows how long the rest of the guide should take at your pace.
* Quest names everywhere: steps for quests the game hasn't shown you yet (like Craftsman's Writs) show the quest's name instead of "Quest #94214". Pack steps say "Hand in", "Craft", "Gather" and so on.
* New players get a short welcome (tracker look, the arrow, where to start); players updating see what's new once (`/ag welcome`, `/ag news`).
* All new text is in all nine languages.

## v3.0.4
* Fixed: "attempt to index local 's' (a secret string value)" from the quest tooltip, and "attempt to compare local 's' (a secret number value)" from navigation. Newer game builds hide some values from add-ons (some creature names, your speed while mounted, and in places your health, facing or position). AetherGuide now skips a hidden value instead of erroring: no quest line on that tooltip, no riding speed noted that moment, and the arrow waits until your position is back.
* Class quests in the free starter routes now say what to do, not just where to pick them up: which monsters to kill and where, the Taming Rod's 10-second channel, where to drink the Earth Sapta, and so on. Their objectives point at the place you actually go.
* The short sessions lines (part of the campaign from 3.2.0) are in all nine languages.

## v3.0.3
* Clearer wording: settings, hardcore travel lines, the Activity center and the Endgame dashboard use plain language instead of terms like "reference terrain navigation", "reviewed caution travel" or "authored quantity".
* The Activity center and the Endgame dashboard show item names instead of item numbers.
* The Endgame dashboard can be translated, and shows faction and standing names in your game's language.
* `/ag help` is short again. `/ag help all` lists every command, one per line. Tools for route authors are left out of the list (they still work).
* Lines that counted things ("1 quests", "sold 1 grey items") are worded so they read right in every language.
* All new and changed text is in all nine languages, including about 440 lines that were still in English.

## v3.0.2
* Fixed: the Activity center's recipe list (`/ag recipes`) said "Legacy trade skill API unavailable on this client" on WoW: Forever. It now reads your open profession window with the client's current profession functions, and says to open a profession window when none is open.

## v3.0.1
* Fixed: with the reference data on (the default), a step you could simply run to (often in the next zone) showed "Reference path unavailable; check map and travel manually." and hid the arrow. The arrow now points the way, and the travel line only appears when a flight, boat or Hearthstone is quicker.
* Fixed: the arrow also disappeared for a moment while the terrain route was being worked out, or when the terrain data couldn't place a step. It now keeps pointing straight at the step until there's a better way round.
* Travel lines no longer end in "(Reference estimate; confirm access and route.)".

## v3.0.0
* Starting zones rebuilt: the six classic starter routes now come from the quest data and take you through every quest in the zone you can do before level 12 (52 to 77 quests each, up from about 25), with corrected positions. Zephras Isle has the whole island (218 steps for each faction, up from 12), and the Skyborne journey that follows it is free in the add-on.
* Split timer (`/ag splits`): how long each level and each zone took, with your best times across your characters. It can post a line when you beat one.
* Race to 60 (`/ag race`): a race card with your character, level, time played and splits, to screenshot for the Discord's race thread.
* Where to log out and your session in a line: when you log out somewhere you aren't resting, the tracker says where the nearest inn is (`/ag inn` points the arrow there). You also get a one-line summary of the session, and the last session's line when you log back in (`/ag session`).
* Talent reminders: unspent talent points get a reminder with the route's tree or a common leveling tree (`/ag talents`).
* Steps read aloud: the game's text to speech reads each new step (`/ag speak`, or in settings).
* Same settings on every character, or kept apart: `/ag settings own` gives a character its own look and settings; `/ag settings shared` goes back to the account's.
* 14 glass themes with tinted glass (`/ag theme`).
* Quest marks on nameplates: creatures you still need for a quest on your route get a mark over their nameplate.
* Rares worth a detour: rare monsters near you or your next step, at a level you can take on. `/ag rares` lists them and `/ag rares <n>` points the arrow at one.
* Bank and mail errands: in a capital, the tracker says which trade goods no quest needs and which items a route marks for the bank or an alt. `/ag errands` asks any time, and `/ag errands bank` points the arrow at the bank.
* Finding a group: on group steps, the note offers a ready-made message and `/ag lfg` puts it in your chat box. It is never sent for you.
* All new text is in all nine languages.
* Engine version 30000, so 3.0 guide packs can require this version.

## v2.0.0
* Smart travel: when a step is far away, the tracker works out the quickest way there from the flight paths your character knows, boats and zeppelins, your Hearthstone and running, and shows one leg at a time ("Fly from Ironforge to Lakeshire.", "Take the zeppelin from Orgrimmar to Grom'gol."). The arrow points at that leg's flight master or dock. AetherGuide learns your flight paths each time you open a flight master's map, and your Hearthstone spot when you bind it. It only suggests the Hearthstone when it saves at least three minutes and is off cooldown. `/ag travel` shows the whole trip, `/ag travel off` turns it off (also in settings).
* Quests taken and handed in for you: at a quest giver, AetherGuide accepts every quest on your route and hands in every finished one, not just the step in focus, so a giver with three route quests takes one visit. Hand-ins go first, since they often open the next quest. Quests outside the route, quests you've skipped and quests you've done are left alone. Hold Shift to do it yourself, or turn it off in settings ("Take & Hand In Route Quests") or with `/ag auto`. Rewards are picked as before.
* Gear advisor: item tooltips (quest rewards, bags, vendors, loot) say when an item is an upgrade for your class ("upgrade, +18% over Ragged Leather Vest", or "upgrade at level 24"). When an upgrade you can wear lands in your bags, a small window offers to equip it once you're out of combat; "Not this one" stops it asking about that item. It uses the same stat weights as the reward picker, compares rings, trinkets and dual-wield weapons with your weaker one, weighs a two-hander against both hands, and never suggests an off-hand that would take your two-hander off. `/ag gear` turns it off and on (also in settings), and `/ag gear reset` brings back items you turned down.
* Endgame dashboard (`/ag endgame`): what each Endgame guide is for, reputation targets with how much reputation is left, a role for gear comparisons, and activities that fit your faction and level. Endgame steps you confirm yourself (checklists, enchants, boss kills) never tick off just because you walked past them. The Endgame pack loads when you pick one of its guides.
* The guide menu lists the campaign's guides before their route family loads; picking one loads it. The menu only draws the rows you can see, so long lists stay quick.
* Route sharing uses a new text format (AG2) that keeps every step field; AG1 text still imports.
* When a route update adds or removes steps, your place (and each route path's place) moves with the step you were on.
* Optional reference data packs: terrain, NPCs, risky areas, services, transport and possible endgame quest rewards, loaded only when needed, plus experimental routes you turn on with `/ag experimental enable`. The data packs are GPL-3.0 (see each pack's THIRD_PARTY_NOTICES.txt).
* Activity center (`/ag activities`, also `/ag professions`, `/ag extras`, `/ag classprogress`, `/ag dungeonprogress`): your professions with skill and cap, class training and quests for your level, dungeon walkthroughs with bosses killed, Forever crates and writs you can hand in now, and raid readiness. Picking a side task remembers where you were; `/ag returnactivity` takes you back.
* Profession guides follow your skill: learning a profession, training the next rank, reaching a skill target and going round a gathering loop until your skill is high enough (`/ag repeatstage`) tick off on their own. Craft and gather steps tick off when the items are in your bags.
* `/ag recipes` reads the recipes and materials from your open profession window; `/ag materials` adds up materials for several crafts.
* The Professions, Dungeons and classes and Forever extras packs load when you need them, and their guides are listed in the guide menu before they load. The Dungeons and classes pack loads when you enter a dungeon.
* Dungeon walkthroughs match bosses by their ID first. `/ag resetdungeon` clears a walkthrough's boss tracking by hand.

## v1.16.2
* Fixed: after you took a quest, the tracker could jump past the next pickup when two quest givers stood a few yards apart (for example at Sentinel Hill), so that quest looked skipped until later. Steps at the same place now keep the route's order; a quest giver that's really closer still comes first.

## v1.16.1
* Fixed: the tracker could stay invisible, with the minimap button and `/ag` doing nothing, if anything went wrong while the add-on started. The tracker now has a default spot from the start, start-up steps can't block each other, and showing the tracker always brings it on screen.
* The settings sliders no longer rely on Blizzard's options slider template.
* Closest task first: the tracker reads your quest log, skips steps you've already done anywhere in the stretch you're in, and points at the nearest thing you can do now: an objective for a quest you have, a turn-in that's ready, or a pickup. It stops at the next travel, flight, hearth, trainer or level-up step, so the route still moves through zones in order. Starting a route part-way through skips everything before your last completed turn-in, apart from quests still in your log. Objectives and turn-ins for quests you don't have are passed over, unless the route still has the pickup ahead of you. Steps you pick by hand (Next, Prev, the step list) stay in focus until they're done. Type `/ag smart` to go back to strict step-by-step order.
* Better quest tracking: AetherGuide reads every quest your character has turned in once at login and keeps it up to date, and guide pickups can carry their requirements (`pre`, `preNeed`, `excl`, `minLevel`). Closest task first uses them: a pickup whose earlier quests you skipped, or that another quest has closed off, is passed along with its turn-in, and pickups you're too low for wait instead of sending you to a giver who won't offer them.
* Fixed: the arrow's distance check errored on every refresh in WoW: Forever.
* The tracker is resizable: drag the grip in its bottom-right corner. It remembers the size, compact mode keeps the width, locking the tracker locks the size too, and `/ag reset` puts it back to the default size.
* You can hide the minimap button in settings or with `/ag minimap`. AetherGuide is still in the add-on compartment, and `/ag reset` brings the button back.
* Works with Fantasy Glass UI through its public API: the tracker takes your theme's colors and follows theme changes (`/ag fgui` turns that off and on), the current step and distance can go on Fantasy Glass UI's info bar, AetherGuide is on its Tools tab and in "Ask the guide", `/fgui ag` works like `/ag`, and the tracker joins Fantasy Glass UI's move mode. Without Fantasy Glass UI nothing changes. The old theme hook, which looked for names Fantasy Glass UI doesn't use, is gone.
* When a step is in another zone, the tracker says where above the note ("Head to Duskwood (44, 66)"). On another continent it says so ("Travel to Duskwood in the Eastern Kingdoms") and shows the zone name where the distance would be, since the arrow can't point across the sea.
* When something goes wrong, AetherGuide reports it once, tells you in chat, and keeps running, instead of repeating the error every frame.
* `/ag bug` (or Bug Report in `/ag inspect`) opens a report to copy and send us: versions, your character and position, the guide and step, quest state and the last errors.
* Route packs can check the engine version (`AetherGuide.ENGINE_VERSION`, 11601 for 1.16.1) and ask you to update.
* A one-time chat tip on first login explains closest task first, `/ag smart` and `/ag bug`.
* Closest task first no longer gets stuck on a travel, flight path, hearth, trainer or optional step once you've moved on to quests later in the route.
* Escape closes AetherGuide's windows.
* Quest objectives refresh when your quest log changes, instead of ten times a second.
* Steps that track one objective of a quest also work on non-English game clients: they match by the objective's type and place when its English name doesn't match (`objectiveType`, `objectiveSlot`).
* Skipped a step by mistake? `/ag unskip` brings back the last one, and going back to a skipped step with < Prev or the step list brings it back too.
* Objective progress shows its count once ("Iron Pike: 5/5"), not twice.
* AetherGuide has a home on the Fantasy Glass UI and Warcrest Discord: `/ag discord` shows the invite to copy, and bug reports point there.
* New AetherGuide icon on the minimap button and in the add-on list.
* Fixed: the settings layout buttons (Minimalist, Full, High-Contrast) errored when clicked.
* AetherGuide's windows (settings, import, export, inspector) now draw above the character sheet and the world map, with a solid background.
* In compact mode, quest objectives show on one line inside the tracker instead of below it.

## v1.16.0
* Steps can be marked `gameWaypoint`: the arrow, waypoint and distance follow the quest's own map marker from the game (`C_QuestLog.GetNextWaypoint`), falling back to the step's coordinates. COMPLETE steps marked this way may leave out coordinates, and `/ag validate` accepts them. Used by the campaign's routes through the new Forever zones.
* Starter routes now include the class quests for each zone's races, up to level 12: letters to your trainer, the level 4 class quests and the level 10 chains (hunter pets, warlock pets, shaman totems, warrior and priest quests). You only see your own class's steps.
* New step types: `TRAVEL` now finishes on arrival, plus `FLY` (learn a flight path), `HEARTH` (bind or use), `TRAIN` (visit a trainer), `GRIND` (reach a level) and `BUY` (have an item).
* Steps can be limited to a `class`, `race` or `faction`; steps that don't apply are skipped.
* Quest rewards can be picked automatically per class with `rewardByClass`.
* When a route quest offers a reward choice, AetherGuide takes the best one for your class, scored from the items' stats and skipping gear your class can't wear. Turn it off in settings or with `/ag rewards`.
* The tracker shows a clear header for non-quest steps, and map pins have colors for the new types.
* `/ag validate` checks GRIND levels, BUY items and class names.
* Lua export keeps the new step fields.

## v1.15.0
* First release from this repository. Engine and free starter routes as of v1.15.
* AG1 strings now use `~` between header fields (older `|` strings still import).
* Route validator: removed the `>= 90000` quest ID check (Forever uses 9xxxx IDs), added `placeholder = true` step detection, and flags the placeholder Zephras Isle map ID 1600.
* Zephras Isle: *The Anchors of Zephras* (#94414) now starts, completes and turns in at Halaan Hawk-Eye's tower in Thendal Village; Horde routes renamed to Skyshaper and hand off to The Barrens campaign.
* Teldrassil: optional travel step toward Darkshore at the end of the route.
* Starter pack title now carries the Fantasy Glass branding.
* Zephras Isle steps now use the island's real map ID (2521), so waypoints, map pins and the zone suggestion work there.
