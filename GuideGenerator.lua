-- AetherGuide/GuideGenerator.lua
-- Guide drafts made for you (8.0 phase 02), from what the loaded route packs
-- already know. Nothing is invented: every quest step in a draft is a copy of
-- a step from a pack's route (its quest, place, note and who it's for), put
-- in a new order; the few steps the generator writes itself (going to the
-- next zone, a shopping list, training the next rank) are marked as such.
-- A draft is labelled as made by the generator until you mark it reviewed,
-- and it can't be published before that.
--   Dynamic generator (8011)   /ag studio gen quests <id, id, ...>: a draft
--                              for any quests the packs place, with what they
--                              need first.
--   Personal leveling (8012)   /ag studio gen leveling [from-to]: the quests
--                              this character can take at these levels, in
--                              zone order, using each step's own conditions
--                              (class, race, side, reputation, prerequisites).
--   Zone plan (8013)           /ag studio gen zone [zone] [all]: every quest a
--                              pack places in the zone, nearest first, chains
--                              in order (zone mastery's ordering, ZoneRoute.lua).
--   Your drafts                /ag studio drafts: list, show, open in the
--                              editor, play, mark reviewed, delete. Saved for
--                              the account, at most GEN.MAX_DRAFTS.
--   Benchmark (8020)           /ag studio bench <route>[, <route> ...]: the
--                              same measures for any routes (GuideGeneratorMore.lua).
-- Profession, reputation, collection and dungeon drafts and the Hardcore,
-- speed and completionist variants are in GuideGeneratorMore.lua; repair
-- proposals for outdated steps in GuideRepair.lua.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GEN = E.GuideGen or {}
E.GuideGen = GEN

GEN.MAX_DRAFTS = 15        -- drafts kept for the account
GEN.MAX_TEXT = 131072      -- a draft bigger than this isn't kept
GEN.MAX_QUESTS = 80        -- quests in one draft
GEN.MAX_SOURCES = 20       -- source routes named in a draft
GEN.MAX_ISSUES = 40        -- findings kept with a draft
GEN.MAX_REVIEW_FINDINGS = 20 -- findings kept with a reviewer's decision
GEN.CROSS_MAP = 1000       -- ordering cost of changing zone (map units)
GEN.AHEAD = 4              -- personal leveling: quests up to this many levels over you
GEN.BEHIND = 3             -- and down to this many under you
GEN.KINDS = GEN.KINDS or {}
GEN.KIND_ORDER = GEN.KIND_ORDER or {}

local function Plain(v) return E.Plain(v) end
local function Clean(s) return (tostring(s or ""):gsub("|", "/")) end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Now() return (time and time()) or (os and os.time and os.time()) or 0 end
GEN.Clean, GEN.Trim, GEN.Now = Clean, Trim, Now
function GEN.Say(text) E:Print(text) end
local Say = GEN.Say

function GEN.Title(q)
    local t = E.QuestTitle and E:QuestTitle(q)
    if type(t) == "string" and t ~= "" then return Clean(t) end
    return "#" .. tostring(q)
end

function GEN.ZoneName(map)
    local DJ = E.Discovery
    local name = DJ and DJ.ZoneName and DJ.ZoneName(map)
    if not name and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, map)
        name = ok and type(info) == "table" and Plain(info.name) or nil
    end
    return name and Clean(name) or (L["Map %d"]):format(tonumber(map) or 0)
end

-- Register a kind of draft: /ag studio gen <word> <args> calls fn(args) and
-- gets back a draft (or nil and why). help is one line for the list.
function GEN.RegisterKind(word, fn, help)
    if type(word) ~= "string" or type(fn) ~= "function" then return false end
    if not GEN.KINDS[word] then GEN.KIND_ORDER[#GEN.KIND_ORDER + 1] = word end
    GEN.KINDS[word] = { fn = fn, help = help }
    return true
end

---------------------------------------------------------------------------
-- What the packs know: their quest steps, one place per quest
---------------------------------------------------------------------------
local function Own(id)
    local db = AetherGuideDB
    return type(db) == "table" and ((type(db.importedGuides) == "table" and db.importedGuides[id] ~= nil)
        or (type(db.recordedGuides) == "table" and db.recordedGuides[id] ~= nil)) or false
end
GEN.IsOwnRoute = Own

-- Is a guide a source of checked data? Pack routes only: not your own or
-- imported routes, not drafts, not experimental routes. Pure on own.
function GEN.IsSource(id, g, own)
    if type(g) ~= "table" or type(g.steps) ~= "table" then return false end
    if g.generated or g.experimental then return false end
    if own and own(id) then return false end
    return true
end

local function SideFits(g, side)
    return side == nil or g.faction == nil or g.faction == "Both" or g.faction == side
end

-- A step's own side condition (pack data) against the side a draft is for.
-- The quest data's side is only advice and never decides this. Pure.
function GEN.StepSideFits(s, side)
    if side == nil or side == "Both" or type(s) ~= "table" or s.faction == nil then return true end
    local list = type(s.faction) == "table" and s.faction or { s.faction }
    for _, f in ipairs(list) do if f == side or f == "Both" then return true end end
    return false
end

local function HasPlace(s)
    return (tonumber(s.zoneMapId) or 0) > 0 and tonumber(s.x) ~= nil and tonumber(s.y) ~= nil
end

-- The quests the source routes place: { [q] = { q, accept = { step, guide },
-- complete = { { step, guide } }, turnin = { step, guide } } }. opts = { side,
-- fits(step) -> bool, own(id) -> bool }. Each quest's objectives come from
-- the route its pickup is in. Pure on opts and guides.
function GEN.Pool(guides, opts)
    opts = opts or {}
    local ids = {}
    for id, g in pairs(guides or {}) do
        if GEN.IsSource(id, g, opts.own) and SideFits(g, opts.side) then ids[#ids + 1] = id end
    end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    local pool, otherSide = {}, {}
    for _, id in ipairs(ids) do
        local g = guides[id]
        for _, s in ipairs(g.steps) do
            local q = type(s) == "table" and tonumber(s.questId)
            if q and q > 0 and s.action == "ACCEPT" and not GEN.StepSideFits(s, opts.side) then otherSide[q] = true end
            if q and q > 0 and (HasPlace(s) or s.gameWaypoint) and GEN.StepSideFits(s, opts.side) and (not opts.fits or opts.fits(s)) then
                local e = pool[q]
                if not e then e = { q = q, complete = {} }; pool[q] = e end
                if s.action == "ACCEPT" and not e.accept and HasPlace(s) then
                    e.accept = { step = s, guide = g }
                elseif s.action == "COMPLETE" then
                    if not e.doneFrom then e.doneFrom = id end
                    if e.doneFrom == id and #e.complete < 6 then e.complete[#e.complete + 1] = { step = s, guide = g } end
                elseif s.action == "TURNIN" and not e.turnin and HasPlace(s) then
                    e.turnin = { step = s, guide = g }
                end
            end
        end
    end
    -- A quest whose only pickup is for the other side isn't for this one.
    for q in pairs(otherSide) do
        if pool[q] and not pool[q].accept then pool[q] = nil end
    end
    -- Objectives from the pickup's own route when it has them.
    for _, e in pairs(pool) do
        if e.accept and e.doneFrom and e.doneFrom ~= e.accept.guide.id then
            local mine = {}
            for _, s in ipairs(e.accept.guide.steps) do
                if s.action == "COMPLETE" and tonumber(s.questId) == e.q and GEN.StepSideFits(s, opts.side) and (not opts.fits or opts.fits(s)) then
                    mine[#mine + 1] = { step = s, guide = e.accept.guide }
                end
            end
            if #mine > 0 then e.complete = mine end
        end
    end
    return pool
end

function GEN:LivePool(side)
    local all = E.GetAllGuides and E:GetAllGuides() or {}
    return GEN.Pool(all, { side = side, own = Own, fits = function(s) return E:IsStepApplicable(s) end })
end

---------------------------------------------------------------------------
-- Ordering: zone mastery's nearest-first with prerequisites (ZoneRoute.lua);
-- a change of zone costs GEN.CROSS_MAP, lower levels first.
---------------------------------------------------------------------------
function GEN.Dist(a, b)
    if a.map == b.map then return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
    return GEN.CROSS_MAP + 10 * (tonumber(b.level) or 0)
end

local function SimpleOrder(stops)
    local out = {}
    for i, s in ipairs(stops) do out[i] = s end
    return out
end

-- entries = { pool entries }; look = { done(q), onQuest(q), complete(q),
-- pre(q) -> { ids }, level(q) }; start = { map, x, y } or nil. Returns the
-- stops in order: { key, kind, q, map, x, y, step, guide, level }. extras =
-- { { step, guide, level } } are stops with no quest (a vendor, a hand-in
-- spot) that go wherever they're nearest. Pure on look.
function GEN.Stops(entries, look, start, extras)
    look = look or {}
    local done = look.done or function() return false end
    local onQuest = look.onQuest or function() return false end
    local complete = look.complete or function() return false end
    local stops, acceptKey, turninKey, inPlan = {}, {}, {}, {}
    for _, e in ipairs(entries) do inPlan[e.q] = true end
    local function Add(kind, e, ref, after, n)
        local s = ref.step
        if not HasPlace(s) then return nil end
        local key = kind .. ":" .. e.q .. ":" .. (n or 0)
        stops[#stops + 1] = { key = key, kind = kind, q = e.q, map = tonumber(s.zoneMapId), x = tonumber(s.x), y = tonumber(s.y),
            step = s, guide = ref.guide, level = look.level and look.level(e.q) or nil, after = after or {} }
        return key
    end
    for _, e in ipairs(entries) do
        if not done(e.q) then
            if e.accept and not onQuest(e.q) then acceptKey[e.q] = Add("accept", e, e.accept) end
        end
    end
    local doKeys = {}
    for _, e in ipairs(entries) do
        doKeys[e.q] = {}
        if not done(e.q) and not complete(e.q) then
            for i, c in ipairs(e.complete or {}) do
                local k = Add("do", e, c, { acceptKey[e.q] }, i)
                if k then doKeys[e.q][#doKeys[e.q] + 1] = k end
            end
        end
    end
    for _, e in ipairs(entries) do
        if not done(e.q) and e.turnin then
            local after = { acceptKey[e.q] }
            for _, k in ipairs(doKeys[e.q]) do after[#after + 1] = k end
            turninKey[e.q] = Add("turnin", e, e.turnin, after)
        end
    end
    for i, x in ipairs(extras or {}) do
        local s = x.step
        if type(s) == "table" and HasPlace(s) then
            stops[#stops + 1] = { key = "stop:" .. i, kind = "stop", map = tonumber(s.zoneMapId), x = tonumber(s.x), y = tonumber(s.y),
                step = s, guide = x.guide, level = x.level, after = {} }
        end
    end
    for _, s in ipairs(stops) do
        if s.kind == "accept" then
            local pre = {}
            for _, p in ipairs(type(s.step.pre) == "table" and s.step.pre or {}) do pre[#pre + 1] = tonumber(p) end
            for _, p in ipairs(look.pre and look.pre(s.q) or {}) do pre[#pre + 1] = tonumber(p) end
            for _, p in ipairs(pre) do
                if p and turninKey[p] then s.after[#s.after + 1] = turninKey[p] end
            end
        end
    end
    local ZR = E.ZoneRoute
    local startStop = start and start.map and { map = start.map, x = start.x or 50, y = start.y or 50 } or nil
    if ZR and ZR.Order then return ZR.Order(stops, startStop, GEN.Dist) end
    return SimpleOrder(stops)
end

-- Fields a copied step loses: they only mean something in the route it came from.
GEN.DROP = { stepId = true, choice = true, loopStart = true, bossIndex = true }

-- A copy of a pack's step for a draft, remembering where it came from.
function GEN.CopyStep(s, guide, keep)
    local c = E:CopyRouteData(s)
    for k in pairs(GEN.DROP) do if not (keep and keep[k]) then c[k] = nil end end
    if guide and guide.id then c.from = tostring(guide.id) end
    return c
end

-- A step the generator writes itself (not copied from data).
function GEN.Written(fields)
    local s = { drafted = true }
    for k, v in pairs(fields) do s[k] = v end
    return s
end

-- The draft's steps from ordered stops: a "go to the zone" step at each
-- change of zone. Returns steps, the source routes used.
function GEN.StepsFrom(stops, start)
    local steps, sources, seen = {}, {}, {}
    local map = start and start.map
    for _, st in ipairs(stops) do
        if st.map ~= map then
            steps[#steps + 1] = GEN.Written({ action = "TRAVEL", zoneMapId = st.map, x = st.x, y = st.y,
                note = (L["Go to %s."]):format(GEN.ZoneName(st.map)) })
            map = st.map
        end
        steps[#steps + 1] = GEN.CopyStep(st.step, st.guide)
        local gid = st.guide and st.guide.id
        if gid and not seen[gid] then seen[gid] = true; sources[#sources + 1] = st.guide end
    end
    return steps, sources
end

---------------------------------------------------------------------------
-- A draft: labelled, checked, saved
---------------------------------------------------------------------------
local counter = 0
function GEN.NewId(kind)
    counter = counter + 1
    return ("draft_%s_%d_%d"):format(tostring(kind):gsub("[^%w]", ""), Now(), counter)
end

-- A draft route from steps. meta = { kind, title, side, sources = { guides },
-- minLevel, maxLevel, note, extra = { field = value } }. Returns the guide,
-- or nil and why.
function GEN.NewDraft(steps, meta)
    meta = meta or {}
    if type(steps) ~= "table" or #steps == 0 then return nil, L["Nothing to put in a draft: the loaded packs don't place anything for that."] end
    local lo, hi = tonumber(meta.minLevel), tonumber(meta.maxLevel)
    if not lo or not hi then
        for _, s in ipairs(steps) do
            local q = tonumber(s.questId)
            local lvl = q and q > 0 and E.QuestLevel and (E:QuestLevel(q)) or tonumber(s.minLevel)
            if lvl then lo = math.min(lo or lvl, lvl); hi = math.max(hi or lvl, lvl) end
        end
    end
    lo = math.max(1, math.min(255, math.floor(lo or 1)))
    hi = math.max(lo, math.min(255, math.floor(hi or lo)))
    local names, protected = {}, false
    for i, g in ipairs(meta.sources or {}) do
        if g.protected then protected = true end
        if i <= GEN.MAX_SOURCES then names[#names + 1] = tostring(g.id) end
    end
    local g = {
        id = GEN.NewId(meta.kind or "draft"),
        title = (L["Draft: %s"]):format(Clean(meta.title or L["generated route"])),
        category = L["Your drafts"],
        faction = meta.side or "Both",
        minLevel = lo, maxLevel = hi,
        steps = steps,
        protected = protected or nil,
        generated = { kind = meta.kind or "draft", at = Now(), sources = names, reviewed = false, note = meta.note,
            issues = type(meta.issues) == "table" and #meta.issues > 0 and meta.issues or nil },
    }
    for k, v in pairs(meta.extra or {}) do g[k] = v end
    local ok, err = E:ValidateRouteData(g)
    if not ok then return nil, (L["The draft doesn't read back: %s"]):format(Clean(err)) end
    return g
end

function GEN.Store()
    if type(AetherGuideDB) ~= "table" then return { list = {} } end
    local s = AetherGuideDB.guideDrafts
    if type(s) ~= "table" then s = {}; AetherGuideDB.guideDrafts = s end
    if type(s.list) ~= "table" then s.list = {} end
    return s
end

function GEN.Drafts() return GEN.Store().list end

-- Counts for a route: steps, quests, how sure each step is (the shared
-- confidence words), steps the generator wrote, zones. Pure but for the data layer.
function GEN.Summary(g)
    local out = { steps = 0, quests = 0, verified = 0, estimated = 0, unverified = 0, written = 0, zones = 0, noPlace = 0 }
    local quests, zones = {}, {}
    for _, s in ipairs(g and g.steps or {}) do
        out.steps = out.steps + 1
        local q = tonumber(s.questId)
        if q and q > 0 and not quests[q] then quests[q] = true; out.quests = out.quests + 1 end
        local m = tonumber(s.zoneMapId)
        if m and m > 0 and not zones[m] then zones[m] = true; out.zones = out.zones + 1 end
        if not HasPlace(s) and not s.gameWaypoint then out.noPlace = out.noPlace + 1 end
        if s.drafted then
            out.written = out.written + 1
        else
            local c = E.StepConfidence and E:StepConfidence(s)
            local level = c and E:ConfidenceLevel(c) or "unverified"
            out[level] = out[level] + 1
        end
    end
    return out
end

function GEN.SummaryText(g)
    local c = GEN.Summary(g)
    return (L["%d steps, %d quests, %d zones: %d verified, %d estimated, %d unverified, %d written by the generator"]):format(
        c.steps, c.quests, c.zones, c.verified, c.estimated, c.unverified, c.written)
end

-- Keep a draft. Returns its number in the list (1 = newest), or nil and why.
function GEN.Save(g)
    local text, err = E:ExportGuideToString(g)
    if not text then return nil, Clean(err) end
    if #text > GEN.MAX_TEXT then return nil, L["That draft is too big to keep. Try fewer levels or one zone."] end
    local list = GEN.Drafts()
    table.insert(list, 1, { id = g.id, title = g.title, kind = g.generated and g.generated.kind, at = Now(),
        steps = #g.steps, text = text, reviewed = false, protected = g.protected and true or nil })
    while #list > GEN.MAX_DRAFTS do table.remove(list) end
    return 1
end

-- A kept draft by number or id: the route, its record. Or nil and why.
function GEN.Get(n)
    local list = GEN.Drafts()
    local rec
    local i = tonumber(n)
    if i then rec = list[i] else
        for _, r in ipairs(list) do if r.id == n then rec = r; break end end
    end
    if type(rec) ~= "table" or type(rec.text) ~= "string" then return nil, L["There's no draft with that number. /ag studio drafts lists them."] end
    local g, err = E:ParseGuideString(rec.text)
    if not g then return nil, L["That draft is damaged and can't be opened."] end
    if rec.reviewed and type(g.generated) == "table" then g.generated.reviewed = true end
    return g, rec
end

function GEN.Delete(n)
    local list = GEN.Drafts()
    local i = tonumber(n)
    if not i or not list[i] then return false end
    local rec = table.remove(list, i)
    if rec and E.GetGuide and E:GetGuide(rec.id) and not Own(rec.id) and E.UnregisterGuide then E:UnregisterGuide(rec.id) end
    return true
end

-- Record a reviewer's decision on a kept draft (approve by default). The
-- draft's findings and the decision are kept with it. Returns true, or false and why.
function GEN.MarkReviewed(n, decision, note)
    local g, rec = GEN.Get(n)
    if not g then return false, rec end
    local review, why = GEN.Decide(g, decision, note)
    if not review then return false, why end
    local text = E:ExportGuideToString(g)
    if text then rec.text = text end
    rec.reviewed = g.generated.reviewed
    rec.review = { decision = review.decision, at = review.at, fatal = review.fatal, advisory = review.advisory }
    return true, review
end

-- Is a route a generated draft nobody has reviewed yet? Pure.
function GEN.Unreviewed(g)
    return type(g) == "table" and type(g.generated) == "table" and g.generated.reviewed ~= true
end

-- Play a kept draft: it's loaded as a route under "Your drafts" for this session.
function GEN.Play(n)
    local g, rec = GEN.Get(n)
    if not g then return false, rec end
    if E:GetGuide(g.id) then E:UnregisterGuide(g.id) end
    if not E:RegisterGuide(g) then return false, L["That draft couldn't be loaded."] end
    E:SelectGuide(g.id)
    return true, g
end

-- What to look at before using a draft: lines for the review window.
function GEN.ReviewLines(g, rec)
    local out = {}
    out[#out + 1] = Clean(g.title)
    local review = type(g.generated) == "table" and type(g.generated.review) == "table" and g.generated.review or nil
    if review and review.decision == "rejected" then
        out[#out + 1] = L["Made by the guide generator; the reviewer turned it down."]
    elseif GEN.Unreviewed(g) then
        out[#out + 1] = L["Made by the guide generator from the loaded packs. Not reviewed yet: check it before you rely on it or share it."]
    else
        out[#out + 1] = L["Made by the guide generator; you marked it reviewed."]
    end
    if review and review.note then out[#out + 1] = (L["Reviewer's note: %s"]):format(Clean(review.note)) end
    if g.protected then out[#out + 1] = L["Made from protected routes: you can play and change it, but not share it."] end
    out[#out + 1] = GEN.SummaryText(g)
    local gen = g.generated or {}
    if type(gen.sources) == "table" and #gen.sources > 0 then
        out[#out + 1] = (L["From: %s"]):format(Clean(table.concat(gen.sources, ", ")))
    end
    if gen.note then out[#out + 1] = Clean(gen.note) end
    if gen.feasibility == "conditional" then
        out[#out + 1] = L["Conditional: it works only if these hold."]
    elseif gen.feasibility == "incomplete" then
        out[#out + 1] = L["Incomplete: the data stops before the goal."]
    end
    for _, c in ipairs(type(gen.conditions) == "table" and gen.conditions or {}) do out[#out + 1] = "- " .. Clean(c) end
    local findings, fatal = GEN.Validate(g)
    if #findings > 0 then
        out[#out + 1] = " "
        out[#out + 1] = (L["Before publishing: %d to fix, %d to look at."]):format(fatal, #findings - fatal)
        for k, f in ipairs(findings) do
            if k > 20 then break end
            local head = f.severity == "fatal" and L["Fix"] or L["Check"]
            out[#out + 1] = ("%s: %s%s"):format(head, f.idx and (L["Step %d: "]):format(f.idx) or "", Clean(f.text))
        end
    end
    out[#out + 1] = " "
    local n = 0
    for i, s in ipairs(g.steps) do
        local text = Clean((E.DescribeStep and E:DescribeStep(s)) or s.note or s.action)
        local tag
        if s.drafted then tag = L["written by the generator"]
        else
            local c = E.StepConfidence and E:StepConfidence(s)
            tag = c and E:ConfidenceLabel(c) or L["Unverified"]
        end
        out[#out + 1] = ("%d. %s (%s)"):format(i, text, tag)
        n = n + 1
        if n >= 300 then out[#out + 1] = (L["... and %d more."]):format(#g.steps - n); break end
    end
    if E.CheckGuide then
        local findings = E:CheckGuide(g)
        if #findings > 0 then
            out[#out + 1] = " "
            out[#out + 1] = L["Things to check:"]
            for k, f in ipairs(findings) do
                if k > 40 then break end
                out[#out + 1] = (f.idx and (L["Step %d: "]):format(f.idx) or "") .. Clean(f.text)
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8011, 8012, 8013: quest drafts
---------------------------------------------------------------------------
local function Ref(q)
    local Q = E.GuideQuality
    return Q and Q.Reference and Q:Reference(q) or nil
end

-- The quest's level: the add-on's quest levels, the quest data, then the step's own.
function GEN.QuestLevel(q, e)
    local lvl, min = E.QuestLevel and E:QuestLevel(q)
    local r = Ref(q)
    lvl = lvl or min or (r and r.level)
    if not lvl and e and e.accept then lvl = tonumber(e.accept.step.level) or tonumber(e.accept.step.minLevel) end
    return lvl, min or (e and e.accept and tonumber(e.accept.step.minLevel)) or (r and r.level)
end

local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false end
local function Complete(q) return C_QuestLog and C_QuestLog.IsComplete and Plain(C_QuestLog.IsComplete(q)) and true or false end

-- You, for a personal draft.
function GEN.Me()
    local level = tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil
    local QI = E.QuestIntel
    local here = QI and QI.Here and { QI.Here() } or {}
    return { level = level, side = side, done = Done, onQuest = OnQuest, complete = Complete,
        start = here[1] and { map = here[1], x = here[2], y = here[3] } or nil }
end

local function Look(who, personal)
    return {
        done = personal and who.done or nil, onQuest = personal and who.onQuest or nil,
        complete = personal and who.complete or nil,
        pre = function(q) local r = Ref(q); return r and r.pre or {} end,
        level = function(q) return (GEN.QuestLevel(q)) end,
    }
end

GEN.Look = Look

-- A quest's prerequisites: the pickup step's own and the quest data's, each
-- once, and how many of them it needs (preNeed: one of several branches).
-- Pure but for the quest data.
function GEN.PreOf(e)
    local s = e.accept and e.accept.step
    local pre, seen = {}, {}
    local function Add(p)
        p = tonumber(p)
        if p and p > 0 and p ~= e.q and not seen[p] then seen[p] = true; pre[#pre + 1] = p end
    end
    for _, p in ipairs(s and type(s.pre) == "table" and s.pre or {}) do Add(p) end
    local r = Ref(e.q)
    for _, p in ipairs(r and r.pre or {}) do Add(p) end
    local wanted = #pre
    if s and tonumber(s.preNeed) and type(s.pre) == "table" then wanted = math.min(wanted, tonumber(s.preNeed)) end
    return pre, wanted
end

-- Prerequisites a quest still needs that the plan doesn't give it. Pure on look.
function GEN.Missing(e, planned, done)
    local need = {}
    local pre, wanted = GEN.PreOf(e)
    local have = 0
    for _, p in ipairs(pre) do
        if done(p) or planned[p] then have = have + 1 else need[#need + 1] = p end
    end
    return have >= wanted and {} or need
end

-- Keep the quests whose prerequisites are done or in the plan, as many rounds
-- as it takes so chains inside the plan come along in any order. Pure on done.
function GEN.KeepReachable(entries, done)
    local planned, keep = {}, {}
    for _ = 1, #entries + 1 do
        local more = false
        for _, e in ipairs(entries) do
            if not planned[e.q] and #GEN.Missing(e, planned, done) == 0 then planned[e.q] = true; more = true end
        end
        if not more then break end
    end
    for _, e in ipairs(entries) do if planned[e.q] then keep[#keep + 1] = e end end
    return keep, #entries - #keep
end

-- Quests whose prerequisites inside the plan loop back to them (a loop in
-- the data), and the quests that need those. Prerequisites outside the plan
-- don't count here. Returns the rest in order and the quest IDs left out. Pure.
function GEN.Acyclic(entries)
    local inPlan = {}
    for _, e in ipairs(entries) do inPlan[e.q] = e end
    local placed = {}
    for _ = 1, #entries + 1 do
        local more = false
        for _, e in ipairs(entries) do
            if not placed[e.q] then
                local pre, wanted = GEN.PreOf(e)
                local have, open = 0, 0
                for _, p in ipairs(pre) do
                    if not inPlan[p] or placed[p] then have = have + 1 else open = open + 1 end
                end
                -- A branch (preNeed) is free once enough of its options are.
                if open == 0 or have >= wanted and wanted < #pre then placed[e.q] = true; more = true end
            end
        end
        if not more then break end
    end
    local keep, out = {}, {}
    for _, e in ipairs(entries) do if placed[e.q] then keep[#keep + 1] = e else out[#out + 1] = e.q end end
    table.sort(out)
    return keep, out
end

-- Two quests that shut each other out (excl), either way round. Pure.
function GEN.Excludes(a, b)
    if not (a and b) then return false end
    for _, x in ipairs(a.accept and type(a.accept.step.excl) == "table" and a.accept.step.excl or {}) do
        if tonumber(x) == b.q then return true end
    end
    for _, x in ipairs(b.accept and type(b.accept.step.excl) == "table" and b.accept.step.excl or {}) do
        if tonumber(x) == a.q then return true end
    end
    return false
end

local function SortedEntries(pool, want)
    local out = {}
    for q, e in pairs(pool) do if want(q, e) then out[#out + 1] = e end end
    table.sort(out, function(a, b)
        local la, lb = GEN.QuestLevel(a.q, a) or 0, GEN.QuestLevel(b.q, b) or 0
        if la ~= lb then return la < lb end
        return a.q < b.q
    end)
    return out
end

local function Cap(entries)
    local cut = 0
    while #entries > GEN.MAX_QUESTS do table.remove(entries); cut = cut + 1 end
    return cut
end

GEN.SortedEntries, GEN.Cap = SortedEntries, Cap

-- Add to a draft's note.
function GEN.AddNote(note, more)
    if not more or more == "" then return note end
    return note and note ~= "" and (note .. " " .. more) or more
end

-- Something found while making a draft, kept with it as evidence:
-- { code, severity = "fatal" | "advisory", text, evidence, quests }.
function GEN.Issue(list, code, severity, text, evidence, quests)
    if #list >= GEN.MAX_ISSUES then return list end
    local q
    if type(quests) == "table" then
        q = {}
        for i, id in ipairs(quests) do if i > 20 then break end q[i] = tonumber(id) end
    end
    list[#list + 1] = { code = code, severity = severity == "fatal" and "fatal" or "advisory", text = Clean(text),
        evidence = evidence and Clean(evidence) or nil, quests = q }
    return list
end

local function IdList(ids)
    local out = {}
    for i, q in ipairs(ids) do
        if i > 12 then out[#out + 1] = "..."; break end
        out[#out + 1] = tostring(q)
    end
    return table.concat(out, ", ")
end
GEN.IdList = IdList

-- Build a draft from pool entries. opts = { kind, title, who, personal, side,
-- note, minLevel, maxLevel, extras, issues }. Quests whose prerequisites loop
-- back to them in the data (and what needs them) are left out and named.
function GEN.Build(entries, opts)
    local who = opts.who or {}
    local issues = opts.issues or {}
    local kept, looped = GEN.Acyclic(entries)
    local note = opts.note
    if #looped > 0 then
        local text = (L["%d left out: the quests they need first loop back to each other in the data (%s)."]):format(#looped, IdList(looped))
        note = GEN.AddNote(note, text)
        GEN.Issue(issues, "prereqLoop", "advisory", text, L["the quest data's prerequisites"], looped)
    end
    local stops = GEN.Stops(kept, Look(who, opts.personal), opts.personal and who.start or nil, opts.extras)
    local steps, sources = GEN.StepsFrom(stops, opts.personal and who.start or nil)
    return GEN.NewDraft(steps, { kind = opts.kind, title = opts.title, side = opts.side, sources = sources,
        note = note, minLevel = opts.minLevel, maxLevel = opts.maxLevel, issues = issues, extra = opts.extra })
end

-- 8011: any quests by id. Their prerequisites the packs place come along;
-- for a branch (one of several, preNeed) only as many as it needs, placed
-- ones first and never one that shuts out a quest already in the plan. A
-- quest whose prerequisites can't all be had is left out and named.
function GEN:FromQuests(ids, who, pool)
    who = who or GEN.Me()
    pool = pool or self:LivePool(who.side)
    local want, missing, seenMissing = {}, {}, {}
    local function Missed(q)
        if not seenMissing[q] then seenMissing[q] = true; missing[#missing + 1] = q end
    end
    local function Clashes(e)
        for q in pairs(want) do if GEN.Excludes(e, pool[q]) then return true end end
        return false
    end
    local function AddWithPre(q, depth)
        if not q or want[q] or depth > 10 then return end
        local e = pool[q]
        if not e then Missed(q); return end
        if depth > 0 and Clashes(e) then return end
        want[q] = true
        local pre, wanted = GEN.PreOf(e)
        local have, open = 0, {}
        for _, p in ipairs(pre) do
            if who.done(p) or want[p] then have = have + 1 else open[#open + 1] = p end
        end
        -- Placed options first, in the data's order.
        table.sort(open, function(a, b)
            if (pool[a] ~= nil) ~= (pool[b] ~= nil) then return pool[a] ~= nil end
            return false
        end)
        for _, p in ipairs(open) do
            if have >= wanted then break end
            if pool[p] then
                AddWithPre(p, depth + 1)
                if want[p] then have = have + 1 end
            else
                Missed(p)
            end
        end
    end
    for _, q in ipairs(ids) do AddWithPre(tonumber(q), 0) end
    local entries = SortedEntries(pool, function(q) return want[q] end)
    local issues = {}
    local kept, blocked = GEN.KeepReachable(entries, who.done)
    local note
    if #missing > 0 then
        note = (L["Not placed by any loaded pack, left out: %s"]):format(IdList(missing))
        GEN.Issue(issues, "prereqMissing", "advisory", note, L["the loaded packs"], missing)
    end
    if blocked > 0 then
        local out, keep = {}, {}
        for _, e in ipairs(kept) do keep[e.q] = true end
        for _, e in ipairs(entries) do if not keep[e.q] then out[#out + 1] = e.q end end
        local text = (L["Left out, they need a quest first that the plan can't give: %s."]):format(IdList(out))
        note = GEN.AddNote(note, text)
        GEN.Issue(issues, "prereqUnmet", "advisory", text, L["the quest data's prerequisites"], out)
    end
    local cut = Cap(kept)
    if cut > 0 then note = GEN.AddNote(note, (L["%d more quests left out (a draft holds %d)."]):format(cut, GEN.MAX_QUESTS)) end
    return GEN.Build(kept, { kind = "quests", title = (L["%d chosen quests"]):format(#ids), who = who, personal = true,
        side = who.side, note = note, issues = issues })
end

-- 8012: your leveling route for levels lo..hi (default: around your level).
function GEN:Leveling(who, lo, hi, pool)
    who = who or GEN.Me()
    lo = tonumber(lo) or math.max(1, who.level - GEN.BEHIND)
    hi = tonumber(hi) or (who.level + GEN.AHEAD)
    if hi < lo then lo, hi = hi, lo end
    pool = pool or self:LivePool(who.side)
    local entries = SortedEntries(pool, function(q, e)
        if who.done(q) or not e.accept and not who.onQuest(q) then return false end
        local lvl, min = GEN.QuestLevel(q, e)
        if not lvl then return false end
        if lvl < lo or lvl > hi then return false end
        if min and min > hi then return false end
        local s = e.accept and e.accept.step
        if s and s.optional and (s.dungeon or (tonumber(s.groupSize) or 1) > 1) then return false end
        for _, x in ipairs(s and type(s.excl) == "table" and s.excl or {}) do
            if who.done(tonumber(x)) or who.onQuest(tonumber(x)) then return false end
        end
        return true
    end)
    local kept, blocked = GEN.KeepReachable(entries, who.done)
    local cut = Cap(kept)
    local note = (L["Quests of levels %d-%d the loaded packs place, for you."]):format(lo, hi)
    if blocked > 0 then note = note .. " " .. (L["%d left out: they need a quest you haven't done first."]):format(blocked) end
    if cut > 0 then note = note .. " " .. (L["%d more quests left out (a draft holds %d)."]):format(cut, GEN.MAX_QUESTS) end
    return GEN.Build(kept, { kind = "leveling", title = (L["Leveling %d-%d"]):format(lo, hi), who = who, personal = true,
        side = who.side, note = note, minLevel = lo, maxLevel = hi })
end

-- 8013: a zone's quests. all: every quest the packs place there (a plan for
-- anyone of your side); otherwise only what's left for you.
function GEN:Zone(map, who, all, pool)
    who = who or GEN.Me()
    map = tonumber(map)
    if not map then return nil, L["Name a zone: /ag studio gen zone <zone>."] end
    pool = pool or self:LivePool(who.side)
    local entries = SortedEntries(pool, function(q, e)
        if not e.accept or tonumber(e.accept.step.zoneMapId) ~= map then return false end
        if not all and who.done(q) then return false end
        return true
    end)
    local blocked = 0
    if not all then entries, blocked = GEN.KeepReachable(entries, who.done) end
    local cut = Cap(entries)
    local note = all and L["Every quest the loaded packs place in this zone, whether you've done it or not."]
        or L["The quests left for you in this zone that the loaded packs place."]
    if blocked > 0 then note = note .. " " .. (L["%d left out: they need a quest you haven't done first."]):format(blocked) end
    if cut > 0 then note = note .. " " .. (L["%d more quests left out (a draft holds %d)."]):format(cut, GEN.MAX_QUESTS) end
    if #entries == 0 and not all then return GEN:ZoneFromReference(map, who) end
    return GEN.Build(entries, { kind = "zone", title = GEN.ZoneName(map), who = who, personal = not all, side = who.side, note = note })
end

-- No pack places the zone: zone mastery's pickups from the quest giver data
-- (NPC reference), as pickups only, each marked as written by the generator.
function GEN:ZoneFromReference(map, who)
    local ZR = E.ZoneRoute
    if not (ZR and ZR.FromReference) then return nil, L["Nothing to put in a draft: the loaded packs don't place anything for that."] end
    local stops = ZR:FromReference(map)
    if #stops == 0 then return nil, L["Nothing to put in a draft: the loaded packs don't place anything for that."] end
    local order = ZR.Order(stops, who.start and who.start.map == map and who.start or nil)
    local steps = {}
    for _, s in ipairs(order) do
        if s.kind == "accept" then
            steps[#steps + 1] = GEN.Written({ action = "ACCEPT", questId = s.quest, zoneMapId = map, x = s.x, y = s.y,
                note = (L["Take %s (quest giver from the NPC data)."]):format(GEN.Title(s.quest)) })
        end
    end
    return GEN.NewDraft(steps, { kind = "zone", title = GEN.ZoneName(map), side = who.side,
        note = L["No loaded pack places this zone: pickups from the quest giver data only, no objectives or hand-ins."] })
end

---------------------------------------------------------------------------
-- Commands: /ag studio gen ..., /ag studio drafts ...
---------------------------------------------------------------------------
local function Saved(g, err)
    if not g then return Say(err or L["Nothing to put in a draft: the loaded packs don't place anything for that."]) end
    local n, why = GEN.Save(g)
    if not n then return Say(why) end
    Say((L["saved to your drafts as %d: %s. %s."]):format(n, Clean(g.title), GEN.SummaryText(g)))
    Say(L["/ag studio drafts show 1 to check it, open 1 to edit it, play 1 to follow it."])
    return g
end
GEN.Saved = Saved

local function ParseRange(text)
    local a, b = tostring(text or ""):match("(%d+)%s*%-%s*(%d+)")
    if a then return tonumber(a), tonumber(b) end
    local one = tostring(text or ""):match("(%d+)")
    if one then return tonumber(one), nil end
    return nil, nil
end
GEN.ParseRange = ParseRange

GEN.RegisterKind("quests", function(arg)
    local ids = {}
    for d in tostring(arg or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(d) end
    if #ids == 0 then return nil, L["Name quest IDs: /ag studio gen quests 123, 456."] end
    return GEN:FromQuests(ids)
end, L["/ag studio gen quests <id, id>: a draft for these quests and what they need first"])

GEN.RegisterKind("leveling", function(arg)
    local lo, hi = ParseRange(arg)
    if lo and not hi then hi = lo + GEN.AHEAD end
    return GEN:Leveling(nil, lo, hi)
end, L["/ag studio gen leveling [from-to]: your quests for these levels, zone by zone"])

GEN.RegisterKind("zone", function(arg)
    arg = Trim(arg)
    local all = false
    if arg:lower():match("%s*all$") then all = true; arg = Trim(arg:gsub("%s*[Aa][Ll][Ll]$", "")) end
    local DJ = E.Discovery
    local map = tonumber(arg) or (arg ~= "" and DJ and DJ.FindZone and DJ:FindZone(arg)) or (arg == "" and DJ and DJ.CurrentZone and DJ:CurrentZone())
    if not map then return nil, L["Name a zone: /ag studio gen zone <zone>."] end
    return GEN:Zone(map, nil, all)
end, L["/ag studio gen zone [zone] [all]: the zone's quests in order (all: done ones too)"])

function GEN:Generate(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "level" or word == "me" then word = "leveling" end
    local k = GEN.KINDS[word]
    if not k then
        Say(L["make a draft guide from the loaded packs:"])
        for _, w in ipairs(GEN.KIND_ORDER) do
            if GEN.KINDS[w].help then AetherGuide.Out("  " .. GEN.KINDS[w].help) end
        end
        return nil
    end
    local ok, g, err = pcall(k.fn, arg)
    if not ok then return Say(L["That draft couldn't be made."]) end
    return Saved(g, err)
end

function GEN.ListLines()
    local list = GEN.Drafts()
    local out = {}
    if #list == 0 then
        out[1] = L["No drafts yet. /ag studio gen makes one from the loaded packs."]
        return out
    end
    for i, r in ipairs(list) do
        local state = r.reviewed and L["reviewed"] or L["not reviewed"]
        out[#out + 1] = ("%d. %s - %s, %d steps, %s"):format(i, Clean(r.title), Clean(r.kind or "?"), tonumber(r.steps) or 0, state)
    end
    out[#out + 1] = " "
    out[#out + 1] = L["/ag studio drafts show, open, play, reviewed, reject, bench or delete <n>; clear deletes them all"]
    return out
end

function GEN:Show(n)
    local g, rec = GEN.Get(n)
    if not g then return Say(rec) end
    local SP = E.StudioPro
    local lines = GEN.ReviewLines(g, rec)
    if SP and SP.Show then
        SP.Show("AetherGuideDraftReview", L["Your drafts"], { lines }, {
            { L["Open in editor"], function() GEN:Open(n) end },
            { L["Play"], function() GEN:PlayCommand(n) end },
        })
    else
        for _, line in ipairs(lines) do AetherGuide.Out(line) end
    end
    return lines
end

function GEN:Open(n)
    local g, rec = GEN.Get(n)
    if not g then return Say(rec) end
    local SP = E.StudioPro
    if not (SP and SP.OpenDraft) then return Say(L["The route editor isn't loaded."]) end
    -- A draft you're playing is let go first, so the editor can save it under its id.
    if E:GetGuide(g.id) and not Own(g.id) then E:UnregisterGuide(g.id) end
    local ok, why = SP.OpenDraft(g, nil)
    if not ok then return Say(why) end
    Say(L["the draft is open in the editor. Nothing is saved as your route until you press Save."])
    return true
end

function GEN:PlayCommand(n)
    local ok, g = GEN.Play(n)
    if not ok then return Say(g) end
    Say((L["following %s. It's a draft: check each step as you go."]):format(Clean(g.title)))
    return true
end

function GEN:DraftsCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "show" or word == "review" then return GEN:Show(arg)
    elseif word == "open" or word == "edit" then return GEN:Open(arg)
    elseif word == "play" then return GEN:PlayCommand(arg)
    elseif word == "reviewed" then
        if Trim(arg) == "" then
            -- The editor's draft.
            local ed = E.RouteEditor
            local w = ed and ed.work
            if not (w and type(w.generated) == "table") then return Say(L["Name the draft: /ag studio drafts reviewed <n>."]) end
            local review, why = GEN.Decide(w, "approved")
            if not review then return Say(why) end
            ed.dirty = true
            return Say(L["marked reviewed. Save it in the editor to keep that."])
        end
        local n, note = Trim(arg):match("^(%S+)%s*(.-)$")
        local ok, why = GEN.MarkReviewed(n, "approved", note)
        if not ok then return Say(why) end
        return Say(L["marked reviewed. It can be published now."])
    elseif word == "reject" then
        local n, note = Trim(arg):match("^(%S+)%s*(.-)$")
        local ok, why = GEN.MarkReviewed(n, "rejected", note)
        if not ok then return Say(why) end
        return Say(L["turned down. The draft and your note are kept."])
    elseif word == "delete" then
        if not GEN.Delete(arg) then return Say(L["There's no draft with that number. /ag studio drafts lists them."]) end
        return Say(L["draft deleted."])
    elseif word == "clear" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.guideDrafts = nil end
        return Say(L["your drafts are deleted. Routes you saved from them are kept."])
    elseif word == "bench" then
        local g, rec = GEN.Get(arg)
        if not g then return Say(rec) end
        return GEN.BenchDraft and GEN:BenchDraft(g) or nil
    end
    local lines = GEN.ListLines()
    local SP = E.StudioPro
    if SP and SP.Show then SP.Show("AetherGuideDrafts", L["Your drafts"], { lines }) else for _, l in ipairs(lines) do AetherGuide.Out(l) end end
    return lines
end

---------------------------------------------------------------------------
-- 9020 Semantic checks before a draft is reviewed or published
--
-- GEN.Semantic(g) reads the draft's steps as a player would follow them and
-- returns findings { code, severity = "fatal" | "confirm" | "advisory", idx, text,
-- evidence }: a quest taken before a quest it needs is handed in, quests
-- whose prerequisites loop, two quests that shut each other out both taken,
-- a skill target past the cap with no training before it, a boss that isn't
-- in the walkthrough's list; and, as advice, the quest data's other side,
-- bosses out of order, no entrance, and what the generator noted when it
-- made the draft. GEN.Validate adds the guide checks' errors (as fatal) and
-- warnings (as advice). A draft with a fatal finding can't be approved or
-- published until it's fixed.
---------------------------------------------------------------------------
local function Finding(out, code, severity, idx, text, evidence)
    out[#out + 1] = { code = code, severity = severity, idx = idx, text = Clean(text), evidence = evidence and Clean(evidence) or nil }
end

local function SameCondition(a, b)
    for _, k in ipairs({ "class", "race", "faction", "choice" }) do
        local x, y = a[k], b[k]
        if type(x) == "table" then x = table.concat(x, ",") end
        if type(y) == "table" then y = table.concat(y, ",") end
        if x ~= y then return false end
    end
    return true
end

local function OtherSide(side, refSide)
    return (refSide == "A" and side == "Horde") or (refSide == "H" and side == "Alliance")
end

---------------------------------------------------------------------------
-- 9.0 certification line 04: routes that aren't generated drafts (the
-- shipped content, routes you write) are judged per character. A draft is
-- made for one character with no conditions, so the checks below read its
-- steps as they stand; a shipped route serves every class, race and route
-- choice with per-step conditions and lets the tracker offer only what this
-- character can take. So each character the route can meet (side x race x
-- class x route choice, with professions and reputation counted as met) is
-- played through with the engine's own rules (Core.lua's IsStepApplicable
-- and QuestAvailability), and a finding is one that character would hit:
--   prerequisites   the step's own (pre with preNeed), then QuestieDB's
--                   (every one of preQuestGroup, any one of preQuestSingle;
--                   a breadcrumb never), and only for a quest QuestieDB
--                   doesn't have, the advisory reference (GuideReference.lua):
--                   that is "to confirm in game", not fatal
--   either-or       both quests taken by one character: a pickup the step's
--                   excl closes (the tracker passes it) doesn't count; one
--                   QuestieDB's exclusiveTo shuts but the step doesn't is
--                   taken by the tracker and refused by the game
---------------------------------------------------------------------------
GEN.MAX_PROFILES = 3000    -- characters played through for one route
GEN.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
GEN.RACES = { Alliance = { "Human", "Dwarf", "NightElf", "Gnome", "Skyborne" }, Horde = { "Orc", "Scourge", "Tauren", "Troll", "Skyborne" } }
local NOBODY = "*"         -- a class or race no step names

local function List(v) if v == nil then return {} end; return type(v) == "table" and v or { v } end
-- Core.lua's filter rules: a single value or a list; a race token matches a
-- race file that starts with it (Skyborne, SkyborneAlliance), ignoring case.
local function SameAs(want, value)
    if want == value then return true end
    return type(want) == "string" and type(value) == "string" and #want >= 4 and value:lower():sub(1, #want) == want:lower()
end
local function Fits(filter, value)
    if filter == nil then return true end
    for _, v in ipairs(List(filter)) do if SameAs(v, value) then return true end end
    return false
end

-- Does step s apply to profile p ({ side, class, race, picks = { [group] = option } })
-- in guide g? Class, race and side as Core.lua; a route choice as Branches.lua
-- (an option no group of the guide has always applies). Professions,
-- reputation and dungeon wings count as met. Pure.
function GEN.Applies(s, p, g)
    if type(s) ~= "table" then return false end
    if not (Fits(s.class, p.class) and Fits(s.race, p.race) and Fits(s.faction, p.side)) then return false end
    if s.choice ~= nil and type(g.choices) == "table" then
        local known = false
        for gi, group in ipairs(g.choices) do
            for _, o in ipairs(type(group) == "table" and group.options or {}) do
                for _, w in ipairs(List(s.choice)) do
                    if o.id == w then
                        known = true
                        if p.picks[gi] == w then return true end
                    end
                end
            end
        end
        if known then return false end
    end
    return true
end

-- The characters a route can meet: its side (both for a route for both),
-- each class and race a step names plus one no step names, and each
-- combination of its route choices. Pure.
function GEN.Profiles(g)
    local steps = type(g) == "table" and type(g.steps) == "table" and g.steps or {}
    local classTokens, raceTokens = {}, {}
    for _, s in ipairs(steps) do
        for _, c in ipairs(List(s.class)) do classTokens[#classTokens + 1] = c end
        for _, r in ipairs(List(s.race)) do raceTokens[#raceTokens + 1] = r end
    end
    local function Named(value, tokens)
        for _, t in ipairs(tokens) do if SameAs(t, value) then return true end end
        return false
    end
    local classes = {}
    for _, c in ipairs(GEN.CLASSES) do if Named(c, classTokens) then classes[#classes + 1] = c end end
    if #classes < #GEN.CLASSES then classes[#classes + 1] = NOBODY end
    local picks = { {} }
    for gi, group in ipairs(type(g.choices) == "table" and g.choices or {}) do
        local opts = type(group) == "table" and group.options or {}
        if #opts > 0 then
            local more = {}
            for _, base in ipairs(picks) do
                for _, o in ipairs(opts) do
                    local t = {}
                    for k, v in pairs(base) do t[k] = v end
                    t[gi] = o.id
                    more[#more + 1] = t
                end
            end
            picks = more
        end
    end
    local sides = (g.faction == "Alliance" or g.faction == "Horde") and { g.faction } or { "Alliance", "Horde" }
    local out = {}
    for _, side in ipairs(sides) do
        local races = {}
        for _, r in ipairs(GEN.RACES[side]) do if Named(r, raceTokens) then races[#races + 1] = r end end
        if #races < #GEN.RACES[side] then races[#races + 1] = NOBODY end
        for _, c in ipairs(classes) do
            for _, r in ipairs(races) do
                for _, pk in ipairs(picks) do
                    if #out >= GEN.MAX_PROFILES then return out end
                    out[#out + 1] = { side = side, class = c, race = r, picks = pk }
                end
            end
        end
    end
    return out
end

-- The requirements a pickup has: { { quests, need, from = "step" | "data" | "reference" } }.
-- The step's own; QuestieDB's (all of the group, any one of the single list,
-- with a breadcrumb left out); the advisory reference only when QuestieDB
-- doesn't have the quest. Pure but for the quest data.
function GEN.Requirements(q, s)
    local out = {}
    local function Add(list, need, from)
        local keep = {}
        for _, p in ipairs(list) do
            p = tonumber(p)
            local d = p and p ~= q and p > 0 and GEN.Questie(p)
            if p and p ~= q and p > 0 and not (d and d.bc == q) then keep[#keep + 1] = p end
        end
        if #keep > 0 then out[#out + 1] = { quests = keep, need = math.min(need or #keep, #keep), from = from } end
    end
    if type(s.pre) == "table" then Add(s.pre, tonumber(s.preNeed) or #s.pre, "step") end
    local d, asked = GEN.Questie(q)
    if d then
        if #d.all > 0 then Add(d.all, #d.all, "data") end
        if #d.any > 0 then Add(d.any, 1, "data") end
    else
        -- QuestieDB doesn't have the quest: the reference is all there is, and
        -- against the route's own source that's to confirm in game. Without
        -- QuestieDB's data to ask, the reference counts as before.
        local r = Ref(q)
        if r and #r.pre > 0 then Add(r.pre, #r.pre, asked and "reference" or "data") end
    end
    return out
end

-- QuestieDB's record (GuideQuality:Questie) and whether its data was there to ask.
function GEN.Questie(q)
    local Q = E.GuideQuality
    if not (Q and Q.Questie) then return nil, false end
    return Q:Questie(q, true)
end

-- One character through the route, as the tracker would take them: calls
-- report(code, kind, idx, q, other, extra) for a pickup taken before what it
-- needs is handed in, and for two either-or quests both taken. Pure but for
-- the quest data (req, excl are memoised per quest by the caller).
local function PlayThrough(g, p, req, excl, report, before)
    local steps = g.steps
    local on, turnins, accepts = {}, {}, {}
    for i, s in ipairs(steps) do
        if type(s) == "table" and GEN.Applies(s, p, g) then
            on[i] = true
            local q = tonumber(s.questId)
            if q and s.action == "TURNIN" then
                turnins[q] = turnins[q] or {}
                table.insert(turnins[q], i)
            elseif q and s.action == "ACCEPT" and not accepts[q] then
                accepts[q] = i
            end
        end
    end
    local function Ahead(q, i)
        for _, k in ipairs(turnins[q] or {}) do if k > i then return k end end
        return nil
    end
    local log, done, taken, shuts = {}, {}, {}, {}
    -- What the guides leading here (nextGuideId) handed in for this character.
    for q in pairs(before and before(p) or {}) do done[q] = true end
    for i, s in ipairs(steps) do
        local q = on[i] and tonumber(s.questId)
        if q and q > 0 and s.action == "ACCEPT" and not log[q] and not done[q] then
            local shut = false
            for _, x in ipairs(List(s.excl)) do
                x = tonumber(x)
                if x and (log[x] or done[x]) then shut = true; break end
            end
            if not shut then
                -- Taken already and either-or with this one: the step doesn't
                -- close it, so the tracker offers it and the game says no.
                for x in pairs(excl(q)) do
                    if taken[x] then report("exclusive", "fatal", i, math.min(q, x), math.max(q, x)) end
                end
                for t in pairs(shuts[q] or {}) do
                    if not excl(q)[t] then report("exclusive", "fatal", i, math.min(q, t), math.max(q, t)) end
                end
                for _, r in ipairs(req(q, s)) do
                    local have, late = 0, nil
                    for _, x in ipairs(r.quests) do
                        local k = not done[x] and Ahead(x, i)
                        if k and not (accepts[x] and steps[accepts[x]].optional) then late = late or x else have = have + 1 end
                    end
                    if late and have < r.need then
                        report("prereqOrder", r.from == "reference" and "confirm" or "fatal", i, q, late, Ahead(late, i))
                    end
                end
                taken[q] = i
                log[q] = true
                for x in pairs(excl(q)) do shuts[x] = shuts[x] or {}; shuts[x][q] = true end
            end
        elseif q and q > 0 and s.action == "TURNIN" and log[q] then
            log[q] = nil
            done[q] = true
        end
    end
end

-- Prerequisite order and either-or quests for every character the route
-- can meet; each finding once. Pure but for the quest data.
function GEN.CharacterChecks(g, out)
    local reqs, excls = {}, {}
    local function req(q, s)
        local key = q .. ":" .. tostring(s)
        if not reqs[key] then reqs[key] = GEN.Requirements(q, s) end
        return reqs[key]
    end
    local function excl(q)
        if not excls[q] then
            local set = {}
            local d = GEN.Questie(q)
            for _, x in ipairs(d and d.x or {}) do set[tonumber(x) or 0] = true end
            excls[q] = set
        end
        return excls[q]
    end
    local said = {}
    local function report(code, severity, idx, q, other, at)
        local key = code .. ":" .. q .. ":" .. tostring(other)
        if said[key] then return end
        said[key] = true
        if code == "prereqOrder" then
            Finding(out, code, severity, idx, (L["Quest %s is taken before quest %s it needs is handed in (step %d)."]):format(
                GEN.Title(q), GEN.Title(other), at or 0), L["the step's prerequisites and the quest data"])
        else
            Finding(out, code, severity, idx, (L["Quests %s and %s shut each other out, and the route takes both."]):format(
                GEN.Title(q), GEN.Title(other)), L["the step's exclusive quests"])
        end
    end
    -- The guides that lead here, once per side, race and class (a route
    -- choice belongs to its own guide, so those steps don't count).
    local GR = E.GuideReliability
    local chain = {}
    if GR and GR.ChainTo and GR.Leaves and E.GetAllGuides then
        chain = GR.ChainTo(g, E:GetAllGuides())
        table.remove(chain)
    end
    local seen = {}
    local function before(p)
        if #chain == 0 then return nil end
        local key = p.side .. "|" .. p.class .. "|" .. p.race
        if not seen[key] then seen[key] = (GR.Leaves(chain, p)) end
        return seen[key]
    end
    for _, p in ipairs(GEN.Profiles(g)) do PlayThrough(g, p, req, excl, report, before) end
end

-- Pure on the steps and the quest data.
function GEN.Semantic(g)
    local out = {}
    if type(g) ~= "table" or type(g.steps) ~= "table" then return out end
    local steps = g.steps
    -- Quests in the route: where each is taken and handed in (first time).
    local accept, turnin = {}, {}
    for i, s in ipairs(steps) do
        local q = type(s) == "table" and tonumber(s.questId)
        if q and q > 0 then
            if s.action == "ACCEPT" and not accept[q] then accept[q] = i end
            if s.action == "TURNIN" and not turnin[q] then turnin[q] = i end
        end
    end
    -- Order: a pickup after its prerequisites' hand-ins in this route. A
    -- draft as it stands; any other route for each character it can meet.
    local draft = type(g.generated) == "table"
    local entries = {}
    for q, i in pairs(accept) do
        local e = { q = q, accept = { step = steps[i] } }
        entries[#entries + 1] = e
        local pre, wanted = GEN.PreOf(e)
        local late = {}
        for _, p in ipairs(pre) do
            if turnin[p] and turnin[p] > i and not (accept[p] and steps[accept[p]].optional) then late[#late + 1] = p end
        end
        if draft and #late > 0 and #pre - #late < wanted then
            Finding(out, "prereqOrder", "fatal", i, (L["Quest %s is taken before quest %s it needs is handed in (step %d)."]):format(
                GEN.Title(q), GEN.Title(late[1]), turnin[late[1]]), L["the step's prerequisites and the quest data"])
        end
    end
    table.sort(entries, function(a, b) return a.q < b.q end)
    local _, looped = GEN.Acyclic(entries)
    if #looped > 0 then
        Finding(out, "prereqLoop", "fatal", accept[looped[1]], (L["These quests need each other first: %s."]):format(IdList(looped)),
            L["the step's prerequisites and the quest data"])
    end
    if not draft then GEN.CharacterChecks(g, out) end
    -- Two quests that shut each other out, both taken on the same conditions.
    for q, i in pairs(draft and accept or {}) do
        local s = steps[i]
        for _, x in ipairs(type(s.excl) == "table" and s.excl or {}) do
            local j = accept[tonumber(x)]
            if j and q < tonumber(x) and not s.optional and not steps[j].optional and SameCondition(s, steps[j]) then
                Finding(out, "exclusive", "fatal", math.max(i, j), (L["Quests %s and %s shut each other out, and the route takes both."]):format(
                    GEN.Title(q), GEN.Title(x)), L["the step's exclusive quests"])
            end
        end
    end
    -- The quest data's side (advice: the packs' own conditions win).
    local side = g.faction
    if side == "Alliance" or side == "Horde" then
        for q, i in pairs(accept) do
            local s, r = steps[i], Ref(q)
            if r and s.faction == nil and OtherSide(side, r.side) then
                Finding(out, "otherSide", "advisory", i, (L["Our quest data lists %s for the other side."]):format(GEN.Title(q)),
                    L["the quest data"])
            end
        end
    end
    -- Skills: no target past the cap without training first.
    local start = type(g.generated) == "table" and type(g.generated.start) == "table" and g.generated.start or nil
    local caps, last = {}, {}
    if start and type(start.skillName) == "string" then caps[start.skillName] = tonumber(start.cap) end
    for i, s in ipairs(steps) do
        local name = s.skillName
        if type(name) == "string" then
            if s.action == "TRAIN_RANK" then caps[name] = math.max(caps[name] or 0, tonumber(s.skillCap) or 0)
            elseif s.action == "SKILL_TARGET" then
                local t = tonumber(s.skillTarget) or 0
                if caps[name] and t > caps[name] then
                    Finding(out, "skillCap", "fatal", i, (L["%s goes to %d before training past %d."]):format(Clean(name), t, caps[name]),
                        L["the route's training steps"])
                end
                if last[name] and t < last[name] then
                    Finding(out, "skillOrder", "advisory", i, (L["%s goes down to %d after %d."]):format(Clean(name), t, last[name]), nil)
                end
                last[name] = math.max(last[name] or 0, t)
            end
        end
    end
    -- Walkthroughs: bosses, their order, the way in.
    if g.kind == "walkthrough" then
        local n = type(g.bosses) == "table" and #g.bosses or 0
        local seen, prev, hasEntrance = {}, 0, g.entrance ~= nil
        for i, s in ipairs(steps) do
            if s.action == "BOSS" then
                local b = tonumber(s.bossIndex)
                if not b or b < 1 or b > n or b % 1 ~= 0 then
                    Finding(out, "bossUnknown", "fatal", i, L["This boss step names a boss that isn't in the walkthrough's list."], L["the walkthrough's bosses"])
                else
                    if b < prev and not s.wing then
                        Finding(out, "bossOrder", "advisory", i, (L["Boss %d comes after boss %d: check the order."]):format(b, prev), L["the walkthrough's bosses"])
                    end
                    seen[b] = true
                    prev = math.max(prev, b)
                end
            elseif s.action == "TRAVEL" and s.dungeon then
                hasEntrance = true
            end
        end
        for b = 1, n do
            if not seen[b] then
                local name = type(g.bosses[b]) == "table" and g.bosses[b].name or tostring(b)
                Finding(out, "bossMissing", "advisory", nil, (L["No step for %s."]):format(Clean(name)), L["the walkthrough's bosses"])
            end
        end
        if not hasEntrance then
            Finding(out, "noEntrance", "advisory", nil, L["The draft doesn't say where the entrance is."], L["the walkthrough"])
        end
    end
    -- What the generator noted when it made the draft.
    local gen = type(g.generated) == "table" and g.generated or {}
    for _, x in ipairs(type(gen.issues) == "table" and gen.issues or {}) do
        if type(x) == "table" and x.text then
            Finding(out, x.code or "generator", x.severity == "fatal" and "fatal" or "advisory", nil, x.text, x.evidence)
        end
    end
    table.sort(out, function(a, b)
        if (a.severity == "fatal") ~= (b.severity == "fatal") then return a.severity == "fatal" end
        return (a.idx or 0) < (b.idx or 0)
    end)
    return out
end

GEN.OWN_CHECKS = { generatedDraft = true, draftSemantics = true }

-- Semantic findings and the guide checks: errors are fatal, warnings advice.
-- Returns findings, the number of fatal ones.
function GEN.Validate(g)
    local out = GEN.Semantic(g)
    if E.CheckGuide then
        for _, f in ipairs(E:CheckGuide(g)) do
            if not GEN.OWN_CHECKS[f.check] and (f.severity or 1) >= 2 then
                out[#out + 1] = { code = f.check, severity = f.confirm and "confirm" or f.severity >= 3 and "fatal" or "advisory", idx = f.idx,
                    text = Clean(f.text), evidence = f.evidence and Clean(f.evidence) or nil }
            end
        end
    end
    local fatal = 0
    for _, f in ipairs(out) do if f.severity == "fatal" then fatal = fatal + 1 end end
    return out, fatal
end

local function ReviewerName()
    local n = UnitName and Plain(UnitName("player"))
    return type(n) == "string" and n ~= "" and n or nil
end

-- A reviewer's decision, kept with the draft: { decision = "approved" |
-- "rejected", at, by, note, fatal, advisory, findings = { ... } }. Approval
-- is refused while a fatal finding is left. Returns the record, or nil and why.
function GEN.Decide(g, decision, note, now)
    if type(g) ~= "table" or type(g.generated) ~= "table" then return nil, L["That isn't a generated draft."] end
    decision = decision == "rejected" and "rejected" or "approved"
    local findings, fatal = GEN.Validate(g)
    if decision == "approved" and fatal > 0 then
        return nil, (L["%d problems must be fixed first: %s"]):format(fatal, findings[1].text), findings
    end
    local kept, advisory = {}, 0
    for _, f in ipairs(findings) do
        if f.severity ~= "fatal" then advisory = advisory + 1 end
        if #kept < GEN.MAX_REVIEW_FINDINGS then
            kept[#kept + 1] = { code = f.code, severity = f.severity, idx = f.idx, text = f.text, evidence = f.evidence }
        end
    end
    local rec = { decision = decision, at = now or Now(), by = ReviewerName(), note = note and note ~= "" and Clean(note):sub(1, 200) or nil,
        fatal = fatal, advisory = advisory, findings = kept }
    g.generated.review = rec
    g.generated.reviewed = decision == "approved"
    return rec, nil, findings
end

---------------------------------------------------------------------------
-- Studio wiring: the commands, the help, the publish rule, the guide check
---------------------------------------------------------------------------
local SP = E.StudioPro
if SP then
    if SP.HELP then
        table.insert(SP.HELP, L["/ag studio gen <kind>: a draft guide made from the loaded packs (quests, leveling, zone, profession, rep, collect, dungeon, hardcore, speed, complete)"])
        table.insert(SP.HELP, L["/ag studio drafts: your drafts (show, open, play, reviewed, bench, delete)"])
        table.insert(SP.HELP, L["/ag studio bench <route>[, <route>]: the same measures for routes side by side"])
    end
    if SP.Command and not SP.genWrapped then
        SP.genWrapped = true
        local base = SP.Command
        function SP:Command(rest)
            local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
            word = (word or ""):lower()
            if word == "gen" or word == "generate" then return GEN:Generate(arg)
            elseif word == "drafts" then return GEN:DraftsCommand(arg)
            elseif word == "bench" and GEN.BenchCommand then return GEN:BenchCommand(arg) end
            return base(self, rest)
        end
    end
    -- A generated route can't be published until someone has reviewed it.
    if SP.PublishCheck and not SP.genPublishWrapped then
        SP.genPublishWrapped = true
        local check = SP.PublishCheck
        function SP.PublishCheck(guide)
            local blockers, warnings, res = check(guide)
            if GEN.Unreviewed(guide) then
                table.insert(blockers, L["Made by the guide generator and not reviewed yet. Check it, then /ag studio drafts reviewed (with it open in the editor)."])
            end
            -- Checked again now: the draft may have changed since the review.
            if type(guide) == "table" and type(guide.generated) == "table" then
                for _, f in ipairs((GEN.Validate(guide))) do
                    if f.severity == "fatal" then
                        table.insert(blockers, (f.idx and (L["Step %d: "]):format(f.idx) or "") .. f.text)
                    end
                end
            end
            return blockers, warnings, res
        end
    end
end

if E.RegisterGuideCheck then
    E:RegisterGuideCheck("generatedDraft", function(g)
        if not GEN.Unreviewed(g) then return {} end
        local out = { { severity = 2, text = L["Made by the guide generator and not reviewed yet."],
            evidence = L["the route's generated label"] } }
        for i, s in ipairs(g.steps or {}) do
            if s.drafted then
                out[#out + 1] = { idx = i, severity = 1, text = L["Written by the generator, not copied from a pack: check it."] }
            end
        end
        return out
    end, { label = L["Generated drafts"], weight = 0.5 })
    E:RegisterGuideCheck("draftSemantics", function(g)
        if type(g) ~= "table" or type(g.generated) ~= "table" then return {} end
        local out = {}
        for _, f in ipairs(GEN.Semantic(g)) do
            out[#out + 1] = { idx = f.idx, severity = f.severity == "fatal" and 3 or 2, text = f.text, evidence = f.evidence }
        end
        return out
    end, { label = L["Draft checks"], weight = 1 })
end

-- A draft you were following is loaded again at login.
if E.LoadSavedImports and not GEN.loadWrapped then
    GEN.loadWrapped = true
    local load = E.LoadSavedImports
    function E:LoadSavedImports(...)
        load(self, ...)
        local active = AetherGuideCharDB and AetherGuideCharDB.activeGuideId
        if type(active) == "string" and active:find("^draft_") and not self:GetGuide(active) and type(AetherGuideDB) == "table"
            and type(AetherGuideDB.guideDrafts) == "table" then
            local g = GEN.Get(active)
            if g then pcall(self.RegisterGuide, self, g) end
        end
    end
end

-- Home: your drafts (order 83).
function GEN.Items()
    local out = {}
    local list = type(AetherGuideDB) == "table" and type(AetherGuideDB.guideDrafts) == "table" and AetherGuideDB.guideDrafts.list or {}
    for i, r in ipairs(list) do
        if i > 3 then break end
        local n = i
        out[#out + 1] = { icon = "Interface\\Icons\\INV_Misc_Note_05",
            text = Clean(r.title) .. (r.reviewed and "" or (" " .. L["(not reviewed)"])),
            tip = function() return Clean(r.title), { { text = L["Click to check the draft."], color = "muted" } } end,
            click = function() GEN:Show(n) end }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "guideDrafts", order = 84, head = L["Your drafts"], items = GEN.Items })
end
