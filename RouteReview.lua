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
-- 6.0 final #01: /ag review covers the whole guide, not only its pace:
-- its steps (for this character, skipped, optional, your progress and the
-- step checks from /ag routeverify), its quests (in our data, picked up with
-- no hand-in or handed in with no pick-up in the guide, quests ahead whose
-- level, faction or earlier quests need checking), its travel (zones, zone
-- changes, coming back to a zone, steps that finish only on Next, steps with
-- no spot for the arrow), its danger (high and medium steps ahead, from
-- StepDanger.lua) and then the pace review below.
--   /ag review                    the whole guide you're on
--   /ag review <guideId>          another guide
--   /ag review pace [guideId]     only the pace review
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

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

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

---------------------------------------------------------------------------
-- The whole guide (6.0 final #01)
---------------------------------------------------------------------------
RR.LISTED = 5          -- quests or steps named at most in each part
RR.SPOT_ACTIONS = { ACCEPT = true, TURNIN = true, TRAVEL = true, FLY = true }

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

-- The review of a whole guide from step `from` on (1 by default). Reads the
-- engine (steps for this character, skips, step checks) and the add-on's own
-- data (quests, danger); never changes anything. Returns
-- { steps = {...}, quests = {...}, travel = {...}, danger = {...} or nil }.
function RR:GuideCheck(guide, from)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return nil end
    from = math.max(1, tonumber(from) or 1)
    local E, Q, SD, V = Engine, Engine.GuideQuality, Engine.StepDanger, Engine.RouteValidation
    local steps = { total = #guide.steps, forYou = 0, skipped = 0, optional = 0, from = from }
    local quests = { ids = 0, inData = 0, noTurnin = {}, noPickup = {}, check = {}, checkCount = 0 }
    local travel = { zones = 0, switches = 0, returns = 0, manual = 0, noSpot = 0 }
    local danger = SD and SD.Rate and { high = 0, medium = 0, top = {} } or nil
    local accepted, handed, seen, order = {}, {}, {}, {}
    local zoneSeen, lastZone, checked = {}, nil, {}
    for i, s in ipairs(guide.steps) do
        local applies = type(s) == "table" and (SafeCall(E.IsStepApplicable, E, s) ~= false)
        local skipped = applies and SafeCall(E.IsStepSkipped, E, guide.id, i) == true
        if applies then
            steps.forYou = steps.forYou + 1
            if skipped then steps.skipped = steps.skipped + 1 end
            if s.optional then steps.optional = steps.optional + 1 end
        end
        if applies and not skipped then
            local q = tonumber(s.questId)
            if q and q > 0 then
                if not seen[q] then
                    seen[q] = true; order[#order + 1] = q; quests.ids = quests.ids + 1
                    if Q and Q.Reference and SafeCall(Q.Reference, Q, q) then quests.inData = quests.inData + 1 end
                end
                if s.action == "ACCEPT" then accepted[q] = accepted[q] or i end
                if s.action == "TURNIN" then handed[q] = handed[q] or i end
                if s.action == "ACCEPT" and i >= from and Q and Q.QuestEvidence and not checked[q] then
                    checked[q] = true
                    local v = SafeCall(Q.QuestEvidence, Q, s, guide)
                    if v and not v.active and not v.done and (v.low or v.factionReview or #(v.missing or {}) > 0) then
                        quests.checkCount = quests.checkCount + 1
                        if #quests.check < RR.LISTED then quests.check[#quests.check + 1] = { index = i, quest = q, evidence = v } end
                    end
                end
            end
            local zone = tonumber(s.zoneMapId)
            if zone then
                if zone ~= lastZone then
                    if lastZone then travel.switches = travel.switches + 1 end
                    if zoneSeen[zone] then travel.returns = travel.returns + 1
                    else zoneSeen[zone] = true; travel.zones = travel.zones + 1 end
                    lastZone = zone
                end
            end
            if Q and Q.ManualTravel and SafeCall(Q.ManualTravel, Q, guide, s, i) then travel.manual = travel.manual + 1 end
            if RR.SPOT_ACTIONS[s.action] and not s.dungeon and not s.gameWaypoint and not (tonumber(s.x) and tonumber(s.y)) then
                travel.noSpot = travel.noSpot + 1
            end
            if danger and i >= from and not s.virtual then
                local rating, _, why = SafeCall(SD.Rate, SD, s)
                if rating == "high" or rating == "medium" then
                    danger[rating] = danger[rating] + 1
                    if rating == "high" and #danger.top < RR.LISTED then danger.top[#danger.top + 1] = { index = i, why = why or {} } end
                end
            end
        end
    end
    for _, q in ipairs(order) do
        if accepted[q] and not handed[q] then quests.noTurnin[#quests.noTurnin + 1] = q end
        if handed[q] and not accepted[q] then quests.noPickup[#quests.noPickup + 1] = q end
    end
    if V and V.Summary then
        local counts = SafeCall(V.Summary, V, guide)
        if type(counts) == "table" and (counts.pass + counts.fail + counts.stale) > 0 then steps.verified = counts end
    end
    return { steps = steps, quests = quests, travel = travel, danger = danger }
end

local function QuestName(q)
    local t = Engine.QuestTitle and SafeCall(Engine.QuestTitle, Engine, q)
    return type(t) == "string" and t ~= "" and t or ("#" .. tostring(q))
end

-- "A, B, C and 2 more". Pure apart from quest names.
local function QuestList(list)
    local names = {}
    for i = 1, math.min(RR.LISTED, #list) do names[#names + 1] = QuestName(list[i]) end
    local text = table.concat(names, ", ")
    if #list > RR.LISTED then text = text .. " " .. (L["and %d more"]):format(#list - RR.LISTED) end
    return text
end

-- The whole-guide review as lines. check = RR:GuideCheck(...), pct = your
-- progress (0-100) or nil.
function RR.GuideLines(check, pct)
    if not check then return {} end
    local lines = {}
    local st, qs, tr, dg = check.steps, check.quests, check.travel, check.danger
    lines[#lines + 1] = (L["Steps: %d, %d of them for this character; %d skipped, %d optional."])
        :format(st.total, st.forYou, st.skipped, st.optional)
    if pct then lines[#lines + 1] = "  " .. (L["You're %d%% of the way through."]):format(pct) end
    if st.verified then
        lines[#lines + 1] = "  " .. (L["Step checks (/ag routeverify): %d work, %d don't, %d out of date."])
            :format(st.verified.pass, st.verified.fail, st.verified.stale)
    end
    lines[#lines + 1] = (L["Quests: %d, %d of them in our data."]):format(qs.ids, qs.inData)
    if #qs.noTurnin > 0 then
        lines[#lines + 1] = "  " .. (L["Picked up with no hand-in in this guide: %s."]):format(QuestList(qs.noTurnin))
    end
    if #qs.noPickup > 0 then
        lines[#lines + 1] = "  " .. (L["Handed in with no pick-up in this guide (an item or an earlier guide may start it): %s."]):format(QuestList(qs.noPickup))
    end
    if qs.checkCount > 0 then
        lines[#lines + 1] = "  " .. (L["Quests ahead to check before you go: %d."]):format(qs.checkCount)
        for _, c in ipairs(qs.check) do
            local v, why = c.evidence, {}
            if v.low then why[#why + 1] = (L["level %d"]):format(v.level or 0) end
            if v.factionReview then why[#why + 1] = L["listed for the other faction"] end
            if #(v.missing or {}) > 0 then why[#why + 1] = (L["quests usually done first: %s"]):format(table.concat(v.missing, ", ")) end
            lines[#lines + 1] = "    " .. (L["Step %d: %s (%s)"]):format(c.index, QuestName(c.quest), table.concat(why, "; "))
        end
    end
    lines[#lines + 1] = (L["Travel: %d zones, %d zone changes, %d times back to a zone left earlier."])
        :format(tr.zones, tr.switches, tr.returns)
    if tr.manual > 0 or tr.noSpot > 0 then
        lines[#lines + 1] = "  " .. (L["%d steps finish only when you press Next; %d steps have no spot for the arrow."]):format(tr.manual, tr.noSpot)
    end
    if dg then
        lines[#lines + 1] = (L["Danger ahead: %d high, %d medium (our data isn't complete: low doesn't mean safe)."]):format(dg.high, dg.medium)
        for _, d in ipairs(dg.top) do
            lines[#lines + 1] = "    " .. (L["Step %d: %s"]):format(d.index, table.concat(d.why, ", "))
        end
    end
    return lines
end

local function Progress(guide)
    if not (Engine.GetGuideProgressPercent and AetherGuideCharDB) then return nil end
    local db = AetherGuideCharDB
    local played = (db.guideProgress and db.guideProgress[guide.id]) or db.activeGuideId == guide.id
    if not played then return nil end
    return SafeCall(Engine.GetGuideProgressPercent, Engine, guide)
end

local function Where(guide)
    local db = AetherGuideCharDB
    if not db then return 1 end
    if db.activeGuideId == guide.id then return db.stepIndex or 1 end
    return db.guideProgress and db.guideProgress[guide.id] or 1
end

Engine:RegisterSlash("review", function(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local paceOnly = false
    local word, more = rest:match("^(%S+)%s*(.-)$")
    if word and word:lower() == "pace" then paceOnly, rest = true, more or "" end
    local guide
    if rest ~= "" then
        guide = Engine:GetGuide(rest)
    else
        guide = Engine:GetActiveGuide()
    end
    local gid = guide and guide.id or (rest ~= "" and rest or nil)
    if not gid then return Say(L["start a route first, or name a guide: /ag review <guide id>."]) end
    local hasEstimates = Engine.RouteData and Engine.RouteData:EstimateFor(gid)
    if not guide or paceOnly then
        if not hasEstimates then return Say(L["this guide has no time estimates to compare with."]) end
        local lines = RR.Lines(RR:ReviewGuide(gid), guide and guide.title or gid)
        Say(lines[1])
        for i = 2, #lines do AetherGuide.Out(lines[i]) end
        return
    end
    Say((L["%s: a review of the whole guide."]):format(guide.title or gid))
    for _, line in ipairs(RR.GuideLines(RR:GuideCheck(guide, Where(guide)), Progress(guide))) do AetherGuide.Out(line) end
    if not hasEstimates then
        AetherGuide.Out((L["Pace: %s"]):format(L["this guide has no time estimates to compare with."]))
        return
    end
    local lines = RR.Lines(RR:ReviewGuide(gid), guide.title or gid)
    for i = 1, #lines do AetherGuide.Out(i == 1 and (L["Pace: %s"]):format(lines[i]) or lines[i]) end
end, L["review the whole guide: steps, quests, travel, danger and your pace (/ag review pace for the pace only)"])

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
