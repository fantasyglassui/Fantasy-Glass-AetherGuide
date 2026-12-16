-- "Under an hour" (4.5 #19): guides you can finish in one sitting, from real
-- numbers only (your pace log, the route's estimate, your class's learned
-- pace); a guide without any isn't listed.
-- Run from the repo root: lua5.1 tests/guide_time_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: under an hour")

function UnitLevel() return 22 end
function UnitClass() return "Hunter", "HUNTER" end
function UnitFactionGroup() return "Alliance" end
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice

local GT, D = Engine.GuideTime, Engine.Dashboard
local function G(id, title, n, lo, hi)
    local steps = {}
    for i = 1, n do steps[i] = { action = "ACCEPT", questId = 860000 + #id * 100 + i, zoneMapId = 1436, x = 50, y = 50, note = "Step " .. i .. "." } end
    return { id = id, title = title, category = "Gathering routes", faction = "Alliance", minLevel = lo or 18, maxLevel = hi or 26, steps = steps }
end
local route = G("gt_route", "Copper loop", 4)
local mine = G("gt_mine", "Linen run", 10)
local long = G("gt_long", "Long haul", 4)
local none = G("gt_none", "No numbers", 4)
local high = G("gt_high", "Too high", 4, 40, 45)
local active = G("gt_active", "On it now", 4)
for _, g in ipairs({ route, mine, long, none, high, active }) do Engine:RegisterGuide(g) end
AetherGuide:RegisterRouteData({ paceEstimates = {
    gt_route = { [1436] = { 30, 3, 20 }, [1437] = { 10, 1, 21 } },
    gt_long = { [1436] = { 70, 4, 20 } },
    gt_high = { [1436] = { 20, 4, 40 } },
    gt_active = { [1436] = { 20, 4, 20 } },
} })
local function E(g) for _, e in ipairs(D:Entries()) do if e.id == g.id then return e end end end

test("loads without an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(GT, "Engine.GuideTime")
end)

test("the route's estimate, for the part you have left", function()
    Engine:SelectGuide(active.id, 1)
    D.entries = nil
    local m, src = GT.Estimate(E(route))
    eq(m, 40, "the whole guide")
    eq(src, "route", "from the route")
    AetherGuideCharDB.guideProgress[route.id] = 3
    m = GT.Estimate(E(route))
    eq(m, 20, "half of it left")
    AetherGuideCharDB.guideProgress[route.id] = #route.steps + 1
    eq(GT.Estimate(E(route)), nil, "finished: nothing")
    AetherGuideCharDB.guideProgress[route.id] = nil
    -- Not loaded: the route's steps count.
    local m2 = GT.Estimate({ id = "gt_route_unloaded" })
    eq(m2, nil, "no numbers, nothing")
end)

test("your own pace beats the route's, once 20 steps are timed", function()
    AetherGuideDB.paceLog = AetherGuideDB.paceLog or {}
    AetherGuideDB.paceLog[mine.id] = { ["1436"] = { seconds = 1140, steps = 19, runs = 1, afk = 0, first = 1 } }
    eq(GT.Estimate(E(mine)), nil, "19 steps: not yet")
    AetherGuideDB.paceLog[mine.id]["1436"] = { seconds = 1200, steps = 20, runs = 1, afk = 0, first = 1 }
    local m, src = GT.Estimate(E(mine))
    eq(m, 10, "a minute a step, ten steps")
    eq(src, "yours", "your own")
    AetherGuideCharDB.guideProgress[mine.id] = 6
    eq(GT.Estimate(E(mine)), 5, "five left")
    AetherGuideCharDB.guideProgress[mine.id] = nil
end)

test("your class's pace only once it's learned", function()
    local CT = Engine.ClassTime
    eq(GT.Estimate(E(none)), nil, "nothing learned: nothing")
    local factor, minutes = CT.Factor, CT.Minutes
    CT.Factor = function() return 1.2 end
    CT.Minutes = function() return 33, true end
    local m, src = GT.Estimate(E(none))
    eq(m, 33, "learned")
    eq(src, "class", "your class")
    CT.Factor, CT.Minutes = factor, minutes
end)

test("the row: at your level, an hour or less, quickest first, not the one you're on", function()
    local items = GT.Items(D:Entries())
    local ids = {}
    for _, it in ipairs(items) do ids[#ids + 1] = it.entry.id end
    eq(table.concat(ids, ","), "gt_mine,gt_route", "the two")
    eq(items[1].text, "Linen run  ·  10m", "title and time")
    local title, lines = items[2].tip()
    eq(title, "Copper loop", "tooltip")
    eq(lines[1].text, "About 40m to finish.", "how long")
    eq(lines[2].text, "From the route's own estimate.", "from where")
    eq(items[1].tip and select(2, items[1].tip())[2].text, "From the time its steps took you.", "yours")
end)

test("For you: the row and the picks' time", function()
    D:Show()
    local row
    for _, r in ipairs(D.homeRows) do if r.id == "hour" then row = r end end
    assert(row, "the row: " .. table.concat(D.homePanels or {}, ","))
    eq(row.head:GetText(), "Under an hour", "heading")
    eq(row.chips[1].text:GetText(), "Linen run  ·  10m", "first")
    for _, p in ipairs(D.picks) do
        if p.entry.id == route.id then eq(p.time, "about 40m", "the pick says how long") end
        if p.entry.id == none.id then eq(p.time, nil, "nothing without numbers") end
    end
    row.chips[2].scripts.OnClick(row.chips[2], "LeftButton")
    eq(AetherGuideCharDB.activeGuideId, route.id, "a click starts it")
    eq(D:IsShown(), false, "closed")
end)

test("nothing under an hour: no row", function()
    AetherGuideDB.paceLog = {}
    AetherGuideCharDB.guideProgress[route.id] = #route.steps + 1
    Engine:SelectGuide(active.id, 1)
    D:Show()
    for _, r in ipairs(D.homeRows) do assert(r.id ~= "hour", "no row") end
    D:Hide()
end)

test("no errors along the way", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    for _, e in ipairs(Engine.errorLog) do error(e.where .. ": " .. e.msg) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
