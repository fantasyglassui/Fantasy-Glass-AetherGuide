-- Route preview links (RoutePreview.lua).
-- Run from the repo root: lua5.1 tests/route_preview_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Importer.lua", "RouteCodec.lua", "Comms.lua", "RouteEditor.lua", "Guidance.lua", "RoutePreview.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RP, Editor = Engine.RoutePreview, Engine.RouteEditor
print("Route preview links")

local said = {}
local realPrint = print
print = function(s, ...) said[#said + 1] = tostring(s); realPrint(s, ...) end

local route = { id = "shared_1", title = "Westfall run", minLevel = 10, maxLevel = 20, steps = {
    { action = "ACCEPT", questId = 64, zoneMapId = 1436, x = 56, y = 31, note = "Accept The Forgotten Heirloom." },
    { action = "TURNIN", questId = 64, zoneMapId = 1436, x = 56, y = 31, note = "Turn it in." },
} }
local text = Engine:ExportGuideToString(route)

test("a shared route puts a link in chat", function()
    assert(Editor:Offered("Friend", text), "offered")
    local line = said[#said]
    assert(line:find("|Haddon:AetherGuide:route:1|h%[Westfall run%]|h"), line)
    assert(RP:Get(1), "kept")
end)

test("a second route while the question is open still gets its link", function()
    assert(Editor:Offered("Other", text), "kept")
    assert(RP:Get(2), "second link")
end)

test("the summary shows levels, steps, quests and the steps", function()
    local lines = RP.Summary(RP:Get(1).guide, "Friend")
    local all = table.concat(lines, "\n")
    assert(all:find("From Friend"), "sender")
    assert(all:find("Levels 10%-20"), "levels")
    assert(all:find("2 steps, 1 quests"), "counts")
    assert(all:find("1%. "), "steps listed")
end)

test("clicking the link opens it; other links are left alone", function()
    eq(RP:HandleLink("addon:AetherGuide:route:1"), true, "ours")
    eq(RP:HandleLink("item:1234"), false, "not ours")
end)

test("adding from the preview adds the route", function()
    local ok, res = RP:Accept(1)
    assert(ok, tostring(res))
    eq(Editor.offer, nil, "question answered")
end)

H.done()
