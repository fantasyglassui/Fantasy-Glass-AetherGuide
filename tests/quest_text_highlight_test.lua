-- Quest text highlights (QuestTextHighlight.lua).
-- Run from the repo root: lua5.1 tests/quest_text_highlight_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "QuestTextHighlight.lua" })
local test, eq, fire, Engine, at = H.test, H.eq, H.fire, H.Engine, H.at
local QH = Engine.QuestTextHighlight
print("Quest text highlights")

C_Map.GetMapInfo = function(id) return id == 1429 and { name = "Elwynn Forest" } or nil end
Engine.ReferenceWorld.NPC = function(_, id) return ({ [448] = { name = "Hogger" }, [327] = { name = "Goldtooth" } })[id] end
Engine.Guidance = { Data = function() return { questMobs = { [176] = { 327 } } } end }
H.newGuide({
    at("ACCEPT", { questId = 176, npcId = 9999 }),
    at("COMPLETE", { questId = 176, mobIds = { 448 }, objects = { "Sack of Oats" }, mobs = { "Gnoll" } }),
})

test("names from the route's steps, longest first", function()
    local names = QH.Names(176)
    eq(names[1], "Elwynn Forest", "zone")
    local set = {}
    for _, n in ipairs(names) do set[n] = true end
    assert(set.Hogger and set.Goldtooth and set["Sack of Oats"] and set.Gnoll, table.concat(names, ","))
    eq(#QH.Names(5), 0, "not on any route")
end)

test("whole words only, each once coloured", function()
    local c = QH.COLOR
    eq(QH.Highlight("Kill Hogger in Elwynn Forest.", { "Elwynn Forest", "Hogger" }),
        "Kill |c" .. c .. "Hogger|r in |c" .. c .. "Elwynn Forest|r.", "both")
    eq(QH.Highlight("Gnolls and a Gnoll.", { "Gnoll" }), "Gnolls and a |c" .. c .. "Gnoll|r.", "not inside Gnolls")
    eq(QH.Highlight("Hogger's den", { "Hogger" }), "|c" .. c .. "Hogger|r's den", "before an apostrophe")
    eq(QH.Highlight("Elwynn Forest", { "Elwynn Forest", "Forest" }), "|c" .. c .. "Elwynn Forest|r", "no colour inside colour")
end)

test("the quest window's text is coloured; setting off leaves it", function()
    local fs = { t = "Bring me the paw of Hogger.", GetText = function(self) return self.t end, SetText = function(self, t) self.t = t end }
    QuestInfoDescriptionText = fs
    QH:Apply(176)
    assert(fs.t:find("|c" .. QH.COLOR .. "Hogger|r", 1, true), fs.t)
    fs.t = "Hogger again."
    Engine:SetSetting("questTextHighlight", false)
    QH:Apply(176)
    eq(fs.t, "Hogger again.", "unchanged")
    Engine:SetSetting("questTextHighlight", true)
end)

H.done()
