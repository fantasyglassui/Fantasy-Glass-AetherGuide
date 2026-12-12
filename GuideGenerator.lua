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
    local pool = {}
    for _, id in ipairs(ids) do
        local g = guides[id]
        for _, s in ipairs(g.steps) do
            local q = type(s) == "table" and tonumber(s.questId)
            if q and q > 0 and (HasPlace(s) or s.gameWaypoint) and (not opts.fits or opts.fits(s)) then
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
    -- Objectives from the pickup's own route when it has them.
    for _, e in pairs(pool) do
        if e.accept and e.doneFrom and e.doneFrom ~= e.accept.guide.id then
            local mine = {}
            for _, s in ipairs(e.accept.guide.steps) do
                if s.action == "COMPLETE" and tonumber(s.questId) == e.q and (not opts.fits or opts.fits(s)) then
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
        generated = { kind = meta.kind or "draft", at = Now(), sources = names, reviewed = false, note = meta.note },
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

function GEN.MarkReviewed(n)
    local g, rec = GEN.Get(n)
    if not g then return false, rec end
    g.generated.reviewed = true
    local text = E:ExportGuideToString(g)
    if text then rec.text = text end
    rec.reviewed = true
    return true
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
    if GEN.Unreviewed(g) then
        out[#out + 1] = L["Made by the guide generator from the loaded packs. Not reviewed yet: check it before you rely on it or share it."]
    else
        out[#out + 1] = L["Made by the guide generator; you marked it reviewed."]
    end
    if g.protected then out[#out + 1] = L["Made from protected routes: you can play and change it, but not share it."] end
    out[#out + 1] = GEN.SummaryText(g)
    local gen = g.generated or {}
    if type(gen.sources) == "table" and #gen.sources > 0 then
        out[#out + 1] = (L["From: %s"]):format(Clean(table.concat(gen.sources, ", ")))
    end
    if gen.note then out[#out + 1] = Clean(gen.note) end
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

-- Prerequisites a quest still needs that the plan doesn't give it. Pure on look.
function GEN.Missing(e, planned, done)
    local need = {}
    local s = e.accept and e.accept.step
    local pre = {}
    for _, p in ipairs(s and type(s.pre) == "table" and s.pre or {}) do pre[#pre + 1] = tonumber(p) end
    local r = Ref(e.q)
    for _, p in ipairs(r and r.pre or {}) do pre[#pre + 1] = tonumber(p) end
    local have, wanted = 0, #pre
    if s and tonumber(s.preNeed) and type(s.pre) == "table" then wanted = math.min(wanted, tonumber(s.preNeed)) end
    for _, p in ipairs(pre) do
        if done(p) or planned[p] then have = have + 1 else need[#need + 1] = p end
    end
    return have >= wanted and {} or need
end

-- Keep the quests whose prerequisites are done or in the plan, a few rounds
-- so chains inside the plan come along. Pure on done.
function GEN.KeepReachable(entries, done)
    local planned, keep, byQ = {}, {}, {}
    for _, e in ipairs(entries) do byQ[e.q] = e end
    for _ = 1, 8 do
        local more = false
        for _, e in ipairs(entries) do
            if not planned[e.q] and #GEN.Missing(e, planned, done) == 0 then planned[e.q] = true; more = true end
        end
        if not more then break end
    end
    for _, e in ipairs(entries) do if planned[e.q] then keep[#keep + 1] = e end end
    return keep, #entries - #keep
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

-- Build a draft from pool entries. opts = { kind, title, who, personal, side, note, minLevel, maxLevel }.
function GEN.Build(entries, opts)
    local who = opts.who or {}
    local stops = GEN.Stops(entries, Look(who, opts.personal), opts.personal and who.start or nil, opts.extras)
    local steps, sources = GEN.StepsFrom(stops, opts.personal and who.start or nil)
    return GEN.NewDraft(steps, { kind = opts.kind, title = opts.title, side = opts.side, sources = sources,
        note = opts.note, minLevel = opts.minLevel, maxLevel = opts.maxLevel })
end

-- 8011: any quests by id. Their prerequisites the packs place come along.
function GEN:FromQuests(ids, who, pool)
    who = who or GEN.Me()
    pool = pool or self:LivePool(who.side)
    local want, missing = {}, {}
    local function AddWithPre(q, depth)
        if want[q] or depth > 10 then return end
        local e = pool[q]
        if not e then missing[#missing + 1] = q; return end
        want[q] = true
        for _, p in ipairs(GEN.Missing(e, {}, function() return false end)) do
            if not who.done(p) then AddWithPre(p, depth + 1) end
        end
    end
    for _, q in ipairs(ids) do AddWithPre(tonumber(q), 0) end
    local entries = SortedEntries(pool, function(q) return want[q] end)
    local cut = Cap(entries)
    local note
    if #missing > 0 then note = (L["Not placed by any loaded pack, left out: %s"]):format(table.concat(missing, ", ")) end
    if cut > 0 then note = (note and (note .. " ") or "") .. (L["%d more quests left out (a draft holds %d)."]):format(cut, GEN.MAX_QUESTS) end
    return GEN.Build(entries, { kind = "quests", title = (L["%d chosen quests"]):format(#ids), who = who, personal = true,
        side = who.side, note = note })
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
    out[#out + 1] = L["/ag studio drafts show, open, play, reviewed, bench or delete <n>; clear deletes them all"]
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
            w.generated.reviewed = true
            ed.dirty = true
            return Say(L["marked reviewed. Save it in the editor to keep that."])
        end
        local ok, why = GEN.MarkReviewed(arg)
        if not ok then return Say(why) end
        return Say(L["marked reviewed. It can be published now."])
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
