-- Route compare (RouteCompare.lua).
-- Run from the repo root: lua5.1 tests/route_compare_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "RouteCompare.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RC = Engine.RouteCompare
RC.JUMP = 1000 -- the harness map is only 1000 yards across
print("Route compare")

-- 1 map unit = 1000 yards in the harness.
local a = H.newGuide({
    H.at("ACCEPT", { questId = 1, x = 10, y = 10 }),
    H.at("COMPLETE", { questId = 1, x = 10, y = 40 }),   -- 300 yards
    H.at("TURNIN", { questId = 1, x = 10, y = 10 }),     -- 300 yards
})
a.title = "Northshire loop"
local b = H.newGuide({
    H.at("ACCEPT", { questId = 2, x = 10, y = 10 }),
    H.at("TURNIN", { questId = 2, x = 99, y = 99, zoneMapId = 1430 }), -- far: travel, not walking
})
b.title = "Long haul"

test("stats: steps, quests, zones and walking", function()
    local st = RC.Stats(a)
    eq(st.steps, 3, "steps"); eq(st.quests, 1, "quests"); eq(st.work, 1, "quest work")
    eq(math.floor(st.yards + 0.5), 600, "walking")
    eq(RC.Stats(b).yards, 0, "a long jump isn't walking")
    eq(RC.Stats(b).zones, 2, "two zones")
end)

test("finding routes by title", function()
    eq(RC:Find("northshire"), a, "title part")
    eq(RC:Find(a.id), a, "id")
    eq(RC:Find(""), nil, "nothing")
end)

test("the command compares with your route or two named ones", function()
    Engine:SelectGuide(a.id, 1)
    Engine.slashCommands.compare.fn("long haul")
    Engine.slashCommands.compare.fn("northshire, long haul")
    local lines = RC.Lines(a, 6)
    assert(lines[5]:find("Walking: about 2 min %(600 yards%)"), lines[5])
end)

H.done()
