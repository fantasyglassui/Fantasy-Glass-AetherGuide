-- The Commands section in settings: every /ag command a player can type,
-- by topic, each with a Run button that does what typing it does.
-- Run from the repo root: lua5.1 tests/settings_commands_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("Settings: Commands")
local S = Engine.DashboardSettings

test("the section is listed and has a row for every command in /ag help", function()
    local found = false
    for _, sec in ipairs(Engine.SETTING_SECTIONS) do if sec.id == "commands" then found = true end end
    assert(found, "section")
    local rows, want = S.Rows("commands"), 0
    for _, t in ipairs(Engine.SlashHelp:Topics()) do want = want + #t.words end
    assert(#rows == want and want > 100, #rows .. " rows, " .. want .. " commands")
    for _, r in ipairs(rows) do assert(r.kind == "action" and r.label:find("^/ag ") and r.tip ~= "", r.label) end
end)

test("Run does what typing the command does", function()
    local got
    local was = SlashCmdList.AETHERGUIDE
    SlashCmdList.AETHERGUIDE = function(text) got = text end
    for _, r in ipairs(S.Rows("commands")) do if r.label == "/ag next" then r.run() end end
    SlashCmdList.AETHERGUIDE = was
    assert(got == "next", tostring(got))
end)

test("settings search finds commands", function()
    local hits = S.Search and S.Search("chronicle") or {}
    local any = false
    for _, r in ipairs(hits) do if r.id == "cmd:chronicle" then any = true end end
    assert(any, "search")
end)
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
