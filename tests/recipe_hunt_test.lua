-- 8.1 phase 07: recipe expeditions (8063), limited-stock recipes (8064) and
-- rare recipes (8067).
-- Run from the repo root: lua5.1 tests/recipe_hunt_test.lua
local H = dofile("tests/prof81_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local RH, PD, WS = E.RecipeHunt, E.ProfData, E.Workshop
print("AetherGuide 8.1 recipe hunts")

AetherGuideCharDB.knownRecipes = { Tailoring = { spells = { [100] = true }, names = {}, n = 1 } }
local function missing(skill)
    return RH.MissingOf(PD.data, { "Tailoring" }, AetherGuideCharDB.knownRecipes, function() return skill end, "Alliance")
end

test("what you miss leaves out what you know", function()
    local m = missing(110)
    local names = {}
    for _, x in ipairs(m) do names[x.r.name] = true end
    eq(names["Bolt A"], nil, "known")
    eq(names["Thing G"], true, "a vendor recipe you miss")
    eq(#m, 5, "five left")
end)

test("expedition stops: your side's vendors, a recipe sold twice counted once, most recipes first", function()
    local now = RH.VendorStops(PD.data, missing(110), "Alliance", 0)
    eq(#now, 1, "one vendor for the one recipe you can learn now")
    eq(now[1].recipes[1].r.name, "Thing G", "the recipe")
    local soon = RH.VendorStops(PD.data, missing(110), "Alliance", 40)
    eq(soon[1].n.name, "Vendor W", "the vendor with two recipes first")
    eq(#soon[1].recipes, 2, "both there")
    eq(#soon, 1, "Vendor V's only recipe is already on W's list")
    local horde = RH.VendorStops(PD.data, missing(110), "Horde", 0)
    for _, s in ipairs(horde) do eq(s.n.side ~= "Alliance", true, "no alliance vendors for the horde") end
    eq(#RH.VendorStops(PD.data, missing(50), "Alliance", 0), 0, "nothing you can learn at 50")
    eq(#RH.VendorStops(PD.data, missing(nil), "Alliance", 40), 0, "without a skill nothing")
end)

test("trip stops have a place and a name, and stay within the room", function()
    local stops = RH.VendorStops(PD.data, missing(110), "Alliance", 40)
    local trip = RH.TripStops(stops, 5)
    eq(trip[1].map, 1431, "the vendor's map")
    eq(trip[1].recipeVendor, 12, "marked as a recipe vendor")
    eq(trip[1].name:find("Vendor W", 1, true) ~= nil, true, "named")
    eq(#RH.TripStops(stops, 0), 0, "no room, no stops")
end)

test("adding to the trip skips vendors already on it", function()
    local added = {}
    local trip = { stops = {} }
    E.Itinerary = { MAX = 12, Trip = function() return trip end,
        AddStops = function(_, list) for _, s in ipairs(list) do trip.stops[#trip.stops + 1] = s; added[#added + 1] = s end; return #list end }
    local n = RH:AddToTrip("Tailoring", true)
    eq(n, 1, "one vendor added")
    eq(RH:AddToTrip("Tailoring", true), 0, "not again")
    local lines = H.capture(function() WS:Command("hunt add tailoring soon") end)
    eq(H.has(lines, "Your trip is full or has these vendors already"), true, "says so")
    E.Itinerary = nil
end)

test("drops in a vendor's zone are named on the way", function()
    local d = RH.DropsIn(PD.data, missing(110), "Duskwood")
    eq(d[1] and d[1].who, "Ogre", "dropped by an ogre there")
    eq(#RH.DropsIn(PD.data, missing(110), "Elwynn Forest"), 0, "none in Elwynn")
end)

test("limited stock: one look a visit, visits and recipes capped", function()
    local book = {}
    RH.Note(book, 12, "Vendor W", 6001, 2, 1000)
    RH.Note(book, 12, "Vendor W", 6001, 1, 1100)
    eq(#book["12:6001"].visits, 1, "a second look in the same visit")
    eq(book["12:6001"].visits[1].n, 1, "the newer count")
    for i = 1, RH.MAX_VISITS + 5 do RH.Note(book, 12, "Vendor W", 6001, i % 2, 2000 + i * 1000) end
    eq(#book["12:6001"].visits, RH.MAX_VISITS, "visits capped")
    local keep = RH.MAX_KEYS
    RH.MAX_KEYS = 3
    RH.Note(book, 1, "A", 1, 1, 10)
    RH.Note(book, 2, "B", 2, 1, 20)
    RH.Note(book, 3, "C", 3, 1, 30)
    local n = 0
    for _ in pairs(book) do n = n + 1 end
    eq(n, 3, "recipes capped")
    eq(book["1:1"], nil, "the oldest went first")
    RH.MAX_KEYS = keep
    eq(RH.Note(book, nil, "X", 1, 1, 1), nil, "no vendor, nothing noted")
    eq(RH.Note(book, 1, "X", 1, -1, 1), nil, "unlimited items aren't noted")
end)

test("what your visits show: how often, last seen and how soon it came back, as an estimate", function()
    local e = { item = 6001, vendor = "Vendor W", npc = 12, visits = { { t = 100, n = 2 }, { t = 1000, n = 0 }, { t = 2000, n = 0 }, { t = 5000, n = 1 } } }
    local i = RH.Intel(e)
    eq(i.inStock, 2, "in stock twice")
    eq(i.visits, 4, "four visits")
    eq(i.back, 4000, "back 4000 seconds after it was first seen sold out")
    eq(E:ConfidenceLevel(i.confidence), "unverified", "a few visits: unverified")
    eq(RH.IntelText(i, 5600):find("in stock on 2 of your 4 visits", 1, true) ~= nil, true, "in words")
    local many = { visits = {} }
    for k = 1, 6 do many.visits[k] = { t = k * 100, n = 1 } end
    eq(E:ConfidenceLevel(RH.Intel(many).confidence), "estimated", "more visits: an estimate, never verified")
    eq(RH.Intel({ visits = {} }), nil, "no visits")
end)

test("reading a merchant keeps only limited-stock recipes", function()
    local stock = { { 6001, 2 }, { 6000, -1 }, { 2589, 5 } }
    local seen = RH.ReadMerchant(3, function(i) return "n", 10, 1, stock[i][2] end, function(i) return "item:" .. stock[i][1] end, PD.data)
    eq(#seen, 1, "one")
    eq(seen[1].item, 6001, "the limited recipe")
end)

test("noting at a vendor is off by default and works once turned on", function()
    eq(E:GetSetting("recipeStockWatch"), false, "off by default")
    GetMerchantNumItems = function() return 1 end
    GetMerchantItemLink = function() return "item:6001" end
    GetMerchantItemInfo = function() return "Pattern: Thing H", nil, 500, 1, 2 end
    UnitGUID = function() return "Creature-0-0-0-0-12-0" end
    strsplit = strsplit or function(sep, text)
        local out = {}
        for part in (text .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = part end
        return unpack(out)
    end
    eq(RH:Watch(), 0, "off: nothing")
    eq(AetherGuideDB.recipeStock, nil, "nothing saved")
    E:SetSetting("recipeStockWatch", true)
    eq(RH:Watch(), 1, "on: noted")
    eq(AetherGuideDB.recipeStock["12:6001"].visits[1].n, 2, "how many")
    local lines = H.capture(function() WS:Command("stock") end)
    eq(H.has(lines, "Thing H"), true, "listed")
    E:SetSetting("recipeStockWatch", false)
end)

test("rare recipes: world drops that fit your level, named drops and limited stock, learnable first", function()
    local intel = function(item)
        if item == 6001 then return { inStock = 1, visits = 2, share = 0.5, vendor = "Vendor W", confidence = 0.25 } end
    end
    local list = RH.Rare(PD.data, missing(130), "Alliance", 25, intel)
    eq(list[1].r.name, "Thing I", "the world drop you can learn and that fits your level")
    eq(list[1].fits, true, "fits")
    local kinds = {}
    for _, x in ipairs(list) do kinds[x.kind] = (kinds[x.kind] or 0) + 1 end
    eq(kinds.drop, 1, "the ogre's drop")
    eq(kinds.stock, 1, "the limited-stock vendor")
    eq(kinds.trainer, nil, "trainer recipes aren't rare")
    local high = RH.Rare(PD.data, missing(130), "Alliance", 50, nil)
    for _, x in ipairs(high) do if x.kind == "world" then eq(x.fits, false, "too high for those monsters") end end
end)

test("the Adventure Director gets recipe vendors and rare recipes", function()
    H.skills.tailoring = 110
    local ops = E:Opportunities({})
    local found = {}
    for _, o in ipairs(ops) do found[o.source] = (found[o.source] or 0) + 1 end
    eq(found.recipeHunt, 1, "a vendor stop")
    eq(found.rareRecipes, nil, "no rare recipe you can learn at 110")
end)

test("the pages and words run", function()
    for _, page in ipairs({ "recipehunt:", "recipehunt:soon", "rarerecipes:", "rarerecipes:tailoring", "recipestock:" }) do
        local rows = WS:Rows(page, {}, function() end)
        eq(#rows > 1, true, page .. " has rows")
    end
    local lines = H.capture(function() WS:Command("hunt nonsense") end)
    eq(H.has(lines, "Type a profession you have"), true, "an unknown profession")
    lines = H.capture(function() WS:Command("rare") end)
    eq(H.has(lines, "Rare recipes you miss"), true, "rare in chat")
end)

H.done()
