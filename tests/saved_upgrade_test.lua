-- 9.0 (9126): the saved data dry run. An upgrade is tried on a copy and the
-- changed keys are listed; the real data is only upgraded when the copy
-- upgraded cleanly and the data isn't from a newer AetherGuide.
-- Run from the repo root: lua5.1 tests/saved_upgrade_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "SavedData.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
Engine.Dashboard = nil
assert(loadfile("Resilience.lua"))("AetherGuide", {})
local R = Engine.Resilience
print("AetherGuide saved data dry run")

local function old() return { stepIndex = "3", guideProgress = { a = "2", b = 4 }, developmentSaveSchema = 1 } end

test("the preview lists the keys an upgrade would change, and touches nothing", function()
    local cdb = old()
    local p = R.PreviewUpgrade({}, cdb)
    eq(p.supported, true, "supported")
    local paths = {}
    for _, c in ipairs(p.character) do paths[c.path] = c.kind end
    eq(paths.stepIndex, "changed", "the step number becomes a number")
    eq(paths["guideProgress.a"], "changed", "so does a guide's place")
    eq(paths["guideProgress.b"], nil, "a place already right isn't listed")
    eq(paths.developmentSaveSchema, "changed", "the schema")
    eq(paths.skippedSteps, "added", "a missing table")
    eq(cdb.stepIndex, "3", "the real data is untouched")
    eq(cdb.developmentSaveSchema, 1, "still the old schema")
end)

test("data from a newer AetherGuide isn't upgraded", function()
    local cdb = old()
    cdb.developmentSaveSchema = Engine.SAVE_SCHEMA_VERSION + 1
    eq(R.PreviewUpgrade({}, cdb).supported, false, "not supported")
    AetherGuideCharDB = cdb
    eq(R.UpgradeProgress(), false, "not committed")
    eq(cdb.stepIndex, "3", "left as it was")
end)

test("an upgrade that fails on the copy is never run on the real data", function()
    local cdb = old()
    table.insert(R.UPGRADES, { id = "t_broken", run = function() error("bad upgrade") end })
    AetherGuideCharDB = cdb
    eq(R.UpgradeProgress(), false, "not committed")
    assert(R.lastPreview.error:find("t_broken", 1, true), "says which")
    eq(cdb.stepIndex, "3", "left as it was")
    table.remove(R.UPGRADES)
end)

test("a supported upgrade runs for real after its dry run", function()
    local cdb = old()
    AetherGuideCharDB = cdb
    eq(R.UpgradeProgress(), true, "committed")
    eq(cdb.stepIndex, 3, "upgraded")
    for _, c in ipairs(R.PreviewUpgrade({}, cdb).character) do
        assert(not (c.path:find("^stepIndex") or c.path:find("^guideProgress") or c.path:find("^developmentSaveSchema")),
            "a second progress upgrade would change nothing: " .. c.path)
    end
end)

test("/ag savedata preview says what would change", function()
    AetherGuideCharDB = old()
    local said = {}
    local out = AetherGuide.Out
    AetherGuide.Out = function(t) said[#said + 1] = t end
    Engine.slashCommands.savedata.fn("preview")
    AetherGuide.Out = out
    local all = table.concat(said, "\n")
    assert(all:find("This character: stepIndex (changed)", 1, true), all)
end)

H.done()
