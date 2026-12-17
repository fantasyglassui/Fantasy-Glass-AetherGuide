-- Offline profiler for the 84 Lua files that 8.0 (Legacy) added (9.0 work
-- order 04, 9041). For each file: what it costs to load (time, memory kept),
-- its share of the login frame (ADDON_LOADED, PLAYER_LOGIN,
-- PLAYER_ENTERING_WORLD and the staged work after it) and its share of a
-- representative stretch of play (every game event the add-on listens to,
-- the timers and the navigation scheduler, ten steps of a guide with their
-- note lines, the background jobs).
--
-- Load time is measured around each file. Login and play are measured with
-- a sampling hook in a second process: every SAMPLE Lua VM instructions the
-- time since the last sample goes to every one of these files on the call
-- stack, and each file's share of the phase is turned into milliseconds with
-- the time the same phase takes without the hook. A file's share is
-- inclusive: work it asks another file to do counts for both.
--
-- Runs against the stand-in game API (tests/harness.lua, tests/uistub.lua):
-- the numbers compare files with each other and catch regressions; they are
-- not frame times in the game (/ag perf live measures those, 9045).
--
-- Usage, from the repo root:
--   lua5.1 tests/profile_legacy.lua              the table, median of 3 runs
--   lua5.1 tests/profile_legacy.lua --markdown   the same as Markdown (docs/9.0-PERFORMANCE.md)
--   lua5.1 tests/profile_legacy.lua --runs 5
--   lua5.1 tests/profile_legacy.lua --child time|sample   (one run; used by the above)

local LEGACY = {
    "AccessProfiles.lua", "AdventureForecast.lua", "AdventureIntelligence.lua", "AdventureLearning.lua", "AdventureNetwork.lua",
    "AetherGuide_QuestFacts/Data.lua", "ChallengeRules.lua", "ClassAcademy.lua", "ClassAcademyLessons.lua",
    "ClassTimeline.lua", "CombatJournal.lua", "CombatKnowledge.lua", "CombatReference.lua", "CommunityGuides.lua",
    "CommunityLibrary.lua", "Completionist.lua", "CraftOrders.lua", "DashWidgets.lua", "DataIntel.lua", "DataIntelView.lua",
    "DataLayer.lua", "DataSources.lua", "EntityGraph.lua", "EntityInspector.lua", "Extensions.lua", "FactionLore.lua",
    "FeatGraph.lua", "FishingIntel.lua", "GatheringIntel.lua", "GatheringSupply.lua", "GearEnchants.lua", "GearLab.lua",
    "GearProfiles.lua", "GroupAdventure.lua", "GroupExchange.lua", "GroupPlans.lua", "GuideChapters.lua", "GuideFormat.lua",
    "GuideGenerator.lua", "GuideGeneratorMore.lua", "GuideRepair.lua", "HardcoreGuardian.lua", "HardcoreIncidents.lua",
    "HardcorePanel.lua", "InstanceMastery.lua", "LabAdvisors.lua", "LevelingLab.lua", "Logistics.lua", "LogisticsPlans.lua",
    "MaterialPlanner.lua", "Modules/AetherGuide_QuestFacts.lua", "ProductExperience.lua", "ProductHelp.lua",
    "ProductSystems.lua", "ProfessionMastery.lua", "PublicAPI.lua", "QuestJourney.lua", "QuestObjectives.lua",
    "QuestPrep.lua", "QuickActions.lua", "RecipeHunt.lua", "RepExpedition.lua", "RepFacts.lua", "RepHistory.lua",
    "RepMastery.lua", "Roadmap.lua", "RouteAnalysis.lua", "RouteKnowledge.lua", "RouteOptimizer.lua", "SearchSyntax.lua",
    "StepExperience.lua", "StoryPlaces.lua", "Storybook.lua", "Storytelling.lua", "StudioChecks.lua", "StudioWorkbench.lua",
    "StudioWorkshop.lua", "TalentPlanner.lua", "ToolFinder.lua", "TradingDesk.lua", "Wardrobe.lua", "Workflows.lua",
    "WorkspaceNav.lua", "XPSources.lua",
}
local ON_DEMAND = { ["AetherGuide_QuestFacts/Data.lua"] = "AetherGuide_QuestFacts" }
local SAMPLE = 1000
-- Events a stretch of play doesn't send (logging out ends the session).
local SKIP = { PLAYER_LOGOUT = true, PLAYER_LEAVING_WORLD = true, ADDON_LOADED = true, PLAYER_LOGIN = true }

local function child(mode)
    dofile("tests/harness.lua")
    local UI = dofile("tests/uistub.lua")
    UI.installFull()
    local realPrint = print
    print = function() end
    local legacy = {}
    for _, f in ipairs(LEGACY) do legacy["@" .. f] = f end
    local row = {}
    for _, f in ipairs(LEGACY) do row[f] = { load = 0, kept = 0, login = 0, play = 0 } end

    -- Load the TOC files like the game does, timing the 8.0 ones.
    function geterrorhandler() return function(msg) UI.errors[#UI.errors + 1] = tostring(msg) end end
    local NS = {}
    local loadMs = 0
    local t0 = os.clock()
    for _, file in ipairs(UI.tocFiles()) do
        local r = row[file]
        local chunk = assert(loadfile(file))
        if r and mode == "time" then
            collectgarbage("collect")
            local kb = collectgarbage("count")
            local s = os.clock()
            pcall(chunk, "AetherGuide", NS)
            r.load = (os.clock() - s) * 1000
            collectgarbage("collect")
            r.kept = collectgarbage("count") - kb
        else
            pcall(chunk, "AetherGuide", NS)
        end
    end
    loadMs = (os.clock() - t0) * 1000
    local E = AetherGuide

    local samples, total, last = {}, 0, 0
    local clock = os.clock
    local function hook()
        -- The time since the last sample goes to the stack now (a long C call,
        -- such as compiling a module's text, lands on the Lua code that made it).
        local now = clock()
        local dt = now - last
        last = now
        total = total + dt
        local seen = {}
        local level = 2
        while true do
            local info = debug.getinfo(level, "S")
            if not info then break end
            local f = legacy[info.source]
            if f and not seen[f] then seen[f] = true; samples[f] = (samples[f] or 0) + dt end
            level = level + 1
        end
    end
    local function phase(fn)
        samples, total, last = {}, 0, clock()
        if mode == "sample" then debug.sethook(hook, "", SAMPLE) end
        local s = os.clock()
        fn()
        local ms = (os.clock() - s) * 1000
        debug.sethook()
        return ms, samples, total
    end

    -- The longest single piece of background work (a frame-time spike): each
    -- job step, timed (time mode only).
    local jobs = {}
    if mode == "time" then
        local add = E.AddJob
        E.AddJob = function(self, name, step, opts)
            local function timedStep(...)
                local s = os.clock()
                local r = step(...)
                local ms = (os.clock() - s) * 1000
                local j = jobs[name] or { max = 0, sum = 0, n = 0 }
                jobs[name] = j
                j.n, j.sum = j.n + 1, j.sum + ms
                if ms > j.max then j.max = ms end
                return r
            end
            return add(self, name, timedStep, opts)
        end
    end

    local loginMs, loginSamples, loginTotal = phase(function() UI.login() end)
    -- The zone shopping list (ZoneShop.lua) loads the quest facts in the
    -- background when the guide enters a new zone; here they are measured
    -- on their own below, as the first screen that needs them would load them.
    E:SetSetting("zoneShopList", false)

    -- A stretch of play.
    local events = {}
    for ev in pairs(E:GameEventCounts()) do if not SKIP[ev] then events[#events + 1] = ev end end
    table.sort(events)
    local playMs, playSamples, playTotal = phase(function()
        for _ = 1, 10 do
            for _, ev in ipairs(events) do
                if ev:match("^UNIT_") then UI.fire(ev, "player") else UI.fire(ev) end
            end
            if E.NextStep then pcall(E.NextStep, E) end
            local g, idx = E:GetActiveGuide(), E.GetActiveStepIndex and E:GetActiveStepIndex()
            local step = E:GetActiveStep()
            if step and E.GetNoteLines then pcall(E.GetNoteLines, E, step, g, idx) end
            UI.runTimers(1)
            for _ = 1, 5 do E:RunJobsOnce(0.016) end
        end
    end)

    -- The on-demand reference data: loaded when a screen first needs it.
    for file, module in pairs(ON_DEMAND) do
        local r = row[file]
        collectgarbage("collect")
        local kb = collectgarbage("count")
        local ms, s = phase(function() E:LoadModule(module) end)
        if mode == "time" then
            r.load = ms
            collectgarbage("collect")
            r.kept = collectgarbage("count") - kb
        end
    end

    print = realPrint
    io.write(("TOTAL\t%.3f\t%.3f\t%.3f\t%.6f\t%.6f\t%d\n"):format(loadMs, loginMs, playMs, loginTotal, playTotal, #UI.errors))
    for name, j in pairs(jobs) do io.write(("JOB\t%s\t%.3f\t%.3f\t%d\n"):format(name, j.max, j.sum, j.n)) end
    for _, f in ipairs(LEGACY) do
        local r = row[f]
        io.write(("%s\t%.4f\t%.2f\t%.6f\t%.6f\n"):format(f, r.load, r.kept, loginSamples[f] or 0, playSamples[f] or 0))
    end
end

local function median(list)
    table.sort(list)
    local n = #list
    if n == 0 then return 0 end
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

local function run(mode)
    local p = assert(io.popen("lua5.1 tests/profile_legacy.lua --child " .. mode))
    local out = { rows = {} }
    for line in p:lines() do
        local parts = {}
        for v in line:gmatch("[^\t]+") do parts[#parts + 1] = v end
        if parts[1] == "TOTAL" then
            out.total = { load = tonumber(parts[2]), login = tonumber(parts[3]), play = tonumber(parts[4]),
                          loginSamples = tonumber(parts[5]), playSamples = tonumber(parts[6]), errors = tonumber(parts[7]) }
        elseif parts[1] == "JOB" then
            out.jobs = out.jobs or {}
            out.jobs[parts[2]] = { max = tonumber(parts[3]), sum = tonumber(parts[4]), steps = tonumber(parts[5]) }
        elseif #parts == 5 then
            out.rows[parts[1]] = { load = tonumber(parts[2]), kept = tonumber(parts[3]), login = tonumber(parts[4]), play = tonumber(parts[5]) }
        end
    end
    p:close()
    assert(out.total, "the child run printed nothing")
    return out
end

-- Median of `runs` timed and `runs` sampled runs, per file:
-- { file, load (ms), kept (KB), login (ms), play (ms) } and the totals.
local function profile(runs)
    local timed, sampled = {}, {}
    for i = 1, runs do timed[i] = run("time"); sampled[i] = run("sample") end
    local rows = {}
    local T = { load = {}, login = {}, play = {}, errors = 0 }
    for i = 1, runs do
        T.load[#T.load + 1] = sampled[i].total.load
        T.login[#T.login + 1] = timed[i].total.login
        T.play[#T.play + 1] = timed[i].total.play
        T.errors = math.max(T.errors, timed[i].total.errors)
    end
    local totals = { load = median(T.load), login = median(T.login), play = median(T.play), errors = T.errors }
    for _, f in ipairs(LEGACY) do
        local l, k, li, pl = {}, {}, {}, {}
        for i = 1, runs do
            local t, s = timed[i].rows[f], sampled[i].rows[f]
            l[#l + 1], k[#k + 1] = t.load, t.kept
            li[#li + 1] = s.login / math.max(1e-9, sampled[i].total.loginSamples) * timed[i].total.login
            pl[#pl + 1] = s.play / math.max(1e-9, sampled[i].total.playSamples) * timed[i].total.play
        end
        rows[#rows + 1] = { file = f, load = median(l), kept = median(k), login = median(li), play = median(pl) }
    end
    -- Jobs: the median of each run's longest step.
    local jobs = {}
    for i = 1, runs do
        for name, j in pairs(timed[i].jobs or {}) do
            jobs[name] = jobs[name] or { max = {}, sum = {}, steps = j.steps }
            table.insert(jobs[name].max, j.max); table.insert(jobs[name].sum, j.sum)
        end
    end
    local jobList = {}
    for name, j in pairs(jobs) do jobList[#jobList + 1] = { name = name, max = median(j.max), sum = median(j.sum), steps = j.steps } end
    table.sort(jobList, function(a, b) return a.max > b.max end)
    totals.jobs = jobList
    return rows, totals
end

local function environment()
    local function cmd(c)
        local p = io.popen(c .. " 2>/dev/null")
        if not p then return "?" end
        local s = p:read("*l") or "?"
        p:close()
        return s
    end
    return { lua = _VERSION, os = cmd("uname -sm"), cpu = cmd("grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //'"),
             cores = cmd("nproc"), date = os.date("%Y-%m-%d") }
end

local args = { ... }
if args[1] == "--child" then
    child(args[2] or "time")
    os.exit(0)
end
local runs, markdown = 3, false
for i, a in ipairs(args) do
    if a == "--markdown" then markdown = true end
    if a == "--runs" then runs = tonumber(args[i + 1]) or runs end
end

local rows, totals = profile(runs)
local env = environment()
table.sort(rows, function(a, b) return (a.load + a.login + a.play) > (b.load + b.login + b.play) end)
local sum = { load = 0, kept = 0 }
for _, r in ipairs(rows) do sum.load = sum.load + r.load; sum.kept = sum.kept + r.kept end
if markdown then
    print(("Environment: %s, %s, %s (%s cores), %s; stand-in game API; median of %d runs."):format(env.lua, env.os, env.cpu, env.cores, env.date, runs))
    print("")
    print(("Whole add-on: load %.0f ms, login frame and staged work %.0f ms, the stretch of play %.0f ms."):format(totals.load, totals.login, totals.play))
    print("")
    print("| File | Load ms | Kept KB | Login ms (share) | Play ms (share) |")
    print("|---|---:|---:|---:|---:|")
    for _, r in ipairs(rows) do
        print(("| %s | %.2f | %.0f | %.2f | %.2f |"):format(r.file, r.load, r.kept, r.login, r.play))
    end
    print(("| **All 84** | **%.1f** | **%.0f** | | |"):format(sum.load, sum.kept))
    print("")
    print("Background work at login, one step a frame (the longest step is the frame-time spike):")
    print("")
    print("| Job | Longest step ms | All steps ms | Steps |")
    print("|---|---:|---:|---:|")
    for _, j in ipairs(totals.jobs) do print(("| %s | %.2f | %.2f | %d |"):format(j.name, j.max, j.sum, j.steps)) end
else
    print(("%s, %s, %s, %s cores, %s, median of %d runs"):format(env.lua, env.os, env.cpu, env.cores, env.date, runs))
    print(("whole add-on: load %.1f ms, login %.1f ms, play %.1f ms, %d errors"):format(totals.load, totals.login, totals.play, totals.errors))
    print(("%-40s %8s %8s %8s %8s"):format("file", "load ms", "kept KB", "login ms", "play ms"))
    for _, r in ipairs(rows) do
        print(("%-40s %8.2f %8.0f %8.2f %8.2f"):format(r.file, r.load, r.kept, r.login, r.play))
    end
    print(("%-40s %8.1f %8.0f"):format("all 84", sum.load, sum.kept))
    print("background work at login (longest step = frame-time spike):")
    for _, j in ipairs(totals.jobs) do print(("  %-24s longest %6.2f ms, all %7.2f ms, %d steps"):format(j.name, j.max, j.sum, j.steps)) end
end
