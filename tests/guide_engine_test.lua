-- 5.0 phase 3 (GuideEngine.lua): outleveled quests, requirements,
-- difficulty, confidence, missed quests, /ag now stopping at a hand-in,
-- checkpoints and the "here now" pick.
-- Run from the repo root: lua5.1 tests/guide_engine_test.lua

-- A stand-in dashboard and /ag now helper, so the engine can wrap them.
local stubPicks
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestLogTidy.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
Engine.Dashboard = {
    Picks = function(entries) return stubPicks or {} end,
    Fits = function(e, level) return level >= (e.minLevel or 1) - 2 and level <= (e.maxLevel or 60) + 3 end,
    MarkOf = function() return nil end,
}
Engine.Together = { Reach = function(guide, from, perHour, minutes)
    local budget = math.floor(perHour * minutes / 60 + 0.5)
    local idx, n = from, 0
    for i = from + 1, #guide.steps do if n >= budget then break end; idx, n = i, n + 1 end
    return idx, n
end }
assert(loadfile("GuideEngine.lua"))("AetherGuide", {})
local GE = Engine.GuideEngine
print("AetherGuide guide engine")

Engine:RegisterQuestLevels({ [100] = { 5, 3 }, [101] = { 20, 18 }, [102] = { 22, 20 }, [103] = { 12, 10 }, [104] = { 30, 28 } })
UnitLevel = function() return H.player.level end

test("quest levels come from the shipped table", function()
    local lvl, need = Engine:QuestLevel(101)
    eq(lvl, 20, "level"); eq(need, 18, "needed")
    eq(Engine:QuestLevel(99999), nil, "unknown quest")
end)

test("outleveled quests are skipped only when the setting is on, and never one in your log", function()
    H.player.level = 20
    local s = at("ACCEPT", { questId = 100 })
    eq(Engine:IsStepApplicable(s), true, "setting off: kept")
    Engine:SetSetting("skipOutleveled", true)
    eq(Engine:IsStepApplicable(s), false, "level 5 quest at 20: skipped")
    eq(Engine:IsStepApplicable(at("TURNIN", { questId = 100 })), false, "its hand-in too")
    H.onQuest[100] = true
    eq(Engine:IsStepApplicable(s), true, "in your log: kept")
    H.onQuest[100] = nil
    eq(Engine:IsStepApplicable(at("ACCEPT", { questId = 101 })), true, "a quest at your level stays")
    eq(Engine:IsStepApplicable(at("TRAVEL")), true, "other steps aren't touched")
    Engine:SetSetting("skipOutleveled", false)
end)

test("requirements: a guide too high, a quest you can't take yet, a quest needed first", function()
    H.player.level = 15
    local g = newGuide({ at("ACCEPT", { questId = 102, pre = { 777 } }), at("TURNIN", { questId = 102 }) })
    g.minLevel = 20
    local r = GE:Requirements(g)
    local text = {}
    for _, x in ipairs(r) do text[#text + 1] = x.text end
    text = table.concat(text, "\n")
    assert(text:find("Starts at level 20 (you're 15).", 1, true), text)
    assert(text:find("needs level 20.", 1, true), text)
    assert(text:find("first (it isn't in this guide)", 1, true), text)
    H.player.level = 22; H.completedQuests[777] = true
    eq(#GE:Requirements(g), 0, "nothing missing at 22 with the first quest done")
end)

test("difficulty: easy, hard and needs a group, with what to bring", function()
    H.player.level = 20
    local easy = newGuide({ at("ACCEPT", { questId = 101 }), at("TURNIN", { questId = 101 }) })
    easy.maxLevel = 25
    eq(GE:Difficulty(easy).rating, "easy", "plain quests at level")
    local grp = newGuide({ at("COMPLETE", { questId = 101, groupSize = 3 }), at("COMPLETE", { questId = 101, groupSize = 3 }), at("COMPLETE", { questId = 101, groupSize = 5 }) })
    local d = GE:Difficulty(grp)
    eq(d.rating, "group", "three group steps")
    assert(table.concat(d.prep, " "):find("A group for 3 steps", 1, true), table.concat(d.prep, " "))
    local hard = newGuide({ at("ACCEPT", { questId = 104 }), at("ACCEPT", { questId = 104 }), at("ACCEPT", { questId = 104 }) })
    hard.maxLevel = 22
    eq(GE:Difficulty(hard).rating, "hard", "quests well above the guide's levels")
end)

test("confidence: played, checked, made by a player, or written by hand", function()
    Engine:RegisterGuideChecks({ "g_checked", "g_played" }, { g_played = "2026-12-10" })
    eq(GE:Confidence({ id = "g_played" }), "played", "played wins")
    eq(GE:Confidence({ id = "g_checked" }), "checked", "checked")
    eq(GE:Confidence({ id = "x", imported = true }), "player", "imported")
    eq(GE:Confidence({ id = "x" }), "guide", "ours, not in the list")
    eq(GE:ConfidenceText({ id = "g_played" }), "Played through in game (2026-12-10)", "text with the date")
end)

test("a step for a quest you never took says where it is and offers one nearby", function()
    H.player.level = 12
    local g = newGuide({
        at("ACCEPT", { questId = 103 }), at("TRAVEL"),
        at("COMPLETE", { questId = 103 }),
        at("ACCEPT", { questId = 101, zoneMapId = 1429 }),
    })
    local r = GE:Recovery(g.steps[3], g, 3)
    eq(r.from, 1, "taken at step 1"); eq(r.instead, 4, "another quest nearby")
    local line
    for _, p in ipairs(Engine.noteProviders) do if p.id == "missedQuest" then line = p.fn(g.steps[3], g, 3) end end
    assert(line and line:find("You haven't taken", 1, true) and line:find("step 4", 1, true), tostring(line))
    H.onQuest[103] = true
    eq(GE:Recovery(g.steps[3], g, 3), nil, "in your log: nothing to say")
    H.onQuest[103] = nil
end)

test("/ag now stops at the last hand-in it can reach", function()
    local g = newGuide({ at("TRAVEL"), at("ACCEPT", { questId = 101 }), at("TURNIN", { questId = 101 }), at("TRAVEL"), at("ACCEPT", { questId = 102 }), at("TRAVEL") })
    local idx, n = Engine.Together.Reach(g, 1, 60, 5)
    eq(idx, 3, "back to the hand-in at step 3"); eq(n, 2, "two steps")
    local none = newGuide({ at("TRAVEL"), at("TRAVEL"), at("TRAVEL") })
    eq(Engine.Together.Reach(none, 1, 60, 2), 3, "no hand-in: as far as time allows")
end)

test("checkpoints find the same step after a guide changes", function()
    AetherGuideCharDB.checkpoints = nil
    local g = newGuide({ at("TRAVEL"), at("ACCEPT", { questId = 101, stepId = "s-101" }), at("TURNIN", { questId = 101 }) })
    GE:Checkpoint(g, 2, "test")
    eq(#GE.Checkpoints(), 1, "saved")
    table.insert(g.steps, 1, at("TRAVEL"))          -- the guide gained a step before it
    local _, idx = GE:Resolve(GE.Checkpoints()[1])
    eq(idx, 3, "found by its lasting id")
    for i = 1, 15 do GE:Checkpoint(g, (i % 3) + 1, "test") end
    assert(#GE.Checkpoints() <= GE.MAX_CHECKPOINTS, "only the last few are kept")
end)

test("the For you picks add the guide with the most quests where you stand, and drop ones you can't start", function()
    H.player.level = 20; H.player.map = 1436
    local here = newGuide({ at("ACCEPT", { questId = 101, zoneMapId = 1436 }), at("ACCEPT", { questId = 102, zoneMapId = 1436 }), at("ACCEPT", { questId = 103, zoneMapId = 1436 }) })
    here.minLevel, here.maxLevel = 18, 24
    local high = newGuide({ at("ACCEPT", { questId = 104 }) }); high.minLevel, high.maxLevel = 28, 32
    local entries = {
        { id = here.id, guide = here, owned = true, minLevel = 18, maxLevel = 24 },
        { id = high.id, guide = high, owned = true, minLevel = 28, maxLevel = 32 },
    }
    stubPicks = { { entry = entries[2], why = "test" } }
    Engine.Dashboard.picksWrapped = nil
    Engine:FireEvent("ENGINE_READY")
    local picks = Engine.Dashboard.Picks(entries, 20, {})
    eq(#picks, 1, "the guide you can't start is gone, the here-now one added")
    eq(picks[1].entry.id, here.id, "here now")
    assert(picks[1].why:find("quests here in", 1, true), picks[1].why)
    stubPicks = nil
end)

H.done()
