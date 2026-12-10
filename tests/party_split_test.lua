-- Group split warning (PartySplit.lua).
-- Run from the repo root: lua5.1 tests/party_split_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
function IsInGroup(cat) return cat ~= 2 end
local party = { "Anna", "Bo" }
function GetNumSubgroupMembers() return #party end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Me" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Party.lua", "PartySplit.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Party, PS = Engine.Party, Engine.PartySplit
print("AetherGuide group split warning")
local function from(sender, text) fire("CHAT_MSG_ADDON", "AetherGuide", text, "PARTY", sender .. "-Realm") end

test("who's away", function()
    local m = { Anna = { guideId = "g", idx = 9 }, Bo = { guideId = "g", idx = 2 }, Cy = { guideId = "x", idx = 1 },
        Di = { guideId = "g", idx = 6 }, Ed = { guideId = "x", action = "DONE" } }
    eq(table.concat(PS.Apart(m, "g", 5), "; "), "Anna is 4 steps ahead; Bo is 3 steps behind; Cy is on another guide", "apart")
end)

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 40 }),
    H.at("ACCEPT", { questId = 41 }),
    H.at("COMPLETE", { questId = 40 }),
    H.at("TURNIN", { questId = 40 }),
})

test("the next step's quest", function()
    eq(select(2, PS.NextQuestStep(guide, 2)), 3, "the objective step")
    eq(PS.NextQuestStep(guide, 1), nil, "an accept comes first")
end)

test("a line when members are far apart or miss the next quest", function()
    Engine:SelectGuide(guide.id, 2)
    eq(PS:Line(), nil, "nobody heard from yet")
    from("Anna", "S:1^" .. guide.id .. "^2^4^ACCEPT^41^10^x")
    eq(PS:Line(), nil, "together")
    H.onQuest[40] = true
    from("Anna", "A:40^0")
    local line = PS:Line()
    assert(line and line:find("Anna doesn't have Quest #40 for your next step", 1, true), tostring(line))
    from("Anna", "A:40^1")
    from("Bo", "S:1^other^7^50^COMPLETE^99^12^x")
    line = PS:Line()
    assert(line:find("Group split:", 1, true) and line:find("Bo is on another guide", 1, true), line)
    assert(not line:find("Anna", 1, true), "Anna has it now")
    Engine:SetSetting("partySplit", false)
    eq(PS:Line(), nil, "off")
    Engine:SetSetting("partySplit", true)
end)

H.done()
