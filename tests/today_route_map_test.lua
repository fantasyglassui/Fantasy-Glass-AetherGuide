-- 10-503: Today's route preview with the real zone art (the map-tile code,
-- C.MapArt) and the route's next points drawn as a line from you to the
-- destination (the travel planner's terrain route, else a straight line as
-- the arrow points); the "You" and "Destination" pills stay; when the game
-- has no art for the map, the card says so.
-- Run from the repo root: lua5.1 tests/today_route_map_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: Today's route preview map")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
local C = E.ConceptA

E:RegisterGuide({ id = "rm_guide", title = "Map test", faction = "Alliance", minLevel = 1, maxLevel = 10, steps = {
    { action = "TRAVEL", zoneMapId = 1429, x = 70, y = 70, note = "Go to the farm." },
    { action = "TRAVEL", zoneMapId = 1429, x = 20, y = 20, note = "Then the mill." },
} })
E:SelectGuide("rm_guide")
local step, idx, g = E:GetActiveStep()

-- The player on the step's map, at 30, 30.
C_Map.GetBestMapForUnit = function() return 1429 end
C_Map.GetPlayerMapPosition = function() return { x = 0.3, y = 0.3 } end
-- The game's zone art: a 1002 x 668 layer in 256 tiles (4 x 3).
local artOn = true
C_Map.GetMapArtLayers = function(m)
    if not artOn then return nil end
    return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } }
end
C_Map.GetMapArtLayerTextures = function() local t = {}; for j = 1, 12 do t[j] = 100000 + j end; return t end
-- The travel planner's terrain route on this map: 40 points around a cliff.
local hint
local getHint = E.GetTravelHint
E.GetTravelHint = function(self, s) if hint then return hint end; return getHint(self, s) end
local function Around()
    local pts = { { x = 0.3, y = 0.3 } }
    for k = 1, 38 do pts[#pts + 1] = { x = 0.3 + 0.4 * k / 39, y = 0.3 + 0.2 * math.sin(k / 39 * math.pi) + 0.4 * k / 39 } end
    pts[#pts + 1] = { x = 0.7, y = 0.7 }
    return { kind = "referenceWalk", referenceMap = 1429, referencePoints = pts, text = "x" }
end

test("the route's next points: from you to the destination, thinned, only for the step you're on", function()
    hint = Around()
    local route = C:RoutePoints(g, idx, step)
    assert(route.player, "you are on the map")
    assert(route.path, "the terrain route")
    assert(#route.path <= C.ROUTE_PATH_POINTS and #route.path >= 2, "thinned: " .. #route.path)
    eq(route.path[1].x, 0.3, "starts at you"); eq(route.path[#route.path].x, 0.7, "ends at the destination")
    local segs = C.RouteSegments(route, route.points)
    eq(#segs, #route.path - 1, "a line through them")
    -- Another step than the one you're on: no path from the planner.
    eq(C.RoutePath(g.steps[2], 1429, route.player), nil, "not the active step")
    -- Another map's route: not drawn here.
    hint = Around(); hint.referenceMap = 1436
    eq(C:RoutePoints(g, idx, step).path, nil, "another map")
end)

test("no route from the planner: a straight line from you to the destination, as the arrow points", function()
    hint = { kind = "none" }
    local route = C:RoutePoints(g, idx, step)
    eq(route.path, nil, "no path")
    local segs = C.RouteSegments(route, route.points)
    eq(#segs, 1, "one line")
    eq(segs[1][1], 0.3); eq(segs[1][3], 0.7)
end)

test("drawn on the real zone art, the line reaches the destination, You and Destination pills", function()
    hint = Around()
    artOn = true
    local parent = CreateFrame("Frame", nil, UIParent)
    local w = C:NewMap(parent)
    local route = C:RoutePoints(g, idx, step)
    C:DrawRoute(w, route, 300, 160)
    local tiles = 0
    for _, t in ipairs(w.tiles) do if t.shown then tiles = tiles + 1 end end
    assert(tiles > 0, "the zone's art tiles")
    local dots = 0
    for _, d in ipairs(w.dots) do if d.shown then dots = dots + 1 end end
    assert(dots >= 10, "a dotted line: " .. dots)
    assert(w.destTag and w.destTag.shown and w.destTag:GetText() == "Destination", "Destination")
    assert(w.youTag and w.youTag.shown and w.youTag:GetText() == "You", "You")
    -- A long route still reaches the destination: the dots spread out.
    local long = {}
    for k = 0, 12 do long[#long + 1] = { x = (k % 2 == 0) and 0.05 or 0.95, y = 0.05 + k * 0.07 } end
    local data = { mapID = 1429, points = { { x = 0.95, y = 0.89, step = step, index = idx } }, focused = true,
        player = { x = 0.05, y = 0.05 }, path = long, name = "Elwynn Forest" }
    C:DrawRoute(w, data, 300, 160)
    -- The lowest dot drawn is on the last leg (y from 0.82 to 0.89 of the
    -- map): the pool did not run out before the end.
    local lowest = 0
    for _, d in ipairs(w.dots) do
        if d.shown and d.points[1] then lowest = math.max(lowest, -d.points[1][5]) end
    end
    local area = 160
    assert(lowest > area * 0.6, ("the dots reach the end of a long route: lowest at %.0f of %d"):format(lowest, area))
end)

test("Today's card: art there, no note; no art from the game, an honest note inside the map", function()
    hint = nil
    artOn = true
    local cards = C:GlassToday(g, idx, step)
    local route
    for _, c in ipairs(cards) do if c.key == "route" then route = c end end
    assert(route and route.map, "the route card with its map")
    for _, l in ipairs(route.lines) do
        assert(not tostring(type(l) == "table" and l.label or l):find("No map picture", 1, true), "no note with art")
    end
    eq(route.map.note, nil, "no note on the map with art")
    artOn = false
    cards = C:GlassToday(g, idx, step)
    for _, c in ipairs(cards) do if c.key == "route" then route = c end end
    eq(route.map.note, "No map art", "said plainly, under the map")
    for _, l in ipairs(route.lines) do
        assert(not tostring(type(l) == "table" and l.label or l):find("No map art", 1, true), "not as a line above the map")
    end
    assert(route.map, "the marks still show")
    artOn = true
end)

test("nothing went wrong", function()
    eq(#UI.errors, 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
