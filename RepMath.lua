-- AetherGuide/RepMath.lua
-- Reputation planner (4.5, Endgame pack): turn-in math for Argent Dawn,
-- Timbermaw Hold, Cenarion Circle, Thorium Brotherhood and the Hydraxian
-- Waterlords. The pack's reputation guides carry, on each repeatable hand-in
-- stop, repTurnins = { { questId, factionId, rep, items = { { itemId, n } },
-- from, upTo } } (from/upTo: the standings, 1-8, it counts between) and, on
-- the guide, repQuests = { { questId, rep } } for the one-time quests.
-- With your standing from the game, it works out how many hand-ins (and items)
-- take you to the goal you set with /ag endgame, how much the one-time quests
-- you haven't done still give, and, for reputation you earn by killing (the
-- Hydraxian Waterlords in Molten Core), your pace this session.
-- The amount per hand-in is what you got last time (QuestLearn.lua) when you
-- have handed one in, else the pack's number from the data. A hand-in with no
-- amount in the data says so until you've done one.
--   /ag reps            every faction: standing, goal, quests left, hand-ins
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RM = {}
Engine.RepMath = RM

RM.FACTIONS = { 529, 576, 609, 59, 749 }
RM.NAMES = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
RM.WIDTH = { 36000, 3000, 3000, 3000, 6000, 12000, 21000, 1000 }
RM.MIN_PACE = 300 -- seconds of gains before a pace is shown

local function Plain(v) return Engine.Plain(v) end
local function Now() return (GetTime and GetTime()) or (time and time()) or 0 end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- Points from r ({ standing, current, maximum }) to the start of `goal`.
function RM.Left(r, goal)
    if not r or not goal then return nil end
    if r.standing >= goal then return 0 end
    if not (r.current and r.maximum) then return nil end
    local left = r.maximum - r.current
    for s = r.standing + 1, goal - 1 do left = left + RM.WIDTH[s] end
    return math.max(0, left)
end

-- One hand-in against a standing: { state, handins, items = { { id, need } }, stopsAt }.
-- state: "done" (at the goal), "locked" (needs row.from first), "capped" (no
-- longer counts at this standing), "unknown" (no amount yet) or "ok".
function RM.Plan(r, goal, row, gain)
    if not r or type(row) ~= "table" then return nil end
    goal = goal or 8
    if r.standing >= goal then return { state = "done" } end
    if row.from and r.standing < row.from then return { state = "locked", from = row.from } end
    local stop = math.min(goal, row.upTo or 8)
    if r.standing >= stop then return { state = "capped", stopsAt = row.upTo } end
    local left = RM.Left(r, stop)
    if not left then return nil end
    if not gain or gain <= 0 then return { state = "unknown", stopsAt = stop < goal and stop or nil } end
    local n = math.ceil(left / gain)
    local items = {}
    for _, it in ipairs(row.items or {}) do
        if type(it) == "table" and tonumber(it[1]) then
            items[#items + 1] = { id = tonumber(it[1]), need = n * (tonumber(it[2]) or 1) }
        end
    end
    return { state = "ok", handins = n, items = items, stopsAt = stop < goal and stop or nil }
end

-- 9.0 (9232): whole hand-ins (batches) for `left` points at `gain` each,
-- rounded up: { batches, rep, excess (over what's needed), items (per item
-- id: { id, need }), carried (whole batches in your bags), short (items
-- still to find, per id) }. per: { { itemId, n } }; have(id) -> count or nil.
-- Pure on its inputs.
function RM.Batches(left, gain, per, have)
    left, gain = tonumber(left), tonumber(gain)
    if not (left and gain and gain > 0) then return nil end
    local n = math.max(0, math.ceil(left / gain))
    local out = { batches = n, rep = n * gain, excess = n * gain - left, items = {} }
    local carried
    for _, it in ipairs(per or {}) do
        local id, k = tonumber(it[1]), tonumber(it[2]) or 1
        if id then
            local h = have and tonumber(have(id)) or nil
            out.items[#out.items + 1] = { id = id, need = n * k, have = h, short = h and math.max(0, n * k - h) or nil }
            if h then
                local b = math.floor(h / k)
                carried = carried and math.min(carried, b) or b
            else
                carried = -1
            end
        end
    end
    if carried and carried >= 0 then out.carried = math.min(carried, n) end
    return out
end

-- Reputation the one-time quests still give: sum of rep for quests not done.
function RM.QuestsLeft(list, isDone)
    local sum, n = 0, 0
    for _, q in ipairs(list or {}) do
        if type(q) == "table" and tonumber(q[1]) and not isDone(tonumber(q[1])) then
            sum, n = sum + (tonumber(q[2]) or 0), n + 1
        end
    end
    return sum, n
end

-- Pace from a session record { total, first, last }: points an hour, or nil.
function RM.Pace(rec, now)
    if type(rec) ~= "table" or not rec.first or (rec.total or 0) <= 0 then return nil end
    local span = (now or Now()) - rec.first
    if span < RM.MIN_PACE then return nil end
    return rec.total / span * 3600
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function RM.Read(factionId)
    if Engine.RepProgress and Engine.RepProgress.Read then return Engine.RepProgress.Read(factionId) end
    return nil
end

function RM.Goal(factionId)
    local G = Engine.Endgame
    return (G and G.Target and G:Target(factionId)) or 8
end

local function IsHuman()
    local _, race = nil, nil
    if UnitRace then _, race = UnitRace("player") end
    return Plain(race) == "Human"
end

-- Amount per hand-in: { n, learned } or nil.
function RM.Gain(row, factionName)
    local learned = AetherGuideDB and AetherGuideDB.questLearn and AetherGuideDB.questLearn[row.questId]
    if learned and type(learned.rep) == "table" and factionName and tonumber(learned.rep[factionName]) then
        return tonumber(learned.rep[factionName]), true
    end
    if not tonumber(row.rep) then return nil end
    -- Humans gain 10% more reputation (Diplomacy).
    local n = tonumber(row.rep)
    if IsHuman() then n = math.floor(n * 1.1) end
    return n, false
end

local function Count(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return nil end
    local ok, n = pcall(get, id, false)
    n = Plain(n)
    return ok and type(n) == "number" and n or nil
end

local function ItemName(id) return (Engine.ItemName and Engine:ItemName(id)) or ("#" .. tostring(id)) end

local function Done(q)
    if not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then return false end
    local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, q)
    return ok and Plain(v) == true
end

-- One line for a hand-in row.
function RM:RowLine(row, r, goal)
    local name = r and r.name
    local gain, learned = RM.Gain(row, name)
    local p = RM.Plan(r, goal, row, gain)
    if not p then return nil end
    local what = {}
    for _, it in ipairs(row.items or {}) do what[#what + 1] = ItemName(it[1]) end
    local label = #what > 0 and table.concat(what, ", ") or (L["quest %d"]):format(row.questId or 0)
    if p.state == "done" then return nil end
    if p.state == "locked" then return (L["%s: counts from %s"]):format(label, L[RM.NAMES[p.from]]) end
    if p.state == "capped" then return (L["%s: stopped counting at %s"]):format(label, L[RM.NAMES[p.stopsAt or 8]]) end
    if p.state == "unknown" then return (L["%s: hand one in to learn how much it gives"]):format(label) end
    local line = (L["%s: %d hand-ins at +%d"]):format(label, p.handins, gain)
    if learned then line = line .. " " .. L["(learned)"] end
    local first = row.items and row.items[1]
    if first and p.items[1] then
        line = line .. ", " .. (L["%d items"]):format(p.items[1].need)
        local have = Count(first[1])
        if have and have > 0 then line = line .. ", " .. (L["you carry %d"]):format(have) end
    end
    if p.stopsAt then line = line .. " " .. (L["(counts until %s)"]):format(L[RM.NAMES[p.stopsAt]]) end
    -- 9.0 (9232): the last hand-in goes over; say by how much.
    local left = RM.Left(r, math.min(goal or 8, row.upTo or 8))
    local b = left and RM.Batches(left, gain, nil, nil)
    if b and b.excess > 0 then line = line .. ", " .. (L["%d over"]):format(b.excess) end
    return line
end

-- Lines for a step with repTurnins.
function RM:StepLines(step)
    local out = {}
    for _, row in ipairs(step.repTurnins or {}) do
        local fid = tonumber(row.factionId)
        local r = fid and RM.Read(fid)
        local line = r and self:RowLine(row, r, RM.Goal(fid))
        if line then out[#out + 1] = line end
    end
    return out
end

Engine:RegisterNoteLine("repMath", function(step)
    if type(step) ~= "table" or type(step.repTurnins) ~= "table" then return nil end
    local lines = RM:StepLines(step)
    if #lines == 0 then return nil end
    return AetherGuide:ThemeText(L["|cff99ccffTo your goal:|r "]) .. table.concat(lines, "; ")
end, 56)

---------------------------------------------------------------------------
-- Session pace (reputation earned by killing has no amounts in the data)
---------------------------------------------------------------------------
RM.session = {}
function RM:Gained(msg, at)
    local QL = Engine.QuestLearn
    if not (QL and QL.ParseGain) then return false end
    local name, amount = QL:ParseGain(msg)
    if not name then return false end
    local rec = self.session[name] or { total = 0 }
    rec.first = rec.first or (at or Now())
    rec.last = at or Now()
    rec.total = rec.total + amount
    self.session[name] = rec
    return true
end

---------------------------------------------------------------------------
-- The planner list
---------------------------------------------------------------------------
local function MyGuide(fid)
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    for _, g in pairs(Engine:GetAllGuides() or {}) do
        if g.pack == "endgame" and g.reputationFactionId == fid and (g.faction == side or g.faction == "Both") then return g end
    end
end

function RM:Items()
    local items = {}
    for _, fid in ipairs(RM.FACTIONS) do
        local r = RM.Read(fid)
        local g = MyGuide(fid)
        local goal = RM.Goal(fid)
        local name = (r and r.name) or (g and g.title) or ("#" .. fid)
        if not r then
            items[#items + 1] = { text = (L["%s: not met yet"]):format(name) }
        else
            local left = RM.Left(r, goal)
            local head = (L["%s: %s, %s to %s"]):format(name, L[RM.NAMES[r.standing]], left and tostring(left) or "?", L[RM.NAMES[goal]])
            items[#items + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. head .. "|r",
                onClick = g and function() Engine:SelectGuide(g.id) end or nil,
                tooltip = g and L["Click to open the guide."] or nil }
            if left and left > 0 then
                if g and g.repQuests then
                    local sum, n = RM.QuestsLeft(g.repQuests, Done)
                    if n > 0 then items[#items + 1] = { text = "   " .. (L["%d one-time quests left give %d"]):format(n, sum) } end
                end
                for _, s in ipairs(g and g.steps or {}) do
                    for _, row in ipairs(s.repTurnins or {}) do
                        local line = self:RowLine(row, r, goal)
                        if line then items[#items + 1] = { text = "   " .. line } end
                    end
                end
                local pace = RM.Pace(self.session[r.name or ""])
                if pace then
                    items[#items + 1] = { text = "   " .. (L["This session: +%d an hour, about %s to go at this pace"]):format(
                        math.floor(pace + 0.5), Engine.Ago and Engine.Ago(left / pace * 3600) or "?") }
                end
            end
        end
    end
    return items
end

function RM:Show()
    if Engine.LoadEndgame then
        local ok = Engine:LoadEndgame()
        if not ok then return AetherGuide.Out(L["AetherGuide: the Endgame pack isn't installed."]) end
    end
    local items = self:Items()
    if Engine.Social and Engine.Social.ShowList then
        return Engine.Social:ShowList("RepMath", L["Reputation planner"], items)
    end
    AetherGuide.Out(L["Reputation planner"])
    for _, it in ipairs(items) do AetherGuide.Out("  " .. it.text) end
end

-- 7.0: /ag reps is the reputation command center (RepCenter.lua); this
-- planner list is /ag reps planner there.
Engine:RegisterSlash("reps", function(rest)
    if Engine.RepCenter and Engine.RepCenter.Slash then return Engine.RepCenter:Slash(rest) end
    RM:Show()
end, L["reputation: standings, goals, quests and hand-ins left, routes and rewards (/ag reps route, rewards, goal, planner)"])

local frame = AetherGuide:EventFrame("RepMath")
RM.frame = frame
AetherGuide.SafeRegister(frame, "CHAT_MSG_COMBAT_FACTION_CHANGE")
frame:SetScript("OnEvent", Engine:Guard("repMath", function(_, _, msg) RM:Gained(msg) end))
