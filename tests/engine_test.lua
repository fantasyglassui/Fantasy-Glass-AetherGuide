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
function PlaySound() end
function GetQuestID() return dialogQuestId end
function GetNumQuestChoices() return numChoices end
function GetQuestReward(i) rewardTaken = i end

-- Quest reward choices: { link = { id, classID, subclassID, equipLoc, stats, price } }
local rewardChoices = {}
function GetQuestItemLink(kind, i) return kind == "choice" and rewardChoices[i] and rewardChoices[i].link or nil end
local function choiceByLink(link)
    for _, c in ipairs(rewardChoices) do if c.link == link then return c end end
end
C_Item_GetItemInfoInstant = function(link)
    local c = choiceByLink(link)
    if not c then return nil end
    return c.id, "type", "subtype", c.equipLoc or "INVTYPE_CHEST", 0, c.classID, c.subclassID
end
function GetItemStats(link) local c = choiceByLink(link); return c and c.stats end
function GetItemInfo(link)
    local c = choiceByLink(link)
    if not c then return nil end
    return link, link, 2, 20, c.req or 1, "", "", 1, c.equipLoc, 0, c.price or 0
end

-- Quest givers: gossip and the older greeting window.
local shiftDown = false
function IsShiftKeyDown() return shiftDown end
local gossip = { active = {}, available = {} }
local picked = {}
C_GossipInfo = {
    GetActiveQuests = function() return gossip.active end,
    GetAvailableQuests = function() return gossip.available end,
    SelectActiveQuest = function(q) picked[#picked + 1] = "turnin:" .. q end,
    SelectAvailableQuest = function(q) picked[#picked + 1] = "accept:" .. q end,
    SelectOption = function(o) picked[#picked + 1] = "option:" .. o end,
}
function AcceptQuest() picked[#picked + 1] = "AcceptQuest" end
function CompleteQuest() picked[#picked + 1] = "CompleteQuest" end
function IsQuestCompletable() return true end

function geterrorhandler() return function(msg) error(msg, 2) end end

C_QuestLog = {
    IsOnQuest = function(q) return onQuest[q] == true end,
    IsQuestFlaggedCompleted = function(q) return completedQuests[q] == true end,
    ReadyForTurnIn = function(q) return readyQuests[q] == true end,
    IsComplete = function(q) return readyQuests[q] == true end,
    GetQuestObjectives = function(q) return objectives[q] or {} end,
}
C_Item = { GetItemCount = function(id) return items[id] or 0 end,
           GetItemInfoInstant = function(link) return C_Item_GetItemInfoInstant(link) end }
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
for _, file in ipairs({ "Registry.lua", "Foundation.lua", "FoundationSaves.lua", "JourneyState.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "Rewards.lua", "Travel.lua", "Gear.lua" }) do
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

-- v11 (11.0.0): multi-choice rewards start in manual mode. The guide's pick
-- is only a recommendation until the player opts in (/ag rewards, which sets
-- rewardConsent and autoPickReward together); with consent it is taken when
-- the equipment advice agrees, and never when the two disagree.
local function said(fn)
    local lines, orig = {}, Engine.Print
    Engine.Print = function(_, msg) lines[#lines + 1] = tostring(msg) end
    local ok, err = pcall(fn)
    Engine.Print = orig
    assert(ok, err)
    return table.concat(lines, "\n")
end

test("QUEST_COMPLETE takes the picked reward on a TURNIN step", function()
    local g = newGuide({ at("TURNIN", { questId = 17, rewardByClass = { WARRIOR = 2 } }) })
    player.class = "WARRIOR"
    rewardChoices = {
        { id = 171, classID = 4, subclassID = 1, stats = { ITEM_MOD_INTELLECT_SHORT = 5 } },
        { id = 172, classID = 4, subclassID = 3, stats = { ITEM_MOD_STRENGTH_SHORT = 5 } },
        { id = 173, classID = 4, subclassID = 2, stats = { ITEM_MOD_AGILITY_SHORT = 1 } },
    }
    for _, c in ipairs(rewardChoices) do c.link = "item:" .. c.id end
    eq(Engine:PickBestReward(3), 2, "the equipment advice agrees with the guide")
    -- Manual by default: the guide's pick is said, not taken.
    Engine:SetRewardConsent(false)
    Engine:SelectGuide(g.id, 1)
    dialogQuestId, numChoices, rewardTaken = 17, 3, nil
    local text = said(function() fire("QUEST_COMPLETE") end)
    eq(rewardTaken, nil, "no reward without consent")
    assert(text:find("item:172", 1, true), "the guide's pick is recommended: " .. text)
    -- With consent, the agreed pick is taken.
    eq(Engine:SetRewardConsent(true), true, "consent saved")
    eq(AetherGuideDB.rewardConsent, true, "consent")
    Engine:SelectGuide(g.id, 1)
    dialogQuestId, numChoices, rewardTaken = 17, 3, nil
    fire("QUEST_COMPLETE")
    eq(rewardTaken, 2, "reward index")
    -- With consent, a guide pick the equipment advice disagrees with waits for the player.
    local g2 = newGuide({ at("TURNIN", { questId = 117, rewardByClass = { WARRIOR = 1 } }) })
    Engine:SelectGuide(g2.id, 1)
    dialogQuestId, numChoices, rewardTaken = 117, 3, nil
    text = said(function() fire("QUEST_COMPLETE") end)
    eq(rewardTaken, nil, "advice differs: the player chooses")
    assert(text:find("differ", 1, true), "says the advice differs: " .. text)
    Engine:SetRewardConsent(false)
    rewardChoices = {}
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

local function choices(list)
    rewardChoices = {}
    for i, c in ipairs(list) do c.link = "item:" .. c.id; rewardChoices[i] = c end
end

test("reward pick: warrior takes the strength mail over cloth and leather", function()
    player.class, player.level = "WARRIOR", 20
    choices({
        { id = 1, classID = 4, subclassID = 1, stats = { ITEM_MOD_INTELLECT_SHORT = 6 } },
        { id = 2, classID = 4, subclassID = 2, stats = { ITEM_MOD_AGILITY_SHORT = 4 } },
        { id = 3, classID = 4, subclassID = 3, stats = { ITEM_MOD_STRENGTH_SHORT = 4, RESISTANCE0_NAME = 120 } },
    })
    eq(Engine:PickBestReward(3), 3, "pick")
end)

test("reward pick: mage skips the plate and the axe it can't use", function()
    player.class = "MAGE"
    choices({
        { id = 4, classID = 4, subclassID = 4, stats = { ITEM_MOD_INTELLECT_SHORT = 20 } },
        { id = 5, classID = 2, subclassID = 1, stats = { ITEM_MOD_INTELLECT_SHORT = 15 } },
        { id = 6, classID = 4, subclassID = 1, stats = { ITEM_MOD_INTELLECT_SHORT = 3 } },
    })
    eq(Engine:PickBestReward(3), 3, "pick (the cloth)")
    player.class = "WARRIOR"
end)

test("reward pick: plate only counts for warriors from level 40", function()
    player.level = 30
    choices({
        { id = 7, classID = 4, subclassID = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 9 } },
        { id = 8, classID = 4, subclassID = 3, stats = { ITEM_MOD_STRENGTH_SHORT = 5 } },
    })
    eq(Engine:PickBestReward(2), 2, "at 30")
    player.level = 40
    eq(Engine:PickBestReward(2), 1, "at 40")
    player.level = 12
end)

test("reward pick: no stats anywhere means the most valuable item", function()
    choices({
        { id = 9, classID = 0, subclassID = 0, stats = {}, price = 50 },
        { id = 10, classID = 0, subclassID = 0, stats = {}, price = 400 },
    })
    eq(Engine:PickBestReward(2), 2, "pick")
end)

test("reward pick: an unloaded item means no pick", function()
    choices({ { id = 11, classID = 4, subclassID = 3, stats = {} } })
    rewardChoices[2] = { link = nil }
    eq(Engine:PickBestReward(2), nil, "pick")
end)

-- v11: a legacy autoPickReward = true alone is not consent; /ag rewards
-- (SetRewardConsent) turns the auto pick on and off.
test("turn-in uses the auto pick, unless it's switched off", function()
    local g = newGuide({ at("TURNIN", { questId = 30 }), at("TURNIN", { questId = 31 }), at("TURNIN", { questId = 32 }) })
    choices({
        { id = 12, classID = 4, subclassID = 1, stats = { ITEM_MOD_INTELLECT_SHORT = 5 } },
        { id = 13, classID = 4, subclassID = 3, stats = { ITEM_MOD_STRENGTH_SHORT = 5 } },
    })
    AetherGuideDB.autoPickReward, AetherGuideDB.rewardConsent = true, nil
    Engine:SelectGuide(g.id, 1)
    dialogQuestId, numChoices, rewardTaken = 30, 2, nil
    fire("QUEST_COMPLETE")
    eq(rewardTaken, nil, "a legacy auto-pick setting alone doesn't pick")
    Engine:SetRewardConsent(true)
    eq(AetherGuideDB.autoPickReward, true, "switched on")
    Engine:SelectGuide(g.id, 2)
    dialogQuestId, numChoices, rewardTaken = 31, 2, nil
    fire("QUEST_COMPLETE")
    eq(rewardTaken, 2, "auto pick")
    Engine:SetRewardConsent(false)
    eq(AetherGuideDB.autoPickReward, false, "switched off")
    Engine:SelectGuide(g.id, 3)
    dialogQuestId, numChoices, rewardTaken = 32, 2, nil
    fire("QUEST_COMPLETE")
    eq(rewardTaken, nil, "switched off")
end)

test("validator flags bad GRIND, BUY and class values", function()
    newGuide({ at("GRIND"), at("BUY"), at("ACCEPT", { questId = 20, class = "PIRATE" }) })
    local report = Engine:ValidateAllGuides()
    local text = table.concat(report.issues, "\n")
    assert(text:find("GRIND step needs a level", 1, true), "GRIND issue missing")
    assert(text:find("BUY step needs an itemId", 1, true), "BUY issue missing")
    assert(text:find("Unknown class 'PIRATE'", 1, true), "class issue missing")
end)

test("a gameWaypoint step points where the game says, and passes validation", function()
    C_QuestLog.GetNextWaypoint = function(qid) if qid == 40 then return 2548, 0.42, 0.61 end end
    local g = newGuide({ { action = "COMPLETE", questId = 40, zoneMapId = 2548, gameWaypoint = true } })
    local m, x, y = Engine:GetStepPoint(g.steps[1])
    eq(m, 2548, "map"); eq(x, 0.42, "x"); eq(y, 0.61, "y")
    local report = Engine:ValidateAllGuides()
    local text = table.concat(report.issues, "\n")
    assert(not text:find(g.id .. " #1] Missing mapId", 1, true), "gameWaypoint step flagged")
    C_QuestLog.GetNextWaypoint = nil
end)

test("a gameWaypoint step falls back to its own coordinates", function()
    C_QuestLog.GetNextWaypoint = function() return nil end
    eq(Engine:GetStepPoint({ action = "TURNIN", questId = 42, zoneMapId = 2548, x = 60, y = 80, gameWaypoint = true }), 2548, "fallback")
    C_QuestLog.GetNextWaypoint = nil
end)

test("a step without coordinates or gameWaypoint has no point", function()
    eq(Engine:GetStepPoint({ action = "COMPLETE", questId = 41 }), nil, "no point")
    eq(Engine:GetStepPoint({ action = "COMPLETE", questId = 41, x = 50, y = 25, zoneMapId = 1429 }), 1429, "own coords")
end)

test("a failing event listener doesn't stop the ones after it", function()
    local reached, reported = false, nil
    local saved = geterrorhandler
    geterrorhandler = function() return function(msg) reported = msg end end
    Engine:RegisterCallback("TEST_EVENT", function() error("boom") end)
    Engine:RegisterCallback("TEST_EVENT", function() reached = true end)
    Engine:FireEvent("TEST_EVENT")
    geterrorhandler = saved
    assert(reached, "second listener should still run")
    assert(reported and reported:find("boom", 1, true), "error should be reported")
end)

---------------------------------------------------------------------------
-- Smart order
---------------------------------------------------------------------------
local function resetQuests()
    for k in pairs(onQuest) do onQuest[k] = nil end
    for k in pairs(readyQuests) do readyQuests[k] = nil end
    player.map, player.x, player.y = 1429, 0.5, 0.5
end

test("smart order focuses the closest quest objective you have", function()
    resetQuests()
    onQuest[201], onQuest[202] = true, true
    local g = newGuide({
        at("ACCEPT", { questId = 201 }),
        at("ACCEPT", { questId = 202 }),
        at("COMPLETE", { questId = 201, x = 90, y = 90 }),
        at("COMPLETE", { questId = 202, x = 52, y = 52 }),
        at("TURNIN", { questId = 201, x = 1, y = 1 }),
        at("TURNIN", { questId = 202, x = 1, y = 1 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 4, "nearest objective")
    readyQuests[202] = true
    Engine:EvaluateProgress()
    eq(activeIdx(), 3, "after finishing the near one")
    resetQuests()
end)

test("smart order skips steps already done anywhere in the stretch", function()
    resetQuests()
    completedQuests[211] = true
    onQuest[212] = true
    local g = newGuide({
        at("ACCEPT", { questId = 211 }),
        at("COMPLETE", { questId = 211 }),
        at("TURNIN", { questId = 211 }),
        at("ACCEPT", { questId = 212 }),
        at("COMPLETE", { questId = 212 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 5, "first step not done yet")
    resetQuests()
end)

test("starting part-way passes old travel and missed quests but keeps quests in your log", function()
    resetQuests()
    completedQuests[223] = true
    onQuest[221] = true
    local g = newGuide({
        at("TRAVEL", { x = 10, y = 10 }),
        at("ACCEPT", { questId = 220 }),
        at("COMPLETE", { questId = 221, x = 51, y = 51 }),
        at("FLY", { x = 20, y = 20 }),
        at("TURNIN", { questId = 223 }),
        at("ACCEPT", { questId = 224 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 3, "the quest still in your log")
    onQuest[221] = nil
    Engine:EvaluateProgress()
    eq(activeIdx(), 6, "then on past the last turn-in")
    resetQuests()
end)

test("smart order doesn't look past a travel step", function()
    resetQuests()
    onQuest[232] = true
    local g = newGuide({
        at("ACCEPT", { questId = 231, x = 80, y = 80 }),
        at("TRAVEL", { x = 10, y = 10 }),
        at("COMPLETE", { questId = 232, x = 50, y = 50 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 1, "stays before the travel step")
    resetQuests()
end)

test("a pickup waits while an earlier turn-in is still open", function()
    resetQuests()
    onQuest[241] = true
    local g = newGuide({
        at("TURNIN", { questId = 241, x = 90, y = 90 }),
        at("ACCEPT", { questId = 242, x = 50, y = 50 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 1, "turn-in first")
    resetQuests()
end)

test("a step picked by hand stays in focus", function()
    resetQuests()
    onQuest[251], onQuest[252] = true, true
    local g = newGuide({
        at("COMPLETE", { questId = 251, x = 90, y = 90 }),
        at("COMPLETE", { questId = 252, x = 50, y = 50 }),
    })
    Engine:SelectGuide(g.id, 1)
    Engine:EvaluateProgress()
    eq(activeIdx(), 1, "held")
    readyQuests[251] = true
    Engine:EvaluateProgress()
    eq(activeIdx(), 2, "moves on once done")
    resetQuests()
end)

test("with smart order off the route goes step by step", function()
    resetQuests()
    AetherGuideDB.smartOrder = false
    onQuest[261], onQuest[262] = true, true
    local g = newGuide({
        at("COMPLETE", { questId = 261, x = 90, y = 90 }),
        at("COMPLETE", { questId = 262, x = 50, y = 50 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 1, "in order")
    AetherGuideDB.smartOrder = true
    resetQuests()
end)

test("a finished guide stays finished", function()
    resetQuests()
    completedQuests[271] = true
    local done = 0
    Engine:RegisterCallback("GUIDE_COMPLETED", function() done = done + 1 end)
    local g = newGuide({ at("TURNIN", { questId = 271 }) })
    Engine:SelectGuide(g.id)
    Engine:EvaluateProgress()
    Engine:EvaluateProgress()
    eq(done, 1, "completed once")
end)

test("Fantasy Glass UI: registers with its API and matches its theme", function()
    local reg, themed, hooked = {}, nil, false
    local onTheme
    _G.FantasyGlassUI_API = {
        version = 1,
        GetColor = function(role) if role == "border" then return 0.2, 0.4, 0.6 end end,
        RegisterPanel = function(frame, key) reg.panel = key; return true end,
        RegisterInfoPiece = function(key, label, fn) reg.piece = fn; return key end,
        RegisterCommand = function(word, fn) reg.command = word; reg.commandFn = fn; return word end,
        RegisterToolWindow = function(label) reg.tool = label end,
        RegisterGuideTopic = function(topic) reg.topic = topic.title end,
        OnThemeChanged = function(fn) onTheme = fn end,
    }
    _G.AetherGuideTrackerFrame = { GetPoint = function() return "TOPLEFT", nil, "TOPLEFT", 10, -20 end }
    _G.hooksecurefunc = function() hooked = true end
    local savedSync, savedDescribe = Engine.SyncExternalGlassTheme, Engine.DescribeStep
    Engine.SyncExternalGlassTheme = function(_, opts) themed = opts end
    Engine.DescribeStep = function() return "Accept: A Test" end
    local slashArg
    SlashCmdList = SlashCmdList or {}
    SlashCmdList["AETHERGUIDE"] = function(msg) slashArg = msg end

    assert(loadfile("FantasyGlass.lua"))("AetherGuide", {})
    AetherGuideDB.matchFantasyGlass = nil
    Engine.FantasyGlassBeforePosition()

    eq(reg.panel, "aetherguide", "move mode")
    eq(reg.command, "ag", "/fgui ag")
    eq(reg.tool, "AetherGuide", "tools tab")
    eq(reg.topic, "AetherGuide", "ask the guide")
    assert(hooked, "position hook")
    assert(themed and themed.borderColor[1] == 0.2 and themed.borderColor[3] == 0.6, "theme colors")
    reg.commandFn("config")
    eq(slashArg, "config", "command passes through")

    themed = nil
    AetherGuideDB.matchFantasyGlass = false
    onTheme()
    eq(themed, nil, "no matching when turned off")

    Engine.SyncExternalGlassTheme, Engine.DescribeStep = savedSync, savedDescribe
    _G.FantasyGlassUI_API, _G.AetherGuideTrackerFrame, _G.hooksecurefunc = nil, nil, nil
    AetherGuideDB.matchFantasyGlass = nil
end)

test("a step in another zone or continent says where it is", function()
    local maps = {
        [12] = { name = "Kalimdor", mapType = 2, parentMapID = 947 },
        [13] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
        [1439] = { name = "Darkshore", mapType = 3, parentMapID = 12 },
        [1431] = { name = "Duskwood", mapType = 3, parentMapID = 13 },
        [1436] = { name = "Westfall", mapType = 3, parentMapID = 13 },
        [947] = { name = "Azeroth", mapType = 1, parentMapID = 0 },
    }
    local saved = C_Map.GetMapInfo
    C_Map.GetMapInfo = function(id) return maps[id] end
    local step = { action = "ACCEPT", questId = 1, zoneMapId = 1431, x = 44, y = 66 }

    player.map = 1439
    local w = Engine:GetStepWhere(step)
    eq(w.zone, "Duskwood", "zone name")
    eq(w.continent, "Eastern Kingdoms", "continent name")
    eq(w.sameZone, false, "not in Duskwood")
    eq(w.sameContinent, false, "other continent")

    player.map = 1436
    w = Engine:GetStepWhere(step)
    eq(w.sameContinent, true, "same continent from Westfall")
    eq(w.sameZone, false, "but another zone")

    player.map = 1431
    eq(Engine:GetStepWhere(step).sameZone, true, "in Duskwood")

    C_Map.GetMapInfo = saved
    player.map = 1429
end)

test("smart order passes a turn-in for a quest you don't have", function()
    resetQuests()
    completedQuests[282] = true
    onQuest[283] = true
    local g = newGuide({
        at("ACCEPT", { questId = 281 }),
        at("TURNIN", { questId = 282 }),       -- done: everything before here counts as passed
        at("TURNIN", { questId = 281 }),       -- 281 was never picked up
        at("COMPLETE", { questId = 283 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 4, "skips the turn-in you can't do")
    resetQuests()
end)

test("a turn-in waits while its pickup is still ahead in the route", function()
    resetQuests()
    local g = newGuide({
        at("ACCEPT", { questId = 291 }),
        at("TURNIN", { questId = 291 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 1, "pickup first")
    resetQuests()
end)

test("a pickup whose prerequisite you skipped is passed", function()
    resetQuests()
    onQuest[302] = true
    local g = newGuide({
        at("ACCEPT", { questId = 301, pre = { 300 }, preNeed = 1 }),  -- 300 was never done
        at("TURNIN", { questId = 301 }),
        at("COMPLETE", { questId = 302 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 3, "goes to the quest you have")
    resetQuests()
end)

test("a pickup waits for a prerequisite still ahead in the route", function()
    resetQuests()
    onQuest[310] = true
    local g = newGuide({
        at("ACCEPT", { questId = 311, pre = { 310 }, preNeed = 1, x = 51, y = 51 }),
        at("TURNIN", { questId = 310, x = 90, y = 90 }),
    })
    readyQuests[310] = true
    Engine:SelectGuide(g.id)
    -- 311 can't be picked up yet, so the ready turn-in comes first even though it's farther.
    eq(activeIdx(), 1, "anchor stays on the pickup")
    eq(Engine:QuestAvailability(g.steps[1], g), "wait", "waits for 310")
    resetQuests()
end)

test("a pickup closed off by another quest is passed", function()
    resetQuests()
    completedQuests[321] = true
    onQuest[322] = true
    local g = newGuide({
        at("ACCEPT", { questId = 320, excl = { 321 } }),
        at("COMPLETE", { questId = 322 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 2, "closed pickup passed")
    resetQuests()
end)

test("a pickup above your level waits", function()
    resetQuests()
    player.level, Engine.knownLevel = 10, nil
    local g = newGuide({ at("ACCEPT", { questId = 330, minLevel = 12 }) })
    eq(Engine:QuestAvailability(g.steps[1], g), "wait", "too low")
    player.level = 12
    eq(Engine:QuestAvailability(g.steps[1], g), "ok", "now ok")
    player.level = 10
end)

test("quest history is read once and kept up to date", function()
    local saved = C_QuestLog.GetAllCompletedQuestIDs
    C_QuestLog.GetAllCompletedQuestIDs = function() return { 340, 341 } end
    Engine:LoadQuestHistory()
    eq(Engine:IsQuestDone(340), true, "from history")
    eq(Engine:IsQuestDone(342), false, "not done")
    C_QuestLog.GetAllCompletedQuestIDs = saved
    Engine.completedQuests = {}
end)

test("guarded code reports an error once and keeps going", function()
    local reports = 0
    local savedHandler, savedPrint = geterrorhandler, print
    geterrorhandler = function() return function() reports = reports + 1 end end
    print = function() end
    local f = Engine:Guard("test guard", function(x) if x then error("broken") end return true end)
    for _ = 1, 10 do f(true) end
    eq(f(false), true, "still runs")
    geterrorhandler, print = savedHandler, savedPrint
    eq(reports, 1, "reported once")
    local last = Engine.errorLog[#Engine.errorLog]
    eq(last.where, "test guard", "logged")
    eq(last.count, 10, "counted")
end)

test("the bug report builds without errors", function()
    local g = newGuide({ at("ACCEPT", { questId = 350 }) })
    Engine:SelectGuide(g.id)
    local text = Engine:BuildBugReport()
    assert(text:find("AetherGuide bug report", 1, true), "header")
    assert(text:find("Step: ACCEPT quest 350", 1, true), "step line")
    assert(text:find("test guard", 1, true), "error listed")
end)

test("the closest-task tip is shown once", function()
    eq(AetherGuideDB.smartTipShown, true, "flag set at login")
end)

test("an optional or travel step doesn't hold you once you've moved on", function()
    resetQuests()
    onQuest[402] = true
    local g = newGuide({
        at("ACCEPT", { questId = 400 }),
        at("HEARTH", { hearth = "SET", optional = true }),
        at("FLY", { x = 20, y = 20 }),
        at("ACCEPT", { questId = 402 }),
        at("COMPLETE", { questId = 402, x = 52, y = 52 }),
    })
    completedQuests[400] = true
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 5, "passed the hearth and flight path steps")
    resetQuests()
end)

test("a hearth step still waits when you haven't moved on", function()
    resetQuests()
    local g = newGuide({
        at("HEARTH", { hearth = "SET", optional = true }),
        at("ACCEPT", { questId = 411 }),
    })
    Engine:SelectGuide(g.id)
    eq(activeIdx(), 1, "waits")
    resetQuests()
end)

test("an objective step finds its objective without the English name", function()
    local objs = {
        { text = "Fleisch: 0/3", type = "item", finished = true },
        { text = "Okra: 1/3", type = "item", finished = false },
        { text = "Gnoll getötet: 2/5", type = "monster", finished = false },
    }
    local step = { objective = "Okra", objectiveType = "item", objectiveSlot = 2 }
    eq(Engine:FindStepObjective(step, objs), objs[2], "English name")
    step.objective = "Goretusk Snout"
    step.objectiveSlot = 1
    eq(Engine:FindStepObjective(step, objs), objs[1], "by type and slot")
    eq(Engine:FindStepObjective({ objective = "x", objectiveType = "monster", objectiveSlot = 1 }, objs), objs[3], "monster slot")
end)

test("skips can be undone", function()
    resetQuests()
    local g = newGuide({ at("ACCEPT", { questId = 420 }), at("ACCEPT", { questId = 421 }) })
    Engine:SelectGuide(g.id, 1)
    Engine:SkipStep()
    eq(Engine:IsStepSkipped(g.id, 1), true, "skipped")
    eq(Engine:UnskipStep(), true, "unskip")
    eq(Engine:IsStepSkipped(g.id, 1), false, "back")
    eq(activeIdx(), 1, "in focus")
    Engine:SkipStep()
    Engine:JumpToStep(1)
    eq(Engine:IsStepSkipped(g.id, 1), false, "picking it from the list brings it back")
    resetQuests()
end)

---------------------------------------------------------------------------
-- Smart travel
---------------------------------------------------------------------------
local T = Engine.Travel
local function pt(cont, x, y, name) return { cont = cont, x = x, y = y, name = name } end

test("travel: a nearby step is just a run", function()
    eq(T:Plan(pt(0, 0, 0), pt(0, 300, 0), { speed = 7 }), nil, "no plan")
end)

test("travel: a far step uses known flight paths", function()
    local ctx = { speed = 7, taxi = { pt(0, 100, 0, "Ironforge, Dun Morogh"), pt(0, 9000, 0, "Lakeshire, Redridge") } }
    local plan = T:Plan(pt(0, 0, 0), pt(0, 9200, 0), ctx)
    assert(plan, "plan")
    local hint = T:FirstHint(plan)
    eq(hint.kind, "fly", "kind")
    eq(hint.text, "Fly from Ironforge to Lakeshire.", "text")
    eq(hint.target.x, 100, "arrow at the flight master")
end)

test("travel: flight paths on another continent don't count", function()
    local ctx = { speed = 7, taxi = { pt(1, 100, 0, "A"), pt(1, 9000, 0, "B") } }
    eq(T:Plan(pt(0, 0, 0), pt(0, 3000, 0), ctx), nil, "no plan")
end)

test("travel: another continent needs a boat", function()
    local ctx = { speed = 7, ships = { { kind = "boat", a = pt(0, 200, 0, "Menethil Harbor"), b = pt(1, 0, 0, "Theramore") } } }
    local plan = T:Plan(pt(0, 0, 0), pt(1, 500, 0), ctx)
    assert(plan, "plan")
    local hint = T:FirstHint(plan)
    eq(hint.kind, "ship", "kind")
    eq(hint.text, "Take the boat from Menethil Harbor to Theramore.", "text")
    eq(hint.target.x, 200, "arrow at the dock")
end)

test("travel: the hearthstone only when it saves a lot and is ready", function()
    local far = pt(0, 6000, 0)
    local plan = T:Plan(pt(0, 0, 0), far, { speed = 7, hearth = pt(0, 5900, 0, "Lakeshire") })
    eq(T:FirstHint(plan).text, "Use your Hearthstone to return to Lakeshire.", "hearth")
    eq(T:Plan(pt(0, 0, 0), far, { speed = 7 }), nil, "no hearth, no plan")
    -- Saves under three minutes: keep the hearthstone.
    eq(T:Plan(pt(0, 0, 0), pt(0, 1200, 0), { speed = 7, hearth = pt(0, 1150, 0, "Inn") }), nil, "small saving")
end)

test("travel: opening a flight map records the paths you can fly to", function()
    AetherGuideCharDB.travel = nil
    GetTaxiMapID = function() return 1415 end
    C_TaxiMap = { GetAllTaxiNodes = function()
        return {
            { nodeID = 6, name = "Ironforge, Dun Morogh", state = 0, position = { x = 0.4, y = 0.5 } },
            { nodeID = 2, name = "Stormwind, Elwynn", state = 1, position = { x = 0.3, y = 0.8 } },
            { nodeID = 9, name = "Booty Bay, Stranglethorn", state = 2, position = { x = 0.3, y = 0.9 } },
        }
    end }
    fire("TAXIMAP_OPENED")
    eq(#T:KnownTaxi(), 2, "two known")
    eq(AetherGuideCharDB.travel.taxi[6].x, 400, "world position")
    eq(AetherGuideCharDB.travel.taxi[9], nil, "unreachable left out")
end)

test("travel: the hearth spot falls back to a flight path in the same town", function()
    GetBindLocation = function() return "Stormwind" end
    AetherGuideCharDB.travel.hearth = nil
    local hs = T:HearthSpot()
    assert(hs, "found")
    eq(hs.x, 300, "Stormwind flight path")
    GetBindLocation = nil
end)

test("travel: the tracker hint follows the plan and can be turned off", function()
    AetherGuideCharDB.travel = { taxi = {
        [1] = { name = "Here, Zone", cont = 0, x = 510, y = 500 },
        [2] = { name = "There, Zone", cont = 0, x = 9000, y = 500 },
    } }
    T.Ships = function() return {} end
    -- Map 9999 sits 8600 yards east of the test map (1000 yards wide): the
    -- step's spot, the middle of it, is 9100 yards away.
    local worldPos = C_Map.GetWorldPosFromMapPos
    C_Map.GetWorldPosFromMapPos = function(map, pos)
        local cont, w = worldPos(map, pos)
        if map == 9999 then w.x = w.x + 8600 end
        return cont, w
    end
    local step = { action = "TRAVEL", zoneMapId = 9999, x = 50, y = 50 }
    Engine:ResetTravelHint()
    local hint = Engine:GetTravelHint(step)
    C_Map.GetWorldPosFromMapPos = worldPos
    assert(hint, "hint")
    eq(hint.kind, "fly", "fly")
    AetherGuideDB.smartTravel = false
    Engine:ResetTravelHint()
    eq(Engine:GetTravelHint(step), nil, "off")
    AetherGuideDB.smartTravel = true
end)

---------------------------------------------------------------------------
-- Quests taken and handed in for you
---------------------------------------------------------------------------
local function talk(active, available)
    gossip.active, gossip.available = active or {}, available or {}
    for k in pairs(picked) do picked[k] = nil end
    fire("GOSSIP_SHOW")
    return picked[1]
end

test("auto quests: any route quest at the giver, not just the step in focus", function()
    resetQuests()
    local g = newGuide({ at("ACCEPT", { questId = 501 }), at("ACCEPT", { questId = 502 }), at("TURNIN", { questId = 503 }) })
    Engine:SelectGuide(g.id, 1)
    eq(talk({}, { { questID = 999 }, { questID = 502 } }), "accept:502", "second route quest taken, 999 left alone")
    eq(talk({}, { { questID = 999 } }), nil, "quest outside the route left alone")
end)

test("auto quests: hand in before picking up, only when complete", function()
    resetQuests()
    local g = newGuide({ at("ACCEPT", { questId = 511 }), at("TURNIN", { questId = 512 }) })
    Engine:SelectGuide(g.id, 1)
    eq(talk({ { questID = 512, isComplete = false } }, { { questID = 511 } }), "accept:511", "not complete: pick up")
    eq(talk({ { questID = 512, isComplete = true } }, { { questID = 511 } }), "turnin:512", "complete: hand in first")
end)

test("auto quests: skipped steps, finished quests and Shift are respected", function()
    resetQuests()
    local g = newGuide({ at("ACCEPT", { questId = 521 }), at("ACCEPT", { questId = 522 }) })
    Engine:SelectGuide(g.id, 1)
    Engine:SkipStep()
    eq(talk({}, { { questID = 521 } }), nil, "skipped")
    completedQuests[522] = true
    eq(talk({}, { { questID = 522 } }), nil, "already done")
    completedQuests[522] = nil
    shiftDown = true
    eq(talk({}, { { questID = 522 } }), nil, "Shift held")
    shiftDown = false
    AetherGuideDB.autoInteract = false
    eq(talk({}, { { questID = 522 } }), nil, "turned off")
    AetherGuideDB.autoInteract = true
end)

test("auto quests: quest window accepts and completes route quests", function()
    resetQuests()
    local g = newGuide({ at("ACCEPT", { questId = 531 }), at("TURNIN", { questId = 532 }) })
    Engine:SelectGuide(g.id, 1)
    for k in pairs(picked) do picked[k] = nil end
    dialogQuestId = 999; fire("QUEST_DETAIL")
    eq(picked[1], nil, "not a route quest")
    dialogQuestId = 531; fire("QUEST_DETAIL")
    eq(picked[1], "AcceptQuest", "route quest accepted")
    for k in pairs(picked) do picked[k] = nil end
    dialogQuestId = 532; fire("QUEST_PROGRESS")
    eq(picked[1], "CompleteQuest", "route turn-in completed though not in focus")
    dialogQuestId, numChoices, rewardTaken = 532, 0, nil
    fire("QUEST_COMPLETE")
    eq(rewardTaken, 1, "no choice: take it")
end)

---------------------------------------------------------------------------
-- Gear advisor
---------------------------------------------------------------------------
local G = Engine.Gear
local equipped = {}
function GetInventoryItemLink(_, slot) return equipped[slot] end
local function item(link, equipLoc, classID, subclassID, stats, req)
    local c = { link = link, id = #rewardChoices + 9000, equipLoc = equipLoc, classID = classID, subclassID = subclassID, stats = stats, req = req }
    rewardChoices[#rewardChoices + 1] = c
    return link
end
local function clearGear()
    for k in pairs(rewardChoices) do rewardChoices[k] = nil end
    for k in pairs(equipped) do equipped[k] = nil end
end

test("gear: better armor for your class is an upgrade, worse isn't", function()
    clearGear(); player.class, player.level = "WARRIOR", 30
    equipped[5] = item("[Old Chest]", "INVTYPE_CHEST", 4, 3, { ITEM_MOD_STRENGTH_SHORT = 5 })
    local better = item("[Iron Chest]", "INVTYPE_CHEST", 4, 3, { ITEM_MOD_STRENGTH_SHORT = 10 })
    local worse = item("[Rag Chest]", "INVTYPE_CHEST", 4, 1, { ITEM_MOD_STRENGTH_SHORT = 2 })
    local cloth = item("[Silk Robe]", "INVTYPE_ROBE", 4, 1, { ITEM_MOD_INTELLECT_SHORT = 20 })
    local c = G:Compare(better)
    assert(c, "upgrade")
    eq(c.slot, 5, "chest")
    eq(c.replaces, "[Old Chest]", "replaces")
    eq(G:Compare(worse), nil, "worse")
    eq(G:Compare(cloth), nil, "intellect is worth nothing to a warrior")
end)

test("gear: an empty slot is filled; a level too high waits", function()
    clearGear(); player.class, player.level = "MAGE", 12
    local ring = item("[Ring]", "INVTYPE_FINGER", 4, 0, { ITEM_MOD_INTELLECT_SHORT = 3 })
    local c = G:Compare(ring)
    eq(c.replaces, nil, "empty")
    eq(c.wearable, true, "wearable")
    local later = item("[Later Wand]", "INVTYPE_RANGEDRIGHT", 2, 19, { ITEM_MOD_INTELLECT_SHORT = 4 }, 20)
    local c2 = G:Compare(later)
    eq(c2.wearable, false, "level 20")
    eq((G:TooltipLine(later)), "AetherGuide: upgrade at level 20", "tooltip")
end)

test("gear: rings replace the weaker ring", function()
    clearGear(); player.class, player.level = "ROGUE", 30
    equipped[11] = item("[Good Ring]", "INVTYPE_FINGER", 4, 0, { ITEM_MOD_AGILITY_SHORT = 8 })
    equipped[12] = item("[Weak Ring]", "INVTYPE_FINGER", 4, 0, { ITEM_MOD_AGILITY_SHORT = 2 })
    local c = G:Compare(item("[New Ring]", "INVTYPE_FINGER", 4, 0, { ITEM_MOD_AGILITY_SHORT = 5 }))
    eq(c.slot, 12, "weaker slot")
end)

test("gear: a two-hander is weighed against both hands", function()
    clearGear(); player.class, player.level = "WARRIOR", 30
    equipped[16] = item("[Sword]", "INVTYPE_WEAPON", 2, 7, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 })
    equipped[17] = item("[Shield]", "INVTYPE_SHIELD", 4, 6, { ITEM_MOD_STAMINA_SHORT = 10 })
    -- 2H: 13 dps * 3 = 39 against 30 + 6 = 36: under 5% better? 39 >= 37.8, so an upgrade.
    eq(G:Compare(item("[Greatsword]", "INVTYPE_2HWEAPON", 2, 8, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 13 })).slot, 16, "2H")
    eq(G:Compare(item("[Club]", "INVTYPE_2HWEAPON", 2, 5, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 11 })), nil, "not enough")
    -- Holding a two-hander, a shield is never suggested.
    equipped[16], equipped[17] = item("[Axe]", "INVTYPE_2HWEAPON", 2, 1, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 5 }), nil
    eq(G:Compare(item("[Big Shield]", "INVTYPE_SHIELD", 4, 6, { ITEM_MOD_STAMINA_SHORT = 40 })), nil, "no shield over a 2H")
end)

test("gear: bag upgrades you've turned down aren't offered again", function()
    clearGear(); player.class, player.level = "WARRIOR", 30
    local bag = { item("[Bag Helm]", "INVTYPE_HEAD", 4, 3, { ITEM_MOD_STRENGTH_SHORT = 6 }) }
    C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end,
                    GetContainerItemLink = function(_, s) return bag[s] end }
    local c = G:FindBagUpgrade()
    assert(c, "found")
    eq(c.link, "[Bag Helm]", "the helm")
    G:Dismiss(c)
    eq(G:FindBagUpgrade(), nil, "turned down")
    AetherGuideCharDB.gearDismissed = {}
    AetherGuideDB.gearAdvisor = false
    eq(G:TooltipLine("[Bag Helm]"), nil, "off: no tooltip line")
    AetherGuideDB.gearAdvisor = true
    C_Container = nil
    clearGear(); player.class, player.level = "WARRIOR", 10
end)

test("closest task first: quest givers standing together keep route order", function()
    resetQuests()
    local g = newGuide({
        at("ACCEPT", { questId = 899, x = 52.0, y = 50.0 }),
        at("ACCEPT", { questId = 900, x = 50.0, y = 50.0 }),
        at("ACCEPT", { questId = 901, x = 50.5, y = 50.0 }), -- 5 yards from 900, a little closer to you
    })
    player.map, player.x, player.y = 1429, 0.52, 0.50
    Engine:SelectGuide(g.id, 1)
    Engine.holdFocus = nil
    onQuest[899] = true
    Engine:EvaluateProgress()
    eq(activeIdx(), 2, "the route's next pickup, not the one a few yards closer")
    onQuest[900] = true
    Engine:EvaluateProgress()
    eq(activeIdx(), 3, "then the other")
    resetQuests()
end)

test("closest task first: a task that's really closer still comes first", function()
    resetQuests()
    local g = newGuide({
        at("ACCEPT", { questId = 910, x = 10.0, y = 50.0 }),
        at("ACCEPT", { questId = 911, x = 50.0, y = 50.0 }),
    })
    player.map, player.x, player.y = 1429, 0.50, 0.50
    Engine:SelectGuide(g.id, 1)
    Engine.holdFocus = nil
    Engine:EvaluateProgress()
    eq(activeIdx(), 2, "the close one")
    resetQuests()
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
