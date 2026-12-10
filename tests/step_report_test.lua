-- Step reports (StepReport.lua) and the pace log (PaceLog.lua).
-- Run from the repo root: lua5.1 tests/step_report_test.lua
local H = dofile("tests/harness.lua")({ "Icons.lua", "StepReport.lua", "PaceLog.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SR, PL = Engine.StepReport, Engine.PaceLog
print("Step report and pace log tests")
GetZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "Goldshire" end
C_Map.GetMapInfo = function(id) return { mapID = id, name = id == 1429 and "Elwynn Forest" or "Westfall" } end

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = s end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

test("no step: nothing saved, says why", function()
    AetherGuideCharDB.activeGuideId = nil
    local e, why = SR:Save("place", "x")
    eq(e, nil, "nothing"); eq(why, "nostep", "why")
end)

test("a report keeps the step, the place and the character", function()
    AetherGuideDB.reports = nil
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 783, note = "Accept |cffffd100A Threat|r\nWithin", x = 48, y = 42, stepId = "elw-783" }),
        H.at("TRAVEL", { x = 90, y = 90 }) })
    g.title = "Elwynn Forest (1-12)"
    Engine:SelectGuide(g.id)
    local e = SR:Save("offered", "  nobody\nhere | at all ")
    eq(e.reason, "offered", "reason"); eq(e.note, "nobody here at all", "one clean line")
    eq(e.guide, g.id, "guide"); eq(e.title, "Elwynn Forest (1-12)", "title")
    eq(e.step, 1, "index"); eq(e.stepId, "elw-783", "stable id"); eq(e.questId, 783, "quest"); eq(e.action, "ACCEPT", "action")
    eq(e.text, "Accept A Threat Within", "step note, plain")
    eq(e.map, 1429, "map"); eq(e.x, 50, "x"); eq(e.y, 50, "y")
    eq(e.zone, "Elwynn Forest", "zone"); eq(e.subzone, "Goldshire", "subzone"); eq(e.level, 10, "level")
    eq(e.race, "Human", "race"); eq(e.class, "WARRIOR", "class"); eq(e.faction, "Alliance", "faction")
    eq(e.version, Engine.PRODUCT_VERSION, "version"); eq(type(e.at), "number", "time")
    eq(#SR.List(), 1, "saved account-wide"); eq(AetherGuideDB.reports[1], e, "in AetherGuideDB.reports")
end)

test("only the listed reasons", function()
    local e, why = SR:Save("meh")
    eq(e, nil, "rejected"); eq(why, "reason", "why")
end)

test("keeps the newest 200", function()
    AetherGuideDB.reports = nil
    for i = 1, SR.MAX + 7 do SR:Save("other", "n" .. i) end
    local list = SR.List()
    eq(#list, 200, "capped"); eq(list[1].note, "n8", "oldest dropped"); eq(list[200].note, "n207", "newest last")
end)

test("hidden (secret) unit values are left out", function()
    AetherGuideDB.reports = nil
    local secret = {}
    _G.issecretvalue = function(v) return v == secret end
    local oldZone, oldLevel, oldRace = GetZoneText, UnitLevel, UnitRace
    GetZoneText = function() return secret end
    UnitLevel = function() return secret end
    UnitRace = function() return "Human", secret end
    local e = SR:Save("place")
    GetZoneText, UnitLevel, UnitRace, _G.issecretvalue = oldZone, oldLevel, oldRace, nil
    eq(e.zone, nil, "zone"); eq(e.level, nil, "level"); eq(e.race, nil, "race"); eq(e.class, "WARRIOR", "the rest kept")
    local src = assert(io.open("StepReport.lua")):read("*a")
    eq(src:find("Plain and", 1, true), nil, "Plain alone")
end)

test("copy text: a header and one line per report", function()
    AetherGuideDB.reports = nil
    SR:Save("place", "it's by the barn")
    SR:Save("text")
    local text = SR:CopyText()
    local lines = {}
    for l in text:gmatch("[^\n]+") do lines[#lines + 1] = l end
    eq(#lines, 3, "header + 2:\n" .. text)
    eq(lines[1]:find("step reports (2)", 1, true) ~= nil, true, "header")
    local one = lines[2]
    eq(one:sub(1, 3), "#1 ", "numbered")
    eq(one:find("[place]", 1, true) ~= nil, true, "reason")
    eq(one:find(" step 1 id=elw-783 ACCEPT q783 (Elwynn Forest (1-12))", 1, true) ~= nil, true, "step: " .. one)
    eq(one:find("map 1429 50.0,50.0 Elwynn Forest / Goldshire", 1, true) ~= nil, true, "place: " .. one)
    eq(one:find("L10 Human WARRIOR Alliance", 1, true) ~= nil, true, "character")
    eq(one:find("note: it's by the barn", 1, true) ~= nil, true, "note")
    eq(one:find("step: Accept A Threat Within", 1, true) ~= nil, true, "step text")
    eq(lines[3]:find("note:", 1, true), nil, "no empty note")
end)

test("/ag report counts, shows, and clears only after asking twice", function()
    local shown
    Engine.OpenCopyText = function(title, text) shown = { title = title, text = text } end
    Quiet(function() Engine.slashCommands.report.fn("") end)
    eq(said[1]:find("2 step reports", 1, true) ~= nil, true, "count: " .. tostring(said[1]))
    Engine.slashCommands.report.fn("show")
    eq(shown.text, SR:ShowText(), "the copy text")
    eq(shown.text:find(SR:CopyText(), 1, true) ~= nil, true, "reports in it")
    eq(shown.text:find("https://github.com/fantasyglassui/Fantasy-Glass-AetherGuide/issues/new?title=", 1, true) ~= nil, true, "the link")
    eq(shown.text:find("https://aetherguide.fantasyglassui.com/corrections/", 1, true) ~= nil, true, "the Corrections page")
    Quiet(function() Engine.slashCommands.report.fn("clear") end)
    eq(#SR.List(), 2, "not yet")
    Quiet(function() Engine.slashCommands.report.fn("clear") end)
    eq(#SR.List(), 0, "cleared on the second")
    SR:Save("other"); SR.clearAsked = nil
    Quiet(function() Engine.slashCommands.report.fn("clear yes") end)
    eq(#SR.List(), 0, "clear yes at once")
end)

test("nothing is sent anywhere", function()
    for _, f in ipairs({ "StepReport.lua", "PaceLog.lua" }) do
        local src = assert(io.open(f)):read("*a")
        eq(src:find("SendAddonMessage", 1, true) or src:find("SendChatMessage", 1, true), nil, f)
    end
end)

---------------------------------------------------------------------------
-- Pace log
---------------------------------------------------------------------------
local now = 1000
PL.clock = function() return now end

test("time per step goes to the guide and the step's zone; long gaps count as away", function()
    PL:Clear()
    local player = H.player
    local g = { id = "pace_g", steps = {} }
    local s1 = { action = "TRAVEL", zoneMapId = 1429 }
    local s2 = { action = "TRAVEL", zoneMapId = 1429 }
    local s3 = { action = "TRAVEL", zoneMapId = 1436 }
    local s4 = { action = "TRAVEL", zoneMapId = 1436 }
    PL:Begin(g, s1, 1)
    now = now + 120; PL:Begin(g, s1, 1)          -- same step again: nothing closes
    now = now + 60; PL:Begin(g, s2, 2)           -- step 1: 180s
    now = now + 2000; PL:Begin(g, s3, 3)          -- step 2: away (over 15 minutes)
    now = now + 300; PL:Begin(g, s4, 4)           -- step 3: 300s in the next zone
    now = now + 45; PL:Close()                     -- step 4: 45s
    local elw, wf = PL.Log().pace_g["1429"], PL.Log().pace_g["1436"]
    eq(elw.seconds, 180, "first zone time"); eq(elw.steps, 1, "steps counted"); eq(elw.afk, 1, "away step")
    eq(wf.seconds, 345, "second zone sum"); eq(wf.steps, 2, "two steps")
    eq(elw.runs, 1, "one run"); eq(wf.runs, 1, "one run")
    eq(elw.levelFrom, 10, "level from"); eq(wf.levelTo, 10, "level to")
end)

test("levels from and to, and a second run", function()
    PL:Clear()
    local g = { id = "pace_h", steps = {} }
    local a = { zoneMapId = 1429 }
    local b = { zoneMapId = 1436 }
    local oldLevel = UnitLevel
    local lvl = 5
    UnitLevel = function() return lvl end
    PL:Begin(g, a, 1); now = now + 10
    lvl = 7; PL:Begin(g, b, 2); now = now + 10
    PL:Begin(g, a, 3); now = now + 10
    lvl = 8; PL:Close()
    UnitLevel = oldLevel
    local e = PL.Log().pace_h["1429"]
    eq(e.levelFrom, 5, "from"); eq(e.levelTo, 8, "to"); eq(e.runs, 2, "came back: two runs"); eq(e.seconds, 20, "sum")
end)

test("step changes feed it through STEP_CHANGED; no per-frame work", function()
    PL:Clear()
    local g = H.newGuide({ H.at("TRAVEL", { x = 10, y = 10 }), H.at("TRAVEL", { x = 90, y = 90 }) })
    Engine:SelectGuide(g.id)
    now = now + 30
    Engine:NextStep()
    local log = PL.Log()[g.id]
    eq(log ~= nil, true, "logged")
    local src = assert(io.open("PaceLog.lua")):read("*a")
    eq(src:find("OnUpdate", 1, true), nil, "no OnUpdate")
end)

test("copy text: one line per guide and zone, in the order played", function()
    PL:Clear()
    local g = { id = "pace_t" }
    PL:Begin(g, { zoneMapId = 1436 }, 1); now = now + 95
    PL:Begin(g, { zoneMapId = 1429 }, 2); now = now + 3700
    PL:Close()
    local text = PL:CopyText()
    local lines = {}
    for l in text:gmatch("[^\n]+") do lines[#lines + 1] = l end
    eq(#lines, 3, text)
    eq(lines[2], "pace_t | map 1436 Westfall | 1m35s over 1 steps (95s/step) | L10-10 | runs 1 | away 0", "first played first")
    eq(lines[3]:find("pace_t | map 1429", 1, true) == 1, true, "then the next")
    eq(lines[3]:find("away 1", 1, true) ~= nil, true, "the away step")
    local shown
    Engine.OpenCopyText = function(title, t) shown = t end
    Engine.slashCommands.report.fn("pace")
    eq(shown, text, "/ag report pace")
    Quiet(function() Engine.slashCommands.report.fn("pace clear") end)
    eq(next(PL.Log()), nil, "pace clear")
end)

H.done()
