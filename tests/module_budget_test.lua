-- 6.0 final #26: every one of the 43 modules new in 6.0 stays inside a
-- load and per-call budget (numbers from tests/profile_modules.lua, set at
-- 10 times or more the measured worst case so a slow machine doesn't fail
-- them, but a module that starts to do real work on every event does).
-- Run from the repo root: lua5.1 tests/module_budget_test.lua
local H = dofile("tests/harness.lua")()
local test, eq = H.test, H.eq
print("AetherGuide module budgets")

local BUDGET = {
    loadMs = 15,        -- measured worst 0.98 (GuideStudio)
    keptKB = 250,       -- measured worst 133 (DungeonBriefing)
    callUs = 100,       -- per event/callback/task call, measured worst 2.7 (Discovery, switched on)
    callBytes = 4096,   -- allocated per call, measured worst 544 (SmartDetours)
    totalMs = 80,       -- all 43 together, measured 18
    totalKB = 3000,     -- all 43 together, measured 1645
}
local NEW = {}
for m in ("ActivityLog AdventureGPS AdventureStats Atlas CraftProjects DangerCalibration Departure Discovery DungeonAtlas DungeonBriefing DungeonSync Expeditions ExploreHome FocusMode GoldPlans GuideStudio HardcoreReadiness HazardMap Itinerary Journey Landmarks LoginBriefing Lore Notebook ProfessionLedger QuestCombos QuestForecast QuestIntel QuestItemGuard QuestRecovery QuestStories RecipeCollection RecoveryRoute Resume RiskReward ScreenshotJournal SmartDetours Spending SurvivalHistory TownVisit TravelHistory Wealth Workshop"):gmatch("%S+") do NEW[#NEW + 1] = m end

local rows = assert(loadfile("tests/profile_modules.lua"))("--rows")
local byName = {}
for _, r in ipairs(rows) do byName[r.name] = r end

test("the profile covers all 43 new modules and each one loads", function()
    eq(#NEW, 43, "list of new modules")
    for _, m in ipairs(NEW) do
        local r = byName[m]
        if not r then error(m .. " is not in the profile (add it to GROUPS in tests/profile_modules.lua)") end
        eq(r.status, "ok", m .. " loads")
    end
    eq(#rows, 43, "profiled modules")
end)

test("no module goes over its load budget", function()
    for _, r in ipairs(rows) do
        if r.loadMs > BUDGET.loadMs then error(("%s takes %.2f ms to load (budget %d)"):format(r.name, r.loadMs, BUDGET.loadMs)) end
        if r.loadKB > BUDGET.keptKB then error(("%s keeps %.0f KB (budget %d)"):format(r.name, r.loadKB, BUDGET.keptKB)) end
    end
end)

test("no module goes over its per-call budget, switched off or on", function()
    for _, r in ipairs(rows) do
        for _, k in ipairs({ "evUs", "tkUs", "evUsOn", "tkUsOn" }) do
            if r[k] > BUDGET.callUs then error(("%s: %s is %.1f us a call (budget %d)"):format(r.name, k, r[k], BUDGET.callUs)) end
        end
        if r.allocOn > BUDGET.callBytes or r.allocOff > BUDGET.callBytes then
            error(("%s allocates %.0f bytes a call (budget %d)"):format(r.name, math.max(r.allocOn, r.allocOff), BUDGET.callBytes))
        end
    end
end)

test("the 43 together stay inside the total budget", function()
    local ms, kb = 0, 0
    for _, r in ipairs(rows) do ms, kb = ms + r.loadMs, kb + r.loadKB end
    if ms > BUDGET.totalMs then error(("all modules take %.1f ms to load (budget %d)"):format(ms, BUDGET.totalMs)) end
    if kb > BUDGET.totalKB then error(("all modules keep %.0f KB (budget %d)"):format(kb, BUDGET.totalKB)) end
end)

test("docs/6.0-PERFORMANCE.md has a row for every module", function()
    local f = assert(io.open("docs/6.0-PERFORMANCE.md"), "docs/6.0-PERFORMANCE.md is missing: lua5.1 tests/profile_modules.lua --markdown")
    local text = f:read("*a"); f:close()
    for _, m in ipairs(NEW) do
        if not text:find("| " .. m .. " |", 1, true) then error(m .. " is missing from docs/6.0-PERFORMANCE.md") end
    end
end)

H.done()
