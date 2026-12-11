-- Route lines (#29): the steps ahead, the line maths, and drawing on the
-- world map and minimap. Run from the repo root: lua5.1 tests/route_lines_test.lua
local H = dofile("tests/harness.lua")({ "RouteAhead.lua", "RouteLines.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
local UI = dofile("tests/uistub.lua")
local Ahead, RL = Engine.RouteAhead, Engine.RouteLines
print("Route lines tests")

local function near(a, b, what) if math.abs(a - b) > 1e-6 then error(("%s: expected %s, got %s"):format(what, b, a), 2) end end

-- Map 1411 is on another continent; everything else on continent 0.
local baseWorld = C_Map.GetWorldPosFromMapPos
C_Map.GetWorldPosFromMapPos = function(map, pos)
    local cont, w = baseWorld(map, pos)
    return (map == 1411) and 1 or cont, w
end

test("upcoming steps skip other classes and skipped steps", function()
    local g = newGuide({ at("ACCEPT", { questId = 1 }), at("ACCEPT", { questId = 2, class = "MAGE" }),
        at("ACCEPT", { questId = 3 }), at("ACCEPT", { questId = 4 }), at("ACCEPT", { questId = 5 }) })
    AetherGuideCharDB.skippedSteps = { [g.id] = { [4] = true } }
    local list = Engine:GetUpcomingSteps(g, 1, 3)
    eq(#list, 3, "count")
    eq(list[1], 1, "first"); eq(list[2], 3, "mage step left out"); eq(list[3], 5, "skipped step left out")
    eq(#Engine:GetUpcomingSteps(g, 5, 9), 1, "runs out at the end")
    AetherGuideCharDB.skippedSteps = {}
end)

test("clipping a line to a box", function()
    local x1, y1, x2, y2 = Ahead.ClipToBox(0.2, 0.2, 0.8, 0.8, 0, 0, 1, 1)
    near(x1, 0.2, "inside x1"); near(y2, 0.8, "inside y2")
    x1, y1, x2, y2 = Ahead.ClipToBox(0.5, 0.5, 1.5, 0.5, 0, 0, 1, 1)
    near(x2, 1, "clipped at the edge")
    eq(Ahead.ClipToBox(1.2, 0.1, 1.5, 0.9, 0, 0, 1, 1), nil, "all outside")
end)

test("dots along a line: spacing, gap at the ends, cap", function()
    local dots = Ahead.DotsAlong(0, 0, 100, 0, 10, nil, 0)
    eq(#dots, 11, "every 10 units")
    dots = Ahead.DotsAlong(0, 0, 100, 0, 10, nil, 10)
    near(dots[1][1], 10, "first dot after the gap")
    eq(#dots, 9, "gap at both ends")
    dots = Ahead.DotsAlong(0, 0, 1000, 0, 10, 20, 0)
    eq(#dots, 21, "capped")
    eq(#Ahead.DotsAlong(0, 0, 5, 0, 10, nil, 4), 0, "too short for dots")
end)

test("map lines join the next steps on the same continent", function()
    local g = newGuide({
        at("ACCEPT", { questId = 11, x = 10, y = 10 }),
        at("COMPLETE", { questId = 11, x = 20, y = 30 }),
        at("TURNIN", { questId = 11, zoneMapId = 1411, x = 40, y = 40 }), -- other continent
        at("ACCEPT", { questId = 12, x = 60, y = 60 }),
    })
    Engine:SelectGuide(g.id, 1)
    local segs = RL:MapSegments(1429)
    -- 1->2 on this map; 2->3 crosses continents; 3->4 too (and 3 isn't on this map).
    eq(#segs, 1, "one line")
    near(segs[1][1], 0.10, "x1"); near(segs[1][4], 0.30, "y2")
    eq(segs[1].first, true, "leaves the current step")
end)

test("map lines on a bigger map use the game's world-to-map position", function()
    local g = newGuide({ at("ACCEPT", { questId = 13, x = 10, y = 10 }), at("ACCEPT", { questId = 14, x = 90, y = 90 }) })
    Engine:SelectGuide(g.id, 1)
    C_Map.GetMapPosFromWorldPos = function(cont, pos, map)
        if map ~= 1415 then return nil end
        return 1415, { x = 0.5 + pos.x / 10000, y = 0.5 + pos.y / 10000 }
    end
    local segs = RL:MapSegments(1415)
    eq(#segs, 1, "one line on the continent map")
    near(segs[1][1], 0.51, "projected x"); near(segs[1][3], 0.59, "projected x2")
    eq(#RL:MapSegments(9999), 0, "nothing on an unrelated map")
    C_Map.GetMapPosFromWorldPos = nil
end)

test("minimap offsets: north up, east right, rotation", function()
    local me = { cont = 0, x = 0, y = 0 }
    local sx, sy = Ahead.WorldToMinimap({ x = 100, y = 0 }, me, 0, false)
    near(sx, 0, "north x"); near(sy, 100, "north is up")
    sx, sy = Ahead.WorldToMinimap({ x = 0, y = -100 }, me, 0, false)
    near(sx, 100, "east is right")
    -- Facing west with a turning minimap: what's west is straight up.
    sx, sy = Ahead.WorldToMinimap({ x = 0, y = 100 }, me, math.pi / 2, true)
    near(sx, 0, "rotated x"); near(sy, 100, "west is up when facing west")
end)

test("minimap lines are clipped to the minimap and only on your continent", function()
    local me = { cont = 0, x = 0, y = 0 }
    local pts = {
        { world = { cont = 0, x = 50, y = 0 } },     -- 50 yards north: inside
        { world = { cont = 0, x = 1000, y = 0 } },   -- far north: off the minimap
        { world = { cont = 1, x = 0, y = 0 } },      -- other continent
    }
    local segs, nodes = RL:MinimapSegments(pts, me, 0, false, 70, 200, false)
    eq(#segs, 1, "one line")
    near(segs[1][4], 70, "clipped at the top edge")
    eq(#nodes, 1, "only the visible step gets a dot")
    eq(nodes[1].current, true, "current step")
end)

-- Drawing ------------------------------------------------------------------
UI.install()

test("world map: dots drawn on show, cleared when switched off", function()
    local g = newGuide({ at("ACCEPT", { questId = 21, x = 10, y = 10 }), at("ACCEPT", { questId = 22, x = 90, y = 10 }) })
    Engine:SelectGuide(g.id, 1)
    WorldMapFrame.shown = true
    RL:RefreshWorldMap()
    local f = _G.AetherGuideRouteLinesMap
    assert(f, "frame made on the map canvas")
    local n = #UI.shownTextures(f)
    assert(n > 20 and n <= RL.MAP_MAX_DOTS + 1, "dots drawn: " .. n)
    Engine:SetSetting("routeLines", false)
    eq(#UI.shownTextures(f), 0, "off: no dots")
    Engine:SetSetting("routeLines", true)
    assert(#UI.shownTextures(f) > 0, "back on")
    WorldMapFrame.shown = false
    RL:RefreshWorldMap()
    eq(#UI.shownTextures(f), 0, "map closed: nothing drawn")
end)

test("minimap: dots follow you, and nothing is redrawn when you stand still", function()
    H.player.x, H.player.y = 0.5, 0.5
    local g = newGuide({ at("ACCEPT", { questId = 23, x = 50, y = 55 }), at("ACCEPT", { questId = 24, x = 50, y = 60 }) })
    Engine:SelectGuide(g.id, 1)
    local f = _G.AetherGuideRouteLinesMinimap
    assert(f and f.shown, "minimap frame shown")
    local n = #UI.shownTextures(f)
    assert(n > 2, "dots on the minimap: " .. n)
    local first = UI.shownTextures(f)[1]
    local before = first.points[1][4]
    first.points[1][4] = 12345 -- would be put back by a redraw
    RL:DrawMinimap(false)
    eq(first.points[1][4], 12345, "no redraw when nothing moved")
    H.player.x = 0.51
    RL:DrawMinimap(false)
    assert(first.points[1][4] ~= 12345, "redrawn after moving")
    eq(before ~= nil, true, "had a position")
end)

test("the dot pool never grows past its cap, however long the route (6.0 final #27)", function()
    local g = newGuide({ at("ACCEPT", { questId = 31, x = 10, y = 10 }), at("ACCEPT", { questId = 32, x = 90, y = 10 }) })
    Engine:SelectGuide(g.id, 1)
    local was = RL.MAX_POOL_DOTS
    assert(was and was >= 100, "a cap is set")
    RL.MAX_POOL_DOTS = 10
    WorldMapFrame.shown = true
    RL:RefreshWorldMap()
    local f = _G.AetherGuideRouteLinesMap
    assert(#UI.shownTextures(f) <= 10, "dots drawn: " .. #UI.shownTextures(f))
    RL.MAX_POOL_DOTS = was
    WorldMapFrame.shown = false
    RL:RefreshWorldMap()
end)

H.done()
