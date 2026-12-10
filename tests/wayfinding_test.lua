-- 5.0 phase 5 (Wayfinding.lua): the wrong way, back on route, where to bind,
-- whether a flight is worth it.
-- Run from the repo root: lua5.1 tests/wayfinding_test.lua

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
assert(loadfile("Wayfinding.lua"))("AetherGuide", {})
local W = Engine.Wayfinding
print("AetherGuide wayfinding")

test("going the wrong way: only after moving away for the whole window", function()
    local s = {}
    eq(W:NoteDistance(s, 300, 0), false, "first reading")
    eq(W:NoteDistance(s, 315, 4), false, "too soon")
    eq(W:NoteDistance(s, 330, 8), false, "still too soon")
    eq(W:NoteDistance(s, 345, 12), true, "12 s further away, 45 yards gained")
    local t = {}
    W:NoteDistance(t, 300, 0); W:NoteDistance(t, 320, 4); W:NoteDistance(t, 290, 8)
    eq(W:NoteDistance(t, 350, 12), false, "came closer on the way: not the wrong way")
    local u = {}
    W:NoteDistance(u, 60, 0)
    eq(W:NoteDistance(u, 110, 12), false, "close to the step: you're walking round something")
end)

test("back on route: a much closer step a little further on", function()
    local g = newGuide({ at("ACCEPT", { questId = 1 }), at("ACCEPT", { questId = 2 }), at("ACCEPT", { questId = 3 }),
        at("ACCEPT", { questId = 4 }) })
    local d = { [g.steps[1]] = 2000, [g.steps[2]] = 900, [g.steps[3]] = 150, [g.steps[4]] = 80 }
    local i, yards = W:Closer(g, 1, function(s) return d[s] end)
    eq(i, 4, "the closest of the ones ahead"); eq(yards, 80, "its distance")
    d[g.steps[1]] = 300
    eq(W:Closer(g, 1, function(s) return d[s] end), nil, "the step isn't far: nothing")
end)

test("where to bind: the zone the route comes back to, unless the route binds you itself", function()
    local function st(m) return at("ACCEPT", { zoneMapId = m, questId = m }) end
    local g = newGuide({ st(1), st(2), st(3), st(2), st(4), st(4), st(4), st(2) })
    local zones = W.ZonesAhead(g, 1)
    local z = W.BestZone(zones)
    eq(z.map, 2, "map 2: three visits")
    eq(W.BestZone(zones, function(m) return m ~= 2 end).map, 4, "no inn in 2: the one with the most steps")
    local h = newGuide({ st(1), at("HEARTH", { zoneMapId = 3, hearth = "SET" }), st(2) })
    local _, bindIdx = W.ZonesAhead(h, 1)
    eq(bindIdx, 2, "the route's own bind step")
end)

test("a flight is worth it when it saves time over running", function()
    local saved = W.Saved(3000, 2800, 100, 7)
    assert(saved > 300, "3000 yards: flying saves minutes (" .. saved .. ")")
    assert(W.Saved(200, 300, 100, 7) < 0, "a short way: not worth it")
end)

H.done()
