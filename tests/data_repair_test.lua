-- Data repair (DataRepair.lua). Run from the repo root: lua5.1 tests/data_repair_test.lua
local H = dofile("tests/harness.lua")({ "DataRepair.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DR = Engine.DataRepair
print("Data repair tests")

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end
local defs = {
    { key = "flag", label = "Flag", default = true },
    { key = "textSize", label = "Size", default = 1, choices = { { value = 1, label = "a" }, { value = 1.5, label = "b" } } },
    { key = "word", label = "Word", default = "" },
}

test("healthy data is left alone", function()
    local db = { flag = false, textSize = 1.5, word = "x", glass = { bgAlpha = 0.5, scale = 1, borderColor = { 1, 1, 1, 1 } },
        point = { "TOPLEFT", "UIParent", "TOPLEFT", 40, -180 }, importedGuides = { a = { steps = {} } } }
    eq(#DR.RepairAccount(db, defs), 0, "no fixes")
    eq(db.flag, false, "player's choice kept"); eq(db.textSize, 1.5, "choice kept"); eq(db.glass.bgAlpha, 0.5, "look kept")
    local c = { activeGuideId = "g", stepIndex = 4, guideProgress = { g = 4 }, skippedSteps = {} }
    eq(#DR.RepairCharacter(c, function() return 10 end), 0, "no fixes")
end)

test("broken settings go back to their default", function()
    local db = { flag = "yes", textSize = 7, word = 3 }
    local fixes = DR.RepairAccount(db, defs)
    eq(#fixes, 3, "three"); eq(db.flag, true, "flag"); eq(db.textSize, 1, "choice"); eq(db.word, "", "word")
    assert(fixes[1]:find("Flag", 1, true), fixes[1])
end)

test("broken look, place, size and route lists", function()
    local db = { glass = { bgAlpha = "x", borderColor = { 1, "a", 1 } }, point = "here", size = { w = -5 },
        importedGuides = { a = { steps = {} }, b = "junk" }, recordedGuides = 5, reports = "x" }
    local fixes = DR.RepairAccount(db, {})
    eq(db.glass.bgAlpha, 0.88, "look reset"); eq(db.glass.themeKey, "goldtrim", "theme")
    eq(db.point, nil, "place reset"); eq(db.size, nil, "size reset")
    eq(db.importedGuides.a ~= nil, true, "good route kept"); eq(db.importedGuides.b, nil, "junk dropped")
    eq(type(db.recordedGuides), "table", "list again"); eq(db.reports, nil, "reports")
    eq(#fixes, 6, "each said")
end)

test("imported routes saved as route text are kept", function()
    local db = { importedGuides = { a = "AG1:a~A~General~Both~1~60~;GOTO,0,1429,40,60,Go", b = "  AG2:abc:m0:", c = "junk", d = 5 } }
    DR.RepairAccount(db, {})
    eq(db.importedGuides.a ~= nil and db.importedGuides.b ~= nil, true, "route text kept")
    eq(db.importedGuides.c == nil and db.importedGuides.d == nil, true, "junk dropped")
end)

test("broken progress", function()
    local c = { activeGuideId = 5, stepIndex = "x", guideProgress = { g = -1, h = 3, [2] = 1 }, skippedSteps = "no" }
    local fixes = DR.RepairCharacter(c)
    eq(c.activeGuideId, nil, "guide"); eq(c.stepIndex, 1, "step")
    eq(c.guideProgress.g, nil, "bad mark"); eq(c.guideProgress.h, 3, "good mark"); eq(c.guideProgress[2], nil, "bad key")
    eq(type(c.skippedSteps), "table", "list")
    eq(#fixes, 3, "said (the step goes back with the guide)")
    local d = { activeGuideId = "g", stepIndex = 99 }
    DR.RepairCharacter(d, function() return 10 end)
    eq(d.stepIndex, 11, "past the end: the guide's end")
end)

test("a crash is noticed and repairs are said once", function()
    eq(AetherGuideDB.sessionOpen, true, "session marked open at load")
    AetherGuideCharDB.stepIndex = 0
    DR.checked = false
    H.fire("ADDON_LOADED", "AetherGuide")
    eq(DR.crashed, true, "the last session never logged out")
    eq(AetherGuideCharDB.stepIndex, 1, "repaired before the tracker reads it")
    Quiet(function() Engine:FireEvent("ENGINE_READY") end)
    assert(said[1]:find("didn't close normally", 1, true), said[1])
    Quiet(function() Engine:FireEvent("ENGINE_READY") end)
    eq(#said, 0, "only once")
    H.fire("PLAYER_LOGOUT")
    eq(AetherGuideDB.sessionOpen, nil, "clean logout")
end)

test("/ag repair says when nothing is broken", function()
    Quiet(function() Engine.slashCommands.repair.fn("") end)
    assert(said[1]:find("nothing broken", 1, true), said[1])
end)

H.done()
