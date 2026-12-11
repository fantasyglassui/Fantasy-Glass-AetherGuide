-- 8.1 phase 07: crafting orders (8070) and the production plan (8065).
-- Run from the repo root: lua5.1 tests/craft_orders_test.lua
local H = dofile("tests/prof81_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local CO, WS, CPJ, PD = E.CraftOrders, E.Workshop, E.CraftProjects, E.ProfData
print("AetherGuide 8.1 crafting orders and production plans")

local BOLT, CLOTH, CLOAK, THREAD = 2996, 2589, 5000, 2321
local recipes = {
    [BOLT] = { made = 1, r = { [CLOTH] = 2 }, prof = "Tailoring" },
    [CLOAK] = { made = 1, r = { [BOLT] = 3, [THREAD] = 1 }, prof = "Tailoring" },
}
E.CraftQueue.Recipe = function(_, id) return recipes[id] end
local bags = {}
local deps = { recipe = function(id) return recipes[id] end, price = function() return nil end, have = function(id) return bags[id] or 0 end }

test("adding orders: who and what are needed, the count is capped, names are cleaned", function()
    local store = { list = {} }
    local o = CO.Add(store, "Mi|cffra", CLOAK, 2, 10)
    eq(o.who, "Micffra", "a pipe can't colour the name")
    eq(o.count, 2, "two")
    eq(CO.Add(store, "", CLOAK, 1, 11), nil, "no name")
    eq(CO.Add(store, "Bo", nil, 1, 11), nil, "no item")
    eq(CO.Add(store, "Bo", CLOAK, 5000, 11), nil, "too many")
    eq(#store.list, 1, "only the good one")
end)

test("a full list lets go of the oldest handed-over order, and refuses when all are open", function()
    local store = { list = {} }
    for i = 1, CO.MAX do CO.Add(store, "P" .. i, CLOAK, 1, i) end
    eq(CO.Add(store, "Late", CLOAK, 1, 100), nil, "all open: refused")
    store.list[3].done = 50
    eq(CO.Add(store, "Late", CLOAK, 1, 100) ~= nil, true, "room made")
    eq(#store.list, CO.MAX, "still at the cap")
    for _, o in ipairs(store.list) do eq(o.who ~= "P3", true, "the finished one went") end
end)

test("orders are listed open first, oldest first, and numbered that way", function()
    local store = { list = {} }
    local a = CO.Add(store, "A", CLOAK, 1, 30)
    local b = CO.Add(store, "B", BOLT, 1, 10)
    local c = CO.Add(store, "C", BOLT, 1, 20)
    b.done = 40
    local s = CO.Sorted(store)
    eq(s[1], c, "oldest open first")
    eq(s[2], a, "then the next")
    eq(s[3], b, "handed over last")
    eq(CO.Get(store, 2), a, "number two")
    eq(CO.Get(store, 9), nil, "no number nine")
end)

test("organizing: the same item from several people is batched, and what you hold is ready", function()
    local store = { list = {} }
    CO.Add(store, "A", BOLT, 2, 1)
    CO.Add(store, "B", BOLT, 3, 2)
    CO.Add(store, "C", CLOAK, 1, 3)
    local org = CO.Organize(store, function(id) return id == BOLT and 4 or 0 end)
    eq(#org.batches, 1, "one batch")
    eq(org.batches[1].count, 5, "five bolts together")
    eq(org.ready[store.list[1]], true, "the oldest is served first")
    eq(org.ready[store.list[2]], nil, "two left aren't enough for three")
end)

test("materials: yours planned together, the customer's kept apart, orders in a project left out", function()
    local store = { list = {} }
    bags = { [CLOTH] = 4 }
    CO.Add(store, "A", CLOAK, 1, 1)
    local theirs = CO.Add(store, "B", BOLT, 2, 2)
    theirs.mats = true
    local inProject = CO.Add(store, "C", CLOAK, 5, 3)
    inProject.project = "Orders"
    local plan = CO.Plan(store, deps)
    local buy = {}
    for _, b in ipairs(plan.own.buy) do buy[b.id] = b.count end
    eq(buy[CLOTH], 2, "six cloth for three bolts, four held")
    eq(buy[THREAD], 1, "a thread")
    eq(plan.theirCount, 1, "one order with their materials")
    eq(plan.theirs.buy[1].count, 4, "their four cloth, none from your bags")
    local needs = CO.NeedsOf(store, deps)
    eq(needs[CLOTH], 6, "the cloth you hold and the cloth to get")
end)

test("orders become a crafting project once", function()
    AetherGuideCharDB.craftProjects = nil
    AetherGuideCharDB.craftOrders = nil
    local store = CO.Store()
    CO.Add(store, "A", CLOAK, 1, 1)
    CO.Add(store, "B", CLOAK, 2, 2)
    local p, msg = CO:ToProject()
    eq(p and p.items[1].count, 3, "three cloaks to make")
    eq(msg:find("2 orders", 1, true) ~= nil, true, "says how many")
    eq(store.list[1].project, p.name, "marked")
    local again = CO:ToProject()
    eq(again, nil, "nothing left to add")
    eq(next(CO:Needs()), nil, "orders in a project aren't counted twice")
end)

test("the orders word: add, note, mats, done, drop and the list", function()
    AetherGuideCharDB.craftOrders = nil
    H.capture(function() WS:Command("orders add Mira " .. CLOAK .. " 2") end)
    local o = CO.Store().list[1]
    eq(o and o.who, "Mira", "added")
    eq(o.count, 2, "two")
    H.capture(function() WS:Command("orders note 1 for her | bank") end)
    eq(o.note, "for her  bank", "note kept without the pipe")
    H.capture(function() WS:Command("orders mats 1") end)
    eq(o.mats, true, "they bring the materials")
    local lines = H.capture(function() WS:Command("orders") end)
    eq(H.has(lines, "1. Mira: 2"), true, "listed")
    eq(H.has(lines, "they bring the materials"), true, "marked")
    H.capture(function() WS:Command("orders done 1") end)
    eq(o.done ~= nil, true, "handed over")
    lines = H.capture(function() WS:Command("orders done 7") end)
    eq(H.has(lines, "No order with that number"), true, "a wrong number says so")
    H.capture(function() WS:Command("orders clear") end)
    eq(#CO.Store().list, 0, "handed-over orders cleared")
    lines = H.capture(function() WS:Command("orders add Mira") end)
    eq(H.has(lines, "Type who it's for"), true, "no item")
end)

test("skill from crafts follows the recipe's range and stops when it turns grey", function()
    local r = { from = 1, to = 40 }
    local to, gained = CO.SkillFrom(r, 10, 5)
    eq(gained, 5, "a point a craft early on")
    to, gained = CO.SkillFrom(r, 38, 10)
    eq(to < 41, true, "stops at grey")
    eq(gained > 0 and gained < 3, true, "half points late in the range")
    eq(select(2, CO.SkillFrom(r, nil, 3)), 0, "no skill, no estimate")
end)

test("the production plan: mail, then get, then make, with the skill it gives", function()
    local sum = { buy = { { id = CLOTH, count = 10, each = 50 }, { id = THREAD, count = 1 } },
        crafts = { { id = BOLT, times = 5, prof = "Tailoring" }, { id = CLOAK, times = 1, prof = "Tailoring" } } }
    local plan = CO.Production(sum, {
        name = function(id) return "item" .. id end,
        recipeFor = function(id) return id == BOLT and PD.data.recipes[100] or nil end,
        skill = function() return 10 end,
        holders = function(id) if id == CLOTH then return { { name = "Bo", n = 4 } } end return {} end,
        source = function(id) if id == THREAD then return "sold by someone" end end,
        known = function(id) return id ~= CLOAK end,
    })
    eq(plan.steps[1].kind, "mail", "mail first")
    eq(plan.steps[1].text, "Mail 4 item2589 from Bo.", "what and from whom")
    eq(plan.steps[2].kind, "get", "then get")
    eq(plan.steps[2].text:find("Get 6 item2589", 1, true) ~= nil, true, "the rest of the cloth")
    eq(plan.steps[3].text:find("sold by someone", 1, true) ~= nil, true, "where it comes from")
    eq(plan.steps[4].kind, "make", "then make")
    eq(plan.steps[4].text:find("about 5 skill", 1, true) ~= nil, true, "skill from the bolts")
    eq(plan.steps[5].text:find("learn the recipe first", 1, true) ~= nil, true, "a recipe to learn")
    eq(plan.skill.Tailoring.from, 10, "from")
    eq(plan.skill.Tailoring.to, 15, "to")
end)

test("the produce word and pages run", function()
    AetherGuideCharDB.craftProjects = nil
    local lines = H.capture(function() WS:Command("produce") end)
    eq(H.has(lines, "No crafting project to plan"), true, "no project")
    local p = CPJ.New(CPJ.Store(), "Cloaks", 1)
    CPJ.AddItem(p, CLOAK, 1)
    lines = H.capture(function() WS:Command("produce 1") end)
    eq(H.has(lines, "Production plan for Cloaks"), true, "planned")
    eq(H.has(lines, "Make "), true, "a craft step")
    for _, page in ipairs({ "orders", "produce:", "produce:1" }) do
        eq(#WS:Rows(page, {}, function() end) > 1, true, page .. " has rows")
    end
end)

H.done()
