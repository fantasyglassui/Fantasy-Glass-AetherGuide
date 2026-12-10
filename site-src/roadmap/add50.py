"""Adds the 5.0 plan (150 ideas, numbered 5001-5150) to roadmap.json. Run once;
it refuses to add an idea number that's already there.

    python3 site-src/roadmap/add50.py && python3 site-src/roadmap/build.py
"""
import json
import pathlib

P = pathlib.Path(__file__).resolve().parent / "roadmap.json"
A, C = "addon", "campaign"
K, S, M = "packs", "site", "community"

# (number, group, pack or None, title, what it does for the player)
IDEAS = [
    # Phase 1: core architecture
    (1, A, None, "One version everywhere", "The add-on, the campaign, every pack and your saved data always agree on versions, and you're told plainly when one is out of date."),
    (2, A, None, "Pack loading checks", "Before a pack loads, AetherGuide checks it has what it needs, so a missing or old file gives a clear message instead of errors."),
    (3, A, None, "Safe loading", "If part of a pack fails while loading, it's set aside and everything else keeps working."),
    (4, A, None, "Spread-out loading", "Heavy work at login is split into small pieces, so logging in and loading screens don't stutter."),
    (5, A, None, "One event hub", "Game events are handled once and shared, instead of many features each listening for the same thing."),
    (6, A, None, "Features that talk properly", "The big parts of AetherGuide (tracker, arrow, dashboard, packs) talk through one set of rules, which makes bugs rarer and fixes faster."),
    (7, A, None, "Knows your game version", "Checks which features your WoW: Forever client supports and quietly turns off anything that can't work."),
    (8, A, None, "One broken feature, not all", "A feature that breaks turns itself off and says so, without taking the tracker or anything else down with it."),
    (9, A, None, "Settings that check themselves", "Every setting knows its allowed values, so a bad or old saved value is fixed instead of causing errors."),
    (10, A, None, "Dependency map", "A built-in map of how the add-on's parts depend on each other, so loops and dead code are caught before a release."),
    # Phase 2: performance
    (11, A, None, "Adapts to your computer", "Background work slows down on busy or slower computers and speeds up when there's room."),
    (12, A, None, "Faster guide search", "The list of every guide is built a little at a time, so opening search never freezes the game."),
    (13, A, None, "Never-stale numbers", "Distances, times and routes are worked out again whenever the guide or your position changes, never shown from an old copy."),
    (14, A, None, "Quieter while idle", "Updates slow down when you're standing still, on a flight or away from the keyboard."),
    (15, A, None, "Smooth long lists", "The dashboard draws only the guides you can see, so lists of hundreds of guides scroll smoothly."),
    (16, A, None, "Reused frames", "Buttons, icons and map pins are reused instead of made again, so memory stays low on long sessions."),
    (17, A, None, "Memory by part", "/ag perf shows how much memory each part and each pack uses."),
    (18, A, None, "Smaller packs", "Repeated text and positions in guide data are stored once, so packs take less memory and load faster."),
    (19, A, None, "Low-resource mode", "One switch for older computers: less background work, fewer effects, the tracker and arrow still work."),
    (20, A, None, "Built-in profiler", "See loading time, memory and the time each feature takes, to find what's slowing your game."),
    # Phase 3: intelligent guide engine
    (21, A, None, "Smarter next guide", "When a guide ends, the next one is picked from your level, where you are, your gear and what you've done."),
    (22, A, None, "Routes that adapt to your level", "Gained levels faster than planned? The route skips what's now too low and moves you ahead."),
    (23, A, None, "Missed quest recovery", "Skipped a quest or can't get one? AetherGuide says how to get back on track."),
    (24, A, None, "Replacement quests", "When a quest can't be done, a checked alternative nearby takes its place."),
    (25, A, None, "Plans for the time you have", "Say how long you can play and get a plan that ends at a good stopping point."),
    (26, A, None, "Balanced routes", "Routes weigh experience, travel, rewards, danger and time together, not just speed."),
    (27, A, None, "Guide difficulty", "Each guide says how hard its fights are and what to prepare before you start."),
    (28, A, None, "Pick up where you left off", "Checkpoints in every guide, so coming back after a break, a death or a different character never loses your place."),
    (29, A, None, "Requirements first", "Before suggesting something, AetherGuide checks you meet its level, quest and reputation needs."),
    (30, A, None, "How sure a step is", "Each guide and step shows whether it was checked against the quest data, played in game, or written by hand."),
    # Phase 4: content quality
    (31, C, "Campaign", "Every guide reviewed", "All 870 guides looked at one by one, with what was found and fixed written down."),
    (32, C, "Campaign", "Quest chain checks", "Every quest chain, level requirement and faction limit checked, so you're never sent to a quest you can't take."),
    (33, C, "Campaign", "Position checks", "Quest giver and objective positions compared with the game data, so the arrow points at the right spot."),
    (34, C, "Campaign", "Clearer steps", "Vague notes rewritten so each step says exactly what to do and where."),
    (35, C, "Campaign", "Objectives grouped", "Nearby objectives done together, so you don't walk back and forth."),
    (36, C, "Campaign", "No wasted steps", "Steps that add nothing, like a second trip to the same place, found and removed."),
    (37, C, "Campaign", "Other ways to finish", "Hard objectives come with a checked easier way, like a different spawn or a group tip."),
    (38, C, "Campaign", "Before you start", "Each guide lists what to bring: items, gear, supplies and quests to have done."),
    (39, C, "Campaign", "Guide summaries", "At the end of a guide: the rewards you got, the experience gained and what you unlocked."),
    (40, C, "Campaign", "Where each step comes from", "Every step records its source, the game version it was checked on and when."),
    # Phase 5: navigation and travel
    (41, A, None, "Travel network", "Walking, flight paths, boats and zeppelins joined into one map AetherGuide plans with."),
    (42, A, None, "Less travel across zones", "Whole guide sequences planned to cut travel between zones, not just within one."),
    (43, A, None, "Real paths", "The arrow follows paths you can actually walk, round cliffs and water, instead of straight lines."),
    (44, A, None, "Flight path advice", "The best flight connections, and which new flight paths are worth picking up on the way."),
    (45, A, None, "Where to set your Hearthstone", "Advice on where to bind, based on where the route goes next."),
    (46, A, None, "Is it worth the gold?", "Compares a flight's cost with the time it saves."),
    (47, A, None, "Better directions indoors", "More caves, buildings and dungeons with floor-by-floor directions."),
    (48, A, None, "Going the wrong way", "A gentle nudge when you seem to be heading away from your objective."),
    (49, A, None, "Back on route", "Left the route? AetherGuide works out the best way back instead of pointing at the old step."),
    (50, A, None, "How sure the path is", "The arrow shows whether the path is checked, estimated or incomplete."),
    # Phase 6: professions
    (51, K, "Professions", "Checked 1-300 profession guides", "Every profession from 1 to 300, with each stage checked against the game's recipes."),
    (52, K, "Professions", "Crafting plan that keeps up", "The next recipe to make changes as your skill and bags change."),
    (53, K, "Professions", "Where every recipe comes from", "Trainers, vendors, quests and drops for every recipe, checked."),
    (54, K, "Professions", "Cheaper recipe swaps", "When a material is dear or scarce, a cheaper recipe that gives the same skill."),
    (55, K, "Professions", "Will it make gold?", "What a craft costs to make against what it sells for, from your own auction scans."),
    (56, K, "Professions", "Farm what you need", "Crafting plans link straight to the gathering routes for their materials."),
    (57, K, "Professions", "Specialization advice", "Compare specializations: what each needs, what it gives and its recipes."),
    (58, K, "Professions", "Professions that work together", "See which professions need each other's materials, for picking a pair."),
    (59, K, "Professions", "One shopping list", "All the materials for your goals in one list, with what you already have taken off."),
    (60, K, "Professions", "Profession progress", "Your skill milestones, what's left to buy, missing recipes and what to do next."),
    # Phase 7: gathering and economy
    (61, K, "Professions", "Smarter gathering routes", "Routes picked from your skill, where you are and where nodes really are."),
    (62, A, None, "Better gathering heat map", "The heat map shows how many times each spot was seen, so you know how sure it is."),
    (63, K, "Professions", "Fishing spots", "Where to fish for a given fish at your skill, from what players have caught."),
    (64, K, "Gold maker", "Gold an hour", "Expected and real gold an hour for farms, crafts and quests."),
    (65, A, None, "Farming sessions", "Tracks what you gathered, its value, what you spent and for how long."),
    (66, K, "Gold maker", "Price history", "How an item's price has moved, from your own auction scans."),
    (67, K, "Gold maker", "How fresh a price is", "Prices show when they were seen, and say so when they're old or there are too few."),
    (68, A, None, "Useful vendors nearby", "Vendors near you worth a visit, and whether buying beats crafting or farming."),
    (69, K, "Gold maker", "Daily gold plan", "A short plan for today's gold, based on your professions and level."),
    (70, K, "Gold maker", "Risky prices", "Warns when a price swings a lot, an estimate is shaky or a craft is expensive."),
    # Phase 8: dungeons and endgame
    (71, K, "Dungeons and classes", "Full dungeon walkthroughs", "Every dungeon from the door to the last boss, step by step."),
    (72, K, "Dungeons and classes", "Dungeon paths", "Checked floor changes and the way from boss to boss in every dungeon."),
    (73, K, "Dungeons and classes", "Boss loot", "What every boss drops, checked, across all dungeons and raids."),
    (74, K, "Dungeons and classes", "Dungeon quests before you go", "Which dungeon quests you can take, and where, before you zone in."),
    (75, K, "Dungeons and classes", "Boss tactics", "What each boss does, where to stand and what to bring."),
    (76, K, "Dungeons and classes", "By role", "Separate notes for tanks, healers and damage."),
    (77, K, "Dungeons and classes", "Dungeon plan", "Quests, bosses and gear goals for a dungeon in one plan."),
    (78, K, "Endgame", "Attunement helper", "Tracks every attunement step and says what to do next."),
    (79, K, "Endgame", "Raid ready check", "Gear, consumables, attunements and boss prep checked in one place."),
    (80, K, "Endgame", "What to do at 60", "A path from your first day at 60 through everything endgame has."),
    # Phase 9: hardcore
    (81, A, None, "Quest danger ratings", "Each quest and objective rated by how often it kills players, from real evidence."),
    (82, A, None, "Dangerous enemies", "A list of elites and roaming monsters that kill players, named where they walk."),
    (83, C, "Campaign", "Safer route choices", "Checked safer alternatives where the Hardcore route meets real danger."),
    (84, A, None, "Safer travel", "Travel advice that avoids dangerous areas when a safer way exists."),
    (85, A, None, "What to bring", "Potions, food and bandages to have before a hard quest or dungeon."),
    (86, A, None, "Danger ahead", "A warning as you near a known dangerous spot."),
    (87, A, None, "Gear check", "Says when your gear is behind for a hard quest, before you start it."),
    (88, A, None, "Escape routes", "Where to run, where that's known for sure, for risky steps."),
    (89, A, None, "Hardcore style", "Choose careful, balanced or bolder advice for Hardcore."),
    (90, A, None, "Close calls", "Optionally record close calls and deaths, so dangerous spots get better warnings."),
    # Phase 10: class and gear
    (91, K, "Dungeons and classes", "Leveling by class", "Questing advice for each class: what to skip, what to group for, what suits you."),
    (92, K, "Dungeons and classes", "Advice for your spec", "Leveling advice that changes with the spec you picked."),
    (93, K, "Dungeons and classes", "Class quests explained", "Which class quests matter and what you need before each."),
    (94, A, None, "Training planner", "Which trainer visits and spell ranks are worth the gold at each level."),
    (95, K, "Dungeons and classes", "Talent explanations", "Why each talent is picked at each step of a build."),
    (96, A, None, "Gear upgrades you can get", "Upgrades you can reach at your level: quests, dungeons, crafts and vendors."),
    (97, A, None, "Quest reward comparison", "Quest rewards compared for your class and spec, with the reason for the pick."),
    (98, K, "Endgame", "Gear plan before raids", "Goals for your gear before you start harder dungeons and raids."),
    (99, A, None, "Weapon skills", "Where to train a weapon skill and the best places to raise it."),
    (100, A, None, "Character overview", "One page with what your character is missing, what's unlocked and what to do next."),
    # Phase 11: interface
    (101, A, None, "Dashboard 2.0", "A home screen built around what you're doing right now."),
    (102, A, None, "Quick search for everything", "One box to find any guide, setting, command or tool."),
    (103, A, None, "Side panel that fits the moment", "Shows the tools for what you're doing: questing, a dungeon, crafting or traveling."),
    (104, A, None, "Your tracker, your way", "Choose the tracker's size, layout, how much it shows and how it behaves."),
    (105, A, None, "Minimal mode", "Only the step and the arrow, nothing else."),
    (106, A, None, "Dashboard widgets", "Pick which panels your dashboard shows and where."),
    (107, A, None, "Progress timeline", "A timeline of what you've done, what you're on and what's coming."),
    (108, A, None, "One place for notices", "Warnings, suggestions, guide updates and finished guides gathered in one list."),
    (109, A, None, "More accessible", "Better contrast, text scaling, keyboard control and signals that don't rely on colour."),
    (110, A, None, "Deeper Fantasy Glass UI look", "Matches Fantasy Glass UI more closely when you have it, and still looks right on its own."),
    # Phase 12: personalization
    (111, A, None, "Playstyle profiles", "Casual, completionist, speed or Hardcore: advice tuned to how you play."),
    (112, A, None, "Learns what you like", "Suggestions get better from the guides you pick and skip, kept on your computer only."),
    (113, A, None, "Several goals at once", "Level, raise a profession, gear up and make gold, planned together."),
    (114, A, None, "Session planner", "Realistic goals for a short or a long session."),
    (115, A, None, "Relevant guides first", "Guides you can start now and that suit you come first."),
    (116, A, None, "Time predictions", "How long a guide will take you, from your own pace."),
    (117, A, None, "Welcome back", "After a break: what changed, what you missed and what to do next."),
    (118, A, None, "Your own goals", "Add your own goals and steps alongside the guides."),
    (119, A, None, "Reminders you choose", "Optional reminders for things you want to remember, like cooldowns or events."),
    (120, A, None, "Why this suggestion", "Every suggestion says why it was made."),
    # Phase 13: website (built in December)
    (121, S, None, "Guide catalog", "Search every guide on the website: free, campaign and packs, with levels, steps and badges."),
    (122, S, None, "Feature explorer", "Pick how you play on the website and see the features that matter, with how to turn each on."),
    (123, M, None, "Route review", "Shared routes are checked by the add-on's own rules and by hand before they show."),
    (124, M, None, "Route studio", "Make and edit routes on the website, checked as you go, ready to import in game."),
    (125, M, None, "Route exchange", "Share and import routes, each checked before it's listed."),
    (126, S, None, "Bug report page", "Turns /ag bug into a post for Discord or GitHub, with personal details taken out first."),
    (127, M, None, "Corrections", "Say on the website where a step is wrong, and see what was confirmed and fixed."),
    (128, S, None, "Clear roadmap statuses", "Each roadmap status says exactly when an idea moves on."),
    (129, S, None, "Help pages", "Searchable help for setup, settings and problems, with every command and setting."),
    (130, A, None, "Checked and played badges", "Guides show whether they were checked against the quest data and played in game, on the website and in the add-on."),
    # Phase 14: localization and reliability
    (131, A, None, "Every word translatable", "A check that finds any text on screen that skips the translations."),
    (132, A, None, "Better translations", "Native speakers review each language."),
    (133, A, None, "Translation format checks", "Catches translations that would show a wrong number or break a line."),
    (134, A, None, "Fits in every language", "Checks that longer languages don't spill out of buttons and windows."),
    (135, A, None, "Works with other add-ons", "Known clashes with other add-ons are spotted and handled safely."),
    (136, A, None, "Game version differences", "Differences between game versions handled in one place, so updates break less."),
    (137, A, None, "Safe upgrades", "Your settings and progress are carried over through every update."),
    (138, A, None, "Damaged data repair", "Broken saved data is repaired or set aside without resetting everything."),
    (139, A, None, "Safe start", "If a part fails, AetherGuide starts with the essentials and says what was turned off."),
    (140, A, None, "Combat rules check", "A review that nothing tries what the game blocks in combat."),
    # Phase 15: testing and release
    (141, A, None, "More automatic tests", "Tests that cover every major part of the add-on before each release."),
    (142, A, None, "Guides that make sense", "Tests that check what a guide means, like order and requirements, not just its format."),
    (143, A, None, "Tested for failure", "Parts are broken on purpose in testing to prove the rest recovers."),
    (144, A, None, "No slowdowns between versions", "Loading time, memory and speed compared with the last release before it goes out."),
    (145, A, None, "Same files every build", "Every download is built the same way, every time."),
    (146, A, None, "Checked downloads", "Each release's files, versions and contents are checked before it goes out."),
    (147, A, None, "Data sources listed", "Where every piece of outside data comes from, its version and its licence."),
    (148, A, None, "In-game test runs", "A set of test runs inside the game for questing, dungeons, professions and more."),
    (149, A, None, "Install and upgrade checks", "Fresh installs and upgrades from older versions tested every release."),
    (150, A, None, "Release gates", "A release can't go out until its tests and checks pass."),
]
DONE_SITE = {121, 122, 123, 124, 125, 126, 127, 128, 129}


def main():
    d = json.loads(P.read_text(encoding="utf-8"))
    have = {i["n"] for i in d["ideas"]}
    new = []
    for n, group, pack, title, text in IDEAS:
        num = 5000 + n
        if num in have:
            raise SystemExit(f"idea {num} is already on the roadmap")
        idea = {"n": num, "group": group, "status": "ready" if n in DONE_SITE else ("progress" if n == 130 else "planned"),
                "version": "4.5" if n in DONE_SITE else "5.0", "title": title, "text": text}
        if pack:
            idea["pack"] = pack
        new.append(idea)
    assert len(new) == 150
    # One line per idea, the way the file is kept.
    raw = P.read_text(encoding="utf-8")
    end = raw.rindex("]")
    lines = ",\n".join("  " + json.dumps(i, ensure_ascii=False) for i in new)
    raw = raw[:end].rstrip() + ",\n" + lines + "\n " + raw[end:]
    P.write_text(raw, encoding="utf-8")
    json.loads(raw)
    print(f"Added {len(new)} ideas (5001-5150).")


if __name__ == "__main__":
    main()
