-- AetherGuide/CommunityContent.lua (9.0, work order 32: community content
-- and support). Built on the shared route texts (RouteCodec.lua, Importer.lua),
-- publishing (StudioPublish.lua), the community library (CommunityGuides.lua),
-- the guide format check (GuideFormat.lua), step reports and their sanitizing
-- (StepReport.lua, GuideReliability.lua), step notes (Feedback.lua), the bug
-- report's redaction (Resilience.lua), the client's capabilities
-- (Foundation.lua) and the release help lists (ReleaseHelp.lua).
--
--   Compatibility (9291)  a published route says which game build it was
--                         made on, its side and the AetherGuide it needs;
--                         the import and the preview show each against yours.
--   Attribution (9292)    your credit line, how others may share your route
--                         again and your terms go with what you publish
--                         (/ag studio community credit, sharing, terms); a
--                         route based on someone else's keeps their name and
--                         terms, however often it is shared on.
--   Preview (9293)        /ag studio community preview <text>: what a shared
--                         text holds, without importing, registering or
--                         running anything. Lua code is never run.
--   Review rubric (9294)  /ag studio community rubric: structure, meaning,
--                         evidence and play-through reviewed apart, each with
--                         its own automatic checks and your own verdict.
--   History (9295)        /ag studio community history: the library's
--                         revisions of a route; rollback <revision> puts back
--                         an earlier reviewed revision from /ag versions.
--   Feedback (9296)       /ag report feedback: a sanitized form about the
--                         route you're on, to fill in and send on the website.
--   Known issues (9297)   /ag changes issues: confirmed problems of this
--                         release that apply to you, with safe workarounds.
--   Minimal bundle (9298) /ag bug minimal: versions, capabilities and only
--                         the errors you pick, shown before you copy it.
--   Own ids (9299)        a shared route whose id AetherGuide's own guides or
--                         another author already use is kept under its own id.
--   Migration (9300)      /ag changes migrate: what changed in this release
--                         and how to put things right by hand; a home row
--                         after an update.
-- Nothing is sent or fetched. Saved: your review verdicts (communityReviews,
-- capped, /ag studio community rubric clear) and three words in the studio's
-- store (credit, sharing, terms; /ag studio clear).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP, CG = E.StudioPro, E.CommunityGuides
if not (SP and CG and SP.ContentHash) then return end

local CC = E.CommunityContent or {}
E.CommunityContent = CC
CC.MAX_TEXT = 200       -- characters kept of an author's credit or terms
CC.MAX_UPSTREAM = 8     -- earlier authors named in a route's attribution
CC.MAX_FLAGS = 30       -- findings listed by the preview
CC.MAX_REVIEWS = 40     -- routes with review verdicts kept
CC.MAX_NOTE = 140
CC.WEBSITE = CG.WEBSITE or "aetherguide.fantasyglassui.com/community/"

local function Plain(v) if E.Plain then return E.Plain(v) end return v end
local function Say(t) SP.Say(t) end
-- Text from a shared route: one line, no escape codes, bounded.
local function Safe(s, max)
    if type(s) ~= "string" then return nil end
    s = s:gsub("[%c]", " "):gsub("|", "/"):gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    max = max or CC.MAX_TEXT
    if #s > max then s = s:sub(1, max) end
    return s
end
CC.Safe = Safe
local function Num(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

---------------------------------------------------------------------------
-- Versions
---------------------------------------------------------------------------
-- "9.0.1" or "9.0.1-test3" as the engine's number (90001); a number as it
-- is; nil for anything else. Pure.
function CC.VersionNumber(v)
    if Num(v) then return math.floor(v) end
    if type(v) ~= "string" then return nil end
    local a, b, c = v:match("^%s*[vV]?(%d+)%.(%d+)%.?(%d*)")
    if not a then return nil end
    return tonumber(a) * 10000 + tonumber(b) * 100 + (tonumber(c) or 0)
end

function CC.VersionText(n)
    if not Num(n) then return "?" end
    return ("%d.%d.%d"):format(math.floor(n / 10000), math.floor(n / 100) % 100, n % 100)
end

local function ClientBuild()
    local GR = E.GuideReliability
    if GR and GR.ClientBuild then return GR.ClientBuild() end
    return "unknown"
end
local function Interface()
    if not GetBuildInfo then return nil end
    return tonumber(Plain(select(4, GetBuildInfo())))
end
local function MySide()
    local f = Plain(UnitFactionGroup and UnitFactionGroup("player"))
    return (f == "Alliance" or f == "Horde") and f or nil
end

---------------------------------------------------------------------------
-- 9291 Compatibility labels
---------------------------------------------------------------------------
-- What a route declares, read from its publishing details. Each value is
-- checked: shared text is untrusted.
function CC.Declared(g)
    local meta = type(g) == "table" and type(g.publish) == "table" and g.publish or {}
    local c = type(meta.compat) == "table" and meta.compat or {}
    local d = { build = Safe(c.build, 40), interface = Num(c.interface) and math.floor(c.interface) or nil }
    d.needs = Num(c.needs) and math.floor(c.needs) or CC.VersionNumber(meta.engine)
    local f = type(g) == "table" and g.faction or nil
    d.faction = (f == "Alliance" or f == "Horde") and f or "Both"
    return d
end

-- The labels, each { what, text, fits = true | false | nil (not said) }.
function CC.CompatRows(g, mine)
    mine = mine or { build = ClientBuild(), side = MySide(), engine = E.ENGINE_VERSION }
    local d = CC.Declared(g)
    local rows = {}
    if not d.build then
        rows[#rows + 1] = { what = "build", text = L["It doesn't say which game build it was made on."] }
    elseif d.build == mine.build then
        rows[#rows + 1] = { what = "build", fits = true, text = L["Made on game build %s, the same as yours."]:format(d.build) }
    else
        rows[#rows + 1] = { what = "build", fits = false, text = L["Made on game build %s; yours is %s."]:format(d.build, tostring(mine.build or "?")) }
    end
    if d.faction == "Both" then
        rows[#rows + 1] = { what = "faction", fits = true, text = L["For both sides."] }
    elseif not mine.side or d.faction == mine.side then
        rows[#rows + 1] = { what = "faction", fits = mine.side ~= nil or nil, text = L["For %s."]:format(L[d.faction]) }
    else
        rows[#rows + 1] = { what = "faction", fits = false, text = L["For %s; you play %s."]:format(L[d.faction], L[mine.side]) }
    end
    if not d.needs then
        rows[#rows + 1] = { what = "addon", text = L["It doesn't say which AetherGuide it needs."] }
    elseif d.needs <= (mine.engine or 0) then
        rows[#rows + 1] = { what = "addon", fits = true, text = L["Needs AetherGuide %s or later; you have %s."]:format(CC.VersionText(d.needs), CC.VersionText(mine.engine)) }
    else
        rows[#rows + 1] = { what = "addon", fits = false, text = L["Needs AetherGuide %s or later; you have %s. Update AetherGuide first."]:format(CC.VersionText(d.needs), CC.VersionText(mine.engine)) }
    end
    return rows
end

function CC.CompatLines(g, mine)
    local out = {}
    for _, r in ipairs(CC.CompatRows(g, mine)) do out[#out + 1] = r.text end
    return out
end

-- What a route you publish declares about itself.
function CC.CompatInfo(guide)
    local f = guide.faction
    return { build = ClientBuild(), interface = Interface(), needs = E.ENGINE_VERSION,
        faction = (f == "Alliance" or f == "Horde") and f or "Both" }
end

---------------------------------------------------------------------------
-- 9292 Attribution and sharing terms
---------------------------------------------------------------------------
CC.SHARING = { "free", "credit", "ask", "none" }
CC.SHARING_TEXT = {
    free = "Anyone may share and change it.",
    credit = "Anyone may share and change it, naming its author.",
    ask = "Ask its author before you share it again.",
    none = "Its author doesn't want it shared again.",
}
local SHARING_OK = { free = true, credit = true, ask = true, none = true }

-- Your own words for what you publish (in the studio's store).
function CC.Mine()
    local s = SP.Store()
    return { credit = Safe(s.credit), sharing = SHARING_OK[s.sharing] and s.sharing or nil, terms = Safe(s.terms) }
end

-- A route's attribution as checked values: { credit, sharing, terms,
-- upstream = { { id, revision, author, credit, sharing, terms } } }.
local function CleanUp(u)
    if type(u) ~= "table" then return nil end
    return { id = Safe(u.id), revision = Num(u.revision) and math.floor(u.revision) or nil, author = Safe(u.author, 48),
        credit = Safe(u.credit), sharing = SHARING_OK[u.sharing] and u.sharing or nil, terms = Safe(u.terms) }
end
function CC.Attribution(g)
    local meta = type(g) == "table" and type(g.publish) == "table" and g.publish or {}
    local a = type(meta.attribution) == "table" and meta.attribution or {}
    local out = { author = Safe(meta.author, 48), credit = Safe(a.credit), sharing = SHARING_OK[a.sharing] and a.sharing or nil,
        terms = Safe(a.terms), upstream = {} }
    if type(a.upstream) == "table" then
        for i = 1, math.min(#a.upstream, CC.MAX_UPSTREAM) do
            local u = CleanUp(a.upstream[i])
            if u then out.upstream[#out.upstream + 1] = u end
        end
    end
    return out
end

-- The card: lines about who made a route and how it may be shared.
function CC.LicenceLines(g)
    local a = CC.Attribution(g)
    local out = {}
    out[#out + 1] = a.author and L["By %s."]:format(a.author) or L["Its author isn't named."]
    if a.credit then out[#out + 1] = L["Credits: %s"]:format(a.credit) end
    if a.sharing then out[#out + 1] = L[CC.SHARING_TEXT[a.sharing]] end
    if a.terms then out[#out + 1] = L["Terms: %s"]:format(a.terms) end
    for _, u in ipairs(a.upstream) do
        local line = L["Based on %s by %s."]:format(u.id or "?", u.author or L["someone"])
        if u.sharing then line = line .. " " .. L[CC.SHARING_TEXT[u.sharing]] end
        if u.terms then line = line .. " " .. L["Terms: %s"]:format(u.terms) end
        out[#out + 1] = line
    end
    if not (a.sharing or a.terms) and #a.upstream == 0 then out[#out + 1] = L["It says nothing about sharing it again."] end
    return out
end

-- Publishing: compatibility and attribution go into the publishing details.
-- A route based on someone else's keeps their name and terms (and those of
-- whoever theirs was based on). Returns warnings for the author's own words
-- (an earlier author who asked not to be shared again); nothing here checks
-- AetherGuide's own data.
function CC.PublishExtra(meta, guide, prior)
    meta.compat = CC.CompatInfo(guide)
    local mine = CC.Mine()
    local upstream = {}
    local before = prior and CC.Attribution({ publish = prior }) or nil
    for _, u in ipairs(before and before.upstream or {}) do upstream[#upstream + 1] = u end
    local rec = type(SP.Published()[guide.id]) == "table"
    local warnings = {}
    if prior and not rec and (before.author or before.sharing or before.terms or before.credit) then
        -- Someone else's route: they go first in the line of authors.
        local based = type(meta.basedOn) == "table" and meta.basedOn or {}
        upstream[#upstream + 1] = { id = Safe(based.id) or guide.id, revision = Num(prior.revision) and prior.revision or nil,
            author = before.author, credit = before.credit, sharing = before.sharing, terms = before.terms }
    end
    while #upstream > CC.MAX_UPSTREAM do table.remove(upstream, 2) end
    for _, u in ipairs(upstream) do
        if u.sharing == "ask" then
            warnings[#warnings + 1] = L["%s asks to be asked before their route is shared again."]:format(u.author or L["Its author"])
        elseif u.sharing == "none" then
            warnings[#warnings + 1] = L["%s doesn't want their route shared again."]:format(u.author or L["Its author"])
        end
    end
    if mine.credit or mine.sharing or mine.terms or #upstream > 0 then
        meta.attribution = { credit = mine.credit, sharing = mine.sharing, terms = mine.terms, upstream = #upstream > 0 and upstream or nil }
    end
    return warnings
end
table.insert(SP.PUBLISH_EXTRAS, CC.PublishExtra)

-- The route summary shows the card for a published route.
if SP.PublishLines and not CC.linesHooked then
    CC.linesHooked = true
    local lines = SP.PublishLines
    function SP.PublishLines(guide)
        local out = lines(guide)
        if type(guide) == "table" and type(guide.publish) == "table" then
            for _, l in ipairs(CC.LicenceLines(guide)) do out[#out + 1] = l end
        end
        return out
    end
end

---------------------------------------------------------------------------
-- 9299 Own ids for community routes
---------------------------------------------------------------------------
local function Slug(s)
    s = tostring(s or ""):gsub("[^A-Za-z0-9_%-]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
    s = s:gsub("[A-Z]",function(c) return string.char(c:byte()+32) end)
    if s == "" then s = "unknown" end
    return s:sub(1, 32)
end
CC.Slug = Slug

local function AuthorOf(g)
    local meta = type(g) == "table" and type(g.publish) == "table" and g.publish or nil
    return meta and Safe(meta.author, 48) or nil
end

-- The id a shared route gets beside the one it shares an id with. Pure.
function CC.NamespacedId(g)
    local base = CG.SourceId(g) or "route"
    local id = "community:" .. Slug(AuthorOf(g)) .. ":" .. base
    return id:sub(1, 200)
end

-- Whether a shared route needs its own id, and which: nil when its id is
-- free, or when it is your own route by the same author (then it's an
-- update, /ag studio update). why: "official" or "author".
function CC.NamespaceFor(g)
    if type(g) ~= "table" or type(g.id) ~= "string" then return nil end
    if g.id:sub(1, 10) == "community:" then return nil end
    local have = E:GetGuide(g.id)
    if not have then return nil end
    if not SP.IsOwn(g.id) then return CC.NamespacedId(g), "official" end
    local saved = type(AetherGuideDB) == "table" and type(AetherGuideDB.importedGuides) == "table" and AetherGuideDB.importedGuides[g.id]
    local old = type(saved) == "string" and E:ParseGuideString(saved) or have
    local a, b = AuthorOf(old), AuthorOf(g)
    if a ~= b and (a or b) then return CC.NamespacedId(g), "author" end
    return nil
end

-- The route under its own id, with a note of where it came from (the
-- content check still reads it as its author shared it).
function CC.Namespaced(g, id)
    local copy = E:CopyRouteData(g)
    copy.source = { id = g.id, author = AuthorOf(g) }
    copy.id = id
    return copy
end

---------------------------------------------------------------------------
-- The import: labels first, then the route under its own id when needed
---------------------------------------------------------------------------
do
    local import = E.ImportGuideString
    if import and not CC.importHooked then
        CC.importHooked = true
        function E:ImportGuideString(raw, persist)
            if persist and type(raw) == "string" then
                local g = E:ParseGuideString(raw)
                if g then
                    Say(L["%s, before it's imported:"]:format(Safe(g.title) or "?"))
                    for _, l in ipairs(CC.CompatLines(g)) do AetherGuide.Out("  " .. l) end
                    for _, l in ipairs(CC.LicenceLines(g)) do AetherGuide.Out("  " .. l) end
                    local id, why = CC.NamespaceFor(g)
                    if id then
                        local text = E:ExportGuideToString(CC.Namespaced(g, id))
                        if text then
                            raw = text
                            Say((why == "official" and L["AetherGuide has its own guide with this id, so this one is kept apart as %s."]
                                or L["You have a route with this id by another author, so this one is kept apart as %s."]):format(id))
                        end
                    end
                end
            end
            return import(self, raw, persist)
        end
    end
end

---------------------------------------------------------------------------
-- 9293 Quarantine preview
---------------------------------------------------------------------------
-- What in a shared text looks like code or game text codes. It is only ever
-- shown as text; this says so.
CC.CODE_PATTERNS = { "^%s*/run%f[%s]", "^%s*/script%f[%s]", "^%s*/dump%f[%s]", "loadstring", "RunScript", "setfenv",
    "getfenv", "function%s*%(", "_G%s*%[", "require%s*%(" }
CC.ESCAPE_PATTERNS = { "|H", "|T", "|A:", "|K", "|c%x%x%x%x%x%x%x%x" }

local function Walk(v, path, depth, visit)
    if depth > 24 then return end
    if type(v) == "string" then visit(path, v)
    elseif type(v) == "table" then
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) if type(a) == type(b) then return a < b end return type(a) < type(b) end)
        for _, k in ipairs(keys) do
            if type(k) == "string" then visit(path .. "." .. k .. "(key)", k) end
            Walk(v[k], path .. "." .. tostring(k), depth + 1, visit)
        end
    end
end

-- Findings in a parsed route: { { where, kind = "code" | "codes" | "long", text } }.
function CC.Findings(g)
    local out = {}
    Walk(g, "route", 0, function(path, s)
        if #out >= CC.MAX_FLAGS then return end
        local where = Safe(path:gsub("^route%.?", ""), 60) or L["the route"]
        for _, p in ipairs(CC.CODE_PATTERNS) do
            if s:find(p) then
                out[#out + 1] = { where = where, kind = "code", text = L["%s looks like code. It is shown as text and never run."]:format(where) }
                return
            end
        end
        for _, p in ipairs(CC.ESCAPE_PATTERNS) do
            if s:find(p) then
                out[#out + 1] = { where = where, kind = "codes", text = L["%s holds game text codes (links, pictures or colours). They are shown as plain text."]:format(where) }
                return
            end
        end
        if #s > 1000 then
            out[#out + 1] = { where = where, kind = "long", text = L["%s is very long (%d characters)."]:format(where, #s) }
        end
    end)
    return out
end

-- What a shared text is, without importing, registering, saving or running
-- any of it. Returns a report:
--   { kind = "route" | "code" | "other" | "broken", error, guide, steps,
--     actions = { ACTION = n }, compat, licence, format, findings,
--     library (CG.Status), collision = { id, why } }
function CC.Inspect(raw)
    local r = { findings = {} }
    if type(raw) ~= "string" or raw:match("^%s*$") then r.kind = "other"; return r end
    local head = raw:gsub("^%s+", "")
    if head:sub(1, 4) ~= "AG2:" and head:sub(1, 4) ~= "AG1:" then
        local code = head:find("RegisterGuide", 1, true) or head:find("^return[%s{]") or head:find("^{")
            or head:find("function%s*%(") or head:find("^local%s")
        r.kind = code and "code" or "other"
        return r
    end
    local g, err = E:ParseGuideString(head)
    if not g then r.kind = "broken"; r.error = Safe(tostring(err), 160); return r end
    r.kind, r.guide = "route", g
    r.steps, r.actions = #g.steps, {}
    for _, s in ipairs(g.steps) do r.actions[s.action] = (r.actions[s.action] or 0) + 1 end
    r.compat = CC.CompatLines(g)
    r.licence = CC.LicenceLines(g)
    local GF = E.GuideFormat
    if GF and GF.Validate then r.format = GF.Validate(g) end
    r.findings = CC.Findings(g)
    r.library = CG.Status(g, head)
    local id, why = CC.NamespaceFor(g)
    if id then r.collision = { id = id, why = why }
    elseif E:GetGuide(g.id) then r.collision = { why = "yours" } end
    return r
end

function CC.InspectLines(r)
    local out = {}
    if r.kind == "other" then
        out[#out + 1] = L["This isn't a shared route: those start with AG2: (or AG1: for older ones)."]
        return out
    elseif r.kind == "code" then
        out[#out + 1] = L["This text is Lua code. AetherGuide never runs code from a shared text: ask for the route's share text (it starts with AG2:)."]
        return out
    elseif r.kind == "broken" then
        out[#out + 1] = L["This route text doesn't read: %s"]:format(r.error or "?")
        return out
    end
    local g = r.guide
    out[#out + 1] = L["Preview only: nothing is imported, loaded or run."]
    out[#out + 1] = L["%s (%s), %d steps."]:format(Safe(g.title) or "?", Safe(g.id) or "?", r.steps)
    local acts = {}
    for a, n in pairs(r.actions) do acts[#acts + 1] = ("%s %d"):format(Safe(a, 24) or "?", n) end
    table.sort(acts)
    out[#out + 1] = "  " .. table.concat(acts, ", ")
    if g.minLevel and g.maxLevel then out[#out + 1] = "  " .. L["levels %d-%d"]:format(g.minLevel, g.maxLevel) end
    out[#out + 1] = ""
    out[#out + 1] = L["Compatibility"]
    for _, l in ipairs(r.compat) do out[#out + 1] = "  " .. l end
    out[#out + 1] = L["Author and sharing"]
    for _, l in ipairs(r.licence) do out[#out + 1] = "  " .. l end
    out[#out + 1] = L["Checks"]
    local f = r.format
    if f then
        out[#out + 1] = "  " .. L["Format: %d errors, %d warnings, %d notes."]:format(f.errors, f.warnings, f.notes)
        local GF = E.GuideFormat
        for _, l in ipairs(GF.Lines(f, 5)) do out[#out + 1] = "    " .. Safe(l) end
    end
    if #r.findings == 0 then out[#out + 1] = "  " .. L["Nothing in it looks like code or game text codes."] end
    for _, x in ipairs(r.findings) do out[#out + 1] = "  " .. x.text end
    local st = r.library
    if st and st.reviewed then out[#out + 1] = "  " .. L["Reviewed for the community library."]
    elseif st and st.listed then out[#out + 1] = "  " .. L["The community library lists this route, but not this copy of it."]
    else out[#out + 1] = "  " .. L["Not in the community library."] end
    local c = r.collision
    if c and c.why == "official" then out[#out + 1] = "  " .. L["AetherGuide has its own guide with this id: an import keeps this one apart as %s."]:format(c.id)
    elseif c and c.why == "author" then out[#out + 1] = "  " .. L["You have a route with this id by another author: an import keeps this one apart as %s."]:format(c.id)
    elseif c then out[#out + 1] = "  " .. L["You have a route with this id: an import compares the two first."] end
    out[#out + 1] = ""
    out[#out + 1] = L["To use it: /ag import and paste it."]
    return out
end

---------------------------------------------------------------------------
-- 9294 Review rubric
---------------------------------------------------------------------------
CC.DIMENSIONS = { "structural", "semantic", "evidence", "gameplay" }
CC.DIMENSION_NAME = { structural = "Structure", semantic = "Meaning", evidence = "Evidence", gameplay = "Play-through" }
local DIM = { structural = true, semantic = true, evidence = true, gameplay = true }

local function Reviews()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.communityReviews) ~= "table" then AetherGuideDB.communityReviews = {} end
    return AetherGuideDB.communityReviews
end
CC.Reviews = Reviews

-- The content check of a route: from its saved text when there is one (the
-- loaded copy carries the add-on's own fields).
local function Hash(g) return CG.Hash(g) end
local function SavedRaw(g)
    local t = type(AetherGuideDB) == "table" and type(AetherGuideDB.importedGuides) == "table" and AetherGuideDB.importedGuides[g.id]
    return type(t) == "string" and t or nil
end

local function Bare(g)
    local copy = E:CopyRouteData(g)
    copy.publish, copy.source = nil, nil
    return copy
end

-- The automatic checks for one part: { problems = n, lines = { ... } }.
-- Gameplay has none: only a play-through says.
function CC.AutoCheck(g, dim)
    local res = { problems = 0, lines = {} }
    local function add(n, text) res.problems = res.problems + n; res.lines[#res.lines + 1] = text end
    if dim == "structural" then
        local GF = E.GuideFormat
        local rep = GF and GF.Validate(Bare(g))
        if rep then add(rep.errors, L["Format: %d errors, %d warnings, %d notes."]:format(rep.errors, rep.warnings, rep.notes)) end
        local v = SP.Verify and SP.Verify(g, SavedRaw(g))
        if v and not v.matches then add(1, L["It was changed after it was published."]) end
    elseif dim == "semantic" then
        local GR = E.GuideReliability
        local n = GR and GR.Contradictions and #GR.Contradictions(g) or 0
        add(n, L["%d contradictions between steps."]:format(n))
        local GS = E.GuideStudio
        if GS and GS.RouteIssues then
            local ok, issues = pcall(GS.RouteIssues, Bare(g), true)
            if ok and type(issues) == "table" then add(#issues, L["%d order and prerequisite problems."]:format(#issues)) end
        end
    elseif dim == "evidence" then
        local ok, res2 = pcall(SP.Inspect, Bare(g))
        if ok and res2 then
            add(#res2.missing, L["%d things it names that AetherGuide doesn't know."]:format(#res2.missing))
            res.lines[#res.lines + 1] = L["%d things it names that aren't confirmed."]:format(#res2.unconfirmed)
        end
    else
        res.lines[#res.lines + 1] = L["Only a play-through can say: play it and record what you found."]
    end
    return res
end

-- The verdicts kept for a route, when they are for its current content.
function CC.Review(g)
    local rec = Reviews()[CG.SourceId(g)]
    if type(rec) ~= "table" or type(rec.parts) ~= "table" then return nil end
    if rec.hash ~= Hash(g) then return nil, rec end
    return rec
end

-- Record a verdict ("pass" or "fail", or "clear" to take it back) for one
-- part. Returns the record, or nil and why.
function CC.Record(g, dim, verdict, note, now)
    if not DIM[dim] then return nil, L["Name a part: structural, semantic, evidence or gameplay."] end
    if verdict ~= "pass" and verdict ~= "fail" and verdict ~= "clear" then return nil, L["Say pass or fail (or clear)."] end
    local hash = Hash(g)
    if not hash then return nil, L["The route doesn't read back."] end
    local all, id = Reviews(), CG.SourceId(g)
    local rec = type(all[id]) == "table" and all[id] or nil
    if not rec or rec.hash ~= hash or type(rec.parts) ~= "table" then
        rec = { hash = hash, parts = {} }
        all[id] = rec
    end
    local meta = type(g.publish) == "table" and g.publish or {}
    rec.revision = Num(meta.revision) and meta.revision or nil
    now = now or SP.Now()
    rec.at = now
    if verdict == "clear" then rec.parts[dim] = nil
    else
        note = Safe(note, CC.MAX_NOTE)
        rec.parts[dim] = { verdict = verdict, note = note, at = now }
    end
    -- Too many routes: the one reviewed longest ago goes.
    local n, oldest, oldestAt = 0, nil, nil
    for rid, r in pairs(all) do
        n = n + 1
        local at = type(r) == "table" and tonumber(r.at) or 0
        if rid ~= id and (not oldestAt or at < oldestAt) then oldest, oldestAt = rid, at end
    end
    if n > CC.MAX_REVIEWS and oldest then all[oldest] = nil end
    return rec
end

function CC.RubricLines(g)
    local rec, stale = CC.Review(g)
    local out = { L["Review of %s"]:format(Safe(g.title) or "?") }
    if stale then out[#out + 1] = L["The route changed since your last review: those verdicts no longer count."] end
    for _, dim in ipairs(CC.DIMENSIONS) do
        local part = rec and rec.parts[dim]
        local verdict = part and (part.verdict == "pass" and L["passed"] or L["failed"]) or L["not reviewed"]
        out[#out + 1] = ""
        out[#out + 1] = ("%s: %s%s"):format(L[CC.DIMENSION_NAME[dim]], verdict, part and part.note and (" (" .. part.note .. ")") or "")
        for _, l in ipairs(CC.AutoCheck(g, dim).lines) do out[#out + 1] = "  " .. l end
    end
    out[#out + 1] = ""
    out[#out + 1] = L["/ag studio community rubric <part> pass or fail [note] records your verdict for the route you're on."]
    return out
end

---------------------------------------------------------------------------
-- 9295 Revision history and rollback
---------------------------------------------------------------------------
-- The library's revisions of a route, oldest first: { revision, title,
-- author, reviewed, hash, current (your copy is this one), kept (the number
-- of a copy of it in /ag versions) }.
function CC.HistoryRows(g)
    local list = CG.Index()[CG.SourceId(g)] or {}
    local mine = Hash(g)
    local kept = {}
    local GS = E.GuideStudio
    if GS and GS.Versions then
        for n, v in ipairs(GS:Versions(g.id)) do
            local old = E:ParseGuideString(v.text)
            local h = old and SP.ContentHash(old)
            if h then kept[h] = n end
        end
    end
    local rows = {}
    for _, e in ipairs(list) do
        rows[#rows + 1] = { revision = e.revision, title = Safe(e.title), author = Safe(e.author, 48), reviewed = Safe(e.reviewed, 20),
            hash = e.hash, current = e.hash == mine, kept = kept[e.hash] }
    end
    return rows
end

function CC.HistoryLines(g)
    local out = { L["Revisions of %s"]:format(Safe(g.title) or "?") }
    local rows = CC.HistoryRows(g)
    if #rows == 0 then out[#out + 1] = L["The community library has no revision of this route."] end
    for _, r in ipairs(rows) do
        local parts = { L["revision %d"]:format(r.revision) }
        if r.author then parts[#parts + 1] = L["by %s"]:format(r.author) end
        if r.reviewed then parts[#parts + 1] = L["reviewed %s"]:format(r.reviewed) end
        if r.current then parts[#parts + 1] = L["yours now"]
        elseif r.kept then parts[#parts + 1] = L["can be put back"] end
        out[#out + 1] = "  " .. table.concat(parts, ", ")
    end
    local meta = type(g.publish) == "table" and g.publish or nil
    if meta and type(meta.history) == "table" and #meta.history > 0 then
        out[#out + 1] = L["What its author says changed:"]
        for _, h in ipairs(meta.history) do
            if type(h) == "table" and Num(h.revision) then
                out[#out + 1] = "  " .. L["revision %d"]:format(h.revision) .. (Safe(h.changes) and (": " .. Safe(h.changes)) or "")
            end
        end
    end
    out[#out + 1] = L["/ag studio community rollback <revision> puts back an earlier reviewed revision you have in /ag versions."]
    return out
end

-- Put back an earlier revision that the library lists (a reviewed one),
-- from your kept copies. Returns true, guide or false, why.
function CC.Rollback(g, revision)
    revision = tonumber(revision)
    if not (g and SP.IsOwn(g.id)) then return false, L["Only routes you imported or made can be replaced."] end
    local entry
    for _, e in ipairs(CG.Index()[CG.SourceId(g)] or {}) do if e.revision == revision then entry = e end end
    if not entry then return false, L["The community library has no revision %s of this route."]:format(tostring(revision or "?")) end
    if Hash(g) == entry.hash then return false, L["You have this revision already."] end
    local GS = E.GuideStudio
    for _, v in ipairs(GS and GS.Versions and GS:Versions(g.id) or {}) do
        local old = E:ParseGuideString(v.text)
        if old and SP.ContentHash(old) == entry.hash then return SP.SaveOwn(old) end
    end
    return false, L["You have no copy of revision %d. Copy it from the community library and import it."]:format(entry.revision)
end

---------------------------------------------------------------------------
-- 9296 Feedback form for the website
---------------------------------------------------------------------------
-- A sanitized form about a route: what it is, your step notes and step
-- reports on it (names, realm, guild, group and chat taken out), and blanks
-- to fill in. Nothing is sent.
function CC.FeedbackText(g)
    local GR = E.GuideReliability
    local function San(t) if GR and GR.Sanitize then return GR.Sanitize(t) end return Safe(t) end
    local meta = type(g.publish) == "table" and g.publish or {}
    local st = CG.Status(g)
    local lines = {
        "AetherGuide guide feedback v1",
        ("route=%s revision=%s content=%s reviewed=%s"):format(Safe(CG.SourceId(g)) or "?", tostring(Num(meta.revision) and meta.revision or "-"),
            tostring(Hash(g) or "?"), (st and st.reviewed) and "yes" or "no"),
        ("addon=%s build=%s client=%s"):format(tostring(E.PRODUCT_VERSION or "?"), tostring(E.BuildId and E:BuildId() or "?"), ClientBuild()),
    }
    local great, bad, notes = 0, 0, {}
    local FB = E.Feedback
    for _, e in ipairs(FB and FB.List and FB.List() or {}) do
        if type(e) == "table" and e.guide == g.id then
            if e.kind == "great" then great = great + 1 elseif e.kind == "bad" then bad = bad + 1 end
            local n = San(e.note)
            notes[#notes + 1] = ("step %s %s%s"):format(tostring(e.step or "?"), e.kind == "great" and "great" or "bad", n and (": " .. n) or "")
        end
    end
    lines[#lines + 1] = ("ratings: great=%d bad=%d"):format(great, bad)
    lines[#lines + 1] = "-- step notes"
    for _, n in ipairs(notes) do lines[#lines + 1] = n end
    if #notes == 0 then lines[#lines + 1] = "(none)" end
    lines[#lines + 1] = "-- step reports"
    local reports = 0
    local SR = E.StepReport
    for _, e in ipairs(SR and SR.List and SR.List() or {}) do
        if type(e) == "table" and e.guide == g.id and GR and GR.ExportLine then
            local line = GR.ExportLine(e)
            if line then lines[#lines + 1] = line; reports = reports + 1 end
        end
    end
    if reports == 0 then lines[#lines + 1] = "(none)" end
    lines[#lines + 1] = "-- your words (fill in before you send)"
    lines[#lines + 1] = "What worked:"
    lines[#lines + 1] = "What didn't:"
    lines[#lines + 1] = "Steps where you got stuck:"
    lines[#lines + 1] = "-- send it at " .. CC.WEBSITE .. " or on the Discord"
    return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- 9297 Known issues
---------------------------------------------------------------------------
function CC.ValidIssue(e)
    if type(e) ~= "table" or type(e.id) ~= "string" or e.id == "" or type(e.title) ~= "string" or e.title == "" then return false end
    if not CC.VersionNumber(e.since) or (e.fixed ~= nil and not CC.VersionNumber(e.fixed)) then return false end
    if type(e.workaround) ~= "table" or #e.workaround == 0 then return false end
    for _, w in ipairs(e.workaround) do if type(w) ~= "string" then return false end end
    if e.capability ~= nil and not (E.CAPABILITIES and E.CAPABILITIES[e.capability]) then return false end
    if e.when ~= nil and e.when ~= "missing" and e.when ~= "has" then return false end
    if e.builds ~= nil and type(e.builds) ~= "table" then return false end
    return true
end

local function BuildMatches(builds, build)
    if builds == nil then return true end
    for _, p in ipairs(builds) do
        if type(p) == "string" then
            local ok, hit = pcall(string.find, build, p)
            if ok and hit then return true end
        end
    end
    return false
end

-- The issues that apply to this release, build and client. env: { engine,
-- build, can = function(name) } for tests.
function CC.IssuesFor(env)
    env = env or {}
    local engine = env.engine or E.ENGINE_VERSION or 0
    local build = env.build or (E.BuildId and (E:BuildId())) or ""
    local can = env.can or function(name) return E:Can(name) end
    local out = {}
    local list = type(E.KnownIssues) == "table" and E.KnownIssues.issues or {}
    for _, e in ipairs(list) do
        if CC.ValidIssue(e) and CC.VersionNumber(e.since) <= engine and (not e.fixed or engine < CC.VersionNumber(e.fixed))
            and BuildMatches(e.builds, build) then
            local applies = true
            if e.capability then
                local has = can(e.capability) and true or false
                applies = (e.when == "has") == has
            end
            if applies then out[#out + 1] = e end
        end
    end
    return out
end

function CC.IssueLines(list)
    list = list or CC.IssuesFor()
    local ki = type(E.KnownIssues) == "table" and E.KnownIssues or {}
    local out = { L["Known issues in AetherGuide %s (list %s):"]:format(tostring(E.PRODUCT_VERSION), tostring(ki.list or "?")) }
    if #list == 0 then out[#out + 1] = L["None that apply to you."] end
    for _, e in ipairs(list) do
        out[#out + 1] = ("- %s"):format(L[e.title])
        for _, w in ipairs(e.workaround) do out[#out + 1] = "    " .. L[w] end
    end
    return out
end

if E.RegisterKnowledgeProvider then
    pcall(E.RegisterKnowledgeProvider, E, "knownIssue", {
        search = function(query, limit)
            local out = {}
            local q = tostring(query or ""):lower()
            for _, e in ipairs(CC.IssuesFor()) do
                local title = L[e.title]
                if q == "" or title:lower():find(q, 1, true) or e.id:find(q, 1, true) then
                    out[#out + 1] = { kind = "knownIssue", id = e.id, title = title, detail = L[e.workaround[1]], command = "/ag changes issues" }
                end
                if #out >= (tonumber(limit) or 20) then break end
            end
            return out
        end,
    })
end

---------------------------------------------------------------------------
-- 9298 Minimal support bundle
---------------------------------------------------------------------------
-- The errors you can choose from: this session's, then the saved ones,
-- each once: { { text, count } }.
function CC.ErrorChoices()
    local out, seen = {}, {}
    local function add(text, count)
        text = Safe(tostring(text or ""), 300)
        if not text or seen[text] then return end
        seen[text] = true
        out[#out + 1] = { text = text, count = tonumber(count) or 1 }
    end
    for _, e in ipairs(type(E.errorLog) == "table" and E.errorLog or {}) do
        if type(e) == "table" then add(("[%s] %s"):format(tostring(e.where), tostring(e.msg)), e.count) end
    end
    local EC = E.ErrorCatch
    for _, e in ipairs(EC and EC.List and EC:List() or {}) do add(e.text, e.count) end
    return out
end

local function Redact(t)
    local R = E.Resilience
    if R and R.Redact then return (R.Redact(t)) end
    return t
end

-- The bundle: AetherGuide's and the game's versions, the capabilities, the
-- known issues that apply and only the errors picked (a set of numbers).
-- Nothing about your character, place, guide or saved data.
function CC.MinimalBundle(picked, choices)
    choices = choices or CC.ErrorChoices()
    picked = picked or {}
    local has, missing = {}, {}
    for _, c in ipairs(E:Capabilities()) do if c.has then has[#has + 1] = c.name else missing[#missing + 1] = c.name end end
    local lines = {
        "AetherGuide support bundle (minimal)",
        ("AetherGuide %s (build %s, engine %s)"):format(tostring(E.PRODUCT_VERSION or "?"), tostring(E.BuildId and (E:BuildId()) or "?"), tostring(E.ENGINE_VERSION or "?")),
        ("Game %s (interface %s)"):format(ClientBuild(), tostring(Interface() or "?")),
        "Capabilities: " .. (#has > 0 and table.concat(has, ", ") or "-"),
        "Missing: " .. (#missing > 0 and table.concat(missing, ", ") or "-"),
    }
    local ids = {}
    for _, e in ipairs(CC.IssuesFor()) do ids[#ids + 1] = e.id end
    lines[#lines + 1] = "Known issues: " .. (#ids > 0 and table.concat(ids, ", ") or "-")
    local chosen = {}
    for i, c in ipairs(choices) do if picked[i] then chosen[#chosen + 1] = ("  #%d x%d %s"):format(i, c.count, c.text) end end
    lines[#lines + 1] = ("Errors (%d of %d):"):format(#chosen, #choices)
    for _, l in ipairs(chosen) do lines[#lines + 1] = l end
    return Redact(table.concat(lines, "\n"))
end

-- What /ag bug minimal shows before you copy it.
function CC.MinimalPreview(picked, choices)
    choices = choices or CC.ErrorChoices()
    picked = picked or {}
    local out = { L["A minimal support bundle holds only what's below. Nothing leaves your computer until you copy and send it."], "" }
    for l in CC.MinimalBundle(picked, choices):gmatch("[^\n]+") do out[#out + 1] = "   " .. l end
    local left = {}
    for i, c in ipairs(choices) do if not picked[i] then left[#left + 1] = ("   #%d x%d %s"):format(i, c.count, Redact(c.text)) end end
    if #left > 0 then
        out[#out + 1] = ""
        out[#out + 1] = L["Errors not in it (add them by number: /ag bug minimal 1 3):"]
        for _, l in ipairs(left) do out[#out + 1] = l end
    end
    out[#out + 1] = ""
    out[#out + 1] = L["Left out: your character, where you are, your guide, your step notes and your saved data."]
    out[#out + 1] = L["/ag bug minimal copy gives the text to copy."]
    return out
end

-- /ag bug minimal [numbers | all | none | copy]
function CC:BugMinimal(rest)
    rest = tostring(rest or ""):lower()
    local choices = CC.ErrorChoices()
    if rest:match("^%s*copy") then
        if E.OpenCopyText then E.OpenCopyText(L["Support bundle (minimal)"], CC.MinimalBundle(CC.picked, choices)) end
        return
    end
    local picked = {}
    if rest:match("^%s*all") then for i = 1, #choices do picked[i] = true end
    elseif not rest:match("^%s*none") then
        for n in rest:gmatch("%d+") do n = tonumber(n); if choices[n] then picked[n] = true end end
    end
    CC.picked = picked
    local lines = CC.MinimalPreview(picked, choices)
    if E.OpenCopyText then E.OpenCopyText(L["What a minimal support bundle sends"], table.concat(lines, "\n"))
    else for _, l in ipairs(lines) do AetherGuide.Out(l) end end
end

---------------------------------------------------------------------------
-- 9300 Migration help cards
---------------------------------------------------------------------------
function CC.ValidCard(c)
    if type(c) ~= "table" or type(c.id) ~= "string" or not CC.VersionNumber(c.version) then return false end
    if type(c.title) ~= "string" or type(c.changed) ~= "string" or type(c.steps) ~= "table" or #c.steps == 0 then return false end
    for _, s in ipairs(c.steps) do if type(s) ~= "string" then return false end end
    return c.builds == nil or type(c.builds) == "table"
end

local function AnyMissing(can)
    for name in pairs(E.CAPABILITIES or {}) do if not can(name) then return true end end
    return false
end

-- The cards for an update: those of releases after `from` (nil: none
-- known, so this release's) up to this one, that fit this build and client.
function CC.CardsFor(from, env)
    env = env or {}
    local engine = env.engine or E.ENGINE_VERSION or 0
    local build = env.build or (E.BuildId and (E:BuildId())) or ""
    local can = env.can or function(name) return E:Can(name) end
    local low = CC.VersionNumber(from)
    local out = {}
    for _, c in ipairs(type(E.MigrationCards) == "table" and E.MigrationCards or {}) do
        local v = CC.ValidCard(c) and CC.VersionNumber(c.version)
        local inRange = v and v <= engine and (low and v > low or (not low and math.floor(v / 100) == math.floor(engine / 100)))
        if inRange and BuildMatches(c.builds, build) and (not c.ifMissing or AnyMissing(can)) then out[#out + 1] = c end
    end
    return out
end

function CC.CardLines(cards)
    local out = {}
    if #cards == 0 then out[#out + 1] = L["No help cards for this update."] end
    for _, c in ipairs(cards) do
        out[#out + 1] = ("%s (%s)"):format(L[c.title], c.version)
        out[#out + 1] = "  " .. L[c.changed]
        for i, s in ipairs(c.steps) do out[#out + 1] = ("    %d. %s"):format(i, L[s]) end
    end
    return out
end

-- Home: after an update, one row with the cards for it.
function CC.HomeItems()
    local BB = E.BackFromBreak
    local from = BB and BB.fromVersion
    if not from or CC.VersionNumber(from) == nil or CC.VersionNumber(from) >= (E.ENGINE_VERSION or 0) then return {} end
    local cards = CC.CardsFor(from)
    if #cards == 0 then return {} end
    return { { icon = SP.ICON, text = L["Updated from %s: %d notes on what changed"]:format(Safe(from, 20) or "?", #cards),
        tip = function() return L["What changed"], { { text = L["Click for what changed and how to put things right."], color = "muted" } } end,
        click = function() CC:ChangesCommand("migrate " .. tostring(from)) end } }
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "migrationHelp", order = 11, head = L["After the update"], items = CC.HomeItems })
end

-- /ag changes issues, /ag changes migrate [from version]. True when handled.
function CC:ChangesCommand(rest)
    local word, arg = tostring(rest or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if word == "issues" or word == "known" then
        local lines = CC.IssueLines()
        if E.OpenCopyText then E.OpenCopyText(L["Known issues"], table.concat(lines, "\n")) else for _, l in ipairs(lines) do AetherGuide.Out(l) end end
        return true
    elseif word == "migrate" or word == "help" then
        local from = arg ~= "" and arg or nil
        local lines = CC.CardLines(CC.CardsFor(from))
        if E.OpenCopyText then E.OpenCopyText(L["What changed and how to put things right"], table.concat(lines, "\n")) else for _, l in ipairs(lines) do AetherGuide.Out(l) end end
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- /ag studio community <word>
---------------------------------------------------------------------------
local function Route()
    local g = SP.FindRoute("")
    return g
end

function CC:Command(arg)
    local word, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local raw = rest
    word = (word or ""):lower()
    if word == "preview" then
        if raw == "" then Say(L["Paste a route text after /ag studio community preview."]); return true end
        local lines = CC.InspectLines(CC.Inspect(raw))
        SP.Show("AetherGuideCommunityPreview", L["Route preview"], { lines })
        return true
    elseif word == "credit" or word == "terms" or word == "licence" or word == "license" then
        local key = word == "credit" and "credit" or "terms"
        local text = Safe(raw)
        if not text or text:lower() == "none" then SP.Store()[key] = nil
        else SP.Store()[key] = text end
        Say(SP.Store()[key] and L["what you publish now says: %s"]:format(SP.Store()[key]) or L["that line is gone from what you publish."])
        return true
    elseif word == "sharing" then
        local v = raw:lower()
        if v == "" or v == "clear" then SP.Store().sharing = nil; Say(L["what you publish says nothing about sharing it again."]); return true end
        if not SHARING_OK[v] then Say(L["pick one: free, credit, ask or none."]); return true end
        SP.Store().sharing = v
        Say(L[CC.SHARING_TEXT[v]])
        return true
    elseif word == "rubric" then
        local dim, verdict, note = raw:match("^(%S*)%s*(%S*)%s*(.-)$")
        dim, verdict = (dim or ""):lower(), (verdict or ""):lower()
        if dim == "clear" then
            if type(AetherGuideDB) == "table" then AetherGuideDB.communityReviews = nil end
            Say(L["your review verdicts are deleted."])
            return true
        end
        local g = Route()
        if not g then Say(L["Pick a route first."]); return true end
        if dim ~= "" then
            local rec, why = CC.Record(g, dim, verdict, note)
            if not rec then Say(why); return true end
        end
        SP.Show("AetherGuideCommunityRubric", L["Review rubric"], { CC.RubricLines(g) })
        return true
    elseif word == "history" then
        local g = Route()
        if not g then Say(L["Pick a route first."]); return true end
        SP.Show("AetherGuideCommunityHistory", L["Revision history"], { CC.HistoryLines(g) })
        return true
    elseif word == "rollback" then
        local g = Route()
        local ok, res = CC.Rollback(g, raw:match("%d+"))
        if not ok then Say(res); return true end
        Say(L["%s is back at revision %s. The copy it replaced is in /ag versions."]:format(Safe(res.title) or "?", raw:match("%d+")))
        return true
    end
    return false
end

if not CC.commandHooked and CG.Command then
    CC.commandHooked = true
    local command = CG.Command
    function CG:Command(word, arg)
        if word == "community" and CC:Command(arg) then return end
        return command(self, word, arg)
    end
end

SP.HELP[#SP.HELP + 1] = L["/ag studio community preview <text>, rubric, history, rollback <n>, credit, sharing, terms: check, review and credit shared routes"]

---------------------------------------------------------------------------
-- /ag report feedback
---------------------------------------------------------------------------
do
    local GR = E.GuideReliability
    if GR and GR.Slash and not CC.reportHooked then
        CC.reportHooked = true
        local slash = GR.Slash
        function GR:Slash(word, rest)
            if word == "feedback" then
                local g = E:GetActiveGuide()
                if not g then Say(L["Pick a guide first."]); return true end
                if E.OpenCopyText then E.OpenCopyText(L["Guide feedback to send"], CC.FeedbackText(g)) end
                return true
            end
            return slash(self, word, rest)
        end
    end
end
