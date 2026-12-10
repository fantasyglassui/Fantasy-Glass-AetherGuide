-- 5.0 #104 (TrackerLayout.lua, TrackerOptions.lua): your tracker, your way.
-- Run from the repo root: lua5.1 tests/tracker_layout_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "TrackerOptions.lua", "TrackerLayout.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local TL, T = Engine.TrackerLayout, Engine.TrackerOptions
print("AetherGuide tracker layout")

test("which lines under the step show", function()
    local lines = { "a", "b", "c" }
    eq(#TL.PickLines(lines, "all"), 3, "all")
    local two = TL.PickLines(lines, "two")
    eq(#two, 2, "first two"); eq(two[2], "b", "in order")
    eq(#TL.PickLines({ "a" }, "two"), 1, "fewer than two")
    eq(#TL.PickLines(lines, "none"), 0, "none")
    eq(#TL.PickLines(lines, "all", true), 0, "minimal mode shows none")
    eq(#TL.PickLines(nil, "all"), 0, "no lines")
end)

test("step number and quest level before the title", function()
    eq(TL.Title("Wolves", { index = 12, level = 14 }, {}), "Wolves", "both off")
    eq(TL.Title("Wolves", { index = 12, level = 14 }, { numbers = true }), "12. Wolves", "number")
    eq(TL.Title("Wolves", { index = 12, level = 14 }, { level = true }), "[14] Wolves", "level")
    eq(TL.Title("Wolves", { index = 12, level = 14 }, { numbers = true, level = true }), "12. [14] Wolves", "both")
    eq(TL.Title("Wolves", { index = 12 }, { level = true }), "Wolves", "no known level")
end)

test("how see-through the tracker is", function()
    eq(T.Alpha({ tracker = true }, {}), 1, "nothing on")
    eq(T.Alpha({ tracker = true, mouseOver = false }, { fadeWhenAway = true }), T.AWAY_ALPHA, "faded when away")
    eq(T.Alpha({ tracker = true, mouseOver = true }, { fadeWhenAway = true }), 1, "full when pointed at")
    eq(T.Alpha({ tracker = false }, { fadeWhenAway = true }), 1, "the arrow doesn't fade when away")
    eq(T.Alpha({ tracker = true, combat = true }, { combatFade = true, fadeWhenAway = true }), T.COMBAT_ALPHA, "combat fades most")
    eq(T.Alpha({ combat = true }, {}), 1, "combat fade off")
end)

test("hidden in combat", function()
    eq(T.ShouldHide({ combat = true }, { hideInCombat = true }), true, "in combat")
    eq(T.ShouldHide({ combat = true }, {}), false, "setting off")
    eq(T.ShouldHide({}, { hideInCombat = true }), false, "out of combat")
end)

test("folding down when left alone", function()
    eq(TL.ShouldCollapse({ idle = 70 }, 60), true, "a minute alone")
    eq(TL.ShouldCollapse({ idle = 30 }, 60), false, "not yet")
    eq(TL.ShouldCollapse({ idle = 999 }, 0), false, "never")
    eq(TL.ShouldCollapse({ idle = 999, compact = true }, 60), false, "already slim")
    eq(TL.ShouldCollapse({ idle = 999, mouseOver = true }, 60), false, "you're pointing at it")
    eq(TL.ShouldCollapse({ idle = 999, shown = false }, 60), false, "hidden")
end)

test("presets set several settings at once", function()
    eq(TL.Preset("nonsense"), nil, "unknown preset")
    eq(TL:ApplyPreset("detailed"), true, "detailed")
    eq(Engine:GetSetting("trackerUpcoming"), 5, "five upcoming")
    eq(Engine:GetSetting("trackerStepNumbers"), true, "numbers")
    eq(Engine:GetSetting("trackerWidth"), 480, "wide")
    eq(AetherGuideDB.size.w, 480, "the width is applied")
    eq(TL:UpcomingCount(), 5, "the tracker reads it")
    TL:ApplyPreset("compact")
    eq(TL:UpcomingCount(), 1, "one upcoming")
    eq(#TL:NoteLines({ "a", "b" }), 0, "no extra lines")
    eq(Engine:GetSetting("fadeWhenAway"), true, "fades")
    TL:ApplyPreset("STANDARD")
    eq(Engine:GetSetting("trackerNoteLines"), "all", "all lines")
    eq(Engine:GetSetting("trackerAutoCollapse"), 0, "never folds")
end)

test("/ag tracker", function()
    local cmd = Engine.slashCommands and Engine.slashCommands.tracker
    assert(cmd, "registered")
    local fn = type(cmd) == "table" and (cmd.fn or cmd.handler or cmd[1]) or cmd
    fn("detailed")
    eq(Engine:GetSetting("trackerQuestLevel"), true, "preset from the command")
    fn("")
    fn("banana")
end)

H.done()
