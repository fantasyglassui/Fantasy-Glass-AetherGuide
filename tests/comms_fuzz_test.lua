-- Messages from other players (6.0 final #38): every kind of add-on message
-- AetherGuide listens for is sent broken, cut short, far too long, full of
-- separators, with numbers that aren't numbers, from odd senders and in a
-- flood. Nothing may raise an error, nothing may grow without limit, and a
-- message sent the right way still arrives afterwards.
-- Every feature that talks to the group is turned on first, so each handler
-- really reads what it gets. Run from the repo root: lua5.1 tests/comms_fuzz_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local realPrint = print
print = function() end
local E = UI.loadAddon(UI.tocFiles())
AetherGuideDB, AetherGuideCharDB = {}, {}
for _, def in ipairs(E.settingDefs or {}) do
    if type(def.default) == "boolean" then AetherGuideDB[def.key] = true end
end
UI.login()
IsInGroup = function() return true end
IsInRaid = function() return false end
GetNumGroupMembers = function() return 5 end
UI.errors = {}

local passed, failed = 0, 0
local function check(what, ok, detail)
    if ok then passed = passed + 1 else failed = failed + 1; realPrint("  FAIL " .. what .. (detail and (" (" .. tostring(detail) .. ")") or "")) end
end

-- The handlers Comms knows (its local table, read through its Register).
local handlers
for i = 1, 10 do
    local name, value = debug.getupvalue(E.Comms.Register, i)
    if name == "handlers" then handlers = value end
    if not name then break end
end
check("the message handlers can be listed", type(handlers) == "table")
local kinds = {}
for k in pairs(handlers or {}) do kinds[#kinds + 1] = k end
table.sort(kinds)
check("there are message kinds to try", #kinds >= 10, #kinds)

local long = ("x"):rep(255)
local PAYLOADS = {
    "", ":", "::::", "^", "^^^^", "|", ";;;", ",,,", "~", "\0", "\255\254\253", "nan", "inf", "-inf",
    "1e309", "-1", "0", "99999999999999999999", "1.5", "abc", "1:2:3:4:5:6:7:8:9:10",
    "a^1^1^", "a^0^0^x", "a^2^1^x", "a^1^999^x", "a^-1^2^x", "zz^1^2^" .. long,
    long, long .. long, ("1:"):rep(120), ("a,"):rep(120), ("^"):rep(250), ("%d"):rep(50), ("%s"):rep(50),
    "|cffff0000red|r", "|Hitem:1|h[x]|h", "\n\n\n", "true", "false", "nil", "{}",
    "1\t2\t3", "S:1:2", "R:1^1^1^R", "12345:starter_alliance_elwynn_1_12:7", ":starter_alliance_elwynn_1_12:-5:x",
}
local SENDERS = { "Other-Realm", "Other", "", "-", "Ünïcødé-Realm", ("N"):rep(60), "Other-Realm-Extra" }
local CHANNELS = { "PARTY", "RAID", "INSTANCE_CHAT", "GUILD", "WHISPER", "YELL", "BOGUS" }

local sent = 0
for _, kind in ipairs(kinds) do
    for _, payload in ipairs(PAYLOADS) do
        for ci, channel in ipairs(CHANNELS) do
            local sender = SENDERS[(ci + #payload) % #SENDERS + 1]
            UI.fire("CHAT_MSG_ADDON", E.Comms.PREFIX, kind .. ":" .. payload, channel, sender)
            sent = sent + 1
        end
    end
    UI.runTimers(1)
end
-- Values that aren't text at all, and messages for someone else.
for _, odd in ipairs({ { nil, nil }, { 5, {} }, { E.Comms.PREFIX, 12 }, { E.Comms.PREFIX, "S:x", "PARTY", 7 }, { "Other", "S:1" } }) do
    UI.fire("CHAT_MSG_ADDON", odd[1], odd[2], odd[3] or "PARTY", odd[4] or "Other-Realm")
end
UI.runTimers(3)
check(("%d broken messages of %d kinds cause no error"):format(sent, #kinds), #UI.errors == 0, table.concat(UI.errors, " | "):sub(1, 600))

-- A flood of route pieces from many senders: what's kept waiting is capped.
UI.errors = {}
for s = 1, 200 do
    for n = 1, 3 do
        UI.fire("CHAT_MSG_ADDON", E.Comms.PREFIX, ("R:t%d^%d^40^%s"):format(s, n, long:sub(1, 180)), "PARTY", "Flood" .. s)
    end
end
local _, receiving, total = E.Comms:TransferProgress()
check("route pieces from a flood of senders are capped", total <= 32 * 40, total)
check("the flood causes no error", #UI.errors == 0, table.concat(UI.errors, " | "):sub(1, 300))

-- A message sent the right way still arrives after all that.
local got
E.Comms:Register("ZZ", function(payload, sender) got = { payload, sender } end)
UI.fire("CHAT_MSG_ADDON", E.Comms.PREFIX, "ZZ:hello", "PARTY", "Friend-Realm")
check("a good message still arrives", got and got[1] == "hello" and got[2] == "Friend", got and got[2])
-- A route cut into pieces is put back together, out of order too.
local text = ("route-data-"):rep(60)
local pieces, PIECE = {}, E.Comms.MAX_LEN - 40
for i = 1, math.ceil(#text / PIECE) do pieces[#pieces + 1] = text:sub((i - 1) * PIECE + 1, i * PIECE) end
local whole
for i = #pieces, 1, -1 do
    whole = E.Comms:Collect("Friend", ("id7^%d^%d^%s"):format(i, #pieces, pieces[i])) or whole
end
check("a route in pieces, out of order, is put back together", whole == text, whole and #whole)

print = realPrint
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
