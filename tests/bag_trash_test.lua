-- Vendor trash alert: name the cheapest greys when bags are nearly full.
-- Run from the repo root: lua5.1 tests/bag_trash_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "MoneyTrend.lua", "Bags.lua", "BagTrash.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local BT = Engine.BagTrash
print("AetherGuide vendor trash alert")

local slots, free = {}, 10
C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
    GetContainerItemInfo = function(_, s) return slots[s] end,
    GetContainerNumFreeSlots = function(b) return b == 0 and free or 0, 0 end,
}
local prices = { ["[Broken Fang]"] = 3, ["[Torn Cloak]"] = 50, ["[Cracked Bone]"] = 7, ["[Sword]"] = 900 }
C_Item.GetItemInfo = function(l) return l, l, 0, 1, 1, "", "", 1, "", 0, prices[l] end

test("cheapest first", function()
    local l = BT.Cheapest({ { link = "b", value = 5 }, { link = "a", value = 1 }, { link = "c", value = 5 } })
    eq(l[1].link, "a", "cheapest"); eq(l[2].link, "b", "then by name")
end)

test("nearly full bags name the cheapest greys, once", function()
    slots = { { itemID = 1, hyperlink = "[Torn Cloak]", quality = 0, stackCount = 1 },
              { itemID = 2, hyperlink = "[Broken Fang]", quality = 0, stackCount = 2 },
              { itemID = 3, hyperlink = "[Sword]", quality = 2, stackCount = 1 },
              { itemID = 4, hyperlink = "[Cracked Bone]", quality = 0, stackCount = 1 } }
    free = 10
    eq(BT:Check(), nil, "plenty of room")
    free = 2
    local text = BT:Check()
    assert(text and text:find("[Broken Fang] (6c), [Cracked Bone] (7c), [Torn Cloak]", 1, true), text)
    assert(not text:find("Sword", 1, true), "not the green sword")
    eq(BT:Check(), nil, "not again")
    free = 10; BT:Check(); free = 0
    assert(BT:Check():find("full", 1, true), "again after making room")
    BT.told = false
    Engine:SetSetting("vendorTrashAlert", false)
    eq(BT:Check(), nil, "off")
    Engine:SetSetting("vendorTrashAlert", true)
    assert(pcall(Engine.slashCommands.trash.fn, ""), "/ag trash")
end)

H.done()
