-- 9.0 work order 25, world exploration and travel collections (9221-9230):
-- exploration coverage the game can't report (Places.lua, Atlas.lua), place
-- filters (WorldBook.lua), scenic difficulty labels (Expeditions.lua),
-- passport stamp sources and repeat suppression (Passport.lua,
-- Discovery.lua), documented area borders (Places.lua), service conditions
-- (Settlements.lua), the alias directory and the offline index
-- (WorldIndex.lua) and discovery cards (Discovery.lua).
-- Run from the repo root: lua5.1 tests/world_collections_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "Ascension.lua",
    "Guidance.lua", "ZoneLevels.lua", "Rares.lua", "Places.lua", "Challenges.lua", "Comms.lua", "RareWatch.lua",
    "MapSecrets.lua", "SidePanel.lua", "Discovery.lua", "Atlas.lua", "Expeditions.lua", "Lore.lua",
    "EventCountdown.lua", "TownVisit.lua", "SearchSyntax.lua",
    "WorldBook.lua", "Settlements.lua", "Regions.lua", "WorldEventIntel.lua", "Passport.lua", "Environment.lua",
    "Resources.lua", "WorldDiscover.lua", "ExpeditionThemes.lua", "WorldFeats.lua", "WorldHome.lua", "WorldIndex.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local WI, ST, PP, WF, DJ, AT, P, SC, WX = Engine.World, Engine.Settlements, Engine.Passport, Engine.WorldFeats,
    Engine.Discovery, Engine.Atlas, Engine.Places, Engine.Scenic, Engine.WorldIndex
print("AetherGuide world exploration and travel collections")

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

H.player.map, H.player.x, H.player.y = 1429, 0.43, 0.655

-- The game reports areas 1 (explored) and 2 (not); for area 3 the call fails.
local explored = { [1] = true }
C_MapExplorationInfo = { GetExploredAreaIDsAtPosition = function(map, pos)
    for _, a in ipairs(P.areas[map] or {}) do
        if math.abs(a.x / 100 - pos.x) < 1e-6 and math.abs(a.y / 100 - pos.y) < 1e-6 then
            if a.area == 3 then error("no data here") end
            return explored[a.area] and { a.area } or {}
        end
    end
    return {}
end }

test("9221: areas the game can't report are counted apart, not as explored or left", function()
    AT:Forget()
    local z = AT:Zone(1429)
    assert(z, "the zone has a row even with one area the game can't report")
    eq(z.explored, 1, "explored"); eq(#z.left, 1, "left"); eq(z.unknown, 1, "can't report"); eq(z.reported, 2, "reported")
    eq(AT.Done(z), false, "not every area")
    local s = AT.Summary(AT:Zones(true))
    eq(s.unknown, 1, "summary keeps the unknown apart"); eq(s.reported, 3, "two of Elwynn and one of Westfall")
    local out = Slash("atlas")
    assert(out:find("1 of 3 areas", 1, true), out)
    assert(out:find("can't report 1 more", 1, true), out)
    assert(AT.ZoneLine(z):find("1 of 2 areas the game reports (1 more it can't report)", 1, true), AT.ZoneLine(z))
    -- No exploration API at all: every area is unknown and nothing is called explored.
    local api = C_MapExplorationInfo
    C_MapExplorationInfo = nil
    z = AT:Zone(1429)
    eq(z.unknown, 3, "all unknown"); eq(z.explored, 0, "none explored"); eq(#z.left, 0, "none left")
    out = Slash("atlas")
    assert(out:find("can't tell what you've explored", 1, true), out)
    C_MapExplorationInfo = api
end)

test("9222: places filter by category, side and evidence", function()
    local words, f = WI.ParsePlaceFilters("type:area seen:no jasper")
    eq(words, "jasper", "words left")
    assert(f.category.area and f.evidence.documented, "filters")
    local out = Slash("places", "type:area seen:yes")
    assert(out:find("Goldshire", 1, true) and not out:find("Jasperlode", 1, true), out)
    out = Slash("places", "type:area seen:no")
    assert(out:find("Jasperlode Mine", 1, true) and not out:find("Goldshire -", 1, true), out)
    out = Slash("places", "type:area seen:unknown")
    assert(out:find("Eastvale Logging Camp", 1, true), out)
    out = Slash("places", "type:town side:friendly")
    assert(out:find("Goldshire", 1, true), out)
    out = Slash("places", "type:town side:hostile")
    assert(out:find("No place matches", 1, true), out)
    H.player.faction = "Horde"
    out = Slash("places", "type:town side:hostile gold")
    assert(out:find("Goldshire", 1, true) and out:find("not open to your side", 1, true), out)
    H.player.faction = "Alliance"
    out = Slash("places", "type:secret")
    assert(out:find("Hidden path behind the inn", 1, true) and out:find("from the data only", 1, true), out)
end)

test("9223: scenic legs get a difficulty from known facts only, never a promise", function()
    local key, why = SC.Difficulty({ { water = false, map = 1429, low = 1, high = 10 }, { water = false, map = 1429, low = 1, high = 10 } }, 10)
    eq(key, "easy", "dry and at your level")
    key, why = SC.Difficulty({ { water = true, map = 1429 }, { water = false, map = 1429 } }, 10)
    eq(key, "moderate", "water"); assert(why[1]:find("crosses water on 1 of 2", 1, true), why[1])
    key, why = SC.Difficulty({ { water = false, map = 1436, low = 30, high = 40 } }, 10)
    eq(key, "hard", "a zone well above you")
    assert(why[1]:find("Westfall", 1, true), why[1])
    key, why = SC.Difficulty({ { map = 1429 }, { map = 1429 } }, 10)
    eq(key, "unknown", "no terrain data is never easy")
    key = SC.Difficulty({ { water = false, map = 1429 }, { map = 1429 } }, 10)
    eq(key, "unknown", "one leg unknown: not easy")
    local line = SC.DifficultyLine("easy", {})
    assert(line:find("Not a promise", 1, true), line)
    -- Legs from the data: Water.lua's terrain for a same-map leg, nothing across maps.
    Engine.Water = { Zone = function(map) return map == 1429 and { grid = 1 } or nil end,
        Crosses = function(_, x1) return x1 < 0.5 end }
    local legs = SC:Legs({ { map = 1429, mx = 60, my = 60 } }, { map = 1429, x = 40, y = 40 }, { map = 1436, x = 50, y = 50 })
    eq(#legs, 2, "two legs"); eq(legs[1].water, true, "the terrain says water"); eq(legs[2].water, nil, "across maps: unknown")
    eq(legs[2].low, 10, "the levels of the zone it ends in")
    Engine.Water = nil
end)

test("9224: stamps say where they came from; a stamp by hand earns no feat", function()
    Engine:SetSetting("explorationPassport", true)
    AetherGuideCharDB.passport = nil
    local s = PP:Stamp("zone", PP.ZoneKey(1429), "Elwynn Forest", 1429)
    eq(PP.Source(s), "observed", "seen by the add-on")
    local m = PP:Award("Westfall")
    assert(m, "a place the data knows can be stamped by hand")
    eq(PP.Source(m), "manual", "kept as yours"); eq(PP.Backed(m), false, "nothing backs it")
    local again, why = PP:Award("Westfall")
    eq(again, nil, "not twice"); assert(why:find("already", 1, true), why)
    eq(PP.Source({ key = "x" }), "older", "a stamp from before")
    local c = PP.SourceCounts(PP:Stamps())
    eq(c.observed, 1, "observed"); eq(c.manual, 1, "manual")
    eq(WF:Facts().stamps, 1, "only the backed stamp counts toward feats")
    local out = Slash("passport")
    assert(out:find("seen 1, added by you 1", 1, true), out)
    assert(out:find("Westfall (added by you)", 1, true), out)
    eq(PP:Award("Nowhere at all"), nil, "a place the data doesn't know can't be stamped")
end)

test("9225: only documented borders are shown; a point never becomes a border", function()
    eq(Engine:RegisterAreaBoundaries(1429, { [1] = { 40, 62, 44, 62, 44, 67, 40, 67 }, [2] = { 1, 2, 3 }, [3] = { 10, 10, 200, 10, 10, 20 } }), true)
    eq(P:Boundary(1429, 2), nil, "too few points: refused")
    eq(P:Boundary(1429, 3), nil, "outside the map: refused")
    local rows = P:BoundaryPreview(1429)
    eq(rows[1].documented, true, "Goldshire has one"); eq(rows[1].points, 4, "four corners")
    eq(rows[1].box[1], 40, "its box comes from its own points")
    eq(rows[2].documented, false, "Jasperlode Mine has a point only"); eq(rows[2].box, nil, "no box worked out")
    local lines = table.concat(P:BoundaryLines(1429), "\n")
    assert(lines:find("1 of 3 areas have a documented border", 1, true), lines)
    assert(lines:find("Jasperlode Mine: only a spot inside is known", 1, true), lines)
    local out = Slash("atlas", "borders elwynn")
    assert(out:find("Goldshire: border documented", 1, true), out)
end)

test("9226: recorded service conditions are said, met or not, with their source", function()
    eq(Engine:RegisterServiceConditions({ [328] = { quest = 77, source = "Mage trainer notes" },
        [54] = { phase = "after the town is rebuilt", source = "Patch notes" },
        [514] = { faction = "Alliance" } }), 2, "a row without a source isn't taken")
    local gold = ST:ForMap(1429)[1]
    local lines = table.concat(ST.ConditionLines(gold, "Alliance"), "\n")
    assert(lines:find("Zaldimar Wefhellt: not open to you yet", 1, true) and lines:find("Source: Mage trainer notes", 1, true), lines)
    assert(lines:find("Corina Steele: may be open to you", 1, true) and lines:find("can't check", 1, true), lines)
    H.completedQuests[77] = true
    lines = table.concat(ST.ConditionLines(gold, "Alliance"), "\n")
    assert(lines:find("Zaldimar Wefhellt: open to you", 1, true), lines)
    local met = ST.ConditionCheck({ faction = "Horde" }, "Alliance")
    eq(met, false, "the other side's")
    local out = Slash("directory", "goldshire")
    assert(out:find("Source: Patch notes", 1, true), out)
end)

test("9227: other names lead to stable ids; a name for two places isn't picked", function()
    eq(Engine:RegisterLocationAliases({ { name = "Bosque de Elwynn", map = 1429 }, { name = "Páramos de Poniente", map = 1436 },
        { name = "Villadorada", place = "area:1429:1" }, { name = "Bad", place = "nowhere" } }), 3, "three valid")
    eq(DJ:FindZone("bosque de elwynn"), 1429, "finding a zone by another name")
    eq(DJ:FindZone("Elwynn"), 1429, "the usual names still work")
    local r = WX.Resolve("Villadorada")
    eq(#r, 1, "one"); eq(r[1].id, "area:1429:1", "a stable place id")
    r = WX.Resolve("goldshire")
    assert(#r >= 2, "Goldshire is an area and a town")
    Engine:RegisterLocationAliases({ { name = "The Vale", map = 1429 }, { name = "The Vale", map = 1436 } })
    eq(WX.ZoneFor("the vale"), nil, "ambiguous: not picked")
    local out = Slash("places", "alias the vale")
    assert(out:find("could mean 2 places", 1, true), out)
end)

test("9228: a find or stamp is new once, however often the game says so", function()
    local list, seen, fired = {}, {}, 0
    eq(DJ.Add(list, { kind = "area", key = "area:1429:Goldshire", name = "Goldshire", map = 1429 }, 2, seen) ~= nil, true)
    eq(DJ.Add(list, { kind = "area", key = "area:1429:GOLDSHIRE", name = "Goldshire" }, 2, seen), nil, "case")
    eq(DJ.Add(list, { kind = "area", key = "area:0:Goldshire", name = "Goldshire" }, 2, seen), nil, "map unread")
    DJ.Add(list, { kind = "rare", key = "rare:1" }, 2, seen)
    DJ.Add(list, { kind = "rare", key = "rare:2" }, 2, seen)
    eq(#list, 2, "capped"); assert(seen["area:1429:goldshire"], "the first find is remembered when it leaves")
    eq(DJ.Add(list, { kind = "area", key = "area:1429:Goldshire" }, 2, seen), nil, "not new again after leaving the journal")
    -- Through the journal: the same message twice, once from each event.
    Engine:SetSetting("discoveryJournal", true)
    AetherGuideCharDB.discoveryLog, AetherGuideCharDB.discoverySeen = {}, nil
    Engine:RegisterCallback("DISCOVERY_ADDED", function() fired = fired + 1 end)
    DJ:OnMessage("Discovered: Jasperlode Mine")
    DJ:OnMessage("Discovered: Jasperlode Mine")
    eq(fired, 1, "one award"); eq(#DJ:Log(), 1, "one entry")
    -- The passport: a stamp past the cap isn't given again.
    local stamps, pseen = {}, {}
    PP.Add(stamps, { key = "a" }, 1, pseen); PP.Add(stamps, { key = "b" }, 1, pseen)
    eq(PP.Add(stamps, { key = "a" }, 1, pseen), nil, "a again")
end)

test("9229: discovery cards share what you pick, with as much of where as you choose", function()
    AetherGuideCharDB.discoveryLog = {
        { kind = "area", key = "area:1429:goldshire", name = "Goldshire", map = 1429, x = 42.34, y = 64.81, at = 1 },
        { kind = "secret", key = "secret:1429:52.0:66.0", name = "Hidden path", map = 1429, x = 52.04, y = 66.02, at = 2 },
        { kind = "rare", key = "rare:61", name = "Thuros|cff Lightfingers", map = 1436, x = 30, y = 60, at = 3 },
    }
    local o = DJ.ParseExport("elwynn kind:secret where:rough")
    eq(o.zone, "elwynn", "zone words"); eq(o.redact, "rough", "rough"); assert(o.kinds.secret and not o.kinds.area, "kinds")
    local card = DJ:ExportCard("elwynn")
    assert(card:find("(2)", 1, true) and card:find("Goldshire (Area) - Elwynn Forest", 1, true), card)
    assert(not card:find("42", 1, true), "zone only by default: no spots\n" .. card)
    card = DJ:ExportCard("kind:secret where:exact")
    assert(card:find("Hidden path (Secret) - Elwynn Forest 52.0, 66.0", 1, true) and not card:find("Goldshire", 1, true), card)
    card = DJ:ExportCard("where:rough")
    assert(card:find("near 50, 70", 1, true), card)
    card = DJ:ExportCard("where:hidden")
    assert(not card:find("Elwynn", 1, true) and not card:find("Westfall", 1, true) and card:find("left out", 1, true), card)
    assert(not card:find("|c", 1, true), "no codes")
    local none, why = DJ:ExportCard("kind:chest")
    eq(none, nil, "nothing"); assert(why:find("Nothing", 1, true), why)
end)

test("9230: a versioned index of the maps the data supports, searched without asking the game", function()
    local idx = WX:Index(true)
    assert(idx.version:match("^1%."), idx.version)
    local found = WX:Find("jasper")
    eq(found[1] and found[1].name, "Jasperlode Mine", "an area")
    eq(WX:Find("hidden path")[1].kind, "secret", "a secret")
    eq(WX:Find("bosque")[1].id, "zone:1429", "an alias leads to its zone")
    -- Searching asks the game for nothing.
    local getInfo = C_Map.GetMapInfo
    C_Map.GetMapInfo = function() error("the index must not ask the game") end
    eq(WX.SearchIndex(idx, "sentinel")[1].name, "Sentinel Hill", "found offline")
    C_Map.GetMapInfo = getInfo
    -- New data, new version.
    local v = idx.version
    Engine:RegisterExplorationAreas(1436, { { area = 10, x = 50, y = 50, name = "Sentinel Hill" }, { area = 11, x = 40, y = 30, name = "Gold Coast Quarry" } })
    local v2 = WX:Index().version
    assert(v2 ~= v, "the version changes with the data")
    eq(WX:Find("quarry")[1].name, "Gold Coast Quarry", "and the new place is in it")
    local out = Slash("places", "index")
    assert(out:find("World index 1.", 1, true) and out:find("asks the game for nothing", 1, true), out)
end)

H.done()
