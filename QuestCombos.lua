-- AetherGuide/QuestCombos.lua
-- Quest completion combinations (6.0, 6015): which quests in your log to do
-- together because their objectives share a place.
--
-- Where a quest's objectives are, from what the add-on already has:
--   * your route's own steps for the quest (kill, collect, use...),
--   * the packs' other places for its objectives (RouteData altSpots,
--     the same data /ag alt uses),
--   * the quest's creatures in the reference (AetherGuide_Risk lists them,
--     AetherGuide_NPC says where they live: the busiest spot on each map).
-- Quests with a place within QC.NEAR yards of each other's are grouped.
-- /ag combos lists the groups (/ag combos 1 points the arrow there), and
-- under a step a line names the quests in your log you can do right there.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QC = {}
E.QuestCombos = QC

QC.NEAR = 150          -- yards: places closer than this are one place
QC.NEAR_PERCENT = 5    -- the same in map percent, when yards can't be worked out
QC.MAX_SPAWNS = 40     -- spawns of one creature looked at
QC.CACHE_SECONDS = 10
QC.SHOW = 6

E:RegisterSetting({
    key = "questCombos", section = "quests", default = true,
    label = L["Quests to do together"],
    tooltip = L["Under a step, name the other quests in your log whose objectives are in the same place. /ag combos lists every group."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- Grouping (pure)
---------------------------------------------------------------------------

-- quests = { { id, places = { { m, x, y } } } }; near(a, b) -> true when two
-- places are one. Returns { { quests = { ids }, map, x, y } }, biggest
-- group first. Pure.
function QC.Group(quests, near)
    local parent = {}
    local function find(i) while parent[i] ~= i do parent[i] = parent[parent[i]]; i = parent[i] end return i end
    for i = 1, #quests do parent[i] = i end
    local at = {}
    for i = 1, #quests do
        for j = i + 1, #quests do
            local hit
            for _, a in ipairs(quests[i].places) do
                for _, b in ipairs(quests[j].places) do
                    if a.m == b.m and near(a, b) then hit = { a, b }; break end
                end
                if hit then break end
            end
            if hit then
                local ri, rj = find(i), find(j)
                if ri ~= rj then parent[rj] = ri end
                at[#at + 1] = { i = i, j = j, a = hit[1], b = hit[2] }
            end
        end
    end
    local groups, order = {}, {}
    for i = 1, #quests do
        local r = find(i)
        if not groups[r] then groups[r] = { quests = {} }; order[#order + 1] = r end
        table.insert(groups[r].quests, quests[i].id)
    end
    -- Where: the first shared place of the group.
    for _, link in ipairs(at) do
        local g = groups[find(link.i)]
        if not g.map then
            g.map, g.x, g.y = link.a.m, (link.a.x + link.b.x) / 2, (link.a.y + link.b.y) / 2
        end
    end
    local out = {}
    for _, r in ipairs(order) do
        if #groups[r].quests >= 2 then out[#out + 1] = groups[r] end
    end
    table.sort(out, function(a, b)
        if #a.quests ~= #b.quests then return #a.quests > #b.quests end
        return a.quests[1] < b.quests[1]
    end)
    return out
end

-- The busiest spot among a creature's spawns on each map: { { m, x, y } }.
-- spawns = "map,x,y;map,x,y...". Pure.
function QC.BusySpots(spawns, maxSpawns)
    local byMap, order = {}, {}
    local n = 0
    for m, x, y in tostring(spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
        n = n + 1
        if n > (maxSpawns or QC.MAX_SPAWNS) then break end
        m = tonumber(m)
        if not byMap[m] then byMap[m] = {}; order[#order + 1] = m end
        table.insert(byMap[m], { x = tonumber(x), y = tonumber(y) })
    end
    local out = {}
    for _, m in ipairs(order) do
        local list, best, bestN = byMap[m], nil, -1
        for _, p in ipairs(list) do
            local c = 0
            for _, o in ipairs(list) do
                if (p.x - o.x) ^ 2 + (p.y - o.y) ^ 2 <= 25 then c = c + 1 end
            end
            if c > bestN then best, bestN = p, c end
        end
        out[#out + 1] = { m = m, x = best.x, y = best.y }
    end
    return out
end

---------------------------------------------------------------------------
-- Where each quest's objectives are
---------------------------------------------------------------------------
function QC.Near(a, b)
    local QI = E.QuestIntel
    local d = QI and QI.Between and QI.Between(a.m, a.x, a.y, b.m, b.x, b.y)
    if d then return d <= QC.NEAR end
    return a.m == b.m and math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) <= QC.NEAR_PERCENT
end

function QC:Places(q, guide)
    local places = {}
    if type(guide) == "table" and type(guide.steps) == "table" then
        for i, s in ipairs(guide.steps) do
            if tonumber(s.questId) == q and s.action ~= "ACCEPT" and s.action ~= "TURNIN"
                and tonumber(s.zoneMapId) and tonumber(s.x) and tonumber(s.y)
                and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) then
                places[#places + 1] = { m = tonumber(s.zoneMapId), x = tonumber(s.x), y = tonumber(s.y) }
            end
        end
    end
    local alts = E.RouteData and E.RouteData.alts and E.RouteData.alts[q]
    for _, a in ipairs(alts or {}) do places[#places + 1] = { m = tonumber(a.m), x = a.x, y = a.y } end
    local R = E.ReferenceWorld
    local combat = InCombatLockdown and InCombatLockdown()
    local low = E.IsLowResource and E:IsLowResource()
    if R and R.Risk and R.npcs and not combat and (R.risks or not low) then
        local risk = R:Risk(q)
        for _, id in ipairs(type(risk) == "table" and risk.ids or {}) do
            local n = R.npcs[id]
            for _, p in ipairs(QC.BusySpots(n and n.spawns)) do places[#places + 1] = p end
        end
    end
    return places
end

-- Unfinished quests in your log with their places.
function QC:LogQuests()
    local Tidy = E.QuestLogTidy
    local guide = E:GetActiveGuide()
    local out = {}
    for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do
        local q = tonumber(Plain(e.questID))
        if q and not e.complete then
            local places = self:Places(q, guide)
            if #places > 0 then out[#out + 1] = { id = q, places = places } end
        end
    end
    return out
end

function QC:Combos()
    local now = GetTime and GetTime() or 0
    if self.cache and now - self.cache.at < QC.CACHE_SECONDS then return self.cache.list end
    local list = QC.Group(self:LogQuests(), QC.Near)
    self.cache = { at = now, list = list }
    return list
end

local function Forget() QC.cache = nil end
E:OnGameEvent("QUEST_ACCEPTED", "QuestCombos", Forget)
E:OnGameEvent("QUEST_TURNED_IN", "QuestCombos", Forget)
E:RegisterCallback("QUEST_GIVERS_READY", Forget)
-- Another guide, a pack loaded, a route setting or your level (6.0 final #03):
-- the places come from the active guide, so they're looked up again.
E:RegisterCallback("ROUTE_CACHES_STALE", function(reason) if reason ~= "step" then Forget() end end)

---------------------------------------------------------------------------
-- Under the step, and /ag combos
---------------------------------------------------------------------------
local function Title(q) return E:QuestTitle(q) or ("#" .. q) end

-- The other quests to do at this step's place, or nil.
function QC:Line(step)
    if not E:GetSetting("questCombos") or type(step) ~= "table" then return nil end
    local q = tonumber(step.questId)
    if not q or step.action == "ACCEPT" or step.action == "TURNIN" then return nil end
    local here = tonumber(step.zoneMapId) and tonumber(step.x) and tonumber(step.y)
        and { m = tonumber(step.zoneMapId), x = tonumber(step.x), y = tonumber(step.y) }
    if not here then return nil end
    local others = {}
    for _, g in ipairs(self:Combos()) do
        local has = false
        for _, id in ipairs(g.quests) do if id == q then has = true end end
        if has and g.map and QC.Near(here, { m = g.map, x = g.x, y = g.y }) then
            for _, id in ipairs(g.quests) do if id ~= q then others[#others + 1] = Title(id) end end
        end
    end
    if #others == 0 then return nil end
    return E:ColorText("muted", (L["Do here too: %s (objectives in the same place)."]):format(table.concat(others, ", ")))
end
E:RegisterNoteLine("questCombos", function(step) return QC:Line(step) end, 75)

E:RegisterSlash("combos", function(rest)
    -- The creatures' places come with the quest giver data (QuestIntel.lua).
    local QI0 = E.QuestIntel
    if QI0 and QI0.Ready and not QI0:Ready(true) and not QI0.noData then
        return Say(L["Reading the quest giver data. Try again in a moment."])
    end
    local list = QC:Combos()
    local n = tonumber((rest or ""):match("%d+"))
    if n and list[n] then
        local g = list[n]
        local QI = E.QuestIntel
        if QI and g.map then QI.Arrow(g.map, g.x, g.y) end
        return Say((L["The arrow points to where these quests meet (%.0f, %.0f)."]):format(g.x or 0, g.y or 0))
    end
    if #list == 0 then return Say(L["No quests in your log share a place right now."]) end
    Say(L["Quests in your log to do together:"])
    local QI = E.QuestIntel
    for i, g in ipairs(list) do
        if i > QC.SHOW then break end
        local names = {}
        for _, q in ipairs(g.quests) do names[#names + 1] = Title(q) end
        print(("  %d. %s (%.0f, %.0f): %s"):format(i, QI and QI.MapName(g.map) or tostring(g.map), g.x or 0, g.y or 0,
            table.concat(names, ", ")))
    end
    Say(L["/ag combos 1 points the arrow to the first place."])
end, L["quests in your log to do together because their objectives share a place"])
