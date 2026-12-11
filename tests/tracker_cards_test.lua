-- What's next after a turn-in, and the zone intro card.
-- Run from the repo root: lua5.1 tests/tracker_cards_test.lua
local H = dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua", "Windows.lua", "RouteAhead.lua", "TrackerCards.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide tracker cards")
local TC = Engine.TrackerCards
local function step(action, extra)
    local s = { action = action, zoneMapId = 1429, x = 50, y = 50 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

local g = { id = "cards_test", title = "Cards", category = "Complete Campaign (12-60)", steps = {
    step("ACCEPT", { questId = 1, note = "Get it" }),
    step("TURNIN", { questId = 1, note = "Hand it in" }),
    step("ACCEPT", { questId = 2, note = "The next one", x = 55 }),
    step("COMPLETE", { questId = 2, zoneMapId = 1436, note = "Westfall" }),
} }
assert(Engine:RegisterGuide(g))
local card = function() return _G.AetherGuideTrackerCard end

test("a turn-in that moves the route on shows what's next", function()
    _G.AetherGuideTrackerFrame:Show()
    Engine:SelectGuide(g.id, 2)
    Engine:NextStep()
    assert(card() and card():IsShown(), "card shown")
    assert(TC.shown.kind == "next", "next card")
    assert(TC.shown.body:find("The next one", 1, true) or TC.shown.body:find("Accept", 1, true), TC.shown.body)
    assert(TC.shown.body:find("yards away", 1, true), TC.shown.body)
    UI.runTimers(6)
    assert(not card():IsShown(), "gone after a few seconds")
end)

test("no card after other steps, or going back", function()
    card():Hide()
    Engine:SelectGuide(g.id, 1)
    Engine:NextStep()
    assert(not card():IsShown(), "an accept isn't a turn-in")
    Engine:JumpToStep(3); card():Hide()
    Engine:JumpToStep(2)
    assert(not card():IsShown(), "going back")
end)

test("the setting turns it off", function()
    Engine:SetSetting("nextStepCard", false)
    Engine:SelectGuide(g.id, 2)
    Engine:NextStep()
    assert(not card():IsShown(), "off")
    Engine:SetSetting("nextStepCard", true)
end)

test("where: another zone by name, else how far", function()
    local real = Engine.GetStepWhere
    Engine.GetStepWhere = function() return { sameZone = false, zone = "Westfall" } end
    assert(TC.WhereText(g.steps[4]) == "in Westfall")
    Engine.GetStepWhere = real
end)

-- Zone intro
local z = { id = "zone_test", title = "Zones", category = "Complete Campaign (12-60)", steps = {
    step("TURNIN", { questId = 10, zoneMapId = 1429 }),
    step("ACCEPT", { questId = 11, zoneMapId = 1436 }),
    step("ACCEPT", { questId = 12, zoneMapId = 1436 }),
    step("COMPLETE", { questId = 11, zoneMapId = 1436 }),
    step("TURNIN", { questId = 11, zoneMapId = 1436 }),
    step("TRAVEL", { zoneMapId = 1436 }),
} }
assert(Engine:RegisterGuide(z))

test("the zone's part of the route: steps and quests", function()
    local plan = TC.ZonePlan(z, 1, 1436)
    assert(plan.steps == 5 and plan.quests == 2 and plan.first == 2, ("%d %d"):format(plan.steps, plan.quests))
    assert(TC.ZonePlan(z, 1, 9999) == nil, "not on the route")
end)

test("card text: levels, quests and time only when you've played it", function()
    local head, body = TC.ZoneText("Westfall", { steps = 5, quests = 2 }, 10, 20, nil)
    assert(head == "Westfall" and body == "levels 10-20, 2 quests on your route.", body)
    head, body = TC.ZoneText("Westfall", { steps = 30, quests = 1 }, nil, nil, 60)
    assert(body == "1 quest on your route, about 30 min at your pace.", body)
end)

test("time comes from your own past runs, with enough steps timed", function()
    AetherGuideDB.paceLog = { zone_test = { ["1436"] = { seconds = 600, steps = 10 } } }
    assert(TC.PacePerStep("zone_test", 1436) == 60)
    AetherGuideDB.paceLog.zone_test["1436"].steps = 3
    assert(TC.PacePerStep("zone_test", 1436) == nil, "too few")
    AetherGuideDB.paceLog = nil
end)

test("entering the zone shows the card once a session", function()
    card():Hide()
    Engine:SelectGuide(z.id, 1)
    C_Map.GetBestMapForUnit = function() return 1436 end
    C_Map.GetMapInfo = function(id) return id == 1436 and { name = "Westfall", mapType = 3 } or nil end
    UI.fire("ZONE_CHANGED_NEW_AREA")
    assert(card():IsShown() and TC.shown.kind == "zone" and TC.shown.head == "Westfall", "shown")
    card():Hide()
    UI.fire("ZONE_CHANGED_NEW_AREA")
    assert(not card():IsShown(), "once")
end)

test("the zone card setting turns it off", function()
    TC.seenZones = {}
    Engine:SetSetting("zoneIntroCard", false)
    UI.fire("ZONE_CHANGED_NEW_AREA")
    assert(not card():IsShown(), "off")
    Engine:SetSetting("zoneIntroCard", true)
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
