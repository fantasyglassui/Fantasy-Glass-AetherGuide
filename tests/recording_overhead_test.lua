-- 6.0 final #29: the analytics and recording features cost next to nothing
-- when they are off and a small, bounded amount per event when they are on.
-- Numbers from tests/recording_bench.lua, budgets set at several times the
-- measured worst case (a slow machine must not fail them).
-- Run from the repo root: lua5.1 tests/recording_overhead_test.lua
local rows, savedWhenOff, E, fire = assert(loadfile("tests/recording_bench.lua"))("--rows")
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
print("AetherGuide analytics and recording overhead")

local BUDGET = {
    offUs = 12,       -- with the feature off, per call (measured worst 3.2: SurvivalHistory's close-call watch, which the hardcore helpers use)
    offBytes = 512,   -- measured worst 313
    onUs = 60,        -- with it on, per call (measured worst 10.2, the once-a-second task)
    onBytes = 4096,   -- measured worst 2128
    schedulerUs = 40, schedulerBytes = 2048,   -- the shared scheduler pass with everything off (measured 4.8 us, 736 bytes)
    taskAddsUs = 30,  -- what one feature's task adds to a pass (measured worst 5.4)
}

-- The once-a-second row is the whole navigation scheduler (every task of every loaded feature, not only
-- these): its "off" is the shared baseline, so it is held to a looser budget and what a feature adds is
-- checked as the difference.
local function isTick(r) return r.label == "once-a-second task" end

test("off: every call is cheap and allocates next to nothing", function()
    for _, r in ipairs(rows) do
        local us, bytes = BUDGET.offUs, BUDGET.offBytes
        if isTick(r) then us, bytes = BUDGET.schedulerUs, BUDGET.schedulerBytes end
        if r.offUs > us then error(("%s / %s off: %.2f us (budget %d)"):format(r.feature, r.label, r.offUs, us)) end
        if r.offB > bytes then error(("%s / %s off: %.0f bytes (budget %d)"):format(r.feature, r.label, r.offB, bytes)) end
    end
end)

test("on: every call stays inside the budget, and adds little to the scheduler pass", function()
    for _, r in ipairs(rows) do
        if r.onUs > BUDGET.onUs then error(("%s / %s on: %.2f us (budget %d)"):format(r.feature, r.label, r.onUs, BUDGET.onUs)) end
        if r.onB > BUDGET.onBytes then error(("%s / %s on: %.0f bytes (budget %d)"):format(r.feature, r.label, r.onB, BUDGET.onBytes)) end
        if isTick(r) and r.onUs - r.offUs > BUDGET.taskAddsUs then
            error(("%s adds %.2f us to the scheduler pass (budget %d)"):format(r.feature, r.onUs - r.offUs, BUDGET.taskAddsUs))
        end
    end
end)

test("off: nothing is saved", function()
    for k, made in pairs(savedWhenOff) do eq(made, false, "saved table " .. k .. " while off") end
end)

test("off: the busy events have no listener from the recorders", function()
    local owners = E:GameEventOwners()
    for _, owner in ipairs({ "ActivityLog", "TravelHistory", "Recorder" }) do
        eq(owners[owner], nil, owner .. " listens to nothing while off")
    end
    -- The ones that stay are rare events, or SurvivalHistory's health watch (for the hardcore helpers), for you only.
    local busy = { QUEST_LOG_UPDATE = true, UNIT_SPELLCAST_SUCCEEDED = true, LOOT_OPENED = true, PLAYER_MONEY = true, BAG_UPDATE_DELAYED = true }
    for _, owner in ipairs({ "SurvivalHistory", "ScreenshotJournal" }) do
        for _, ev in ipairs(owners[owner] or {}) do if busy[ev] then error(owner .. " listens to " .. ev .. " while off") end end
    end
end)

test("TravelHistory and the Recorder listen only while they are on", function()
    E:SetSetting("travelHistory", true)
    assert(E:GameEventOwners().TravelHistory, "TravelHistory listens while on")
    E:SetSetting("travelHistory", false)
    eq(E:GameEventOwners().TravelHistory, nil, "and stops when switched off")
    E:SetSetting("recordRoutes", true)
    E.Recorder:Start("overhead test")
    assert(E:GameEventOwners().Recorder, "the Recorder listens while recording")
    E.Recorder:Stop()
    eq(E:GameEventOwners().Recorder, nil, "and stops when the recording stops")
    E.Recorder:Clear(); E:SetSetting("recordRoutes", false)
end)

test("an event for another unit never reaches a unit-limited listener", function()
    local got = {}
    E:OnGameEvent("UNIT_POWER_UPDATE", "OverheadTest", function(_, unit) got[#got + 1] = unit end, "player")
    E:OnGameEvent("UNIT_AURA", "OverheadTest2", function(_, unit) got[#got + 1] = "list:" .. unit end, { "player", "pet" })
    fire("UNIT_POWER_UPDATE", "target"); fire("UNIT_POWER_UPDATE", "player")
    fire("UNIT_AURA", "party1"); fire("UNIT_AURA", "pet"); fire("UNIT_AURA", "player")
    eq(table.concat(got, ","), "player,list:pet,list:player", "only the units asked for")
    -- SurvivalHistory's health watch is limited to you.
    local SH, n = E.SurvivalHistory, 0
    local real = SH.OnHealth
    SH.OnHealth = function(...) n = n + 1; return real(...) end
    local hp, combat = UnitHealth, UnitAffectingCombat
    local ok, err = pcall(function()
        SH.state = nil
        UnitAffectingCombat = function() return false end
        -- v11 (E:OnPlayerHealth): above the close-call line with no close call
        -- under way, the hub doesn't even call the watch.
        UnitHealth = function() return 80 end
        assert(0.8 > SH.Line(), "80% is above the close-call line")
        fire("UNIT_HEALTH", "player"); eq(n, 0, "your health above the line: not reached")
        UnitHealth = function() return 10 end      -- 10%, in a fight: under the line
        UnitAffectingCombat = function() return true end
        fire("UNIT_HEALTH", "target"); fire("UNIT_HEALTH", "party2"); eq(n, 0, "other units' health")
        fire("UNIT_HEALTH", "player"); eq(n, 1, "your health")
        assert(SH.state, "a close call under way")
        -- During a close call every change reaches it, so it sees the recovery.
        UnitHealth = function() return 80 end
        fire("UNIT_HEALTH", "player"); eq(n, 2, "a close call under way: reached above the line too")
        eq(SH.state, nil, "back over the safe line: the close call is over")
        fire("UNIT_HEALTH", "player"); eq(n, 2, "and after it, above the line: not reached again")
    end)
    UnitHealth, UnitAffectingCombat, SH.state = hp, combat, nil
    SH.OnHealth = real
    assert(ok, err)
    E:OffGameEvent("UNIT_POWER_UPDATE", "OverheadTest"); E:OffGameEvent("UNIT_AURA", "OverheadTest2")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
