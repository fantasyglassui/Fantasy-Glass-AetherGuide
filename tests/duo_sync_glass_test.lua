-- Group sync on the Glass tracker and Today (DuoSync.lua): one line per
-- partner, "Go to their step" only where it can go, the wait hint, and the
-- "Your group" card; nothing at all without partners.
-- Run from the repo root: lua5.1 tests/duo_sync_glass_test.lua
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
print("AetherGuide: group sync on the Glass tracker")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
local C, DS = E.ConceptA, E.DuoSync
DS.EXPIRE = math.huge -- the stand-in clock moves a quarter second a call

local GUIDE = "starter_alliance_elwynn_1_12"
local guide = E:GetGuide(GUIDE)
local wolves
for i, s in ipairs(guide.steps) do if s.action == "COMPLETE" and s.questId == 33 then wolves = i; break end end
E:SelectGuide(GUIDE, wolves)
C_QuestLog.GetQuestObjectives = function(q)
    if q == 33 then return { { text = "Tough Wolf Meat: 8/8", type = "item", numFulfilled = 8, numRequired = 8, finished = true } } end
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
        questId = 33, objectives = objs, title = guide.title }), name, "PARTY")
end
local function Draw() C:ReflowTracker(); UI.runTimers(1); return C.glassTrackerLayout end

test("no partners: no group lines, no card", function()
    local T = Draw()
    eq(T.group, nil, "no lines")
    for _, card in ipairs(C:GlassToday(guide, wolves, guide.steps[wolves])) do
        assert(card.title ~= "Your group", "no card")
    end
end)

test("one line per partner, the button where it can go, the wait hint", function()
    names = { "Anna", "Tengenn" }
    assert(Hear("Tengenn", wolves, { { 5, 8 } }), "heard Tengenn")
    assert(Hear("Anna", wolves - 2, {}), "heard Anna")
    local T = Draw()
    assert(T.group, "lines drawn")
    eq(#T.group, 2, "two lines")
    eq(T.group[1].text, "Anna: 2 steps behind", "Anna")
    eq(T.group[1].canGo, true, "Anna's step can be gone to")
    eq(T.group[2].text, "Tengenn: same step", "Tengenn")
    eq(T.group[2].canGo, false, "already there")
    assert(T.group[2].tip:find("Tough Wolf Meat: 5 / 8", 1, true), T.group[2].tip)
    eq(T.waitHint, "Wait for Anna and Tengenn", "hint")
    eq(select(2, E:GetActiveStep()), wolves, "never moved")
end)

test("Today: a Your group card after the others", function()
    local cards = C:GlassToday(guide, wolves, guide.steps[wolves])
    local card = cards[#cards]
    eq(card.title, "Your group", "the card")
    eq(card.lines[1].label, "Anna: 2 steps behind", "first line")
    eq(#card.actions, 1, "one Go button")
    eq(card.actions[1].label, "Go to Anna's step", "named")
    C:Show(); C:SetTab("home"); UI.runTimers(1); C:Render()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    C:Hide()
end)

test("leaving the group clears the lines", function()
    names = {}
    E:FireEvent("GROUP_STEPS_CHANGED")
    local fire = UI.fire or function() end
    fire("GROUP_ROSTER_UPDATE")
    local T = Draw()
    eq(T.group, nil, "gone")
    eq(next(DS.partners), nil, "forgotten")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
