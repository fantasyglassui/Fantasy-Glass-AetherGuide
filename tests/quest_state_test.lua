-- 9.0 work order 17, quest state and unusual objectives (9141-9150):
-- objective kinds, credit uncertainty, item use readiness, starter items,
-- availability, breadcrumb recovery, turn-in places, reward bag space,
-- repeatability and the quest log reconciliation.
-- Run from the repo root: lua5.1 tests/quest_state_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "QuestIntel.lua", "QuestKnowledge.lua",
    "QuestObjectives.lua", "QuestLogTidy.lua", "QuestLogPlan.lua", "QuestState.lua" })
local test, eq, E, at = H.test, H.eq, H.Engine, H.at
local QS, QM = E.QuestState, E.QuestMastery
print("AetherGuide 9.0: quest state and unusual objectives")

local function has(text, part, m) if not tostring(text):find(part, 1, true) then error((m or "") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end end
local function hasnt(text, part, m) if tostring(text):find(part, 1, true) then error((m or "") .. ": '" .. part .. "' in: " .. tostring(text), 2) end end

local facts = {
    [1] = { k = { 100 } },                         -- kill
    [2] = { i = { 200 } },                         -- collect
    [3] = { t = { "The old tower", 1429, 40, 50 } }, -- explore
    [4] = {},                                      -- talk
    [5] = { c = { 101 }, s = 300 },                -- scripted, with an item handed out
    [6] = { o = { 400 }, n = { 301 } },            -- object, with an item needed
    [7] = { bc = 9 },                              -- lead-in to 9
    [8] = { nx = 9 },
    [9] = { x = { 10 } },
}
local npcs = { [100] = { name = "Wolf" }, [101] = { name = "Spirit" } }
local function Look(over)
    local look = {
        facts = function(q) return facts[q] end, npc = function(id) return npcs[id] end,
        itemName = function(i) return "Item " .. i end, object = function(id) return { name = "Crate " .. id } end,
        faction = function() return "Stormwind" end, spell = function() return "Spell" end,
        log = function() return {} end, done = function() return false end, onQuest = function() return false end,
        count = function() return 0 end, mapName = function() return "Elwynn Forest" end,
    }
    for k, v in pairs(over or {}) do look[k] = v end
    return look
end

---------------------------------------------------------------------------
-- 9141
---------------------------------------------------------------------------
test("9141 each kind of objective gets its own instruction", function()
    local kinds = {}
    for q = 1, 6 do kinds[q] = QS.Adapt(q, Look())[1].kind end
    eq(kinds[1], "kill", "kill"); eq(kinds[2], "item", "item"); eq(kinds[3], "explore", "explore")
    eq(kinds[4], "dialogue", "a quest with no objectives is a talk"); eq(kinds[5], "scripted", "credit creatures are scripted")
    eq(kinds[6], "object", "object")
    local seen = {}
    for _, k in ipairs({ "kill", "item", "explore", "dialogue", "scripted" }) do
        local text = QS.INSTRUCTION[k]
        assert(text and not seen[text], k .. " has its own instruction")
        seen[text] = true
    end
end)

test("9141 the quest log's own objective types are read too", function()
    local rows = QS.Adapt(3, Look({ log = function() return { { text = "Tower explored", kind = "event" } } end }))
    eq(rows[1].kind, "explore", "an event with a place to reach is exploring")
    rows = QS.Adapt(4, Look({ log = function() return { { text = "Speak to the mayor", kind = "event" } } end }))
    eq(rows[1].kind, "scripted", "an event without a place is scripted")
    eq(QS.LogKind({ kind = "monster" }, { c = { 1 } }), "scripted", "a monster objective credited by script")
    eq(QS.LogKind({ kind = "weird" }, {}), "unknown", "unknown type")
end)

test("9141 the objective inspector says how each objective counts", function()
    local look = Look({ level = 5, map = 1429, ref = function() return nil end, questLevel = function() return 5 end,
        ender = function() return nil end })
    local text = {}
    for _, s in ipairs(QM.Explain(3, look)) do text[#text + 1] = s.head; for _, l in ipairs(s.lines) do text[#text + 1] = l end end
    text = table.concat(text, "\n")
    has(text, "How each objective counts:", "section")
    has(text, "Explore: walk into the place", "explore instruction")
end)

---------------------------------------------------------------------------
-- 9142
---------------------------------------------------------------------------
test("9142 credit uncertainty: scripted, group kills, shared loot, escorts", function()
    eq(#QS.CreditNotes(1, Look()), 0, "solo kill quest: nothing uncertain")
    local solo = table.concat(QS.CreditNotes(5, Look()), "\n")
    has(solo, "game's script", "scripted credit")
    local group = table.concat(QS.CreditNotes(1, Look({ grouped = true })), "\n")
    has(group, "party's kills", "group kills")
    has(table.concat(QS.CreditNotes(2, Look({ grouped = true })), "\n"), "only for one looter", "shared loot")
    has(table.concat(QS.CreditNotes(1, Look({ escort = function() return true end })), "\n"), "escort", "escort range")
    has(QS.CreditNotes(999, Look())[1], "doesn't cover", "no data")
end)

---------------------------------------------------------------------------
-- 9143
---------------------------------------------------------------------------
test("9143 item use readiness, never using the item", function()
    local used = false
    UseItemByName = function() used = true end
    UseContainerItem = function() used = true end
    local rows = QS.ItemUse(5, Look({ count = function(i) return i == 300 and 1 or 0 end }))
    eq(#rows, 1, "the handed-out item"); eq(rows[1].have, 1, "in bags"); eq(rows[1].given, true, "given")
    local text = table.concat(QS.ItemUseLines(rows), "\n")
    has(text, "in your bags, ready", "ready"); has(text, "Use it on Spirit", "target from the credit creature")
    has(text, "never uses an item", "says it won't use it")
    local six = table.concat(QS.ItemUseLines(QS.ItemUse(6, Look())), "\n")
    has(six, "not in your bags yet", "needed item missing"); has(six, "Use it at Crate 400", "object target")
    local none = table.concat(QS.ItemUseLines(QS.ItemUse(1, Look())), "\n")
    has(none, "lists no item", "nothing to use")
    eq(used, false, "no item was used")
end)

---------------------------------------------------------------------------
-- 9144
---------------------------------------------------------------------------
test("9144 starter items: how you get them and what the quest needs", function()
    local guides = { g = { id = "g", steps = {
        at("ACCEPT", { questId = 50, item = 700 }), at("ACCEPT", { questId = 51, item = 701, minLevel = 20 }),
        at("ACCEPT", { questId = 52 }),
    } } }
    local items = { [700] = { "Torn Note", { 1 }, {}, {}, {} }, [701] = { "Old Map", {}, {}, { 5 }, {} } }
    local idx = QS.StarterIndex(guides, { item = function(i) return items[i] end, itemName = function(i) return items[i] and items[i][1] end,
        ref = function(q) return q == 50 and { level = 10, side = "A", pre = { 49 } } or nil end, rep = function() return nil end })
    eq(idx[700].how, "drop", "dropped"); eq(idx[701].how, "vendor", "bought")
    eq(idx[700].level, 10, "level from the reference"); eq(idx[701].level, 20, "level from the route")
    eq(idx[700].pre[1], 49, "quest needed first")
    eq(idx[52], nil, "an ordinary pickup isn't a starter")
    has(QS.StarterLine(idx[700]), "dropped by creatures", "line")
    has(QS.StarterLine(idx[700]), "level 10", "requirement shown")
    local unk = QS.StarterIndex({ g = { steps = { at("ACCEPT", { questId = 60, item = 799 }) } } }, { item = function() return nil end })
    eq(unk[799].how, "unknown", "no data: unknown, not guessed")
end)

---------------------------------------------------------------------------
-- 9145
---------------------------------------------------------------------------
test("9145 availability: sourced limits, else unknown said plainly", function()
    local r = QS.Availability(1, Look())
    eq(r.known, false, "nothing documented"); has(r.lines[1], "Availability unknown", "says unknown")
    r = QS.Availability(9, Look({ done = function(q) return q == 10 end }))
    eq(r.known, true, "an either-or quest is a documented limit"); has(r.lines[1], "Closed for good", "exclusive")
    r = QS.Availability(1, Look({ rep = function() return { mn = { 72, 5 }, mx = { 72, 7 } } end, standing = function() return 6 end }))
    has(table.concat(r.lines, "\n"), "Offered from Friendly", "minimum standing")
    has(table.concat(r.lines, "\n"), "No longer offered at Revered", "maximum standing")
    has(table.concat(r.lines, "\n"), "you're Honored", "your standing")
    r = QS.Availability(1, Look({ event = function() return { title = "Harvest Festival", start = 100, finish = 200 } end, now = 150,
        duration = function(s) return s .. "s" end }))
    has(r.lines[1], "Only during Harvest Festival: on now, 50s left", "world event window")
end)

---------------------------------------------------------------------------
-- 9146
---------------------------------------------------------------------------
test("9146 breadcrumb recovery: what you need first, and skipped lead-ins", function()
    local refs = { [9] = { pre = { 8 } }, [8] = { pre = { 7 } }, [7] = { pre = {} } }
    local look = Look({ ref = function(q) return refs[q] end, leadIns = function(q) return q == 9 and { 6 } or {} end,
        done = function(q) return q == 7 end,
        giver = function(q) return q == 8 and { name = "Marshal", mapName = "Elwynn Forest", x = 40, y = 60 } or nil end })
    local r = QS.ChainRecovery(9, look)
    eq(#r.need, 1, "one earlier quest missing"); eq(r.need[1], 8, "quest 8"); eq(r.start, 8, "start with it")
    eq(r.optional[1], 6, "skipped lead-in")
    local text = table.concat(r.lines, "\n")
    has(text, "from Marshal in Elwynn Forest (40, 60)", "where to take it")
    has(text, "only a lead-in, so you don't need it", "lead-in explained")
    local ok = QS.ChainRecovery(8, look)
    eq(ok.start, 8, "nothing missing: take it"); has(ok.lines[1], "Nothing earlier is missing", "line")
end)

---------------------------------------------------------------------------
-- 9147
---------------------------------------------------------------------------
test("9147 alternate turn-ins with their conditions, yours first", function()
    local guides = {
        a = { id = "a", steps = { at("TURNIN", { questId = 70, npc = "Ally Captain", faction = "Alliance", x = 10, y = 10 }) } },
        h = { id = "h", steps = { at("TURNIN", { questId = 70, npc = "Horde Captain", faction = "Horde", x = 80, y = 80 }) } },
    }
    local list = QS.TurnIns(70, guides, function(s) return s.faction == "Horde" end)
    eq(#list, 2, "two places"); eq(list[1].npc, "Horde Captain", "yours first"); eq(list[1].applies, true, "applies")
    local line = QS.TurnInLine(list[2], function() return "Elwynn Forest" end)
    has(line, "only for faction Alliance", "condition"); hasnt(line, "yours", "not yours")
end)

---------------------------------------------------------------------------
-- 9148
---------------------------------------------------------------------------
test("9148 reward bag space, with unknown slots kept apart", function()
    eq(QS.RewardSpace({ { free = 3 }, { free = 0 } }, 1).status, "ok", "room")
    eq(QS.RewardSpace({ { free = 0 }, { free = 0 } }, 1).status, "full", "full")
    eq(QS.RewardSpace({ { free = 1 }, { free = 0 } }, 2).status, "short", "short")
    eq(QS.RewardSpace({ { free = 0 }, { free = nil } }, 1).status, "unknown", "a bag that can't be read")
    eq(QS.RewardSpace({ { free = 4, family = 1 } }, 1).status, "full", "a quiver doesn't count")
    eq(QS.RewardSpace({ { free = 0 } }, 0).status, "noreward", "no reward")
    eq(QS.RewardSpace({ { free = 0 } }, nil).status, "full", "unknown reward, full bags")
    has(QS.RewardSpaceLine(QS.RewardSpace({ { free = 0 }, { free = nil } }, 1)), "couldn't be read", "unknown line")
    eq(QS.RewardSpaceLine(QS.RewardSpace({ { free = 3 } }, 1)), nil, "no line with room")
    -- Under a hand-in step, from the game's bags (a hidden value counts as unknown).
    E:SetSetting("rewardSpaceCheck", true)
    local function NoteLine(id, step)
        for _, p in ipairs(E.noteProviders) do if p.id == id then return p.fn(step) end end
    end
    C_Container = { GetContainerNumFreeSlots = function() return 0, 0 end }
    has(NoteLine("rewardSpace", at("TURNIN", { questId = 1, reward = 2 })), "bags are full", "note line under the hand-in")
    eq(NoteLine("rewardSpace", at("COMPLETE", { questId = 1 })), nil, "not under other steps")
    local secret = E.Plain
    E.Plain = function(v) if v == 0 then return nil end return secret(v) end   -- the game hides the counts
    has(NoteLine("rewardSpace", at("TURNIN", { questId = 1, reward = 1 })), "couldn't be read", "hidden counts are unknown, not zero")
    E.Plain = secret
    C_Container = nil
end)

---------------------------------------------------------------------------
-- 9149
---------------------------------------------------------------------------
test("9149 daily, repeatable, one time and unknown", function()
    local reps = { [1] = { p = 1 }, [2] = { r = { 72, 250 } } }
    local look = { rep = function(q) return reps[q] end, daily = function(q) return q == 3 or nil end,
        steps = function(q) return q == 4 and { { oneTime = true } } or {} end }
    eq(QS.Repeatability(1, look), "repeatable", "data repeatable flag")
    eq(QS.Repeatability(2, look), "once", "data record without the flag")
    eq(QS.Repeatability(3, look), "daily", "the game says daily")
    eq(QS.Repeatability(4, look), "once", "the route says one time")
    eq(QS.Repeatability(5, look), "unknown", "nothing known")
    local g = QS.GroupByRepeat({ { questID = 1 }, { questID = 3 }, { questID = 5 } }, look)
    eq(#g.repeatable, 1, "grouped"); eq(#g.daily, 1, "daily group"); eq(#g.unknown, 1, "unknown group")
end)

test("9149 the quest log plan separates them", function()
    local LP = E.QuestLogPlan
    E.QuestLogTidy.LogQuests = function() return { { questID = 1, title = "One", level = 10 }, { questID = 2, title = "Two", level = 10 } } end
    E.QuestFactsData = { questFacts = {}, questRep = { [1] = { p = 1 } } }
    LP.cache = nil
    local plan = LP:Plan()
    assert(plan.byRepeat, "plan groups by repeatability")
    eq(#plan.byRepeat.repeatable, 1, "one repeatable"); eq(#plan.byRepeat.unknown, 1, "one unknown")
    E.QuestFactsData = nil
end)

---------------------------------------------------------------------------
-- 9150
---------------------------------------------------------------------------
test("9150 quest log reconciliation with manual fixes", function()
    local g = { id = "rec", steps = {
        at("ACCEPT", { questId = 81 }), at("TURNIN", { questId = 81 }),   -- 1, 2: passed, still in log
        at("ACCEPT", { questId = 82 }),                                   -- 3: passed, missing
        at("ACCEPT", { questId = 83 }), at("TURNIN", { questId = 83 }),   -- 4, 5: passed, done
        at("TURNIN", { questId = 82 }),                                   -- 6: ahead
        at("ACCEPT", { questId = 84 }),                                   -- 7: ahead
    } }
    local onq = { [81] = true, [90] = true }
    local r = QS.Reconcile(g, 6, { applies = function() return true end, done = function(q) return q == 83 end,
        onQuest = function(q) return onq[q] end, logIds = { 81, 90 } })
    local kinds = {}
    for _, it in ipairs(r.issues) do kinds[it.quest] = it end
    eq(kinds[81].kind, "stillInLog", "handed in by the route, still in the log"); has(kinds[81].fix, "step 2", "fix names the step")
    eq(kinds[82].kind, "missing", "picked up by the route, not in the log"); has(kinds[82].fix, "step 3", "go back")
    eq(kinds[90].kind, "offRoute", "not on this route")
    eq(kinds[83], nil, "done: fine"); eq(kinds[84], nil, "ahead: fine")
end)

test("/ag quest words are there", function()
    local QK = E.QuestKnowledge
    for _, w in ipairs({ "kinds", "credit", "use", "starters", "when", "resume", "turnin", "repeat", "reconcile" }) do
        assert(QK.subs[w], "/ag quest " .. w)
    end
    assert(pcall(QK.subs.reconcile.fn, ""), "reconcile runs")
    assert(pcall(QK.subs.starters.fn, ""), "starters runs")
end)

H.done()
