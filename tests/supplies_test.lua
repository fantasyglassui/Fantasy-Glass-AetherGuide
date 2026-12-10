-- Supplies before a long stretch: low ammo and reagents (and food and water).
-- Run from the repo root: lua5.1 tests/supplies_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "Bags.lua", "Shopping.lua",
    "ClassTime.lua", "Supplies.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SU = Engine.Supplies
print("AetherGuide supplies")

-- Bags: item id -> count, and what each item is.
local bag = {}
local kinds = { [2512] = { 6, 2 }, [17031] = { 5, 0 }, [159] = { 0, 0, "Drink" }, [4540] = { 0, 0, "Food" } }
C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
    GetContainerItemInfo = function(b, slot)
        local e = bag[slot]
        return e and { itemID = e[1], stackCount = e[2] } or nil
    end,
    GetContainerNumFreeSlots = function() return 10, 0 end,
}
C_Item.GetItemInfoInstant = function(id)
    local k = kinds[id]
    if k then return id, nil, nil, "", 0, k[1], k[2] end
    if id == "bow" then return 1, nil, nil, "INVTYPE_RANGED", 0, 2, 2 end
end
C_Item.GetItemSpell = function(id) return kinds[id] and kinds[id][3] end
C_Spell = { GetSpellName = function(id) return id == 430 and "Drink" or id == 433 and "Food" or nil end }
GetInventoryItemLink = function(_, slot) return slot == 18 and "bow" or nil end
UnitPowerType = function() return 0 end
Engine.ItemName = function(_, id) return ({ [17031] = "Rune of Teleportation" })[id] or tostring(id) end

test("low is under a quarter of your target", function()
    eq(SU.IsLow(100, 1000), true, "100 of 1000")
    eq(SU.IsLow(300, 1000), false, "300 of 1000")
    eq(SU.IsLow(0, 0), false, "never bought")
    eq(SU.IsLow(0, 2), true, "none of a small target")
end)

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 1 }),
    H.at("COMPLETE", { questId = 1, x = 10, y = 10 }),
    H.at("COMPLETE", { questId = 2, x = 90, y = 90 }),
    H.at("TURNIN", { questId = 1, vendor = { food = true, water = true, ammo = true } }),
})

test("the next shopping stop on the route", function()
    eq(SU.NextStop(guide, 1, "ammo"), 4, "step 4 sells ammo")
    eq(SU.NextStop(guide, 1, "reagents"), nil, "no reagents ahead")
    eq(SU.MarksVendors(guide), true, "the route marks vendors")
    eq(SU.MarksVendors({ steps = { {} } }), false, "a route without marks")
end)

test("a line when low on arrows before a long stretch", function()
    bag = { { 2512, 120 } }
    SU.LONG = 0 -- any stretch counts, for the test
    local line = SU:AmmoLine(guide.steps[1], guide, 1)
    assert(line and line:find("arrows (120)", 1, true), tostring(line))
    bag = { { 2512, 900 } }
    eq(SU:AmmoLine(guide.steps[1], guide, 1), nil, "plenty")
    bag = { { 2512, 120 }, { 17031, 2 } }
    line = SU:AmmoLine(guide.steps[1], guide, 1)
    assert(line and line:find("Rune of Teleportation (2)", 1, true), tostring(line))
    eq(SU:AmmoLine(guide.steps[4], guide, 4), nil, "not at the shop itself")
    Engine:SetSetting("suppliesCheck", false)
    eq(SU:AmmoLine(guide.steps[1], guide, 1), nil, "off")
    Engine:SetSetting("suppliesCheck", true)
end)

test("no marks on the route, no guess", function()
    local plain = H.newGuide({ H.at("ACCEPT", { questId = 5 }), H.at("TURNIN", { questId = 5 }) })
    bag = { { 2512, 10 } }
    eq(SU:MinutesToShop(plain, 1, "ammo"), nil, "unknown")
    eq(SU:AmmoLine(plain.steps[1], plain, 1), nil, "nothing said")
end)

test("short of food and water against your targets", function()
    local short = SU.Short({ food = 25, water = 4 }, { food = 20, water = 20 }, { food = true, water = true })
    eq(#short, 1, "only water"); eq(short[1].kind, "water", "water"); eq(short[1].have, 4, "four")
    eq(#SU.Short({ water = 0 }, { water = 20 }, { water = false }), 0, "a warrior needs no water")
end)

test("at the last food stop before a long stretch", function()
    local g = H.newGuide({
        H.at("TURNIN", { questId = 7, vendor = { food = true, water = true } }),
        H.at("COMPLETE", { questId = 8, x = 90, y = 10 }),
        H.at("COMPLETE", { questId = 9, x = 10, y = 90 }),
    })
    bag = { { 159, 4 } }
    SU.LONG = 0
    local line = SU:FoodLine(g.steps[1], g, 1)
    assert(line and line:find("4 drinks (you keep 20)", 1, true), tostring(line))
    assert(line:find("0 food (you keep 20)", 1, true), line)
    eq(SU:FoodLine(g.steps[2], g, 2), nil, "not a shopping stop")
    Engine:SetSetting("shoppingStops", true)
    eq(SU:FoodLine(g.steps[1], g, 1), nil, "bought for you anyway")
    Engine:SetSetting("shoppingStops", false)
    Engine:SetSetting("foodWaterCheck", false)
    eq(SU:FoodLine(g.steps[1], g, 1), nil, "off")
    Engine:SetSetting("foodWaterCheck", true)
    bag = { { 159, 40 }, { 4540, 40 } }
    eq(SU:FoodLine(g.steps[1], g, 1), nil, "stocked up")
end)

H.done()
