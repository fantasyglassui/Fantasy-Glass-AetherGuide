-- Reward preview on hover (RewardPreview.lua).
-- Run from the repo root: lua5.1 tests/reward_preview_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "RewardPreview.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RP = Engine.RewardPreview
print("Reward preview on hover")

Engine.GuideRewardIndex = { [33] = { 80, 6070 } }
C_Item.GetItemNameByID = function(id) return ({ [80] = "Soft Fur-lined Shoes", [6070] = "Wolfskin Bracers" })[id] end
local log = { [7] = { choices = { { "Sword", 1 }, { "Shield", 1 } }, items = { { "Potion", 2 } }, money = 150 } }
local selected = 0
GetQuestLogIndexByID = function(q) return log[q] and q or 0 end
GetQuestLogSelection = function() return selected end
SelectQuestLogEntry = function(i) selected = i end
GetNumQuestLogChoices = function() return #log[selected].choices end
GetQuestLogChoiceInfo = function(i) local c = log[selected].choices[i]; return c[1], "", c[2] end
GetNumQuestLogRewards = function() return #log[selected].items end
GetQuestLogRewardInfo = function(i) local c = log[selected].items[i]; return c[1], "", c[2] end
GetQuestLogRewardMoney = function() return log[selected].money end

local function tip()
    local t = { lines = {} }
    function t:AddLine(s) self.lines[#self.lines + 1] = s end
    function t:Show() end
    return t
end

test("a quest in your log shows its real rewards, and the log selection comes back", function()
    selected = 3; log[3] = { choices = {}, items = {}, money = 0 }
    local t = tip()
    Engine:AddStepTooltip(t, H.at("TURNIN", { questId = 7 }))
    eq(t.lines[1], "Choose one: Sword, Shield", "choices")
    eq(t.lines[2], "You get: Potion ×2", "items")
    eq(t.lines[3], "Money: 1s 50c", "money")
    eq(selected, 3, "selection restored")
end)

test("otherwise the reward data, marked as maybe different", function()
    local t = tip()
    Engine:AddStepTooltip(t, H.at("ACCEPT", { questId = 33 }))
    eq(t.lines[1], "Rewards (from our data, may differ): Soft Fur-lined Shoes, Wolfskin Bracers", "data")
    t = tip()
    Engine:AddStepTooltip(t, H.at("ACCEPT", { questId = 99 }))
    eq(#t.lines, 0, "nothing known, nothing added")
end)

test("the setting turns it off", function()
    Engine:SetSetting("rewardPreview", false)
    local t = tip()
    Engine:AddStepTooltip(t, H.at("TURNIN", { questId = 7 }))
    eq(#t.lines, 0, "off")
    Engine:SetSetting("rewardPreview", true)
end)

H.done()
