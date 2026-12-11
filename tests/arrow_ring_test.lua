-- Progress ring and arrival pulse on the arrow window.
-- Run from the repo root: lua5.1 tests/arrow_ring_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua", "Windows.lua", "ArrowRing.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide arrow progress ring and pulse")
local AR, AW = Engine.ArrowRing, Engine.ArrowWindow

local objs = {}
C_QuestLog.IsOnQuest = function(q) return q == 77 end
C_QuestLog.IsComplete = function() return false end
C_QuestLog.GetQuestObjectives = function(q) return q == 77 and objs or {} end

test("fraction: each objective counts the same, capped at full", function()
    assert(AR.Fraction({}) == nil, "nothing to count")
    assert(AR.Fraction(nil) == nil)
    local f = AR.Fraction({ { numFulfilled = 5, numRequired = 10 }, { numFulfilled = 1, numRequired = 1, finished = true } })
    assert(math.abs(f - 0.75) < 1e-9, f)
    assert(AR.Fraction({ { numFulfilled = 12, numRequired = 10 } }) == 1, "capped")
    assert(AR.Fraction({ { numFulfilled = 0, numRequired = 0 } }) == 0, "not finished, nothing counted")
end)

test("marks lit for a fraction", function()
    assert(AR.Lit(nil) == 0)
    assert(AR.Lit(0.5, 36) == 18)
    assert(AR.Lit(1, 36) == 36)
    assert(AR.Lit(2, 36) == 36)
end)

local g = { id = "ring_test", title = "Ring", category = "Complete Campaign (12-60)",
    steps = { { action = "COMPLETE", questId = 77, zoneMapId = 1429, x = 50, y = 50, note = "Kill things" },
              { action = "TURNIN", questId = 77, zoneMapId = 1429, x = 51, y = 50, note = "Hand it in" } } }
assert(Engine:RegisterGuide(g))

local function litMarks()
    local n = 0
    for _, c in ipairs(AW.frame.children) do
        if c.kind == "Texture" and c.shown and c.color and c.color[2] == 1.0 and c.color[1] == 0.40 then n = n + 1 end
    end
    return n
end

test("the ring fills as the objectives do", function()
    objs[1] = { numFulfilled = 3, numRequired = 6 }
    Engine:SelectGuide(g.id, 1)
    AR:Refresh()
    assert(AR.lit == 18, "half: " .. tostring(AR.lit))
    assert(litMarks() == 18, "18 marks drawn: " .. litMarks())
    objs[1] = { numFulfilled = 6, numRequired = 6, finished = true }
    UI.fire("QUEST_LOG_UPDATE")
    assert(AR.lit == 36, "full")
end)

test("no ring on steps without objectives to count", function()
    Engine:JumpToStep(2)
    AR:Refresh()
    assert(AR.fraction == nil and AR.lit == 0, "hidden")
    assert(litMarks() == 0)
end)

test("the setting turns it off", function()
    Engine:JumpToStep(1)
    Engine:SetSetting("arrowProgressRing", false)
    assert(AR.fraction == nil, "off")
    Engine:SetSetting("arrowProgressRing", true)
    assert(AR.fraction ~= nil, "back")
end)

test("the pulse grows and fades", function()
    local s0, a0 = AR.PulseAt(0)
    local s1, a1 = AR.PulseAt(AR.PULSE_SECONDS)
    assert(s0 == 70 and a0 == 0.6, "starts at the ring")
    assert(s1 == 110 and a1 == 0, "ends bigger and gone")
end)

test("arriving pulses once; staying arrived doesn't pulse again", function()
    AW.frame:Show()
    AW:SetArrived(false)
    local before = AR.pulses or 0
    AW:SetArrived(true)
    AW:SetArrived(true)
    assert((AR.pulses or 0) == before + 1, "one pulse")
    assert(AW.arrived == true, "the arrow window still knows")
    AW:SetArrived(false)
    Engine:SetSetting("arrowPulse", false)
    AW:SetArrived(true)
    assert((AR.pulses or 0) == before + 1, "no pulse with the setting off")
    Engine:SetSetting("arrowPulse", true)
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
