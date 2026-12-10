-- Boat timetable on the map (BoatClock.lua, 4.5). Run from the repo root: lua5.1 tests/boat_clock_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "BoatTimes.lua", "BoatClock.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local UI = dofile("tests/uistub.lua")
UI.install()
local BC, BT = Engine.BoatClock, Engine.BoatTimes
print("Boat clock on the map")

Engine.Travel.SHIPS = {
    { kind = "boat", a = { map = 1429, x = 0.1, y = 0.1, name = "Here" }, b = { map = 1430, x = 0.9, y = 0.9, name = "There" } },
    { kind = "zeppelin", a = { map = 1429, x = 0.1, y = 0.1, name = "Here" }, b = { map = 1430, x = 0.5, y = 0.5, name = "Far" } },
}

test("nothing learned, no clocks", function()
    eq(#BC.PinsFor(1429, 5000), 0, "none")
end)

test("learned docks get a clock with the wait, stacked at the same tower", function()
    BT:Record("1a", 1000); BT:Record("1a", 1600)
    BT:Record("2a", 1000); BT:Record("2a", 1300)
    local list = BC.PinsFor(1429, 1700)
    eq(#list, 2, "two clocks")
    eq(list[1].wait, 500, "next boat at 2200")
    eq(list[2].wait, 200, "next zeppelin at 1900")
    eq(list[2].stack, 1, "stacked under the first")
    eq(#BC.PinsFor(1430, 1700), 0, "the other end hasn't been learned")
end)

test("short times", function()
    eq(BC.Short(30), "<1m", "under a minute")
    eq(BC.Short(500), "8m", "minutes")
end)

test("the clocks show on the open map and the setting hides them", function()
    GetServerTime = function() return 1700 end
    WorldMapFrame.ScrollContainer.Child.w, WorldMapFrame.ScrollContainer.Child.h = 1000, 700
    WorldMapFrame:Show()
    BC:Refresh()
    eq(#BC.pins, 2, "two pins")
    eq(BC.pins[1].shown, true, "shown")
    eq(BC.pins[1].label.text, "8m", "minutes on it")
    Engine:SetSetting("boatClockMap", false)
    BC:Refresh()
    eq(BC.pins[1].shown, false, "hidden")
end)

H.done()
