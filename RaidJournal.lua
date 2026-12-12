-- AetherGuide/RaidJournal.lua
-- 7.0 phase 06, raid progression journal (7058). For each raid walkthrough
-- of the Endgame pack: the documented requirements (its attunement guides,
-- the guide's own notes on what you need, raid supplies for your role, the
-- raid readiness score), each encounter you've killed (first kill, how many
-- times, down this lockout) and your lockout.
--   /ag raidjournal [raid]       the journal (all raids, or one)
--   /ag raidjournal on|off       note raid boss kills (off until you turn it on)
--   /ag raidjournal clear        forget the noted kills
-- Kills are noted only with "Raid progression journal" on, per character,
-- at most RAIDS raids and BOSSES bosses each (the raid touched longest ago
-- goes first).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = E.DungeonData
if not DD then return end

local RJ = {}
E.RaidJournal = RJ
E.ActivityPages = E.ActivityPages or {}

RJ.RAIDS = 20
RJ.BOSSES = 40
RJ.SAME_KILL = 10 * 60   -- seconds: one kill seen twice (encounter and walkthrough) counts once

E:RegisterSetting({
    key = "raidJournal", section = "party", default = false,
    label = L["Raid progression journal"],
    tooltip = L["Note the raid bosses you kill (first kill and how many times), kept for this character. Off until you turn it on; /ag raidjournal clear forgets them."],
})

local function On() return E:GetSetting("raidJournal") == true end
RJ.On = On
local function Now() return (time and time()) or 0 end
local function Name(g) return g and (g.dungeon or g.title) or "?" end
local function Lower(s) return type(s) == "string" and s:lower() or "" end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Say(text) DD.Say(text) end
local function Mark(ok) return ok and E:ThemeText("|cff66ff99[x]|r ") or "[ ] " end
local function IsRaid(g)
    return type(g) == "table" and (g.purpose == "raid_walkthrough" or (tonumber(g.raidSize) or 0) > 5)
end
RJ.IsRaid = IsRaid

local function Store()
    local db = AetherGuideCharDB
    if not db then return {} end
    if type(db.raidKillLog) ~= "table" then db.raidKillLog = {} end
    return db.raidKillLog
end
RJ.Store = Store

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------
-- Note a kill: store[raid] = { iid, at, bosses = { [boss] = { first, last, n } } }.
-- Returns true when it counted. Capped: oldest raid out, a full raid takes no new boss.
function RJ.Record(store, raid, iid, boss, now)
    if type(raid) ~= "string" or raid == "" or type(boss) ~= "string" or boss == "" then return false end
    local r = store[raid]
    if not r then
        local n, oldest, oldestAt = 0, nil, nil
        for k, v in pairs(store) do
            n = n + 1
            if not oldestAt or (v.at or 0) < oldestAt then oldest, oldestAt = k, v.at or 0 end
        end
        if n >= RJ.RAIDS and oldest then store[oldest] = nil end
        r = { iid = iid, bosses = {}, at = now }
        store[raid] = r
    end
    r.iid = r.iid or iid
    local b = r.bosses[boss]
    if not b then
        local n = 0
        for _ in pairs(r.bosses) do n = n + 1 end
        if n >= RJ.BOSSES then return false end
        b = { first = now, last = 0, n = 0 }
        r.bosses[boss] = b
    end
    if b.n > 0 and now - (b.last or 0) < RJ.SAME_KILL then return false end
    b.n, b.last, r.at = b.n + 1, now, now
    return true
end

-- A raid's entry by its name, either way round ("Onyxia's Lair" / "onyxia's lair"). Pure.
function RJ.Entry(store, name)
    if store[name] then return store[name] end
    local want = Lower(name)
    for k, v in pairs(store) do if Lower(k) == want then return v end end
end

-- The journal lines. Pure on j:
-- { name, attune = { { title, done } }, needs = { text }, supplies = { got, total },
--   score, bosses = { { name, kill = { first, n } or nil, down } }, lockout = seconds|false|nil, on }.
function RJ.Lines(j, when, fmt)
    local out = {}
    out[#out + 1] = L["Documented requirements"]
    local any = false
    for _, a in ipairs(j.attune or {}) do any = true; out[#out + 1] = "  " .. Mark(a.done) .. a.title end
    for _, n in ipairs(j.needs or {}) do any = true; out[#out + 1] = "  " .. n end
    if j.supplies and j.supplies.total > 0 then
        any = true
        out[#out + 1] = "  " .. Mark(j.supplies.got == j.supplies.total)
            .. (L["Raid supplies for your role: %d of %d (/ag consumables)"]):format(j.supplies.got, j.supplies.total)
    end
    if j.score then any = true; out[#out + 1] = "  " .. (L["Raid readiness: %d out of 100 (/ag ready)"]):format(j.score) end
    if not any then out[#out + 1] = "  " .. L["None listed for this raid."] end
    local killed = 0
    for _, b in ipairs(j.bosses or {}) do if b.kill then killed = killed + 1 end end
    out[#out + 1] = (L["Encounters: %d of %d killed at least once"]):format(killed, #(j.bosses or {}))
    for _, b in ipairs(j.bosses or {}) do
        local text
        if b.kill then
            text = (L["%s: first killed %s, %d kills"]):format(b.name, when(b.kill.first), b.kill.n)
        else
            text = (L["%s: not killed yet"]):format(b.name)
        end
        if b.down then text = text .. " " .. L["(down this lockout)"] end
        out[#out + 1] = "  " .. Mark(b.kill ~= nil) .. text
    end
    if j.lockout then out[#out + 1] = (L["Lockout: resets in %s."]):format(fmt(j.lockout))
    elseif j.lockout == false then out[#out + 1] = L["Not saved to this raid now."] end
    if not j.on then out[#out + 1] = L["Kills are noted only with the raid journal on (/ag raidjournal on)."] end
    return out
end

-- The guide's own notes on what you need to get in: tips naming an
-- attunement, a key or something you need. Pure.
local NEED_WORDS = { "attune", "need", "key", "quest chain" }
function RJ.Needs(g)
    local out = {}
    for _, t in ipairs(type(g) == "table" and g.tips or {}) do
        local text = type(t) == "table" and t.text or t
        if type(text) == "string" then
            local lt = text:lower()
            for _, w in ipairs(NEED_WORDS) do
                if lt:find(w, 1, true) then out[#out + 1] = text; break end
            end
        end
    end
    return out
end

-- Attunement guides for a raid: those whose title names it. Pure on the list.
function RJ.AttunementsFor(list, raid, finished)
    local out, want = {}, Lower(raid):gsub("^the ", "")
    for _, g in ipairs(list or {}) do
        local t = Lower(g.title)
        if want ~= "" and t:find(want, 1, true) then
            out[#out + 1] = { title = g.title, done = finished and finished(g) or false }
        end
    end
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function When(at)
    local RH = E.RunHistory
    if RH and RH.When then return RH.When(at) end
    return tostring(at)
end
local function Format(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return tostring(math.floor((tonumber(s) or 0) / 60)) .. "m"
end

function RJ:Raids()
    if E.LoadEndgame then pcall(E.LoadEndgame, E) end
    local out = {}
    for iid, g in pairs(DD:Walkthroughs()) do if IsRaid(g) then out[#out + 1] = g end end
    table.sort(out, function(a, b) return Name(a) < Name(b) end)
    return out
end

local function Lockout(name)
    local P = E.Planner
    if not (P and P.Lockouts) then return nil end
    local ok, list = pcall(P.Lockouts, P)
    if not ok then return nil end
    for _, l in ipairs(list or {}) do
        if Lower(E.Plain(l.name)) == Lower(name) then return tonumber(l.reset) end
    end
    return false
end

local scoreCache = { at = -100 }
local function Score()
    local RR = E.RaidReady
    if not (RR and RR.Check) then return nil end
    local t = (GetTime and GetTime()) or 0
    if t - scoreCache.at < 10 then return scoreCache.score end
    local ok, s = pcall(RR.Check, RR)
    scoreCache.at, scoreCache.score = t, ok and s or nil
    return scoreCache.score
end

function RJ:Journal(g)
    local name = Name(g)
    local j = { name = name, on = On(), bosses = {}, needs = RJ.Needs(g) }
    local RR = E.RaidReady
    if RR and RR.EndgameGuides then
        local ok, eg = pcall(RR.EndgameGuides, RR)
        if ok and eg then j.attune = RJ.AttunementsFor(eg.attune, name, function(x) return RR:Finished(x) end) end
    end
    local DP = E.DungeonPrep
    if DP then
        local ok, f = pcall(DP.Facts, DP, g)
        local rows = ok and f.consumables[DD:Role()]
        if rows and #rows > 0 then
            local got = 0
            for _, r in ipairs(rows) do if (r.have or 0) >= (r.n or 1) then got = got + 1 end end
            j.supplies = { got = got, total = #rows }
        end
    end
    j.score = Score()
    local entry = RJ.Entry(Store(), name)
    local WT = E.Walkthrough
    for i, b in ipairs(g.bosses or {}) do
        local kill = entry and entry.bosses[b.name or ""]
        j.bosses[#j.bosses + 1] = { name = b.name or "?", kill = kill, down = WT and WT:IsKilled(g, i) or false }
    end
    j.lockout = Lockout(name)
    return j
end

function RJ:LinesFor(g) return RJ.Lines(self:Journal(g), When, Format) end

-- Noting kills.
local function InRaid()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    return inside and kind == "raid"
end

function RJ:Note(raid, iid, boss)
    if not On() then return false end
    return RJ.Record(Store(), raid, iid, boss, Now())
end

E:RegisterCallback("WALKTHROUGH_BOSS_DOWN", function(guide, index)
    if not On() or not (IsRaid(guide) or InRaid()) then return end
    local b = type(guide) == "table" and guide.bosses and guide.bosses[index]
    if b and b.name then RJ:Note(Name(guide), tonumber(guide.instanceId), b.name) end
end)

-- A raid boss with no walkthrough (or none loaded): the encounter's name.
E:OnGameEvent("ENCOUNTER_END", "RaidJournal", function(_, _, encounterName, _, _, success)
    if not On() or E.Plain(success) ~= 1 or not InRaid() then return end
    local name = E.Plain(encounterName)
    if type(name) ~= "string" then return end
    local WT = E.Walkthrough
    local inside, iid, map = false, nil, nil
    if WT and WT.CurrentInstance then inside, iid, map = WT:CurrentInstance() end
    local g = inside and WT:FindFor(iid, map)
    if g then
        for _, b in ipairs(g.bosses or {}) do
            if Lower(b.name) == Lower(name) or Lower(b.encounterName) == Lower(name) then name = b.name; break end
        end
        return RJ:Note(Name(g), tonumber(g.instanceId), name)
    end
    local raid = GetInstanceInfo and E.Plain((GetInstanceInfo()))
    if type(raid) == "string" then RJ:Note(raid, tonumber(iid), name) end
end)

---------------------------------------------------------------------------
-- Pages and /ag raidjournal
---------------------------------------------------------------------------
E.ActivityPages.raidj = function(page, rows, open)
    local iid = tonumber(tostring(page):match("^raidj:(%d+)"))
    local g = iid and DD:Walkthroughs()[iid]
    if g then
        Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. iid) end)
        Row(rows, (L["Raid journal: %s"]):format(Name(g)))
        for _, line in ipairs(RJ:LinesFor(g)) do Row(rows, line) end
        return
    end
    Row(rows, L["Raid journal: pick a raid"])
    local raids = RJ:Raids()
    if #raids == 0 then Row(rows, L["The raid walkthroughs come with the Endgame pack."]) end
    local store = Store()
    for _, r in ipairs(raids) do
        local entry = RJ.Entry(store, Name(r))
        local killed = 0
        for _, b in ipairs(r.bosses or {}) do if entry and entry.bosses[b.name or ""] then killed = killed + 1 end end
        local id = r.instanceId
        Row(rows, (L["%s: %d of %d bosses killed"]):format(Name(r), killed, #(r.bosses or {})), function() open("raidj:" .. id) end)
    end
    if not On() then
        Row(rows, L["The journal is off. Click to note your raid kills from now on."], function() E:SetSetting("raidJournal", true); open("raidj") end)
    else
        Row(rows, L["Forget the noted kills: /ag raidjournal clear"])
    end
end

E:RegisterSlash("raidjournal", function(rest)
    local want = Trim(rest)
    local word = Lower(want)
    if word == "on" or word == "off" then
        E:SetSetting("raidJournal", word == "on")
        return Say(word == "on" and L["The raid journal is on: raid boss kills are noted for this character."]
            or L["The raid journal is off: no kills are noted."])
    end
    if word == "clear" then
        if AetherGuideCharDB then AetherGuideCharDB.raidKillLog = {} end
        return Say(L["your noted raid kills were removed."])
    end
    local raids = RJ:Raids()
    local g
    if want ~= "" then
        for _, r in ipairs(raids) do if Lower(Name(r)):find(word, 1, true) then g = r; break end end
        if not g then return Say((L["no raid called %s."]):format(want)) end
    end
    if E.Adaptive and E.Adaptive.Open then return E.Adaptive:Open(g and ("raidj:" .. g.instanceId) or "raidj") end
    for _, r in ipairs(g and { g } or raids) do
        Say((L["raid journal: %s"]):format(Name(r)))
        for _, line in ipairs(RJ:LinesFor(r)) do AetherGuide.Out("  " .. line) end
    end
end, L["raid progression: requirements, encounters killed and your lockout (/ag raidjournal [raid] || on || off || clear)"])
