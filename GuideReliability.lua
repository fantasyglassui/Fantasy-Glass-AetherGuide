-- AetherGuide/GuideReliability.lua
-- 9.0 work order 13: guide reliability and player feedback. Built on the
-- step reports (StepReport.lua), the step notes (Feedback.lua), the bug
-- report's redaction (Resilience.lua), the shared confidence and guide
-- checks (DataLayer.lua), your own observations (GuideEvidence.lua,
-- QuestVerification.lua) and the campaign's stable step ids (the guide
-- manifest, tools/content_release.py in the campaign).
--
--   Stable step ids     GR.StepId(guide, idx): the same id the guide manifest
--                       gives the step ("id:boss:1", "ACCEPT:q783#1"), so a
--                       report points at a step across guide updates.
--   Evidence (9101)     /ag report evidence: for each part of the step you're
--                       on (where, the quest, its objectives, whether it's for
--                       you), what backs it and of which kind: seen in the
--                       game, documented by reference data, or worked out by
--                       AetherGuide; and the exact source revision (pack and
--                       version, step id, content fingerprint, game build).
--                       "Step text: evidence" adds a one-line summary under
--                       the step (off by default).
--   Issue capture (9102) a step report now keeps the step's stable id, the
--                       game build and why the step is where it is; /ag
--                       report export gives them as plain lines to send,
--                       with your name, realm, guild, group and chat left out.
--   Triage (9103)       GR.Triage: exported reports grouped by stable step id,
--                       worst first; repeated reports link to one issue id.
--                       /ag report triage for yours; tools/triage_reports.lua
--                       for exports from many players.
--   Replay (9104)       each report keeps a small synthetic fixture of what
--                       decided the step (your level, class, race, side, the
--                       quests it names and their state); GR.Replay runs the
--                       same eligibility rules on it with no game at all
--                       (tools/replay_step.lua).
--   Guide checks (9105-9108), with the other guide checks (/ag studio quality):
--     contradictions    a step that needs a quest done and not taken, picks up
--                       a quest it already handed in, is told to abandon a
--                       quest a later step hands in, or is for the other side
--     quantities        a number in the step's text that disagrees with the
--                       step's count, or with your quest log's objective
--     coordinate units  percent written as normalised (0-1) or the other way
--                       round; publishing a route (/ag studio publish) is
--                       blocked on a sure one
--     hand-off          what a guide leaves you with against what its next
--                       guide expects: side, level, quests in your log, quests done
--   Evidence expiry (9109) observations made on another game build, or for a
--                       step whose content changed since, are marked to be
--                       checked again (your recipes, drops, event hand-ins,
--                       quest points and escort walks); the evidence says so.
--   Correction preview (9110) /ag report fix here|note <text>|optional|after <n>:
--                       what the change would do to the step and to the
--                       guide's checks, on a copy; the guide itself is never
--                       changed. /ag report fix save keeps it with a report.
-- Nothing is sent by itself; nothing new is saved but fields on your step
-- reports and the "check again" mark on observations you already keep.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GR = {}
E.GuideReliability = GR

GR.MAX_WHY = 160          -- characters of the failure reason kept with a report
GR.MAX_FIX = 6            -- fields a correction may change
GR.CHAIN_BACK = 12        -- guides followed back for a hand-off
GR.SEVERITY = { offered = 3, cant = 3, place = 2, order = 2, text = 1, other = 1, error = 2 }
GR.KIND_ORDER = { observed = 1, documented = 2, inferred = 3 }
GR.KIND_NAMES = { observed = L["seen in the game"], documented = L["documented"], inferred = L["worked out"] }

local function Plain(v) return E.Plain(v) end
local function Say(text) if E.StepReport and E.StepReport.Say then E.StepReport.Say(text) else E:Print(text) end end

---------------------------------------------------------------------------
-- Stable step ids: the guide manifest's own rule (content_release.step_ids)
---------------------------------------------------------------------------
-- Python's round(): halves go to the even number.
function GR.Round(v)
    local f = math.floor(v)
    local d = v - f
    if d > 0.5 then return f + 1 end
    if d < 0.5 then return f end
    return f % 2 == 0 and f or f + 1
end

local function Num(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
local function IdText(v)
    if Num(v) and v % 1 == 0 then return ("%d"):format(v) end
    return tostring(v)
end

-- A step's identity without its place in the guide. Pure.
function GR.StepBase(s)
    if type(s.stepId) == "string" and s.stepId ~= "" then return "id:" .. s.stepId end
    local action = s.action or "?"
    local base
    if s.questId and s.questId ~= 0 and s.questId ~= false then
        base = action .. ":q" .. IdText(s.questId)
    elseif s.itemId and s.itemId ~= 0 and s.itemId ~= false then
        base = action .. ":i" .. IdText(s.itemId)
    else
        local where = (Num(s.x) and Num(s.y)) and (IdText(GR.Round(s.x)) .. "," .. IdText(GR.Round(s.y))) or "-"
        local map = s.zoneMapId
        if not map or map == 0 then map = 0 end
        base = action .. ":m" .. IdText(map) .. "@" .. where
    end
    if s.choice and s.choice ~= "" then base = base .. "/" .. tostring(s.choice) end
    return base
end

-- Every step's id, in order: its base and which time that base comes up. Pure.
function GR.StepIds(steps)
    local seen, out = {}, {}
    for i, s in ipairs(steps or {}) do
        local b = GR.StepBase(s)
        seen[b] = (seen[b] or 0) + 1
        out[i] = b:sub(1, 3) == "id:" and b or (b .. "#" .. seen[b])
    end
    return out
end

local idMemo = setmetatable({}, { __mode = "k" })
local function StepIndex(g)
    local m = idMemo[g.steps]
    local stamp = E.GuideStamp and E:GuideStamp(g) or E.registryRevision
    if not m or m.n ~= #g.steps or m.stamp ~= stamp then
        m = { n = #g.steps, stamp = stamp, ids = GR.StepIds(g.steps), positions = {} }
        for i, id in ipairs(m.ids) do
            -- false records a collision, even when three or more rows share the ID.
            if m.positions[id] == nil then m.positions[id] = i else m.positions[id] = false end
        end
        idMemo[g.steps] = m
    end
    return m
end

function GR.StepId(g, idx)
    if type(g) ~= "table" or type(g.steps) ~= "table" or not g.steps[idx] then return nil end
    return StepIndex(g).ids[idx]
end

-- The step a stable id points at now, or nil.
function GR.FindStep(g, sid)
    if type(g) ~= "table" or type(g.steps) ~= "table" or type(sid) ~= "string" then return nil end
    local index = StepIndex(g).positions[sid]
    if index == false then return nil, "ambiguous" end
    return index
end

local function ClientBuild()
    if not GetBuildInfo then return "unknown" end
    local version, build = GetBuildInfo()
    version, build = Plain(version), Plain(build)
    if version and build then return tostring(version) .. "." .. tostring(build) end
    return tostring(build or version or "unknown")
end
GR.ClientBuild = ClientBuild

---------------------------------------------------------------------------
-- 9101 Evidence drawer
---------------------------------------------------------------------------
-- The pack a guide came in, and its version: { title, version } or nil.
function GR.PackOf(g)
    local P = E.Packs
    if not (P and P.List and g) then return nil end
    local ok, list = pcall(P.List, P)
    if not ok or type(list) ~= "table" then return nil end
    for _, p in ipairs(list) do
        for _, id in ipairs(p.guides or {}) do
            if id == g.id then return { title = p.title or p.id, version = p.version } end
        end
    end
    return nil
end

-- The source revision of a step: { guide, pack, version, sid, content, build }.
function GR.Revision(g, idx)
    local s = g and g.steps and g.steps[idx]
    if not s then return nil end
    local pack = GR.PackOf(g)
    local okF, content = false, nil
    if E.StepContentFingerprint then okF, content = pcall(E.StepContentFingerprint, E, s) end
    return { guide = g.id, title = g.title, pack = pack and pack.title, version = pack and pack.version or g.version,
        sid = GR.StepId(g, idx), content = okF and content or nil, build = ClientBuild(), product = E.PRODUCT_VERSION }
end

local function Row(rows, field, kind, text, extra)
    local r = { field = field, kind = kind, text = text }
    for k, v in pairs(extra or {}) do r[k] = v end
    rows[#rows + 1] = r
    return r
end

-- 9109: an observation made on another game build, or for a step whose content
-- changed since, is to be checked again. Returns nil (still good) or why
-- ("build" or "content"). obs = { build, content }. Pure on its inputs.
function GR.Expiry(obs, build, content)
    if type(obs) ~= "table" then return nil end
    if obs.revalidate then return obs.revalidate == "content" and "content" or "build" end
    local b = obs.build ~= nil and tostring(obs.build) or nil
    -- A build that says only its number is compared with the number.
    if b and build and b ~= build and b ~= tostring(build):match("([^%.]+)$") then return "build" end
    if obs.content and content and obs.content ~= content then return "content" end
    return nil
end

local function ExpiryText(why, obs)
    if why == "content" then return L["the step changed since: check again"] end
    return (L["seen on game build %s: check again"]):format(tostring(obs and obs.build or "?"))
end

-- The evidence for each part of step idx: { revision, rows = { { field,
-- kind = "observed" | "documented" | "inferred", text, expired } } }.
function GR:Evidence(g, idx)
    local s = g and g.steps and g.steps[idx]
    if not s then return nil end
    local rev = GR.Revision(g, idx)
    local rows = {}
    local q = tonumber(s.questId)
    -- Where
    if s.x and s.y then
        if s.verified == true then Row(rows, "place", "observed", L["The guide's authors checked this step in the game."]) end
        local V = type(AetherGuideDB) == "table" and type(AetherGuideDB.questVerification) == "table"
            and type(AetherGuideDB.questVerification.observations) == "table" and AetherGuideDB.questVerification.observations
        local o = V and V[g.id .. ":" .. idx]
        if type(o) == "table" and o.mapId then
            local why = GR.Expiry(o, rev.build, rev.content)
            Row(rows, "place", "observed", (L["You captured the game's quest point here: map %d (%.1f, %.1f)."]):format(o.mapId,
                (tonumber(o.x) or 0) * 100, (tonumber(o.y) or 0) * 100), { expired = why and ExpiryText(why, o) })
        end
        local ref = q and E.GuidePointReference and E.GuidePointReference[q .. ":" .. tostring(s.action)]
        if type(ref) == "table" and tonumber(ref[1]) then
            Row(rows, "place", "documented", (L["Reference point: %s, map %d (%.1f, %.1f)."]):format(tostring(ref[6] or L["quest point data"]),
                ref[1], tonumber(ref[2]) or 0, tonumber(ref[3]) or 0))
        end
        local FL, G = E.Floors, E.Guidance
        local key = G and G.SpotKey and G.SpotKey(s)
        if key and G.Learned and G:Learned("floors")[key] then
            Row(rows, "place", "observed", L["You finished a step here before: its floor was saved then."])
        elseif FL and FL.Saved and FL:Saved(s) then
            Row(rows, "place", "documented", L["The floor for this spot comes with the add-on."])
        end
        if not (s.verified == true or (type(o) == "table" and o.mapId) or type(ref) == "table") then
            Row(rows, "place", "inferred", L["The spot is the guide's own; nothing here confirms it."])
        end
    end
    -- The quest
    if q then
        local r = E.Entity and E:Entity("quest", q)
        if r then
            Row(rows, "quest", "documented", (L["Reference data knows quest %d (%s, from %d sources)."]):format(q,
                E:ConfidenceLabel(r.confidence), (function() local n, seen = 0, {}; for _, list in pairs(r.sources or {}) do
                    for _, v in ipairs(list) do if not seen[v.source] then seen[v.source] = true; n = n + 1 end end end; return n end)()))
        end
        local done = E.IsQuestDone and E:IsQuestDone(q)
        local onq = C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q))
        if done then Row(rows, "quest", "observed", L["The game says you handed this quest in."])
        elseif onq then Row(rows, "quest", "observed", L["The game shows this quest in your log."]) end
        -- Objectives and their numbers (9106)
        local QM = E.QuestMastery
        local objs = onq and QM and QM.LogObjectives and QM.LogObjectives(q) or {}
        for _, o in ipairs(objs) do
            if o.need then Row(rows, "objective", "observed", (L["Your quest log asks: %s (%d needed)."]):format(o.text, o.need)) end
        end
        for _, m in ipairs(GR.QuantityMismatches(s, objs)) do Row(rows, "objective", "inferred", m.text, { problem = true }) end
    end
    -- Whether it's for you, and why it's where it is
    local Why = E.Why
    if Why and Why.Explain then
        local ok, done, reasons = pcall(Why.Explain, Why, g, idx)
        if ok and type(reasons) == "table" and reasons[1] then
            Row(rows, "state", "inferred", (L["AetherGuide works out: %s"]):format(table.concat(reasons, " ")))
        end
    end
    if E.StepConfidence then
        local c = E:StepConfidence(s)
        if c then Row(rows, "confidence", "inferred", (L["How sure the step is, from its sources: %s."]):format(E:ConfidenceLabel(c))) end
    end
    if g.generated or g.draft or s.generated then
        Row(rows, "order", "inferred", L["The guide generator made this step from the data; nobody has walked it."])
    end
    table.sort(rows, function(a, b)
        if a.field ~= b.field then return a.field < b.field end
        return GR.KIND_ORDER[a.kind] < GR.KIND_ORDER[b.kind]
    end)
    return { revision = rev, rows = rows }
end

GR.FIELD_NAMES = { place = L["Where"], quest = L["The quest"], objective = L["Objectives"], state = L["For you now"],
    confidence = L["Confidence"], order = L["Order"] }

-- How many rows of each kind: observed, documented, inferred, expired.
function GR.Count(ev)
    local c = { observed = 0, documented = 0, inferred = 0, expired = 0 }
    for _, r in ipairs(ev and ev.rows or {}) do
        c[r.kind] = c[r.kind] + 1
        if r.expired then c.expired = c.expired + 1 end
    end
    return c
end

function GR.RevisionText(rev)
    return (L["Source: %s %s, step id %s, content %s, game build %s."]):format(tostring(rev.pack or L["your own route"]),
        tostring(rev.version or "?"), tostring(rev.sid or "?"), tostring(rev.content or "?"), tostring(rev.build or "?"))
end

function GR:EvidenceText(g, idx)
    local ev = self:Evidence(g, idx)
    if not ev then return L["There's no step here."] end
    local out = { (L["%s, step %d"]):format(tostring(g.title or g.id), idx), GR.RevisionText(ev.revision), "" }
    local last
    for _, r in ipairs(ev.rows) do
        if r.field ~= last then out[#out + 1] = "== " .. (GR.FIELD_NAMES[r.field] or r.field); last = r.field end
        out[#out + 1] = ("  [%s] %s%s"):format(GR.KIND_NAMES[r.kind], r.text, r.expired and (" (" .. r.expired .. ")") or "")
    end
    out[#out + 1] = ""
    out[#out + 1] = L["Seen in the game: the game or you saw it. Documented: reference data says so. Worked out: AetherGuide's own reading."]
    return table.concat(out, "\n")
end

E:RegisterSetting({ key = "stepEvidence", section = "display", default = false,
    label = L["Step text: evidence"],
    tooltip = L["A small grey line under the step: how much of it was seen in the game, documented or worked out. /ag report evidence shows all of it."],
    onChange = function() if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end; if E.RedrawTracker then E.RedrawTracker() end end })

function GR:SummaryLine(g, idx)
    local ev = self:Evidence(g, idx)
    if not ev then return nil end
    local c = GR.Count(ev)
    local text = (L["Evidence: %d seen, %d documented, %d worked out"]):format(c.observed, c.documented, c.inferred)
    if c.expired > 0 then text = text .. " · " .. (L["%d to check again"]):format(c.expired) end
    return text
end

E:RegisterNoteLine("stepEvidence", function(step, guide, idx)
    if E:GetSetting("stepEvidence") ~= true or type(step) ~= "table" or step.virtual or not (guide and idx) then return nil end
    local text = GR:SummaryLine(guide, idx)
    return text and E:ColorText("muted", text) or nil
end, 99)

---------------------------------------------------------------------------
-- 9106 Quantities
---------------------------------------------------------------------------
GR.QUANTITY_VERBS = { "kill", "slay", "collect", "gather", "loot", "get", "bring", "obtain", "recover", "destroy", "free", "use" }

-- Numbers the step's text asks for: { { n, noun } }. "Kill 10 Kobold
-- Vermin", "collect 8 Linen Cloth". Pure.
function GR.NoteQuantities(note)
    local out = {}
    note = tostring(note or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local low = note:lower()
    for _, verb in ipairs(GR.QUANTITY_VERBS) do
        for n, noun in low:gmatch("%f[%a]" .. verb .. "%s+(%d+)%s+([%a][%a' %-]*)") do
            noun = noun:gsub("%s+and%s.*$", ""):gsub("%s+then%s.*$", ""):gsub("%s+at%s.*$", ""):gsub("%s+in%s.*$", "")
                :gsub("%s+from%s.*$", ""):gsub("%s+for%s.*$", ""):gsub("%s+$", "")
            out[#out + 1] = { n = tonumber(n), noun = noun }
        end
    end
    return out
end

local function Singular(w) return (w:gsub("ies$", "y"):gsub("s$", "")) end
local function NounMatch(noun, text)
    noun, text = Singular(noun:lower()), text:lower()
    if noun == "" then return false end
    if text:find(noun, 1, true) then return true end
    local first = noun:match("^(%S+)")
    return first and #first >= 4 and text:find(first, 1, true) ~= nil
end

-- Mismatches between the step's text and its count, or your quest log's
-- objectives (objs = { { text, need } }): { { n, want, noun, source, text } }. Pure.
function GR.QuantityMismatches(step, objs)
    local out = {}
    local said = GR.NoteQuantities(step.note)
    if #said == 0 then return out end
    local count = tonumber(step.count)
    if count and #said == 1 and said[1].n ~= count then
        out[#out + 1] = { n = said[1].n, want = count, noun = said[1].noun, source = "step",
            text = (L["The text says %d %s; the step asks for %d."]):format(said[1].n, said[1].noun, count) }
    end
    for _, q in ipairs(said) do
        for _, o in ipairs(objs or {}) do
            if o.need and o.text and NounMatch(q.noun, o.text) and o.need ~= q.n then
                out[#out + 1] = { n = q.n, want = o.need, noun = q.noun, source = "log",
                    text = (L["The text says %d %s; your quest log asks for %d."]):format(q.n, q.noun, o.need) }
                break
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9105 Contradictions
---------------------------------------------------------------------------
GR.RACE_SIDE = { Human = "Alliance", Dwarf = "Alliance", NightElf = "Alliance", Gnome = "Alliance",
    Orc = "Horde", Scourge = "Horde", Tauren = "Horde", Troll = "Horde" }

local function List(v)
    if v == nil then return {} end
    if type(v) == "table" then return v end
    return { v }
end

local function Filters(s) return tostring(s.class) .. "|" .. tostring(s.race) .. "|" .. tostring(s.faction) .. "|" .. tostring(s.choice) end

-- The note tells you to abandon the quest: the word itself (not "abandoned",
-- as in "8 Abandoned Belongings" or "the abandoned smithy"), and not as the
-- way to try again ("if it goes badly, abandon and retake the quest").
local function SaysAbandon(s)
    local note = type(s.note) == "string" and s.note:lower() or ""
    for sentence in (note .. "."):gmatch("[^%.!?;]+") do
        if sentence:find("%f[%a]abandon%f[%A]") and not (sentence:find("%f[%a]if%f[%A]") or sentence:find("again")
            or sentence:find("%f[%a]retake") or sentence:find("%f[%a]re%-take")) then
            return true
        end
    end
    return false
end
GR.SaysAbandon = SaysAbandon

-- { { idx, severity, text } } for a guide. Pure.
function GR.Contradictions(guide)
    local out = {}
    local steps = type(guide) == "table" and guide.steps or {}
    local side = guide and guide.faction
    local turnedIn, abandoned = {}, {}
    local function Add(i, sev, text) out[#out + 1] = { idx = i, severity = sev, text = text } end
    for i, s in ipairs(steps) do
        if type(s) == "table" then
            local excl = {}
            for _, x in ipairs(List(s.excl)) do excl[x] = true end
            for _, p in ipairs(List(s.pre)) do
                if excl[p] then Add(i, 3, (L["Step %d needs quest %s done and also never taken."]):format(i, tostring(p))) end
            end
            if s.questId and excl[s.questId] then Add(i, 3, (L["Step %d's quest is one it rules out."]):format(i)) end
            local q = s.questId
            if q and s.action == "ACCEPT" then
                local t = turnedIn[q]
                if t and not guide.repeatable and t.filters == Filters(s) then
                    Add(i, 2, (L["Step %d picks up quest %s again after step %d handed it in."]):format(i, tostring(q), t.idx))
                end
                abandoned[q] = nil
            end
            if q and SaysAbandon(s) then abandoned[q] = { idx = i, filters = Filters(s) } end
            if q and (s.action == "COMPLETE" or s.action == "TURNIN") and not SaysAbandon(s) then
                local a = abandoned[q]
                if a and a.filters == Filters(s) then
                    Add(a.idx, 3, (L["Step %d says to abandon quest %s, but step %d still needs it."]):format(a.idx, tostring(q), i))
                    abandoned[q] = nil
                end
            end
            if q and s.action == "TURNIN" then turnedIn[q] = { idx = i, filters = Filters(s) } end
            if side == "Alliance" or side == "Horde" then
                local fits = s.faction == nil
                for _, f in ipairs(List(s.faction)) do if f == side or f == "Both" then fits = true end end
                if not fits then Add(i, 2, (L["Step %d is for the other side on a %s guide: it never shows."]):format(i, side)) end
                local races = List(s.race)
                if #races > 0 then
                    local any = false
                    for _, r in ipairs(races) do if GR.RACE_SIDE[r] == nil or GR.RACE_SIDE[r] == side then any = true end end
                    if not any then Add(i, 2, (L["Step %d is for races of the other side on a %s guide: it never shows."]):format(i, side)) end
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9107 Coordinate units
---------------------------------------------------------------------------
GR.UNIT_GAP = 3   -- map units between a step and the reference that confirm a unit mix-up

local function RefSpot(s)
    local q = tonumber(s.questId)
    local p = q and E.GuidePointReference and E.GuidePointReference[q .. ":" .. tostring(s.action)]
    if type(p) == "table" and tonumber(p[1]) and tonumber(p[2]) and tonumber(p[3]) then return p[1], p[2], p[3] end
end

-- { { idx, severity, text } }: 3 when sure (a normalised step past 1, or a
-- percent step under 1 that lands on the reference point once scaled), 2
-- when it only looks so, 1 for a guide that mixes units on one map. Pure but
-- for the reference points (spot(step) -> map, x, y in percent).
function GR.CoordUnitIssues(guide, spot)
    spot = spot or RefSpot
    local out = {}
    local units = {}
    local function Add(i, sev, text) out[#out + 1] = { idx = i, severity = sev, text = text } end
    for i, s in ipairs(type(guide) == "table" and guide.steps or {}) do
        local x, y = tonumber(s.x), tonumber(s.y)
        if type(s) == "table" and x and y then
            local unit = s.coordUnit or "percent"
            local m = tonumber(s.zoneMapId)
            if m then
                units[m] = units[m] or {}
                units[m][unit] = units[m][unit] or i
            end
            local rm, rx, ry = spot(s)
            if unit == "normalized" then
                if x > 1 or y > 1 then
                    Add(i, 3, (L["Step %d is marked 0-1 but reads %.1f, %.1f: it looks like percent."]):format(i, x, y))
                elseif rm and m == rm and math.abs(x - rx) <= GR.UNIT_GAP and math.abs(y - ry) <= GR.UNIT_GAP
                    and math.abs(x * 100 - rx) > GR.UNIT_GAP then
                    Add(i, 3, (L["Step %d is marked 0-1 but matches the reference point as percent."]):format(i))
                end
            elseif x <= 1 and y <= 1 and (x > 0 or y > 0) then
                if rm and m == rm and math.abs(x * 100 - rx) <= GR.UNIT_GAP and math.abs(y * 100 - ry) <= GR.UNIT_GAP then
                    Add(i, 3, (L["Step %d reads %.2f, %.2f as percent, but times 100 it is the reference point: it's 0-1."]):format(i, x, y))
                else
                    Add(i, 2, (L["Step %d reads %.2f, %.2f as percent: in a map corner, or written 0-1?"]):format(i, x, y))
                end
            end
        end
    end
    for m, u in pairs(units) do
        if u.percent and u.normalized then
            Add(math.max(u.percent, u.normalized), 1, (L["Map %d has steps in percent and in 0-1: check each is marked right."]):format(m))
        end
    end
    table.sort(out, function(a, b) if a.idx ~= b.idx then return a.idx < b.idx end return a.severity > b.severity end)
    return out
end

---------------------------------------------------------------------------
-- 9108 Hand-off between a guide and its next guide
---------------------------------------------------------------------------
local function Plainly(s) return s.class == nil and s.race == nil and s.choice == nil end

-- A step for this character (9.0 line 04): its class, race and side as the
-- engine reads them (GuideGen.Applies); a step for a route choice counts for
-- nobody here, since a choice belongs to its own guide. Without a character,
-- only steps with no conditions count, as before.
local function For(s, who, g)
    if not who then return Plainly(s) end
    if s.choice ~= nil then return false end
    local GEN = E.GuideGen
    return GEN and GEN.Applies and GEN.Applies(s, who, g) or Plainly(s)
end

-- What a run of guides leaves you with: done = { [q] = true } (handed in),
-- carried = { [q] = true } (picked up and not handed in); for one character
-- (who, from GuideGen.Profiles) or, without, the steps with no conditions. Pure.
function GR.Leaves(guides, who)
    local done, carried = {}, {}
    for _, g in ipairs(guides) do
        for _, s in ipairs(g.steps or {}) do
            local q = tonumber(s.questId)
            if q and For(s, who, g) then
                if s.action == "ACCEPT" then carried[q] = true
                elseif s.action == "TURNIN" then done[q] = true; carried[q] = nil end
            end
        end
    end
    return done, carried
end

local function Before(all)
    local before = {}
    for _, o in pairs(all or {}) do
        if type(o) == "table" and o.nextGuideId then
            before[o.nextGuideId] = before[o.nextGuideId] or {}
            table.insert(before[o.nextGuideId], o)
        end
    end
    for _, list in pairs(before) do table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end) end
    return before
end

-- The guides that lead to g (each one's nextGuideId), nearest last, then g. Pure on all.
function GR.ChainTo(g, all, before)
    before = before or Before(all)
    local chain, seen, at = { g }, { [g.id] = true }, g
    for _ = 1, GR.CHAIN_BACK do
        local p = before[at.id] and before[at.id][1]
        if not p or seen[p.id] then break end
        seen[p.id] = true
        table.insert(chain, 1, p)
        at = p
    end
    return chain
end

-- { { idx, severity, text } } (idx nil: about the guide) for g and its next
-- guide in all ({ [id] = guide }). Each character the two guides can meet
-- (side, race, class) is followed through the guides that lead here; a step
-- of the next guide that another guide leading into it needs (the other way
-- in leaves the quest in your log) is only advice for this way in: the quest
-- is done, so the step passes itself. Pure but for GuideGen.Profiles.
function GR.Handoff(g, all)
    local out = {}
    local function Add(sev, text, idx) out[#out + 1] = { idx = idx, severity = sev, text = text } end
    if type(g) ~= "table" or not g.nextGuideId then return out end
    local n = all and all[g.nextGuideId]
    if type(n) ~= "table" then
        Add(1, (L["The next guide, %s, isn't loaded, so the hand-off can't be checked."]):format(tostring(g.nextGuideId)))
        return out
    end
    local fa, fb = g.faction, n.faction
    if (fa == "Alliance" or fa == "Horde") and (fb == "Alliance" or fb == "Horde") and fa ~= fb then
        Add(3, (L["This guide is for the %s, but the next one (%s) is for the %s."]):format(fa, tostring(n.title or n.id), fb))
    end
    local hi, lo = tonumber(g.maxLevel), tonumber(n.minLevel)
    if hi and lo and lo > hi + 1 then
        Add(2, (L["This guide ends at level %d; the next one starts at %d."]):format(hi, lo))
    end
    local before = Before(all)
    local chain = GR.ChainTo(g, all, before)
    local others = {}
    for _, o in ipairs(before[n.id] or {}) do if o ~= g then others[#others + 1] = GR.ChainTo(o, all, before) end end
    local GEN = E.GuideGen
    local whos = { false }
    if GEN and GEN.Profiles then
        local steps = {}
        for _, x in ipairs({ g, n }) do for _, s in ipairs(x.steps or {}) do steps[#steps + 1] = s end end
        whos = GEN.Profiles({ faction = (fb == "Alliance" or fb == "Horde") and fb or fa, steps = steps })
    end
    local said = {}
    for _, who in ipairs(whos) do
        who = who or nil
        local done, carried = GR.Leaves(chain, who)
        local own, accepted = {}, {}
        for i, s in ipairs(n.steps or {}) do
            local q = tonumber(s.questId)
            if For(s, who, n) then
                if q and s.action == "ACCEPT" then
                    for _, p in ipairs(List(s.pre)) do
                        p = tonumber(p)
                        if p and not own[p] and not done[p] and not said["pre" .. p] then
                            said["pre" .. p] = true
                            Add(1, (L["The next guide's step %d needs quest %d done; nothing before it hands that in."]):format(i, p), nil)
                        end
                    end
                    accepted[q] = true
                elseif q and (s.action == "COMPLETE" or s.action == "TURNIN") and not accepted[q] and not said["log" .. q] then
                    if done[q] then
                        said["log" .. q] = true
                        local otherWay = false
                        for _, c in ipairs(others) do
                            local _, carry = GR.Leaves(c, who)
                            if carry[q] then otherWay = true; break end
                        end
                        Add(otherWay and 2 or 3, (L["This guide hands in quest %d, but the next guide's step %d still expects it in your log."]):format(q, i))
                    elseif not carried[q] then
                        said["log" .. q] = true
                        Add(2, (L["The next guide's step %d expects quest %d in your log; this guide never picks it up."]):format(i, q))
                    end
                end
                if q and s.action == "TURNIN" then own[q] = true end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The guide checks (with the studio's: /ag studio quality)
---------------------------------------------------------------------------
if E.RegisterGuideCheck then
    E:RegisterGuideCheck("reliability.contradictions", function(guide)
        local out = {}
        for _, f in ipairs(GR.Contradictions(guide)) do
            f.evidence = L["The route's own steps."]
            out[#out + 1] = f
        end
        return out
    end, { label = L["Contradicting steps"], weight = 1.5, area = "dependencies" })
    E:RegisterGuideCheck("reliability.quantities", function(guide)
        local out = {}
        local QM = E.QuestMastery
        for i, s in ipairs(guide.steps or {}) do
            local objs = {}
            local q = tonumber(s.questId)
            if q and QM and QM.LogObjectives and C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) then
                objs = QM.LogObjectives(q)
            end
            for _, m in ipairs(GR.QuantityMismatches(s, objs)) do
                out[#out + 1] = { idx = i, severity = 2, text = (L["Step %d: %s"]):format(i, m.text),
                    evidence = m.source == "log" and L["Your quest log."] or L["The route's own steps."],
                    fix = m.source == "log" and { count = m.want } or nil }
            end
        end
        return out
    end, { label = L["Objective numbers"], weight = 1, area = "clarity" })
    E:RegisterGuideCheck("reliability.coordUnits", function(guide)
        local out = {}
        for _, f in ipairs(GR.CoordUnitIssues(guide)) do f.evidence = L["The route's own steps and the quest point data."]; out[#out + 1] = f end
        return out
    end, { label = L["Coordinate units"], weight = 1.5, area = "references" })
    E:RegisterGuideCheck("reliability.handoff", function(guide)
        local out = {}
        for _, f in ipairs(GR.Handoff(guide, E:GetAllGuides())) do f.evidence = L["This guide and the next one."]; out[#out + 1] = f end
        return out
    end, { label = L["Hand-off to the next guide"], weight = 1, area = "dependencies" })
end

---------------------------------------------------------------------------
-- 9104 Fixtures and replay
---------------------------------------------------------------------------
GR.FIXTURE_FIELDS = { "action", "questId", "class", "race", "faction", "pre", "preNeed", "excl", "minLevel" }

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end
GR.Copy = Copy

-- The state that decides step idx, as plain data:
-- { v, guide, step, sid, s = { the step's deciding fields }, player = { level,
-- class, race, faction }, quests = { [q] = "done" | "log" | "ahead" | "none" },
-- conditions = { [field] = applies }, skillWait, skipped, expect = { applicable, availability } }.
function GR.Fixture(g, idx)
    local s = g and g.steps and g.steps[idx]
    if not s then return nil end
    local C = E.StepChecks or {}
    local fx = { v = 1, guide = g.id, step = idx, sid = GR.StepId(g, idx), s = {}, quests = {}, conditions = {} }
    for _, k in ipairs(GR.FIXTURE_FIELDS) do fx.s[k] = Copy(s[k]) end
    local class, race, faction
    if C.PlayerIdentity then class, race, faction = C.PlayerIdentity() end
    local level = math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 0, E.knownLevel or 0)
    fx.player = { level = level, class = Plain(class), race = Plain(race), faction = Plain(faction) }
    local function State(q)
        q = tonumber(q)
        if not q or fx.quests[q] then return end
        if C.IsQuestDone and C.IsQuestDone(q) then fx.quests[q] = "done"
        elseif C.IsOnQuest and C.IsOnQuest(q) then fx.quests[q] = "log"
        else
            local ahead
            for i, st in ipairs(g.steps) do
                if st.action == "TURNIN" and st.questId == q and E:IsStepApplicable(st) then ahead = i; break end
            end
            fx.quests[q] = (ahead and not E:IsStepSkipped(g.id, ahead)) and "ahead" or "none"
        end
    end
    State(s.questId)
    for _, q in ipairs(List(s.pre)) do State(q) end
    for _, q in ipairs(List(s.excl)) do State(q) end
    for field, check in pairs(E.stepConditions or {}) do
        if s[field] ~= nil then
            local ok, applies = pcall(check, s[field], s)
            if ok and applies == false then fx.conditions[field] = false end
        end
    end
    fx.skillWait = E.IsWaitingForSkill and E:IsWaitingForSkill(s) and true or nil
    fx.skipped = E:IsStepSkipped(g.id, idx) or nil
    fx.expect = { applicable = E:IsStepApplicable(s), availability = E:QuestAvailability(s, g) }
    return fx
end

local function Same(want, value)
    if want == value then return true end
    return type(want) == "string" and type(value) == "string" and #want >= 4 and value:lower():sub(1, #want) == want:lower()
end
local function Matches(filter, value)
    if filter == nil then return true end
    if type(filter) == "table" then
        for _, v in ipairs(filter) do if Same(v, value) then return true end end
        return false
    end
    return Same(filter, value)
end

-- The same eligibility rules as the engine (Core.lua's IsStepApplicable and
-- QuestAvailability), on a fixture alone: { applicable, availability, why }.
-- No game API is used. Pure.
function GR.Replay(fx)
    local s, p, qs = fx.s or {}, fx.player or {}, fx.quests or {}
    local out = { applicable = true, availability = "ok" }
    if not Matches(s.class, p.class) then out.applicable, out.why = false, "class"
    elseif not Matches(s.race, p.race) then out.applicable, out.why = false, "race"
    elseif not Matches(s.faction, p.faction) then out.applicable, out.why = false, "faction"
    else
        for field, applies in pairs(fx.conditions or {}) do
            if applies == false then out.applicable, out.why = false, field; break end
        end
    end
    if s.action ~= "ACCEPT" then
        out.availability = fx.skillWait and "wait" or "ok"
        return out
    end
    for _, q in ipairs(List(s.excl)) do
        local st = qs[q]
        if st == "done" or st == "log" then out.availability, out.why = "closed", out.why or ("excl:" .. q); return out end
    end
    local pre = List(s.pre)
    if #pre > 0 then
        local need = tonumber(s.preNeed) or #pre
        local have, could = 0, 0
        for _, q in ipairs(pre) do
            local st = qs[q]
            if st == "done" then have, could = have + 1, could + 1
            elseif st == "log" or st == "ahead" then could = could + 1 end
        end
        if have < need then
            out.availability = could >= need and "wait" or "closed"
            out.why = out.why or "pre"
            return out
        end
    end
    if tonumber(s.minLevel) and (tonumber(p.level) or 0) < tonumber(s.minLevel) then
        out.availability, out.why = "wait", out.why or "level"
        return out
    end
    if fx.skillWait then out.availability = "wait" end
    return out
end

-- Does the replay agree with what the engine saw when the fixture was made?
function GR.ReplayAgrees(fx)
    local r = GR.Replay(fx)
    local e = fx.expect or {}
    return r.applicable == e.applicable and r.availability == e.availability, r
end

---------------------------------------------------------------------------
-- Encoding: one line of key=value pairs, values percent-encoded
---------------------------------------------------------------------------
local function Enc(s) return (tostring(s):gsub("[^%w%-%._~:#@/,]", function(c) return ("%%%02X"):format(c:byte()) end)) end
local function Dec(s) return (tostring(s):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
GR.Enc, GR.Dec = Enc, Dec

-- A table of plain values (numbers, text, booleans, nested tables) as text and back. Pure.
function GR.Serialize(v, depth)
    depth = depth or 0
    if depth > 6 then return "nil" end
    local t = type(v)
    if t == "number" then return (Num(v) and (v % 1 == 0 and ("%d"):format(v) or ("%.4f"):format(v))) or "nil" end
    if t == "boolean" then return v and "true" or "false" end
    if t == "string" then return (("%q"):format(v):gsub("\n", "n")) end
    if t ~= "table" then return "nil" end
    local keys = {}
    for k in pairs(v) do if type(k) == "string" or type(k) == "number" then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) if type(a) ~= type(b) then return type(a) == "number" end return a < b end)
    local parts = {}
    for _, k in ipairs(keys) do
        local key = type(k) == "number" and ("[" .. GR.Serialize(k) .. "]") or (k:match("^[%a_][%w_]*$") and k or ("[" .. ("%q"):format(k) .. "]"))
        parts[#parts + 1] = key .. "=" .. GR.Serialize(v[k], depth + 1)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- Text back into a table, with no code run: only the shapes Serialize writes.
function GR.Deserialize(text)
    text = tostring(text or "")
    local pos = 1
    local function Space() pos = text:find("[^%s]", pos) or (#text + 1) end
    local Value
    local function String()
        local s, e = text:find('^"(.-[^\\])"', pos)
        if text:sub(pos, pos + 1) == '""' then pos = pos + 2; return "" end
        if not s then error("text") end
        local raw = text:sub(s + 1, e - 1)
        pos = e + 1
        return (raw:gsub("\\(%d%d?%d?)", function(d) return string.char(tonumber(d)) end):gsub('\\(.)', "%1"))
    end
    function Value()
        Space()
        local c = text:sub(pos, pos)
        if c == "{" then
            pos = pos + 1
            local t = {}
            Space()
            if text:sub(pos, pos) == "}" then pos = pos + 1; return t end
            while true do
                Space()
                local k
                if text:sub(pos, pos) == "[" then
                    pos = pos + 1
                    k = Value()
                    Space()
                    if text:sub(pos, pos) ~= "]" then error("key") end
                    pos = pos + 1
                else
                    local s, e = text:find("^[%a_][%w_]*", pos)
                    if not s then error("key") end
                    k = text:sub(s, e)
                    pos = e + 1
                end
                Space()
                if text:sub(pos, pos) ~= "=" then error("=") end
                pos = pos + 1
                t[k] = Value()
                Space()
                local d = text:sub(pos, pos)
                pos = pos + 1
                if d == "}" then return t end
                if d ~= "," then error(",") end
            end
        elseif c == '"' then return String()
        elseif text:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif text:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif text:sub(pos, pos + 2) == "nil" then pos = pos + 3; return nil
        else
            local s, e = text:find("^%-?%d+%.?%d*", pos)
            if not s then error("value") end
            pos = e + 1
            return tonumber(text:sub(s, e))
        end
    end
    local ok, v = pcall(Value)
    if ok then return v end
    return nil
end

---------------------------------------------------------------------------
-- 9102 Sanitizing and exporting reports
---------------------------------------------------------------------------
-- Names in your group, for taking out of free text.
local function GroupNames()
    local out = {}
    if not UnitName then return out end
    local units = { "party1", "party2", "party3", "party4", "target", "focus" }
    for i = 1, 40 do units[#units + 1] = "raid" .. i end
    for _, u in ipairs(units) do
        local n = Plain(UnitName(u))
        if type(n) == "string" and #n > 1 and not (UnitIsPlayer and not Plain(UnitIsPlayer(u))) then out[#out + 1] = n end
    end
    return out
end

local function Escape(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end

-- Free text with no private chat: links, chat lines ("[Name] whispers:",
-- "To [Name]:", "[2. Trade] [Name]:"), your name, realm and guild and the
-- names of your group taken out. Pure but for the names.
function GR.Sanitize(text, names)
    if text == nil then return nil end
    text = tostring(text)
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|", " ")
    -- A pasted chat line keeps nothing after its speaker.
    text = text:gsub("%[%d+%.%s*[^%]]*%]%s*%[[^%]]+%]%s*:.*$", "<chat>")
    text = text:gsub("%[[^%]]+%]%s+[Ww]hispers:.*$", "<chat>")
    text = text:gsub("%f[%w][Tt]o%s+%[[^%]]+%]%s*:.*$", "<chat>")
    text = text:gsub("%[[^%]]+%]%s+[Ss]ays:.*$", "<chat>"):gsub("%[[^%]]+%]%s+[Yy]ells:.*$", "<chat>")
    local R = E.Resilience
    if R and R.Redact then text = R.Redact(text) end
    for _, n in ipairs(names or GroupNames()) do text = text:gsub("%f[%w]" .. Escape(n) .. "%f[%W]", "<player>") end
    text = text:gsub("[\r\n\t]+", " "):gsub("%s%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return text ~= "" and text or nil
end

GR.EXPORT_FIELDS = { "guide", "step", "sid", "reason", "build", "version", "map", "x", "y", "level", "class", "race",
    "faction", "questId", "action" }

-- One report as an export line ("AGR1 key=value ..."), or nil for an error entry. Pure but for the names.
function GR.ExportLine(e, names)
    if type(e) ~= "table" or e.kind == "error" then return nil end
    local parts = { "AGR1" }
    local function Put(k, v) if v ~= nil and v ~= "" then parts[#parts + 1] = k .. "=" .. Enc(v) end end
    for _, k in ipairs(GR.EXPORT_FIELDS) do Put(k, e[k]) end
    Put("sev", GR.SEVERITY[e.reason] or 1)
    if e.at then Put("day", (date or os.date)("%Y-%m-%d", e.at)) end
    Put("why", GR.Sanitize(e.why, names))
    Put("note", GR.Sanitize(e.note, names))
    if type(e.fix) == "table" then Put("fix", GR.Serialize(e.fix)) end
    if type(e.fixture) == "table" then Put("fixture", GR.Serialize(e.fixture)) end
    return table.concat(parts, " ")
end

function GR:ExportText(list)
    list = list or (E.StepReport and E.StepReport.List()) or {}
    local names = GroupNames()
    local out = { ("AetherGuide issue reports v1 · AetherGuide %s (build %s)"):format(tostring(E.PRODUCT_VERSION or "?"),
        tostring(E.BuildId and E:BuildId() or "?")) }
    for _, e in ipairs(list) do
        local line = GR.ExportLine(e, names)
        if line then out[#out + 1] = line end
    end
    return table.concat(out, "\n")
end

-- Export lines back into reports. Pure.
function GR.Parse(text)
    local out = {}
    for line in tostring(text or ""):gmatch("[^\r\n]+") do
        if line:match("^%s*AGR1%s") then
            local e = {}
            for k, v in line:gmatch("(%w+)=(%S+)") do e[k] = Dec(v) end
            e.step, e.x, e.y, e.level, e.map, e.questId, e.sev = tonumber(e.step), tonumber(e.x), tonumber(e.y),
                tonumber(e.level), tonumber(e.map), tonumber(e.questId), tonumber(e.sev)
            if e.fix then e.fix = GR.Deserialize(e.fix) end
            if e.fixture then e.fixture = GR.Deserialize(e.fixture) end
            out[#out + 1] = e
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9103 Triage
---------------------------------------------------------------------------
-- A short issue id for a step: the same for every report about it. Pure.
function GR.IssueId(guide, sid)
    local s = tostring(guide) .. "|" .. tostring(sid)
    local a, b = 1, 0
    for i = 1, #s do a = (a + s:byte(i)) % 65521; b = (b + a) % 65521 end
    return ("AG-%04x%04x"):format(b, a)
end

-- Reports grouped by stable step id (a report without one by its guide and
-- step number), worst first: { { issue, guide, sid, severity, count,
-- reasons = { [r] = n }, builds = { [b] = n }, notes = { text }, first,
-- last, reports } }. Each report gets .issue. Pure.
function GR.Triage(entries)
    local by, list = {}, {}
    for _, e in ipairs(entries or {}) do
        if type(e) == "table" and e.kind ~= "error" and e.guide then
            local sid = e.sid or ("#" .. tostring(e.step or "?"))
            local key = tostring(e.guide) .. "|" .. sid
            local g = by[key]
            if not g then
                g = { issue = GR.IssueId(e.guide, sid), guide = e.guide, sid = sid, severity = 0, count = 0,
                    reasons = {}, builds = {}, notes = {}, reports = {} }
                by[key] = g
                list[#list + 1] = g
            end
            local sev = tonumber(e.sev) or GR.SEVERITY[e.reason] or 1
            g.severity = math.max(g.severity, sev)
            g.count = g.count + 1
            if e.reason then g.reasons[e.reason] = (g.reasons[e.reason] or 0) + 1 end
            if e.build then g.builds[e.build] = (g.builds[e.build] or 0) + 1 end
            if e.note and #g.notes < 5 then g.notes[#g.notes + 1] = e.note end
            local when = e.at or e.day
            if when then
                if not g.first or tostring(when) < tostring(g.first) then g.first = when end
                if not g.last or tostring(when) > tostring(g.last) then g.last = when end
            end
            g.reports[#g.reports + 1] = e
            e.issue = g.issue
        end
    end
    table.sort(list, function(a, b)
        if a.severity ~= b.severity then return a.severity > b.severity end
        if a.count ~= b.count then return a.count > b.count end
        return a.issue < b.issue
    end)
    return list
end

GR.SEVERITY_NAMES = { [3] = L["blocks the route"], [2] = L["misleads"], [1] = L["minor"] }

function GR.TriageLines(issues)
    local out = {}
    for _, g in ipairs(issues) do
        local reasons = {}
        for r, n in pairs(g.reasons) do reasons[#reasons + 1] = ("%s x%d"):format(r, n) end
        table.sort(reasons)
        out[#out + 1] = ("%s  %s  %s  %s: %d %s (%s)"):format(g.issue, GR.SEVERITY_NAMES[g.severity] or "?", tostring(g.guide),
            tostring(g.sid), g.count, g.count == 1 and L["report"] or L["reports"], table.concat(reasons, ", "))
        for _, n in ipairs(g.notes) do out[#out + 1] = "    " .. n end
    end
    return out
end

---------------------------------------------------------------------------
-- 9109 Marking old observations to check again
---------------------------------------------------------------------------
-- Every observation the add-on keeps with a build: { rec, content } where
-- content is the step's fingerprint now (for quest points), or nil.
function GR.Observations()
    local out = {}
    local ev = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.evidence) == "table" and AetherGuideCharDB.evidence
    for _, part in ipairs({ "recipes", "loot", "events" }) do
        for _, r in pairs(ev and type(ev[part]) == "table" and ev[part] or {}) do
            if type(r) == "table" then out[#out + 1] = { rec = r } end
        end
    end
    local V = type(AetherGuideDB) == "table" and type(AetherGuideDB.questVerification) == "table" and AetherGuideDB.questVerification.observations
    for key, r in pairs(type(V) == "table" and V or {}) do
        if type(r) == "table" then
            local g = r.guideId and E:GetGuide(r.guideId)
            local s = g and g.steps and g.steps[tonumber(r.step) or 0]
            local content
            if s and E.StepContentFingerprint then
                local ok, fp = pcall(E.StepContentFingerprint, E, s)
                content = ok and fp or nil
            end
            out[#out + 1] = { rec = r, content = content }
        end
    end
    local W = type(AetherGuideDB) == "table" and type(AetherGuideDB.escortWalks) == "table" and AetherGuideDB.escortWalks
    for _, r in pairs(W or {}) do if type(r) == "table" then out[#out + 1] = { rec = r } end end
    return out
end

-- Mark the ones made on another build (or for a step that changed since) as
-- to be checked again. Returns how many are marked now.
function GR:MarkForRevalidation(build)
    build = build or ClientBuild()
    local n = 0
    for _, o in ipairs(GR.Observations()) do
        local r = o.rec
        if not r.revalidate then
            local why = GR.Expiry(r, build, o.content)
            if why then r.revalidate = why end
        end
        if r.revalidate then n = n + 1 end
    end
    self.marked = n
    return n
end

E:RegisterCallback("ENGINE_READY", function() pcall(GR.MarkForRevalidation, GR) end)

---------------------------------------------------------------------------
-- 9110 Correction preview
---------------------------------------------------------------------------
GR.FIX_FIELDS = { zoneMapId = true, x = true, y = true, coordUnit = true, note = true, optional = true, count = true,
    minLevel = true, questId = true }

-- A copy of a guide (steps copied; nothing shared with the original that a fix could touch). Pure.
function GR.CopyGuide(g)
    local c = {}
    for k, v in pairs(g) do c[k] = v end
    c.steps = {}
    for i, s in ipairs(g.steps or {}) do c.steps[i] = Copy(s) end
    c.id = tostring(g.id) .. ":preview"
    return c
end

-- The fix applied to a copy: returns the copy and the new index of the step.
-- fix = { field = value, ... } and/or { moveAfter = n }. Pure.
function GR.Apply(g, idx, fix)
    local c = GR.CopyGuide(g)
    local s = c.steps[idx]
    if not s then return c, idx end
    local n = 0
    for k, v in pairs(fix or {}) do
        if GR.FIX_FIELDS[k] and n < GR.MAX_FIX then s[k] = v; n = n + 1 end
    end
    local after = tonumber(fix and fix.moveAfter)
    if after and after >= 0 and after <= #c.steps and after ~= idx and after ~= idx - 1 then
        table.remove(c.steps, idx)
        local at = after < idx and after + 1 or after
        table.insert(c.steps, at, s)
        idx = at
    end
    return c, idx
end

local function Counts(findings)
    local c = { 0, 0, 0 }
    for _, f in ipairs(findings or {}) do c[f.severity] = (c[f.severity] or 0) + 1 end
    return c
end

-- What a correction would do, on a copy: { changes = { { field, old, new } },
-- moved = { from, to }, before = { counts, score, confidence }, after = { ... },
-- yards (how far the spot moves, when on one map) }. The guide g is never changed.
function GR.Preview(g, idx, fix)
    local s = g and g.steps and g.steps[idx]
    if not s then return nil end
    local c, nidx = GR.Apply(g, idx, fix)
    local out = { changes = {}, idx = idx }
    for k, v in pairs(fix or {}) do
        if GR.FIX_FIELDS[k] and s[k] ~= v then out.changes[#out.changes + 1] = { field = k, old = s[k], new = v } end
    end
    table.sort(out.changes, function(a, b) return a.field < b.field end)
    if nidx ~= idx then out.moved = { from = idx, to = nidx } end
    local function Judge(guide, i)
        local findings = E.CheckGuide and E:CheckGuide(guide) or {}
        local mine = 0
        local step = guide.steps[i]
        for _, f in ipairs(findings) do if f.idx == i then mine = mine + 1 end end
        return { counts = Counts(findings), score = E.GuideScore and E:GuideScore(guide, findings) or nil,
            step = mine, confidence = E.StepConfidence and E:StepConfidence(step) or nil }
    end
    out.before = Judge(g, idx)
    out.after = Judge(c, nidx)
    local ns = c.steps[nidx]
    if fix and (fix.x or fix.y) and s.x and s.y and (ns.zoneMapId == s.zoneMapId) then
        local dim = E.GuideMapDimensions and E.GuideMapDimensions[tonumber(s.zoneMapId) or 0]
        local dx, dy = (ns.x - s.x), (ns.y - s.y)
        if dim then out.yards = math.sqrt((dx / 100 * dim[1]) ^ 2 + (dy / 100 * dim[2]) ^ 2) end
        out.units = math.sqrt(dx * dx + dy * dy)
    end
    return out
end

local function Show(v)
    if type(v) == "number" then return (v % 1 == 0) and ("%d"):format(v) or ("%.1f"):format(v) end
    if v == nil then return L["(none)"] end
    return tostring(v)
end

function GR.PreviewLines(p)
    local out = { L["A preview on a copy: the guide itself isn't changed."] }
    for _, ch in ipairs(p.changes) do
        out[#out + 1] = ("  %s: %s -> %s"):format(ch.field, Show(ch.old), Show(ch.new))
    end
    if p.moved then out[#out + 1] = "  " .. (L["The step moves from %d to %d."]):format(p.moved.from, p.moved.to) end
    if p.yards then out[#out + 1] = "  " .. (L["The spot moves about %d yards."]):format(math.floor(p.yards + 0.5))
    elseif p.units then out[#out + 1] = "  " .. (L["The spot moves %.1f map units."]):format(p.units) end
    local b, a = p.before, p.after
    out[#out + 1] = "  " .. (L["Guide checks: %d errors, %d warnings, %d notes now; %d, %d, %d after."]):format(
        b.counts[3], b.counts[2], b.counts[1], a.counts[3], a.counts[2], a.counts[1])
    out[#out + 1] = "  " .. (L["Findings on this step: %d now, %d after."]):format(b.step, a.step)
    if b.score and a.score then out[#out + 1] = "  " .. (L["Guide score: %d now, %d after."]):format(b.score, a.score) end
    return out
end

-- A fix from the player's words: "here", "note <text>", "optional", "after <n>".
-- Returns fix and the report reason it goes with, or nil.
function GR.FixFrom(word, rest)
    word = tostring(word or ""):lower()
    if word == "here" then
        local w = E.StepReport and E.StepReport.Where and E.StepReport.Where() or {}
        if not (w.map and w.x and w.y) then return nil end
        return { zoneMapId = w.map, x = w.x, y = w.y }, "place"
    elseif word == "note" then
        local text = E.StepReport and E.StepReport.Clean(rest, E.StepReport.MAX_TEXT) or rest
        if not text or text == "" then return nil end
        return { note = GR.Sanitize(text) }, "text"
    elseif word == "optional" then
        return { optional = true }, "cant"
    elseif word == "after" then
        local n = tonumber(rest)
        if not n then return nil end
        return { moveAfter = math.floor(n) }, "order"
    end
    return nil
end

---------------------------------------------------------------------------
-- 9.0 (9136): a coordinate correction carries where it came from: the map
-- and spot you stood on (read from the game), how it was taken, the build,
-- when, the step's own map and spot, and how far apart they are. /ag report
-- fix review lists the saved ones for you to look over before sending.
---------------------------------------------------------------------------
-- prov = { how = "stood", map, x, y, build, at, stepMap, stepX, stepY,
-- sameMap, yards }. w = where you stand (StepReport.Where()). Pure.
function GR.Provenance(step, w, build, now)
    if type(w) ~= "table" or not (w.map and w.x and w.y) then return nil end
    local p = { how = "stood", map = w.map, x = w.x, y = w.y, build = build, at = now, zone = w.zone, subzone = w.subzone }
    if type(step) == "table" then
        p.stepMap, p.stepX, p.stepY = tonumber(step.zoneMapId), tonumber(step.x), tonumber(step.y)
        p.sameMap = p.stepMap == nil or p.stepMap == w.map
        if p.sameMap and p.stepX and p.stepY then
            local dim = E.GuideMapDimensions and E.GuideMapDimensions[w.map]
            if dim then p.yards = math.floor(math.sqrt(((w.x - p.stepX) / 100 * dim[1]) ^ 2 + ((w.y - p.stepY) / 100 * dim[2]) ^ 2) + 0.5) end
        end
    end
    return p
end

local function Stamp(t)
    local fmt = date or os.date
    return t and fmt("%Y-%m-%d %H:%M", t) or "?"
end

function GR.ProvenanceLines(p)
    if type(p) ~= "table" then return { L["No provenance kept with this correction."] } end
    local out = { (L["Observed: map %d at %.1f, %.1f, where you stood (read from the game), %s, build %s."]):format(
        p.map, p.x, p.y, Stamp(p.at), tostring(p.build or "?")) }
    if p.stepMap then
        out[#out + 1] = (L["The step: map %d at %s, %s."]):format(p.stepMap, Show(p.stepX), Show(p.stepY))
        if not p.sameMap then
            out[#out + 1] = L["Your map isn't the step's: check you're on the right floor or zone before sending."]
        elseif p.yards then
            out[#out + 1] = (L["About %d yards from the step's spot."]):format(p.yards)
        end
    end
    return out
end

-- The saved reports that carry a coordinate correction, newest first, as lines. Pure.
function GR.ReviewLines(list)
    local out = {}
    for i = #(list or {}), 1, -1 do
        local e = list[i]
        if type(e) == "table" and type(e.fix) == "table" and e.fix.x and e.fix.y then
            out[#out + 1] = (L["%s step %s: to map %s at %s, %s."]):format(tostring(e.title or e.guide or "?"), tostring(e.step or "?"),
                tostring(e.fix.zoneMapId or "?"), Show(e.fix.x), Show(e.fix.y))
            for _, l in ipairs(GR.ProvenanceLines(e.fixFrom)) do out[#out + 1] = "  " .. l end
        end
    end
    if #out == 0 then out[1] = L["No coordinate corrections saved. /ag report fix here, then /ag report fix save."] end
    return out
end

---------------------------------------------------------------------------
-- /ag report evidence | export | triage | fix (StepReport's command)
---------------------------------------------------------------------------
function GR:Slash(word, rest)
    local SR = E.StepReport
    local step, idx, g = E:GetActiveStep()
    if word == "evidence" then
        if not step then return Say(L["there's no step to report. Pick a guide first."]) end
        if E.OpenCopyText then E.OpenCopyText(L["Step evidence"], self:EvidenceText(g, idx)) end
        return true
    elseif word == "export" then
        if E.OpenCopyText then E.OpenCopyText(L["Issue reports to send"], self:ExportText()) end
        return true
    elseif word == "triage" then
        local lines = GR.TriageLines(GR.Triage(SR and SR.List() or {}))
        if #lines == 0 then Say(L["no step reports saved."]); return true end
        if E.OpenCopyText then E.OpenCopyText(L["Your reports by step"], table.concat(lines, "\n")) end
        return true
    elseif word == "fix" then
        local sub, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
        sub = (sub or ""):lower()
        if sub == "review" then
            local lines = GR.ReviewLines(SR and SR.List() or {})
            if E.OpenCopyText then E.OpenCopyText(L["Coordinate corrections to review"], table.concat(lines, "\n")) else for _, l in ipairs(lines) do Say(l) end end
            return true
        end
        if sub == "save" then
            local p = self.pending
            if not (p and SR) then Say(L["preview a correction first: /ag report fix here, note <text>, optional or after <n>."]); return true end
            local entry, why = SR:Save(p.reason, p.note)
            if entry then entry.fix = p.fix; entry.fixFrom = p.prov end
            self.pending = nil
            SR:Saved(entry, why)
            return true
        end
        if not step then return Say(L["there's no step to report. Pick a guide first."]) end
        local fix, reason = GR.FixFrom(sub, more)
        if not fix then Say(L["preview a correction first: /ag report fix here, note <text>, optional or after <n>."]); return true end
        local p = GR.Preview(g, idx, fix)
        local prov
        if sub == "here" then
            prov = GR.Provenance(step, E.StepReport and E.StepReport.Where and E.StepReport.Where() or nil, GR.ClientBuild(), time and time() or nil)
        end
        self.pending = { fix = fix, reason = reason, guide = g.id, step = idx, prov = prov }
        local lines = GR.PreviewLines(p)
        if prov then for _, l in ipairs(GR.ProvenanceLines(prov)) do lines[#lines + 1] = "  " .. l end end
        lines[#lines + 1] = L["/ag report fix save keeps it with a step report to send us."]
        if E.OpenCopyText then E.OpenCopyText(L["Correction preview"], table.concat(lines, "\n")) else for _, l in ipairs(lines) do Say(l) end end
        return true
    end
    return false
end
