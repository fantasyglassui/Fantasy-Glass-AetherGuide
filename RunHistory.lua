-- AetherGuide/RunHistory.lua
-- (roadmap, 4.0)
--   * Dungeon run history: each dungeon run's time, deaths, bosses killed and
--     items looted (green and better kept by name), kept per character and
--     carried over a UI reload. /ag runs lists the latest; /ag runs <dungeon>
--     shows your best and average time there; /ag runs last its bosses and loot.
--     A run with every boss on the walkthrough's roster down is a full clear
--     (the speed challenges rank those).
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

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Format(s) return Engine.Pace and Engine.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end
local raw = function() return (GetTime and GetTime()) or os.clock() end
local function Now() return (time and time()) or 0 end

-- 6.0: more about each run, only when you turn it on.
Engine:RegisterSetting({
    key = "dungeonRunDetails", section = "party", default = false,
    label = L["Dungeon run details"],
    tooltip = L["Also note when each boss died and which wishlist drops you got in each dungeon run. Kept for your last 50 runs on this computer; /ag runs clear removes them."],
})
local function Details() return Engine:GetSetting("dungeonRunDetails") == true end
RH.Details = Details
RH.KEEP_TIMES = 30 -- boss times kept a run
RH.KEEP_WISHED = 10

local function Store(key)
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB[key] = AetherGuideCharDB[key] or {}
    return AetherGuideCharDB[key]
end

---------------------------------------------------------------------------
-- Dungeon runs
---------------------------------------------------------------------------
RH.run = nil -- { name, kind, started, deaths, items }

function RH:Start(name, kind, instanceId)
    local level = UnitLevel and tonumber(Engine.Plain(UnitLevel("player"))) or nil
    self.run = { name = name, kind = kind, started = raw(), deaths = 0, items = 0, at = Now(),
                 instanceId = instanceId, loot = {}, bosses = {}, level = level }
    if AetherGuideCharDB then AetherGuideCharDB.dungeonRunNow = self.run end
end

-- After a UI reload inside the same dungeon, carry on with the saved run
-- (GetTime keeps counting across a reload; a run older than RESUME is over).
RH.RESUME = 2 * 60 * 60
function RH:Resume(name)
    local saved = AetherGuideCharDB and AetherGuideCharDB.dungeonRunNow
    if type(saved) ~= "table" or saved.name ~= name or Now() - (saved.at or 0) > RH.RESUME then return false end
    if type(saved.started) ~= "number" or saved.started > raw() then saved.started = raw() - (Now() - (saved.at or Now())) end
    saved.loot, saved.bosses = saved.loot or {}, saved.bosses or {}
    self.run = saved
    return true
end

-- Better than uncommon (green) loot is kept by link, at most KEEP_LOOT a run.
RH.KEEP_LOOT = 20
function RH:AddLoot(link, n)
    local r = self.run
    if not r then return end
    r.items = r.items + (n or 1)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local quality = get and select(3, get(link))
    if quality == nil and type(link) == "string" then
        local color = link:match("|c(%x%x%x%x%x%x%x%x)")
        quality = (color and color:lower() ~= "ffffffff" and color:lower() ~= "ff9d9d9d") and 2 or 0
    end
    if (tonumber(quality) or 0) >= 2 and #r.loot < RH.KEEP_LOOT then r.loot[#r.loot + 1] = link end
end

function RH:BossDown(name)
    local r = self.run
    if not r or type(name) ~= "string" then return end
    for _, b in ipairs(r.bosses) do if b == name then return end end
    r.bosses[#r.bosses + 1] = name
    if Details() and #r.bosses <= RH.KEEP_TIMES then
        r.times = r.times or {}
        r.times[#r.bosses] = math.max(0, math.floor(raw() - (r.started or raw())))
    end
end

-- A wishlist drop you got in this run (DungeonGear.lua calls this).
function RH:NoteWish(link)
    local r = self.run
    if not r or not Details() or type(link) ~= "string" then return end
    r.wished = r.wished or {}
    if #r.wished < RH.KEEP_WISHED then r.wished[#r.wished + 1] = link end
end

-- Forget every saved run (and the one going on).
function RH:Clear()
    if AetherGuideCharDB then
        AetherGuideCharDB.dungeonRuns = {}
        AetherGuideCharDB.dungeonRunNow = nil
    end
    self.run = nil
end

-- Finish the current run; returns the saved entry or nil when too short.
function RH:Finish()
    local r = self.run
    self.run = nil
    if AetherGuideCharDB then AetherGuideCharDB.dungeonRunNow = nil end
    if not r then return nil end
    local seconds = raw() - r.started
    if seconds < RH.MIN_SECONDS then return nil end
    local levelEnd = UnitLevel and tonumber(Engine.Plain(UnitLevel("player"))) or nil
    local entry = { name = r.name, seconds = math.floor(seconds), deaths = r.deaths, items = r.items, at = r.at,
                    instanceId = r.instanceId, loot = r.loot, bosses = r.bosses, full = r.full,
                    level = r.level, levelEnd = levelEnd, times = r.times, wished = r.wished }
    local list = Store("dungeonRuns")
    table.insert(list, 1, entry)
    while #list > RH.KEEP do table.remove(list) end
    if Engine.FireEvent then Engine:FireEvent("DUNGEON_RUN_FINISHED", entry) end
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

-- Fastest full-roster run (or fastest run) for an instance ID. Pure on the list.
function RH.BestFor(list, instanceId, fullOnly)
    local best
    for _, e in ipairs(list or {}) do
        if e.instanceId == instanceId and (not fullOnly or e.full) and (not best or e.seconds < best.seconds) then best = e end
    end
    return best
end

-- "Boss (12:30)" for each boss, with its time from the start when noted. Pure.
function RH.BossTimes(e, fmt)
    local out = {}
    fmt = fmt or Format
    for i, b in ipairs(type(e) == "table" and e.bosses or {}) do
        local t = type(e.times) == "table" and tonumber(e.times[i])
        out[#out + 1] = t and ("%s (%s)"):format(b, fmt(t)) or b
    end
    return out
end

local function ShowRun(e)
    AetherGuide.Out(("  %s: %s, %s, %s"):format(e.name, Format(e.seconds), (L["%d deaths"]):format(e.deaths), (L["%d items"]):format(e.items)))
    if e.bosses and #e.bosses > 0 then AetherGuide.Out("     " .. (L["Bosses: %s"]):format(table.concat(RH.BossTimes(e), ", "))) end
    if e.loot and #e.loot > 0 then AetherGuide.Out("     " .. (L["Loot: %s"]):format(table.concat(e.loot, " "))) end
    if e.wished and #e.wished > 0 then AetherGuide.Out("     " .. (L["From your wishlist: %s"]):format(table.concat(e.wished, " "))) end
end
RH.ShowRun = ShowRun

-- Each dungeon's runs: { { name, runs, best, average, full, deaths } }, most
-- runs first. Pure on the list.
function RH.Summary(list)
    local by, out = {}, {}
    for _, e in ipairs(list or {}) do
        if type(e) == "table" and e.name and tonumber(e.seconds) then
            local s = by[e.name]
            if not s then
                s = { name = e.name, runs = 0, total = 0, full = 0, deaths = 0 }
                by[e.name] = s
                out[#out + 1] = s
            end
            s.runs, s.total = s.runs + 1, s.total + e.seconds
            s.deaths = s.deaths + (tonumber(e.deaths) or 0)
            if e.full then s.full = s.full + 1 end
            if not s.best or e.seconds < s.best then s.best = e.seconds end
        end
    end
    for _, s in ipairs(out) do s.average = s.total / s.runs; s.total = nil end
    table.sort(out, function(a, b) if a.runs ~= b.runs then return a.runs > b.runs end return a.name < b.name end)
    return out
end

local function When(at)
    if not (date and tonumber(at) and at > 0) then return "?" end
    local ok, text = pcall(date, "%d %b %H:%M", at)
    return ok and text or "?"
end
RH.When = When

-- The activity center's pages: "runs" (every dungeon, then the latest runs)
-- and "run:<n>" (one run).
function RH:PageRows(page, rows, open)
    local list = Store("dungeonRuns")
    local function row(text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
    local n = tonumber(tostring(page):match("^run:(%d+)$"))
    if n then
        local e = list[n]
        if not e then row(L["That run isn't saved any more."]) return end
        row(L["‹ Your dungeon runs"], function() open("runs") end)
        row(("%s, %s"):format(e.name or "?", When(e.at)))
        row((L["Time: %s. Deaths: %d. Items: %d."]):format(Format(e.seconds), e.deaths or 0, e.items or 0))
        if e.level and e.levelEnd and e.levelEnd > e.level then
            row((L["Level %d to %d."]):format(e.level, e.levelEnd))
        end
        if e.full then row(L["Every boss down: a full clear."]) end
        for _, b in ipairs(RH.BossTimes(e)) do row("  " .. b) end
        for _, link in ipairs(e.loot or {}) do row("  " .. link) end
        if e.wished and #e.wished > 0 then row((L["From your wishlist: %s"]):format(table.concat(e.wished, " "))) end
        return
    end
    if #list == 0 then
        row(L["no dungeon runs saved yet. They're noted as you run them."])
    else
        row(L["Each dungeon"])
        for _, s in ipairs(RH.Summary(list)) do
            local line = (L["%s: %d runs, best %s, average %s"]):format(s.name, s.runs, Format(s.best), Format(s.average))
            if s.full > 0 then line = line .. ", " .. (L["%d full clears"]):format(s.full) end
            row(line)
        end
        row(L["Latest runs (click one for its bosses and loot)"])
        for i = 1, math.min(15, #list) do
            local e, at = list[i], i
            row(("%s: %s, %s, %s"):format(When(e.at), e.name or "?", Format(e.seconds), (L["%d deaths"]):format(e.deaths or 0)),
                function() open("run:" .. at) end)
        end
    end
    row(Details() and L["Boss times and wishlist drops are noted (Dungeon run details is on)."]
        or L["Turn on Dungeon run details in the settings to note boss times too."])
    if #list > 0 then row(L["Remove every saved run: /ag runs clear"]) end
end

Engine:RegisterSlash("runs", function(rest)
    local list = Store("dungeonRuns")
    local want = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if want:lower() == "clear" then
        RH:Clear()
        return Say(L["your saved dungeon runs were removed."])
    end
    -- 7.0: /ag runs timeline [dungeon] and /ag runs stats (DungeonIntel.lua).
    local DI = Engine.DungeonIntel
    if DI and DI.RunsCommand and DI:RunsCommand(want) then return end
    if want:lower() == "last" then
        if not list[1] then return Say(L["no dungeon runs saved yet. They're noted as you run them."]) end
        Say(L["your last dungeon run:"])
        return ShowRun(list[1])
    end
    if want ~= "" then
        local best, avg, n = RH.Stats(list, want)
        if not best then return Say((L["no runs of %s saved yet."]):format(want)) end
        return Say((L["%s: %d runs, best %s, average %s."]):format(want, n, Format(best), Format(avg)))
    end
    if #list == 0 then return Say(L["no dungeon runs saved yet. They're noted as you run them."]) end
    Say(L["your latest dungeon runs:"])
    for i = 1, math.min(10, #list) do
        local e = list[i]
        AetherGuide.Out(("  %s: %s, %s, %s"):format(e.name, Format(e.seconds), (L["%d deaths"]):format(e.deaths), (L["%d items"]):format(e.items)))
    end
end, L["your dungeon runs: time, deaths and loot (/ag runs [dungeon||last||timeline [dungeon]||stats||clear])"])

---------------------------------------------------------------------------
-- Honor per hour
---------------------------------------------------------------------------
RH.bg = nil -- { name, started, honor, bracket }

-- The honor number in a gain message (the last number in it). Pure.
function RH.HonorIn(msg)
    msg = Engine.Plain(msg)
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
        AetherGuide.Out(("  %s: %s"):format(e.name, line))
    end
    Say((L["best for you right now: %s."]):format(list[1].name))
end, L["honor an hour in each battleground, best first, and the best one for you right now"])

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = AetherGuide:EventFrame("RunHistory")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "CHAT_MSG_LOOT", "CHAT_MSG_COMBAT_HONOR_GAIN", "ENCOUNTER_END", "UPDATE_BATTLEFIELD_STATUS" }) do
    AetherGuide.SafeRegister(events, e)
end
-- A boss the walkthrough saw die (the combat log too, where there's no
-- encounter event).
Engine:RegisterCallback("WALKTHROUGH_BOSS_DOWN", function(guide, index)
    local boss = type(guide) == "table" and guide.bosses and guide.bosses[index]
    if RH.run and boss and boss.name then RH:BossDown(boss.name) end
end)

-- Every boss of the walkthrough's roster down: a full clear.
local function MarkFull()
    local r, WT = RH.run, Engine.Walkthrough
    if not (r and WT and WT.CurrentInstance) then return end
    local inside, id, map = WT:CurrentInstance()
    local g = inside and WT:FindFor(id, map)
    if not g or type(g.bosses) ~= "table" or #g.bosses == 0 then return end
    for i = 1, #g.bosses do if not WT:IsKilled(g, i) then return end end
    r.full = true
end

events:SetScript("OnEvent", Engine:Guard("runHistory", function(_, event, msg, name2, _, _, success)
    if event == "ENCOUNTER_END" then
        if RH.run and Engine.Plain(success) == 1 then
            RH:BossDown(Engine.Plain(name2))
            if C_Timer and C_Timer.After then C_Timer.After(0.5, Engine:Guard("runHistory", MarkFull)) else MarkFull() end
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        local inside, kind = false, nil
        if IsInInstance then inside, kind = IsInInstance() end
        local info = {}
        if inside and GetInstanceInfo then info = { GetInstanceInfo() } end
        local name, instanceId = Engine.Plain(info[1]), tonumber(Engine.Plain(info[8]))
        -- Left or changed dungeon: finish the run.
        if RH.run and RH.run.name ~= name then
            local e = RH:Finish()
            if e then Say((L["%s done in %s."]):format(e.name, Format(e.seconds))) end
        end
        if RH.bg and RH.bg.name ~= name then RH:EndBattleground() end
        if inside and kind == "party" and name and not RH.run and not RH:Resume(name) then RH:Start(name, kind, instanceId) end
        if inside and kind == "pvp" and name and not RH.bg then RH.bg = { name = name, started = raw(), honor = 0, bracket = PlayerBracket() } end
    elseif event == "PLAYER_DEAD" then
        if RH.run then RH.run.deaths = RH.run.deaths + 1 end
    elseif event == "CHAT_MSG_LOOT" then
        if RH.run and Engine.Session and Engine.Session.ParseLoot and type(msg) == "string" then
            local link, n = Engine.Session.ParseLoot(msg, LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE)
            if link then RH:AddLoot(link, n) end
        end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        if RH.bg then RH.bg.honor = RH.bg.honor + RH.HonorIn(msg) end
    elseif event == "UPDATE_BATTLEFIELD_STATUS" then
        RH:QueueUpdate()
    end
end))
