-- 9.0 work order 09, Developer Platform (9036-9040): registering an
-- extension is checked, the public API's contract is documented and a
-- sample extension runs against it, turning an extension off takes away what
-- it added and turning it on brings it back, an outside tool round-trips a
-- guide, and community routes are exported, imported by revision, checked
-- and rolled back.
-- Run from the repo root: lua5.1 tests/developer_platform_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Theme.lua", "Translate.lua", "DashboardText.lua", "Dashboard.lua",
    "Guidance.lua", "Importer.lua", "RouteCodec.lua", "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua",
    "GuideQuality.lua", "EngineeringAudit.lua", "Ascension.lua", "DataLayer.lua", "StudioPro.lua", "StudioPublish.lua",
    "CommunityLibrary.lua", "CommunityGuides.lua", "GuideFormat.lua", "Extensions.lua", "AdventureDirector.lua", "PublicAPI.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local API, X, D, AD, SP, CG, ED = AetherGuide.API, E.Extensions, E.Dashboard, E.AdventureDirector, E.StudioPro, E.CommunityGuides, E.RouteEditor
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
local said = {}
E.Print = function(_, t) said[#said + 1] = tostring(t) end
SP.Say = function(t) said[#said + 1] = tostring(t) end
print("AetherGuide 9.0 Developer Platform: registration, contract, turning off, round trip, community routes")

local function problems(name, problem)
    local n = 0
    for _, d in ipairs(API.GetDiagnostics(name)) do if problem == nil or d.problem == problem then n = n + 1 end end
    return n
end
local function rowIds()
    local out = {}
    for _, sec in ipairs(D.homeSections) do out[sec.id] = true end
    return out
end
local function shownRows()
    local out = {}
    for _, r in ipairs(D.HomeSections({})) do out[r.def.id] = r end
    return out
end
local function suggestion(addon)
    for _, o in ipairs(E:Opportunities({ level = 10 })) do if o.addon == addon then return o end end
end

---------------------------------------------------------------------------
-- 9036 Registering an extension
---------------------------------------------------------------------------
test("9036 malformed registrations are refused with a reason and a diagnostic, and nothing is kept", function()
    local cases = {
        { name = "Bad Title", title = { "x" } },
        { name = "Bad Records", recordsPlay = "yes" },
        { name = "Bad Api", api = "two" },
        { name = "Bad Api 2", api = 1.5 },
        { name = "Bad Api 3", api = 0 },
        { name = "Bad Needs", needs = "soon" },
        { name = "Bad Adds", adds = "data" },
        { name = "Bad Version", version = function() end },
    }
    for _, def in ipairs(cases) do
        local h, why = API.RegisterExtension(def)
        eq(h, nil, def.name)
        eq(type(why), "string", def.name)
        eq(X:Get(def.name), nil, def.name .. " isn't kept")
        eq(problems(def.name, "rejected"), 1, def.name .. " is in the diagnostics")
    end
    local d = API.GetDiagnostics("Bad Records")[1]
    eq(d.registry, "extension"); eq(d.id, "ext:Bad Records:extension")
    assert(d.detail:find("recordsPlay", 1, true), d.detail)
    eq(select(1, API.RegisterExtension("not a table")), nil)
    eq(select(1, API.RegisterExtension({ name = "bad|name" })), nil)
end)

test("9036 a name registered twice keeps the first unless replace = true", function()
    assert(API.RegisterExtension({ name = "Twice", title = "First one", version = "1.0" }))
    local h, why = API.RegisterExtension({ name = "Twice", title = "Second one", version = "2.0" })
    eq(h, nil); assert(why:find("already registered", 1, true), why)
    eq(X:Get("Twice").title, "First one", "the first is kept")
    eq(problems("Twice", "duplicate"), 1)
    assert(API.RegisterExtension({ name = "Twice", title = "Second one", version = "2.0", replace = true }), "on purpose")
    eq(X:Get("Twice").title, "Second one")
    -- Registered by first use, then once by RegisterExtension: that's not a duplicate.
    assert(API.RegisterDataProvider("Late Caller", "d", { kinds = { "npc" }, get = function() end }))
    assert(API.RegisterExtension({ name = "Late Caller", title = "Late caller" }), "fills in the first use")
    eq(X:Get("Late Caller").title, "Late caller")
    eq(problems("Late Caller", "duplicate"), 0)
end)

test("9036 an extension for a newer AetherGuide or API is listed, can't be turned on, and adds nothing", function()
    local h = API.RegisterExtension({ name = "From The Future", needs = "99.0.0" })
    assert(h, "it is listed")
    eq(X:State("From The Future"), "needs")
    eq(problems("From The Future", "incompatible"), 1)
    local ok, why = h:AddData("d", { kinds = { "npc" }, get = function() return { name = "x" } end })
    eq(ok, false); assert(why:find("newer", 1, true), why)
    eq(select(1, h:AddRecommendations("r", function() return {} end)), false)
    eq(select(1, h:AddGuide({ id = "future_route", title = "F", steps = { { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1 } } })), false)
    eq(E:GetGuide("future_route"), nil)
    eq(X:SetOn("From The Future", true), false)
    assert(API.RegisterExtension({ name = "New Api", api = API.VERSION + 1 }))
    eq(X:State("New Api"), "needs")
    eq(problems("New Api", "incompatible"), 1)
    assert(API.RegisterExtension({ name = "Old Api", api = 1, needs = "1.0.0" }))
    eq(X:State("Old Api"), "on", "an older API is fine")
end)

---------------------------------------------------------------------------
-- 9037 The contract, documented and run
---------------------------------------------------------------------------
test("9037 every public function is in the contract and has a row in docs/API.md, and the other way round", function()
    local inContract = {}
    for _, name in ipairs(API.CONTRACT) do inContract[name] = true end
    for k, v in pairs(API) do
        if type(v) == "function" then
            assert(inContract[k] or API.INTERNAL[k], k .. " is neither in the contract nor internal")
        end
    end
    for name in pairs(API.INTERNAL) do assert(not inContract[name], name .. " is both") end
    local f = assert(io.open("docs/API.md"))
    local doc = f:read("*a"); f:close()
    local section = assert(doc:match("\n## The contract\n(.-)\n## "), "docs/API.md has a contract section")
    local rows = {}
    for name in section:gmatch("\n| `([%a]+)%(") do rows[name] = (rows[name] or 0) + 1 end
    for _, name in ipairs(API.CONTRACT) do eq(rows[name], 1, name .. " has one row") end
    for name in pairs(rows) do assert(inContract[name], name .. " is documented but isn't in the contract") end
    eq(#API.CONTRACT, 26)
end)

test("9037 no contract function raises an error, whatever it is given", function()
    local junk = { nil, 42, "x", {}, { name = 5 }, function() end, true, 0 / 0 }
    for _, name in ipairs(API.CONTRACT) do
        for _, a in ipairs(junk) do
            for _, b in ipairs({ nil, 7, "y", {} }) do
                local ok, err = pcall(API[name], a, b, {})
                assert(ok, name .. " raised: " .. tostring(err))
                ok, err = pcall(API[name], API, a, b)
                assert(ok, name .. " (colon) raised: " .. tostring(err))
            end
        end
    end
end)

test("9037 the sample extension runs against AetherGuide and every contract it uses holds", function()
    local added = {}
    E.KnowledgeCenter = { RunCommand = function(cmd) added[#added + 1] = cmd end }
    local chunk = assert(loadfile("tools/examples/SampleExtension.lua"))
    chunk("SampleExtension", {})
    local S = assert(SampleExtension, "the sample ran")
    eq(S.dataOk, true, tostring(S.dataWhy)); eq(S.recOk, true, tostring(S.recWhy)); eq(S.rowOk, true, tostring(S.rowWhy))
    eq(S.guideOk, true); eq(S.eventOk, true)
    eq(S.version.api, API.VERSION)
    eq(API.IsExtensionOn("SampleExtension"), true)
    local listed
    for _, r in ipairs(API.ListExtensions()) do if r.name == "SampleExtension" then listed = r end end
    eq(listed.state, "on"); eq(listed.version, "1.0.0")
    -- Facts: merged, trusted at most 0.6.
    local npc = API.GetEntity("npc", 424242)
    eq(npc.name, "Sample Fisher")
    assert(npc.confidence <= API.MAX_TRUST + 1e-9, "outside facts are estimates")
    -- Suggestions: ranked with the rest, an estimate, naming the add-on.
    local o = suggestion("SampleExtension")
    eq(o.title, "Fish at the lake"); eq(o.verified, false); eq(o.source, "ext:SampleExtension:ideas")
    -- The home row.
    local row = shownRows()["ext:SampleExtension:today"]
    eq(row.def.head, "Sample today"); eq(row.items[1].text, "Sample row")
    -- The guide.
    eq(E:GetGuide("sample_extension_tour").extension, "SampleExtension")
    eq(API.ValidateGuide(E:GetGuide("sample_extension_tour")).ok, true)
    -- Events: a copy of the step.
    E:SelectGuide("sample_extension_tour", 1)
    local g = E:GetGuide("sample_extension_tour")
    E:FireEvent("STEP_CHANGED", g, g.steps[2], 2)
    eq(S.steps >= 1, true); eq(S.lastStep.index, 2); eq(S.lastStep.guideId, "sample_extension_tour")
    S.lastStep.note = "changed"
    eq(g.steps[2].note, "Walk to the dock.", "a copy")
    eq(#API.GetDiagnostics("SampleExtension"), 0, "nothing went wrong")
end)

---------------------------------------------------------------------------
-- 9038 Turning an extension off, and back on
---------------------------------------------------------------------------
test("9038 turned off, an extension's callbacks, rows, suggestions, facts and guides go; turned on, they come back", function()
    local S = SampleExtension
    local ran = {}
    E.KnowledgeCenter = { RunCommand = function(cmd) ran[#ran + 1] = cmd end }
    E.slashCommands = E.slashCommands or {}
    E.slashCommands.fishing = { fn = function() ran[#ran + 1] = "/ag fishing" end }
    -- The player follows the extension's guide; a suggestion and a row are on screen.
    E:SelectGuide("sample_extension_tour", 2)
    AetherGuideCharDB.guideProgress = AetherGuideCharDB.guideProgress or {}
    AetherGuideCharDB.guideProgress.sample_extension_tour = 2
    local shown = suggestion("SampleExtension")
    AD:Forget()
    local cached = AD:List(30)
    local inCache = false
    for _, x in ipairs(cached) do if x.addon == "SampleExtension" then inCache = true end end
    eq(inCache, true, "in the ranked list before")
    local row = shownRows()["ext:SampleExtension:today"]
    local before = S.steps

    assert(X:SetOn("SampleExtension", false))
    eq(S.turnedOn, false, "the extension is told")
    -- Rows: off the home and out of Customize.
    eq(rowIds()["ext:SampleExtension:today"], nil, "the row is taken off")
    eq(shownRows()["ext:SampleExtension:today"], nil)
    -- Suggestions: out of the list and the cached list.
    eq(suggestion("SampleExtension"), nil)
    for _, x in ipairs(AD:List(30)) do assert(x.addon ~= "SampleExtension", "not in the ranked list after") end
    -- A suggestion still on screen does nothing, its command included.
    eq(AD:Act(shown), false)
    eq(#ran, 0, "its command didn't run")
    -- Facts: gone from the merged record.
    local npc = API.GetEntity("npc", 424242)
    eq(npc and npc.name or nil, nil, "its facts are gone")
    -- Guides: taken out; nothing breaks for the player following one.
    eq(E:GetGuide("sample_extension_tour"), nil)
    eq(API.GetCurrentGuide(), nil)
    eq(API.GetCurrentStep(), nil)
    eq(AetherGuideCharDB.guideProgress.sample_extension_tour, 2, "their progress is kept")
    -- Events: not called.
    local other = H.newGuide({ H.at("ACCEPT", { questId = 31 }), H.at("TURNIN", { questId = 31 }) })
    E:FireEvent("STEP_CHANGED", other, other.steps[1], 1)
    eq(S.steps, before, "its handler isn't called")
    -- A row's chip still on screen does nothing.
    local chip = API.CleanWidgetItem({ text = "Go", command = "/ag fishing" }, "SampleExtension")
    chip.click()
    eq(#ran, 0, "a stale chip's command didn't run")

    assert(X:SetOn("SampleExtension", true))
    eq(S.turnedOn, true)
    eq(rowIds()["ext:SampleExtension:today"], true, "the row is back")
    eq(shownRows()["ext:SampleExtension:today"].items[1].text, "Sample row")
    eq(suggestion("SampleExtension").title, "Fish at the lake")
    eq(API.GetEntity("npc", 424242).name, "Sample Fisher")
    eq(E:GetGuide("sample_extension_tour").extension, "SampleExtension")
    eq(API.GetCurrentGuide().id, "sample_extension_tour", "the player is back on it")
    E:FireEvent("STEP_CHANGED", other, other.steps[1], 1)
    eq(S.steps, before + 1, "its handler runs again")
    chip.click()
    eq(ran[1], "/ag fishing")
end)

test("9038 an extension turned off after errors recovers when the player turns it back on", function()
    local fails = true
    assert(API.RegisterHomeWidget("Shaky", { id = "row", title = "Shaky row", items = function()
        if fails then error("boom") end
        return { "fine" }
    end }))
    local reported = E.ReportError
    E.ReportError = function() end
    for _ = 1, E.FEATURE_FAIL_LIMIT do D.HomeSections({}) end
    E.ReportError = reported
    eq(X:State("Shaky"), "failed")
    eq(rowIds()["ext:Shaky:row"], nil, "a failed extension's row is taken off")
    assert(problems("Shaky", "error") >= 1)
    fails = false
    assert(X:SetOn("Shaky", true))
    eq(X:State("Shaky"), "on")
    eq(shownRows()["ext:Shaky:row"].items[1].text, "fine", "back and working")
end)

---------------------------------------------------------------------------
-- 9039 A guide round-trips with a tool outside the game
---------------------------------------------------------------------------
local function tmp(name) return (os.getenv("TMPDIR") or "/tmp") .. "/ag_dp_" .. tostring(os.time()) .. "_" .. name end
local function write(path, text) local f = assert(io.open(path, "wb")); f:write(text); f:close() end
local function run(cmd)
    local p = assert(io.popen(cmd .. "; echo EXIT=$?"))
    local out = p:read("*a"); p:close()
    local code = tonumber(out:match("EXIT=(%d+)%s*$"))
    return out:gsub("EXIT=%d+%s*$", ""), code
end

test("9039 an outside tool's guide goes into the game, is edited there, and comes back with nothing lost", function()
    local src = tmp("guide.lua")
    write(src, [[
AetherGuide:RegisterGuide({ id = "tool_route", title = "Tool route", faction = "Alliance", minLevel = 1, maxLevel = 5, category = "Tools",
  steps = {
    { action = "ACCEPT", questId = 10, zoneMapId = 1429, x = 41.123456789012345, y = 50.1, stepId = "s1", note = "Take it." },
    { action = "COMPLETE", questId = 10, zoneMapId = 1429, x = 44, y = 52, stepId = "s2", objective = "Kill boars", count = 8 },
    { action = "TURNIN", questId = 10, zoneMapId = 1429, x = 42, y = 51, stepId = "s3", class = { "MAGE", "PRIEST" }, note = "Hand it in." },
  } })
]])
    -- The tool writes share text.
    local ag2, code = run("lua5.1 tools/validate_guide.lua --ag2 " .. src .. " 2>/dev/null")
    eq(code, 0, ag2)
    ag2 = ag2:gsub("%s+$", "")
    assert(ag2:match("^AG2:"), ag2)
    -- The game imports it, the player edits it in the editor and shares it.
    local ok, res = E:ImportGuideString(ag2, true)
    assert(ok, tostring(res))
    assert(ED:Begin("tool_route"))
    assert(ED:Set(1, "note", "Take it from the guard."))
    assert(ED:Save())
    local shared = assert(ED:ShareText(E:GetGuide("tool_route")))
    -- The tool reads it back into a guide file...
    local txt = tmp("routes.txt")
    write(txt, "some words before\n" .. shared .. "\n")
    local lua, code2 = run("lua5.1 tools/validate_guide.lua --from-ag2 " .. txt .. " 2>/dev/null")
    eq(code2, 0, lua)
    assert(lua:find("Take it from the guard.", 1, true), "the edit is in the file")
    assert(lua:find('"s2"', 1, true), "stable step ids are kept")
    local back = tmp("back.lua")
    write(back, lua)
    -- ...which gives exactly the same share text again.
    local again, code3 = run("lua5.1 tools/validate_guide.lua --ag2 " .. back .. " 2>/dev/null")
    eq(code3, 0)
    eq(again:gsub("%s+$", ""), shared, "nothing lost on the way")
    -- Exact numbers.
    local g = assert(E:ParseGuideString((again:gsub("%s+$", ""))))
    eq(g.steps[1].x, 41.123456789012345)
    eq(g.steps[3].class[2], "PRIEST")
    -- Text that isn't a route is reported, not turned into a guide.
    write(txt, "AG2:00000000:m0:\n")
    local _, code4 = run("lua5.1 tools/validate_guide.lua --from-ag2 " .. txt .. " >/dev/null 2>&1")
    eq(code4, 1)
    os.remove(src); os.remove(txt); os.remove(back)
end)

---------------------------------------------------------------------------
-- 9040 Community routes: export, import by revision, checks, rollback
---------------------------------------------------------------------------
local function step(action, q, extra)
    local s = { action = action, questId = q or 0, zoneMapId = 1429, x = 10, y = 10, note = "Step." }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function route(id, steps)
    return { id = id, title = id, category = "My Routes", faction = "Alliance", minLevel = 5, maxLevel = 10, steps = steps }
end

test("9040 a published route becomes a library entry; imports go by revision, are checked, and an update can be taken back", function()
    E.GuideQuestReference = { [10] = "5|A|", [11] = "6|A|10" }
    E.QuestTitle = function(_, q) return ({ [10] = "First", [11] = "Second" })[tonumber(q)] end
    C_Map.GetMapInfo = function(m) if m == 1429 then return { name = "Elwynn Forest" } end end
    AetherGuideDB.importedGuides = AetherGuideDB.importedGuides or {}
    -- The author publishes revision 1 and 2.
    local r = route("comm_route", { step("ACCEPT", 10), step("TURNIN", 10) })
    AetherGuideDB.importedGuides.comm_route = assert(E:ExportGuideToString(r))
    assert(E:RegisterGuide(assert(E:ParseGuideString(AetherGuideDB.importedGuides.comm_route))))
    local pub1 = assert(SP.Publish(E:GetGuide("comm_route"), 1000))
    local r2 = E:CopyRouteData(E:GetGuide("comm_route"))
    r2.publish = pub1.meta
    table.insert(r2.steps, step("ACCEPT", 11)); table.insert(r2.steps, step("TURNIN", 11))
    local pub2 = assert(SP.Publish(r2, 2000))
    eq(pub2.meta.revision, 2)
    -- The library's entry for each text: what the website's build writes.
    local e1 = assert(CG.CatalogEntry(pub1.text))
    eq(e1.id, "comm_route"); eq(e1.revision, 1); eq(e1.hash, pub1.meta.hash)
    local e2 = assert(CG.CatalogEntry(pub2.text))
    eq(e2.revision, 2)
    eq(select(1, CG.CatalogEntry(assert(E:ExportGuideToString(r)))), nil, "an unpublished text has no entry")
    -- A text changed after publishing has no entry either.
    local tampered = E:ParseGuideString(pub2.text)
    tampered.steps[1].note = "Changed by someone"
    local tamperedText = assert(E:ExportGuideToString(tampered))
    local none, why = CG.CatalogEntry(tamperedText)
    eq(none, nil); assert(why:find("changed after it was published", 1, true), why)
    -- The library lists revision 1 and 2 (and some broken entries, left out).
    E.CommunityLibrary = { e1, e2, { id = "comm_route", revision = 0 / 0, hash = e1.hash }, { id = "x", revision = 1.5, hash = e1.hash },
        { id = "y", revision = 1, hash = "nonsense" }, { id = "comm_route", revision = 1, hash = e2.hash } }
    eq(CG.Count(), 2, "only good entries, and one per id and revision")
    -- A player who has revision 1 (imported from the text).
    AetherGuideDB.importedGuides.comm_route = nil
    E:UnregisterGuide("comm_route")
    SP.Store().published = nil
    local ok, res = E:ImportGuideString(pub1.text, true)
    assert(ok, tostring(res))
    local st = CG.Status(E:GetGuide("comm_route"))
    eq(st.revision, 1); assert(st.reviewed, "reviewed: its content is the library's"); eq(st.newer, true)
    local rev1Text = AetherGuideDB.importedGuides.comm_route
    -- The changed copy of revision 2 is refused, even when asked.
    local okT, whyT = CG.Update(tamperedText, true)
    eq(okT, false); assert(whyT:find("changed after it was published", 1, true), whyT)
    eq(AetherGuideDB.importedGuides.comm_route, rev1Text)
    -- A copy that claims revision 2 with other content than the library's, re-published by someone: refused.
    local other = E:ParseGuideString(pub2.text)
    other.steps[1].note = "Someone else's"
    other.publish.hash = SP.ContentHash(other)
    local okO, whyO = CG.Update(assert(E:ExportGuideToString(other)))
    eq(okO, false); assert(whyO:find("library has revision 2", 1, true), whyO)
    -- The real revision 2: imported by revision, then taken back.
    local okU, g2 = CG.Update(pub2.text)
    assert(okU, tostring(g2))
    eq(#E:GetGuide("comm_route").steps, 4)
    eq(CG.Status(E:GetGuide("comm_route")).revision, 2)
    assert(CG.Status(E:GetGuide("comm_route")).reviewed)
    CG:Command("update", "undo")
    assert(said[#said]:find("back as it was before the update", 1, true), said[#said])
    eq(AetherGuideDB.importedGuides.comm_route, rev1Text, "revision 1 is back")
    eq(#E:GetGuide("comm_route").steps, 2)
    local okR, whyR = CG.Rollback()
    eq(okR, false); assert(whyR:find("no update to take back", 1, true))
    -- An update you changed since isn't rolled back over your change.
    assert(CG.Update(pub2.text))
    local mine = E:CopyRouteData(E:GetGuide("comm_route"))
    mine.title = "My own title"
    assert(SP.SaveOwn(mine))
    eq(select(1, CG.Rollback()), false)
    eq(E:GetGuide("comm_route").title, "My own title")
    E.CommunityLibrary = {}
end)

H.done()
