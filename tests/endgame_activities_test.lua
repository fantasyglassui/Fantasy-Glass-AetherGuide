-- 9.0 work order 27, endgame and repeatable activity planning (9241-9250):
-- the attunement checkpoint map, the reset board, timers with their sources,
-- the loadout worksheet, hand-in currencies, the route matrix, the event
-- card, the reward checklist, the group-size filter and the recap.
-- Run from the repo root: lua5.1 tests/endgame_activities_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "EndgameProgress.lua", "WorldBosses.lua",
    "EventCountdown.lua", "Ascension.lua", "WorldBook.lua", "WorldEventIntel.lua", "EndgamePlan.lua", "EndgameActivities.lua" })
local test, eq, E, player = H.test, H.eq, H.Engine, H.player
local EA = E.EndgameActivities
print("AetherGuide 9.0: endgame and repeatable activity planning")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
local said = {}
E.Print = function(_, t) said[#said + 1] = tostring(t) end
AetherGuide.Out = function(t) said[#said + 1] = tostring(t) end
local function heard(part)
    for _, l in ipairs(said) do if l:find(part, 1, true) then return true end end
    return false
end
local function has(text, part, m) if not tostring(text):find(part, 1, true) then error((m or "") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end end

-- A small attunement in the pack's shape: 2 needs 1, 3 needs 2, 4 needs 3
-- and an optional side quest 5.
local attune = {
    id = "endgame_alliance_test_attune", title = "Test attunement", pack = "endgame", kind = "endgame", purpose = "attunement",
    faction = "Alliance", minLevel = 55, maxLevel = 60, category = "Endgame pack",
    steps = {
        { action = "ACCEPT", questId = 1, zoneMapId = 1428, x = 1, y = 1, groupSize = 5, note = "Group quest: Accept First Steps from Someone." },
        { action = "TURNIN", questId = 1, zoneMapId = 1428, x = 1, y = 1, groupSize = 5, note = "Group quest: Turn in First Steps to Someone." },
        { action = "ACCEPT", questId = 2, zoneMapId = 1428, x = 1, y = 1, pre = { 1 }, preNeed = 1, note = "Accept Second Steps from Someone." },
        { action = "TURNIN", questId = 2, zoneMapId = 1428, x = 1, y = 1, note = "Turn in Second Steps to Someone." },
        { action = "ACCEPT", questId = 3, zoneMapId = 1428, x = 1, y = 1, pre = { 2 }, note = "Accept Third Steps from Someone." },
        { action = "TURNIN", questId = 3, zoneMapId = 1428, x = 1, y = 1, note = "Turn in Third Steps to Someone." },
        { action = "ACCEPT", questId = 5, zoneMapId = 1428, x = 1, y = 1, optional = true, note = "Accept A Side Errand from Someone." },
        { action = "ACCEPT", questId = 4, zoneMapId = 1428, x = 1, y = 1, pre = { 3 }, note = "Accept The Key from Someone." },
        { action = "TURNIN", questId = 4, zoneMapId = 1428, x = 1, y = 1, note = "Turn in The Key to Someone." },
    },
}
assert(E:RegisterGuide(attune))
local raid = {
    id = "endgame_raid_test_core", title = "Test Core raid walkthrough", pack = "endgame", kind = "walkthrough", purpose = "raid_walkthrough",
    faction = "Both", dungeon = "Test Core", instanceId = 409, raidSize = 40, category = "Endgame pack",
    steps = { { action = "TRAVEL", zoneMapId = 1427, x = 1, y = 1, optional = true, note = "Entrance." } },
}
assert(E:RegisterGuide(raid))
local prep = {
    id = "endgame_alliance_test_prep", title = "Test raid prep", pack = "endgame", kind = "endgame", purpose = "raid_preparation",
    faction = "Alliance", category = "Endgame pack",
    steps = {
        { action = "ACQUIRE", itemId = 13457, count = 5, zoneMapId = 1427, x = 1, y = 1, note = "Fire protection potions." },
        { action = "BUY", itemId = 13457, count = 10, zoneMapId = 1427, x = 1, y = 1, note = "More of them." },
        { action = "EQUIP", itemId = 16058, zoneMapId = 1427, x = 1, y = 1, note = "A ring." },
        { action = "CHECKLIST", zoneMapId = 1422, x = 1, y = 1, optional = true, repTurnins = {
            { questId = 5402, factionId = 529, rep = 25, items = { { 12840, 20 } } },
            { questId = 5218, factionId = 529, rep = 25, items = { { 13320, 1 }, { 14047, 4 } } } }, note = "Optional, repeatable." },
    },
}
assert(E:RegisterGuide(prep))
local zg = {
    id = "endgame_alliance_test_zg", title = "Test ZG", pack = "endgame", kind = "endgame", purpose = "reputation", faction = "Alliance",
    category = "Endgame pack",
    steps = {
        { action = "ACQUIRE", itemId = 13457, count = 2, zoneMapId = 1427, x = 1, y = 1, note = "Potions." },
        { action = "CHECKLIST", zoneMapId = 1422, x = 1, y = 1, optional = true, repTurnins = {
            { questId = 5402, factionId = 529, rep = 25, items = { { 12840, 20 } } } }, note = "The same hand-in, listed again." },
    },
}
assert(E:RegisterGuide(zg))
local horde = { id = "endgame_horde_test", title = "Horde only", pack = "endgame", faction = "Horde", category = "Endgame pack",
    steps = { { action = "ACCEPT", questId = 99, zoneMapId = 1, x = 1, y = 1 } } }
assert(E:RegisterGuide(horde))
player.level = 60

local function Look(done, conf)
    return { done = function(q) return done[q] == true end, confirmed = function(q) return (conf or {})[q] == true end }
end

---------------------------------------------------------------------------
-- 9241
---------------------------------------------------------------------------
test("9241 the map shows each quest with what it needs first, seen done against marked by you", function()
    local nodes = EA.Checkpoints(attune, Look({ [1] = true }, { [2] = true, [1] = true }))
    eq(#nodes, 5, "five quests, each once")
    eq(nodes[1].title, "First Steps", "name from the note, group prefix gone")
    eq(nodes[1].state, "observed", "the game counts it done: seen, even though you marked it too")
    eq(nodes[2].state, "confirmed", "only your mark")
    eq(nodes[3].state, "open", "its quest first is marked by you")
    eq(nodes[4].optional, true, "side quest optional")
    eq(nodes[5].state, "waiting", "needs 3 first")
    eq(nodes[5].missing[1], 3, "and says which")
    local lines = EA.CheckpointLines(nodes)
    has(lines[1], "[x] First Steps (1): seen done in the game", "seen")
    has(lines[2], "[~] Second Steps (2): marked done by you", "marked")
    has(lines[5], "First: Third Steps", "what comes first")
end)

test("9241 marking by hand is saved, capped and undone; the command lists the map", function()
    eq(EA:Confirm(2, true), true, "marked")
    eq(AetherGuideCharDB.endgameActivities.confirmed[2], true, "saved")
    eq(EA:Confirm("x", true), false, "not a quest")
    local old = EA.MAX_CONFIRMED
    EA.MAX_CONFIRMED = 1
    eq(EA:Confirm(3, true), false, "over the cap")
    EA.MAX_CONFIRMED = old
    said = {}
    E.slashCommands.endgame.fn("map 1")
    assert(heard("Test attunement, quest by quest:"), "heading")
    assert(heard("[~] Second Steps (2): marked done by you"), "your mark shown")
    eq(EA:Confirm(2, false), true, "unmarked")
    eq(AetherGuideCharDB.endgameActivities.confirmed[2], nil, "gone")
end)

---------------------------------------------------------------------------
-- 9242
---------------------------------------------------------------------------
test("9242 the board has times only where the game reports a reset, and labels the rest", function()
    local acts = {
        { title = "Test Core", reset = "lockout", dungeon = "Test Core" },
        { title = "Other raid", reset = "lockout", dungeon = "Other" },
        { title = "Daily writs", reset = "daily" },
        { title = "World bosses", purpose = "world_bosses" },
    }
    local rows = EA.WeeklyBoard(acts, { lockouts = { ["Test Core"] = 3600 }, daily = nil })
    eq(rows[1].title, "Test Core", "the reported lockout first"); eq(rows[1].status, "locked", "saved"); eq(rows[1].secs, 3600, "its time")
    -- v11: no reported lockout isn't proof you're free; the board asks you to check.
    eq(rows[2].status, "verify", "no lockout reported: check it, with no made-up reset time"); eq(rows[2].secs, nil, "no time")
    eq(rows[2].schedule, "game", "the lockout is still the game's")
    has(EA.BoardLine(rows[2]), "Other raid: Check lockout", "said")
    assert(not EA.BoardLine(rows[2]):find("not saved", 1, true), "doesn't claim you're not saved")
    eq(rows[3].schedule, "unsupported", "daily reset not reported by the game: unsupported")
    eq(rows[4].schedule, "unsupported", "world bosses: no schedule")
    has(EA.BoardLine(rows[4]), "no supported schedule", "said")
    local r2 = EA.WeeklyBoard({ acts[3] }, { daily = 7200 })
    eq(r2[1].schedule, "game", "daily reset from the game"); eq(r2[1].secs, 7200, "its time")
    eq(EA.ResetKind(raid), "lockout", "a raid guide depends on its lockout")
    eq(EA.ResetKind(attune), nil, "an attunement doesn't reset")
end)

test("9242 /ag endgame week reads lockouts from the game through Plain", function()
    GetNumSavedInstances = function() return 1 end
    GetSavedInstanceInfo = function() return "Test Core", 1, 86400 * 3, 1, true end
    said = {}
    E.slashCommands.endgame.fn("week")
    GetNumSavedInstances, GetSavedInstanceInfo = nil, nil
    assert(heard("Test Core raid walkthrough: saved, the game says it resets in"), "lockout row")
end)

---------------------------------------------------------------------------
-- 9243
---------------------------------------------------------------------------
test("9243 timers say where they come from and claim no respawn time", function()
    local now = 1000000
    local notes = EA.CooldownNotes({ lockouts = { ["Test Core"] = 600 }, sightings = { { name = "Azuregos", killed = now - 7200 } } },
        { { text = "Transmute", due = now + 300 } }, now)
    eq(#notes, 3, "three notes")
    eq(notes[1].source, "reminder", "soonest timer first"); eq(notes[1].secs, 300, "its time")
    eq(notes[2].source, "game", "lockout from the game")
    eq(notes[3].source, "sighting", "sighting last: no timer"); eq(notes[3].secs, nil, "no made-up respawn")
    has(notes[3].text, "No respawn time is documented", "said")
    eq(EA.ParseDuration("90m"), 5400, "minutes"); eq(EA.ParseDuration("2h"), 7200, "hours"); eq(EA.ParseDuration("45"), 2700, "plain minutes")
    eq(EA.ParseDuration("40d"), nil, "over 30 days"); eq(EA.ParseDuration("soon"), nil, "not a duration")
end)

test("9243 reminders are yours, capped and cleared", function()
    local old = EA.MAX_REMINDERS
    EA.MAX_REMINDERS = 2
    E.slashCommands.endgame.fn("remind 2h First |cffff0000thing|r")
    E.slashCommands.endgame.fn("remind 1h Second")
    E.slashCommands.endgame.fn("remind 3h Third")
    local list = AetherGuideCharDB.endgameActivities.reminders
    eq(#list, 2, "capped"); eq(list[1].text, "Second", "oldest went")
    assert(not list[2].text:find("|", 1, true), "no colour codes kept")
    said = {}
    E.slashCommands.endgame.fn("timers")
    assert(heard("[your reminder]"), "labelled")
    E.slashCommands.endgame.fn("remind clear")
    eq(AetherGuideCharDB.endgameActivities.reminders, nil, "cleared")
    EA.MAX_REMINDERS = old
end)

---------------------------------------------------------------------------
-- 9244
---------------------------------------------------------------------------
test("9244 the worksheet compares what each planned activity asks for against your bags", function()
    local items = EA.GuideItems(prep)
    eq(#items, 2, "potion and ring"); eq(items[1].itemId, 13457, "potion"); eq(items[1].need, 10, "the most asked at once")
    eq(items[2].kind, "gear", "EQUIP is gear")
    local rows = EA.Loadout({ { title = "Prep", items = items }, { title = "ZG", items = EA.GuideItems(zg) } },
        function(id) return id == 13457 and 4 or nil end)
    eq(rows[1].kind, "gear", "gear first")
    local pot = rows[2]
    eq(pot.itemId, 13457, "potion row"); eq(#pot.by, 2, "both activities"); eq(pot.most, 10, "most at once"); eq(pot.total, 12, "one after another")
    eq(pot.have, 4, "in bags"); eq(pot.short, 6, "short for the biggest")
    eq(rows[1].have, nil, "the game couldn't say: unknown, not zero")
end)

test("9244 /ag endgame plan and loadout", function()
    said = {}
    E.slashCommands.endgame.fn("plan add Test raid prep")
    E.slashCommands.endgame.fn("plan add Test ZG")
    eq(#AetherGuideCharDB.endgameActivities.plan, 2, "planned")
    H.items[13457] = 3
    said = {}
    E.slashCommands.endgame.fn("loadout")
    assert(heard("What your planned activities ask you to bring:"), "heading")
    assert(heard("you have 3, most at once 10"), "compared: " .. table.concat(said, " / "))
    E.slashCommands.endgame.fn("plan clear")
    eq(AetherGuideCharDB.endgameActivities.plan, nil, "cleared")
end)

---------------------------------------------------------------------------
-- 9245
---------------------------------------------------------------------------
test("9245 hand-in items: what you have and the hand-ins it covers, never mixed or converted", function()
    local t = EA.Turnins({ prep, zg })
    eq(#t, 2, "each hand-in once, though two guides list it")
    local plan = EA.CurrencyPlan(t, function(id) return ({ [12840] = 45, [13320] = 3, [14047] = 7 })[id] end)
    eq(#plan.items, 3, "three items, each its own")
    local byQ = {}
    for _, r in ipairs(plan.turnins) do byQ[r.questId] = r end
    eq(byQ[5402].times, 2, "45 stones cover two hand-ins of 20")
    eq(byQ[5218].times, 1, "7 runecloth limit it to one"); eq(byQ[5218].limit, 14047, "runecloth runs out first")
    local unknown = EA.CurrencyPlan(t, function(id) return id ~= 14047 and 10 or nil end)
    for _, r in ipairs(unknown.turnins) do if r.questId == 5218 then eq(r.times, nil, "an item the game can't count: no answer, not a guess") end end
    for _, c in ipairs(plan.items) do eq(c.rate, nil, "no exchange rate anywhere") end
end)

---------------------------------------------------------------------------
-- 9246
---------------------------------------------------------------------------
test("9246 the route matrix sorts documented ways into solo, group and profession", function()
    local m = EA.RouteMatrix({ preraid = { e = 2, src = "Bael'gar, Blackrock Depths" },
        links = { { kind = "quest", id = 4182, rel = "rewardOf" }, { kind = "quest", id = 7, rel = "rewardOf" },
            { kind = "recipe", id = 900, rel = "madeBy" }, { kind = "npc", id = 5, rel = "soldBy" } },
        groupSize = function(q) return q == 4182 and 5 or nil end,
        names = function(kind, id) return kind .. id end })
    eq(#m.group, 2, "dungeon drop and the group quest")
    has(m.group[1], "dungeon drop (5 players): Bael'gar", "drop")
    has(m.group[2], "quest reward (group of 5): quest4182", "group quest")
    eq(#m.solo, 2, "the other quest and the vendor"); eq(#m.profession, 1, "crafted")
    local empty = EA.RouteMatrix({})
    eq(#empty.solo + #empty.group + #empty.profession, 0, "nothing documented, nothing made up")
    said = {}
    E.slashCommands.endgame.fn("routes 12345")
    assert(heard("Profession: nothing documented"), "an empty column says so")
end)

---------------------------------------------------------------------------
-- 9247
---------------------------------------------------------------------------
test("9247 the event card explains requirements and why it can't be done now", function()
    local facts = { quests = { 1, 2 }, minLevel = 30, dungeons = { "Blackrock Depths" }, items = 1, done = 1, open = 1 }
    local rows = EA.EventCard(facts, { level = 25, side = "Alliance", faction = "Horde", calendarRead = true })
    eq(rows[1].state, "unmet", "not on the calendar"); has(rows[1].text, "can't be done now", "said")
    eq(rows[2].state, "unmet", "the other side's event")
    eq(rows[3].state, "unmet", "level too low"); has(rows[3].text, "level 30 (you're 25)", "levels")
    has(rows[4].text, "bring a group", "dungeon")
    local on = EA.EventCard(facts, { level = 40, side = "Alliance", faction = "Both", cal = { on = true, secs = 3600 } })
    eq(on[1].state, "met", "on now"); eq(on[2].state, "met", "level fine")
    local blind = EA.EventCard({}, { level = 40 })
    eq(blind[1].state, "unknown", "the calendar couldn't be read: can't tell, not 'off'")
    assert(E.WorldEventIntel and E.WorldEventIntel.Command, "event intel loaded")
    said = {}
    E.WorldEventIntel:Command("needs")
    assert(heard("Name an event: /ag events needs <name>."), "needs a name")
end)

---------------------------------------------------------------------------
-- 9248
---------------------------------------------------------------------------
test("9248 rewards you noted stay waiting until you tick them; full lists keep waiting ones", function()
    local old = EA.MAX_REWARDS
    EA.MAX_REWARDS = 2
    eq(EA:AddReward("Head of Onyxia reward"), true, "noted")
    eq(EA:AddReward("Tier token"), true, "noted")
    eq(EA:AddReward("Third"), false, "full of waiting rewards: nothing waiting is dropped")
    eq(EA:SetClaimed(1, true), true, "ticked")
    eq(EA:AddReward("Third"), true, "the ticked one makes room")
    local list = EA:Rewards()
    eq(#list, 2, "two"); eq(list[1].text, "Tier token", "the claimed one went")
    eq(list[1].claimed, false, "never assumed claimed")
    said = {}
    E.slashCommands.endgame.fn("rewards")
    assert(heard("The game doesn't tell AetherGuide what's waiting"), "honest about what it knows")
    E.slashCommands.endgame.fn("rewards clear")
    eq(#EA:Rewards(), 0, "cleared")
    EA.MAX_REWARDS = old
end)

---------------------------------------------------------------------------
-- 9249
---------------------------------------------------------------------------
test("9249 activities filter by documented group size; undocumented ones are listed apart, never hidden", function()
    eq(EA.GroupSize(attune), 5, "largest step group size"); eq(EA.GroupSize(raid), 40, "raid size"); eq(EA.GroupSize(prep), nil, "none documented")
    local acts = { { title = "A", size = 5 }, { title = "B", size = 40 }, { title = "C" }, { title = "D", size = 1 } }
    local kept, hidden, unknown = EA.FilterBySize(acts, { [5] = true, [1] = true })
    eq(#kept, 2, "5 and solo"); eq(#hidden, 1, "the raid hidden"); eq(#unknown, 1, "no size: apart")
    local all = EA.FilterBySize(acts, nil)
    eq(#all, 3, "no preference: every documented size")
    eq(EA.ParseSizes("solo 40")[1], true, "solo")
    eq(EA.ParseSizes("solo 40")[40], true, "40"); eq(EA.ParseSizes("7"), nil, "not a size")
    eq(next(EA.ParseSizes("all")), nil, "all clears")
    said = {}
    E.slashCommands.endgame.fn("size 40")
    assert(heard("Activities for 40 players:"), "filtered")
    assert(heard("Test Core raid walkthrough (40 players, raid lockout)"), "the raid kept")
    assert(heard("No documented group size"), "undocumented apart")
    eq(AetherGuideCharDB.endgameActivities.sizes[40], true, "saved")
    E.slashCommands.endgame.fn("size all")
    eq(AetherGuideCharDB.endgameActivities.sizes, nil, "cleared")
    for _, a in ipairs(EA:Activities(false)) do assert(a.title ~= "Horde only", "the other side's guides are left out") end
end)

---------------------------------------------------------------------------
-- 9250
---------------------------------------------------------------------------
test("9250 the recap sums up unlocks seen and what still comes first; /ag at60 shows it", function()
    local rows = EA.Recap({ attune }, Look({ [1] = true, [2] = true }))
    eq(#rows, 1, "one")
    local r = rows[1]
    eq(r.total, 4, "optional quests don't count"); eq(r.observed, 2, "two seen"); eq(r.open, 1, "one open"); eq(r.waiting, 1, "one waiting")
    eq(r.next.title, "Third Steps", "next")
    has(EA.RecapLine(r), "Test attunement: 2 of 4 quests seen done. 2 still to do (1 waiting on others). Next: Third Steps", "line")
    local all = EA.Recap({ attune }, Look({ [1] = true, [2] = true, [3] = true, [4] = true }))
    has(EA.RecapLine(all[1]), "Nothing left that the guide documents", "done")
    H.completedQuests[1] = true
    said = {}
    E.slashCommands.at60.fn("")
    assert(heard("Test attunement: 1 of 4 quests seen done"), "at60 recap: " .. table.concat(said, " / "))
    assert(heard("/ag endgame recap"), "and where to look")
end)

test("the old /ag endgame words still reach the dashboard", function()
    local opened = false
    local old = E.Endgame.Open
    E.Endgame.Open = function() opened = true end
    E.slashCommands.endgame.fn("")
    E.Endgame.Open = old
    eq(opened, true, "dashboard")
    eq(EA:Command("role tank"), false, "role is the dashboard's word")
end)

H.done()
