-- The "what went wrong" review and split times (RouteReview.lua).
-- Run from the repo root: lua5.1 tests/route_review_test.lua
local H = dofile("tests/harness.lua")({ "PaceLog.lua", "RouteData.lua", "StepDanger.lua", "GuideQuality.lua", "RouteValidation.lua", "RouteReview.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RR, PL = Engine.RouteReview, Engine.PaceLog
print("Route review tests")
C_Map.GetMapInfo = function(id) return { mapID = id, name = ({ [1429] = "Elwynn Forest", [1436] = "Westfall", [1433] = "Redridge Mountains" })[id] or "Somewhere" } end

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = s end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end
local function Said(text) for _, s in ipairs(said) do if s:find(text, 1, true) then return true end end return false end

Engine:RegisterRouteData({ paceEstimates = {
    rr_guide = { [1429] = { m = 10, n = 10, l = 12 }, [1436] = { m = 20, n = 10, l = 14 }, [1433] = { 10, 10, 18 } },
    bad = { [1429] = { m = "x", n = 1 } },
} })

test("estimates are kept by guide and zone key", function()
    eq(Engine.RouteData:EstimateFor("rr_guide")["1436"].m, 20, "zone key is text, like the pace log")
    eq(Engine.RouteData:EstimateFor("rr_guide")["1433"].l, 18, "positional entries too")
    eq(next(Engine.RouteData:EstimateFor("bad")), nil, "a bad entry is left out")
end)

test("Median", function()
    eq(RR.Median({ 3, 1, 2 }), 2, "odd"); eq(RR.Median({ 4, 1, 2, 3 }), 2.5, "even"); eq(RR.Median({}), nil, "empty")
end)

test("Review compares each zone with your usual pace and says why", function()
    local log = {
        ["1429"] = { seconds = 15 * 60, steps = 10, runs = 1, levelFrom = 12, first = 1 },   -- 1.5x
        ["1436"] = { seconds = 30 * 60, steps = 10, runs = 1, levelFrom = 14, first = 2 },   -- 1.5x
        ["1433"] = { seconds = 45 * 60, steps = 15, runs = 3, levelFrom = 15, first = 3 },   -- 3x, back 3 times, 3 under
        ["9999"] = { seconds = 600, steps = 10, first = 4 },                                -- no estimate
    }
    local r = RR.Review(log, Engine.RouteData:EstimateFor("rr_guide"))
    eq(#r.rows, 3, "zones with an estimate"); eq(r.rows[1].key, "1429", "in the order played")
    eq(r.usual, 1.5, "usual ratio is the median")
    eq(#r.slow, 1, "one slow zone"); eq(r.slow[1].key, "1433", "Redridge")
    eq(math.floor(r.slow[1].extra + 0.5), 45 * 60 - 15 * 60 * 1.5, "time lost against your usual pace")
    local kinds = {}
    for _, x in ipairs(r.slow[1].reasons) do kinds[x[1]] = true end
    eq(kinds.runs and kinds.level and kinds.steps, true, "came back, under level, more steps")
    local lines = RR.Lines(r, "Redridge (15-20)")
    local all = table.concat(lines, "\n")
    eq(all:find("1.5 times", 1, true) ~= nil, true, "the usual ratio")
    eq(all:find("Redridge Mountains: about", 1, true) ~= nil, true, "names the slow zone")
    eq(all:find("came back to it 3 times", 1, true) ~= nil, true, "why")
    eq(RR.Review({}, {}), nil, "nothing to compare")
end)

test("too few steps aren't judged; no reason found says so", function()
    local est = { ["1"] = { m = 10, n = 10 }, ["2"] = { m = 10, n = 10 }, ["3"] = { m = 10, n = 10 } }
    local log = { ["1"] = { seconds = 600, steps = 10, first = 1 }, ["2"] = { seconds = 600, steps = 10, first = 2 },
                  ["3"] = { seconds = 3000, steps = 10, first = 3 }, ["4"] = { seconds = 1, steps = 2 } }
    local r = RR.Review(log, est)
    eq(#r.slow, 1, "zone 3 is slow")
    eq(#r.slow[1].reasons, 0, "nothing in the log says why")
    eq(table.concat(RR.Lines(r, "x"), "\n"):find("doesn't say why", 1, true) ~= nil, true, "and it says so")
end)

test("split line on leaving a zone", function()
    eq(RR.SplitLine("1436", { seconds = 25 * 60, steps = 10, runs = 1 }, { m = 20, n = 10 }):find("(+5m)", 1, true) ~= nil, true, "over")
    eq(RR.SplitLine("1436", { seconds = 30 * 60, steps = 10, runs = 2 }, { m = 20, n = 10 }):find("(-5m)", 1, true) ~= nil, true, "per visit")
    eq(RR.SplitLine("1436", { seconds = 60, steps = 1 }, { m = 20, n = 10 }), nil, "too few steps")
end)

test("splits are said when the route leaves a zone, with the setting on", function()
    local now = 1000
    PL.clock = function() return now end
    AetherGuideDB.paceLog = nil
    local g = { id = "rr_guide", title = "Review test", steps = {} }
    local s1, s2, s3, s4 = H.at("TRAVEL", { zoneMapId = 1429 }), H.at("TRAVEL", { zoneMapId = 1429 }),
        H.at("TRAVEL", { zoneMapId = 1429 }), H.at("TRAVEL", { zoneMapId = 1436 })
    Engine:SetSetting("routeSplits", true)
    Quiet(function()
        for i, s in ipairs({ s1, s2, s3, s4 }) do
            Engine:FireEvent("STEP_CHANGED", g, s, i)
            now = now + 240
        end
    end)
    eq(Said("Split: Elwynn Forest took 12m, route estimate 10m (+2m)."), true, "the split")
    Engine:SetSetting("routeSplits", false)
end)

test("/ag review without estimates or a guide says so", function()
    AetherGuideCharDB.activeGuideId = nil
    Quiet(function() Engine.slashCommands["review"].fn("") end)
    eq(Said("start a route first"), true, "no guide")
    Quiet(function() Engine.slashCommands["review"].fn("nope") end)
    eq(Said("no time estimates"), true, "no estimates")
    Quiet(function() Engine.slashCommands["review"].fn("rr_guide") end)
    eq(#said >= 2, true, "reviews a guide by id")
end)

-- 6.0 final #01: the review covers the whole guide, not only the pace.
test("the whole-guide review: steps, quests, travel and danger", function()
    Engine.GuideQuestReference = { [501] = "5|A|", [502] = "30|H|", [503] = "5|A|499", [504] = "5|A|" }
    H.player.level, H.player.faction = 10, "Alliance"
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 501, zoneMapId = 1429 }),
        H.at("ACCEPT", { questId = 502, zoneMapId = 1429 }),                 -- other faction, level 30
        H.at("ACCEPT", { questId = 503, zoneMapId = 1436 }),                 -- needs 499 first
        H.at("TURNIN", { questId = 501, zoneMapId = 1436 }),
        H.at("TURNIN", { questId = 504, zoneMapId = 1429 }),                 -- back to Elwynn; no pick-up here
        H.at("COMPLETE", { questId = 503, zoneMapId = 1429, dungeon = "The Deadmines", groupSize = 5 }), -- high danger
        H.at("TRAVEL", { zoneMapId = 1429, x = nil, y = nil }),              -- no spot
        H.at("ACCEPT", { questId = 505, zoneMapId = 1429, class = "MAGE" }),  -- not for a warrior
        H.at("TRAVEL", { zoneMapId = 1429, optional = true }),
    })
    g.steps[7].x, g.steps[7].y = nil, nil
    local c = Engine.RouteReview:GuideCheck(g, 1)
    eq(c.steps.total, 9, "steps"); eq(c.steps.forYou, 8, "the mage step isn't for a warrior")
    eq(c.steps.optional, 1, "optional")
    eq(c.quests.ids, 4, "quests for this character"); eq(c.quests.inData, 4, "in our data")
    eq(#c.quests.noTurnin, 2, "502 and 503 have no hand-in here"); eq(c.quests.noPickup[1], 504, "504 has no pick-up here")
    eq(c.quests.checkCount, 2, "502 (level, faction) and 503 (earlier quest) to check")
    eq(c.quests.check[1].evidence.factionReview, true, "other faction")
    eq(c.quests.check[2].evidence.missing[1], 499, "the earlier quest")
    eq(c.travel.zones, 2, "Elwynn and Westfall"); eq(c.travel.switches, 2, "there and back"); eq(c.travel.returns, 1, "back to Elwynn")
    eq(c.travel.noSpot, 1, "the travel step with no spot")
    eq(c.danger.high, 1, "the dungeon step is high")
    eq(c.danger.top[1].index, 6, "named by step")
    local all = table.concat(Engine.RouteReview.GuideLines(c, 40), "\n")
    for _, want in ipairs({ "Steps: 9, 8 of them", "40% of the way", "Quests: 4, 4 of them in our data", "no hand-in in this guide",
        "no pick-up in this guide", "Quests ahead to check before you go: 2", "listed for the other faction",
        "quests usually done first: 499", "Travel: 2 zones, 2 zone changes, 1 times back", "Danger ahead: 1 high",
        "Step 6: dungeon: The Deadmines" }) do
        eq(all:find(want, 1, true) ~= nil, true, want)
    end
end)

test("skips and quests already done leave the review; from the step you're on, quests behind aren't checked", function()
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 502, zoneMapId = 1429 }),
        H.at("ACCEPT", { questId = 503, zoneMapId = 1429 }),
        H.at("TURNIN", { questId = 503, zoneMapId = 1429 }),
    })
    AetherGuideCharDB.skippedSteps = { [g.id] = { [2] = true } }
    local c = Engine.RouteReview:GuideCheck(g, 2)
    eq(c.steps.skipped, 1, "one skipped")
    eq(c.quests.checkCount, 0, "502 is behind you, 503's pick-up is skipped")
    eq(c.quests.noPickup[1], 503, "the skipped pick-up leaves the hand-in alone")
    AetherGuideCharDB.skippedSteps = nil
end)

test("/ag review covers the whole guide and then the pace; /ag review pace only the pace", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 501 }), H.at("TURNIN", { questId = 501 }) })
    Engine:SelectGuide(g.id, 1)
    Quiet(function() Engine.slashCommands["review"].fn("") end)
    eq(Said("a review of the whole guide"), true, "the whole guide")
    eq(Said("Steps: 2"), true, "steps"); eq(Said("Quests: 1"), true, "quests"); eq(Said("Travel:"), true, "travel")
    eq(Said("Danger ahead"), true, "danger")
    eq(Said("Pace: this guide has no time estimates"), true, "pace, without estimates")
    Quiet(function() Engine.slashCommands["review"].fn("pace") end)
    eq(Said("no time estimates"), true, "pace only"); eq(Said("Steps:"), false, "no steps")
    Engine:RegisterRouteData({ paceEstimates = { [g.id] = { [1429] = { m = 10, n = 10 } } } })
    Quiet(function() Engine.slashCommands["review"].fn(g.id) end)
    eq(Said("Pace: nothing to review yet"), true, "pace with estimates but no log")
end)

H.done()
