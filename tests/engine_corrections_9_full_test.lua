-- 9.0 work orders 01-02 with the whole add-on loaded: versions and the
-- exact build (9001), geometry and preparation caches after edits and route
-- revisions (9004), shopping plans with an unknown recipe (9005), extension
-- provider ids kept apart (9009) and extension provider diagnostics (9010).
-- Run from the repo root: lua5.1 tests/engine_corrections_9_full_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local realPrint = print
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; realPrint("  ok   " .. name)
    else failed = failed + 1; realPrint("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function Read(path)
    local fh = assert(io.open(path, "r"), path)
    local s = fh:read("*a")
    fh:close()
    return s
end
realPrint("9.0 engine corrections (whole add-on)")

test("9001 product version, engine number and the installed build agree; the build is told apart", function()
    local a, b, c = E.PRODUCT_VERSION:match("^(%d+)%.(%d+)%.(%d+)$")
    eq(E.ENGINE_VERSION, a * 10000 + b * 100 + c, "engine number")
    eq(E.ENGINE_VERSION, 110002, "engine 110002")
    eq(E.PRODUCT_VERSION, "11.0.2", "the 11.0.2 add-on says 11.0.2, not 10.1.3")
    -- What the packager writes into the TOC for a test build.
    local saved = C_AddOns.GetAddOnMetadata
    C_AddOns.GetAddOnMetadata = function(name, field)
        if field == "Version" and name == "AetherGuide" then return "v11.0.2-test13" end
        return nil
    end
    eq((E:BuildId()), "11.0.2-test13", "the exact build")
    eq(E.VersionNumber(E:BuildId()), E.ENGINE_VERSION, "the build is of this version")
    eq(#E:VersionProblems(), 0, "nothing disagrees: " .. table.concat(E:VersionProblems(), "; "))
    eq(E:Versions()[1].build, "11.0.2-test13")
    local v = E.API.GetVersion()
    eq(v.addon, "11.0.2"); eq(v.build, "11.0.2-test13")
    local report = E:BuildBugReport()
    report = type(report) == "table" and table.concat(report, "\n") or tostring(report)
    assert(report:find("AetherGuide 11.0.2 (build 11.0.2-test13, engine 110002)", 1, true), "the bug report gives both")
    C_AddOns.GetAddOnMetadata = function() return "@project-version@" end
    eq((E:BuildId()), "11.0.2-source", "a copy from the source tree")
    C_AddOns.GetAddOnMetadata = saved
    eq(E.BuildIdFrom("V8.0.1", "8.0.1"), "8.0.1")
    eq(E.BuildIdFrom(nil, "8.0.0"), "8.0.0-source")
end)

test("9001 every data folder built into AetherGuide is left out of the package; release notes agree", function()
    local ignored = {}
    for line in Read(".pkgmeta"):gmatch("[^\n]+") do
        local name = line:match("^%s*%-%s*(AetherGuide_[%w_]+)%s*$")
        if name then ignored[name] = true end
    end
    local p = io.popen("ls Modules")
    local missing = {}
    for f in p:lines() do
        local name = f:match("^(AetherGuide_[%w_]+)%.lua$")
        if name and name ~= "AetherGuide_Starter" and io.open(name .. "/" .. name .. ".toc") and not ignored[name] then
            missing[#missing + 1] = name
        end
    end
    p:close()
    eq(#missing, 0, "packaged twice (own folder and inside AetherGuide): " .. table.concat(missing, ", "))
    assert(ignored.AetherGuide_QuestFacts, "the quest facts folder")
    local qf = Read("AetherGuide_QuestFacts/AetherGuide_QuestFacts.toc")
    eq(qf:match("## Version:%s*(%S+)"), "@project-version@", "the packager fills in its version")
    eq(qf:match("## Interface:%s*(%S+)"), Read("AetherGuide.toc"):match("## Interface:%s*(%S+)"), "same game version")
    eq(Read("RELEASE_NOTES.md"):match("^#%s+AetherGuide%s+(%d+%.%d+%.%d+)"), E.PRODUCT_VERSION)
    eq(Read("CHANGELOG.md"):match("\n##%s+v?(%d+%.%d+%.%d+)"), E.PRODUCT_VERSION, "CHANGELOG.md's newest entry")
end)

-- Two steps 2 yards apart on a 100 x 100 yard map (synthetic map 999901).
local function Guide()
    return { id = "geometry9004", title = "Geometry", steps = {
        { action = "ACCEPT", questId = 1, zoneMapId = 999901, x = 10, y = 10 },
        { action = "ACCEPT", questId = 2, zoneMapId = 999901, x = 12, y = 10 },
    } }
end

test("9004 distance 2 then 8 after an in-place edit, and after a route revision", function()
    local A = E.EngineeringAudit
    E.GuideMapDimensions[999901] = { 100, 100 }
    local g = Guide()
    eq(A:GuideCached(g).localYards, 2, "2 yards")
    g.steps[2].x = 18                                   -- edited in place: same tables, same count
    eq(A:GuideCached(g).localYards, 8, "after an in-place edit")
    g.steps[2].x = 12
    eq(A:GuideCached(g).localYards, 2, "back to 2")
    E.GuideMapDimensions[999901] = { 400, 400 }         -- the route's data changes, the steps don't
    E:RouteChanged("routeData")
    eq(A:GuideCached(g).localYards, 8, "after a route revision")
    E.GuideMapDimensions[999901] = { 100, 100 }
    E:GuideEdited(g)
    eq(A:GuideCached(g).localYards, 2, "after an editor says it changed the guide")
    E.GuideMapDimensions[999901] = nil
end)

test("9004 the guide preparation is built again after an edit and a route revision", function()
    local Q = E.GuideQuality
    local g = Guide()
    local p1 = Q:Profile(g)
    eq(#p1.maps, 1); eq(p1.quests, 2)
    eq(Q:Profile(g), p1, "kept while nothing changes")
    g.steps[2].zoneMapId = 999902                       -- in place
    g.steps[2].questId = 1
    local p2 = Q:Profile(g)
    eq(#p2.maps, 2, "the new map is seen"); eq(p2.quests, 1, "the edited quest")
    E:RouteChanged("route")
    assert(Q:Profile(g) ~= p2, "a route revision builds it again")
    local p3 = Q:Profile(g)
    E:RouteChanged("step")
    eq(Q:Profile(g), p3, "moving to the next step is not a revision")
end)

test("9005 skill 74 to 75 with an unknown recipe is never a complete plan", function()
    local PP = E.ProfessionPlan
    local recipes = { [3914] = { name = "Brown Linen Pants", profession = "Tailoring", from = 70, to = 95, reagents = { { 2996, 2 } } } }
    local none = function() return 0 end
    local list, target, complete, conditional = PP:ShoppingList("Tailoring", 74, none, recipes, nil, nil, function() return false end)
    eq(target, 75)
    eq(complete, false, "not complete")
    assert(conditional and conditional.recipes[1].name == "Brown Linen Pants", "says which recipe it counts on")
    eq(conditional.reaches, true, "it would reach 75 once learned")
    eq(list[1].id, 2996); eq(list[1].need, 2)
    -- The game can't tell either way: still conditional.
    local _, _, c2, cond2 = PP:ShoppingList("Tailoring", 74, none, recipes, nil, nil, function() return nil end)
    eq(c2, false); assert(cond2, "conditional when ownership is unknown")
    -- Known: complete.
    local _, _, c3, cond3 = PP:ShoppingList("Tailoring", 74, none, recipes, nil, nil, function() return true end)
    eq(c3, true); eq(cond3, nil)
    -- Live: the pack's recipes and the game's answer.
    local PD, AD = E.ProfData, E.Adaptive
    local savedRecipes, savedKnows = PD.data.recipes, AD and AD.KnowsRecipe
    PD.data.recipes = recipes
    if AD then AD.KnowsRecipe = function() return false end end
    local _, _, c4, cond4 = PP:ShoppingList("Tailoring", 74, none)
    PD.data.recipes = savedRecipes
    if AD then AD.KnowsRecipe = savedKnows end
    eq(c4, false, "live plan with an unknown recipe"); assert(cond4, "conditional")
end)

test("9009 two extensions use the same local id without overwriting one another", function()
    local API, Asc, Leg = E.API, E.Ascension, E.DataLayer
    local a = API.RegisterExtension({ name = "Alpha", version = "1" })
    local b = API.RegisterExtension({ name = "Beta", version = "1" })
    eq(a:AddData("main", { kinds = { quest = true }, get = function(_, id) if id == 990001 then return { name = "From Alpha" } end end }), true)
    eq(b:AddData("main", { kinds = { quest = true }, get = function(_, id) if id == 990001 then return { name = "From Beta" } end end }), true)
    eq(a:AddRecommendations("main", function() return { { id = "x", title = "Alpha idea" } } end), true)
    eq(b:AddRecommendations("main", function() return { { id = "x", title = "Beta idea" } } end), true)
    eq(a:AddHomeWidget({ id = "main", title = "Alpha row", items = function() return { "a" } end }), true)
    eq(b:AddHomeWidget({ id = "main", title = "Beta row", items = function() return { "b" } end }), true)
    assert(Leg.sources["ext:Alpha:main"] and Leg.sources["ext:Beta:main"], "two entity sources")
    assert(Asc.sources["ext:Alpha:main"] and Asc.sources["ext:Beta:main"], "two suggestion sources")
    E:ForgetEntities()
    local names = {}
    for _, v in ipairs(E:Entity("quest", 990001).sources.name) do if v.source:find("^ext:") then names[#names + 1] = v.value end end
    table.sort(names)
    eq(table.concat(names, ","), "From Alpha,From Beta", "both facts")
    local ideas = {}
    for _, o in ipairs(E:Opportunities({})) do if o.addon then ideas[o.id] = o.title end end
    eq(ideas["ext:Alpha:main:x"], "Alpha idea"); eq(ideas["ext:Beta:main:x"], "Beta idea")
    local rows = {}
    for _, s in ipairs(E.Dashboard.homeSections) do rows[s.id] = s.head end
    eq(rows["ext:Alpha:main"], "Alpha row"); eq(rows["ext:Beta:main"], "Beta row")
    -- Within one extension an id is taken once, unless it replaces on purpose.
    local ok, why = a:AddData("main", { kinds = { quest = true }, get = function() return { name = "Again" } end })
    eq(ok, false); assert(why:find("replace"), why)
    eq(select(1, a:AddRecommendations("main", function() return {} end)), false)
    eq(select(1, a:AddHomeWidget({ id = "main", title = "Again", items = function() return {} end })), false)
    eq(a:AddData("main", { kinds = { quest = true }, replace = true, get = function(_, id) if id == 990001 then return { name = "Alpha 2" } end end }), true)
    E:ForgetEntities()
    local again = {}
    for _, v in ipairs(E:Entity("quest", 990001).sources.name) do if v.source:find("^ext:") then again[#again + 1] = v.value end end
    table.sort(again)
    eq(table.concat(again, ","), "Alpha 2,From Beta", "Beta's untouched")
    -- Nobody else can take an extension's id.
    eq(E:RegisterOpportunitySource("ext:Beta:main", function() return {} end), false)
end)

test("9010 an extension's throwing provider and duplicate id reach its diagnostics and the bug report", function()
    local API = E.API
    E:ClearProviderDiagnostics()
    local h = API.RegisterExtension({ name = "Gamma", version = "1" })
    eq(h:AddRecommendations("boom", function() error("kaboom") end), true)
    E:Opportunities({})
    h:AddRecommendations("boom", function() return {} end)
    local mine = API.GetDiagnostics("Gamma")
    local seen = {}
    for _, d in ipairs(mine) do seen[d.problem] = d end
    assert(seen.error and seen.error.detail:find("kaboom"), "the error, with its message")
    eq(seen.error.id, "ext:Gamma:boom"); eq(seen.error.registry, "opportunity")
    assert(seen.duplicate and seen.duplicate.hint:find("replace"), "the duplicate, with the fix")
    eq(#API.GetDiagnostics("Alpha"), 0, "only Gamma's")
    local report = E:BuildBugReport()
    report = type(report) == "table" and table.concat(report, "\n") or tostring(report)
    assert(report:find("Provider: opportunity ext:Gamma:boom", 1, true), "in the bug report")
    E.Extensions:Command("problems")
    -- The extension's error is reported the usual way too; that one is expected.
    for i = #UI.errors, 1, -1 do if UI.errors[i]:find("kaboom", 1, true) then table.remove(UI.errors, i) end end
end)

test("no Lua errors", function() eq(#UI.errors, 0, table.concat(UI.errors, "\n")) end)

realPrint(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
