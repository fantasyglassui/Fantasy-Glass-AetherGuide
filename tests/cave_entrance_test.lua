-- Cave entrance hints (CaveEntrance.lua).
-- Run from the repo root: lua5.1 tests/cave_entrance_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "MyPins.lua", "Guidance.lua", "CaveEntrance.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local CE = Engine.CaveEntrance
print("Cave entrance hints")

local indoors = false
IsIndoors = function() return indoors end

test("going in remembers the last spot outside, and a step done inside saves it", function()
    local g = H.newGuide({ H.at("COMPLETE", { questId = 1, x = 50, y = 50 }), H.at("TURNIN", { questId = 1, x = 10, y = 10 }) })
    Engine:SelectGuide(g.id, 1)
    player.map, player.x, player.y = 1429, 0.45, 0.5
    CE:Tick(0)
    indoors = true
    player.x = 0.5
    CE:Tick(1)
    local _, door = CE.state()
    assert(door and math.abs(door.x - 0.45) < 1e-9, "the way in")
    Engine:JumpToStep(2)
    local e = CE:Saved(g.steps[1])
    assert(e and math.abs(e.x - 0.45) < 1e-9, "saved")
end)

test("next time from outside the arrow goes to the way in first", function()
    local step = H.at("COMPLETE", { questId = 1, x = 50, y = 50 })
    indoors = false
    player.x, player.y = 0.3, 0.5
    local hint = Engine:GetTravelHint(step)
    assert(hint and hint.kind == "entrance", "entrance hint")
    assert(math.abs(hint.target.x - 450) < 1e-6, "target is the way in")
    player.x = 0.452
    eq(CE:Target(step), nil, "at the door: go on to the step")
    player.x = 0.3; indoors = true
    eq(CE:Target(step), nil, "already inside")
    indoors = false
    Engine.MyPins:PointAt(1429, 0.9, 0.9, "pin")
    local h2 = Engine:GetTravelHint(step)
    assert(not (h2 and h2.kind == "entrance"), "your pin comes first")
end)

H.done()
