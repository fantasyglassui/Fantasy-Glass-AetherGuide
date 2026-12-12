-- AetherGuide/Chronicle.lua
-- 7.0 Aether Living World: your adventure, told back to you.
--
--   * Personal adventure chronicle (7071): one journal made from everything
--     you chose to keep: the adventure log, the survival history, the
--     discovery journal, the quest stories, the screenshot journal, your
--     milestones, challenges, feats and memory book. With "Keep an
--     adventure chronicle" on, it also keeps its own record of the big
--     moments, so they outlast the other logs (which keep only their newest
--     entries): new levels, first visits to a zone, guides and story chains
--     finished, the first run of each dungeon, and your own entries.
--       /ag chronicle [page]          newest first
--       /ag chronicle <kind>          levels, zones, guides, dungeons, deaths,
--                                     closecalls, finds, stories, shots, feats, notes
--       /ag chronicle find <words>    entries with those words
--       /ag chronicle add <text>      your own entry, here and now
--       /ag chronicle on||off||clear
--   * Character biography (7072): /ag chronicle bio, the chronicle told as a
--     story, one chapter for each ten levels, with your years in review from
--     the adventure log. /ag chronicle bio copy gives it as text to keep.
--   * Adventure anniversaries (7075): on your first login of a day, a line
--     when it's a year to the day since something you recorded, or a round
--     number of days since your record begins. /ag chronicle dates.
--   * Adventure replay timeline (7080): /ag chronicle replay walks through
--     your journey a day at a time: what happened, and the day's play from
--     the adventure log. next, back, play (a day every few seconds), stop,
--     go (the arrow to the day's first spot) or a date (2026-12-01).
-- Nothing here reads the game for itself beyond what's listed: it only
-- tells what you already chose to keep. Saved per character in
-- AetherGuideCharDB.chronicle (entries: newest CR.KEEP; zones and dungeons
-- seen: lookups so a first visit is written once).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CR = {}
E.Chronicle = CR

CR.KEEP = 500           -- own entries kept; the oldest go first
CR.KEEP_ZONES = 400     -- zones seen (for first visits)
CR.KEEP_DUNGEONS = 100  -- dungeons run (for first runs)
CR.TEXT = 160
CR.PAGE = 10
CR.REPLAY_EVERY = 6     -- seconds between days when the replay plays
CR.ANNIVERSARY_DAYS = { 100, 200, 500, 1000, 1500, 2000 }
CR.SHOW_ANNIVERSARIES = 3

local DAY = 86400
local function Now() return (time and time()) or os.time() end
local function TimeOf(t) return (time or os.time)(t) end
local function P(v) return E.Plain(v) end
local function DateOf(t, withYear) return E.Dates and E.Dates:Date(t, withYear) or tostring(t) end
local function DayKey(t) return tonumber((date or os.date)("%Y%m%d", t)) end
CR.DayKey = DayKey

E:RegisterSetting({
    key = "chronicleKeep", section = "other", default = false,
    label = L["Keep an adventure chronicle"],
    tooltip = L["Write down the big moments of this character: new levels, first visits to a zone, guides and story chains finished, the first run of each dungeon and your own entries. /ag chronicle reads it with your other journals. Kept on this computer, newest 500; /ag chronicle clear empties it."],
})
E:RegisterSetting({
    key = "chronicleAnniversaries", section = "other", default = true,
    label = L["Adventure anniversaries"],
    tooltip = L["On your first login of a day, a line in chat when it's a year to the day since something you recorded, or a round number of days since your record begins. It only reads what you chose to keep."],
})

function CR:On() return E:GetSetting("chronicleKeep") == true end

---------------------------------------------------------------------------
-- Own record
---------------------------------------------------------------------------
function CR.Store()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local s = AetherGuideCharDB.chronicle
    if type(s) ~= "table" then s = {}; AetherGuideCharDB.chronicle = s end
    s.entries = type(s.entries) == "table" and s.entries or {}
    s.zones = type(s.zones) == "table" and s.zones or {}
    s.dungeons = type(s.dungeons) == "table" and s.dungeons or {}
    return s
end

-- Text safe for chat and the saved file: no colour codes or pipes, one line.
function CR.Clean(text, max)
    if text == nil then return nil end
    text = tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "/")
    text = text:gsub("[%c]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    max = max or CR.TEXT
    if #text > max then text = text:sub(1, max) end
    return text
end

-- Add an entry to a list, dropping the oldest past cap. Pure on the list.
function CR.Push(list, e, cap)
    list[#list + 1] = e
    while #list > (cap or CR.KEEP) do table.remove(list, 1) end
    return e
end

local function Here()
    local MP = E.MyPins
    if MP and MP.Here then return MP:Here() end
end
local function MapName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local n = type(info) == "table" and P(info.name) or nil
    return type(n) == "string" and n ~= "" and n or nil
end
local function Level() return tonumber(P(UnitLevel and UnitLevel("player"))) end

-- Write one entry (only with the chronicle on; `force` for your own words).
-- fields: map, x, y (0-1), key (so the same moment from two logs shows once).
function CR:Add(kind, text, fields, force)
    if not (force or self:On()) then return nil end
    local s = CR.Store()
    text = CR.Clean(text)
    if not (s and text and type(kind) == "string") then return nil end
    local e = { at = Now(), k = kind, text = text, lvl = Level() }
    for k, v in pairs(fields or {}) do e[k] = v end
    if not e.map then
        local map, x, y = Here()
        if map then e.map, e.x, e.y = map, x, y end
    end
    return CR.Push(s.entries, e)
end
function E:ChronicleAdd(kind, text, fields) return CR:Add(kind, text, fields) end

function CR:Clear()
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.chronicle = nil end
    self.replay = nil
end

-- The record's own listeners: all of them do nothing while it's off.
function CR:OnLevel(level)
    level = tonumber(level)
    if not level then return end
    self:Add("level", (L["Reached level %d"]):format(level), { lvl = level, key = "level:" .. level })
end

function CR:OnZone()
    if not self:On() then return end
    local map = C_Map and C_Map.GetBestMapForUnit and P(C_Map.GetBestMapForUnit("player"))
    local DJ = E.Discovery
    map = map and DJ and DJ.ZoneOf and DJ.ZoneOf(map) or map
    local s = CR.Store()
    if not (map and s) or s.zones[map] then return end
    s.zones[map] = Now()
    local name = MapName(map) or (GetRealZoneText and P(GetRealZoneText()))
    if not name then return end
    self:Add("zone", (L["First time in %s"]):format(name), { key = "zone:" .. name })
end

function CR:OnGuide(guide)
    if type(guide) ~= "table" then return end
    local title = tostring(guide.title or guide.id)
    self:Add("guide", (L["Finished %s"]):format(title), { key = "guide:" .. title })
end

function CR:OnRun(entry)
    if not (self:On() and type(entry) == "table" and entry.name) then return end
    local s = CR.Store()
    if s.dungeons[entry.name] then return end
    s.dungeons[entry.name] = Now()
    self:Add("dungeon", (L["First run of %s"]):format(tostring(entry.name)), { key = "dungeon:" .. tostring(entry.name) })
end

E:OnGameEvent("PLAYER_LEVEL_UP", "Chronicle", function(_, level) CR:OnLevel(P(level)) end)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "Chronicle", function() CR:OnZone() end)
E:RegisterCallback("GUIDE_COMPLETED", function(guide) CR:OnGuide(guide) end)
E:RegisterCallback("DUNGEON_RUN_FINISHED", function(entry) CR:OnRun(entry) end)

---------------------------------------------------------------------------
-- Everything you kept, as one list (pure on its input)
---------------------------------------------------------------------------
-- data = { own, survival, discovery, lore, shots, adventure, milestones,
--   challenges, memories, feats } (any may be missing). Returns entries
-- { at, k, text, map, x, y (0-1), lvl, src }, oldest first; the same moment
-- kept by two logs shows once. opts.quests: every quest handed in too.
local function Pct(v) v = tonumber(v); return v and v / 100 or nil end

function CR.Collect(data, opts)
    data, opts = data or {}, opts or {}
    local out, seen = {}, {}
    local function add(e, src)
        if type(e) ~= "table" or not tonumber(e.at) or not e.text then return end
        e.text = CR.Clean(e.text)
        if not e.text then return end
        if e.key then
            if seen[e.key] then return end
            seen[e.key] = true
        end
        e.src = src
        out[#out + 1] = e
    end
    local function deathKey(at) return "death:" .. math.floor((tonumber(at) or 0) / 120) end
    for _, e in ipairs(data.own or {}) do
        if type(e) == "table" then
            add({ at = e.at, k = e.k, text = e.text, map = e.map, x = e.x, y = e.y, lvl = e.lvl, key = e.key }, "chronicle")
        end
    end
    local SH = E.SurvivalHistory
    for _, ev in ipairs(data.survival or {}) do
        if type(ev) == "table" and ev.k then
            local key
            if ev.k == "level" then key = "level:" .. tostring(ev.lvl)
            elseif ev.k == "zone" then key = "zone:" .. tostring(ev.zone)
            elseif ev.k == "guide" then key = "guide:" .. tostring(ev.text)
            elseif ev.k == "death" then key = deathKey(ev.at) end
            add({ at = ev.at, k = ev.k, text = SH and SH.Text(ev) or ev.k, map = ev.map, x = Pct(ev.x), y = Pct(ev.y),
                lvl = ev.lvl, key = key, low = ev.low }, "survival")
        end
    end
    local DJ = E.Discovery
    for _, d in ipairs(data.discovery or {}) do
        if type(d) == "table" then
            local label = DJ and DJ.KIND_LABEL and DJ.KIND_LABEL[d.kind] or d.kind
            local text = (d.kind == "rare" and d.killed) and (L["Killed the rare %s"]):format(tostring(d.name))
                or (L["Found %s (%s)"]):format(tostring(d.name), tostring(label))
            add({ at = d.killedAt or d.at, k = "find", text = text, map = d.map, x = Pct(d.x), y = Pct(d.y), lvl = d.level }, "discovery")
        end
    end
    for _, s in ipairs(data.lore or {}) do
        if type(s) == "table" then
            add({ at = s.at, k = "lore", text = (L["Read the story of %s"]):format(tostring(s.title)), map = s.map }, "lore")
        end
    end
    for _, s in ipairs(data.shots or {}) do
        if type(s) == "table" then
            local where = s.sub or s.zone or "?"
            local text = s.caption and (L["Screenshot in %s: %s"]):format(where, s.caption) or (L["Screenshot in %s"]):format(where)
            add({ at = s.t, k = "shot", text = text, map = s.map, x = s.x, y = s.y, lvl = s.level }, "screenshots")
        end
    end
    local S = E.AdventureStats
    for _, ev in ipairs(data.adventure or {}) do
        if type(ev) == "table" and ev.kind and (ev.kind ~= "quest" or opts.quests) then
            local key, k = nil, ev.kind
            if k == "level" then key = "level:" .. tostring(ev.value)
            elseif k == "death" then key = deathKey(ev.at)
            elseif k == "guide" then key = "guide:" .. tostring(ev.info)
            elseif k == "dungeon" then k = "run" end
            add({ at = ev.at, k = k, text = S and S.EventText(ev) or k, lvl = k == "level" and tonumber(ev.value) or nil, key = key }, "adventure")
        end
    end
    local Ses = E.Session
    if type(data.milestones) == "table" and Ses then
        for _, id in ipairs(Ses.ORDER or {}) do
            local at = tonumber(data.milestones[id])
            if at and at > 0 then
                local lvl = tonumber(tostring(id):match("^level(%d+)$"))
                add({ at = at, k = lvl and "level" or "milestone", text = L[Ses.MILESTONES[id]], lvl = lvl,
                    key = lvl and ("level:" .. lvl) or ("ms:" .. id) }, "milestones")
            end
        end
    end
    local ch = data.challenges
    if type(ch) == "table" then
        local Ch = E.Challenges
        local sf = ch.selfFound
        if type(sf) == "table" then
            add({ at = sf.at, k = "challenge", text = (L["Started the self-found challenge at level %d"]):format(sf.since or 1) }, "challenges")
            if sf.broken then
                add({ at = sf.brokenAt, k = "challenge", text = (L["Self-found challenge broken: %s"]):format(tostring(sf.broken)) }, "challenges")
            end
        end
        for _, a in ipairs(type(ch.adventures) == "table" and ch.adventures or {}) do
            if type(a) == "table" and a.endedAt and Ch then
                local what = Ch.AdventureText(a, (DJ and DJ.ZoneName(a.map)) or ("#" .. tostring(a.map)))
                add({ at = a.endedAt, k = "challenge", lvl = a.endLevel, map = a.map,
                    text = a.status == "done" and (L["Challenge done: %s"]):format(what) or (L["Challenge broken: %s"]):format(what) }, "challenges")
            end
        end
    end
    for _, m in ipairs(data.memories or {}) do
        if type(m) == "table" then
            add({ at = m.at, k = "memory", text = (L["Memory: %s"]):format(tostring(m.text)), map = m.map, x = m.x, y = m.y, lvl = m.lvl }, "memories")
        end
    end
    for _, f in ipairs(data.feats or {}) do
        if type(f) == "table" and f.done then
            add({ at = f.done, k = "feat", text = (L["Feat done: %s"]):format(tostring(f.name)), key = "feat:" .. tostring(f.name) }, "feats")
        end
    end
    -- Oldest first; at the same second, the order the logs gave.
    for i, e in ipairs(out) do e.n = i end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
    for _, e in ipairs(out) do e.n = nil; e.key = nil end
    return out
end

-- What's saved now, for CR.Collect.
function CR:Data()
    local cdb = type(AetherGuideCharDB) == "table" and AetherGuideCharDB or {}
    local function list(t) return type(t) == "table" and t or nil end
    local own = list(cdb.chronicle) and list(cdb.chronicle.entries)
    local sh = list(cdb.survivalHistory) and list(cdb.survivalHistory.events)
    local al = list(cdb.adventureLog) and list(cdb.adventureLog.events)
    local feats = list(cdb.feats) and list(cdb.feats.list)
    return { own = own, survival = sh, discovery = list(cdb.discoveryLog), lore = list(cdb.loreLog),
        shots = list(cdb.screenshotLog), adventure = al, milestones = list(cdb.milestones),
        challenges = list(cdb.challenges), memories = list(cdb.memoryBook), feats = feats }
end

function CR:Gather(opts) return CR.Collect(self:Data(), opts) end

-- Is anything kept at all? (Without making any saved table.)
function CR:Anything()
    local d = self:Data()
    for _, k in ipairs({ "own", "survival", "discovery", "lore", "shots", "adventure", "memories", "feats" }) do
        if d[k] and #d[k] > 0 then return true end
    end
    return d.milestones ~= nil and next(d.milestones) ~= nil
end

---------------------------------------------------------------------------
-- 7071: the chronicle
---------------------------------------------------------------------------
CR.KIND_WORDS = {
    levels = { level = true }, zones = { zone = true }, guides = { guide = true }, dungeons = { dungeon = true, run = true },
    deaths = { death = true }, closecalls = { close = true }, finds = { find = true }, stories = { story = true, lore = true },
    shots = { shot = true }, feats = { feat = true, campaign = true, challenge = true, milestone = true },
    notes = { note = true, memory = true },
}

-- Entries whose kind is in `kinds` and whose text has every word. Pure.
function CR.Filter(entries, kinds, words)
    local want = {}
    for w in tostring(words or ""):lower():gmatch("%S+") do want[#want + 1] = w end
    local out = {}
    for _, e in ipairs(entries) do
        local ok = not kinds or kinds[e.k]
        if ok then
            local hay = tostring(e.text):lower()
            for _, w in ipairs(want) do if not hay:find(w, 1, true) then ok = false; break end end
        end
        if ok then out[#out + 1] = e end
    end
    return out
end

function CR.Line(e)
    local when = E.Dates and E.Dates:Date(e.at, true) or ""
    local lvl = e.lvl and (" " .. (L["(level %d)"]):format(e.lvl)) or ""
    return ("%s  %s%s"):format(when, e.text, lvl)
end

local function Off()
    return L["Nothing kept yet. /ag chronicle on keeps the big moments; the adventure log, survival history, discovery journal and screenshot journal add theirs."]
end

-- A page of entries, newest first.
function CR.Page(entries, page, size)
    size = size or CR.PAGE
    local pages = math.max(1, math.ceil(#entries / size))
    page = math.max(1, math.min(pages, tonumber(page) or 1))
    local out = {}
    for n = (page - 1) * size + 1, math.min(#entries, page * size) do out[#out + 1] = entries[#entries - n + 1] end
    return out, page, pages
end

function CR:Show(entries, head, page)
    if #entries == 0 then E:Print(self:Anything() and L["No entry like that."] or Off()); return end
    local rows, p, pages = CR.Page(entries, page)
    E:Print((L["%s (page %d of %d, newest first):"]):format(head, p, pages))
    for _, e in ipairs(rows) do AetherGuide.Out("  " .. CR.Line(e)) end
    if p < pages then AetherGuide.Out("  " .. L["Add a page number for older entries."]) end
end

---------------------------------------------------------------------------
-- 7072: the biography (pure on its input)
---------------------------------------------------------------------------
-- The level each entry was at: its own, or the last level reached before it.
function CR.WithLevels(entries, startLevel)
    local lvl = startLevel
    for _, e in ipairs(entries) do
        if e.k == "level" and tonumber(e.lvl) then lvl = e.lvl
        elseif tonumber(e.lvl) then lvl = e.lvl end
        e.band = lvl and math.floor(lvl / 10) or nil
    end
    return entries
end

local function List(names, max)
    max = max or 4
    local shown = {}
    for i = 1, math.min(max, #names) do shown[i] = names[i] end
    local text = table.concat(shown, ", ")
    if #names > max then text = text .. " " .. (L["and %d more"]):format(#names - max) end
    return text
end

-- One chapter's sentences from its entries.
function CR.ChapterLines(list)
    local by = {}
    for _, e in ipairs(list) do by[e.k] = by[e.k] or {}; table.insert(by[e.k], e) end
    local function texts(k, pat)
        local out = {}
        for _, e in ipairs(by[k] or {}) do out[#out + 1] = pat and (e.text:match(pat) or e.text) or e.text end
        return out
    end
    local out = {}
    local zones = texts("zone", "^.- in (.+)$")
    if #zones > 0 then out[#out + 1] = (L["New places: %s."]):format(List(zones, 5)) end
    local top
    for _, e in ipairs(by.level or {}) do if not top or (e.lvl or 0) > (top.lvl or 0) then top = e end end
    if top and top.lvl then out[#out + 1] = (L["Reached level %d on %s."]):format(top.lvl, DateOf(top.at, true)) end
    local guides = texts("guide")
    if #guides > 0 then out[#out + 1] = (L["Guides: %s."]):format(List(guides)) end
    local dungeons = texts("dungeon")
    local runs = #(by.run or {})
    if #dungeons > 0 then out[#out + 1] = (L["Dungeons: %s."]):format(List(dungeons))
    elseif runs > 0 then out[#out + 1] = (L["%d dungeon runs."]):format(runs) end
    local stories = texts("story")
    if #stories > 0 then out[#out + 1] = (L["Stories: %s."]):format(List(stories)) end
    if by.lore then out[#out + 1] = (L["Read %d quest stories."]):format(#by.lore) end
    if by.find then out[#out + 1] = (L["Found %d places, rares and treasures."]):format(#by.find) end
    if by.close then
        local worst
        for _, e in ipairs(by.close) do if e.low and (not worst or e.low < worst.low) then worst = e end end
        out[#out + 1] = (L["Survived %d close calls."]):format(#by.close) .. (worst and (" " .. (L["The closest: %s."]):format(worst.text)) or "")
    end
    if by.death then out[#out + 1] = (L["Died %d times: %s."]):format(#by.death, List(texts("death"), 2)) end
    local feats = {}
    for _, k in ipairs({ "feat", "campaign", "challenge", "milestone" }) do for _, t in ipairs(texts(k)) do feats[#feats + 1] = t end end
    if #feats > 0 then out[#out + 1] = (L["Achievements: %s."]):format(List(feats)) end
    local words = {}
    for _, k in ipairs({ "note", "memory" }) do for _, t in ipairs(texts(k)) do words[#words + 1] = "\"" .. t .. "\"" end end
    if #words > 0 then out[#out + 1] = (L["In your words: %s."]):format(List(words, 3)) end
    if by.shot then out[#out + 1] = (L["Took %d screenshots."]):format(#by.shot) end
    return out
end

-- facts = { name, level, race, class, startLevel, years = { line, ... } }.
-- Returns lines: an opening, a heading and sentences per chapter, the years.
function CR.Biography(entries, facts)
    facts = facts or {}
    local out = {}
    if #entries == 0 then return out end
    CR.WithLevels(entries, facts.startLevel)
    local who = facts.name or L["You"]
    out[#out + 1] = (L["%s, a level %d %s %s. The record begins on %s."]):format(who, facts.level or 1,
        tostring(facts.race or ""), tostring(facts.class or ""), DateOf(entries[1].at, true))
    -- Chapters: each ten levels; without levels, each month.
    local chapters, order = {}, {}
    for _, e in ipairs(entries) do
        local id = e.band and ("b" .. e.band) or ("m" .. math.floor((DayKey(e.at) or 0) / 100))
        if not chapters[id] then
            chapters[id] = { band = e.band, list = {} }
            order[#order + 1] = id
        end
        table.insert(chapters[id].list, e)
    end
    for n, id in ipairs(order) do
        local c = chapters[id]
        local first, last = c.list[1].at, c.list[#c.list].at
        local span = DateOf(first, true) == DateOf(last, true) and DateOf(first, true)
            or (L["%s to %s"]):format(DateOf(first, true), DateOf(last, true))
        local head
        if c.band then
            head = (L["Chapter %d: levels %d to %d (%s)"]):format(n, math.max(1, c.band * 10), c.band * 10 + 9, span)
        else
            head = (L["Chapter %d: %s"]):format(n, span)
        end
        out[#out + 1] = head
        for _, l in ipairs(CR.ChapterLines(c.list)) do out[#out + 1] = "  " .. l end
    end
    if facts.years and #facts.years > 0 then
        out[#out + 1] = L["Your years in review:"]
        for _, l in ipairs(facts.years) do out[#out + 1] = "  " .. l end
    end
    return out
end

function CR:Facts()
    local race = UnitRace and P(UnitRace("player"))
    local class = UnitClass and P(UnitClass("player"))
    local facts = { name = UnitName and P(UnitName("player")) or nil, level = Level() or 1, race = race, class = class }
    local St = E.Streamer
    if St and St.On and St:On() then facts.name = nil end
    local ch = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.challenges) == "table" and AetherGuideCharDB.challenges
    facts.startLevel = ch and tonumber(ch.startLevel) or nil
    -- The year in review (AdventureStats.lua), one line a year.
    local AL, S = E.ActivityLog, E.AdventureStats
    local log = AL and AL.Peek and AL.Peek()
    if log and S then
        local years = {}
        for k in pairs(log.days) do years[math.floor(k / 10000)] = true end
        local list = {}
        for y in pairs(years) do list[#list + 1] = y end
        table.sort(list)
        facts.years = {}
        for _, y in ipairs(list) do
            local lines = S:YearLines(y)
            if lines[2] then facts.years[#facts.years + 1] = ("%d: %s"):format(y, lines[2]) end
        end
    end
    return facts
end

function CR:BiographyLines() return CR.Biography(self:Gather(), self:Facts()) end

---------------------------------------------------------------------------
-- 7075: anniversaries (pure on its input)
---------------------------------------------------------------------------
-- Which entries are worth an anniversary.
function CR.Notable(e)
    local k = e.k
    if k == "level" then return tonumber(e.lvl) and (e.lvl % 10 == 0) end
    return k == "guide" or k == "dungeon" or k == "story" or k == "feat" or k == "campaign" or k == "challenge"
        or k == "milestone" or k == "note" or k == "memory" or k == "start"
end

local function Ymd(t) local d = (date or os.date)("*t", t); return d.year, d.month, d.day end

-- entries: the chronicle (oldest first); extra: more { at, text, start = true }
-- (a character's first day...). Returns { { text, at } }, at most `max`.
function CR.Anniversaries(entries, now, extra, max)
    local out = {}
    local y, m, d = Ymd(now)
    local today = DayKey(now)
    local starts = {}
    if entries[1] then
        starts[#starts + 1] = { at = entries[1].at, text = L["your record began"] }
    end
    local function consider(e)
        local ey, em, ed = Ymd(e.at)
        if em == m and ed == d and ey < y then
            local years = y - ey
            local head = years == 1 and L["A year ago today"] or (L["%d years ago today"]):format(years)
            out[#out + 1] = { at = e.at, text = ("%s (%s): %s."):format(head, DateOf(e.at, true), e.text), years = years }
        end
    end
    for _, e in ipairs(entries) do if CR.Notable(e) then consider(e) end end
    for _, e in ipairs(extra or {}) do
        if e.start then starts[#starts + 1] = e else consider(e) end
    end
    for _, s in ipairs(starts) do
        local sy, sm, sd = Ymd(s.at)
        local days = math.floor((TimeOf({ year = y, month = m, day = d, hour = 12 }) - TimeOf({ year = sy, month = sm, day = sd, hour = 12 })) / DAY + 0.5)
        if days > 0 then
            if sm == m and sd == d then
                local years = y - sy
                out[#out + 1] = { at = s.at, years = years, text = (years == 1 and (L["A year since %s (%s)."]):format(s.text, DateOf(s.at, true))
                    or (L["%d years since %s (%s)."]):format(years, s.text, DateOf(s.at, true))) }
            else
                for _, n in ipairs(CR.ANNIVERSARY_DAYS) do
                    if days == n then out[#out + 1] = { at = s.at, days = n, text = (L["%d days since %s (%s)."]):format(n, s.text, DateOf(s.at, true)) } end
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.text < b.text end)
    if max then while #out > max do table.remove(out) end end
    return out, today
end

-- More dates from the legacy journey (Legacy.lua) and the challenges.
function CR:Extra()
    local extra = {}
    local LG = E.Legacy
    if LG and LG.Birthdays then for _, b in ipairs(LG:Birthdays()) do extra[#extra + 1] = b end end
    local ch = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.challenges
    if type(ch) == "table" and tonumber(ch.started) and ch.started > 0 then
        extra[#extra + 1] = { at = ch.started, start = true, text = L["you started your challenges"] }
    end
    return extra
end

function CR:Today(now, max)
    return (CR.Anniversaries(self:Gather(), now or Now(), self:Extra(), max))
end

-- On the first login of a day: today's anniversaries, once.
function CR:MaybeAnniversaries(now)
    if E:GetSetting("chronicleAnniversaries") == false or type(AetherGuideCharDB) ~= "table" then return false end
    now = now or Now()
    local today = DayKey(now)
    if AetherGuideCharDB.anniversaryDay == today then return false end
    local list = self:Today(now, CR.SHOW_ANNIVERSARIES)
    AetherGuideCharDB.anniversaryDay = today
    if #list == 0 then return false end
    E:Print(L["On this day in your adventure:"])
    for _, a in ipairs(list) do AetherGuide.Out("  " .. a.text) end
    return true
end

---------------------------------------------------------------------------
-- 7080: the replay, a day at a time
---------------------------------------------------------------------------
-- Entries grouped by day: { { key, at, list } }, oldest first. Pure.
function CR.Days(entries)
    local out, by = {}, {}
    for _, e in ipairs(entries) do
        local k = DayKey(e.at)
        local d = by[k]
        if not d then d = { key = k, at = e.at, list = {} }; by[k] = d; out[#out + 1] = d end
        table.insert(d.list, e)
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

-- The day to start from: a date (2026-12-01, 20261201) or a level. Pure.
function CR.FindDay(days, arg)
    arg = tostring(arg or "")
    local y, m, d = arg:match("^(%d%d%d%d)%-?(%d%d)%-?(%d%d)$")
    local level = not y and tonumber(arg:match("^level%s*(%d+)$") or arg:match("^(%d%d?)$"))
    for i, day in ipairs(days) do
        if y and day.key >= tonumber(y .. m .. d) then return i end
        if level then
            for _, e in ipairs(day.list) do if (tonumber(e.lvl) or 0) >= level then return i end end
        end
    end
    return nil
end

-- The lines for one day: its date, the adventure log's roll-up, what happened.
function CR:DayLines(i)
    local r = self.replay
    local day = r and r.days[i]
    if not day then return {} end
    local out = {}
    local lvlA, lvlB
    for _, e in ipairs(day.list) do
        if tonumber(e.lvl) then lvlA = lvlA or e.lvl; lvlB = e.lvl end
    end
    local lv = (lvlA and lvlB and lvlB > lvlA) and (" " .. (L["(level %d to %d)"]):format(lvlA, lvlB))
        or (lvlA and (" " .. (L["(level %d)"]):format(lvlA))) or ""
    out[#out + 1] = (L["Day %d of %d: %s%s"]):format(i, #r.days, DateOf(day.at, true), lv)
    local AL, S = E.ActivityLog, E.AdventureStats
    local log = AL and AL.Peek and AL.Peek()
    local roll = log and log.days[day.key]
    if roll and S then out[#out + 1] = "  " .. S.DayLine(roll) end
    for _, e in ipairs(day.list) do
        out[#out + 1] = ("    %s  %s"):format(E.Dates and E.Dates:Time(e.at) or "", e.text)
    end
    return out
end

function CR:ReplayShow()
    local r = self.replay
    if not r then return end
    for n, l in ipairs(self:DayLines(r.i)) do if n == 1 then E:Print(l) else AetherGuide.Out(l) end end
    if r.i >= #r.days then
        r.playing = false
        AetherGuide.Out("  " .. L["The end of your record, so far."])
    end
end

function CR:ReplayStart(arg)
    local days = CR.Days(self:Gather())
    if #days == 0 then E:Print(Off()); return false end
    local i = 1
    if arg and arg ~= "" then
        i = CR.FindDay(days, arg)
        if not i then E:Print(L["No day like that in your record. Try a date (2026-12-01) or a level."]); return false end
    end
    self.replay = { days = days, i = i, playing = false }
    self:ReplayShow()
    AetherGuide.Out("  " .. L["/ag chronicle replay next, back, play, stop or go (the arrow to the day's first spot)."])
    return true
end

function CR:ReplayStep(delta)
    local r = self.replay
    if not r then return self:ReplayStart() end
    local i = r.i + delta
    if i < 1 or i > #r.days then
        E:Print(delta > 0 and L["That was the last day."] or L["That was the first day."])
        r.playing = false
        return false
    end
    r.i = i
    self:ReplayShow()
    return true
end

-- Point the arrow at the day's first entry with a spot.
function CR:ReplayGo()
    local r = self.replay
    local day = r and r.days[r.i]
    local MP = E.MyPins
    for _, e in ipairs(day and day.list or {}) do
        if e.map and tonumber(e.x) and tonumber(e.y) and MP and MP:PointAt(e.map, e.x, e.y, e.text) then
            E:Print((L["The arrow points at: %s."]):format(e.text))
            return true
        end
    end
    E:Print(L["Nothing that day has a spot."])
    return false
end

E:RegisterNavigationTask("chronicleReplay", CR.REPLAY_EVERY, function() return CR.replay ~= nil and CR.replay.playing == true end, function()
    local ok, err = pcall(CR.ReplayStep, CR, 1)
    if not ok and E.ReportError then E:ReportError("chronicle replay", err) end
end)

---------------------------------------------------------------------------
-- /ag chronicle
---------------------------------------------------------------------------
local function ShowLines(head, lines)
    E:Print(head)
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

function CR.PlainText(lines)
    local out = {}
    for _, l in ipairs(lines) do out[#out + 1] = (CR.Clean(l, 2000) or "") end
    return table.concat(out, "\n")
end

local function Replay(arg)
    local word, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if word == "next" then return CR:ReplayStep(1) end
    if word == "back" then return CR:ReplayStep(-1) end
    if word == "stop" then CR.replay = nil; E:Print(L["Replay stopped."]); return end
    if word == "go" then return CR:ReplayGo() end
    if word == "play" then
        if not CR.replay and not CR:ReplayStart(rest) then return end
        CR.replay.playing = true
        E:Print((L["Playing your journey, a day every %d seconds. /ag chronicle replay stop ends it."]):format(CR.REPLAY_EVERY))
        return
    end
    return CR:ReplayStart(word ~= "" and (word .. (rest ~= "" and (" " .. rest) or "")) or nil)
end

function CR.Command(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "on" or word == "off" then
        E:SetSetting("chronicleKeep", word == "on")
        E:Print(word == "on" and L["Chronicle on: the big moments of this character are kept on this computer. /ag chronicle clear empties it."]
            or L["Chronicle off. What's kept stays until you clear it."])
        if word == "on" then CR:OnZone() end
        return
    elseif word == "clear" then
        CR:Clear()
        E:Print(L["Your chronicle was cleared. The other journals keep theirs."])
        return
    elseif word == "add" then
        local e = CR:Add("note", arg, nil, true)
        E:Print(e and (L["Written in your chronicle: %s"]):format(e.text) or L["Try: /ag chronicle add we finally beat the Deadmines."])
        return
    elseif word == "find" then
        CR:Show(CR.Filter(CR:Gather({ quests = true }), nil, arg), (L["Entries with \"%s\""]):format(arg), 1)
        return
    elseif word == "bio" or word == "biography" then
        local lines = CR:BiographyLines()
        if #lines == 0 then E:Print(Off()); return end
        if arg:lower() == "copy" and E.OpenCopyText then
            E.OpenCopyText(L["Your biography"], CR.PlainText(lines))
            return
        end
        ShowLines(L["your story so far:"], lines)
        AetherGuide.Out("  " .. L["/ag chronicle bio copy gives it as text to keep."])
        return
    elseif word == "dates" or word == "anniversaries" then
        local list = CR:Today(Now())
        if #list == 0 then E:Print(L["No anniversary today. They come from what you keep: /ag chronicle on."]); return end
        E:Print(L["On this day in your adventure:"])
        for _, a in ipairs(list) do AetherGuide.Out("  " .. a.text) end
        return
    elseif word == "replay" then
        return Replay(arg)
    elseif CR.KIND_WORDS[word] then
        CR:Show(CR.Filter(CR:Gather(), CR.KIND_WORDS[word]), (L["Your chronicle: %s"]):format(word), tonumber(arg))
        return
    elseif word ~= "" and not tonumber(word) then
        E:Print(L["Try: /ag chronicle [page], levels, zones, guides, dungeons, deaths, closecalls, finds, stories, shots, feats, notes, find <words>, add <text>, bio, dates, replay, on, off or clear."])
        return
    end
    local all = CR:Gather()
    CR:Show(all, L["Your chronicle"], tonumber(word))
    if #all > 0 and not CR:On() then AetherGuide.Out("  " .. L["/ag chronicle on keeps the big moments too, so they last."]) end
end

E:RegisterSlash("chronicle", CR.Command, L["your adventure as one journal: chronicle, biography (bio), anniversaries (dates) and replay"])

E:RegisterSettingAction({ id = "chronicleClear", section = "other", label = L["Clear the adventure chronicle"],
    tooltip = L["Empties this character's own chronicle. The adventure log and other journals keep theirs."],
    button = L["Clear"],
    shown = function() return type(AetherGuideCharDB) == "table" and AetherGuideCharDB.chronicle ~= nil end,
    run = function() CR:Clear(); E:Print(L["Your chronicle was cleared. The other journals keep theirs."]) end })

---------------------------------------------------------------------------
-- The dashboard's home, search and login
---------------------------------------------------------------------------
function CR.HomeItems()
    local items = {}
    if not CR:Anything() then
        if CR:On() then return items end
        return { { text = L["Start your chronicle"],
            tip = function() return L["Adventure chronicle"], { L["Keep the big moments of this character, told back as a journal, a biography and a replay. It stays on this computer."] } end,
            click = function() CR.Command("on") end } }
    end
    local all = CR:Gather()
    items[#items + 1] = { text = (L["Chronicle: %d entries"]):format(#all),
        tip = function()
            local lines = {}
            for _, e in ipairs((CR.Page(all, 1, 6))) do lines[#lines + 1] = CR.Line(e) end
            return L["Your chronicle"], lines
        end, click = function() CR.Command("") end }
    items[#items + 1] = { text = L["Biography"], tip = function() return L["Your biography"], { L["Your adventure told as a story, chapter by chapter."] } end,
        click = function() CR.Command("bio") end }
    items[#items + 1] = { text = L["Replay"], tip = function() return L["Replay your journey"], { L["A day at a time: what happened and how you played."] } end,
        click = function() CR.Command("replay") end }
    local ann = CR.Anniversaries(all, Now(), CR:Extra(), 1)
    if ann[1] then
        items[#items + 1] = { text = L["On this day"], tip = function() return L["On this day in your adventure"], { ann[1].text } end,
            click = function() CR.Command("dates") end }
    end
    return items
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "chronicle", order = 78, head = L["Your chronicle"], items = function() return CR.HomeItems() end })
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("chronicle", {
        search = function(query, limit)
            local out = {}
            local hits = CR.Filter(CR:Gather(), nil, query)
            for i = #hits, math.max(1, #hits - (limit or 10) + 1), -1 do
                local e = hits[i]
                out[#out + 1] = { id = e.at, title = e.text, detail = E.Dates and E.Dates:Date(e.at, true) or nil,
                    command = "/ag chronicle find " .. query, score = 0.4 }
            end
            return out
        end,
    })
end

E:RegisterCallback("ENGINE_READY", function()
    local function go() local ok, err = pcall(CR.MaybeAnniversaries, CR); if not ok and E.ReportError then E:ReportError("anniversaries", err) end end
    if C_Timer and C_Timer.After then C_Timer.After(12, go) else go() end
    if CR:On() then CR:OnZone() end
end)
