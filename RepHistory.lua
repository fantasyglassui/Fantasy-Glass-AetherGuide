-- AetherGuide/RepHistory.lua
-- Reputation completion history (8.2 phase 20, 8199): when you turn it on,
-- each character's standings and the reputation it gains are written down,
-- on this computer only, so you can look back across your characters:
-- when each standing was reached, and where the reputation came from
-- (a quest, a repeatable quest or hand-in, or something else: kills, items,
-- events). The pace that other sources gave you is what the laboratory and
-- simulator use for reputation the data has no amounts for (labelled an
-- estimate). Off by default; at most RH.KEEP gains per character and
-- RH.MAX_CHARS characters (HistoryBounds.lua checks both).
--   /ag reps history [faction]        yours, or one faction on every character
--   /ag reps history on | off | clear
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RH = {}
E.RepHistory = RH

RH.KEEP = 200          -- gains kept per character
RH.MAX_CHARS = 30      -- characters kept
RH.GAP = 900           -- seconds without a gain that end a stretch of play (for the pace)
RH.MIN_STRETCH = 300   -- a stretch shorter than this doesn't count toward a pace
RH.SNAP_EVERY = 30     -- seconds between standing snapshots

local function Plain(v) return E.Plain(v) end
local function Now() return (time and time()) or 0 end
local function Clock() return (GetTime and GetTime()) or Now() end

E:RegisterSetting({ key = "repHistoryRecord", section = "quests", default = false,
    label = L["Keep a reputation history"],
    tooltip = L["Write down each character's standings and the reputation it gains, so /ag reps history can show when you reached each standing and where the reputation came from. Kept on this computer only."] })

function RH.On() return E:GetSetting("repHistoryRecord") == true end

local function Key()
    local name = UnitName and Plain(UnitName("player"))
    if type(name) ~= "string" or name == "" then return nil end
    local realm = GetRealmName and Plain(GetRealmName()) or ""
    return name .. "-" .. tostring(realm or "")
end
RH.Key = Key

function RH.Store()
    if type(AetherGuideDB) ~= "table" then return nil end
    local s = AetherGuideDB.repHistory
    if type(s) ~= "table" then s = {}; AetherGuideDB.repHistory = s end
    return s
end

local function Mine(create)
    local key = Key()
    local s = key and (create and RH.Store() or (type(AetherGuideDB) == "table" and AetherGuideDB.repHistory))
    if type(s) ~= "table" then return nil end
    local c = s[key]
    if type(c) ~= "table" and create then
        -- Make room: the character seen longest ago goes.
        local n, oldest, oldKey = 0, nil, nil
        for k, v in pairs(s) do
            n = n + 1
            local at = type(v) == "table" and tonumber(v.at) or 0
            if not oldest or at < oldest then oldest, oldKey = at, k end
        end
        if n >= RH.MAX_CHARS and oldKey then s[oldKey] = nil end
        c = { f = {}, log = {}, at = Now() }
        s[key] = c
    end
    if type(c) == "table" then
        if type(c.f) ~= "table" then c.f = {} end
        if type(c.log) ~= "table" then c.log = {} end
    end
    return c
end
RH.Mine = Mine

-- Add one entry to a log and keep it to RH.KEEP. Pure.
function RH.Push(log, entry)
    log[#log + 1] = entry
    while #log > RH.KEEP do table.remove(log, 1) end
    return log
end

-- Where a gain came from: "quest", "repeat" or "other". last = QuestLearn's
-- last turn-in { id, at }. Pure but for RepFacts.
function RH.Kind(last, at, window)
    if type(last) == "table" and last.id and at - (last.at or -1e9) <= (window or 3) then
        local RF = E.RepFacts
        return (RF and RF.IsRepeatable(last.id)) and "repeat" or "quest", last.id
    end
    return "other", nil
end

-- A reputation line from the chat. Returns true when it was written down.
function RH:Gained(msg, clockAt, at)
    if not RH.On() then return false end
    local QL = E.QuestLearn
    if not (QL and QL.ParseGain) then return false end
    local name, amount = QL:ParseGain(msg)
    if not name and QL.ParseLoss then
        name, amount = QL:ParseLoss(msg)
        if amount then amount = -amount end
    end
    if not (name and amount) then return false end
    local c = Mine(true)
    if not c then return false end
    local kind, q = RH.Kind(QL.last, clockAt or Clock(), QL.WINDOW)
    RH.Push(c.log, { at = at or Now(), n = name, a = amount, k = kind, q = q })
    c.at = at or Now()
    self.dirty = true
    return true
end

-- Your standings now, written down; a standing higher than last time is a
-- milestone ("reach"). Returns how many milestones were noted.
local lastSnap
function RH:Snapshot(force, at)
    if not RH.On() then return 0 end
    local now = Clock()
    if not force and lastSnap and now - lastSnap < RH.SNAP_EVERY then return 0 end
    lastSnap = now
    local QRp = E.QuestRep
    local standings = QRp and QRp.Standings and QRp.Standings() or {}
    local c = Mine(next(standings) ~= nil)
    if not c then return 0 end
    local n = 0
    at = at or Now()
    for name, r in pairs(standings) do
        local old = c.f[name]
        if type(old) == "table" and tonumber(old.s) and r.standing > old.s then
            RH.Push(c.log, { at = at, n = name, k = "reach", s = r.standing })
            n = n + 1
        end
        c.f[name] = { s = r.standing, v = r.current, m = r.maximum, at = at }
    end
    c.at = at
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    if type(side) == "string" then c.side = side end
    return n
end

E:OnGameEvent("CHAT_MSG_COMBAT_FACTION_CHANGE", "RepHistory", function(_, msg)
    if RH:Gained(msg) then RH:Snapshot() end
end)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "RepHistory", function() RH:Snapshot(true) end)
E:OnGameEvent("UPDATE_FACTION", "RepHistory", function() RH:Snapshot() end)

E:RegisterSettingAction({ id = "repHistoryClear", section = "quests", label = L["Forget the reputation history"],
    tooltip = L["Forget the standings and gains written down for every character."], button = L["Forget"],
    run = function() if type(AetherGuideDB) == "table" then AetherGuideDB.repHistory = nil end; E:Print(L["Reputation history forgotten."]) end })

---------------------------------------------------------------------------
-- Reading it back
---------------------------------------------------------------------------
-- Points an hour from one kind of gain for a faction, over every character's
-- stretches of play (gaps over RH.GAP split them); nil when there's too
-- little. Pure on the store.
function RH.PaceIn(store, name, kind)
    if type(store) ~= "table" or not name then return nil end
    local total, secs = 0, 0
    for _, c in pairs(store) do
        local first, last, sum
        local function Close()
            if first and last and last - first >= RH.MIN_STRETCH then total, secs = total + sum, secs + (last - first) end
            first, last, sum = nil, nil, 0
        end
        sum = 0
        for _, e in ipairs(type(c) == "table" and type(c.log) == "table" and c.log or {}) do
            if e.n == name and e.k == kind and tonumber(e.a) and e.a > 0 then
                if last and e.at - last > RH.GAP then Close() end
                first = first or e.at
                last = e.at
                sum = (sum or 0) + e.a
            end
        end
        Close()
    end
    if secs <= 0 then return nil end
    return total / secs * 3600
end

function RH:Pace(name, kind)
    local s = type(AetherGuideDB) == "table" and AetherGuideDB.repHistory
    return RH.PaceIn(s, name, kind or "other")
end

-- Totals by kind for a faction: { quest, repeat, other, losses, n }. all: every character.
function RH.Totals(store, name, onlyKey)
    local out = { quest = 0, ["repeat"] = 0, other = 0, losses = 0, n = 0 }
    for key, c in pairs(type(store) == "table" and store or {}) do
        if not onlyKey or key == onlyKey then
            for _, e in ipairs(type(c) == "table" and type(c.log) == "table" and c.log or {}) do
                if e.n == name and tonumber(e.a) then
                    if e.a < 0 then out.losses = out.losses + e.a
                    elseif out[e.k] then out[e.k] = out[e.k] + e.a end
                    out.n = out.n + 1
                end
            end
        end
    end
    return out
end

local function Day(at)
    if date and tonumber(at) then return date("%Y-%m-%d", at) end
    return "?"
end
RH.Day = Day

local NAMES = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

-- Lines for /ag reps history [faction].
function RH:Lines(name)
    local out = {}
    local store = type(AetherGuideDB) == "table" and AetherGuideDB.repHistory
    if not RH.On() and type(store) ~= "table" then
        out[1] = L["The reputation history is off. /ag reps history on starts it (kept on this computer only)."]
        return out
    end
    if type(store) ~= "table" or next(store) == nil then
        out[1] = L["Nothing written down yet: gain some reputation first."]
        return out
    end
    local keys = {}
    for k in pairs(store) do keys[#keys + 1] = k end
    table.sort(keys)
    if name then
        out[1] = (L["%s on your characters:"]):format(name)
        for _, k in ipairs(keys) do
            local c = store[k]
            local f = type(c) == "table" and type(c.f) == "table" and c.f[name]
            if type(f) == "table" and NAMES[tonumber(f.s) or 0] then
                local line = ("%s: %s"):format(k, L[NAMES[f.s]])
                if tonumber(f.v) and tonumber(f.m) then line = line .. (" %d/%d"):format(f.v, f.m) end
                line = line .. " " .. (L["(seen %s)"]):format(Day(f.at))
                out[#out + 1] = line
                for _, e in ipairs(c.log) do
                    if e.k == "reach" and e.n == name and NAMES[tonumber(e.s) or 0] then
                        out[#out + 1] = "   " .. (L["reached %s on %s"]):format(L[NAMES[e.s]], Day(e.at))
                    end
                end
            end
        end
        local t = RH.Totals(store, name)
        if t.n > 0 then
            out[#out + 1] = (L["Written down: +%d from quests, +%d from repeatable quests and hand-ins, +%d from other things (kills, items, events), %d lost."]):format(
                t.quest, t["repeat"], t.other, t.losses)
        end
        if #out == 1 then out[#out + 1] = L["None of your characters has a standing written down with it yet."] end
        return out
    end
    local c = Mine(false)
    out[1] = L["Your reputation history (this character):"]
    local reach = {}
    for _, e in ipairs(c and c.log or {}) do if e.k == "reach" then reach[#reach + 1] = e end end
    for i = #reach, math.max(1, #reach - 9), -1 do
        local e = reach[i]
        if NAMES[tonumber(e.s) or 0] then out[#out + 1] = (L["%s: reached %s on %s"]):format(e.n, L[NAMES[e.s]], Day(e.at)) end
    end
    local n = 0
    for _ in pairs(c and c.f or {}) do n = n + 1 end
    out[#out + 1] = (L["%d factions written down, %d gains kept; %d characters in all."]):format(n, #(c and c.log or {}), #keys)
    out[#out + 1] = L["/ag reps history <faction> compares your characters."]
    return out
end
