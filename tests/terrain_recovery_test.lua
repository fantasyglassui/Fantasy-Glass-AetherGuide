-- 6.0 final #6: getting back to your body and to the route respects the
-- terrain data: the corpse arrow follows the way around cliffs and water,
-- and the recovery route measures each way back on foot, leaves out places
-- you can't walk to and checks danger along the way you'd really walk.
-- Run from the repo root: lua5.1 tests/terrain_recovery_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceManifest.lua", "ReferenceWorld.lua",
    "TerrainNavigation.lua", "RouteAhead.lua", "Pace.lua", "Death.lua", "MyPins.lua", "CorpseArrow.lua", "RecoveryRoute.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local CA, RC, N = Engine.CorpseArrow, Engine.RecoveryRoute, Engine.TerrainNavigation
print("AetherGuide terrain-aware recovery")

-- A 4x4 test map (as in water_test.lua): one region per cell, every way
-- open, and the third column (x 0.5-0.75) a lake. On foot, the two sides
-- don't meet.
local FULL, ALL_WAYS = "P//", "FVV"
local function cell(wet) return FULL .. ALL_WAYS .. (wet and "1" or "0") .. "A" .. ("A"):rep(16) end
local cells = {}
for j = 0, 3 do for i = 0, 3 do cells[#cells + 1] = cell(i == 2) end end
Engine.ReferenceWorld:RegisterTerrain(1429, 4, { 0, 0, 1000, 1000 }, table.concat(cells))
local z = Engine.ReferenceWorld:Zone(1429)

local ghost = false
UnitIsGhost = function() return ghost end
UnitIsDeadOrGhost = function() return ghost end
local corpse = { x = 0.1, y = 0.9 }
C_DeathInfo = { GetCorpseMapPosition = function() return corpse end }

local function settle()
    for _ = 1, 200 do
        if not N.job then break end
        N:Tick()
    end
end

test("the terrain flood: what you can walk to, how far, and the way", function()
    local start = N:Locate(z, 0.1, 0.1)
    local costs, prev, truncated = N:Flood(z, start)
    eq(truncated, false, "the whole map")
    local left, right = N:Locate(z, 0.1, 0.9), N:Locate(z, 0.9, 0.1)
    assert(costs[left] and costs[left] > 0, "the same shore is reachable")
    eq(costs[right], nil, "across the lake isn't, on foot")
    local path = N:PathTo(z, prev, start, left)
    assert(path and #path >= 2, "a way there")
    for _, p in ipairs(path) do assert(p.x < 0.5, "never into the lake") end
end)

local g = H.newGuide({
    H.at("COMPLETE", { questId = 1, x = 90, y = 50, note = "Across the lake." }),
    H.at("COMPLETE", { questId = 2, x = 20, y = 80, note = "This shore." }),
})
Engine:SelectGuide(g.id, 1)

test("a ghost's arrow follows the terrain to the body", function()
    ghost = true
    player.map, player.x, player.y = 1429, 0.1, 0.1
    local step = Engine:GetActiveStep()
    local first = Engine:GetTravelHint(step)
    eq(first.kind, "corpse", "the body")
    settle()
    local hint = Engine:GetTravelHint(step)
    eq(hint.kind, "corpse", "still the body"); eq(hint.terrain, true, "along the terrain")
    assert(type(hint.referencePoints) == "table" and #hint.referencePoints >= 2, "a path to draw")
    assert(hint.text:find("cliffs and water", 1, true), hint.text)
    eq(hint.corpse.y, 900, "the body's spot is kept")
    -- No terrain data for the map: the straight arrow, as before.
    Engine:SetSetting("referenceNavigation", false)
    hint = Engine:GetTravelHint(step)
    eq(hint.terrain, nil, "terrain paths off: straight"); eq(hint.target.y, 900, "at the body")
    Engine:SetSetting("referenceNavigation", true)
    ghost = false
end)

test("ranking: a place cut off by cliffs or water comes last; danger is checked along the walk", function()
    local here = { x = 0, y = 0 }
    local ranked = RC.Rank(here, nil, { { id = "step", x = 100, y = 0, cut = true }, { id = "later", x = 0, y = 300 } }, {}, {}, 40)
    eq(ranked[1].id, "later", "the reachable one first"); eq(ranked[2].clear, false, "the cut one isn't clear")
    -- Straight it's clear, but the walk bends past a hazard.
    local hz = { { x = 50, y = 100 } }
    eq(RC.Clear(here, { x = 0, y = 200 }, hz, 40), true, "the straight line misses it")
    eq(RC.ClearPath(here, { { x = 50, y = 80 }, { x = 0, y = 200 } }, hz, 40), false, "the walk passes it")
    ranked = RC.Rank(here, nil, { { id = "step", x = 0, y = 200, walk = 260, path = { { x = 50, y = 80 }, { x = 0, y = 200 } } } }, hz, {}, 40)
    eq(ranked[1].clear, false, "judged on the walk"); eq(ranked[1].yards, 260, "yards on foot")
end)

test("the recovery plan walks the terrain: the step across the lake is left for the one on this shore", function()
    ghost = false
    player.map, player.x, player.y = 1429, 0.1, 0.1
    RC.terrain = nil
    local plan = RC:Plan()
    assert(plan, "a plan")
    local text = table.concat(plan.lines, "\n")
    assert(text:find("This step can't be reached on foot from here", 1, true), text)
    assert(text:find("Do step 2 first", 1, true), text)
    assert(text:find("on foot", 1, true), text)
    eq(plan.terrain, true, "measured on the terrain")
    eq(plan.target.y, 0.8, "the arrow goes to step 2")
    -- Shown: the closing line says the way follows the terrain.
    local said = {}
    local p = print
    print = function(s) said[#said + 1] = tostring(s) end
    Engine.Print = function(_, s) said[#said + 1] = tostring(s) end
    RC:Show(false)
    print = p
    assert(table.concat(said, "\n"):find("follows the terrain data", 1, true), table.concat(said, "\n"))
end)

test("cut off from everything on foot: say so, no arrow", function()
    Engine:SelectGuide(g.id, 1)
    RC.terrain = nil
    -- Only the step across the lake: start on the far shore of the next step too.
    local g2 = H.newGuide({ H.at("COMPLETE", { questId = 3, x = 90, y = 50, note = "Across." }) })
    Engine:SelectGuide(g2.id, 1)
    local plan = RC:Plan()
    assert(plan.lines[#plan.lines]:find("Cliffs or water cut you off", 1, true), table.concat(plan.lines, "\n"))
    eq(plan.target, nil, "no arrow across the lake")
end)

test("without terrain data: straight lines, as before", function()
    Engine:SetSetting("referenceNavigation", false)
    RC.terrain = nil
    Engine:SelectGuide(g.id, 1)
    local plan = RC:Plan()
    eq(plan.terrain, false, "straight")
    eq(plan.target.y, 0.5, "the step itself (no terrain to say otherwise)")
    Engine:SetSetting("referenceNavigation", true)
end)

test("the line under the step works the terrain out in the background", function()
    RC.terrain, RC.flooding = nil, nil
    player.map, player.x, player.y = 1429, 0.1, 0.1
    local plan = RC:Plan(true)
    eq(plan.terrain, false, "not ready yet: straight for now")
    eq(RC.flooding, true, "a job is running")
    for _ = 1, 50 do Engine:RunJobsOnce(0.016) end
    assert(RC.terrain, "ready")
    plan = RC:Plan(true)
    eq(plan.terrain, true, "now on the terrain")
end)

H.done()
