# AetherGuide 10.1.3

Another fix for the "script ran too long" error.

* **Fix:** no more "script ran too long" error from the "Worth doing now" line under the step. Its suggestions are now gathered in the background, a few at a time, and monster data loads in small pieces instead of all at once.

---

# AetherGuide 10.1.2

A fix for an error some players saw when the guide moved to a new step.

* **Fix:** no more "script ran too long" error when the guide moves to a new step. The water tip and the "rules out" line for a quest no longer do their slow setup during the step change: they are worked out in the background and appear a moment later.

---

# AetherGuide 10.1.1

A fix for an error some players saw while following the arrow.

* **Fix:** no more "Unknown palette role: warning" error when the arrow can't take you straight to the next step. The arrow and its distance show in the warning colour again, and follow the colour-blind palettes.

---

# AetherGuide 10.1.0

AetherGuide is free. The add-on, the 12–60 campaign and every guide pack now come in this one download.

* **Free:** the campaign (levels 12 to 60, Alliance and Horde) and every guide pack (professions, endgame, dungeons and classes, Forever extras, gold, battlegrounds, mounts and pets, explorer, treasure and world events) are in the `AetherGuide_Content` folder of this download. Nothing to buy, no account.
* **New logo:** cut like a Fantasy Glass gem.

Updating by hand? Replace both folders, `AetherGuide` and `AetherGuide_Content`. Your progress and settings are kept.

---

# AetherGuide 10.0.1

Every mark on the world map is small again, at any zoom.

* **Small map marks everywhere:** herb and ore nodes, the best kill spot and wanderers are small round dots instead of big squares. The gathering heat and hardcore incidents are dots too. Places, map secrets, recipe vendors, boats, the safe spot and hazards keep their pin size on screen however far you zoom.

---

# AetherGuide 10.0.0

Smaller map marks, objective steps that point where you do them, a gentler start for new players, smarter shopping and better group play. `/ag help` lists every command by topic.

Highlights:

* **Map marks:** small round marks that keep their size on screen at any zoom. Vendors and trainers only when you search for one, or always (`/ag map`); the guide's next 15 steps with overlapping marks merged; quest objective marks instead of the green squares (Off, Current step or All my quests); smaller item-start markers.
* **Objective spots:** 250 "do the objectives" steps that pointed at the quest giver now point where the objective is done, from Murkdeep in Darkshore to Riverglades, Mount Hyjal and Shen'dralas, with notes that say what to do.
* **New players:** a short tour of the Glass look, a start-here choice, picking up where your character already is, help on every Glass page, settings in Basic and Advanced, and a "What's new" card.
* **Shopping:** what each vendor sells, bank items counted in every list, "remind me at the next town", vendors grouped by town (click one for a waypoint), the zone list when you arrive, and food and ammo top-ups that can just suggest.
* **Map and travel:** dungeon entrance maps, a route preview over the zone's art, an arrow size option, and flight tips and "time left" that count the wait and the walk.
* **Group play:** shared progress on kill and collect steps, a catch-up tip, a group shopping list for the next zone, and "Level together" with duo sync.
* **Quicker and easier to read:** faster logins (each client loads only its own language), German and Russian checked to fit at 1280x720, and the current step read aloud (`/ag speak`).

Saved variables from 7.0, 8.0 and 9.0 upgrade with your progress and settings kept.

---

# AetherGuide 9.0.0

260 items: 60 corrections to the 8.0 Legacy features and 200 new ones. Anything that records your play or shares it is off until you turn it on, stays on your computer and is capped in size. `/ag help` lists every command by topic.

Highlights:

* **Modern Glass:** a new, calmer look for the dashboard and tracker: Today (your current objective, guide sections, route preview, up next), Guides (the leveling campaign in order, previews, short chapter names and descriptions) and Tools (Play, Plan, Review). `/ag glass off` brings back the classic look.
* **The tracker:** smaller and clearer, one danger line per risk, the arrow just above it, a menu to move, lock, snap and resize it, and a shopping list when the guide takes you into a new zone.
* **What to buy:** every list of things to buy says how many you need and where: a vendor, or the Auction House with the last price you saw.
* **Helpful hints:** bag space before a zone, several turn-ins in one place, time left at your pace, hearthstone and flight tips, a dungeon when you have its quests, and your duo partner's step. All of it only advises, and each can be turned off.
* **Easier to use:** larger text up to 1.5x, keyboard use, colours checked for contrast, and a short bug report to paste (`/ag bug`).
* **Guides you can check:** what backs each step and where it came from (`/ag report evidence`), step reports without your name, and a fix tried on a copy first (`/ag report fix`).
* **Steadier and quicker:** big data loads a piece at a time, a feature that keeps failing turns itself off, and `/ag perf live` measures your logins, memory and frame times.
* **Leveling:** the experience of the hand-ins ahead (`/ag pace range`), checkpoints that keep your place when the route changes (`/ag campaign checkpoints`) and careful Hardcore plans (`/ag risk lock`).
* **Professions and gold:** materials set aside for your projects (`/ag reserve`), fishing and gathering tools (`/ag fishing`) and endgame plans for your role (`/ag endgame`).
* **Your data:** its size, how long history is kept and your progress to export or bring back (`/ag savedata`); settings by section (`/ag settings export`).
* **Community and support:** shared routes keep their author, licence and game build (`/ag studio community`); known issues and help after an update (`/ag changes issues`).

Saved variables from 7.0 and 8.0 upgrade with your progress and settings kept, and damaged ones are repaired.

---

# AetherGuide 8.0.0 "Legacy"

250 new features in four parts: 8.0 Foundation, 8.1 Mastery, 8.2 World Progression and 8.3 Living Adventure. Anything that records your play or shares it is off until you turn it on, stays on your computer and is capped in size. `/ag help` lists every command by topic.

Highlights:

* **Guides you can trust:** every fact says how sure it is, guides are checked and scored, and the studio repairs and compares guide versions (`/ag studio`).
* **Leveling:** the Leveling Lab simulates routes and compares ways to level (`/ag lab`); your rested XP (`/ag rested`) and the chapters of the guide you're on (`/ag chapters`).
* **Your class and safety:** class lessons (`/ag academy`), enemies and how to get ready (`/ag combat`), and how risky the next stretch is on Hardcore (`/ag risk`).
* **Professions and supplies:** the workshop (`/ag workshop`), your bags by purpose (`/ag inventory`) and your errands in town in the best order (`/ag town`).
* **Help:** setup, tours and help in one place (`/ag setup`), and more about any step (`/ag explain`).
* **Other add-ons** can extend AetherGuide through a documented API (`/ag extensions`).

The version is now the same everywhere (it said 7.0.2), and `/ag version` and the bug report give the exact build you have installed, so a test build such as 8.0.0-test13 can be told apart from the release.

---

# AetherGuide 7.0.2

Fixes for 7.0.1:

* The bug report showed the race and class as "nil", and "Campaign 4.5.0" instead of the 7.0 content's version.
* When the game blocks something AetherGuide does, the bug report now says where in AetherGuide the call came from, so a block the game names UNKNOWN() can be traced. The chat message no longer says "in combat" when you weren't.

---

# AetherGuide 7.0.1

Fixes for 7.0.0 "Ascension":

* An error loop after logging in ("C stack overflow"), set off by reading the game's calendar for world events.
* The Talents button on the dashboard's class card did nothing on some game clients; when it can't open the talent window it now says to press N.
* An error about a "secret" value while going the wrong way: the game hides the player's speed on newer clients.

---

# AetherGuide 7.0.0 "Ascension"

100 new features in ten areas. Anything that records your play or shares it with your group is off until you turn it on, stays on your computer and is capped in size. `/ag help` lists every command by topic.

Highlights:

* **What to do next:** the Adventure Director ranks everything worth doing now and says why (`/ag next`); what holds you back (`/ag blockers`), your own campaign (`/ag mycampaign`) and your week (`/ag calendar`).
* **Quests:** one card for everything about a quest (`/ag quest`), a quest map, conflicts, a quest log plan, reputation and XP ahead, and help when a quest fails.
* **The world:** encyclopedia, town directory, regions, world events, a passport, terrain, gathering, where to explore next and world feats.
* **Your character:** development tree, gear paths and sets, power over time, abilities, talent builds, resistances, preparation checklists, alts and a portfolio (`/ag character`).
* **Reputation and collections:** reputation center (`/ag reps`), mounts, pets and rare drops (`/ag collect`), an equipment journal and a recipe atlas.
* **Dungeons and raids:** your dungeon plan, an instance knowledge center (`/ag instance`), boss preparation, role readiness, what to bring, a loot plan, run stats and a raid journal.
* **Market:** how sure each price is, gold to make (`/ag market`), a balance sheet, crafting portfolio, break-even, farming mix and price replay.
* **Your story:** chronicle, memory book, zone stories, your own feats, a legacy across characters and statistics cards.
* **Route studio:** chains, batch edits, templates, merge, differences, test players, a reference check and publishing (`/ag studio`).
* **Interface:** one search and a Knowledge Center (`/ag know`), suggestion feedback, notice rules, workspaces and Getting started (`/ag tour start`).
* Translated into all nine languages the add-on supports.

The full list is on the website's changelog page.
