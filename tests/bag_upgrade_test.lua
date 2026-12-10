-- Bag upgrade reminder: at a merchant, say when a bigger bag is for sale and affordable.
-- Run from the repo root: lua5.1 tests/bag_upgrade_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "MoneyTrend.lua", "BagUpgrade.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local BU = Engine.BagUpgrade
print("AetherGuide bag upgrade reminder")

test("bag size from the tooltip, in the game's words", function()
    eq(BU.SlotsFromLines({ "Linen Bag", "10 Slot Bag" }, "%d Slot %s"), 10, "English")
    eq(BU.SlotsFromLines({ "Leinenbeutel", "10 Platz Behälter" }, "%d Platz %s"), 10, "German")
    eq(BU.SlotsFromLines({ "Quiver", "Ranged" }, "%d Slot %s"), nil, "no size line")
end)

test("the best affordable bag that adds slots", function()
    local offers = { { link = "[Small]", slots = 6, price = 100 }, { link = "[Big]", slots = 10, price = 5000 },
                     { link = "[Huge]", slots = 14, price = 90000 } }
    eq(BU.Pick(offers, 6, 10000).link, "[Big]", "the one you can afford")
    eq(BU.Pick(offers, 6, 10000).gain, 4, "four more slots")
    eq(BU.Pick(offers, 6, 50), nil, "too poor")
    eq(BU.Pick(offers, 14, 1e9), nil, "nothing bigger")
    eq(BU.Pick({ { link = "[x]", slots = 10, price = 1, usable = false } }, 6, 100), nil, "can't use it")
end)

test("at a merchant, one line", function()
    local merchant = { { link = "[Linen Bag]", price = 2500, lines = { "Linen Bag", "6 Slot Bag" } },
                       { link = "[Wool Bag]", price = 8000, lines = { "Woolen Bag", "8 Slot Bag" } },
                       { link = "[Bread]", price = 25, lines = { "Bread" } } }
    GetMerchantNumItems = function() return #merchant end
    GetMerchantItemLink = function(i) return merchant[i].link end
    GetMerchantItemInfo = function(i) return merchant[i].link, 1, merchant[i].price, 1, -1, true, false end
    C_TooltipInfo = { GetMerchantItem = function(i)
        local lines = {}
        for _, t in ipairs(merchant[i].lines) do lines[#lines + 1] = { leftText = t } end
        return { lines = lines }
    end }
    C_Item.GetItemInfoInstant = function(link)
        if link == "[Bread]" then return 3, nil, nil, "", 0, 0, 0 end
        return 2, nil, nil, "INVTYPE_BAG", 0, 1, 0
    end
    CONTAINER_SLOTS = "%d Slot %s"
    local sizes = { [1] = 6, [2] = 6, [3] = 4, [4] = 6 }
    C_Container = { GetContainerNumSlots = function(bag) return sizes[bag] or 16 end }
    GetMoney = function() return 10000 end
    local said = {}
    local oldPrint = print
    print = function(s) said[#said + 1] = s end
    local best = BU:Check()
    print = oldPrint
    eq(best.link, "[Wool Bag]", "the wool bag")
    eq(best.gain, 4, "replaces the 4-slot bag")
    eq(#said, 1, "one line")
    assert(said[1]:find("8 slots", 1, true), said[1])
    sizes[3] = 0
    eq(BU:Check() and true, true, "empty slot")
    Engine:SetSetting("bagUpgradeReminder", false)
    eq(BU:Check(), nil, "off")
end)

H.done()
