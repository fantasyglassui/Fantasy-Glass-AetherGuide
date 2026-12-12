-- AetherGuide/GuideGeneratorMore.lua
-- More guide drafts (8.0 phase 02), on the generator's core
-- (GuideGenerator.lua). Each one reorders what a pack already carries and
-- marks what the generator wrote itself:
--   Profession (8014)    /ag studio gen profession <name> [skill]: from your
--                        skill to the goal (the next rank by default), the
--                        recipe that gives points at each skill (ones you
--                        know and can make first, then the cheapest at the
--                        prices you've seen: ProfessionPlan.lua), with the
--                        materials and training the next rank.
--   Reputation (8015)    /ag studio gen rep <faction>: the quests, hand-ins
--                        and stops the packs carry for a faction (RepCenter.lua),
--                        nearest first, quest chains in order.
--   Collection (8016)    /ag studio gen collect <name> or goals: how to get the
--                        mounts and pets you pick (Collections.lua): their
--                        quests, the drops, vendors and reputation stops.
--   Dungeon (8017)       /ag studio gen dungeon <name>: the dungeon's quests
--                        picked up first, the pack's walkthrough, then the
--                        hand-ins.
--   Variants (8019)      /ag studio gen hardcore|speed|complete [route]:
--                        Hardcore leaves out quests the danger data rates high
--                        (elite, far over your level, dungeons, groups) and warns
--                        on medium ones; speed leaves out optional steps, quests
--                        far under the route's level and short detours;
--                        completionist makes optional steps part of the route
--                        and adds the quests the packs place in its zones.
--   Benchmark (8020)     /ag studio bench <route>[, <route> ...] and
--                        /ag studio drafts bench <n>: the same measures for
--                        every route: steps, quests, zones, zone changes,
--                        walking, experience where it's known and a time
--                        estimate (labelled as an estimate).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local GEN = E.GuideGen
if not GEN then return end

local Clean, Trim, Say = GEN.Clean, GEN.Trim, GEN.Say
local function Plain(v) return E.Plain(v) end

GEN.PROF_MAX = 300
GEN.PROF_STEPS = 60          -- recipe steps in one profession draft
GEN.GREY_UNDER = 6           -- speed: quests this many levels under the route's lowest level
GEN.DETOUR_STEPS = 3         -- speed: a zone visit this short for one quest is a detour
GEN.COMPLETE_SPAN = 3        -- completionist: quests this many levels either side of the route
GEN.BENCH_MAX = 3            -- routes side by side
-- The time model, the same numbers as the campaign's estimate tool.
GEN.TIME = { talk = 0.3, kill = 4.0, other = 1.5, zone = 6.0, flight = 3.0, hearth = 0.5, dungeon = 6.0 }

local function Side() return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil end
local function Fits(s) return E:IsStepApplicable(s) end

---------------------------------------------------------------------------
-- 8014 Profession
---------------------------------------------------------------------------
local function Recipes()
    local PD = E.ProfData
    return PD and PD.data and PD.data.recipes or nil
end

local function ItemName(id)
    local PD = E.ProfData
    return (PD and PD.ItemName and PD:ItemName(id)) or ("#" .. tostring(id))
end

-- The pack's own TRAIN_RANK step for a profession and cap, or nil.
function GEN.RankStep(guides, prof, cap)
    for _, g in pairs(guides or {}) do
        if GEN.IsSource(g.id, g, GEN.IsOwnRoute) then
            for _, s in ipairs(g.steps) do
                if s.action == "TRAIN_RANK" and s.skillName == prof and tonumber(s.skillCap) == cap then return s, g end
            end
        end
    end
end

-- The crafting plan from skill to goal: { { id, r, from, to, crafts } } and
-- the materials it takes { [item] = n }. pick(skill) returns the option
-- ProfessionPlan would make at that skill; a new part starts at each rank's
-- cap (every 75). Pure on pick.
function GEN.CraftPlan(skill, goal, pick)
    local segs, mats, s, guard = {}, {}, skill, 0
    while s < goal and guard < 1200 do
        guard = guard + 1
        local o = pick(s)
        if not o then break end
        local last = segs[#segs]
        local rank = math.floor(s / 75)
        if not last or last.id ~= o.id or last.rank ~= rank then
            last = { id = o.id, r = o.r, from = math.floor(s), to = math.floor(s), crafts = 0, learned = o.learned, rank = rank }
            segs[#segs + 1] = last
        end
        last.crafts = last.crafts + 1
        s = s + o.points
        last.to = math.min(goal, math.floor(s))
        for _, it in ipairs(o.r.reagents or {}) do mats[it[1]] = (mats[it[1]] or 0) + it[2] end
    end
    return segs, mats, s >= goal
end

function GEN:Profession(prof, goal, skill, cap)
    local PP = E.ProfessionPlan
    local recipes = Recipes()
    if not (PP and recipes) then return nil, L["This needs the Professions pack's recipe data."] end
    prof = Trim(prof)
    local name
    for _, r in pairs(recipes) do
        if type(r) == "table" and type(r.profession) == "string" and r.profession:lower() == prof:lower() then name = r.profession; break end
    end
    if not name then return nil, L["The Professions pack has no recipes for that profession."] end
    if not skill and PP.Skill then skill, cap = PP:Skill(name) end
    skill = tonumber(skill) or 1
    goal = tonumber(goal) or (PP.NextMilestone and PP.NextMilestone(skill)) or GEN.PROF_MAX
    goal = math.min(GEN.PROF_MAX, goal)
    if goal <= skill then return nil, L["You're already at that skill."] end
    local segs, mats, reached = GEN.CraftPlan(skill, goal, function(s) return PP:Options(name, s)[1] end)
    if #segs == 0 then return nil, L["The Professions pack has no recipe that gives points at your skill."] end
    local steps = {}
    -- What to bring, before the first craft.
    local list = {}
    for id, n in pairs(mats) do list[#list + 1] = { id = id, n = n } end
    table.sort(list, function(a, b) return ItemName(a.id) < ItemName(b.id) end)
    local parts = {}
    for _, m in ipairs(list) do parts[#parts + 1] = ("%d %s"):format(m.n, ItemName(m.id)) end
    local shopping = (L["Get the materials: %s."]):format(table.concat(parts, ", "))
    local all = E:GetAllGuides() or {}
    local sources = {}
    -- Your cap now: what the game says, or the rank your skill is in.
    cap = tonumber(cap)
    if not cap then cap = 75; while cap < skill do cap = cap + 75 end end
    for _, seg in ipairs(segs) do
        if #steps >= GEN.PROF_STEPS then break end
        while seg.to > cap and cap < GEN.PROF_MAX do
            local s, g = GEN.RankStep(all, name, cap + 75)
            if s then
                steps[#steps + 1] = GEN.CopyStep(s, g); sources[#sources + 1] = g
            else
                steps[#steps + 1] = GEN.Written({ action = "TRAIN_RANK", skillName = name, skillCap = cap + 75,
                    note = (L["Train %s at a trainer so your skill can go past %d."]):format(name, cap) })
            end
            cap = cap + 75
        end
        if seg.learned == false then
            steps[#steps + 1] = GEN.Written({ action = "LEARN_RECIPE", recipeId = tonumber(seg.id), skillName = name,
                note = (L["Learn %s first (you don't know it yet)."]):format(Clean(seg.r.name)) })
        end
        local uses = {}
        for _, it in ipairs(seg.r.reagents or {}) do uses[#uses + 1] = ("%d %s"):format(it[2], ItemName(it[1])) end
        local text = (L["Make %s until %s reaches %d (about %d crafts). Each uses %s."]):format(Clean(seg.r.name), name,
            seg.to, seg.crafts, table.concat(uses, ", "))
        -- The shopping list goes on the first craft (steps with no place can't be checklists).
        if shopping then text = shopping .. " " .. text; shopping = nil end
        steps[#steps + 1] = { action = "SKILL_TARGET", skillName = name, skillTarget = math.max(1, seg.to), recipeId = tonumber(seg.id),
            drafted = true, note = text }
    end
    local note = L["Recipes and materials from the Professions pack; the order uses the recipes you know, your bags and the prices you've seen."]
    if not reached then note = note .. " " .. L["The pack's recipes stop before the goal."] end
    return GEN.NewDraft(steps, { kind = "profession", title = (L["%s %d-%d"]):format(name, skill, goal), side = Side(),
        sources = sources, note = note, minLevel = 1, maxLevel = 60 })
end

GEN.RegisterKind("profession", function(arg)
    local prof, goal = Trim(arg):match("^(.-)%s*(%d*)$")
    if not prof or prof == "" then return nil, L["Name a profession: /ag studio gen profession tailoring 150."] end
    return GEN:Profession(prof, tonumber(goal))
end, L["/ag studio gen profession <name> [skill]: what to make from your skill to the goal"])

---------------------------------------------------------------------------
-- 8015 Reputation
---------------------------------------------------------------------------
function GEN:Reputation(text)
    local RC = E.RepCenter
    if not (RC and RC.Find) then return nil, L["The reputation center isn't loaded."] end
    local f = RC:Find(text)
    if not f then return nil, L["No loaded pack has a route for that faction. /ag reps lists the ones that do."] end
    local st = RC:State(f)
    local who = GEN.Me()
    local pool = GEN:LivePool(who.side)
    local want, extras = {}, {}
    for _, q in ipairs(st.quests) do
        if pool[q.questId] then want[q.questId] = true else extras[#extras + 1] = { step = q.step, guide = q.guide } end
    end
    for _, u in ipairs(f.unlocks or {}) do
        if pool[u.questId] and not who.done(u.questId) then want[u.questId] = true end
    end
    for _, h in ipairs(st.handins) do extras[#extras + 1] = { step = h.step, guide = h.guide } end
    for _, p in ipairs(f.places or {}) do
        if Fits(p.step) and (not p.guide.faction or p.guide.faction == "Both" or p.guide.faction == who.side) then
            extras[#extras + 1] = { step = p.step, guide = p.guide }
        end
    end
    local entries = GEN.SortedEntries(pool, function(q) return want[q] end)
    GEN.Cap(entries)
    local name = RC:Name(f, st.r)
    local note = L["The faction's quests, hand-ins and stops from the loaded packs. Quests that need a standing keep that condition."]
    if st.unknown and st.unknown > 0 then note = note .. " " .. (L["%d quests give an amount the data doesn't have."]):format(st.unknown) end
    return GEN.Build(entries, { kind = "rep", title = (L["%s reputation"]):format(Clean(name)), who = who, personal = true,
        side = who.side, note = note, extras = extras })
end

GEN.RegisterKind("rep", function(arg)
    if Trim(arg) == "" then return nil, L["Name a faction: /ag studio gen rep <faction>."] end
    return GEN:Reputation(arg)
end, L["/ag studio gen rep <faction>: the faction's quests and hand-ins in order"])

---------------------------------------------------------------------------
-- 8016 Collection
---------------------------------------------------------------------------
-- entries: Collections.lua entries. Returns a draft or nil and why.
function GEN:Collection(list, title)
    if #list == 0 then return nil, L["Pick a mount or pet: /ag collect lists them; /ag studio gen collect <name> or goals."] end
    local who = GEN.Me()
    local pool = GEN:LivePool(who.side)
    local want, extras, notes = {}, {}, {}
    for _, e in ipairs(list) do
        local any = false
        for _, q in ipairs(e.quests or {}) do
            local id = tonumber(q.id)
            if id and pool[id] and Fits(q.step) then want[id] = true; any = true end
        end
        if not any and e.step then extras[#extras + 1] = { step = e.step, guide = e.guide } end
        if e.how == "reputation" and e.rep then
            notes[#notes + 1] = (L["%s needs standing %d with faction %d: /ag studio gen rep makes that route."]):format(
                Clean(e.name or "?"), tonumber(e.rep.standing) or 8, tonumber(e.rep.factionId) or 0)
        end
    end
    -- The quests these need first come along.
    local entries = {}
    local queue = {}
    for q in pairs(want) do queue[#queue + 1] = q end
    local seen = {}
    while #queue > 0 do
        local q = table.remove(queue)
        if not seen[q] and pool[q] then
            seen[q] = true
            entries[#entries + 1] = pool[q]
            for _, p in ipairs(GEN.Missing(pool[q], {}, who.done)) do if not seen[p] then queue[#queue + 1] = p end end
        end
    end
    table.sort(entries, function(a, b) return a.q < b.q end)
    GEN.Cap(entries)
    local note = L["How to get them, from the Mounts and pets pack: quests in order, drops, vendors and reputation stops. Drop chances aren't in the data."]
    if #notes > 0 then note = note .. " " .. table.concat(notes, " ") end
    return GEN.Build(entries, { kind = "collect", title = title, who = who, personal = true, side = who.side, extras = extras, note = note })
end

GEN.RegisterKind("collect", function(arg)
    local CO = E.Collections
    if not CO then return nil, L["The collections planner isn't loaded."] end
    if CO.Ensure then CO:Ensure() end
    arg = Trim(arg)
    if arg:lower() == "goals" or arg == "" then
        local rows = CO:GoalRows()
        local list = {}
        for _, r in ipairs(rows) do if not r.have then list[#list + 1] = r.e end end
        return GEN:Collection(list, L["My collection goals"])
    end
    local e = CO:Pick(arg)
    if not e then return nil, L["Pick a mount or pet: /ag collect lists them; /ag studio gen collect <name> or goals."] end
    return GEN:Collection({ e }, Clean(CO.Name(e)))
end, L["/ag studio gen collect <name> or goals: how to get the mounts and pets you pick"])

---------------------------------------------------------------------------
-- 8017 Dungeon
---------------------------------------------------------------------------
local function SameDungeon(a, b)
    a = tostring(a or ""):lower():gsub("^the ", "")
    b = tostring(b or ""):lower():gsub("^the ", "")
    return a ~= "" and a == b
end

-- The dungeon's quests in the pool: entries whose steps name it. Pure.
function GEN.DungeonEntries(pool, name)
    local out = {}
    for _, e in pairs(pool) do
        local hit = e.accept and SameDungeon(e.accept.step.dungeon, name)
        for _, c in ipairs(e.complete or {}) do if SameDungeon(c.step.dungeon, name) then hit = true end end
        if e.turnin and SameDungeon(e.turnin.step.dungeon, name) then hit = true end
        if hit then out[#out + 1] = e end
    end
    table.sort(out, function(a, b) return a.q < b.q end)
    return out
end

function GEN:Dungeon(text, pool, wt)
    text = Trim(text)
    if text == "" then return nil, L["Name a dungeon: /ag studio gen dungeon <name>."] end
    local DD = E.DungeonData
    wt = wt or (DD and DD.GuideFor and DD:GuideFor(text))
    local name = wt and (wt.dungeon or wt.title) or text
    local who = GEN.Me()
    pool = pool or GEN:LivePool(who.side)
    local entries = GEN.DungeonEntries(pool, name)
    if #entries == 0 and not SameDungeon(name, text) then entries = GEN.DungeonEntries(pool, text) end
    local look = GEN.Look(who, true)
    -- Pick-ups first, the run, then the objectives and hand-ins.
    local picks, rest = {}, {}
    for _, e in ipairs(entries) do
        picks[#picks + 1] = { q = e.q, accept = e.accept, complete = {} }
        rest[#rest + 1] = { q = e.q, complete = e.complete, turnin = e.turnin }
    end
    local steps, sources, seen = {}, {}, {}
    local function Use(list)
        local s, src = GEN.StepsFrom(list, nil)
        for _, x in ipairs(s) do if not x.drafted or x.action ~= "TRAVEL" or #steps == 0 then steps[#steps + 1] = x end end
        for _, g in ipairs(src) do if not seen[g.id] then seen[g.id] = true; sources[#sources + 1] = g end end
    end
    Use(GEN.Stops(picks, look, who.start))
    local extra
    if wt then
        for _, s in ipairs(wt.steps) do steps[#steps + 1] = GEN.CopyStep(s, wt, { bossIndex = true }) end
        if not seen[wt.id] then seen[wt.id] = true; sources[#sources + 1] = wt end
        extra = { kind = "walkthrough", bosses = E:CopyRouteData(wt.bosses or {}), dungeon = wt.dungeon }
    end
    -- After the run: objectives (done inside) and hand-ins; a quest you
    -- haven't picked up isn't handed in.
    local doneLook = { done = look.done, onQuest = function() return true end, complete = look.complete, pre = look.pre, level = look.level }
    Use(GEN.Stops(rest, doneLook, nil))
    if #steps == 0 then return nil, L["No loaded pack has quests or a walkthrough for that dungeon."] end
    local note = wt and L["The dungeon's quests from the loaded packs and the Dungeons and classes pack's walkthrough."]
        or L["The dungeon's quests from the loaded packs. There's no walkthrough for it loaded."]
    return GEN.NewDraft(steps, { kind = "dungeon", title = Clean(name), side = who.side, sources = sources, note = note,
        minLevel = wt and wt.minLevel, maxLevel = wt and wt.maxLevel, extra = extra })
end

GEN.RegisterKind("dungeon", function(arg) return GEN:Dungeon(arg) end,
    L["/ag studio gen dungeon <name>: its quests, the walkthrough and the hand-ins"])

---------------------------------------------------------------------------
-- 8019 Variants: Hardcore, speed, completionist
---------------------------------------------------------------------------
local function QuestLevelOf(s, g)
    local q = tonumber(s.questId)
    local lvl = q and q > 0 and (GEN.QuestLevel(q))
    return lvl or tonumber(s.level) or tonumber(s.minLevel) or tonumber(g.minLevel) or 1
end

-- Quests that need a left-out quest go too. Pure.
local function Closure(g, drop)
    for _ = 1, 10 do
        local more = false
        for _, s in ipairs(g.steps) do
            local q = tonumber(s.questId)
            if q and q > 0 and not drop[q] and s.action == "ACCEPT" and type(s.pre) == "table" then
                local need, have = tonumber(s.preNeed) or #s.pre, 0
                for _, p in ipairs(s.pre) do if not drop[tonumber(p)] then have = have + 1 end end
                if have < need then drop[q] = L["it needs a quest left out"]; more = true end
            end
        end
        if not more then break end
    end
    return drop
end

GEN.Closure = Closure

local function Copy(g)
    local keep = { choice = true, bossIndex = true }
    local steps = {}
    for _, s in ipairs(g.steps) do steps[#steps + 1] = GEN.CopyStep(s, g, keep) end
    return steps
end

local function VariantDraft(g, steps, kind, title, note)
    local extra = { choices = g.choices and E:CopyRouteData(g.choices) or nil }
    if g.kind == "walkthrough" then extra.kind, extra.bosses, extra.dungeon = "walkthrough", E:CopyRouteData(g.bosses or {}), g.dungeon end
    return GEN.NewDraft(steps, { kind = kind, title = ("%s (%s)"):format(Clean(g.title or g.id), title), side = g.faction,
        sources = { g }, note = note, minLevel = g.minLevel, maxLevel = g.maxLevel, extra = extra })
end

-- Danger for a step at the route's level (StepDanger.lua). Returns rating, reasons.
function GEN.Danger(s, level)
    local SD = E.StepDanger
    if not (SD and SD.Score) then return "low", {} end
    local points, why = SD.Score(s, level, SD.Risk and SD:Risk(s) or nil)
    return SD.Rating(points), why
end

-- Hardcore: quests rated high left out, medium ones warned. danger(step,
-- level) -> rating, reasons (for tests).
function GEN.Hardcore(g, danger)
    danger = danger or GEN.Danger
    local drop, warn = {}, {}
    for _, s in ipairs(g.steps) do
        local q = tonumber(s.questId)
        if q and q > 0 and not drop[q] then
            local rating, why = danger(s, QuestLevelOf(s, g))
            if rating == "high" then drop[q] = table.concat(why or {}, ", ")
            elseif rating == "medium" then warn[q] = table.concat(why or {}, ", ") end
        end
    end
    Closure(g, drop)
    local steps, cut = {}, 0
    for _, s in ipairs(Copy(g)) do
        local q = tonumber(s.questId)
        if (q and drop[q]) or (s.optional and (s.dungeon or (tonumber(s.groupSize) or 1) > 1)) then
            cut = cut + 1
        else
            if q and warn[q] and warn[q] ~= "" then
                s.warn = (s.warn and (s.warn .. " ") or "") .. (L["Hardcore: take care (%s)."]):format(warn[q])
            end
            steps[#steps + 1] = s
        end
    end
    local n = 0
    for _ in pairs(drop) do n = n + 1 end
    return VariantDraft(g, steps, "hardcore", L["Hardcore"], (L["%d quests left out as too dangerous by the danger data, %d steps in all. The danger data isn't complete: a step it rates low can still be risky."]):format(n, cut))
end

-- Speed: optional steps, quests far under the route's level and short
-- one-quest detours to another zone left out.
function GEN.Speed(g)
    local drop = {}
    local low = (tonumber(g.minLevel) or 1) - GEN.GREY_UNDER
    for _, s in ipairs(g.steps) do
        local q = tonumber(s.questId)
        if q and q > 0 and s.action == "ACCEPT" then
            local lvl = GEN.QuestLevel(q)
            if lvl and lvl <= low then drop[q] = L["far under the route's level"] end
        end
    end
    -- Zone visits: a run of steps on one map, between other maps.
    local runs, cur = {}, nil
    for i, s in ipairs(g.steps) do
        local m = tonumber(s.zoneMapId)
        if m then
            if not cur or cur.map ~= m then cur = { map = m, from = i, to = i, quests = {} }; runs[#runs + 1] = cur end
            cur.to = i
            local q = tonumber(s.questId)
            if q and q > 0 then cur.quests[q] = true end
        end
    end
    local visits = {}
    for _, r in ipairs(runs) do visits[r.map] = (visits[r.map] or 0) + 1 end
    for k, r in ipairs(runs) do
        local count, only = 0, nil
        for q in pairs(r.quests) do count = count + 1; only = q end
        if k > 1 and k < #runs and count == 1 and r.to - r.from + 1 <= GEN.DETOUR_STEPS and runs[k - 1].map == runs[k + 1].map then
            -- Leave it out only if the quest has no steps anywhere else.
            local elsewhere = false
            for i, s in ipairs(g.steps) do
                if (i < r.from or i > r.to) and tonumber(s.questId) == only then elsewhere = true; break end
            end
            if not elsewhere then drop[only] = L["a short detour"] end
        end
    end
    Closure(g, drop)
    local steps, cut = {}, 0
    for _, s in ipairs(Copy(g)) do
        local q = tonumber(s.questId)
        if s.optional or (q and drop[q]) then cut = cut + 1 else steps[#steps + 1] = s end
    end
    -- A travel step straight after another to the same zone is one too many.
    for i = #steps, 2, -1 do
        local a, b = steps[i - 1], steps[i]
        if a.action == "TRAVEL" and b.action == "TRAVEL" and a.zoneMapId == b.zoneMapId and not a.questId and not b.questId then
            table.remove(steps, i - 1); cut = cut + 1
        end
    end
    local n = 0
    for _ in pairs(drop) do n = n + 1 end
    return VariantDraft(g, steps, "speed", L["speed"], (L["%d steps left out: optional steps, %d quests far under the route's level or on short detours."]):format(cut, n))
end

-- Completionist: optional steps become part of the route (dungeon and group
-- steps stay optional), and the quests the packs place in the route's zones
-- at its levels that it doesn't have are added after its last visit there.
function GEN.Complete(g, pool, done)
    done = done or function() return false end
    local have, lastOn = {}, {}
    for i, s in ipairs(g.steps) do
        local q = tonumber(s.questId)
        if q and q > 0 then have[q] = true end
        local m = tonumber(s.zoneMapId)
        if m then lastOn[m] = i end
    end
    local lo, hi = (tonumber(g.minLevel) or 1) - GEN.COMPLETE_SPAN, (tonumber(g.maxLevel) or 60) + GEN.COMPLETE_SPAN
    local byMap = {}
    for q, e in pairs(pool or {}) do
        local m = e.accept and tonumber(e.accept.step.zoneMapId)
        if m and lastOn[m] and not have[q] then
            local lvl = GEN.QuestLevel(q, e)
            if lvl and lvl >= lo and lvl <= hi then
                byMap[m] = byMap[m] or {}
                table.insert(byMap[m], e)
            end
        end
    end
    local inGuide = function(q) return have[q] or done(q) end
    local insertAt, added = {}, 0
    for m, list in pairs(byMap) do
        table.sort(list, function(a, b) return a.q < b.q end)
        local kept = GEN.KeepReachable(list, inGuide)
        if #kept > 0 then
            local last = g.steps[lastOn[m]]
            local stops = GEN.Stops(kept, GEN.Look({}, false), { map = m, x = last.x, y = last.y })
            local steps = GEN.StepsFrom(stops, { map = m })
            insertAt[lastOn[m]] = steps
            added = added + #kept
        end
    end
    local steps = {}
    for i, s in ipairs(Copy(g)) do
        if s.optional and not s.dungeon and (tonumber(s.groupSize) or 1) <= 1 then s.optional = nil end
        steps[#steps + 1] = s
        for _, x in ipairs(insertAt[i] or {}) do steps[#steps + 1] = x end
    end
    return VariantDraft(g, steps, "complete", L["completionist"], (L["Optional steps are part of the route, and %d quests the loaded packs place in its zones are added."]):format(added))
end

local function VariantKind(word, build)
    GEN.RegisterKind(word, function(arg)
        local SP = E.StudioPro
        local g = SP and SP.FindRoute and SP.FindRoute(arg) or E:GetActiveGuide()
        if not g then return nil, L["That route isn't loaded."] end
        if GEN.Unreviewed(g) then return nil, L["Review the draft first: a variant of an unreviewed draft would be a guess on a guess."] end
        return build(g)
    end, (L["/ag studio gen %s [route]: a %s version of a route"]):format(word, word))
end
VariantKind("hardcore", function(g) return GEN.Hardcore(g) end)
VariantKind("speed", function(g) return GEN.Speed(g) end)
VariantKind("complete", function(g)
    local me = GEN.Me()
    return GEN.Complete(g, GEN:LivePool(g.faction ~= "Both" and g.faction or me.side), nil)
end)

---------------------------------------------------------------------------
-- 8020 Benchmark: one set of measures for any route
---------------------------------------------------------------------------
local function NoteKill(note)
    local n = tostring(note or ""):lower()
    return n:find("kill ", 1, true) or n:find("collect ", 1, true) or n:find("slay ", 1, true)
end

-- Measures for a route. opts = { worldPos(step) -> cont, x, y (yards),
-- speed (yards a second), xp(q, level) -> xp, how }. Pure on opts.
-- { steps, quests, zones, zoneChanges, yards, walkMinutes, xp = { total,
-- learned, estimated, unknown }, minutes, written }
function GEN.Measure(g, opts)
    opts = opts or {}
    local T = GEN.TIME
    local m = { steps = 0, quests = 0, zones = 0, zoneChanges = 0, yards = 0, walkMinutes = 0, minutes = 0, written = 0,
        xp = { total = 0, learned = 0, estimated = 0, unknown = 0 }, flights = 0 }
    local quests, zones, prevMap, prevPos, freeMove = {}, {}, nil, nil, false
    local level = tonumber(g.minLevel) or 1
    local speed = tonumber(opts.speed) or 7
    for _, s in ipairs(g.steps or {}) do
        m.steps = m.steps + 1
        if s.drafted then m.written = m.written + 1 end
        local q = tonumber(s.questId)
        if q and q > 0 and not quests[q] then quests[q] = true; m.quests = m.quests + 1 end
        local map = tonumber(s.zoneMapId)
        if map and map > 0 then
            if not zones[map] then zones[map] = true; m.zones = m.zones + 1 end
            if prevMap and map ~= prevMap then
                m.zoneChanges = m.zoneChanges + 1
                if not freeMove then m.minutes = m.minutes + T.zone end
            end
            prevMap = map
        end
        if opts.worldPos then
            local cont, x, y = opts.worldPos(s)
            if cont then
                if prevPos and prevPos.cont == cont and map == prevPos.map then
                    local d = math.sqrt((x - prevPos.x) ^ 2 + (y - prevPos.y) ^ 2)
                    m.yards = m.yards + d
                end
                prevPos = { cont = cont, x = x, y = y, map = map }
            end
        end
        freeMove = false
        local a = s.action
        if a == "ACCEPT" or a == "TURNIN" or a == "TRAIN" or a == "BUY" or a == "TRAIN_RANK" then m.minutes = m.minutes + T.talk
        elseif a == "COMPLETE" then
            m.minutes = m.minutes + ((s.dungeon and T.dungeon) or (NoteKill(s.note) and T.kill) or T.other)
        elseif a == "FLY" then m.minutes = m.minutes + T.talk + T.flight; m.flights = m.flights + 1; freeMove = true
        elseif a == "HEARTH" then m.minutes = m.minutes + T.hearth; freeMove = true end
        if a == "TURNIN" and q and q > 0 and opts.xp then
            local gain, how = opts.xp(q, level)
            if gain then
                m.xp.total = m.xp.total + gain
                if how == "learned" then m.xp.learned = m.xp.learned + 1 else m.xp.estimated = m.xp.estimated + 1 end
            else
                m.xp.unknown = m.xp.unknown + 1
            end
        end
    end
    m.walkMinutes = m.yards / speed / 60
    m.minutes = m.minutes + m.walkMinutes
    return m
end

function GEN.LiveMeasure(g)
    local QXP = E.QuestXP
    local speed = E.Travel and E.Travel.Speed and E.Travel:Speed() or 7
    return GEN.Measure(g, {
        speed = speed,
        worldPos = function(s) if E.GetStepWorldPos then return E:GetStepWorldPos(s) end end,
        xp = QXP and QXP.ForQuest and function(q, level) return QXP:ForQuest(q, level) end or nil,
    })
end

local function Hours(minutes)
    if minutes >= 90 then return (L["%.1f hours"]):format(minutes / 60) end
    return (L["%d minutes"]):format(math.floor(minutes + 0.5))
end

function GEN.MeasureLines(g, m)
    local out = {}
    out[#out + 1] = E:ThemeText("|cffffd966") .. Clean(g.title or g.id) .. "|r"
    if GEN.Unreviewed(g) then out[#out + 1] = L["Generated draft, not reviewed"] end
    out[#out + 1] = (L["%d steps, %d quests"]):format(m.steps, m.quests)
    out[#out + 1] = (L["%d zones, %d zone changes, %d flights"]):format(m.zones, m.zoneChanges, m.flights)
    out[#out + 1] = (L["Walking: about %d yards in straight lines"]):format(math.floor(m.yards + 0.5))
    if m.xp.learned + m.xp.estimated > 0 then
        out[#out + 1] = (L["Experience: %d from %d hand-ins (%d from your own hand-ins, %d estimated, %d unknown)"]):format(
            m.xp.total, m.xp.learned + m.xp.estimated, m.xp.learned, m.xp.estimated, m.xp.unknown)
    else
        out[#out + 1] = L["Experience: not known yet (it's learned from your hand-ins)"]
    end
    out[#out + 1] = (L["Time: %s (%s)"]):format(Hours(m.minutes), E:ConfidenceLabel(0.5))
    if m.written > 0 then out[#out + 1] = (L["%d steps written by the generator"]):format(m.written) end
    return out
end

function GEN:Bench(routes)
    local cols, results = {}, {}
    for i, g in ipairs(routes) do
        if i > GEN.BENCH_MAX then break end
        local m = GEN.LiveMeasure(g)
        results[#results + 1] = m
        cols[#cols + 1] = GEN.MeasureLines(g, m)
    end
    local SP = E.StudioPro
    if SP and SP.Show then SP.Show("AetherGuideBench", L["Compare routes"], cols) end
    Say(L["the same measures for each route. Time is an estimate: walking in straight lines at your speed, a flat time a step and a zone change; your own play will differ."])
    return results, cols
end

function GEN:BenchCommand(arg)
    local SP = E.StudioPro
    local routes = {}
    for part in (tostring(arg or "") .. ","):gmatch("([^,]*),") do
        part = Trim(part)
        if part ~= "" then
            local g = SP and SP.FindRoute and SP.FindRoute(part, false)
            if not g then return Say((L["That route isn't loaded: %s"]):format(Clean(part))) end
            routes[#routes + 1] = g
        end
    end
    if #routes == 0 then
        local g = E:GetActiveGuide()
        if g then routes[1] = g end
    end
    if #routes == 0 then return Say(L["Name routes to compare: /ag studio bench <route>, <route>."]) end
    return GEN:Bench(routes)
end

-- A draft against the routes it came from.
function GEN:BenchDraft(g)
    local routes = { g }
    for _, id in ipairs(g.generated and g.generated.sources or {}) do
        local src = E:GetGuide(id)
        if src then routes[#routes + 1] = src end
        if #routes >= GEN.BENCH_MAX then break end
    end
    return GEN:Bench(routes)
end
