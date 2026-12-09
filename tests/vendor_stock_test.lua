-- Vendor treasures: limited stock and restock times from your own visits.
-- Run from the repo root: lua5.1 tests/vendor_stock_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "VendorStock.lua" })
local test, eq, Engine, fire = H.test, H.eq, H.Engine, H.fire
local VS = Engine.VendorStock
print("AetherGuide vendor stock")

GetRealmName = function() return "Test" end
strsplit = strsplit or function(sep, s)
    local out = {}
    for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do out[#out + 1] = part end
    return unpack(out)
end
local goods = {}
GetMerchantNumItems = function() return #goods end
GetMerchantItemLink = function(i) return "|Hitem:" .. goods[i].id .. "::|h[x]|h" end
GetMerchantItemInfo = function(i) local g = goods[i]; return g.name, nil, g.price, g.qty or 1, g.avail, true, true, nil end
UnitGUID = function() return "Creature-0-1-2-3-2843-0000" end
UnitName = function() return "Jutak" end

test("limited items are noted; vendor prices kept", function()
    goods = { { id = 4818, name = "Executioner's Sword", price = 50000, avail = 1 }, { id = 159, name = "Water", price = 25, qty = 5, avail = -1 } }
    fire("MERCHANT_SHOW")
    local e = VS:List(4818)[1]
    eq(e.n, 1, "one in stock"); eq(e.vendor, "Jutak", "vendor name"); eq(e.npc, 2843, "npc from the guid")
    eq(VS:Price(159), 5, "water 5c each"); eq(VS:Price(4818), nil, "limited items aren't everyday prices")
end)

test("a restock is learned as the time between visits", function()
    VS:Seen(1, "V", 77, "Bag", 0, 1000)
    VS:Seen(1, "V", 77, "Bag", 0, 2000)
    VS:Seen(1, "V", 77, "Bag", 1, 5000)
    local e = VS:List(77)[1]
    eq(e.restock, 3000, "back within 3000s"); eq(e.soldOut, 1000, "sold out first seen")
    VS:Seen(1, "V", 77, "Bag", 0, 6000)
    VS:Seen(1, "V", 77, "Bag", 2, 7000)
    eq(VS:List(77)[1].restock, 1000, "the shortest gap")
    assert(VS:Line(VS:List(77)[1], 8000):find("within"), "line says within")
end)

test("the note line shows under treasure vendor guides only", function()
    local fn
    for _, p in ipairs(Engine.noteProviders) do if p.id == "vendorStock" then fn = p.fn end end
    assert(fn("x", { id = "treasure_vendors_alliance" }) == nil, "no item")
    assert(fn({ item = 77 }, { id = "treasure_vendors_alliance" }), "a line")
    eq(fn({ item = 77 }, { id = "other" }), nil, "other guides")
    assert(fn({ item = 78 }, { id = "treasure_vendors_horde" }):find("haven't"), "not seen yet")
end)

test("/ag stock runs", function()
    assert(pcall(Engine.slashCommands.stock.fn, ""), "all")
    assert(pcall(Engine.slashCommands.stock.fn, "77"), "one")
end)

H.done()
