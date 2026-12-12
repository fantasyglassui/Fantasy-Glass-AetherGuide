-- AetherGuide/RepCenter.lua
-- Reputation command center (7.0 #7041), route optimizer (#7042) and reward
-- explorer (#7043). Builds on the reputation goals (/ag endgame targets,
-- RepMath.lua's hand-in math, RepProgress.lua's bar) and reads only what the
-- guides and packs carry:
--   * guides with reputationFactionId and repQuests (Endgame pack: one-time
--     quests and how much each gives), steps with repTurnins (repeatable
--     hand-ins and their items), steps with repGoal (Mounts and pets,
--     Battlegrounds: the faction a stop is for), steps with rep (quests that
--     need a standing first, Explorer pack) and steps with repReward / sells
--     (what a vendor sells at a standing). Older packs without repReward:
--     a BUY step whose note says "(needs Revered with X)" counts the same.
--   * your standing from the game; what a hand-in gave you last time
--     (QuestLearn.lua). Nothing is invented: an amount the data doesn't have
--     is said to be unknown.
--   /ag reps                     the command center: every faction you have a
--                                goal or a guide for, standing, goal, what's left
--   /ag reps <faction>           one faction in full
--   /ag reps goal <faction> <standing>   set the goal (shared with /ag endgame)
--   /ag reps route <faction>     the quests and hand-ins in the quickest order;
--                                /ag reps route <faction> trip puts them on /ag trip
--   /ag reps rewards [faction]   what opens up at the next standings
--   /ag reps planner             the Endgame hand-in planner (as before)
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RC = {}
E.RepCenter = RC

RC.NAMES = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
RC.WIDTH = { 36000, 3000, 3000, 3000, 6000, 12000, 21000, 1000 }
RC.ROUTE_MAX = 12        -- stops a route suggests (the trip holds 12)
RC.SPEED = 7             -- yards a second on foot, when Travel.lua can't say
RC.SHOW = 6              -- rows per group in chat

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end

-- The Endgame pack's reputation guides, loaded on demand (never in combat).
local function LoadEndgame()
    if InCombatLockdown and InCombatLockdown() then return end
    if E.LoadEndgame then pcall(E.LoadEndgame, E) end
end

-- A standing from what you type: "revered", "7", "rev". Pure.
function RC.StandingFrom(text)
    text = tostring(text or ""):lower():match("^%s*(.-)%s*$")
    local n = tonumber(text)
    if n and RC.NAMES[n] then return n end
    if text == "" then return nil end
    for i, name in ipairs(RC.NAMES) do
        if name:lower():sub(1, #text) == text then return i end
    end
    return nil
end

-- Points from r ({ standing, current, maximum }) to the start of goal. Pure.
function RC.Left(r, goal)
    if not (r and goal) then return nil end
    if r.standing >= goal then return 0 end
    if not (r.current and r.maximum) then return nil end
    local left = r.maximum - r.current
    for s = r.standing + 1, goal - 1 do left = left + RC.WIDTH[s] end
    return math.max(0, left)
end

---------------------------------------------------------------------------
-- The catalog: every faction the guides know about (pure on the guides)
---------------------------------------------------------------------------
-- A "(needs Revered with Barkskin Burrow)" in an older pack's BUY note. Pure.
function RC.NoteReward(note)
    local standing, name = tostring(note or ""):match("needs (%a+) with ([^%)%.]+)")
    local n = standing and RC.StandingFrom(standing)
    if n and name then return { name = name:gsub("^the ", ""), standing = n } end
    return nil
end

local function Key(id, name)
    if tonumber(id) then return tonumber(id) end
    return name and ("name:" .. tostring(name):lower()) or nil
end
RC.Key = Key

-- { [key] = { key, id, name, goal, guides = { [id] = true }, quests = {},
--   handins = {}, places = {}, rewards = {}, unlocks = {} } }.
-- quests: { guide, idx, step, questId, rep (or nil) }; handins: { guide, idx,
-- step, row }; places: stops with no quest (repeatable hand-ins, vendors);
-- rewards: { standing, itemId, items, text, guide, idx, step }; unlocks:
-- quests that need a standing: { standing, guide, idx, step, questId }.
function RC.Catalog(guides)
    local out = {}
    local function F(id, name)
        local key = Key(id, name)
        if not key then return nil end
        local f = out[key]
        if not f then
            f = { key = key, id = tonumber(id), name = name, guides = {}, quests = {}, handins = {}, places = {},
                rewards = {}, unlocks = {}, seenQuest = {} }
            out[key] = f
        end
        if name and not f.name then f.name = name end
        return f
    end
    local ids = {}
    for gid in pairs(guides or {}) do ids[#ids + 1] = gid end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    for _, gid in ipairs(ids) do
        local g = guides[gid]
        if type(g) == "table" and type(g.steps) == "table" then
            local amounts = {}
            local gf = g.reputationFactionId and F(g.reputationFactionId)
            if gf then
                gf.guides[g.id] = true
                gf.name = gf.name or (type(g.title) == "string" and g.title:gsub(" reputation$", "")) or nil
                for _, q in ipairs(g.repQuests or {}) do
                    if type(q) == "table" and tonumber(q[1]) then amounts[tonumber(q[1])] = tonumber(q[2]) end
                end
            end
            for idx, s in ipairs(g.steps) do
                if type(s) == "table" then
                    -- Quests that give this guide's reputation.
                    if gf and s.action == "TURNIN" and s.questId and amounts[s.questId] and not gf.seenQuest[s.questId] then
                        gf.seenQuest[s.questId] = true
                        gf.quests[#gf.quests + 1] = { guide = g, idx = idx, step = s, questId = s.questId, rep = amounts[s.questId] }
                    end
                    -- Repeatable hand-ins with their math.
                    for _, row in ipairs(type(s.repTurnins) == "table" and s.repTurnins or {}) do
                        local f = type(row) == "table" and F(row.factionId)
                        if f then
                            f.guides[g.id] = true
                            f.handins[#f.handins + 1] = { guide = g, idx = idx, step = s, row = row }
                        end
                    end
                    -- Steps for a faction (repGoal): its quests and stops.
                    local goal = type(s.repGoal) == "table" and s.repGoal
                    local rr = type(s.repReward) == "table" and s.repReward
                    if not rr and s.action == "BUY" and s.itemId then rr = RC.NoteReward(s.note) end
                    if goal and tonumber(goal.factionId) then
                        local f = F(goal.factionId)
                        f.guides[g.id] = true
                        local want = tonumber(goal.standing) or 8
                        if not f.goal or want > f.goal then f.goal = want end
                        if s.action == "TURNIN" and s.questId then
                            if not f.seenQuest[s.questId] then
                                f.seenQuest[s.questId] = true
                                f.quests[#f.quests + 1] = { guide = g, idx = idx, step = s, questId = s.questId }
                            end
                        elseif not s.questId and not rr and not s.sells and (tonumber(s.radius) or 0) <= 30 then
                            f.places[#f.places + 1] = { guide = g, idx = idx, step = s }
                        end
                    end
                    -- What a standing opens: a vendor's wares.
                    if rr then
                        local f = F(rr.factionId or (goal and goal.factionId), rr.name)
                        if f then
                            f.guides[g.id] = true
                            f.rewards[#f.rewards + 1] = { standing = tonumber(rr.standing) or 8, itemId = s.itemId,
                                items = s.sells, guide = g, idx = idx, step = s }
                        end
                    elseif type(s.sells) == "table" and goal then
                        -- Sold for this faction; the standing each needs isn't in the data.
                        local f = F(goal.factionId)
                        f.rewards[#f.rewards + 1] = { items = s.sells, guide = g, idx = idx, step = s }
                    elseif goal and not s.questId and type(s.note) == "string" and s.note:find("^At exalted with") then
                        -- Older Mounts and pets packs: the vendor stop says what it sells.
                        local f = F(goal.factionId)
                        f.rewards[#f.rewards + 1] = { standing = 8, text = s.note, guide = g, idx = idx, step = s }
                    end
                    -- Quests that need a standing first.
                    local need = type(s.rep) == "table" and s.rep
                    if need and tonumber(need.factionId) and s.action == "ACCEPT" and s.questId then
                        local f = F(need.factionId)
                        f.guides[g.id] = true
                        f.unlocks[#f.unlocks + 1] = { standing = tonumber(need.standing) or 4, guide = g, idx = idx,
                            step = s, questId = s.questId }
                    end
                end
            end
        end
    end
    for _, f in pairs(out) do f.seenQuest = nil end
    return out
end

local cache
function RC:Factions()
    local rev = E.registryRevision or 0
    if cache and cache.rev == rev then return cache.list end
    cache = { rev = rev, list = RC.Catalog(E:GetAllGuides()) }
    return cache.list
end

---------------------------------------------------------------------------
-- Your standing
---------------------------------------------------------------------------
-- The game's faction list by lower-cased name: { [name] = { id, standing,
-- current, maximum, name } }. Factions by name (the Forever ones with no id
-- in the data) are found here.
function RC.GameList()
    local out = {}
    if not (GetNumFactions and GetFactionInfo) then return out end
    local n = tonumber(Plain(GetNumFactions())) or 0
    for i = 1, math.min(n, 300) do
        local ok, name, _, standing, lo, hi, value, _, _, isHeader, _, _, _, id = pcall(GetFactionInfo, i)
        name, standing = ok and Plain(name), ok and Plain(standing)
        if type(name) == "string" and type(standing) == "number" and RC.NAMES[standing] and not Plain(isHeader) then
            lo, hi, value = Plain(lo), Plain(hi), Plain(value)
            local cur, max
            if type(lo) == "number" and type(hi) == "number" and type(value) == "number" then cur, max = math.max(0, value - lo), math.max(0, hi - lo) end
            out[name:lower()] = { id = tonumber(Plain(id)), name = name, standing = standing, current = cur, maximum = max }
        end
    end
    return out
end

function RC:Read(f, gameList)
    local r = f.id and E.RepProgress and E.RepProgress.Read(f.id)
    if r then return r end
    if f.name then
        local g = (gameList or RC.GameList())[f.name:lower()]
        if g then return g end
    end
    return nil
end

function RC:Name(f, r)
    return (r and r.name) or f.name or (f.id and (L["faction #%d"]):format(f.id)) or "?"
end

local function Targets()
    local d = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.endgame
    return type(d) == "table" and type(d.repTargets) == "table" and d.repTargets or nil
end

-- Your goal: what you set (/ag reps goal, /ag endgame), else the guides' goal,
-- else the highest standing a reward needs, else Revered. Pure on targets.
function RC.Goal(f, targets)
    local t = targets and f.id and tonumber(targets[f.id])
    if t and RC.NAMES[t] then return t, true end
    if f.goal then return f.goal, false end
    local top
    for _, w in ipairs(f.rewards or {}) do if w.standing and (not top or w.standing > top) then top = w.standing end end
    return top or 7, false
end

function RC:SetGoal(f, standing)
    if not (f and f.id and RC.NAMES[standing]) then return false end
    local G = E.Endgame
    if G and G.SetTarget then return G:SetTarget(f.id, standing) end
    if type(AetherGuideCharDB) ~= "table" then return false end
    AetherGuideCharDB.endgame = AetherGuideCharDB.endgame or {}
    AetherGuideCharDB.endgame.repTargets = AetherGuideCharDB.endgame.repTargets or {}
    AetherGuideCharDB.endgame.repTargets[f.id] = standing
    return true
end

local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end

local function QName(q)
    local ok, t = pcall(function() return E.QuestTitle and E:QuestTitle(q) end)
    return ok and type(t) == "string" and t ~= "" and t or (L["quest %d"]):format(q)
end
RC.QName = QName

-- Does a step fit this character (class, race, side; not the reputation
-- filters, which are what this is about)?
local function Fits(s)
    return E:IsStepApplicable({ class = s.class, race = s.race, faction = s.faction })
end
local function FitsGuide(g, s)
    if g.faction and g.faction ~= "Both" then
        local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
        if side and side ~= g.faction then return false end
    end
    return Fits(s)
end
RC.FitsGuide = FitsGuide

-- How much a quest gives: the data's amount, or what you got last time.
local function QuestGain(q, name)
    if q.rep then return q.rep, false end
    local learned = AetherGuideDB and AetherGuideDB.questLearn and AetherGuideDB.questLearn[q.questId]
    if name and learned and type(learned.rep) == "table" and tonumber(learned.rep[name]) then return tonumber(learned.rep[name]), true end
    return nil
end

-- One faction's state: { f, r, name, goal, set, left, quests = open quests,
-- questRep (sum of known amounts), unknown (quests with no amount), handins,
-- next = the next reward standing above yours }.
function RC:State(f, gameList, targets)
    local r = self:Read(f, gameList)
    local name = self:Name(f, r)
    local goal, set = RC.Goal(f, targets or Targets())
    local st = { f = f, r = r, name = name, goal = goal, set = set, left = r and RC.Left(r, goal), quests = {},
        questRep = 0, unknown = 0, handins = {} }
    for _, q in ipairs(f.quests) do
        if FitsGuide(q.guide, q.step) and not Done(q.questId) then
            local gain = QuestGain(q, name)
            st.quests[#st.quests + 1] = q
            if gain then st.questRep = st.questRep + gain else st.unknown = st.unknown + 1 end
        end
    end
    for _, h in ipairs(f.handins) do
        if FitsGuide(h.guide, h.step) then st.handins[#st.handins + 1] = h end
    end
    local mine = r and r.standing or 0
    for _, w in ipairs(f.rewards) do
        if w.standing and w.standing > mine and (not st.nextAt or w.standing < st.nextAt) and FitsGuide(w.guide, w.step) then st.nextAt = w.standing end
    end
    return st
end

-- The factions worth showing, furthest from the goal last: those you have a
-- guide, a goal or a standing for. { state }.
function RC:States()
    local gameList, targets = RC.GameList(), Targets()
    local out = {}
    for _, f in pairs(self:Factions()) do
        local fits = false
        for gid in pairs(f.guides) do
            local g = E:GetGuide(gid)
            local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
            if g and (not g.faction or g.faction == "Both" or g.faction == side) then fits = true; break end
        end
        if fits then out[#out + 1] = self:State(f, gameList, targets) end
    end
    table.sort(out, RC.Before)
    return out
end

-- Open goals first, the closest first; then the rest by name. Pure.
function RC.Before(a, b)
    local oa = a.left and a.left > 0 and 0 or (a.left == 0 and 2 or 1)
    local ob = b.left and b.left > 0 and 0 or (b.left == 0 and 2 or 1)
    if oa ~= ob then return oa < ob end
    if oa == 0 and a.left ~= b.left then return a.left < b.left end
    return tostring(a.name) < tostring(b.name)
end

-- Find a faction by what you type. Returns the faction (or nil).
function RC:Find(text)
    text = tostring(text or ""):lower():match("^%s*(.-)%s*$")
    if text == "" then return nil end
    local best, bestScore
    local gameList = RC.GameList()
    for _, f in pairs(self:Factions()) do
        local name = self:Name(f, self:Read(f, gameList)):lower()
        local score = (name == text and 3) or (name:sub(1, #text) == text and 2) or (name:find(text, 1, true) and 1) or 0
        if score > 0 and (not bestScore or score > bestScore or (score == bestScore and name < best.n)) then
            best, bestScore = { f = f, n = name }, score
        end
    end
    return best and best.f or nil
end

---------------------------------------------------------------------------
-- Lines
---------------------------------------------------------------------------
local function Bar(r)
    local RP = E.RepProgress
    return r and r.current and r.maximum and RP and RP.Bar and RP.Bar(r.current, r.maximum) or nil
end

-- The headline for a faction: "Stormwind: Honored 3400/12000 [###-------], 24600 to Exalted".
function RC.HeadLine(st)
    local r = st.r
    if not r then return (L["%s: not met yet, goal %s"]):format(st.name, L[RC.NAMES[st.goal]]) end
    local line = (L["%s: %s"]):format(st.name, L[RC.NAMES[r.standing]])
    if r.current and r.maximum then line = line .. (" %d/%d %s"):format(r.current, r.maximum, Bar(r) or "") end
    if st.left == 0 then return line .. ", " .. (L["goal %s reached"]):format(L[RC.NAMES[st.goal]]) end
    if st.left then line = line .. ", " .. (L["%d to %s"]):format(st.left, L[RC.NAMES[st.goal]]) end
    return line
end

-- What's left to do for it, in one line (or nil).
function RC.WorkLine(st)
    local parts = {}
    if #st.quests > 0 then
        local text = (L["%d quests give %d"]):format(#st.quests, st.questRep)
        if st.unknown > 0 then text = text .. " " .. (L["(%d with no amount in the data)"]):format(st.unknown) end
        parts[#parts + 1] = text
    end
    if #st.handins > 0 then parts[#parts + 1] = (L["%d repeatable hand-ins"]):format(#st.handins) end
    if #st.f.places > 0 then parts[#parts + 1] = (L["%d stops in its guide"]):format(#st.f.places) end
    if st.nextAt then parts[#parts + 1] = (L["next reward at %s"]):format(L[RC.NAMES[st.nextAt]]) end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

local function GuideOf(st)
    for gid in pairs(st.f.guides) do
        local g = E:GetGuide(gid)
        if g and g.purpose == "reputation" then return g end
    end
    local ids = {}
    for gid in pairs(st.f.guides) do ids[#ids + 1] = gid end
    table.sort(ids)
    return ids[1] and E:GetGuide(ids[1]) or nil
end
RC.GuideOf = GuideOf

-- Every line about one faction.
function RC:Detail(st)
    local out = { RC.HeadLine(st) }
    out[#out + 1] = (st.set and L["Your goal: %s (you set it)."] or L["Your goal: %s (from its guide; /ag reps goal changes it)."]):format(L[RC.NAMES[st.goal]])
    local RM = E.RepMath
    local name = st.name
    for _, q in ipairs(st.quests) do
        if #out > 40 then break end
        local gain, learned = QuestGain(q, name)
        local qname = QName(q.questId)
        out[#out + 1] = "  " .. (gain and (L["%s: +%d"]):format(qname, gain) .. (learned and (" " .. L["(learned)"]) or "")
            or (L["%s: amount not in the data"]):format(qname))
    end
    if RM and RM.RowLine and st.r then
        for _, h in ipairs(st.handins) do
            local line = RM:RowLine(h.row, st.r, st.goal)
            if line then out[#out + 1] = "  " .. line end
        end
    end
    local pace = RM and RM.Pace and RM.session and RM.Pace(RM.session[name])
    if pace and st.left and st.left > 0 then
        out[#out + 1] = (L["This session: +%d an hour, about %s to go at this pace"]):format(math.floor(pace + 0.5),
            E.Ago and E.Ago(st.left / pace * 3600) or "?")
    end
    for _, line in ipairs(self:RewardLines(st)) do out[#out + 1] = line end
    return out
end

---------------------------------------------------------------------------
-- Rewards (#7043)
---------------------------------------------------------------------------
local function ItemName(id) return E:ItemName(id) end

-- What each standing above yours opens: { { standing, lines = { text } } },
-- lowest first. withNow also lists what you can already get. Pure on st
-- (names come from the client).
function RC.Rewards(st, withNow)
    local mine = st.r and st.r.standing or 0
    local by, order = {}, {}
    local function Add(standing, text)
        local key = standing or 0
        if not by[key] then by[key] = {}; order[#order + 1] = key end
        for _, t in ipairs(by[key]) do if t == text then return end end
        by[key][#by[key] + 1] = text
    end
    for _, w in ipairs(st.f.rewards) do
        if FitsGuide(w.guide, w.step) and (not w.standing or w.standing > mine or withNow) then
            if w.text then Add(w.standing, w.text)
            elseif w.itemId then Add(w.standing, ItemName(w.itemId))
            elseif type(w.items) == "table" then
                local names = {}
                for i, id in ipairs(w.items) do if i <= 6 then names[#names + 1] = ItemName(id) end end
                if #w.items > 6 then names[#names + 1] = (L["%d more"]):format(#w.items - 6) end
                Add(w.standing, table.concat(names, ", "))
            end
        end
    end
    local quests = {}
    for _, u in ipairs(st.f.unlocks) do
        if (u.standing > mine or withNow) and FitsGuide(u.guide, u.step) and not Done(u.questId) then
            quests[u.standing] = (quests[u.standing] or 0) + 1
        end
    end
    for standing, n in pairs(quests) do Add(standing, (L["%d quests open up"]):format(n)) end
    table.sort(order)
    local out = {}
    for _, k in ipairs(order) do out[#out + 1] = { standing = k ~= 0 and k or nil, lines = by[k] } end
    return out
end

function RC:RewardLines(st, withNow)
    local out = {}
    for _, grp in ipairs(RC.Rewards(st, withNow)) do
        local head = grp.standing and (L["At %s:"]):format(L[RC.NAMES[grp.standing]]) or L["Sold for this faction (the standing each needs isn't in the data):"]
        local mine = st.r and st.r.standing or 0
        if grp.standing and grp.standing <= mine then head = (L["Now (%s):"]):format(L[RC.NAMES[grp.standing]]) end
        out[#out + 1] = head .. " " .. table.concat(grp.lines, "; ")
    end
    return out
end

-- Under a step for a faction: the next reward above your standing.
E:RegisterNoteLine("repNextReward", function(step)
    local goal = type(step) == "table" and type(step.repGoal) == "table" and step.repGoal
    if not goal or not tonumber(goal.factionId) or E:GetSetting("repRewardLine") == false then return nil end
    local f = RC:Factions()[tonumber(goal.factionId)]
    if not f or #f.rewards == 0 then return nil end
    local st = RC:State(f)
    local groups = RC.Rewards(st)
    local first = groups[1]
    if not (first and first.standing) then return nil end
    local text = first.lines[1]
    if #text > 90 then text = text:sub(1, 87) .. "..." end
    return (L["Next reward at %s: %s"]):format(L[RC.NAMES[first.standing]], text)
end, 57)

E:RegisterSetting({ key = "repRewardLine", section = "quests", default = true,
    label = L["Next reputation reward under the step"],
    tooltip = L["Under a step for a faction: what its next standing opens, from the pack's data (/ag reps rewards)."] })

---------------------------------------------------------------------------
-- Route (#7042): the quests and hand-ins left, in the quickest order
---------------------------------------------------------------------------
local function World(map, x, y)
    local T = E.Travel
    return T and T.ToWorld and T.ToWorld(map, x, y) or nil
end

-- Straight-line seconds between two world points, or nil across continents. Pure.
function RC.Seconds(a, b, speed)
    if not (a and b) or a.cont ~= b.cont then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) / (speed or RC.SPEED)
end

-- Stops for a faction's route: { name, map, x, y, gain, kind, questId }.
-- Quests at the same spot are one stop. Pure but for the step points.
function RC:RouteStops(st)
    local stops, at = {}, {}
    local function Add(s, name, gain, kind, questId)
        local map, x, y = E:GetStepPoint(s)
        if not map then return end
        local key = ("%d:%.0f:%.0f"):format(map, x * 200, y * 200)
        local stop = at[key]
        if stop then
            stop.gain = (stop.gain or 0) + (gain or 0)
            stop.n = stop.n + 1
            return
        end
        stop = { name = name, map = map, x = x, y = y, gain = gain, kind = kind, questId = questId, n = 1 }
        at[key] = stop
        stops[#stops + 1] = stop
    end
    for _, q in ipairs(st.quests) do
        local gain = QuestGain(q, st.name)
        Add(q.step, QName(q.questId), gain, "quest", q.questId)
    end
    for _, h in ipairs(st.handins) do
        local RM = E.RepMath
        local gain = RM and RM.Gain and RM.Gain(h.row, st.name)
        local label = (L["hand-in at %s"]):format(st.name)
        Add(h.step, label, gain, "handin")
    end
    for _, p in ipairs(st.f.places) do
        if FitsGuide(p.guide, p.step) then Add(p.step, (L["%s stop"]):format(st.name), nil, "place") end
    end
    return stops
end

-- Order stops from where you are (nearest first, improved), as Itinerary does. Pure but for positions.
function RC:Route(st, me)
    local stops = self:RouteStops(st)
    me = me or (E.Travel and E.Travel.PlayerWorld and E.Travel:PlayerWorld())
    local pts = { [0] = me }
    for i, s in ipairs(stops) do pts[i] = World(s.map, s.x, s.y) end
    local IT = E.Itinerary
    local function cost(i, j) return RC.Seconds(pts[i], pts[j]) or 1e6 end
    local order
    if IT and IT.Order then order = IT.Order(#stops, cost) else
        order = {}
        for i = 1, #stops do order[i] = i end
    end
    local out, prev, total, gain, far = {}, 0, 0, 0, false
    for _, i in ipairs(order) do
        if #out >= RC.ROUTE_MAX then break end
        local s = stops[i]
        local sec = RC.Seconds(pts[prev], pts[i])
        s.seconds = sec
        if sec then total = total + sec else far = true end
        gain = gain + (s.gain or 0)
        out[#out + 1] = s
        prev = i
    end
    return out, { seconds = total, gain = gain, far = far, left = #stops - #out }
end

local function FormatTime(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return ("%dm"):format(math.max(1, math.floor(s / 60 + 0.5)))
end

function RC:RouteLines(st)
    local route, sum = self:Route(st)
    local out = {}
    if #route == 0 then
        out[1] = (L["%s: nothing left to do that the guides place on the map."]):format(st.name)
        return out, route
    end
    out[1] = (L["%s, the quickest order from here:"]):format(st.name)
    for k, s in ipairs(route) do
        local line = ("%d. %s"):format(k, s.name)
        if s.n > 1 then line = line .. " " .. (L["(%d here)"]):format(s.n) end
        if s.gain and s.gain > 0 then line = line .. ", +" .. s.gain end
        if s.seconds then line = line .. " - " .. (L["about %s on foot"]):format(FormatTime(s.seconds)) end
        out[#out + 1] = line
    end
    local foot = sum.seconds > 0 and (L["about %s on foot, straight lines (the trip times flights and boats)"]):format(FormatTime(sum.seconds)) or nil
    local tail = {}
    if sum.gain > 0 then tail[#tail + 1] = (L["+%d reputation from amounts in the data"]):format(sum.gain) end
    if foot then tail[#tail + 1] = foot end
    if sum.far then tail[#tail + 1] = L["some stops are on another continent"] end
    if sum.left > 0 then tail[#tail + 1] = (L["%d more after these"]):format(sum.left) end
    if #tail > 0 then out[#out + 1] = table.concat(tail, "; ") .. "." end
    return out, route
end

-- Put the route on your trip (Itinerary.lua times it with flights and boats).
function RC:ToTrip(route)
    local IT = E.Itinerary
    if not (IT and IT.AddStops) then return 0 end
    local list = {}
    for _, s in ipairs(route) do list[#list + 1] = { name = s.name, map = s.map, x = s.x, y = s.y } end
    return IT:AddStops(list)
end

---------------------------------------------------------------------------
-- The activity center pages and the command
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.reputation = function(_, rows, open)
    LoadEndgame()
    local list = RC:States()
    Row(rows, L["Reputation: every faction your guides know, closest goal first"], nil,
        L["Standings come from the game; quests, hand-ins and rewards from the packs. Click a faction for the details."])
    if #list == 0 then Row(rows, L["No faction in the guides you have. The Endgame, Mounts and pets and Battlegrounds packs add them."]) end
    for _, st in ipairs(list) do
        local key = st.f.key
        Row(rows, RC.HeadLine(st), function() open("repfaction:" .. tostring(key)) end, RC.WorkLine(st))
    end
    Row(rows, L["What the next standings open: /ag reps rewards"], function() open("reprewards") end)
end

E.ActivityPages.repfaction = function(page, rows, open)
    local key = page:match("^repfaction:(.+)$")
    local f = key and (RC:Factions()[tonumber(key)] or RC:Factions()[key])
    Row(rows, L["‹ Reputation"], function() open("reputation") end)
    if not f then return end
    local st = RC:State(f)
    for _, line in ipairs(RC:Detail(st)) do Row(rows, line) end
    local g = GuideOf(st)
    if g then Row(rows, (L["Open the guide: %s"]):format(g.title), function() E:SelectGuide(g.id) end) end
    if f.id then
        Row(rows, (L["Goal: %s (click for the next standing)"]):format(L[RC.NAMES[st.goal]]), function()
            RC:SetGoal(f, st.goal % 8 + 1); open(page)
        end)
    end
    Row(rows, L["Route: the quickest order from here"], function() open("reproute:" .. tostring(f.key)) end)
end

E.ActivityPages.reproute = function(page, rows, open)
    local key = page:match("^reproute:(.+)$")
    local f = key and (RC:Factions()[tonumber(key)] or RC:Factions()[key])
    Row(rows, L["‹ Reputation"], function() open("reputation") end)
    if not f then return end
    local lines, route = RC:RouteLines(RC:State(f))
    for _, line in ipairs(lines) do Row(rows, line) end
    if #route > 0 then
        Row(rows, L["Put these stops on your trip (/ag trip)"], function()
            local n = RC:ToTrip(route)
            Say((L["%d stops added to your trip. /ag trip go starts it."]):format(n))
        end, L["The trip times each leg with your flight paths, boats and Hearthstone."])
    end
end

E.ActivityPages.reprewards = function(_, rows, open)
    Row(rows, L["‹ Reputation"], function() open("reputation") end)
    local any = false
    for _, st in ipairs(RC:States()) do
        local lines = RC:RewardLines(st)
        if #lines > 0 then
            any = true
            Row(rows, RC.HeadLine(st), function() open("repfaction:" .. tostring(st.f.key)) end)
            for _, l in ipairs(lines) do Row(rows, "   " .. l) end
        end
    end
    if not any then Row(rows, L["No rewards for your next standings in the packs you have."]) end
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
    for i, l in ipairs(lines) do
        if i == 1 then Say(l) else AetherGuide.Out("  " .. l) end
    end
end

function RC:Slash(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    LoadEndgame()
    if word == "planner" then
        local RM = E.RepMath
        if RM and RM.Show then return RM:Show() end
        return
    elseif word == "goal" then
        local name, standing = arg:match("^(.-)%s+(%S+)$")
        local f = name and RC:Find(name)
        local n = standing and RC.StandingFrom(standing)
        if not (f and n) then return Say(L["Try: /ag reps goal Stormwind exalted."]) end
        if not RC:SetGoal(f, n) then return Say(L["That faction has no id in the data, so its goal can't be kept."]) end
        return Say((L["Goal for %s: %s."]):format(RC:Name(f, RC:Read(f)), L[RC.NAMES[n]]))
    elseif word == "route" then
        local trip = arg:lower():match("%s+trip$") or arg:lower() == "trip"
        local name = arg:gsub("%s*[Tt][Rr][Ii][Pp]$", "")
        local f = name ~= "" and RC:Find(name) or (RC:States()[1] and RC:States()[1].f)
        if not f then return Say(L["Which faction? /ag reps lists them."]) end
        local lines, route = RC:RouteLines(RC:State(f))
        Print(lines)
        if trip and #route > 0 then
            Say((L["%d stops added to your trip. /ag trip go starts it."]):format(RC:ToTrip(route)))
        elseif #route > 0 then
            AetherGuide.Out("  " .. L["/ag reps route <faction> trip puts them on your trip."])
        end
        return
    elseif word == "rewards" then
        if arg ~= "" then
            local f = RC:Find(arg)
            if not f then return Say(L["Which faction? /ag reps lists them."]) end
            local st = RC:State(f)
            local lines = RC:RewardLines(st, true)
            if #lines == 0 then return Say((L["%s: no rewards in the packs you have."]):format(st.name)) end
            Say(RC.HeadLine(st))
            for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
            return
        end
        if Open("reprewards") then return end
        for _, st in ipairs(RC:States()) do
            local lines = RC:RewardLines(st)
            if #lines > 0 then
                AetherGuide.Out(RC.HeadLine(st))
                for i, l in ipairs(lines) do if i <= RC.SHOW then AetherGuide.Out("  " .. l) end end
            end
        end
        return
    elseif word ~= "" then
        local f = RC:Find(rest)
        if not f then return Say(L["Which faction? /ag reps lists them."]) end
        if Open("repfaction:" .. tostring(f.key)) then return end
        return Print(RC:Detail(RC:State(f)))
    end
    if Open("reputation") then return end
    local list = RC:States()
    if #list == 0 then return Say(L["No faction in the guides you have. The Endgame, Mounts and pets and Battlegrounds packs add them."]) end
    Say(L["Reputation, closest goal first:"])
    for i, st in ipairs(list) do
        if i > 12 then break end
        local work = RC.WorkLine(st)
        AetherGuide.Out("  " .. RC.HeadLine(st) .. (work and (" - " .. work) or ""))
    end
end

---------------------------------------------------------------------------
-- The shared layers: the Adventure Director and universal search
---------------------------------------------------------------------------
if E.RegisterOpportunitySource then
    -- Reputation worth doing now: a faction with an open goal and a quest or
    -- hand-in whose amount the data has. A hand-in you carry the items for
    -- comes first.
    E:RegisterOpportunitySource("reputation", function(ctx)
        local out = {}
        local level = ctx and ctx.level or (UnitLevel and UnitLevel("player")) or 1
        for _, st in ipairs(RC:States()) do
            if #out >= 4 then break end
            if st.left and st.left > 0 then
                local RM = E.RepMath
                local ready
                for _, h in ipairs(st.handins) do
                    local p = RM and RM.Plan and RM.Plan(st.r, st.goal, h.row, RM.Gain and RM.Gain(h.row, st.name))
                    local first = h.row.items and h.row.items[1]
                    local have = first and (C_Item and C_Item.GetItemCount or GetItemCount)
                    local n = have and tonumber(Plain(have(first[1], false))) or 0
                    if p and p.state == "ok" and first and n >= (tonumber(first[2]) or 1) then ready = h; break end
                end
                if ready then
                    out[#out + 1] = { id = "rep:handin:" .. tostring(st.f.key), kind = "reputation",
                        title = (L["Hand in for %s: you carry the items"]):format(st.name),
                        why = RC.HeadLine(st), minutes = 10, reward = 0.6, relevance = st.set and 0.9 or 0.6,
                        verified = true, command = "/ag reps " .. st.name }
                elseif #st.quests > 0 and st.questRep > 0 and level >= 50 then
                    out[#out + 1] = { id = "rep:quests:" .. tostring(st.f.key), kind = "reputation",
                        title = (L["%s: %d quests give %d"]):format(st.name, #st.quests, st.questRep),
                        why = RC.HeadLine(st), minutes = math.min(180, 10 * #st.quests), reward = math.min(1, st.questRep / math.max(1, st.left)),
                        relevance = st.set and 0.9 or 0.5, verified = true, command = "/ag reps route " .. st.name }
                end
            end
        end
        return out
    end)
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("faction", {
        search = function(query, limit)
            local out = {}
            local gameList = RC.GameList()
            for _, f in pairs(RC:Factions()) do
                local r = RC:Read(f, gameList)
                local name = RC:Name(f, r)
                if name:lower():find(query, 1, true) then
                    out[#out + 1] = { id = f.key, title = name,
                        detail = r and L[RC.NAMES[r.standing]] or L["not met yet"], command = "/ag reps " .. name }
                    if #out >= (limit or 20) then break end
                end
            end
            return out
        end,
        inspect = function(key)
            local f = RC:Factions()[tonumber(key) or key]
            return f and RC:Detail(RC:State(f)) or nil
        end,
    })
end

-- The dashboard's home: your reputation goals.
local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "reputation", order = 74, head = L["Reputation"], items = function()
        local out = {}
        for _, st in ipairs(RC:States()) do
            if #out >= 4 or not (st.left and st.left > 0) then break end
            local s = st
            out[#out + 1] = { text = ("%s %s"):format(s.name, s.r and L[RC.NAMES[s.r.standing]] or ""),
                icon = "Interface\\Icons\\INV_Misc_Note_02",
                tip = function()
                    local lines = { RC.HeadLine(s) }
                    local work = RC.WorkLine(s)
                    if work then lines[#lines + 1] = work end
                    lines[#lines + 1] = L["Click for the details."]
                    return s.name, lines
                end,
                click = function() if not Open("repfaction:" .. tostring(s.f.key)) then RC:Slash(s.name) end end }
        end
        return out
    end })
end

-- A row on the activity center's home.
E.ActivityHomeRows = E.ActivityHomeRows or {}
table.insert(E.ActivityHomeRows, function(rows, open)
    rows[#rows + 1] = { text = L["Reputation: standings, goals, routes and rewards"], onClick = function() open("reputation") end }
end)
