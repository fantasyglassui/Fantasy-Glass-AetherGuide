-- 8.2 phase 14 (8133, 8132): the knowledge graph (EntityGraph.lua) and the
-- floating inspector (EntityInspector.lua).
-- Run from the repo root: lua5.1 tests/entity_graph_test.lua
local H = dofile("tests/ui82_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local KG, EI = E.EntityGraph, E.EntityInspector
print("AetherGuide knowledge graph and inspector")

-- A small world: quest 1 from NPC 10 to NPC 11, needs item 20 and quest 2.
local LINKS = {
    ["quest:1"] = { { kind = "npc", id = 10, rel = "giver" }, { kind = "npc", id = 11, rel = "turnIn" },
        { kind = "item", id = 20, rel = "item" }, { kind = "quest", id = 2, rel = "after" } },
    ["npc:10"] = { { kind = "quest", id = 1, rel = "gives" }, { kind = "quest", id = 3, rel = "gives" }, { kind = "item", id = 21, rel = "drops" } },
    ["quest:2"] = { { kind = "npc", id = 10, rel = "giver" } },
}
local function Links(k, i) return LINKS[k .. ":" .. tostring(i)] or {} end

test("the graph: the thing in the middle, its links, and theirs", function()
    local g = KG.Build("quest", 1, Links, 2)
    eq(g.center, "quest:1")
    eq(#g.nodes, 7, "quest 1, npcs 10 and 11, item 20, quest 2, then quest 3 and item 21 from npc 10")
    eq(g.byKey["quest:3"].depth, 2)
    eq(g.byKey["quest:3"].parent, "npc:10")
    local edges = {}
    for _, e in ipairs(g.edges) do edges[e.from .. ">" .. e.to] = e.rel end
    eq(edges["quest:1>npc:10"], "giver")
    eq(edges["npc:10>quest:1"], nil, "a link back is drawn once")
    eq(g.cut, false)
end)

test("the graph stops at its limits and survives a broken source", function()
    local g = KG.Build("quest", 1, Links, 2, 3)
    eq(#g.nodes, 3); eq(g.cut, true)
    g = KG.Build("quest", 1, Links, 1, 30, 2)
    eq(#g.nodes, 3, "two links each"); eq(g.cut, true)
    g = KG.Build("npc", 99, function() error("boom") end)
    eq(#g.nodes, 1, "just the thing itself")
end)

test("layout: middle in the centre, rings around it, all inside", function()
    local g = KG.Layout(KG.Build("quest", 1, Links, 2), 600, 400)
    local root = g.byKey["quest:1"]
    eq(root.x, 300); eq(root.y, 200)
    for _, n in ipairs(g.nodes) do
        assert(n.x >= KG.NODE_W / 2 - 1 and n.x <= 600 - KG.NODE_W / 2 + 1, n.key .. " x " .. n.x)
        assert(n.y >= KG.NODE_H / 2 - 1 and n.y <= 400 - KG.NODE_H / 2 + 1, n.key .. " y " .. n.y)
    end
    local d1 = math.abs(g.byKey["npc:10"].x - 300) + math.abs(g.byKey["npc:10"].y - 200)
    local d2 = math.abs(g.byKey["quest:3"].x - 300) + math.abs(g.byKey["quest:3"].y - 200)
    eq(d2 > d1, true, "further rings further out")
end)

test("chat lines, and the command finds what to show", function()
    local lines = KG.Lines(KG.Build("quest", 1, Links, 2))
    eq(#lines, 7)
    eq(KG.Lines(KG.Build("quest", 5, Links))[2]:find("Nothing linked", 1, true) ~= nil, true)
    local shown
    local show0 = KG.Show
    KG.Show = function(_, k, i) shown = k .. ":" .. tostring(i) end
    H.capture()
    KG:Command("quest 783"); eq(shown, "quest:783")
    KG:Command("npc 197"); eq(shown, "npc:197")
    shown = nil
    KG:Command("target"); eq(shown, nil, "no target")
    eq(H.said():find("Target an NPC", 1, true) ~= nil, true)
    E.KnowledgeCenter:Command("graph item 1180"); eq(shown, "item:1180", "/ag know graph")
    H.release()
    KG.Show = show0
end)

test("Show keeps a history for Back, and works without a window", function()
    KG.history = {}
    H.capture()
    KG:Show("quest", 1); KG:Show("npc", 10); KG:Show("npc", 10)
    eq(#KG.history, 2, "the same one twice is one")
    KG:Back()
    eq(KG.history[#KG.history].kind, "quest")
    eq(KG:Show("weather", 1), nil, "kinds it doesn't know")
    H.release()
end)

test("inspector lines: how sure, disagreements and links", function()
    local rec = { name = "Marshal Dughan", confidence = 0.9, level = 30, conflicts = { place = true },
        sources = { place = { { source = "npcdata" }, { source = "routes" } }, name = { { source = "npcdata" } } } }
    local title, lines = EI.Lines("npc", 10, rec, Links("npc", 10))
    eq(title:find("Marshal Dughan", 1, true) ~= nil, true)
    local text = table.concat(lines, "\n")
    eq(text:find("Verified", 1, true) ~= nil, true, text)
    eq(text:find("(2 sources)", 1, true) ~= nil, true, text)
    eq(text:find("Sources disagree on", 1, true) ~= nil, true)
    eq(text:find("Gives 2 quests, takes 0", 1, true) ~= nil, true)
    eq(text:find("Drops 1 items", 1, true) ~= nil, true)
    local _, none = EI.Lines("npc", 12345, false, {})
    eq(none[1]:find("Not in AetherGuide's data", 1, true) ~= nil, true)
    local _, q = EI.Lines("quest", 1, { confidence = 0.5, sources = {} }, Links("quest", 1))
    eq(table.concat(q, "\n"):find("Comes after 1 quests", 1, true) ~= nil, true)
    eq(#q <= EI.MAX_LINES, true)
end)

test("the inspector is off until switched on, and follows the mouse or target", function()
    eq(E:GetSetting("entityInspector"), false, "off by default")
    local guid = nil
    UnitGUID = function(u) if u == "target" then return guid end end
    EI:Refresh()
    eq(EI.showing, nil)
    H.capture(); E.KnowledgeCenter:Command("inspector on"); H.release()
    eq(E:GetSetting("entityInspector"), true)
    guid = "Creature-0-1-2-3-197-0000"
    EI:Refresh()
    eq(EI.showing and EI.showing.id, 197)
    EI:SawItem("|Hitem:1180::|h[x]|h")
    eq(EI.item, 1180)
    guid = nil
    EI:Refresh()
    eq(EI.showing and EI.showing.kind, "item", "an item you pointed at when there's no NPC")
    InCombatLockdown = function() return true end
    EI:Refresh(); eq(EI.showing, nil, "hidden in combat")
    InCombatLockdown = function() return false end
    H.capture(); E.KnowledgeCenter:Command("inspector off"); H.release()
    eq(E:GetSetting("entityInspector"), false)
end)

H.done()
