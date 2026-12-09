-- Tracker snapping to screen edges.
-- Run from the repo root: lua5.1 tests/snap_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Snap.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Snap = Engine.Snap
print("AetherGuide snapping")

test("near an edge it lines up", function()
    local l, t = Snap.Place(10, 8, 300, 200, 1920, 1080)
    eq(l, 0, "left edge"); eq(t, 0, "top edge")
    l, t = Snap.Place(1610, 870, 300, 200, 1920, 1080)
    eq(l, 1620, "right edge"); eq(t, 880, "bottom edge")
end)

test("away from the edges it stays put", function()
    local l, t = Snap.Place(400, 300, 300, 200, 1920, 1080)
    eq(l, 400, "left"); eq(t, 300, "top")
end)

H.done()
