-- Your own map pins and pointing the arrow at a spot.
-- Run from the repo root: lua5.1 tests/my_pins_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "MyPins.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local MP = Engine.MyPins
print("AetherGuide your own pins")

Engine.Travel.ToWorld = function(map, x, y) return { cont = 0, x = x * 1000, y = y * 1000 } end
local me = { cont = 0, x = 0, y = 0 }
Engine.Travel.PlayerWorld = function() return me end

test("a pin is saved where you stand, with its note", function()
    MP.Here = function() return 1429, 0.4, 0.6 end
    Engine.slashCommands.pin.fn("good herbs")
    local p = AetherGuideDB.myPins[1]
    eq(p.note, "good herbs", "note"); eq(p.mapId, 1429, "map")
end)

test("the arrow points at a pin, then back at the step on arrival", function()
    Engine.slashCommands.pins.fn("1")
    local hint = Engine:GetTravelHint({})
    assert(hint and hint.target and hint.text:find("good herbs", 1, true), "pointing at the pin")
    me = { cont = 0, x = 400, y = 600 }
    Engine:GetTravelHint({})
    eq(MP.target, nil, "arrived: back on the step")
    me = { cont = 0, x = 0, y = 0 }
end)

test("pins off and clear", function()
    Engine.slashCommands.pins.fn("1")
    Engine.slashCommands.pins.fn("off")
    eq(MP.target, nil, "off")
    Engine.slashCommands.pins.fn("clear")
    eq(#AetherGuideDB.myPins, 0, "cleared")
end)

test("arrival is within 15 yards on the same continent", function()
    eq(MP.Arrived({ cont = 0, x = 10, y = 0 }, { cont = 0, x = 0, y = 0 }), true, "10 yds")
    eq(MP.Arrived({ cont = 0, x = 20, y = 0 }, { cont = 0, x = 0, y = 0 }), false, "20 yds")
    eq(MP.Arrived({ cont = 1, x = 0, y = 0 }, { cont = 0, x = 0, y = 0 }), false, "other continent")
end)

H.done()
