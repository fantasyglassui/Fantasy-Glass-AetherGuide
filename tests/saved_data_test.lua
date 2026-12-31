-- Smaller saved data (SavedData.lua). Run from the repo root: lua5.1 tests/saved_data_test.lua
local H = dofile("tests/harness.lua")({ "Dates.lua", "SavedData.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SD = Engine.SavedData
print("Saved data tests")

local DAY = 86400
local NOW = 2000000000

test("empty leftovers go, real progress stays", function()
    local cdb = { activeGuideId = "a",
        skippedSteps = { a = { [3] = true, [4] = false }, b = {} },
        guideProgress = { a = 12 }, pathProgress = { c = {} } }
    local out = SD:Trim(nil, cdb, { a = true, b = true, c = true }, NOW)
    eq(cdb.skippedSteps.a[3], true, "a real skip kept"); eq(cdb.skippedSteps.a[4], nil, "a false mark goes")
    eq(cdb.skippedSteps.b, nil, "empty list goes"); eq(cdb.pathProgress.c, nil, "empty table goes")
    eq(cdb.guideProgress.a, 12, "progress kept")
    eq(out.empty, 3, "counted")
end)

-- 11.0 (SavedData.lua): time since login or an absent guide pack no longer
-- authorizes removal. Progress for a guide no pack has, unopened for years,
-- is kept with its date, and nothing is counted as let go.
test("a guide no pack has, unopened for half a year, is kept with its date", function()
    local cdb = { activeGuideId = "here", guideProgress = { gone = 5, gone_recent = 6, installed = 7, here = 1 },
        guideSeen = { gone = NOW - 200 * DAY, gone_recent = NOW - 10 * DAY, installed = NOW - 900 * DAY, here = NOW - 900 * DAY } }
    local out = SD:Trim(nil, cdb, { installed = true }, NOW)
    eq(cdb.guideProgress.gone, 5, "old and uninstalled: kept")
    eq(cdb.guideProgress.gone_recent, 6, "recent: kept, the pack may come back")
    eq(cdb.guideProgress.installed, 7, "installed: always kept")
    eq(cdb.guideProgress.here, 1, "the guide you're on: always kept")
    eq(cdb.guideSeen.gone, NOW - 200 * DAY, "its date is kept as it was")
    eq(cdb.guideSeen.installed, NOW - 900 * DAY, "an installed guide's date is kept as it was")
    eq(out.guides, 0, "nothing counted as let go")
end)

test("a guide never dated starts its clock now instead of going", function()
    local cdb = { guideProgress = { old = 3 } }
    SD:Trim(nil, cdb, {}, NOW)
    eq(cdb.guideProgress.old, 3, "kept"); eq(cdb.guideSeen.old, NOW, "dated")
end)

-- 11.0: characters not seen for a year stay in /ag alts too.
test("characters not seen for a year stay in /ag alts", function()
    local db = { characters = { ["Old-Realm"] = { updated = NOW - 400 * DAY }, ["Me-Realm"] = { updated = NOW - 400 * DAY },
        ["Recent-Realm"] = { updated = NOW - 30 * DAY }, ["Undated-Realm"] = {} } }
    local out = SD:Trim(db, nil, nil, NOW, "Me-Realm")
    eq(type(db.characters["Old-Realm"]), "table", "old alt kept")
    eq(db.characters["Old-Realm"].updated, NOW - 400 * DAY, "old alt kept as it was")
    eq(db.characters["Me-Realm"] ~= nil, true, "me")
    eq(db.characters["Recent-Realm"] ~= nil, true, "recent")
    eq(db.characters["Undated-Realm"] ~= nil, true, "no date: kept")
    eq(out.alts, 0, "nothing counted as let go")
end)

test("settings, routes and pins are never touched", function()
    local db = { importedGuides = { x = {} }, recordedGuides = {}, myPins = {}, quietChat = false }
    SD:Trim(db, {}, {}, NOW)
    eq(type(db.importedGuides.x), "table", "imported"); eq(type(db.recordedGuides), "table", "recorded")
    eq(type(db.myPins), "table", "pins"); eq(db.quietChat, false, "setting")
end)

test("logging out tidies and /ag savedata says what went", function()
    AetherGuideCharDB.skippedSteps = { z = {} }
    H.fire("PLAYER_LOGOUT")
    eq(AetherGuideCharDB.skippedSteps.z, nil, "tidied")
    eq(type(AetherGuideDB.lastTrim), "table", "noted")
    local said
    local real = print; print = function(s) said = s end
    Engine.slashCommands.savedata.fn("")
    print = real
    eq(said:find("1 empty leftovers", 1, true) ~= nil, true, said)
end)

H.done()
