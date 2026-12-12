-- AetherGuide/DungeonIntel.lua
-- 7.0 phase 06: dungeon and raid intelligence, on top of the 6.0 dungeon
-- companion (DungeonAtlas, DungeonBriefing, DungeonSync), the loot wishlist
-- (DungeonGear), your saved runs (RunHistory) and the walkthroughs.
--   * Dungeon route designer (7051): your own order of dungeons to run,
--     each marked done once you run it after adding it. Suggestions come
--     from the walkthroughs' level ranges, with their quests and wishlist
--     drops. The next one is offered to the Adventure Director.
--       /ag dungeonplan list | add <dungeon> | remove <n> | up <n> | down <n>
--       /ag dungeonplan done <n> | suggest | clear
--   * Dungeon encounter timeline (7053): the boss order from the walkthrough
--     (checked data) beside your own boss times (from your runs, with
--     Dungeon run details on), and how this run compares.
--       /ag runs timeline [dungeon]
--   * Loot acquisition planner (7056): which instances to run, in which
--     order, to get the most of your wishlist; each item counted once.
--       /ag wishlist plan
--   * Dungeon efficiency analytics (7057): your saved runs compared: time,
--     bosses covered, full clears, deaths, bosses an hour and the trend.
--       /ag runs stats
--   * Instance knowledge center (7060): one page per dungeon or raid with
--     its floor maps, bosses, quests, loot, mechanics, preparation and your
--     record, each a click away.
--       /ag instance [dungeon]
-- Universal search finds dungeons and bosses through the "dungeon" and
-- "boss" knowledge providers; the plan and the loot plan are opportunity
-- sources. Nothing here records play: it reads what the other files keep.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = E.DungeonData
if not DD then return end

local DI = {}
E.DungeonIntel = DI
E.ActivityPages = E.ActivityPages or {}

DI.PLAN_MAX = 20        -- dungeons on your plan
DI.SUGGEST = 5          -- dungeons suggested at once
DI.SUGGEST_AHEAD = 10   -- levels ahead a suggestion may start
DI.PAST = 5             -- levels over a dungeon's range: you've outgrown it
DI.LOOT_AHEAD = 3       -- levels ahead a loot stop still counts as "for now"
DI.SHOWN = 8

local function Name(g) return g and (g.dungeon or g.title) or "?" end
DI.Name = Name
local function Lower(s) return type(s) == "string" and s:lower() or "" end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Format(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return tostring(math.floor((tonumber(s) or 0) / 60)) .. "m"
end
DI.Format = Format
local function Now() return (time and time()) or 0 end
local function Say(text) DD.Say(text) end

local function Open(page)
    if E.Adaptive and E.Adaptive.Open then E.Adaptive:Open(page) end
end
DI.Open = Open

local function SavedRuns()
    local db = AetherGuideCharDB
    return db and type(db.dungeonRuns) == "table" and db.dungeonRuns or {}
end
DI.SavedRuns = SavedRuns

-- A raid walkthrough (the Endgame pack's): purpose or raid size. Pure.
function DI.IsRaid(g)
    return type(g) == "table" and (g.purpose == "raid_walkthrough" or (tonumber(g.raidSize) or 0) > 5)
end

-- The middle value of a list of numbers, or nil. Pure.
function DI.Median(list)
    local t = {}
    for _, v in ipairs(list or {}) do if tonumber(v) then t[#t + 1] = tonumber(v) end end
    if #t == 0 then return nil end
    table.sort(t)
    local m = math.floor((#t + 1) / 2)
    if #t % 2 == 1 then return t[m] end
    return (t[m] + t[m + 1]) / 2
end

-- The saved runs of one instance (by ID, or by name for runs saved without
-- one). Pure on the list.
function DI.RunsFor(list, iid, name)
    local out = {}
    iid, name = tonumber(iid), Lower(name):gsub("^the ", "")
    for _, e in ipairs(list or {}) do
        if type(e) == "table" and tonumber(e.seconds) then
            local same = (iid and tonumber(e.instanceId) == iid)
                or (not e.instanceId and name ~= "" and Lower(e.name):gsub("^the ", "") == name)
            if same then out[#out + 1] = e end
        end
    end
    return out
end

-- How long a run takes you there: median seconds and how many runs, or nil.
function DI:RunTime(g)
    local runs = DI.RunsFor(SavedRuns(), g and g.instanceId, Name(g))
    local secs = {}
    for _, e in ipairs(runs) do secs[#secs + 1] = e.seconds end
    local m = DI.Median(secs)
    return m, #runs
end

-- A walkthrough by instance ID or name.
function DI.Guide(want)
    if want == nil or want == "" then return DD:Current() end
    return DD:GuideFor(want)
end

---------------------------------------------------------------------------
-- 7051 Dungeon route designer
---------------------------------------------------------------------------
local function PlanList()
    local db = AetherGuideCharDB
    if not db then return {} end
    if type(db.dungeonPlanList) ~= "table" then db.dungeonPlanList = {} end
    return db.dungeonPlanList
end
DI.PlanList = PlanList

-- Pure list operations. Add returns ok, reason ("already" | "full").
function DI.PlanAdd(list, iid, name, at)
    iid = tonumber(iid)
    if not iid then return false, "none" end
    for _, e in ipairs(list) do if e.iid == iid then return false, "already" end end
    if #list >= DI.PLAN_MAX then return false, "full" end
    list[#list + 1] = { iid = iid, name = name, at = at or 0 }
    return true
end

function DI.PlanMove(list, i, d)
    i = tonumber(i)
    local j = i and i + d
    if not (i and list[i] and list[j]) then return false end
    list[i], list[j] = list[j], list[i]
    return true
end

function DI.PlanRemove(list, i)
    i = tonumber(i)
    if not (i and list[i]) then return nil end
    return table.remove(list, i)
end

-- An entry's state: "done" (ticked, or a run there since you added it),
-- "later" (below its range), "past" (well over it) or "next". Pure on the
-- runs and the walkthrough.
function DI.PlanStatus(entry, runs, level, guide)
    if entry.done then return "done" end
    for _, r in ipairs(DI.RunsFor(runs, entry.iid, entry.name)) do
        if (tonumber(r.at) or 0) >= (tonumber(entry.at) or 0) then return "done", r end
    end
    local lo, hi = guide and tonumber(guide.minLevel), guide and tonumber(guide.maxLevel)
    if lo and (level or 0) < lo then return "later" end
    if hi and (level or 0) > hi + DI.PAST then return "past" end
    return "next"
end

-- Dungeons worth adding: not raids, not planned, in range now or soon,
-- lowest first. cands = { { iid, name, minLevel, maxLevel, raid } }. Pure.
function DI.Suggest(cands, level, planned)
    local out = {}
    for _, c in ipairs(cands or {}) do
        local lo, hi = tonumber(c.minLevel) or 1, tonumber(c.maxLevel) or 60
        if not c.raid and not (planned and planned[c.iid]) and hi >= level and lo <= level + DI.SUGGEST_AHEAD then
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b)
        local la, lb = tonumber(a.minLevel) or 1, tonumber(b.minLevel) or 1
        if la ~= lb then return la < lb end
        return tostring(a.name) < tostring(b.name)
    end)
    for i = #out, DI.SUGGEST + 1, -1 do out[i] = nil end
    return out
end

function DI:Candidates()
    local out = {}
    for iid, g in pairs(DD:Walkthroughs()) do
        out[#out + 1] = { iid = iid, name = Name(g), minLevel = tonumber(g.minLevel), maxLevel = tonumber(g.maxLevel),
            raid = DI.IsRaid(g), guide = g }
    end
    return out
end

-- Why a dungeon is worth it: its quests for you and your wishlist drops.
function DI:Worth(g)
    local quests, wishes = 0, 0
    local DC = E.DungeonCompanion
    if DC and g then
        local ok, list = pcall(DC.Quests, DC, g, false)
        if ok then
            local n = DC.Count(list)
            quests = (n.take or 0) + (n.log or 0) + (n.ready or 0)
        end
    end
    local DG = E.DungeonGear
    if DG and g and E:GetSetting("lootWishlist") ~= false then wishes = #DG:InDungeon(tonumber(g.instanceId)) end
    return quests, wishes
end

local STATUS_TEXT = { done = L["done"], next = L["next"], past = L["you've outgrown it"] }

function DI:PlanRows()
    local out, level, runs = {}, DD.Level(), SavedRuns()
    local byId = DD:Walkthroughs()
    for i, e in ipairs(PlanList()) do
        local g = byId[e.iid]
        local state = DI.PlanStatus(e, runs, level, g)
        local text = STATUS_TEXT[state] or ""
        if state == "later" then text = (L["from level %d"]):format(tonumber(g.minLevel) or 0) end
        local range = (g and g.minLevel and g.maxLevel) and (" (%d-%d)"):format(g.minLevel, g.maxLevel) or ""
        out[#out + 1] = { index = i, entry = e, guide = g, state = state,
            text = ("%d. %s%s: %s"):format(i, e.name or (g and Name(g)) or "?", range, text) }
    end
    return out
end

-- The first planned dungeon to run now.
function DI:NextPlanned()
    for _, r in ipairs(self:PlanRows()) do
        if r.state == "next" and r.guide then return r end
    end
end

function DI:AddToPlan(g)
    if not g then return false, "none" end
    return DI.PlanAdd(PlanList(), g.instanceId, Name(g), Now())
end

function DI:SuggestToPlan()
    local planned = {}
    for _, e in ipairs(PlanList()) do planned[e.iid] = true end
    local added = {}
    for _, c in ipairs(DI.Suggest(self:Candidates(), DD.Level(), planned)) do
        if DI.PlanAdd(PlanList(), c.iid, c.name, Now()) then added[#added + 1] = c.name end
    end
    return added
end

local function ShowPlan()
    local rows = DI:PlanRows()
    if #rows == 0 then
        return Say(L["your dungeon plan is empty. /ag dungeonplan suggest fills it for your level, /ag dungeonplan add <dungeon> adds one."])
    end
    Say(L["your dungeon plan:"])
    for _, r in ipairs(rows) do AetherGuide.Out("  " .. r.text) end
end

-- The plan's words for /ag dungeonplan. Returns true when it handled them.
function DI:PlanCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = Lower(word)
    local list = PlanList()
    if word == "list" then ShowPlan() return true end
    if word == "add" then
        local g = DI.Guide(arg)
        if not g then Say(arg ~= "" and (L["no dungeon called %s."]):format(arg) or L["which dungeon? Type /ag dungeonplan add <dungeon>."]) return true end
        local ok, why = self:AddToPlan(g)
        if ok then Say((L["%s is on your dungeon plan."]):format(Name(g)))
        elseif why == "already" then Say((L["%s is already on your dungeon plan."]):format(Name(g)))
        else Say((L["your dungeon plan is full (%d). Remove one first."]):format(DI.PLAN_MAX)) end
        return true
    end
    if word == "remove" or word == "up" or word == "down" or word == "done" then
        local i = tonumber(arg)
        if not (i and list[i]) then Say(L["which one? Give its number from /ag dungeonplan list."]) return true end
        if word == "remove" then DI.PlanRemove(list, i)
        elseif word == "up" then DI.PlanMove(list, i, -1)
        elseif word == "down" then DI.PlanMove(list, i, 1)
        else list[i].done = not list[i].done or nil end
        ShowPlan()
        return true
    end
    if word == "suggest" then
        local added = self:SuggestToPlan()
        if #added == 0 then Say(L["nothing to add: the dungeons for your level are on your plan already."])
        else Say((L["added to your dungeon plan: %s."]):format(table.concat(added, ", "))) end
        ShowPlan()
        return true
    end
    if word == "clear" then
        if AetherGuideCharDB then AetherGuideCharDB.dungeonPlanList = {} end
        Say(L["your dungeon plan was cleared."])
        return true
    end
    return false
end

E.ActivityPages.dplan = function(_, rows, open)
    local list = DI:PlanRows()
    Row(rows, (L["Your dungeon plan (%d of %d)"]):format(#list, DI.PLAN_MAX))
    if #list == 0 then Row(rows, L["Empty. Click below for dungeons at your level, or /ag dungeonplan add <dungeon>."]) end
    local level = DD.Level()
    for _, r in ipairs(list) do
        local iid = r.entry.iid
        local text = r.text
        if r.guide and r.state ~= "done" then
            local q, w = DI:Worth(r.guide)
            local m = DI:RunTime(r.guide)
            local parts = {}
            if q > 0 then parts[#parts + 1] = (L["%d quests"]):format(q) end
            if w > 0 then parts[#parts + 1] = (L["%d wishlist drops"]):format(w) end
            if m then parts[#parts + 1] = (L["about %s"]):format(Format(m)) end
            if #parts > 0 then text = text .. " - " .. table.concat(parts, ", ") end
        end
        Row(rows, text, function() open("instance:" .. iid) end, L["Open its page in the instance knowledge center."])
    end
    Row(rows, (L["Suggest dungeons for level %d"]):format(level), function() DI:SuggestToPlan(); open("dplan") end)
    Row(rows, L["Change it: /ag dungeonplan add <dungeon>, up, down, done or remove <number>, clear"])
end

---------------------------------------------------------------------------
-- 7053 Dungeon encounter timeline
---------------------------------------------------------------------------
-- The roster in walkthrough order against your runs. Pure.
-- Returns { rows = { { index, name, kills, timed, median, fastest } },
-- runs, median (run seconds) }.
function DI.Timeline(names, runs)
    local rows, byName = {}, {}
    for i, n in ipairs(names or {}) do
        rows[i] = { index = i, name = n, kills = 0, times = {} }
        byName[Lower(n)] = rows[i]
    end
    local durations = {}
    for _, r in ipairs(runs or {}) do
        durations[#durations + 1] = tonumber(r.seconds)
        for k, b in ipairs(type(r.bosses) == "table" and r.bosses or {}) do
            local row = byName[Lower(b)]
            if row then
                row.kills = row.kills + 1
                local t = type(r.times) == "table" and tonumber(r.times[k])
                if t then row.times[#row.times + 1] = t end
            end
        end
    end
    for _, row in ipairs(rows) do
        row.timed = #row.times
        row.median = DI.Median(row.times)
        for _, t in ipairs(row.times) do if not row.fastest or t < row.fastest then row.fastest = t end end
        row.times = nil
    end
    return { rows = rows, runs = #(runs or {}), median = DI.Median(durations) }
end

-- Bosses you usually kill out of the walkthrough's order: { { a, b } } (b
-- before a). Pure on a timeline.
function DI.OutOfOrder(t)
    local out, last = {}, nil
    for _, row in ipairs(t.rows) do
        if row.median then
            if last and row.median < last.median then out[#out + 1] = { last.name, row.name } end
            if not last or row.median >= last.median then last = row end
        end
    end
    return out
end

-- This run against the timeline: seconds ahead (negative) or behind, from
-- the last boss down with a usual time. cur = { bosses, times }. Pure.
function DI.Pace(t, cur)
    if type(cur) ~= "table" or type(cur.times) ~= "table" then return nil end
    local byName = {}
    for _, row in ipairs(t.rows) do byName[Lower(row.name)] = row end
    local diff, name
    for k, b in ipairs(cur.bosses or {}) do
        local row, at = byName[Lower(b)], tonumber(cur.times[k])
        if row and row.median and at then diff, name = at - row.median, row.name end
    end
    return diff, name
end

-- The timeline as lines. Pure (fmt formats seconds).
function DI.TimelineLines(t, fmt, cur, details)
    fmt = fmt or Format
    local out = { L["Order from the walkthrough (checked data); times from your own runs."] }
    for _, row in ipairs(t.rows) do
        local text
        if row.median then
            text = (L["%d. %s: about %s into the run (%d of your runs, fastest %s)"]):format(row.index, row.name,
                fmt(row.median), row.timed, fmt(row.fastest))
        elseif row.kills > 0 then
            text = (L["%d. %s: killed in %d of your runs, no times noted"]):format(row.index, row.name, row.kills)
        else
            text = (L["%d. %s: not in your saved runs"]):format(row.index, row.name)
        end
        out[#out + 1] = text
    end
    for i, pair in ipairs(DI.OutOfOrder(t)) do
        if i > 3 then break end
        out[#out + 1] = (L["You usually kill %s before %s."]):format(pair[2], pair[1])
    end
    if t.median then
        out[#out + 1] = (L["Your runs here end after about %s (%d runs)."]):format(fmt(t.median), t.runs)
    elseif t.runs == 0 then
        out[#out + 1] = L["No saved runs here yet."]
    end
    local diff, name = DI.Pace(t, cur)
    if diff then
        if math.abs(diff) < 30 then
            out[#out + 1] = (L["This run: on your usual pace at %s."]):format(name)
        elseif diff < 0 then
            out[#out + 1] = (L["This run: about %s ahead of your usual pace at %s."]):format(fmt(-diff), name)
        else
            out[#out + 1] = (L["This run: about %s behind your usual pace at %s."]):format(fmt(diff), name)
        end
    end
    if details == false then out[#out + 1] = L["Turn on Dungeon run details in the settings to note boss times."] end
    return out
end

function DI:TimelineFor(g)
    local names = {}
    for _, b in ipairs(g.bosses or {}) do names[#names + 1] = b.name or "?" end
    local t = DI.Timeline(names, DI.RunsFor(SavedRuns(), g.instanceId, Name(g)))
    local RH = E.RunHistory
    local cur
    local live = RH and RH.run
    if live and (tonumber(live.instanceId) == tonumber(g.instanceId) or Lower(live.name) == Lower(Name(g))) then cur = live end
    return DI.TimelineLines(t, Format, cur, RH and RH.Details and RH.Details() or false)
end

E.ActivityPages.timeline = function(page, rows, open)
    local iid = tonumber(tostring(page):match("^timeline:(%d+)"))
    local g = iid and DD:Walkthroughs()[iid] or DD:Current()
    if not g then Row(rows, L["Pick a dungeon walkthrough first."]) return end
    Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. g.instanceId) end)
    Row(rows, (L["Encounter timeline for %s"]):format(Name(g)))
    for _, line in ipairs(DI:TimelineFor(g)) do Row(rows, line) end
end

---------------------------------------------------------------------------
-- 7057 Dungeon efficiency analytics
---------------------------------------------------------------------------
-- Your runs per dungeon, compared. roster(iid, name) -> boss count or nil.
-- Runs are newest first (as RunHistory keeps them). Pure.
-- { { name, iid, runs, best, median, coverage, fullRate, deaths, perHour, trend, wished } },
-- most bosses an hour first.
DI.RECENT = 3
function DI.Efficiency(runs, roster)
    local by, order = {}, {}
    for _, e in ipairs(runs or {}) do
        if type(e) == "table" and tonumber(e.seconds) and e.seconds > 0 then
            local key = e.instanceId and ("#" .. tostring(e.instanceId)) or Lower(e.name)
            local s = by[key]
            if not s then
                s = { name = e.name or "?", iid = tonumber(e.instanceId), list = {} }
                by[key] = s
                order[#order + 1] = s
            end
            s.list[#s.list + 1] = e
        end
    end
    local out = {}
    for _, s in ipairs(order) do
        local secs, total, bosses, full, deaths, covered, coverN, wished = {}, 0, 0, 0, 0, 0, 0, 0
        local n = roster and roster(s.iid, s.name)
        for _, e in ipairs(s.list) do
            secs[#secs + 1] = e.seconds
            total = total + e.seconds
            local k = type(e.bosses) == "table" and #e.bosses or 0
            bosses = bosses + k
            if e.full then full = full + 1 end
            deaths = deaths + (tonumber(e.deaths) or 0)
            wished = wished + (type(e.wished) == "table" and #e.wished or 0)
            if n and n > 0 then covered, coverN = covered + math.min(1, k / n), coverN + 1 end
        end
        local runsN = #s.list
        local r = { name = s.name, iid = s.iid, runs = runsN, median = DI.Median(secs), fullRate = full / runsN,
            deaths = deaths / runsN, perHour = bosses * 3600 / total, wished = wished,
            coverage = coverN > 0 and covered / coverN or nil }
        for _, v in ipairs(secs) do if not r.best or v < r.best then r.best = v end end
        if runsN >= DI.RECENT + 2 then
            local recent, earlier = {}, {}
            for i, v in ipairs(secs) do if i <= DI.RECENT then recent[#recent + 1] = v else earlier[#earlier + 1] = v end end
            r.trend = DI.Median(recent) - DI.Median(earlier)
        end
        out[#out + 1] = r
    end
    table.sort(out, function(a, b)
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return a.name < b.name
    end)
    return out
end

-- The analytics as lines. Pure.
function DI.EfficiencyLines(list, fmt)
    fmt = fmt or Format
    local out = {}
    if #list == 0 then return { L["no dungeon runs saved yet. They're noted as you run them."] } end
    out[#out + 1] = L["From your own saved runs; most bosses an hour first."]
    for _, r in ipairs(list) do
        local parts = { (L["%d runs, usually %s, best %s"]):format(r.runs, fmt(r.median), fmt(r.best)) }
        if r.coverage then parts[#parts + 1] = (L["%d%% of the bosses"]):format(math.floor(r.coverage * 100 + 0.5)) end
        parts[#parts + 1] = (L["%d%% full clears"]):format(math.floor(r.fullRate * 100 + 0.5))
        parts[#parts + 1] = (L["%.1f deaths a run"]):format(r.deaths)
        parts[#parts + 1] = (L["%d bosses an hour"]):format(math.floor(r.perHour + 0.5))
        if r.wished > 0 then parts[#parts + 1] = (L["%d wishlist drops"]):format(r.wished) end
        out[#out + 1] = ("%s: %s"):format(r.name, table.concat(parts, ", "))
        if r.trend and math.abs(r.trend) >= 60 then
            out[#out + 1] = "    " .. (r.trend < 0 and (L["Getting faster: your last %d runs took about %s less."]):format(DI.RECENT, fmt(-r.trend))
                or (L["Getting slower: your last %d runs took about %s more."]):format(DI.RECENT, fmt(r.trend)))
        end
    end
    return out
end

local function Roster(iid, name)
    local g = (iid and DD:Walkthroughs()[iid]) or DD:GuideFor(name)
    return g and type(g.bosses) == "table" and #g.bosses or nil
end
DI.Roster = Roster

function DI:EfficiencyLinesNow()
    return DI.EfficiencyLines(DI.Efficiency(SavedRuns(), Roster), Format)
end

E.ActivityPages.dstats = function(_, rows, open)
    Row(rows, L["Dungeon efficiency"])
    for _, line in ipairs(DI:EfficiencyLinesNow()) do Row(rows, line) end
    Row(rows, L["Your dungeon runs"], function() open("runs") end)
end

-- /ag runs timeline and /ag runs stats (RunHistory.lua hands them here).
function DI:RunsCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = Lower(word)
    if word == "timeline" then
        DD:Extras(true)
        local g = DI.Guide(arg)
        if not g then Say(L["which dungeon? Type /ag runs timeline <dungeon>."]) return true end
        Say((L["encounter timeline for %s:"]):format(Name(g)))
        for _, line in ipairs(self:TimelineFor(g)) do AetherGuide.Out("  " .. line) end
        return true
    end
    if word == "stats" then
        DD:Extras(true)
        Say(L["dungeon efficiency:"])
        for _, line in ipairs(self:EfficiencyLinesNow()) do AetherGuide.Out("  " .. line) end
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- 7056 Dungeon loot acquisition planner
---------------------------------------------------------------------------
-- Raid bosses list their own drops (boss.loot in the Endgame pack's raid
-- walkthroughs): { [itemId] = { { iid, npc } } }, kept until the guide list changes.
local raidLoot = { rev = false, index = {} }
function DI.RaidLootIndex()
    local rev = E.registryRevision
    if raidLoot.rev == rev and rev ~= nil then return raidLoot.index end
    local index = {}
    for iid, g in pairs(DD:Walkthroughs()) do
        for _, b in ipairs(g.bosses or {}) do
            local npc = tonumber(b.npcId) or 0
            for _, id in ipairs(type(b.loot) == "table" and b.loot or {}) do
                if type(id) == "number" then
                    index[id] = index[id] or {}
                    table.insert(index[id], { iid, npc })
                end
            end
        end
    end
    raidLoot.rev, raidLoot.index = rev, index
    return index
end

-- Every listed place an item drops: { { iid, npc } }, each once.
function DI.SourcesFor(id)
    local out, seen = {}, {}
    local function add(src)
        local key = tostring(src[1]) .. ":" .. tostring(src[2])
        if not seen[key] then seen[key] = true; out[#out + 1] = { src[1], src[2] } end
    end
    for _, src in ipairs(DD:Sources(id)) do add(src) end
    for _, src in ipairs(DI.RaidLootIndex()[tonumber(id)] or {}) do add(src) end
    return out
end

-- The order of runs that gets the most wanted items. Greedy: the instance
-- with the most items still wanted goes next (ties: one for your level, a
-- shorter run, a lower ID). wants = { { id, sources = { { iid, npc } } } };
-- info(iid) -> { name, minLevel, minutes, order = { [npc] = index }, size } or nil.
-- Returns steps { { iid, items = { { id, npc } }, bosses, deepest } } and the
-- items no data places. Pure.
function DI.LootPlan(wants, info, level)
    local left, unplaced = {}, {}
    for _, w in ipairs(wants or {}) do
        if type(w.sources) == "table" and #w.sources > 0 then left[w.id] = w else unplaced[#unplaced + 1] = w.id end
    end
    table.sort(unplaced)
    local steps = {}
    while next(left) do
        local count = {}
        for _, w in pairs(left) do
            local seen = {}
            for _, src in ipairs(w.sources) do
                if not seen[src[1]] then seen[src[1]] = true; count[src[1]] = (count[src[1]] or 0) + 1 end
            end
        end
        local best, bestKey
        for iid, n in pairs(count) do
            local i = info(iid) or {}
            local suits = (tonumber(i.minLevel) or 1) <= (level or 60) + DI.LOOT_AHEAD
            local key = { n, suits and 1 or 0, -(tonumber(i.minutes) or 1e9), -iid }
            local better = not bestKey
            if not better then
                for k = 1, 4 do
                    if key[k] ~= bestKey[k] then better = key[k] > bestKey[k]; break end
                end
            end
            if better then best, bestKey = iid, key end
        end
        if not best then break end
        local i = info(best) or {}
        local step = { iid = best, items = {}, bosses = 0, name = i.name, minLevel = i.minLevel, minutes = i.minutes, size = i.size }
        local npcs = {}
        local ids = {}
        for id in pairs(left) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local w = left[id]
            for _, src in ipairs(w.sources) do
                if src[1] == best then
                    step.items[#step.items + 1] = { id = id, npc = src[2] }
                    if src[2] ~= 0 and not npcs[src[2]] then npcs[src[2]] = true; step.bosses = step.bosses + 1 end
                    local o = i.order and i.order[src[2]]
                    if o and (not step.deepest or o > step.deepest) then step.deepest = o end
                    left[id] = nil
                    break
                end
            end
        end
        steps[#steps + 1] = step
    end
    return steps, unplaced
end

function DI:Wants()
    local out = {}
    local DG = E.DungeonGear
    if not DG then return out end
    local ids = {}
    for id in pairs(DG.Wishes()) do if tonumber(id) then ids[#ids + 1] = tonumber(id) end end
    table.sort(ids)
    for _, id in ipairs(ids) do out[#out + 1] = { id = id, sources = DI.SourcesFor(id) } end
    return out
end

function DI.Info(iid)
    local g = DD:Walkthroughs()[iid]
    if not g then return { name = DD:DungeonName(iid) } end
    local order = {}
    for k, b in ipairs(g.bosses or {}) do if tonumber(b.npcId) then order[tonumber(b.npcId)] = k end end
    local m = DI:RunTime(g)
    return { name = Name(g), minLevel = tonumber(g.minLevel), minutes = m and m / 60 or nil, order = order,
        size = #(g.bosses or {}), raid = DI.IsRaid(g) }
end

function DI:LootPlanNow()
    return DI.LootPlan(self:Wants(), DI.Info, DD.Level())
end

-- The plan as lines. Pure (name(id) -> item name, boss(iid, npc) -> name).
function DI.LootPlanLines(steps, unplaced, level, name, boss)
    local out = {}
    for k, s in ipairs(steps) do
        local names = {}
        for i = 1, math.min(4, #s.items) do
            local it = s.items[i]
            names[#names + 1] = ("%s (%s)"):format(name(it.id), boss(s.iid, it.npc))
        end
        local more = #s.items > 4 and (L[" (+%d more)"]):format(#s.items - 4) or ""
        out[#out + 1] = (L["%d. %s: %d of your items: %s%s"]):format(k, s.name or "?", #s.items, table.concat(names, ", "), more)
        local extra = {}
        if s.deepest and s.size then extra[#extra + 1] = (L["as far as boss %d of %d"]):format(s.deepest, s.size) end
        if s.minutes then extra[#extra + 1] = (L["about %s from your runs"]):format(Format(s.minutes * 60)) end
        if s.minLevel and level and s.minLevel > level + DI.LOOT_AHEAD then extra[#extra + 1] = (L["from level %d"]):format(s.minLevel) end
        if #extra > 0 then out[#out + 1] = "    " .. table.concat(extra, ", ") end
    end
    if #unplaced > 0 then
        local names = {}
        for i = 1, math.min(4, #unplaced) do names[i] = name(unplaced[i]) end
        out[#out + 1] = (L["No dungeon in the data drops: %s%s."]):format(table.concat(names, ", "),
            #unplaced > 4 and (L[" (+%d more)"]):format(#unplaced - 4) or "")
    end
    return out
end

local function ItemName(id) return E:ItemName(id) or ("#" .. tostring(id)) end
local function BossName(iid, npc) return DD:BossName(iid, npc) end

function DI:ShowLootPlan()
    DD:Extras(true)
    local steps, unplaced = self:LootPlanNow()
    if #steps == 0 and #unplaced == 0 then
        return Say(L["your loot wishlist is empty. /ag wishlist auto fills it with upgrades from the dungeons at your level."])
    end
    Say(L["the runs that get your wishlist, best first:"])
    for _, line in ipairs(DI.LootPlanLines(steps, unplaced, DD.Level(), ItemName, BossName)) do AetherGuide.Out("  " .. line) end
end

E.ActivityPages.lootplan = function(_, rows, open)
    DD:Extras(true)
    local steps, unplaced = DI:LootPlanNow()
    Row(rows, L["Loot plan: the runs that get your wishlist"])
    if #steps == 0 and #unplaced == 0 then Row(rows, L["Your loot wishlist is empty: /ag wishlist auto or /ag wishlist add <item>."]) return end
    local lines = DI.LootPlanLines(steps, unplaced, DD.Level(), ItemName, BossName)
    local k = 0
    for _, line in ipairs(lines) do
        local step
        if not line:find("^    ") then k = k + 1; step = steps[k] end
        local iid = step and step.iid
        Row(rows, line, iid and function() open("instance:" .. iid) end or nil)
    end
    Row(rows, L["Each item is counted once, at the first run that has it."])
end

---------------------------------------------------------------------------
-- 7060 Instance knowledge center
---------------------------------------------------------------------------
local function ZoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local n = type(info) == "table" and E.Plain(info.name) or nil
    return type(n) == "string" and n or nil
end

-- Every listed drop of a boss: the pack's loot rows and references, then
-- the raid walkthrough's own list.
function DI.BossDrops(g, b)
    local out, seen = {}, {}
    for _, id in ipairs(DD:BossItems(tonumber(g.instanceId), b.npcId)) do seen[id] = true; out[#out + 1] = id end
    for _, id in ipairs(type(b.loot) == "table" and b.loot or {}) do
        if type(id) == "number" and not seen[id] then seen[id] = true; out[#out + 1] = id end
    end
    return out
end

-- The overview lines for a dungeon or raid.
function DI:Overview(g)
    local out = {}
    local lo, hi = tonumber(g.minLevel), tonumber(g.maxLevel)
    if DI.IsRaid(g) then
        out[#out + 1] = (L["Raid for %d players, level %d."]):format(tonumber(g.raidSize) or 40, lo or 60)
    elseif lo and hi then
        out[#out + 1] = (L["Levels %d to %d; you're %d."]):format(lo, hi, DD.Level())
    end
    local en = type(g.entrance) == "table" and g.entrance
    if en and tonumber(en.x) and tonumber(en.y) then
        local zone = ZoneName(tonumber(en.zoneMapId))
        out[#out + 1] = zone and (L["Entrance: %s %.1f, %.1f"]):format(zone, en.x, en.y)
            or (L["Entrance: %.1f, %.1f"]):format(en.x, en.y)
    end
    local names = {}
    for _, b in ipairs(g.bosses or {}) do names[#names + 1] = b.name or "?" end
    if #names > 0 then out[#out + 1] = (L["Bosses (%d): %s."]):format(#names, table.concat(names, ", ")) end
    local floors = E.DungeonAtlas and E.DungeonAtlas.Floors(tonumber(g.instanceId))
    if floors then
        local n = 0
        for _, r in ipairs(floors) do n = n + #(r.floors or {}) end
        out[#out + 1] = (L["Floor maps: %d."]):format(n)
    end
    local m, runs = DI:RunTime(g)
    if m then out[#out + 1] = (L["Your runs: %d, usually %s."]):format(runs, Format(m)) end
    return out
end

-- The mechanics: tips, each boss's tactics for everyone, tank notes and
-- level 60 notes. Pure on the guide and the pack's notes.
function DI.MechanicsLines(g, x)
    local out = {}
    for _, t in ipairs(g.tips or {}) do
        local text = type(t) == "table" and t.text or t
        if type(text) == "string" then out[#out + 1] = text end
    end
    for _, b in ipairs(g.bosses or {}) do
        local tac = type(b.tactics) == "table" and b.tactics
        if tac and type(tac.all) == "string" then out[#out + 1] = ("%s: %s"):format(b.name or "?", tac.all) end
    end
    local iid = tonumber(g.instanceId)
    for _, line in ipairs(x and x.tank and x.tank[iid] or {}) do
        if type(line) == "string" then out[#out + 1] = (L["For tanks: %s"]):format(line) end
    end
    local master = x and x.master and x.master[iid]
    for _, line in ipairs(master and master.lines or {}) do
        if type(line) == "string" then out[#out + 1] = (L["At 60: %s"]):format(line) end
    end
    return out
end

function DI:Dungeons()
    local list = {}
    for iid, g in pairs(DD:Walkthroughs()) do list[#list + 1] = { iid = iid, guide = g, raid = DI.IsRaid(g), level = tonumber(g.minLevel) or 99 } end
    table.sort(list, function(a, b)
        if a.raid ~= b.raid then return not a.raid end
        if a.level ~= b.level then return a.level < b.level end
        return Name(a.guide) < Name(b.guide)
    end)
    return list
end

function DI:InstanceRows(g, rows, open)
    local iid = tonumber(g.instanceId)
    Row(rows, (L["Instance: %s"]):format(Name(g)))
    for _, line in ipairs(self:Overview(g)) do Row(rows, "  " .. line) end
    local x = DD:Extras()
    if E.DungeonAtlas and E.DungeonAtlas.Floors(iid) then
        Row(rows, L["Floor maps, floor by floor"], function() open("atlas:" .. iid) end)
    end
    Row(rows, L["Bosses (click one for its card)"])
    local WT, DG = E.Walkthrough, E.DungeonGear
    for i, b in ipairs(g.bosses or {}) do
        local text = ("  %d. %s"):format(i, b.name or "?")
        if WT and WT:IsKilled(g, i) then text = text .. " " .. L["(down)"] end
        local wish = DG and E:GetSetting("lootWishlist") ~= false and #DG:ForBoss(iid, b.npcId) or 0
        if wish > 0 then text = text .. " " .. (L["(%d on your wishlist)"]):format(wish) end
        local idx = i
        Row(rows, text, function() open("card:" .. iid .. ":" .. idx) end)
    end
    local DC = E.DungeonCompanion
    if DC then
        local ok, quests = pcall(DC.Quests, DC, g, false)
        local n = ok and DC.Count(quests) or { total = 0 }
        Row(rows, (L["Quests: %d for you (checklist)"]):format(n.total or 0), function() open("checklist:" .. iid) end)
    end
    local drops = 0
    for _, b in ipairs(g.bosses or {}) do drops = drops + #DI.BossDrops(g, b) end
    local wishes = DG and #DG:InDungeon(iid) or 0
    Row(rows, (L["Loot: %d listed drops, %d on your wishlist"]):format(drops, wishes), function() open("iloot:" .. iid) end)
    local mech = DI.MechanicsLines(g, x)
    Row(rows, (L["Mechanics and tips (%d)"]):format(#mech), function() open("mechanics:" .. iid) end)
    Row(rows, L["Preparation"])
    if E.ActivityPages.briefing then Row(rows, "  " .. L["Briefing"], function() open("briefing:" .. iid) end) end
    if E.ActivityPages.roleready then Row(rows, "  " .. L["Role readiness: tank, healer, damage"], function() open("roleready:" .. iid) end) end
    if E.ActivityPages.bring then Row(rows, "  " .. L["What to bring"], function() open("bring:" .. iid) end) end
    Row(rows, L["Your record"])
    Row(rows, "  " .. L["Encounter timeline"], function() open("timeline:" .. iid) end)
    Row(rows, "  " .. L["Dungeon efficiency"], function() open("dstats") end)
    if DI.IsRaid(g) and E.ActivityPages.raidj then
        Row(rows, "  " .. L["Raid journal"], function() open("raidj:" .. iid) end)
    end
    local planned = false
    for _, e in ipairs(PlanList()) do if e.iid == iid then planned = true end end
    if not planned and not DI.IsRaid(g) then
        Row(rows, L["Add to your dungeon plan"], function() DI:AddToPlan(g); open("dplan") end)
    end
    -- 8.1: the mastery pages (InstanceMastery.lua).
    if E.InstanceMastery then E.InstanceMastery:InstanceRows(g, rows, open) end
end

E.ActivityPages.instance = function(page, rows, open)
    DD:Extras(true)
    local iid = tonumber(tostring(page):match("^instance:(%d+)"))
    local g = iid and DD:Walkthroughs()[iid]
    if g then return DI:InstanceRows(g, rows, open) end
    local list = DI:Dungeons()
    if #list == 0 then Row(rows, L["The dungeon walkthroughs come with the Dungeons and classes pack."]) return end
    Row(rows, L["Instance knowledge center: pick a dungeon or raid"])
    local cur = DD:Current()
    for _, d in ipairs(list) do
        local g2 = d.guide
        local text = Name(g2)
        if d.raid then text = text .. " " .. L["(raid)"]
        elseif g2.minLevel and g2.maxLevel then text = ("%s (%d-%d)"):format(text, g2.minLevel, g2.maxLevel) end
        if cur == g2 then text = text .. " " .. L["- your dungeon now"] end
        local id = d.iid
        Row(rows, text, function() open("instance:" .. id) end)
    end
end

E.ActivityPages.iloot = function(page, rows, open)
    local iid = tonumber(tostring(page):match("^iloot:(%d+)"))
    local g = iid and DD:Walkthroughs()[iid]
    if not g then Row(rows, L["Pick a dungeon walkthrough first."]) return end
    DD:Extras(true)
    Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. iid) end)
    Row(rows, (L["Loot in %s, boss by boss (wishlist drops marked)"]):format(Name(g)))
    local DG = E.DungeonGear
    local any = false
    for i, b in ipairs(g.bosses or {}) do
        local drops = DI.BossDrops(g, b)
        if #drops > 0 then
            any = true
            Row(rows, ("%d. %s"):format(i, b.name or "?"))
            for _, id in ipairs(drops) do
                local n = ItemName(id)
                if DG and DG:IsWished(id) then n = n .. " " .. L["(wishlist)"] end
                Row(rows, "    " .. n)
            end
        end
    end
    if not any then Row(rows, L["No drops listed for this instance yet."]) end
    Row(rows, L["Plan the runs for your wishlist"], function() open("lootplan") end)
end

E.ActivityPages.mechanics = function(page, rows, open)
    local iid = tonumber(tostring(page):match("^mechanics:(%d+)"))
    local g = iid and DD:Walkthroughs()[iid]
    if not g then Row(rows, L["Pick a dungeon walkthrough first."]) return end
    Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. iid) end)
    Row(rows, (L["Mechanics and tips for %s"]):format(Name(g)))
    local lines = DI.MechanicsLines(g, DD:Extras(true))
    if #lines == 0 then Row(rows, L["No tips for this instance yet."]) end
    for _, line in ipairs(lines) do Row(rows, line) end
    Row(rows, L["Boss cards: what each role does"], function() open("cards:" .. iid) end)
end

E:RegisterSlash("instance", function(rest)
    rest = Trim(rest)
    -- 8.1: /ag instance tree|learn|loot|quests|routes|roles|supplies|journal|mastery|raidprep (InstanceMastery.lua).
    if E.InstanceMastery and E.InstanceMastery:Command(rest) then return end
    DD:Extras(true)
    local g = DI.Guide(rest)
    if rest ~= "" and not g then return Say((L["no dungeon called %s."]):format(rest)) end
    Open(g and ("instance:" .. g.instanceId) or "instance")
end, L["everything about a dungeon or raid in one place: maps, bosses, quests, loot, tips and preparation (/ag instance [dungeon])"])

---------------------------------------------------------------------------
-- Knowledge providers: "dungeon" and "boss"
---------------------------------------------------------------------------
local function Matches(text, query)
    local t = Lower(text)
    return t ~= "" and (t:find(query, 1, true) ~= nil or t:gsub("^the ", ""):find(query, 1, true) ~= nil)
end

E:RegisterKnowledgeProvider("dungeon", {
    search = function(query, limit)
        local out = {}
        for iid, g in pairs(DD:Walkthroughs()) do
            if Matches(Name(g), query) or Matches(g.title, query) then
                local detail
                if DI.IsRaid(g) then detail = (L["Raid, %d bosses"]):format(#(g.bosses or {}))
                elseif g.minLevel and g.maxLevel then detail = (L["Levels %d to %d, %d bosses"]):format(g.minLevel, g.maxLevel, #(g.bosses or {})) end
                out[#out + 1] = { kind = "dungeon", id = iid, title = Name(g), detail = detail, command = "/ag instance " .. Name(g) }
                if #out >= (limit or 20) then break end
            end
        end
        return out
    end,
    inspect = function(id)
        local g = DD:Walkthroughs()[tonumber(id)]
        return g and DI:Overview(g) or nil
    end,
})

E:RegisterKnowledgeProvider("boss", {
    search = function(query, limit)
        local out = {}
        for iid, g in pairs(DD:Walkthroughs()) do
            for i, b in ipairs(g.bosses or {}) do
                if Matches(b.name, query) or Matches(b.encounterName, query) then
                    out[#out + 1] = { kind = "boss", id = iid .. ":" .. i, title = b.name or "?",
                        detail = (L["Boss in %s"]):format(Name(g)), command = "/ag encounter prep " .. (b.name or "") }
                    if #out >= (limit or 20) then return out end
                end
            end
        end
        return out
    end,
    inspect = function(id)
        local iid, i = tostring(id):match("^(%d+):(%d+)$")
        local g = iid and DD:Walkthroughs()[tonumber(iid)]
        if not (g and E.DungeonAtlas) then return nil end
        return (E.DungeonAtlas:Card(g, tonumber(i)))
    end,
})

---------------------------------------------------------------------------
-- Opportunities for the Adventure Director
---------------------------------------------------------------------------
-- The next dungeon on your plan. Its time is from your runs, or an
-- estimate (verified = false) when you have none there.
DI.GUESS_MINUTES = 45
E:RegisterOpportunitySource("dungeonPlan", function()
    local r = DI:NextPlanned()
    if not r then return {} end
    local g = r.guide
    local q, w = DI:Worth(g)
    local m = DI:RunTime(g)
    local why = L["Next on your dungeon plan."]
    if q > 0 or w > 0 then why = why .. " " .. (L["%d quests and %d wishlist drops there."]):format(q, w) end
    return { {
        id = "dungeonPlan:" .. g.instanceId, kind = "dungeon", title = (L["Run %s"]):format(Name(g)), why = why,
        minutes = m and m / 60 or DI.GUESS_MINUTES, difficulty = 2, verified = m ~= nil,
        reward = math.min(1, 0.4 + 0.1 * q + 0.1 * w), relevance = 0.9,
        command = "/ag instance " .. Name(g),
    } }
end)

-- The run that gets the most of your wishlist, when it suits your level.
E:RegisterOpportunitySource("dungeonLoot", function(ctx)
    local level = tonumber(ctx and ctx.level) or DD.Level()
    local steps = DI.LootPlan(DI:Wants(), DI.Info, level)
    local s = steps[1]
    if not s or (s.minLevel and s.minLevel > level + DI.LOOT_AHEAD) then return {} end
    return { {
        id = "dungeonLoot:" .. s.iid, kind = "dungeon", title = (L["Run %s for %d wishlist drops"]):format(s.name or "?", #s.items),
        why = L["The run with the most of your loot wishlist."],
        minutes = s.minutes or DI.GUESS_MINUTES, difficulty = 2, verified = s.minutes ~= nil,
        reward = math.min(1, 0.4 + 0.15 * #s.items), relevance = 0.7,
        command = "/ag wishlist plan",
    } }
end)
