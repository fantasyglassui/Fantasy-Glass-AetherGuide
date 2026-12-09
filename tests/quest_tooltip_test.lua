-- Quest needs on tooltips (QuestTooltip.lua).
-- Run from the repo root: lua5.1 tests/quest_tooltip_test.lua
local H = dofile("tests/harness.lua")({ "QuestTooltip.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local QT = Engine.QuestTooltip
print("Quest tooltip tests")

-- A quest log the stand-in game can list.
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
local function obj(text, kind, have, need, finished)
    return { text = text, type = kind, numFulfilled = have, numRequired = need, finished = finished or false }
end

local function fakeTooltip()
    local t = { added = {} }
    function t:AddLine(text) self.added[#self.added + 1] = text end
    function t:Show() end
    return t
end

test("IdFromGUID reads creature and object IDs", function()
    local id, kind = QT.IdFromGUID("Creature-0-1465-0-2105-448-000043F59F")
    eq(id, 448, "creature id"); eq(kind, "unit", "creature kind")
    id, kind = QT.IdFromGUID("GameObject-0-1465-0-2105-3657-000043F59F")
    eq(id, 3657, "object id"); eq(kind, "object", "object kind")
    eq(QT.IdFromGUID("Player-1465-0ABCDEF"), nil, "players have none")
    eq(QT.IdFromGUID(nil), nil, "nil")
end)

test("ObjectiveName strips counts both ways round", function()
    eq(QT.ObjectiveName("Kobold Vermin slain: 3/10"), "kobold vermin", "count at the end")
    eq(QT.ObjectiveName("3/10 Kobold Vermin slain"), "kobold vermin", "count first")
    eq(QT.ObjectiveName("Goretusk Liver: 2/8"), "goretusk liver", "item")
end)

test("a kill objective named like the creature gets a line", function()
    H.newGuide({ H.at("ACCEPT", { questId = 7001 }) })
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 3/10", "monster", 3, 10) } } })
    local lines = QT:Lines("Kobold Vermin", nil, "unit")
    eq(#lines, 1, "one line")
    eq(lines[1]:find("Kobold Camp Cleanup", 1, true) ~= nil, true, "quest title")
    eq(lines[1]:find("3/10, 7 to go", 1, true) ~= nil, true, "count and what's left: " .. lines[1])
end)

test("no line when only part of the name matches", function()
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 3/10", "monster", 3, 10) } } })
    eq(#QT:Lines("Kobold", nil, "unit"), 0, "partial name")
    eq(#QT:Lines("Kobold Vermin Boss", nil, "unit"), 0, "longer name")
    eq(#QT:Lines("Kobold Vermin", nil, "object"), 0, "objects don't match kill objectives")
end)

test("finished objectives and quests not in the log get no line", function()
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 10/10", "monster", 10, 10, true) } } })
    eq(#QT:Lines("Kobold Vermin", nil, "unit"), 0, "finished")
    setLog({})
    eq(#QT:Lines("Kobold Vermin", nil, "unit"), 0, "empty log")
end)

test("route mobs and mobIds name what drops a quest item", function()
    Engine:SelectGuide(H.newGuide({
        H.at("ACCEPT", { questId = 22 }),
        H.at("COMPLETE", { questId = 22, objectiveType = "item", objectiveSlot = 1,
            mobs = { "Goretusk", "Bellygrub" }, mobIds = { 157 } }),
    }).id)
    setLog({ { id = 22, title = "Goretusk Liver Pie", objectives = { obj("Goretusk Liver: 2/8", "item", 2, 8) } } })
    local lines = QT:Lines("Bellygrub", nil, "unit")
    eq(#lines, 1, "by name")
    eq(lines[1]:find("Goretusk Liver 2/8, 6 to go", 1, true) ~= nil, true, "item and count: " .. lines[1])
    eq(#QT:Lines("Young Goretusk", 157, "unit"), 1, "by creature ID")
    eq(#QT:Lines("Young Goretusk", 158, "unit"), 0, "other creature")
end)

test("route objects and objectIds work for objects", function()
    Engine:SelectGuide(H.newGuide({
        H.at("COMPLETE", { questId = 151, objects = "Sack of Oats", objectIds = { 3657 } }),
    }).id)
    setLog({ { id = 151, title = "Poor Old Blanchy", objectives = { obj("Handful of Oats: 0/8", "item", 0, 8) } } })
    eq(#QT:Lines("Sack of Oats", nil, "object"), 1, "object by name (one objective left)")
    eq(#QT:Lines("Something", 3657, "object"), 1, "object by ID")
    eq(#QT:Lines("Sack of Oats", nil, "unit"), 0, "a creature of that name isn't the object")
end)

test("route step without an objective is only sure with one objective left", function()
    Engine:SelectGuide(H.newGuide({ H.at("COMPLETE", { questId = 300, mobs = { "Murloc Forager" } }) }).id)
    setLog({ { id = 300, title = "Two Things", objectives = {
        obj("Murloc Fin: 1/5", "item", 1, 5), obj("Crawler Leg: 0/4", "item", 0, 4) } } })
    eq(#QT:Lines("Murloc Forager", nil, "unit"), 0, "two open objectives: unsure")
    setLog({ { id = 300, title = "Two Things", objectives = {
        obj("Murloc Fin: 5/5", "item", 5, 5, true), obj("Crawler Leg: 0/4", "item", 0, 4) } } })
    eq(#QT:Lines("Murloc Forager", nil, "unit"), 1, "one open objective: sure")
end)

test("named objective that doesn't match the game's text gives no line", function()
    Engine:SelectGuide(H.newGuide({ H.at("COMPLETE", { questId = 301, objective = "Okra", mobs = { "Farmer" } }) }).id)
    setLog({ { id = 301, title = "Veggies", objectives = { obj("Gemüse: 0/4", "item", 0, 4) } } })
    eq(#QT:Lines("Farmer", nil, "unit"), 0, "unsure")
end)

test("Decorate adds lines, but not when the game already shows quest progress or it's off", function()
    Enum = { TooltipDataLineType = { QuestObjective = 8, QuestTitle = 17, QuestPlayer = 18 } }
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 3/10", "monster", 3, 10) } } })
    local tt = fakeTooltip()
    QT:Decorate(tt, "Kobold Vermin", "Creature-0-1-0-1-6-0000", "unit", { lines = { { type = 2 } } })
    eq(#tt.added, 1, "added")
    tt = fakeTooltip()
    QT:Decorate(tt, "Kobold Vermin", nil, "unit", { lines = { { type = 2 }, { type = 8 } } })
    eq(#tt.added, 0, "game shows it already")
    Engine:SetSetting("questTooltips", false)
    tt = fakeTooltip()
    QT:Decorate(tt, "Kobold Vermin", nil, "unit", nil)
    eq(#tt.added, 0, "setting off")
    Engine:SetSetting("questTooltips", true)
    Enum = nil
end)

test("OnUnit reads the unit under the mouse and skips players", function()
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 3/10", "monster", 3, 10) } } })
    local tt = fakeTooltip()
    function tt:GetUnit() return "Kobold Vermin", "mouseover" end
    GameTooltip = tt
    UnitName = function() return "Kobold Vermin" end
    UnitGUID = function() return "Creature-0-1-0-1-6-0000" end
    UnitIsPlayer = function() return false end
    QT.OnUnit(tt, nil)
    eq(#tt.added, 1, "creature")
    UnitIsPlayer = function() return true end
    tt.added = {}
    QT.OnUnit(tt, nil)
    eq(#tt.added, 0, "player")
    QT.OnUnit(fakeTooltip(), nil) -- another tooltip: ignored, no error
    GameTooltip, UnitName, UnitGUID, UnitIsPlayer = nil, nil, nil, nil
end)

test("secret names and GUIDs (newer game builds) are left alone, not an error", function()
    -- A secret value errors when you index it, like the game's.
    local secret = setmetatable({}, { __index = function() error("attempt to index a secret string value") end })
    _G.issecretvalue = function(v) return v == secret end
    local tt = fakeTooltip()
    function tt:GetUnit() return "?", "mouseover" end
    GameTooltip = tt
    UnitName = function() return secret end
    UnitGUID = function() return secret end
    UnitIsPlayer = function() return false end
    QT.OnUnit(tt, { guid = secret })
    eq(#tt.added, 0, "nothing added")
    QT.OnObject(tt, { guid = secret, lines = { { leftText = secret } } })
    eq(#tt.added, 0, "nothing added for an object")
    eq(QT.IdFromGUID(secret), nil, "no id")
    GameTooltip, UnitName, UnitGUID, UnitIsPlayer, _G.issecretvalue = nil, nil, nil, nil, nil
end)

test("a secret unit token: no unit calls, the tooltip data still works", function()
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 3/10", "monster", 3, 10) } } })
    local secretUnit = setmetatable({}, { __index = function() error("attempt to index a secret value") end })
    _G.issecretvalue = function(v) return v == secretUnit end
    local tt = fakeTooltip()
    function tt:GetUnit() return "Kobold Vermin", secretUnit end
    GameTooltip = tt
    -- The game errors when a secret unit token reaches these.
    local function refuse(u) if u == secretUnit then error("Secret values are only allowed during untainted execution") end end
    UnitIsPlayer = function(u) refuse(u); return false end
    UnitName = function(u) refuse(u); return "Kobold Vermin" end
    UnitGUID = function(u) refuse(u); return "Creature-0-1-0-1-6-0000" end
    QT.OnUnit(tt, { guid = "Creature-0-1-0-1-6-0000", lines = { { leftText = "Kobold Vermin" } } })
    eq(#tt.added, 1, "the creature's quest line, from the tooltip data")
    tt.added = {}
    QT.OnUnit(tt, { guid = "Player-1-0000ABCD", lines = { { leftText = "Somebody" } } })
    eq(#tt.added, 0, "a player, told from the GUID")
    GameTooltip, UnitName, UnitGUID, UnitIsPlayer, _G.issecretvalue = nil, nil, nil, nil, nil
end)

test("the quest log is read once until it changes", function()
    setLog({ { id = 7001, title = "Kobold Camp Cleanup", objectives = { obj("Kobold Vermin slain: 3/10", "monster", 3, 10) } } })
    local reads = 0
    local real = C_QuestLog.GetInfo
    C_QuestLog.GetInfo = function(i) reads = reads + 1; return real(i) end
    QT:Lines("Kobold Vermin", nil, "unit")
    QT:Lines("Kobold Vermin", nil, "unit")
    eq(reads, 1, "cached")
    fire("QUEST_LOG_UPDATE")
    QT:Lines("Kobold Vermin", nil, "unit")
    eq(reads, 2, "read again after a change")
    C_QuestLog.GetInfo = real
end)

H.done()
