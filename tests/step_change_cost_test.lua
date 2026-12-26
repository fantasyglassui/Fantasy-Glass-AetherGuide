-- 10.1.2: a step change does no slow one-off work ("script ran too long" in
-- "batched progress"). A map's terrain and the quest link index are built in
-- the background, and the tracker draws again when they're ready.
-- Run from the repo root: lua5.1 tests/step_change_cost_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()
for _ = 1, 200 do if not E.loginQuiet then break end; E:RunJobsOnce(0.016) end

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) assert(a == b, (what or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a)) end
local function runJobs(n) for _ = 1, n or 400 do if #E:JobsPending() == 0 then return end; E:RunJobsOnce(0.016) end end
print("AetherGuide: step change cost")

-- A 64x64 test map stored the compressed way, as the shipped maps are.
local R = E.ReferenceWorld
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function tok(n) local a, b, c = math.floor(n / 4096), math.floor(n / 64) % 64, n % 64; return alphabet:sub(a + 1, a + 1) .. alphabet:sub(b + 1, b + 1) .. alphabet:sub(c + 1, c + 1) end
local dict = ("P//FVV0A"):rep(1) .. ("P//FVV1A"):rep(1)
local parts = {}
for i = 1, 64 * 64 * 3 do parts[i] = tok(i % 7 == 0 and 1 or 0) end
R:RegisterTerrainCompressed(9901, 64, { 0, 0, 1000, 1000 }, dict, table.concat(parts))

test("a map not unpacked yet isn't unpacked on the spot", function()
    local told = 0
    eq(R:ZoneReady(9901, function() told = told + 1 end), nil, "not ready the first time")
    assert(not (R.decoded and R.decoded[9901]), "nothing unpacked yet")
    eq(R:ZoneReady(9901, function() told = told + 1 end), nil, "asked again: still waiting, one job")
    local n = 0; for _, j in ipairs(E:JobsPending()) do if j.name == "terrain 9901" then n = n + 1 end end
    eq(n, 1, "one background job")
    runJobs()
    assert(R.decoded[9901], "unpacked in the background")
    eq(told, 2, "everyone who asked is told")
    local z = R:ZoneReady(9901)
    assert(z and z.packed and #z.packed == 64 * 64 * 3 * 8, "ready now, the same as R:Zone")
    eq(z.packed, R:Zone(9901).packed, "same data")
end)

test("unpacking a map takes several frames, not one", function()
    R.decoded[9901] = nil
    R:ZoneReady(9901)
    local frames = 0
    while R.decoded[9901] == nil and frames < 400 do E:RunJobsOnce(0.016); frames = frames + 1 end
    assert(frames >= 3, "spread over frames: " .. frames)
end)

test("the step line waits for the quest links instead of building them", function()
    local QG, QI = E.QuestGraph, E.QuestIntel
    runJobs()
    E.registryRevision = (E.registryRevision or 0) + 1 -- a guide was added
    eq(QG:LinksIfReady(), nil, "stale after a guide loads: not built here")
    eq(QI:PickupsIfFresh(), nil, "pickups not rebuilt here either")
    eq(QG:RulesOut(1, true), nil, "the conflict line gets nothing this time")
    local redraws, was = 0, E.RedrawTracker
    E.RedrawTracker = function(...) redraws = redraws + 1; if was then return was(...) end end
    runJobs()
    E.RedrawTracker = was
    assert(QG:LinksIfReady(), "built in the background")
    assert(redraws >= 1, "and the tracker drew again")
    assert(type(QG:RulesOut(1, true)) == "table", "the conflict line works again")
    assert(type(QG:RulesOut(1)) == "table", "other callers build at once as before")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
