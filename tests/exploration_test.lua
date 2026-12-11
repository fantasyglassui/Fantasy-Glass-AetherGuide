-- 6.0 exploration and discovery (Discovery.lua, Atlas.lua, Expeditions.lua,
-- Lore.lua, ExploreHome.lua, and the additions to Rares.lua and Challenges.lua).
-- Run from the repo root: lua5.1 tests/exploration_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "Rares.lua", "Places.lua",
    "Challenges.lua", "Comms.lua", "RareWatch.lua", "MapSecrets.lua", "SidePanel.lua",
    "Discovery.lua", "Atlas.lua", "Expeditions.lua", "Lore.lua", "ExploreHome.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local DJ, AT, MA, EX, SC, LO, Ch, Trip = Engine.Discovery, Engine.Atlas, Engine.Mastery, Engine.Expeditions,
    Engine.Scenic, Engine.Lore, Engine.Challenges, Engine.Trip
print("AetherGuide exploration and discovery")

AetherGuideCharDB = AetherGuideCharDB or {}
local said = {}
local realPrint = print
local function Capture(fn)
    said = {}
    print = function(s) said[#said + 1] = tostring(s) end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return table.concat(said, "\n")
end

test("the game's discovery message gives the area's name", function()
    local fmts = { "Discovered %s: %d experience gained", "Discovered: %s" }
    eq(DJ.ExploredName("Discovered: Goldshire", fmts), "Goldshire", "plain")
    eq(DJ.ExploredName("Discovered Jasperlode Mine: 45 experience gained", fmts), "Jasperlode Mine", "with experience")
    eq(DJ.ExploredName("You are now rested.", fmts), nil, "something else")
    eq(DJ.ExploredName("Discovered: Stormwind (City)", { "Discovered: %s" }), "Stormwind (City)", "brackets in a name")
end)

test("the journal keeps one entry per find, marks a later kill and drops the oldest", function()
    local list = {}
    assert(DJ.Add(list, { key = "rare:1", kind = "rare", name = "A" }, 3))
    eq(DJ.Add(list, { key = "rare:1", kind = "rare", killed = true, at = 5 }, 3), nil, "same rare: not new")
    eq(list[1].killed, true, "but now killed"); eq(list[1].killedAt, 5, "when")
    DJ.Add(list, { key = "area:2", kind = "area" }, 3)
    DJ.Add(list, { key = "area:3", kind = "area" }, 3)
    DJ.Add(list, { key = "area:4", kind = "area" }, 3)
    eq(#list, 3, "capped"); eq(list[1].key, "area:2", "oldest went first")
    local counts, total = DJ.Counts({ { kind = "area", map = 1 }, { kind = "rare", map = 2 } }, 1)
    eq(total, 1, "one zone"); eq(counts.area, 1, "an area")
end)

test("the journal is off until you turn it on, and records discoveries when on", function()
    AetherGuideCharDB.discoveryLog = nil
    fire("UI_INFO_MESSAGE", 0, "Discovered: Goldshire")
    eq(#DJ:Log(), 0, "off: nothing kept")
    Engine:SetSetting("discoveryJournal", true)
    Capture(function() fire("UI_INFO_MESSAGE", 0, "Discovered: Goldshire") end)
    eq(#DJ:Log(), 1, "kept"); eq(DJ:Log()[1].name, "Goldshire", "its name"); eq(DJ:Log()[1].kind, "area", "an area")
    eq(DJ:Log()[1].x, 50, "where you stood")
    Capture(function() fire("UI_INFO_MESSAGE", 0, "Discovered: Goldshire") end)
    eq(#DJ:Log(), 1, "once")
    local out = Capture(function() Engine.slashCommands.journal.fn("clear") end)
    eq(#DJ:Log(), 0, "cleared"); assert(out:find("cleared", 1, true), out)
    Engine:SetSetting("discoveryJournal", false)
end)

test("rares you meet go in the journal; your guild's sightings don't", function()
    Engine:SetSetting("discoveryJournal", true)
    local RW = Engine.RareWatch
    Capture(function()
        RW:Sighting(61, "Thuros", true, 100, { map = 1429 })
        RW:Sighting(62, "Other", true, 100, { map = 1429 }, "Guildie")
        RW:Sighting(61, "Thuros", false, 200, { map = 1429 })
    end)
    local log = DJ:Log()
    eq(#log, 1, "only yours"); eq(log[1].npc, 61, "the rare"); eq(log[1].killed, true, "then killed")
    eq(Engine.Rares:Killed(61), true, "the encyclopedia knows")
    AetherGuideCharDB.discoveryLog = nil
    Engine:SetSetting("discoveryJournal", false)
end)

test("zones are found by the name you type", function()
    local names = { [1429] = "Elwynn Forest", [1436] = "Westfall", [1437] = "Wetlands" }
    eq(DJ.MatchZone("westfall", names), 1436, "exact")
    eq(DJ.MatchZone("wet", names), 1437, "starts with")
    eq(DJ.MatchZone("forest", names), 1429, "has it")
    eq(DJ.MatchZone("nowhere", names), nil, "no match")
end)

test("stops are visited nearest first", function()
    local order = DJ.Order({ { x = 90, y = 0, n = 3 }, { x = 10, y = 0, n = 1 }, { x = 50, y = 0, n = 2 } }, { x = 0, y = 0 })
    eq(order[1].n, 1, "first"); eq(order[2].n, 2, "second"); eq(order[3].n, 3, "last")
end)

test("a trip moves the arrow from stop to stop, then back to the step", function()
    H.player.x, H.player.y = 0.5, 0.5
    eq(Trip:Start("Test", { { map = 1429, x = 50, y = 60, label = "A" }, { map = 1429, x = 70, y = 70, label = "B" } }), 2, "two stops")
    local hint = Engine:GetTravelHint(nil)
    eq(hint.kind, "trip", "the trip leads"); eq(hint.target.y, 600, "first stop")
    H.player.y = 0.6
    Capture(function() hint = Engine:GetTravelHint(nil) end)
    eq(hint.target.x, 700, "arrived: on to the next")
    H.player.x, H.player.y = 0.7, 0.7
    Capture(function() hint = Engine:GetTravelHint(nil) end)
    assert(not hint or hint.kind ~= "trip", "done: back to the step")
    eq(Trip:Current(), nil, "over")
    H.player.x, H.player.y = 0.5, 0.5
end)

test("the atlas adds zones up by continent and finds the zones closest to done", function()
    local rows = { { map = 1, cont = 10, total = 10, explored = 10 }, { map = 2, cont = 10, total = 8, explored = 6 },
        { map = 3, cont = 20, total = 5, explored = 1 }, { map = 4, cont = 20, total = 6, explored = 0 } }
    local s = AT.Summary(rows)
    eq(s.zones, 4, "zones"); eq(s.done, 1, "done"); eq(s.areas, 29, "areas"); eq(s.explored, 17, "explored")
    eq(s.conts[20].explored, 1, "by continent")
    local close = AT.Closest(rows, 3)
    eq(#close, 2, "started, not done"); eq(close[1].map, 2, "fewest left first")
end)

test("the atlas reads the game's explored areas", function()
    local P = Engine.Places
    Engine:RegisterExplorationAreas(1429, { { area = 1, x = 40, y = 40, name = "Goldshire" }, { area = 2, x = 60, y = 60, name = "Mine" } })
    C_MapExplorationInfo = { GetExploredAreaIDsAtPosition = function(_, pos) return pos.x < 0.5 and { 1 } or {} end }
    local z = AT:Zone(1429)
    eq(z.explored, 1, "one explored"); eq(z.left[1].name, "Mine", "left to see")
    local out = Capture(function() Engine.slashCommands.atlas.fn("") end)
    assert(out:find("1 of 2 areas", 1, true), out)
    Capture(function() Engine.slashCommands.atlas.fn("next") end)
    local s = Trip:Current()
    eq(s.label, "Mine", "the arrow goes to what's left")
    Trip:Stop()
    P.areas[1429] = nil
    C_MapExplorationInfo = nil
end)

test("zone mastery counts each part the same and names the rank", function()
    local share, n = MA.Score({ quests = { done = 5, total = 10 }, explore = { done = 10, total = 10 } })
    eq(share, 0.75, "half and all"); eq(n, 2, "two parts")
    eq(MA.Score({}), nil, "nothing to count")
    eq(MA.Rank(1), "Mastered", "all"); eq(MA.Rank(0.8), "Nearly mastered", "most")
    eq(MA.Rank(0.1), "New here", "a little")
end)

test("zone mastery takes the quests from the Explorer pack's every-quest guides", function()
    Engine:RegisterGuide({ id = "complete_alliance_1429", title = "Every quest: Elwynn", pack = "explorer", faction = "Alliance",
        steps = { { action = "ACCEPT", questId = 7, zoneMapId = 1429, x = 1, y = 1 }, { action = "ACCEPT", questId = 15, zoneMapId = 1429, x = 1, y = 1 },
                  { action = "TURNIN", questId = 7, zoneMapId = 1429, x = 1, y = 1 } } })
    Engine:RegisterGuide({ id = "complete_horde_1429", title = "x", pack = "explorer", faction = "Horde",
        steps = { { action = "ACCEPT", questId = 999, zoneMapId = 1429, x = 1, y = 1 } } })
    local qs = MA:ZoneQuests()[1429]
    eq(#qs, 2, "your side's quests, once each")
    H.completedQuests[7] = true
    Engine.completedQuests[7] = true
    local parts = MA:Parts(1429)
    eq(parts.quests.done, 1, "one done"); eq(parts.quests.total, 2, "of two")
end)

test("treasure expeditions read chest names and rank zones by worth for the distance", function()
    eq(EX.ChestName("Chest spot 1 of 19: a Battered Chest can spawn here. No chest? Move on."), "Battered Chest", "a chest")
    eq(EX.ChestName("Chest spot 2 of 3: an Old Chest can spawn here."), "Old Chest", "an chest")
    eq(EX.ChestName("Something else"), nil, "not a chest note")
    eq(EX.Value({ chests = { 1, 2 }, rares = { 1 }, secrets = {}, wanted = 1 }), 9, "chests, rares and wanted drops")
    local best = EX.Rank({ { map = 1, value = 10, yards = 30000 }, { map = 2, value = 6, yards = 0 }, { map = 3, value = 0, yards = 0 } })
    eq(#best, 2, "nothing to find: left out"); eq(best[1].map, 2, "close beats big and far")
end)

test("an expedition plans a trip round a zone's chest spots", function()
    Engine:RegisterGuide({ id = "chests_1436", title = "Chest route: Westfall", pack = "treasure", category = "Chest routes",
        steps = { { action = "TRAVEL", zoneMapId = 1436, x = 10, y = 10, optional = true, note = "start" },
                  { action = "TRAVEL", zoneMapId = 1436, x = 30, y = 30, note = "Chest spot 1 of 2: a Battered Chest can spawn here." },
                  { action = "TRAVEL", zoneMapId = 1436, x = 20, y = 20, note = "Chest spot 2 of 2: a Battered Chest can spawn here." } } })
    eq(#EX:ChestSpots()[1436], 2, "the start isn't a chest spot")
    local stops = EX:Stops(1436)
    eq(#stops, 2, "two stops"); eq(stops[1].label, "Battered Chest", "named")
    local n
    Capture(function() n = EX:Plan(1436) end)
    eq(n, 2, "planned")
    eq(Trip:Current().label, "Battered Chest", "the trip is on")
    Trip:Stop()
    EX.spots = nil
    Engine:UnregisterGuide("chests_1436")
end)

test("a known chest spot near you counts an opened chest in the journal", function()
    Engine:RegisterGuide({ id = "chests_1429", title = "Chest route", pack = "treasure",
        steps = { { action = "TRAVEL", zoneMapId = 1429, x = 50.5, y = 50, note = "Chest spot 1 of 1: a Battered Chest can spawn here." } } })
    Engine:SetSetting("discoveryJournal", true)
    AetherGuideCharDB.discoveryLog = nil
    GetNumLootItems = function() return 1 end
    GetLootSourceInfo = function() return "GameObject-0-1-0-1-2843-0001" end
    Capture(function() fire("LOOT_OPENED") end)
    eq(#DJ:Log(), 1, "kept"); eq(DJ:Log()[1].kind, "treasure", "a chest"); eq(DJ:Log()[1].name, "Battered Chest", "named")
    GetLootSourceInfo = function() return "Creature-0-1-0-1-61-0001" end
    AetherGuideCharDB.discoveryLog = nil
    Capture(function() fire("LOOT_OPENED") end)
    eq(#DJ:Log(), 0, "a creature isn't a chest")
    GetNumLootItems, GetLootSourceInfo = nil, nil
    Engine:SetSetting("discoveryJournal", false)
    Engine:UnregisterGuide("chests_1429")
    EX.spots = nil
end)

test("a scenic way passes places near the line, new ones first, within the extra distance", function()
    local start, goal = { x = 0, y = 0 }, { x = 1000, y = 0 }
    local cands = { { x = 500, y = 100, label = "near", new = false }, { x = 300, y = 80, label = "new", new = true },
        { x = 500, y = 900, label = "far" }, { x = 520, y = 110, label = "next to near" } }
    local stops, extra = SC.Pick(start, goal, cands)
    eq(#stops, 2, "two fit"); eq(stops[1].label, "new", "in order along the way"); eq(stops[2].label, "near", "then this")
    assert(extra > 0 and extra <= 400, "small detour: " .. extra)
    eq(SC.Pick(start, { x = 100, y = 0 }, cands), nil, "too short a trip")
end)

test("lore: chain notes, plain text and the stories you keep", function()
    eq(LO.Intro("The Defias Brotherhood, as a story: The stonemasons were never paid. 7 quests, in story order."),
        "The stonemasons were never paid.", "the story part")
    eq(LO.Clean("|cffff0000Red|r text\n\nhere   now"), "Red text here now", "plain")
    eq(#LO.Clean(("word "):rep(300), 50) <= 50, true, "capped")
    local list = {}
    LO.Keep(list, { q = 1, text = "a" }, 2); LO.Keep(list, { q = 2, text = "b" }, 2)
    LO.Keep(list, { q = 1, text = "c" }, 2); LO.Keep(list, { q = 3, text = "d" }, 2)
    eq(#list, 2, "capped"); eq(list[1].text, "c", "a quest kept once, the newest text"); eq(list[2].q, 3, "newest last")
end)

test("lore keeps quest text only when you turn it on", function()
    GetQuestID = function() return 7 end
    GetTitleText = function() return "Report to Goldshire" end
    GetQuestText = function() return "Go to Goldshire, $N." end
    GetRewardText = function() return "Welcome." end
    AetherGuideCharDB.loreLog = nil
    fire("QUEST_DETAIL"); fire("QUEST_COMPLETE"); fire("QUEST_TURNED_IN", 7)
    eq(#LO:Log(), 0, "off: nothing kept")
    Engine:SetSetting("loreJournal", true)
    fire("QUEST_DETAIL"); fire("QUEST_COMPLETE"); fire("QUEST_TURNED_IN", 7)
    eq(#LO:Log(), 1, "kept"); eq(LO:Log()[1].title, "Report to Goldshire", "title")
    assert(LO:Log()[1].text:find("Welcome.", 1, true), LO:Log()[1].text)
    eq(LO:Log()[1].map, 1429, "where you took it")
    local out = Capture(function() Engine.slashCommands.lore.fn("read") end)
    assert(out:find("Report to Goldshire", 1, true), out)
    Capture(function() Engine.slashCommands.lore.fn("clear") end)
    eq(#LO:Log(), 0, "cleared")
    Engine:SetSetting("loreJournal", false)
end)

test("adventure challenges start in a zone, end when done or broken", function()
    local a, why = Ch.NewAdventure("deathless", 1436, { level = 12, top = 20 }, 1)
    eq(a.top, 20, "until the zone's top level")
    eq(select(2, Ch.NewAdventure("deathless", 1436, { level = 25, top = 20 })), "past", "already past it")
    eq(select(2, Ch.NewAdventure("deathless", 1436, { level = 12 })), "levels", "no level range")
    eq(select(2, Ch.NewAdventure("quests", 1436, { parts = {} })), "data", "nothing to count")
    eq(select(2, Ch.NewAdventure("bogus", 1436, {})), "kind", "no such kind")
    eq(Ch.Judge(a, { level = 15, died = 1429 }), nil, "died elsewhere: still on")
    eq(Ch.Judge(a, { level = 15, died = 1436 }), "failed", "died there")
    eq(Ch.Judge(a, { level = 20 }), "done", "reached the top")
    local q = Ch.NewAdventure("quests", 1436, { parts = { quests = { done = 1, total = 3 } } })
    eq(Ch.Judge(q, { parts = { quests = { done = 2, total = 3 } } }), nil, "not yet")
    eq(Ch.Judge(q, { parts = { quests = { done = 3, total = 3 } } }), "done", "every quest")
    local h = Ch.NewAdventure("nohearth", 1436, { level = 12, top = 20 })
    eq(select(2, Ch.Judge(h, { hearth = true, level = 13 })), "hearth", "the hearthstone breaks it")
    local list = { { status = "done" }, { status = "on" }, { status = "failed" } }
    Ch.Trim(list, 1)
    eq(#list, 1, "trimmed"); eq(list[1].status, "on", "running ones stay")
end)

test("the explore challenge runs from the slash command and breaks on a death there", function()
    Engine:RegisterExplorationAreas(1429, { { area = 1, x = 40, y = 40, name = "Goldshire" }, { area = 2, x = 60, y = 60, name = "Mine" } })
    C_MapExplorationInfo = { GetExploredAreaIDsAtPosition = function(_, pos) return pos.x < 0.5 and { 1 } or {} end }
    local out = Capture(function() Engine.slashCommands.challenges.fn("start explore") end)
    assert(out:find("challenge started", 1, true), out)
    eq(#Ch:Active(), 1, "running")
    local line
    for _, l in ipairs(Engine:GetNoteLines({ action = "TRAVEL" })) do if l:find("Challenge:", 1, true) then line = l end end
    assert(line, "shown under the step")
    out = Capture(function() fire("PLAYER_DEAD") end)
    assert(out:find("challenge broken", 1, true), out)
    eq(#Ch:Active(), 0, "over")
    Capture(function() Engine.slashCommands.challenges.fn("clear") end)
    eq(#Ch:Adventures(), 0, "finished ones cleared")
    Engine.Places.areas[1429] = nil
    C_MapExplorationInfo = nil
end)

test("the rare encyclopedia card says where, what drops and when", function()
    local e = { id = 61, name = "Thuros", minLevel = 11, maxLevel = 11, elite = false, zones = { [1429] = 2 },
        drops = { 6202 }, killed = false, points = {} }
    local lines = Engine.Rares.AboutLines(e, function() return "Elwynn Forest" end, function(id) return "Item " .. id end, 100)
    eq(lines[1], "Thuros, level 11.", "name and level")
    eq(lines[2], "Where: Elwynn Forest (2 spawn spots).", "where")
    eq(lines[3], "Drops: Item 6202.", "drops")
    assert(lines[4]:find("not seen yet", 1, true), lines[4])
    eq(lines[5], "You haven't killed it yet.", "not killed")
    eq(Engine.Rares.ZoneLine(e, 1), "1. Thuros (level 11) - 1 known drop", "list line")
end)

test("the side panel shows the exploring set on a trip and a scenic button while traveling", function()
    local SP = Engine.SidePanel
    eq(SP.Context({ onTrip = true }), "exploring", "on a trip")
    eq(SP.Context({ guidePack = "treasure" }), "exploring", "on a treasure guide")
    eq(SP.Context({ instanceType = "party", onTrip = true }), "dungeon", "a dungeon still comes first")
    eq(SP.Context({}), "questing", "otherwise as before")
    local rows = SP.Rows("exploring", { zoneLine = "Elwynn Forest: 1 of 2 areas" })
    eq(rows[1].text, "Elwynn Forest: 1 of 2 areas", "the zone's areas")
    local zone
    for _, r in ipairs(rows) do if r.word == "rares" then zone = r.rest end end
    eq(zone, "zone", "rares of the zone")
    local scenic
    for _, r in ipairs(SP.Rows("traveling", {})) do if r.word == "scenic" then scenic = true end end
    eq(scenic, true, "scenic way while traveling")
end)

test("the dashboard's Exploring row has chips that run their commands", function()
    Engine:SetSetting("discoveryJournal", true)
    local items = Engine.ExploreHome.Items()
    local journal
    for _, it in ipairs(items) do if it.text:find("Journal", 1, true) then journal = it end end
    assert(journal, "the journal chip")
    local title = journal.tip()
    eq(title, "Discovery journal", "its tip")
    local out = Capture(function() journal.click() end)
    assert(out:find("journal", 1, true), out)
    Engine:SetSetting("discoveryJournal", false)
end)

H.done()
