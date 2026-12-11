-- 5.0 phase 5 (Wayfinding.lua): the wrong way, back on route, where to bind,
-- whether a flight is worth it.
-- Run from the repo root: lua5.1 tests/wayfinding_test.lua

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
assert(loadfile("GuideEngine.lua"))("AetherGuide", {})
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

test("how sure the arrow is, and why (6.0 final #8)", function()
    eq(W.Confidence({}), nil, "no spot: nothing to say")
    local lvl, why = W.Confidence({ point = "game", path = "checked" })
    eq(lvl, "high", "the game's marker on a checked path")
    eq(why[1], "The spot is the game's own quest marker.", "says where the spot comes from")
    eq(why[2], "The way there follows the terrain data around cliffs and water.", "and the terrain")
    lvl, why = W.Confidence({ point = "guide", source = "checked", path = "straight" })
    eq(lvl, "medium", "no terrain data: fairly sure")
    assert(why[2]:find("no terrain data", 1, true), why[2])
    eq((W.Confidence({ point = "guide", source = "checked", path = "incomplete" })), "low", "no way found: not sure")
    eq((W.Confidence({ point = "guide", source = "player", path = "checked" })), "low", "a player's unchecked route")
    eq((W.Confidence({ point = "guide", source = "hand", path = "checked" })), "medium", "written by hand")
    lvl, why = W.Confidence({ point = "game", path = "checked", offRoute = true })
    eq(lvl, "medium", "off the route"); assert(why[3]:find("off the route", 1, true), why[3])
    lvl, why = W.Confidence({ point = "game", otherMap = true, path = "checked" })
    eq(lvl, "medium", "another map"); eq(#why, 2, "the map, not the path")
    eq((W.Confidence({ point = "game", path = "off" })), "medium", "terrain paths turned off")
    eq((W.Confidence({ point = "game", path = "working" })), "high", "still working: not marked down")
    -- Live: a hand-written guide step on your map, no terrain data for it.
    local g = newGuide({ at("TRAVEL", { note = "Go." }) })
    Engine:SelectGuide(g.id, 1)
    local facts = W:ConfidenceFacts()
    eq(facts.point, "guide", "the guide's coordinates"); eq(facts.source, "hand", "written by hand")
    eq(facts.otherMap, nil, "same map")
    local level = W:ConfidenceNow()
    eq(level, "medium", "hand-written: fairly sure")
    local lines = W:ConfidenceLines()
    eq(lines[1], "How sure the arrow is: Fairly sure.", "the headline")
    assert(#lines >= 2, "with reasons")
    assert(Engine.slashCommands.sure, "/ag sure")
    Engine.guideChecks.checked[g.id] = true
    eq(W.SourceKind(g, g.steps[1]), "checked", "a checked guide")
    Engine.guideChecks.checked[g.id] = nil
end)

H.done()
