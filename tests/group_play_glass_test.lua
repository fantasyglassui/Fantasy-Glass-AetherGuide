-- Group play on the Glass tracker and Today (GroupPlay.lua): the group count
-- on a shared collect step, the catch-up line with its waypoint click, the
-- "Who needs what" line and card; nothing without partners or in combat.
-- Run from the repo root: lua5.1 tests/group_play_glass_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: group play on the Glass tracker")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
local C, DS, GP = E.ConceptA, E.DuoSync, E.GroupPlay
DS.EXPIRE = math.huge

local GUIDE = "starter_alliance_elwynn_1_12"
local guide = E:GetGuide(GUIDE)
local wolves
for i, s in ipairs(guide.steps) do if s.action == "COMPLETE" and s.questId == 33 then wolves = i; break end end
E:SelectGuide(GUIDE, wolves)
C_QuestLog.GetQuestObjectives = function(q)
    if q == 33 then return { { text = "Tough Wolf Meat: 3/8", type = "item", numFulfilled = 3, numRequired = 8, finished = false } } end
    return {}
end
local names = {}
function IsInGroup() return #names > 0 end
function GetNumSubgroupMembers() return #names end
local baseExists, baseName = UnitExists, UnitName
function UnitExists(unit) local i = tonumber(tostring(unit):match("^party(%d)$")); return (i and names[i] ~= nil) or baseExists(unit) end
function UnitName(unit) local i = tonumber(tostring(unit):match("^party(%d)$")); if i then return names[i] end; return baseName(unit) end
local function Hear(name, idx, objs)
    return DS:Heard(DS.Encode({ flag = "s", guideId = GUIDE, idx = idx, count = #guide.steps, family = "",
        questId = idx == wolves and 33 or 0, objectives = objs or {}, title = guide.title }), name, "PARTY")
end
local function Draw() C:ReflowTracker(); UI.runTimers(1); return C.glassTrackerLayout end

test("no partners: nothing added", function()
    local T = Draw()
    eq(T.groupProgress, nil, "no count"); eq(T.catchUp, nil, "no catch-up"); eq(T.whoNeeds, nil, "no shopping")
end)

test("the group count on the step you share", function()
    names = { "Anna" }
    assert(Hear("Anna", wolves, { { 4, 8 } }))
    local T = Draw()
    assert(T.groupProgress, "drawn")
    -- v11: your count and Anna's, each on its own (not added up)
    eq(T.groupProgress[1], "You 3/8  /  Anna 4/8", "each count on its own")
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

test("the catch-up line when a partner is ahead; a click sets a waypoint", function()
    local target = math.min(#guide.steps, wolves + 4)
    assert(Hear("Anna", target))
    local T = Draw()
    assert(T.catchUp and T.catchUp:find("^Catch up with Anna: 4 steps"), tostring(T.catchUp))
    local set
    local base = E.SetWaypoint
    E.SetWaypoint = function(_, step) set = step end
    GP:WaypointTo("Anna")
    E.SetWaypoint = base
    eq(set, guide.steps[target], "their step")
    eq(select(2, E:GetActiveStep()), wolves, "never moved")
end)

test("who needs what: a tracker line and a Today card", function()
    E:SetSetting("duoSyncShop", true)
    E.ZoneShop.card = { key = "k", name = "Elwynn Forest", zone = 1429, list = { vendor = { { item = 2589, need = 4, missing = 4 } }, auction = {} } }
    GP.shop.Anna = { zone = 1429, items = { { 2589, 2 } }, time = GetTime() }
    local T = Draw()
    assert(T.whoNeeds and T.whoNeeds:find("Who needs what", 1, true), tostring(T.whoNeeds))
    local cards = C:GlassToday(guide, wolves, guide.steps[wolves])
    local found
    for _, card in ipairs(cards) do if card.key == "group-shop" then found = card end end
    assert(found, "a card")
    eq(found.lines[1].value, "You 4, Anna 2", "merged")
    C:Show(); C:SetTab("home"); UI.runTimers(1); C:Render()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    C:Hide()
    E.ZoneShop.card = nil
    E:SetSetting("duoSyncShop", false)
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
