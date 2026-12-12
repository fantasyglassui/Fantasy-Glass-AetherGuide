-- 8.2 phase 14 (8139): your road ahead (Roadmap.lua).
-- Run from the repo root: lua5.1 tests/roadmap_test.lua
local H = dofile("tests/ui82_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local RM = E.Roadmap
print("AetherGuide road ahead")

local F = {
    level = 12,
    step = { text = "Accept: Bandit Trouble" },
    guide = { title = "Westfall", left = 40, minLevel = 10, maxLevel = 20 },
    chain = { { title = "Redridge", minLevel = 18, maxLevel = 25 }, { title = "Duskwood", minLevel = 25, maxLevel = 30 } },
    goals = {
        { name = "Level 30", kind = "level", share = 0.4, milestones = { { at = 20, text = "Level 20: the end of Westfall" },
            { at = 25, text = "Level 25: the end of Redridge" }, { at = 30, text = "Level 30: your goal" } } },
        { name = "100 gold", kind = "gold", share = 1 },
        { name = "Find the cave", kind = "text", share = 0, next = "Your own goal" },
    },
}

test("lanes: the route, then each goal", function()
    local map = RM.Build(F)
    eq(#map.lanes, 4)
    local route = map.lanes[1]
    eq(route.nodes[1].text, "Now: Accept: Bandit Trouble")
    eq(route.nodes[1].state, "now")
    eq(route.nodes[3].state, "next", "the next guide")
    eq(route.nodes[4].state, "later")
    local goal = map.lanes[2]
    eq(goal.nodes[1].state, "next"); eq(goal.nodes[3].state, "goal")
    eq(map.lanes[3].nodes[1].text, "Reached", "a goal you've reached")
    eq(map.lanes[4].nodes[1].text, "Your own goal", "a goal with no milestones")
end)

test("level milestones join the guide that carries you there", function()
    local map = RM.Build(F)
    local joined = {}
    for _, l in ipairs(map.links) do joined[map.lanes[l.toLane].nodes[l.toNode].at] = map.lanes[1].nodes[l.fromNode].text end
    eq(joined[20]:find("Westfall", 1, true) ~= nil, true, "level 20 in Westfall")
    eq(joined[25]:find("Redridge", 1, true) ~= nil, true)
    eq(joined[30]:find("Duskwood", 1, true) ~= nil, true)
    local lines = RM.Lines(map)
    eq(table.concat(lines, "\n"):find("happens during", 1, true) ~= nil, true)
end)

test("empty: says how to start; limits are kept", function()
    local map = RM.Build({})
    eq(#map.lanes, 0)
    eq(RM.Lines(map)[1]:find("pick a guide", 1, true) ~= nil, true)
    local many = { goals = {} }
    for i = 1, 9 do many.goals[i] = { name = "G" .. i, kind = "text", share = 0 } end
    eq(#RM.Build(many).lanes, RM.MAX_GOALS)
    local ms = {}
    for i = 1, 12 do ms[i] = { at = i, text = "m" .. i } end
    local lane = RM.Build({ goals = { { name = "x", kind = "skill", share = 0, milestones = ms } } }).lanes[1]
    eq(#lane.nodes, RM.MAX_NODES); eq(lane.nodes[#lane.nodes].text, "m12", "the goal itself stays")
end)

test("from the game: your goals and /ag goals roadmap", function()
    AetherGuideCharDB.goals = { { kind = "level", target = 30 } }
    local f = RM:Facts()
    eq(#f.goals, 1)
    eq(f.goals[1].name, "Level 30")
    H.capture()
    E.slashCommands.goals.fn("roadmap chat")
    local s = H.said()
    H.release()
    eq(s:find("Level 30", 1, true) ~= nil, true, s)
end)

H.done()
