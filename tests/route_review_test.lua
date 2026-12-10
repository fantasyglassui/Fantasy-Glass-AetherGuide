-- The "what went wrong" review and split times (RouteReview.lua).
-- Run from the repo root: lua5.1 tests/route_review_test.lua
local H = dofile("tests/harness.lua")({ "PaceLog.lua", "RouteData.lua", "RouteReview.lua" })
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

H.done()
