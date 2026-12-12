-- AetherGuide/Legacy.lua
-- 7.0 Aether Living World: legacy journey tracker (7079). Your progress on
-- every character and every playthrough, on this computer. Builds on the
-- alts summary (Alts.lua, Packs.lua's AetherGuideDB.characters), which only
-- knows each character as it is now: the legacy keeps how they got there.
--
-- Off until you turn on "Legacy journey across characters" (Other). Then,
-- for each character you log in on: when you first played them here, when
-- they reached each ten levels (and the played time, when the game told
-- it), their deaths, quests handed in, guides finished and dungeon runs.
-- A playthrough ends when you start over with the same name (the level
-- goes down) or when you say so (/ag legacy retire, for a Hardcore
-- character that died); it's kept in the past list.
--   /ag legacy                 every character and the totals
--   /ag legacy <name>          one character, level by level, and their past playthroughs
--   /ag legacy retire [why]    end this character's playthrough and start a new one
--   /ag legacy on||off||clear
-- Saved account-wide in AetherGuideDB.legacy: chars (LG.KEEP_CHARS, the
-- least recently played go first) and past (LG.KEEP_PAST, oldest first).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local LG = {}
E.Legacy = LG

LG.KEEP_CHARS = 60
LG.KEEP_PAST = 100
LG.WHY = 60

E:RegisterSetting({
    key = "legacyJourney", section = "other", default = false,
    label = L["Legacy journey across characters"],
    tooltip = L["Keep how each of your characters grew: when you first played them, when they reached each ten levels, their deaths, quests and dungeon runs, and the playthroughs you started over. On this computer only; /ag legacy clear empties it."],
    onChange = function(on) if on then LG:Seed() end end,
})

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function FT(s) return E.Pace and E.Pace.FormatTime and E.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end
local function DateOf(t) return E.Dates and E.Dates:Date(t, true) or tostring(t) end

function LG:On() return E:GetSetting("legacyJourney") == true end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
function LG.Store()
    if type(AetherGuideDB) ~= "table" then return nil end
    local s = AetherGuideDB.legacy
    if type(s) ~= "table" then s = {}; AetherGuideDB.legacy = s end
    s.chars = type(s.chars) == "table" and s.chars or {}
    s.past = type(s.past) == "table" and s.past or {}
    return s
end
local function Peek()
    local s = type(AetherGuideDB) == "table" and AetherGuideDB.legacy
    if type(s) ~= "table" then return { chars = {}, past = {} } end
    return { chars = type(s.chars) == "table" and s.chars or {}, past = type(s.past) == "table" and s.past or {} }
end

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------
function LG.New(facts, now)
    return { name = facts.name, realm = facts.realm, class = facts.class, race = facts.race, faction = facts.faction,
        first = now, last = now, level = facts.level or 1, peak = facts.level or 1, levels = {}, played = {},
        deaths = 0, quests = 0, guides = 0, runs = 0, n = 1 }
end

-- A finished playthrough, for the past list.
function LG.Archive(rec, why, now)
    return { name = rec.name, realm = rec.realm, class = rec.class, race = rec.race, first = rec.first,
        ended = now, peak = rec.peak, deaths = rec.deaths, quests = rec.quests, runs = rec.runs, n = rec.n,
        why = why, played = rec.played and rec.played[rec.peak - rec.peak % 10] or nil }
end

-- Bring a record up to date with what's true now. A level lower than the
-- record's means a new character with the same name: the old playthrough
-- is returned to keep. Returns the record (maybe new) and the archived one.
function LG.Update(rec, facts, now)
    local archived
    if rec and facts.level and rec.level and facts.level < rec.level then
        archived = LG.Archive(rec, "restart", now)
        local n = (rec.n or 1) + 1
        rec = LG.New(facts, now)
        rec.n = n
    end
    rec = rec or LG.New(facts, now)
    rec.class, rec.race, rec.faction = facts.class or rec.class, facts.race or rec.race, facts.faction or rec.faction
    rec.last = now
    if facts.level then
        rec.level = facts.level
        if facts.level > (rec.peak or 0) then rec.peak = facts.level end
        for l = 10, 60, 10 do
            if facts.levelUp and l == facts.level and not rec.levels[l] then rec.levels[l] = now end
        end
    end
    return rec, archived
end

-- Keep the newest `cap` characters by last play. Pure on the table.
function LG.TrimChars(chars, cap)
    local keys = {}
    for k, v in pairs(chars) do keys[#keys + 1] = { k = k, t = type(v) == "table" and tonumber(v.last) or 0 } end
    if #keys <= cap then return 0 end
    table.sort(keys, function(a, b) if a.t ~= b.t then return a.t < b.t end return tostring(a.k) < tostring(b.k) end)
    for i = 1, #keys - cap do chars[keys[i].k] = nil end
    return #keys - cap
end

function LG.PushPast(past, entry)
    past[#past + 1] = entry
    while #past > LG.KEEP_PAST do table.remove(past, 1) end
end

-- Totals over every character and past playthrough. Pure.
function LG.Totals(chars, past)
    local t = { chars = 0, past = #past, levels = 0, deaths = 0, quests = 0, guides = 0, runs = 0, at60 = 0 }
    local fastest
    for key, r in pairs(chars) do
        t.chars = t.chars + 1
        t.levels = t.levels + (r.peak or r.level or 0)
        t.deaths, t.quests = t.deaths + (r.deaths or 0), t.quests + (r.quests or 0)
        t.guides, t.runs = t.guides + (r.guides or 0), t.runs + (r.runs or 0)
        if (r.peak or 0) >= 60 then t.at60 = t.at60 + 1 end
        local p = r.played and tonumber(r.played[60])
        if p and (not fastest or p < fastest.sec) then fastest = { name = r.name or key, sec = p } end
    end
    for _, r in ipairs(past) do
        t.levels = t.levels + (r.peak or 0)
        t.deaths, t.quests, t.runs = t.deaths + (r.deaths or 0), t.quests + (r.quests or 0), t.runs + (r.runs or 0)
    end
    t.fastest = fastest
    return t
end

---------------------------------------------------------------------------
-- Live
---------------------------------------------------------------------------
function LG.Facts()
    local K = E.Packs and E.Packs.CharacterKey
    local key, name, realm
    if K then key, name, realm = K() end
    return key, { name = P(name), realm = P(realm), class = UnitClass and P(select(2, UnitClass("player"))) or nil,
        race = UnitRace and P(UnitRace("player")) or nil, faction = UnitFactionGroup and P(UnitFactionGroup("player")) or nil,
        level = tonumber(P(UnitLevel and UnitLevel("player"))) }
end

function LG:Touch(levelUp, level)
    if not self:On() then return nil end
    local s = LG.Store()
    local key, facts = LG.Facts()
    if not (s and key) then return nil end
    if level then facts.level = level end
    facts.levelUp = levelUp
    local rec, archived = LG.Update(s.chars[key], facts, Now())
    s.chars[key] = rec
    if archived then
        LG.PushPast(s.past, archived)
        E:Print((L["Legacy: a new playthrough of %s begins (number %d). The last one is kept: /ag legacy %s."]):format(tostring(rec.name), rec.n, tostring(rec.name)))
    end
    LG.TrimChars(s.chars, LG.KEEP_CHARS)
    return rec
end

function LG:Bump(field)
    local rec = self:Touch()
    if rec then rec[field] = (rec[field] or 0) + 1 end
end

-- When the legacy is turned on: the characters the alts summary already
-- knows, and this character's level times from the challenges.
function LG:Seed()
    local s = LG.Store()
    if not s then return end
    local now = Now()
    for key, c in pairs(type(AetherGuideDB.characters) == "table" and AetherGuideDB.characters or {}) do
        if type(c) == "table" and not s.chars[key] then
            local rec = LG.New({ name = c.name, realm = c.realm, class = c.class, faction = c.faction, level = tonumber(c.level) }, nil)
            rec.last = tonumber(c.updated) or now
            s.chars[key] = rec
        end
    end
    local rec = self:Touch()
    local ch = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.challenges
    if rec and type(ch) == "table" then
        if tonumber(ch.started) and (not rec.first or ch.started < rec.first) then rec.first = ch.started end
        for l, sec in pairs(type(ch.played) == "table" and ch.played or {}) do
            if tonumber(l) and tonumber(sec) then rec.played[tonumber(l)] = rec.played[tonumber(l)] or tonumber(sec) end
        end
    end
    LG.TrimChars(s.chars, LG.KEEP_CHARS)
end

function LG:Retire(why)
    local s = LG.Store()
    local key = E.Packs and E.Packs.CharacterKey and E.Packs.CharacterKey()
    local rec = s and key and s.chars[key]
    if not rec then return nil end
    why = tostring(why or ""):gsub("[%c|]", " "):match("^%s*(.-)%s*$")
    LG.PushPast(s.past, LG.Archive(rec, why ~= "" and why:sub(1, LG.WHY) or "retired", Now()))
    local _, facts = LG.Facts()
    local fresh = LG.New(facts, Now())
    fresh.n = (rec.n or 1) + 1
    s.chars[key] = fresh
    return rec, fresh
end

-- Each character's first day, for the anniversaries (Chronicle.lua).
function LG:Birthdays()
    local out = {}
    for _, r in pairs(Peek().chars) do
        if tonumber(r.first) then out[#out + 1] = { at = r.first, start = true, text = (L["you first played %s"]):format(tostring(r.name)) } end
    end
    return out
end

local function On(fn) return function(...) if LG:On() then local ok, err = pcall(fn, ...); if not ok and E.ReportError then E:ReportError("legacy", err) end end end end
E:OnGameEvent("PLAYER_LEVEL_UP", "Legacy", On(function(_, level) LG:Touch(true, tonumber(P(level))) end))
E:OnGameEvent("PLAYER_DEAD", "Legacy", On(function() LG:Bump("deaths") end))
E:OnGameEvent("QUEST_TURNED_IN", "Legacy", On(function() LG:Bump("quests") end))
E:OnGameEvent("TIME_PLAYED_MSG", "Legacy", On(function(_, total)
    total = tonumber(P(total))
    local rec = LG:Touch()
    if not (rec and total) then return end
    rec.playedTotal = total
    local l = rec.level - rec.level % 10
    if l >= 10 and rec.levels[l] and not rec.played[l] and Now() - rec.levels[l] < 600 then rec.played[l] = total end
end))
E:RegisterCallback("GUIDE_COMPLETED", On(function() LG:Bump("guides") end))
E:RegisterCallback("DUNGEON_RUN_FINISHED", On(function() LG:Bump("runs") end))
E:RegisterCallback("ENGINE_READY", On(function() LG:Touch() end))

---------------------------------------------------------------------------
-- Lines
---------------------------------------------------------------------------
local function ClassName(class)
    if type(class) ~= "string" then return "" end
    local names = LOCALIZED_CLASS_NAMES_MALE
    if type(names) == "table" and names[class] then return names[class] end
    return class:sub(1, 1) .. class:sub(2):lower()
end

function LG.CharLine(r)
    local bits = { (L["%s, level %d %s"]):format(tostring(r.name), r.level or 0, ClassName(r.class)) }
    if r.realm then bits[1] = bits[1] .. " (" .. r.realm .. ")" end
    if r.first then bits[#bits + 1] = (L["since %s"]):format(DateOf(r.first)) end
    if (r.n or 1) > 1 then bits[#bits + 1] = (L["playthrough %d"]):format(r.n) end
    local stats = {}
    if (r.deaths or 0) > 0 then stats[#stats + 1] = (L["%d deaths"]):format(r.deaths) end
    if (r.quests or 0) > 0 then stats[#stats + 1] = (L["%d quests"]):format(r.quests) end
    if (r.runs or 0) > 0 then stats[#stats + 1] = (L["%d dungeon runs"]):format(r.runs) end
    if #stats > 0 then bits[#bits + 1] = table.concat(stats, ", ") end
    return table.concat(bits, " - ")
end

function LG.PastLine(r)
    local span = r.first and (L["%s to %s"]):format(DateOf(r.first), DateOf(r.ended)) or DateOf(r.ended)
    local why = r.why == "restart" and L["started over"] or tostring(r.why or "")
    return (L["%s: level %d %s, %s (%s)"]):format(tostring(r.name), r.peak or 0, ClassName(r.class), span, why)
end

function LG:SummaryLines()
    local d = Peek()
    local t = LG.Totals(d.chars, d.past)
    local out = { (L["%d characters, %d past playthroughs, %d levels in all."]):format(t.chars, t.past, t.levels) }
    out[#out + 1] = (L["Since the legacy began: %d deaths, %d quests, %d guides finished, %d dungeon runs."]):format(t.deaths, t.quests, t.guides, t.runs)
    if t.at60 > 0 then out[#out + 1] = (L["Level 60: %d characters."]):format(t.at60) end
    if t.fastest then out[#out + 1] = (L["Fastest to 60: %s, %s played."]):format(t.fastest.name, FT(t.fastest.sec)) end
    return out, t
end

function LG:Find(name)
    name = tostring(name or ""):lower()
    local d = Peek()
    for key, r in pairs(d.chars) do
        if tostring(r.name):lower() == name or key:lower() == name then return r, key end
    end
    return nil
end

function LG:DetailLines(name)
    local d = Peek()
    local r = self:Find(name)
    local out = {}
    if r then
        out[#out + 1] = LG.CharLine(r)
        for l = 10, 60, 10 do
            local at = r.levels and r.levels[l]
            if at then
                local played = r.played and r.played[l]
                out[#out + 1] = "  " .. (L["Level %d: %s"]):format(l, DateOf(at)) .. (played and (" (" .. (L["%s played"]):format(FT(played)) .. ")") or "")
            end
        end
    end
    local want = tostring(name or ""):lower()
    local past = {}
    for i = #d.past, 1, -1 do if tostring(d.past[i].name):lower() == want then past[#past + 1] = d.past[i] end end
    if #past > 0 then
        out[#out + 1] = L["Past playthroughs:"]
        for _, p in ipairs(past) do out[#out + 1] = "  " .. LG.PastLine(p) end
    end
    return out
end

E:RegisterSlash("legacy", function(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    local lw = (word or ""):lower()
    if lw == "on" or lw == "off" then
        E:SetSetting("legacyJourney", lw == "on")
        E:Print(lw == "on" and L["Legacy journey on: how each character grows is kept on this computer."]
            or L["Legacy journey off. What's kept stays until you clear it."])
        return
    elseif lw == "clear" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.legacy = nil end
        E:Print(L["Your legacy journey was cleared."])
        return
    elseif lw == "retire" then
        if not LG:On() then E:Print(L["The legacy journey is off. /ag legacy on starts it."]); return end
        local old, fresh = LG:Retire(arg)
        if not old then E:Print(L["This character isn't in your legacy yet."]); return end
        E:Print((L["Playthrough %d of %s is kept in your legacy. Playthrough %d starts now."]):format(old.n or 1, tostring(old.name), fresh.n))
        return
    end
    local d = Peek()
    if not next(d.chars) and #d.past == 0 then
        E:Print(LG:On() and L["Nothing kept yet. Log in on your characters and play a while."]
            or L["The legacy journey is off. /ag legacy on keeps how each of your characters grows."])
        return
    end
    if word ~= "" then
        local lines = LG:DetailLines(rest:match("^%s*(.-)%s*$"))
        if #lines == 0 then E:Print(L["No character by that name in your legacy."]); return end
        E:Print(L["Your legacy:"])
        for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
        return
    end
    E:Print(L["Your legacy:"])
    for _, l in ipairs((LG:SummaryLines())) do AetherGuide.Out("  " .. l) end
    local list = {}
    for _, r in pairs(d.chars) do list[#list + 1] = r end
    table.sort(list, function(a, b) return (a.last or 0) > (b.last or 0) end)
    for i = 1, math.min(12, #list) do AetherGuide.Out("  " .. LG.CharLine(list[i])) end
    AetherGuide.Out("  " .. L["/ag legacy <name> for one character, level by level; /ag alts for where they are now."])
end, L["every character and playthrough: when they reached each ten levels, deaths, quests and runs (/ag legacy on)"])

E:RegisterSettingAction({ id = "legacyClear", section = "other", label = L["Clear the legacy journey"],
    tooltip = L["Forgets the legacy of every character on this computer."],
    button = L["Clear"],
    shown = function() return type(AetherGuideDB) == "table" and AetherGuideDB.legacy ~= nil end,
    run = function() AetherGuideDB.legacy = nil; E:Print(L["Your legacy journey was cleared."]) end })
