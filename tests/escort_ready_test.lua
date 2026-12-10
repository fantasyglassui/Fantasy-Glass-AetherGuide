-- Party ready check for escorts (EscortReady.lua).
-- Run from the repo root: lua5.1 tests/escort_ready_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
local grouped, leader = true, true
function IsInGroup(cat) if cat == 2 then return false end return grouped end
local party = { "Anna", "Bo" }
function GetNumSubgroupMembers() return grouped and #party or 0 end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Me" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function UnitIsGroupLeader(u) return u == "player" and leader end
function UnitIsGroupAssistant() return false end
local checks = 0
function DoReadyCheck() checks = checks + 1 end
local onQuest = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "Escorts.lua",
    "Comms.lua", "Party.lua", "GroupBar.lua", "EscortReady.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local ER, GB = Engine.EscortReady, Engine.GroupBar
print("AetherGuide escort ready check")

Engine.GuidanceData = { zoneLevels = {}, escorts = { [219] = true } }
C_QuestLog.IsUnitOnQuest = function(unit, q) return onQuest[unit] == true end

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 219 }),
    H.at("COMPLETE", { questId = 219 }),
    H.at("ACCEPT", { questId = 7 }),
})

test("the text", function()
    eq(ER.Text({ "Bo" }, false), "Escort: everyone needs the quest before it starts. Missing: Bo.", "missing")
    eq(ER.Text({}, true), "Escort: take it once everyone is here; a ready check helps.", "accept")
    eq(ER.Text(nil, false), "Escort: check everyone is ready before you start it.", "all there")
end)

test("the line names who doesn't have the escort quest", function()
    Engine:SelectGuide(guide.id, 2)
    H.onQuest[219] = true
    onQuest.party1 = true
    local line = ER:Line(guide.steps[2])
    assert(line and line:find("Missing: Bo.", 1, true), tostring(line))
    eq(ER:Line(guide.steps[3]), nil, "not an escort")
    grouped = false
    eq(ER:Line(guide.steps[2]), nil, "solo")
    grouped = true
end)

test("the leader gets a ready check button; it only runs on click", function()
    Engine:SelectGuide(guide.id, 1)
    local function ids()
        local out = {}
        for _, d in ipairs(GB:Visible()) do out[#out + 1] = d.id end
        return table.concat(out, ",")
    end
    eq(ids(), "escortReady", "shown")
    eq(checks, 0, "not run by itself")
    GB:Visible()[1].click()
    eq(checks, 1, "ran on click")
    eq(ids(), "", "rests")
    now = now + ER.REST
    leader = false
    eq(ids(), "", "not the leader")
    leader = true
    eq(ids(), "escortReady", "back")
    Engine:SetSetting("escortReady", false)
    eq(ids(), "", "off")
    Engine:SetSetting("escortReady", true)
end)

H.done()
