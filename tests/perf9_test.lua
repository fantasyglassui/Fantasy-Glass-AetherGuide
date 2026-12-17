-- 9.0 work order 04 (performance): staged module loading and staged data
-- work (9042), incremental knowledge search (9043), the bounded
-- recommendation cache (9044) and live client measurements (9045). The
-- profile of the 84 files 8.0 added (9041) is tests/profile_legacy.lua; its
-- numbers are in docs/9.0-PERFORMANCE.md, checked here for every file.
-- Run from the repo root: lua5.1 tests/perf9_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local realPrint = print
print = function() end
local E = UI.loadAddon(UI.tocFiles())
print = realPrint

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function has(text, part, what) if not tostring(text):find(part, 1, true) then error((what or "text") .. ": no '" .. part .. "' in " .. tostring(text), 2) end end
print("AetherGuide 9.0: performance (9041-9045)")

local function Quiet(fn) local p = print; print = function() end; local ok, err = pcall(fn); print = p; if not ok then error(err, 2) end end
local function RunJobs(max) for _ = 1, max or 2000 do if #E:JobsPending() == 0 then return end; E:RunJobsOnce(0.016) end end

-- Deep compare (tables by content).
local function Same(a, b, seen)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    seen = seen or {}
    if seen[a] then return true end
    seen[a] = true
    for k, v in pairs(a) do if not Same(v, b[k], seen) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

---------------------------------------------------------------------------
-- 9041
---------------------------------------------------------------------------
test("9041 the profile covers all 84 files 8.0 added, and the doc has a row for each", function()
    local src = assert(io.open("tests/profile_legacy.lua")):read("*a")
    local list = {}
    for f in src:match("local LEGACY = (%b{})"):gmatch('"([^"]+)"') do list[#list + 1] = f end
    eq(#list, 84, "files in the profile")
    local toc = {}
    for _, f in ipairs(UI.tocFiles()) do toc[f] = true end
    for _, f in ipairs(list) do
        assert(toc[f] or f == "AetherGuide_QuestFacts/Data.lua", f .. " is loaded by the TOC (or is the on-demand quest facts)")
    end
    local doc = assert(io.open("docs/9.0-PERFORMANCE.md")):read("*a")
    for _, f in ipairs(list) do has(doc, "| " .. f .. " |", "docs/9.0-PERFORMANCE.md row") end
    has(doc, "Environment: Lua 5.1", "the test environment is recorded")
end)

test("9041 one profiling run attributes load time and memory to every file", function()
    local p = assert(io.popen("lua5.1 tests/profile_legacy.lua --child time"))
    local rows, total = {}, nil
    for line in p:lines() do
        local parts = {}
        for v in line:gmatch("[^\t]+") do parts[#parts + 1] = v end
        if parts[1] == "TOTAL" then total = parts elseif #parts == 5 and parts[1] ~= "JOB" then rows[parts[1]] = parts end
    end
    p:close()
    assert(total, "the run printed its totals")
    local n = 0
    for f, r in pairs(rows) do
        n = n + 1
        assert(tonumber(r[2]) and tonumber(r[2]) >= 0, f .. " load time")
        assert(tonumber(r[3]), f .. " memory")
        assert(tonumber(r[2]) < 50, f .. " loads in under 50 ms offline: " .. r[2])
    end
    eq(n, 84, "rows")
    assert(tonumber(rows["AetherGuide_QuestFacts/Data.lua"][3]) > 1000, "the quest facts' memory is counted when they load")
end)

---------------------------------------------------------------------------
-- 9042
---------------------------------------------------------------------------
test("9042 big data files are cut into chunks the loader can compile one a frame", function()
    for _, name in ipairs({ "AetherGuide_NPC", "AetherGuide_QuestFacts", "AetherGuide_QuestNames", "AetherGuide_Risk", "AetherGuide_Guidance" }) do
        local m = E:GetModule(name)
        assert(#m.chunks >= 2, name .. " is in pieces: " .. #m.chunks)
        for _, c in ipairs(m.chunks) do assert(#c[2] <= 70 * 1024, name .. "/" .. c[1] .. " is " .. #c[2] .. " bytes") end
    end
    eq(#E:GetModule("AetherGuide_NPC").chunks >= 25, true, "the 1.9 MB NPC data")
end)

test("9042 the pieces add up to the same data as the whole file", function()
    -- The quest facts and names, from their source files and from the module.
    local function run(chunks)
        local env = { AetherGuide = { RegisterQuestNames = function(self, t) for k, v in pairs(t) do self.names[k] = v end end,
                                      RegisterQuestLevels = function(self, t) for k, v in pairs(t) do self.levels[k] = v end end,
                                      names = {}, levels = {} } }
        env.pairs = pairs
        for _, text in ipairs(chunks) do
            local fn = assert(loadstring(text))
            setfenv(fn, env)
            fn()
        end
        return env.AetherGuide
    end
    for name, file in pairs({ AetherGuide_QuestFacts = "AetherGuide_QuestFacts/Data.lua", AetherGuide_QuestNames = "AetherGuide_QuestNames/QuestNames.lua" }) do
        local whole = run({ assert(io.open(file)):read("*a") })
        local parts = {}
        for _, c in ipairs(E:GetModule(name).chunks) do parts[#parts + 1] = c[2] end
        local pieced = run(parts)
        whole.RegisterQuestNames, whole.RegisterQuestLevels, pieced.RegisterQuestNames, pieced.RegisterQuestLevels = nil, nil, nil, nil
        assert(next(whole.names) or next(whole.QuestFactsData or {}), name .. ": something was read")
        assert(Same(whole, pieced), name .. ": the pieces give the same tables")
    end
end)

test("9042 staged loading: one chunk compiled a step, dependencies first, and the module the same as loaded at once", function()
    E:RegisterModule({ name = "T9_Base", loadOnDemand = true, meta = { ["X-AetherGuide-Data"] = "1" } })
    E:AddModuleChunk("T9_Base", "a.lua", "T9_ORDER = { 'base1' }")
    E:AddModuleChunk("T9_Base", "a.lua#2", "table.insert(T9_ORDER, 'base2')")
    E:RegisterModule({ name = "T9_Child", loadOnDemand = true, deps = { "T9_Base" } })
    E:AddModuleChunk("T9_Child", "b.lua", "table.insert(T9_ORDER, 'child1')")
    E:AddModuleChunk("T9_Child", "b.lua#2", "table.insert(T9_ORDER, 'child2')")
    local compiles, steps, perStep = 0, 0, 0
    local real = loadstring
    loadstring = function(...) compiles = compiles + 1; return real(...) end
    local result
    eq(E:QueueModule("T9_Child", function(ok) result = ok end), true)
    while result == nil and steps < 50 do
        local before = compiles
        E:RunJobsOnce(0.016)
        steps = steps + 1
        perStep = math.max(perStep, compiles - before)
    end
    loadstring = real
    eq(result, true, "loaded")
    eq(perStep, 1, "at most one chunk compiled in a step")
    eq(compiles, 4, "each chunk compiled once")
    eq(table.concat(T9_ORDER, ","), "base1,base2,child1,child2", "dependency order")
    assert(steps >= 6, "spread over steps: " .. steps)
end)

test("9042 a module half compiled in the background still loads at once when something needs it now", function()
    E:RegisterModule({ name = "T9_Half", loadOnDemand = true })
    E:AddModuleChunk("T9_Half", "a.lua", "T9_HALF = 1")
    E:AddModuleChunk("T9_Half", "a.lua#2", "T9_HALF = T9_HALF + 1")
    eq(E:StageModule("T9_Half"), false, "one chunk compiled")
    eq(E:LoadModule("T9_Half"), true)
    eq(T9_HALF, 2)
    eq(E:StageModule("T9_Half"), true, "nothing left to do")
end)

test("9042 logging in compiles the reference packs a chunk at a time (no step compiles a whole pack)", function()
    local compilesPerStep, maxPerStep = 0, 0
    local stage = E.StageModule
    local realLoad = E.LoadModule
    local inStep = false
    local add = E.AddJob
    E.AddJob = function(self, name, step, opts)
        if name ~= "loginQuiet" then return add(self, name, step, opts) end
        return add(self, name, function(...)
            local c0 = E.moduleStages.compiles
            local r = step(...)
            maxPerStep = math.max(maxPerStep, E.moduleStages.compiles - c0)
            return r
        end, opts)
    end
    local loads = {}
    E.LoadModule = function(self, name, ...)
        local m = self:GetModule(name)
        if m and m.state == "registered" then
            local pre = 0
            for i in pairs(m.compiled or {}) do pre = pre + 1 end
            loads[#loads + 1] = { name = name, pre = pre, chunks = #m.chunks }
        end
        return realLoad(self, name, ...)
    end
    Quiet(function() UI.login() end)
    RunJobs()
    E.AddJob, E.LoadModule = add, realLoad
    eq(E.loginQuiet, false, "login work done")
    eq(maxPerStep, 1, "chunks compiled in one step")
    for _, l in ipairs(loads) do
        if l.name == "AetherGuide_Risk" or l.name == "AetherGuide_Guidance" or l.name == "AetherGuide_QuestNames" then
            eq(l.pre, l.chunks, l.name .. " was compiled before it ran")
        end
    end
    for _, n in ipairs({ "AetherGuide_Risk", "AetherGuide_Guidance", "AetherGuide_Rewards", "AetherGuide_QuestNames" }) do
        eq(E:GetModule(n).state, "ready", n)
    end
end)

test("9042 a data module's transaction keeps the saved data at its top level only", function()
    AetherGuideDB.t9big = {}
    for i = 1, 500 do AetherGuideDB.t9big[i] = { at = i, sub = { i } } end
    local tx = E:BeginModuleTransaction({ data = true })
    local light = #tx.tables
    E:EndModuleTransaction(tx, true)
    tx = E:BeginModuleTransaction()
    local full = #tx.tables
    E:EndModuleTransaction(tx, true)
    assert(full - light >= 1000, ("the full one copies every saved table (%d against %d)"):format(full, light))
    AetherGuideDB.t9big = nil
    -- A failing data module still leaves no new top-level saved key behind.
    E:RegisterModule({ name = "T9_Bad", loadOnDemand = true, meta = { ["X-AetherGuide-Data"] = "1" } })
    E:AddModuleChunk("T9_Bad", "x.lua", "AetherGuideDB.t9junk = true; error('broken data')")
    local ok = E:LoadModule("T9_Bad")
    eq(ok, false); eq(AetherGuideDB.t9junk, nil, "rolled back")
end)

test("9042 the data history is recorded a piece a step, with the same result as at once", function()
    local DI, DS = E.DataIntel, E.DataSources
    local ix = DS:Index(true)
    -- At once, into a fresh store.
    AetherGuideDB.dataHistory = nil
    local entry = DI:RecordHistory(true, ix)
    local atOnce = AetherGuideDB.dataHistory.sigs
    -- In pieces.
    AetherGuideDB.dataHistory = nil
    DI.historyQueued = nil
    local steps, maxSigs = 0, 0
    local sig = DI.Signature
    local n = 0
    DI.Signature = function(...) n = n + 1; return sig(...) end
    DI:ScheduleHistory()
    for _ = 1, 500 do
        local pending = false
        for _, j in ipairs(E:JobsPending()) do if j.name == "dataHistory" then pending = true end end
        if not pending then break end
        local before = n
        E:RunJobsOnce(0.016)
        steps = steps + 1
        maxSigs = math.max(maxSigs, n - before)
    end
    DI.Signature = sig
    assert(steps > 2, "more than one step: " .. steps)
    assert(maxSigs <= DI.HISTORY_STEP, "at most " .. DI.HISTORY_STEP .. " entities a step, got " .. maxSigs)
    assert(Same(AetherGuideDB.dataHistory.sigs, atOnce), "the same signatures")
    eq(AetherGuideDB.dataHistory.versions[1].count, entry.count)
end)

test("9042 the NPC data's quest index is built in the background, not in the tracker's frame", function()
    local DS = E.DataSources
    local keep = E.ReferenceWorld.npcs
    local npcs = {}
    for i = 1, 3000 do npcs[i] = { name = "N" .. i, questStarts = { 100000 + i }, questEnds = {}, spawns = "" } end
    E.ReferenceWorld.npcs = npcs
    DS.reverse, DS.reverseFor = nil, nil
    local rv = DS:Reverse()
    eq(rv.givers[100001], nil, "not built in this frame")
    local steps = 0
    while DS.reverseFor and steps < 100 do E:RunJobsOnce(0.016); steps = steps + 1 end
    assert(steps >= 3, "in pieces: " .. steps)
    eq(DS:Reverse().givers[100001][1], 1, "built")
    local atOnce = DS:Reverse(true)
    eq(#atOnce.givers[103000], 1)
    E.ReferenceWorld.npcs = keep
    DS.reverse, DS.reverseFor = nil, nil
end)

---------------------------------------------------------------------------
-- 9043
---------------------------------------------------------------------------
test("9043 an incremental search gives what the whole search gives, a provider a step", function()
    E:KnowledgeSearch("wolf", 20)              -- the first search loads the NPC data some providers read
    for _, q in ipairs({ "wolf", "linen", "stormwind", "goldshire", "x" }) do
        local sync = E:KnowledgeSearch(q, 20)
        local got, h
        h = E:KnowledgeSearchAsync(q, 20, nil, function(results) got = results end)
        eq(got, nil, "not finished in the same frame")
        RunJobs()
        assert(got, "finished: " .. q)
        eq(#got, #sync, q .. " count")
        for i = 1, #sync do
            eq(got[i].kind .. ":" .. tostring(got[i].id) .. ":" .. got[i].title, sync[i].kind .. ":" .. tostring(sync[i].id) .. ":" .. sync[i].title, q .. " #" .. i)
        end
        eq(h.steps, #E:KnowledgeKinds() + 1, "one step per provider")
    end
end)

test("9043 a newer search on the same channel cancels the stale one", function()
    local first, second
    local h1 = E:KnowledgeSearchAsync("wol", 20, nil, function(r) first = r end, "box")
    E:RunJobsOnce(0.016)
    local h2 = E:KnowledgeSearchAsync("wolf", 20, nil, function(r) second = r end, "box")
    eq(h1.cancelled, true, "the first is cancelled")
    RunJobs()
    eq(first, nil, "a cancelled search never answers")
    assert(second, "the newer one answers")
    -- Another channel is left alone.
    local a, b
    E:KnowledgeSearchAsync("wolf", 5, nil, function(r) a = r end, "one")
    E:KnowledgeSearchAsync("wolf", 5, nil, function(r) b = r end, "two")
    RunJobs()
    assert(a and b, "both channels finish")
    local h3 = E:KnowledgeSearchAsync("linen", 5, nil, function() error("cancelled by hand") end, "hand")
    h3:Cancel()
    RunJobs()
end)

test("9043 the dashboard's search box asks the providers in the background", function()
    local D = E.Dashboard
    local KC = E.KnowledgeCenter
    local sync = KC:ForDashboard("wolf")
    D.query = nil
    D:SetQuery("wolf")
    UI.runTimers(1)                           -- the 0.3 s wait after typing
    eq(D.know, nil, "nothing searched in the frame the wait ends")
    RunJobs()
    assert(D.know, "results arrived")
    eq(#D.know, #sync, "the same results as at once")
    -- Typing on cancels the older search.
    D:SetQuery("wolfs"); UI.runTimers(1)
    D:SetQuery("wolf r"); UI.runTimers(1)
    RunJobs()
    eq(D.query, "wolf r")
end)

---------------------------------------------------------------------------
-- 9044
---------------------------------------------------------------------------
test("9044 the recommendation cache holds at most its capacity under many contexts", function()
    local AD = E.AdventureDirector
    local c = AD.RecommendationCache()
    c:Clear()
    for m = 1, 200 do AD:List(m) end
    assert(c:Size() <= AD.CACHE_MAX, "kept " .. c:Size())
end)

test("9044 recommendations expire, and go when the route, data or entities move on", function()
    local AD = E.AdventureDirector
    local c = AD.RecommendationCache()
    c:Clear()
    local built = 0
    local opp = E.Opportunities
    E.Opportunities = function(...) built = built + 1; return opp(...) end
    AD:List(30); AD:List(30)
    eq(built, 1, "kept")
    for _ = 1, 40 do GetTime() end            -- the stand-in clock moves 0.25 s a call: past AD.CACHE
    AD:List(30)
    eq(built, 2, "expired")
    E.routeRevision = (E.routeRevision or 0) + 1
    AD:List(30)
    eq(built, 3, "the route moved on")
    E.dataRevision = (E.dataRevision or 0) + 1
    AD:List(30)
    eq(built, 4, "the reference data changed")
    E:ForgetEntities()
    AD:List(30)
    eq(built, 5, "the entity records changed")
    E.Opportunities = opp
end)

test("9044 a ttl cache drops expired entries before it has to empty itself", function()
    local c = E:Cache("t9ttl", 4, { ttl = 10 })
    c:Put("a", 1); c:Put("b", 2)
    for _ = 1, 50 do GetTime() end            -- 12.5 s
    c:Put("c", 3); c:Put("d", 4)
    c:Put("e", 5)                             -- full: a and b have expired and make room
    eq(c:Peek("c"), 3, "a live entry survives"); eq(c:Peek("a"), nil)
    assert(c:Size() <= 4)
    eq(c.clears <= 1, true, "no emptying needed")
end)

---------------------------------------------------------------------------
-- 9045
---------------------------------------------------------------------------
test("9045 live measurements: off by default; on, a login gives one sample with login, memory and frame times", function()
    local P = E.Performance
    eq(AetherGuideDB.perfLive, nil, "nothing measured until it's turned on")
    Quiet(function() E.slashCommands.perf.fn("live on 3") end)
    eq(AetherGuideDB.perfLive.left, 3)
    -- A login as the client would show it.
    local ms = 0
    debugprofilestop = function() return ms end
    GetAddOnMemoryUsage = function(name) return name == "AetherGuide" and 4321 or 0 end
    UpdateAddOnMemoryUsage = function() end
    E.loadStartedMs = 0
    ms = 800; UI.fire("ADDON_LOADED", "AetherGuide")
    ms = 1500; UI.fire("PLAYER_ENTERING_WORLD", true, false)
    local s = P.liveSample
    assert(s, "a sample is open")
    eq(s.loadMs, 800); eq(s.loginMs, 1500)
    E.loginQuiet, E.loginQuietHint = false, false
    RunJobs()
    ms = 2000; E:RunNavigationTasks(0.016)   -- ready
    eq(s.readyMs, 2000)
    assert(P.liveWindow, "the frame window is open")
    for i = 1, 100 do
        ms = ms + (i == 10 and 40 or 16)
        P.liveWork = (i % 10 == 0) and 0.5 or 0.1
        E:RunNavigationTasks(0.016)
        for _ = 1, 2 do GetTime() end
        if not P.liveWindow then break end
    end
    for _ = 1, 200 do if not P.liveWindow then break end; GetTime(); ms = ms + 16; E:RunNavigationTasks(0.016) end
    eq(P.liveWindow, nil, "the window closes after P.LIVE_WINDOW seconds")
    local saved = AetherGuideDB.perfLive.samples[1]
    assert(saved, "kept")
    eq(saved.memKB, 4321)
    eq(saved.cpuMs, nil, "no CPU time without the game's script profiling")
    eq(saved.frameMed, 16, "median frame")
    assert(saved.frameMax >= 40, "the slow frame is the longest")
    assert(saved.workP95 >= 0.1 and saved.workMax == 0.5, "AetherGuide's work a frame")
    eq(AetherGuideDB.perfLive.left, 2, "two logins to go")
    debugprofilestop, GetAddOnMemoryUsage, UpdateAddOnMemoryUsage = nil, nil, nil
end)

test("9045 the report gives the median and tail per client and settings, and is bounded and clearable", function()
    local P = E.Performance
    local t = AetherGuideDB.perfLive
    t.samples = {}
    for i = 1, 30 do
        t.samples[#t.samples + 1] = { at = i, build = "1.16.1.1 (16001)", settings = i <= 25 and "aaaaaa" or "bbbbbb",
            loginMs = 1000 + i * 10, readyMs = 2000 + i, memKB = 5000, frameMed = 16, frameP95 = 20 + (i == 7 and 30 or 0) }
        while #t.samples > P.LIVE_CAP do table.remove(t.samples, 1) end
    end
    eq(#t.samples, P.LIVE_CAP, "at most P.LIVE_CAP samples")
    local groups = P.LiveReport(t.samples)
    eq(#groups, 2, "one group per settings fingerprint")
    local g = groups[1]
    eq(g.n, 15)
    local login
    for _, r in ipairs(g.rows) do if r.field == "loginMs" then login = r end end
    eq(login.median, 1180); eq(login.worst, 1250); eq(login.p95, 1250)
    local text
    Quiet(function()
        local out = {}
        local say = E.Print
        E.Print = function(_, l) out[#out + 1] = l end
        E.slashCommands.perf.fn("live")
        E.Print = say
        text = table.concat(out, "\n")
    end)
    has(text, "Login (ms): median 1180.0, 95th 1250.0, worst 1250.0")
    has(text, "CPU time needs the game's script profiling")
    Quiet(function() E.slashCommands.perf.fn("live clear") end)
    eq(AetherGuideDB.perfLive, nil, "deleted")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
