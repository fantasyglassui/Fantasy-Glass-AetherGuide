-- Quest reward planner (#144): picking across the route, and using the plan
-- on the quest window (your own rules still win).
-- Run from the repo root: lua5.1 tests/reward_planner_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "RewardRules.lua", "RewardPlanner.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local RP = Engine.RewardPlanner
print("AetherGuide reward planner")

test("a sword soon replaced loses to boots that last", function()
    local quests = {
        { id = 1, level = 20, items = { { id = 101, slot = "mainhand", score = 10 }, { id = 102, slot = "feet", score = 4 } } },
        { id = 2, level = 22, items = { { id = 201, slot = "mainhand", score = 15 }, { id = 202, slot = "head", score = 1 } } },
    }
    local plan = RP.Plan(quests, {})
    eq(plan[1], 102, "boots first"); eq(plan[2], 201, "then the better sword")
end)

test("nothing better than what you wear: no plan", function()
    local plan = RP.Plan({ { id = 1, level = 20, items = { { id = 101, slot = "feet", score = 4 } } } }, { feet = 9 })
    eq(plan[1], nil, "keep the usual picker")
end)

-- The quest window: two choices, item ids 101 and 102.
local links = { "item:101", "item:102" }
GetQuestItemLink = function(kind, i) return kind == "choice" and links[i] or nil end
GetQuestID = function() return 1 end
C_Item.GetItemInfoInstant = function(link) return tonumber(tostring(link):match("%d+")), "", "", "INVTYPE_FEET", 0, 4, 1 end
C_Item.GetItemInfo = function(link) link = "item:" .. tostring(link):match("%d+"); return link, link, 2, 20, 1, "", "", 1, "INVTYPE_FEET", 0, 1 end
GetItemStats = function() return { ITEM_MOD_STRENGTH_SHORT = 1 } end

test("the planned item is picked on the quest window", function()
    AetherGuideCharDB.rewardPlan = { [1] = 102 }
    eq(Engine:PickBestReward(2), 2, "planned")
    AetherGuideCharDB.rewardPlan = { [1] = 999 }
    assert(Engine:PickBestReward(2) ~= nil, "not offered: usual picker")
    Engine:SetSetting("rewardPlanner", false)
    AetherGuideCharDB.rewardPlan = { [1] = 102 }
    eq(Engine:PickBestReward(2), 1, "off: usual picker takes the first best")
    Engine:SetSetting("rewardPlanner", true)
end)

test("building the plan from the route and /ag rewards", function()
    Engine.GuideRewardIndex = { [5] = { 101, 102 } }
    local g = H.newGuide({ at("ACCEPT", { questId = 5, minLevel = 10 }), at("TURNIN", { questId = 5 }) })
    Engine:SelectGuide(g.id, 1)
    local quests = RP:RouteQuests()
    eq(#quests, 1, "one quest"); eq(#quests[1].items, 2, "two items")
    assert(pcall(Engine.slashCommands.rewards.fn, ""), "rewards")
end)

H.done()
