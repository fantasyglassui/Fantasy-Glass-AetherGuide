-- One-line quest summary (QuestSummary.lua).
-- Run from the repo root: lua5.1 tests/quest_summary_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "QuestSummary.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local QS = Engine.QuestSummary
print("One-line quest summary")

test("objective names lose their counts", function()
    eq(QS.Name("Kobold Vermin slain: 3/10"), "Kobold Vermin", "slain")
    eq(QS.Name("Tough Wolf Meat: 2/8"), "Tough Wolf Meat", "item")
    eq(QS.Name("3/10 Kobold Vermin"), "Kobold Vermin", "count first")
end)

test("what's left, in a few words", function()
    eq(QS.Part({ type = "monster", text = "Kobold Vermin slain: 0/10", numRequired = 10, numFulfilled = 0 }), "kill 10 Kobold Vermin", "none yet")
    eq(QS.Part({ type = "monster", text = "Kobold Vermin slain: 3/10", numRequired = 10, numFulfilled = 3 }), "kill 7 more Kobold Vermin", "some")
    eq(QS.Part({ type = "item", text = "Tough Wolf Meat: 0/8", numRequired = 8, numFulfilled = 0 }), "collect 8 Tough Wolf Meat", "items")
    eq(QS.Part({ type = "item", text = "Tough Wolf Meat: 8/8", numRequired = 8, numFulfilled = 8, finished = true }), nil, "done")
end)

test("a step's summary with the way from where you got the quest", function()
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 7, x = 50, y = 50 }),
        H.at("COMPLETE", { questId = 7, x = 50, y = 30 }),
        H.at("COMPLETE", { questId = 8, x = 52, y = 51 }),
    })
    H.objectives[7] = {
        { type = "monster", text = "Kobold Vermin slain: 3/10", numRequired = 10, numFulfilled = 3 },
        { type = "item", text = "Candle: 0/5", numRequired = 5, numFulfilled = 0 },
    }
    eq(QS:For(g.steps[2], g), "Kill 7 more Kobold Vermin and collect 5 Candle, north of where you got the quest.", "summary")
    H.objectives[8] = { { type = "monster", text = "Wolf slain: 0/4", numRequired = 4, numFulfilled = 0 } }
    eq(QS:For(g.steps[3], g), "Kill 4 Wolf.", "close by: no direction")
    eq(QS:For(H.at("COMPLETE", { questId = 99 }), g), nil, "not in the log")
end)

test("it shows under the step", function()
    local g = H.newGuide({ H.at("COMPLETE", { questId = 8 }) })
    local found
    for _, l in ipairs(Engine:GetNoteLines(g.steps[1], g, 1)) do if l == "Kill 4 Wolf." then found = true end end
    assert(found, "note line")
end)

H.done()
