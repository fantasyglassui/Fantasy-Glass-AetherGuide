-- Crafting queues: craft order and shopping list for an item, from known recipes.
-- Run from the repo root: lua5.1 tests/craft_queue_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "CraftQueue.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CQ, CP, AP = Engine.CraftQueue, Engine.CraftProfit, Engine.AuctionPrices
print("AetherGuide crafting queues")

GetRealmName = function() return "Test" end
local bags = {}
GetItemCount = function(id) return bags[id] or 0 end

-- A bag of 4 bolts; a bolt is 4 silk.
CP:Learn("Tailoring", 4305, "Bolt of Silk Cloth", 1, { [4306] = 4 })
CP:Learn("Tailoring", 4245, "Small Silk Pack", 1, { [4305] = 3, [2321] = 2 })

test("parts first, then the item; the rest is a shopping list", function()
    local plan = CQ:Plan(4245, 2)
    eq(#plan.crafts, 2, "two crafts"); eq(plan.crafts[1].id, 4305, "bolts first"); eq(plan.crafts[1].times, 6, "six bolts")
    eq(plan.crafts[2].id, 4245, "then the pack"); eq(plan.crafts[2].times, 2, "two packs")
    local buy = {}
    for _, b in ipairs(plan.buy) do buy[b.id] = b.count end
    eq(buy[4306], 24, "24 silk"); eq(buy[2321], 4, "4 thread")
end)

test("what you have is used first", function()
    bags = { [4305] = 2, [4306] = 5 }
    local plan = CQ:Plan(4245, 1)
    eq(plan.crafts[1].times, 1, "one bolt more"); local buy = {}
    for _, b in ipairs(plan.buy) do buy[b.id] = b.count end
    eq(buy[4306], nil, "silk in the bags is enough")
    bags = {}
end)

test("costs only from your prices; unknown ones counted", function()
    AP:Record(4306, "Silk Cloth", 100, "Alliance", AP.Today())
    local plan = CQ:Plan(4305, 1)
    eq(plan.cost, 400, "four silk"); eq(plan.unknown, 0, "all priced")
    plan = CQ:Plan(4245, 1)
    eq(plan.unknown, 1, "thread unpriced")
end)

test("the pack's leveling recipes count too", function()
    Engine:RegisterProfessionData({ pack = "t", recipes = { [3275] = { name = "Linen Bandage", makes = 1251, reagents = { { 2589, 1 } } } } })
    local plan = CQ:Plan(1251, 5)
    eq(plan.buy[1].id, 2589, "linen"); eq(plan.buy[1].count, 5, "five")
end)

test("a CRAFT step shows the parts to make first", function()
    local fn
    for _, nl in ipairs(Engine.noteProviders or {}) do if nl.id == "craftQueue" then fn = nl.fn end end
    if fn then
        local line = fn({ action = "CRAFT", itemId = 4245, count = 1 })
        assert(line and line:find("Make first", 1, true) and line:find("4305", 1, true), "make bolts first")
        eq(fn({ action = "CRAFT", itemId = 99999 }), nil, "no recipe, no line")
    end
end)

test("/ag craftqueue runs", function()
    for _, a in ipairs({ "", "small silk pack 2", "4245", "99999" }) do assert(pcall(Engine.slashCommands.craftqueue.fn, a), a) end
end)

H.done()
