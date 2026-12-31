-- 11.0 load check (FoundationSaves.lua): damaged saved data is repaired
-- first, then checked. Each value the check refuses is set aside (kept in
-- AetherGuideDB.quarantine, said in chat, /ag repair restore puts it back)
-- or put right by 10.1.3's repairs (Quarantine.lua, DataRepair.lua), so the
-- add-on starts. Only a save from a newer AetherGuide still pauses it, and
-- /ag repair answers while it is paused.
-- Run from the repo root: lua5.1 tests/save_repair_test.lua
local function deepcopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepcopy(x) end
    return out
end
local SV80 = dofile("tests/fixtures/sv_8_0.lua")

-- Changes to a good 11.0 save, one damaged value each. field: what must be
-- set aside (sub of the record), or fixed = a check of the repaired save.
local CASES = {
    { name = "craftOrders isn't a table", char = { craftOrders = "broken" }, sub = "craftOrders" },
    { name = "a workshop order is broken", char = { craftOrders = { list = { { who = "x", id = 1, count = 1 }, { who = 5 } } } }, sub = "craftOrders" },
    { name = "the workshop order list has gaps", char = { craftOrders = { list = { [1] = { who = "x", id = 1, count = 1 }, [3] = { who = "y", id = 2, count = 1 } } } }, sub = "craftOrders" },
    { name = "checkpoints isn't a table", char = { checkpoints = 7 }, sub = "checkpoints" },
    { name = "a checkpoint record is broken", char = { checkpoints = { { guide = 3, index = "x" } } }, sub = "checkpoints" },
    { name = "the saved objective is broken", char = { journeyCheckpoint = { guide = "g", index = 0 } }, sub = "journeyCheckpoint" },
    { name = "the saved objective isn't a table", char = { journeyCheckpoint = "here" }, sub = "journeyCheckpoint" },
    { name = "quest receipts aren't a list", char = { journeyReceipts = { a = 1 } }, sub = "journeyReceipts" },
    { name = "a quest receipt isn't a quest", char = { journeyReceipts = { 12, -4 } }, sub = "journeyReceipts" },
    { name = "routeLayouts isn't a table", char = { routeLayouts = "broken" }, sub = "routeLayouts" },
    { name = "routeChoices isn't a table", char = { routeChoices = -1 }, sub = "routeChoices" },
    { name = "pathProgress isn't a table", char = { pathProgress = "x" }, sub = "pathProgress" },
    { name = "skippedSteps isn't a table", char = { skippedSteps = "none" }, sub = "skippedSteps" },
    { name = "guideProgress isn't a table", char = { guideProgress = 5 }, sub = "guideProgress" },
    { name = "a guide position isn't a step", char = { guideProgress = { starter_alliance_elwynn_1_12 = 0.5 } }, sub = "guideProgress" },
    { name = "the owner isn't text", char = { owner = { 1, "x" } }, sub = "owner" },
    { name = "private settings aren't a table", char = { ownSettings = "yes" }, sub = "ownSettings" },
    { name = "the stop marker isn't true or false", char = { journeyStopped = "yes please" }, sub = "journeyStopped" },
    { name = "the zone review is broken", char = { campaignZoneScope = { key = "k", stamp = "s", done = 3, eligible = 1 } }, sub = "campaignZoneScope" },
    { name = "the quest recovery is broken", char = { campaignRepair = { guide = 5 } }, sub = "campaignRepair" },
    { name = "the class trip is broken", char = { adaptive = { returnTo = { classTrip = "yes" } } }, sub = "adaptive" },
    { name = "the leveling profile is broken", char = { levelingPlan = "fast" }, sub = "levelingPlan" },
    { name = "the active guide isn't text", char = { activeGuideId = 17 }, sub = "activeGuideId",
        fixed = function(c) return c.activeGuideId == nil end },
    { name = "the step number isn't a number", char = { stepIndex = "lots" }, sub = "stepIndex",
        fixed = function(c) return c.stepIndex == 1 end },
    { name = "the step number isn't a step", char = { stepIndex = 0 },
        fixed = function(c, _, s) return c.stepIndex == 1 and table.concat(s.repaired, " "):find("step number was broken", 1, true) end },
    { name = "the account's save schema is above this version but not whole", db = { developmentSaveSchema = 99.5 }, sub = "developmentSaveSchema" },
    { name = "the character's save schema is text", char = { developmentSaveSchema = "NaN" }, sub = "developmentSaveSchema" },
    { name = "the character's save schema is a table", char = { developmentSaveSchema = { n = "x" } }, sub = "developmentSaveSchema" },
    { name = "the character's 11.0 schema is negative", char = { remasterSchema = -1 }, sub = "remasterSchema" },
    { name = "the account's save schema is a fraction", db = { developmentSaveSchema = 2.5 }, sub = "developmentSaveSchema" },
    { name = "the account's 11.0 schema is text", db = { remasterSchema = "one" }, sub = "remasterSchema" },
    { name = "a 10.x account's look version is text", old = true, db = { lookVersion = "NaN" }, sub = "lookVersion",
        fixed = function(_, a) return a.lookVersion == 2 end },
    { name = "a 10.x character's step number is a table", old = true, char = { stepIndex = { 1 } }, sub = "stepIndex",
        fixed = function(c) return c.stepIndex == 1 and c.developmentSaveSchema ~= nil end },
    { name = "the set-aside list isn't a list", db = { quarantine = "broken" }, sub = "quarantine",
        fixed = function(_, a) return type(a.quarantine) == "table" end },
    { name = "the set-aside list has gaps", db = { quarantine = { [1] = { sub = "x" }, [3] = { sub = "y" }, [4] = "z" } }, sub = "quarantine",
        fixed = function(_, a) return a.quarantine[1].sub == "x" and a.quarantine[2].sub == "y" end },
    { name = "the calibration file isn't a table", calibration = "broken", sub = "AetherGuideCalibrationDB",
        fixed = function(_, _, s) return s.calibration == nil and s.calibrationChanged end },
    { name = "the calibration sessions aren't a table", calibration = { schema = 1, sessions = "x" }, sub = "AetherGuideCalibrationDB",
        fixed = function(_, _, s) return type(s.calibration) == "table" and s.calibration.sessions == nil end },
    { name = "the calibration schema is text", calibration = { schema = "NaN", sessions = {} }, sub = "AetherGuideCalibrationDB",
        fixed = function(_, _, s) return s.calibration.schema == nil end },
    { name = "the account save isn't a table", whole = { db = "AetherGuideDB = {" }, sub = "AetherGuideDB",
        fixed = function(_, a) return a.firstRun == true and a.lookVersion == 2 end },
    { name = "the character save isn't a table", whole = { char = 42 }, sub = "AetherGuideCharDB",
        fixed = function(c) return c.stepIndex == 1 end },
}

------------------------------------------------------------------------------
-- Child: one game session for a login case.
------------------------------------------------------------------------------
local function session(kind)
    dofile("tests/harness.lua")
    local UI = dofile("tests/uistub.lua")
    UI.installFull()
    local said = {}
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        said[#said + 1] = table.concat(parts, " ")
    end
    local E = UI.loadAddon(UI.tocFiles())
    local db, char = deepcopy(SV80.db), deepcopy(SV80.char)
    char.owner = nil
    if kind == "damaged" then
        char.craftOrders, char.journeyCheckpoint, char.routeLayouts = "broken", { guide = 1 }, 3
        char.activeGuideId, char.developmentSaveSchema, db.lookVersion = 17, "NaN", { n = "x" }
        char.stepIndex = 0
        db.glass = db.glass or {}; db.glass.bgAlpha = 7
    elseif kind == "newer" or kind == "newertext" then
        char.developmentSaveSchema = kind == "newer" and 99 or "99"
    end
    AetherGuideDB, AetherGuideCharDB = db, char
    UI.login()
    local out = {}
    local function check(what, ok, detail) out[#out + 1] = (ok and "ok   " or "FAIL ") .. what .. ((not ok and detail ~= nil) and (" (" .. tostring(detail) .. ")") or "") end
    local function saidAny(p) for _, l in ipairs(said) do if l:find(p, 1, true) then return true end end return false end
    check("loads without an error", #UI.errors == 0, table.concat(UI.errors, " | "))
    if kind == "damaged" then
        check("the add-on runs", E.saveBlocked == nil, E.saveBlocked)
        local q = AetherGuideDB.quarantine or {}
        local subs = {}
        for _, r in ipairs(q) do subs[r.sub] = true end
        check("the damaged values were set aside", subs.craftOrders and subs.journeyCheckpoint and subs.routeLayouts and subs.developmentSaveSchema and subs.lookVersion)
        check("the save was brought up to date", AetherGuideCharDB.developmentSaveSchema == E.SAVE_SCHEMA_VERSION and AetherGuideDB.lookVersion == 2)
        check("the unreadable guide was cleared", AetherGuideCharDB.activeGuideId == nil)
        check("chat says what was set aside", saidAny("were set aside, not deleted"))
        check("chat says what was repaired", saidAny("has been repaired") and saidAny("look was reset") and saidAny("step number was broken"))
        check("progress is kept", AetherGuideCharDB.guideProgress.starter_horde_durotar_1_12 ~= nil or next(AetherGuideCharDB.guideProgress) ~= nil)
        local n = #said
        SlashCmdList.AETHERGUIDE("repair restore")
        SlashCmdList.AETHERGUIDE("repair restore confirm")
        local back = false
        for i = n + 1, #said do if said[i]:find("Restored", 1, true) then back = true end end
        check("/ag repair restore puts set-aside values back", back, said[#said])
        check("the old orders came back where nothing replaced them", AetherGuideCharDB.craftOrders == "broken" or type(AetherGuideCharDB.craftOrders) == "table")
    else
        check("data from a newer AetherGuide pauses the add-on", E.saveBlocked == "character version", E.saveBlocked)
        check("chat says it is paused", saidAny("AetherGuide paused (character version)"))
        local n = #said
        SlashCmdList.AETHERGUIDE("repair")
        local again = false
        for i = n + 1, #said do if said[i]:find("AetherGuide paused (character version)", 1, true) then again = true end end
        check("/ag repair answers while paused", again)
        check("/ag repair leaves a newer save as it was", AetherGuideCharDB.developmentSaveSchema == char.developmentSaveSchema and E.saveBlocked ~= nil)
        SlashCmdList.AETHERGUIDE("config")
        check("other commands stay off while paused", #UI.errors == 0)
    end
    return out
end

if arg and arg[1] then
    for _, line in ipairs(session(arg[1])) do io.write(line, "\n") end
    return
end

------------------------------------------------------------------------------
-- Parent: the gate's own repair, case by case, then the login sessions.
------------------------------------------------------------------------------
local passed, failed = 0, 0
local function check(what, ok, detail)
    if ok then passed = passed + 1; print("  ok   " .. what)
    else failed = failed + 1; print("  FAIL " .. what .. (detail ~= nil and (" (" .. tostring(detail) .. ")") or "")) end
end
print("AetherGuide 11.0: damaged saved data is repaired first, then checked")

local realPrint = print
local H = dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
print = function() end
local E = UI.loadAddon(UI.tocFiles())
print = realPrint
local Gate = E.FoundationSaves
check("the add-on loads", #UI.errors == 0, table.concat(UI.errors, " | "))

-- A good 11.0 save: the 8.0 fixture upgraded by the gate itself.
local base = assert(Gate:Stage(deepcopy(SV80.db), deepcopy(SV80.char), nil))
local GOOD_DB, GOOD_CHAR = base.account, base.character
GOOD_CHAR.owner = E.CharacterKey and E:CharacterKey() or nil
check("an undamaged 11.0 save passes the check as it is", Gate:Inspect(GOOD_DB, GOOD_CHAR, nil) == nil, Gate:Inspect(GOOD_DB, GOOD_CHAR, nil))
local again = Gate:Stage(GOOD_DB, GOOD_CHAR, nil)
check("an undamaged 11.0 save isn't copied or changed", again and again.changed == false and again.account == GOOD_DB)

local function hasRecord(state, sub)
    for _, r in ipairs(state.setAside or {}) do if r.sub == sub then return r end end
    for _, r in ipairs(type(state.account.quarantine) == "table" and state.account.quarantine or {}) do if r.sub == sub then return r end end
end
for _, case in ipairs(CASES) do
    local db, char, cal = deepcopy(case.old and SV80.db or GOOD_DB), deepcopy(case.old and SV80.char or GOOD_CHAR), deepcopy(case.calibration)
    for k, v in pairs(case.db or {}) do db[k] = deepcopy(v) end
    for k, v in pairs(case.char or {}) do char[k] = deepcopy(v) end
    if case.whole then
        if case.whole.db then db = case.whole.db end
        if case.whole.char then char = case.whole.char end
    end
    local wasDb, wasChar = deepcopy(db), deepcopy(char)
    local ok, state, why = pcall(Gate.Stage, Gate, db, char, cal)
    check(case.name .. ": repaired, not paused", ok and state ~= nil, ok and why or state)
    if ok and state then
        local issue = Gate:Inspect(state.account, state.character, state.calibration)
        check(case.name .. ": the repaired save passes the check", issue == nil, issue)
        if case.sub then
            local r = hasRecord(state, case.sub)
            check(case.name .. ": the damaged value is set aside, not deleted", r ~= nil and r.value ~= nil)
        end
        if case.fixed then check(case.name .. ": put right", case.fixed(state.character, state.account, state) and true or false) end
        local same = true
        local function cmp(a, b)
            if type(a) ~= type(b) then return false end
            if type(a) ~= "table" then return a == b or (a ~= a and b ~= b) end
            for k, v in pairs(a) do if not cmp(v, b[k]) then return false end end
            for k in pairs(b) do if a[k] == nil then return false end end
            return true
        end
        same = cmp(db, wasDb) and cmp(char, wasChar)
        check(case.name .. ": the saved tables aren't touched before the check passes", same)
    end
end

-- Only a numeric schema above this version is a newer save.
for _, v in ipairs({ 99, "99", E.SAVE_SCHEMA_VERSION + 1 }) do
    local char = deepcopy(GOOD_CHAR); char.developmentSaveSchema = v
    local state, why = Gate:Stage(deepcopy(GOOD_DB), char, nil)
    check("a save schema of " .. tostring(v) .. " is a newer save", state == nil and why == "character version", why)
end
do
    local db = deepcopy(GOOD_DB); db.remasterSchema = Gate.version + 1
    local state, why = Gate:Stage(db, deepcopy(GOOD_CHAR), nil)
    check("an account from a newer 11.x is a newer save", state == nil and why == "account version", why)
    local state2, why2 = Gate:Stage(deepcopy(GOOD_DB), deepcopy(GOOD_CHAR), { schema = 2, sessions = {} })
    check("calibration from a newer version is a newer save", state2 == nil and why2 == "calibration version", why2)
end
do -- A character saved by another character (a copied file) still pauses.
    local char = deepcopy(GOOD_CHAR); char.owner = "Someone-Else"
    local state, why = Gate:Stage(deepcopy(GOOD_DB), char, nil)
    check("another character's save still pauses", state == nil and why == "character owner", why)
end
do -- A full set-aside list keeps its newest records and the repair still runs.
    local db = deepcopy(GOOD_DB)
    db.quarantine = {}
    for i = 1, E.Quarantine.MAX do db.quarantine[i] = { at = i, where = "account", sub = "old" .. i, whole = true, value = i } end
    db.accessTextScale = "NaN"
    local char = deepcopy(GOOD_CHAR); char.routeLayouts = "broken"
    local state, why = Gate:Stage(db, char, nil)
    check("a full set-aside list doesn't stop the repair", state ~= nil, why)
    if state then
        local q = state.account.quarantine
        check("the set-aside list keeps its newest records", #q == E.Quarantine.MAX and q[#q].sub ~= "old" .. E.Quarantine.MAX and q[1].sub == "old3", #q .. " " .. tostring(q[1].sub))
        check("the broken setting is set aside too", state.account.accessTextScale == nil and hasRecord(state, "accessTextScale"))
    end
end
do -- The repairs are said in chat (DataRepair's list).
    local db, char = deepcopy(GOOD_DB), deepcopy(GOOD_CHAR)
    char.stepIndex, char.routeLayouts = 0, "broken"
    db.glass = deepcopy(db.glass or {}); db.glass.bgAlpha = 7
    local state = Gate:Stage(db, char, nil)
    local text = table.concat(state and state.repaired or {}, " | ")
    check("the repairs are listed for chat", text:find("look was reset", 1, true) and text:find("step number was broken", 1, true), text)
end

-- Whole sessions, each in its own process.
for _, kind in ipairs({ "damaged", "newer", "newertext" }) do
    local p = io.popen("lua5.1 tests/save_repair_test.lua " .. kind .. " 2>&1")
    local out = p:read("*a"); p:close()
    local any = false
    for line in out:gmatch("[^\n]+") do
        local status, what = line:match("^(%a+)%s+(.*)$")
        if status == "ok" then any = true; check(kind .. " session: " .. what, true)
        elseif status == "FAIL" then any = true; check(kind .. " session: " .. what, false) end
    end
    if not any then check(kind .. " session ran", false, out:sub(1, 400)) end
end

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
