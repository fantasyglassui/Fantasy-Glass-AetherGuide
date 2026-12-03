-- Split timer (Splits.lua).
-- Run from the repo root: lua5.1 tests/splits_test.lua
local H = dofile("tests/harness.lua")({ "Pace.lua", "Splits.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local S = Engine.Splits
print("Split timer tests")

local now, level, zone, xp = 1000, 10, "Elwynn Forest", 0
S.clock = function() return now end
UnitLevel = function() return level end
UnitXP = function() return xp end
GetRealZoneText = function() return zone end
Engine.CharacterKey = function() return "Tester-Realm" end

local out = {}
local realPrint = print
local function capture(fn) out = {}; print = function(s) out[#out + 1] = s end; fn(); print = realPrint; return out end

test("time counts at the level and in the zone", function()
    AetherGuideCharDB.splits = nil
    AetherGuideDB.splitBests = nil
    S:Start()
    now = now + 600
    zone = "Westfall"; S:ZoneChanged()
    now = now + 300
    S:Tick()
    eq(math.floor(S.Data().levels[10]), 900, "15 minutes at level 10")
    eq(math.floor(S.Data().zones["Elwynn Forest"]), 600, "10 in Elwynn")
    eq(math.floor(S.Data().zones["Westfall"]), 300, "5 in Westfall")
end)

test("a finished level becomes a best, and says so when turned on", function()
    Engine:SetSetting("splitAnnounce", true)
    local lines = capture(function() level = 11; H.fire("PLAYER_LEVEL_UP", 11) end)
    eq(#lines, 1, "one line")
    eq(lines[1]:find("level 10 took 15m", 1, true) ~= nil, true, lines[1])
    eq(lines[1]:find("first time", 1, true) ~= nil, true, "first time")
    eq(AetherGuideDB.splitBests[10].seconds, 900, "best kept on the account")
end)

test("a faster level beats the best; a slower one says by how much", function()
    eq(S:LevelLine(10, 600, 900, false):find("new best by 5m", 1, true) ~= nil, true, "faster")
    eq(S:LevelLine(10, 1200, 900, false):find("5m slower than your best (15m)", 1, true) ~= nil, true, "slower")
end)

test("starting part-way through a level never sets a best", function()
    AetherGuideCharDB.splits = nil
    level, xp = 20, 1234
    S:Start()
    now = now + 60
    local seconds, best, partial = S:LevelDone(21)
    eq(partial, true, "partial")
    eq(AetherGuideDB.splitBests[20], nil, "no best from a partial level")
    xp = 0
end)

test("the report lists levels, bests and the zones with most time", function()
    local lines = S:Report()
    eq(lines[1]:find("Splits,", 1, true) ~= nil, true, lines[1])
    local text = table.concat(lines, "\n")
    eq(text:find("partial", 1, true) ~= nil, true, "marks the partial level")
end)

test("turned off by default: level ups are quiet", function()
    Engine:SetSetting("splitAnnounce", false)
    eq(#capture(function() level = 22; H.fire("PLAYER_LEVEL_UP", 22) end), 0, "quiet")
end)

H.done()
