-- Item and object quests (#90): reading item/object on ACCEPT steps, which
-- ones are marked, the tracker line and the world map markers.
-- Run from the repo root: lua5.1 tests/item_starts_test.lua
local H = dofile("tests/harness.lua")({ "RouteAhead.lua", "ItemStarts.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
local UI = dofile("tests/uistub.lua")
local IS = Engine.ItemStarts
print("Item and object quest tests")

test("an item step: name, bags and what to do", function()
    local s = IS:Source(at("ACCEPT", { questId = 1, item = 5001, itemName = "Bloodstained Letter" }))
    eq(s.kind, "item", "kind"); eq(s.id, 5001, "id")
    eq(s.label, "Starts from an item: Bloodstained Letter", "label")
    eq(s.inBags, false, "not in bags")
    assert(s.hint:find("^Get Bloodstained Letter here"), s.hint)
    H.items[5001] = 1
    s = IS:Source(at("ACCEPT", { questId = 1, item = 5001, itemName = "Bloodstained Letter" }))
    eq(s.inBags, true, "in bags")
    assert(s.hint:find("^You have Bloodstained Letter%. Use it from your bags"), s.hint)
    H.items[5001] = nil
end)

test("an item step without a name asks the game", function()
    C_Item.GetItemNameByID = function(id) return id == 5002 and "Old Map" or nil end
    eq(IS:Source(at("ACCEPT", { questId = 2, item = 5002 })).name, "Old Map", "game's name")
    local s = IS:Source(at("ACCEPT", { questId = 2, item = 5003 }))
    eq(s.label, "Starts from an item", "no name yet")
    C_Item.GetItemNameByID = nil
end)

test("an object step", function()
    local s = IS:Source(at("ACCEPT", { questId = 3, object = 900, objectName = "Wanted Poster" }))
    eq(s.kind, "object", "kind"); eq(s.label, "Starts from Wanted Poster", "label")
    eq(s.hint, "Click Wanted Poster to start the quest.", "hint")
    eq(IS:Source(at("ACCEPT", { questId = 3, object = true })).label, "Starts from something you click", "no name")
end)

test("only ACCEPT steps, and plain ones are left alone", function()
    eq(IS:Source(at("COMPLETE", { questId = 4, item = 1 })), nil, "complete step")
    eq(IS:Source(at("ACCEPT", { questId = 4 })), nil, "from a person")
    eq(IS:Source(nil), nil, "nothing")
end)

local g = newGuide({
    at("ACCEPT", { questId = 10, note = "From a person." }),
    at("ACCEPT", { questId = 11, item = 6001, itemName = "Torn Page", x = 20, y = 30 }),
    at("ACCEPT", { questId = 12, item = 6002, itemName = "Mage Note", class = "MAGE" }),
    at("ACCEPT", { questId = 13, object = 700, objectName = "Wanted Poster", x = 70, y = 40 }),
    at("ACCEPT", { questId = 14, item = 6003, itemName = "Sealed Box", zoneMapId = 1411 }),
})

test("the next ones on the route, leaving out taken and other-class quests", function()
    Engine:SelectGuide(g.id, 1)
    local list = IS:Upcoming()
    eq(#list, 3, "three")
    eq(list[1].idx, 2, "item"); eq(list[2].idx, 4, "object (mage one left out)"); eq(list[3].idx, 5, "other map")
    H.onQuest[11] = true
    eq(IS:Upcoming()[1].idx, 4, "taken quest no longer marked")
    H.onQuest[11] = nil
end)

test("markers only for the map you're looking at", function()
    local m = IS:MapMarkers(1429)
    eq(#m, 2, "two on this map")
    eq(m[1].x, 0.2, "x"); eq(m[1].y, 0.3, "y")
end)

test("the tracker says how the current step starts", function()
    local lines = Engine:GetNoteLines(g.steps[2], g, 2)
    eq(#lines, 1, "one line")
    assert(lines[1]:find("Get Torn Page here", 1, true), lines[1])
    eq(#Engine:GetNoteLines(g.steps[1], g, 1), 0, "nothing for a normal step")
end)

UI.install()

test("world map markers with labels, gone when switched off", function()
    WorldMapFrame.shown = true
    IS:RefreshWorldMap()
    local holder = _G.AetherGuideItemStartMarkers
    assert(holder, "holder on the map canvas")
    local shown = {}
    for _, c in ipairs(holder.children) do if c.kind == "Button" and c.shown then shown[#shown + 1] = c end end
    eq(#shown, 2, "two markers")
    eq(shown[1].label.text, "Starts from an item: Torn Page", "label")
    eq(shown[2].label.text, "Starts from Wanted Poster", "object label")
    eq(shown[1].points[1][4], 0.2 * 1000 + 8, "placed beside the pin")
    eq(shown[1].label.shown, false, "label only in the tooltip by default")
    Engine:SetSetting("mapPinNumbers", true)
    IS:RefreshWorldMap()
    eq(shown[1].label.shown, true, "label beside it with step numbers on")
    Engine:SetSetting("mapPinNumbers", false)
    IS:RefreshWorldMap()
    Engine:SetSetting("itemStartMarkers", false)
    eq(shown[1].shown, false, "hidden when off")
    eq(#Engine:GetNoteLines(g.steps[2], g, 2), 0, "no tracker line when off")
    Engine:SetSetting("itemStartMarkers", true)
    eq(shown[1].shown, true, "back on")
end)

H.done()
