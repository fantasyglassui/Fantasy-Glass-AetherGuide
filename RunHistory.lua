-- AetherGuide/RunHistory.lua
-- (roadmap, 4.0)
--   * Dungeon run history: each dungeon run's time, deaths and items looted,
--     kept per character. /ag runs lists the latest; /ag runs <dungeon>
--     shows your best and average time there.
--   * Honor per hour: in battlegrounds, honor gained and honor an hour for
--     each battleground. /ag honor shows them, best first.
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
RH.bg = nil -- { name, started, honor }

-- The honor number in a gain message (the last number in it). Pure.
function RH.HonorIn(msg)
    if type(msg) ~= "string" then return 0 end
    local last
    for n in msg:gmatch("(%d+)") do last = tonumber(n) end
    return last or 0
end

function RH:EndBattleground()
    local b = self.bg
    self.bg = nil
    if not b then return end
    local seconds = raw() - b.started
    if seconds < 60 then return end
    local t = Store("honorByBg")
    local e = t[b.name] or { honor = 0, seconds = 0, games = 0 }
    e.honor, e.seconds, e.games = e.honor + b.honor, e.seconds + seconds, e.games + 1
    t[b.name] = e
end

-- Battlegrounds best honor an hour first. Pure on the table.
function RH.HonorRanking(t)
    local list = {}
    for name, e in pairs(t or {}) do
        if e.seconds and e.seconds > 0 then list[#list + 1] = { name = name, perHour = e.honor * 3600 / e.seconds, games = e.games, honor = e.honor } end
    end
    table.sort(list, function(a, b) return a.perHour > b.perHour end)
    return list
end

Engine:RegisterSlash("honor", function()
    local list = RH.HonorRanking(Store("honorByBg"))
    if #list == 0 then return Say(L["no battlegrounds noted yet. Honor is counted as you play them."]) end
    Say(L["honor an hour by battleground, best first:"])
    for _, e in ipairs(list) do
        print(("  %s: %s"):format(e.name, (L["%d an hour (%d games, %d honor)"]):format(math.floor(e.perHour + 0.5), e.games, e.honor)))
    end
end, L["honor an hour in each battleground, best first"])

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "CHAT_MSG_LOOT", "CHAT_MSG_COMBAT_HONOR_GAIN" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", Engine:Guard("runHistory", function(_, event, msg)
    if event == "PLAYER_ENTERING_WORLD" then
        local inside, kind = false, nil
        if IsInInstance then inside, kind = IsInInstance() end
        local name = inside and GetInstanceInfo and GetInstanceInfo() or nil
        -- Left or changed dungeon: finish the run.
        if RH.run and RH.run.name ~= name then
            local e = RH:Finish()
            if e then Say((L["%s done in %s."]):format(e.name, Format(e.seconds))) end
        end
        if RH.bg and RH.bg.name ~= name then RH:EndBattleground() end
        if inside and kind == "party" and name and not RH.run then RH:Start(name, kind) end
        if inside and kind == "pvp" and name and not RH.bg then RH.bg = { name = name, started = raw(), honor = 0 } end
    elseif event == "PLAYER_DEAD" then
        if RH.run then RH.run.deaths = RH.run.deaths + 1 end
    elseif event == "CHAT_MSG_LOOT" then
        if RH.run and Engine.Session and Engine.Session.ParseLoot and type(msg) == "string" then
            local link, n = Engine.Session.ParseLoot(msg, LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE)
            if link then RH.run.items = RH.run.items + (n or 1) end
        end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        if RH.bg then RH.bg.honor = RH.bg.honor + RH.HonorIn(msg) end
    end
end))
