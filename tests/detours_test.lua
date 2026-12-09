-- Crowded-zone detours (#165): reading how busy it is, the line, and the
-- other places /ag detour offers.
-- Run from the repo root: lua5.1 tests/detours_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "Pace.lua", "Branches.lua", "RouteData.lua", "GrindSpots.lua", "Detours.lua" })
local test, eq, Engine, at, player = H.test, H.eq, H.Engine, H.at, H.player
local D = Engine.Detours
print("AetherGuide busy area detours")

test("busy: many players, or most monsters tagged", function()
    local seen = {}
    for i = 1, 5 do seen["p" .. i] = 100 end
    eq((D.Busy(seen, {}, 100)), false, "five players is fine")
    seen.p6 = 100
    eq((D.Busy(seen, {}, 100)), true, "six is busy")
    eq((D.Busy(seen, {}, 100 + D.WINDOW + 1)), false, "old sightings drop out")
    local mobs = {}
    for i = 1, 10 do mobs[i] = { t = 100, tapped = i <= 6 } end
    local busy, _, share = D.Busy({}, mobs, 100)
    eq(busy, true, "60% tagged"); eq(share, 0.6, "share")
    eq((D.Busy({}, { { t = 100, tapped = true } }, 100)), false, "one monster isn't enough")
end)

-- Nameplates: seven other players.
local plates = {}
for i = 1, 7 do plates[i] = { namePlateUnitToken = "nameplate" .. i } end
C_NamePlate = { GetNamePlates = function() return plates end }
UnitIsPlayer = function() return true end
UnitGUID = function(u) return "guid-" .. u end
UnitIsUnit = function() return false end

local g = H.newGuide({
    at("ACCEPT", { questId = 1 }), at("COMPLETE", { questId = 1 }),
    at("TURNIN", { questId = 1 }),
    at("ACCEPT", { questId = 2, zoneMapId = 1433, minLevel = 25 }),
    at("ACCEPT", { questId = 3, zoneMapId = 1436, minLevel = 10 }), at("COMPLETE", { questId = 3, zoneMapId = 1436 }),
})
Engine:SelectGuide(g.id, 2)

test("scanning nameplates and the line on a kill step", function()
    D:Scan(1000)
    local busy, players = D:IsBusy(1000)
    eq(busy, true, "busy"); eq(players, 7, "seven")
    local l = D:Line(g.steps[2])
    assert(l and l:find("7 other players", 1, true), tostring(l))
    eq(D:Line(g.steps[1]), nil, "not on a pickup")
end)

test("a later stretch in another zone you're level for", function()
    player.level = 12
    local o = D:Options()
    eq(o.stretch.idx, 5, "Westfall, not the level 25 pickup"); eq(o.stretch.mapId, 1436, "map")
end)

test("go and back", function()
    Engine.slashCommands.detour.fn("go")
    eq(H.activeIdx(), 5, "jumped")
    Engine.slashCommands.detour.fn("back")
    eq(H.activeIdx(), 2, "back")
    assert(pcall(Engine.slashCommands.detour.fn, ""), "list")
end)

H.done()
