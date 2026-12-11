-- Offline profiler for the 43 modules new in 6.0 (6.0 final #26).
--
-- For each module: what it costs to load (time and memory kept), and what its
-- event, callback and once-a-second task handlers cost per call, with the
-- module's own settings off (the defaults) and on. Runs against the stand-in
-- game API from tests/harness.lua, so the numbers compare modules with each
-- other and catch regressions; they are not frame times in the game (that
-- needs a live client: /ag perf profile).
--
-- Usage, from the repo root:
--   lua5.1 tests/profile_modules.lua            print the table
--   lua5.1 tests/profile_modules.lua --markdown print it as Markdown (docs/6.0-PERFORMANCE.md)
--   lua5.1 tests/profile_modules.lua --child N  (used by the above: one group in this process)
--
-- Each group of modules runs in a process of its own, so one module's memory
-- never lands in another's number.

local GROUPS = {
    { name = "economy", deps = { "PackData.lua", "ProfessionData.lua", "ProfessionMarket.lua", "AuctionPrices.lua", "MoneyTrend.lua", "Goals.lua" },
      modules = { "Wealth", "Spending", "GoldPlans" } },
    { name = "log", deps = { "Dates.lua", "Pace.lua", "Planner.lua" }, modules = { "ActivityLog", "AdventureStats" } },
    { name = "workshop", deps = { "Alts.lua", "PackData.lua", "AuctionPrices.lua", "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua",
        "ProfessionMarket.lua", "ProfessionAlts.lua", "CraftQueue.lua", "RecipeSources.lua", "ProfessionPlan.lua" },
      modules = { "Workshop", "CraftProjects", "RecipeCollection", "ProfessionLedger" } },
    { name = "quest", prelude = "quest", deps = { "QuestLogTidy.lua", "Bags.lua", "QuestChains.lua", "SidePanel.lua" },
      modules = { "QuestIntel", "QuestForecast", "QuestRecovery", "QuestItemGuard", "QuestCombos", "QuestStories" } },
    { name = "exploration", deps = { "PackData.lua", "Rares.lua", "Places.lua", "Challenges.lua", "Comms.lua", "RareWatch.lua", "MapSecrets.lua", "SidePanel.lua" },
      modules = { "Discovery", "Atlas", "Expeditions", "Lore", "ExploreHome" } },
    { name = "navigation", deps = { "RouteAhead.lua", "MyPins.lua", "Wayfinding.lua" },
      modules = { "Landmarks", "AdventureGPS", "Journey", "SmartDetours", "Itinerary", "TravelHistory" } },
    { name = "hardcore", deps = { "StepDanger.lua", "DeathReport.lua", "HardcoreCompanion.lua", "HardcoreSafeWay.lua", "HardcoreTravel.lua",
        "DangerEvidence.lua", "HardcoreStyle.lua" },
      modules = { "SurvivalHistory", "HazardMap", "HardcoreReadiness", "RecoveryRoute", "RiskReward", "DangerCalibration" } },
    { name = "companion", deps = {},
      modules = { "TownVisit", "Departure", "Notebook", "Resume", "LoginBriefing", "ScreenshotJournal", "FocusMode" } },
    { name = "dungeon", deps = { "RouteNotice.lua", "Session.lua", "Pace.lua", "Comms.lua", "Party.lua", "Walkthrough.lua", "PreRun.lua", "RunHistory.lua",
        "DungeonData.lua", "DungeonLoot.lua", "DungeonGear.lua", "RoleCards.lua" },
      modules = { "DungeonAtlas", "DungeonBriefing", "DungeonSync" } },
    { name = "studio", deps = { "Guidance.lua", "Importer.lua", "RouteCodec.lua", "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua" },
      modules = { "GuideStudio" } },
}

local REPS = 100          -- calls of each handler per measurement

---------------------------------------------------------------------------
-- Child: load one group and measure
---------------------------------------------------------------------------
local function child(idx)
    local grp = GROUPS[idx]
    local clock = 0
    C_Timer = { NewTicker = function() return { Cancel = function() end } end, After = function() end }
    function GetTime() return clock end
    if grp.prelude == "quest" then
        function SetAbandonQuest() end
        function AbandonQuest() end
        function GetAbandonQuestName() return "Kobold Camp Cleanup" end
    end
    function hooksecurefunc(a, b, c)
        if type(a) == "table" then
            local orig = a[b]
            a[b] = function(...) local r = { orig(...) }; c(...); return unpack(r) end
        else
            local orig = _G[a]
            _G[a] = function(...) orig(...); b(...) end
        end
    end
    AetherGuideDB = AetherGuideDB or {}
    AetherGuideCharDB = AetherGuideCharDB or {}
    local files = { "Locales.lua", "Locales/enUS.lua" }
    for _, f in ipairs(grp.deps) do files[#files + 1] = f end
    local realPrint = print
    print = function() end
    local H = dofile("tests/harness.lua")(files)
    local E = H.Engine
    if grp.prelude == "quest" then C_QuestLog.GetAbandonQuest = function() end end
    geterrorhandler = function() return function() end end
    E.ReportError = function() end

    -- Record what each module registers while its file runs.
    local cur
    local reg = {}
    local function note(kind, label, fn, active)
        local m = reg[cur]
        if m then m[#m + 1] = { kind = kind, label = label, fn = fn, active = active } end
    end
    local onGame, regCb, regNav, regSet = E.OnGameEvent, E.RegisterCallback, E.RegisterNavigationTask, E.RegisterSetting
    E.OnGameEvent = function(self, event, owner, fn) note("event", event, fn); return onGame(self, event, owner, fn) end
    E.RegisterCallback = function(self, event, fn) note("callback", event, fn); return regCb(self, event, fn) end
    E.RegisterNavigationTask = function(self, id, interval, active, fn) note("task", id, fn, active); return regNav(self, id, interval, active, fn) end
    E.RegisterSetting = function(self, def)
        if type(def) == "table" and def.default == false and def.key then note("setting", def.key) end
        return regSet(self, def)
    end

    local function measure(list, kinds)
        -- microseconds and bytes per call, over every handler of the given kinds
        local calls, errs = 0, 0
        collectgarbage("collect"); collectgarbage("stop")
        local m0, t0 = collectgarbage("count"), os.clock()
        for _, h in ipairs(list) do
            if kinds[h.kind] and (h.kind ~= "task" or not h.active or pcall(h.active)) then
                for _ = 1, REPS do
                    local ok = pcall(h.fn, h.label, "player")
                    calls = calls + 1
                    if not ok then errs = errs + 1 end
                end
            end
        end
        local t1, m1 = os.clock(), collectgarbage("count")
        collectgarbage("restart")
        if calls == 0 then return 0, 0, 0, 0 end
        return (t1 - t0) * 1e6 / calls, (m1 - m0) * 1024 / calls, calls / REPS, errs
    end

    for _, name in ipairs(grp.modules) do
        collectgarbage("collect")
        local m0, t0 = collectgarbage("count"), os.clock()
        cur = name; reg[name] = {}
        local chunk = assert(loadfile(name .. ".lua"))
        local ok, err = pcall(chunk, "AetherGuide", {})
        local t1 = os.clock()
        cur = nil
        collectgarbage("collect")
        local m1 = collectgarbage("count")
        local list = reg[name]
        local evUs, evB, evN = measure(list, { event = true, callback = true })
        local tkUs, tkB, tkN = measure(list, { task = true })
        -- Turn the module's own switches on, then measure again.
        for _, h in ipairs(list) do
            if h.kind == "setting" then pcall(E.SetSetting, E, h.label, true) end
        end
        local evUs2, evB2 = measure(list, { event = true, callback = true })
        local tkUs2, tkB2 = measure(list, { task = true })
        for _, h in ipairs(list) do
            if h.kind == "setting" then pcall(E.SetSetting, E, h.label, false) end
        end
        realPrint(("MOD\t%s\t%s\t%.3f\t%.1f\t%d\t%d\t%.2f\t%.2f\t%.2f\t%.2f\t%.0f\t%.0f"):format(
            name, ok and "ok" or ("LOADFAIL:" .. tostring(err):gsub("%s+", " ")), (t1 - t0) * 1000, m1 - m0, evN, tkN,
            evUs, tkUs, evUs2, tkUs2, math.max(evB2, tkB2), math.max(evB, tkB)))
    end
end

---------------------------------------------------------------------------
-- Driver
---------------------------------------------------------------------------
local arg1, arg2 = ...
if arg1 == "--child" then child(tonumber(arg2)); return end

local RUNS = 3
local best = {}      -- name -> row, fastest of RUNS
local order = {}
for _, g in ipairs(GROUPS) do for _, m in ipairs(g.modules) do order[#order + 1] = m end end
for run = 1, RUNS do
    for i in ipairs(GROUPS) do
        local p = assert(io.popen("lua5.1 tests/profile_modules.lua --child " .. i .. " 2>&1"))
        for line in p:lines() do
            local f = {}
            for x in (line .. "\t"):gmatch("(.-)\t") do f[#f + 1] = x end
            if f[1] == "MOD" then
                local r = { name = f[2], status = f[3], loadMs = tonumber(f[4]), loadKB = tonumber(f[5]), events = tonumber(f[6]),
                    tasks = tonumber(f[7]), evUs = tonumber(f[8]), tkUs = tonumber(f[9]), evUsOn = tonumber(f[10]), tkUsOn = tonumber(f[11]),
                    allocOn = tonumber(f[12]), allocOff = tonumber(f[13]), group = GROUPS[i].name }
                local b = best[r.name]
                if not b then best[r.name] = r else
                    for _, k in ipairs({ "loadMs", "evUs", "tkUs", "evUsOn", "tkUsOn" }) do b[k] = math.min(b[k], r[k]) end
                end
            elseif #line > 0 then io.stderr:write("[group ", i, "] ", line, "\n") end
        end
        p:close()
    end
end

local rows = {}
for _, n in ipairs(order) do rows[#rows + 1] = best[n] or { name = n, status = "MISSING", loadMs = 0, loadKB = 0, events = 0, tasks = 0,
    evUs = 0, tkUs = 0, evUsOn = 0, tkUsOn = 0, allocOn = 0, allocOff = 0, group = "?" } end

if arg1 == "--rows" then return rows end   -- for the budget test (dofile)
local md = arg1 == "--markdown"
if md then
    print("| Module | Load ms | Kept KB | Handlers (events+callbacks / tasks) | Event us/call off | Event us/call on | Task us/call off | Task us/call on | Bytes/call on |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
else
    print(("%-18s %7s %8s %5s %5s %9s %9s %9s %9s %9s"):format("module", "loadMs", "keptKB", "ev", "task", "ev us", "ev us on", "task us", "task on", "B/call"))
end
local tl, tk = 0, 0
for _, r in ipairs(rows) do
    tl, tk = tl + r.loadMs, tk + r.loadKB
    if md then
        print(("| %s%s | %.2f | %.1f | %d / %d | %.1f | %.1f | %.1f | %.1f | %.0f |"):format(r.name, r.status == "ok" and "" or (" (" .. r.status .. ")"),
            r.loadMs, r.loadKB, r.events, r.tasks, r.evUs, r.evUsOn, r.tkUs, r.tkUsOn, r.allocOn))
    else
        print(("%-18s %7.2f %8.1f %5d %5d %9.1f %9.1f %9.1f %9.1f %9.0f %s"):format(r.name, r.loadMs, r.loadKB, r.events, r.tasks,
            r.evUs, r.evUsOn, r.tkUs, r.tkUsOn, r.allocOn, r.status == "ok" and "" or r.status))
    end
end
print(md and ("| **Total** | **%.1f** | **%.0f** | | | | | | |"):format(tl, tk) or ("%-18s %7.2f %8.1f"):format("total", tl, tk))
