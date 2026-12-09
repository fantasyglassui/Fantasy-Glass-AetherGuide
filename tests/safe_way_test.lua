-- Hardcore companion, the safe way out (HardcoreSafeWay.lua).
-- Run from the repo root: lua5.1 tests/safe_way_test.lua
local now = 100
function GetTime() return now end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "HardcoreSafeWay.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local SW = Engine.SafeWay
local R = Engine.ReferenceWorld
print("AetherGuide safe way out")

-- Elwynn (1429) in the harness: 1 map unit = 1000 yards. An inn at 50,40.
R.services = { [1429] = {
    { 1, "Innkeeper Test", "inn", "Alliance", 50, 40, "Innkeeper" },
    { 2, "Horde Inn", "inn", "Horde", 50, 49, "Innkeeper" },
} }

local hp, combat, hardcore = 100, false, true
UnitHealth = function() return hp end
UnitHealthMax = function() return 100 end
UnitAffectingCombat = function() return combat end
UnitIsDeadOrGhost = function() return false end
C_GameRules = { IsHardcoreActive = function() return hardcore end }
local said = {}
local realPrint = print
local function capture(s) s = tostring(s); if s:find("AetherGuide", 1, true) then said[#said + 1] = s else realPrint(s) end end
print = capture
local function out() local s = table.concat(said, "\n"); said = {}; return s end

local function moveTo(x, y) H.player.x, H.player.y = x, y; now = now + 5 end

test("compass words", function()
    eq(SW.Compass(1, 0), "east", "east"); eq(SW.Compass(0, 1), "south", "south")
    eq(SW.Compass(-1, -1), "north-west", "north-west"); eq(SW.Compass(0, 0), nil, "no move")
end)

test("the trail keeps points you moved between", function()
    local t = {}
    eq(SW.AddPoint(t, { cont = 0, wx = 0, wy = 0 }), true, "first")
    eq(SW.AddPoint(t, { cont = 0, wx = 5, wy = 0 }), false, "too close")
    eq(SW.AddPoint(t, { cont = 0, wx = 20, wy = 0 }), true, "far enough")
    for i = 1, 60 do SW.AddPoint(t, { cont = 0, wx = 20 + i * 20, wy = 0 }) end
    eq(#t, SW.KEEP, "capped")
end)

test("the way back is the newest point far enough away", function()
    local t = { { cont = 0, wx = 0, wy = 0 }, { cont = 0, wx = 100, wy = 0 }, { cont = 0, wx = 190, wy = 0 } }
    local p, d = SW.WayBack(t, { cont = 0, wx = 200, wy = 0 })
    eq(p, t[2], "skips the one too close"); eq(math.floor(d), 100, "yards")
    eq(SW.WayBack(t, { cont = 1, wx = 0, wy = 0 }), nil, "another continent")
end)

test("walking builds the trail, then a bad fight names the ways out", function()
    SW.trail = {}
    moveTo(0.50, 0.50); SW:Track()
    moveTo(0.55, 0.50); SW:Track()
    moveTo(0.60, 0.50); SW:Track()
    eq(#SW.trail, 3, "three points")
    combat = true; moveTo(0.62, 0.50); SW:Track()
    eq(#SW.trail, 3, "not while fighting")
    hp = 25; SW:OnHealth()
    local s = out()
    assert(s:find("back the way you came, about 70 yards west", 1, true), s)
    assert(s:find("Innkeeper Test", 1, true), "the inn of our faction: " .. s)
    assert(not s:find("Horde Inn", 1, true), "not the other faction's")
    SW:OnHealth()
    eq(out(), "", "once a fight")
    fire("PLAYER_REGEN_ENABLED"); combat = false; hp = 100
    eq(SW.alerted, false, "reset after the fight")
end)

test("only on hardcore characters, and only when on", function()
    combat, hp, hardcore = true, 20, false
    SW:OnHealth(); eq(out(), "", "not hardcore")
    hardcore = true; AetherGuideDB.safeWayOut = false
    SW:OnHealth(); eq(out(), "", "turned off")
    AetherGuideDB.safeWayOut = true; combat, hp = false, 100
end)

test("/ag safe answers any time", function()
    Engine.slashCommands.safe.fn("")
    assert(out():find("Safe way out", 1, true), "answered")
    SW.trail = {}; R.services = { [1429] = {} }
    Engine.slashCommands.safe.fn("")
    assert(out():find("no safe way out known", 1, true), "nothing known")
end)

print = realPrint
H.done()
