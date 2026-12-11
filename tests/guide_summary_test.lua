-- 5.0 phase 4: other spots for an objective (/ag alt), where steps come from,
-- Before you start and the guide summary (GuideEngine.lua, GuideSummary.lua).
-- Run from the repo root: lua5.1 tests/guide_summary_test.lua

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteData.lua" })
local test, eq, Engine, at, newGuide, fire = H.test, H.eq, H.Engine, H.at, H.newGuide, H.fire
local function slash(word, rest) return Engine.slashCommands[word].fn(rest or "") end
Engine.Dashboard = { Picks = function() return {} end, Fits = function() return true end, MarkOf = function() return nil end }
Engine.Together = { Reach = function(_, from) return from, 0 end }
assert(loadfile("GuideEngine.lua"))("AetherGuide", {})
assert(loadfile("GuideSummary.lua"))("AetherGuide", {})
local GE, GS = Engine.GuideEngine, Engine.GuideSummary
print("AetherGuide guide summary and other ways")

local printed = {}
Engine.Print = function(_, text) printed[#printed + 1] = tostring(text) end
local function said(text)
    for _, p in ipairs(printed) do if p:find(text, 1, true) then return true end end
    return false
end

local xp, xpMax, money, now = 0, 1000, 0, 1000
UnitXP = function() return xp end
UnitXPMax = function() return xpMax end
GetMoney = function() return money end
UnitLevel = function() return H.player.level end
GS.Now = function() return now end

test("another spot: the busiest place on the step's map that's away from the step", function()
    Engine:RegisterRouteData({ altSpots = {
        [500] = { { m = 1429, x = 51, y = 52, n = 20 }, { m = 1429, x = 30, y = 70, n = 9 },
                  { m = 1429, x = 80, y = 20, n = 12 }, { m = 1411, x = 10, y = 10, n = 40 } },
    } })
    local a = GE:AltSpot(at("COMPLETE", { questId = 500 }))
    eq(a and a.x, 80, "not the step's own spot, not another map: the busiest of the rest")
    eq(GE:AltSpot(at("ACCEPT", { questId = 500 })), nil, "only objective steps")
    eq(GE:AltSpot(at("COMPLETE", { questId = 501 })), nil, "no data, nothing")
    local g = newGuide({ at("COMPLETE", { questId = 500, note = "Kill the elite ogres." }) })
    local text
    for _, nl in ipairs(Engine.noteProviders) do
        if nl.id == "otherWays" then text = nl.fn(g.steps[1], g, 1) end
    end
    assert(text and text:find("also at 80, 20", 1, true), tostring(text))
    assert(text:find("/ag lfg", 1, true), text)
end)

test("/ag alt points the arrow at the other spot, and back", function()
    local set = {}
    Engine.SetWaypoint = function(_, s) set[#set + 1] = s end
    local g = newGuide({ at("COMPLETE", { questId = 500 }) })
    Engine:SelectGuide(g.id, 1)
    printed = {}
    slash("alt")
    eq(set[#set].x, 80, "arrow to the other spot")
    assert(said("/ag alt again to go back"), table.concat(printed, "\n"))
    slash("alt")
    eq(set[#set], g.steps[1], "back on the step")
end)

test("where a step comes from: the generator and data, a hand-written note, a player's guide", function()
    local g = newGuide({ at("ACCEPT", { questId = 600 }), at("ACCEPT", { questId = 601 }) })
    Engine:RegisterGuideChecks({ g.id }, {}, {
        { by = "tools/generate.py", data = "QuestieDB abc1234", built = "2026-12-01", checked = "2026-12-10", ids = { g.id } },
        hand = { 601 },
    })
    eq(GE:Source(g, g.steps[1]).kind, "data", "generated")
    eq(GE:Source(g, g.steps[2]).kind, "hand", "hand-written note")
    eq(GE:SourceText(g, g.steps[1]), "Built from the quest data (QuestieDB abc1234), checked 2026-12-10.", "text")
    local mine = newGuide({ at("ACCEPT", { questId = 601 }) })
    mine.imported = true
    eq(GE:Source(mine, mine.steps[1]).kind, "player", "a player's guide stays a player's")
    eq(GE:Source(newGuide({ at("TRAVEL") })).kind, "guide", "nothing registered")
end)

test("before you start: shown when a guide starts from the top, with what to bring", function()
    H.player.level = 10
    local g = newGuide({ at("ACCEPT", { questId = 700, pre = { 799 } }), at("TURNIN", { questId = 700 }) })
    g.minLevel = 20
    printed = {}
    Engine:FireEvent("STEP_CHANGED", g, g.steps[1], 1)
    assert(said("Before you start " .. g.title), table.concat(printed, "\n"))
    assert(said("Starts at level 20 (you're 10)."), table.concat(printed, "\n"))
    assert(said("Bring:"), table.concat(printed, "\n"))
    printed = {}
    local h = newGuide({ at("TRAVEL"), at("TRAVEL"), at("TRAVEL"), at("TRAVEL"), at("TRAVEL") })
    Engine:FireEvent("STEP_CHANGED", h, h.steps[5], 5)
    eq(#printed, 0, "picked up halfway: no card")
    Engine:SetSetting("beforeYouStart", false)
    local k = newGuide({ at("TRAVEL") })
    Engine:FireEvent("STEP_CHANGED", k, k.steps[1], 1)
    eq(#printed, 0, "setting off")
    Engine:SetSetting("beforeYouStart", true)
end)

test("the summary counts quests, experience across a level, money and time", function()
    H.player.level = 10; xp, xpMax, money, now = 900, 1000, 5000, 1000
    local nextG = newGuide({ at("TRAVEL") })
    local g = newGuide({ at("TRAVEL") })
    g.nextGuideId = nextG.id
    Engine:FireEvent("STEP_CHANGED", g, g.steps[1], 1)
    xp = 950; fire("PLAYER_XP_UPDATE")
    fire("QUEST_TURNED_IN", 1, 300, 0)
    H.player.level = 11; xp, xpMax = 250, 1200; fire("PLAYER_XP_UPDATE")
    fire("QUEST_TURNED_IN", 2, 100, 0)
    money, now = 27500, 1000 + 75 * 60
    local s = GS:Summary(g)
    eq(s.quests, 2, "quests")
    eq(s.xp, 350, "50 + the 50 left of level 10 + 250 into 11")
    eq(s.levels, 1, "levels"); eq(s.money, 22500, "money"); eq(s.minutes, 75, "minutes")
    eq(s.next, nextG.title, "what's next")
    printed = {}
    GS:Finish(g)
    assert(said(g.title .. " done."), table.concat(printed, "\n"))
    assert(said("2 quests handed in, 350 experience."), table.concat(printed, "\n"))
    assert(said("Level 10 to 11."), table.concat(printed, "\n"))
    assert(said("Money: +2g 25s."), table.concat(printed, "\n"))
    assert(said("Time: 1h 15m."), table.concat(printed, "\n"))
    assert(said("Next: " .. nextG.title), table.concat(printed, "\n"))
    printed = {}
    slash("summary")
    assert(said("2 quests handed in"), "/ag summary shows it again")
end)

test("a guide picked up halfway isn't summed up as if played from the start", function()
    local g = newGuide({ at("TRAVEL"), at("TRAVEL"), at("TRAVEL"), at("TRAVEL"), at("TRAVEL") })
    Engine:FireEvent("STEP_CHANGED", g, g.steps[5], 5)
    printed = {}
    GS:Finish(g)
    eq(#printed, 0, "no summary")
end)

H.done()
