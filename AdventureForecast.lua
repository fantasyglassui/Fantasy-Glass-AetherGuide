-- AetherGuide/AdventureForecast.lua
-- 8.0 phase 01: looking ahead, on top of 7.0's simulator and decision
-- assistant (AdventureChoices.lua), the forecast (AdventureStats.lua) and
-- your goals (Goals.lua).
--
--   * What if (8004): /ag simulate if ... compares a change with what you
--     do now, side by side:
--       /ag simulate if 30         playing 30 minutes a day: when you reach
--                                  each goal, against your usual day
--       /ag simulate if 2 first    doing idea 2 of /ag next first: what fits
--                                  in your session either way
--       /ag simulate if skip 2     leaving idea 2 out
--       /ag simulate if quick      ranking by quick things (or reward, safe)
--   * Forecasts (8009): /ag goals forecast, about when you reach each goal
--     and the next standing of the reputation you watch: levels from your
--     XP an hour, professions and reputation from your own rates (with
--     "Learn from how you play" on), gold from your best farm. Each says
--     how sure it is in the shared words (estimated, unverified); none is
--     ever called verified.
--   * Sharing out (8010): /ag goals balance splits the time you play a day
--     across your goals (the one with the most left gets the most), your
--     gold across what's due (training soon, your crafting project) before
--     a gold goal, and says when two plans want the same materials.
-- Nothing here is saved.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AF = {}
E.AdventureForecast = AF

AF.SURE_LEVEL = 0.6       -- a level forecast from two weeks of your play
AF.ROUGH = 0.35           -- from a shorter or default rate
AF.MAX_SPLIT = 4          -- goals that get time a day
AF.STEP_MINUTES = 5       -- the time split is rounded to this
AF.MIN_SHARE = 10         -- minutes a day a goal gets at least
AF.TRAIN_AHEAD = 2        -- levels ahead training money is set aside for

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function Clock() return (GetTime and GetTime()) or os.clock() end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function Money(c)
    local W = E.Wealth
    return W and W.Money and W.Money(c) or tostring(math.floor((c or 0) / 10000)) .. "g"
end
local function Hours(h)
    local Pc = E.Pace
    if Pc and Pc.FormatTime then return Pc.FormatTime(h * 3600) end
    return ("%.1f h"):format(h)
end
local function Muted(text) return E:ThemeText("|cff99aabb") .. text .. "|r" end
local function Sure(c) return E.ConfidenceLabel and E:ConfidenceLabel(c) or "" end

---------------------------------------------------------------------------
-- 8009 Estimates (pure)
---------------------------------------------------------------------------
-- need: what's left, rate: an hour of play, dayMinutes: play a day, conf:
-- how sure the rate is. { hours, days, conf } or nil when it can't be told.
-- A forecast is never surer than "estimated". Pure.
function AF.Estimate(need, rate, dayMinutes, conf)
    need, rate = tonumber(need), tonumber(rate)
    if not need then return nil end
    if need <= 0 then return { hours = 0, days = 0, conf = 1 } end
    if not rate or rate <= 0 then return nil end
    local out = { hours = need / rate }
    if tonumber(dayMinutes) and dayMinutes > 0 then out.days = out.hours * 60 / dayMinutes end
    out.conf = math.min(tonumber(conf) or AF.ROUGH, 0.79)
    return out
end

-- "about 6 h of play, around 3 days (estimated)". Pure but for formatting.
function AF.WhenText(est, now)
    if not est then return L["not enough to go on yet"] end
    if est.hours == 0 then return L["done"] end
    local t = (L["about %s of play"]):format(Hours(est.hours))
    if est.days then
        local days = math.max(1, math.ceil(est.days))
        local D = E.Dates
        local date = D and D.Date and D:Date((now or Now()) + (days - 1) * 86400) or nil
        t = t .. ", " .. (days == 1 and L["today or tomorrow"] or date and (L["around %s"]):format(date) or (L["in about %d days"]):format(days))
    end
    return t .. " (" .. Sure(est.conf):lower() .. ")"
end

local function DayMinutes()
    local AC = E.AdventureChoices
    if AC and AC.DayMinutes then
        local ok, m, measured = pcall(AC.DayMinutes, AC)
        if ok and tonumber(m) then return m, measured end
    end
    return tonumber(E:GetSetting("playMinutes")) or 60, false
end
AF.DayMinutes = DayMinutes

-- Every forecast now: { { name, est, note } }.
function AF:Forecasts(dayMinutes)
    dayMinutes = dayMinutes or DayMinutes()
    local out = {}
    local G = E.Goals
    local goals = G and G.List and G.List() or {}
    local S = E.AdventureStats
    local hasLevel = false
    for _, g in ipairs(goals) do if type(g) == "table" and g.kind == "level" then hasLevel = true end end
    local function LevelRow(target)
        if not (S and S.Forecast) then return end
        local ok, f = pcall(S.Forecast, S, target)
        if not (ok and type(f) == "table") then return end
        local est
        if f.seconds == 0 then est = { hours = 0, conf = 1 }
        elseif f.seconds and f.rate then
            local conf = f.basis == L["your last two weeks"] and AF.SURE_LEVEL or AF.ROUGH
            est = AF.Estimate(f.need, f.rate, dayMinutes, conf)
        end
        out[#out + 1] = { name = (L["Level %d"]):format(f.target or target or 0), est = est, kind = "level" }
    end
    for _, g in ipairs(goals) do
        if type(g) == "table" then
            if g.kind == "level" and tonumber(g.target) and g.target > Level() then LevelRow(g.target) end
            if g.kind == "skill" and g.what then
                local B = E.Branches
                local have = B and B.GetProfessionSkill and tonumber(B:GetProfessionSkill(g.what))
                local cap = B and B.GetProfessionCap and tonumber(B:GetProfessionCap(g.what))
                local AL = E.AdventureLearning
                local rate, conf
                if AL and AL.RateOf then rate, conf = AL:RateOf("skill:" .. g.what) end
                local row = { name = G.Name(g), kind = "skill" }
                if have then row.est = AF.Estimate(g.target - have, rate, dayMinutes, conf) end
                if have and cap and g.target > cap then row.note = (L["your rank stops at %d: train the next rank first"]):format(cap) end
                if have and not row.est and not (AL and AL.On and AL.On()) then row.note = L["turn on /ag next learn on to learn your rate"] end
                out[#out + 1] = row
            end
            if g.kind == "gold" and tonumber(g.target) then
                local money = tonumber(P(GetMoney and GetMoney())) or 0
                local GP = E.GoldPlans
                local okR, rows = false, nil
                if GP and GP.Rows then okR, rows = pcall(GP.Rows, GP) end
                local best = okR and type(rows) == "table" and rows[1] or nil
                local conf = best and GP.Sureness and ((GP.Sureness(best) == "good" and 0.6) or (GP.Sureness(best) == "fair" and 0.45)) or 0.3
                local row = { name = G.Name(g), kind = "gold",
                    est = AF.Estimate(g.target - money, best and best.perHour, dayMinutes, conf) }
                if best then row.note = L["farming your best farm"] end
                out[#out + 1] = row
            end
        end
    end
    if not hasLevel and Level() < 60 and S and S.DefaultTarget then LevelRow(S.DefaultTarget(Level())) end
    -- The reputation you watch, to its next standing.
    local AL = E.AdventureLearning
    local RP = E.RepProgress
    local fid = AL and AL.Watched and AL.Watched()
    if fid and RP and RP.Read and RP.Left then
        local r = RP.Read(fid)
        if r and r.standing < 8 then
            local rate, conf
            if AL.RateOf then rate, conf = AL:RateOf("rep:" .. fid) end
            local names = RP.NAMES or {}
            out[#out + 1] = { name = ("%s: %s"):format(tostring(r.name or "?"), L[names[r.standing + 1] or ""] or tostring(names[r.standing + 1])),
                est = AF.Estimate(RP.Left(r, r.standing + 1), rate, dayMinutes, conf), kind = "rep",
                note = not (AL.On and AL.On()) and L["turn on /ag next learn on to learn your rate"] or nil }
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8010 Sharing out (pure)
---------------------------------------------------------------------------
-- Time a day for each goal: rows = { { name, left = 0..1 still to do,
-- hours = estimate to finish or nil } }. The most work left gets the most,
-- rounded to AF.STEP_MINUTES, at least AF.MIN_SHARE each, AF.MAX_SPLIT goals
-- at most (the rest wait). Returns { { name, minutes } }, waiting. Pure.
function AF.SplitTime(rows, minutes)
    minutes = tonumber(minutes) or 60
    local list = {}
    for _, r in ipairs(rows or {}) do
        local w = tonumber(r.hours) and math.min(r.hours, 50) or (tonumber(r.left) or 0.5) * 10
        if (tonumber(r.left) or 1) > 0 and w > 0 then list[#list + 1] = { name = r.name, w = w } end
    end
    table.sort(list, function(a, b) if a.w ~= b.w then return a.w > b.w end return tostring(a.name) < tostring(b.name) end)
    local most = math.max(1, math.min(AF.MAX_SPLIT, math.floor(minutes / AF.MIN_SHARE)))
    local waiting = {}
    while #list > most do waiting[#waiting + 1] = table.remove(list).name end
    local total = 0
    for _, r in ipairs(list) do total = total + r.w end
    -- Everyone gets the least first; the rest goes by work left, and what
    -- rounding leaves goes to the goal with the most left, so it adds up.
    local spare = math.max(0, minutes - AF.MIN_SHARE * #list)
    local out, used = {}, 0
    for _, r in ipairs(list) do
        local m = AF.MIN_SHARE + math.floor(spare * r.w / total / AF.STEP_MINUTES) * AF.STEP_MINUTES
        used = used + m
        out[#out + 1] = { name = r.name, minutes = m }
    end
    if out[1] and used < minutes then out[1].minutes = out[1].minutes + (minutes - used) end
    return out, waiting
end

-- Gold for what's due first, then toward a gold goal: needs = { { what,
-- cost } } in order (most pressing first). Returns { { what, cost, covered,
-- short } }, what's left over. Pure.
function AF.SplitGold(money, needs)
    local left = math.max(0, tonumber(money) or 0)
    local out = {}
    for _, n in ipairs(needs or {}) do
        local cost = math.max(0, tonumber(n.cost) or 0)
        local covered = math.min(left, cost)
        left = left - covered
        out[#out + 1] = { what = n.what, cost = cost, covered = covered, short = cost - covered }
    end
    return out, left
end

-- Materials two plans want: reserved = { [id] = { n, need, why = { names } } }
-- (crafting projects), wants = { { what, id, n } } (the next crafts for your
-- profession goals). Returns { { id, what, project } }. Pure.
function AF.Clashes(reserved, wants)
    local out = {}
    for _, w in ipairs(wants or {}) do
        local r = reserved and reserved[w.id]
        if r then
            local why = type(r.why) == "table" and r.why[1] or nil
            out[#out + 1] = { id = w.id, what = w.what, project = why }
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8004 What if (pure)
---------------------------------------------------------------------------
-- What a session gets done going down a list in order: { done, minutes,
-- reward, relevance (average), goals = count of goals helped }. Pure.
function AF.Run(list, minutes)
    minutes = tonumber(minutes) or 60
    local used, reward, fit, n, goals, seen = 0, 0, 0, 0, 0, {}
    local done = {}
    for _, o in ipairs(list or {}) do
        local m = math.max(1, tonumber(o.minutes) or 15)
        if not o.unavailable and used + m <= minutes then
            used = used + m
            done[#done + 1] = o
            reward = reward + (tonumber(o.reward) or 0.5)
            fit = fit + (tonumber(o.relevance) or 0.5)
            n = n + 1
            if o.goal and not seen[o.goal] then seen[o.goal] = true; goals = goals + 1 end
        end
    end
    return { done = done, count = n, minutes = used, reward = reward, relevance = n > 0 and fit / n or 0, goals = goals, verified = false }
end

-- The list with idea n moved to the front, or left out. Pure.
function AF.Reorder(list, n, skip)
    local out = {}
    local pick = list[n]
    if pick and not skip then out[1] = pick end
    for i, o in ipairs(list) do if i ~= n then out[#out + 1] = o end end
    return out
end

-- Days to each goal at two amounts of play a day: rows from AF:Forecasts.
-- { { name, now = days, then = days } }. Pure.
function AF.DaysAt(rows, minutesNow, minutesThen)
    local out = {}
    for _, r in ipairs(rows or {}) do
        local e = r.est
        if e and e.hours and e.hours > 0 then
            out[#out + 1] = { name = r.name, now = e.hours * 60 / minutesNow, later = e.hours * 60 / minutesThen, conf = e.conf }
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
local function DaysText(d)
    d = math.max(1, math.ceil(d))
    return d == 1 and L["a day"] or (L["%d days"]):format(d)
end

function AF:ShowForecast()
    local dayMinutes, measured = DayMinutes()
    local rows = self:Forecasts(dayMinutes)
    if #rows == 0 then return E:Print(L["Nothing to forecast: set a goal (/ag goals level 40, skill mining 150, gold 100)."]) end
    E:Print((L["About when you get there, at %d minutes a day%s:"]):format(dayMinutes, measured and (" " .. L["(your usual)"]) or ""))
    for _, r in ipairs(rows) do
        local line = ("%s: %s"):format(tostring(r.name), AF.WhenText(r.est))
        if r.note then line = line .. "; " .. r.note end
        AetherGuide.Out("  " .. line)
    end
    AetherGuide.Out("  " .. Muted(L["Estimates from your own pace; breaks, deaths and new zones change them."]))
end

local function GoalRows()
    local G = E.Goals
    if not (G and G.Plan) then return {} end
    local est = {}
    for _, f in ipairs(AF:Forecasts()) do if f.est then est[f.name] = f.est.hours end end
    local rows = {}
    for _, r in ipairs(G:Plan()) do
        if r.share < 1 then
            local name = G.Name(r.goal)
            rows[#rows + 1] = { name = name, left = 1 - r.share, hours = est[name] }
        end
    end
    return rows
end

function AF:GoldNeeds()
    local needs = {}
    local level = Level()
    local TC = E.TrainingCost
    if TC and TC.Costs then
        local ok, costs = pcall(TC.Costs, TC)
        local sum, upto = 0, nil
        for l, c in pairs(ok and type(costs) == "table" and costs or {}) do
            l = tonumber(l)
            if l and l > level - 1 and l <= level + AF.TRAIN_AHEAD then sum = sum + (tonumber(c) or 0); upto = math.max(upto or l, l) end
        end
        if sum > 0 then needs[#needs + 1] = { what = (L["training up to level %d (prices you've seen)"]):format(upto), cost = sum } end
    end
    local CPJ = E.CraftProjects
    local PM = E.ProfMarket
    if CPJ and CPJ.Current and CPJ.PlanOf and PM and PM.Price then
        local okC, p = pcall(CPJ.Current, CPJ)
        if okC and type(p) == "table" and not p.done then
            local ok, _, _, sum = pcall(CPJ.PlanOf, CPJ, p)
            local cost, known = 0, true
            for _, b in ipairs(ok and type(sum) == "table" and sum.buy or {}) do
                local price = PM:Price(b.id)
                if price then cost = cost + price * (b.count or 1) else known = false end
            end
            if cost > 0 then
                needs[#needs + 1] = { what = (L["materials for your project %s%s"]):format(tostring(p.name), known and "" or (" " .. L["(some prices unknown)"])), cost = cost }
            end
        end
    end
    return needs
end

function AF:Wants()
    local wants = {}
    local G = E.Goals
    local PP = E.ProfessionPlan
    for _, g in ipairs(G and G.List and G.List() or {}) do
        if type(g) == "table" and g.kind == "skill" and g.what and PP and PP.Skill and PP.Options then
            local okS, skill = pcall(PP.Skill, PP, g.what)
            local ok, opts = false, nil
            if okS and tonumber(skill) then ok, opts = pcall(PP.Options, PP, g.what, skill) end
            local o = ok and type(opts) == "table" and opts[1]
            for _, it in ipairs(o and o.r and o.r.reagents or {}) do
                wants[#wants + 1] = { what = L[g.what] or g.what, id = it[1], n = it[2] }
            end
        end
    end
    return wants
end

local function ItemName(id)
    local name = GetItemInfo and P(GetItemInfo(id))
    return type(name) == "string" and name or ("#" .. tostring(id))
end

function AF:ShowBalance()
    local dayMinutes = DayMinutes()
    local rows = GoalRows()
    if #rows == 0 then return E:Print(L["No open goals to share your time between (/ag goals level 40)."]) end
    local split, waiting = AF.SplitTime(rows, dayMinutes)
    E:Print((L["Your %d minutes a day, shared out:"]):format(dayMinutes))
    for _, s in ipairs(split) do AetherGuide.Out(("  %s: %d min"):format(tostring(s.name), s.minutes)) end
    if #waiting > 0 then AetherGuide.Out("  " .. (L["Later: %s."]):format(table.concat(waiting, ", "))) end
    local money = tonumber(P(GetMoney and GetMoney())) or 0
    local goldGoal
    for _, g in ipairs(E.Goals.List()) do if type(g) == "table" and g.kind == "gold" then goldGoal = g end end
    local needs = self:GoldNeeds()
    if #needs > 0 or goldGoal then
        local out, left = AF.SplitGold(money, needs)
        E:Print((L["Your gold (%s):"]):format(Money(money)))
        for _, n in ipairs(out) do
            local line = (L["%s: set aside %s"]):format(n.what, Money(n.covered))
            if n.short > 0 then line = line .. " " .. (L["(%s short)"]):format(Money(n.short)) end
            AetherGuide.Out("  " .. line)
        end
        if goldGoal then
            AetherGuide.Out("  " .. (L["Toward %s: %s of it is free."]):format(tostring(E.Goals.Name(goldGoal)), Money(left)))
        elseif #out > 0 then
            AetherGuide.Out("  " .. (L["Free to spend: %s."]):format(Money(left)))
        end
    end
    local CPJ = E.CraftProjects
    local okR, reserved = false, nil
    if CPJ and CPJ.ReservedNow then okR, reserved = pcall(CPJ.ReservedNow, CPJ) end
    local clashes = AF.Clashes(okR and reserved or {}, self:Wants())
    for _, c in ipairs(clashes) do
        AetherGuide.Out("  " .. (L["%s is set aside for %s, and leveling %s wants it too: decide which comes first."]):format(
            ItemName(c.id), tostring(c.project or L["your project"]), tostring(c.what)))
    end
end

local G = E.Goals
if G and G.subcommands then
    G.subcommands.forecast = function() AF:ShowForecast() end
    G.subcommands.balance = function() AF:ShowBalance() end
end

-- /ag simulate if ...
local function Side(name, r)
    local t = AF.MinutesText and AF.MinutesText(r.minutes) or ("%d min"):format(math.floor(r.minutes + 0.5))
    return (L["%s: %d things in %s, helps %d goals"]):format(name, r.count, t, r.goals)
end

local FOCUS = { balanced = L["Balanced"], quick = L["Quick things first"], reward = L["Biggest rewards first"], safe = L["Safest first"] }

function AF:WhatIf(arg)
    arg = tostring(arg or ""):lower()
    local AD = E.AdventureDirector
    local AC = E.AdventureChoices
    local n = tonumber(arg:match("^(%d+)%s+first")) or tonumber(arg:match("^first%s+(%d+)"))
    local skip = tonumber(arg:match("^skip%s+(%d+)"))
    local focus = arg:match("^(%a+)$")
    local perDay = tonumber(arg:match("^(%d+)%s*m?i?n?%s*$"))
    if (n or skip) and AD then
        local list, ctx = AD:List(nil, true)
        -- A forecast must never replace the numbered choices in chat.
        local k = n or skip
        if not list[k] then return E:Print(L["No idea with that number: /ag next lists them."]) end
        local minutes = ctx.minutes or ctx.session or 60
        local a = AF.Run(list, minutes)
        local b = AF.Run(AF.Reorder(list, k, skip ~= nil), minutes)
        local label = skip and (L["Without %s"]):format(tostring(list[k].title)) or (L["%s first"]):format(tostring(list[k].title))
        E:Print((L["What if, in your %d minutes:"]):format(minutes))
        AetherGuide.Out("  " .. Side(L["As ranked now"], a))
        AetherGuide.Out("  " .. Side(label, b))
        if AC and AC.Compare then
            local c = AC.Compare({ reward = a.reward, relevance = a.relevance }, { reward = b.reward, relevance = b.relevance })
            if #c.bPros > 0 then AetherGuide.Out("  " .. (L["Better: %s."]):format(table.concat(c.bPros, ", "))) end
            if #c.bCons > 0 then AetherGuide.Out("  " .. (L["Worse: %s."]):format(table.concat(c.bCons, ", "))) end
            if #c.bPros == 0 and #c.bCons == 0 then AetherGuide.Out("  " .. L["About the same either way."]) end
        end
        AetherGuide.Out("  " .. Muted(L["Times are the ideas' own estimates."]))
        return
    end
    if focus and FOCUS[focus] and AD then
        local now = E:GetSetting("directorFocus") or "balanced"
        local list, ctx = AD:List(nil, true)
        local other = {}
        for k, v in pairs(ctx) do other[k] = v end
        other.focus = focus
        -- Weighed again without touching the list you see.
        local copy = {}
        for i, o in ipairs(list) do copy[i] = { o = o, s = (AD.Weigh(o, other)) } end
        table.sort(copy, function(x, y) if x.s ~= y.s then return x.s > y.s end return tostring(x.o.id) < tostring(y.o.id) end)
        E:Print((L["Your top ideas: %s, and %s:"]):format(FOCUS[now] or now, FOCUS[focus]))
        for i = 1, math.min(3, #list) do
            AetherGuide.Out(("  %d. %s  ||  %s"):format(i, tostring(list[i].title), tostring(copy[i] and copy[i].o.title or "-")))
        end
        for _, o in ipairs(list) do AD.Weigh(o, ctx) end
        return
    end
    if perDay and perDay > 0 then
        local dayMinutes = DayMinutes()
        local rows = AF.DaysAt(self:Forecasts(dayMinutes), dayMinutes, perDay)
        if #rows == 0 then return E:Print(L["Not enough to go on yet: set a goal and play a little, then look again."]) end
        E:Print((L["Playing %d minutes a day instead of %d:"]):format(perDay, dayMinutes))
        for _, r in ipairs(rows) do
            AetherGuide.Out(("  %s: %s instead of %s (%s)"):format(tostring(r.name), DaysText(r.later), DaysText(r.now), Sure(r.conf):lower()))
        end
        return
    end
    E:Print(L["Try: /ag simulate if 30 (minutes a day), if 2 first, if skip 2, or if quick (rank by quick, reward or safe)."])
end

do
    local AC = E.AdventureChoices
    if AC and AC.SIMULATE_SUB then AC.SIMULATE_SUB["if"] = function(arg) AF:WhatIf(arg) end end
    local AD = E.AdventureDirector
    AF.MinutesText = AD and AD.MinutesText and function(m) return AD.MinutesText(m, false) end or nil
end
