-- Search every guide (Search.lua). Run from the repo root: lua5.1 tests/search_test.lua
local H = dofile("tests/harness.lua")({ "Search.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local Search = Engine.Search
print("Search tests")

C_Map.GetMapInfo = function(id)
    local names = { [1429] = "Elwynn Forest", [1436] = "Westfall", [1411] = "Durotar" }
    return names[id] and { name = names[id] } or nil
end
local titles = { [7] = "Kobold Camp Cleanup" }
C_QuestLog.GetTitleForQuestID = function(q) return titles[q] end

local function guide(id, title, faction, minLevel, steps, category)
    local g = { id = id, title = title, faction = faction, minLevel = minLevel, steps = steps, category = category }
    assert(Engine:RegisterGuide(g))
    return g
end
local elwynn = guide("s_elwynn", "Elwynn Forest (1-12)", "Alliance", 1, {
    at("ACCEPT", { questId = 7, note = "Accept it from Marshal McBride." }),
    at("COMPLETE", { questId = 7, note = "Slay kobolds north of the abbey." }),
    at("ACCEPT", { questId = 1598, class = "WARLOCK", note = "Warlock: accept The Stolen Tome." }),
    at("TURNIN", { questId = 7, note = "Turn in to Marshal McBride." }),
}, "Starter Zones (Free)")
local westfall = guide("s_westfall", "Westfall (12-20)", "Alliance", 12, {
    { action = "ACCEPT", questId = 64, zoneMapId = 1436, x = 56, y = 31, note = "Accept The Forgotten Heirloom." },
    { action = "FLY", zoneMapId = 1436, x = 56, y = 52, note = "Learn the Sentinel Hill flight path." },
})
guide("s_durotar", "Durotar (1-12)", "Horde", 1, {
    { action = "ACCEPT", questId = 4641, zoneMapId = 1411, x = 42, y = 68, note = "Accept Your Place in the World from a kobold-hating orc." },
})

test("finds a quest by the name the game knows", function()
    local r = Search:Find("kobold camp")
    eq(#r, 3, "accept, do and turn in")
    eq(r[1].guideId, elwynn.id, "guide")
    eq(r[1].idx, 1, "first step")
end)

test("every word must match, any case", function()
    eq(#Search:Find("MCBRIDE turn"), 1, "both words")
    eq(#Search:Find("mcbride westfall"), 0, "not together")
end)

test("zone names and quest numbers match", function()
    local r = Search:Find("westfall")
    eq(r[1].text, "Open this guide", "guide title first")
    eq(#r, 3, "guide and both steps in the zone")
    eq(r[2].zone, "Westfall", "zone named")
    eq(#Search:Find("#64"), 1, "quest number")
end)

test("only guides and steps for this character", function()
    eq(#Search:Find("stolen tome"), 0, "warlock step hidden from a warrior")
    eq(#Search:Find("hating"), 0, "other faction's guide left out")
end)

test("guide category matches the guide", function()
    local r = Search:Find("starter zones")
    eq(#r, 1, "one guide")
    eq(r[1].idx, nil, "the guide itself")
end)

test("the guide you're on comes first", function()
    Engine:SelectGuide(westfall.id, 1)
    local r = Search:Find("accept")
    eq(r[1].guideId, westfall.id, "active first")
end)

test("going to a result picks the guide and step, and brings a skipped step back", function()
    AetherGuideDB.smartOrder = false
    AetherGuideCharDB.skippedSteps[elwynn.id] = { [4] = true }
    local r = Search:Find("turn in mcbride")
    eq(Search:Go(r[1]), true, "went")
    local _, idx, g = Engine:GetActiveStep()
    eq(g.id, elwynn.id, "guide")
    eq(idx, 4, "step")
    eq(Engine:IsStepSkipped(elwynn.id, 4), false, "unskipped")
end)

test("a guide result opens the guide where you left it", function()
    AetherGuideCharDB.guideProgress[westfall.id] = 2
    Search:Go({ guideId = westfall.id })
    eq(H.activeIdx(), 2, "saved step")
end)

test("result lines and limits", function()
    local line = Search.ResultLine({ guideId = "x", guideTitle = "G", idx = 3, text = "Accept: A", zone = "Z" })
    eq(line:find("G|r 3: Accept: A") ~= nil, true, "line")
    eq(#Search:Find("accept", 1), 1, "limit")
    eq(#Search:Find("   "), 0, "empty query")
end)

test("/ag find prints results without the window", function()
    eq(type(Engine.slashCommands.find), "table", "registered")
    Engine.slashCommands.find.fn("kobold", "find kobold")
    Engine.slashCommands.find.fn("zzzz", "find zzzz")
    Engine.slashCommands.find.fn("", "find")
end)

H.done()
