-- Flight path checklist (Flights.lua). Run from the repo root: lua5.1 tests/flights_test.lua
local H = dofile("tests/harness.lua")({ "Flights.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Flights = Engine.Flights
print("Flight path checklist tests")

-- Zone 1429 sits in continent 1415. The harness puts every map on one
-- continent with 1 map unit = 1000 yards, so positions compare directly.
C_Map.GetMapInfo = function(id)
    if id == 1429 then return { mapType = 3, parentMapID = 1415, name = "Elwynn Forest" } end
    if id == 1415 then return { mapType = 2, parentMapID = 947, name = "Eastern Kingdoms" } end
    if id == 1414 then return { mapType = 2, parentMapID = 947, name = "Kalimdor" } end
    if id == 947 then return { mapType = 1, name = "Azeroth" } end
end
local nodes = {
    [1415] = {
        { nodeID = 2, name = "Stormwind", position = { x = 0.50, y = 0.50 }, faction = 2 },
        { nodeID = 5, name = "Lakeshire", position = { x = 0.60, y = 0.50 }, faction = 2 },
        { nodeID = 6, name = "Ironforge", position = { x = 0.50, y = 0.20 }, faction = 2 },
        { nodeID = 9, name = "Sentinel Hill", position = { x = 0.40, y = 0.55 }, faction = 2 },
        { nodeID = 13, name = "Undercity", position = { x = 0.45, y = 0.10 }, faction = 1 },
        { nodeID = 19, name = "Booty Bay", position = { x = 0.42, y = 0.90 }, faction = 0 },
    },
}
C_TaxiMap = { GetTaxiNodesForMap = function(m) return nodes[m] or {} end }

local function learn(...)
    AetherGuideCharDB.travel = AetherGuideCharDB.travel or {}
    AetherGuideCharDB.travel.taxi = {}
    for _, id in ipairs({ ... }) do AetherGuideCharDB.travel.taxi[id] = { name = "x", cont = 0, x = 0, y = 0 } end
end

test("finds the continent you're on", function()
    local id, name = Flights.ContinentMap()
    eq(id, 1415, "map")
    eq(name, "Eastern Kingdoms", "name")
end)

test("the other faction's flight paths are left out", function()
    local list = Flights.NodesFor(1415, "Alliance")
    eq(#list, 5, "five for the Alliance")
    for _, n in ipairs(list) do eq(n.name ~= "Undercity", true, "no Undercity") end
    eq(#Flights.NodesFor(1415, "Horde"), 2, "Horde sees Undercity and Booty Bay")
    eq(#Flights.NodesFor(nil, "Horde"), 0, "no map")
end)

test("checklist: known count and the rest closest first", function()
    learn(2)
    local me = { cont = 0, x = 500, y = 500 } -- standing at Stormwind
    local s = Flights.Checklist(Flights.NodesFor(1415, "Alliance"), Flights.KnownIds(), me)
    eq(s.known, 1, "Stormwind known")
    eq(s.total, 5, "total")
    eq(s.missing[1].name, "Lakeshire", "closest")
    eq(math.floor(s.missing[1].distance + 0.5), 100, "100 yards")
    eq(s.missing[#s.missing].name, "Booty Bay", "farthest last")
end)

test("the game saying a node is discovered counts as known", function()
    learn()
    local list = { { nodeID = 1, name = "A", undiscovered = false }, { nodeID = 3, name = "B", undiscovered = true } }
    local s = Flights.Checklist(list, {}, nil)
    eq(s.known, 1, "one known")
    eq(s.missing[1].name, "B", "B missing")
end)

test("next on your route skips flight paths you know", function()
    learn(5)
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 9101 }),
        { action = "FLY", zoneMapId = 1429, x = 60, y = 50, note = "Learn Lakeshire." },
        { action = "FLY", zoneMapId = 1429, x = 40, y = 55, note = "Learn Sentinel Hill." },
    })
    local all = Flights:AllNodes("Alliance")
    local n = Flights.NextOnRoute(g, 1, all, Flights.KnownIds())
    eq(n.idx, 3, "Sentinel Hill step")
    eq(n.node.name, "Sentinel Hill", "matched node")
    learn(5, 9)
    eq(Flights.NextOnRoute(g, 1, all, Flights.KnownIds()), nil, "none left")
    eq(Flights.NextLine(nil):find("no more") ~= nil, true, "says so")
end)

test("a flight path step with no node nearby still shows", function()
    learn()
    local g = H.newGuide({ { action = "FLY", zoneMapId = 1429, x = 10, y = 10, note = "Learn the new one." } })
    local n = Flights.NextOnRoute(g, 1, Flights:AllNodes("Alliance"), {})
    eq(n.idx, 1, "found")
    eq(n.node, nil, "no node")
    eq(Flights.NextLine(n):find("Learn the new one") ~= nil, true, "uses the note")
end)

test("skipped and other-class flight steps are passed over", function()
    learn()
    local g = H.newGuide({
        { action = "FLY", zoneMapId = 1429, x = 60, y = 50, class = "MAGE" },
        { action = "FLY", zoneMapId = 1429, x = 50, y = 20 },
        { action = "FLY", zoneMapId = 1429, x = 40, y = 55 },
    })
    AetherGuideCharDB.skippedSteps[g.id] = { [2] = true }
    eq(Flights.NextOnRoute(g, 1, Flights:AllNodes("Alliance"), {}).idx, 3, "third")
end)

test("summary for the window", function()
    learn(2, 6)
    local g = H.newGuide({ { action = "FLY", zoneMapId = 1429, x = 60, y = 50 } })
    AetherGuideDB.smartOrder = false
    Engine:SelectGuide(g.id, 1)
    local s = Flights:Summary()
    eq(s.continent, "Eastern Kingdoms", "continent")
    eq(s.known, 2, "known")
    eq(#s.missing, 3, "missing")
    eq(s.learnedAny, true, "has seen a flight map")
    eq(s.nextStep.node.name, "Lakeshire", "next")
end)

test("no taxi API: empty, no error", function()
    local real = C_TaxiMap
    C_TaxiMap = nil
    local s = Flights:Summary()
    eq(s.total, 0, "nothing")
    C_TaxiMap = real
end)

test("/ag flights prints without the window", function()
    Engine.slashCommands.flights.fn("", "flights")
end)

test("a flight path you haven't learned close by is pointed out", function()
    local nodes = {
        { nodeID = 1, name = "Near", world = { cont = 0, x = 100, y = 0 } },
        { nodeID = 2, name = "Far", world = { cont = 0, x = 5000, y = 0 } },
        { nodeID = 3, name = "Known", world = { cont = 0, x = 10, y = 0 } },
    }
    local me = { cont = 0, x = 0, y = 0 }
    local n = Flights.Nearby(nodes, { [3] = true }, me)
    eq(n and n.name, "Near", "the near one")
    eq(Flights.Nearby(nodes, { [1] = true, [3] = true }, me), nil, "only a far one left")
end)

H.done()
