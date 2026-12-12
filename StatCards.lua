-- AetherGuide/StatCards.lua
-- 7.0 Aether Living World: personal adventure statistics cards (7076).
-- A short summary of your adventure, as plain text ready for chat or to
-- copy out. No pictures: the game can't make them. Built from what you
-- already keep: the adventure log and your records (AdventureStats.lua),
-- the survival history, the discovery journal, zone mastery, the zone
-- stories, your feats, the challenges and the legacy journey.
--   /ag card [kind]            show the card in your chat (only you see it)
--   /ag card [kind] copy       as text to copy (and one line to paste in chat)
--   /ag card [kind] party||guild   send it there (at most CARD.SEND lines)
-- kind: me (the default), week, year [year], records, survival, explorer, legacy.
-- With streamer mode on, the card leaves your name out.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CARD = {}
E.StatCards = CARD

CARD.SEND = 6        -- lines sent to party or guild chat
CARD.WIDTH = 240     -- characters a chat line may have
CARD.KINDS = { "me", "week", "year", "records", "survival", "explorer", "legacy" }

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function FT(s) return E.Pace and E.Pace.FormatTime and E.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end
local function FX(n) return E.Pace and E.Pace.FormatXP and E.Pace.FormatXP(n) or tostring(math.floor((n or 0) + 0.5)) end
local function Count(t) local n = 0; for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end; return n end
local function CDB(key) return type(AetherGuideCharDB) == "table" and AetherGuideCharDB[key] or nil end

-- Plain chat text: no colour codes, links or pipes, one line, not too long. Pure.
function CARD.Plain(text)
    if text == nil then return nil end
    text = tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|", "/")
    text = text:gsub("[%c]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    if #text > CARD.WIDTH then text = text:sub(1, CARD.WIDTH - 3) .. "..." end
    return text
end

-- A card: a title and its lines, made plain; empty lines left out. Pure.
function CARD.Make(title, lines)
    local out = {}
    for _, l in ipairs(lines or {}) do
        local t = CARD.Plain(l)
        if t then out[#out + 1] = t end
    end
    return { title = CARD.Plain(title) or "", lines = out }
end

-- The card as text: the title, then a line each. Pure.
function CARD.Text(card)
    local t = { card.title }
    for _, l in ipairs(card.lines) do t[#t + 1] = l end
    return table.concat(t, "\n")
end

-- One line for chat: the title and the first lines, with " - " between. Pure.
function CARD.OneLine(card, width)
    width = width or CARD.WIDTH
    local s = card.title
    for _, l in ipairs(card.lines) do
        if #s + 3 + #l > width then break end
        s = s .. " - " .. l
    end
    return s
end

---------------------------------------------------------------------------
-- The cards
---------------------------------------------------------------------------
local function Who()
    local St = E.Streamer
    local name = not (St and St.On and St:On()) and UnitName and P(UnitName("player")) or nil
    local level = tonumber(P(UnitLevel and UnitLevel("player"))) or 1
    local race = UnitRace and P(UnitRace("player")) or ""
    local class = UnitClass and P(UnitClass("player")) or ""
    local what = (L["level %d %s %s"]):format(level, tostring(race), tostring(class))
    return name and (name .. ", " .. what) or what
end

local function Title(kind) return (L["AetherGuide card: %s - %s"]):format(kind, Who()) end

local function AdventureSum()
    local AL, S = E.ActivityLog, E.AdventureStats
    local log = AL and AL.Peek and AL.Peek()
    if not (log and S) then return nil end
    return S.Sum(log.days), S, log
end

local function Survival()
    local SH = E.SurvivalHistory
    local s = CDB("survivalHistory")
    if not (SH and type(s) == "table" and type(s.events) == "table" and #s.events > 0) then return nil end
    return SH.Summary(s.events), SH
end

local function Stories()
    local ZS = E.ZoneStories
    if not ZS then return nil end
    local done, total = ZS:Totals()
    return total > 0 and done or nil, total
end

local function Finds()
    local log = CDB("discoveryLog")
    if type(log) ~= "table" or #log == 0 or not E.Discovery then return nil end
    return E.Discovery.Counts(log)
end

local function FeatsDone()
    local f = CDB("feats")
    local n = 0
    for _, l in ipairs({ type(f) == "table" and f.list or {}, type(f) == "table" and f.campaigns or {} }) do
        for _, x in ipairs(type(l) == "table" and l or {}) do if x.done then n = n + 1 end end
    end
    return n
end

CARD.BUILD = {}

CARD.BUILD.me = function()
    local lines = {}
    local t, S = AdventureSum()
    if t and t.play > 0 then
        lines[#lines + 1] = (L["Played %s over %d days, %s XP, %d levels."]):format(FT(t.play), t.days, FX(t.xp), t.levels)
        if t.rate then lines[#lines + 1] = (L["XP an hour: %s."]):format(FX(t.rate)) end
        local split = S.SplitLine(t)
        if split then lines[#lines + 1] = (L["Time: %s."]):format(split) end
    end
    local quests = Count(E.completedQuests)
    if quests > 0 then lines[#lines + 1] = (L["Quests handed in: %d."]):format(quests) end
    local sum = Survival()
    if sum then lines[#lines + 1] = (L["Close calls survived: %d. Deaths: %d."]):format(sum.close, sum.deaths) end
    local mastered = Count(CDB("masteredZones"))
    local sd, st = Stories()
    local bits = {}
    if mastered > 0 then bits[#bits + 1] = (L["%d zones mastered"]):format(mastered) end
    if sd then bits[#bits + 1] = (L["%d of %d stories"]):format(sd, st) end
    local counts, total = Finds()
    if counts then bits[#bits + 1] = (L["%d finds"]):format(total) end
    if #bits > 0 then lines[#lines + 1] = (L["World: %s."]):format(table.concat(bits, ", ")) end
    local feats = FeatsDone()
    if feats > 0 then lines[#lines + 1] = (L["Feats done: %d."]):format(feats) end
    local ch = CDB("challenges")
    local sf = type(ch) == "table" and ch.selfFound
    if type(sf) == "table" and not sf.broken then lines[#lines + 1] = (L["Self-found since level %d."]):format(sf.since or 1) end
    if S then
        local recs = S:Records()
        if recs[1] then lines[#lines + 1] = recs[1].text end
    end
    return Title(L["me"]), lines
end

CARD.BUILD.week = function()
    local S = E.AdventureStats
    return Title(L["this week"]), S and S:WeekLines(0) or {}
end

CARD.BUILD.year = function(arg)
    local S = E.AdventureStats
    local lines = S and S:YearLines(tonumber(arg)) or {}
    table.remove(lines, 1)
    return Title(arg and tostring(arg) or L["the year"]), lines
end

CARD.BUILD.records = function()
    local S = E.AdventureStats
    local lines = {}
    for i, r in ipairs(S and S:Records() or {}) do
        if i > 8 then break end
        lines[#lines + 1] = r.text
    end
    return Title(L["records"]), lines
end

CARD.BUILD.survival = function()
    local lines = {}
    local sum, SH = Survival()
    if sum then
        lines[#lines + 1] = (L["Close calls survived: %d. Deaths: %d."]):format(sum.close, sum.deaths)
        local c = sum.causes[1]
        if c then lines[#lines + 1] = (L["Most dangerous: %s (%d close calls, %d deaths)."]):format(SH.Cause({ by = c.name, bl = c.level, be = c.elite }), c.close, c.deaths) end
        if sum.zones[1] then lines[#lines + 1] = (L["Riskiest zone: %s (%d)."]):format(sum.zones[1].name, sum.zones[1].n) end
        if sum.survived[1] then lines[#lines + 1] = (L["Toughest fight: %s."]):format(SH.Text(sum.survived[1])) end
    end
    local ch = CDB("challenges")
    if type(ch) == "table" then
        local sf = ch.selfFound
        if type(sf) == "table" then
            lines[#lines + 1] = sf.broken and (L["Self-found from level %d to %d."]):format(sf.since or 1, sf.brokenLevel or 0)
                or (L["Self-found since level %d."]):format(sf.since or 1)
        end
        local n = tonumber(ch.deaths) or 0
        lines[#lines + 1] = n == 0 and (L["No deaths since level %d."]):format(ch.startLevel or 1)
            or (L["%d deaths since level %d."]):format(n, ch.startLevel or 1)
        local dl = Count(ch.deathless)
        if dl > 0 then lines[#lines + 1] = (L["Dungeons run with no deaths: %d"]):format(dl) end
    end
    return Title(L["survival"]), lines
end

CARD.BUILD.explorer = function()
    local lines = {}
    local counts, total = Finds()
    if counts then
        lines[#lines + 1] = (L["Finds: %d areas, %d rares, %d chests, %d secrets."]):format(counts.area, counts.rare, counts.treasure, counts.secret)
    end
    local MA = E.Mastery
    if MA and MA.All then
        local ok, all = pcall(MA.All, MA)
        if ok and #all > 0 then
            local full = 0
            for _, m in ipairs(all) do if m.share >= 1 then full = full + 1 end end
            lines[#lines + 1] = (L["Zones started: %d, mastered: %d."]):format(#all, full)
            local bits = {}
            for i = 1, math.min(3, #all) do
                bits[#bits + 1] = ("%s %d%%"):format((E.Discovery and E.Discovery.ZoneName(all[i].map)) or "?", math.floor(all[i].share * 100 + 0.5))
            end
            lines[#lines + 1] = (L["Best known: %s."]):format(table.concat(bits, ", "))
        end
    end
    local sd, st = Stories()
    if sd then lines[#lines + 1] = (L["Stories finished: %d of %d."]):format(sd, st) end
    local t = AdventureSum()
    if t and t.play > 0 then lines[#lines + 1] = (L["Time traveling: %s, %s of it on flights."]):format(FT(t.travel), FT(t.flight)) end
    return Title(L["explorer"]), lines
end

CARD.BUILD.legacy = function()
    local LG = E.Legacy
    local lines = {}
    if LG and type(AetherGuideDB) == "table" and type(AetherGuideDB.legacy) == "table" then
        lines = LG:SummaryLines()
    end
    return Title(L["legacy"]), lines
end

CARD.HOW = {
    me = L["Turn on the adventure log (/ag activity on) and the other journals for more."],
    week = L["Needs the adventure log: /ag activity on."],
    year = L["Needs the adventure log: /ag activity on."],
    records = L["Needs the adventure log: /ag activity on."],
    survival = L["Needs the survival history: /ag survival on."],
    explorer = L["Needs the discovery journal (/ag journal on) or zone mastery data."],
    legacy = L["Needs the legacy journey: /ag legacy on."],
}

function CARD:Build(kind, arg)
    local build = CARD.BUILD[kind]
    if not build then return nil end
    local ok, title, lines = pcall(build, arg)
    if not ok then
        if E.ReportError then E:ReportError("stat card", title) end
        return nil
    end
    return CARD.Make(title, lines)
end

---------------------------------------------------------------------------
-- /ag card
---------------------------------------------------------------------------
local CHANNELS = { party = "PARTY", guild = "GUILD", raid = "RAID" }

function CARD.CanSend(where)
    if where == "guild" then return IsInGuild and P(IsInGuild()) and true or false end
    local n = (GetNumGroupMembers and P(GetNumGroupMembers())) or (GetNumPartyMembers and P(GetNumPartyMembers())) or 0
    if where == "raid" then return (GetNumRaidMembers and (P(GetNumRaidMembers()) or 0) > 0) or (IsInRaid and P(IsInRaid())) and true or false end
    return (tonumber(n) or 0) > 0
end

function CARD.Command(rest)
    local words = {}
    for w in tostring(rest or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    local kind = "me"
    if words[1] and CARD.BUILD[words[1]] then kind = table.remove(words, 1) end
    local arg
    if words[1] and tonumber(words[1]) then arg = table.remove(words, 1) end
    local how = words[1]
    if how and not (how == "copy" or CHANNELS[how]) then
        E:Print(L["Try: /ag card [me, week, year, records, survival, explorer or legacy] [copy, party or guild]."])
        return
    end
    local card = CARD:Build(kind, arg)
    if not card or #card.lines == 0 then
        E:Print(L["Nothing to put on that card yet."] .. " " .. (CARD.HOW[kind] or ""))
        return
    end
    if how == "copy" then
        if E.OpenCopyText then
            E.OpenCopyText(L["Your adventure card"], CARD.Text(card) .. "\n\n" .. CARD.OneLine(card))
        else
            E:Print(CARD.OneLine(card))
        end
        return
    elseif how then
        if not CARD.CanSend(how) then E:Print(L["You're not in one: nothing was sent."]); return end
        if not SendChatMessage then return end
        SendChatMessage(card.title, CHANNELS[how])
        for i = 1, math.min(CARD.SEND - 1, #card.lines) do SendChatMessage(card.lines[i], CHANNELS[how]) end
        return
    end
    E:Print(card.title)
    for _, l in ipairs(card.lines) do AetherGuide.Out("  " .. l) end
    AetherGuide.Out("  " .. (L["Only you see this. /ag card %s copy gives it as text; /ag card %s party or guild sends it."]):format(kind, kind))
end

E:RegisterSlash("card", CARD.Command, L["a short summary of your adventure, as text for chat: me, week, year, records, survival, explorer, legacy (copy, party, guild)"])
