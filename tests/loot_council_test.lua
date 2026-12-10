-- Loot council helper: guild wishlists, who needs each drop, and awards.
-- Run from the repo root: lua5.1 tests/loot_council_test.lua
local server = 1700000000
function GetServerTime() return server end
function time() return server end
function IsInGuild() return true end
function GetGuildInfo() return "Sky Riders" end
function GetRealmName() return "Forever" end
function Ambiguate(name) return (name:gsub("%-Forever$", "")) end
function GetNumGuildMembers() return 3 end
function GetGuildRosterInfo(i)
    return unpack(({ { "Me-Forever", "", 4, 60 }, { "Anna-Forever", "", 0, 60 }, { "Bo-Forever", "", 4, 60 } })[i])
end
function UnitName() return "Me" end
local sent = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { text = text, channel = channel } end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Social.lua", "DungeonData.lua",
    "DungeonGear.lua", "LootCouncil.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local LC = Engine.LootCouncil
print("AetherGuide loot council helper")
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
local function from(sender, text) fire("CHAT_MSG_ADDON", "AetherGuide", text, "GUILD", sender .. "-Forever") end

test("wishlists go out in pieces", function()
    local ids = {}
    for i = 1, 30 do ids[i] = 1000 + i end
    local c = LC.Chunks(ids, 25)
    eq(#c, 2, "two messages"); eq(#LC.ParseIds(c[2]), 5, "five in the second")
    eq(#LC.Chunks({}), 1, "an empty list still says so")
end)

test("who wants it: in the raid first, then fewest items lately", function()
    local wants = { Anna = { ids = { [5] = 10 } }, Bo = { ids = { [5] = 5 } }, Cy = { ids = { [5] = 1 } }, Di = { ids = { [6] = 1 } } }
    local now = 100 * 86400
    local awards = { { name = "Bo", id = 9, at = now - 10 }, { name = "Anna", id = 9, at = 1 } }
    local who = LC.Who(wants, 5, awards, { Anna = true, Bo = true }, now)
    eq(#who, 3, "three want it")
    eq(who[1].name, "Anna", "in the raid, nothing lately"); eq(who[2].name, "Bo", "in the raid, one item lately")
    eq(who[3].name, "Cy", "not in the raid")
    eq(LC.Received(awards, "Anna", 0), 1, "an old award counts with an old cutoff")
end)

test("guild wishlists and officers' awards", function()
    from("Bo", "LW:1^1^2^ROGUE^16800,16805")
    from("Bo", "LW:1^2^2^ROGUE^18822")
    local s = LC:Store()
    eq(s.wants.Bo.ids[18822] ~= nil, true, "second piece kept"); eq(s.wants.Bo.ids[16800] ~= nil, true, "first piece kept")
    eq(s.wants.Bo.class, "ROGUE", "class")
    from("Bo", "LA:1^Bo^16800^" .. server)
    eq(#s.awards, 0, "members can't record awards")
    from("Anna", "LA:1^Bo^16800^" .. server)
    eq(#s.awards, 1, "officer's award"); eq(s.wants.Bo.ids[16800], nil, "off Bo's list")
    local line = LC:WhoLine(18822)
    assert(line:find("Bo (not here, 1 lately)", 1, true), line)
end)

test("your own wishlist is shared when asked", function()
    Engine.DungeonGear.Wishes()[19019] = { at = 5 }
    sent = {}; Engine.Comms:Reset()
    LC:SendMine()
    Engine.Comms:Pump()
    local found
    for _, m in ipairs(sent) do if m.text:find("^LW:1%^1%^1%^WARRIOR%^19019") then found = true end end
    assert(found, sent[1] and sent[1].text or "nothing sent")
    assert(LC:WhoLine(19019):find("Me", 1, true), "you're listed too")
end)

test("many wishlist requests get one answer a minute", function()
    local was = C_Timer
    local later = {}
    C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
    eq(LC:Asked(server), true, "answers the first")
    eq(LC:Asked(server + 1), false, "not again while one is coming")
    later[1]()
    eq(LC:Asked(server + 10), false, "not again within a minute")
    eq(LC:Asked(server + LC.ANSWER_GAP + 1), true, "again after a minute")
    later[2]()
    C_Timer = was
end)

H.done()
