-- 8.1 phase 19, Aether Logistics: inventory by purpose (8181), quest items to
-- keep (8182), bank planner (8183), supply directory (8184), transfer
-- checklist (8185), bag space ahead (8186), restocking (8187), one vendor
-- stop (8188), spare materials (8189) and the trip manifest (8190).
-- Run from the repo root: lua5.1 tests/logistics_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
print("AetherGuide: logistics")
UI.login()

local LG = E.Logistics

-- Items: 1 Wolf Pelt (quest), 2 Linen Cloth (trade, stack 20), 3 Copper Bar
-- (trade), 4 Bread (food), 5 Broken Fang (grey), 6 Old Sword (weapon),
-- 7 Hearthstone (other), 8 Gnoll Paw (quest leftover), 9 Silk (trade).
local ITEMS = {
    [1] = { name = "Wolf Pelt", class = 12, stack = 10, quality = 1 },
    [2] = { name = "Linen Cloth", class = 7, stack = 20, quality = 1 },
    [3] = { name = "Copper Bar", class = 7, stack = 20, quality = 1 },
    [4] = { name = "Bread", class = 0, stack = 20, quality = 1 },
    [5] = { name = "Broken Fang", class = 15, stack = 5, quality = 0 },
    [6] = { name = "Old Sword", class = 2, stack = 1, quality = 2 },
    [7] = { name = "Hearthstone", class = 15, stack = 1, quality = 1 },
    [8] = { name = "Gnoll Paw", class = 12, stack = 10, quality = 1 },
    [9] = { name = "Silk Cloth", class = 7, stack = 20, quality = 1 },
}

local function Facts(over)
    local f = {
        me = "Tester-Testrealm",
        item = function(id) return ITEMS[id] end,
        supply = function(id) return id == 4 and "food" or nil end,
        bags = { [1] = 3, [2] = 30, [3] = 5, [4] = 4, [5] = 2, [6] = 1, [7] = 1, [8] = 1 },
        bagSlots = { [1] = 1, [2] = 3, [3] = 1, [4] = 1, [5] = 1, [6] = 1, [7] = 1, [8] = 1 },
        free = 6,
        bank = { [1] = 5, [3] = 10, [9] = 40, [4] = 20 },
        status = { [1] = { kind = "keep", why = "a quest in your log needs this" }, [8] = { kind = "sell", why = "its quest is done" } },
        objectives = { { quest = 100, title = "Wolves", text = "Wolf Pelt: 3/8", need = 8, have = 3 },
                       { quest = 101, title = "Claws", text = "Bear Claw: 0/4", need = 4, have = 0 } },
        questItems = {}, titles = { [100] = "Wolves", [101] = "Claws" },
        route = {},
        reserved = { [2] = { n = 30, need = 20, why = { "Bags" } }, [3] = { n = 5, need = 12, why = { "Bars" } } },
        currentProject = "Bars",
        goals = {},
        supplies = { { kind = "food", have = 4, target = 20 } },
        chars = {
            ["Tester-Testrealm"] = { name = "Tester", realm = "Testrealm", faction = "Alliance" },
            ["Alt-Testrealm"] = { name = "Alt", realm = "Testrealm", faction = "Alliance", bags = { [3] = 4, [2] = 10 }, bank = { [3] = 6 } },
            ["Horde-Testrealm"] = { name = "Hordie", realm = "Testrealm", faction = "Horde", bags = { [3] = 99 } },
            ["Far-Other"] = { name = "Far", realm = "Other", faction = "Alliance", bags = { [3] = 50 } },
        },
        now = 1000,
    }
    for k, v in pairs(over or {}) do f[k] = v end
    return f
end

test("the files loaded, the word is registered once and listed in help", function()
    assert(LG and LG.Views and LG.Run, "module")
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    assert(E.slashCommands.inventory, "no /ag inventory")
    for w in pairs(E.slashWordsRegisteredTwice or {}) do error("registered twice: " .. w) end
    assert(E.Ascension.sources.logistics, "opportunity source")
end)

---------------------------------------------------------------------------
-- 8181
---------------------------------------------------------------------------
test("every bag item gets one purpose, in a fixed order", function()
    local f = Facts()
    local want = { [1] = "quest", [2] = "project", [3] = "project", [4] = "supplies", [5] = "junk", [6] = "gear", [7] = "other", [8] = "leftover" }
    for id, p in pairs(want) do eq((LG.Purpose(f, id)), p, "purpose of " .. id) end
    local groups = LG.Center(f)
    eq(groups[1].purpose, "quest", "quests first")
    eq(groups[#groups].purpose, "other", "the rest last")
    local n = 0
    for _, g in ipairs(groups) do n = n + #g.items end
    eq(n, 8, "every item once")
end)

test("a goal item and an unplanned trade good", function()
    local f = Facts({ reserved = {}, goals = { [3] = { n = 1, why = "one of your goals" } } })
    eq((LG.Purpose(f, 3)), "goal", "goal")
    local p, why = LG.Purpose(f, 2)
    eq(p, "trade", "trade")
    assert(why, "says nothing uses it")
end)

test("empty bags give no groups", function()
    eq(#LG.Center(Facts({ bags = {} })), 0, "none")
end)

---------------------------------------------------------------------------
-- 8182
---------------------------------------------------------------------------
test("objectives are parsed both ways round", function()
    local name, have, need = LG.ParseObjective("Wolf Pelt: 3/8")
    eq(name, "wolf pelt", "name"); eq(have, 3, "have"); eq(need, 8, "need")
    name, have, need = LG.ParseObjective("2/5 Gnoll Paw")
    eq(name, "gnoll paw", "name 2"); eq(need, 5, "need 2")
    eq(LG.ParseObjective("Kill the boss"), nil, "no item")
    eq(LG.ParseObjective(nil), nil, "nil")
end)

test("quest items: in the bank, still to get, and kept", function()
    local rows = LG.QuestDeps(Facts())
    eq(rows[1].name, "Wolf Pelt", "bank first")
    eq(rows[1].state, "bank", "3 in bags, 5 in bank, 8 needed")
    eq(rows[2].state, "get", "bear claw still to get")
    eq(rows[2].id, nil, "no id for an item you don't hold")
    eq(rows[2].name, "Bear Claw", "named as the quest log says")
    local f = Facts({ bags = { [1] = 8 }, objectives = { { quest = 100, title = "Wolves", text = "Wolf Pelt: 8/8", need = 8, have = 8 } } })
    eq(LG.QuestDeps(f)[1].state, "ok", "a finished objective is still kept")
end)

test("items the route documents for a quest, and later route steps", function()
    local f = Facts({ objectives = {}, questItems = { [100] = { [8] = true } }, route = { { id = 7, n = 1, step = 9 } } })
    local rows = LG.QuestDeps(f)
    eq(#rows, 2, "two rows")
    local names = rows[1].name .. "," .. rows[2].name
    assert(names:find("Gnoll Paw") and names:find("Hearthstone"), names)
end)

---------------------------------------------------------------------------
-- 8183
---------------------------------------------------------------------------
test("bank plan: take out quest items, current project and supplies; put in the rest", function()
    local plan = LG.BankPlan(Facts())
    assert(plan.known, "bank seen")
    local take = {}
    for _, r in ipairs(plan.takeOut) do take[r.id] = r.n end
    eq(take[1], 5, "wolf pelts: the 5 short")
    eq(take[3], 7, "copper bars: 12 needed, 5 in bags")
    eq(take[4], 16, "bread up to 20")
    local put = {}
    for _, r in ipairs(plan.putIn) do put[r.id] = r.why end
    assert(put[2] and put[2]:find("Bags"), "linen is for another project")
    eq(put[3], nil, "current project stays")
    eq(plan.idle[1].id, 9, "silk in the bank, nothing uses it")
end)

test("bank plan without a bank seen", function()
    local nb = Facts(); nb.bank = nil
    local plan = LG.BankPlan(nb)
    eq(plan.known, false, "unknown")
    eq(#plan.takeOut, 0, "nothing to take")
end)

---------------------------------------------------------------------------
-- 8184
---------------------------------------------------------------------------
test("directory: only your realm and side, what you still need", function()
    local f = Facts()
    local h = LG.Holders(f, 3)
    eq(#h, 1, "the horde and other realm characters are left out")
    eq(h[1].n, 10, "bags and bank")
    local rows = LG.Directory(f)
    eq(#rows, 0, "copper: 15 held, 12 needed, nothing short")
    f.reserved[3].need = 30
    rows = LG.Directory(f)
    eq(rows[1].name, "Copper Bar", "copper short")
    eq(rows[1].need, 15, "short by 15")
end)

test("directory search by name", function()
    local rows = LG.Directory(Facts(), "cloth")
    eq(#rows, 2, "linen and silk")
    eq(rows[1].name, "Linen Cloth", "sorted")
    eq(rows[1].holders[1].name, "Alt", "alt holds linen")
    eq(#LG.Directory(Facts(), "nothing like it"), 0, "no match")
end)

---------------------------------------------------------------------------
-- 8185
---------------------------------------------------------------------------
test("transfers: suggested, added once, ticked when they arrive", function()
    local f = Facts()
    f.reserved[3].need = 30
    local sugg = LG.SuggestTransfers(f)
    eq(#sugg, 1, "one suggestion")
    eq(sugg[1].n, 10, "all the alt holds")
    eq(sugg[1].from, "Alt", "from alt")
    local list = {}
    eq(LG.AddTransfers(list, sugg, f, 5), 1, "added")
    eq(LG.AddTransfers(list, sugg, f, 6), 0, "not twice")
    eq(list[1].base, 15, "what you held")
    local send, get = LG.TransfersFor(list, f.me)
    eq(#send, 0, "nothing to send"); eq(#get, 1, "one coming")
    eq(select(1, LG.TransfersFor(list, "Alt-Testrealm"))[1].row.id, 3, "the alt sends it")
    eq(LG.TickArrived(list, f, 7), 0, "not yet")
    f.bags[3] = 15
    eq(LG.TickArrived(list, f, 8), 1, "arrived")
    eq(list[1].done, 8, "ticked")
    local cap = {}
    for i = 1, 3 do cap[i] = { id = i, n = 1, fromKey = "a", toKey = "b" } end
    eq(LG.AddTransfers({}, cap, f, 1, 2), 2, "capped")
end)

---------------------------------------------------------------------------
-- 8186
---------------------------------------------------------------------------
test("slots for more of an item", function()
    eq((LG.SlotsFor(0, 0, 25, 20)), 2, "25 new in stacks of 20")
    eq((LG.SlotsFor(10, 1, 10, 20)), 0, "fits the stack you have")
    eq((LG.SlotsFor(10, 1, 11, 20)), 1, "one over")
    eq((LG.SlotsFor(0, 0, 0, 20)), 0, "nothing coming")
    local n, sure = LG.SlotsFor(0, 0, 3, nil)
    eq(n, 1, "unknown stack: one slot"); eq(sure, false, "an estimate")
end)

test("bag space ahead adds up the route, quests, shopping, bank and loot room", function()
    local f = Facts({ route = { { id = 9, n = 25, action = "BUY" }, { id = 7, n = 1, action = "TURNIN" } } })
    local restock = LG.Restock(f)
    local inc = LG.Incoming(f, { restock = restock, bank = LG.BankPlan(f), transfers = {} })
    local fc = LG.Forecast(f, inc)
    -- silk 25: 2, bear claw (no id): 1, bread 16 from the bank (so none bought): 4+16=20 -> 0,
    -- wolf 5 more: 3+5=8 -> 0, copper 7: 12 -> 0, loot 4
    eq(fc.need, 2 + 1 + 4, "slots")
    eq(fc.short, 1, "6 free")
    eq(fc.sure, false, "loot room and the claw are estimates")
    local nf = Facts(); nf.free = nil
    local none = LG.Forecast(nf, {}, 0)
    eq(none.short, nil, "no free count, no shortfall")
    eq(none.need, 0, "nothing")
end)

---------------------------------------------------------------------------
-- 8187
---------------------------------------------------------------------------
test("restock: your amounts, reagents and a raid for your role", function()
    local f = Facts({ reagents = { { id = 9, count = 2 } }, reagentTarget = 10 })
    local raid = { name = "Molten Core", rows = {
        { id = 3, n = 8, roles = { "tank" }, src = "Blacksmithing" },
        { id = 6, n = 1, roles = { "healer" } },
        { id = 2, n = 5 } } }
    local rows = LG.Restock(f, raid, { tank = true })
    local by = {}
    for _, r in ipairs(rows) do by[(r.kind or "") .. (r.id or "")] = r end
    eq(by.food, nil, "the bank's bread covers it")
    f.bank[4] = 6
    local food
    for _, r in ipairs(LG.Restock(f)) do if r.kind == "food" then food = r end end
    eq(food.buy, 10, "16 short, 6 in the bank")
    eq(food.bank, 6, "bank shown")
    eq(by.reagents9.buy, 8, "reagents")
    eq(by.raid3.buy, 3, "tank row")
    eq(by.raid3.bank, 10, "bank count shown")
    eq(by.raid6, nil, "healer row left out")
    eq(by.raid2, nil, "already have 30 linen")
    eq(#LG.Restock(Facts({ supplies = {} })), 0, "stocked up")
end)

---------------------------------------------------------------------------
-- 8188
---------------------------------------------------------------------------
test("one vendor stop: sell and buy together", function()
    local f = Facts()
    f.bank[4] = nil
    local trip = LG.VendorTrip(f, LG.Restock(f))
    eq(#trip.sell, 1, "one leftover"); eq(trip.greys, 1, "one grey")
    local text = LG.VendorText(trip)
    assert(text:find("sell 1 quest leftovers and 1 grey items"), text)
    assert(text:find("buy 16 food"), text)
    eq(LG.VendorText({ sell = {}, greys = 0, buy = {} }), nil, "nothing to say")
end)

---------------------------------------------------------------------------
-- 8189
---------------------------------------------------------------------------
test("spare materials", function()
    local f = Facts()
    f.bagSlots[2] = 3 -- 30 linen over 3 slots: 2 would do
    f.bank[2] = 5
    local kinds = {}
    for _, r in ipairs(LG.Redundancy(f)) do kinds[r.kind .. r.id] = r end
    assert(kinds.leftover8, "gnoll paw")
    assert(kinds.surplus2, "linen: 35 held, 20 needed")
    eq(kinds.surplus2.n, 15, "15 over")
    assert(kinds.stacks2, "split stacks")
    assert(kinds.spread3, "copper on you and the alt")
    eq(kinds.spread9, nil, "silk only on you")
    eq(kinds.unused9, nil, "silk in the bank isn't in the bags")
    eq(#LG.Redundancy(Facts({ bags = {}, bank = {}, chars = {}, reserved = {} })), 0, "nothing")
end)

---------------------------------------------------------------------------
-- 8190
---------------------------------------------------------------------------
test("the trip manifest puts it all in one list", function()
    local f = Facts()
    f.bank[4] = nil
    local restock = LG.Restock(f)
    local bank = LG.BankPlan(f)
    local secs = LG.Manifest({ depart = { { ok = false, text = "Repair first" }, { ok = true, text = "fine" } }, bank = bank,
        restock = restock, trip = LG.VendorTrip(f, restock), forecast = LG.Forecast(f, LG.Incoming(f, { restock = restock, bank = bank })),
        transfers = { { row = { id = 3, n = 4, from = "Alt" }, name = "Copper Bar" } }, quests = LG.QuestDeps(f) })
    local titles = {}
    for _, s in ipairs(secs) do titles[#titles + 1] = s.title end
    eq(table.concat(titles, "|"), "Before you go|From the bank|Shopping|Make room|Bag space|Still to come from your other characters|Quest items to keep", "sections")
    eq(secs[1].lines[1], "Repair first", "only the misses")
    eq(#LG.Manifest({ depart = { { ok = false, id = "food", text = "Buy food" } } }), 0, "food has its own section")
    eq(#LG.Manifest({}), 0, "empty")
end)

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
test("every /ag inventory view runs in the game stand-in", function()
    AetherGuideDB.profChars = AetherGuideDB.profChars or {}
    for _, w in ipairs({ "", "quests", "bank", "alts", "alts linen", "transfer", "transfer add", "transfer clear all", "space",
        "restock", "restock molten", "vendor", "spare", "trip", "nonsense" }) do
        local ok, err = pcall(LG.Run, LG, w)
        assert(ok, w .. ": " .. tostring(err))
    end
    local ok, opp = pcall(E.Ascension.sources.logistics, {})
    assert(ok and type(opp) == "table", "opportunities")
    assert(type(E.KnowledgeSearch and E:KnowledgeSearch("linen", 5) or {}) == "table", "knowledge search")
end)

test("the transfer list is bounded in saved data", function()
    local found
    for _, r in ipairs(E.HistoryBounds.RULES) do if r.path == "logisticsTransfers" then found = r end end
    assert(found, "rule")
    eq(found.cap, LG.MAX_TRANSFERS, "cap matches")
end)

test("the vendor line only under merchant steps, and only when on", function()
    eq(LG:VendorLine({ action = "TRAVEL" }), nil, "not a merchant")
    E:SetSetting("vendorTripLine", false)
    eq(LG:VendorLine({ action = "BUY", vendor = { food = true } }), nil, "off")
    E:SetSetting("vendorTripLine", true)
    local ok = pcall(LG.VendorLine, LG, { action = "BUY", vendor = { food = true } })
    assert(ok, "runs")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
