-- 9.0 work order 29, personal data and portability (9271-9280):
-- selective settings export with no player names (SettingsShare.lua), the
-- import preview with keep, replace and skip, the schema versions, history
-- sizes, deleting one kind, retention windows and the inventory
-- (HistoryBounds.lua, SavedData.lua), the portable guide progress snapshot
-- (PerCharacter.lua), checksums, and settings rollback points.
-- Run from the repo root: lua5.1 tests/personal_data_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteCodec.lua", "CharacterSettings.lua",
    "SettingsShare.lua", "Resilience.lua", "PerCharacter.lua", "SavedData.lua", "HistoryBounds.lua", "Housekeeping.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SS, HB, PC = Engine.SettingsShare, Engine.HistoryBounds, Engine.PortableProgress
print("AetherGuide personal data and portability")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
local said = {}
local realPrint = print
local function Capture(fn)
    said = {}
    print = function(s) said[#said + 1] = tostring(s) end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return table.concat(said, "\n")
end
local function Slash(word, rest) return Capture(function() Engine.slashCommands[word].fn(rest or "") end) end
local copied
Engine.OpenCopyText = function(_, text) copied = text end

Engine:RegisterSetting({ key = "pdMapA", section = "map", label = "Map A", default = false })
Engine:RegisterSetting({ key = "pdMapNote", section = "map", label = "Map note", default = "" })
Engine:RegisterSetting({ key = "pdShowB", section = "display", label = "Show B", default = 1 })
Engine:RegisterSetting({ key = "pdShowC", section = "display", label = "Show C", default = false })

local realUnitName = UnitName
UnitName = function(u) if u == "player" then return "Aerin" elseif u == "party1" then return "Bobbin" end return nil end
GetRealmName = function() return "Silvermoon" end

test("9271: an export holds only the sections picked, and no player's name", function()
    Engine:SetSetting("pdMapA", true)
    Engine:SetSetting("pdShowB", 3)
    Engine:SetSetting("pdMapNote", "meet Bobbin at the inn")
    AetherGuideCharDB.guideProgress = { g = 4 }
    AetherGuideCharDB.discoveryLog = { { key = "area:1:x" } }
    local text, dropped = SS:Export({ map = true })
    assert(text:find("pdMapA=b1", 1, true), text)
    assert(not text:find("pdShowB", 1, true), "display left out: " .. text)
    assert(not text:find("Bobbin", 1, true) and dropped == 1, "a value naming your group member is left out")
    assert(not text:find("guideProgress", 1, true) and not text:find("discovery", 1, true), "no history or records")
    local cats = SS.ParseCategories("map, tracker, banana", { map = true, tracker = true })
    assert(cats.map and cats.tracker, "picked")
    Slash("settings", "export display")
    assert(copied:find("pdShowB=n3", 1, true) and not copied:find("pdMapA", 1, true), copied)
    Engine:SetSetting("pdMapNote", "")
end)

test("9272: an import shows what differs; keep, replace and skip are honoured on apply", function()
    local text = SS.EncodeSealed({ pdMapA = false, pdShowB = 5, pdShowC = true, unknownKey = true }, {})
    local out = Slash("settings", "import " .. text)
    assert(out:find("would change 3 settings", 1, true) and out:find("nothing has changed yet", 1, true), out)
    eq(Engine:GetSetting("pdShowB"), 3, "nothing changed before apply")
    local rows = SS.pending.rows
    local idx = {}
    for i, r in ipairs(rows) do idx[r.key] = i end
    Slash("settings", "keep " .. idx.pdMapA)
    Slash("settings", "skip " .. idx.pdShowC)
    out = Slash("settings", "apply")
    assert(out:find("took 1 settings, kept 1 of yours, skipped 1", 1, true), out)
    eq(Engine:GetSetting("pdShowB"), 5, "replaced"); eq(Engine:GetSetting("pdMapA"), true, "kept yours"); eq(Engine:GetSetting("pdShowC"), false, "skipped")
    eq(SS.pending, nil, "done")
    out = Slash("settings", "import " .. SS.EncodeSealed({ pdShowB = 5 }, {}))
    assert(out:find("the same as yours", 1, true), out)
end)

test("9273: the schema inspector says what is read and written and what has to happen", function()
    local rows = SS.SchemaRows({}, { developmentSaveSchema = (Engine.SAVE_SCHEMA_VERSION or 0) + 1 })
    local byWhat = {}
    for _, r in ipairs(rows) do byWhat[r.what] = r end
    eq(byWhat["Settings text"].writes, "AGS2", "settings text")
    assert(byWhat["Saved progress"].state:find("newer", 1, true), byWhat["Saved progress"].state)
    rows = SS.SchemaRows({}, { developmentSaveSchema = 1 })
    for _, r in ipairs(rows) do byWhat[r.what] = r end
    if (Engine.SAVE_SCHEMA_VERSION or 0) > 1 then assert(byWhat["Saved progress"].state:find("upgraded at login", 1, true), byWhat["Saved progress"].state) end
    assert(byWhat["Guide progress snapshot"], "the snapshot format is listed")
    local out = Slash("savedata", "schema")
    assert(out:find("Settings text: writes AGS2, reads AGS1, AGS2", 1, true), out)
end)

local NOW = os.time()
local DAY = 86400

test("9274: history sizes by kind, with records and an approximate size", function()
    AetherGuideCharDB.discoveryLog = { { key = "a", name = "Goldshire" }, { key = "b" }, { key = "c" } }
    AetherGuideCharDB.travelLog = { routes = { { at = NOW, from = "x" } }, zones = {} }
    local by, total = HB:Budget()
    eq(by.exploration.entries, 3, "three finds"); assert(by.exploration.bytes > 20, "a size")
    eq(by.travel.paths["travelLog.routes"].entries, 1, "by path")
    assert(total.bytes >= by.exploration.bytes + by.travel.bytes, "totals")
    eq(HB.Size("abc"), 6, "a string's size")
    for _, rule in ipairs(HB.RULES) do
        assert(HB.CATEGORY_OF[rule.path:match("^[^.]+")], "every history has a kind: " .. rule.path)
    end
    local out = Slash("savedata", "sizes")
    assert(out:find("Exploration and story: 3 records", 1, true), out)
end)

test("9275: deleting one kind of history leaves progress, settings and your own things", function()
    AetherGuideCharDB.activeGuideId, AetherGuideCharDB.stepIndex = "g", 4
    AetherGuideCharDB.guideProgress = { g = 4 }
    AetherGuideCharDB.passport = { stamps = { { key = "zone:1" } } }
    AetherGuideCharDB.craftOrders = { list = { { item = 1 } } }
    local out = Slash("savedata", "delete explor")
    assert(out:find("confirm to go ahead", 1, true), out)
    eq(#AetherGuideCharDB.discoveryLog, 3, "not before confirm")
    out = Slash("savedata", "delete exploration confirm")
    assert(out:find("deleted Exploration and story: 4 records", 1, true), out)
    eq(AetherGuideCharDB.discoveryLog, nil, "journal gone"); eq(AetherGuideCharDB.passport.stamps, nil, "stamps gone")
    eq(AetherGuideCharDB.guideProgress.g, 4, "progress kept"); eq(AetherGuideCharDB.activeGuideId, "g", "guide kept")
    eq(Engine:GetSetting("pdShowB"), 5, "settings kept"); eq(#AetherGuideCharDB.travelLog.routes, 1, "another kind kept")
    eq(HB:DeleteCategory("yours"), nil, "things you set up aren't deleted here")
    eq(#AetherGuideCharDB.craftOrders.list, 1, "orders kept")
end)

test("9276: a retention window ages out dated records sooner; exemptions are explained", function()
    AetherGuideCharDB.travelLog = { routes = { { at = NOW - 40 * DAY }, { at = NOW - DAY } }, zones = {} }
    AetherGuideCharDB.routeBusy = { a = { at = NOW - 40 * DAY }, b = { at = NOW - DAY } }
    HB:PruneAll(AetherGuideDB, AetherGuideCharDB, NOW)
    eq(#AetherGuideCharDB.travelLog.routes, 2, "two years by default: both kept")
    eq(AetherGuideCharDB.routeBusy.a ~= nil, true, "map entry kept")
    local out = Slash("savedata", "keep 30")
    eq(Engine:GetSetting("historyKeepDays"), 30, "the window")
    HB:PruneAll(AetherGuideDB, AetherGuideCharDB, NOW)
    eq(#AetherGuideCharDB.travelLog.routes, 1, "the 40-day-old route went")
    eq(AetherGuideCharDB.routeBusy.a, nil, "the old map entry went"); assert(AetherGuideCharDB.routeBusy.b, "the new one stays")
    eq(AetherGuideCharDB.guideProgress.g, 4, "progress is never aged out")
    assert(out:find("kept for 30 days", 1, true) and out:find("Never removed by age", 1, true), out)
    out = Slash("savedata", "keep 12")
    assert(out:find("pick one of", 1, true), out)
    Engine:SetSetting("historyKeepDays", 730)
end)

local function Steps(...)
    local out = {}
    for i, q in ipairs({ ... }) do out[i] = { action = "ACCEPT", questId = q, zoneMapId = 1429, x = 50, y = 50, stepId = "s" .. q } end
    return out
end

test("9277: a progress snapshot holds stable ids and is checked against the guides here", function()
    local g = { id = "pd_guide", title = "PD", category = "Complete Campaign (12-60)", steps = Steps(1, 2, 3) }
    assert(Engine:RegisterGuide(g))
    AetherGuideCharDB.guideProgress = { pd_guide = 2, gone_guide = 5 }
    AetherGuideCharDB.activeGuideId, AetherGuideCharDB.stepIndex = nil, nil
    local text = PC:Export()
    assert(text:sub(1, 5) == "AGP1:", text)
    assert(text:find("pd_guide|2|id%3As2", 1, true), text)
    assert(not text:find("Aerin", 1, true) and not text:find("Silvermoon", 1, true), "no names")
    -- The guide gains a step at the front: the place is found again.
    g.steps = Steps(9, 1, 2, 3)
    local plan = PC:Plan(text)
    eq(plan.counts.moved, 1, "moved"); eq(plan.rows[1].to, 3, "its new place")
    AetherGuideCharDB.guideProgress.pd_guide = 1
    eq(PC:Apply(plan), 1, "taken"); eq(AetherGuideCharDB.guideProgress.pd_guide, 3, "the matching place")
    -- The step is gone: not taken.
    g.steps = Steps(1, 3)
    plan = PC:Plan(text)
    eq(plan.counts.changed, 1, "changed"); eq(PC:Apply(plan), 0, "nothing taken")
    local out = Slash("savedata", "progress import " .. text)
    assert(out:find("0 places match", 1, true) and out:find("1 gone because the guide changed", 1, true), out)
    g.steps = Steps(1, 2, 3)
end)

test("9278: a damaged export is refused before anything is taken", function()
    local text = PC:Export()
    local bad = text:gsub("pd_guide", "pd_guidf")
    local rows, why = PC.Decode(bad)
    eq(rows, nil, "refused"); eq(why, "corrupt", "the checksum")
    eq(PC.Decode(text:sub(1, #text - 2)), nil, "cut short")
    local s = SS.EncodeSealed({ pdShowB = 2 }, {})
    local damaged = s:gsub("n2", "n9")
    local plan, why2 = SS:Plan(damaged)
    eq(plan, nil, "a damaged settings text"); eq(why2, "corrupt", "why")
    local out = Slash("settings", "import " .. damaged)
    assert(out:find("checksum doesn't match", 1, true), out)
    eq(Engine:GetSetting("pdShowB"), 5, "nothing taken")
    local old = SS:Plan("AGS1:pdShowB=n2")
    eq(old.checked, false, "an older text is read but marked unchecked")
end)

test("9279: the inventory lists every kind kept, where, its switch and how to copy or delete it", function()
    local inv = HB:Inventory()
    local paths = {}
    for _, r in ipairs(inv) do for _, p in ipairs(r.paths or {}) do paths[p] = r.id end end
    for _, rule in ipairs(HB.RULES) do assert(paths[rule.path], "in the inventory: " .. rule.path) end
    local ex
    for _, r in ipairs(inv) do if r.id == "exploration" then ex = r end end
    eq(ex.export, "/ag journal export", "how to copy it")
    local out = Slash("savedata", "inventory")
    assert(out:find("AetherGuideDB", 1, true) and out:find("AetherGuideCharDB", 1, true), out)
    assert(out:find("Settings.", 1, true) and out:find("/ag settings export", 1, true) and out:find("/ag savedata progress export", 1, true), out)
    assert(out:find("Delete it: /ag savedata delete exploration", 1, true), out)
    assert(not out:find("Delete it: /ag savedata delete yours", 1, true), "your own things aren't offered for deletion")
end)

test("9280: rollback points are bounded and restore every setting or none", function()
    AetherGuideDB.settingsPoints = nil
    Engine:SetSetting("pdShowB", 7)
    Slash("settings", "point before tests")
    Engine:SetSetting("pdShowB", 8)
    Engine:SetSetting("pdShowC", true)
    local out = Slash("settings", "restore 1")
    assert(out:find("settings restored", 1, true), out)
    eq(Engine:GetSetting("pdShowB"), 7, "back"); eq(Engine:GetSetting("pdShowC"), false, "back to its default")
    -- All or nothing: one value failing puts every one back.
    Engine:SetSetting("pdShowB", 9)
    Engine:SetSetting("pdShowC", true)
    local real = Engine.SetSetting
    Engine.SetSetting = function(self, key, v) if key == "pdShowC" then error("boom") end return real(self, key, v) end
    local ok = SS:Restore(1)
    Engine.SetSetting = real
    eq(ok, false, "failed")
    eq(Engine:GetSetting("pdShowB"), 9, "nothing half done"); eq(Engine:GetSetting("pdShowC"), true, "as it was")
    for i = 1, 8 do SS:AddPoint("p" .. i) end
    eq(#SS:Points(), SS.MAX_POINTS, "bounded")
    eq(SS:Points()[SS.MAX_POINTS].label, "p8", "newest last")
    out = Slash("settings", "points")
    assert(out:find("5. p8", 1, true), out)
end)

UnitName = realUnitName
H.done()
