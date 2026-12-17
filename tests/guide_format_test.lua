-- 8.0 phase 15 (8146): the guide format SDK. The in-game check
-- (AetherGuide.API.ValidateGuide / GuideFormat.lua) and the offline one
-- (tools/validate_guide.lua) on good and broken guides.
-- Run from the repo root: lua5.1 tests/guide_format_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "DataLayer.lua",
    "RouteCodec.lua", "GuideFormat.lua", "Extensions.lua", "PublicAPI.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local GF, API = E.GuideFormat, AetherGuide.API

local function good()
    return { id = "sdk_good", title = "SDK good", faction = "Both", minLevel = 1, maxLevel = 5, steps = {
        { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 40, y = 50, note = "Take it.", stepId = "a" },
        { action = "COMPLETE", questId = 1, zoneMapId = 1429, x = 41, y = 52, note = "Do it.", stepId = "b" },
        { action = "TURNIN", questId = 1, gameWaypoint = true, note = "Hand it in." },
        { action = "TRAVEL", zoneMapId = 1429, x = 0.5, y = 0.5, coordUnit = "normalized", x_mine = { 1 } },
    } }
end

local function Has(report, step, sev, words)
    for _, p in ipairs(report.problems) do
        if p.step == step and p.severity == sev and (not words or tostring(p.text):find(words, 1, true)) then return true end
    end
    return false
end

test("a good guide passes with nothing to say", function()
    local r = GF.Validate(good())
    eq(r.ok, true); eq(r.errors, 0); eq(r.warnings, 0); eq(r.notes, 0)
end)

test("every broken step is listed, not only the first", function()
    local g = good()
    g.steps[1].action = "DANCE"
    g.steps[2].questId = nil
    g.steps[4].x = 500
    local r = GF.Validate(g)
    eq(r.ok, false); eq(r.errors, 3)
    eq(Has(r, 1, 3, "invalid action"), true)
    eq(Has(r, 2, 3, "quest ID"), true)
    eq(Has(r, 4, 3, "coordinates"), true)
    eq(g.steps[1].action, "DANCE", "the author's table is untouched")
end)

test("guide-level errors are listed and the steps are still checked", function()
    local g = good()
    g.faction = "Pirates"; g.minLevel = 0; g.steps[3].questId = "x"
    local r = GF.Validate(g)
    eq(Has(r, nil, 3, "faction"), true)
    eq(Has(r, nil, 3, "minimum level"), true)
    eq(Has(r, 3, 3), true)
    eq(r.errors, 3)
end)

test("DEV14 campaign fields are known and checked: arrivalMapId, bindNearStep, manualEntrance, campaignLevelGoal", function()
    local g = good()
    g.campaignLevelGoal = 60
    g.steps[5] = { action = "FLY", zoneMapId = 1429, x = 30, y = 30, arrivalMapId = 1453, note = "Fly." }
    g.steps[6] = { action = "HEARTH", hearth = "SET", zoneMapId = 1429, x = 42, y = 65, bindNearStep = true, note = "Bind." }
    g.steps[7] = { action = "TRAVEL", zoneMapId = 1429, x = 50, y = 50, manualEntrance = true, note = "Go in." }
    local r = GF.Validate(g)
    eq(r.ok, true); eq(r.warnings, 0); eq(r.notes, 0, "no unknown fields")
    g.campaignLevelGoal = 61
    g.steps[5].arrivalMapId = 1.5
    g.steps[6].bindNearStep = "yes"
    g.steps[7].manualEntrance = 1
    g.steps[4].arrivalMapId = 1453 -- not a FLY or HEARTH step
    r = GF.Validate(g)
    assert(Has(r, nil, 2, "campaignLevelGoal"), "goal out of range")
    assert(Has(r, 5, 2, "arrivalMapId"), "map id")
    assert(Has(r, 6, 2, "bindNearStep"), "true or false")
    assert(Has(r, 7, 2, "manualEntrance"), "true or false")
    assert(Has(r, 4, 2, "FLY or HEARTH"), "wrong step kind")
    eq(r.notes, 0, "still no unknown fields")
end)

test("Guide sections and the description: known fields, short texts", function()
    local g = good()
    g.description = "Continue the Alliance leveling campaign."
    g.steps[1].section = "Northshire Valley"
    g.steps[3].section = "Goldshire"
    local r = GF.Validate(g)
    eq(r.ok, true); eq(r.warnings, 0); eq(r.notes, 0, "section and description are known fields")
    g.steps[1].section = ""
    g.steps[3].section = ("x"):rep(41)
    g.steps[2].section = 7
    g.description = ("y"):rep(201)
    r = GF.Validate(g)
    assert(Has(r, 1, 2, "section"), "empty section")
    assert(Has(r, 3, 2, "40"), "too long a section")
    assert(Has(r, 2, 2, "section"), "not a text")
    assert(Has(r, nil, 2, "200"), "too long a description")
    eq(r.notes, 0, "still no unknown fields")
    -- Letters, not bytes: a Russian place name of 20 letters is 40 bytes and more.
    g.steps[1].section = ("Ж"):rep(40)
    g.steps[2].section, g.steps[3].section, g.description = nil, nil, nil
    r = GF.Validate(g)
    eq(r.warnings, 0, "40 Cyrillic letters are fine")
end)

test("shortTitle: a known field, a short text of at most 40 letters", function()
    local g = good()
    g.shortTitle = "Westfall campaign"
    local r = GF.Validate(g)
    eq(r.warnings, 0, "a short name is fine"); eq(r.notes, 0, "and a field AetherGuide reads")
    eq(GF.GUIDE_FIELDS.shortTitle, true, "listed")
    g.shortTitle = ("z"):rep(41)
    r = GF.Validate(g)
    assert(Has(r, nil, 2, "shortTitle"), "too long")
    g.shortTitle = 12
    r = GF.Validate(g)
    assert(Has(r, nil, 2, "40"), "not a text")
    g.shortTitle = ("Ж"):rep(40)
    eq(GF.Validate(g).warnings, 0, "letters, not bytes")
end)

test("the starter guides' sections are real place names, each a short text", function()
    for _, file in ipairs({ "AetherGuide_Starter/Alliance_Elwynn.lua", "AetherGuide_Starter/Horde_Durotar.lua" }) do
        local fh = assert(io.open(file, "r"))
        local text = fh:read("*a"); fh:close()
        local n = 0
        for name in text:gmatch('section = "([^"]*)"') do
            n = n + 1
            assert(GF.ShortText(name, GF.SECTION_MAX), file .. ": " .. name)
        end
        assert(n >= 5, file .. ": sections " .. n)
        assert(text:match('{ action = "%u+", section = "[^"]+"'), file .. ": the first step starts a section")
    end
end)

test("not a guide at all", function()
    eq(GF.Validate(nil).ok, false)
    eq(GF.Validate({ id = "x", title = "x", steps = {} }).ok, false, "no steps")
    eq(GF.Validate("text").errors, 1)
end)

test("warnings and notes: typos, unknown classes, step ids used twice, no note, no levels", function()
    local g = good()
    g.minLevel = nil; g.titel = "typo"
    g.steps[1].colour = "red"
    g.steps[1].class = { "WARRIOR", "Wizard" }
    g.steps[2].stepId = "a"
    g.steps[2].note = nil
    g.steps[2].note_deDE = "Mach es."
    g.nextGuideId = "sdk_good"
    local r = GF.Validate(g)
    eq(r.ok, true, "nothing here stops it loading")
    eq(Has(r, 1, 1, "colour"), true)
    eq(Has(r, 1, 2, "Wizard"), true)
    eq(Has(r, 2, 2, "Step id a"), true)
    eq(Has(r, 2, 1, "without a note"), true)
    eq(Has(r, nil, 1, "titel"), true)
    eq(Has(r, nil, 1, "level range"), true)
    eq(Has(r, nil, 2, "next guide"), true)
    for _, p in ipairs(r.problems) do assert(not tostring(p.text):find("note_deDE"), "translated notes are fine") end
    local lines = GF.Lines(r, 3)
    eq(#lines, 3)
    assert(lines[1]:find("^guide, "), lines[1])
end)

test("the in-game API adds the shared guide checks", function()
    E:RegisterGuideCheck("sdk_test", function(guide) return { { idx = 1, severity = 3, text = "From a shared check." } } end)
    local r = API.ValidateGuide(good())
    eq(r.ok, true, "shared checks count as warnings at most")
    eq(Has(r, 1, 2, "From a shared check."), true)
    eq(select(1, API:ValidateGuide(nil)).ok, false)
end)

test("the codec and the SDK agree: a guide that passes exports and imports", function()
    local s = E:ExportGuideToString(good())
    assert(s, "exports")
    eq(E:ParseGuideString(s).id, "sdk_good")
end)

-- The offline tool, run as players' authors would run it.
local function Run(body)
    local path = os.tmpname()
    local f = assert(io.open(path, "w")); f:write(body); f:close()
    local p = io.popen("lua5.1 tools/validate_guide.lua " .. path .. " 2>&1; echo EXIT=$?")
    local out = p:read("*a"); p:close()
    os.remove(path)
    return out, tonumber(out:match("EXIT=(%d+)"))
end

test("offline: a good guide file passes", function()
    local out, code = Run([[
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end
AetherGuide:RegisterPack({ id = "x" })
AetherGuide:RegisterGuide({ id = "file_good", title = "File good", minLevel = 1, maxLevel = 2, steps = {
    { action = "TRAVEL", zoneMapId = 1429, x = 10, y = 20, note = "Go." } } })
]])
    eq(code, 0, out)
    assert(out:find("file_good: 0 errors, 0 warnings, 0 notes", 1, true), out)
end)

test("offline: a broken guide file fails and says where", function()
    local out, code = Run([[
AetherGuide:RegisterGuide({ id = "file_bad", title = "File bad", steps = {
    { action = "ACCEPT", zoneMapId = 1429, x = 10, y = 20 },
    { action = "TRAVEL", zoneMapId = 1429, x = 10, y = 200 } } })
]])
    eq(code, 1, out)
    assert(out:find("step 1, error: invalid quest ID", 1, true), out)
    assert(out:find("step 2, error: invalid map or coordinates", 1, true), out)
end)

test("offline: a guide file can't reach files or programs", function()
    local out, code = Run([[ os.execute("echo hacked") ]])
    eq(code, 2, out)
    assert(not out:find("hacked\n", 1, true) or out:find("attempt to index", 1, true), out)
    out, code = Run("this is not lua")
    eq(code, 2, out)
end)

test("offline: the shipped starter guides pass", function()
    local p = io.popen("lua5.1 tools/validate_guide.lua AetherGuide_Starter/Horde_Durotar.lua AetherGuide_Starter/Alliance_Elwynn.lua --errors-only; echo EXIT=$?")
    local out = p:read("*a"); p:close()
    eq(tonumber(out:match("EXIT=(%d+)")), 0, out)
end)

H.done()
