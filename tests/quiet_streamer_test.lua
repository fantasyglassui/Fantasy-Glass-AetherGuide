-- Quiet chat (QuietChat.lua) and streamer mode (Streamer.lua).
-- Run from the repo root: lua5.1 tests/quiet_streamer_test.lua
local realPrint = print
local said = {}
-- A stand-in print that remembers, installed before the add-on wraps it.
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    said[#said + 1] = table.concat(parts, " ")
end
local ourPrint = print
local handlerSet = false
getprinthandler = function() return print end
setprinthandler = function() handlerSet = true end
SlashCmdList = { AETHERGUIDE = function(msg) AetherGuide.Out("answer to " .. tostring(msg)) end }

local H = dofile("tests/harness.lua")({ "Panels.lua", "Accessibility.lua", "Fonts.lua", "QuietChat.lua", "Streamer.lua" })
local Engine = H.Engine
local Q, S = Engine.QuietChat, Engine.Streamer
-- Test output goes straight to the terminal.
local function out(s) io.write(s, "\n") end
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; out("  ok   " .. name)
    else failed = failed + 1; out("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
out("Quiet chat and streamer mode tests")

local OURS = "Interface/AddOns/AetherGuide/Core.lua:120: in function <...>\n[C]: in function 'print'"
local THEIRS = "Interface/AddOns/OtherAddon/Main.lua:5: in function <...>"

test("who is printing: AetherGuide files, packs, but not other add-ons", function()
    eq(Q.FromUs(OURS), true, "engine")
    eq(Q.FromUs("Interface\\AddOns\\AetherGuide_Campaign\\x.lua:1:"), true, "a pack")
    eq(Q.FromUs(THEIRS), false, "another add-on")
    eq(Q.FromUs("Interface/AddOns/AetherGuide/QuietChat.lua:70: in function"), false, "our own handler doesn't count")
    eq(Q.FromUs(nil), false, "no stack")
end)

test("off: everything shows", function()
    said = {}
    AetherGuide.Out("hello")
    eq(said[1], "hello", "shown")
end)

test("on: our messages stop, other add-ons' still show", function()
    Engine:SetSetting("quietChat", true)
    said = {}
    AetherGuide.Out("ours")
    print("theirs")
    eq(#said, 1, "one line"); eq(said[1], "theirs", "theirs")
end)

test("on: answers to /ag commands and fix-it messages still show", function()
    said = {}
    SlashCmdList.AETHERGUIDE("help")
    Q:Say("how to fix it")
    eq(said[1], "answer to help", "slash answer")
    eq(said[2], "how to fix it", "Say")
    Engine:SetSetting("quietChat", false)
end)

test("streamer mode: bigger outlined tracker text, solid background, quiet chat", function()
    local fs = { font = { "Fonts\\FRIZQT__.TTF", 12, "" } }
    function fs:GetFont() return self.font[1], self.font[2], self.font[3] end
    function fs:SetFont(p, s, f) self.font = { p, s, f } end
    function fs:GetTextColor() return 1, 1, 1 end
    function fs:SetTextColor() end
    local frame = {}
    function frame:SetBackdropColor(...) self.bg = { ... } end
    Engine.trackerParts = { frame = frame, noteText = fs }
    local restored = 0
    Engine.SyncExternalGlassTheme = function() restored = restored + 1 end
    Engine:SetSetting("streamerMode", true)
    eq(fs.font[2], 16, "12 * 1.3")
    eq(fs.font[3], "OUTLINE", "outlined")
    eq(frame.bg[4], S.BACKGROUND_ALPHA, "solid")
    eq(Q:On(), true, "quiet chat comes with it")
    Engine:SetSetting("streamerMode", false)
    eq(fs.font[2], 12, "size back")
    eq(fs.font[3], "", "no outline")
    eq(restored, 1, "theme put back")
    eq(Q:On(), false, "chat back")
end)

test("/ag streamer switches it", function()
    Engine.slashCommands.streamer.fn("")
    eq(S:On(), true, "on")
    Engine.slashCommands.streamer.fn("")
    eq(S:On(), false, "off")
end)

test("the game's print and print handler are never replaced", function()
    eq(print, ourPrint, "print untouched")
    eq(handlerSet, false, "no print handler set")
end)

print = realPrint
out(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
