-- AetherGuide/SearchSyntax.lua
-- 8.2 phase 14 (8136): filters in the search box. Anywhere you search the
-- Knowledge Center (the dashboard's search box, /ag know), words like these
-- narrow what comes back:
--   kind:quest          only quests (kind:npc, item, recipe, guide, ...;
--                       several with commas: kind:quest,npc)
--   level:20-30         level 20 to 30 (level:25, level:20+, level:<15)
--   zone:redridge       in a zone whose name has that word ("zone:burning steppes"
--                       in quotes for two words)
--   is:verified         how sure the data is (verified, estimated, unverified)
--   is:uncertain        9262: by evidence (verified, uncertain, historical;
--                       several with commas: is:verified,historical).
--                       Historical means only the reference tables know
--                       it: nothing in this game (the routes, what the game
--                       said, what you saw) has backed it up. Every result
--                       keeps its evidence label, filtered or not, and a
--                       result with no data behind it (a setting, a
--                       command) has no evidence, so these filters leave
--                       it out.
-- The rest of the line is searched as usual. With only filters and no words
-- ("kind:quest level:20-30 zone:redridge"), quests come from the quest list.
--   /ag know filters    this help in chat
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SQ = {}
E.SearchSyntax = SQ

SQ.SCAN_MAX = 4000   -- entries looked at when there are only filters
SQ.KEYS = { kind = "kind", type = "kind", k = "kind", level = "level", lvl = "level", lv = "level",
    zone = "zone", ["in"] = "zone", z = "zone", is = "is", sure = "is" }
SQ.KIND_WORDS = { quests = "quest", npcs = "npc", items = "item", recipes = "recipe", guides = "guide",
    steps = "step", settings = "setting", commands = "command", tools = "tool", zones = "zone",
    monster = "npc", mob = "npc", mobs = "npc", vendor = "service", vendors = "service", trainer = "service",
    trainers = "service", services = "service", spells = "ability", abilities = "ability" }
SQ.SURE = { verified = "verified", sure = "verified", estimated = "estimated", estimate = "estimated",
    unverified = "unverified", unsure = "unverified" }
-- Evidence (9262): verified, uncertain, historical.
SQ.EVIDENCE = { "verified", "uncertain", "historical" }
SQ.EVIDENCE_WORDS = { verified = "verified", sure = "verified", uncertain = "uncertain", maybe = "uncertain",
    historical = "historical", history = "historical", reference = "historical", old = "historical" }
SQ.EVIDENCE_LABEL = { verified = L["Verified"], uncertain = L["Uncertain"], historical = L["Historical reference"] }
-- The entity sources that are reference tables (DataSources.lua): a record
-- only these know is historical reference, not seen in this game.
SQ.REFERENCE_SOURCES = { questnames = true, npcdata = true, pointref = true, rewards = true, dungeons = true, professions = true }
-- Kinds whose ids are the shared entity records (E:Entity).
SQ.ENTITY = { quest = true, npc = true, item = true, object = true, recipe = true, zone = true }

local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- "20-30", "25", "20+", "<15", ">40" -> lo, hi or nil. Pure.
function SQ.ParseLevel(v)
    v = Trim(v)
    local a, b = v:match("^(%d+)%s*%-%s*(%d+)$")
    if a then
        a, b = tonumber(a), tonumber(b)
        if a > b then a, b = b, a end
        return a, b
    end
    local n = v:match("^(%d+)%+$") or v:match("^>=?(%d+)$")
    if n then return tonumber(n) + (v:find("^>%d") and 1 or 0), 999 end
    n = v:match("^<=?(%d+)$")
    if n then return 0, tonumber(n) - (v:find("^<%d") and 1 or 0) end
    n = v:match("^(%d+)$")
    if n then return tonumber(n), tonumber(n) end
    return nil
end

-- Splits a line into tokens, keeping key:"two words" together.
function SQ.Tokens(text)
    local out, s, i = {}, tostring(text or ""), 1
    while i <= #s do
        local a = s:find("%S", i)
        if not a then break end
        local key, q = s:match("^([%a]+):\"", a)
        if key then
            local close = s:find("\"", a + #key + 2, true)
            local last = close or #s
            out[#out + 1] = key .. ":" .. s:sub(a + #key + 2, close and close - 1 or #s)
            i = last + 1
        else
            local b = s:find("%s", a) or (#s + 1)
            out[#out + 1] = s:sub(a, b - 1)
            i = b
        end
    end
    return out
end

-- The filters in a query: { words, kinds = { quest = true } or nil, lo, hi,
-- zone, sure, any = true when there was a filter, bad = { token } } . Pure.
function SQ.Parse(query)
    local f = { bad = {} }
    local words = {}
    for _, tok in ipairs(SQ.Tokens(query)) do
        local k, v = tok:match("^(%a+):(.*)$")
        local key = k and SQ.KEYS[k:lower()]
        if key and v ~= "" then
            v = v:lower()
            if key == "kind" then
                f.kinds = f.kinds or {}
                for w in v:gmatch("[^,]+") do
                    w = Trim(w)
                    f.kinds[SQ.KIND_WORDS[w] or w] = true
                end
                f.any = true
            elseif key == "level" then
                local lo, hi = SQ.ParseLevel(v)
                if lo then f.lo, f.hi, f.any = lo, hi, true else f.bad[#f.bad + 1] = tok end
            elseif key == "zone" then
                f.zone, f.any = Trim(v), true
            elseif key == "is" then
                local ev, ok = {}, true
                for w in v:gmatch("[^,]+") do
                    local e = SQ.EVIDENCE_WORDS[Trim(w)]
                    if e then ev[e] = true elseif not SQ.SURE[Trim(w)] then ok = false end
                end
                if SQ.SURE[v] then f.sure, f.any = SQ.SURE[v], true end
                if next(ev) and ok and not (SQ.SURE[v] and SQ.SURE[v] ~= "verified") then f.evidence, f.any = ev, true
                elseif not SQ.SURE[v] then f.bad[#f.bad + 1] = tok end
            end
        else
            words[#words + 1] = tok
        end
    end
    f.words = table.concat(words, " ")
    return f
end

function SQ.HasFilters(query)
    local q = tostring(query or "")
    if not q:find(":", 1, true) then return false end
    return SQ.Parse(q).any == true
end

---------------------------------------------------------------------------
-- What a result is: its level, zone name and how sure the data is
---------------------------------------------------------------------------
function SQ.ZoneName(map)
    map = tonumber(map)
    if not map then return nil end
    local S = E.Search
    local name = S and S.ZoneName and S.ZoneName(map)
    if name then return name end
    local z = E.Entity and E:Entity("zone", map)
    return z and type(z.name) == "string" and z.name or nil
end

-- { level, zone (lower-case name), sure } for a result; any may be nil.
function SQ.Facts(r)
    local out = {}
    local rec = SQ.ENTITY[r.kind] and r.id ~= nil and E.Entity and E:Entity(r.kind, r.id) or nil
    out.level = tonumber(r.level) or (rec and (tonumber(rec.level) or tonumber(rec.minLevel)))
    if not out.level and r.kind == "quest" and E.QuestLevel then out.level = tonumber(E:QuestLevel(tonumber(r.id))) end
    local zone = r.zone
    if type(zone) ~= "string" then
        local map = tonumber(r.map) or tonumber(zone) or (rec and (tonumber(rec.zone) or tonumber(rec.map)))
        if r.kind == "zone" then map = map or tonumber(r.id) end
        zone = SQ.ZoneName(map)
        if not zone and r.kind == "zone" then zone = r.title end
    end
    out.zone = type(zone) == "string" and zone:lower() or nil
    if rec then out.sure = E:ConfidenceLevel(rec.confidence)
    elseif tonumber(r.confidence) then out.sure = E:ConfidenceLevel(r.confidence) end
    return out
end

-- The evidence behind a result (9262): "verified", "uncertain",
-- "historical", or nil when it has no data behind it (a setting, a
-- command, a tool). rec: its entity record when known (looked up here
-- otherwise). Pure but for the record it reads.
function SQ.Evidence(r, rec)
    if type(r) ~= "table" then return nil end
    if r.evidence == "verified" or r.evidence == "uncertain" or r.evidence == "historical" then return r.evidence end
    if r.historical == true then return "historical" end
    if rec == nil and SQ.ENTITY[r.kind] and r.id ~= nil and E.Entity then rec = E:Entity(r.kind, r.id) end
    if type(rec) == "table" then
        local any, live = false, false
        for _, list in pairs(type(rec.sources) == "table" and rec.sources or {}) do
            for _, v in ipairs(type(list) == "table" and list or {}) do
                any = true
                if not SQ.REFERENCE_SOURCES[v.source] then live = true end
            end
        end
        if any and not live then return "historical" end
        return E:ConfidenceLevel(rec.confidence) == "verified" and "verified" or "uncertain"
    end
    local c = tonumber(r.confidence)
    if c then return E:ConfidenceLevel(c) == "verified" and "verified" or "uncertain" end
    return nil
end

-- Writes each result's evidence and its label on it (r.evidence,
-- r.evidenceLabel), so a list shows them whether filtered or not.
function SQ.Label(results)
    for _, r in ipairs(type(results) == "table" and results or {}) do
        if type(r) == "table" and r.evidenceLabel == nil then
            local ev = SQ.Evidence(r)
            r.evidence = ev
            r.evidenceLabel = ev and SQ.EVIDENCE_LABEL[ev] or false
        end
    end
    return results
end

-- The label as a short tag: "[Verified]", or "" with no evidence.
function SQ.Tag(r)
    local label = type(r) == "table" and r.evidenceLabel
    if label == nil and type(r) == "table" then
        local ev = SQ.Evidence(r)
        label = ev and SQ.EVIDENCE_LABEL[ev]
    end
    return label and ("[" .. label .. "]") or ""
end

-- Does a result pass the filters? A filter on something the result doesn't
-- say (a setting has no level) leaves it out. facts: SQ.Facts(r) (made here
-- when not given).
function SQ.Match(r, f, facts)
    if f.kinds and not f.kinds[r.kind] then return false end
    if f.evidence then
        local ev = SQ.Evidence(r)
        if not (ev and f.evidence[ev]) then return false end
        if not (f.lo or f.zone) then return true end
    end
    if not (f.lo or f.zone or f.sure) then return true end
    facts = facts or SQ.Facts(r)
    if f.lo then
        local lv = facts.level
        if not lv or lv < f.lo or lv > f.hi then return false end
    end
    if f.zone and not (facts.zone and facts.zone:find(f.zone, 1, true)) then return false end
    if f.sure and not f.evidence and facts.sure ~= f.sure then return false end
    return true
end

---------------------------------------------------------------------------
-- Searching
---------------------------------------------------------------------------
-- Only filters: quests from the quest list (and the routes' items and
-- objects when asked for), checked against the filters.
function SQ.Scan(f, limit)
    local out, looked = {}, 0
    local wantQuest = not f.kinds or f.kinds.quest
    local ids = {}
    for id in pairs(wantQuest and E.questNames or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        if #out >= limit or looked >= SQ.SCAN_MAX then break end
        looked = looked + 1
        -- The level first: it's cheap, and most quests fail it.
        local lv = E.questLevels and type(E.questLevels[id]) == "table" and tonumber(E.questLevels[id][1])
        if not (f.lo and lv and (lv < f.lo or lv > f.hi)) then
            local r = { kind = "quest", id = id, title = tostring(E.questNames[id]), command = "/ag quest " .. id, score = 0.5 }
            local facts = SQ.Facts(r)
            if SQ.Match(r, f, facts) then
                r.detail = (facts.level and (L["level %d"]):format(facts.level) or "") ..
                    (facts.zone and ((facts.level and ", " or "") .. (SQ.ZoneName(tonumber(r.map)) or facts.zone)) or "")
                out[#out + 1] = r
            end
        end
    end
    local DS = E.DataSources
    local ix = DS and DS.Index and DS:Index(false)
    for _, kind in ipairs({ "item", "object" }) do
        if f.kinds and f.kinds[kind] and ix then
            local bucket = kind == "item" and ix.items or ix.objects
            local keys = {}
            for id in pairs(bucket or {}) do keys[#keys + 1] = id end
            table.sort(keys)
            for _, id in ipairs(keys) do
                if #out >= limit or looked >= SQ.SCAN_MAX then break end
                looked = looked + 1
                local r = { kind = kind, id = id, title = E:EntityName(kind, id), score = 0.5 }
                if SQ.Match(r, f) then out[#out + 1] = r end
            end
        end
    end
    table.sort(out, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return out
end

-- Search with filters: { results }. kinds (optional) narrows further, as
-- KC:Search's kinds do. Without filters it's the usual search.
function SQ.Search(query, limit, kinds)
    return SQ.Label(SQ.Search0(query, limit, kinds))
end
function SQ.Search0(query, limit, kinds)
    limit = tonumber(limit) or 20
    local f = SQ.Parse(query)
    if not f.any then return E:KnowledgeSearch(query, limit, kinds) end
    if kinds then
        local both = {}
        for k in pairs(f.kinds or kinds) do if kinds[k] then both[k] = true end end
        f.kinds = both
    end
    if not f.words:match("%S") then
        if f.kinds and not (f.kinds.quest or f.kinds.item or f.kinds.object) then return {} end
        return SQ.Scan(f, limit)
    end
    local out = {}
    for _, r in ipairs(E:KnowledgeSearch(f.words, limit * 4, f.kinds)) do
        if SQ.Match(r, f) then out[#out + 1] = r end
        if #out >= limit then break end
    end
    return out
end

-- Public: E:AdvancedSearch("kind:quest level:20-30 zone:redridge", 20)
function E:AdvancedSearch(query, limit, kinds) return SQ.Search(query, limit, kinds) end

-- A line saying which filters are on ("Quest, level 20-30, in redridge").
function SQ.Describe(f)
    local parts = {}
    if f.kinds then
        local KC = E.KnowledgeCenter
        local names = {}
        for k in pairs(f.kinds) do names[#names + 1] = KC and KC.KindLabel and KC.KindLabel(k) or k end
        table.sort(names)
        parts[#parts + 1] = table.concat(names, ", ")
    end
    if f.lo then
        if f.hi >= 999 then parts[#parts + 1] = (L["level %d or more"]):format(f.lo)
        elseif f.lo <= 0 then parts[#parts + 1] = (L["level %d or less"]):format(f.hi)
        elseif f.lo == f.hi then parts[#parts + 1] = (L["level %d"]):format(f.lo)
        else parts[#parts + 1] = (L["level %d to %d"]):format(f.lo, f.hi) end
    end
    if f.zone then parts[#parts + 1] = (L["in %s"]):format(f.zone) end
    if f.evidence then
        local names = {}
        for _, ev in ipairs(SQ.EVIDENCE) do if f.evidence[ev] then names[#names + 1] = SQ.EVIDENCE_LABEL[ev] end end
        parts[#parts + 1] = table.concat(names, ", ")
    elseif f.sure then parts[#parts + 1] = E:ConfidenceLabel(f.sure == "verified" and 1 or f.sure == "estimated" and 0.5 or 0) end
    return table.concat(parts, "; ")
end

SQ.HELP = {
    "Narrow a search with filters:",
    "  kind:quest (or npc, item, recipe, guide; several with commas)",
    "  level:20-30 (or level:25, level:20+, level:<15)",
    "  zone:redridge (two words in quotes: zone:\"burning steppes\")",
    "  is:verified (or estimated, unverified)",
    "  is:uncertain or is:historical (by evidence; several with commas: is:verified,historical)",
    "For example: kind:quest level:20-30 zone:redridge",
}

---------------------------------------------------------------------------
-- Into the Knowledge Center
---------------------------------------------------------------------------
local KC = E.KnowledgeCenter
if KC and KC.Search and not KC.syntaxWrapped then
    KC.syntaxWrapped = true
    local search0 = KC.Search
    function KC:Search(query, limit, kinds)
        if not SQ.HasFilters(query) then return SQ.Label(search0(self, query, limit, kinds)) end
        -- The usual bookkeeping: searched lately.
        local O = E.Onboarding
        if O and O.Mark then O:Mark("searched") end
        local q = Trim(query):lower()
        for i = #self.recent, 1, -1 do if self.recent[i] == q then table.remove(self.recent, i) end end
        table.insert(self.recent, 1, q)
        while #self.recent > (self.RECENT or 8) do table.remove(self.recent) end
        return SQ.Search(query, limit or self.PAGE_LIMIT, kinds)
    end
    -- The dashboard asks for everything but guides and steps; with a kind
    -- filter, the kinds asked for win.
    local dash0 = KC.ForDashboard
    function KC:ForDashboard(query)
        local f = SQ.HasFilters(query) and SQ.Parse(query)
        if f and f.kinds then return self:Search(query, self.DASH_LIMIT) end
        return dash0(self, query)
    end
    local cmd0 = KC.Command
    function KC:Command(rest)
        local low = Trim(rest):lower()
        if low == "filters" or low == "syntax" then
            for i, line in ipairs(SQ.HELP) do if i == 1 then E:Print(L[line]) else AetherGuide.Out(L[line]) end end
            return
        end
        return cmd0(self, rest)
    end
    local home0 = KC.HomeRows
    if home0 then
        function KC.HomeRows(rows, open)
            home0(rows, open)
            for i, r in ipairs(rows) do
                if i == 2 then
                    table.insert(rows, 3, { text = "|cff99aabb" .. L["Filters: kind:quest level:20-30 zone:redridge (/ag know filters)"] .. "|r",
                        onClick = function() open("know:kind:quest level:20-30") end,
                        tooltip = L["Add kind:, level:, zone: or is: to a search to narrow it."] })
                    break
                end
            end
        end
    end
end
