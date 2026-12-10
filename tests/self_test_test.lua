-- 5.0 #148 (SelfTest.lua): /ag selftest, safe checks inside the game.
-- Run from the repo root: lua5.1 tests/self_test_test.lua
if arg and arg[1] == "--game" then
    -- Child: the whole add-on, logged in on a guide, then every area run.
    dofile("tests/harness.lua")
    local UI = dofile("tests/uistub.lua")
    UI.installFull()
    local Engine = UI.loadAddon(UI.tocFiles())
    AetherGuideDB = { lookVersion = 2 }
    AetherGuideCharDB = { activeGuideId = "starter_alliance_elwynn_1_12", stepIndex = 3,
        guideProgress = { starter_alliance_elwynn_1_12 = 3 }, skippedSteps = { starter_alliance_elwynn_1_12 = { [2] = true } } }
    -- The waypoint functions the stand-ins leave out (the game has them).
    UiMapPoint = UiMapPoint or { CreateFromCoordinates = function(m, x, y) return { uiMapID = m, position = { x = x, y = y } } end }
    C_Map.CanSetUserWaypointOnMap = function() return true end
    C_Map.SetUserWaypoint = C_Map.SetUserWaypoint or function() end
    UI.login()
    local ST = Engine.SelfTest
    local before = ST.ProgressKey(AetherGuideCharDB)
    local lines = {}
    local realPrint = print
    print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
    local totals = ST:Report("")
    local bad = ST:Report("nonsense")
    Engine.slashCommands.selftest.fn("questing")
    print = realPrint
    realPrint("errors=" .. #UI.errors .. " " .. table.concat(UI.errors, " | "))
    realPrint("same=" .. tostring(ST.ProgressKey(AetherGuideCharDB) == before))
    realPrint("fail=" .. tostring(totals and totals.fail) .. " pass=" .. tostring(totals and totals.pass))
    realPrint("nosuch=" .. tostring(bad == nil))
    for _, l in ipairs(lines) do if l:find("FAIL") then realPrint("failline=" .. l) end end
    return
end

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("SelfTest.lua"))("AetherGuide", {})
local ST = Engine.SelfTest
print("AetherGuide self test")

test("checks pass, fail, skip, and an error is a fail", function()
    local results, t = ST.Run({
        { name = "a", fn = function() return true end },
        { name = "b", fn = function() return false, "why" end },
        { name = "c", fn = function() return nil, "later" end },
        { name = "d", fn = function() error("boom") end },
    })
    eq(t.pass, 1, "pass"); eq(t.fail, 2, "fails"); eq(t.skip, 1, "skip")
    eq(results[2].detail, "why", "detail kept")
    assert(tostring(results[4].detail):find("boom"), "the error is the detail")
    assert(ST.Line(results[2]):find("b: why", 1, true), ST.Line(results[2]))
    eq(ST.Summary(t), "1 passed, 2 failed, 1 skipped.", "summary")
end)

test("progress key changes with any progress, not with other data", function()
    local c = { activeGuideId = "g", stepIndex = 3, guideProgress = { g = 3, h = 1 }, skippedSteps = { g = { [2] = true } } }
    local k = ST.ProgressKey(c)
    c.goals = { 1 }
    eq(ST.ProgressKey(c), k, "other data doesn't count")
    c.skippedSteps.g[4] = true
    assert(ST.ProgressKey(c) ~= k, "a skipped step counts")
    c.skippedSteps.g[4] = nil; c.guideProgress.h = 2
    assert(ST.ProgressKey(c) ~= k, "progress counts")
    eq(ST.ProgressKey(nil), "", "no data")
end)

test("missing game functions are named", function()
    local env = { C_Map = { GetBestMapForUnit = function() end }, CreateFrame = function() end }
    local miss = ST.Missing({ "CreateFrame", "C_Map.GetBestMapForUnit", "C_Map.SetUserWaypoint", "UiMapPoint.CreateFromCoordinates" }, env)
    eq(table.concat(miss, ","), "C_Map.SetUserWaypoint,UiMapPoint.CreateFromCoordinates", "the two missing")
end)

test("areas: all, one, or none", function()
    local all = ST.ChecksFor("all")
    eq(#ST.ChecksFor(nil), #all, "nil is all")
    assert(#ST.ChecksFor("map") < #all, "one area is fewer")
    for _, id in ipairs({ "core", "questing", "map", "dungeons", "professions" }) do assert(ST.ChecksFor(id), id) end
    eq(ST.ChecksFor("nope"), nil, "no such area")
end)

test("in the game: every area runs, nothing fails, progress is unchanged", function()
    local p = io.popen("lua5.1 tests/self_test_test.lua --game 2>&1")
    local out = p:read("*a"); p:close()
    assert(out:find("errors=0", 1, true), out)
    assert(out:find("same=true", 1, true), out)
    assert(out:find("fail=0", 1, true), out)
    assert(out:find("nosuch=true", 1, true), out)
end)

H.done()
