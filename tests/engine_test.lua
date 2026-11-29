-- Engine tests. Run from the repo root with Lua 5.1: lua5.1 tests/engine_test.lua
-- Loads Registry.lua and Core.lua against a small stand-in for the WoW API,
-- then checks step filters and the newer step types.

---------------------------------------------------------------------------
-- Stand-in WoW API
---------------------------------------------------------------------------
local frames = {}
function CreateFrame()
    local f = { events = {}, scripts = {} }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:RegisterUnitEvent(e) self.events[e] = true end
    function f:SetScript(name, fn) self.scripts[name] = fn end
    table.insert(frames, f)
    return f
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then
            f.scripts.OnEvent(f, event, ...)
        end
    end
end

local player = { class = "WARRIOR", race = "Human", faction = "Alliance", level = 10, map = 1429, x = 0.5, y = 0.5 }
local items, completedQuests, onQuest, readyQuests, objectives = {}, {}, {}, {}, {}
local rewardTaken, numChoices, dialogQuestId = nil, 0, nil

function UnitClass() return "Warrior", player.class end
function UnitRace() return "Human", player.race end
function UnitFactionGroup() return player.faction end
function UnitLevel() return player.level end
function IsShiftKeyDown() return false end
function PlaySound() end
function GetQuestID() return dialogQuestId end
function GetNumQuestChoices() return numChoices end
function GetQuestReward(i) rewardTaken = i end
function geterrorhandler() return function(msg) error(msg, 2) end end

C_QuestLog = {
    IsOnQuest = function(q) return onQuest[q] == true end,
    IsQuestFlaggedCompleted = function(q) return completedQuests[q] == true end,
    ReadyForTurnIn = function(q) return readyQuests[q] == true end,
    IsComplete = function(q) return readyQuests[q] == true end,
    GetQuestObjectives = function(q) return objectives[q] or {} end,
}
C_Item = { GetItemCount = function(id) return items[id] or 0 end }
C_Map = {
    GetBestMapForUnit = function() return player.map end,
    GetPlayerMapPosition = function() return { x = player.x, y = player.y } end,
    -- One continent; 1 map unit = 1000 yards.
    GetWorldPosFromMapPos = function(_, pos) return 0, { x = pos.x * 1000, y = pos.y * 1000 } end,
    CanSetUserWaypointOnMap = function() return false end,
}

---------------------------------------------------------------------------
-- Load the engine
---------------------------------------------------------------------------
for _, file in ipairs({ "Registry.lua", "Core.lua" }) do
    local chunk = assert(loadfile(file))
    chunk("AetherGuide", {})
end
local Engine = AetherGuide
fire("ADDON_LOADED", "AetherGuide")
fire("PLAYER_LOGIN")

---------------------------------------------------------------------------
-- Tiny test runner
---------------------------------------------------------------------------
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("  ok   " .. name)
    else
        failed = failed + 1
        print("  FAIL " .. name .. "\n       " .. tostring(err))
    end
end
local function eq(actual, expected, what)
    if actual ~= expected then
        error(("%s: expected %s, got %s"):format(what or "value", tostring(expected), tostring(actual)), 2)
    end
end
local function activeIdx() return select(2, Engine:GetActiveStep()) end

local guideCount = 0
local function newGuide(steps)
    guideCount = guideCount + 1
    local g = { id = "test_" .. guideCount, title = "Test " .. guideCount, steps = steps }
    assert(Engine:RegisterGuide(g))
    return g
end
local function at(action, extra)
    local s = { action = action, zoneMapId = 1429, x = 50, y = 50 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

---------------------------------------------------------------------------
-- Tests
---------------------------------------------------------------------------
print("AetherGuide engine tests")

test("class filter skips another class's first step", function()
    local g = newGuide({ at("ACCEPT", { questId = 1, class = "MAGE" }), at("ACCEPT", { questId = 2 }) })
    Engine:SelectGuide(g.id, 1)
    eq(activeIdx(), 2, "active step")
end)

test("class filter accepts a list that includes the player's class", function()
    local g = newGuide({ at("ACCEPT", { questId = 3, class = { "MAGE", "WARRIOR" } }), at("ACCEPT", { questId = 4 }) })
    Engine:SelectGuide(g.id, 1)
    eq(activeIdx(), 1, "active step")
end)

test("advancing and going back both skip filtered steps", function()
    local g = newGuide({
        at("ACCEPT", { questId = 5 }),
        at("TRAIN", { class = "PRIEST" }),
        at("ACCEPT", { questId = 6, race = "Orc" }),
        at("ACCEPT", { questId = 7 }),
    })
    Engine:SelectGuide(g.id, 1)
    Engine:AdvanceStep()
    eq(activeIdx(), 4, "after Next")
    Engine:PreviousStep()
    eq(activeIdx(), 1, "after Prev")
end)

test("GRIND completes once the player reaches the level", function()
    local g = newGuide({ at("GRIND", { level = 12 }), at("ACCEPT", { questId = 8 }) })
    player.level = 11
    Engine:SelectGuide(g.id, 1)
    Engine:EvaluateProgress()
    eq(activeIdx(), 1, "at level 11")
    fire("PLAYER_LEVEL_UP", 12)
    eq(activeIdx(), 2, "after reaching 12")
    player.level = 12
end)

test("BUY completes when enough of the item is in bags", function()
    local g = newGuide({ at("BUY", { itemId = 159, count = 10 }), at("ACCEPT", { questId = 9 }) })
    items[159] = 4
    Engine:SelectGuide(g.id, 1)
    Engine:EvaluateProgress()
    eq(activeIdx(), 1, "with 4")
    items[159] = 10
    fire("BAG_UPDATE_DELAYED")
    eq(activeIdx(), 2, "with 10")
end)

test("TRAIN completes when the trainer window closes", function()
    local g = newGuide({ at("TRAIN"), at("ACCEPT", { questId = 10 }) })
    Engine:SelectGuide(g.id, 1)
    fire("QUEST_LOG_UPDATE")
    eq(activeIdx(), 1, "before trainer")
    fire("TRAINER_CLOSED")
    eq(activeIdx(), 2, "after trainer")
end)

test("FLY completes when the flight map opens", function()
    local g = newGuide({ at("FLY"), at("ACCEPT", { questId = 11 }) })
    Engine:SelectGuide(g.id, 1)
    fire("TAXIMAP_OPENED")
    eq(activeIdx(), 2, "after flight master")
end)

test("HEARTH SET waits for binding, not for using the hearthstone", function()
    local g = newGuide({ at("HEARTH", { hearth = "SET" }), at("ACCEPT", { questId = 12 }) })
    Engine:SelectGuide(g.id, 1)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8690)
    eq(activeIdx(), 1, "after using hearthstone")
    fire("HEARTHSTONE_BOUND")
    eq(activeIdx(), 2, "after binding")
end)

test("HEARTH (use) completes on the hearthstone cast", function()
    local g = newGuide({ at("HEARTH"), at("ACCEPT", { questId = 13 }) })
    Engine:SelectGuide(g.id, 1)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 133)
    eq(activeIdx(), 1, "after another spell")
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8690)
    eq(activeIdx(), 2, "after hearthstone")
end)

test("a flag from one step doesn't complete a later step of the same type", function()
    local g = newGuide({ at("TRAIN"), at("TRAIN"), at("ACCEPT", { questId = 14 }) })
    Engine:SelectGuide(g.id, 1)
    fire("TRAINER_CLOSED")
    eq(activeIdx(), 2, "second trainer step stays active")
end)

test("TRAVEL completes on arrival within the radius", function()
    local g = newGuide({ at("TRAVEL", { x = 60, y = 50, radius = 20 }), at("ACCEPT", { questId = 15 }) })
    player.x, player.y = 0.50, 0.50 -- 100 yards away
    Engine:SelectGuide(g.id, 1)
    Engine:EvaluateProgress()
    eq(activeIdx(), 1, "100 yards out")
    player.x = 0.59 -- 10 yards away
    Engine:EvaluateProgress()
    eq(activeIdx(), 2, "10 yards out")
end)

test("TRAVEL on another continent never completes", function()
    local g = newGuide({ at("TRAVEL", { zoneMapId = 9999 }), at("ACCEPT", { questId = 16 }) })
    local orig = C_Map.GetWorldPosFromMapPos
    C_Map.GetWorldPosFromMapPos = function(map, pos) return map == 9999 and 1 or 0, { x = pos.x * 1000, y = pos.y * 1000 } end
    player.x, player.y = 0.5, 0.5
    Engine:SelectGuide(g.id, 1)
    Engine:EvaluateProgress()
    C_Map.GetWorldPosFromMapPos = orig
    eq(activeIdx(), 1, "different continent")
end)

test("quest reward is picked per class, with a DEFAULT fallback", function()
    eq(Engine:GetRewardChoice({ rewardByClass = { WARRIOR = 3, DEFAULT = 1 } }, 3), 3, "warrior pick")
    eq(Engine:GetRewardChoice({ rewardByClass = { MAGE = 2, DEFAULT = 1 } }, 3), 1, "default pick")
    eq(Engine:GetRewardChoice({ reward = 2 }, 3), 2, "plain reward")
    eq(Engine:GetRewardChoice({ reward = 5 }, 3), nil, "out of range")
    eq(Engine:GetRewardChoice({}, 3), nil, "no pick")
end)

test("QUEST_COMPLETE takes the picked reward on a TURNIN step", function()
    local g = newGuide({ at("TURNIN", { questId = 17, rewardByClass = { WARRIOR = 2 } }) })
    Engine:SelectGuide(g.id, 1)
    dialogQuestId, numChoices, rewardTaken = 17, 3, nil
    fire("QUEST_COMPLETE")
    eq(rewardTaken, 2, "reward index")
end)

test("QUEST_COMPLETE leaves the choice to the player without a pick", function()
    local g = newGuide({ at("TURNIN", { questId = 18 }) })
    Engine:SelectGuide(g.id, 1)
    dialogQuestId, numChoices, rewardTaken = 18, 3, nil
    fire("QUEST_COMPLETE")
    eq(rewardTaken, nil, "reward index")
end)

test("quest steps still work: ACCEPT, COMPLETE, TURNIN", function()
    local g = newGuide({ at("ACCEPT", { questId = 19 }), at("COMPLETE", { questId = 19 }), at("TURNIN", { questId = 19 }) })
    Engine:SelectGuide(g.id, 1)
    onQuest[19] = true
    fire("QUEST_ACCEPTED", 19)
    eq(activeIdx(), 2, "after accept")
    readyQuests[19] = true
    fire("QUEST_LOG_UPDATE")
    eq(activeIdx(), 3, "after objectives")
end)

test("COMPLETE with an objective name finishes when that objective is done", function()
    local g = newGuide({
        at("COMPLETE", { questId = 21, objective = "Okra" }),
        at("COMPLETE", { questId = 21 }),
    })
    onQuest[21] = true
    objectives[21] = {
        { text = "Stringy Vulture Meat: 2/8", finished = false },
        { text = "Okra: 1/3", finished = false },
    }
    Engine:SelectGuide(g.id, 1)
    Engine:EvaluateProgress()
    eq(activeIdx(), 1, "okra not done")
    objectives[21][2] = { text = "Okra: 3/3", finished = true }
    fire("QUEST_LOG_UPDATE")
    eq(activeIdx(), 2, "okra done, rest of quest still open")
    readyQuests[21] = true
    fire("QUEST_LOG_UPDATE")
    eq(Engine:GetActiveStep(), nil, "whole quest done")
end)

test("validator flags bad GRIND, BUY and class values", function()
    newGuide({ at("GRIND"), at("BUY"), at("ACCEPT", { questId = 20, class = "PIRATE" }) })
    local report = Engine:ValidateAllGuides()
    local text = table.concat(report.issues, "\n")
    assert(text:find("GRIND step needs a level", 1, true), "GRIND issue missing")
    assert(text:find("BUY step needs an itemId", 1, true), "BUY issue missing")
    assert(text:find("Unknown class 'PIRATE'", 1, true), "class issue missing")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
