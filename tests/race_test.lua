-- Race card (Race.lua). Run from the repo root: lua5.1 tests/race_test.lua
local H = dofile("tests/harness.lua")({ "Pace.lua", "Splits.lua", "Race.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
print("Race card tests")
UnitName = function() return "Dusty" end
GetRealmName = function() return "Forever" end
UnitLevel = function() return 60 end
UnitClass = function() return "Mage", "MAGE" end

test("the card names the character, level and time played, with splits", function()
    AetherGuideCharDB.splits = { levels = { [1] = 300, [2] = 420 }, zones = {}, partial = {} }
    local lines = Engine.Race:Card(3600 * 50)
    local text = table.concat(lines, "\n")
    eq(text:find("Dusty of Forever, level 60", 1, true) ~= nil, true, text)
    eq(text:find("Time played: 2d 2h", 1, true) ~= nil or text:find("Time played: 50h", 1, true) ~= nil, true, text)
    eq(text:find("Splits: 1 5m, 2 7m", 1, true) ~= nil, true, text)
end)

test("/ag race asks the game for time played and prints the card when it answers", function()
    local asked = false
    RequestTimePlayed = function() asked = true end
    local out = {}
    local real = print; print = function(s) out[#out + 1] = s end
    Engine.slashCommands.race.fn("")
    fire("TIME_PLAYED_MSG", 7200, 600)
    print = real
    eq(asked, true, "asked")
    eq(table.concat(out, "\n"):find("Time played: 2h", 1, true) ~= nil, true, table.concat(out, "\n"))
end)

H.done()
