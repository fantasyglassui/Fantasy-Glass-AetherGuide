-- AetherGuide/ZoneRoute.lua
-- Zone completion optimization (7.0, 7018), on top of zone mastery
-- (Atlas.lua): a route through every quest left in a zone.
--
-- The stops come from the Explorer pack's every-quest guide for the zone
-- (its pickups, objectives and hand-ins, with their places): the quests
-- you've done are left out, the ones you can't take are left out (another
-- class, the other faction, a quest first that isn't in the plan), and a
-- quest whose prerequisite is in the plan comes after it. Without the pack,
-- the quest givers in the NPC reference give the pickups and the places
-- "quests to do together" knows give the objectives of quests you have.
-- The order: always the nearest stop that can be done next, then each stop
-- is tried at every other place in the order and moved where it shortens
-- the way.
--   /ag mastery route [zone]      the plan: stops, the way, the first ones
--   /ag mastery route go [zone]   the arrow goes round the stops (a trip)
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local ZR = {}
E.ZoneRoute = ZR

ZR.MAX_STOPS = 90
ZR.IMPROVE_UPTO = 60   -- stops the second pass works on
ZR.PASSES = 2
ZR.CACHE_SECONDS = 30

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false end

---------------------------------------------------------------------------
-- Ordering (pure)
---------------------------------------------------------------------------
local function D(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
ZR.Dist = D

-- The way's length from start through the stops in order. Pure.
function ZR.Length(order, start, dist)
    dist = dist or D
    local sum, at = 0, start
    for _, s in ipairs(order) do
        if at then sum = sum + dist(at, s) end
        at = s
    end
    return sum
end

-- True when every stop comes after the stops it needs first. Pure.
function ZR.Valid(order)
    local pos, keys = {}, {}
    for i, s in ipairs(order) do pos[s.key] = i; keys[s.key] = true end
    for i, s in ipairs(order) do
        for _, a in ipairs(s.after or {}) do
            if keys[a] and pos[a] > i then return false end
        end
    end
    return true
end

-- stops = { { key, x, y, after = { keys } } }; start = { x, y } or nil.
-- Returns the stops in order. Pure.
function ZR.Order(stops, start, dist, opts)
    dist = dist or D
    opts = opts or {}
    local keys, placed, left, out = {}, {}, {}, {}
    for i, s in ipairs(stops) do keys[s.key] = true; left[i] = s end
    local function Ready(s)
        for _, a in ipairs(s.after or {}) do
            if keys[a] and not placed[a] then return false end
        end
        return true
    end
    local at = start
    while #left > 0 do
        local best, bestD
        for i, s in ipairs(left) do
            if Ready(s) then
                local d = at and dist(at, s) or 0
                if not bestD or d < bestD then best, bestD = i, d end
            end
        end
        if not best then best = 1 end -- a loop in the data: go on anyway
        local s = table.remove(left, best)
        placed[s.key] = true
        out[#out + 1] = s
        at = s
    end
    -- Move single stops where they shorten the way.
    if #out <= (opts.improveUpTo or ZR.IMPROVE_UPTO) then
        for _ = 1, opts.passes or ZR.PASSES do
            local improved = false
            local len = ZR.Length(out, start, dist)
            for i = 1, #out do
                local s = table.remove(out, i)
                local bestJ, bestLen = i, len
                for j = 1, #out + 1 do
                    if j ~= i then
                        table.insert(out, j, s)
                        local l = ZR.Length(out, start, dist)
                        if l < bestLen - 1e-6 and ZR.Valid(out) then bestJ, bestLen = j, l end
                        table.remove(out, j)
                    end
                end
                table.insert(out, bestJ, s)
                if bestJ ~= i then improved, len = true, bestLen end
            end
            if not improved then break end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The stops of a zone
---------------------------------------------------------------------------
local function Faction()
    local f = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    return f == "Horde" and "Horde" or "Alliance"
end

-- The Explorer pack's every-quest guide for a zone, or nil.
function ZR.ExplorerGuide(map)
    local faction = Faction()
    for id, g in pairs(E.GetAllGuides and E:GetAllGuides() or {}) do
        if type(g) == "table" and g.pack == "explorer" and type(id) == "string" and id:match("^complete_")
            and (g.faction == "Both" or g.faction == faction) then
            local m = tonumber(id:match("_(%d+)$"))
            if not m then
                local count, best = {}, nil
                for _, s in ipairs(g.steps or {}) do
                    if s.zoneMapId then
                        count[s.zoneMapId] = (count[s.zoneMapId] or 0) + 1
                        if not best or count[s.zoneMapId] > count[best] then best = s.zoneMapId end
                    end
                end
                m = best
            end
            if m == map then return g end
        end
    end
    return nil
end

-- From a guide's steps. look = { done(q), onQuest(q), complete(q),
-- applies(step), canTake(q, planned) -> bool, pre(q) -> { ids } }. Pure on look.
function ZR.FromSteps(steps, map, look)
    local accepts, dos, turnins = {}, {}, {}
    for _, s in ipairs(steps or {}) do
        local q = tonumber(s.questId)
        if q and tonumber(s.zoneMapId) == map and tonumber(s.x) and tonumber(s.y) and not look.done(q) and look.applies(s) then
            local spot = { quest = q, map = map, x = tonumber(s.x), y = tonumber(s.y) }
            if s.action == "ACCEPT" then
                if not look.onQuest(q) and not accepts[q] then accepts[q] = spot end
            elseif s.action == "TURNIN" then
                if not turnins[q] then turnins[q] = spot end
            else
                dos[q] = dos[q] or {}
                table.insert(dos[q], spot)
            end
        end
    end
    -- Which pickups go in: the ones you can take, counting the quests the
    -- plan does first (a few rounds, for chains inside the zone).
    local planned, taken = {}, {}
    for q in pairs(dos) do if look.onQuest(q) then planned[q] = true end end
    for q in pairs(turnins) do if look.onQuest(q) then planned[q] = true end end
    for _ = 1, 6 do
        local more = false
        for q in pairs(accepts) do
            if not taken[q] and look.canTake(q, planned) then taken[q], planned[q], more = true, true, true end
        end
        if not more then break end
    end
    local stops = {}
    local function Add(kind, spot, after)
        stops[#stops + 1] = { key = kind .. ":" .. spot.quest .. ":" .. #stops, kind = kind, quest = spot.quest,
            map = spot.map, x = spot.x, y = spot.y, after = after }
        return stops[#stops].key
    end
    local acceptKey, doneKeys = {}, {}
    local ids = {}
    for q in pairs(planned) do ids[#ids + 1] = q end
    table.sort(ids)
    for _, q in ipairs(ids) do
        if taken[q] then acceptKey[q] = Add("accept", accepts[q], {}) end
    end
    for _, q in ipairs(ids) do
        doneKeys[q] = {}
        if not look.complete(q) then
            for _, spot in ipairs(dos[q] or {}) do
                doneKeys[q][#doneKeys[q] + 1] = Add("do", spot, { acceptKey[q] })
            end
        end
    end
    local turninKey = {}
    for _, q in ipairs(ids) do
        if turnins[q] then
            local after = { acceptKey[q] }
            for _, k in ipairs(doneKeys[q]) do after[#after + 1] = k end
            turninKey[q] = Add("turnin", turnins[q], after)
        end
    end
    -- A pickup comes after the hand-in of a quest it needs first.
    for _, s in ipairs(stops) do
        if s.kind == "accept" then
            for _, p in ipairs(look.pre(s.quest) or {}) do
                if turninKey[p] then s.after[#s.after + 1] = turninKey[p] end
            end
        end
    end
    while #stops > ZR.MAX_STOPS do table.remove(stops) end
    return stops
end

function ZR:Look()
    local QI = E.QuestIntel
    local QG = E.QuestGraph
    local look = QG and QG:Look()
    local ctx = QI and QI.Context and QI.Context()
    local complete = function(q)
        return C_QuestLog and C_QuestLog.IsComplete and Plain(C_QuestLog.IsComplete(q)) and true or false
    end
    return {
        done = Done, onQuest = OnQuest, complete = complete,
        applies = function(s) return E:IsStepApplicable(s) end,
        pre = function(q) return look and look.pre(q) or {} end,
        canTake = function(q, planned)
            if not (QI and ctx) then return true end
            local c = {}
            for k, v in pairs(ctx) do c[k] = v end
            c.done = function(p) return Done(p) or planned[p] == true end
            return (QI.Eligibility(q, c))
        end,
    }
end

-- Without the Explorer pack: the quest givers on this map and the places
-- of the quests you have.
function ZR:FromReference(map)
    local stops = {}
    local QI, MA, QC = E.QuestIntel, E.Mastery, E.QuestCombos
    if QI and QI.index and MA and MA.ZoneQuests then
        local ctx = QI.Context()
        for _, q in ipairs(MA:ZoneQuests()[map] or {}) do
            if #stops >= ZR.MAX_STOPS then break end
            if QI.Available(q, ctx) then
                for _, g in ipairs(QI:Givers(q, map)) do
                    if g.map == map then
                        stops[#stops + 1] = { key = "accept:" .. q, kind = "accept", quest = q, map = map, x = g.x, y = g.y, after = {} }
                        break
                    end
                end
            end
        end
    end
    local Tidy = E.QuestLogTidy
    local guide = E:GetActiveGuide()
    for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do
        local q = tonumber(Plain(e.questID))
        if q and not e.complete and QC and QC.Places then
            for _, p in ipairs(QC:Places(q, guide)) do
                if p.m == map and #stops < ZR.MAX_STOPS then
                    stops[#stops + 1] = { key = "do:" .. q .. ":" .. #stops, kind = "do", quest = q, map = map, x = p.x, y = p.y, after = {} }
                    break
                end
            end
        end
    end
    return stops
end

-- The plan for a zone: { map, source ("pack" or "reference"), stops (in
-- order), yards (or nil), counts = { accept, do, turnin } }.
function ZR:Plan(map, fresh)
    if not map then return nil end
    local now = GetTime and GetTime() or 0
    local c = self.cache
    if not fresh and c and c.map == map and now - c.at < ZR.CACHE_SECONDS then return c.plan end
    local g = ZR.ExplorerGuide(map)
    local stops, source
    if g then
        stops, source = ZR.FromSteps(g.steps, map, self:Look()), "pack"
    else
        stops, source = self:FromReference(map), "reference"
    end
    local QI = E.QuestIntel
    local here = QI and QI.Here and { QI.Here() }
    local start = (here and here[1] == map) and { x = here[2], y = here[3] } or nil
    local order = ZR.Order(stops, start)
    local yards
    if QI and QI.Between then
        yards = 0
        local at = start
        for _, s in ipairs(order) do
            if at then
                local d = QI.Between(map, at.x, at.y, map, s.x, s.y)
                if not d then yards = nil; break end
                yards = yards + d
            end
            at = s
        end
    end
    local counts = { accept = 0, ["do"] = 0, turnin = 0 }
    for _, s in ipairs(order) do counts[s.kind] = counts[s.kind] + 1 end
    local plan = { map = map, source = source, stops = order, yards = yards, counts = counts }
    self.cache = { map = map, at = now, plan = plan }
    return plan
end

local function Forget() ZR.cache = nil end
E:OnGameEvent("QUEST_ACCEPTED", "ZoneRoute", Forget)
E:OnGameEvent("QUEST_TURNED_IN", "ZoneRoute", Forget)
E:RegisterCallback("QUEST_GIVERS_READY", Forget)

local KIND = { accept = L["take"], ["do"] = L["do"], turnin = L["hand in"] }
function ZR.StopLabel(s)
    return (L["%s %s"]):format(KIND[s.kind] or s.kind, Title(s.quest))
end

local function ZoneName(map)
    local DJ = E.Discovery
    return (DJ and DJ.ZoneName(map)) or (E.QuestIntel and E.QuestIntel.MapName(map)) or ("#" .. tostring(map))
end

function ZR:Slash(rest)
    rest = tostring(rest or "")
    local go = rest:lower():match("^%s*go%s*") ~= nil
    if go then rest = rest:gsub("^%s*[Gg][Oo]%s*", "") end
    local DJ = E.Discovery
    local map = rest:match("%S") and DJ and DJ:FindZone(rest) or (DJ and DJ:CurrentZone())
    if not map then return Say(L["Name a zone: /ag mastery route <zone>."]) end
    local QI = E.QuestIntel
    if not ZR.ExplorerGuide(map) and QI and not QI:Ready(true) and not QI.noData then
        return Say(L["Reading the quest giver data. Try again in a moment."])
    end
    local plan = self:Plan(map, true)
    if #plan.stops == 0 then return Say((L["Nothing left to do in %s that we know of."]):format(ZoneName(map))) end
    if go then
        local stops = {}
        for _, s in ipairs(plan.stops) do stops[#stops + 1] = { map = s.map, x = s.x, y = s.y, label = ZR.StopLabel(s) } end
        local n = E.Trip and E.Trip.Start and E.Trip:Start((L["Finishing %s"]):format(ZoneName(map)), stops, "zone") or 0
        if n == 0 then return Say(L["We can't place these stops on the map."]) end
        return Say((L["The arrow goes round %d stops in %s. /ag trip next skips one, /ag trip stop ends it."]):format(n, ZoneName(map)))
    end
    local c = plan.counts
    Say((L["Finishing %s: %d stops (%d to take, %d objectives, %d to hand in)."]):format(ZoneName(map), #plan.stops,
        c.accept, c["do"], c.turnin))
    if plan.yards then AetherGuide.Out("  " .. (L["The way is about %d yards on foot, from where you are."]):format(math.floor(plan.yards / 10 + 0.5) * 10)) end
    AetherGuide.Out("  " .. (plan.source == "pack" and L["From the Explorer pack's quests for this zone."]
        or L["From the quest givers in the NPC data: hand-ins aren't included. The Explorer pack gives a full route."]))
    for i, s in ipairs(plan.stops) do
        if i > 10 then AetherGuide.Out("  " .. (L["... and %d more."]):format(#plan.stops - 10)); break end
        AetherGuide.Out(("  %d. %s (%.0f, %.0f)"):format(i, ZR.StopLabel(s), s.x, s.y))
    end
    Say(L["/ag mastery route go points the arrow round them."])
end

E:RegisterOpportunitySource("zoneCompletion", function()
    local DJ = E.Discovery
    local map = DJ and DJ:CurrentZone()
    if not map then return {} end
    -- Only from data that's already loaded: the Director never waits on it.
    local QI = E.QuestIntel
    if not ZR.ExplorerGuide(map) and not (QI and QI.index) then return {} end
    local plan = ZR:Plan(map)
    if not plan or #plan.stops == 0 then return {} end
    local first = plan.stops[1]
    return { {
        id = "zoneCompletion:" .. map, kind = "quest",
        title = (L["Finish the quests in %s (%d stops)"]):format(ZoneName(map), #plan.stops),
        why = (L["Next: %s. About 3 minutes a stop."]):format(ZR.StopLabel(first)),
        minutes = math.min(600, 3 * #plan.stops), difficulty = 2, reward = 0.6, relevance = 0.5,
        verified = false, command = "/ag mastery route go",
    } }
end)
