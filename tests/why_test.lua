-- "Why did this step skip?": each reason matches what the engine decided.
-- Run from the repo root: lua5.1 tests/why_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "SkipChain.lua", "Why.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Why = Engine.Why
print("AetherGuide why")

local function reason(g, idx)
    local done, reasons = Why:Explain(g, idx)
    return done, reasons[1] or ""
end

local function has(text, part) return text:find(part, 1, true) ~= nil end

test("a step for another class says so", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 100, class = "MAGE" }), H.at("ACCEPT", { questId = 101 }) })
    local done, r = reason(g, 1)
    eq(done, true, "done")
    assert(has(r, "another class"), r)
end)

test("a step for the other faction says so", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 102, faction = "Horde" }) })
    local _, r = reason(g, 1)
    assert(has(r, "other faction"), r)
end)

test("a skipped step says you skipped it", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 103 }), H.at("ACCEPT", { questId = 104 }) })
    Engine:SelectGuide(g.id, 1)
    AetherGuideCharDB.skippedSteps = { [g.id] = { [1] = true } }
    local done, r = reason(g, 1)
    eq(done, true, "done")
    assert(has(r, "You skipped it"), r)
    AetherGuideCharDB.skippedSteps = {}
end)

test("a pickup you already have, and one you've done", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 105 }), H.at("ACCEPT", { questId = 106 }) })
    H.onQuest[105] = true
    H.completedQuests[106] = true
    local _, a = reason(g, 1)
    local _, b = reason(g, 2)
    assert(has(a, "already have this quest"), a)
    assert(has(b, "already done this quest"), b)
    H.onQuest[105], H.completedQuests[106] = nil, nil
end)

test("a level-up step gives the level", function()
    H.player.level = 12
    local g = H.newGuide({ H.at("GRIND", { level = 11 }) })
    local _, r = reason(g, 1)
    assert(has(r, "level 11"), r)
    H.player.level = 10
end)

test("a turn-in whose pickup was skipped points at the pickup", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 107 }), H.at("TURNIN", { questId = 107 }) })
    AetherGuideCharDB.skippedSteps = { [g.id] = { [1] = true } }
    local done, r = reason(g, 2)
    eq(done, true, "done")
    assert(has(r, "pickup (step 1) was skipped"), r)
    AetherGuideCharDB.skippedSteps = {}
end)

test("a turn-in the route never picks up says so", function()
    local g = H.newGuide({ H.at("TURNIN", { questId = 108 }) })
    local done, r = reason(g, 1)
    eq(done, true, "done")
    assert(has(r, "never picks it up"), r)
end)

test("a pickup closed off by another quest names it", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 109, excl = { 110 }, note = "Accept Red Path from Bob" }) })
    H.completedQuests[110] = true
    local done, r = reason(g, 1)
    eq(done, true, "done")
    assert(has(r, "closes it off"), r)
    H.completedQuests[110] = nil
end)

test("a pickup waiting for a level says which", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 111, minLevel = 20 }) })
    local done, reasons = Why:Explain(g, 1)
    eq(done, false, "not done")
    assert(has(table.concat(reasons, " "), "level 20"), table.concat(reasons, " "))
end)

test("Explain agrees with the engine on every step", function()
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 120 }), H.at("COMPLETE", { questId = 120 }), H.at("TURNIN", { questId = 120 }),
        H.at("ACCEPT", { questId = 121, class = "PRIEST" }), H.at("TURNIN", { questId = 122 }),
        H.at("ACCEPT", { questId = 123 }),
    })
    H.completedQuests[120] = true
    for i = 1, #g.steps do
        local done = Why:Explain(g, i)
        local engine = Engine.IsStepDone(Engine, g, i) or Engine.MovedPast(Engine, g, i)
        eq(done, engine, "step " .. i)
    end
    H.completedQuests[120] = nil
end)

test("steps the focus jumps over are remembered with their reason", function()
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 130 }), H.at("ACCEPT", { questId = 131 }),
        H.at("ACCEPT", { questId = 132 }), H.at("ACCEPT", { questId = 133 }),
    })
    Why.history, Why.lastFocus = {}, nil
    Why:OnStepChanged(g, 1)
    H.onQuest[131], H.onQuest[132] = true, true
    Why:OnStepChanged(g, 4)
    local seen = {}
    for _, h in ipairs(Why.history) do seen[h.idx] = h.reasons[1] end
    assert(seen[2] and has(seen[2], "already have"), "step 2 remembered")
    assert(seen[3], "step 3 remembered")
    eq(seen[1], nil, "step 1 wasn't done, so it isn't")
    H.onQuest[131], H.onQuest[132] = nil, nil
end)

test("/ag why is a command", function()
    assert(Engine.slashCommands.why, "why")
    local ok = pcall(Engine.slashCommands.why.fn, "")
    assert(ok, "runs with no guide trouble")
end)

test("/ag why with a step number past the end says so, no error", function()
    H.newGuide({ H.at("ACCEPT", { questId = 9001 }) })
    local lines = Why:Lines(Engine:GetActiveGuide(), 1234)
    eq(lines[1], "There's no such step in this guide.", "told")
    local old = print; print = function() end
    local ok, err = pcall(Engine.slashCommands.why.fn, "1234")
    print = old
    assert(ok, err)
end)

H.done()
