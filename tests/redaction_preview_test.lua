-- 9.0 (9129): the diagnostic redaction preview. /ag bug preview shows every
-- field a bug report holds, line by line under what it is, and which
-- private values (your character's name, realm and guild) are taken out;
-- the report itself never holds them.
-- Run from the repo root: lua5.1 tests/redaction_preview_test.lua
UnitName = function() return "Arthasina" end
GetRealmName = function() return "Shadowmoon" end
GetGuildInfo = function() return "Knights of Ash" end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
Engine.Dashboard = nil
assert(loadfile("Resilience.lua"))("AetherGuide", {})
local R = Engine.Resilience
print("AetherGuide bug report preview")

Engine:SelectGuide(H.newGuide({ H.at("ACCEPT", { questId = 5,
    note = "Arthasina: ask Knights of Ash on Shadowmoon for help. Arthasinas is someone else." }) }).id)

test("the report leaves without your name, realm or guild", function()
    local report = Engine:BuildBugReport()
    assert(not report:find("Arthasina:", 1, true), "no name")
    assert(not report:find("Shadowmoon", 1, true), "no realm")
    assert(not report:find("Knights of Ash", 1, true), "no guild")
    assert(report:find("<you>: ask <guild> on <realm>", 1, true), report)
    assert(report:find("Arthasinas is someone else", 1, true), "a longer word is left alone")
end)

test("the preview shows each field it holds, and what was taken out", function()
    local text = R.PreviewText()
    for _, label in ipairs({ "Your level, race, class and faction", "The zone, map number and your position on it",
        "The guide and step you're on", "The step's note" }) do
        assert(text:find("== " .. label, 1, true), label .. "\n" .. text)
    end
    assert(text:find("Taken out before it's shown: your character's name, your realm, your guild.", 1, true), text)
    assert(not text:find("Shadowmoon", 1, true), "the preview is redacted too")
end)

test("every line of the report is under a field", function()
    local rows = R.ReportFields()
    local report = Engine:BuildBugReport()
    local n = 0
    for _ in report:gmatch("[^\n]+") do n = n + 1 end
    eq(#rows, n, "one row per line")
    for _, r in ipairs(rows) do assert(type(r.label) == "string" and r.label ~= "", r.line) end
end)

test("/ag bug preview opens it", function()
    local src = io.open("UI.lua"):read("*a")
    assert(src:find('lower == "bug preview"', 1, true), "the command")
end)

H.done()
