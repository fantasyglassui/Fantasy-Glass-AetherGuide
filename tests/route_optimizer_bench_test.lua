-- 9.0 (9026): the stop order benchmark. Small trips are solved three ways:
-- every order one by one (RO.Brute), the exact solver (RO.Exact) and the
-- quick way (RO.Heuristic); the benchmark keeps each total and time.
-- Run from the repo root: lua5.1 tests/route_optimizer_bench_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Helpers.lua", "Pace.lua", "Itinerary.lua",
    "RouteOptimizer.lua", "QuestRate.lua", "QuestXP.lua", "RouteData.lua", "DataLayer.lua", "LevelingLab.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local RO = E.RouteOptimizer
print("Stop order benchmark (9026)")

test("the made-up trips are the same every time and differ each way", function()
    local a, b = RO.BenchTrip(6, 3), RO.BenchTrip(6, 3)
    for i = 0, 6 do for j = 1, 6 do eq(a(i, j), b(i, j), "same trip " .. i .. ">" .. j) end end
    local differ = false
    for i = 1, 6 do for j = 1, 6 do if i ~= j and a(i, j) ~= a(j, i) then differ = true end end end
    eq(differ, true, "times differ each way")
end)

test("every order tried one by one finds the same best as the exact solver", function()
    for n = 1, 7 do
        for seed = 1, 4 do
            local cost = RO.BenchTrip(n, seed)
            local bo, bt = RO.Brute(n, cost)
            local _, et = RO.Exact(n, cost)
            eq(et, bt, ("n=%d seed=%d"):format(n, seed))
            eq(RO.Total(bo, cost), bt, "the order's own total")
        end
    end
end)

test("the benchmark records each total and each time, and the gap of the quick way", function()
    local tick = 0
    local rows = RO.Benchmark({ sizes = { 4, 6 }, seeds = 3, clock = function() tick = tick + 1; return tick end })
    eq(#rows, 6, "two sizes, three trips")
    for _, r in ipairs(rows) do
        assert(r.brute and r.exact and r.heuristic, "three totals")
        eq(r.exactOk, true, "exact is the best")
        assert(r.heuristic >= r.brute - 1e-9, "the quick way is never better than the best")
        eq(r.gap, (r.heuristic - r.brute) / r.brute, "gap over the best")
        eq(r.bruteMs, 1, "time of every order"); eq(r.exactMs, 1, "time of exact"); eq(r.heuristicMs, 1, "time of the quick way")
    end
    local sum = RO.BenchSummary(rows)
    eq(#sum, 2, "a line per size"); eq(sum[1].n, 4, "smallest first"); eq(sum[1].cases, 3, "three trips")
    local lines = RO.BenchLines(sum)
    assert(lines[1]:find("4 stops, 3 trips: exact always the best", 1, true), lines[1])
end)

test("on the default sizes the quick way stays within 10% of the best", function()
    local sum = RO.BenchSummary(RO.Benchmark())
    for _, s in ipairs(sum) do
        eq(s.exactOk, true, s.n .. " stops: exact")
        assert(s.worstGap <= 0.10, ("%d stops: worst gap %.3f"):format(s.n, s.worstGap))
        print(("    %d stops: quick way best in %d of %d, worst %.1f%%, ms every order %.2f exact %.2f quick %.2f"):format(
            s.n, s.heuristicBest, s.cases, s.worstGap * 100, s.ms.brute or -1, s.ms.exact, s.ms.heuristic))
    end
end)

test("/ag lab optimize prints a line per size", function()
    local out = {}
    local real = E.Out
    E.Out = function(t) out[#out + 1] = t end
    local realPrint = print
    print = function() end
    E.slashCommands.lab.fn("optimize")
    print = realPrint
    E.Out = real
    local hits = 0
    for _, l in ipairs(out) do if l:find("stops,", 1, true) then hits = hits + 1 end end
    eq(hits, #RO.BENCH_SIZES, "one line per size")
end)

H.done()
