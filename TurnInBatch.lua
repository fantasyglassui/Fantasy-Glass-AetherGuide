-- AetherGuide/TurnInBatch.lua
-- Turn-in batching (4.5): when the route hands several quests in to the same
-- quest giver one after another, the turn-in step says how many and which
-- ("Hand in 3 quests here: A, B and C."), counting only the ones in your log.
-- "The same quest giver" is the same npcId when the steps name one, otherwise
-- the same spot on the same map (quest givers standing on the same point).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local TB = {}
Engine.TurnInBatch = TB

TB.SAME_SPOT = 0.6 -- map percent: closer than this is the same quest giver
TB.MAX_NAMES = 4

Engine:RegisterSetting({
    key = "turnInBatch", section = "quests", default = true,
    label = "Count hand-ins at one quest giver",
    tooltip = "When several quests are handed in to the same quest giver, the turn-in step says how many and which.",
})

-- Same quest giver? Pure.
function TB.SamePlace(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local na, nb = tonumber(a.npcId), tonumber(b.npcId)
    if na and nb then return na == nb end
    if not (a.zoneMapId and a.zoneMapId == b.zoneMapId) then return false end
    local ax, ay, bx, by = tonumber(a.x), tonumber(a.y), tonumber(b.x), tonumber(b.y)
    if not (ax and ay and bx and by) then return false end
    return math.abs(ax - bx) <= TB.SAME_SPOT and math.abs(ay - by) <= TB.SAME_SPOT
end

-- The turn-in steps around idx at the same quest giver (steps at that spot
-- in a row; other steps there, like pickups, don't break the run).
-- Returns a list of step indexes (TURNIN only), cached per guide.
local groups = setmetatable({}, { __mode = "k" })
function TB.Group(guide, idx)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return nil end
    local steps = guide.steps
    local step = steps[idx]
    if not step or step.action ~= "TURNIN" then return nil end
    local cache = groups[guide]
    if not cache then cache = {}; groups[guide] = cache end
    if cache[idx] ~= nil then return cache[idx] or nil end
    local first, last = idx, idx
    local function fits(i)
        local s = steps[i]
        return s and (not Engine:IsStepApplicable(s) or TB.SamePlace(step, s))
    end
    while first > 1 and fits(first - 1) do first = first - 1 end
    while last < #steps and fits(last + 1) do last = last + 1 end
    local list = {}
    for i = first, last do
        local s = steps[i]
        if s.action == "TURNIN" and s.questId and Engine:IsStepApplicable(s) and TB.SamePlace(step, s) then
            list[#list + 1] = i
        end
    end
    if #list < 2 then list = false end
    for _, i in ipairs(list or { idx }) do cache[i] = list end
    return list or nil
end

local function OnQuest(q)
    return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) and true or false
end

-- Quests of the group in your log: { questId, ... } (no repeats).
function TB:Pending(guide, idx)
    local list = TB.Group(guide, idx)
    if not list then return {} end
    local out, seen = {}, {}
    for _, i in ipairs(list) do
        local q = tonumber(guide.steps[i].questId)
        if q and not seen[q] and OnQuest(q) then seen[q] = true; out[#out + 1] = q end
    end
    return out
end

function TB:Line(step, guide, idx)
    if not Engine:GetSetting("turnInBatch") or not step or step.action ~= "TURNIN" then return nil end
    if not guide or guide.steps[idx] ~= step then return nil end
    local pending = self:Pending(guide, idx)
    if #pending < 2 then return nil end
    local names = {}
    for i, q in ipairs(pending) do
        if i > TB.MAX_NAMES then names[#names + 1] = (L["%d more"]):format(#pending - TB.MAX_NAMES); break end
        names[#names + 1] = Engine:QuestTitle(q) or ("#" .. q)
    end
    return AetherGuide:ThemeText("|cffb6e3a1") .. (L["Hand in %d quests here: %s."]):format(#pending, table.concat(names, ", ")) .. "|r"
end
Engine:RegisterNoteLine("turnInBatch", function(step, guide, idx) return TB:Line(step, guide, idx) end, 38)

---------------------------------------------------------------------------
-- 9.0 Hand-ins in one hub: when the next turn-ins of the guide are at one
-- town or camp (the same quest giver, within TB.HUB_YARDS, or the same
-- guide section within TB.SECTION_YARDS), the Modern Glass tracker and
-- Today's Up next say "3 turn-ins at Sentinel Hill" (the quests in its
-- tooltip). A quest you have completed whose hand-in the guide puts later,
-- at a quest giver in that hub, gets "Also hand in X here (completed)".
-- Only quests whose objectives are done count (C_QuestLog.IsComplete).
-- It only advises: the guide's order and its steps stay as they are.
---------------------------------------------------------------------------
TB.HUB_YARDS = 60        -- quest givers this close are one hub
TB.SECTION_YARDS = 250   -- ...and in the same guide section, this close
TB.SPOT_PCT = 1.5        -- map percent for "close" on a map without its size
TB.LOOK = 4              -- the hub's first turn-in is at most this many steps ahead
TB.ALSO_NAMES = 3
TB.KEEP = 2              -- seconds a result is kept
local MOVES = { TRAVEL = true, FLY = true, HEARTH = true, BOAT = true, ZEPPELIN = true }
local ANCHORS = { TURNIN = true, ACCEPT = true }

Engine:RegisterSetting({
    key = "turnInHub", section = "quests", default = true,
    label = L["Turn-ins in one place"],
    tooltip = L["When the next hand-ins are in one town or camp, say how many, and point out completed quests the guide hands in there later. It only advises: the guide's order stays as it is."],
    onChange = function() TB.hubCache = nil; if Engine.RedrawTracker then pcall(Engine.RedrawTracker) end end,
})

local function Num(v) v = tonumber(v); return v and v == v and v or nil end

-- Yards between two spots on one map ({ map, x, y } in map percent), or nil.
-- dims(map) -> { width, height } in yards. Pure on dims.
function TB.Yards(a, b, dims)
    if not (a and b and a.map and a.map == b.map) then return nil end
    local ax, ay, bx, by = Num(a.x), Num(a.y), Num(b.x), Num(b.y)
    if not (ax and ay and bx and by) then return nil end
    local d = dims and dims(a.map)
    if type(d) ~= "table" or not (Num(d[1]) and Num(d[2])) then return nil end
    local dx, dy = (ax - bx) / 100 * d[1], (ay - by) / 100 * d[2]
    return math.sqrt(dx * dx + dy * dy)
end

-- One hub? a, b: { map, x, y, npc, section }. Pure on dims.
function TB.SameHub(a, b, dims)
    if not (a and b) then return false end
    if a.npc and b.npc and a.npc == b.npc then return true end
    if not (a.map and a.map == b.map) then return false end
    local yards = TB.Yards(a, b, dims)
    if yards then
        if yards <= TB.HUB_YARDS then return true end
        return a.section ~= nil and a.section == b.section and yards <= TB.SECTION_YARDS
    end
    local ax, ay, bx, by = Num(a.x), Num(a.y), Num(b.x), Num(b.y)
    if not (ax and ay and bx and by) then return false end
    return math.abs(ax - bx) <= TB.SPOT_PCT and math.abs(ay - by) <= TB.SPOT_PCT
end

-- The guide section in effect at each step (step.section runs until the next). Pure.
function TB.SectionsOf(steps)
    local out, cur = {}, nil
    for i, s in ipairs(steps or {}) do
        if type(s) == "table" and type(s.section) == "string" and s.section ~= "" then cur = s.section end
        out[i] = cur
    end
    return out
end

-- Where a step is: { map, x, y, npc, section } (percent coordinates), or nil.
function TB.Spot(step, section)
    if type(step) ~= "table" then return nil end
    local x, y = Num(step.x), Num(step.y)
    if x and y and step.coordUnit == "normalized" then x, y = x * 100, y * 100 end
    local npc = Num(step.npcId)
    if not (step.zoneMapId and x and y) and not npc then return nil end
    return { map = Num(step.zoneMapId), x = x, y = y, npc = npc, section = section }
end

-- The hub ahead of step idx. look = { complete(q), applicable(step, i),
-- dims(map), spot(step, i, section) (optional: else TB.Spot) }. Returns {
-- anchor, quests = { q }, steps = { i }, name, also = { { q, step } } } or
-- nil. Never changes the guide. Pure on look.
function TB.Hub(guide, idx, look)
    local steps = type(guide) == "table" and guide.steps
    idx = Num(idx)
    if type(steps) ~= "table" or not idx then return nil end
    -- A movement step often ends the search before a single spot is needed.
    -- Find the section at the requested spot without walking from step 1.
    -- Reuse it for nearby requests, including a fallback to an earlier anchor.
    local through, cur
    local function Spot(i)
        local lower = through and through <= i and through or 0
        if lower == 0 then cur = nil end
        for j = i, lower + 1, -1 do
            local s = steps[j]
            if type(s) == "table" and type(s.section) == "string" and s.section ~= "" then
                cur = s.section
                break
            end
        end
        through = i
        if look.spot then return look.spot(steps[i], i, cur) end
        return TB.Spot(steps[i], cur)
    end
    -- The anchor: the first turn-in a few steps ahead, else the step you're on
    -- when it is at a quest giver.
    local anchor
    for i = idx, math.min(#steps, idx + TB.LOOK) do
        local s = steps[i]
        if type(s) == "table" and look.applicable(s, i) then
            if s.action == "TURNIN" and Spot(i) then anchor = i; break end
            if MOVES[s.action or ""] then break end
        end
    end
    local hub = { quests = {}, steps = {}, also = {} }
    local seen = {}
    local last = idx
    local here, anchorSection
    if anchor then
        here = Spot(anchor)
        anchorSection = cur
        last = anchor
        for j = anchor, #steps do
            local s = steps[j]
            if type(s) == "table" and look.applicable(s, j) then
                if MOVES[s.action or ""] then break end
                local spot = Spot(j)
                if spot then
                    if not TB.SameHub(here, spot, look.dims) then break end
                    last = j
                    local q = Num(s.questId)
                    if s.action == "TURNIN" and q and not seen[q] and look.complete(q) then
                        seen[q] = true
                        hub.quests[#hub.quests + 1] = q
                        hub.steps[#hub.steps + 1] = j
                    end
                end
            end
        end
    else
        local s = steps[idx]
        if not (type(s) == "table" and ANCHORS[s.action or ""]) then return nil end
        here = Spot(idx)
        anchorSection = cur
        if not here then return nil end
    end
    hub.anchor = anchor or idx
    -- Completed quests the guide hands in later, at a quest giver in this hub.
    for j = last + 1, #steps do
        local s = steps[j]
        local q = type(s) == "table" and s.action == "TURNIN" and Num(s.questId)
        if q and not seen[q] and look.complete(q) and look.applicable(s, j) then
            local spot = Spot(j)
            if spot and TB.SameHub(here, spot, look.dims) then
                seen[q] = true
                hub.also[#hub.also + 1] = { q = q, step = j }
            end
        end
    end
    -- Its name: the section, else the quest giver all hand-ins share.
    local sec = anchorSection
    if sec then
        hub.name = sec
    else
        local npc, name = nil, nil
        for _, j in ipairs(hub.steps) do
            local s = steps[j]
            if npc == nil then npc, name = Num(s.npcId) or false, s.npcName end
            if Num(s.npcId) ~= npc then name = nil; break end
        end
        hub.name = type(name) == "string" and name ~= "" and name or nil
    end
    return hub
end

-- Words: the hub line and the "also" line, with their tooltips. title(q)
-- names a quest. Pure but for the words.
function TB.HubText(hub, title)
    if type(hub) ~= "table" then return nil end
    local out = {}
    if #hub.quests >= 2 then
        local tip = {}
        for _, q in ipairs(hub.quests) do tip[#tip + 1] = title(q) end
        out[#out + 1] = { text = hub.name and (L["%d turn-ins at %s"]):format(#hub.quests, hub.name)
            or (L["%d turn-ins here"]):format(#hub.quests), tip = tip, tone = "accent", kind = "hub" }
    end
    if #hub.also > 0 then
        local names, tip = {}, {}
        for k, a in ipairs(hub.also) do
            if k <= TB.ALSO_NAMES then names[#names + 1] = title(a.q) end
            tip[#tip + 1] = (L["%s (step %d in the guide)"]):format(title(a.q), a.step)
        end
        local list = table.concat(names, ", ")
        if #hub.also > TB.ALSO_NAMES then list = (L["%s and %d more"]):format(list, #hub.also - TB.ALSO_NAMES) end
        out[#out + 1] = { text = (L["Also hand in %s here (completed)."]):format(list), tip = tip, tone = "accent", kind = "also" }
    end
    return out
end

local function Complete(q)
    if not (C_QuestLog and C_QuestLog.IsComplete) then return false end
    local ok, v = pcall(C_QuestLog.IsComplete, q)
    return ok and Engine.Plain(v) == true
end

local function EnderSpot(q)
    local QM = Engine.QuestMastery
    local ok, w = pcall(function()
        local r = Engine.Entity and Engine:Entity("quest", q)
        local id = r and Num(r.turnIn)
        local n = id and QM and QM.Npc and QM.Npc(id)
        return n and QM.Where(n), id
    end)
    if ok and type(w) == "table" and w.map then return w end
end

function TB.HubLook(guide)
    local dims = Engine.GuideMapDimensions or {}
    return {
        complete = Complete,
        applicable = function(s, i) return Engine:IsStepApplicable(s) and not Engine:IsStepSkipped(guide.id, i) end,
        dims = function(map) return dims[map] end,
        spot = function(s, _, section)
            local spot = TB.Spot(s, section)
            if (not spot or not spot.map) and s.action == "TURNIN" and Num(s.questId) then
                -- No spot on the step: the quest giver's documented one.
                local w = EnderSpot(Num(s.questId))
                if w then spot = { map = w.map, x = w.x, y = w.y, npc = spot and spot.npc, section = section } end
            end
            return spot
        end,
    }
end

-- The lines for the guide at idx (cached a moment; kept as they were in a fight).
function TB:HubLines(guide, idx)
    if Engine:GetSetting("turnInHub") == false then return {} end
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not Num(idx) then return {} end
    local now = GetTime and GetTime() or 0
    local key = tostring(guide.id) .. ":" .. tostring(idx)
    local c = self.hubCache
    if c and c.key == key and (now - c.at < TB.KEEP or (InCombatLockdown and InCombatLockdown())) then return c.lines end
    local ok, hub = pcall(TB.Hub, guide, idx, TB.HubLook(guide))
    local lines = ok and TB.HubText(hub, function(q) return Engine:QuestTitle(q) or ("#" .. q) end) or {}
    self.hubCache = { key = key, at = now, lines = lines }
    return lines
end

Engine:OnGameEvent("QUEST_LOG_UPDATE", "TurnInHub", function() TB.hubCache = nil end)

-- The Modern Glass tracker and Today (E.TrackerAdvice, GlassTracker.lua).
Engine.TrackerAdvice = Engine.TrackerAdvice or {}
table.insert(Engine.TrackerAdvice, { id = "turnInHub", order = 10, fn = function(_, guide, idx)
    local lines = TB:HubLines(guide, idx)
    if #lines == 0 then return nil end
    for _, l in ipairs(lines) do l.tipTitle = L["Hand in here"] end
    return lines
end })

-- The classic tracker: the "also" line (the hub count when the same-quest-
-- giver line above says nothing).
Engine:RegisterNoteLine("turnInHub", function(step, guide, idx)
    local C = Engine.ConceptA
    if C and C.GlassTrackerActive and C:GlassTrackerActive() then return nil end
    local out = {}
    for _, l in ipairs(TB:HubLines(guide, idx)) do
        if l.kind == "also" or not TB:Line(step, guide, idx) then out[#out + 1] = l.text end
    end
    if #out == 0 then return nil end
    return AetherGuide:ThemeText("|cffb6e3a1") .. table.concat(out, " ") .. "|r"
end, 39)
