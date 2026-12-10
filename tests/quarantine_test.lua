-- 5.0 #138 (Quarantine.lua): broken saved entries are set aside, not deleted.
-- Run from the repo root: lua5.1 tests/quarantine_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("Quarantine.lua"))("AetherGuide", {})
local Q = Engine.Quarantine
print("AetherGuide saved data check")

local function Data()
    local db = { favoriteGuides = { a = true, b = "yes", [3] = true }, fishing = "broken", profPrices = { x = {} } }
    local cdb = { guideProgress = { g1 = 4, g2 = "x" }, goals = { { kind = "level", target = 40 }, "junk", { kind = "gold", target = 1 } },
        reminders = { { at = 1, text = "a" }, nope = { at = 2 } }, notices = {} }
    return db, cdb
end

test("wrong entries are moved aside and the rest stays", function()
    local db, cdb = Data()
    local found = Q.Check(db, cdb, "Me-Realm", 100)
    eq(#found, 6, "six set aside")
    eq(db.favoriteGuides.a, true, "good favorite kept"); eq(db.favoriteGuides.b, nil, "wrong value"); eq(db.favoriteGuides[3], nil, "wrong key")
    eq(db.fishing, nil, "a list that isn't a list"); eq(db.profPrices.x ~= nil, true, "fine")
    eq(cdb.guideProgress.g1, 4, "progress kept"); eq(cdb.guideProgress.g2, nil, "broken mark")
    eq(#cdb.goals, 2, "list closed up"); eq(cdb.goals[2].kind, "gold", "order kept")
    eq(cdb.reminders.nope, nil, "named entry in a list"); eq(#cdb.reminders, 1, "reminder kept")
    eq(#db.quarantine, 6, "kept in the quarantine"); eq(db.quarantine[1].at, 100, "with the time")
    assert(Q.Summary(found):find("6 broken", 1, true))
    eq(Q.Summary({}), nil, "nothing to say")
    eq(#Q.Check(db, cdb, "Me-Realm", 101), 0, "second check finds nothing")
end)

test("restore puts entries back where they were", function()
    local db, cdb = Data()
    Q.Check(db, cdb, "Me-Realm", 100)
    eq(Q.Restore(db, cdb, "Other-Realm"), 3, "only the account's for another character")
    eq(db.fishing, "broken", "whole value back"); eq(db.favoriteGuides.b, "yes", "map entry back")
    eq(Q.Restore(db, cdb, "Me-Realm"), 3, "then this character's")
    eq(cdb.goals[2], "junk", "list entry at its old place"); eq(cdb.guideProgress.g2, "x", "progress mark back")
    eq(#db.quarantine, 0, "quarantine empty")
end)

test("a record is described in a few words", function()
    local d = Q.Describe({ where = "character", who = "Me", sub = "goals", key = 2, value = "junk" })
    eq(d, "goals[2] (Me): junk", "description")
end)

H.done()
