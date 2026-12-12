-- AetherGuide/PvPRank.lua
-- PvP rank planner (roadmap, 4.0; Battlegrounds pack). /ag rank shows your
-- rank, how far into it you are, and this week's and last week's honor, all
-- from the game. Each week's result is saved per character, so the planner
-- learns how far a week of your honor moves you, and /ag rank <n> says how
-- many weeks rank n takes at your pace and how much honor a week would get
-- you there sooner. Rank progress depends on how everyone on the realm did,
-- so these are estimates from your own weeks, never promises.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local PR = {}
Engine.PvPRank = PR

PR.KEEP = 26        -- weeks of history to keep
PR.TOP = 14         -- the highest rank

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Plain(v) return Engine.Plain(v) end
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local r = { pcall(fn, ...) }
    if not r[1] then return nil end
    for i = 2, #r do r[i] = Plain(r[i]) end
    return unpack(r, 2)
end
local function Now() return (time and time()) or 0 end

local function Store()
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB.pvpWeeks = AetherGuideCharDB.pvpWeeks or {}
    return AetherGuideCharDB.pvpWeeks
end

-- Where you stand now, from the game: { rank (0 = none, 1-14), name, progress (0-1),
-- pos (rank + progress), weekHonor, weekKills, lastHonor, lastStanding }.
function PR.Current()
    local id = Call(UnitPVPRank, "player")
    if type(id) ~= "number" then return nil end
    local name, number = Call(GetPVPRankInfo, id)
    local rank = type(number) == "number" and number > 0 and number or math.max(0, id - 4)
    local progress = Call(GetPVPRankProgress)
    progress = type(progress) == "number" and math.max(0, math.min(1, progress)) or 0
    local weekKills, weekHonor = Call(GetPVPThisWeekStats)
    local lastKills, _, lastHonor, lastStanding = Call(GetPVPLastWeekStats)
    return { rank = rank, name = type(name) == "string" and name or nil, progress = progress,
             pos = rank + (rank > 0 and progress or 0), weekHonor = weekHonor, weekKills = weekKills,
             lastHonor = lastHonor, lastKills = lastKills, lastStanding = lastStanding }
end

-- Save a new week when last week's numbers change (the weekly reset). Returns true when saved.
function PR.Record(list, cur, now)
    if not cur or type(cur.lastHonor) ~= "number" then return false end
    local last = list[#list]
    if last and last.lastHonor == cur.lastHonor and last.lastStanding == cur.lastStanding then
        last.pos = cur.pos -- same week: keep where the reset left you up to date
        return false
    end
    list[#list + 1] = { at = now, pos = cur.pos, lastHonor = cur.lastHonor, lastStanding = cur.lastStanding }
    while #list > PR.KEEP do table.remove(list, 1) end
    return true
end

-- What your saved weeks say. Pure: { weeks, gainPerWeek, honorPerWeek, gainPerHonor } or nil.
-- Each week's change in rank is paired with the honor that earned it.
function PR.Learn(list)
    local weeks, gain, honor = 0, 0, 0
    for i = 2, #(list or {}) do
        local a, b = list[i - 1], list[i]
        if type(a.pos) == "number" and type(b.pos) == "number" and type(b.lastHonor) == "number" then
            weeks, gain, honor = weeks + 1, gain + (b.pos - a.pos), honor + b.lastHonor
        end
    end
    if weeks == 0 then return nil end
    local out = { weeks = weeks, gainPerWeek = gain / weeks, honorPerWeek = honor / weeks }
    if gain > 0 and honor > 0 then out.gainPerHonor = gain / honor end
    return out
end

-- Weeks to reach `target` at your pace, and the honor a week to get there in
-- `inWeeks` (nil without enough history). Pure.
function PR.Plan(pos, target, learned, inWeeks)
    local need = target - pos
    if need <= 0 then return { done = true } end
    local out = { need = need }
    if learned and learned.gainPerWeek > 0 then out.weeks = math.ceil(need / learned.gainPerWeek) end
    if learned and learned.gainPerHonor and inWeeks and inWeeks > 0 then
        out.honorPerWeek = math.ceil(need / inWeeks / learned.gainPerHonor / 100) * 100
    end
    return out
end

function PR:Update()
    return PR.Record(Store(), PR.Current(), Now())
end

local function Num(n) return type(n) == "number" and tostring(math.floor(n + 0.5)) or "?" end

Engine:RegisterSlash("rank", function(rest)
    local cur = PR.Current()
    if not cur then return Say(L["the game doesn't give your PvP rank here."]) end
    PR:Update()
    if cur.rank > 0 then
        Say((L["rank %d (%s), %d%% of the way to the next."]):format(cur.rank, cur.name or "", math.floor(cur.progress * 100)))
    else
        Say(L["no PvP rank yet."])
    end
    AetherGuide.Out("  " .. (L["this week: %s honor, %s honorable kills."]):format(Num(cur.weekHonor), Num(cur.weekKills)))
    if type(cur.lastHonor) == "number" then
        AetherGuide.Out("  " .. (L["last week: %s honor, standing %s."]):format(Num(cur.lastHonor), Num(cur.lastStanding)))
    end
    local learned = PR.Learn(Store())
    local target = tonumber((rest or ""):match("(%d+)"))
    if not target then
        target = math.min(PR.TOP, math.floor(cur.pos) + 1)
        AetherGuide.Out("  " .. L["/ag rank <number> plans for a rank (1 to 14)."])
    end
    target = math.max(1, math.min(PR.TOP, target))
    local weeksWanted = tonumber((rest or ""):match("%d+%s+(%d+)")) or 4
    local plan = PR.Plan(cur.pos, target, learned, weeksWanted)
    if plan.done then return Say((L["you're already at rank %d or above."]):format(target)) end
    if not learned then
        return Say((L["rank %d: no full weeks saved yet. Each week's result is saved, so after the next weekly reset AetherGuide can estimate how long it takes you."]):format(target))
    end
    if plan.weeks then
        Say((L["rank %d: about %d weeks at your pace (about %s honor a week over %d saved weeks)."]):format(target, plan.weeks, Num(learned.honorPerWeek), learned.weeks))
    else
        Say((L["rank %d: your saved weeks didn't move you up, so there's no estimate yet. Rank progress drops a little in weeks you don't earn enough honor."]):format(target))
    end
    if plan.honorPerWeek then
        AetherGuide.Out("  " .. (L["to get there in %d weeks: about %s honor a week (/ag rank <rank> <weeks>)."]):format(weeksWanted, Num(plan.honorPerWeek)))
    end
    AetherGuide.Out("  " .. L["Estimates from your own weeks: rank progress also depends on how everyone on your realm did."])
end, L["your PvP rank and a plan to the next one (/ag rank <rank> <weeks>)"])

local events = AetherGuide:EventFrame("PvPRank")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
AetherGuide.SafeRegister(events, "PLAYER_PVP_RANK_CHANGED")
events:SetScript("OnEvent", Engine:Guard("pvpRank", function() PR:Update() end))
