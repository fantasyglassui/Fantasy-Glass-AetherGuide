-- Shared test harness: a small stand-in for the WoW API, the engine files
-- loaded against it, and a tiny test runner. A feature's test file does:
--
--   local H = dofile("tests/harness.lua")({ "MyFeature.lua" })
--   local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
--   test("does the thing", function() eq(1, 1, "one") end)
--   H.done()
--
-- The argument lists extra add-on files to load after the engine files.
-- Stand-ins live in globals, so a test can replace any of them (e.g. C_Map).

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
return function(extraFiles)
local files = { "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "Rewards.lua", "Travel.lua", "Gear.lua" }
for _, f in ipairs(extraFiles or {}) do files[#files + 1] = f end
for _, file in ipairs(files) do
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
    local g = { id = "test_" .. guideCount, title = "Test " .. guideCount, category = "Complete Campaign (12-60)", steps = steps }
    assert(Engine:RegisterGuide(g))
    return g
end
local function at(action, extra)
    local s = { action = action, zoneMapId = 1429, x = 50, y = 50 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end


return {
    Engine = Engine, test = test, eq = eq, fire = fire, frames = frames, player = player,
    items = items, completedQuests = completedQuests, onQuest = onQuest, readyQuests = readyQuests,
    objectives = objectives, newGuide = newGuide, at = at, activeIdx = activeIdx,
    done = function()
        print(("%d passed, %d failed"):format(passed, failed))
        os.exit(failed == 0 and 0 or 1)
    end,
}
end
