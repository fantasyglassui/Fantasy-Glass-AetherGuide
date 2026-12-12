-- AetherGuide/AdventureLearning.lua
-- 8.0 phase 01: the Adventure Director learns from how you play. Off until
-- you turn on "Learn from how you play" (Quests settings). Kept only on
-- this computer, for this character, capped; /ag next learn clear forgets it.
--
--   * Personalized difficulty (8007): deaths and close calls (the survival
--     watch, SurvivalHistory.lua) and steps taking much longer than your
--     usual (the step history, StepHistory.lua) make hard ideas rank lower
--     for a few days; a smooth stretch lets them back up a little. The
--     change is held to AL.MIN..AL.MAX, so it can never hide an idea.
--     /ag next learn says what it has seen and what it changes.
--   * Your rates (for 8009 forecasts): every AL.SAMPLE seconds of play, how
--     far your profession goals and the reputation you watch have moved,
--     so /ag goals forecast can say about when you'll get there.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AL = {}
E.AdventureLearning = AL

AL.KEEP_EVENTS = 30       -- deaths and close calls kept
AL.KEEP_RATES = 30        -- things whose rate is kept
AL.RECENT = 3 * 86400     -- seconds a death or close call counts
AL.SAMPLE = 120           -- seconds between rate samples
AL.MIN, AL.MAX = 0.7, 1.1 -- the most it moves a hard idea, down and up
AL.DEATH, AL.CLOSE, AL.SLOW = 1, 0.4, 0.5 -- how much each counts
AL.PER_TROUBLE = 0.12     -- comfort lost for each
AL.SLOW_RATIO = 1.8       -- recent steps this many times your usual count as slow
AL.FAST_RATIO = 0.8       -- and this much quicker as smooth
AL.MIN_STEPS = 10         -- steps in the history before step times count

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function clamp(x, lo, hi)
    x = tonumber(x) or lo
    if x < lo then return lo elseif x > hi then return hi end
    return x
end

E:RegisterSetting({
    key = "adventureLearning", section = "quests", default = false,
    label = L["Learn from how you play"],
    tooltip = L["The Adventure Director notes your deaths, close calls and how fast your professions and reputation grow, so hard ideas rank lower after a rough patch and /ag goals forecast can say when you'll get there. Only on this computer; /ag next learn clear forgets it."],
})

function AL.On() return E:GetSetting("adventureLearning") == true end

---------------------------------------------------------------------------
-- Saved data: AetherGuideCharDB.adventureLearned = { events = { { k, at, lvl } },
--   rates = { key = { gain, secs, at } } }
---------------------------------------------------------------------------
function AL.Fresh() return { events = {}, rates = {} } end

function AL:DB()
    if type(AetherGuideCharDB) ~= "table" then return AL.Fresh() end
    local db = AetherGuideCharDB.adventureLearned
    if type(db) ~= "table" or type(db.events) ~= "table" or type(db.rates) ~= "table" then
        db = AL.Fresh()
        AetherGuideCharDB.adventureLearned = db
    end
    return db
end

-- Add a death or close call, oldest dropped past the cap. Pure on the list.
function AL.AddEvent(list, ev, cap)
    if type(ev) ~= "table" or (ev.k ~= "death" and ev.k ~= "close") then return false end
    list[#list + 1] = { k = ev.k, at = tonumber(ev.at) or Now(), lvl = tonumber(ev.lvl) }
    while #list > (cap or AL.KEEP_EVENTS) do table.remove(list, 1) end
    return true
end

-- Drop the rates not touched for longest past the cap. Pure on the map.
function AL.CapRates(rates, cap)
    local keys = {}
    for k in pairs(rates) do keys[#keys + 1] = k end
    cap = cap or AL.KEEP_RATES
    if #keys <= cap then return end
    table.sort(keys, function(a, b) return (tonumber(rates[a].at) or 0) < (tonumber(rates[b].at) or 0) end)
    for i = 1, #keys - cap do rates[keys[i]] = nil end
end

E:RegisterCallback("SURVIVAL_INCIDENT", function(ev)
    if not AL.On() or type(ev) ~= "table" then return end
    -- The survival watch's time is the game clock; keep a date instead.
    AL.AddEvent(AL:DB().events, { k = ev.k, at = Now(), lvl = ev.lvl })
    local AD = E.AdventureDirector
    if AD and AD.Forget then AD:Forget() end
end)

---------------------------------------------------------------------------
-- 8007 Comfort (pure)
---------------------------------------------------------------------------
local function Median(list)
    if #list == 0 then return nil end
    table.sort(list)
    local n = #list
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end
AL.Median = Median

-- How your last few steps compare with your usual: ratio (recent / usual)
-- or nil. history: newest first, { seconds } (time away has none). Pure.
function AL.StepRatio(history, recentN)
    recentN = recentN or 5
    local all, recent = {}, {}
    for i, s in ipairs(history or {}) do
        local sec = type(s) == "table" and tonumber(s.seconds)
        if sec then
            all[#all + 1] = sec
            if i <= recentN then recent[#recent + 1] = sec end
        end
    end
    if #all < AL.MIN_STEPS or #recent < 3 then return nil end
    local usual, now = Median(all), Median(recent)
    if not usual or usual <= 0 then return nil end
    return now / usual
end

-- Your comfort now: factor (AL.MIN..AL.MAX), { deaths, close, slow, smooth }. Pure.
function AL.Comfort(events, now, ratio)
    local deaths, close = 0, 0
    for _, ev in ipairs(events or {}) do
        if type(ev) == "table" and now - (tonumber(ev.at) or 0) <= AL.RECENT then
            if ev.k == "death" then deaths = deaths + 1 elseif ev.k == "close" then close = close + 1 end
        end
    end
    local slow = ratio and ratio >= AL.SLOW_RATIO or false
    local trouble = deaths * AL.DEATH + close * AL.CLOSE + (slow and AL.SLOW or 0)
    local seen = { deaths = deaths, close = close, slow = slow }
    if trouble > 0 then return clamp(1 - trouble * AL.PER_TROUBLE, AL.MIN, 1), seen end
    if ratio and ratio <= AL.FAST_RATIO then seen.smooth = true; return AL.MAX, seen end
    return 1, seen
end

-- The words for what it has seen. Pure.
function AL.SeenText(seen)
    local t = {}
    if seen.deaths > 0 then t[#t + 1] = seen.deaths == 1 and L["a death"] or (L["%d deaths"]):format(seen.deaths) end
    if seen.close > 0 then t[#t + 1] = seen.close == 1 and L["a close call"] or (L["%d close calls"]):format(seen.close) end
    if seen.slow then t[#t + 1] = L["your last steps took much longer than usual"] end
    if #t == 0 then return seen.smooth and L["things have gone smoothly lately"] or nil end
    return (L["lately: %s"]):format(table.concat(t, ", "))
end

-- How comfort moves one idea: the harder it is, the more. Pure.
function AL.Adjust(o, comfort, seen)
    local hard = clamp(o.difficulty or 1, 1, 3)
    if hard < 2 or not comfort or comfort == 1 then return 1 end
    return clamp(comfort ^ (hard - 1), AL.MIN * AL.MIN, AL.MAX), seen and AL.SeenText(seen) or nil
end

local function StepHistory()
    return type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.stepHistory) == "table" and AetherGuideCharDB.stepHistory or {}
end

function AL:ComfortNow()
    if not self.On() then return 1, nil end
    return AL.Comfort(self:DB().events, Now(), AL.StepRatio(StepHistory()))
end

local AD = E.AdventureDirector
if AD and AD.ADJUST and AD.CONTEXT then
    AD.CONTEXT[#AD.CONTEXT + 1] = function(ctx)
        ctx.comfort, ctx.comfortSeen = AL:ComfortNow()
    end
    AD.ADJUST[#AD.ADJUST + 1] = { id = "comfort", fn = function(o, ctx)
        return AL.Adjust(o, ctx and ctx.comfort, ctx and ctx.comfortSeen)
    end }
end

---------------------------------------------------------------------------
-- Rates (for forecasts)
---------------------------------------------------------------------------
-- One sample: values = { key = number }, last = { values, at }. Adds play
-- time and gains to rates; a gap longer than twice the sample time (you
-- were away, or logged out) isn't counted. Pure on its tables.
function AL.Sample(rates, last, values, now, every)
    every = every or AL.SAMPLE
    if last and last.at and last.values then
        local dt = now - last.at
        if dt > 0 and dt <= every * 2 then
            for key, v in pairs(values) do
                local before = last.values[key]
                local r = rates[key] or { gain = 0, secs = 0 }
                rates[key] = r
                r.secs = r.secs + dt
                if before and v > before then r.gain = r.gain + (v - before) end
                r.at = now
            end
        end
    end
    return { values = values, at = now }
end

-- Gain an hour of play, and how sure (0..1). Pure.
function AL.Rate(r)
    if type(r) ~= "table" or (tonumber(r.secs) or 0) < 600 or (tonumber(r.gain) or 0) <= 0 then return nil end
    local c = r.secs >= 3 * 3600 and 0.6 or r.secs >= 3600 and 0.45 or 0.3
    return r.gain / r.secs * 3600, c
end

function AL:RateOf(key)
    if not self.On() then return nil end
    return AL.Rate(self:DB().rates[key])
end

-- The reputation you watch: factionId, points to Exalted (smaller is further).
function AL.Watched()
    if C_Reputation and C_Reputation.GetWatchedFactionData then
        local ok, d = pcall(C_Reputation.GetWatchedFactionData)
        if ok and type(d) == "table" then return tonumber(P(d.factionID)) end
    end
    if GetWatchedFactionInfo then
        local ok, name, _, _, _, _, fid = pcall(GetWatchedFactionInfo)
        if ok and P(name) then return tonumber(P(fid)) end
    end
    return nil
end

-- What to follow now: { key = value }, where a bigger value is further on.
function AL:Values()
    local out = {}
    local B = E.Branches
    local G = E.Goals
    for _, g in ipairs(G and G.List and G.List() or {}) do
        if type(g) == "table" and g.kind == "skill" and g.what and B and B.GetProfessionSkill then
            local v = tonumber(B:GetProfessionSkill(g.what))
            if v then out["skill:" .. g.what] = v end
        end
    end
    local fid = AL.Watched()
    local RP = E.RepProgress
    if fid and RP and RP.Read and RP.Left then
        local r = RP.Read(fid)
        local left = r and RP.Left(r, 8)
        if left then out["rep:" .. fid] = -left end
    end
    return out
end

AL.last = nil
function AL:Tick()
    local db = self:DB()
    AL.last = AL.Sample(db.rates, AL.last, self:Values(), Now())
    AL.CapRates(db.rates)
end

E:RegisterNavigationTask("adventureLearning", AL.SAMPLE, AL.On, function()
    local ok, err = pcall(AL.Tick, AL)
    if not ok then E:ReportError("adventure learning", err) end
end)

---------------------------------------------------------------------------
-- /ag next learn
---------------------------------------------------------------------------
if AD and AD.SUB then
    AD.SUB.learn = function(arg)
        arg = tostring(arg or ""):lower()
        if arg == "clear" then
            if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.adventureLearned = nil end
            AL.last = nil
            AD:Forget()
            return E:Print(L["Forgot what the Adventure Director learned from your play."])
        end
        if arg == "on" or arg == "off" then
            E:SetSetting("adventureLearning", arg == "on")
            AD:Forget()
            return E:Print(arg == "on" and L["Learning from how you play: on."] or L["Learning from how you play: off."])
        end
        if not AL.On() then
            return E:Print(L["Learning from how you play is off. /ag next learn on turns it on (kept only on this computer)."])
        end
        local comfort, seen = AL:ComfortNow()
        local text = seen and AL.SeenText(seen)
        if comfort < 1 then
            E:Print((L["Hard ideas rank lower for now (%s)."]):format(tostring(text)))
        elseif comfort > 1 then
            E:Print((L["Hard ideas rank a little higher (%s)."]):format(tostring(text)))
        else
            E:Print(L["Nothing changes the ranking right now."])
        end
        local n = 0
        for _ in pairs(AL:DB().rates) do n = n + 1 end
        AetherGuide.Out("  " .. (L["Kept: %d deaths and close calls, rates for %d things. /ag next learn clear forgets them."]):format(#AL:DB().events, n))
    end
end
