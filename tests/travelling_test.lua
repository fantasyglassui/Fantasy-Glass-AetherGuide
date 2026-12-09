-- On the way: flight time left, party catch-up.
-- Run from the repo root: lua5.1 tests/travelling_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Travelling.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local TV = Engine.Travelling
print("AetherGuide on the way")

test("time left on a timed flight", function()
    eq(TV.Left(120, 30), 90, "90 s left")
    eq(TV.Left(120, 200), 0, "never below zero")
    eq(TV.Left(nil, 30), nil, "not timed yet")
end)

test("a flight is timed and used next time", function()
    local t = 100
    local getTime = GetTime
    GetTime = function() return t end
    TV:StartFlight("Stormwind", "Lakeshire"); t = t + 95; TV:Landed()
    eq(AetherGuideDB.flightTimes[TV.FlightKey("Stormwind", "Lakeshire")], 95, "saved")
    UnitOnTaxi = function() return true end
    TV:StartFlight("Stormwind", "Lakeshire"); t = t + 35
    local line = TV:FlightLine({ note = "Turn in Messenger to Lakeshire." })
    assert(line and line:find("1m left", 1, true) and line:find("When you land: Turn in", 1, true), tostring(line))
    UnitOnTaxi = nil
    GetTime = getTime
end)

test("party members well behind are named", function()
    local behind = TV.Behind({ Ann = { guideId = "g", idx = 10 }, Bob = { guideId = "g", idx = 18 }, Cy = { guideId = "other", idx = 1 } }, "g", 20)
    eq(#behind, 1, "only Ann (Bob is 2 behind, Cy on another guide)")
    eq(behind[1].name, "Ann", "Ann"); eq(behind[1].behind, 10, "ten behind")
end)

H.done()
