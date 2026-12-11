-- 7.0 phase 03, world intelligence and exploration (WorldBook.lua,
-- Settlements.lua, Regions.lua, WorldEventIntel.lua, Passport.lua,
-- Environment.lua, Resources.lua, WorldDiscover.lua, ExpeditionThemes.lua,
-- WorldFeats.lua, WorldHome.lua).
-- Run from the repo root: lua5.1 tests/world_intel_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "Ascension.lua",
    "Guidance.lua", "ZoneLevels.lua", "Rares.lua", "Places.lua", "Challenges.lua", "Comms.lua", "RareWatch.lua",
    "MapSecrets.lua", "SidePanel.lua", "Discovery.lua", "Atlas.lua", "Expeditions.lua", "Lore.lua",
    "EventCountdown.lua", "TownVisit.lua",
    "WorldBook.lua", "Settlements.lua", "Regions.lua", "WorldEventIntel.lua", "Passport.lua", "Environment.lua",
    "Resources.lua", "WorldDiscover.lua", "ExpeditionThemes.lua", "WorldFeats.lua", "WorldHome.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local WI, ST, RG, WE, PP, EN, RS, WD, XT, WF, WH = Engine.World, Engine.Settlements, Engine.Regions,
    Engine.WorldEventIntel, Engine.Passport, Engine.Environment, Engine.Resources, Engine.WorldDiscover,
    Engine.ExpeditionThemes, Engine.WorldFeats, Engine.WorldHome
print("AetherGuide world intelligence and exploration")

AetherGuideCharDB = AetherGuideCharDB or {}
AetherGuideDB = AetherGuideDB or {}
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
local function Slash(word, rest) return Capture(function() Engine.slashCommands[word].fn(rest or "") end) end

---------------------------------------------------------------------------
-- A small world: Elwynn Forest and Westfall on the Eastern Kingdoms.
---------------------------------------------------------------------------
local MAPS = {
    [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
    [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 },
    [1429] = { name = "Elwynn Forest", mapType = 3, parentMapID = 1415 },
    [1436] = { name = "Westfall", mapType = 3, parentMapID = 1415 },
    [1411] = { name = "Durotar", mapType = 3, parentMapID = 1414 },
}
C_Map.GetMapInfo = function(id) return MAPS[id] end
Engine.GuidanceData = {
    zoneLevels = { [1429] = { 1, 10 }, [1436] = { 10, 20 }, [1411] = { 1, 10 } },
    mailboxes = { [1429] = { 42.0, 65.0 } },
    gather = {
        [1429] = { ["Peacebloom"] = { "herb", ("AAAA"):rep(30) }, ["Copper Vein"] = { "ore", ("AAAA"):rep(10) } },
        [1436] = { ["Peacebloom"] = { "herb", ("AAAA"):rep(5) }, ["Copper Vein"] = { "ore", ("AAAA"):rep(40) } },
        [1411] = { ["Silverleaf"] = { "herb", ("AAAA"):rep(50) } },
    },
}
Engine.ReferenceWorld = {
    npcs = {
        [295] = { name = "Innkeeper Farley", minLevel = 30, maxLevel = 30, friendlyToFaction = "A", npcFlags = 0, spawns = "1429,43.8,65.8", questStarts = {}, questEnds = {} },
        [54] = { name = "Corina Steele", minLevel = 10, maxLevel = 10, friendlyToFaction = "A", npcFlags = 16384, subName = "Weaponsmith", spawns = "1429,41.5,65.9", questStarts = {}, questEnds = {} },
        [61] = { name = "Thuros Lightfingers", minLevel = 11, maxLevel = 11, rare = true, spawns = "1429,30,60", questStarts = {}, questEnds = {} },
        [100] = { name = "Gruff Swiftbite", minLevel = 12, maxLevel = 12, elite = true, spawns = "1429,70.1,70.2;1429,71,71;1436,10,10", questStarts = {}, questEnds = {} },
        [7] = { name = "Marshal Dughan", minLevel = 20, maxLevel = 20, friendlyToFaction = "A", subName = "Marshal", spawns = "1429,42,65.5", questStarts = { 1, 2 }, questEnds = { 3 } },
    },
    services = {
        [1429] = {
            { 295, "Innkeeper Farley", "inn", "Alliance", 43.8, 65.8, "Innkeeper" },
            { 295, "Innkeeper Farley", "vendor", "Alliance", 43.8, 65.8, "Innkeeper" },
            { 54, "Corina Steele", "vendor", "Alliance", 41.5, 65.9, "Weaponsmith" },
            { 328, "Zaldimar Wefhellt", "trainer", "Alliance", 43.2, 66.2, "Mage Trainer" },
            { 514, "Smith Argus", "trainer", "Alliance", 41.7, 65.5, "Journeyman Blacksmith" },
            { 900, "Far Flyer", "flight", "Alliance", 90, 20, "Gryphon Master" },
        },
    },
    Data = function(self, k) return self[k] end,
    Load = function() return true end,
    Enabled = function() return true end,
    PlayerPoint = function() return H.player.map, H.player.x, H.player.y end,
}
Engine:RegisterExplorationAreas(1429, { { area = 1, x = 42, y = 64, name = "Goldshire" }, { area = 2, x = 60, y = 60, name = "Jasperlode Mine" },
    { area = 3, x = 85, y = 25, name = "Eastvale Logging Camp" } })
Engine:RegisterExplorationAreas(1436, { { area = 10, x = 50, y = 50, name = "Sentinel Hill" } })
Engine:RegisterPlaceNotes({ [1429] = "The heart of the human kingdom." })
Engine:RegisterMapSecrets({ [1429] = { { x = 52, y = 66, name = "Hidden path behind the inn", note = "A narrow passage." } } })

-- Each map is 1000 yards; the player stands in Goldshire.
H.player.map, H.player.x, H.player.y = 1429, 0.43, 0.655

test("names are matched as you'd expect: exact, start, word, anywhere", function()
    eq(WI.Match("Goldshire", "goldshire"), 1, "exact")
    eq(WI.Match("Goldshire", "gold"), 0.8, "starts")
    eq(WI.Match("Jasperlode Mine", "mine"), 0.7, "a word")
    eq(WI.Match("Goldshire", "shire"), 0.5, "inside")
    eq(WI.Match("Goldshire", "x"), nil, "no")
    eq(WI.Continent(1429), 1415, "continent of a zone")
    eq(WI.Dist(0, 0, 3, 4, 1000, 1000), 50, "yards on a map")
end)

test("towns are built around inns and flight masters and named after the nearest area", function()
    local towns = ST:ForMap(1429)
    eq(#towns, 2, "Goldshire and the flight master far away")
    local gold = towns[1]
    eq(gold.name, "Goldshire", "named by the area"); eq(gold.side, "Alliance", "an Alliance town")
    eq(#gold.services, 5, "the services nearby, the innkeeper once per kind")
    local by = ST:Directory(gold, "Alliance")
    assert(by.inn and by.repair and by.class and by.profession and by.food and by.weapons and by.mailbox, "every kind")
    eq(by.repair[1].name, "Corina Steele", "repairs from the NPC flag")
    eq(ST:Directory(gold, "Horde").inn, nil, "not for the other side")
    eq(towns[2].name, "Eastvale Logging Camp", "the far one, named too")
    eq(ST.AskKey("Mage trainer"), "class:mage", "a class")
    eq(ST.AskKey("mining"), "prof:mining", "a profession")
    eq(ST.AskKey("repairs"), "repair", "a kind"); eq(ST.AskKey("banana"), nil, "nothing")
    local _, _, inside = ST:Current()
    eq(inside, true, "you're in Goldshire")
end)

test("the directory lists a town and points at the nearest service", function()
    local out = Slash("directory")
    assert(out:find("Goldshire", 1, true) and out:find("Repairs", 1, true), out)
    out = Slash("directory", "mage")
    assert(out:find("Zaldimar Wefhellt", 1, true), out)
    Slash("directory", "go 1")
    eq(Engine.Trip:Current().label, "Zaldimar Wefhellt", "the arrow goes there")
    Engine.Trip:Stop()
    out = Slash("directory", "list")
    assert(out:find("Eastvale Logging Camp", 1, true), out)
    out = Slash("directory", "flight")
    assert(out:find("Far Flyer", 1, true), "none in town: the nearest on the map\n" .. out)
end)

test("the encyclopedia finds zones, towns, places, secrets and NPCs", function()
    local list = Engine:KnowledgeSearch("goldshire", 10, WI.KINDS)
    eq(list[1].title, "Goldshire", "found"); eq(list[1].kind, "place", "a place")
    local town
    for _, r in ipairs(list) do if tostring(r.id):match("^town:") then town = r end end
    assert(town, "the town too")
    local card = Engine:KnowledgeInspect("place", town.id)
    assert(table.concat(card, " "):find("Services:", 1, true), table.concat(card, " "))
    local zone = Engine:KnowledgeSearch("elwynn", 5, { zone = true })[1]
    eq(zone.id, 1429, "a zone")
    card = table.concat(Engine:KnowledgeInspect("zone", 1429), "\n")
    assert(card:find("Eastern Kingdoms", 1, true) and card:find("heart of the human", 1, true) and card:find("Towns:", 1, true), card)
    local npc = Engine:KnowledgeSearch("dughan", 5, { npc = true })[1]
    eq(npc.id, 7, "an NPC")
    card = table.concat(Engine:KnowledgeInspect("npc", 7), "\n")
    assert(card:find("<Marshal>", 1, true) and card:find("gives 2, takes 1", 1, true), card)
    eq(#Engine:KnowledgeSearch("hidden path", 5, { place = true }), 1, "a world secret")
end)

test("/ag places searches, shows one in full and points the arrow", function()
    local out = Slash("places", "jasper")
    assert(out:find("1. Jasperlode Mine", 1, true), out)
    out = Slash("places", "1")
    assert(out:find("Jasperlode Mine: Area in Elwynn Forest", 1, true), out)
    Slash("places", "go 1")
    eq(Engine.Trip:Current().label, "Jasperlode Mine", "the arrow")
    Engine.Trip:Stop()
    out = Slash("places", "zzzz")
    assert(out:find("Nothing known", 1, true), out)
end)

test("regions add zones up by continent and level band", function()
    eq(RG.Share({ quests = { done = 1, total = 2 }, explore = { done = 2, total = 2 } }), 0.75, "parts count the same")
    eq(RG.Share({}), nil, "nothing to count")
    local rows = { { map = 1, cont = 10, low = 1, share = 1, parts = { quests = { done = 4, total = 4 } } },
        { map = 2, cont = 10, low = 22, share = 0.5, parts = { quests = { done = 1, total = 2 } } },
        { map = 3, cont = 20, low = 45, share = 0, parts = { quests = { done = 0, total = 5 } } } }
    local by = RG.Rollup(rows, function(r) return r.cont end)
    eq(by[10].zones, 2, "two zones"); eq(by[10].mastered, 1, "one mastered"); eq(by[10].share, 0.75, "mean share")
    eq(by[10].parts.quests.done, 5, "parts added"); eq(by[20].started, 0, "not started")
    eq(RG.Band(1), 1, "first band"); eq(RG.Band(22), 2, "twenties"); eq(RG.Band(55), 5, "fifties")
    eq(RG.Bar(0.5), "[#####-----]", "a bar")
    local out = Slash("regions")
    assert(out:find("The world:", 1, true) and out:find("Eastern Kingdoms", 1, true), out)
    out = Slash("regions", "eastern")
    assert(out:find("Elwynn Forest", 1, true), out)
end)

test("world events: one entry per event, its needs, quests and rewards", function()
    local guides = {
        a = { category = "World events", faction = "Alliance", title = "Lunar Festival", eventTitle = "Lunar Festival" },
        b = { category = "World events", faction = "Alliance", title = "Lunar Festival: speed route", eventTitle = "Lunar Festival" },
        c = { category = "World events", faction = "Horde", title = "Lunar Festival", eventTitle = "Lunar Festival" },
    }
    guides.b_speed = guides.b; guides.b = nil
    local list = WE.Events(guides, "Alliance")
    eq(#list, 1, "one event"); eq(list[1].id, "a", "the main guide"); eq(list[1].speedId, "b_speed", "the speed route noted")
    local g = { minLevel = 1, rewards = { { id = 1, name = "Festive Dress" } }, steps = {
        { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1, note = "Lunar Festival: Honor the elders." },
        { action = "ACCEPT", questId = 10, zoneMapId = 1429, x = 1, y = 1, minLevel = 10 },
        { action = "ACCEPT", questId = 11, zoneMapId = 1436, x = 1, y = 1, minLevel = 40, dungeon = "Blackrock Depths" },
        { action = "ACCEPT", questId = 12, zoneMapId = 1429, x = 1, y = 1, minLevel = 5, item = 99 },
        { action = "TURNIN", questId = 10, zoneMapId = 1429, x = 1, y = 1 } } }
    local f = WE.Facts(g, 20, function(q) return q == 12 end)
    eq(#f.quests, 3, "three quests"); eq(f.minLevel, 5, "lowest level"); eq(f.maxLevel, 40, "highest")
    eq(f.done, 1, "one done"); eq(f.open, 1, "one open at level 20"); eq(f.dungeons[1], "Blackrock Depths", "a dungeon")
    eq(f.items, 1, "one from an item"); eq(f.zones[1].map, 1429, "most steps first"); eq(f.rewards[1], "Festive Dress", "rewards")
    eq(WE.Intro(g), "Honor the elders.", "what it's about")
    Engine:RegisterGuide({ id = "events_alliance_lunar_festival", title = "Lunar Festival", category = "World events",
        faction = "Alliance", eventTitle = "Lunar Festival", minLevel = 1, maxLevel = 60, rewards = g.rewards, steps = g.steps })
    local out = Slash("events", "about lunar")
    assert(out:find("Needs: level 5", 1, true) and out:find("Festive Dress", 1, true) and out:find("not on the calendar", 1, true), out)
    out = Slash("events", "guides")
    assert(out:find("1. Lunar Festival", 1, true), out)
    -- On now: it's offered to the Adventure Director.
    WE.cal = { at = (GetTime and GetTime()) or 0, by = { lunarfestival = { title = "Lunar Festival", on = true, secs = 3600 } } }
    local found
    for _, o in ipairs(Engine:Opportunities({ level = 20 })) do if o.source == "worldEvents" then found = o end end
    assert(found and found.title:find("2 quests open", 1, true), "an opportunity")
    eq(found.verified, false, "the time is an estimate")
    WE.cal = nil
    eq(Engine:KnowledgeSearch("lunar", 5, { worldevent = true })[1].kind, "worldevent", "searchable")
end)

test("the passport stamps nothing while off, and zones, towns and secrets when on", function()
    AetherGuideCharDB.passport = nil
    PP:Check()
    eq(AetherGuideCharDB.passport, nil, "off: nothing saved")
    Engine:SetSetting("explorationPassport", true)
    Capture(function() PP:Check() end)
    local keys = {}
    for _, s in ipairs(PP:Stamps()) do keys[s.kind] = s.name end
    eq(keys.zone, "Elwynn Forest", "the zone"); eq(keys.town, "Goldshire", "the town")
    local n = #PP:Stamps()
    Capture(function() PP:Check() end)
    eq(#PP:Stamps(), n, "once each")
    local list = {}
    PP.Add(list, { key = "a" }, 2); PP.Add(list, { key = "b" }, 2); PP.Add(list, { key = "c" }, 2)
    eq(#list, 2, "capped"); eq(list[1].key, "b", "the oldest went first")
    local t = PP.Tally({ { key = "x", kind = "zone", map = 1 }, { key = "y", kind = "town", map = 1 } }, { x = true }, function() return 1 end)[1]
    eq(t.got, 1, "got"); eq(t.total, 2, "of"); eq(t.kinds.town.got, 0, "by kind")
    local out = Slash("passport")
    assert(out:find("Your passport: 2 stamps", 1, true), out)
    assert(PP:ZoneLine(1429):find("2 of", 1, true), PP:ZoneLine(1429))
    Slash("passport", "clear")
    eq(AetherGuideCharDB.passport, nil, "cleared")
    Engine:SetSetting("explorationPassport", false)
end)

test("environmental intelligence: caves by name, ways in, water, elites and hidden ways", function()
    eq(EN.HasWord("Jasperlode Mine", EN.CAVE_WORDS), "mine", "a mine")
    eq(EN.HasWord("Hidden Garden", EN.CAVE_WORDS), nil, "a word inside a word doesn't count")
    local share, known = EN.WaterShare(function(x) return x < 0.25 end, 4)
    eq(share, 0.25, "a quarter wet"); eq(known, 16, "samples")
    eq(EN.WaterShare(function() return nil end, 2), nil, "no data")
    local spots = EN.EliteSpots(Engine.ReferenceWorld.npcs, 1429)
    eq(#spots, 1, "two spawns in one square"); eq(spots[1].n, 2, "both")
    eq(#EN:CaveAreas(1429), 1, "one cave by name")
    eq(#EN:HiddenWays(1429), 1, "the hidden path")
    AetherGuideDB.guidance = { entrances = { ["1430:50:50"] = { map = 1429, x = 0.6, y = 0.61 } } }
    local ways = EN:WaysIn(1429)
    eq(#ways, 1, "a learned way in"); eq(ways[1].x, 60, "in map percent")
    local out = Slash("terrain")
    assert(out:find("Jasperlode Mine", 1, true) and out:find("Hidden path", 1, true) and out:find("Elite spawn areas", 1, true), out)
    assert(EN:ZoneLine(1429):find("1 hidden ways", 1, true), EN:ZoneLine(1429))
    AetherGuideDB.guidance = nil
end)

test("resources: zones ranked for a kind or a node, near your level", function()
    local rows = RS:Rows()
    local herb = RS.Rank(rows, "herb", 5)
    eq(herb[1].map, 1411, "most herb spots"); eq(herb[1].top, "Silverleaf", "its top node")
    local copper = RS.Rank(rows, "Copper Vein", nil)
    eq(copper[1].map, 1436, "most copper"); eq(copper[1].n, 40, "spots")
    local both = RS.Rank(rows, { herb = true, ore = true }, 1)
    for _, r in ipairs(both) do assert(r.map ~= 1436, "Westfall starts at 10: too high at level 1") end
    assert(RS:ZoneLine(1429):find("30 herb spots", 1, true), RS:ZoneLine(1429))
    local out = Slash("resources", "copper vein")
    assert(out:find("Westfall", 1, true), out)
    out = Slash("resources", "elwynn")
    assert(out:find("Peacebloom (herb): 30", 1, true), out)
    eq(Engine:KnowledgeSearch("peace", 5, { gathering = true })[1].title, "Peacebloom", "searchable")
end)

test("discovery picks follow your taste, your level and what's new", function()
    local w = WD.Taste({ area = 10, rare = 0, treasure = 0, secret = 10 })
    assert(w.secrets > WD.WEIGHT.secrets and w.areas > WD.WEIGHT.areas and w.rares == WD.WEIGHT.rares, "taste")
    eq(WD.Taste({ area = 1 }).areas, WD.WEIGHT.areas, "too little history: the plain weights")
    eq(WD.Score({ areas = 5, low = 30 }, 10), 0, "too high for you")
    local new = WD.Score({ areas = 5, visited = false, yards = 0 }, 10)
    local old = WD.Score({ areas = 5, visited = true, yards = 0 }, 10)
    assert(new > old, "new zones first")
    assert(WD.Score({ areas = 5, visited = true, yards = 8000 }, 10) < old, "near beats far")
    eq(WD.Why({ areas = 2, secrets = 1, visited = true }), "2 areas you haven't seen, 1 world secret", "the reasons")
    local out = Slash("discover")
    assert(out:find("Worth exploring next", 1, true), out)
end)

test("themed expeditions keep to your continent and go nearest first", function()
    local world = function(map, x, y) return { cont = map == 1411 and 1 or 0, x = x * 10, y = y * 10 } end
    local stops = XT.Pick({ { map = 1429, x = 90, y = 0, label = "far" }, { map = 1429, x = 10, y = 0, label = "near" },
        { map = 1411, x = 1, y = 1, label = "other continent" } }, world, { cont = 0, x = 0, y = 0 }, 0, nil, 5)
    eq(#stops, 2, "the other continent left out"); eq(stops[1].label, "near", "nearest first"); eq(stops[1].x, 10, "map percent kept")
    local out = Slash("expedition", "themes")
    assert(out:find("secrets", 1, true), out)
    Slash("expedition", "theme secrets")
    eq(Engine.Trip:Current().label, "Hidden path behind the inn", "the secret is the stop")
    Engine.Trip:Stop()
    out = Slash("expedition", "theme towns elwynn")
    assert(Engine.Trip:Current(), "a town tour"); Engine.Trip:Stop()
    out = Slash("expedition", "theme dragons")
    assert(out:find("Pick a theme", 1, true), out)
end)

test("world feats: progress always, dates only with the setting on", function()
    local p = WF.Progress({ areas = 30, secrets = 2 }, {})
    local byId = {}
    for _, x in ipairs(p) do byId[x.feat.id] = x end
    eq(byId.areas25.done, true, "25 areas"); eq(byId.secret3.have, 2, "2 of 3")
    eq(WF.Closest(p, 1)[1].feat.id, "secret3", "the closest one")
    local have, total = WF.Points(p)
    eq(have, 10, "points earned"); assert(total > have, "more to get")
    AetherGuideCharDB.worldFeats = nil
    AetherGuideCharDB.masteredZones = { [1429] = 1 }
    eq(#WF:Check(), 0, "off: nothing")
    eq(AetherGuideCharDB.worldFeats, nil, "off: nothing saved")
    Engine:SetSetting("worldFeatRecords", true)
    local new
    Capture(function() new = WF:Check() end)
    eq(new[1].id, "master1", "a mastered zone is a feat")
    assert(WF:Earned().master1, "written down")
    Capture(function() new = WF:Check() end)
    eq(#new, 0, "once")
    local out = Slash("worldfeats")
    assert(out:find("Local hero", 1, true), out)
    Slash("worldfeats", "clear")
    eq(AetherGuideCharDB.worldFeats, nil, "cleared")
    Engine:SetSetting("worldFeatRecords", false)
    AetherGuideCharDB.masteredZones = nil
end)

test("the Adventure Director gets the world's opportunities, and the dashboard row has chips", function()
    local sources = {}
    for _, o in ipairs(Engine:Opportunities({ level = 10 })) do sources[o.source] = true end
    assert(sources.worldDiscovery, "where to explore next")
    for _, kind in ipairs({ "zone", "place", "npc", "worldevent", "gathering" }) do
        assert(Engine.Ascension.providers[kind], kind .. " provider")
    end
    local items = WH.Items()
    assert(#items > 0, "chips")
    for _, it in ipairs(items) do
        assert(type(it.text) == "string" and it.text ~= "", "text")
        local title = it.tip()
        assert(type(title) == "string", "a tip title")
    end
end)

H.done()
