-- AetherGuide/Changes.lua
-- In-game changelog (roadmap, 4.0): /ag changes lists what each version
-- brought, newest first; /ag changes <version> shows one ("/ag changes 3.5").
-- The full notes are on the website's changelog page.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local CH = {}
Engine.Changes = CH

-- Newest first. Short lines, in a player's words.
CH.VERSIONS = {
    { "11.0", {
        "Completed quest objectives now use public /say. Change this with /ag announce.",
        "Remastered 11.0. Open Guides on the tracker to browse by category.",
        "Duplicate hand-ins are ignored. Multi-choice rewards start in manual mode.",
        "Old sharing settings do not authorize new broadcasts.",
    } },
    { "10.1", {
        "AetherGuide is free: the 12–60 campaign and every guide pack now come in the same download.",
        "A new logo, cut like a Fantasy Glass gem.",
    } },
    { "10.0", {
        "Map marks: small marks that keep their size at any zoom, for vendors and trainers (/ag map), the guide's next steps and your quest objectives.",
        "250 objective steps now point where the objective is done instead of at the quest giver, with notes that say what to do.",
        "New to the add-on? A short tour, a start-here choice, help on every Glass page and settings in Basic and Advanced.",
        "Shopping: what each vendor sells, bank items counted, a reminder at the next town and vendors grouped by town.",
        "Group play: shared kill and collect progress, a catch-up tip and a group shopping list for the next zone.",
        "Quicker logins, German and Russian checked to fit, and a step you can have read aloud (/ag speak).",
    } },
    { "9.0", {
        "Every step can show what backs it and where it came from (/ag report evidence); step reports export without your name, and a fix is tried on a copy first (/ag report fix).",
        "Steadier and quicker: big data loads a piece at a time, a feature that keeps failing turns itself off, and /ag perf live measures your logins, memory and frame times.",
        "Leveling: the experience of the hand-ins ahead (/ag pace range), checkpoints that keep your place when the route changes (/ag campaign checkpoints) and careful Hardcore plans (/ag risk lock).",
        "Professions and gold: materials set aside for your projects (/ag reserve), fishing and gathering tools (/ag fishing) and endgame plans for your role (/ag endgame).",
        "Your data: its size, how long history is kept, and your progress to export or bring back (/ag savedata); settings to copy by section, sealed so a damaged copy shows (/ag settings export).",
        "Shared routes keep their author, licence and the game build they're for (/ag studio community); known issues and help after an update (/ag changes issues).",
    } },
    { "8.0", {
        "Guides you can trust: every fact says how sure it is, guides are checked and scored, and the studio repairs and compares guide versions (/ag studio).",
        "The Leveling Lab: simulate routes and compare ways to level (/ag lab), your rested XP (/ag rested) and the chapters of the guide you're on (/ag chapters).",
        "Class lessons and tools (/ag academy), enemies and how to get ready (/ag combat), and how risky the next stretch is on Hardcore (/ag risk).",
        "Professions and supplies: the workshop (/ag workshop), your bags by purpose (/ag inventory) and the best order for your errands in town (/ag town).",
        "Your setup, tours and help in one place (/ag setup), and more about any step, with game words explained (/ag explain).",
        "Other add-ons can extend AetherGuide (/ag extensions), and workflows run several commands in one go (/ag flow).",
    } },
    { "7.0", {
        "The Adventure Director: everything worth doing now, ranked, with why (/ag next), what holds you back (/ag blockers) and your week (/ag calendar).",
        "Quests: one card for everything about a quest (/ag quest), quest conflicts, a quest log plan and help when a quest fails.",
        "The world: an encyclopedia (/ag places), a town directory, regions, a passport and where to explore next (/ag discover).",
        "Your character (/ag character), reputation (/ag reps) and collections of mounts, pets and rare drops (/ag collect).",
        "Dungeons and raids: everything about an instance (/ag instance), boss preparation and a raid journal; how sure each price is (/ag market).",
        "Your story: a chronicle, a memory book and your own feats; a route studio (/ag studio) and one search for everything (/ag know).",
    } },
    { "6.0", {
        "Navigation: turn-by-turn directions with landmarks (/ag gps), the journey ahead (/ag journey), detours worth taking and the way back to the route (/ag return).",
        "Quests: quests near you right now (/ag radar), reward forecasts, abandoned quests recovered and quests to do together (/ag combos).",
        "Exploring: a discovery journal, the atlas and zone mastery, treasure expeditions, rares by zone and the lore of each zone.",
        "Hardcore: a readiness score, hazards on the map, the safest way back after a death and risk against reward for each quest.",
        "Professions and gold: the workshop (/ag workshop), crafting projects, your wealth, gold goals and farming routes compared.",
        "Dungeons: an atlas, briefings, checklists and group guide sync; your activity, records and year in review (/ag activity).",
        "A guide studio to design, test and compare routes, a notebook, focus mode, and /ag review for the whole guide you're on.",
    } },
    { "5.0", {
        "Dashboard 2.0: panels you pick, one search box for everything, a progress timeline, one list for notices, and every setting in one place.",
        "A side panel with the tools for what you're doing, minimal mode, and a tracker you can size and lay out your way.",
        "Routes pick your next guide, skip what's too low, recover missed quests and say how sure each step is.",
        "Travel planned across flights, boats and zeppelins, real paths round cliffs, and a nudge when you head the wrong way.",
        "Safety: danger ratings from real evidence, dangerous patrols named, escape routes and a Hardcore style setting.",
        "Class tips for your spec (/ag classtips), why each talent is picked, your own goals (/ag goals) and a welcome back after a break.",
    } },
    { "4.5", {
        "The arrow shows more: a ring that fills as you finish objectives, a pulse when you arrive, red near danger, floor hints, and the way back to your body after a death.",
        "The dashboard replays guides you finished, filters guides by tags, lists guides you can finish in under an hour, and has its own key in Key Bindings.",
        "While questing: kill credit and quest loot left behind, hand-ins at one quest giver counted, chain progress, quest XP per minute, missed pickups and a full quest log warning.",
        "Travel: walk or fly advice, when to wait for your Hearthstone, mount reminders, boat times on the map and when swimming is shorter.",
        "Safety: a danger score and patrol warnings under the step, death reports (/ag deaths), and on Hardcore characters a safe spot for each step, a low health sound and an overpull warning.",
        "Comfort: lite mode, safe mode, reduced motion, colour-blind palettes, a dyslexia-friendly font, sound cues, a left-handed layout, and /ag help lists every command by topic.",
        "Settings have two new sections, Safety and hardcore and Professions, so each switch is where you'd look for it.",
    } },
    { "4.1", {
        "The dashboard's For you: the next three steps, picks for the time you have, your favorite and recent guides, and a Right now column.",
        "Start a route where it fits your level, from any level, and keep the quests already in your log.",
        "Busy zones are learned as you play and named under the step, and class trainer visits are a setting (Trainer visits, off at first).",
    } },
    { "4.0", {
        "/ag why explains why a step was skipped or ticked off.",
        "A death helper, rested XP, repair and timed-quest reminders, and how long the trip to the step takes.",
        "/ag alts shows all your characters; /ag pause, /ag goal, /ag now, /ag week and /ag loot help you plan.",
        "Your own notes, bookmarks and map pins; favorite guides; a key to target quest monsters.",
        "More tracker options: fade in combat, hide in cities or dungeons, meters, arrow only, snapping.",
    } },
    { "3.6", {
        "Dungeon walkthroughs follow bosses by the game's encounter IDs; boss lists for Forever's new dungeons.",
        "/ag dungeonroute shows a floor diagram; bosses show their listed and seen loot.",
        "Crafting guides from 1 to 300, and Cooking 1-300 with fish recipes.",
    } },
    { "3.5", {
        "New activity center pages: groups, battlegrounds, exploration, gold, events, travel and gear.",
        "A guide check (/ag guidecheck) and a skill-up planner (/ag recipeplan).",
        "Two folders instead of seventeen, a new Gold trim look, and the arrow in its own window.",
    } },
    { "3.0", {
        "Rebuilt starting zones, the whole of Zephras Isle, and the Skyborne journey.",
        "A split timer, a race card, where to log out, talent reminders and steps read aloud.",
        "14 glass themes, quest marks on nameplates, rares worth a detour and bank errands.",
    } },
    { "2.0", {
        "Smart travel: the quickest way there with flights, boats and your hearthstone.",
        "Quests taken and handed in for you, a gear advisor and the endgame dashboard.",
    } },
}

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- The entry for a version ("3.5", "3.5.1" both find 3.5), or nil. Pure.
function CH.Find(v)
    if not v then return nil end
    for _, e in ipairs(CH.VERSIONS) do
        if v == e[1] or v:sub(1, #e[1] + 1) == e[1] .. "." then return e end
    end
    return nil
end

local function PrintEntry(e)
    AetherGuide.Out(AetherGuide:ThemeText("|cffffd966") .. (L["Version %s"]):format(e[1]) .. "|r")
    for _, line in ipairs(e[2]) do AetherGuide.Out("  - " .. L[line]) end
end

Engine:RegisterSlash("changes", function(rest)
    -- 9.0 (9297, 9300): /ag changes issues and /ag changes migrate (CommunityContent.lua).
    local CC = Engine.CommunityContent
    if CC and CC.ChangesCommand and CC:ChangesCommand(rest) then return end
    local v = (rest or ""):match("(%d+[%.%d]*)")
    if v then
        local e = CH.Find(v)
        if not e then return Say((L["no notes for version %s here; the website has the full changelog."]):format(v)) end
        return PrintEntry(e)
    end
    Say(L["what each version brought, newest first (/ag changes <version> for one):"])
    for i = 1, math.min(3, #CH.VERSIONS) do PrintEntry(CH.VERSIONS[i]) end
    AetherGuide.Out("  " .. L["Older versions: /ag changes 3.0, /ag changes 2.0. The full notes are on the website."])
end, L["what each version of AetherGuide brought"])
