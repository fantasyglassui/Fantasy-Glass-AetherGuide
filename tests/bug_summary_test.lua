-- 9.0 feature 8: a paste-friendly bug report (BugReport.lua). /ag bug keeps
-- its full report and puts a short summary (about ten lines) on top: the
-- versions and UI, the guide and step, where you are, your level, class and
-- faction, the last three errors with file:line, the last blocked action and
-- the taint mark. No character or realm names.
-- Run from the repo root: lua5.1 tests/bug_summary_test.lua
UnitName = function() return "Arthasina" end
GetRealmName = function() return "Shadowmoon" end
GetGuildInfo = function() return nil end
GetBuildInfo = function() return "1.15.8", "65000", "Dec 1 2026", 11508 end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Icons.lua", "StepReport.lua" })
function geterrorhandler() return function() end end
function seterrorhandler() end
local Engine = H.Engine
local function load(f) assert(loadfile(f))("AetherGuide", {}) end
load("ErrorCatch.lua")
Engine.Guidance = Engine.Guidance or { InCombat = function() return false end, ServerTime = function() return 100000 end, Say = function() end }
load("CombatSafety.lua")
load("Resilience.lua")
Engine.Dashboard = nil
local fullBefore = Engine.BuildBugReport
load("BugReport.lua")
local test, eq = H.test, H.eq
local BR, EC, CS = Engine.BugReport, Engine.ErrorCatch, Engine.CombatSafety
print("Paste-friendly bug report tests")

local function lines(s) local n = 0; for _ in (s .. "\n"):gmatch("(.-)\n") do n = n + 1 end; return n end

Engine.DescribeStep = function(_, step) return "Accept: " .. tostring(step.note) end
Engine:SelectGuide(H.newGuide({
    H.at("ACCEPT", { questId = 11, note = "Riverpaw Gnoll Bounty" }),
    H.at("ACCEPT", { questId = 12, note = "Arthasina: ask the marshal on Shadowmoon" }),
}).id, 2)

test("the full report keeps every line it had, with the summary on top", function()
    local old = fullBefore(Engine)
    local report = Engine:BuildBugReport()
    eq(report:sub(1, #BR.HEADER), BR.HEADER, "summary first")
    local at = report:find("\n\n" .. BR.FULL_HEADER .. "\n", 1, true)
    assert(at, report)
    -- The old report, as it was (its private values taken out the same way).
    local rest = report:sub(at + #BR.FULL_HEADER + 3)
    eq(rest, (Engine.Resilience.Redact(old)), "the full report unchanged")
end)

test("the summary: versions, UI, guide, step, place and character in about ten lines", function()
    local short = BR.Texts()
    assert(lines(short) <= 12, short)
    assert(short:find("Add-on: AetherGuide ", 1, true), short)
    assert(short:find("Game 1.15.8 (65000)", 1, true), short)
    assert(short:find("UI: classic", 1, true), short)
    local g = Engine:GetActiveGuide()
    assert(short:find("Guide: " .. g.id .. " · " .. g.title .. " · step 2 of 2", 1, true), short)
    assert(short:find("Step: Accept: <you>: ask the marshal on <realm> (quest 12)", 1, true), short)
    assert(short:find("Where: ", 1, true) and short:find("at 50.0, 50.0", 1, true), short)
    assert(short:find("Character: level 10 WARRIOR, Alliance", 1, true), short)
    assert(short:find("Errors: none", 1, true), short)
    eq(short:find("Arthasina", 1, true), nil, "no character name")
    eq(short:find("Shadowmoon", 1, true), nil, "no realm")
    eq(short:find("Blocked:", 1, true), nil, "nothing blocked yet")
    eq(short:find("Taint:", 1, true), nil, "no taint mark yet")
    eq(short:find("|", 1, true), nil, "no bars")
end)

test("the last three errors, newest first, with file and line", function()
    AetherGuideDB.errorCatch = true
    for i = 1, 5 do EC:Save(("Interface/AddOns/AetherGuide/UI.lua:%d: attempt to index a nil value"):format(100 + i)) end
    EC:Save("Interface/AddOns/AetherGuide/UI.lua:105: attempt to index a nil value")
    local short = BR.Texts()
    local errs = {}
    for l in short:gmatch("Error: ([^\n]+)") do errs[#errs + 1] = l end
    eq(#errs, 3, short)
    eq(errs[1], "AetherGuide/UI.lua:105: attempt to index a nil value (x2)", "newest, counted")
    eq(errs[3], "AetherGuide/UI.lua:103: attempt to index a nil value", "third newest")
end)

test("the session's guarded errors fill in when the recorder has fewer", function()
    local out = BR.LastErrors({ { text = "Core.lua:9: boom" } },
        { { where = "STEP_CHANGED", msg = "Interface/AddOns/AetherGuide/Map.lua:3: bad", count = 2 } }, 3, EC.Short)
    eq(#out, 2, "two")
    eq(out[2], "[STEP_CHANGED] AetherGuide/Map.lua:3: bad (x2)", "where, file:line, count")
end)

test("the last blocked action and the taint mark, when there are some", function()
    CS:Blocked("ADDON_ACTION_BLOCKED", "AetherGuide", "UseAction()")
    AetherGuideDB.barTouches = { { what = "ActionBarController_UpdateAll", from = "UI.lua:12", n = 1, version = "9.0" } }
    local short = BR.Texts()
    assert(short:find("\nBlocked: ADDON_ACTION_BLOCKED UseAction()", 1, true), short)
    assert(short:find("\nTaint: ActionBarController_UpdateAll from UI.lua:12", 1, true), short)
    assert(lines(short) <= 12, "still short:\n" .. short)
end)

test("Glass or classic", function()
    Engine.ConceptA = { Enabled = function() return true end, TrackerEnabled = function() return true end,
        GlassTrackerActive = function() return true end }
    eq(BR.UIName(), "Glass", "both")
    Engine.ConceptA.Enabled = function() return false end
    eq(BR.UIName(), "Glass tracker, classic dashboard", "tracker only")
    Engine.ConceptA = nil
    eq(BR.UIName(), "classic", "none")
end)

test("a hidden value is left out, not shown", function()
    local real = Engine.Plain
    Engine.Plain = function(v) if v == 1429 then return nil end return v end
    local short = BR.Texts()
    assert(short:find("Where: ? (map ?)", 1, true), short)
    Engine.Plain = real
end)

test("Report a problem is in the tracker menu's list and opens the report", function()
    local found
    for _, it in ipairs(Engine.TrackerMenuItems or {}) do if it.id == "reportProblem" then found = it end end
    assert(found, "listed")
    eq(found.label, "Report a problem", "label")
    local opened = 0
    Engine.OpenBugReport = function() opened = opened + 1 end
    found.run()
    eq(opened, 1, "opens the report")
    Engine.AddTrackerMenuItem({ id = "reportProblem", label = "again" })
    local n = 0
    for _, it in ipairs(Engine.TrackerMenuItems) do if it.id == "reportProblem" then n = n + 1 end end
    eq(n, 1, "listed once")
end)

test("a long line is cut, colour codes and line breaks go", function()
    eq(BR.Clip("|cffff0000red|r\nnext"), "red next", "plain")
    eq(#BR.Clip(string.rep("a", 500)), BR.LINE_MAX, "cut")
end)

H.done()
