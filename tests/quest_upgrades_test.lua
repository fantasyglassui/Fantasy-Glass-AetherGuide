-- Gear upgrade alert from quests: a chat line at pickup when a reward is better.
-- Run from the repo root: lua5.1 tests/quest_upgrades_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestUpgrades.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local QU = Engine.QuestUpgrades
print("AetherGuide quest reward upgrades")

-- A quest log with one quest (id 77) at index 3.
local log = { choices = {}, rewards = {} }
GetQuestLogIndexByID = function(q) return q == 77 and 3 or 0 end
SelectQuestLogEntry = function() end
GetQuestLogSelection = function() return 1 end
GetNumQuestLogChoices = function() return #log.choices end
GetNumQuestLogRewards = function() return #log.rewards end
GetQuestLogItemLink = function(kind, i) return (kind == "choice" and log.choices or log.rewards)[i] end
INVTYPE_CHEST = "Chest"
local equipLocs = { ["[Vest]"] = "INVTYPE_CHEST", ["[Ring]"] = "INVTYPE_FINGER" }
C_Item.GetItemInfoInstant = function(link) return 1, nil, nil, equipLocs[link] end

-- The gear advisor's verdicts, stubbed.
local verdicts = {}
Engine.Gear.Compare = function(_, link) return verdicts[link] end

local said = {}
local oldPrint = print
local function capture(fn) said = {}; print = function(s) said[#said + 1] = s end; fn(); print = oldPrint end

test("the line names the slot and the gain", function()
    eq(QU.Text({ link = "[Vest]", slot = "Chest", gain = 0.15, wearable = true }),
        "Quest reward upgrade for your Chest: [Vest] (+15%).", "upgrade")
    eq(QU.Text({ link = "[Vest]", slot = "Chest", gain = 0.15, wearable = true, choice = true }),
        "Quest reward upgrade for your Chest: [Vest] (pick it as your reward) (+15%).", "a choice")
    eq(QU.Text({ link = "[Vest]", reqLevel = 12, wearable = false }), "Quest reward upgrade at level 12: [Vest].", "later")
    eq(QU.Text({ link = "[Ring]", slot = "Finger", empty = true, wearable = true }),
        "Quest reward for your empty Finger slot: [Ring].", "empty slot")
end)

test("picking up a quest with an upgrade says so once", function()
    log.choices = { "[Ring]", "[Vest]" }
    verdicts = { ["[Vest]"] = { gain = 0.2, wearable = true, replaces = "[Old]", reqLevel = 5 },
                 ["[Ring]"] = { gain = 0.1, wearable = true, replaces = "[Old ring]", reqLevel = 5 } }
    capture(function() fire("QUEST_ACCEPTED", 3, 77) end)
    eq(#said, 1, "one line")
    assert(said[1]:find("[Vest]", 1, true) and said[1]:find("Chest", 1, true), said[1])
    capture(function() fire("QUEST_ACCEPTED", 3, 77) end)
    eq(#said, 0, "not twice")
end)

test("no upgrade, nothing said; not loaded yet, nothing guessed", function()
    QU.told = {}
    verdicts = {}
    capture(function() QU:Check(77) end)
    eq(#said, 0, "no upgrade")
    QU.told = {}
    log.choices = { nil, "[Vest]" }
    log.choices[1] = nil
    GetNumQuestLogChoices = function() return 2 end
    eq(QU:Best(QU:LogRewards(77)), false, "a link is missing")
    capture(function() QU:Check(77) end)
    eq(#said, 0, "nothing guessed")
end)

test("the setting turns it off", function()
    QU.told = {}
    GetNumQuestLogChoices = function() return #log.choices end
    log.choices = { "[Vest]" }
    verdicts = { ["[Vest]"] = { gain = 0.2, wearable = true, replaces = "[Old]" } }
    Engine:SetSetting("questUpgradeAlert", false)
    capture(function() QU:Check(77) end)
    eq(#said, 0, "off")
    Engine:SetSetting("questUpgradeAlert", true)
    capture(function() QU:Check(77) end)
    eq(#said, 1, "on")
end)

H.done()
