-- Community step tips (StepTips.lua).
-- Run from the repo root: lua5.1 tests/step_tips_test.lua
local now = 1000
function GetTime() return now end
function IsInGuild() return true end
function GetGuildInfo() return "Sky Riders" end
function GetRealmName() return "Forever" end
function Ambiguate(name) return (name:gsub("%-Forever$", "")) end
function GetNumGuildMembers() return 0 end
function UnitName() return "Me" end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
local grouped = false
function IsInGroup(cat) if cat == 2 then return false end return grouped end
local sent = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { text = text, channel = channel } end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Social.lua", "StepNotes.lua", "StepTips.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Tips, Comms = Engine.StepTips, Engine.Comms
print("AetherGuide community step tips")
local function from(sender, text, channel) fire("CHAT_MSG_ADDON", "AetherGuide", text, channel or "GUILD", sender .. "-Forever") end

local guide = H.newGuide({ H.at("ACCEPT", { questId = 10 }), H.at("COMPLETE", { questId = 10 }), H.at("TURNIN", { questId = 10 }) })
Engine:SelectGuide(guide.id, 2)
local function line() return Tips:NoteLine(guide.steps[2], guide, 2) end

test("one tip per author, newest first, capped, ours kept", function()
    local list = {}
    Tips.Put(list, "Me", "mine", 1, true)
    for i = 1, 8 do Tips.Put(list, "P" .. i, "tip " .. i, i) end
    eq(#list, Tips.PER_STEP, "capped"); eq(list[1].from, "P8", "newest first")
    local kept = false
    for _, t in ipairs(list) do if t.mine then kept = true end end
    eq(kept, true, "ours kept")
    eq(Tips.Put(list, "P8", "tip 8", 9), false, "same tip again changes nothing")
    Tips.Put(list, "P8", "better tip", 10)
    local n = 0
    for _, t in ipairs(list) do if t.from == "P8" then n = n + 1 end end
    eq(n, 1, "replaced, not added")
end)

test("tips from the guild and group show under the note, cleaned", function()
    from("Anna", "TP:1^" .. guide.id .. "^COMPLETE:10^Kill the wolves by the river, |cffff0000easy|r")
    assert(line():find("Tip from Anna: Kill the wolves by the river, cffff0000easy r", 1, true), line())
    from("Bo", "TP:1^" .. guide.id .. "^COMPLETE:10^Stranger danger", "WHISPER")
    assert(not line():find("Bo", 1, true), "whispers ignored")
    from("Cid", "TP:1^" .. guide.id .. "^COMPLETE:10^From the party", "PARTY")
    assert(line():find("Cid", 1, true), "party counts")
end)

test("muting hides someone's tips; taking one back removes it", function()
    Engine.slashCommands.tips.fn("mute anna")
    assert(not line():find("Anna", 1, true), "muted")
    Engine.slashCommands.tips.fn("unmute Anna")
    assert(line():find("Anna", 1, true), "back")
    from("Anna", "TP:1^" .. guide.id .. "^COMPLETE:10^")
    assert(not line():find("Anna", 1, true), "taken back")
end)

test("/ag tip saves and shares ours; asking a guide gets our tips back", function()
    sent = {}; Comms:Reset(); grouped = true
    Engine.slashCommands.tip.fn("Wolves respawn fast, pull one at a time")
    eq(#sent, 2, "guild and group"); eq(sent[1].channel, "GUILD", "guild"); eq(sent[2].channel, "PARTY", "group")
    assert(line():find("Your tip: Wolves respawn fast", 1, true), line())
    sent = {}; Comms:Reset()
    from("Dee", "TPQ:1^" .. guide.id)
    eq(#sent, 1, "our one tip"); assert(sent[1].text:find("COMPLETE:10%^Wolves"), sent[1].text)
    sent = {}; from("Dee", "TPQ:1^" .. guide.id)
    eq(#sent, 0, "not again within a minute")
    Engine.slashCommands.tip.fn("")
    assert(not (line() or ""):find("Your tip", 1, true), "ours removed")
    assert(pcall(Engine.slashCommands.tips.fn, ""), "/ag tips")
    grouped = false
end)

test("starting a guide asks the guild once", function()
    sent = {}; Comms:Reset()
    local g2 = H.newGuide({ H.at("ACCEPT", { questId = 20 }) })
    Engine:SelectGuide(g2.id, 1)
    local asks = 0
    for _, m in ipairs(sent) do if m.text == "TPQ:1^" .. g2.id then asks = asks + 1 end end
    eq(asks, 1, "asked once")
    Engine:SelectGuide(g2.id, 1)
    asks = 0
    for _, m in ipairs(sent) do if m.text == "TPQ:1^" .. g2.id then asks = asks + 1 end end
    eq(asks, 1, "not twice")
end)

H.done()
