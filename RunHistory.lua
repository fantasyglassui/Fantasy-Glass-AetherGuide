-- AetherGuide/RunHistory.lua
-- (roadmap, 4.0)
--   * Dungeon run history: each dungeon run's time, deaths and items looted,
--     kept per character. /ag runs lists the latest; /ag runs <dungeon>
--     shows your best and average time there.
--   * Honor per hour: in battlegrounds, honor gained and honor an hour for
--     each battleground, kept per level bracket, with how long you waited in
--     the queue. /ag honor shows them, best first, and which battleground
--     gives you the most honor right now (your bracket, counting the wait:
--     the game's own wait estimate while you're queued, otherwise your own
--     average wait).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RH = {}
Engine.RunHistory = RH

RH.KEEP = 50
RH.MIN_SECONDS = 120 -- shorter visits (a peek inside) aren't runs

local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Format(s) return Engine.Pace and Engine.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end
local raw = function() return (GetTime and GetTime()) or os.clock() end
local function Now() return (time and time()) or 0 end

local function Store(key)
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB[key] = AetherGuideCharDB[key] or {}
    return AetherGuideCharDB[key]
end

---------------------------------------------------------------------------
-- Dungeon runs
---------------------------------------------------------------------------
RH.run = nil -- { name, kind, started, deaths, items }

function RH:Start(name, kind)
    self.run = { name = name, kind = kind, started = raw(), deaths = 0, items = 0, at = Now() }
end

-- Finish the current run; returns the saved entry or nil when too short.
function RH:Finish()
    local r = self.run
    self.run = nil
    if not r then return nil end
    local seconds = raw() - r.started
    if seconds < RH.MIN_SECONDS then return nil end
    local entry = { name = r.name, seconds = math.floor(seconds), deaths = r.deaths, items = r.items, at = r.at }
    local list = Store("dungeonRuns")
    table.insert(list, 1, entry)
    while #list > RH.KEEP do table.remove(list) end
    return entry
end

-- Best and average seconds for a dungeon. Pure on the list.
function RH.Stats(list, name)
    local best, total, n = nil, 0, 0
    for _, e in ipairs(list) do
        if e.name and name and e.name:lower():find(name:lower(), 1, true) then
            n, total = n + 1, total + e.seconds
            if not best or e.seconds < best then best = e.seconds end
        end
    end
    if n == 0 then return nil end
    return best, total / n, n
end

Engine:RegisterSlash("runs", function(rest)
    local list = Store("dungeonRuns")
    local want = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if want ~= "" then
        local best, avg, n = RH.Stats(list, want)
        if not best then return Say((L["no runs of %s saved yet."]):format(want)) end
        return Say((L["%s: %d runs, best %s, average %s."]):format(want, n, Format(best), Format(avg)))
    end
    if #list == 0 then return Say(L["no dungeon runs saved yet. They're noted as you run them."]) end
    Say(L["your latest dungeon runs:"])
    for i = 1, math.min(10, #list) do
        local e = list[i]
        print(("  %s: %s, %s, %s"):format(e.name, Format(e.seconds), (L["%d deaths"]):format(e.deaths), (L["%d items"]):format(e.items)))
    end
end, L["your dungeon runs: time, deaths and loot (/ag runs <dungeon> for best and average)"])

---------------------------------------------------------------------------
-- Honor per hour
---------------------------------------------------------------------------
RH.bg = nil -- { name, started, honor, bracket }

-- The honor number in a gain message (the last number in it). Pure.
function RH.HonorIn(msg)
    msg = Engine.Plain and Engine.Plain(msg) or msg
    if type(msg) ~= "string" then return 0 end
    local last
    for n in msg:gmatch("(%d+%.?%d*)") do last = tonumber(n) end
    return last or 0
end

-- "10-19" ... "50-59", "60" for a level. Pure.
function RH.Bracket(level)
    level = tonumber(level) or 0
    if level >= 60 then return "60" end
    local lo = math.floor(level / 10) * 10
    return ("%d-%d"):format(lo, lo + 9)
end

local function PlayerBracket() return RH.Bracket(UnitLevel and Engine.Plain(UnitLevel("player")) or 0) end

local function Add(t, name, honor, seconds)
    local e = t[name] or { honor = 0, seconds = 0, games = 0 }
    e.honor, e.seconds, e.games = e.honor + honor, e.seconds + seconds, e.games + 1
    t[name] = e
end

function RH:EndBattleground()
    local b = self.bg
    self.bg = nil
    if not b then return end
    local seconds = raw() - b.started
    if seconds < 60 then return end
    Add(Store("honorByBg"), b.name, b.honor, seconds)
    local byBracket = Store("honorByBracket")
    byBracket[b.bracket or PlayerBracket()] = byBracket[b.bracket or PlayerBracket()] or {}
    Add(byBracket[b.bracket or PlayerBracket()], b.name, b.honor, seconds)
end

-- Battlegrounds best honor an hour first. Pure on the tables. With `waits`
-- ({ [name] = { seconds, count } }) and `live` ({ [name] = seconds }), each
-- entry also gets perHourWithWait: honor over play time plus one wait per game.
function RH.HonorRanking(t, waits, live)
    local list = {}
    for name, e in pairs(t or {}) do
        if e.seconds and e.seconds > 0 then
            local item = { name = name, perHour = e.honor * 3600 / e.seconds, games = e.games, honor = e.honor }
            local w = live and live[name]
            local wt = waits and waits[name]
            if not w and wt and (wt.count or 0) > 0 then w = wt.seconds / wt.count end
            if w and e.games and e.games > 0 then
                item.wait = w
                item.perHourWithWait = e.honor * 3600 / (e.seconds + w * e.games)
            end
            list[#list + 1] = item
        end
    end
    local function key(x) return x.perHourWithWait or x.perHour end
    table.sort(list, function(a, b) return key(a) > key(b) end)
    return list
end

---------------------------------------------------------------------------
-- Queue waits
---------------------------------------------------------------------------
RH.queued = {} -- [name] = when the queue started (this session)

-- The game's queues: { { name, status, estimate (seconds) } }.
function RH.Queues()
    local out = {}
    if not GetBattlefieldStatus then return out end
    local n = (GetMaxBattlefieldID and GetMaxBattlefieldID()) or MAX_BATTLEFIELD_QUEUES or 3
    for i = 1, n do
        local ok, status, name = pcall(GetBattlefieldStatus, i)
        status, name = ok and Engine.Plain(status), ok and Engine.Plain(name)
        if type(name) == "string" and name ~= "" and type(status) == "string" and status ~= "none" then
            local est
            if status == "queued" and GetBattlefieldEstimatedWaitTime then
                local ok2, ms = pcall(GetBattlefieldEstimatedWaitTime, i)
                ms = ok2 and Engine.Plain(ms)
                if type(ms) == "number" and ms > 0 then est = ms / 1000 end
            end
            out[#out + 1] = { name = name, status = status, estimate = est }
        end
    end
    return out
end

function RH:QueueUpdate()
    local seen = {}
    for _, q in ipairs(self.Queues()) do
        seen[q.name] = true
        if q.status == "queued" then
            self.queued[q.name] = self.queued[q.name] or raw()
        elseif (q.status == "confirm" or q.status == "active") and self.queued[q.name] then
            local waited = raw() - self.queued[q.name]
            self.queued[q.name] = nil
            local w = Store("bgWaits")
            local e = w[q.name] or { seconds = 0, count = 0 }
            e.seconds, e.count = e.seconds + waited, e.count + 1
            w[q.name] = e
        end
    end
    for name in pairs(self.queued) do if not seen[name] then self.queued[name] = nil end end
end

-- The ranking for your bracket (all brackets when you have none there yet).
function RH:Ranking()
    local live = {}
    for _, q in ipairs(self.Queues()) do if q.estimate then live[q.name] = q.estimate end end
    local mine = Store("honorByBracket")[PlayerBracket()]
    local t = (mine and next(mine)) and mine or Store("honorByBg")
    return self.HonorRanking(t, Store("bgWaits"), live), t == mine
end

Engine:RegisterSlash("honor", function()
    local list, bracketOnly = RH:Ranking()
    if #list == 0 then return Say(L["no battlegrounds noted yet. Honor is counted as you play them."]) end
    Say(bracketOnly and (L["honor an hour in your bracket (%s), best first:"]):format(PlayerBracket()) or L["honor an hour by battleground, best first:"])
    for _, e in ipairs(list) do
        local line = (L["%d an hour (%d games, %d honor)"]):format(math.floor(e.perHour + 0.5), e.games, e.honor)
        if e.perHourWithWait then
            line = line .. ", " .. (L["%d an hour counting about %s in the queue"]):format(math.floor(e.perHourWithWait + 0.5), Format(e.wait))
        end
        print(("  %s: %s"):format(e.name, line))
    end
    Say((L["best for you right now: %s."]):format(list[1].name))
end, L["honor an hour in each battleground, best first, and the best one for you right now"])

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "CHAT_MSG_LOOT", "CHAT_MSG_COMBAT_HONOR_GAIN", "UPDATE_BATTLEFIELD_STATUS" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", Engine:Guard("runHistory", function(_, event, msg)
    if event == "PLAYER_ENTERING_WORLD" then
        local inside, kind = false, nil
        if IsInInstance then inside, kind = IsInInstance() end
        local name = inside and GetInstanceInfo and Engine.Plain((GetInstanceInfo())) or nil
        -- Left or changed dungeon: finish the run.
        if RH.run and RH.run.name ~= name then
            local e = RH:Finish()
            if e then Say((L["%s done in %s."]):format(e.name, Format(e.seconds))) end
        end
        if RH.bg and RH.bg.name ~= name then RH:EndBattleground() end
        if inside and kind == "party" and name and not RH.run then RH:Start(name, kind) end
        if inside and kind == "pvp" and name and not RH.bg then RH.bg = { name = name, started = raw(), honor = 0, bracket = PlayerBracket() } end
    elseif event == "PLAYER_DEAD" then
        if RH.run then RH.run.deaths = RH.run.deaths + 1 end
    elseif event == "CHAT_MSG_LOOT" then
        if RH.run and Engine.Session and Engine.Session.ParseLoot and type(msg) == "string" then
            local link, n = Engine.Session.ParseLoot(msg, LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE)
            if link then RH.run.items = RH.run.items + (n or 1) end
        end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        if RH.bg then RH.bg.honor = RH.bg.honor + RH.HonorIn(msg) end
    elseif event == "UPDATE_BATTLEFIELD_STATUS" then
        RH:QueueUpdate()
    end
end))
