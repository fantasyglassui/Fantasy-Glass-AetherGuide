-- Install and upgrade checks (5.0 #149): the whole add-on starts from empty
-- saved variables (a fresh install) and from saved variables shaped like
-- 3.x, 4.0 and 4.5 left them, some with damaged values. Each time it must
-- start without an error, repair what's broken and keep the player's
-- progress (guideProgress, activeGuideId, skipped steps, favorites).
-- Each case loads the add-on in its own lua5.1 process, as a new game session.
-- Run from the repo root: lua5.1 tests/upgrade_test.lua
local GUIDE = "starter_alliance_elwynn_1_12"       -- Alliance, matches the harness player
local OTHER = "starter_horde_durotar_1_12"
local GONE = "old_guide_no_longer_shipped"

-- A route the player imported (saved as the text they pasted): AG2 from 4.x.
local IMPORTED = "AG2:6051859e:m4:s7:factions4:Boths2:ids8:my_routes5:stepsm2:n1:1m6:s6:actions6:ACCEPTs4:notes65:Accept%20Rest%20and%20Relaxation%20from%20Falkhaan%20Isenstrider.s7:questIdn4:2158s1:xn18:45.600000000000001s1:yn18:47.700000000000003s9:zoneMapIdn4:1429n1:2m6:s6:actions6:ACCEPTs4:notes54:Accept%20A%20Threat%20Within%20from%20Deputy%20Willem.s7:questIdn3:783s1:xn18:48.200000000000003s1:yn18:42.899999999999999s9:zoneMapIdn4:1429s5:titles10:My%20route"

-- Saved variables as each version left them. A function gets the add-on's
-- setting definitions, so damaged values can pick real settings.
local CASES = {}

CASES.fresh = { db = nil, char = nil }

-- 3.x: the first look (blue border, no lookVersion), progress by guide, no
-- favorites, no save schema.
CASES.v3 = {
    db = {
        autoInteract = true, autoPickReward = false, autoWaypoint = false, smartOrder = true,
        soundEnabled = true, compact = true, locked = true, minimapAngle = 140, showMinimap = true,
        point = { "TOPLEFT", "UIParent", "TOPLEFT", 120, -220 },
        size = { w = 320, h = 160 },
        glass = { bgAlpha = 0.66, scale = 1.1, borderColor = { 0.45, 0.82, 1.0, 1.0 } },
        importedGuides = {}, recordedGuides = {},
        seenNews = "3.2",
    },
    char = {
        activeGuideId = GUIDE, stepIndex = 6,
        guideProgress = { [GUIDE] = 6, [OTHER] = 4, [GONE] = 12 },
        skippedSteps = { [GUIDE] = { [3] = true } },
        dismissedZonePrompts = { [OTHER] = true },
    },
}

-- 4.0: the Gold trim look, account favorites, the 4.1 test builds' per-character
-- stars, recent guides, route layouts.
CASES.v40 = {
    db = {
        autoInteract = true, autoWaypoint = true, smartOrder = false, lookVersion = 2,
        point = { "CENTER", "UIParent", "CENTER", 0, 0 },
        glass = { bgAlpha = 0.8, scale = 1.0, borderColor = { 0.66, 0.52, 0.17, 1.0 }, bgColor = { 0.04, 0.035, 0.03 }, themeKey = "goldtrim" },
        importedGuides = {}, recordedGuides = {},
        favoriteGuides = { [OTHER] = true },
        seenNews = "4.0", smartTipShown = true,
    },
    char = {
        activeGuideId = GUIDE, stepIndex = 4,
        guideProgress = { [GUIDE] = 4, [OTHER] = 9 },
        skippedSteps = { [GUIDE] = { [2] = true } },
        dismissedZonePrompts = {},
        recentGuides = { GUIDE, OTHER },
        dashStars = { GUIDE },
    },
}

-- 4.5: the save schema, choice progress, and the kind of damage a crash or a
-- bad update leaves (a setting that became text, a number out of range, a
-- broken look, progress marks that aren't step numbers, a route that isn't one).
CASES.v45 = {
    db = function(defs)
        local db = {
            autoInteract = true, autoWaypoint = true, lookVersion = 2, sessionOpen = true,
            point = "middle",
            glass = { bgAlpha = 7, scale = 1.0, borderColor = { 0.66, 0.52, 0.17, 1.0 }, themeKey = "goldtrim" },
            importedGuides = { my_route = IMPORTED, broken = "x", worse = 5 },
            recordedGuides = {},
            favoriteGuides = { [GUIDE] = true, [OTHER] = true },
            seenNews = "4.5", smartTipShown = true,
            -- settings folded into others in 5.0 (Registry.lua MERGED_SETTINGS)
            quietChat = true, chatHelpers = true, referenceRisk = false, stepDanger = true,
            spawnSince = true, respawnTimers = true,
        }
        for _, def in ipairs(defs) do
            if not def.hardcoreOnly and type(def.default) == "boolean" and not db.badBoolKey then
                db.badBoolKey, db[def.key] = def.key, "yes please"
            elseif not def.hardcoreOnly and type(def.default) == "number" and def.max and not db.badNumKey then
                db.badNumKey, db[def.key] = def.key, def.max * 1000 + 1
            end
        end
        return db
    end,
    char = {
        activeGuideId = GUIDE, stepIndex = 7, developmentSaveSchema = 2,
        guideProgress = { [GUIDE] = 7, [OTHER] = 3, [42] = 5, bogus = 0, half = 2.5 },
        skippedSteps = { [GUIDE] = { [5] = true } },
        skipGroups = {}, choiceProgress = {}, routeChoices = {}, routeLayouts = {},
        dismissedZonePrompts = {},
        recentGuides = { OTHER },
    },
}

-- 4.5 with a character whose active guide and step number were damaged.
CASES.v45broken = {
    db = { lookVersion = 2, importedGuides = {}, recordedGuides = {}, favoriteGuides = { [GUIDE] = true } },
    char = {
        activeGuideId = 17, stepIndex = "lots",
        guideProgress = { [GUIDE] = 5 },
        skippedSteps = "none",
        dismissedZonePrompts = {},
    },
}

-- 5.0 and 6.0 (6.0 final #37): saved variables made by really running that
-- version for a short session (tools/make_sv_fixture.lua). sv_5_0.lua is
-- checked in; the 6.0 one is made fresh from this tree when the test runs.
-- The "damaged" cases replace every saved value with the wrong kind of value
-- (text for a table, a table for text, numbers for both) to stand in for a
-- crash, a bad hand edit or a bad update.
local function damage(t, kind)
    if type(t) ~= "table" then return t end
    local out, i = {}, 0
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
        local v = t[k]
        i = i + 1
        if (i + kind) % 3 == 0 then out[k] = v                       -- some kept as they were
        elseif type(v) == "table" then out[k] = (kind == 1) and "broken" or -1
        elseif type(v) == "string" then out[k] = { 1, "x", { false } }
        elseif type(v) == "number" then out[k] = (kind == 1) and "NaN" or { n = "x" }
        else out[k] = "yes please" end
    end
    return out
end
local function deepcopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepcopy(x) end
    return out
end
local function fixture(path)
    local ok, f = pcall(dofile, path)
    return ok and f or nil
end
local SV50 = fixture("tests/fixtures/sv_5_0.lua")
CASES.v50 = SV50 and { db = SV50.db, char = SV50.char } or nil
CASES.v50damaged = SV50 and { db = damage(SV50.db, 1), char = damage(SV50.char, 1), keepProgress = false } or nil
CASES.v60damaged = { fromCurrent = 2 }
CASES.v60damaged2 = { fromCurrent = 1 }

-- 7.0 and 8.0 (9.0, 9058): saved variables made by running 7.0.2 and 8.0.0
-- for the same short session (tools/make_sv_fixture.lua from a checkout of
-- each). The player's own choices are added on top: a favorite, skipped
-- steps, progress in a second guide and a setting changed from its default,
-- so the upgrade has something of theirs to keep. The damaged copies stand in for a
-- crash or a bad update; "corrupt" is saved variables that aren't tables at all.
local OWN_SETTING = "arrowLookahead"   -- off by default since 5.0; the player turned it on
local function withPlayerData(sv)
    if not sv then return nil end
    local db, char = deepcopy(sv.db), deepcopy(sv.char)
    db.favoriteGuides = db.favoriteGuides or {}
    db.favoriteGuides[OTHER] = true
    db[OWN_SETTING] = true
    char.skippedSteps = char.skippedSteps or {}
    char.skippedSteps[GUIDE] = { [4] = true }
    char.guideProgress = char.guideProgress or {}
    char.guideProgress[OTHER] = 6
    return { db = db, char = char, version = sv.version }
end
local SV70 = fixture("tests/fixtures/sv_7_0.lua")
local SV80 = fixture("tests/fixtures/sv_8_0.lua")
CASES.v70 = withPlayerData(SV70)
CASES.v80 = withPlayerData(SV80)
CASES.v70damaged = SV70 and { db = damage(SV70.db, 2), char = damage(SV70.char, 2), keepProgress = false } or nil
CASES.v80damaged = SV80 and { db = damage(SV80.db, 1), char = damage(SV80.char, 1), keepProgress = false } or nil
CASES.v80damaged2 = SV80 and { db = damage(SV80.db, 2), char = damage(SV80.char, 2), keepProgress = false } or nil
CASES.corrupt = { db = "AetherGuideDB = {", char = 42, keepProgress = false }
-- Saved by a newer AetherGuide (a player who went back a version): kept as it is.
CASES.newer = SV80 and withPlayerData(SV80) or nil
if CASES.newer then CASES.newer.char.developmentSaveSchema = 99 end

local ORDER = { "fresh", "v3", "v40", "v45", "v45broken", "v50", "v50damaged", "v60damaged", "v60damaged2",
    "v70", "v80", "v70damaged", "v80damaged", "v80damaged2", "corrupt", "newer" }


------------------------------------------------------------------------------
-- Child: one game session.
------------------------------------------------------------------------------
local function child(name, svPath)
    local case = assert(CASES[name], "no case " .. tostring(name))
    if case.fromCurrent then
        local sv = assert(fixture(svPath), "no 6.0 saved variables at " .. tostring(svPath))
        case = { db = damage(sv.db, case.fromCurrent), char = damage(sv.char, case.fromCurrent), keepProgress = false }
        CASES[name] = case
    end
    dofile("tests/harness.lua")
    local UI = dofile("tests/uistub.lua")
    UI.installFull()
    local said = {}
    local realPrint = print
    local results = {}
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        said[#said + 1] = table.concat(parts, " ")
    end
    local Engine = UI.loadAddon(UI.tocFiles())
    -- The game loads saved variables after the files run, before ADDON_LOADED.
    local db = case.db
    if type(db) == "function" then db = db(Engine.settingDefs) end
    db = deepcopy(db)
    local tdb = type(db) == "table" and db or nil
    local badBool, badNum = tdb and tdb.badBoolKey, tdb and tdb.badNumKey
    if tdb then tdb.badBoolKey, tdb.badNumKey = nil, nil end
    AetherGuideDB, AetherGuideCharDB = db, deepcopy(case.char)
    local before = deepcopy(case.char)
    -- The upgrade's dry run on a copy (Resilience.lua, 9126), before login.
    local preview = Engine.Resilience and type(AetherGuideCharDB) == "table" and Engine.Resilience.PreviewUpgrade(deepcopy(AetherGuideDB) or {}, deepcopy(AetherGuideCharDB))
    UI.login()
    print = realPrint

    local function check(what, ok, detail)
        results[#results + 1] = (ok and "ok   " or "FAIL ") .. what .. ((not ok and detail) and (" (" .. tostring(detail) .. ")") or "")
    end
    local function saidAny(pattern)
        for _, line in ipairs(said) do if line:find(pattern) then return true end end
        return false
    end
    local function def(key)
        for _, d in ipairs(Engine.settingDefs) do if d.key == key then return d end end
    end

    check("loads and logs in without an error", #UI.errors == 0, table.concat(UI.errors, " | "))
    -- 11.0 (FoundationSaves.lua): saved data the add-on can't use pauses the
    -- whole add-on (Engine.saveBlocked) before anything reads it. Only data
    -- from a newer AetherGuide should do that; anything else must run.
    if name == "newer" then
        check("data from a newer AetherGuide pauses the add-on and says so", Engine.saveBlocked ~= nil and saidAny("paused"), tostring(Engine.saveBlocked))
    else
        check("the add-on runs (it didn't pause itself)", Engine.saveBlocked == nil, Engine.saveBlocked)
    end
    check("saved variables are tables", type(AetherGuideDB) == "table" and type(AetherGuideCharDB) == "table")
    -- Damaged saves may still hold the wrong kinds of values here: report
    -- them as failures rather than stopping the session.
    local cdb = type(AetherGuideCharDB) == "table" and AetherGuideCharDB or {}
    local adb = type(AetherGuideDB) == "table" and AetherGuideDB or {}
    local glass = type(adb.glass) == "table" and adb.glass or nil
    check("progress lists are tables", type(cdb.guideProgress) == "table" and type(cdb.skippedSteps) == "table")
    check("step number is a whole number from 1", type(cdb.stepIndex) == "number" and cdb.stepIndex >= 1 and cdb.stepIndex % 1 == 0, cdb.stepIndex)
    check("look settings are sane", glass and type(glass.bgAlpha) == "number" and glass.bgAlpha <= 1, glass and glass.bgAlpha or adb.glass)
    local progress = type(cdb.guideProgress) == "table" and cdb.guideProgress or {}
    local allOk = true
    for _, d in ipairs(Engine.settingDefs) do
        if adb[d.key] ~= nil and not Engine:SettingValueOK(d, adb[d.key]) then allOk = false; check("setting " .. d.key .. " is valid", false, adb[d.key]) end
    end
    check("every saved setting has a valid value", allOk)

    if case.keepProgress == false then
        check("damaged saved values were replaced, so the add-on still works", Engine:GetGuide("starter_alliance_elwynn_1_12") ~= nil)
        UI.runTimers(5)
        check("a few minutes of play after the repair cause no error", #UI.errors == 0, table.concat(UI.errors, " | "))
    elseif name == "fresh" then
        check("first run is marked", adb.firstRun ~= nil or adb.seenNews ~= nil)
        check("the new look is set", adb.lookVersion == 2 and adb.glass.themeKey == "goldtrim", adb.glass.themeKey)
        check("nothing is reported as repaired", not saidAny("repaired"))
    else
        if before.activeGuideId == GUIDE then
            check("active guide is kept", cdb.activeGuideId == GUIDE, cdb.activeGuideId)
            local g = Engine:GetActiveGuide()
            check("the active guide is loaded", g and g.id == GUIDE, g and g.id)
            local _, idx = Engine:GetActiveStep()
            check("the tracker resumes at or after the saved step", (idx or 0) >= before.guideProgress[GUIDE], idx)
        end
        for id, saved in pairs(before.guideProgress) do
            if type(id) == "string" and type(saved) == "number" and saved >= 1 and saved % 1 == 0 then
                check("progress kept for " .. id, (progress[id] or 0) >= saved, progress[id])
            end
        end
        if type(before.skippedSteps) == "table" then
            for id, list in pairs(before.skippedSteps) do
                for i in pairs(list) do
                    check("skipped step " .. i .. " of " .. id .. " kept", type(cdb.skippedSteps) == "table" and type(cdb.skippedSteps[id]) == "table" and cdb.skippedSteps[id][i] == true)
                end
            end
        end
        if type(case.db) == "table" and case.db.favoriteGuides or type(case.db) == "function" then
            local src = type(case.db) == "function" and case.db({}) or case.db
            for id in pairs(src.favoriteGuides or {}) do
                check("favorite " .. id .. " kept", (adb.favoriteGuides or {})[id] == true)
            end
        end
    end

    if name == "v3" then
        check("the old default look became Gold trim", adb.lookVersion == 2 and adb.glass.themeKey == "goldtrim", adb.glass.themeKey)
        check("own choices are kept (waypoints off)", adb.autoWaypoint == false and adb.autoPickReward == false)
        check("tracker place and lock kept", type(adb.point) == "table" and adb.point[4] == 120 and adb.locked == true)
        check("the tracker is tall enough for the chips", adb.size and adb.size.h >= 200, adb.size and adb.size.h)
        check("progress of a guide no longer shipped is kept at login", progress[GONE] == 12)
        check("save schema brought up to date", cdb.developmentSaveSchema == Engine.SAVE_SCHEMA_VERSION, cdb.developmentSaveSchema)
        check("dismissed zone prompts kept", cdb.dismissedZonePrompts[OTHER] == true)
    elseif name == "v40" then
        check("the 4.1 stars became favorites", (adb.favoriteGuides or {})[GUIDE] == true)
        check("the old per-character stars are gone", cdb.dashStars == nil)
        check("own choice kept (smart order off)", adb.smartOrder == false)
        check("recent guides kept", type(cdb.recentGuides) == "table" and #cdb.recentGuides >= 1)
    elseif name == "v45" then
        check("quiet chat on became chat helpers off", adb.chatHelpers == false and adb.quietChat == nil, tostring(adb.chatHelpers))
        check("a merged setting turned off stays off", adb.stepDanger == false and adb.referenceRisk == nil, tostring(adb.stepDanger))
        check("a merged setting left on stays on", adb.respawnTimers == true and adb.spawnSince == nil, tostring(adb.respawnTimers))
        check("a setting saved as text went back to its default", badBool == nil or adb[badBool] == def(badBool).default, badBool and tostring(adb[badBool]))
        check("a number past the top went back to its default", badNum == nil or adb[badNum] == def(badNum).default, badNum and tostring(adb[badNum]))
        check("a broken look was reset", adb.glass.bgAlpha <= 1 and adb.glass.themeKey == "goldtrim")
        check("a broken tracker place was reset", adb.point == nil or type(adb.point) == "table")
        check("saved routes that aren't routes were dropped", adb.importedGuides.broken == nil and adb.importedGuides.worse == nil)
        check("the imported route is kept and loaded", adb.importedGuides.my_route == IMPORTED and Engine:GetGuide("my_route") ~= nil)
        check("broken progress marks were removed", progress.bogus == nil and progress.half == nil and progress[42] == nil)
        check("the repairs were said in chat, once", saidAny("repaired"))
        check("the crash was noticed", saidAny("didn't close normally"))
    elseif name == "v50" then
        check("the 5.0 save schema is kept or brought up to date", cdb.developmentSaveSchema == Engine.SAVE_SCHEMA_VERSION, cdb.developmentSaveSchema)
        check("6.0 recording features stay off after the upgrade", adb.adventureLogging ~= true and adb.dungeonGroupSync ~= true, tostring(adb.adventureLogging) .. "/" .. tostring(adb.dungeonGroupSync))
        check("nothing is reported as repaired", not saidAny("repaired"))
    elseif name == "v70" or name == "v80" then
        local src = CASES[name].db
        check("the save schema is brought up to date", cdb.developmentSaveSchema == Engine.SAVE_SCHEMA_VERSION, cdb.developmentSaveSchema)
        check("the player's own setting is kept", adb[OWN_SETTING] == true, tostring(adb[OWN_SETTING]))
        local changed = {}
        for _, d in ipairs(Engine.settingDefs) do
            local was = src[d.key]
            if was ~= nil and Engine:SettingValueOK(d, was) and adb[d.key] ~= was then changed[#changed + 1] = d.key .. "=" .. tostring(adb[d.key]) end
        end
        table.sort(changed)
        check("every valid saved setting keeps its value", #changed == 0, table.concat(changed, ", "))
        local lost = {}
        for k, v in pairs(src) do
            if type(v) == "table" and next(v) ~= nil and type(adb[k]) ~= "table" then lost[#lost + 1] = k end
        end
        table.sort(lost)
        check("every saved table with something in it is still there", #lost == 0, table.concat(lost, ", "))
        check("nothing is reported as repaired", not saidAny("repaired"))
        check("the upgrade's dry run said it was supported", preview and preview.supported == true)
    elseif name == "newer" then
        check("data from a newer AetherGuide isn't upgraded", preview and preview.supported == false and cdb.developmentSaveSchema == 99, tostring(cdb.developmentSaveSchema))
    elseif name == "corrupt" then
        check("saved variables that weren't tables start afresh", type(adb.favoriteGuides) ~= "string" and cdb.stepIndex == 1, tostring(cdb.stepIndex))
    elseif name == "v45broken" then
        check("an unreadable active guide was cleared", cdb.activeGuideId == nil or type(cdb.activeGuideId) == "string", cdb.activeGuideId)
        check("a broken skip list was emptied", type(cdb.skippedSteps) == "table")
        check("progress for the guide is kept", (progress[GUIDE] or 0) >= 5, progress[GUIDE])
        check("the repairs were said in chat", saidAny("repaired") or saidAny("set aside"))
    end
    for _, r in ipairs(results) do realPrint(r) end
end

------------------------------------------------------------------------------
-- Parent: one process per case.
------------------------------------------------------------------------------
if arg and arg[1] then
    child(arg[1], arg[2])
    return
end

local passed, failed = 0, 0
print("AetherGuide: fresh install and upgrades from 3.x, 4.0, 4.5, 5.0, 7.0, 8.0, damaged 6.0, 7.0 and 8.0 data and saved variables that aren't tables")
local sv60 = os.tmpname()
os.execute("lua5.1 tools/make_sv_fixture.lua tests > " .. sv60 .. " 2>/dev/null")
for _, name in ipairs(ORDER) do
    if not CASES[name] then failed = failed + 1; print("  FAIL " .. name .. ": its saved variables are missing") end
    local p = CASES[name] and io.popen("lua5.1 tests/upgrade_test.lua " .. name .. " " .. sv60 .. " 2>&1")
    local out = p and p:read("*a") or ""; if p then p:close() end
    local any = false
    for line in out:gmatch("[^\n]+") do
        if line:match("^ok   ") then passed = passed + 1; any = true; print("  ok   " .. name .. ": " .. line:sub(6))
        elseif line:match("^FAIL ") then failed = failed + 1; any = true; print("  FAIL " .. name .. ": " .. line:sub(6))
        end
    end
    if p and not any then failed = failed + 1; print("  FAIL " .. name .. ": the session didn't run\n" .. out) end
end
os.remove(sv60)
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
