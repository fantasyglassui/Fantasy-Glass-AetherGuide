-- AetherGuide/WorldEventIntel.lua
-- 7.0 world event intelligence (7023): what each world event asks of you
-- and what it gives. Builds on the event countdowns (EventCountdown.lua:
-- dates only from the game's calendar) and the World events pack's guides:
-- each guide's quests, the lowest level its quests ask for, the dungeons it
-- goes into, the zones it visits, how many of its quests you've done and
-- the rewards the guide names. Reward items from the quest reward index are
-- shown as candidates, never as sure drops.
--   /ag events               the calendar (EventCountdown.lua)
--   /ag events guides        every event with a guide, on now or not
--   /ag events about <name>  one event in full (or its number in the list)
--   /ag events go <name>     load its guide and start it
-- Events on now with quests you can do are offered to the Adventure
-- Director (opportunity source "worldEvents"); events can be looked up in
-- universal search (knowledge kind "worldevent").
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local WE = {}
E.WorldEventIntel = WE

WE.KEEP = 60 -- seconds the calendar read is kept for the opportunity list

local function WI() return E.World end
local function EC() return E.EventCountdown end

---------------------------------------------------------------------------
-- The event guides
---------------------------------------------------------------------------
local function AllGuides()
    local t = {}
    for id, g in pairs(E.GetUnloadedGuides and E:GetUnloadedGuides() or {}) do t[id] = g end
    for id, g in pairs(E:GetAllGuides() or {}) do t[id] = g end
    return t
end

-- One entry per event for your side: { id, title, guide, speedId }. The
-- main guide is kept; a speed route is noted beside it. Pure on guides.
function WE.Events(guides, faction)
    local byTitle, out = {}, {}
    for id, g in pairs(guides or {}) do
        if g.category == "World events" and (g.faction == nil or g.faction == "Both" or g.faction == faction) then
            local title = tostring(g.eventTitle or g.title or id):gsub(":%s*speed route$", "")
            local speed = tostring(id):match("_speed$") ~= nil
            local e = byTitle[title]
            if not e then e = { title = title }; byTitle[title] = e; out[#out + 1] = e end
            if speed then e.speedId = id else e.id, e.guide = id, g end
        end
    end
    local kept = {}
    for _, e in ipairs(out) do if e.id then kept[#kept + 1] = e end end
    table.sort(kept, function(a, b) return a.title < b.title end)
    return kept
end

-- The opening note of an event guide: "Lunar Festival: Honor the elders..."
-- gives "Honor the elders...". Pure.
function WE.Intro(guide)
    local s = type(guide) == "table" and type(guide.steps) == "table" and guide.steps[1]
    local note = s and s.note
    if type(note) ~= "string" then return nil end
    local body = note:match("^[^:]+:%s*(.+)$") or note
    return body
end

-- What a guide's steps say: { quests = { ids }, minLevel, maxLevel (of the
-- quests' own levels), dungeons = { names }, zones = { maps, most steps
-- first }, items = n (steps that need an item), done, open (at your level,
-- not done), rewards (the guide's own list) }. isDone(q) says what's done. Pure.
function WE.Facts(guide, level, isDone)
    local f = { quests = {}, dungeons = {}, zones = {}, items = 0, done = 0, open = 0, rewards = {} }
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return f end
    local seenQ, seenD, zoneCount = {}, {}, {}
    local qLevel = {}
    for _, s in ipairs(guide.steps) do
        local q = tonumber(s.questId)
        if q and s.action == "ACCEPT" and not seenQ[q] then
            seenQ[q] = true
            f.quests[#f.quests + 1] = q
            qLevel[q] = tonumber(s.minLevel) or tonumber(guide.minLevel) or 1
            if s.item then f.items = f.items + 1 end
        end
        if type(s.dungeon) == "string" and not seenD[s.dungeon] then seenD[s.dungeon] = true; f.dungeons[#f.dungeons + 1] = s.dungeon end
        local m = tonumber(s.zoneMapId)
        if m then zoneCount[m] = (zoneCount[m] or 0) + 1 end
    end
    for _, q in ipairs(f.quests) do
        local lv = qLevel[q]
        if not f.minLevel or lv < f.minLevel then f.minLevel = lv end
        if not f.maxLevel or lv > f.maxLevel then f.maxLevel = lv end
        if isDone and isDone(q) then f.done = f.done + 1
        elseif lv <= (level or 60) then f.open = f.open + 1 end
    end
    for m, n in pairs(zoneCount) do f.zones[#f.zones + 1] = { map = m, n = n } end
    table.sort(f.zones, function(a, b) if a.n ~= b.n then return a.n > b.n end; return a.map < b.map end)
    table.sort(f.dungeons)
    for _, r in ipairs(type(guide.rewards) == "table" and guide.rewards or {}) do
        f.rewards[#f.rewards + 1] = type(r) == "table" and (r.name or ("item " .. tostring(r.id))) or tostring(r)
    end
    return f
end

-- Reward candidates from the quest reward index: n items over the quests.
function WE.Candidates(quests)
    local idx = E.GuideRewardIndex
    if not idx and E.ReferenceWorld and not (InCombatLockdown and InCombatLockdown()) then
        E.ReferenceWorld:Load("AetherGuide_Rewards")
        idx = E.GuideRewardIndex
    end
    local seen, n = {}, 0
    for _, q in ipairs(quests or {}) do
        for _, id in ipairs(idx and idx[q] or {}) do
            if not seen[id] then seen[id] = true; n = n + 1 end
        end
    end
    return n
end

---------------------------------------------------------------------------
-- The calendar
---------------------------------------------------------------------------
local function Now()
    if C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and EC() then
        local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
        local s = ok and EC().Stamp(t)
        if s then return s end
    end
    return (time and time()) or 0
end

-- { [normalised title] = upcoming entry } from the calendar, kept a minute.
function WE:Calendar()
    local now = (GetTime and GetTime()) or 0
    if self.cal and now - self.cal.at < WE.KEEP then return self.cal.by end
    local by = {}
    local C = EC()
    if C then
        for _, e in ipairs(C.Upcoming(C.Read(), Now())) do by[WE.Norm(e.title)] = e end
    end
    self.cal = { at = now, by = by }
    return by
end

function WE.Norm(s) return (tostring(s or ""):lower():gsub("^the ", ""):gsub("[^%w]", "")) end

-- The calendar entry for an event title, matching loosely like EventCountdown.
function WE.CalendarFor(title, by)
    local want = WE.Norm(title)
    if by[want] then return by[want] end
    for key, e in pairs(by or {}) do
        if key ~= "" and (key:find(want, 1, true) or want:find(key, 1, true)) then return e end
    end
end

function WE.StatusText(cal)
    local C = EC()
    if not cal then return L["not on the calendar for the next few months"] end
    if cal.on then return (L["on now, %s left"]):format(C.Duration(cal.secs)) end
    return (L["starts in %s"]):format(C.Duration(cal.secs))
end

---------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------
local function Faction() return WI().Side() end

function WE:List()
    return WE.Events(AllGuides(), Faction())
end

function WE:Find(text)
    local list = self:List()
    local n = tonumber(text)
    if n then return (self.last or list)[n] end
    local best, bs
    for _, e in ipairs(list) do
        local s = WI().Match(e.title, text)
        if s and (not bs or s > bs) then best, bs = e, s end
    end
    return best
end

-- The full guide of an event (loading its pack when it isn't yet).
function WE:Guide(e, load)
    local g = E:GetGuide(e.id)
    if not g and load and E.EnsureGuideLoaded and not (InCombatLockdown and InCombatLockdown()) then
        E:EnsureGuideLoaded(e.id)
        g = E:GetGuide(e.id)
    end
    return g or e.guide
end

function WE:Card(e, load)
    local g = self:Guide(e, load)
    local level = WI().Level()
    local f = WE.Facts(g, level, function(q) return E:IsQuestDone(q) end)
    local cal = WE.CalendarFor(e.title, self:Calendar())
    local lines = { (L["%s: %s."]):format(e.title, WE.StatusText(cal)) }
    local intro = WE.Intro(g)
    if intro then lines[#lines + 1] = intro end
    if #f.quests == 0 then
        lines[#lines + 1] = g and g.unloaded and L["Its guide isn't loaded yet: /ag events go loads it."] or L["No quests listed for it."]
        return lines, f, cal
    end
    local req = (L["Needs: level %d for its first quests"]):format(f.minLevel or 1)
    if f.maxLevel and f.maxLevel > (f.minLevel or 1) then req = req .. (L[", level %d for all of them"]):format(f.maxLevel) end
    if #f.dungeons > 0 then req = req .. (L["; some are inside %s"]):format(table.concat(f.dungeons, ", ")) end
    if f.items > 0 then req = req .. (L["; %d start from an item you loot"]):format(f.items) end
    lines[#lines + 1] = req .. "."
    lines[#lines + 1] = (L["Quests: %d, you've done %d, %d open at your level."]):format(#f.quests, f.done, f.open)
    if #f.zones > 0 then
        local names = {}
        for i = 1, math.min(5, #f.zones) do names[i] = WI().ZoneName(f.zones[i].map) end
        if #f.zones > 5 then names[#names + 1] = (L["%d more"]):format(#f.zones - 5) end
        lines[#lines + 1] = (L["Where: %s."]):format(table.concat(names, ", "))
    end
    if #f.rewards > 0 then
        local shown = {}
        for i = 1, math.min(6, #f.rewards) do shown[i] = f.rewards[i] end
        lines[#lines + 1] = (L["Rewards the guide names: %s."]):format(table.concat(shown, ", "))
    end
    local cands = WE.Candidates(f.quests)
    if cands > 0 then lines[#lines + 1] = (L["%d reward items listed for its quests (candidates from the reference data, not checked)."]):format(cands) end
    if e.speedId then lines[#lines + 1] = L["A speed route is in the guide list too."] end
    return lines, f, cal
end

---------------------------------------------------------------------------
-- /ag events: more words
---------------------------------------------------------------------------
function WE:ShowGuides()
    local list = self:List()
    if #list == 0 then E:Print(L["No world event guides. They come with the World events pack."]); return end
    self.last = list
    local by = self:Calendar()
    E:Print(L["World events with a guide (/ag events about <n> for one):"])
    for i, e in ipairs(list) do
        AetherGuide.Out(("  %d. %s - %s"):format(i, e.title, WE.StatusText(WE.CalendarFor(e.title, by))))
    end
end

function WE:Command(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = word:lower()
    if word == "guides" or word == "list" then self:ShowGuides(); return true end
    if word == "about" or word == "go" then
        if arg == "" then E:Print(L["Name an event: /ag events about <name>."]); return true end
        local e = self:Find(arg)
        if not e then E:Print(L["No world event guide by that name. /ag events guides lists them."]); return true end
        if word == "go" then
            if E.EnsureGuideLoaded then E:EnsureGuideLoaded(e.id) end
            if E:GetGuide(e.id) and E.SelectGuide then
                E:SelectGuide(e.id)
                E:Print((L["Started the %s guide."]):format(e.title))
            else
                E:Print(L["That guide couldn't be loaded here."])
            end
            return true
        end
        local lines = self:Card(e, true)
        E:Print(lines[1])
        for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
        AetherGuide.Out("  " .. (L["/ag events go %s starts its guide."]):format(e.title))
        return true
    end
    return false
end

local base = E.slashCommands and E.slashCommands.events
if base then
    local fn = base.fn
    base.fn = function(rest, ...)
        if WE:Command(rest) then return end
        return fn(rest, ...)
    end
    base.help = L["world events: what's on and next (/ag events guides; about <name> for needs and rewards)"]
end

---------------------------------------------------------------------------
-- The Adventure Director and universal search
---------------------------------------------------------------------------
E:RegisterOpportunitySource("worldEvents", function(ctx)
    local out = {}
    local by = WE:Calendar()
    local level = tonumber(ctx and ctx.level) or WI().Level()
    for _, e in ipairs(WE:List()) do
        local cal = WE.CalendarFor(e.title, by)
        local g = E:GetGuide(e.id) or e.guide
        if cal and cal.on and g then
            local f = WE.Facts(g, level, function(q) return E:IsQuestDone(q) end)
            if f.open > 0 or #f.quests == 0 then
                local left = cal.secs or 0
                out[#out + 1] = { id = "event:" .. e.id, kind = "event",
                    title = #f.quests == 0 and e.title or (f.open == 1 and (L["%s: 1 quest open"]):format(e.title)
                        or (L["%s: %d quests open"]):format(e.title, f.open)),
                    why = (L["On now, %s left; it comes back once a year or less."]):format(EC().Duration(left)),
                    minutes = math.max(10, math.min(120, f.open * 4)), difficulty = (#f.dungeons > 0) and 2 or 1,
                    reward = 0.6, relevance = left < 2 * 86400 and 0.9 or 0.6,
                    verified = false, command = "/ag events about " .. e.title }
            end
        end
    end
    return out
end)

E:RegisterKnowledgeProvider("worldevent", {
    search = function(query, limit)
        local out = {}
        for _, e in ipairs(WE:List()) do
            local s = WI().Match(e.title, query)
            if s then out[#out + 1] = { kind = "worldevent", id = e.id, title = e.title, score = s,
                detail = L["World event"], command = "/ag events about " .. e.title } end
        end
        return out
    end,
    inspect = function(id)
        for _, e in ipairs(WE:List()) do if e.id == id then return (WE:Card(e, false)) end end
    end,
})
