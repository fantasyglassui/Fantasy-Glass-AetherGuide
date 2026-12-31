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
    { name = "the calibration 11.0 schema is text", calibration = { schema = 1, remasterSchema = "x", sessions = { { n = 1 } } }, sub = "AetherGuideCalibrationDB",
        fixed = function(_, _, s) return s.calibration.remasterSchema == nil and s.calibration.schema == 1 and s.calibration.sessions[1].n == 1 end },
    { name = "the calibration save schema is text", calibration = { schema = 1, developmentSaveSchema = "x" }, sub = "AetherGuideCalibrationDB",
        fixed = function(_, _, s) return s.calibration.developmentSaveSchema == nil and s.calibration.schema == 1 end },
    { name = "the calibration 11.0 schema is a fraction", calibration = { schema = 1, remasterSchema = 1.5 }, sub = "AetherGuideCalibrationDB",
        fixed = function(_, _, s) return s.calibration.remasterSchema == nil and s.calibration.schema == 1 end },
    { name = "the calibration save schema is a table", calibration = { developmentSaveSchema = { 2 } }, sub = "AetherGuideCalibrationDB",
        fixed = function(_, _, s) return s.calibration.developmentSaveSchema == nil end },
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
    local good
    if kind == "calibration" or kind == "toolarge" or kind == "toodeep" then
        -- An 11.0 save (the 8.0 fixture upgraded by the gate) with one broken field.
        local quiet = print; print = function() end
        good = E.FoundationSaves:Stage(db, char, nil); print = quiet
        db, char = good.account, good.character
        if kind == "calibration" then AetherGuideCalibrationDB = { schema = 1, remasterSchema = "x" } end
        if kind == "toolarge" then db.bulkLog = {}; for i = 1, 250001 do db.bulkLog[i] = i end; char.routeLayouts = "broken" end
        if kind == "toodeep" then local t = { leaf = "bottom" }; for _ = 1, 60 do t = { inner = t } end; db.deepNotes = t; char.journeyStopped = "yes please" end
    end
    local bulkLog, deepNotes = db.bulkLog, db.deepNotes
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
    elseif good then
        check("the add-on runs", E.saveBlocked == nil, E.saveBlocked)
        local q, subs = AetherGuideDB.quarantine or {}, {}
        for _, r in ipairs(q) do subs[r.sub] = r end
        local want = ({ calibration = "AetherGuideCalibrationDB", toolarge = "routeLayouts", toodeep = "journeyStopped" })[kind]
        check("the broken value was set aside", subs[want] ~= nil and subs[want].value ~= nil)
        check("chat says what was set aside", saidAny("were set aside, not deleted"))
        if kind == "calibration" then
            check("calibration keeps its good marker", AetherGuideCalibrationDB.schema == 1 and AetherGuideCalibrationDB.remasterSchema == nil)
        elseif kind == "toolarge" then
            check("the large list is the same, whole", rawequal(AetherGuideDB.bulkLog, bulkLog) and #bulkLog == 250001 and bulkLog[250001] == 250001)
            check("progress is kept", next(AetherGuideCharDB.guideProgress or {}) ~= nil)
        else
            local t, d = AetherGuideDB.deepNotes, 0
            while type(t) == "table" and t.inner do d, t = d + 1, t.inner end
            check("the deep notes are the same, whole", rawequal(AetherGuideDB.deepNotes, deepNotes) and d == 60 and t.leaf == "bottom")
            check("the stop marker was cleared", AetherGuideCharDB.journeyStopped == nil or type(AetherGuideCharDB.journeyStopped) == "boolean")
        end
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
    local wasDb, wasChar, wasCal = deepcopy(db), deepcopy(char), deepcopy(cal)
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
        same = cmp(db, wasDb) and cmp(char, wasChar) and cmp(cal, wasCal)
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
    -- Each calibration marker: a whole number above this version still pauses.
    for _, m in ipairs({ { "remasterSchema", 99 }, { "remasterSchema", "99" }, { "developmentSaveSchema", 99 }, { "remasterSchema", Gate.version + 1 } }) do
        local cal = { schema = 1, sessions = {} }; cal[m[1]] = m[2]
        local s3, why3 = Gate:Stage(deepcopy(GOOD_DB), deepcopy(GOOD_CHAR), cal)
        check(("calibration %s = %s is a newer save"):format(m[1], tostring(m[2])), s3 == nil and why3 == "calibration version", why3)
    end
end

-- Very large or very deep saves: the gate can't copy them whole, so it
-- repairs a copy of the top level only. Only the damaged field is set aside;
-- every other value is the very same one, unchanged.
local function bulk(n) local t = {} for i = 1, n do t[i] = i end return t end
local function deep(levels) local root = { leaf = "bottom" } for _ = 1, levels do root = { inner = root } end return root end
local function depthOf(t) local d = 0 while type(t) == "table" and t.inner do d, t = d + 1, t.inner end return d, t and t.leaf end
local BIG = {
    { name = "an account over the copy limit with a broken character field", db = { bulkLog = function() return bulk(250001) end },
        char = { routeLayouts = "broken" }, where = "character", sub = "routeLayouts" },
    { name = "a character over the copy limit with a broken field", char = { bulkLog = function() return bulk(250001) end, journeyStopped = "yes please" },
        where = "character", sub = "journeyStopped" },
    { name = "a character over the depth limit with a broken field", char = { deepNotes = function() return deep(60) end, ownSettings = "yes" },
        where = "character", sub = "ownSettings" },
    { name = "an account over the depth limit with a broken account schema", db = { deepNotes = function() return deep(60) end, developmentSaveSchema = "NaN" },
        where = "account", sub = "developmentSaveSchema" },
    { name = "a save over the copy limit with a broken calibration marker", db = { bulkLog = function() return bulk(250001) end },
        calibration = { schema = 1, remasterSchema = "x" }, where = "file", sub = "AetherGuideCalibrationDB" },
    { name = "a save over the copy limit with a broken guide position", db = { bulkLog = function() return bulk(250001) end },
        char = { guideProgress = { keep_me = 4, starter_alliance_elwynn_1_12 = 0.5 } }, where = "character", sub = "guideProgress", held = "guideProgress" },
    { name = "a save over the depth limit with a broken class trip", char = { deepNotes = function() return deep(60) end,
        adaptive = { returnTo = { classTrip = "yes" }, other = { 1, 2 } } }, where = "character", sub = "adaptive", held = "adaptive" },
}
local function same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
for _, case in ipairs(BIG) do
    local db, char, cal = deepcopy(GOOD_DB), deepcopy(GOOD_CHAR), deepcopy(case.calibration)
    for k, v in pairs(case.db or {}) do db[k] = type(v) == "function" and v() or deepcopy(v) end
    for k, v in pairs(case.char or {}) do char[k] = type(v) == "function" and v() or deepcopy(v) end
    -- What each saved value was, kept without a full copy of the bulk.
    local before = { account = {}, character = {} }
    for k, v in pairs(db) do before.account[k] = v end
    for k, v in pairs(char) do before.character[k] = v end
    local heldBefore = case.held and deepcopy(char[case.held])
    local ok, state, why = pcall(Gate.Stage, Gate, db, char, cal)
    check(case.name .. ": repaired, not paused", ok and state ~= nil, ok and why or state)
    if ok and state then
        check(case.name .. ": the repaired save passes the check", Gate:Inspect(state.account, state.character, state.calibration) == nil,
            Gate:Inspect(state.account, state.character, state.calibration))
        local r = hasRecord(state, case.sub)
        check(case.name .. ": the broken field is set aside, not deleted", r ~= nil and r.value ~= nil and r.where == case.where)
        local kept = true
        for _, where in ipairs({ "account", "character" }) do
            local now = state[where]
            for k, v in pairs(before[where]) do
                local set = (where == case.where and k == case.sub) or (where == "account" and k == "quarantine") or k == case.held
                if not set and rawequal(now[k], v) == false then kept = false end
            end
            for k in pairs(now) do
                if before[where][k] == nil and not (where == "account" and k == "quarantine") then kept = false end
            end
        end
        check(case.name .. ": every other saved value is the same one, unchanged", kept)
        if db.bulkLog then check(case.name .. ": the large list is whole", #state.account.bulkLog == 250001 and state.account.bulkLog[250001] == 250001) end
        if char.bulkLog then check(case.name .. ": the large list is whole", #state.character.bulkLog == 250001) end
        local notes = state.account.deepNotes or state.character.deepNotes
        if notes then local d, leaf = depthOf(notes); check(case.name .. ": the deep notes are whole", d == 60 and leaf == "bottom") end
        if case.held == "guideProgress" then
            local gp = state.character.guideProgress
            check(case.name .. ": the other guide positions are kept", gp.keep_me == 4 and gp.starter_alliance_elwynn_1_12 == nil)
        elseif case.held == "adaptive" then
            check(case.name .. ": the rest of the record is kept", state.character.adaptive.returnTo == nil and rawequal(state.character.adaptive.other, before.character.adaptive.other))
        end
        if case.calibration then
            check(case.name .. ": calibration keeps its good marker", state.calibration.schema == 1 and state.calibration.remasterSchema == nil)
        end
        -- The saved tables themselves aren't touched.
        local untouched = true
        for k, v in pairs(before.account) do if not rawequal(db[k], v) then untouched = false end end
        for k, v in pairs(before.character) do if not rawequal(char[k], v) then untouched = false end end
        for k in pairs(db) do if before.account[k] == nil then untouched = false end end
        for k in pairs(char) do if before.character[k] == nil then untouched = false end end
        if case.held and not same(char[case.held], heldBefore) then untouched = false end
        if case.calibration and not same(cal, case.calibration) then untouched = false end
        check(case.name .. ": the saved tables aren't touched", untouched)
    end
end
do -- A huge save that still needs converting isn't converted in place.
    local db, char = deepcopy(SV80.db), deepcopy(SV80.char)
    char.owner, db.bulkLog = nil, bulk(250001)
    local wasChar = deepcopy(char)
    local ok, state = pcall(Gate.Stage, Gate, db, char, nil)
    check("a huge 10.x save is left as it was", (not ok or state == nil) and same(char, wasChar) and db.remasterSchema == nil)
    -- Its own 11.0 marker broken: setting it aside would need a conversion.
    local db2, char2 = deepcopy(GOOD_DB), deepcopy(GOOD_CHAR)
    char2.bulkLog, char2.remasterSchema = bulk(250001), "one"
    local ok2, state2 = pcall(Gate.Stage, Gate, db2, char2, nil)
    check("a huge save whose own 11.0 marker is broken is left as it was", (not ok2 or state2 == nil) and char2.remasterSchema == "one" and #char2.bulkLog == 250001)
end
do -- /ag repair while paused clears damage the copy can't hold, and a broken calibration marker.
    local saved = { AetherGuideDB, AetherGuideCharDB, AetherGuideCalibrationDB }
    local function paused(db, char, cal)
        AetherGuideDB, AetherGuideCharDB, AetherGuideCalibrationDB = db, char, cal
        local quiet = print; print = function() end
        local okRun, done = pcall(Gate.RepairPaused, Gate)
        print = quiet
        return okRun and done
    end
    local db, char = deepcopy(GOOD_DB), deepcopy(GOOD_CHAR)
    db.bulkLog, char.routeLayouts = bulk(250001), "broken"
    local log = db.bulkLog
    check("/ag repair clears a broken field in a huge save", paused(db, char, nil) and AetherGuideCharDB.routeLayouts == nil and rawequal(AetherGuideDB.bulkLog, log))
    check("/ag repair clears a broken calibration marker", paused(deepcopy(GOOD_DB), deepcopy(GOOD_CHAR), { schema = 1, remasterSchema = "x" })
        and AetherGuideCalibrationDB.remasterSchema == nil and AetherGuideCalibrationDB.schema == 1)
    check("/ag repair leaves newer calibration as it was", not paused(deepcopy(GOOD_DB), deepcopy(GOOD_CHAR), { schema = 1, remasterSchema = 99 })
        and AetherGuideCalibrationDB.remasterSchema == 99)
    AetherGuideDB, AetherGuideCharDB, AetherGuideCalibrationDB = saved[1], saved[2], saved[3]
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
for _, kind in ipairs({ "damaged", "newer", "newertext", "calibration", "toolarge", "toodeep" }) do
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
