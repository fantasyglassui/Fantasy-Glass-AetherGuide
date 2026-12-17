-- AetherGuide/RepMastery.lua
-- Reputation mastery (8.2 phase 20): more of /ag reps (RepCenter.lua), on
-- the shared reputation facts (RepFacts.lua) and history (RepHistory.lua).
--   /ag reps lab <faction>            8191 efficiency: each way to earn it, by
--                                     reputation per item, per gold at prices
--                                     you've seen and per hour you were seen to take
--   /ag reps sim <faction> [standing] 8192 when each standing comes, from the
--                                     quests left and the best hand-in
--   /ag reps plan [f1, f2 ...] [trip] 8193 several factions at once: quests that
--                                     count for more than one, ones that hurt another
--   /ag reps conflicts [faction]      8194 quests documented to lower a faction
--   /ag reps repeatables [faction]    8195 the repeatable quests and hand-ins known
--   /ag reps cost <faction> [reward]  8196 what a reward's standing takes
--   /ag reps sources <faction>        8197 quests, hand-ins and kills side by side
--   /ag reps intro <faction>          8198 how a faction starts
--   /ag reps history [faction|on|off|clear]   8199 (RepHistory.lua)
--   /ag reps expedition <faction> [standing]  8200 (RepExpedition.lua)
-- Amounts say where they come from (Verified: you saw it; Estimated: the
-- packs or the reference data). Time is only what you were seen to take.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local RF, RH, RC = E.RepFacts, E.RepHistory, E.RepCenter
if not (RF and RC) then return end

local M = {}
E.RepMastery = M

M.SHOW = 12             -- rows in one list
M.PLAN_MAX = 4          -- factions planned at once
M.HOME = 3              -- factions on the home section

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local NAMES = RF.NAMES
local function SName(s) return L[NAMES[s] or "Neutral"] end

local function Conf(c) return c and E.ConfidenceLabel and E:ConfidenceLabel(c) or nil end
local function WithConf(text, c)
    local w = Conf(c)
    return w and ("%s (%s)"):format(text, w) or text
end

local function ItemName(id) return E.ItemName and E:ItemName(id) or ("#" .. tostring(id)) end
local function Money(c)
    local A = E.Alts
    if A and A.FormatMoney then return A.FormatMoney(c) end
    return tostring(math.floor(c)) .. "c"
end
local function Price(id)
    local AP = E.AuctionPrices
    if not (AP and AP.Price) then return nil end
    local ok, p = pcall(AP.Price, AP, id)
    return ok and tonumber(p) or nil
end
M.Price = Price
local function ZoneName(map)
    local GEN = E.GuideGen
    if GEN and GEN.ZoneName then return GEN.ZoneName(map) end
    return (L["Map %d"]):format(tonumber(map) or 0)
end
local function Hours(h)
    if E.Ago then return E.Ago(h * 3600) end
    return ("%.1fh"):format(h)
end

-- Your standing and goal for a faction found by RF:Find.
local function Targets()
    local d = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.endgame
    return type(d) == "table" and type(d.repTargets) == "table" and d.repTargets or nil
end
function M.Read(hit)
    if hit.f then return RC:Read(hit.f) end
    return E.RepProgress and E.RepProgress.Read and E.RepProgress.Read(hit.fid) or nil
end
function M.Goal(hit)
    if hit.f then return (RC.Goal(hit.f, Targets())) end
    local t = Targets()
    return t and tonumber(t[hit.fid]) or 7
end

-- Items one hand-in takes, and their cost at prices you've seen (nil if any
-- price is missing). Pure but for prices.
function M.HandinCost(items)
    local n, cost = 0, 0
    for _, it in ipairs(items or {}) do
        local per = tonumber(it[2]) or 1
        n = n + per
        local p = Price(it[1])
        if not p then cost = nil elseif cost then cost = cost + p * per end
    end
    return n, cost
end

local function ItemsText(items, times)
    local parts = {}
    for _, it in ipairs(items or {}) do
        local id = it.id or it[1]
        local n = it.n or ((tonumber(it[2]) or 1) * (times or 1))
        parts[#parts + 1] = ("%d %s"):format(n, ItemName(id))
    end
    return table.concat(parts, ", ")
end

local function NoFaction(out)
    out[#out + 1] = L["Which faction? /ag reps lists the ones your guides know; any faction the reference data has works too."]
    return out
end

---------------------------------------------------------------------------
-- 8191 Efficiency laboratory
---------------------------------------------------------------------------
-- Rows for each way to earn a faction: { kind, text, perItem, perGold, perHour, confidence }.
function M:LabRows(hit)
    local rows = {}
    local quests = RF:QuestsFor(hit.fid, hit.name)
    local sum, known, low = 0, 0, 1
    for _, q in ipairs(quests) do
        if q.amount then sum, known = sum + q.amount, known + 1; low = math.min(low, q.confidence or 1) end
    end
    if #quests > 0 then
        local text = (L["One-time quests: %d left, +%d from the %d with an amount"]):format(#quests, sum, known)
        local pace = RH and RH:Pace(hit.name, "quest")
        if pace then text = text .. "; " .. (L["about +%d an hour when you did them (estimated)"]):format(math.floor(pace + 0.5)) end
        rows[#rows + 1] = { kind = "quest", text = WithConf(text, known > 0 and low or nil), perHour = pace, total = sum }
    end
    for _, h in ipairs(RF:RepeatsFor(hit.fid, hit.name)) do
        local text
        local row = { kind = "repeat", confidence = h.confidence }
        if h.gain then
            text = (L["%s: +%d each time"]):format(h.label, h.gain)
            local n, cost = M.HandinCost(h.items)
            if n > 0 then
                row.perItem = h.gain / n
                text = text .. ", " .. (L["%s per hand-in, %.1f reputation an item"]):format(ItemsText(h.items), row.perItem)
                if cost and cost > 0 then
                    row.perGold = h.gain / (cost / 10000)
                    text = text .. ", " .. (L["1000 reputation for about %s at prices you've seen"]):format(Money(cost * 1000 / h.gain))
                end
            end
        else
            text = (L["%s: amount not known yet (hand one in to learn it)"]):format(h.label)
        end
        if h.from then text = text .. " " .. (L["(counts from %s)"]):format(SName(h.from)) end
        if h.upTo then text = text .. " " .. (L["(counts until %s)"]):format(SName(h.upTo)) end
        row.text = WithConf(text, h.confidence)
        row.gain = h.gain
        rows[#rows + 1] = row
    end
    local pace = RH and RH:Pace(hit.name, "other")
    local RM = E.RepMath
    local session = RM and RM.Pace and RM.session and RM.Pace(RM.session[hit.name])
    if pace or session then
        rows[#rows + 1] = { kind = "other", perHour = pace or session, confidence = RF.CONF.observed,
            text = WithConf((L["Kills and other sources: the data has no amounts; you were seen to gain about +%d an hour"]):format(
                math.floor((pace or session) + 0.5)), RF.CONF.observed) }
    end
    -- Best first: an hour rate, then gold, then items, then size.
    table.sort(rows, function(a, b)
        local ka = a.perHour or -1; local kb = b.perHour or -1
        if ka ~= kb then return ka > kb end
        ka, kb = a.perGold or -1, b.perGold or -1
        if ka ~= kb then return ka > kb end
        ka, kb = a.perItem or -1, b.perItem or -1
        if ka ~= kb then return ka > kb end
        return (a.gain or a.total or 0) > (b.gain or b.total or 0)
    end)
    return rows
end

function M:LabLines(hit)
    local out = {}
    if not hit then return NoFaction(out) end
    out[1] = (L["Reputation efficiency for %s, best first:"]):format(hit.name)
    local rows = self:LabRows(hit)
    for i, r in ipairs(rows) do if i <= M.SHOW then out[#out + 1] = r.text end end
    if #rows == 0 then out[#out + 1] = L["No quests, hand-ins or written-down gains for it yet."] end
    out[#out + 1] = L["Time is only what you were seen to take (/ag reps history on writes it down); prices are the auction prices you've seen."]
    return out
end

---------------------------------------------------------------------------
-- 8192 Milestone simulator
---------------------------------------------------------------------------
function M:Simulate(hit, goal)
    local r = M.Read(hit)
    goal = goal or M.Goal(hit)
    local plan = RF:PlanFor(hit.fid, hit.name, r)
    return RF.Simulate(r, goal, plan), r, goal, plan
end

-- One milestone in words.
function M.MilestoneText(m, plan)
    local head = (L["%s:"]):format(SName(m.standing))
    if m.short then
        local text = head .. " " .. (L["%d short of what the quests and hand-ins in the data give"]):format(m.short)
        if m.hours then text = text .. ", " .. (L["about %s more at the pace you were seen to have from other sources (estimated)"]):format(Hours(m.hours)) end
        return text
    end
    local parts = {}
    if m.quests > 0 then parts[#parts + 1] = (L["%d quests"]):format(m.quests) end
    if m.handins > 0 and plan and plan.handin then
        local text = (L["%d hand-ins of %s"]):format(m.handins, plan.handin.label)
        if #m.items > 0 then text = text .. " (" .. ItemsText(m.items) .. ")" end
        if m.days then text = text .. ", " .. (L["one a day, so at least %d days"]):format(m.days) end
        parts[#parts + 1] = text
    end
    if #parts == 0 then return head .. " " .. L["reached already on the way"] end
    return head .. " " .. (L["after %s"]):format(table.concat(parts, L[" and "]))
end

function M:SimLines(hit, goal)
    local out = {}
    if not hit then return NoFaction(out) end
    local sim, r, g, plan = self:Simulate(hit, goal)
    if not r then
        out[1] = (L["%s: you haven't met them yet, so there's nothing to count from. /ag reps intro %s says how they start."]):format(hit.name, hit.name)
        return out
    end
    local from = SName(r.standing) .. (r.current and r.maximum and (" %d/%d"):format(r.current, r.maximum) or "")
    out[1] = (L["%s, from %s to %s:"]):format(hit.name, from, SName(g))
    if not sim then out[#out + 1] = L["Your points in the standing can't be read."]; return out end
    if #sim.milestones == 0 then out[#out + 1] = (L["You're at %s or past it already."]):format(SName(g)); return out end
    -- 9.0 (9231): the caps first, then the estimate.
    for _, l in ipairs(M.CapLines(RF.Caps(plan, r, g))) do out[#out + 1] = l end
    for _, m in ipairs(sim.milestones) do out[#out + 1] = "  " .. M.MilestoneText(m, plan) end
    if sim.blocked == "locked" and plan.handin then
        out[#out + 1] = (L["%s only counts from %s."]):format(plan.handin.label, SName(plan.handin.from))
    end
    out[#out + 1] = L["Quests first (biggest first), then the hand-in that gives the most; amounts as the data or your own hand-ins say."]
    return out
end

-- 9.0 (9231) The caps in words. Pure apart from L.
function M.CapLines(caps)
    local out = {}
    for _, c in ipairs(caps or {}) do
        if c.kind == "standing" and c.label then
            out[#out + 1] = (L["Cap: %s stops counting at %s, so nothing past it comes from it."]):format(c.label, SName(c.standing))
        elseif c.kind == "standing" then
            out[#out + 1] = (L["Cap: %d quests stop counting at %s, so they give nothing past it."]):format(c.n or 1, SName(c.standing))
        elseif c.kind == "daily" then
            out[#out + 1] = (L["Cap: %s is a daily, one a day."]):format(c.label)
        elseif c.kind == "locked" then
            out[#out + 1] = (L["Cap: %s only counts from %s."]):format(c.label, SName(c.standing))
        end
    end
    return out
end

-- 9.0 (9232) The hand-in batches for a faction's goal: whole hand-ins,
-- rounded up, the reputation over the goal and what's assumed.
local function IsHuman()
    local _, race = nil, nil
    if UnitRace then _, race = UnitRace("player") end
    return Plain(race) == "Human"
end

function M:BatchLines(hit, goal)
    local out = {}
    if not hit then return NoFaction(out) end
    local r = M.Read(hit)
    goal = goal or M.Goal(hit)
    out[1] = (L["%s: hand-in batches to %s"]):format(hit.name, SName(goal))
    if not r then out[2] = L["You haven't met them yet, so there's nothing to count from."]; return out end
    local RM = E.RepMath
    local any = false
    for _, h in ipairs(RF:RepeatsFor(hit.fid, hit.name)) do
        if h.kind == "handin" and h.gain then
            any = true
            local stop = math.min(goal, h.upTo or 8)
            local left = RM and RM.Left(r, stop)
            if h.from and r.standing < h.from then
                out[#out + 1] = "  " .. (L["%s: counts only from %s."]):format(h.label, SName(h.from))
            elseif not left or left <= 0 then
                out[#out + 1] = "  " .. (L["%s: nothing left to gain from it."]):format(h.label)
            else
                local get = (C_Item and C_Item.GetItemCount) or GetItemCount
                local b = RM.Batches(left, h.gain, h.items, get and function(id)
                    local ok, n = pcall(get, id, false)
                    return ok and Plain(n) or nil
                end or nil)
                local line = (L["%s: %d hand-ins for %d reputation, %d over what's needed"]):format(h.label, b.batches, left, b.excess)
                for _, it in ipairs(b.items) do
                    line = line .. "; " .. (L["%d %s"]):format(it.need, ItemName(it.id))
                    if it.have then line = line .. " " .. (L["(you carry %d)"]):format(it.have) end
                end
                if b.carried and b.carried > 0 then line = line .. "; " .. (L["%d hand-ins in your bags now"]):format(b.carried) end
                out[#out + 1] = "  " .. line
                local src = h.learned and L["what you got last time"] or (IsHuman() and L["the pack's amount with the Human bonus"] or L["the pack's amount"])
                out[#out + 1] = "    " .. (L["Assumes +%d each (%s), every one counting in full until %s."]):format(h.gain, src, SName(stop))
            end
        end
    end
    if not any then out[#out + 1] = L["No hand-in with a known amount for it."] end
    return out
end

-- 9.0 (9233) Who can do what for a faction: each activity's documented
-- restrictions and what isn't known.
function M:EligibleLines(hit)
    local out = {}
    if not hit then return NoFaction(out) end
    local r = M.Read(hit)
    local ctx = { side = RF.Side(), level = math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0), r = r, fid = hit.fid }
    out[1] = (L["What you can do for %s, and why not:"]):format(hit.name)
    local n = 0
    local function Show(label, act)
        n = n + 1
        if n > M.SHOW * 2 then return end
        local e = RF.Eligibility(act, ctx)
        local head = e.state == "ok" and L["you can"] or e.state == "capped" and L["no more from it"]
            or e.state == "blocked" and L["not yet"] or L["not known"]
        local why = {}
        for _, t in ipairs(e.reasons) do why[#why + 1] = t end
        for _, t in ipairs(e.missing) do why[#why + 1] = t end
        out[#out + 1] = "  " .. ("%s: %s%s"):format(label, head, #why > 0 and (" - " .. table.concat(why, "; ")) or "")
    end
    for _, q in ipairs(RF:QuestsFor(hit.fid, hit.name)) do
        Show(q.label, { rec = q.rec or RF.Record(q.q), from = q.from, upTo = q.upTo })
    end
    for _, h in ipairs(RF:RepeatsFor(hit.fid, hit.name)) do
        Show(h.label, { rec = h.rec or (h.q and RF.Record(h.q)) or nil, from = h.from, upTo = h.upTo })
    end
    if n == 0 then out[#out + 1] = L["No activity for it in what you have loaded."] end
    if not r then out[#out + 1] = L["You haven't met them, so the game shows no standing to check against."] end
    return out
end

---------------------------------------------------------------------------
-- 8193 Multi-faction planner
---------------------------------------------------------------------------
-- Factions to plan by default: those you set a goal for, else the closest open goals.
function M:DefaultHits()
    local out = {}
    for _, st in ipairs(RC:States()) do
        if #out >= M.PLAN_MAX then break end
        if st.set and st.left and st.left > 0 then out[#out + 1] = { fid = st.f.id, f = st.f, name = st.name } end
    end
    if #out == 0 then
        for _, st in ipairs(RC:States()) do
            if #out >= 3 then break end
            if st.left and st.left > 0 then out[#out + 1] = { fid = st.f.id, f = st.f, name = st.name } end
        end
    end
    return out
end

-- Quests across the factions: { shared = { { q, label, helps = { name = n } } },
-- hurts = { { q, label, name, amount } }, per = { [name] = { n, sum } } }.
function M:Combine(hits)
    local by, order = {}, {}
    local chosen = {}
    for _, h in ipairs(hits) do chosen[h.name] = true end
    local per = {}
    for _, h in ipairs(hits) do
        per[h.name] = { n = 0, sum = 0 }
        for _, q in ipairs(RF:QuestsFor(h.fid, h.name)) do
            local e = by[q.q]
            if not e then e = { q = q.q, label = q.label, helps = {}, n = 0 }; by[q.q] = e; order[#order + 1] = e end
            if not e.helps[h.name] then e.n = e.n + 1 end
            e.helps[h.name] = q.amount or 0
            per[h.name].n = per[h.name].n + 1
            per[h.name].sum = per[h.name].sum + (q.amount or 0)
        end
    end
    local shared, hurts = {}, {}
    for _, e in ipairs(order) do
        if e.n >= 2 then shared[#shared + 1] = e end
        for _, x in ipairs(RF.Effects(e.q)) do
            if x.amount < 0 and chosen[x.name] then hurts[#hurts + 1] = { q = e.q, label = e.label, name = x.name, amount = x.amount } end
        end
    end
    table.sort(shared, function(a, b) if a.n ~= b.n then return a.n > b.n end; return a.q < b.q end)
    table.sort(hurts, function(a, b) if a.amount ~= b.amount then return a.amount < b.amount end; return a.q < b.q end)
    return { shared = shared, hurts = hurts, per = per }
end

-- Every faction's route stops together, the quickest order from here.
function M:PlanRoute(hits)
    local stops, at = {}, {}
    for _, h in ipairs(hits) do
        if h.f then
            for _, s in ipairs(RC:RouteStops(RC:State(h.f))) do
                local key = ("%d:%.0f:%.0f"):format(s.map, s.x * 200, s.y * 200)
                if not at[key] then at[key] = true; stops[#stops + 1] = s end
            end
        end
    end
    local T = E.Travel
    local pts = { [0] = T and T.PlayerWorld and T:PlayerWorld() or nil }
    for i, s in ipairs(stops) do pts[i] = T and T.ToWorld and T.ToWorld(s.map, s.x, s.y) or nil end
    local IT = E.Itinerary
    local order
    if IT and IT.Order then order = IT.Order(#stops, function(i, j) return RC.Seconds(pts[i], pts[j]) or 1e6 end)
    else order = {}; for i = 1, #stops do order[i] = i end end
    local out = {}
    for _, i in ipairs(order) do if #out < RC.ROUTE_MAX then out[#out + 1] = stops[i] end end
    return out
end

function M:PlanLines(hits)
    local out = {}
    if #hits == 0 then
        out[1] = L["No faction to plan: set goals with /ag reps goal, or name them: /ag reps plan Stormwind, Ironforge."]
        return out
    end
    local names = {}
    for _, h in ipairs(hits) do names[#names + 1] = h.name end
    out[1] = (L["Planning %s together:"]):format(table.concat(names, ", "))
    local c = self:Combine(hits)
    if #c.shared > 0 then
        out[#out + 1] = L["Quests that count for more than one of them (do these first):"]
        for i, e in ipairs(c.shared) do
            if i > M.SHOW then break end
            local parts = {}
            for _, n in ipairs(names) do if e.helps[n] then parts[#parts + 1] = e.helps[n] > 0 and ("%s +%d"):format(n, e.helps[n]) or n end end
            out[#out + 1] = "  " .. e.label .. ": " .. table.concat(parts, ", ")
        end
    end
    if #c.hurts > 0 then
        out[#out + 1] = L["Quests that lower another of them (documented):"]
        for i, e in ipairs(c.hurts) do
            if i > M.SHOW then break end
            out[#out + 1] = "  " .. (L["%s: %s %d"]):format(e.label, e.name, e.amount)
        end
    end
    for _, h in ipairs(hits) do
        local p = c.per[h.name]
        local line = (L["%s: %d quests left, +%d"]):format(h.name, p.n, p.sum)
        local sim, _, _, plan = self:Simulate(h)
        local first = sim and sim.milestones[1]
        if first then line = line .. "; " .. M.MilestoneText(first, plan) end
        out[#out + 1] = line
    end
    out[#out + 1] = L["/ag reps plan trip puts the stops of all of them on your trip, in one order."]
    return out
end

---------------------------------------------------------------------------
-- 8194 Conflict advisor
---------------------------------------------------------------------------
-- Quests that raise a faction but lower another: { { q, label, amount, losses = { { name, amount } } } }.
function M:RaisesButLowers(hit)
    local out = {}
    local t = RF:Index()[hit.fid]
    for _, g in ipairs(t and t.gains or {}) do
        local losses = {}
        for _, x in ipairs(RF.Effects(g.q)) do if x.amount < 0 then losses[#losses + 1] = { name = x.name, amount = x.amount } end end
        if #losses > 0 then out[#out + 1] = { q = g.q, label = RC.QName(g.q), amount = RF.Adjust(g.amount), losses = losses } end
    end
    return out
end

function M:ConflictLines(hit)
    local out = {}
    if hit then
        out[1] = (L["Opposing effects for %s:"]):format(hit.name)
        local lower = RF:Conflicts(hit.fid)[1]
        if lower and #lower.quests > 0 then
            out[#out + 1] = (L["%d quests lower it:"]):format(#lower.quests)
            for i, e in ipairs(lower.quests) do
                if i > M.SHOW then break end
                local gains = {}
                for _, g in ipairs(e.gains or {}) do gains[#gains + 1] = ("%s +%d"):format(g.name, g.amount) end
                local line = ("  %s: %d"):format(RC.QName(e.q), e.amount)
                if #gains > 0 then line = line .. " " .. (L["(raises %s)"]):format(table.concat(gains, ", ")) end
                out[#out + 1] = WithConf(line, RF.CONF[e.source])
            end
        end
        local raise = self:RaisesButLowers(hit)
        if #raise > 0 then
            out[#out + 1] = (L["%d of its quests lower another faction:"]):format(#raise)
            for i, e in ipairs(raise) do
                if i > M.SHOW then break end
                local ls = {}
                for _, l in ipairs(e.losses) do ls[#ls + 1] = ("%s %d"):format(l.name, l.amount) end
                out[#out + 1] = ("  %s: +%d, %s"):format(e.label, e.amount, table.concat(ls, ", "))
            end
        end
        if #out == 1 then out[#out + 1] = L["No opposing effects documented or seen for it."] end
        return out
    end
    out[1] = L["Factions that quests are documented to lower:"]
    for i, c in ipairs(RF:Conflicts()) do
        if i > M.SHOW then break end
        local worst = c.quests[1] and c.quests[1].amount or 0
        out[#out + 1] = "  " .. (L["%s: %d quests (worst %d)"]):format(c.name, #c.quests, worst)
    end
    if #out == 1 then out[#out + 1] = L["None in the data you have loaded (the reference data loads with /ag reps conflicts)."] end
    local ahead = RF:AheadLosses(400)
    if #ahead > 0 then
        local sums, order = {}, {}
        for _, a in ipairs(ahead) do
            if not sums[a.name] then sums[a.name] = 0; order[#order + 1] = a.name end
            sums[a.name] = sums[a.name] + a.amount
        end
        local parts = {}
        for _, n in ipairs(order) do parts[#parts + 1] = ("%s %d"):format(n, sums[n]) end
        out[#out + 1] = (L["Your route ahead lowers: %s."]):format(table.concat(parts, ", "))
    end
    out[#out + 1] = L["/ag reps conflicts <faction> shows the quests."]
    return out
end

---------------------------------------------------------------------------
-- 8195 Repeatable quest directory
---------------------------------------------------------------------------
local function Where(h)
    local s = h.step
    if s and s.zoneMapId then return (L["%s (%.0f, %.0f), in %s"]):format(ZoneName(s.zoneMapId), s.x or 0, s.y or 0, h.guide and h.guide.title or "?") end
    local g = h.rec and h.rec.g
    if type(g) == "table" then return (L["giver in %s (%.0f, %.0f)"]):format(ZoneName(g[1]), g[2] or 0, g[3] or 0) end
    return nil
end

function M:RepeatLines(hit)
    local out = {}
    if hit then
        out[1] = (L["Repeatable reputation for %s:"]):format(hit.name)
        for i, h in ipairs(RF:RepeatsFor(hit.fid, hit.name)) do
            if i > M.SHOW * 2 then break end
            local line = h.gain and (L["%s: +%d"]):format(h.label, h.gain) or (L["%s: amount not known yet"]):format(h.label)
            if h.items and #h.items > 0 then line = line .. ", " .. (L["takes %s"]):format(ItemsText(h.items)) end
            if h.from then line = line .. ", " .. (L["from %s"]):format(SName(h.from)) end
            if h.upTo then line = line .. ", " .. (L["until %s"]):format(SName(h.upTo)) end
            local w = Where(h)
            if w then line = line .. " - " .. w end
            out[#out + 1] = WithConf("  " .. line, h.confidence)
        end
        if #out == 1 then out[#out + 1] = L["No repeatable quest or hand-in known for it."] end
        return out
    end
    out[1] = L["Repeatable reputation, by faction:"]
    local rows = {}
    for _, fid in ipairs(RF.KnownFactions()) do
        local name = RF.FactionName(fid)
        local list = RF:RepeatsFor(fid, name)
        if #list > 0 then
            local best
            for _, h in ipairs(list) do if h.gain and (not best or h.gain > best.gain) then best = h end end
            rows[#rows + 1] = { name = name, n = #list, best = best }
        end
    end
    table.sort(rows, function(a, b) if a.n ~= b.n then return a.n > b.n end; return a.name < b.name end)
    for i, r in ipairs(rows) do
        if i > M.SHOW * 2 then break end
        local line = (L["%s: %d"]):format(r.name, r.n)
        if r.best then line = line .. ", " .. (L["best %s +%d"]):format(r.best.label, r.best.gain) end
        out[#out + 1] = "  " .. line
    end
    if #rows == 0 then out[#out + 1] = L["None known in what you have loaded."] end
    out[#out + 1] = L["/ag reps repeatables <faction> lists them with where to go."]
    return out
end

---------------------------------------------------------------------------
-- 8196 Reward cost planner
---------------------------------------------------------------------------
function M:CostLines(hit, want)
    local out = {}
    if not hit then return NoFaction(out) end
    if not hit.f then
        out[1] = (L["%s: no rewards in the packs you have."]):format(hit.name)
        return out
    end
    local st = RC:State(hit.f)
    local r = st.r
    out[1] = (L["What %s's rewards take:"]):format(hit.name)
    want = want and want:lower():match("^%s*(.-)%s*$") or ""
    local any = false
    for _, grp in ipairs(RC.Rewards(st, true)) do
        local text = table.concat(grp.lines, "; ")
        if want == "" or text:lower():find(want, 1, true) then
            any = true
            if not grp.standing then
                out[#out + 1] = "  " .. (L["%s: the standing it needs isn't in the data"]):format(text)
            elseif r and grp.standing <= r.standing then
                out[#out + 1] = "  " .. (L["%s (%s): you can get it now"]):format(text, SName(grp.standing))
            elseif not r then
                out[#out + 1] = "  " .. (L["%s (%s): you haven't met them yet"]):format(text, SName(grp.standing))
            else
                local left = RC.Left(r, grp.standing) or 0
                local plan = RF:PlanFor(hit.fid, hit.name, r)
                local sim = RF.Simulate(r, grp.standing, plan)
                local last = sim and sim.milestones[#sim.milestones]
                local line = (L["%s (%s): %d to go"]):format(text, SName(grp.standing), left)
                if last then line = line .. "; " .. M.MilestoneText(last, plan):gsub("^[^:]*:%s*", "") end
                if last and last.handins > 0 and plan.handin then
                    local _, cost = M.HandinCost(plan.handin.items)
                    if cost and cost > 0 then line = line .. "; " .. (L["about %s at prices you've seen"]):format(Money(cost * last.handins)) end
                end
                out[#out + 1] = "  " .. line
            end
        end
    end
    if not any then out[#out + 1] = want ~= "" and L["No reward by that name in the packs you have."] or L["No rewards for it in the packs you have."] end
    out[#out + 1] = L["The vendor's own price is in the step's note where the pack has it."]
    return out
end

---------------------------------------------------------------------------
-- 8197 Source comparison
---------------------------------------------------------------------------
function M:SourceLines(hit)
    local out = {}
    if not hit then return NoFaction(out) end
    out[1] = (L["Where %s reputation comes from:"]):format(hit.name)
    local r = M.Read(hit)
    local goal = M.Goal(hit)
    local left = r and RC.Left(r, goal)
    local quests = RF:QuestsFor(hit.fid, hit.name)
    local sum, unknown = 0, 0
    for _, q in ipairs(quests) do if q.amount then sum = sum + q.amount else unknown = unknown + 1 end end
    local line = (L["Quests: %d left give +%d"]):format(#quests, sum)
    if unknown > 0 then line = line .. " " .. (L["(%d with no amount in the data)"]):format(unknown) end
    if left and left > 0 then line = line .. ", " .. (L["%d%% of what's left to %s"]):format(math.min(100, math.floor(sum / left * 100 + 0.5)), SName(goal)) end
    out[#out + 1] = line
    local reps = RF:RepeatsFor(hit.fid, hit.name)
    local best = RF.BestRepeat(reps, r and r.standing)
    if #reps > 0 then
        line = (L["Turn-ins and repeatable quests: %d"]):format(#reps)
        if best then line = line .. ", " .. (L["best %s +%d"]):format(best.label, best.gain) end
        if best and left and left > 0 then line = line .. ", " .. (L["%d of those to %s"]):format(math.ceil(left / best.gain), SName(goal)) end
        out[#out + 1] = line
    else
        out[#out + 1] = L["Turn-ins and repeatable quests: none known."]
    end
    local pace = RH and RH:Pace(hit.name, "other")
    if pace then
        out[#out + 1] = WithConf((L["Kills and other sources: about +%d an hour, from what you were seen to gain"]):format(math.floor(pace + 0.5)), RF.CONF.observed)
    else
        out[#out + 1] = L["Kills and other sources: the data has no amounts, and none written down yet (/ag reps history on)."]
    end
    local s = type(AetherGuideDB) == "table" and AetherGuideDB.repHistory
    if RH and type(s) == "table" then
        local t = RH.Totals(s, hit.name)
        if t.n > 0 then
            out[#out + 1] = (L["Written down on your characters: quests +%d, repeatable +%d, other +%d."]):format(t.quest, t["repeat"], t.other)
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8198 Faction introductions
---------------------------------------------------------------------------
function M:IntroLines(hit)
    local out = {}
    if not hit then return NoFaction(out) end
    local intro = RF:Intro(hit.fid)
    out[1] = (L["How %s starts:"]):format(hit.name)
    if intro.met then out[#out + 1] = (L["You've met them: %s."]):format(SName(intro.met.standing)) end
    for _, p in ipairs(intro.pack) do out[#out + 1] = "  " .. tostring(p.step.note) end
    if #intro.first > 0 then
        out[#out + 1] = L["The first quests that give its reputation:"]
        for _, q in ipairs(intro.first) do
            local line = q.level and (L["Level %d: %s"]):format(q.level, q.label) or q.label
            if q.amount then line = line .. (", +%d"):format(q.amount) end
            if q.giver then line = line .. ", " .. (L["giver in %s (%.0f, %.0f)"]):format(ZoneName(q.giver.map), q.giver.x or 0, q.giver.y or 0) end
            if q.placed then line = line .. " - " .. L["a loaded guide has it"] end
            out[#out + 1] = WithConf("  " .. line, RF.CONF.documented)
        end
        if intro.total > #intro.first then out[#out + 1] = (L["%d more quests give its reputation (/ag reps sources)."]):format(intro.total - #intro.first) end
    end
    local st = {}
    for s in pairs(intro.unlocks) do st[#st + 1] = s end
    table.sort(st)
    for _, s in ipairs(st) do out[#out + 1] = (L["At %s: %d quests open up."]):format(SName(s), intro.unlocks[s]) end
    if #out == 1 then out[#out + 1] = L["The data doesn't say how this faction starts."] end
    out[#out + 1] = (L["/ag reps expedition %s makes a guide for it."]):format(hit.name)
    return out
end

---------------------------------------------------------------------------
-- The command, the pages and the home
---------------------------------------------------------------------------
-- "<faction> [standing]" -> hit, standing.
function M.ParseFactionStanding(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    local name, last = text:match("^(.-)%s+(%S+)$")
    local n = last and RC.StandingFrom(last)
    if n and name ~= "" then
        local hit = RF:Find(name)
        if hit then return hit, n end
    end
    return RF:Find(text), nil
end

M.WORDS = { lab = true, sim = true, plan = true, conflicts = true, repeatables = true, cost = true, sources = true,
    intro = true, history = true, expedition = true, help = true, batch = true, eligible = true }

-- The lines for a word and its argument.
function M:Lines(word, arg)
    arg = tostring(arg or "")
    local data = RF.Data(true)
    if data then RF.Forget() end
    if word == "lab" then return self:LabLines(RF:Find(arg))
    elseif word == "sim" then
        local hit, n = M.ParseFactionStanding(arg)
        return self:SimLines(hit, n)
    elseif word == "plan" then
        local hits = {}
        for part in arg:gmatch("[^,]+") do
            local hit = RF:Find(part)
            if hit and #hits < M.PLAN_MAX then hits[#hits + 1] = hit end
        end
        if #hits == 0 then hits = self:DefaultHits() end
        return self:PlanLines(hits), hits
    elseif word == "conflicts" then return self:ConflictLines(arg:match("%S") and RF:Find(arg) or nil)
    elseif word == "repeatables" then return self:RepeatLines(arg:match("%S") and RF:Find(arg) or nil)
    elseif word == "cost" then
        local hit = RF:Find(arg)
        local rest = ""
        if not hit then
            -- "<faction> <reward words>": the longest start that names a faction.
            local words = {}
            for w in arg:gmatch("%S+") do words[#words + 1] = w end
            for n = #words - 1, 1, -1 do
                hit = RF:Find(table.concat(words, " ", 1, n))
                if hit then rest = table.concat(words, " ", n + 1); break end
            end
        end
        return self:CostLines(hit, rest)
    elseif word == "sources" then return self:SourceLines(RF:Find(arg))
    elseif word == "batch" then
        local hit, n = M.ParseFactionStanding(arg)
        return self:BatchLines(hit, n)
    elseif word == "eligible" then return self:EligibleLines(RF:Find(arg))
    elseif word == "intro" then return self:IntroLines(RF:Find(arg))
    elseif word == "history" then
        local hit = arg:match("%S") and RF:Find(arg)
        return RH and RH:Lines(hit and hit.name or nil) or { L["The reputation history isn't loaded."] }
    end
    return M.HelpLines()
end

function M.HelpLines()
    return { L["More reputation tools:"],
        "  " .. L["/ag reps lab <faction>: each way to earn it, best first"],
        "  " .. L["/ag reps sim <faction> [standing]: when each standing comes"],
        "  " .. L["/ag reps plan [faction, faction] [trip]: several factions at once"],
        "  " .. L["/ag reps conflicts [faction]: quests that lower a faction"],
        "  " .. L["/ag reps repeatables [faction]: repeatable quests and hand-ins"],
        "  " .. L["/ag reps cost <faction> [reward]: what a reward's standing takes"],
        "  " .. L["/ag reps sources <faction>: quests, hand-ins and kills side by side"],
        "  " .. L["/ag reps intro <faction>: how a faction starts"],
        "  " .. L["/ag reps history [faction, on, off or clear]: your standings over time"],
        "  " .. L["/ag reps expedition <faction> [standing]: a guide in stages, as a draft"],
        "  " .. L["/ag reps batch <faction> [standing]: whole hand-ins to a standing and what goes over"],
        "  " .. L["/ag reps eligible <faction>: what you can do for it, and why not"] }
end

local function Open(page)
    local A = E.Adaptive
    if A and A.Open and E.Panels then
        local ok = pcall(A.Open, A, page)
        if ok then return true end
    end
    return false
end

local function Print(lines)
    for i, l in ipairs(lines) do if i == 1 then Say(l) else AetherGuide.Out("  " .. l) end end
end
M.Print = Print

function M:Command(word, arg)
    arg = tostring(arg or "")
    if word == "history" then
        local w = arg:lower():match("^%s*(%S*)")
        if w == "on" or w == "off" then
            E:SetSetting("repHistoryRecord", w == "on")
            if w == "on" and RH then RH:Snapshot(true) end
            return Say(w == "on" and L["Reputation history on: kept on this computer only."] or L["Reputation history off. What's written down stays until you clear it."])
        elseif w == "clear" then
            if type(AetherGuideDB) == "table" then AetherGuideDB.repHistory = nil end
            return Say(L["Reputation history forgotten."])
        end
    elseif word == "expedition" then
        local GEN = E.GuideGen
        if not (GEN and GEN.Generate) then return Say(L["The guide generator isn't loaded."]) end
        return GEN:Generate("expedition " .. arg)
    elseif word == "plan" and arg:lower():match("trip%s*$") then
        local lines, hits = self:Lines("plan", (arg:gsub("%s*[Tt][Rr][Ii][Pp]%s*$", "")))
        Print(lines)
        local route = self:PlanRoute(hits or {})
        if #route == 0 then return Say(L["None of these has stops the guides place on the map."]) end
        return Say((L["%d stops added to your trip. /ag trip go starts it."]):format(RC:ToTrip(route)))
    end
    if word ~= "help" and Open("repx:" .. word .. ":" .. arg) then return end
    Print((self:Lines(word, arg)))
end

-- /ag reps <word> for the new words; everything else as before.
if RC.Slash and not RC.masteryWrapped then
    RC.masteryWrapped = true
    local base = RC.Slash
    function RC:Slash(rest)
        local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
        word = (word or ""):lower()
        if word == "repeat" or word == "daily" or word == "dailies" then word = "repeatables" end
        if word == "conflict" then word = "conflicts" end
        if word == "simulate" then word = "sim" end
        if M.WORDS[word] then return M:Command(word, arg) end
        return base(self, rest)
    end
end
if E.slashCommands and E.slashCommands.reps then
    E.slashCommands.reps.help = L["reputation: standings, goals, routes and rewards; lab, sim, plan, conflicts, repeatables, cost, sources, intro, history and expedition (/ag reps help)"]
end

-- Pages: "repx:<word>:<faction>".
E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.repx = function(page, rows, open)
    local word, arg = page:match("^repx:([^:]*):?(.*)$")
    rows[#rows + 1] = { text = L["‹ Reputation"], onClick = function() open("reputation") end }
    for _, line in ipairs((M:Lines(word or "", arg or ""))) do rows[#rows + 1] = { text = line } end
end

local function Rows(rows, open, name)
    local q = name and (":" .. name) or ":"
    local list = name and {
        { L["Efficiency: each way to earn it"], "lab" }, { L["When each standing comes"], "sim" }, { L["How it starts"], "intro" },
        { L["Rewards and what they take"], "cost" }, { L["Quests, hand-ins and kills side by side"], "sources" },
        { L["Opposing effects"], "conflicts" }, { L["Repeatable quests and hand-ins"], "repeatables" },
        { L["Hand-in batches to your goal"], "batch" }, { L["What you can do for it, and why not"], "eligible" } }
        or { { L["Plan several factions together"], "plan" }, { L["Quests that lower a faction"], "conflicts" },
            { L["Repeatable quests and hand-ins"], "repeatables" }, { L["Your reputation history"], "history" } }
    for _, it in ipairs(list) do
        local w = it[2]
        rows[#rows + 1] = { text = it[1], onClick = function() open("repx:" .. w .. q) end }
    end
end

local basePage = E.ActivityPages.reputation
if basePage and not M.pageWrapped then
    M.pageWrapped = true
    E.ActivityPages.reputation = function(page, rows, open)
        basePage(page, rows, open)
        Rows(rows, open, nil)
    end
end
local baseFaction = E.ActivityPages.repfaction
if baseFaction and not M.factionWrapped then
    M.factionWrapped = true
    E.ActivityPages.repfaction = function(page, rows, open)
        baseFaction(page, rows, open)
        local key = page:match("^repfaction:(.+)$")
        local f = key and (RC:Factions()[tonumber(key)] or RC:Factions()[key])
        if f then Rows(rows, open, RC:Name(f, RC:Read(f))) end
    end
end

-- Home (order 88): your set goals with the next standing's milestone, and a
-- warning when the route ahead lowers one of them.
function M.HomeItems()
    local out = {}
    local goals = {}
    for _, st in ipairs(RC:States()) do
        if st.set and st.left and st.left > 0 then
            goals[st.name] = true
            if #out < M.HOME then
                local hit = { fid = st.f.id, f = st.f, name = st.name }
                local sim, _, _, plan = M:Simulate(hit)
                local first = sim and sim.milestones[1]
                local text = first and M.MilestoneText(first, plan) or RC.HeadLine(st)
                out[#out + 1] = { icon = "Interface\\Icons\\INV_Misc_Note_02", text = ("%s - %s"):format(st.name, text),
                    tip = function() return st.name, { RC.HeadLine(st), L["Click for when each standing comes."] } end,
                    click = function() if not Open("repx:sim:" .. st.name) then Print((M:SimLines(hit))) end end }
            end
        end
    end
    if next(goals) then
        local hurt = {}
        for _, a in ipairs(RF:AheadLosses(150)) do if goals[a.name] then hurt[a.name] = (hurt[a.name] or 0) + a.amount end end
        for name, n in pairs(hurt) do
            out[#out + 1] = { icon = "Interface\\Icons\\Ability_Warrior_Disarm", text = (L["Your route ahead lowers %s (%d)"]):format(name, n),
                tip = function() return name, { L["Some hand-ins ahead are documented to lower a faction you have a goal for."] } end,
                click = function() if not Open("repx:conflicts:" .. name) then Print((M:ConflictLines(RF:Find(name)))) end end }
            break
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "reputationPlan", order = 88, head = L["Reputation plan"], items = M.HomeItems })
end

-- Universal search: repeatable reputation quests by name.
if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("repeatable", {
        search = function(query, limit)
            local out = {}
            query = tostring(query or ""):lower()
            for fid, t in pairs(RF:Index()) do
                for _, g in ipairs(t.repeats) do
                    local title = RC.QName(g.q)
                    if title:lower():find(query, 1, true) then
                        local name = RF.FactionName(fid)
                        out[#out + 1] = { id = g.q, title = title, detail = ("%s +%d"):format(name, RF.Adjust(g.amount)),
                            command = "/ag reps repeatables " .. name }
                        if #out >= (limit or 20) then return out end
                    end
                end
            end
            return out
        end,
        inspect = function(q)
            local out = {}
            for _, x in ipairs(RF.Effects(q)) do out[#out + 1] = WithConf(("%s %+d"):format(x.name, x.amount), x.confidence) end
            return #out > 0 and out or nil
        end,
    })
end
