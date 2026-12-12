-- 9.0 (9123): the feature startup graph. Missing needs and loops are found
-- before anything starts; only the affected features (and what needs them)
-- don't start; the rest start in dependency order.
-- Run from the repo root: lua5.1 tests/feature_graph_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide feature startup graph")

local started = {}
local function start(name) return function() started[#started + 1] = name end end

test("needs, loops and missing services are found before anything starts", function()
    Engine:Provide("T_Store", {})
    Engine:DeclareFeature("T_Panel", { needs = { "T_Core" }, start = start("T_Panel") })
    Engine:DeclareFeature("T_Core", { needs = { "T_Store" }, start = start("T_Core") })
    Engine:DeclareFeature("T_A", { needs = { "T_B" }, start = start("T_A") })
    Engine:DeclareFeature("T_B", { needs = { "T_A" }, start = start("T_B") })
    Engine:DeclareFeature("T_Lonely", { needs = { "T_Nowhere" }, start = start("T_Lonely") })
    Engine:DeclareFeature("T_After", { needs = { "T_Lonely" }, start = start("T_After") })
    local g = Engine:FeatureGraph()
    eq(#started, 0, "nothing started yet")
    eq(#g.loops, 1, "one loop")
    eq(g.missing[1].need, "T_Nowhere", "the missing need")
    for _, name in ipairs({ "T_A", "T_B", "T_Lonely", "T_After" }) do assert(g.blocked[name], name .. " blocked") end
    local all = table.concat(Engine:VersionProblems(), "\n")
    assert(all:find("T_Lonely needs T_Nowhere, which isn't installed.", 1, true), all)
    assert(all:find("loop: T_A > T_B > T_A", 1, true), all)
end)

test("the rest start in dependency order, and the blocked ones are listed", function()
    Engine:StartFeatures()
    eq(table.concat(started, ","), "T_Core,T_Panel", "dependency first, only the healthy ones")
    eq(Engine.disabledFeatures.T_A.startup, true, "a loop doesn't start")
    eq(Engine.disabledFeatures.T_After.why.kind, "needs", "neither does what needs a blocked feature")
    Engine:StartFeatures()
    eq(#started, 2, "starting again starts nothing twice")
    local said = {}
    local print0 = Engine.Print
    Engine.Print = function(_, t) said[#said + 1] = t end
    Engine.slashCommands.features.fn("")
    Engine.Print = print0
    local all = table.concat(said, "\n")
    assert(all:find("T_Lonely didn't start: it needs T_Nowhere, which isn't installed.", 1, true), all)
    assert(all:find("T_A didn't start: it and other features need each other.", 1, true), all)
end)

test("a feature whose start fails is contained", function()
    Engine:DeclareFeature("T_Broken", { start = function() error("boom") end })
    Engine:DeclareFeature("T_Fine", { start = start("T_Fine") })
    local errors = 0
    local report = Engine.ReportError
    Engine.ReportError = function() errors = errors + 1 end
    Engine:StartFeatures()
    Engine.ReportError = report
    eq(errors, 1, "reported")
    eq(started[#started], "T_Fine", "the next one still starts")
end)

H.done()
