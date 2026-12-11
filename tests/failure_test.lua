-- 5.0 #143: parts broken on purpose, to show the rest carries on. The whole
-- add-on is loaded; then a note line, a game event handler, a callback and a
-- slash command are made to fail, and everything else must still work.
-- Run from the repo root: lua5.1 tests/failure_test.lua
dofile("tests/harness.lua")                       -- the WoW API stand-ins only
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide failure tests")

test("a note line that throws doesn't take the others with it", function()
    Engine:RegisterNoteLine("broken", function() error("on purpose") end, 1)
    Engine:RegisterNoteLine("fine", function() return "still here" end, 2)
    local lines = Engine:GetNoteLines({ action = "TRAVEL" }, { id = "x", steps = {} }, 1)
    local found = false
    for _, l in ipairs(lines) do if l == "still here" then found = true end end
    assert(found, "the working line is there")
end)

test("a game event handler that keeps failing is turned off; the others still hear the event", function()
    local heard = 0
    Engine:OnGameEvent("PLAYER_TARGET_CHANGED", "BrokenOnPurpose", function() error("on purpose") end)
    Engine:OnGameEvent("PLAYER_TARGET_CHANGED", "FineListener", function() heard = heard + 1 end)
    for _ = 1, 8 do UI.fire("PLAYER_TARGET_CHANGED") end
    assert(heard == 8, "the working listener heard every one (" .. heard .. ")")
    assert(Engine:FeatureEnabled("BrokenOnPurpose") == false, "the broken one was turned off")
    assert(Engine:FeatureEnabled("FineListener") ~= false, "the working one stays on")
end)

test("a callback that throws doesn't stop the next one", function()
    local after = false
    Engine:RegisterCallback("TEST_FAILURE_EVENT", function() error("on purpose") end)
    Engine:RegisterCallback("TEST_FAILURE_EVENT", function() after = true end)
    Engine:FireEvent("TEST_FAILURE_EVENT")
    assert(after, "the second callback ran")
end)

test("the tracker still moves on after all that", function()
    local g = { id = "failure_test_guide", title = "Failure test", category = "Complete Campaign (12-60)",
        steps = { { action = "TRAVEL", zoneMapId = 1429, x = 50, y = 50 }, { action = "TRAVEL", zoneMapId = 1429, x = 60, y = 60 } } }
    assert(Engine:RegisterGuide(g))
    Engine:SelectGuide(g.id, 1)
    Engine:AdvanceStep()
    local _, idx = Engine:GetActiveStep()
    assert(idx == 2, "on step 2 (" .. tostring(idx) .. ")")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
