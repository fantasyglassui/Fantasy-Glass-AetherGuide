-- 8.0 phase 15, the content tools: the studio workbench and the source view
-- (StudioWorkbench.lua, 8147 and 8148) and community routes (CommunityGuides.lua,
-- 8149): reviewed only by content, revisions compared on import, updates.
-- Run from the repo root: lua5.1 tests/community_guides_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua", "GuideQuality.lua",
    "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua", "DataLayer.lua",
    "CommunityLibrary.lua", "CommunityGuides.lua", "StudioWorkbench.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local SP, CG, WB = E.StudioPro, E.CommunityGuides, E.StudioWorkbench
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide 8.0 content tools: workbench, sources, community routes")

E.GuideQuestReference = { [10] = "5|A|", [11] = "6|A|10" }
E.QuestTitle = function(_, q) return ({ [10] = "First", [11] = "Second" })[tonumber(q)] end
C_Map.GetMapInfo = function(m) if m == 1429 then return { name = "Elwynn Forest" } end end

local said = {}
local say = SP.Say
SP.Say = function(t) said[#said + 1] = t end
local function heard(word)
    for _, t in ipairs(said) do if tostring(t):find(word, 1, true) then return true end end
    return false
end

local function step(action, q, extra)
    local s = { action = action, questId = q or 0, zoneMapId = 1429, x = 10, y = 10 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function route(id, steps, extra)
    local g = { id = id, title = id, category = "My Routes", faction = "Alliance", minLevel = 5, maxLevel = 10, steps = steps }
    for k, v in pairs(extra or {}) do g[k] = v end
    return g
end
local function own(g)
    AetherGuideDB.importedGuides = AetherGuideDB.importedGuides or {}
    local text = assert(E:ExportGuideToString(g))
    if E:GetGuide(g.id) then E:UnregisterGuide(g.id) end
    AetherGuideDB.importedGuides[g.id] = text
    assert(E:RegisterGuide(assert(E:ParseGuideString(text))))
    return E:GetGuide(g.id)
end
local function forget(id)
    if E:GetGuide(id) then E:UnregisterGuide(id) end
    AetherGuideDB.importedGuides[id] = nil
end
-- A published text of a route, revision n.
local function published(id, note, n)
    SP.Store().published = {}
    local g = route(id, { step("ACCEPT", 10, { note = note }), step("TURNIN", 10) })
    g.publish = n and n > 1 and { revision = n - 1 } or nil
    local r = assert(SP.Publish(g, 1000 + (n or 1)))
    return r.text, r
end

---------------------------------------------------------------------------
-- The same content check as the website's build script
---------------------------------------------------------------------------
test("the fixture's content check is the one the website's build script works out", function()
    local f = assert(io.open("tests/fixtures/community_route.txt", "rb"))
    local raw = f:read("*l"); local want = f:read("*l"); f:close()
    local g = assert(E:ParseGuideString(raw))
    eq(SP.ContentHash(g), want, "same as site-src/community/build.py (tests/community_build_test.py)")
    eq(g.publish.revision, 2, "the text carries its revision")
end)

---------------------------------------------------------------------------
-- 8149 Community routes
---------------------------------------------------------------------------
test("an empty library: nothing is reviewed and nothing is newer", function()
    E.CommunityLibrary = {}
    local text = published("c_empty", "hello", 1)
    local st = CG.Status(assert(E:ParseGuideString(text)), text)
    eq(st.revision, 1); eq(st.listed, nil); eq(st.reviewed, nil); eq(st.newer, nil)
    eq(CG.Count(), 0)
end)

test("reviewed only when the content matches a listed revision; a hand-written mark means nothing", function()
    local text, r = published("c_rev", "good", 1)
    local g = assert(E:ParseGuideString(text))
    E.CommunityLibrary = { { id = "c_rev", revision = 1, hash = SP.ContentHash(g), title = "c_rev", author = "", reviewed = "2026-12-01" } }
    local st = CG.Status(g, text)
    assert(st.reviewed, "reviewed"); eq(st.newer, false)
    -- The same id and revision with other steps is not the reviewed route.
    local fake = E:CopyRouteData(g)
    fake.steps[1].note = "changed"
    fake.publish.reviewed = true
    local ftext = assert(E:ExportGuideToString(fake))
    local fst = CG.Status(assert(E:ParseGuideString(ftext)), ftext)
    eq(fst.reviewed, nil, "changed content isn't reviewed"); eq(fst.listed, true)
    -- Not published: no revision, never reviewed.
    local plain = route("c_rev", { step("ACCEPT", 10, { note = "good" }), step("TURNIN", 10) })
    eq(CG.Status(plain).reviewed, nil)
    -- Bad library entries are skipped.
    E.CommunityLibrary = { { id = "c_rev" }, "junk", { id = "c_rev", revision = 1, hash = SP.ContentHash(g) } }
    assert(CG.Status(g, text).reviewed, "the good entry still counts"); eq(CG.Count(), 1)
    eq(CG.Status(nil), nil); eq(CG.Status({}), nil)
end)

test("a newer revision in the library is noticed, on the home page too", function()
    local text1 = published("c_upd", "one", 1)
    local g1 = own(assert(E:ParseGuideString(text1)))
    AetherGuideDB.importedGuides.c_upd = text1
    local text3 = published("c_upd", "three", 3)
    local g3 = assert(E:ParseGuideString(text3))
    E.CommunityLibrary = { { id = "c_upd", revision = 3, hash = SP.ContentHash(g3), title = "c_upd", author = "", reviewed = "2026-12-01" } }
    local st = CG.Status(g1)
    eq(st.newer, true); eq(st.latest.revision, 3); eq(st.reviewed, nil)
    local items = CG.Items()
    eq(#items, 1, "one home item"); assert(items[1].text:find("c_upd", 1, true))
    local lines = table.concat(CG.Lines(), "\n")
    assert(lines:find("revision 3 in the library", 1, true), lines)
    assert(table.concat(SP.PublishLines(g1), "\n"):find("Revision 3 is in the community library", 1, true), "route summary")
    forget("c_upd")
end)

test("importing a route you have compares revisions; update swaps in the newer one and keeps the old as a version", function()
    E.CommunityLibrary = {}
    local text1 = published("c_imp", "one", 1)
    local ok = E:ImportGuideString(text1, true)
    eq(ok, true, "first import")
    local text2 = published("c_imp", "two", 2)
    eq(CG.Compare(text2).relation, "newer")
    local ok2, why = E:ImportGuideString(text2, true)
    eq(ok2, false); assert(why:find("revision 1", 1, true) and why:find("revision 2", 1, true), why)
    eq(CG.pending, text2, "kept for update")
    -- The same text again, or an older one.
    local _, same = E:ImportGuideString(text1, true)
    assert(same:find("already", 1, true), same)
    eq(CG.Compare(text1).relation, "same")
    CG.pending = text2
    said = {}
    CG:Command("update", "")
    assert(heard("is updated"), table.concat(said, "|"))
    eq(E:GetGuide("c_imp").steps[1].note, "two", "the new revision is loaded")
    eq(CG.pending, nil)
    assert(#E.GuideStudio:Versions("c_imp") >= 1, "the old copy is a saved version")
    -- Now the older text is refused unless asked.
    local back, why2 = CG.Update(text1)
    eq(back, false); assert(why2:find("newer", 1, true), why2)
    assert(CG.Update(text1, true), "anyway")
    eq(E:GetGuide("c_imp").steps[1].note, "one")
    -- Nothing pending: the player is told how.
    said = {}
    CG:Command("update", "")
    assert(heard("/ag import"), "explains")
    forget("c_imp")
end)

test("a route that isn't yours, or isn't there, is never replaced", function()
    local text = published("c_pack", "x", 2)
    eq(select(2, CG.Update(text)):find("import it", 1, true) ~= nil, true, "not there")
    local packRoute = assert(E:ParseGuideString(text))
    packRoute.pack = "SomePack"
    assert(E:RegisterGuide(packRoute))
    eq(CG.ImportNote(text), nil, "not your route: the usual message")
    local ok, why = CG.Update(text)
    eq(ok, false); assert(why:find("Only routes you", 1, true), why)
    E:UnregisterGuide("c_pack")
    eq(CG.Update("not a route"), false, "bad text")
    eq(CG.Compare("AG2:00000000:x"), nil, "bad text")
end)

test("a reviewed route says so when imported", function()
    local text = published("c_say", "nice", 1)
    E.CommunityLibrary = { { id = "c_say", revision = 1, hash = SP.ContentHash(assert(E:ParseGuideString(text))) } }
    said = {}
    assert(E:ImportGuideString(text, true))
    assert(heard("reviewed"), table.concat(said, "|"))
    local g = E:GetGuide("c_say")
    assert(CG.Status(g).reviewed, "the loaded copy is checked from its saved text")
    forget("c_say")
    E.CommunityLibrary = {}
end)

---------------------------------------------------------------------------
-- 8147 Workbench
---------------------------------------------------------------------------
test("the workbench brings the studio's checks together for a route", function()
    E:RegisterGuideCheck("wb_test", function(guide)
        return { { idx = 1, severity = 2, text = "A test warning." } }
    end, { label = "test" })
    local g = own(route("c_wb", { step("ACCEPT", 10), step("TURNIN", 10) }))
    local lines, r = WB.Lines(g)
    local text = table.concat(lines, "\n")
    eq(r.steps, 2); eq(r.bySeverity[2], 1, "one warning"); assert(r.score < 100, "scored")
    assert(text:find("Quality score", 1, true), text)
    assert(text:find("A test warning.", 1, true), "findings listed")
    assert(text:find("Not published yet.", 1, true), text)
    assert(text:find("Route check", 1, true), text)
    assert(text:find("your route", 1, true), text)
    -- Published and reviewed.
    local res = assert(SP.Publish(g, 5000))
    assert(SP.SaveOwn(res.guide))
    local g2 = E:GetGuide("c_wb")
    E.CommunityLibrary = { { id = "c_wb", revision = res.meta.revision, hash = SP.ContentHash(res.guide) } }
    local t2 = table.concat(WB.Lines(g2), "\n")
    assert(t2:find("Published revision 1.", 1, true), t2)
    assert(t2:find("Reviewed for the community library.", 1, true), t2)
    E.CommunityLibrary = {}
    forget("c_wb")
end)

test("the workbench copes with a broken check and an empty route", function()
    E:RegisterGuideCheck("wb_broken", function() error("boom") end)
    local lines = WB.Lines({ id = "x", title = "X", steps = {} })
    assert(#lines > 5, "still shown")
end)

---------------------------------------------------------------------------
-- 8148 Where a record came from
---------------------------------------------------------------------------
test("the source view lists each field with its source, trust and disagreements", function()
    E:RegisterEntitySource("wb_pack", { label = "Route pack", kinds = { quest = true }, trust = 0.9,
        get = function(_, id) if id == 77 then return { name = "Highland Hides", map = 1437, x = 47.8, y = 56.2, level = 24 } end end })
    E:RegisterEntitySource("wb_seen", { kinds = { quest = true }, trust = 0.5,
        get = function(_, id) if id == 77 then return { x = 60, y = 56.0 } end end })
    E:ForgetEntities()
    local lines, rec = WB.SourceLines("quest", "77")
    local text = table.concat(lines, "\n")
    assert(text:find("Highland Hides", 1, true), text)
    assert(text:find("x: 47.8, from Route pack (trusted 90%)", 1, true), text)
    assert(text:find("also wb_seen: 60", 1, true), "the other source")
    assert(text:find("(sources disagree)", 1, true), "x disagrees")
    assert(text:find(E:ConfidenceLabel(rec.confidence), 1, true), "confidence words")
    eq(WB.SourceLines("quest", "78"), nil, "unknown record")
    eq(WB.SourceLines("bogus", "1"), nil, "unknown kind")
    eq(WB.SourceLines("quest", ""), nil, "no id")
    eq(select(2, WB.SourceLines("q", "77")).name, "Highland Hides", "short kind word")
end)

test("the /ag studio words run without errors and the old ones still work", function()
    own(route("c_cmd", { step("ACCEPT", 10) }))
    for _, cmd in ipairs({ "workbench c_cmd", "bench", "source quest 77", "source", "source npc x", "community",
        "update", "refs c_cmd", "" }) do
        local ok, err = pcall(SP.Command, SP, cmd)
        assert(ok, cmd .. ": " .. tostring(err))
    end
    local help = table.concat(SP.HELP, "\n")
    assert(help:find("workbench", 1, true) and help:find("community", 1, true) and help:find("source", 1, true))
    forget("c_cmd")
end)

SP.Say = say
H.done()
