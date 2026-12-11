-- AetherGuide 8.0 (Legacy), phase 15: the route studio's workbench and the
-- source view (StudioWorkbench.lua).
--
--   Workbench (8147)  /ag studio workbench [route]: one window that ties the
--                     studio together for a route: its quality score and the
--                     guide checks, the route check, what it names that the
--                     data doesn't know, test scenarios, saved versions, its
--                     published revision and whether the community library
--                     reviewed it, with buttons for the test run, the route
--                     check, the summary and publishing. The same steps
--                     outside the game are the campaign repo's tools/studio.py.
--   Where it came from (8148)  /ag studio source <kind> <id>: a read-only
--                     view of one record (quest, NPC, item, place...) from the
--                     shared data layer: each field, the source it came from,
--                     how far that source is trusted, the other sources that
--                     know it and where they disagree. Records are kept and
--                     changed outside the game (the campaign repo's
--                     tools/refdb.py); nothing here edits them.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = E.StudioPro
if not SP or not SP.Command then return end
local Clean, Trim = SP.Clean, SP.Trim
local function Say(t) return SP.Say(t) end

local WB = E.StudioWorkbench or {}
E.StudioWorkbench = WB
WB.MAX_FIELDS = 40      -- fields listed in the source view
WB.MAX_OTHERS = 5       -- other sources listed for one field

local function GS() return E.GuideStudio end
local function Pct(c) return math.floor((tonumber(c) or 0) * 100 + 0.5) end

---------------------------------------------------------------------------
-- 8147 Workbench
---------------------------------------------------------------------------
-- Where a route comes from, in words.
local function Kind(guide, isDraft)
    if isDraft then return L["your draft in the editor"] end
    if SP.IsOwn(guide.id) then return L["your route"] end
    if guide.pack then return L["from a guide pack"] end
    return L["built in"]
end

-- Everything the workbench knows about one route, as plain values. Pure apart
-- from the studio's own checks.
function WB.Report(guide, isDraft)
    local r = { id = guide.id, title = Clean(guide.title or guide.id), steps = #(guide.steps or {}), kind = Kind(guide, isDraft) }
    -- The shared guide checks (8.0 data layer) and their score.
    if E.CheckGuide then
        local ok, findings = pcall(E.CheckGuide, E, guide)
        if ok and type(findings) == "table" then
            r.findings = findings
            r.score = E:GuideScore(guide, findings)
            r.bySeverity = { 0, 0, 0 }
            for _, f in ipairs(findings) do r.bySeverity[f.severity] = r.bySeverity[f.severity] + 1 end
        end
    end
    -- The route check without playing it through (that's the test run's job).
    local G = GS()
    if G and G.RouteIssues then
        local ok, issues = pcall(G.RouteIssues, guide, true)
        if ok then r.issues = issues end
    end
    if SP.Inspect then
        local ok, res = pcall(SP.Inspect, guide)
        if ok and type(res) == "table" then r.missing, r.unconfirmed = #res.missing, #res.unconfirmed end
    end
    if SP.Scenarios then r.scenarios = #SP.Scenarios() end
    if G and G.Versions and guide.id then r.versions = #G:Versions(guide.id) end
    if SP.Verify then
        local raw = type(AetherGuideDB) == "table" and type(AetherGuideDB.importedGuides) == "table" and AetherGuideDB.importedGuides[guide.id] or nil
        r.published = SP.Verify(guide, type(raw) == "string" and raw or nil)
    end
    local CG = E.CommunityGuides
    if CG and CG.Status then r.community = CG.Status(guide) end
    return r
end

-- The workbench as lines of text.
function WB.Lines(guide, isDraft)
    local r = WB.Report(guide, isDraft)
    local out = {}
    local function add(t) out[#out + 1] = t end
    add(L["%s (%s), %d steps."]:format(r.title, r.kind, r.steps))
    add("")
    add(L["Checks"])
    if r.score then
        local b = r.bySeverity
        add("  " .. L["Quality score: %d of 100 (%d errors, %d warnings, %d notes)."]:format(r.score, b[3], b[2], b[1]))
    else
        add("  " .. L["No guide checks are loaded."])
    end
    if r.issues then
        local blocking = 0
        for _, p in ipairs(r.issues) do if SP.BLOCKING and SP.BLOCKING[p.kind] then blocking = blocking + 1 end end
        if #r.issues == 0 then add("  " .. L["Route check: nothing wrong with its order or prerequisites."])
        else add("  " .. L["Route check: %d problems, %d of them stop publishing."]:format(#r.issues, blocking)) end
    end
    if r.missing then
        add("  " .. L["What it names: %d not in the data, %d can't be checked here."]:format(r.missing, r.unconfirmed))
    end
    add("")
    add(L["Testing"])
    add("  " .. L["Test players saved: %d. Try the route as each of them with /ag studio scenario run all."]:format(r.scenarios or 0))
    add("  " .. L["Saved versions: %d."]:format(r.versions or 0))
    add("")
    add(L["Sharing"])
    local p = r.published
    if p then
        add("  " .. L["Published revision %d."]:format(p.revision or 0) .. " " ..
            (p.matches and L["Its content is what was published."] or L["It was changed after it was published."]))
    else
        add("  " .. L["Not published yet."])
    end
    local c = r.community
    if c and c.reviewed then add("  " .. L["Reviewed for the community library."])
    elseif c and c.listed then add("  " .. L["In the community library, but this copy isn't the reviewed one."]) end
    if c and c.newer then add("  " .. L["Revision %d is in the community library."]:format(c.latest.revision)) end
    add("")
    add(L["Next"])
    add("  " .. L["/ag tryroute: play it through without touching your progress"])
    add("  " .. L["/ag studio refs: what it names, one by one"])
    add("  " .. L["/ag studio publish: share text with its revision"])
    if r.findings and #r.findings > 0 then
        add("")
        add(L["What the checks found"])
        for i, f in ipairs(r.findings) do
            if i > 12 then add("  " .. L["...and %d more."]:format(#r.findings - 12)); break end
            add("  " .. (f.idx and (L["Step %d"]:format(f.idx) .. ": ") or "") .. Clean(f.text))
        end
    end
    return out, r
end

function WB:Command(arg)
    local guide, isDraft = SP.FindRoute(arg)
    if not guide then return Say(L["That route isn't loaded."]) end
    local lines = WB.Lines(guide, isDraft)
    local G = GS()
    local buttons = {}
    if G and G.Test then buttons[#buttons + 1] = { L["Test run"], function() local ok, err = G:Test(guide); if not ok and err then Say(err) end end } end
    if G and G.CheckCommand then buttons[#buttons + 1] = { L["Route check"], function() G:CheckCommand(guide) end } end
    if SP.ShowDoc then buttons[#buttons + 1] = { L["Summary"], function() SP:ShowDoc(guide) end } end
    if not isDraft and SP.PublishCommand then buttons[#buttons + 1] = { L["Publish"], function() SP:PublishCommand(guide.id) end } end
    return SP.Show("AetherGuideStudioWorkbench", L["Studio workbench"], { lines }, buttons)
end

---------------------------------------------------------------------------
-- 8148 Where a record came from
---------------------------------------------------------------------------
WB.KINDS = { quest = "quest", npc = "npc", item = "item", spell = "spell", object = "object", place = "place",
    zone = "zone", recipe = "recipe", faction = "faction", q = "quest", n = "npc", i = "item" }

local function SourceName(sid)
    local Leg = E.DataLayer
    local s = Leg and Leg.sources and Leg.sources[sid]
    return Clean(s and s.label or sid)
end

local function Value(v)
    if type(v) == "table" then
        local parts = {}
        for i, x in ipairs(v) do
            if i > 6 then parts[#parts + 1] = "..."; break end
            parts[#parts + 1] = type(x) == "table" and "{...}" or tostring(x)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    local s = Clean(v)
    if #s > 60 then s = s:sub(1, 57) .. "..." end
    return s
end

-- The record's fields with where each came from, as lines. nil, reason when
-- the kind is unknown or nobody knows the record.
function WB.SourceLines(kindWord, idText)
    local kind = WB.KINDS[tostring(kindWord or ""):lower()]
    if not kind then return nil, L["Say what it is: quest, npc, item, spell, object, place, zone, recipe or faction, then its number."] end
    local id = tonumber(idText) or Trim(idText)
    if id == "" then return nil, L["Say which one: its number."] end
    if not E.Entity then return nil, L["Nothing is known about it yet."] end
    local rec = E:Entity(kind, id)
    if not rec then return nil, L["Nothing is known about it yet."] end
    local out = {}
    out[#out + 1] = ("%s %s: %s"):format(kind, tostring(id), Clean(rec.name or "?"))
    out[#out + 1] = L["How sure: %s (%d%%)."]:format(E:ConfidenceLabel(rec.confidence), Pct(rec.confidence))
    local fields = {}
    for field in pairs(rec.sources) do fields[#fields + 1] = field end
    table.sort(fields)
    local nconf = 0
    for i, field in ipairs(fields) do
        if i > WB.MAX_FIELDS then out[#out + 1] = L["...and %d more."]:format(#fields - WB.MAX_FIELDS); break end
        local list = rec.sources[field]
        local top
        for _, v in ipairs(list) do if not top or v.trust > top.trust then top = v end end
        local line = L["%s: %s, from %s (trusted %d%%)"]:format(field, Value(rec[field]), SourceName(top.source), Pct(top.trust))
        if rec.conflicts[field] then line = line .. " " .. L["(sources disagree)"]; nconf = nconf + 1 end
        out[#out + 1] = line
        local shown = 0
        for _, v in ipairs(list) do
            if v ~= top then
                shown = shown + 1
                if shown > WB.MAX_OTHERS then break end
                out[#out + 1] = "    " .. L["also %s: %s"]:format(SourceName(v.source), Value(v.value))
            end
        end
    end
    if nconf == 0 then out[#out + 1] = L["Every source that knows it agrees."] end
    out[#out + 1] = L["This view only reads the data: corrections go through the corrections page."]
    return out, rec
end

function WB:SourceCommand(arg)
    local kind, id = Trim(arg):match("^(%S*)%s*(.-)$")
    local lines, why = WB.SourceLines(kind, id)
    if not lines then return Say(why) end
    return SP.Show("AetherGuideStudioSource", L["Where it came from"], { lines })
end

---------------------------------------------------------------------------
-- /ag studio workbench, /ag studio source
---------------------------------------------------------------------------
SP.HELP[#SP.HELP + 1] = L["/ag studio workbench [route]: everything about a route in one place"]
SP.HELP[#SP.HELP + 1] = L["/ag studio source <kind> <id>: where a quest, NPC or item record came from"]

if not SP.workbenchHooked then
    SP.workbenchHooked = true
    local command = SP.Command
    function SP:Command(rest)
        local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
        word = (word or ""):lower()
        if word == "workbench" or word == "bench" then return WB:Command(arg) end
        if word == "source" or word == "sources" then return WB:SourceCommand(arg) end
        local CG = E.CommunityGuides
        if CG and CG.Command and (word == "community" or word == "update") then return CG:Command(word, arg) end
        return command(self, rest)
    end
end
