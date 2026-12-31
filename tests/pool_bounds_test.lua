-- 6.0 final #27: every pool, recycled-frame list and table cache has a cap.
-- Run from the repo root: lua5.1 tests/pool_bounds_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Housekeeping.lua", "GuideMenuSearch.lua", "Motion.lua", "Performance.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide pool and cache bounds")

local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

test("BoundedSet keeps a cache at its cap and never drops a key it is only replacing", function()
    local t = {}
    for i = 1, 1000 do Engine.BoundedSet(t, i, i * 2, 50) end
    assert(count(t) <= 50, "kept " .. count(t))
    eq(t[1000], 2000, "newest kept")
    local u = {}
    for i = 1, 5 do Engine.BoundedSet(u, i, i, 5) end
    for round = 1, 20 do for i = 1, 5 do Engine.BoundedSet(u, i, round, 5) end end
    eq(count(u), 5, "replacing a key never empties the table")
    eq(Engine.BoundedSet(u, "x", 7, 5), 7, "gives the value back")
    -- 11.0 (Foundation.lua): at the cap only enough entries are retired to
    -- make space for the new key, instead of emptying the whole table.
    eq(count(t), 50, "a full cache stays full at its cap")
    -- A table that was filled by hand before still counts.
    local w = { a = 1, b = 2, c = 3 }
    Engine.BoundedSet(w, "d", 4, 3)
    eq(count(w), 3, "one entry retired at the cap to make space for the new key")
    eq(w.d, 4, "the new key is in")
    local left = (w.a and 1 or 0) + (w.b and 1 or 0) + (w.c and 1 or 0)
    eq(left, 2, "the other old entries are kept")
    -- Setting a key to nil takes it out and frees its place.
    Engine.BoundedSet(w, "d", nil, 3)
    eq(w.d, nil, "removed"); eq(count(w), 2, "one fewer")
    Engine.BoundedSet(w, "e", 5, 3)
    eq(count(w), 3, "the freed place is used without retiring anything")
    eq(left + 1, (w.a and 1 or 0) + (w.b and 1 or 0) + (w.c and 1 or 0) + (w.e and 1 or 0), "nothing else was retired")
end)

test("a pool keeps at most maxFree frames and lets at most maxUsed out", function()
    local made = 0
    local pool = Engine:Pool(function() made = made + 1; return { n = made } end, function(f) f.reset = true end, { maxFree = 3, maxUsed = 10 })
    local out = {}
    for i = 1, 10 do out[i] = pool:Acquire() end
    local f, why = pool:Acquire()
    eq(f, nil, "past maxUsed gives nothing"); eq(why, "full", "and says why")
    eq(pool:InUse(), 10, "in use")
    for i = 1, 10 do pool:Release(out[i]) end
    eq(pool:InUse(), 0, "all back")
    eq(pool:Free(), 3, "only maxFree kept")
    eq(pool.dropped, 7, "the rest let go")
    local again = pool:Acquire()
    assert(again.reset, "a kept frame was reset"); eq(made, 10, "reused, none made")
    pool:Release(again)
    pool:Trim(1)
    eq(pool:Free(), 1, "trimmed")
    pool:Release(again)                -- twice: ignored
    eq(pool:Free(), 1, "a second release changes nothing")
end)

test("a pool with the default caps stays bounded under churn", function()
    local pool = Engine:Pool(function() return {} end, function() end)
    local held = {}
    for round = 1, 5 do
        for i = 1, 300 do held[#held + 1] = pool:Acquire() end
        for _, f in ipairs(held) do pool:Release(f) end
        held = {}
        assert(pool:Free() <= Engine.Performance.POOL_MAX_FREE, "free list " .. pool:Free())
    end
end)

test("the cache with a capacity empties itself at the cap", function()
    local c = Engine:Cache("bounds-test", 20)
    local built = 0
    for i = 1, 200 do c:Get("k" .. i, function() built = built + 1; return i end) end
    local n = 0; for _ in pairs(c.data) do n = n + 1 end
    assert(n <= 20, "kept " .. n)
    eq(Engine:Cache("bounds-test-big", 99999).capacity, 4096, "capacity itself is capped")
end)

-- The table caches keyed by something that keeps changing: every write goes
-- through BoundedSet, so none can grow for the whole session. (Reads the
-- source: a cache[key] = value anywhere in these files would be a leak.)
test("no keyed cache is written to without a cap", function()
    local CACHES = {
        { "Core.lua", "mapInfoCache" }, { "DungeonBriefing.lua", "questCache" }, { "HazardMap.lua", "cache" },
        { "TownVisit.lua", "npcCache" }, { "Walkthrough.lua", "clearCache" }, { "SkipChain.lua", "virtualCache" },
        { "AdventureStats.lua", "paceCache" }, { "Supplies.lua", "cache" }, { "QuestForecast.lua", "self.cache" },
        { "Dashboard.lua", "D.previewCache" },
    }
    for _, c in ipairs(CACHES) do
        local f = assert(io.open(c[1])); local text = f:read("*a"); f:close()
        local name = c[2]:gsub("%.", "%%.")
        assert(text:find("BoundedSet%(" .. name .. ","), c[1] .. " doesn't cap " .. c[2])
        for line in text:gmatch("[^\n]+") do
            if line:find("^%s*" .. name .. "%[[^%]]+%]%s*=[^=]") then error(c[1] .. " writes " .. c[2] .. " without a cap: " .. line) end
        end
    end
end)

H.done()
