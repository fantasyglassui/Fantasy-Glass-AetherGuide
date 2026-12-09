-- Boat and zeppelin times (BoatTimes.lua).
-- Run from the repo root: lua5.1 tests/boat_times_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "BoatTimes.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local BT = Engine.BoatTimes
print("Boat and zeppelin times")

-- One made-up ship: dock A at (100,100), dock B at (900,900) yards.
Engine.Travel.SHIPS = { { kind = "boat", a = { map = 1429, x = 0.1, y = 0.1, name = "Here" }, b = { map = 1429, x = 0.9, y = 0.9, name = "There" } } }
local A, B = { cont = 0, x = 100, y = 100 }, { cont = 0, x = 900, y = 900 }
local sea = { cont = 0, x = 500, y = 500 }

test("the period fits every gap", function()
    eq(BT.Period({ 1000 }), nil, "one isn't enough")
    eq(BT.Period({ 1000, 1600 }), 600, "one gap")
    eq(BT.Period({ 1000, 1600, 3400 }), 600, "three sailings later")
    eq(BT.Period({ 1000, 1300, 1900 }), 300, "the longest period that fits all")
    eq(BT.Period({ 1000, 1000 + 4 * 3600 + 7 }), nil, "too far apart to tell")
end)

test("riding from one dock to the other saves the departure", function()
    BT:Tick(10000, A); BT:Tick(10100, A)
    BT:Tick(10150, sea)
    BT:Tick(10400, B)
    eq(#BT.lastAt and BT:Next("1a", 10500) == nil, true, "one departure: no forecast yet")
    BT:Tick(11000, B); BT:Tick(11300, sea); BT:Tick(11600, A) -- back the other way
    BT:Tick(11700, A); BT:Tick(11800, sea); BT:Tick(12100, B) -- and again from A at 11700
    local wait, period, n = BT:Next("1a", 12000)
    eq(period, 1600, "between 10100 and 11700")
    eq(wait, 1300, "next at 13300"); eq(n, 2, "two departures")
end)

test("/ag boat left notes one you watch leave, and the step says when the next goes", function()
    player.map, player.x, player.y = 1429, 0.1, 0.1
    local before = select(3, BT:Next("1a"))
    Engine.slashCommands.boat.fn("left")
    eq(select(3, BT:Next("1a")), before + 1, "noted")
    local found
    for _, l in ipairs(Engine:GetNoteLines(H.at("TURNIN"), nil, 1)) do if l:find("Next boat") then found = l end end
    assert(found and found:find("There"), tostring(found))
end)

H.done()
