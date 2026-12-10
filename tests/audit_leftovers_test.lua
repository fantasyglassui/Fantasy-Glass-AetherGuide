-- 4.5 audit leftovers done in 5.0: the terrain cache, the tracker's note
-- lines between position updates, merged settings and the chat helpers
-- switch, and the one text-language helper.
-- Run from the repo root: lua5.1 tests/audit_leftovers_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) assert(a == b, (what or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a)) end
print("AetherGuide: 4.5 audit leftovers")

test("the terrain cache keeps the eight most recently used maps", function()
    local R = Engine.ReferenceWorld
    R.decoded, R.decodeClock = {}, 0
    Engine.ReferenceMapPacks = Engine.ReferenceMapPacks or {}
    for mid = 9001, 9012 do R:RegisterTerrainCompressed(mid, 1, { 0, 0, 1, 1 }, "abcdefgh", "AAAAAAAAA") end
    for mid = 9001, 9008 do assert(R:Zone(mid), "decodes " .. mid) end
    eq(R:TerrainMemory(), 8, "eight kept")
    R:Zone(9001)                          -- used again: now the newest
    R:Zone(9009)                          -- one more: the oldest (9002) goes
    eq(R:TerrainMemory(), 8, "still eight")
    assert(R.decoded[9001] and not R.decoded[9002], "least recently used dropped")
end)

test("low-resource mode keeps three", function()
    local R = Engine.ReferenceWorld
    local was = Engine.IsLowResource
    Engine.IsLowResource = function() return true end
    R:Zone(9010)
    eq(R:TerrainMemory(), 3, "shrunk to three")
    assert(R.decoded[9010], "the new one is kept")
    Engine.IsLowResource = was
end)

test("note lines aren't rebuilt on every position update", function()
    local cache = Engine.trackerNoteLines
    assert(cache, "tracker cache")
    local step = { action = "TRAVEL", note = "x" }
    cache.dirty, cache.step, cache.lines = true, nil, nil
    local calls = 0
    Engine:RegisterNoteLine("zzCount", function() calls = calls + 1; return "counted" end, 99)
    local get = Engine.GetActiveStep
    Engine.GetActiveStep = function() return step, 1, { id = "g", steps = { step } } end
    local now = 1000
    local gt = GetTime; GetTime = function() return now end
    local function run() Engine.TrackerNoteLinesFor(step) end
    for i = 1, 6 do now = now + 0.5; run() end
    eq(calls, 1, "built once for six position updates")
    Engine.MarkNoteLinesDirty()
    now = now + 0.5; run()
    eq(calls, 2, "rebuilt after a change")
    Engine:FireEvent("SETTING_CHANGED", "x")
    run()
    eq(calls, 3, "rebuilt after a setting changes")
    now = now + 6; run()
    eq(calls, 4, "and again after a few seconds, for countdowns")
    Engine.TrackerNoteLinesFor(step, true)
    eq(calls, 5, "a full tracker refresh rebuilds them")
    GetTime = gt; Engine.GetActiveStep = get
    for i, p in ipairs(Engine.noteProviders) do if p.id == "zzCount" then table.remove(Engine.noteProviders, i) break end end
end)

test("merged settings move over: off stays off", function()
    local db = { referenceRisk = false, stepDanger = true, spawnSince = true, respawnTimers = true,
        escortStartCheck = false, escortHelper = true, quietChat = true, chatHelpers = true }
    local char = { ownSettings = { quietChat = false, spawnSince = false } }
    Engine:MigrateMergedSettings(db, char)
    eq(db.stepDanger, false, "danger warnings off")
    eq(db.respawnTimers, true, "respawn timers kept on")
    eq(db.escortHelper, false, "escort helper off")
    eq(db.chatHelpers, false, "quiet chat on is chat helpers off")
    for _, k in ipairs({ "referenceRisk", "spawnSince", "escortStartCheck", "quietChat" }) do eq(db[k], nil, k .. " removed") end
    eq(char.ownSettings.respawnTimers, false, "a character's own settings too")
    eq(char.ownSettings.chatHelpers, nil, "quiet chat off changes nothing")
end)

test("old keys read and write the setting that replaced them", function()
    Engine:SetSetting("chatHelpers", true)
    eq(Engine:GetSetting("quietChat"), false, "quiet chat reads off")
    Engine:SetSetting("quietChat", true)
    eq(Engine:GetSetting("chatHelpers"), false, "quiet chat on turns chat helpers off")
    eq(Engine.QuietChat:On(), true, "chat is quiet")
    Engine:SetSetting("chatHelpers", true)
    Engine:SetSetting("spawnSince", false)
    eq(Engine:GetSetting("respawnTimers"), false, "spawnSince writes respawn timers")
    Engine:SetSetting("respawnTimers", true)
    eq(Engine:GetSetting("referenceRisk"), Engine:GetSetting("stepDanger"), "referenceRisk reads the danger score")
    for _, k in ipairs({ "referenceRisk", "spawnSince", "escortStartCheck", "quietChat" }) do
        local n = 0
        for _, d in ipairs(Engine.settingDefs) do if d.key == k then n = n + 1 end end
        eq(n, 0, k .. " isn't a setting of its own any more")
    end
end)

test("one text language for words, fonts and dates", function()
    local was = Engine.LOCALE
    Engine.LOCALE = "deDE"
    eq(Engine:TextLocale(), "deDE", "follows Engine.LOCALE")
    Engine.LOCALE = was
    eq(Engine:TextLocale(), was, "back")
end)

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then os.exit(1) end
