-- AetherGuide/Performance.lua (5.0, phase 2): staying light.
--
--   Load factor     background tasks run less often when the game is slow,
--                   when you stand still, on a flight, and in low-resource
--                   mode (the navigation scheduler in Development.lua asks)
--   Low-resource    one setting for older or busy computers
--   Guide index     guide search text built in the background after login,
--                   a little each frame, so the first search is instant
--   Cache           AetherGuide:Cache(name): results kept per key and thrown
--                   away when guides change (the registry revision moves)
--   Pools           AetherGuide:Pool(make, reset): reuse frames instead of
--                   making new ones
--   Profiler        /ag perf profile [seconds]: time per feature, events,
--                   navigation tasks and memory per module
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local P = {}
E.Performance = P

---------------------------------------------------------------------------
-- Low-resource mode
---------------------------------------------------------------------------

E:RegisterSetting({
    key = "lowResource", section = "other", default = false,
    label = "Low-resource mode",
    tooltip = "For older or busy computers: background checks run half as often, animations stop and background work gets less time each frame. The tracker and the arrow keep working.",
    onChange = function(on) E:FireEvent("LOW_RESOURCE_CHANGED", on == true) end,
})

function E:IsLowResource() return self:GetSetting("lowResource") == true end

---------------------------------------------------------------------------
-- Load factor: how much to stretch background intervals right now
---------------------------------------------------------------------------
-- 1 normally; x2 in low-resource mode, x1.5 below 30 frames a second, x2
-- after standing still for 10 seconds. Multiplied together, at most x4. The
-- navigation scheduler works it out once a frame.

P.IDLE_AFTER = 10                 -- seconds without moving
P.MAX_FACTOR = 4
local lastX, lastY, stillSince
local function Now() return (GetTime and GetTime()) or os.time() end

function P:Moving()
    local speed = GetUnitSpeed and AetherGuide.Plain(GetUnitSpeed("player"))
    if type(speed) == "number" then return speed > 0 end      -- the game says how fast you move
    -- Without it: moving when the map position changed since the last look.
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
        local ok, pos = pcall(function()
            local m = C_Map.GetBestMapForUnit("player")
            return m and C_Map.GetPlayerMapPosition(m, "player")
        end)
        if ok and pos and pos.x then
            local x, y = pos.x, pos.y
            if type(x) == "number" and (x ~= lastX or y ~= lastY) then lastX, lastY = x, y; return true end
        end
    end
    return lastX == nil      -- no way to tell yet: count as moving
end

function P:Idle()
    if self:Moving() then stillSince = nil; return false end
    stillSince = stillSince or Now()
    return Now() - stillSince >= self.IDLE_AFTER
end

function P:Framerate()
    return GetFramerate and GetFramerate() or 60
end

function E:LoadFactor()
    local f = 1
    if self:IsLowResource() then f = f * 2 end
    if P:Framerate() < 30 then f = f * 1.5 end
    if P:Idle() then f = f * 2 end
    return math.min(f, P.MAX_FACTOR)
end

-- Background jobs (Foundation.lua) get the smallest budget in low-resource mode.
local jobBudget = E.JobBudget
if jobBudget then
    function E:JobBudget()
        if self:IsLowResource() then return self.JOB_BUDGET.slow end
        return jobBudget(self)
    end
end

-- Animations stop in low-resource mode (Motion.lua asks Reduced()).
if E.Motion and E.Motion.Reduced then
    local reduced = E.Motion.Reduced
    E.Motion.Reduced = function(self) return reduced(self) or E:IsLowResource() end
end

---------------------------------------------------------------------------
-- Cache: results per key, dropped when guides change
---------------------------------------------------------------------------

local caches = {}

-- AetherGuide:Cache(name):Get(key, build) gives build(key)'s result, kept
-- until the guides change (registryRevision) or Clear(). Keys may be tables
-- (kept weakly, so a guide that goes away takes its entry with it).
function E:Cache(name, capacity)
    local c = caches[name]
    if c then return c end
    c = { rev = nil, data = setmetatable({}, { __mode = "k" }), hits = 0, misses = 0, writes = 0, capacity = math.max(1, math.min(4096, tonumber(capacity) or 512)) }
    function c:Get(key, build)
        if self.rev ~= E.registryRevision then self:Clear(); self.rev = E.registryRevision end
        local v = self.data[key]
        if v == nil then
            self.misses = self.misses + 1
            v = build(key)
            if v == nil then v = false end
            if self.writes >= self.capacity then self:Clear() end
            self.data[key] = v
            self.writes = self.writes + 1
        else
            self.hits = self.hits + 1
        end
        return v
    end
    function c:Clear() self.data = setmetatable({}, { __mode = "k" }); self.writes = 0 end
    caches[name] = c
    return c
end

function E:CacheStats()
    local out = {}
    for name, c in pairs(caches) do out[#out + 1] = { name = name, hits = c.hits, misses = c.misses } end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

---------------------------------------------------------------------------
-- Pools: reuse frames
---------------------------------------------------------------------------

-- local pool = AetherGuide:Pool(function() return CreateFrame(...) end, function(f) f:Hide() end, { maxFree = 32, maxUsed = 512 })
-- pool:Acquire() / pool:Release(f) / pool:ReleaseAll() / pool:Trim(n)
-- Bounded (6.0 final #27): at most maxFree reset frames wait for reuse (the
-- rest are let go on release, and Trim(n) lets more go), and at most maxUsed
-- are out at once (Acquire gives nil, "full" past that, so a caller that
-- never releases can't grow the pool without end).
P.POOL_MAX_FREE, P.POOL_MAX_USED = 32, 512
function E:Pool(make, reset, opts)
    opts = opts or {}
    local pool = { free = {}, used = {}, made = 0, dropped = 0,
        maxFree = math.max(0, math.floor(tonumber(opts.maxFree) or P.POOL_MAX_FREE)),
        maxUsed = math.max(1, math.floor(tonumber(opts.maxUsed) or P.POOL_MAX_USED)) }
    local inUse = 0
    function pool:Acquire()
        if inUse >= self.maxUsed then return nil, "full" end
        local f = table.remove(self.free)
        if not f then f = make(); self.made = self.made + 1 end
        self.used[f] = true
        inUse = inUse + 1
        return f
    end
    function pool:Release(f)
        if not self.used[f] then return end
        self.used[f] = nil
        inUse = inUse - 1
        if reset then
            -- A frame that couldn't be reset isn't reused; hide it and leave it.
            local ok = pcall(reset, f)
            if not ok then
                if type(f) == "table" and f.Hide then pcall(f.Hide, f) end
                self.dropped = self.dropped + 1
                return
            end
        end
        if #self.free >= self.maxFree then self.dropped = self.dropped + 1; return end
        self.free[#self.free + 1] = f
    end
    function pool:Trim(n)
        n = math.max(0, math.floor(tonumber(n) or 0))
        while #self.free > n do table.remove(self.free); self.dropped = self.dropped + 1 end
    end
    function pool:ReleaseAll() for f in pairs(self.used) do self:Release(f) end end
    function pool:InUse() return inUse end
    function pool:Free() return #self.free end
    return pool
end

---------------------------------------------------------------------------
-- Guide index: search text for every guide, built in the background
---------------------------------------------------------------------------

function P:WarmGuideIndex()
    local GM = E.GuideMenu
    if not (GM and GM.Matches and E.AddJob and E.GetAllGuides) then return false end
    local list = {}
    for _, g in pairs(E:GetAllGuides() or {}) do list[#list + 1] = g end
    local i = 0
    return E:AddJob("guideIndex", function()
        for _ = 1, 25 do
            i = i + 1
            local g = list[i]
            if not g then return true end
            GM.Matches(g, "a")              -- builds and keeps the guide's search text
        end
        return i >= #list
    end, { owner = "GuideIndex" })
end

E:RegisterCallback("ENGINE_READY", function()
    if C_Timer and C_Timer.After then C_Timer.After(3, function() P:WarmGuideIndex() end) end
end)

---------------------------------------------------------------------------
-- Profiler: /ag perf profile [seconds]
---------------------------------------------------------------------------

local function Say(t) E:Print(t) end

P.profiling = nil

-- Time each feature's isolated work takes (Foundation.lua's Isolate) while profiling.
local isolate = E.Isolate
function E:Isolate(owner, fn, essential)
    local wrapped = isolate(self, owner, fn, essential)
    return function(...)
        local prof = P.profiling
        if not prof or not debugprofilestop then return wrapped(...) end
        local start = debugprofilestop()
        local a, b, c = wrapped(...)
        local ms = debugprofilestop() - start
        local row = prof.features[owner] or { ms = 0, calls = 0, max = 0 }
        prof.features[owner] = row
        row.ms, row.calls = row.ms + ms, row.calls + 1
        if ms > row.max then row.max = ms end
        return a, b, c
    end
end

function P:StartProfile(seconds)
    seconds = math.max(5, math.min(tonumber(seconds) or 30, 600))
    if not debugprofilestop then Say(L["This game client can't time AetherGuide's work."]); return false end
    self.profiling = { features = {}, started = Now(), seconds = seconds, mem = collectgarbage and collectgarbage("count") or 0 }
    E.engineeringTiming = true
    if E.ResetNavigationTiming then pcall(E.ResetNavigationTiming, E) end
    Say((L["Profiling for %d seconds. Play as usual; the results come up in chat."]):format(seconds))
    local session = self.profiling
    if C_Timer and C_Timer.After then C_Timer.After(seconds, function() if P.profiling == session then P:StopProfile() end end) end
    return true
end

function P:Report()
    local prof = self.profiling
    if not prof then return {} end
    local lines = {}
    local secs = math.max(1, Now() - prof.started)
    local rows = {}
    for owner, r in pairs(prof.features) do rows[#rows + 1] = { owner = owner, ms = r.ms, calls = r.calls, max = r.max } end
    table.sort(rows, function(a, b) return a.ms > b.ms end)
    local total = 0
    for _, r in ipairs(rows) do total = total + r.ms end
    lines[#lines + 1] = (L["Features: %.1f ms a second in all, over %d seconds."]):format(total / secs, secs)
    for i = 1, math.min(8, #rows) do
        local r = rows[i]
        lines[#lines + 1] = ("  %s: %.2f ms/s, %d calls, slowest %.1f ms"):format(r.owner, r.ms / secs, r.calls, r.max)
    end
    if E.NavigationTiming then
        local nav = {}
        for _, t in ipairs(E:NavigationTiming() or {}) do if (t.totalMs or 0) > 0 then nav[#nav + 1] = t end end
        table.sort(nav, function(a, b) return (a.totalMs or 0) > (b.totalMs or 0) end)
        if #nav > 0 then lines[#lines + 1] = L["Background checks:"] end
        for i = 1, math.min(5, #nav) do
            local t = nav[i]
            lines[#lines + 1] = ("  %s: %.2f ms/s, %d runs"):format(tostring(t.id), (t.totalMs or 0) / secs, t.samples or 0)
        end
    end
    local counts = E.GameEventCounts and E:GameEventCounts() or {}
    local n, listeners = 0, 0
    for _, c in pairs(counts) do n = n + 1; listeners = listeners + c end
    lines[#lines + 1] = (L["Game events: %d, with %d listeners in all."]):format(n, listeners)
    for _, l in ipairs(self:ModuleMemoryLines(5)) do lines[#lines + 1] = l end
    if collectgarbage then
        lines[#lines + 1] = (L["Lua memory now: %.1f MB (%.1f MB at the start)."]):format(collectgarbage("count") / 1024, prof.mem / 1024)
    end
    lines[#lines + 1] = (L["Load factor now: x%.1f (background checks run that much less often)."]):format(E:LoadFactor())
    return lines
end

function P:StopProfile()
    if not self.profiling then return end
    Say(L["Profile:"])
    for _, l in ipairs(self:Report()) do Say(l) end
    self.profiling = nil
    E.engineeringTiming = nil
end

-- Memory per module, measured as each one loaded (Modules.lua), and the text still held.
function P:ModuleMemoryLines(max)
    local rows = {}
    for _, m in ipairs(E.ModuleHealth and E:ModuleHealth() or {}) do
        if (m.memoryKB or 0) > 0 or (m.sourceBytes or 0) > 0 then rows[#rows + 1] = m end
    end
    table.sort(rows, function(a, b) return ((a.memoryKB or 0) + (a.sourceBytes or 0) / 1024) > ((b.memoryKB or 0) + (b.sourceBytes or 0) / 1024) end)
    local out = {}
    if #rows > 0 then out[1] = L["Memory by module (loaded, and text waiting to load):"] end
    for i = 1, math.min(max or 5, #rows) do
        local m = rows[i]
        out[#out + 1] = ("  %s: %.0f KB loaded, %.0f KB waiting"):format(m.name, m.memoryKB or 0, (m.sourceBytes or 0) / 1024)
    end
    return out
end

-- /ag perf gains: profile [seconds], modules.
local HK = E.Housekeeping
local perf = E.slashCommands and E.slashCommands.perf
if perf and perf.fn then
    local base = perf.fn
    perf.fn = function(rest)
        local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
        word = (word or ""):lower()
        if word == "profile" then
            if P.profiling then P:StopProfile() else P:StartProfile(arg) end
            return
        end
        if word == "modules" then
            local lines = P:ModuleMemoryLines(20)
            if #lines == 0 then Say(L["No modules loaded yet."]) end
            for _, l in ipairs(lines) do Say(l) end
            return
        end
        base(rest)
        Say(L["More: /ag perf profile (time per feature), /ag perf modules (memory per module)."])
    end
end
