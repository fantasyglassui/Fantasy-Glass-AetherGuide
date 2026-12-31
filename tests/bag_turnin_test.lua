-- 9.0 Bag space before a zone (ZoneBags.lua) and turn-ins in one hub
-- (TurnInBatch.lua): the zone stay ahead, quest item slots from the real
-- quest data (QuestFacts counts, stack sizes when the game has them, else
-- one slot each and "about"), less what you carry, against free bag slots;
-- the hand-ins at one town (same quest giver, 60 yards, or the same guide
-- section), completed quests only, "Also hand in X here (completed)" for a
-- later hand-in in the same hub; one quiet line each on the Modern Glass
-- tracker (no warning box) and on Today's Up next; the guide's order never
-- changes; settings on by default.
-- Run from the repo root: lua5.1 tests/bag_turnin_test.lua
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
local function has(text, part, what) if not tostring(text):find(part, 1, true) then error((what or "") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end end
print("AetherGuide 9.0: bag space before a zone, turn-ins in one hub")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
UI.runTimers(4)
local ZB, TB, C = E.ZoneBags, E.TurnInBatch, E.ConceptA
-- The quest data isn't loaded for this; here something else has (a quest window).
eq(E.QuestMastery.Data(), nil, "not loaded at login")
assert(E.QuestMastery.Data(true), "the quest data")

-- The game: zone names, stack sizes (Goretusk Liver 20, the stew's four
-- items 10, Gnoll Paw 20; Red Leather Bandana not loaded yet), bags,
-- free slots, the quest log. Quest ids, items, counts, quest givers'
-- spots and names are the real data's (QuestFacts, QuestNames).
local NAMES = { [1436] = "Westfall", [1429] = "Elwynn Forest" }
C_Map.GetMapInfo = function(id) return { mapID = id, name = NAMES[id] or "Elwynn Forest", mapType = 3, parentMapID = 1415 } end
local STACK = { [723] = 20, [729] = 10, [730] = 10, [731] = 10, [732] = 10, [725] = 20 }
C_Item.GetItemInfo = function(id)
    if not STACK[id] then return nil end
    return "Item " .. id, nil, 1, 10, 0, "Quest", "Quest", STACK[id], "", nil, 0, 12, 0, 1
end
local bags = {}
C_Item.GetItemCount = function(id) return bags[id] or 0 end
local free = 1
C_Container.GetContainerNumFreeSlots = function() return free, 0 end
local inLog, complete = {}, {}
C_QuestLog.IsOnQuest = function(q) return inLog[q] == true end
C_QuestLog.IsComplete = function(q) return complete[q] == true end
C_QuestLog.GetQuestObjectives = function() return {} end
local TITLES = { [12] = "The People's Militia", [22] = "Goretusk Liver Pie", [38] = "Westfall Stew",
    [102] = "Patrolling Westfall", [151] = "Poor Old Blanchy", [153] = "Red Leather Bandanas" }
C_QuestLog.GetTitleForQuestID = function(q) return TITLES[q] end
local fighting = false
InCombatLockdown = function() return fighting end

-- Elwynn, then Westfall: Sentinel Hill (Gryan Stoutmantle 56.3,47.5; Scout
-- Riell's tower 54.0,53.0, 150 yards off), Saldean's Farm (56.4,30.5 and
-- 59.9,19.4), and back to Sentinel Hill for The People's Militia.
local function W(action, q, x, y, extra)
    local s = { action = action, questId = q, zoneMapId = 1436, x = x, y = y }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
E:RegisterGuide({
    id = "bagturnin_test", title = "Bags and turn-ins test (10-20)", faction = "Alliance", minLevel = 10, maxLevel = 20,
    steps = {
        { action = "GRIND", zoneMapId = 1429, x = 40, y = 70, note = "Grind." },           -- 1
        { action = "GRIND", zoneMapId = 1429, x = 41, y = 71, note = "Grind." },           -- 2
        { action = "GRIND", zoneMapId = 1429, x = 42, y = 72, note = "Grind." },           -- 3
        W("ACCEPT", 12, 56.33, 47.52, { section = "Sentinel Hill" }),                     -- 4
        W("ACCEPT", 102, 56.42, 47.62),                                                   -- 5
        W("ACCEPT", 153, 53.98, 52.98),                                                   -- 6
        W("ACCEPT", 22, 56.42, 30.52, { section = "Saldean's Farm" }),                   -- 7
        W("ACCEPT", 38, 56.42, 30.52),                                                    -- 8
        W("COMPLETE", 22, 50, 35), W("COMPLETE", 38, 50, 35),                             -- 9, 10
        W("COMPLETE", 102, 50, 40), W("COMPLETE", 153, 50, 55),                           -- 11, 12
        W("TURNIN", 22, 56.42, 30.52), W("TURNIN", 38, 56.42, 30.52),                     -- 13, 14
        W("TURNIN", 102, 56.42, 47.62, { section = "Sentinel Hill" }),                   -- 15
        W("ACCEPT", 151, 56.40, 47.60),                                                   -- 16
        W("TURNIN", 153, 53.98, 52.98),                                                   -- 17
        W("COMPLETE", 151, 45, 20, { section = "Saldean's Farm" }),                      -- 18
        W("TURNIN", 151, 59.92, 19.42),                                                   -- 19
        W("TURNIN", 12, 56.33, 47.52, { section = "Sentinel Hill" }),                    -- 20
    },
})
local G = E:GetGuide("bagturnin_test")
assert(G, "the test guide")
local function Go(i) E:SelectGuide("bagturnin_test", i); ZB.cache = nil; TB.hubCache = nil; UI.runTimers(3) end
local function Layout() C:ReflowTracker(); UI.runTimers(1); return C.glassTrackerLayout end
local function Copy(t) local o = {}; for k, v in pairs(t) do o[k] = type(v) == "table" and Copy(v) or v end; return o end
local function Same(a, b)
    for k, v in pairs(a) do
        if type(v) == "table" then if type(b[k]) ~= "table" or not Same(v, b[k]) then return false end
        elseif b[k] ~= v then return false end
    end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

---------------------------------------------------------------------------
-- Bag space: pure parts
---------------------------------------------------------------------------
test("the stay to warn about: the next one a few steps ahead, or the one just entered", function()
    local runs = ZB.Runs(G.steps, function(s) return s.zoneMapId end)
    eq(#runs, 2, "Elwynn, Westfall")
    local r, from = ZB.Target(runs, 1)
    eq(r.zone, 1436, "step 1: Westfall is 3 steps ahead")
    r = ZB.Target({ { zone = 1, first = 1, last = 20 }, { zone = 2, first = 21, last = 30 } }, 2)
    eq(r.zone, 1, "step 2 of a long stay: just entered")
    r, from = ZB.Target(runs, 3)
    eq(r.zone, 1436, "step 3: Westfall is next"); eq(from, 4, "counted from its first step")
    r, from = ZB.Target(runs, 5)
    eq(r.zone, 1436, "step 5: just entered"); eq(from, 5, "from here on")
    eq(ZB.Target(runs, 12), nil, "deep in Westfall: nothing")
    eq(ZB.Target({ { zone = 1, first = 1, last = 20 }, { zone = 2, first = 21, last = 30 } }, 10), nil, "the next stay is far off")
end)

test("slots: count over stack size, unknown stacks one slot each (about), carried items taken off", function()
    local facts = { [1] = { i = { 10 }, ic = { [10] = 8 } }, [2] = { i = { 11, 12 }, ic = { [11] = 25 } }, [3] = { i = { 13 } } }
    local have, stacks = { [11] = 5 }, { [10] = 20, [11] = 20 }
    local look = { facts = function(q) return facts[q] end, done = function(q) return q == 3 end,
        log = function() return {} end, count = function(i) return have[i] or 0 end,
        stack = function(i) return stacks[i] end, name = function(i) return "Item " .. i end }
    local need = ZB.Need({ 1, 2, 3 }, look)
    -- 10: 8 of 20 a stack: 1. 11: 25, 5 carried: 2 stacks less the 1 there: 1. 12: unknown: 1, about. 13: quest done.
    eq(need.slots, 3, "slots"); eq(need.count, 8 + 20 + 1, "items to collect"); eq(need.about, true, "about")
    have[10] = 8
    need = ZB.Need({ 1 }, look)
    eq(need.slots, 0, "carrying them all: nothing")
    eq(#need.items, 0, "and no rows")
    eq(ZB.Text("Westfall", { slots = 3, items = {}, about = false }, 3), nil, "enough room: no warning")
    local text, tip = ZB.Text("Westfall", { slots = 9, count = 14, about = false, items = { { item = 1, name = "Goretusk Liver", missing = 8 } } }, 6, 4)
    eq(text, "Westfall: quest items need 9 bag slots, 6 free. Sell 4 grey items at the next vendor, or bank some.", "the warning")
    eq(tip[1], "Goretusk Liver: 8 to collect", "the tooltip")
    text = ZB.Text("Westfall", { slots = 9, count = 14, about = true, items = {} }, 6, 0)
    has(text, "quest items need about 9 bag slots, 6 free. Make room at the next vendor or the bank.", "about, no greys")
end)

---------------------------------------------------------------------------
-- Bag space: the game
---------------------------------------------------------------------------
test("before Westfall: the real quest items need about 8 slots, 5 free: one quiet line on the tracker", function()
    free = 1
    Go(3)
    local r = ZB:Current()
    assert(r, "a warning")
    -- 723 x8 (1), 729-732 x3 (4), 725 x8 (1); 829 x15 and Blanchy's 1528 x8,
    -- stacks not known yet (1 each, about).
    eq(r.need.slots, 8, "slots"); eq(r.free, 5, "free slots over bags 0-4")
    has(r.text, "Westfall: quest items need about 8 bag slots, 5 free.", "the words")
    local T = Layout()
    local found
    for _, a in ipairs(T.advice) do if a:find("Westfall: quest items", 1, true) then found = a end end
    assert(found, "on the Glass tracker")
    for _, w in ipairs(T.warnings) do assert(not w:find("bag slots", 1, true), "not a warning box") end
end)

test("enough room, or items already carried: no line", function()
    free = 2
    Go(3)
    eq(ZB:Current(), nil, "10 free slots: enough")
    free = 1
    bags[723], bags[729], bags[730], bags[731], bags[732] = 8, 3, 3, 3, 3
    Go(3)
    eq(ZB:Current(), nil, "liver and stew items carried: 3 slots, 5 free")
    bags = {}
end)

test("bag space setting: on by default; off: no line", function()
    local def
    for _, d in ipairs(E.settingDefs) do if d.key == "zoneBagSpace" then def = d end end
    assert(def and def.default == true, "on by default")
    free = 1
    E:SetSetting("zoneBagSpace", false)
    Go(3)
    eq(ZB:Current(), nil, "off")
    E:SetSetting("zoneBagSpace", true)
    Go(3)
    assert(ZB:Current(), "on again")
end)

test("in a fight: nothing is worked out", function()
    free = 1
    Go(3)
    fighting = true
    ZB.cache = nil
    eq(ZB:Current(), nil, "no new count in combat")
    fighting = false
end)

---------------------------------------------------------------------------
-- Turn-ins in one hub
---------------------------------------------------------------------------
local DIMS = function(map) return E.GuideMapDimensions[map] end
test("one hub: the same quest giver, 60 yards, or the same section a little further", function()
    local gryan = { map = 1436, x = 56.33, y = 47.52, section = "Sentinel Hill" }
    local near = { map = 1436, x = 56.42, y = 47.62, section = "Sentinel Hill" }
    local tower = { map = 1436, x = 53.98, y = 52.98, section = "Sentinel Hill" }
    local farm = { map = 1436, x = 56.42, y = 30.52, section = "Saldean's Farm" }
    assert(TB.Yards(gryan, near, DIMS) < 10, "a few yards")
    eq(TB.SameHub(gryan, near, DIMS), true, "next to each other")
    local y = TB.Yards(gryan, tower, DIMS)
    assert(y > 60 and y < 250, "the tower: " .. y .. " yards")
    eq(TB.SameHub(gryan, tower, DIMS), true, "the same section")
    tower.section = nil
    eq(TB.SameHub(gryan, tower, DIMS), false, "no section: too far")
    eq(TB.SameHub(gryan, farm, DIMS), false, "the farm")
    eq(TB.SameHub({ npc = 234 }, { npc = 234, map = 1, x = 1, y = 1 }, DIMS), true, "the same quest giver")
    eq(TB.SameHub(gryan, { map = 1429, x = 56.33, y = 47.52 }), false, "another map")
end)

test("3 turn-ins at Sentinel Hill: completed quests only, the quests in the tooltip", function()
    complete = { [102] = true, [153] = true, [22] = true, [38] = true }
    Go(15)
    local lines = TB:HubLines(G, 15)
    eq(lines[1].text, "2 turn-ins at Sentinel Hill", "102 and 153 (12 is later, not here)")
    eq(lines[1].tip[1], "Patrolling Westfall", "the tooltip"); eq(lines[1].tip[2], "Red Leather Bandanas", "both")
    complete[153] = nil
    Go(15)
    eq(#TB:HubLines(G, 15), 0, "one completed: nothing to batch")
    complete = { [22] = true, [38] = true }
    Go(12)
    lines = TB:HubLines(G, 12)
    eq(lines[1].text, "2 turn-ins at Saldean's Farm", "the next turn-ins, a step ahead")
end)

test("also hand in: a completed quest the guide hands in later in this hub", function()
    complete = { [102] = true, [153] = true, [12] = true }
    Go(15)
    local lines = TB:HubLines(G, 15)
    eq(#lines, 2, "the batch and the advice")
    eq(lines[2].text, "Also hand in The People's Militia here (completed).", "step 20 is at Sentinel Hill")
    eq(lines[2].tip[1], "The People's Militia (step 20 in the guide)", "where the guide has it")
    complete[151] = true
    lines = TB:HubLines(G, 15)
    for _, l in ipairs(lines) do assert(not l.text:find("Blanchy", 1, true), "the farm's hand-in isn't here") end
    complete[12] = nil
    TB.hubCache = nil
    lines = TB:HubLines(G, 15)
    for _, l in ipairs(lines) do assert(not l.text:find("Militia", 1, true), "not completed: not suggested") end
end)

test("never reorders or completes: the guide and the step stay as they were", function()
    complete = { [102] = true, [153] = true, [12] = true }
    local before = Copy(G.steps)
    Go(15)
    TB:HubLines(G, 15)
    Layout()
    assert(Same(before, G.steps), "the steps are the same")
    local _, idx = E:GetActiveStep()
    eq(idx, 15, "still on step 15")
end)

test("Glass tracker and Today: one line each, under the objective and in Up next", function()
    complete = { [102] = true, [153] = true, [12] = true }
    Go(15)
    local T = Layout()
    -- v11 (TrackerFocus:Tip): the tracker keeps one tip under the objective,
    -- the first in the providers' order; Today's Up next keeps them all.
    eq(T.advice[1], "2 turn-ins at Sentinel Hill", "the batch on the tracker")
    eq(#T.advice, 1, "one tip on the tracker")
    eq(T.tipKey, "bagturnin_test/15", "the tip can be dismissed for this step")
    eq(C.GLASS_TRACKER_W, 340, "the tracker's width")
    local cards = C:GlassToday(G, 15, G.steps[15])
    local nextCard
    for _, card in ipairs(cards) do if card.key == "next" then nextCard = card end end
    assert(nextCard and nextCard.advice, "advice on Up next")
    eq(nextCard.advice[1].text, "2 turn-ins at Sentinel Hill", "the batch on Today")
    eq(nextCard.advice[1].tipTitle, "Hand in here", "with a tooltip")
    eq(nextCard.advice[2] and nextCard.advice[2].text, "Also hand in The People's Militia here (completed).", "the advice on Today")
end)

test("turn-in setting: on by default; off: no lines", function()
    local def
    for _, d in ipairs(E.settingDefs) do if d.key == "turnInHub" then def = d end end
    assert(def and def.default == true, "on by default")
    E:SetSetting("turnInHub", false)
    eq(#TB:HubLines(G, 15), 0, "off")
    E:SetSetting("turnInHub", true)
end)

test("classic tracker: a line under the step for each; none under the Glass tracker", function()
    local function Note(id, i)
        for _, p in ipairs(E.noteProviders) do if p.id == id then return p.fn(G.steps[i], G, i) end end
    end
    free = 1
    complete = { [102] = true, [153] = true, [12] = true }
    Go(3)
    eq(Note("zoneBags", 3), nil, "Glass tracker on: its own line")
    local glass = C.GlassTrackerActive
    C.GlassTrackerActive = function() return false end
    has(Note("zoneBags", 3), "Westfall: quest items need about 8 bag slots, 5 free.", "bag line")
    Go(15)
    local line = Note("turnInHub", 15)
    has(line, "Also hand in The People's Militia here (completed).", "also")
    C.GlassTrackerActive = glass
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
