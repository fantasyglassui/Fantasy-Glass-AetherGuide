-- How heavy the whole add-on is: loads every file the TOC lists (like
-- tests/load_all_test.lua), logs in, then plays a long session of steps
-- from the bundled routes. Reports time (os.clock), memory, the frames,
-- OnUpdate scripts, timers and event registrations the add-on makes, and
-- what runs every frame. Not a pass/fail test; run it by hand before and
-- after a change to load or to what runs often.
--
-- Usage, from the repo root:
--   lua5.1 tests/perf.lua                 (summary, 1000 steps)
--   lua5.1 tests/perf.lua 3000            (number of steps)
--   lua5.1 tests/perf.lua 1000 files      (also the slowest / biggest files)
--   lua5.1 tests/perf.lua 1000 profile    (also a sampled profile of the session)
--   lua5.1 tests/perf.lua 1000 idleprofile (a sampled profile of standing still)
--   lua5.1 tests/perf.lua 1000 idlealloc  (where standing still allocates memory, sampled)
--   lua5.1 tests/perf.lua 1000 calls      (also the most-called add-on functions)
--   lua5.1 tests/perf.lua 1000 alloc      (also where the session allocates memory, sampled)
--   lua5.1 tests/perf.lua 1000 listeners  (also the time each engine callback and note line takes)
local STEPS = tonumber(arg and arg[1]) or 1000
local SHOW_FILES = arg and (arg[2] == "files" or arg[3] == "files")
local PROFILE = arg and (arg[2] == "profile" or arg[3] == "profile")
local IDLEPROFILE = arg and (arg[2] == "idleprofile" or arg[3] == "idleprofile")
local IDLEALLOC = arg and (arg[2] == "idlealloc" or arg[3] == "idlealloc")
local CALLS = arg and (arg[2] == "calls" or arg[3] == "calls")
local ALLOC = arg and (arg[2] == "alloc" or arg[3] == "alloc")
local LISTENERS = arg and (arg[2] == "listeners" or arg[3] == "listeners")
-- who=GetSetting,IsStepApplicable: count where these Engine functions are called from.
local WHO = {}
-- content=path/to/AetherGuide_Content: also load the content folder (tools/build_content.py
-- in the campaign repo) the way the game does, after the engine.
-- guides=id1,id2: play these guides in the session instead of the bundled routes.
local CONTENT, ONLY = nil, nil
for _, a in ipairs(arg or {}) do
    CONTENT = CONTENT or a:match("^content=(.*)$")
    local only = a:match("^guides=(.*)$")
    if only then ONLY = {}; for id in only:gmatch("[^,]+") do ONLY[#ONLY + 1] = id end end
end
for _, a in ipairs(arg or {}) do
    local list = a:match("^who=(.*)$")
    if list then for name in list:gmatch("[^,]+") do WHO[#WHO + 1] = name end end
end

dofile("tests/harness.lua")                       -- the WoW API stand-ins only
local UI = dofile("tests/uistub.lua")
UI.installFull()

-- Quest log, bags and position the session changes.
local onQuest, ready, done, items = {}, {}, {}, {}
local player = { level = 1, map = 1429, x = 0.5, y = 0.5, class = "WARRIOR", race = "Human", faction = "Alliance" }
C_QuestLog.IsOnQuest = function(q) return onQuest[q] == true end
C_QuestLog.IsQuestFlaggedCompleted = function(q) return done[q] == true end
C_QuestLog.ReadyForTurnIn = function(q) return ready[q] == true end
C_QuestLog.IsComplete = function(q) return ready[q] == true end
C_QuestLog.GetQuestObjectives = function() return {} end
C_Item.GetItemCount = function(id) return items[id] or 0 end
C_Map.GetBestMapForUnit = function() return player.map end
C_Map.GetPlayerMapPosition = function() return { x = player.x, y = player.y } end
function UnitLevel() return player.level end
function UnitClass() return "Warrior", player.class end
function UnitRace() return "Human", player.race end
function UnitFactionGroup() return player.faction end

-- Count what the add-on creates.
local function caller(level)
    local info = debug.getinfo(level, "S")
    local src = info and info.short_src or "?"
    return (src:gsub("^%./", ""))
end
local stats = { frames = 0, framesBy = {}, onUpdate = {}, events = 0, eventNames = {}, eventsBy = {},
    tickers = 0, tickersBy = {}, tickerList = {}, after = 0, afterBy = {}, newTimer = 0 }
local phase = "load"
local allFrames = {}
local base = CreateFrame
function CreateFrame(kind, name, parent, template)
    local f = base(kind, name, parent, template)
    stats.frames = stats.frames + 1
    local src = caller(3)
    f.perfSource, f.perfPhase = src, phase
    stats.framesBy[src] = (stats.framesBy[src] or 0) + 1
    allFrames[#allFrames + 1] = f
    local setScript = f.SetScript
    f.SetScript = function(self, script, fn)
        if script == "OnUpdate" then self.perfOnUpdateSource = fn and caller(3) or nil end
        return setScript(self, script, fn)
    end
    local reg = f.RegisterEvent
    f.RegisterEvent = function(self, e, ...)
        if not self.events[e] then
            stats.events = stats.events + 1
            stats.eventNames[e] = (stats.eventNames[e] or 0) + 1
        end
        return reg(self, e, ...)
    end
    f.RegisterUnitEvent = f.RegisterEvent
    return f
end
local timer = C_Timer
C_Timer = {
    After = function(d, fn) stats.after = stats.after + 1; local s = caller(3); stats.afterBy[s] = (stats.afterBy[s] or 0) + 1; return timer.After(d, fn) end,
    NewTimer = function(d, fn) stats.newTimer = stats.newTimer + 1; return timer.NewTimer(d, fn) end,
    NewTicker = function(d, fn, n)
        stats.tickers = stats.tickers + 1
        local t = timer.NewTicker(d, fn, n)
        stats.tickerList[#stats.tickerList + 1] = { t = t, d = d, fn = fn }
        local s = caller(3)
        if s == "Development.lua" then s = caller(4) end -- Engine.Every: who asked
        s = s .. " (" .. tostring(d) .. " s)"
        stats.tickersBy[s] = (stats.tickersBy[s] or 0) + 1
        return t
    end,
}

---------------------------------------------------------------------------
-- Load
---------------------------------------------------------------------------
function geterrorhandler() return function(msg) UI.errors[#UI.errors + 1] = tostring(msg) end end
local NS, perFile = {}, {}
collectgarbage("collect")
local mem0, t0 = collectgarbage("count"), os.clock()
for _, file in ipairs(UI.tocFiles()) do
    local f0, m0 = os.clock(), collectgarbage("count")
    local chunk = assert(loadfile(file))
    local ok, err = pcall(chunk, "AetherGuide", NS)
    if not ok then UI.errors[#UI.errors + 1] = file .. ": " .. tostring(err) end
    perFile[#perFile + 1] = { file = file, t = os.clock() - f0, kb = collectgarbage("count") - m0 }
end
local engineFiles = #perFile
if CONTENT then
    local CNS = {}
    for line in io.lines(CONTENT .. "/AetherGuide_Content.toc") do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^#") and line:match("%.lua$") then
            local f0, m0 = os.clock(), collectgarbage("count")
            local chunk = assert(loadfile(CONTENT .. "/" .. line))
            local ok, err = pcall(chunk, "AetherGuide_Content", CNS)
            if not ok then UI.errors[#UI.errors + 1] = line .. ": " .. tostring(err) end
            perFile[#perFile + 1] = { file = "Content/" .. line, t = os.clock() - f0, kb = collectgarbage("count") - m0 }
        end
    end
end
local loadTime = os.clock() - t0
collectgarbage("collect")
local loadMem = collectgarbage("count") - mem0
local Engine = AetherGuide

phase = "login"
local framesBeforeLogin = stats.frames
local t1 = os.clock()
UI.login()
local loginTime = os.clock() - t1
collectgarbage("collect")
local loginMem = collectgarbage("count") - mem0

local function onUpdateNow()
    local list = {}
    for _, f in ipairs(allFrames) do
        if f.scripts.OnUpdate and UI.shown(f) then list[#list + 1] = f.perfOnUpdateSource or f.perfSource end
    end
    table.sort(list)
    return list
end
local onUpdateAtLogin = onUpdateNow()

local function sortedCounts(t)
    local out = {}
    for k, v in pairs(t) do out[#out + 1] = { k, v } end
    table.sort(out, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    return out
end
local nEvents = 0
for _ in pairs(stats.eventNames) do nEvents = nEvents + 1 end
local modulesLoaded = {}
for _, name in ipairs(Engine.moduleOrder or {}) do
    local m = Engine.modules[name]
    if m.loadOnDemand and m.state == "ready" then modulesLoaded[#modulesLoaded + 1] = name end
end
local textKB = 0
for _, name in ipairs(Engine.moduleOrder or {}) do
    local m = Engine.modules[name]
    for _, c in ipairs(m.chunks or {}) do textKB = textKB + #c[2] / 1024 end
end

print("== Load and log in")
print(("files %d (%d engine), load %.3f s, login %.3f s"):format(#perFile, engineFiles, loadTime, loginTime))
print(("memory after load %.0f KB, after login %.0f KB (module text still held: %.0f KB)"):format(loadMem, loginMem, textKB))
print(("modules loaded at login: %s"):format(#modulesLoaded > 0 and table.concat(modulesLoaded, ", ") or "none"))
print(("frames: %d while loading, %d at login"):format(framesBeforeLogin, stats.frames - framesBeforeLogin))
print(("event registrations: %d (%d distinct events)"):format(stats.events, nEvents))
print(("tickers: %d, C_Timer.After at load+login: %d"):format(stats.tickers, stats.after))
for _, kv in ipairs(sortedCounts(stats.tickersBy)) do print(("  ticker %-40s x%d"):format(kv[1], kv[2])) end
print(("OnUpdate scripts running every frame after login: %d"):format(#onUpdateAtLogin))
for _, s in ipairs(onUpdateAtLogin) do print("  " .. s) end
if #UI.errors > 0 then print("ERRORS:\n" .. table.concat(UI.errors, "\n")) end

if SHOW_FILES then
    table.sort(perFile, function(a, b) return a.t > b.t end)
    print("slowest files to load:")
    for i = 1, 15 do local p = perFile[i]; print(("  %-45s %.3f s %8.0f KB"):format(p.file, p.t, p.kb)) end
    table.sort(perFile, function(a, b) return a.kb > b.kb end)
    print("files that keep the most memory (before GC):")
    for i = 1, 15 do local p = perFile[i]; print(("  %-45s %.3f s %8.0f KB"):format(p.file, p.t, p.kb)) end
    print("frames created, by file:")
    for i, kv in ipairs(sortedCounts(stats.framesBy)) do if i > 15 then break end print(("  %-45s %d"):format(kv[1], kv[2])) end
    print("most-registered events:")
    for i, kv in ipairs(sortedCounts(stats.eventNames)) do if i > 15 then break end print(("  %-45s %d frames"):format(kv[1], kv[2])) end
end

---------------------------------------------------------------------------
-- A session: play steps of the bundled routes, a ticker round and the
-- OnUpdate scripts (one frame) between moves, a few game events per step.
---------------------------------------------------------------------------
phase = "session"
local realPrint = print
print = function() end
local guides = {}
if ONLY then
    for _, id in ipairs(ONLY) do
        Engine:SelectGuide(id, 1)
        local g = Engine:GetGuide(id)
        if g and g.steps and #g.steps > 0 then guides[#guides + 1] = g else realPrint("no guide " .. id) end
    end
else
    for id, g in pairs(Engine:GetAllGuides()) do
        if g.steps and #g.steps > 5 and (g.kind == nil or g.kind == "route") then guides[#guides + 1] = g end
    end
    table.sort(guides, function(a, b) return a.id < b.id end)
end
local function reset(g)
    for _, t in ipairs({ onQuest, ready, done }) do for k in pairs(t) do t[k] = nil end end
    player.faction = g.faction == "Horde" and "Horde" or "Alliance"
    player.level = math.max(1, tonumber(g.minLevel) or 1)
    Engine.completedQuests = {}
    Engine.knownLevel = nil
end
-- One frame's clock: GetTime() is the same all through a frame, like in the game.
local frameClock = 1000
function GetTime() return frameClock end
local runTimers = UI.runTimers
UI.runTimers = function(n)
    for _ = 1, n or 1 do frameClock = frameClock + 0.5; runTimers(1) end
end

local function act(step)
    local q, a = step.questId, step.action
    if tonumber(step.minLevel) and player.level < step.minLevel then player.level = step.minLevel end
    if a == "ACCEPT" then onQuest[q] = true; UI.fire("QUEST_ACCEPTED", 1, q); UI.fire("QUEST_LOG_UPDATE")
    elseif a == "COMPLETE" then if onQuest[q] then ready[q] = true end; UI.fire("QUEST_LOG_UPDATE")
    elseif a == "TURNIN" then
        if onQuest[q] then onQuest[q], ready[q], done[q] = nil, nil, true end
        UI.fire("QUEST_TURNED_IN", q); UI.fire("QUEST_LOG_UPDATE")
    elseif a == "GRIND" then
        player.level = math.max(player.level, tonumber(step.level) or player.level)
        UI.fire("PLAYER_LEVEL_UP", player.level)
    elseif a == "TRAIN" then UI.fire("TRAINER_CLOSED")
    elseif a == "FLY" then UI.fire("TAXIMAP_OPENED")
    elseif a == "HEARTH" then UI.fire("HEARTHSTONE_BOUND")
    elseif a == "BUY" and step.itemId then items[step.itemId] = tonumber(step.count) or 1; UI.fire("BAG_UPDATE_DELAYED")
    end
    Engine:EvaluateProgress()
end

local samples, nsamples, inclusive = {}, 0, {}
local function sampler()
    local info = debug.getinfo(2, "Sl")
    if info then
        local k = info.short_src:gsub("^%./", "") .. ":" .. tostring(info.currentline)
        samples[k] = (samples[k] or 0) + 1
        nsamples = nsamples + 1
    end
    -- Inclusive: every add-on function on the stack (once each) gets the sample.
    local seen, lvl = {}, 2
    while true do
        local f = debug.getinfo(lvl, "S")
        if not f then break end
        if f.what == "Lua" and not f.short_src:find("tests/", 1, true) then
            local k = f.short_src:gsub("^%./", "") .. ":" .. f.linedefined
            if not seen[k] then seen[k] = true; inclusive[k] = (inclusive[k] or 0) + 1 end
        end
        lvl = lvl + 1
    end
end

local callCounts = {}
local function counter()
    local info = debug.getinfo(2, "S")
    if info and info.what == "Lua" then
        local k = info.short_src:gsub("^%./", "") .. ":" .. tostring(info.linedefined)
        callCounts[k] = (callCounts[k] or 0) + 1
    end
end

local whoCounts = {}
for _, name in ipairs(WHO) do
    -- "GetSetting" is Engine.GetSetting, "ReferenceWorld.Zone" is Engine.ReferenceWorld.Zone.
    local owner, key = Engine, name
    for part, rest in name:gmatch("([^.]+)(%.?)") do
        if rest == "." then owner = owner[part] else key = part end
    end
    local real = owner[key]
    whoCounts[name] = {}
    owner[key] = function(...)
        local info = debug.getinfo(2, "Sl")
        local k = info and (info.short_src:gsub("^%./", "") .. ":" .. tostring(info.currentline)) or "?"
        whoCounts[name][k] = (whoCounts[name][k] or 0) + 1
        return real(...)
    end
end

local allocBy, lastKB = {}, 0
local function allocSampler()
    local now = collectgarbage("count")
    local info = debug.getinfo(2, "Sl")
    if info then
        local k = info.short_src:gsub("^%./", "") .. ":" .. tostring(info.currentline)
        allocBy[k] = (allocBy[k] or 0) + (now - lastKB)
    end
    lastKB = collectgarbage("count") -- leave out what this sampler itself allocates
end

-- Time each engine callback (RegisterCallback listeners), by event and by listener.
local listenerTime, listenerCalls = {}, {}
if LISTENERS then
    local i, listeners = 1, nil
    while true do
        local name, v = debug.getupvalue(Engine.RegisterCallback, i)
        if not name then break end
        if name == "listeners" then listeners = v end
        i = i + 1
    end
    for _, p in ipairs(Engine.noteProviders) do
        local fn, key = p.fn, "note line  " .. tostring(p.id)
        p.fn = function(...)
            local c = os.clock()
            local r = fn(...)
            listenerTime[key] = (listenerTime[key] or 0) + os.clock() - c
            listenerCalls[key] = (listenerCalls[key] or 0) + 1
            return r
        end
    end
    for event, list in pairs(listeners or {}) do
        for n, fn in ipairs(list) do
            local info = debug.getinfo(fn, "S")
            local key = event .. "  " .. info.short_src:gsub("^%./", "") .. ":" .. info.linedefined
            list[n] = function(...)
                local c = os.clock()
                fn(...)
                listenerTime[key] = (listenerTime[key] or 0) + os.clock() - c
                listenerCalls[key] = (listenerCalls[key] or 0) + 1
            end
        end
    end
end

local played, gi = 0, 0
local afterSession0, tickers0, frames0 = stats.after, stats.tickers, stats.frames
collectgarbage("collect")
collectgarbage("stop")
local smem0, st0 = collectgarbage("count"), os.clock()
if ALLOC then lastKB = collectgarbage("count"); debug.sethook(allocSampler, "", 100) elseif PROFILE then debug.sethook(sampler, "", 1000) elseif CALLS then debug.sethook(counter, "c") end
while played < STEPS and #guides > 0 do
    gi = gi % #guides + 1
    local g = guides[gi]
    reset(g)
    Engine:SelectGuide(g.id, 1)
    local seen, guard = {}, 0
    while played < STEPS and guard < 5000 do
        guard = guard + 1
        local step, idx, guide = Engine:GetActiveStep()
        if not step or guide ~= g then break end
        seen[idx] = (seen[idx] or 0) + 1
        if seen[idx] > 2 then Engine:SkipStep() else
            if step.zoneMapId and step.x then
                player.map, player.x, player.y = step.zoneMapId, step.x / 100, step.y / 100
            end
            UI.runTimers(1)
            act(step)
            UI.runTimers(1)
            played = played + 1
        end
    end
    if collectgarbage("count") - smem0 > 2000000 then collectgarbage("restart"); collectgarbage("collect"); collectgarbage("stop") end
end
if PROFILE or CALLS or ALLOC then debug.sethook() end
local sessionTime = os.clock() - st0
local sessionKB = collectgarbage("count") - smem0
collectgarbage("restart")
print = realPrint

print("== Session")
print(("%d steps over %d routes: %.3f s (%.2f ms a step), allocated %.0f KB (%.1f KB a step)"):format(
    played, #guides, sessionTime, played > 0 and sessionTime * 1000 / played or 0, sessionKB, played > 0 and sessionKB / played or 0))
print(("during the session: %d frames created, %d tickers started, %d C_Timer.After"):format(
    stats.frames - frames0, stats.tickers - tickers0, stats.after - afterSession0))
print(("OnUpdate scripts running every frame at the end: %d"):format(#onUpdateNow()))
if #UI.errors > 0 then print(("errors: %d (first: %s)"):format(#UI.errors, UI.errors[1])) end

if PROFILE then
    print(("sampled profile (%d samples), top lines:"):format(nsamples))
    for i, kv in ipairs(sortedCounts(samples)) do
        if i > 40 then break end
        print(("  %5.1f%%  %s"):format(kv[2] * 100 / nsamples, kv[1]))
    end
    print("functions, inclusive (time in them and what they call), file:line where defined:")
    for i, kv in ipairs(sortedCounts(inclusive)) do
        if i > 40 then break end
        print(("  %5.1f%%  %s"):format(kv[2] * 100 / nsamples, kv[1]))
    end
    local byFile = {}
    for k, v in pairs(samples) do local f = k:match("^(.*):%d+$"); byFile[f] = (byFile[f] or 0) + v end
    print("by file:")
    for i, kv in ipairs(sortedCounts(byFile)) do
        if i > 25 then break end
        print(("  %5.1f%%  %s"):format(kv[2] * 100 / nsamples, kv[1]))
    end
end

if CALLS then
    print("most-called functions (file:line where defined):")
    for i, kv in ipairs(sortedCounts(callCounts)) do
        if i > 40 then break end
        print(("  %9d  %s"):format(kv[2], kv[1]))
    end
end

for _, name in ipairs(WHO) do
    print("calls to " .. name .. " by caller:")
    for i, kv in ipairs(sortedCounts(whoCounts[name])) do
        if i > 25 then break end
        print(("  %9d  %s"):format(kv[2], kv[1]))
    end
end

if ALLOC then
    print("where memory is allocated (KB, sampled every 100 instructions, so roughly):")
    local rows = {}
    for k, v in pairs(allocBy) do rows[#rows + 1] = { k, math.floor(v) } end
    table.sort(rows, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(30, #rows) do print(("  %9d  %s"):format(rows[i][2], rows[i][1])) end
    local byFile = {}
    for k, v in pairs(allocBy) do local f = k:match("^(.*):%-?%d+$") or k; byFile[f] = (byFile[f] or 0) + v end
    print("by file:")
    for i, kv in ipairs(sortedCounts(byFile)) do if i > 20 then break end print(("  %9d  %s"):format(math.floor(kv[2]), kv[1])) end
end

if LISTENERS then
    print("engine callbacks and note lines, by time (s, calls):")
    local rows = {}
    for k, v in pairs(listenerTime) do rows[#rows + 1] = { k, v } end
    table.sort(rows, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(30, #rows) do print(("  %7.3f  %7d  %s"):format(rows[i][2], listenerCalls[rows[i][1]], rows[i][1])) end
end

---------------------------------------------------------------------------
-- Standing still: a minute of game time at 60 frames a second on the step
-- the session ended on. Every shown frame's OnUpdate runs each frame and each
-- ticker on its own interval, as in the game.
---------------------------------------------------------------------------
do
    print = function() end
    local FRAMES, dt = 3600, 1 / 60
    local due = {}
    for i, tk in ipairs(stats.tickerList) do due[i] = frameClock + tk.d end
    local function idle()
        for _ = 1, FRAMES do
            frameClock = frameClock + dt
            for _, f in ipairs(allFrames) do
                local fn = f.scripts.OnUpdate
                if fn and UI.shown(f) then fn(f, dt) end
            end
            for i, tk in ipairs(stats.tickerList) do
                if not tk.t.cancelled and frameClock >= due[i] then due[i] = frameClock + tk.d; tk.fn(tk.t) end
            end
        end
    end
    local function run(label, setup)
        setup()
        collectgarbage("collect")
        collectgarbage("stop")
        local m0, t0 = collectgarbage("count"), os.clock()
        if IDLEPROFILE then debug.sethook(sampler, "", 1000) end
        if IDLEALLOC then for k in pairs(allocBy) do allocBy[k] = nil end; lastKB = collectgarbage("count"); debug.sethook(allocSampler, "", 100) end
        idle()
        if IDLEPROFILE or IDLEALLOC then debug.sethook() end
        local t, kb = os.clock() - t0, collectgarbage("count") - m0
        collectgarbage("restart")
        print = realPrint
        print(("%s: %.1f ms of work and %.0f KB allocated per second of play"):format(label, t * 1000 / (FRAMES * dt), kb / (FRAMES * dt)))
        print = function() end
    end
    print = realPrint
    print("== Standing still for a minute (60 frames a second)")
    print = function() end
    local navTasks
    for i = 1, 20 do
        local name, v = debug.getupvalue(Engine.RegisterNavigationTask, i)
        if not name then break end
        if name == "navTasks" then navTasks = v end
    end
    local g = guides[1]
    if g then reset(g); Engine:SelectGuide(g.id, 1) end
    if navTasks then
        local on, off, ids = 0, 0, {}
        for id, task in pairs(navTasks) do
            local ok, active = pcall(function() return not task.active or task.active() end)
            if ok and active then on = on + 1; ids[#ids + 1] = id .. " (" .. task.interval .. " s)" else off = off + 1 end
        end
        table.sort(ids)
        print = realPrint
        print(("navigation tasks checked every frame: %d, running now: %d"):format(on + off, on))
        print("  " .. table.concat(ids, ", "))
        print = function() end
    end
    run("on a quest step", function()
        if g then reset(g); Engine:SelectGuide(g.id, 1) end
    end)
    run("tracker hidden", function()
        if _G.AetherGuideTrackerFrame then _G.AetherGuideTrackerFrame:Hide() end
    end)
    print = realPrint
end

if IDLEPROFILE then
    print(("standing still, sampled (%d samples), functions inclusive:"):format(nsamples))
    for i, kv in ipairs(sortedCounts(inclusive)) do
        if i > 45 then break end
        print(("  %5.1f%%  %s"):format(kv[2] * 100 / nsamples, kv[1]))
    end
end

if IDLEALLOC then
    print("standing still (tracker hidden), where memory is allocated (KB a minute, roughly):")
    local rows = {}
    for k, v in pairs(allocBy) do rows[#rows + 1] = { k, math.floor(v) } end
    table.sort(rows, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(30, #rows) do print(("  %9d  %s"):format(rows[i][2], rows[i][1])) end
end
