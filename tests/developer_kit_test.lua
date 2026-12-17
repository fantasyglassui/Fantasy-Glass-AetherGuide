-- 9.0 work order 30, developer tooling and ecosystem (9281-9289): the
-- capability manifest, the contract test kit, provider budgets, the
-- deprecation registry, the isolation report, the guide format fuzzer,
-- adapter conformance, pack dependency manifests and the example library.
-- (9288's offline checker and 9290 are in tests/interchange_test.py.)
-- Run from the repo root: lua5.1 tests/developer_kit_test.lua
function UnitName(unit) return unit == "player" and "Thrallson" or nil end
function GetRealmName() return "Silvermoon Forever" end
function GetBuildInfo() return "1.16.1", "61000", "Dec 1 2026", 16001 end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Theme.lua", "Translate.lua", "DashboardText.lua", "Dashboard.lua",
    "Guidance.lua", "Importer.lua", "RouteCodec.lua", "Recorder.lua", "Comms.lua", "GuideFormat.lua", "Ascension.lua", "DataLayer.lua",
    "DataSources.lua", "Extensions.lua", "AdventureDirector.lua", "PublicAPI.lua", "Resilience.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local API, X, Leg = AetherGuide.API, E.Extensions, E.DataLayer
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
local said = {}
E.Print = function(_, t) said[#said + 1] = tostring(t) end
print("AetherGuide 9.0 developer tooling: manifest, kit, budgets, deprecations, isolation, fuzzing, conformance, packs, examples")

local function has(text, part, m) if not tostring(text):find(part, 1, true) then error((m or "") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end end
local function hasnt(text, part, m) if tostring(text):find(part, 1, true) then error((m or "") .. ": '" .. part .. "' should not be in: " .. tostring(text), 2) end end
local function problems(name, problem)
    local n = 0
    for _, d in ipairs(API.GetDiagnostics(name)) do if problem == nil or d.problem == problem then n = n + 1 end end
    return n
end
local function readFile(p) local f = assert(io.open(p)); local t = f:read("*a"); f:close(); return t end

---------------------------------------------------------------------------
-- 9281
---------------------------------------------------------------------------
test("9281 an extension says what it needs; a missing service or client feature keeps it off before it adds anything", function()
    C_TestFeature = { Ready = function() end }
    local h = API.RegisterExtension({ name = "Needy", requires = { services = { "guides", "teleporting" }, client = { "C_TestFeature.Ready", "C_NotInForever" } } })
    assert(h, "registered")
    eq(X:State("Needy"), "unmet", "kept off")
    local ok, why = h:AddData("x", { kinds = { "npc" }, get = function() end })
    eq(ok, false, "adds nothing"); has(why, "teleporting, C_NotInForever", "says what's missing")
    eq(problems("Needy", "unmet"), 1, "noted for the author")
    eq(X:SetOn("Needy", true), false, "the player can't force it on")
    local listed
    for _, r in ipairs(API.ListExtensions()) do if r.name == "Needy" then listed = r end end
    has(X.Line(listed), "something it needs is missing here (teleporting, C_NotInForever)", "the list says why")
    local h2 = API.RegisterExtension({ name = "Easy", requires = { services = { "homeWidgets" }, client = { "C_TestFeature" }, optional = { "NotInstalledUI" } } })
    eq(X:State("Easy"), "on", "everything required is here; an optional add-on missing doesn't matter")
    eq(X:Get("Easy").manifest.optional[1].ok, false, "but it's listed as missing")
    assert(h2:AddRecommendations("r", function() return {} end), "adds")
    local r = API.CheckRequirements({ services = { "guides" }, client = { "C_NotInForever" } })
    eq(r.ok, false); eq(r.missing[1], "C_NotInForever", "checked without registering")
    local bad, why2 = API.RegisterExtension({ name = "Odd", requires = { services = "guides" } })
    eq(bad, nil); has(why2, "requires.services must be a list", "shape checked")
    local bad2 = API.RegisterExtension({ name = "Odd2", requires = { teleport = {} } })
    eq(bad2, nil, "unknown requires field refused")
end)

---------------------------------------------------------------------------
-- 9282
---------------------------------------------------------------------------
local Kit = dofile("tools/contract_kit.lua")

test("9282 the kit has a fixture for every public function, and nothing else", function()
    local fx = {}
    for _, n in ipairs(Kit.Names()) do fx[n] = true end
    for _, n in ipairs(API.CONTRACT) do assert(fx[n], n .. " has no fixture in tools/contract_kit.lua") end
    local contract = {}
    for _, n in ipairs(API.CONTRACT) do contract[n] = true end
    for n in pairs(fx) do assert(contract[n], n .. " is in the kit but not in the contract") end
    eq(Kit.API_VERSION, API.VERSION, "the kit's API version")
end)

test("9282 the kit's fixtures hold for the stand-in and for the real API", function()
    local mock = Kit.Mock()
    local f1 = Kit.Check(mock)
    eq(#f1, 0, "stand-in: " .. table.concat(f1, "; "))
    local f2 = Kit.Check(API)
    eq(#f2, 0, "real API: " .. table.concat(f2, "; "))
end)

test("9282 an extension runs against the kit with no AetherGuide at all", function()
    local real, realSample = AetherGuide, SampleExtension
    Kit.reset()
    local env = Kit.install()
    local ok, err = pcall(function() assert(loadfile("tools/examples/SampleExtension.lua"))("SampleExtension", {}) end)
    local S = SampleExtension
    AetherGuide, SampleExtension = real, realSample
    assert(ok, tostring(err))
    eq(env.VERSION, 3)
    eq(#Kit.registered.extensions, 1, "registered"); eq(Kit.registered.extensions[1].name, "SampleExtension")
    eq(#Kit.registered.data, 1); eq(#Kit.registered.recommendations, 1); eq(#Kit.registered.widgets, 1)
    eq(#Kit.registered.guides, 1); eq(#Kit.registered.events, 1)
    eq(S.dataOk, true); eq(S.guideOk, true)
    local facts = Kit.run("data", "npc", 424242)
    eq(facts[1].result.name, "Sample Fisher", "the kit calls your provider when asked")
    eq(Kit.fire("STEP_CHANGED", { index = 1 }), 1, "and your handlers")
    eq(S.steps, 1)
    local bad = Kit.api.RegisterDataProvider("SampleExtension", "x", {})
    eq(bad, false, "the stand-in refuses what AetherGuide refuses")
end)

---------------------------------------------------------------------------
-- 9283
---------------------------------------------------------------------------
test("9283 each provider's results and time are counted, and an extension sees only its own", function()
    E:ClearProviderBudgets()
    local h = API.RegisterExtension({ name = "Busy" })
    assert(h:AddRecommendations("ideas", function()
        local t = os.clock(); while os.clock() - t < 0.002 do end
        return { { title = "One" }, { title = "Two" }, { title = "Three" } }
    end))
    E:RegisterOpportunitySource("own_test", function() return { { title = "Ours" } } end)
    E:Opportunities({ level = 10 })
    E:Opportunities({ level = 10 })
    local mine = API.GetProviderBudget("Busy")
    eq(#mine, 1, "one provider"); eq(mine[1].id, "ext:Busy:ideas"); eq(mine[1].calls, 2, "ran twice"); eq(mine[1].results, 6, "three each")
    assert(mine[1].ms > 0 and mine[1].maxMs > 0, "took time")
    for _, b in ipairs(API.GetProviderBudget()) do assert(b.id ~= "own_test", "AetherGuide's own aren't given out") end
    local own
    for _, b in ipairs(E:ProviderBudgets()) do if b.id == "own_test" then own = b end end
    eq(own.results, 2, "but are counted")
    E:RegisterEntitySource("budget_src", { kinds = { npc = true }, get = function(kind, id) return id == 5 and { name = "Five" } or nil end })
    E:Entity("npc", 5)
    local ent
    for _, b in ipairs(E:ProviderBudgets()) do if b.id == "budget_src" then ent = b end end
    eq(ent.registry, "entity"); eq(ent.results, 1, "entity sources too")
    local Asc = E.Ascension
    local old = Asc.MAX_BUDGETS
    Asc.MAX_BUDGETS = 3
    for i = 1, 5 do E:NoteProviderBudget("knowledge", "k" .. i, 1, 1) end
    eq(#E:ProviderBudgets(), 3, "capped")
    Asc.MAX_BUDGETS = old
    said = {}
    X:Command("budget")
    has(said[1], "Time and results by provider", "/ag extensions budget")
end)

---------------------------------------------------------------------------
-- 9284
---------------------------------------------------------------------------
test("9284 a deprecated function keeps working, warns its caller, and is listed with its replacement and removal", function()
    local ok, why = API.Deprecate("IsExtensionOn", { since = "9.0", replacement = "ListExtensions", removal = "9.5" })
    eq(ok, false, "removal inside the same major version is refused"); has(why, "later major version", "why")
    assert(API.Deprecate("IsExtensionOn", { since = "9.0", replacement = "ListExtensions (state)", removal = "10.0" }))
    API.RegisterExtension({ name = "OldCaller" })
    eq(API.IsExtensionOn("OldCaller"), true, "still works")
    eq(API:IsExtensionOn("OldCaller"), true, "colon too")
    eq(problems("OldCaller", "deprecated"), 1, "warned under the caller")
    local d = API.GetDiagnostics("OldCaller")[1]
    has(d.detail, "goes in 10.0; use ListExtensions (state)", "with the replacement and removal")
    local list = API.GetDeprecations()
    eq(#list, 1); eq(list[1].name, "IsExtensionOn"); eq(list[1].removal, "10.0")
    API.DEPRECATED.IsExtensionOn = nil
end)

test("9284 docs/API.md lists every deprecation, and the other way round", function()
    local doc = readFile("docs/API.md")
    local section = assert(doc:match("\n## Deprecations\n(.-)\n## "), "docs/API.md has a Deprecations section")
    has(section, "removal", "says how removal works")
    local rows = {}
    for name in section:gmatch("\n| `([%a]+)%(") do rows[name] = true end
    for name in pairs(API.DEPRECATED) do assert(rows[name], name .. " is deprecated but has no row") end
    for name in pairs(rows) do assert(API.DEPRECATED[name], name .. " has a row but isn't deprecated") end
end)

---------------------------------------------------------------------------
-- 9285
---------------------------------------------------------------------------
test("9285 an extension's report has its own failures only, with private values taken out", function()
    E:ClearProviderDiagnostics()
    local a = API.RegisterExtension({ name = "Faulty", version = "2.1" })
    local b = API.RegisterExtension({ name = "Bystander" })
    assert(a:AddRecommendations("bad", function() error("Thrallson of Silvermoon Forever broke C:\\Users\\Bob\\AddOns\\Faulty\\x.lua") end))
    assert(b:AddRecommendations("bad2", function() error("Bystander's own secret") end))
    E:RegisterOpportunitySource("ours_broken", function() error("AetherGuide's own problem") end)
    E:Opportunities({ level = 10 })
    local lines = assert(API.GetIsolationReport("Faulty"))
    local text = table.concat(lines, "\n")
    has(text, "Extension Faulty 2.1", "names it")
    has(text, "ext:Faulty:bad", "its failure")
    has(text, "<you> of <realm> broke <folder>", "redacted")
    hasnt(text, "Thrallson", "no character name"); hasnt(text, "Silvermoon", "no realm"); hasnt(text, "Bob", "no folder owner")
    hasnt(text, "Bystander", "nothing of another add-on"); hasnt(text, "AetherGuide's own problem", "nothing of AetherGuide's own")
    has(text, "Provider time this session", "its budget")
    eq(API.GetIsolationReport("Nobody"), nil, "unknown")
    said = {}
    X:Command("report Faulty")
    has(table.concat(said, "\n"), "ext:Faulty:bad", "/ag extensions report")
end)

---------------------------------------------------------------------------
-- 9286
---------------------------------------------------------------------------
local Fuzz = dofile("tools/fuzz_guides.lua")

test("9286 the fuzzer's valid and malformed cases are handled safely, and round trips are exact", function()
    local res = Fuzz.Run(Fuzz.Engine("."), { count = 300, seed = 9286 })
    eq(#res.failures, 0, table.concat(res.failures, "; "))
    assert(res.valid > 50 and res.refused > 50, "both kinds tried")
    local again = Fuzz.Run(Fuzz.Engine("."), { count = 300, seed = 9286 })
    eq(again.valid, res.valid, "the same seed gives the same cases")
    eq(Fuzz.Run(Fuzz.Engine("."), { count = 99999 }).cases, Fuzz.MAX_COUNT, "bounded")
end)

test("9286 what the fuzzer found: a guide holding data that can't be written out is refused, and registering it never raises", function()
    local g = { id = "fuzz_cycle", title = "Cycle", steps = { { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1 } } }
    g.x_self = g
    local report = E.GuideFormat.Validate(g)
    eq(report.ok, false, "refused")
    has(report.problems[1].text, "can't be written out", "said")
    API.RegisterExtension({ name = "Cyclic" })
    local ok, res = pcall(API.RegisterGuide, "Cyclic", g)
    assert(ok, "raised: " .. tostring(res))
    eq(res, false, "not registered")
    local f = { id = "fuzz_fn", title = "Fn", steps = { { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1, x_fn = print } } }
    eq(E.GuideFormat.Validate(f).ok, false, "a function in a step")
end)

---------------------------------------------------------------------------
-- 9287
---------------------------------------------------------------------------
local function findings(sid, samples)
    local out = {}
    for _, f in ipairs(assert(E:CheckEntitySource(sid, samples))) do out[f.check] = f end
    return out
end

test("9287 a conforming adapter passes every check", function()
    E:RegisterDataset("kit_ds", { source = "Kit data", version = "1", scope = "NPC names", licence = "MIT", build = "forever" })
    E:RegisterEntitySource("kit_good", { kinds = { npc = true }, dataset = "kit_ds", reference = true,
        get = function(kind, id) return ({ [1] = { name = "One", level = 10 }, [2] = { name = "Two", map = 1429, x = 10, y = 20 } })[id] end })
    local f = findings("kit_good", { { "npc", 1 }, { "npc", 2 }, { "npc", 3 } })
    for check, r in pairs(f) do eq(r.ok, true, check .. ": " .. r.detail) end
    eq(Leg.Conforms(E:CheckEntitySource("kit_good", {})), true)
end)

test("9287 adapters without provenance, build scope, schema or stable ids fail the check that says why", function()
    E:RegisterEntitySource("kit_noprov", { kinds = { npc = true }, reference = true, get = function() end })
    eq(findings("kit_noprov").provenance.ok, false, "reference data with no data set")
    E:RegisterDataset("kit_classic", { source = "x", version = "1", scope = "y", licence = "z", build = "classic" })
    E:RegisterEntitySource("kit_classic_src", { kinds = { npc = true }, dataset = "kit_classic", get = function() end })
    local c = findings("kit_classic_src")
    eq(c.provenance.ok, true, "its provenance is there"); eq(c.build.ok, false, "but it's for another client")
    E:RegisterDataset("kit_nobuild", { source = "x", version = "1", scope = "y", licence = "z" })
    E:RegisterEntitySource("kit_nobuild_src", { kinds = { npc = true }, dataset = "kit_nobuild", get = function() end })
    eq(findings("kit_nobuild_src").build.ok, false, "no build scope named")
    local n = 0
    E:RegisterEntitySource("kit_messy", { kinds = { npc = true, dragon = true }, dataset = "kit_ds", get = function(kind, id)
        n = n + 1
        if id == 9 then error("boom") end
        if id == 8 then return { name = "Wrong", id = 7 } end
        return { name = "N" .. n, level = "high" }
    end })
    local m = findings("kit_messy", { { "npc", 1 }, { "npc", 8 }, { "npc", 9 } })
    eq(m.kinds.ok, false, "unknown kind"); has(m.kinds.detail, "dragon", "named")
    eq(m.errors.ok, false, "raised"); eq(m.schema.ok, false, "bad field and another entity's id")
    has(m.schema.detail, "names another entity", "id"); has(m.schema.detail, "bad fields", "field")
    eq(m.stable.ok, false, "a different record each time")
end)

test("9287 the shipped adapters name their provenance and build scope", function()
    local srcs = E:EntitySources()
    assert(#srcs >= 8, "the shipped sources are registered")
    for _, sid in ipairs(srcs) do
        if not sid:find("^kit_") and sid ~= "budget_src" and not sid:find("^ext:") then
            local f = findings(sid)
            eq(f.provenance.ok, true, sid .. " provenance: " .. f.provenance.detail)
            eq(f.build.ok, true, sid .. " build: " .. f.build.detail)
            eq(f.kinds.ok, true, sid .. " kinds: " .. f.kinds.detail)
        end
    end
end)

---------------------------------------------------------------------------
-- 9288
---------------------------------------------------------------------------
test("9288 a pack whose required pack revisions aren't there isn't loaded", function()
    local list = E.ParsePackRequires("AetherGuide_Base>=2, AetherGuide_Other")
    eq(#list, 2); eq(list[1].min, 2); eq(list[2].min, 0)
    eq(E.ParsePackRequires("AetherGuide_Base>2"), nil, "a part it can't read")
    E:RegisterModule({ name = "AetherGuide_KitBase", loadOnDemand = true, meta = { ["X-AetherGuide-Revision"] = "1" } })
    E:AddModuleChunk("AetherGuide_KitBase", "Data.lua", "AetherGuide.kitBase = true")
    E:RegisterModule({ name = "AetherGuide_KitNeedsNew", loadOnDemand = true, meta = { ["X-AetherGuide-Requires"] = "AetherGuide_KitBase>=2" } })
    E:AddModuleChunk("AetherGuide_KitNeedsNew", "Data.lua", "AetherGuide.kitNew = true")
    E:RegisterModule({ name = "AetherGuide_KitNeedsGone", loadOnDemand = true, meta = { ["X-AetherGuide-Requires"] = "AetherGuide_KitGone" } })
    E:AddModuleChunk("AetherGuide_KitNeedsGone", "Data.lua", "AetherGuide.kitGone = true")
    E:RegisterModule({ name = "AetherGuide_KitFits", loadOnDemand = true, meta = { ["X-AetherGuide-Requires"] = "AetherGuide_KitBase>=1" } })
    E:AddModuleChunk("AetherGuide_KitFits", "Data.lua", "AetherGuide.kitFits = true")
    local ok, why = E:LoadModule("AetherGuide_KitNeedsNew")
    eq(ok, false); has(why, "INCOMPATIBLE_PACK: AetherGuide_KitBase is revision 1, needs 2 or later", "why")
    eq(E.kitNew, nil, "nothing of it ran")
    local ok2, why2 = E:LoadModule("AetherGuide_KitNeedsGone")
    eq(ok2, false); has(why2, "AetherGuide_KitGone is not installed", "missing pack")
    eq(E:LoadModule("AetherGuide_KitFits"), true, "fits")
    eq(E.kitFits, true, "ran")
end)

---------------------------------------------------------------------------
-- 9289
---------------------------------------------------------------------------
local EXAMPLES = { "SampleExtension.lua", "HomeWidgetExample.lua", "RecommendationExample.lua" }

test("9289 the examples run against AetherGuide: on by default when they record nothing, opt-in when they do", function()
    assert(loadfile("tools/examples/HomeWidgetExample.lua"))("HomeWidgetExample", {})
    local W = assert(HomeWidgetExample, "ran")
    eq(W.rowOk, true, tostring(W.rowWhy)); eq(X:State("HomeWidgetExample"), "on")
    local shown
    for _, r in ipairs(E.Dashboard.HomeSections({})) do if r.def.id == "ext:HomeWidgetExample:now" then shown = r end end
    assert(shown, "its row is on the home")
    assert(loadfile("tools/examples/RecommendationExample.lua"))("RecommendationExample", {})
    local R = assert(RecommendationExample, "ran")
    eq(R.recOk, true, tostring(R.recWhy)); eq(X:State("RecommendationExample"), "waiting", "off until the player turns it on")
    R.steps = 40
    E:Opportunities({ level = 10 })
    eq(R.asked, 0, "not asked while off")
    X:SetOn("RecommendationExample", true)
    local found
    for _, o in ipairs(E:Opportunities({ level = 10 })) do if o.addon == "RecommendationExample" then found = o end end
    eq(found and found.title, "Take a short break", "suggests once turned on")
    eq(found.verified, false, "an estimate")
end)

test("9289 without AetherGuide the examples do nothing; each says OptionalDeps and is listed in docs/API.md", function()
    local doc = readFile("docs/API.md")
    local section = assert(doc:match("\n## Examples\n(.-)\n## "), "docs/API.md has an Examples section")
    local p = assert(io.popen("ls tools/examples"))
    local files = {}
    for f in p:lines() do if f:match("%.lua$") then files[#files + 1] = f end end
    p:close()
    eq(#files, #EXAMPLES, "every example is known to this test")
    for _, f in ipairs(files) do
        has(section, "tools/examples/" .. f, "listed")
        local text = readFile("tools/examples/" .. f)
        has(text, "## OptionalDeps: AetherGuide", f .. " says it's optional")
        local chunk = assert(loadfile("tools/examples/" .. f))
        local env = setmetatable({}, { __index = _G })
        env.AetherGuide = nil
        setfenv(chunk, env)
        local ok, err = pcall(chunk, f, {})
        assert(ok, f .. " raised without AetherGuide: " .. tostring(err))
        eq(rawget(env, f:gsub("%.lua$", "")), nil, f .. " set nothing up")
    end
end)

H.done()
