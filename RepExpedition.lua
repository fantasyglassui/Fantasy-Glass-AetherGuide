-- AetherGuide/RepExpedition.lua
-- Complete reputation expedition generator (8.2 phase 20, 8200): a draft
-- guide for one faction in stages, on the guide generator (GuideGenerator.lua,
-- like /ag studio gen rep) and the reputation facts (RepFacts.lua):
--   1. Introduction: the first quests that give its reputation (when you
--      haven't met it or are under Friendly), with what they need first.
--   2. Quests: every one-time quest the loaded packs place that gives it,
--      and the quests a standing up to your goal opens.
--   3. Hand-ins: the repeatable hand-in stops, each with how many times to
--      hand in (and the items) to reach your goal, from the simulator.
--   4. Rewards: the vendor stops for what your goal opens.
-- Every stage starts with a step that says which stage it is; steps the
-- generator wrote are marked, the rest are copied from the packs. The draft
-- is checked before it's saved: it must read back as a route (the generator's
-- own check), the guide checks give it a score, and quests documented to
-- lower another faction are named in its note.
--   /ag studio gen expedition <faction> [standing]   (also /ag reps expedition)
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local GEN, RF, RC = E.GuideGen, E.RepFacts, E.RepCenter
if not (GEN and RF and RC) then return end

local EX = {}
E.RepExpedition = EX
EX.DEPTH = 10            -- prerequisite rounds pulled into a stage
EX.INTRO = 2             -- first quests in the introduction stage

local Clean, Trim = GEN.Clean, GEN.Trim
local NAMES = RF.NAMES
local function SName(s) return L[NAMES[s] or "Neutral"] end
local function Fits(s) return E:IsStepApplicable(s) end

-- Add a quest and the prerequisites the pool places that aren't done yet.
-- Pure on pool and done.
function EX.WithPrereqs(qs, pool, done, used)
    local want = {}
    local function Add(q, depth)
        if want[q] or used[q] or depth > EX.DEPTH or done(q) then return end
        local e = pool[q]
        if not e then return end
        want[q] = true
        for _, p in ipairs(GEN.Missing(e, {}, function() return false end)) do Add(p, depth + 1) end
    end
    for _, q in ipairs(qs) do Add(tonumber(q), 0) end
    return want
end

-- One stage's steps: a written step saying the stage (its note is filled in
-- once the stages are counted), then the stops in order. Returns steps,
-- sources, the last stop (the next stage starts there).
function EX.Stage(label, entries, extras, look, start)
    local stops = GEN.Stops(entries, look, start, extras)
    if #stops == 0 then return {}, {}, start end
    local steps, sources = GEN.StepsFrom(stops, start)
    local first = stops[1]
    table.insert(steps, 1, GEN.Written({ action = "CHECKLIST", optional = true, zoneMapId = first.map, x = first.x, y = first.y,
        note = label }))
    local last = stops[#stops]
    return steps, sources, { map = last.map, x = last.x, y = last.y }
end

function EX:Make(hit, goal)
    if not hit then return nil, L["No faction by that name in the packs or the reference data. /ag reps lists them."] end
    RF.Data(true)
    RF.Forget()
    local RM = E.RepMastery
    local who = GEN.Me()
    local pool = GEN:LivePool(who.side)
    local look = GEN.Look(who, true)
    local r = RM and RM.Read(hit) or nil
    goal = goal or (RM and RM.Goal(hit)) or 8
    local name = hit.name
    local used, steps, sources, srcSeen, notes, heads = {}, {}, {}, {}, {}, {}
    local start = who.start
    local function Take(want)
        local entries = GEN.SortedEntries(pool, function(q) return want[q] end)
        local cut = GEN.Cap(entries)
        if cut > 0 then notes[#notes + 1] = (L["%d more quests left out (a draft holds %d)."]):format(cut, GEN.MAX_QUESTS) end
        for _, e in ipairs(entries) do used[e.q] = true end
        return entries
    end
    local function Put(label, entries, extras)
        if #entries == 0 and #(extras or {}) == 0 then return end
        local s, src, last = EX.Stage(label, entries, extras, look, start)
        if #s == 0 then return end
        heads[#heads + 1] = s[1]
        for _, x in ipairs(s) do steps[#steps + 1] = x end
        for _, g in ipairs(src) do if not srcSeen[g.id] then srcSeen[g.id] = true; sources[#sources + 1] = g end end
        start = last
    end
    -- 1. Introduction.
    if not r or r.standing < 5 then
        local intro = RF:Intro(hit.fid)
        local qs, missing = {}, 0
        for _, q in ipairs(intro.first) do
            if not pool[q.q] then missing = missing + 1 elseif #qs < EX.INTRO then qs[#qs + 1] = q.q end
        end
        Put(L["meet the faction"], Take(EX.WithPrereqs(qs, pool, who.done, used)), nil)
        if missing > 0 then notes[#notes + 1] = (L["%d of its first quests aren't in a loaded pack (/ag reps intro names them)."]):format(missing) end
    end
    -- 2. One-time quests and the ones a standing opens.
    local qs = {}
    for _, q in ipairs(RF:QuestsFor(hit.fid, name)) do if pool[q.q] then qs[#qs + 1] = q.q end end
    local f = hit.f
    for _, u in ipairs(f and f.unlocks or {}) do if u.standing <= goal and pool[u.questId] then qs[#qs + 1] = u.questId end end
    local t = RF:Index()[hit.fid]
    for _, u in ipairs(t and t.unlocks or {}) do if u.standing <= goal and pool[u.q] then qs[#qs + 1] = u.q end end
    Put(L["quests"], Take(EX.WithPrereqs(qs, pool, who.done, used)), nil)
    -- 3. Hand-ins: how many to the goal, from the simulator.
    local extras = {}
    local plan = RF:PlanFor(hit.fid, name, r)
    local sim = r and RF.Simulate(r, goal, plan) or nil
    local last = sim and sim.milestones[#sim.milestones]
    for _, h in ipairs(RF:RepeatsFor(hit.fid, name)) do
        local s = h.step
        if s and s.zoneMapId and s.x and s.y and (not h.guide or RC.FitsGuide(h.guide, s)) then
            extras[#extras + 1] = { step = s, guide = h.guide }
            local best = plan.handin
            if best and best.label == h.label and best.q == h.q and last and last.handins > 0 then
                local items = {}
                for _, it in ipairs(last.items) do items[#items + 1] = ("%d %s"):format(it.n, E.ItemName and E:ItemName(it.id) or ("#" .. it.id)) end
                local note = (L["Hand in %s about %d times to reach %s."]):format(h.label, last.handins, SName(goal))
                if #items > 0 then note = note .. " " .. (L["That takes %s."]):format(table.concat(items, ", ")) end
                extras[#extras + 1] = { step = GEN.Written({ action = "REPUTATION", optional = true, zoneMapId = s.zoneMapId, x = s.x, y = s.y,
                    factionId = hit.fid, standing = goal,
                    note = note }) }
            end
        end
    end
    -- Repeatable quests a pack places come along once.
    local rq = {}
    for _, h in ipairs(RF:RepeatsFor(hit.fid, name)) do if h.q and not h.step and pool[tonumber(h.q)] then rq[#rq + 1] = tonumber(h.q) end end
    Put(L["repeatable hand-ins"], Take(EX.WithPrereqs(rq, pool, function() return false end, used)), extras)
    -- 4. Rewards up to the goal.
    local rewards = {}
    for _, w in ipairs(f and f.rewards or {}) do
        if (not w.standing or w.standing <= goal) and RC.FitsGuide(w.guide, w.step) and w.step.zoneMapId then
            rewards[#rewards + 1] = { step = w.step, guide = w.guide }
        end
    end
    Put(L["rewards"], {}, rewards)
    if #steps == 0 then return nil, (L["The loaded packs place nothing for %s."]):format(Clean(name)) end
    local stageN = #heads
    for i, h in ipairs(heads) do h.note = (L["Stage %d of %d: %s"]):format(i, stageN, h.note) end
    -- Checks: quests here that lower another faction.
    local hurts = {}
    for _, s in ipairs(steps) do
        if s.action == "TURNIN" and s.questId then
            for _, x in ipairs(RF.Effects(s.questId)) do if x.amount < 0 then hurts[x.name] = (hurts[x.name] or 0) + x.amount end end
        end
    end
    for n, a in pairs(hurts) do notes[#notes + 1] = (L["Quests here lower %s (%d in all)."]):format(Clean(n), a) end
    local note = (L["%s to %s in %d stages, from the loaded packs and the reference data."]):format(Clean(name), SName(goal), stageN)
    if #notes > 0 then note = note .. " " .. table.concat(notes, " ") end
    local g, err = GEN.NewDraft(steps, { kind = "expedition", title = (L["%s expedition"]):format(Clean(name)), side = who.side,
        sources = sources, note = note })
    if not g then return nil, err end
    if E.GuideScore then
        local ok, score = pcall(E.GuideScore, E, g)
        if ok and tonumber(score) then g.generated.note = g.generated.note .. " " .. (L["Guide checks: %d of 100."]):format(score) end
    end
    g.generated.stages = stageN
    return g
end

GEN.RegisterKind("expedition", function(arg)
    if Trim(arg) == "" then return nil, L["Name a faction: /ag studio gen expedition <faction> [standing]."] end
    local RM = E.RepMastery
    local hit, n
    if RM and RM.ParseFactionStanding then hit, n = RM.ParseFactionStanding(arg) else hit = RF:Find(arg) end
    return EX:Make(hit, n)
end, L["/ag studio gen expedition <faction> [standing]: a reputation guide in stages, from meeting the faction to its rewards"])
