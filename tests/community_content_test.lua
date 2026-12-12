-- 9.0 work order 32 (community content and support), CommunityContent.lua with
-- ReleaseHelp.lua, StudioPublish.lua, CommunityGuides.lua, Changes.lua, UI.lua:
--   9291 compatibility labels   9292 attribution and sharing terms
--   9293 quarantine preview     9294 review rubric
--   9295 revision history       9296 feedback form
--   9297 known issues           9298 minimal support bundle
--   9299 own ids for community routes   9300 migration help cards
-- Run from the repo root: lua5.1 tests/community_content_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function find(text, part) assert(tostring(text):find(part, 1, true), ("expected %q in:\n%s"):format(part, tostring(text))) end
local function notFind(text, part) assert(not tostring(text):find(part, 1, true), ("did not expect %q in:\n%s"):format(part, tostring(text))) end
print("9.0 community content and support (9291-9300)")

local side = "Alliance"
local buildNo = "70000"
function UnitLevel() return 20 end
function UnitClass() return "Warrior", "WARRIOR" end
function UnitRace() return "Human", "Human" end
function UnitFactionGroup() return side end
function UnitName(u) if u == "player" then return "Arthasina" elseif u == "party1" then return "Brannoc" end end
function UnitIsPlayer() return true end
function GetRealmName() return "Shadowmoon" end
function GetGuildInfo() return "Knights of Ash" end
function GetBuildInfo() return "1.16.1", buildNo, "Dec 1 2026", 16001 end
UI.login()
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local CC, CG, SP = E.CommunityContent, E.CommunityGuides, E.StudioPro
assert(CC, "CommunityContent loaded")
E.QuestTitle = function(_, q) return ({ [10] = "First", [11] = "Second" })[tonumber(q)] end

local said = {}
SP.Say = function(t) said[#said + 1] = tostring(t) end
local out = AetherGuide.Out
AetherGuide.Out = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end; said[#said + 1] = table.concat(t, " ") end
local copied = {}
E.OpenCopyText = function(title, text) copied[#copied + 1] = { title = title, text = text } end
local function Said() return table.concat(said, "\n") end

local function step(action, q, extra)
    local s = { action = action, questId = q or 0, zoneMapId = 1429, x = 10, y = 10 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function route(id, note, extra)
    local g = { id = id, title = id, category = "My Routes", faction = "Alliance", minLevel = 5, maxLevel = 10,
        steps = { step("ACCEPT", 10, { note = note or "go" }), step("TURNIN", 10) } }
    for k, v in pairs(extra or {}) do g[k] = v end
    return g
end
-- A published text of a route, as author `who`.
local function publishAs(who, g, now)
    SP.Store().author = who
    SP.Store().published = {}
    local r = assert(SP.Publish(g, now or 1000))
    return r.text, r
end
local function forget(id)
    if E:GetGuide(id) then E:UnregisterGuide(id) end
    if AetherGuideDB.importedGuides then AetherGuideDB.importedGuides[id] = nil end
end
local function clearStore() local s = SP.Store(); s.credit, s.sharing, s.terms = nil, nil, nil end

---------------------------------------------------------------------------
-- 9291 Compatibility labels
---------------------------------------------------------------------------
test("9291 a published route declares its game build, side and the AetherGuide it needs", function()
    local text = publishAs("Zoe", route("cc_compat"))
    local g = assert(E:ParseGuideString(text))
    eq(g.publish.compat.build, "1.16.1.70000", "the game build it was made on")
    eq(g.publish.compat.interface, 16001)
    eq(g.publish.compat.needs, E.ENGINE_VERSION, "the AetherGuide it needs")
    eq(g.publish.compat.faction, "Alliance")
    eq(SP.ContentHash(g), g.publish.hash, "the labels are publishing details: the content check is unchanged")
end)

test("9291 each label is shown against yours", function()
    local g = assert(E:ParseGuideString((publishAs("Zoe", route("cc_compat2")))))
    local rows = CC.CompatRows(g)
    eq(rows[1].fits, true, "same build"); eq(rows[2].fits, true, "your side"); eq(rows[3].fits, true, "new enough")
    buildNo, side = "71234", "Horde"
    rows = CC.CompatRows(g)
    eq(rows[1].fits, false); find(rows[1].text, "yours is 1.16.1.71234")
    eq(rows[2].fits, false); find(rows[2].text, "you play Horde")
    buildNo, side = "70000", "Alliance"
    g.publish.compat.needs = E.ENGINE_VERSION + 100
    rows = CC.CompatRows(g)
    eq(rows[3].fits, false); find(rows[3].text, "Update AetherGuide first")
    -- An old text that says nothing: said so, not guessed.
    local bare = route("cc_bare")
    rows = CC.CompatRows(bare)
    eq(rows[1].fits, nil); find(rows[1].text, "doesn't say which game build")
    eq(rows[3].fits, nil)
    -- Untrusted values are checked.
    g.publish.compat = { build = "|cffff0000x|r", needs = 0 / 0 }
    g.publish.engine = nil
    rows = CC.CompatRows(g)
    notFind(rows[1].text, "|"); eq(rows[3].fits, nil, "NaN is no version")
end)

test("9291 the import shows the labels before the route is imported", function()
    local text = publishAs("Zoe", route("cc_compat_import"))
    forget("cc_compat_import")
    said = {}
    local registeredWhenLabelled
    local out0 = AetherGuide.Out
    AetherGuide.Out = function(t)
        if registeredWhenLabelled == nil and tostring(t):find("Made on game build", 1, true) then registeredWhenLabelled = E:GetGuide("cc_compat_import") ~= nil end
        out0(t)
    end
    assert(E:ImportGuideString(text, true))
    AetherGuide.Out = out0
    eq(registeredWhenLabelled, false, "labelled before it was registered")
    find(Said(), "For Alliance.")
    find(Said(), "Needs AetherGuide")
    forget("cc_compat_import")
end)

---------------------------------------------------------------------------
-- 9292 Attribution and sharing terms
---------------------------------------------------------------------------
test("9292 your credit, sharing and terms go with what you publish, and the card shows them", function()
    clearStore()
    assert(CC:Command("credit Thanks to the Goldshire guild"))
    assert(CC:Command("sharing credit"))
    assert(CC:Command("terms Share it freely, keep my name on it"))
    local g = assert(E:ParseGuideString((publishAs("Zoe", route("cc_attr")))))
    eq(g.publish.attribution.credit, "Thanks to the Goldshire guild")
    eq(g.publish.attribution.sharing, "credit")
    local card = table.concat(CC.LicenceLines(g), "\n")
    find(card, "By Zoe."); find(card, "Credits: Thanks to the Goldshire guild")
    find(card, "naming its author"); find(card, "Terms: Share it freely")
    clearStore()
end)

test("9292 attribution survives export and import, and the next author keeps the earlier ones", function()
    clearStore()
    SP.Store().sharing, SP.Store().terms = "ask", "Ask me on Discord"
    local text = publishAs("Zoe", route("cc_chain"))
    clearStore()
    forget("cc_chain")
    assert(E:ImportGuideString(text, true))
    -- Exported again from the loaded copy (share text and Lua): still there.
    local again = assert(E:ParseGuideString(assert(E:ExportGuideToString(E:GetGuide("cc_chain")))))
    eq(again.publish.attribution.sharing, "ask"); eq(again.publish.author, "Zoe")
    find(assert(E:ExportGuideToLua(E:GetGuide("cc_chain"))), "Ask me on Discord")
    -- Max publishes his changed copy: Zoe goes first in the line of authors,
    -- and her wish is a warning (it doesn't stop him).
    local mine = E:GetGuide("cc_chain")
    mine.steps[1].note = "Max's way"
    SP.Store().sharing = "free"
    local maxText, res = publishAs("Max", mine, 2000)
    local found = false
    for _, w in ipairs(res.warnings) do if w:find("Zoe asks to be asked", 1, true) then found = true end end
    assert(found, "Zoe's wish is a warning")
    local m = assert(E:ParseGuideString(maxText))
    eq(m.publish.author, "Max"); eq(m.publish.attribution.sharing, "free")
    eq(m.publish.attribution.upstream[1].author, "Zoe"); eq(m.publish.attribution.upstream[1].terms, "Ask me on Discord")
    -- Ann shares Max's on: both earlier authors stay named.
    clearStore()
    local annText = publishAs("Ann", m, 3000)
    local a = assert(E:ParseGuideString(annText))
    eq(#a.publish.attribution.upstream, 2)
    eq(a.publish.attribution.upstream[1].author, "Zoe"); eq(a.publish.attribution.upstream[2].author, "Max")
    find(table.concat(CC.LicenceLines(a), "\n"), "Based on cc_chain by Zoe.")
    forget("cc_chain")
end)

---------------------------------------------------------------------------
-- 9293 Quarantine preview
---------------------------------------------------------------------------
test("9293 the preview inspects a text without importing, saving or running anything", function()
    local ran = 0
    local saved = { loadstring = loadstring, load = load, RunScript = RunScript, dofile = dofile }
    loadstring = function() ran = ran + 1 end; load = loadstring; RunScript = loadstring; dofile = loadstring
    local g = route("cc_quarantine", "/run SendChatMessage('x') then |Hitem:6948|h[Hearthstone]|h")
    g.steps[2].note = "AetherGuide:RegisterGuide(function() end)"
    local text = assert(E:ExportGuideToString(g))
    local before = 0; for _ in pairs(E:GetAllGuides()) do before = before + 1 end
    local importedBefore = AetherGuideDB.importedGuides and AetherGuideDB.importedGuides.cc_quarantine
    local r = CC.Inspect(text)
    local code = CC.Inspect('AetherGuide:RegisterGuide({ id = "x", steps = {} })')
    local fn = CC.Inspect("return { id = 'x' }")
    assert(CC:Command("preview " .. text))
    loadstring, load, RunScript, dofile = saved.loadstring, saved.load, saved.RunScript, saved.dofile
    eq(ran, 0, "nothing was compiled or run")
    eq(r.kind, "route"); eq(r.steps, 2)
    local after = 0; for _ in pairs(E:GetAllGuides()) do after = after + 1 end
    eq(after, before, "nothing registered"); eq(E:GetGuide("cc_quarantine"), nil)
    eq(AetherGuideDB.importedGuides and AetherGuideDB.importedGuides.cc_quarantine, importedBefore, "nothing saved")
    local kinds = {}
    for _, f in ipairs(r.findings) do kinds[f.kind] = (kinds[f.kind] or 0) + 1 end
    assert((kinds.code or 0) >= 2, "both code-like notes are flagged")
    eq(code.kind, "code"); eq(fn.kind, "code")
    find(table.concat(CC.InspectLines(code), "\n"), "never runs code")
    local lines = table.concat(CC.InspectLines(r), "\n")
    find(lines, "Preview only"); find(lines, "Compatibility"); find(lines, "Author and sharing"); find(lines, "Format: 0 errors")
    notFind(lines, "|H")
    eq(CC.Inspect("hello").kind, "other")
    eq(CC.Inspect("AG2:00000000:m0:").kind, "broken")
end)

---------------------------------------------------------------------------
-- 9294 Review rubric
---------------------------------------------------------------------------
test("9294 structure, meaning, evidence and play-through are reviewed and kept apart", function()
    AetherGuideDB.communityReviews = nil
    local g = route("cc_rubric")
    local text = assert(E:ExportGuideToString(g))
    AetherGuideDB.importedGuides = AetherGuideDB.importedGuides or {}
    AetherGuideDB.importedGuides.cc_rubric = text
    assert(E:RegisterGuide(assert(E:ParseGuideString(text))))
    local live = E:GetGuide("cc_rubric")
    for _, dim in ipairs(CC.DIMENSIONS) do assert(#CC.AutoCheck(live, dim).lines > 0, dim .. " has its own checks") end
    find(CC.AutoCheck(live, "structural").lines[1], "Format:")
    find(CC.AutoCheck(live, "gameplay").lines[1], "play-through")
    assert(CC.Record(live, "structural", "pass", "reads fine", 10))
    assert(CC.Record(live, "gameplay", "fail", "step 2 is in the wrong town", 11))
    local rec = assert(CC.Review(live))
    eq(rec.parts.structural.verdict, "pass"); eq(rec.parts.gameplay.verdict, "fail")
    eq(rec.parts.semantic, nil, "not reviewed is not passed"); eq(rec.parts.evidence, nil)
    local card = table.concat(CC.RubricLines(live), "\n")
    find(card, "Structure: passed (reads fine)"); find(card, "Play-through: failed"); find(card, "Meaning: not reviewed")
    assert(not CC.Record(live, "looks", "pass"), "only the four parts")
    assert(not CC.Record(live, "evidence", "maybe"), "pass or fail")
    -- The route changes: the verdicts no longer count.
    local changed = route("cc_rubric", "another way")
    AetherGuideDB.importedGuides.cc_rubric = assert(E:ExportGuideToString(changed))
    local now, stale = CC.Review(live)
    eq(now, nil); assert(stale, "the old verdicts are kept but stale")
    find(table.concat(CC.RubricLines(live), "\n"), "changed since your last review")
    -- Capped.
    for i = 1, CC.MAX_REVIEWS + 5 do
        local r = route("cc_cap" .. i)
        CC.Record(r, "structural", "pass", nil, 100 + i)
    end
    local n = 0; for _ in pairs(AetherGuideDB.communityReviews) do n = n + 1 end
    assert(n <= CC.MAX_REVIEWS, "at most MAX_REVIEWS routes kept, got " .. n)
    assert(CC:Command("rubric clear"))
    eq(AetherGuideDB.communityReviews, nil, "clearable")
    forget("cc_rubric")
end)

---------------------------------------------------------------------------
-- 9295 Revision history and rollback
---------------------------------------------------------------------------
test("9295 the library's revisions are listed and an earlier reviewed one can be put back", function()
    forget("cc_hist")
    local t1 = publishAs("Zoe", route("cc_hist", "first way"), 1000)
    local g1 = assert(E:ParseGuideString(t1))
    local r2 = route("cc_hist", "second way"); r2.publish = g1.publish
    SP.Store().published = {}
    SP.Store().author = "Zoe"
    local t2 = assert(SP.Publish(r2, 2000)).text
    local g2 = assert(E:ParseGuideString(t2))
    eq(g2.publish.revision, 2)
    E.CommunityLibrary = {
        { id = "cc_hist", revision = 1, hash = g1.publish.hash, title = "cc_hist", author = "Zoe", reviewed = "2026-11-01" },
        { id = "cc_hist", revision = 2, hash = g2.publish.hash, title = "cc_hist", author = "Zoe", reviewed = "2026-12-01" },
    }
    -- You had revision 1, then took revision 2 (revision 1 is kept in /ag versions).
    assert(E:ImportGuideString(t1, true))
    assert(SP.SaveOwn(g2))
    local live = E:GetGuide("cc_hist")
    local rows = CC.HistoryRows(live)
    eq(#rows, 2)
    eq(rows[2].current, true, "revision 2 is yours"); eq(rows[1].current, false)
    assert(rows[1].kept, "revision 1 can be put back")
    eq(rows[1].reviewed, "2026-11-01")
    local lines = table.concat(CC.HistoryLines(live), "\n")
    find(lines, "revision 1, by Zoe, reviewed 2026-11-01, can be put back"); find(lines, "yours now")
    local ok, why = CC.Rollback(live, 3)
    eq(ok, false); find(why, "no revision 3")
    ok, why = CC.Rollback(live, 2)
    eq(ok, false); find(why, "already")
    ok = CC.Rollback(live, 1)
    eq(ok, true)
    eq(E:GetGuide("cc_hist").steps[1].note, "first way", "revision 1 is back")
    eq(CG.Status(E:GetGuide("cc_hist")).reviewed.revision, 1, "and it is the reviewed revision 1")
    E.CommunityLibrary = {}
    forget("cc_hist")
end)

---------------------------------------------------------------------------
-- 9296 Feedback form
---------------------------------------------------------------------------
test("9296 the feedback form is structured and sanitized", function()
    local g = route("cc_feedback")
    assert(E:RegisterGuide(g))
    AetherGuideDB.stepFeedback = { { kind = "bad", guide = "cc_feedback", step = 2, note = "Arthasina got lost with Brannoc", at = 1 },
        { kind = "great", guide = "cc_feedback", step = 1, at = 2 }, { kind = "bad", guide = "other", step = 1, note = "elsewhere", at = 3 } }
    local SR = E.StepReport
    local list = SR.List()
    list[#list + 1] = { guide = "cc_feedback", step = 2, reason = "wrong", note = "[Brannoc] whispers: meet me in Shadowmoon", at = 5 }
    local text = CC.FeedbackText(E:GetGuide("cc_feedback"))
    find(text, "AetherGuide guide feedback v1")
    find(text, "route=cc_feedback revision=- content=data:")
    find(text, "ratings: great=1 bad=1")
    find(text, "step 2 bad: <you> got lost with <player>")
    find(text, "AGR1 guide=cc_feedback")
    find(text, "What worked:"); find(text, CC.WEBSITE)
    notFind(text, "Arthasina"); notFind(text, "Brannoc"); notFind(text, "Shadowmoon"); notFind(text, "elsewhere")
    -- /ag report feedback gives it to copy.
    copied = {}
    local active = E.GetActiveGuide
    E.GetActiveGuide = function() return E:GetGuide("cc_feedback") end
    E.GuideReliability:Slash("feedback", "")
    E.GetActiveGuide = active
    eq(copied[1] and copied[1].title, "Guide feedback to send")
    E:UnregisterGuide("cc_feedback")
end)

---------------------------------------------------------------------------
-- 9297 Known issues
---------------------------------------------------------------------------
test("9297 the shipped list is valid and versioned, and only what applies is shown", function()
    local ki = E.KnownIssues
    assert(type(ki.list) == "number" and CC.VersionNumber(ki.release), "a versioned list")
    for _, e in ipairs(ki.issues) do assert(CC.ValidIssue(e), "valid: " .. tostring(e.id)) end
    local saved = ki.issues
    ki.issues = {
        { id = "a", title = "A", since = "8.0.0", workaround = { "do a" } },
        { id = "b", title = "B", since = "8.0.0", fixed = "9.0.0", workaround = { "do b" } },
        { id = "c", title = "C", since = "9.1.0", workaround = { "do c" } },
        { id = "d", title = "D", since = "8.0.0", capability = "combatLog", when = "missing", workaround = { "do d" } },
        { id = "e", title = "E", since = "8.0.0", builds = { "%-test" }, workaround = { "do e" } },
        { id = "bad", title = "no workaround", since = "8.0.0" },
        { id = "bad2", title = "X", since = "soon", workaround = { "x" } },
    }
    local function ids(list) local t = {}; for _, e in ipairs(list) do t[#t + 1] = e.id end; return table.concat(t, ",") end
    eq(ids(CC.IssuesFor({ engine = 80500, build = "8.5.0", can = function() return true end })), "a,b")
    eq(ids(CC.IssuesFor({ engine = 90000, build = "9.0.0-test2", can = function() return false end })), "a,d,e")
    eq(ids(CC.IssuesFor({ engine = 91000, build = "9.1.0", can = function() return true end })), "a,c")
    local lines = table.concat(CC.IssueLines(CC.IssuesFor({ engine = 90000, build = "9.0.0", can = function() return false end })), "\n")
    find(lines, "- D"); find(lines, "do d")
    ki.issues = saved
    copied = {}
    assert(CC:ChangesCommand("issues"))
    eq(copied[1].title, "Known issues")
    -- /ag changes issues goes there through the changes command.
    copied = {}
    SlashCmdList.AETHERGUIDE("changes issues")
    eq(copied[1] and copied[1].title, "Known issues")
end)

---------------------------------------------------------------------------
-- 9298 Minimal support bundle
---------------------------------------------------------------------------
test("9298 the minimal bundle holds versions, capabilities and only the errors you pick", function()
    E.errorLog = { { where = "tracker", msg = "Arthasina's frame was nil", count = 3 }, { where = "map", msg = "bad pin", count = 1 } }
    local choices = CC.ErrorChoices()
    assert(#choices >= 2)
    local text = CC.MinimalBundle({ [1] = true }, choices)
    find(text, "AetherGuide support bundle (minimal)")
    find(text, "AetherGuide " .. E.PRODUCT_VERSION); find(text, "Game 1.16.1.70000 (interface 16001)")
    find(text, "Capabilities: "); find(text, "Known issues: ")
    find(text, "Errors (1 of " .. #choices .. "):")
    find(text, "<you>'s frame was nil"); notFind(text, "bad pin")
    notFind(text, "Arthasina"); notFind(text, "Where:"); notFind(text, "Guide:"); notFind(text, "Character:")
    -- The preview comes first, then the copy.
    copied = {}
    SlashCmdList.AETHERGUIDE("bug minimal 2")
    eq(copied[1].title, "What a minimal support bundle sends")
    find(copied[1].text, "Nothing leaves your computer"); find(copied[1].text, "#2 x1 [map] bad pin")
    find(copied[1].text, "Errors not in it"); find(copied[1].text, "#1 x3 [tracker] <you>'s frame was nil")
    SlashCmdList.AETHERGUIDE("bug minimal copy")
    eq(copied[2].title, "Support bundle (minimal)")
    find(copied[2].text, "bad pin"); notFind(copied[2].text, "frame was nil")
    E.errorLog = {}
end)

---------------------------------------------------------------------------
-- 9299 Own ids for community routes
---------------------------------------------------------------------------
test("9299 a shared route with an official guide's id is kept apart under its own id", function()
    assert(E:RegisterGuide(route("cc_official", "the official way")))
    local text = publishAs("Zoë the Wanderer", route("cc_official", "a player's way"))
    local h = assert(E:ParseGuideString(text)).publish.hash
    E.CommunityLibrary = { { id = "cc_official", revision = 1, hash = h, title = "cc_official", author = "Zoe", reviewed = "2026-12-01" } }
    said = {}
    local ok, res = E:ImportGuideString(text, true)
    assert(ok, tostring(res))
    eq(res.id, "community:zo-the-wanderer:cc_official")
    eq(E:GetGuide("cc_official").steps[1].note, "the official way", "the official guide is untouched")
    eq(E:GetGuide(res.id).steps[1].note, "a player's way")
    find(Said(), "kept apart as community:zo-the-wanderer:cc_official")
    -- Still the shared text: the library knows it by its first id.
    local st = CG.Status(E:GetGuide(res.id))
    assert(st and st.reviewed, "still reviewed under its own id")
    eq(SP.ContentHash(assert(E:ParseGuideString(AetherGuideDB.importedGuides[res.id]))), h, "its saved text checks as the shared one")
    -- It comes back the same way after a reload (from its saved text).
    E:UnregisterGuide(res.id)
    assert(E:ImportGuideString(AetherGuideDB.importedGuides[res.id], false))
    eq(E:GetGuide(res.id).source.id, "cc_official")
    -- Publishing your copy: under its own id, based on the first.
    local p = assert(SP.Publish(E:GetGuide(res.id), 5000))
    eq(p.guide.id, res.id); eq(p.guide.source, nil); eq(p.meta.basedOn.id, "cc_official")
    E.CommunityLibrary = {}
    forget(res.id); E:UnregisterGuide("cc_official")
end)

test("9299 another author's route of the same id stays apart; your own author's is an update", function()
    forget("cc_mine")
    local zoe = publishAs("Zoe", route("cc_mine", "Zoe's way"))
    assert(E:ImportGuideString(zoe, true))
    local maxText = publishAs("Max", route("cc_mine", "Max's way"))
    local ok, res = E:ImportGuideString(maxText, true)
    assert(ok, tostring(res))
    eq(res.id, "community:max:cc_mine")
    eq(E:GetGuide("cc_mine").steps[1].note, "Zoe's way")
    -- Zoe's own next revision: the old update flow.
    local g1 = assert(E:ParseGuideString(zoe))
    local r2 = route("cc_mine", "Zoe's second way"); r2.publish = g1.publish
    SP.Store().published = {}; SP.Store().author = "Zoe"
    local zoe2 = assert(SP.Publish(r2, 2000)).text
    ok, res = E:ImportGuideString(zoe2, true)
    eq(ok, false); find(res, "/ag studio update")
    eq(CC.NamespaceFor(assert(E:ParseGuideString(zoe2))), nil)
    forget("cc_mine"); forget("community:max:cc_mine")
end)

---------------------------------------------------------------------------
-- 9300 Migration help cards
---------------------------------------------------------------------------
test("9300 the help cards for an update fit the release, the build and the client", function()
    for _, c in ipairs(E.MigrationCards) do assert(CC.ValidCard(c), "valid card " .. tostring(c.id)) end
    local saved = E.MigrationCards
    E.MigrationCards = {
        { id = "old", version = "8.5.0", title = "Old", changed = "o", steps = { "o1" } },
        { id = "new", version = "9.0.0", title = "New", changed = "n", steps = { "n1", "n2" } },
        { id = "later", version = "9.1.0", title = "Later", changed = "l", steps = { "l1" } },
        { id = "test", version = "9.0.0", builds = { "%-test" }, title = "Test", changed = "t", steps = { "t1" } },
        { id = "lack", version = "9.0.0", ifMissing = true, title = "Lack", changed = "x", steps = { "x1" } },
        { id = "bad", version = "9.0.0", title = "No steps", changed = "x", steps = {} },
    }
    local function ids(list) local t = {}; for _, c in ipairs(list) do t[#t + 1] = c.id end; return table.concat(t, ",") end
    local all = function() return true end
    eq(ids(CC.CardsFor("8.0.0", { engine = 90000, build = "9.0.0", can = all })), "old,new")
    eq(ids(CC.CardsFor("8.5.0", { engine = 90000, build = "9.0.0-test1", can = all })), "new,test")
    eq(ids(CC.CardsFor("8.5.0", { engine = 90000, build = "9.0.0", can = function(n) return n ~= "combatLog" end })), "new,lack")
    eq(ids(CC.CardsFor(nil, { engine = 90000, build = "9.0.0", can = all })), "new", "no earlier version: this release's")
    local lines = table.concat(CC.CardLines(CC.CardsFor("8.5.0", { engine = 90000, build = "9.0.0", can = all })), "\n")
    find(lines, "New (9.0.0)"); find(lines, "1. n1"); find(lines, "2. n2")
    -- After an update, a home row; none when nothing changed.
    local BB = E.BackFromBreak
    local engine = E.ENGINE_VERSION
    E.ENGINE_VERSION = 90000
    BB.fromVersion = "8.0.0"
    local items = CC.HomeItems()
    eq(#items, 1); find(items[1].text, "Updated from 8.0.0")
    copied = {}
    items[1].click()
    find(copied[1].text, "New (9.0.0)")
    BB.fromVersion = "9.0.0"
    eq(#CC.HomeItems(), 0)
    E.ENGINE_VERSION = engine
    BB.fromVersion = nil
    E.MigrationCards = saved
    copied = {}
    SlashCmdList.AETHERGUIDE("changes migrate 8.0.0")
    eq(copied[1] and copied[1].title, "What changed and how to put things right")
end)

test("9300 logging in remembers the version played before", function()
    AetherGuideCharDB.lastVersion = "7.0.0"
    E.BackFromBreak:OnLogin(100000)
    eq(E.BackFromBreak.fromVersion, "7.0.0")
    eq(AetherGuideCharDB.lastVersion, E.PRODUCT_VERSION)
end)

AetherGuide.Out = out
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
