-- Shopping stop tests. Run from the repo root: lua5.1 tests/shopping_test.lua
local H = dofile("tests/harness.lua")({ "Bags.lua", "Shopping.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Shop = Engine.Shopping
print("Shopping stop tests")

-- Items: id -> { name, classID, subclassID, req, price, spell }
local DB = {
    [4540] = { name = "Bread 1", classID = 0, subclassID = 5, req = 1, spell = "Food" },
    [4541] = { name = "Bread 5", classID = 0, subclassID = 5, req = 5, spell = "Food" },
    [4542] = { name = "Bread 15", classID = 0, subclassID = 5, req = 15, spell = "Food" },
    [159]  = { name = "Water 1", classID = 0, subclassID = 5, req = 1, spell = "Drink" },
    [1179] = { name = "Water 5", classID = 0, subclassID = 5, req = 5, spell = "Drink" },
    [2512] = { name = "Rough Arrow", classID = 6, subclassID = 2, req = 1 },
    [2516] = { name = "Light Shot", classID = 6, subclassID = 3, req = 1 },
    [17020] = { name = "Arcane Powder", classID = 5, subclassID = 0, req = 1 },
    [17031] = { name = "Rune of Teleportation", classID = 5, subclassID = 0, req = 1 },
    [900]  = { name = "Hunting Bow", classID = 2, subclassID = 2, req = 1 },
    [901]  = { name = "Mace", classID = 2, subclassID = 4, req = 1 },
}
local function id(item)
    if type(item) == "number" then return item end
    return tonumber(tostring(item):match("item:(%d+)"))
end
function GetItemInfo(item)
    local d = DB[id(item)]
    if not d then return nil end
    return d.name, "item:" .. id(item), 1, 10, d.req, "", "", 20, "", 0, 1
end
C_Item_GetItemInfoInstant = function(item)
    local d = DB[id(item)]
    if not d then return nil end
    return id(item), "", "", "", 0, d.classID, d.subclassID
end
function GetItemSpell(item) local d = DB[id(item)]; return d and d.spell end
function GetSpellInfo(sid) return ({ [433] = "Food", [430] = "Drink" })[sid] end

-- What you carry: list of { itemID, count }
local carried = {}
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
    GetContainerNumFreeSlots = function(bag) return bag == 0 and (16 - #carried) or 0, 0 end,
    GetContainerItemInfo = function(bag, slot)
        local c = bag == 0 and carried[slot]
        if not c then return nil end
        return { itemID = c[1], stackCount = c[2], quality = 1, hyperlink = "item:" .. c[1] }
    end,
}
C_Item.GetItemCount = function(itemID)
    local n = 0
    for _, c in ipairs(carried) do if c[1] == itemID then n = n + c[2] end end
    return n
end

-- The merchant: list of { itemID, price, per }
local stock = {}
local bought = {}
function GetMerchantNumItems() return #stock end
function GetMerchantItemInfo(i)
    local s = stock[i]
    return DB[s[1]].name, 0, s[2], s[3] or 1, -1, true, true, false
end
function GetMerchantItemLink(i) return "item:" .. stock[i][1] end
function GetMerchantItemID(i) return stock[i][1] end
function GetMerchantItemMaxStack(i) return 20 end
function BuyMerchantItem(i, n) bought[#bought + 1] = { stock[i][1], n or "bundle" } end
local money = 100000
function GetMoney() return money end

local ranged
function GetInventoryItemLink(unit, slot) return slot == 18 and ranged and ("item:" .. ranged) or nil end
local powerType = 0
function UnitPowerType() return powerType end

local printed = {}
local realPrint = print
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(t, " ")
    realPrint(...)
end

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 1 }),
    H.at("BUY", { itemId = 1, vendor = { food = true } }),
})
Engine:SelectGuide(guide.id, 1)
H.player.level = 10

test("classifies food, water, ammo and reagents", function()
    eq(Shop:Classify(4541), "food", "bread")
    eq(Shop:Classify(1179), "water", "water")
    local k, sub = Shop:Classify(2512)
    eq(k, "ammo", "arrow"); eq(sub, 2, "arrow kind")
    eq(Shop:Classify(17020), "reagents", "powder")
    eq(Shop:Classify(900), nil, "a bow is none of these")
end)

test("best item: highest level you can use", function()
    stock = { { 4540, 25 }, { 4541, 100 }, { 4542, 200 } }
    local best = Shop:BestFor("food", Shop:MerchantItems())
    eq(best.itemID, 4541, "level 5 bread at level 10")
end)

test("nothing is bought with the setting off", function()
    stock = { { 4541, 100 }, { 1179, 100 } }
    bought = {}
    fire("MERCHANT_SHOW")
    eq(#bought, 0, "off")
end)

test("tops up food and water to the targets and says so in chat", function()
    Engine:SetSetting("shoppingStops", true)
    Shop:Targets().food = 20
    Shop:Targets().water = 10
    carried = { { 4540, 5 }, { 159, 10 } }      -- 5 food, 10 water already
    stock = { { 4541, 100 }, { 1179, 100 } }
    Engine:SelectGuide(guide.id, 1)              -- a step with no vendor list: buy everything
    bought, printed = {}, {}
    fire("MERCHANT_SHOW")
    eq(#bought, 1, "one purchase")
    eq(bought[1][1], 4541, "bread")
    eq(bought[1][2], 15, "15 of them")
    local found = false
    for _, l in ipairs(printed) do if l:find("bought 15 x item:4541 for 15s") then found = true end end
    eq(found, true, "chat line")
    fire("MERCHANT_CLOSED")
end)

test("a step's vendor list limits what's bought there", function()
    carried = {}
    stock = { { 4541, 100 }, { 1179, 100 } }
    Engine:SelectGuide(guide.id, 2)
    local plan = Shop:Plan(Engine:GetActiveStep())
    eq(#plan, 1, "only food")
    eq(plan[1].kind, "food", "food")
    Engine:SelectGuide(guide.id, 1)
end)

test("no water for characters without mana", function()
    powerType = 1
    carried = {}
    stock = { { 1179, 100 } }
    eq(#Shop:Plan(nil), 0, "rage user")
    powerType = 0
end)

test("ammo: the kind your weapon fires, bought by the bundle", function()
    Shop:Targets().ammo = 1000
    carried = { { 2512, 600 } }
    stock = { { 2512, 10, 200 }, { 2516, 10, 200 } }
    ranged = nil
    eq(#Shop:Plan(nil), 0, "no ranged weapon: no ammo")
    ranged = 900
    local plan = Shop:Plan(nil)
    eq(#plan, 1, "arrows")
    eq(plan[1].item.itemID, 2512, "arrows for a bow")
    eq(plan[1].purchases, 2, "two bundles of 200")
    bought = {}
    Shop:Buy(plan)
    eq(#bought, 2, "two calls")
    eq(bought[1][2], "bundle", "a bundle at a time")
    ranged = nil
end)

test("reagents: only ones you already carry", function()
    Shop:Targets().reagents = 10
    carried = { { 17020, 4 } }
    stock = { { 17020, 50 }, { 17031, 500 } }
    local plan = Shop:Plan(nil)
    eq(#plan, 1, "one reagent")
    eq(plan[1].item.itemID, 17020, "powder")
    eq(plan[1].count, 6, "six more")
end)

test("never spends more than you have", function()
    carried = {}
    stock = { { 4541, 100 } }
    money = 450
    local plan = Shop:Plan(nil)
    eq(plan[1].count, 4, "four you can afford")
    money = 100000
end)

test("note line on vendor steps", function()
    local lines = Engine:GetNoteLines(guide.steps[2], guide, 2)
    local found
    for _, l in ipairs(lines) do if l:find("Shopping stop: food") then found = true end end
    eq(found, true, "note")
end)

test("/ag shop sets a target", function()
    Engine.slashCommands.shop.fn("water 30", "shop water 30")
    eq(Shop:Targets().water, 30, "water")
    Engine.slashCommands.shop.fn("off", "shop off")
    eq(Engine:GetSetting("shoppingStops"), false, "off")
end)

test("10.0: Suggest only says what to buy in chat and buys nothing; Buy for me buys", function()
    eq(Engine:GetSetting("shoppingTopUpMode"), "buy", "Buy for me is the default")
    Engine:SetSetting("shoppingStops", true)
    Engine.slashCommands.shop.fn("suggest", "shop suggest")
    eq(Engine:GetSetting("shoppingTopUpMode"), "suggest", "/ag shop suggest")
    Shop:Targets().food, Shop:Targets().water = 20, 0
    carried = { { 4540, 5 } }
    stock = { { 4541, 100 } }
    Engine:SelectGuide(guide.id, 1)
    bought, printed = {}, {}
    fire("MERCHANT_SHOW")
    eq(#bought, 0, "nothing bought")
    local said
    for _, l in ipairs(printed) do if l:find("you could buy 15 x item:4541 for 15s", 1, true) and l:find("Nothing was bought", 1, true) then said = true end end
    eq(said, true, "the suggestion in chat: " .. table.concat(printed, " / "))
    fire("MERCHANT_CLOSED")
    local lines = Engine:GetNoteLines(guide.steps[2], guide, 2)
    local note
    for _, l in ipairs(lines) do if l:find("suggested in chat, not bought", 1, true) then note = true end end
    eq(note, true, "the step note says so")
    Engine.slashCommands.shop.fn("buy", "shop buy")
    bought = {}
    fire("MERCHANT_SHOW")
    eq(#bought, 1, "Buy for me buys again")
    fire("MERCHANT_CLOSED")
    Engine:SetSetting("shoppingStops", false)
end)

print = realPrint
H.done()
