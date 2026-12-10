-- Quest marks on nameplates (NameplateQuests.lua).
-- Run from the repo root: lua5.1 tests/nameplate_quests_test.lua
local H = dofile("tests/harness.lua")({ "QuestTooltip.lua", "NameplateQuests.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local NQ = Engine.NameplateQuests
print("Nameplate quest mark tests")

C_Timer = C_Timer or {}
C_Timer.After = function(_, fn) fn() end

local log = {}
C_QuestLog.GetNumQuestLogEntries = function() return #log end
C_QuestLog.GetInfo = function(i) return log[i] end
local function setLog(quests)
    for k in pairs(log) do log[k] = nil end
    for k in pairs(H.objectives) do H.objectives[k] = nil end
    for _, q in ipairs(quests) do
        log[#log + 1] = { title = q.title, questID = q.id, isHeader = false }
        H.objectives[q.id] = q.objectives
    end
    fire("QUEST_LOG_UPDATE")
end
local function obj(text, have, need)
    return { text = text, type = "monster", numFulfilled = have, numRequired = need, finished = have >= need }
end

-- Stand-in nameplates and units.
local units = {
    nameplate1 = { name = "Kobold Vermin", guid = "Creature-0-1-0-1-6-0001" },
    nameplate2 = { name = "Defias Thug", guid = "Creature-0-1-0-1-38-0002" },
    nameplate3 = { name = "Kobold Vermin", guid = "Player-1-0ABC", player = true },
}
local function newTexture()
    local t = { shown = false }
    function t:SetTexture() end
    function t:SetSize() end
    function t:SetPoint() end
    function t:Show() self.shown = true end
    function t:Hide() self.shown = false end
    return t
end
local plates = {}
for unit in pairs(units) do
    plates[unit] = { CreateTexture = function(self) return newTexture() end }
end
C_NamePlate = { GetNamePlateForUnit = function(unit) return plates[unit] end }
UnitExists = function(u) return units[u] ~= nil end
UnitName = function(u) return units[u] and units[u].name end
UnitGUID = function(u) return units[u] and units[u].guid end
UnitIsPlayer = function(u) return units[u] and units[u].player or false end
UnitIsDead = function() return false end

local function shown(unit) local m = plates[unit].AetherGuideQuestMark; return m and m.shown or false end

H.newGuide({ H.at("ACCEPT", { questId = 7001 }) })

test("a creature you need gets a mark; others don't", function()
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 3/10", 3, 10) } } })
    fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    eq(shown("nameplate1"), true, "vermin marked")
    eq(shown("nameplate2"), false, "thug not marked")
end)

test("players never get a mark, even with a matching name", function()
    fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
    eq(shown("nameplate3"), false, "player")
end)

test("the mark goes once the objective is done", function()
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 10/10", 10, 10) } } })
    eq(shown("nameplate1"), false, "done")
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 4/10", 4, 10) } } })
    eq(shown("nameplate1"), true, "back when needed again")
end)

test("turning the setting off hides marks on screen", function()
    Engine:SetSetting("nameplateQuests", false)
    eq(shown("nameplate1"), false, "off")
    Engine:SetSetting("nameplateQuests", true)
    eq(shown("nameplate1"), true, "on")
end)

test("a removed plate loses its mark", function()
    fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    eq(shown("nameplate1"), false, "removed")
end)

test("a secret UnitIsPlayer answer gets no mark and no error", function()
    local secret = setmetatable({}, {})
    local was = UnitIsPlayer
    -- The game errors on "if secret then"; Lua can't, so check it was asked about.
    local checked = false
    _G.issecretvalue = function(v) if v == secret then checked = true end return v == secret end
    UnitIsPlayer = function() return secret end
    fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    eq(shown("nameplate1"), false, "not marked when we can't tell")
    eq(checked, true, "the answer went through Plain before any test")
    UnitIsPlayer, _G.issecretvalue = was, nil
end)

H.done()
