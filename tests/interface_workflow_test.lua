-- 9.0 work order 28 (9261-9270): interface workflow and accessibility, with
-- the whole add-on loaded and the stand-in game API. Each test is named by
-- its roadmap id and fails without that item's change.
-- Run from the repo root: lua5.1 tests/interface_workflow_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: interface workflow and accessibility")

function UnitLevel() return 24 end
function UnitClass() return "Mage", "MAGE" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Ilsa" end end
AetherGuideDB = nil
UI.login()
local D, S, SP = E.Dashboard, E.DashboardSettings, E.SidePanel
local said = {}
local Out0, Print0 = E.Out, E.Print
local function Capture() said = {}; E.Out = function(t) said[#said + 1] = tostring(t) end; E.Print = function(_, t) said[#said + 1] = tostring(t) end end
local function Release() E.Out, E.Print = Out0, Print0 end
local function Said() return table.concat(said, "\n") end

---------------------------------------------------------------------------
test("9263 pin commands: first in Commands, in the side panel and on the home, with hints", function()
    AetherGuideDB.pinnedCommands = nil
    assert(S.SetPinned("bags", true))
    assert(S.SetPinned("/ag party", true), "a typed /ag is fine")
    local ok, why = S.SetPinned("nosuchword", true)
    eq(ok, false); eq(why, "unknown")
    eq(table.concat(S.Pins(), ","), "bags,party")
    -- The Commands section: the pinned ones first, still one row a command.
    local rows = S.Rows("commands")
    eq(rows[1].label, "/ag bags"); eq(rows[2].label, "/ag party")
    eq(rows[1].pinned, true)
    local n = 0
    for _, r in ipairs(rows) do if r.id == "cmd:party" then n = n + 1 end end
    eq(n, 1, "no second row")
    -- Hints: party needs a group; in one it doesn't say so.
    function IsInGroup() return false end
    eq(S.Availability("party", S.PinContext()), "Only does something in a group.")
    assert(rows[2].tip:find("Only does something in a group.", 1, true), rows[2].tip)
    function IsInGroup() return true end
    eq(S.Availability("party", S.PinContext()), nil)
    eq(S.Availability("keys", { combat = true }), "Waits until the fight is over.")
    eq(S.Availability("bosscard", { instance = false }), "Only does something in a dungeon or raid.")
    -- A part of AetherGuide turned off says how to turn it back on.
    local PS = E.ProductSystems
    local sys = PS:ForWord("wealth")
    if sys then
        PS:Set(sys, false)
        assert(S.Availability("wealth", {}):find("/ag setup on", 1, true), "turned off")
        PS:Set(sys, true)
    end
    -- The row's pin button toggles it.
    eq(rows[1].pin.get(), true)
    rows[1].pin.toggle()
    eq(S.IsPinned("bags"), false)
    S.SetPinned("bags", true)
    -- Running is the same as typing it.
    local got
    local was = SlashCmdList.AETHERGUIDE
    SlashCmdList.AETHERGUIDE = function(t) got = t end
    for _, r in ipairs(S.Rows("commands")) do if r.id == "cmd:party" then r.run() end end
    SlashCmdList.AETHERGUIDE = was
    eq(got, "party")
    -- The side panel: a Pinned heading, a button each, a line under one with a hint.
    function IsInGroup() return false end
    local sp = SP.PinnedRows({})
    local words, hints = {}, 0
    for _, r in ipairs(sp) do if r.word then words[#words + 1] = r.word end; if r.text and r.text:find("group", 1, true) then hints = hints + 1 end end
    eq(table.concat(words, ","), "party,bags")
    eq(hints, 1, "the hint under party")
    -- The home: a Pinned commands row with a chip each.
    local found
    for _, sec in ipairs(D.HomeSections({})) do if sec.def.id == "pinnedCommands" then found = sec end end
    assert(found and #found.items == 2, "home row")
    -- At most PIN_MAX.
    local words8 = { "next", "find", "now", "alt", "pace", "atlas", "gps", "wealth", "rares" }
    for _, w in ipairs(words8) do S.SetPinned(w, true) end
    eq(#S.Pins(), S.PIN_MAX)
    ok, why = S.SetPinned("bug", true)
    eq(ok, false); eq(why, "full")
    -- /ag panel pins and unpin.
    Capture()
    E.slashCommands.panel.fn("pins")
    E.slashCommands.panel.fn("unpin party")
    Release()
    assert(Said():find("/ag party", 1, true), Said())
    eq(S.IsPinned("party"), false)
    AetherGuideDB.pinnedCommands = nil
end)

print(("%d passed, %d failed"):format(passed, failed))
if #UI.errors > 0 then print("errors:\n" .. table.concat(UI.errors, "\n")) end
if failed > 0 then os.exit(1) end
