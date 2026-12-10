-- Party loot reminder (PartyLoot.lua).
-- Run from the repo root: lua5.1 tests/party_loot_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
local grouped = true
function IsInGroup(cat) if cat == 2 then return false end return grouped end
local party = { "Anna", "Bo" }
function GetNumSubgroupMembers() return grouped and #party or 0 end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Me" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { text = text, channel = channel } end,
}

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Party.lua", "PartyLoot.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Comms, Party, PL = Engine.Comms, Engine.Party, Engine.PartyLoot
print("AetherGuide party loot reminder")
local function from(sender, text) fire("CHAT_MSG_ADDON", "AetherGuide", text, "PARTY", sender .. "-Realm") end

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 30 }),
    H.at("COMPLETE", { questId = 30 }),
})
Engine:SelectGuide(guide.id, 2)
H.onQuest[30] = true
H.objectives[30] = {
    { type = "item", numFulfilled = 3, numRequired = 8 },
    { type = "monster", numFulfilled = 0, numRequired = 5 },
}

test("item objectives are added up", function()
    eq(select(2, PL.ItemCounts(H.objectives[30])), 8, "need")
    eq((PL.ItemCounts(H.objectives[30])), 3, "have")
    eq(PL.ItemCounts({ { type = "monster", numFulfilled = 1, numRequired = 5 } }), nil, "no items")
end)

test("nothing is sent until you choose to share", function()
    sent = {}
    from("Anna", "S:1^" .. guide.id .. "^2^2^COMPLETE^30^10^x")
    eq(PL:Send(), false, "off by default")
    for _, m in ipairs(sent) do assert(not m.text:find("^PL:"), "nothing sent") end
    Engine:SetSetting("partyLootShare", true)
    sent = {}
    PL:Resend()
    local found
    for _, m in ipairs(sent) do if m.text == "PL:1^30^3/8" then found = m end end
    assert(found, "sent once on")
    eq(found.channel, "PARTY", "to the group")
    eq(PL:Send(), false, "not again while nothing changed")
    Engine:SetSetting("partyLootShare", false)
end)

test("who still needs items shows under the step", function()
    from("Anna", "PL:1^30^5/8")
    from("Bo", "PL:1^30^8/8")
    from("Zed", "PL:1^30^1/8")
    from("Anna", "PL:1^30^9/8") -- nonsense is ignored
    local line = PL:NoteLine(guide.steps[2])
    assert(line and line:find("Still need quest items: Anna 5/8.", 1, true), tostring(line))
    assert(not line:find("let them loot", 1, true), "we still need ours")
    H.objectives[30][1].numFulfilled = 8
    line = PL:NoteLine(guide.steps[2])
    assert(line:find("You have yours; let them loot first.", 1, true), line)
    Engine:SetSetting("partyLootLine", false)
    eq(PL:NoteLine(guide.steps[2]), nil, "off")
    Engine:SetSetting("partyLootLine", true)
end)

test("old counts and other quests don't show", function()
    eq(PL.Line({ Anna = { quest = 31, have = 1, need = 2, time = 0 } }, 30, false, 10), nil, "other quest")
    eq(PL.Line({ Anna = { quest = 30, have = 1, need = 2, time = 0 } }, 30, false, PL.EXPIRE + 1), nil, "too old")
end)

H.done()
