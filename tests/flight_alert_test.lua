-- Flight master unlock alert (Flights.lua, 4.5). Run from the repo root: lua5.1 tests/flight_alert_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Flights.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local Flights = Engine.Flights
print("Flight path alert tests")

C_Map.GetMapInfo = function(id)
    if id == 1429 then return { mapType = 3, parentMapID = 1415, name = "Elwynn Forest" } end
    if id == 1415 then return { mapType = 2, parentMapID = 947, name = "Eastern Kingdoms" } end
end
C_TaxiMap = { GetTaxiNodesForMap = function(m)
    if m ~= 1415 then return {} end
    return { { nodeID = 5, name = "Lakeshire", position = { x = 0.60, y = 0.50 }, faction = 2 } }
end }
local clock = 100
GetTime = function() return clock end
local said = {}
local realPrint = print
print = function(s) said[#said + 1] = s end
local function reset() for i = #said, 1, -1 do said[i] = nil end end

test("only nodes not told yet are alerted", function()
    eq(Flights.ShouldAlert(nil, {}), false, "nothing near")
    eq(Flights.ShouldAlert({ nodeID = 5 }, {}), true, "new")
    eq(Flights.ShouldAlert({ nodeID = 5 }, { [5] = true }), false, "told already")
end)

test("passing an unlearned flight path says so once", function()
    reset()
    player.map, player.x, player.y = 1415, 0.55, 0.5 -- 50 yards from Lakeshire
    Flights:ResetNearby()
    Flights:AlertTick()
    eq(#said, 1, "one line")
    assert(said[1]:find("Lakeshire", 1, true), said[1])
    clock = clock + 5
    Flights:AlertTick()
    eq(#said, 1, "not again")
end)

test("far away or learned: nothing", function()
    reset(); Flights.alerted = {}
    player.x, player.y = 0.1, 0.1
    clock = clock + 5; Flights:AlertTick()
    eq(#said, 0, "far")
    player.x, player.y = 0.55, 0.5
    AetherGuideCharDB.travel = { taxi = { [5] = { name = "Lakeshire" } } }
    clock = clock + 5; Flights:AlertTick()
    eq(#said, 0, "learned")
end)

test("the setting turns it off", function()
    eq(Engine:GetSetting("flightNearbyAlert"), true, "on by default")
    Engine:SetSetting("flightNearbyAlert", false)
    eq(Engine:GetSetting("flightNearbyAlert"), false, "off")
end)

print = realPrint
H.done()
