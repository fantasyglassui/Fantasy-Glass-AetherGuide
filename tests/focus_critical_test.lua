-- Focus mode keeps the critical Hardcore alerts (6.0 final #35): danger,
-- low health, patrol, elite and death-risk lines stay on the tracker, and the
-- pull and low-health chat alerts still print, while everything else is
-- hidden. Non-Hardcore characters get the plain focus mode as before.
-- Run from the repo root: lua5.1 tests/focus_critical_test.lua
local realPrint = print
local said = {}
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    said[#said + 1] = table.concat(t, " ")
end
local stack = "Interface/AddOns/AetherGuide/Core.lua:1: in function <x>"
debugstack = function() return stack end

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuietChat.lua", "TrackerLayout.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
for _, f in ipairs({ "Personal.lua", "FocusMode.lua" }) do assert(loadfile(f))("AetherGuide", {}) end
AetherGuideDB = AetherGuideDB or {}
local wrapped = print -- the quiet-chat wrapper around the stand-in
print = realPrint
print("AetherGuide focus mode critical alerts")

local TL, FM, Q = Engine.TrackerLayout, Engine.FocusMode, Engine.QuietChat
local hardcore = true
Engine.SafeWay = { IsHardcore = function() return hardcore end }

-- One provider per kind: the critical ones and some tips.
for _, def in ipairs({
    { "tipA", "A tip", 10 }, { "danger", "Danger nearby: wolf", 11 }, { "tipB", "Another tip", 12 },
    { "hardcoreProfile", "Hardcore: low health", 13 }, { "patrolWarning", "Patrols near here: elite", 14 },
    { "stepDanger", "Danger: high", 15 }, { "dangerEvidence", "You nearly died here", 16 },
    { "safeWayOut", "Safe way out: back", 17 },
}) do
    Engine:RegisterNoteLine(def[1], function() return def[2] end, def[3])
end
local CRITICAL = 6

local function Shown()
    local lines = Engine:GetNoteLines({}, {}, 1)
    return TL:NoteLines(lines)
end

test("the pure picker keeps the critical lines whatever the mode says", function()
    local lines = { "a", "b", "c", "d", critical = { [2] = true, [4] = true } }
    eq(#TL.PickLines(lines, "none", true, true), 2, "none + critical")
    eq(#TL.PickLines(lines, "none", true, false), 0, "none, not kept")
    eq(#TL.PickLines(lines, "all", false, false), 4, "all")
    local two = TL.PickLines(lines, "two", false, true)
    eq(table.concat(two, ","), "a,b,d", "first two plus critical, in order")
    eq(#TL.PickLines({ "a", "b" }, "none", false, true), 0, "no critical marks")
end)

test("note lines are marked critical by provider", function()
    local lines = Engine:GetNoteLines({}, {}, 1)
    local n = 0
    for _ in pairs(lines.critical) do n = n + 1 end
    eq(n, CRITICAL, "six critical lines")
    eq(#lines, 8, "all eight lines")
end)

test("without focus mode nothing changes", function()
    eq(#Shown(), 8, "all the lines")
end)

test("focus mode, Hardcore: only the critical lines stay", function()
    Engine:SetSetting("focusMode", true)
    local shown = Shown()
    eq(#shown, CRITICAL, "six lines")
    for _, l in ipairs(shown) do assert(not l:find("tip", 1, true), "a tip got through: " .. l) end
    local text = table.concat(shown, "|")
    assert(text:find("low health", 1, true) and text:find("Patrols", 1, true) and text:find("Danger nearby", 1, true), text)
    assert(text:find("nearly died", 1, true) and text:find("Safe way out", 1, true), text)
end)

test("focus mode, not Hardcore: plain focus mode, no lines", function()
    hardcore = false
    eq(#Shown(), 0, "none")
    hardcore = true
end)

test("minimal mode alone (no focus): Hardcore keeps the danger lines (9055), others see none", function()
    Engine:SetSetting("focusMode", false)
    Engine:SetSetting("minimalMode", true)
    eq(#Engine:GetNoteLines({}, {}, 1), CRITICAL, "the danger lines")
    hardcore = false
    eq(#Engine:GetNoteLines({}, {}, 1), 0, "nothing")
    hardcore = true
    Engine:SetSetting("minimalMode", false)
end)

test("focus mode ends: the lines are back", function()
    eq(#Shown(), 8, "all the lines")
end)

test("chat: the danger alert prints in focus mode for Hardcore, tips don't", function()
    Engine:SetSetting("focusMode", true)
    eq(Engine:GetSetting("chatHelpers"), false, "chat tips are held back")
    print = wrapped
    said = {}
    AetherGuide.Out("a tip")
    Engine:PrintCritical("pulled too much")
    hardcore = false
    Engine:PrintCritical("not hardcore, so held back")
    hardcore = true
    print = realPrint
    eq(#said, 1, "only the danger alert got through: " .. table.concat(said, " / "))
    eq(said[1], "pulled too much", "the alert")
    Engine:SetSetting("focusMode", false)
end)

H.done()
