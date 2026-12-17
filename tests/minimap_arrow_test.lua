-- Minimap arrow (#38): where it points and where it sits.
-- Run from the repo root: lua5.1 tests/minimap_arrow_test.lua
local H = dofile("tests/harness.lua")({ "RouteAhead.lua", "MinimapArrow.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
local UI = dofile("tests/uistub.lua")
local MA = Engine.MinimapArrow
print("Minimap arrow tests")

local function near(a, b, what) if math.abs(a - b) > 1e-6 then error(("%s: expected %s, got %s"):format(what, b, a), 2) end end
local me = { cont = 0, x = 0, y = 0 }

test("close by: a marker on the spot", function()
    local p = MA:Place(me, { cont = 0, x = 50, y = 0 }, 0, false, 70, 200, false)
    eq(p.inside, true, "inside")
    near(p.x, 0, "x"); near(p.y, 17.5, "50 yards north at 70px per 200 yards")
end)

test("far away: the arrow on the rim, pointing the way", function()
    local p = MA:Place(me, { cont = 0, x = 1000, y = 0 }, 0, false, 70, 200, false)
    eq(p.inside, false, "on the rim")
    near(p.x, 0, "top x"); near(p.y, 72, "top of the rim")
    near(p.angle, 0, "points up")
    p = MA:Place(me, { cont = 0, x = 0, y = -1000 }, 0, false, 70, 200, false)
    near(p.x, 72, "east on the right"); near(p.angle, -math.pi / 2, "points right")
    p = MA:Place(me, { cont = 0, x = 0, y = 1000 }, 0, false, 70, 200, false)
    near(p.angle, math.pi / 2, "west points left")
end)

test("turning minimap: the arrow turns with you", function()
    -- Facing west, a step to the west is straight ahead: up.
    local p = MA:Place(me, { cont = 0, x = 0, y = 1000 }, math.pi / 2, true, 70, 200, false)
    near(p.angle, 0, "ahead is up"); near(p.y, 72, "top")
end)

test("square minimap: the arrow sits on the square's edge", function()
    local p = MA:Place(me, { cont = 0, x = 1000, y = -1000 }, 0, false, 70, 200, true)
    near(p.x, 72, "corner x"); near(p.y, 72, "corner y")
end)

test("another continent: nothing shown", function()
    eq(MA:Place(me, { cont = 1, x = 1000, y = 0 }, 0, false, 70, 200, false), nil, "nil")
    eq(MA:Place(nil, { cont = 0, x = 1, y = 0 }, 0, false, 70, 200, false), nil, "no position")
end)

test("target: smart travel's leg first, else the step", function()
    local step = at("ACCEPT", { questId = 1, x = 30, y = 40 })
    local real = Engine.GetTravelHint
    Engine.GetTravelHint = function() return { text = "Fly", target = { cont = 0, x = 7, y = 8 } } end
    local t, why = MA:Target(step, me)
    eq(why, "travel", "travel target"); eq(t.x, 7, "leg x")
    Engine.GetTravelHint = function() return { text = "Take the boat", target = { cont = 1, x = 7, y = 8 } } end
    t, why = MA:Target(step, me)
    -- DEV14: a leg on another continent is travel to do first, not a bearing
    -- (the step there may lie the other way).
    eq(why, "transport", "leg on another continent: travel first"); eq(t, nil, "no bearing")
    Engine.GetTravelHint = function() return { text = "Use your Hearthstone" } end
    t, why = MA:Target(step, me)
    eq(why, "step", "no leg target: the step")
    Engine.GetTravelHint = real
end)

UI.install()

test("drawn on the minimap, hidden when switched off", function()
    H.player.x, H.player.y = 0.5, 0.5
    local g = newGuide({ at("ACCEPT", { questId = 31, x = 90, y = 50 }) }) -- 400 yards north in the test world
    Engine:SelectGuide(g.id, 1)
    local holder = _G.AetherGuideMinimapArrow
    assert(holder and holder.shown, "shown")
    local place = MA.lastPlace
    eq(place.inside, false, "on the rim")
    near(place.angle, 0, "points north")
    Engine:SetSetting("minimapArrow", false)
    eq(holder.shown, false, "hidden when off")
    Engine:SetSetting("minimapArrow", true)
    eq(holder.shown, true, "back")
    UnitOnTaxi = function() return true end
    MA:Update()
    eq(MA.lastPlace, nil, "nothing on a flight")
    UnitOnTaxi = nil
end)

H.done()
