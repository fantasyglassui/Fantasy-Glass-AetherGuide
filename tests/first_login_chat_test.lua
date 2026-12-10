-- A new player's chat: the whole add-on loaded, a first login and the first
-- levels. Only what a new player needs reaches chat: the welcome and one
-- line on how the tracker works at login, and a level-up line only when it
-- has something to say.
-- Run from the repo root: lua5.1 tests/first_login_chat_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local said = {}
local realPrint = print
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    said[#said + 1] = table.concat(t, " ")
end
ChatFrame1.AddMessage = function(_, m) said[#said + 1] = tostring(m) end
local Engine = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; realPrint("  ok   " .. name)
    else failed = failed + 1; realPrint("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
realPrint("AetherGuide: a new player's chat")

local function Take() local out = said; said = {}; return out end
local function Has(list, text)
    for _, l in ipairs(list) do if l:find(text, 1, true) then return true end end
    return false
end

UI.login()
for _ = 1, 20 do UI.runTimers(2) end
local login = Take()

test("the first login says two things: where to start and how the tracker works", function()
    assert(#login <= 2, "too much at login:\n" .. table.concat(login, "\n"))
    assert(not Has(login, "tip:"), "no daily tip on the very first login")
end)

test("a level-up with nothing to say stays quiet", function()
    UnitLevel = function() return 3 end
    UI.fire("PLAYER_LEVEL_UP", 3)
    UI.runTimers(3)
    local out = Take()
    assert(not Has(out, "Level 3!"), table.concat(out, "\n"))
end)

test("level 10 is said once, not again as a milestone", function()
    UnitLevel = function() return 10 end
    UI.fire("PLAYER_LEVEL_UP", 10)
    UI.runTimers(3)
    local out = Take()
    assert(Has(out, "Level 10!"), table.concat(out, "\n"))
    assert(not Has(out, "milestone"), table.concat(out, "\n"))
end)

test("a death with nothing seen leaves chat alone", function()
    UI.fire("PLAYER_DEAD")
    UI.runTimers(3)
    local out = Take()
    assert(not Has(out, "what happened"), table.concat(out, "\n"))
end)

test("no Lua errors", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

realPrint(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
