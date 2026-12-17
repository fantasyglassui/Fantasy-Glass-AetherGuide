-- AetherGuide/RepFacts.lua
-- Reputation mastery (8.2 phase 20), the shared part: what is known about
-- the reputation each quest gives or takes, kept apart by where it comes from.
--   * learned: what the game told you when you handed it in (QuestLearn.lua);
--     Verified.
--   * pack: the reputation packs' amounts (repQuests, repTurnins; the data
--     /ag reps already uses); Estimated.
--   * documented: the quest facts reference data (AetherGuide_QuestFacts,
--     questRep, from QuestieDB): every quest's reputation, the losses it
--     documents (an opposing effect), whether it can be repeated, the
--     standing it needs and where its giver stands; Estimated.
-- On top of that: the simulator (8192, pure), the efficiency rows (8191),
-- the source comparison (8197), the conflicts (8194), the repeatable quest
-- directory (8195) and the faction introductions (8198). The commands and
-- pages are in RepMastery.lua. Nothing here is invented: an amount no source
-- has is said to be unknown, and time is only ever what you were seen to take.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RF = {}
E.RepFacts = RF

RF.NAMES = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
RF.WIDTH = { 36000, 3000, 3000, 3000, 6000, 12000, 21000, 1000 }
RF.CONF = { learned = 0.9, pack = 0.7, documented = 0.6, observed = 0.5 }
RF.SIM_MAX = 100000      -- hand-ins the simulator counts before it gives up
RF.INTRO_SHOW = 5        -- first quests an introduction names

local function Plain(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- The documented data (loaded on demand, never in combat)
---------------------------------------------------------------------------
-- questRep from the quest facts module, or nil. load = true loads the module.
function RF.Data(load)
    local d = E.QuestFactsData
    if d and d.questRep then return d.questRep end
    if not load or (InCombatLockdown and InCombatLockdown()) then return nil end
    local QM = E.QuestMastery
    if QM and QM.Data then pcall(QM.Data, true) end
    d = E.QuestFactsData
    if not (d and d.questRep) then
        local R = E.ReferenceWorld
        if R and R.Load then pcall(R.Load, R, "AetherGuide_QuestFacts") end
        d = E.QuestFactsData
    end
    return d and d.questRep or nil
end

local function Side()
    local s = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    return s == "Alliance" and "A" or (s == "Horde" and "H") or nil
end
RF.Side = Side

-- Does a documented record fit your side? Pure on side.
function RF.SideFits(rec, side)
    return not (rec and rec.sd and side and rec.sd ~= side)
end

local function IsHuman()
    local _, race = nil, nil
    if UnitRace then _, race = UnitRace("player") end
    return Plain(race) == "Human"
end

-- A documented gain as you'd get it (Humans get 10% more, as RepMath does). Pure but for race.
function RF.Adjust(amount)
    amount = tonumber(amount)
    if amount and amount > 0 and IsHuman() then return math.floor(amount * 1.1) end
    return amount
end

-- Pairs { fid, amount, fid, amount } -> { { fid, amount } }. Pure.
function RF.Pairs(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list - 1, 2 do
        local f, n = tonumber(list[i]), tonumber(list[i + 1])
        if f and n and n ~= 0 then out[#out + 1] = { f, n } end
    end
    return out
end

---------------------------------------------------------------------------
-- Faction names and finding a faction
---------------------------------------------------------------------------
local names = {}
function RF.FactionName(fid)
    fid = tonumber(fid)
    if not fid then return "?" end
    if names[fid] then return names[fid] end
    local RC = E.RepCenter
    local f = RC and RC.Factions and RC:Factions()[fid]
    local r = E.RepProgress and E.RepProgress.Read and E.RepProgress.Read(fid)
    local name = (r and r.name) or (f and f.name)
    if not name and GetFactionInfoByID then
        local ok, n = pcall(GetFactionInfoByID, fid)
        n = ok and Plain(n) or nil
        if type(n) == "string" and n ~= "" then name = n end
    end
    if name then names[fid] = name; return name end
    return (L["faction #%d"]):format(fid)
end
function RF.ForgetNames() names = {} end

-- Every faction id the documented data and the packs know.
function RF.KnownFactions()
    local out, seen = {}, {}
    local function Add(fid) fid = tonumber(fid); if fid and not seen[fid] then seen[fid] = true; out[#out + 1] = fid end end
    for fid in pairs(RF:Index()) do Add(fid) end
    local RC = E.RepCenter
    for _, f in pairs(RC and RC.Factions and RC:Factions() or {}) do Add(f.id) end
    table.sort(out)
    return out
end

-- A faction from what you type: { fid, f (the /ag reps catalog entry or nil), name }, or nil.
function RF:Find(text)
    text = tostring(text or ""):lower():match("^%s*(.-)%s*$")
    if text == "" then return nil end
    local RC = E.RepCenter
    local f = RC and RC.Find and RC:Find(text)
    if f then return { fid = f.id, f = f, name = RC:Name(f, RC:Read(f)) } end
    local id = tonumber(text)
    local best, bestScore
    for _, fid in ipairs(RF.KnownFactions()) do
        local name = RF.FactionName(fid)
        local low = name:lower()
        local score = (id == fid and 4) or (low == text and 3) or (low:sub(1, #text) == text and 2) or (low:find(text, 1, true) and 1) or 0
        if score > 0 and (not bestScore or score > bestScore) then best, bestScore = { fid = fid, name = name }, score end
    end
    if best and RC and RC.Factions then best.f = RC:Factions()[best.fid] end
    return best
end

---------------------------------------------------------------------------
-- The index: documented quests by faction
---------------------------------------------------------------------------
-- { [fid] = { gains = { { q, amount, rec } }, losses = { ... }, repeats = { ... },
-- unlocks = { { q, standing, rec } } } }. Pure on data and side.
function RF.BuildIndex(data, side)
    local out = {}
    local function F(fid)
        local t = out[fid]
        if not t then t = { gains = {}, losses = {}, repeats = {}, unlocks = {} }; out[fid] = t end
        return t
    end
    local ids = {}
    for q in pairs(data or {}) do ids[#ids + 1] = q end
    table.sort(ids)
    for _, q in ipairs(ids) do
        local rec = data[q]
        if type(rec) == "table" and RF.SideFits(rec, side) then
            for _, p in ipairs(RF.Pairs(rec.r)) do
                local t = F(p[1])
                local e = { q = q, amount = p[2], rec = rec }
                if p[2] < 0 then t.losses[#t.losses + 1] = e
                else
                    t.gains[#t.gains + 1] = e
                    if rec.p then t.repeats[#t.repeats + 1] = e end
                end
            end
            if type(rec.mn) == "table" and tonumber(rec.mn[1]) and tonumber(rec.mn[2]) and tonumber(rec.mn[2]) > 4 then
                local t = F(tonumber(rec.mn[1]))
                t.unlocks[#t.unlocks + 1] = { q = q, standing = tonumber(rec.mn[2]), rec = rec }
            end
        end
    end
    return out
end

local index, indexKey
function RF:Index()
    local data = RF.Data()
    local key = tostring(data) .. ":" .. tostring(Side())
    if index and indexKey == key then return index end
    index, indexKey = RF.BuildIndex(data, Side()), key
    return index
end
function RF.Forget() index, indexKey = nil, nil end

---------------------------------------------------------------------------
-- What one quest does to each faction
---------------------------------------------------------------------------
local function Learned(q)
    local store = type(AetherGuideDB) == "table" and AetherGuideDB.questLearn
    local e = type(store) == "table" and store[tonumber(q) or 0]
    return type(e) == "table" and e or nil
end
RF.Learned = Learned

-- { { fid, name, amount, source, confidence } } for a quest: what you learned
-- wins over the packs, the packs over the documented data. Pure but for the stores.
function RF.Effects(q)
    q = tonumber(q)
    local out, byName, byFid = {}, {}, {}
    if not q then return out end
    local e = Learned(q)
    if e and type(e.rep) == "table" then
        local ns = {}
        for name in pairs(e.rep) do ns[#ns + 1] = name end
        table.sort(ns)
        for _, name in ipairs(ns) do
            local n = tonumber(e.rep[name])
            if n then
                local row = { name = name, amount = n, source = "learned", confidence = RF.CONF.learned }
                out[#out + 1] = row
                byName[name:lower()] = row
            end
        end
    end
    local function Add(fid, amount, source)
        if byFid[fid] then return end
        local name = RF.FactionName(fid)
        local row = byName[name:lower()]
        if row then row.fid = fid; byFid[fid] = row; return end
        row = { fid = fid, name = name, amount = amount, source = source, confidence = RF.CONF[source] }
        out[#out + 1] = row
        byFid[fid] = row
    end
    local QRp = E.QuestRep
    if QRp and QRp.PackRep then
        for _, p in ipairs(QRp:PackRep()[q] or {}) do Add(p.factionId, p.rep, "pack") end
    end
    local data = RF.Data()
    local rec = data and data[q]
    if type(rec) == "table" then
        for _, p in ipairs(RF.Pairs(rec.r)) do Add(p[1], RF.Adjust(p[2]), "documented") end
    end
    return out
end

-- The documented record for a quest, or nil.
function RF.Record(q)
    local data = RF.Data()
    return data and data[tonumber(q) or 0] or nil
end

-- Is a quest repeatable (documented, or learned as a daily)?
function RF.IsRepeatable(q)
    local rec = RF.Record(q)
    if rec and rec.p then return true end
    local e = Learned(q)
    return e and e.daily and true or false
end

---------------------------------------------------------------------------
-- Points and the simulator (8192)
---------------------------------------------------------------------------
-- Points from the bottom of Hated to the start of a standing. Pure.
function RF.Start(standing)
    local p = 0
    for s = 1, (tonumber(standing) or 1) - 1 do p = p + RF.WIDTH[s] end
    return p
end
-- Your points on that ladder, or nil. Pure.
function RF.Points(r)
    if not (r and r.standing and r.current) then return nil end
    return RF.Start(r.standing) + r.current
end
-- The standing a number of points is in. Pure.
function RF.StandingAt(p)
    for s = 8, 1, -1 do if p >= RF.Start(s) then return s end end
    return 1
end

-- What it takes to go from r to goal: the one-time quests first (biggest
-- first), then one repeatable hand-in. plan = { quests = { { label, amount } },
-- handin = { label, gain, items = { { id, n } }, from, upTo }, pace = points
-- an hour seen from other sources }. Returns { milestones = { { standing,
-- quests, handins, items = { { id, n } }, hours } }, short = points the plan
-- doesn't cover, blocked = "locked" or nil } or nil. Pure.
function RF.Simulate(r, goal, plan)
    local p = RF.Points(r)
    goal = tonumber(goal)
    if not (p and goal and RF.NAMES[goal]) then return nil end
    plan = plan or {}
    local out = { milestones = {}, short = 0 }
    local target = RF.Start(goal)
    if p >= target then return out end
    local quests = {}
    for _, q in ipairs(plan.quests or {}) do if tonumber(q.amount) and q.amount > 0 then quests[#quests + 1] = q end end
    table.sort(quests, function(a, b) if a.amount ~= b.amount then return a.amount > b.amount end; return tostring(a.label) < tostring(b.label) end)
    local done, handins = 0, 0
    local h = plan.handin
    local gain = h and tonumber(h.gain)
    local function Items(n)
        local list = {}
        for _, it in ipairs(h and h.items or {}) do
            if tonumber(it[1]) then list[#list + 1] = { id = tonumber(it[1]), n = n * (tonumber(it[2]) or 1) } end
        end
        return list
    end
    local s = RF.StandingAt(p) + 1
    -- 9.0 (9050): a quest that only counts from a standing waits for it, and
    -- one that stops counting at a standing gives nothing past it (its gain
    -- is cut at that standing's start).
    local used = {}
    local function NextQuest()
        local at = RF.StandingAt(p)
        for k, q in ipairs(quests) do
            if not used[k] and (not q.upTo or at < q.upTo) and (not q.from or at >= q.from) then return k, q end
        end
    end
    while s <= goal do
        local need = RF.Start(s)
        while p < need do
            local k, q = NextQuest()
            if not k then break end
            used[k] = true
            local np = p + q.amount
            if q.upTo then np = math.min(np, RF.Start(q.upTo)) end
            p, done = np, done + 1
        end
        if p < need and gain and gain > 0 then
            local at = RF.StandingAt(p)
            if h.from and at < h.from then out.blocked = "locked"
            elseif not h.upTo or at < h.upTo then
                -- upTo: the standing at which it stops counting.
                local stop = h.upTo and math.min(need, RF.Start(h.upTo)) or need
                if stop > p then
                    local n = math.ceil((stop - p) / gain)
                    if handins + n > RF.SIM_MAX then n = RF.SIM_MAX - handins end
                    handins, p = handins + n, p + n * gain
                end
            end
        end
        local m = { standing = s, quests = done, handins = handins, items = Items(handins) }
        -- 9.0 (9050): a daily is one hand-in a day, so its hand-ins are days too.
        if h and h.daily and handins > 0 then m.days = handins; out.days = handins end
        if p < need then
            local short = need - p
            if plan.pace and plan.pace > 0 then m.hours = short / plan.pace end
            m.short = short
            out.short = short
            out.milestones[#out.milestones + 1] = m
            -- Later standings are as short as this one plus their width.
            for later = s + 1, goal do
                out.milestones[#out.milestones + 1] = { standing = later, quests = done, handins = handins, items = Items(handins),
                    short = RF.Start(later) - p, hours = plan.pace and plan.pace > 0 and (RF.Start(later) - p) / plan.pace or nil,
                    days = m.days }
                out.short = RF.Start(later) - p
            end
            break
        end
        out.milestones[#out.milestones + 1] = m
        s = s + 1
    end
    return out
end

-- 9.0 (9231): the documented caps a plan runs into on the way from r to
-- goal, said before any estimate: { { kind = "standing"|"daily"|"locked",
-- label, standing } }. A quest or hand-in that stops counting at or
-- before the goal, a daily hand-in (one a day), and a hand-in that only
-- counts from a standing above yours. Pure.
function RF.Caps(plan, r, goal)
    local out = {}
    goal = tonumber(goal) or 8
    local at = r and r.standing or nil
    local capped = {}
    for _, q in ipairs(plan and plan.quests or {}) do
        if q.upTo and q.upTo <= goal and (not at or at < goal) then
            capped[q.upTo] = (capped[q.upTo] or 0) + 1
        end
    end
    for st, n in pairs(capped) do out[#out + 1] = { kind = "standing", standing = st, n = n } end
    local h = plan and plan.handin
    if h then
        if h.upTo and h.upTo <= goal then out[#out + 1] = { kind = "standing", label = h.label, standing = h.upTo } end
        if h.from and at and at < h.from then out[#out + 1] = { kind = "locked", label = h.label, standing = h.from } end
        if h.daily then out[#out + 1] = { kind = "daily", label = h.label } end
    end
    table.sort(out, function(a, b)
        if a.kind ~= b.kind then return a.kind > b.kind end
        return (a.standing or 0) < (b.standing or 0)
    end)
    return out
end

-- 9.0 (9233): whether you can do an activity for a faction, from what's
-- documented, and what's missing to say. act = { label, rec (the quest's
-- documented record) or nil, from, upTo, side ("A"|"H"), level }; ctx = {
-- side, level, r (your standing with the faction, nil when unmet), fid }.
-- { state = "ok"|"blocked"|"capped"|"unknown", reasons = { texts },
-- missing = { texts } }. Pure apart from L.
function RF.Eligibility(act, ctx)
    ctx = ctx or {}
    local rec = type(act.rec) == "table" and act.rec or {}
    local out = { state = "ok", reasons = {}, missing = {} }
    local function Block(text) out.state = "blocked"; out.reasons[#out.reasons + 1] = text end
    local side = act.side or rec.sd
    if side and ctx.side and side ~= ctx.side then
        Block((L["only for the %s (documented)"]):format(side == "A" and L["Alliance"] or L["Horde"]))
    end
    local lvl = tonumber(act.level) or tonumber(rec.rl)
    if lvl and ctx.level and ctx.level < lvl then Block((L["needs level %d (documented)"]):format(lvl)) end
    local from = act.from or (type(rec.mn) == "table" and tonumber(rec.mn[1]) == ctx.fid and tonumber(rec.mn[2])) or nil
    local upTo = act.upTo or (type(rec.mx) == "table" and tonumber(rec.mx[1]) == ctx.fid and tonumber(rec.mx[2])) or nil
    local r = ctx.r
    if from then
        if not r then
            out.missing[#out.missing + 1] = (L["it needs %s and your standing isn't known (you haven't met them)"]):format(L[RF.NAMES[from]] or "?")
        elseif r.standing < from then
            Block((L["needs %s; you're %s (documented)"]):format(L[RF.NAMES[from]] or "?", L[RF.NAMES[r.standing]] or "?"))
        end
    end
    if upTo and r and r.standing >= upTo and out.state == "ok" then
        out.state = "capped"
        out.reasons[#out.reasons + 1] = (L["gives nothing from %s on (documented)"]):format(L[RF.NAMES[upTo]] or "?")
    end
    if not act.rec and not act.from and not act.side and not act.level then
        out.missing[#out.missing + 1] = L["the data documents no restriction for it, nor that it has none"]
    end
    if out.state == "ok" and #out.missing > 0 then out.state = "unknown" end
    return out
end

---------------------------------------------------------------------------
-- Sources for one faction: quests, hand-ins, encounters (8191, 8197)
---------------------------------------------------------------------------
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end

-- One-time quests left that give a faction reputation: { { q, label, amount,
-- source, confidence, rec } }, from the packs (via /ag reps) and the
-- documented data, done ones left out.
function RF:QuestsFor(fid, name)
    fid = tonumber(fid)
    local out, seen = {}, {}
    local RC = E.RepCenter
    local f = RC and RC.Factions and fid and RC:Factions()[fid]
    if f then
        local st = RC:State(f)
        for _, q in ipairs(st.quests) do
            if not seen[q.questId] then
                seen[q.questId] = true
                local amount, src = q.rep, "pack"
                local e = Learned(q.questId)
                if e and type(e.rep) == "table" and tonumber(e.rep[name or st.name]) then amount, src = tonumber(e.rep[name or st.name]), "learned" end
                out[#out + 1] = { q = q.questId, label = RC.QName(q.questId), amount = amount, source = amount and src or nil,
                    confidence = amount and RF.CONF[src] or nil, step = q.step, guide = q.guide }
            end
        end
    end
    local t = fid and self:Index()[fid]
    for _, g in ipairs(t and t.gains or {}) do
        if not g.rec.p and not seen[g.q] and not Done(g.q) then
            seen[g.q] = true
            local amount, src = RF.Adjust(g.amount), "documented"
            local e = Learned(g.q)
            if e and type(e.rep) == "table" and name and tonumber(e.rep[name]) then amount, src = tonumber(e.rep[name]), "learned" end
            local rec = g.rec
            out[#out + 1] = { q = g.q, label = RC and RC.QName and RC.QName(g.q) or tostring(g.q), amount = amount,
                source = src, confidence = RF.CONF[src], rec = rec,
                from = type(rec.mn) == "table" and tonumber(rec.mn[1]) == fid and tonumber(rec.mn[2]) or nil,
                upTo = type(rec.mx) == "table" and tonumber(rec.mx[1]) == fid and tonumber(rec.mx[2]) or nil }
        end
    end
    return out
end

-- Repeatable objectives for a faction: { { kind = "handin"|"repeat", label,
-- gain, items, from, upTo, learned, source, confidence, step, guide, q, rec } }.
function RF:RepeatsFor(fid, name)
    fid = tonumber(fid)
    local out, seen = {}, {}
    local RC, RM = E.RepCenter, E.RepMath
    local f = RC and RC.Factions and fid and RC:Factions()[fid]
    if f then
        for _, h in ipairs(f.handins) do
            local row = h.row
            local ok = not RC.FitsGuide or RC.FitsGuide(h.guide, h.step)
            if ok then
                local gain, learned = nil, false
                if RM and RM.Gain then gain, learned = RM.Gain(row, name) end
                local label
                local what = {}
                for _, it in ipairs(row.items or {}) do what[#what + 1] = E.ItemName and E:ItemName(it[1]) or ("#" .. tostring(it[1])) end
                label = #what > 0 and table.concat(what, ", ") or (RC.QName and RC.QName(row.questId or 0)) or "?"
                if row.questId then seen[tonumber(row.questId)] = true end
                out[#out + 1] = { kind = "handin", label = label, gain = gain, items = row.items, from = row.from, upTo = row.upTo,
                    q = row.questId, learned = learned, source = gain and (learned and "learned" or "pack") or nil,
                    confidence = gain and (learned and RF.CONF.learned or RF.CONF.pack) or nil, step = h.step, guide = h.guide }
            end
        end
    end
    local t = fid and self:Index()[fid]
    for _, g in ipairs(t and t.repeats or {}) do
        if not seen[g.q] then
            seen[g.q] = true
            local gain, src = RF.Adjust(g.amount), "documented"
            local e = Learned(g.q)
            if e and type(e.rep) == "table" and name and tonumber(e.rep[name]) then gain, src = tonumber(e.rep[name]), "learned" end
            local rec = g.rec
            out[#out + 1] = { kind = "repeat", label = RC and RC.QName and RC.QName(g.q) or tostring(g.q), gain = gain, q = g.q,
                daily = e and e.daily and true or nil,
                from = rec.mn and tonumber(rec.mn[1]) == fid and tonumber(rec.mn[2]) or nil,
                upTo = rec.mx and tonumber(rec.mx[1]) == fid and tonumber(rec.mx[2]) or nil,
                source = src, confidence = RF.CONF[src], rec = rec }
        end
    end
    -- Dailies you learned in the game that the data doesn't list.
    local store = type(AetherGuideDB) == "table" and AetherGuideDB.questLearn
    if type(store) == "table" and name then
        local qs = {}
        for q, e in pairs(store) do
            if type(e) == "table" and e.daily and type(e.rep) == "table" and tonumber(e.rep[name]) and not seen[q] then qs[#qs + 1] = q end
        end
        table.sort(qs)
        for _, q in ipairs(qs) do
            out[#out + 1] = { kind = "repeat", label = RC and RC.QName and RC.QName(q) or tostring(q), gain = tonumber(store[q].rep[name]),
                q = q, learned = true, daily = true, source = "learned", confidence = RF.CONF.learned }
        end
    end
    return out
end

-- The best repeatable for where you stand (most reputation a hand-in that
-- counts at your standing), or nil. Pure on the list.
function RF.BestRepeat(list, standing)
    local best
    standing = standing or 0
    for _, h in ipairs(list or {}) do
        local counts = (not h.upTo or standing < h.upTo) and (not h.from or standing >= h.from)
        if counts and tonumber(h.gain) and h.gain > 0 and (not best or h.gain > best.gain) then best = h end
    end
    return best
end

-- The plan the simulator runs for a faction: quests left and the best hand-in.
function RF:PlanFor(fid, name, r)
    local plan = { quests = {} }
    for _, q in ipairs(self:QuestsFor(fid, name)) do
        if q.amount then plan.quests[#plan.quests + 1] = { label = q.label, amount = q.amount, from = q.from, upTo = q.upTo } end
    end
    plan.handin = RF.BestRepeat(self:RepeatsFor(fid, name), r and r.standing)
    local RH = E.RepHistory
    plan.pace = RH and RH.Pace and RH:Pace(name, "other") or nil
    return plan
end

---------------------------------------------------------------------------
-- Conflicts (8194): documented and learned losses
---------------------------------------------------------------------------
-- { { fid, name, quests = { { q, amount, gains = { { name, amount } }, source } } } },
-- the factions most often lowered first. only: one faction id.
function RF:Conflicts(only)
    local by, out = {}, {}
    local function Add(fid, name, q, amount, source)
        local key = fid or name
        local c = by[key]
        if not c then c = { fid = fid, name = name, quests = {} }; by[key] = c; out[#out + 1] = c end
        for _, e in ipairs(c.quests) do if e.q == q then return end end
        c.quests[#c.quests + 1] = { q = q, amount = amount, source = source }
    end
    for fid, t in pairs(self:Index()) do
        if not only or only == fid then
            for _, l in ipairs(t.losses) do Add(fid, RF.FactionName(fid), l.q, l.amount, "documented") end
        end
    end
    local store = type(AetherGuideDB) == "table" and AetherGuideDB.questLearn
    local onlyName = only and RF.FactionName(only)
    for q, e in pairs(type(store) == "table" and store or {}) do
        if type(e) == "table" and type(e.rep) == "table" then
            for name, n in pairs(e.rep) do
                n = tonumber(n)
                if n and n < 0 and (not only or name == onlyName) then
                    local fid
                    for id in pairs(self:Index()) do if RF.FactionName(id) == name then fid = id; break end end
                    Add(fid, name, tonumber(q), n, "learned")
                end
            end
        end
    end
    for _, c in ipairs(out) do
        for _, e in ipairs(c.quests) do
            e.gains = {}
            for _, x in ipairs(RF.Effects(e.q)) do
                if x.amount > 0 then e.gains[#e.gains + 1] = { name = x.name, amount = x.amount } end
            end
        end
        table.sort(c.quests, function(a, b) if a.amount ~= b.amount then return a.amount < b.amount end; return a.q < b.q end)
    end
    table.sort(out, function(a, b) if #a.quests ~= #b.quests then return #a.quests > #b.quests end; return tostring(a.name) < tostring(b.name) end)
    return out
end

-- The hand-ins ahead on your route that lower a faction: { { q, name, amount, idx } }.
function RF:AheadLosses(limit)
    local _, idx, guide = E:GetActiveStep()
    local out = {}
    if not (guide and idx) then return out end
    for i = idx, math.min(#guide.steps, idx + (limit or 400)) do
        local s = guide.steps[i]
        local q = type(s) == "table" and tonumber(s.questId)
        if q and s.action == "TURNIN" and E:IsStepApplicable(s) and not Done(q) then
            for _, x in ipairs(RF.Effects(q)) do
                if x.amount < 0 then out[#out + 1] = { q = q, name = x.name, amount = x.amount, idx = i, source = x.source } end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Introductions (8198)
---------------------------------------------------------------------------
-- How a faction starts: { pack = { steps that introduce it }, first = { { q,
-- label, amount, level, giver = { map, x, y }, placed } }, unlocks = { [standing]
-- = n }, met = r or nil }.
function RF:Intro(fid)
    fid = tonumber(fid)
    local out = { pack = {}, first = {}, unlocks = {} }
    if not fid then return out end
    local RC = E.RepCenter
    local f = RC and RC.Factions and RC:Factions()[fid]
    out.met = E.RepProgress and E.RepProgress.Read and E.RepProgress.Read(fid) or nil
    -- A pack's intro stop: a step for the faction with a wide radius and a note.
    for _, gid in ipairs((function()
        local ids = {}
        for id in pairs(f and f.guides or {}) do ids[#ids + 1] = id end
        table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
        return ids
    end)()) do
        local g = E:GetGuide(gid)
        for _, s in ipairs(g and g.steps or {}) do
            local goal = type(s.repGoal) == "table" and s.repGoal
            if goal and tonumber(goal.factionId) == fid and not s.questId and (tonumber(s.radius) or 0) > 30 and type(s.note) == "string"
                and (not RC.FitsGuide or RC.FitsGuide(g, s)) and #out.pack < 3 then
                out.pack[#out.pack + 1] = { step = s, guide = g }
            end
        end
    end
    local placed = {}
    local GEN = E.GuideGen
    local pool = GEN and GEN.LivePool and GEN:LivePool(UnitFactionGroup and Plain(UnitFactionGroup("player"))) or {}
    for q in pairs(pool) do placed[q] = true end
    local t = self:Index()[fid]
    local list = {}
    for _, g in ipairs(t and t.gains or {}) do
        local rec = g.rec
        local needs = rec.mn and tonumber(rec.mn[2]) and tonumber(rec.mn[2]) > 4
        if not needs and not rec.p then list[#list + 1] = g end
    end
    table.sort(list, function(a, b)
        local la, lb = tonumber(a.rec.rl or a.rec.lv) or 99, tonumber(b.rec.rl or b.rec.lv) or 99
        if la ~= lb then return la < lb end
        return a.q < b.q
    end)
    for _, g in ipairs(list) do
        if #out.first >= RF.INTRO_SHOW then break end
        if not Done(g.q) then
            local rec = g.rec
            out.first[#out.first + 1] = { q = g.q, label = RC and RC.QName and RC.QName(g.q) or tostring(g.q), amount = RF.Adjust(g.amount),
                level = tonumber(rec.rl or rec.lv), giver = type(rec.g) == "table" and { map = rec.g[1], x = rec.g[2], y = rec.g[3] } or nil,
                placed = placed[g.q] or false }
        end
    end
    out.total = #list
    for _, u in ipairs(t and t.unlocks or {}) do out.unlocks[u.standing] = (out.unlocks[u.standing] or 0) + 1 end
    for _, u in ipairs(f and f.unlocks or {}) do out.unlocks[u.standing] = (out.unlocks[u.standing] or 0) + 1 end
    return out
end

---------------------------------------------------------------------------
-- QuestRep (7.0) learns the documented amounts too: its note line and
-- /ag questrep then show losses the packs don't carry.
---------------------------------------------------------------------------
local QRp = E.QuestRep
if QRp and QRp.For and not QRp.factsWrapped then
    QRp.factsWrapped = true
    local base = QRp.For
    function QRp:For(q, standings)
        local out = base(self, q, standings)
        local rec = RF.Record(q)
        if type(rec) ~= "table" then return out end
        standings = standings or QRp.Standings()
        local seen = {}
        for _, e in ipairs(out) do seen[e.name] = true end
        for _, p in ipairs(RF.Pairs(rec.r)) do
            local name = RF.FactionName(p[1])
            if not seen[name] then
                seen[name] = true
                out[#out + 1] = { name = name, amount = RF.Adjust(p[2]), learned = false, documented = true, r = standings[name] }
            end
        end
        return out
    end
end
