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
--   Live (9.0)      /ag perf live: login time, memory, CPU and frame times
--                   measured over several logins, median and tail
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
-- opts (9044), for caches of answers that go stale on their own, such as
-- recommendations: { ttl = seconds an entry is good for, revision = function
-- returning what the answers are made from (any value; when it changes,
-- everything is dropped) }. With a ttl, Peek(key) gives a fresh entry or nil
-- and Put(key, value) stores one; expired entries are dropped as the cache
-- fills, before it has to be emptied.
local function CacheNow() return (GetTime and GetTime()) or os.time() end
function E:Cache(name, capacity, opts)
    local c = caches[name]
    if c then return c end
    opts = type(opts) == "table" and opts or {}
    c = { rev = nil, data = setmetatable({}, { __mode = "k" }), hits = 0, misses = 0, writes = 0, expired = 0, clears = 0,
          capacity = math.max(1, math.min(4096, tonumber(capacity) or 512)), ttl = tonumber(opts.ttl), revision = opts.revision }
    function c:Revision()
        local r = E.registryRevision
        if self.revision then
            local ok, v = pcall(self.revision)
            r = tostring(r) .. "|" .. tostring(ok and v or "?")
        end
        return r
    end
    function c:Check()
        local r = self:Revision()
        if self.rev ~= r then self:Clear(); self.rev = r end
    end
    -- Drop expired entries; true when that made room.
    function c:Prune()
        if not self.ttl then return false end
        local now, dropped = CacheNow(), 0
        for k, e in pairs(self.data) do
            if type(e) == "table" and e.at and now - e.at >= self.ttl then self.data[k] = nil; dropped = dropped + 1 end
        end
        self.writes = math.max(0, self.writes - dropped)
        self.expired = self.expired + dropped
        return dropped > 0
    end
    function c:Peek(key)
        self:Check()
        local e = self.data[key]
        if e ~= nil and self.ttl then
            if CacheNow() - e.at >= self.ttl then
                self.data[key] = nil; self.writes = math.max(0, self.writes - 1); self.expired = self.expired + 1
                e = nil
            else
                e = e.v
            end
        end
        if e == nil then self.misses = self.misses + 1 else self.hits = self.hits + 1 end
        return e
    end
    function c:Put(key, v)
        self:Check()
        if v == nil then v = false end
        if self.data[key] == nil then
            if self.writes >= self.capacity and not self:Prune() then self:Clear() end
            if self.writes >= self.capacity then self:Clear() end
            self.writes = self.writes + 1
        end
        self.data[key] = self.ttl and { v = v, at = CacheNow() } or v
        return v
    end
    function c:Get(key, build)
        if self.ttl or self.revision then
            local v = self:Peek(key)
            if v == nil then v = self:Put(key, build(key)) end
            return v
        end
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
    function c:Size()
        local n = 0
        for _ in pairs(self.data) do n = n + 1 end
        return n
    end
    function c:Clear() self.data = setmetatable({}, { __mode = "k" }); self.writes = 0; self.clears = (self.clears or 0) + 1 end
    caches[name] = c
    return c
end

function E:CacheStats()
    local out = {}
    for name, c in pairs(caches) do out[#out + 1] = { name = name, hits = c.hits, misses = c.misses, size = c:Size(), capacity = c.capacity } end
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
        if not (prof or P.liveWindow) or not debugprofilestop then return wrapped(...) end
        local start = debugprofilestop()
        local a, b, c = wrapped(...)
        local ms = debugprofilestop() - start
        if P.liveWindow then P.liveWork = (P.liveWork or 0) + ms end
        if prof then
            local row = prof.features[owner] or { ms = 0, calls = 0, max = 0 }
            prof.features[owner] = row
            row.ms, row.calls = row.ms + ms, row.calls + 1
            if ms > row.max then row.max = ms end
        end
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

---------------------------------------------------------------------------
-- 9045 Live measurements: /ag perf live [on [logins]||off||clear]
-- For the next few logins (default P.LIVE_DEFAULT, at most P.LIVE_CAP), one
-- sample each, kept in AetherGuideDB.perfLive (off until you turn it on, at
-- most P.LIVE_CAP samples, deleted with /ag perf live clear):
--   loadMs   AetherGuide's first file to its ADDON_LOADED
--   loginMs  its first file to the first PLAYER_ENTERING_WORLD
--   readyMs  its first file to the end of the staged login work
--   memKB    AetherGuide's memory once ready (the game's add-on memory count)
--   cpuMs    AetherGuide's CPU time once ready, only when the game's script
--            profiling is already on (AetherGuide never turns it on)
--   frames   P.LIVE_WINDOW seconds of frames after ready: the game's frame
--            time (median, 95th percentile, longest) and AetherGuide's own
--            work in each frame (its event handlers and timers)
-- With each sample: the client build and a fingerprint of the settings, so
-- only samples taken with equivalent settings are compared. The report gives
-- the median and the tail (95th percentile and the worst) over the samples.
---------------------------------------------------------------------------
P.LIVE_DEFAULT, P.LIVE_CAP, P.LIVE_WINDOW = 5, 20, 30

local function Ms() return debugprofilestop and debugprofilestop() or nil end

function P.LiveStore(create)
    if type(AetherGuideDB) ~= "table" then return nil end
    local t = AetherGuideDB.perfLive
    if type(t) ~= "table" then
        if not create then return nil end
        t = {}
        AetherGuideDB.perfLive = t
    end
    if type(t.samples) ~= "table" then t.samples = {} end
    t.left = tonumber(t.left) or 0
    return t
end

-- Percentile p (0..1) of a list of numbers (nearest rank), or nil.
function P.Percentile(list, p)
    local v = {}
    for _, x in ipairs(list or {}) do if type(x) == "number" and x == x then v[#v + 1] = x end end
    if #v == 0 then return nil end
    table.sort(v)
    local i = math.max(1, math.min(#v, math.ceil(p * #v)))
    return v[i]
end
function P.Median(list) return P.Percentile(list, 0.5) end

-- The settings that change how much work the add-on does, as one short text.
function P.SettingsPrint()
    local on = {}
    for key, def in pairs(E.settingDefs or {}) do
        local v = E.GetSetting and E:GetSetting(key)
        if type(v) == "boolean" and v ~= (def.default == true) then on[#on + 1] = key .. (v and "+" or "-") end
    end
    table.sort(on)
    local text = table.concat(on, ",")
    local h = 5381
    for i = 1, #text do h = (h * 33 + text:byte(i)) % 16777216 end
    return ("%06x"):format(h), #on
end

local function ClientBuild()
    if not GetBuildInfo then return "?" end
    local ok, version, build, _, iface = pcall(GetBuildInfo)
    if not ok then return "?" end
    return tostring(E.Plain(version) or "?") .. "." .. tostring(E.Plain(build) or "?") .. " (" .. tostring(E.Plain(iface) or "?") .. ")"
end

local function AddonMemoryKB()
    local update = (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage) or UpdateAddOnMemoryUsage
    local get = (C_AddOns and C_AddOns.GetAddOnMemoryUsage) or GetAddOnMemoryUsage
    if not get then return nil end
    if update then pcall(update) end
    local ok, kb = pcall(get, ADDON_NAME or "AetherGuide")
    kb = ok and E.Plain(kb) or nil
    return type(kb) == "number" and kb or nil
end

local function ScriptProfiling()
    local v = GetCVar and E.Plain(GetCVar("scriptProfile"))
    return v == "1"
end
local function AddonCPUms()
    if not ScriptProfiling() then return nil end
    local update = (C_AddOns and C_AddOns.UpdateAddOnCPUUsage) or UpdateAddOnCPUUsage
    local get = (C_AddOns and C_AddOns.GetAddOnCPUUsage) or GetAddOnCPUUsage
    if not get then return nil end
    if update then pcall(update) end
    local ok, ms = pcall(get, ADDON_NAME or "AetherGuide")
    ms = ok and E.Plain(ms) or nil
    return type(ms) == "number" and ms or nil
end

function P.LiveOn()
    local t = P.LiveStore(false)
    return t ~= nil and (t.left or 0) > 0
end

-- This session's sample, filled in as the login goes on.
P.liveSample = nil
function P:LiveBegin()
    if not P.LiveOn() or self.liveSample then return end
    local start = E.loadStartedMs
    local fp, changed = P.SettingsPrint()
    self.liveSample = { at = (time and time()) or os.time(), build = ClientBuild(), settings = fp, changed = changed,
                        lowResource = E.IsLowResource and E:IsLowResource() or false, start = start }
end

function P:LiveMark(field)
    local s, now = self.liveSample, Ms()
    if not (s and now and s.start) or s[field] then return end
    s[field] = now - s.start
end

-- The frame window: one sample of the game's frame time and AetherGuide's
-- work a frame, for P.LIVE_WINDOW seconds.
function P:LiveWindowStart()
    if not self.liveSample or self.liveWindow then return end
    self.liveWindow = { frames = {}, work = {}, last = Ms(), started = Now() }
    self.liveWork = 0
end

function P:LiveFrame()
    local w = self.liveWindow
    if not w then return end
    local now = Ms()
    if now and w.last then
        w.frames[#w.frames + 1] = now - w.last
        w.work[#w.work + 1] = self.liveWork or 0
    end
    w.last, self.liveWork = now, 0
    if Now() - w.started >= P.LIVE_WINDOW or #w.frames >= 20000 then self:LiveFinish() end
end

function P:LiveFinish()
    local s, w = self.liveSample, self.liveWindow
    self.liveWindow = nil
    if not s then return end
    s.memKB = AddonMemoryKB()
    s.cpuMs = AddonCPUms()
    if w then
        s.frames = #w.frames
        s.frameMed, s.frameP95, s.frameMax = P.Median(w.frames), P.Percentile(w.frames, 0.95), P.Percentile(w.frames, 1)
        s.workMed, s.workP95, s.workMax = P.Median(w.work), P.Percentile(w.work, 0.95), P.Percentile(w.work, 1)
    end
    s.start = nil
    local t = P.LiveStore(true)
    if t then
        t.samples[#t.samples + 1] = s
        while #t.samples > P.LIVE_CAP do table.remove(t.samples, 1) end
        t.left = math.max(0, (t.left or 1) - 1)
    end
    self.liveSample = nil
    if t and t.left == 0 then Say(L["Live measurements done: /ag perf live shows them."]) end
end

-- Report lines: per settings fingerprint, the median and the tail of each number.
P.LIVE_FIELDS = {
    { "loginMs", "Login (ms)" }, { "readyMs", "Ready, staged work done (ms)" }, { "loadMs", "Files loaded (ms)" },
    { "memKB", "Memory (KB)" }, { "cpuMs", "CPU (ms)" }, { "frameMed", "Frame time, median (ms)" },
    { "frameP95", "Frame time, 95th percentile (ms)" }, { "workMed", "AetherGuide a frame, median (ms)" },
    { "workP95", "AetherGuide a frame, 95th percentile (ms)" }, { "workMax", "AetherGuide a frame, longest (ms)" },
}
function P.LiveReport(samples)
    local groups, order = {}, {}
    for _, s in ipairs(samples or {}) do
        local key = tostring(s.build) .. " / " .. tostring(s.settings) .. (s.lowResource and " / low" or "")
        if not groups[key] then groups[key] = {}; order[#order + 1] = key end
        table.insert(groups[key], s)
    end
    local out = {}
    for _, key in ipairs(order) do
        local list = groups[key]
        local g = { key = key, n = #list, rows = {} }
        for _, f in ipairs(P.LIVE_FIELDS) do
            local vals = {}
            for _, s in ipairs(list) do if type(s[f[1]]) == "number" then vals[#vals + 1] = s[f[1]] end end
            if #vals > 0 then
                g.rows[#g.rows + 1] = { field = f[1], label = f[2], n = #vals, median = P.Median(vals),
                                        p95 = P.Percentile(vals, 0.95), worst = P.Percentile(vals, 1) }
            end
        end
        out[#out + 1] = g
    end
    return out
end

function P.LiveLines()
    local t = P.LiveStore(false)
    local lines = {}
    if not t or #t.samples == 0 then
        lines[1] = t and t.left > 0 and (L["Live measurements are on for the next %d logins; nothing measured yet."]):format(t.left)
            or L["No live measurements. /ag perf live on measures the next 5 logins."]
        return lines
    end
    lines[#lines + 1] = (L["Live measurements: %d logins (%d more to come)."]):format(#t.samples, t.left or 0)
    for _, g in ipairs(P.LiveReport(t.samples)) do
        lines[#lines + 1] = (L["Client and settings %s, %d logins:"]):format(g.key, g.n)
        for _, r in ipairs(g.rows) do
            lines[#lines + 1] = ("  %s: %s %.1f, %s %.1f, %s %.1f"):format(L[r.label], L["median"], r.median, L["95th"], r.p95, L["worst"], r.worst)
        end
    end
    if not ScriptProfiling() then lines[#lines + 1] = L["CPU time needs the game's script profiling, which AetherGuide leaves off."] end
    return lines
end

function P:LiveCommand(arg)
    local word, n = tostring(arg or ""):lower():match("^%s*(%S*)%s*(%d*)")
    if word == "on" or word == "start" then
        local t = P.LiveStore(true)
        t.left = math.max(1, math.min(P.LIVE_CAP, tonumber(n) or P.LIVE_DEFAULT))
        Say((L["Live measurements on for the next %d logins. Log out and in (or /reload) as usual, then /ag perf live."]):format(t.left))
        return
    end
    if word == "off" or word == "stop" then
        local t = P.LiveStore(false)
        if t then t.left = 0 end
        self.liveSample, self.liveWindow = nil, nil
        Say(L["Live measurements off. What was measured is kept: /ag perf live clear deletes it."])
        return
    end
    if word == "clear" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.perfLive = nil end
        self.liveSample, self.liveWindow = nil, nil
        Say(L["Live measurements deleted."])
        return
    end
    for _, l in ipairs(P.LiveLines()) do Say(l) end
end

E:OnGameEvent("ADDON_LOADED", "PerfLive", function(_, name)
    if name ~= (ADDON_NAME or "AetherGuide") then return end
    P:LiveBegin()
    P:LiveMark("loadMs")
end)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "PerfLive", function()
    P:LiveBegin()
    P:LiveMark("loginMs")
end)
-- Ready: the staged login work is done (Core.lua's login quiet and the
-- background jobs); then the frame window starts. Every frame while a sample
-- is open, nothing otherwise.
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("perfLive", 0.001, function() return P.liveSample ~= nil end, function()
        if P.liveWindow then return P:LiveFrame() end
        local busy = E.loginQuiet or E.loginQuietHint or (E.JobsPending and #E:JobsPending() > 0)
        if not busy then
            P:LiveMark("readyMs")
            P:LiveWindowStart()
        end
    end)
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
        if word == "live" then return P:LiveCommand(arg) end
        if word == "modules" then
            local lines = P:ModuleMemoryLines(20)
            if #lines == 0 then Say(L["No modules loaded yet."]) end
            for _, l in ipairs(lines) do Say(l) end
            return
        end
        base(rest)
        Say(L["More: /ag perf profile (time per feature), /ag perf modules (memory per module), /ag perf live (login, memory and frame times over several logins)."])
    end
end
