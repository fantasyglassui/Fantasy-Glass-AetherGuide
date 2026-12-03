-- Faster and lighter: what runs often does less (Core.lua).
-- Run from the repo root: lua5.1 tests/perf_test.lua
-- For numbers over whole routes, see tests/bench.lua.

-- A frame clock (GetTime is the same all through a frame in the game) and a
-- ticker we can run by hand. Both must exist before the engine loads.
local clock = 100
function GetTime() return clock end
local tick
C_Timer = {
    NewTicker = function(_, fn) tick = fn; return {} end,
    After = function() end,
}

local H = dofile("tests/harness.lua")()
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
print("Performance tests")

local counts = {}
local function count(tbl, name)
    local real = tbl[name]
    tbl[name] = function(...) counts[name] = (counts[name] or 0) + 1; return real(...) end
end
count(C_Map, "GetPlayerMapPosition")
count(C_Map, "GetWorldPosFromMapPos")
count(_G, "UnitClass")
local function reset() for k in pairs(counts) do counts[k] = nil end end

-- Fifteen quests to pick up around you: closest task first measures them all.
local steps = {}
for i = 1, 15 do steps[i] = H.at("ACCEPT", { questId = 4000 + i, x = 30 + i, y = 40 }) end
local guide = H.newGuide(steps)

test("one evaluation reads your position once and each step's spot once", function()
    player.x, player.y = 0.5, 0.5
    clock = clock + 1
    Engine:SelectGuide(guide.id)
    clock = clock + 1
    reset()
    Engine:EvaluateProgress()
    eq(counts.GetPlayerMapPosition, 1, "your position, once")
    eq(counts.GetWorldPosFromMapPos, 1, "step spots were already worked out")
    eq(counts.UnitClass or 0, 1, "who you are, once")
end)

test("the closest task still follows you as you move", function()
    clock = clock + 1
    player.x, player.y = 0.31, 0.40
    Engine:EvaluateProgress()
    eq(select(2, Engine:GetActiveStep()), 1, "next to step 1")
    clock = clock + 1
    player.x, player.y = 0.45, 0.40
    Engine:EvaluateProgress()
    eq(select(2, Engine:GetActiveStep()), 15, "next to step 15")
end)

test("the ticker does nothing while you stand still", function()
    assert(tick, "ticker started")
    local evals = 0
    local real = Engine.EvaluateProgress
    Engine.EvaluateProgress = function(...) evals = evals + 1; return real(...) end
    for _ = 1, 10 do clock = clock + 1; tick() end
    local still = evals
    eq(still <= 1, true, "at most one check standing still, got " .. still)
    player.x = 0.40
    for _ = 1, 2 do clock = clock + 1; tick() end
    eq(evals > still, true, "checks again once you move")
    Engine.EvaluateProgress = real
end)

test("a travel step is checked every second while you walk, and finishes on arrival", function()
    local g = H.newGuide({ H.at("TRAVEL", { x = 60, y = 50 }), H.at("GRIND", { level = 60 }) })
    player.x, player.y = 0.5, 0.5
    clock = clock + 1
    Engine:SelectGuide(g.id)
    eq(select(2, Engine:GetActiveStep()), 1, "on the travel step")
    player.x = 0.55
    clock = clock + 1; tick()
    eq(select(2, Engine:GetActiveStep()), 1, "not there yet")
    player.x = 0.60
    clock = clock + 1; tick()
    eq(select(2, Engine:GetActiveStep()), 2, "arrived")
end)

test("a step's spot is worked out again if it points somewhere new", function()
    local s = H.at("TRAVEL", { x = 10, y = 10 })
    clock = clock + 1
    local c1, x1 = Engine:GetStepWorldPos(s)
    s.x = 20
    local _, x2 = Engine:GetStepWorldPos(s)
    eq(x1 ~= x2, true, "moved")
    eq(math.abs(x2 - 200) < 1e-9, true, "new spot")
end)

H.done()
