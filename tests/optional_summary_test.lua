-- Optional step summary (OptionalSummary.lua).
-- Run from the repo root: lua5.1 tests/optional_summary_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestRate.lua", "OptionalSummary.lua" })
-- Off by default (on by itself for Hardcore characters for the safety ones); these tests turn it on.
AetherGuideDB = AetherGuideDB or {}; AetherGuideDB.optionalSummary = true
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local OS = Engine.OptionalSummary
print("Optional step summary")

local titles = { [1] = "Side Job", [2] = "Main Job", [3] = "Extra Job", [4] = "Other Class" }
C_QuestLog.GetTitleForQuestID = function(q) return titles[q] end
C_Map.GetMapInfo = function(id) return id == 1429 and { name = "Elwynn Forest" } or nil end
local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = tostring(s) end

local g = H.newGuide({
    at("ACCEPT", { questId = 1, optional = true }),
    at("ACCEPT", { questId = 2 }),
    at("ACCEPT", { questId = 3, optional = true }),
    at("ACCEPT", { questId = 4, optional = true, class = "MAGE" }),
    at("TRAVEL", { zoneMapId = 1436 }),
})

test("skipped optional quests in the zone", function()
    H.completedQuests[3] = true
    local list = OS.Skipped(g, 5, 1429)
    eq(#list, 1, "one"); eq(list[1], 1, "Side Job")
    H.completedQuests[3] = nil
end)

test("leaving the zone lists them once, with XP from before", function()
    AetherGuideDB.questRate = { [3] = { xp = 450, sec = 200 } }
    OS.lastZone = 1429
    printed = {}
    local text = OS:StepChanged(g, 5)
    assert(text and text:find("leaving Elwynn Forest: optional quests you skipped there: Side Job, Extra Job %(450 XP when you did it before%)%."), tostring(text))
    OS.lastZone = 1429
    eq(OS:StepChanged(g, 5), nil, "once")
end)

test("same zone or setting off: quiet", function()
    OS.told = {}
    OS.lastZone = 1429
    eq(OS:StepChanged(g, 2), nil, "still in the zone")
    Engine:SetSetting("optionalSummary", false)
    OS.lastZone = 1429
    eq(OS:StepChanged(g, 5), nil, "off")
    Engine:SetSetting("optionalSummary", true)
end)

print = realPrint
H.done()
