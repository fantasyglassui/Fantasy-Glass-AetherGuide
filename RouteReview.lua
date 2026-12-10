-- AetherGuide/RouteReview.lua
-- (roadmap, 4.5: Campaign "what went wrong" review, and the speed route's
-- timing splits) Your time in each zone of a route, from the pace log
-- (PaceLog.lua: the time each step was current, by guide and zone), set
-- against the route's own estimate for that zone (the pack registers it with
-- AetherGuide:RegisterRouteData{ paceEstimates = ... }, RouteData.lua).
--
-- The estimates come from the route tools' time model, which is good for
-- comparing zones, not a promise of play time. So the review compares each
-- zone with your own usual pace: your seconds a step against the route's,
-- divided by the same ratio over the whole guide. A zone well above your
-- usual ratio is where things went wrong, and the log says what it can about
-- why: you came back to the zone several times, you were under the route's
-- level when you got there, or you went through far more steps than the
-- route has there. Nothing is guessed beyond that.
--   /ag review            the guide you're on
--   /ag review <guideId>  another guide you've played
-- With "Route split times" on, leaving a zone of the route says how long you
-- took there against the estimate.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RR = {}
Engine.RouteReview = RR

RR.MIN_STEPS = 3        -- zones with fewer steps logged aren't judged
RR.SLOW = 1.5           -- this many times your usual ratio: a slow zone
RR.SLOW_MINUTES = 5     -- ...and at least this many minutes over your usual pace
RR.SHOWN = 3            -- slow zones named at most
RR.LEVEL_GAP = 2        -- arriving this many levels under the route counts
RR.STEPS_OVER = 1.5     -- this many times the route's steps: you went back and forth

local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSetting({
    key = "routeSplits", section = "display",
    label = "Route split times",
    tooltip = "When you leave a zone of the route, say how long you took there and the route's estimate. /ag review shows where a route went slower than your usual pace, and why.",
    default = false,
})

local function Minutes(seconds)
    if Engine.Pace and Engine.Pace.FormatTime then return Engine.Pace.FormatTime(seconds) end
    return ("%dm"):format(math.floor((seconds or 0) / 60 + 0.5))
end

local function ZoneName(key)
    local id = tonumber(key)
    local info = id and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
    local name = info and Engine.Plain(info.name)
    return type(name) == "string" and name or (L["map %s"]):format(tostring(key))
end
RR.ZoneName = ZoneName

-- Median of a list of numbers. Pure.
function RR.Median(xs)
    local t = {}
    for _, x in ipairs(xs) do t[#t + 1] = x end
    if #t == 0 then return nil end
    table.sort(t)
    local n = #t
    if n % 2 == 1 then return t[(n + 1) / 2] end
    return (t[n / 2] + t[n / 2 + 1]) / 2
end

-- The review of one guide. Pure: log = PaceLog entries { [zoneKey] = e },
-- est = { [zoneKey] = { m, n, l } }. Returns nil when there's nothing to
-- compare, else { rows = {...}, usual = ratio, slow = { rows, slowest first } }.
-- Each row: { key, seconds, steps, perStep, estPerStep, ratio, extra, reasons }.
function RR.Review(log, est)
    if type(log) ~= "table" or type(est) ~= "table" then return nil end
    local rows, ratios = {}, {}
    for key, e in pairs(log) do
        local x = est[tostring(key)]
        local steps = tonumber(e.steps) or 0
        if x and steps >= RR.MIN_STEPS and (x.n or 0) > 0 and (x.m or 0) > 0 then
            local perStep = (tonumber(e.seconds) or 0) / steps
            local estPerStep = x.m * 60 / x.n
            local row = { key = tostring(key), seconds = tonumber(e.seconds) or 0, steps = steps,
                          perStep = perStep, estPerStep = estPerStep, ratio = perStep / estPerStep,
                          e = e, est = x, first = tonumber(e.first) or 0 }
            rows[#rows + 1] = row
            ratios[#ratios + 1] = row.ratio
        end
    end
    if #rows == 0 then return nil end
    table.sort(rows, function(a, b) return a.first < b.first end)
    local usual = RR.Median(ratios)
    local slow = {}
    for _, r in ipairs(rows) do
        -- Time lost against your own usual pace on this zone's steps.
        r.extra = (r.perStep - r.estPerStep * usual) * r.steps
        r.reasons = {}
        local e, x = r.e, r.est
        if (tonumber(e.runs) or 0) > 1 then
            r.reasons[#r.reasons + 1] = { "runs", tonumber(e.runs) }
        end
        if x.l and e.levelFrom and e.levelFrom <= x.l - RR.LEVEL_GAP then
            r.reasons[#r.reasons + 1] = { "level", e.levelFrom, x.l }
        end
        if r.steps >= x.n * RR.STEPS_OVER then
            r.reasons[#r.reasons + 1] = { "steps", r.steps, x.n }
        end
        if usual > 0 and r.ratio >= usual * RR.SLOW and r.extra >= RR.SLOW_MINUTES * 60 then
            slow[#slow + 1] = r
        end
    end
    table.sort(slow, function(a, b) return a.extra > b.extra end)
    return { rows = rows, usual = usual, slow = slow }
end

-- One reason as text.
function RR.ReasonText(reason)
    local kind = reason[1]
    if kind == "runs" then
        return (L["you came back to it %d times, and every trip back costs travel"]):format(reason[2])
    elseif kind == "level" then
        return (L["you got there at level %d; the route plans level %d, so the monsters were tougher"]):format(reason[2], reason[3])
    elseif kind == "steps" then
        return (L["you went through %d steps here, the route has %d: steps done twice or skipped back"]):format(reason[2], reason[3])
    end
    return nil
end

-- The review as lines of text. Pure apart from zone names.
function RR.Lines(review, guideTitle)
    if not review then return { L["nothing to review yet: play a few steps of a route that has time estimates."] } end
    local lines = {}
    lines[#lines + 1] = (L["%s: your pace is about %.1f times the route's estimate (the estimate is a time model, so what matters is each zone against your usual pace)."])
        :format(guideTitle or "?", review.usual)
    for _, r in ipairs(review.rows) do
        lines[#lines + 1] = ("  %s: %s (%s %s)"):format(ZoneName(r.key), Minutes(r.seconds),
            L["route"], Minutes(r.est.m * 60 * r.steps / r.est.n))
    end
    if #review.slow == 0 then
        lines[#lines + 1] = L["No zone was much slower than your usual pace."]
        return lines
    end
    lines[#lines + 1] = L["Where it went slower than your usual pace:"]
    for i = 1, math.min(RR.SHOWN, #review.slow) do
        local r = review.slow[i]
        local why = {}
        for _, reason in ipairs(r.reasons) do why[#why + 1] = RR.ReasonText(reason) end
        local because = #why > 0 and table.concat(why, "; ") or L["the pace log doesn't say why (deaths, busy spawns and breaks under 15 minutes aren't in it)"]
        lines[#lines + 1] = ("  %s: %s %s. %s"):format(ZoneName(r.key), (L["about %s lost"]):format(Minutes(r.extra)),
            L["against your usual pace"], because:sub(1, 1):upper() .. because:sub(2) .. ".")
    end
    return lines
end

function RR:ReviewGuide(guideId)
    local PL, RD = Engine.PaceLog, Engine.RouteData
    if not (PL and RD) then return nil end
    return RR.Review(PL.Log()[guideId], RD:EstimateFor(guideId))
end

Engine:RegisterSlash("review", function(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local guide
    if rest ~= "" then
        guide = Engine:GetGuide(rest)
    else
        guide = Engine:GetActiveGuide()
    end
    local gid = guide and guide.id or (rest ~= "" and rest or nil)
    if not gid then return Say(L["start a route first, or name a guide: /ag review <guide id>."]) end
    if not (Engine.RouteData and Engine.RouteData:EstimateFor(gid)) then
        return Say(L["this guide has no time estimates to compare with."])
    end
    local lines = RR.Lines(RR:ReviewGuide(gid), guide and guide.title or gid)
    Say(lines[1])
    for i = 2, #lines do print(lines[i]) end
end, L["where the route went slower than your usual pace, and why"])

---------------------------------------------------------------------------
-- Split times: on leaving a zone of the route.
---------------------------------------------------------------------------
-- The split line for a zone just left. Pure: e = pace log entry, x = estimate.
function RR.SplitLine(key, e, x)
    if type(e) ~= "table" or type(x) ~= "table" or (tonumber(e.steps) or 0) < RR.MIN_STEPS then return nil end
    local runs = math.max(1, tonumber(e.runs) or 1)
    local mine = (tonumber(e.seconds) or 0) / runs
    local target = (x.m or 0) * 60
    if target <= 0 then return nil end
    local diff = mine - target
    local sign = diff >= 0 and "+" or "-"
    return (L["Split: %s took %s, route estimate %s (%s%s)."]):format(ZoneName(key), Minutes(mine), Minutes(target),
        sign, Minutes(math.abs(diff)))
end

function RR:OnStep(guide, step)
    local PL, RD = Engine.PaceLog, Engine.RouteData
    if not (PL and RD and guide and guide.id and step) then return end
    local key = PL.ZoneKey(step)
    local last = self.last
    self.last = { guide = guide.id, key = key }
    if not (last and last.guide == guide.id and last.key ~= key) then return end
    if not Engine:GetSetting("routeSplits") then return end
    local est = RD:EstimateFor(guide.id)
    local x = est and est[last.key]
    local e = PL.Log()[guide.id] and PL.Log()[guide.id][last.key]
    local line = RR.SplitLine(last.key, e, x)
    if line then Say(line) end
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, step) RR:OnStep(guide, step) end)
