-- AetherGuide/GuideRepair.lua
-- Guide repair (8.0, 8018): proposed fixes for steps that look out of date,
-- each with the evidence behind it. They're guide checks (DataLayer.lua), so
-- the studio's quality score, review screen and author tools all see them;
-- a finding's `fix` is the change it proposes for that step, and nothing is
-- changed until someone applies it.
--   repairQuestGone   a quest the data marks as gone (an entity record says
--                     so), or, in your own routes and drafts, a quest that
--                     no quest data and no loaded pack knows: make the steps
--                     optional.
--   repairGiverMoved  a pickup that isn't where the quest giver stands in the
--                     NPC data (any of its spawns on that map): move it there.
--   repairPackMoved   in your own routes and drafts, a quest step the loaded
--                     packs all place somewhere else now: move it there.
-- The checks only read data that's already loaded; they never load any.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GR = E.GuideRepair or {}
E.GuideRepair = GR

GR.MOVED = 3        -- map units: a step this far from every known spot has moved
GR.AGREE = 1        -- map units: sources this close agree
GR.MAX = 60         -- findings per check per route

local function Clean(s) return (tostring(s or ""):gsub("|", "/")) end
local function Place(s)
    local m, x, y = tonumber(s.zoneMapId), tonumber(s.x), tonumber(s.y)
    if not m or m <= 0 or not x or not y or (s.coordUnit and s.coordUnit ~= "percent") then return nil end
    return m, x, y
end
local function D(x1, y1, x2, y2) return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) end
local function Round(v) return math.floor(v * 10 + 0.5) / 10 end
local function QuestName(q)
    local t = E.QuestTitle and E:QuestTitle(q)
    return (type(t) == "string" and t ~= "") and Clean(t) or ("#" .. tostring(q))
end

-- Your own route or a generated draft (not a pack's route). Pure on own.
function GR.IsYours(g, own)
    return type(g) == "table" and (g.generated ~= nil or (own and own(g.id)) or false) and true or false
end

---------------------------------------------------------------------------
-- The checks, pure on look:
--   look.entity(kind, id) -> merged record or nil
--   look.known(q) -> true when quest data (reference, names, levels) has it
--   look.elsewhere(q, guideId) -> true when another loaded pack route has it
--   look.givers(q) -> { { npc, name, spawns = { { map, x, y } } } } or nil
--   look.sourceSteps(action, q) -> { { step, guide } } from pack routes
--   look.own(id) -> true for your own routes
---------------------------------------------------------------------------
function GR.QuestGone(g, look)
    local out, seen = {}, {}
    local yours = GR.IsYours(g, look.own)
    for i, s in ipairs(g.steps or {}) do
        local q = tonumber(s.questId)
        if q and q > 0 and not seen[q] and #out < GR.MAX then
            seen[q] = true
            local rec = look.entity and look.entity("quest", q)
            local gone = rec and (rec.removed == true or rec.available == false)
            if gone then
                local src = rec.sources and (rec.sources.removed or rec.sources.available) or {}
                local names = {}
                for _, v in ipairs(src) do names[#names + 1] = tostring(v.source) end
                out[#out + 1] = { idx = i, severity = 3, text = (L["%s is no longer in the game, the data says."]):format(QuestName(q)),
                    evidence = (L["quest data: %s (%s)"]):format(table.concat(names, ", "), E:ConfidenceLabel(rec.confidence)),
                    fix = { optional = true }, quest = q }
            elseif yours and not rec and not look.known(q) and not look.elsewhere(q, g.id) then
                out[#out + 1] = { idx = i, severity = 2,
                    text = (L["No quest data and no loaded pack knows quest %d: it may have been removed or renumbered."]):format(q),
                    evidence = L["checked the quest data, the quest names and every loaded pack route"],
                    fix = { optional = true }, quest = q }
            end
        end
    end
    return out
end

function GR.GiverMoved(g, look)
    local out = {}
    for i, s in ipairs(g.steps or {}) do
        local q = tonumber(s.questId)
        local m, x, y = Place(s)
        if #out < GR.MAX and s.action == "ACCEPT" and q and q > 0 and m and not s.item and not s.object and not s.gameWaypoint then
            local givers = look.givers and look.givers(q)
            if givers and #givers > 0 then
                local best, bestD, any = nil, nil, false
                for _, gv in ipairs(givers) do
                    for _, sp in ipairs(gv.spawns or {}) do
                        if sp.map == m then
                            any = true
                            local d = D(x, y, sp.x, sp.y)
                            if not bestD or d < bestD then best, bestD = { giver = gv, spot = sp }, d end
                        end
                    end
                end
                if any and bestD > GR.MOVED then
                    local gv, sp = best.giver, best.spot
                    local rec = look.entity and look.entity("npc", gv.npc)
                    local conf = rec and rec.confidence or 0.6
                    out[#out + 1] = { idx = i, severity = 2,
                        text = (L["%s gives %s at %.1f, %.1f, not where the step points."]):format(Clean(gv.name or ("#" .. gv.npc)), QuestName(q), sp.x, sp.y),
                        evidence = (L["NPC data (%s)"]):format(E:ConfidenceLabel(conf)),
                        fix = { x = Round(sp.x), y = Round(sp.y) }, quest = q }
                end
            end
        end
    end
    return out
end

function GR.PackMoved(g, look)
    local out = {}
    if not GR.IsYours(g, look.own) or not look.sourceSteps then return out end
    for i, s in ipairs(g.steps or {}) do
        local q = tonumber(s.questId)
        local m, x, y = Place(s)
        if #out < GR.MAX and q and q > 0 and m and (s.action == "ACCEPT" or s.action == "TURNIN") then
            local list = look.sourceSteps(s.action, q)
            local first, agree = nil, #list > 0
            for _, src in ipairs(list) do
                if src.guide and src.guide.id == g.id then agree = false; break end
                local sm, sx, sy = Place(src.step)
                if not sm then agree = false; break end
                if not first then first = { m = sm, x = sx, y = sy, guide = src.guide }
                elseif sm ~= first.m or D(sx, sy, first.x, first.y) > GR.AGREE then agree = false; break end
            end
            if agree and first and (first.m ~= m or D(x, y, first.x, first.y) > GR.MOVED) then
                local fix = { x = Round(first.x), y = Round(first.y) }
                if first.m ~= m then fix.zoneMapId = first.m end
                out[#out + 1] = { idx = i, severity = 2,
                    text = (L["The loaded packs place this step at %.1f, %.1f now."]):format(first.x, first.y),
                    evidence = (L["%d pack routes agree, %s among them"]):format(#list, Clean(first.guide and (first.guide.title or first.guide.id) or "?")),
                    fix = fix, quest = q }
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- In the game: what's loaded now
---------------------------------------------------------------------------
local index, indexRev
local function SourceIndex()
    local rev = E.registryRevision
    if index and indexRev == rev and rev ~= nil then return index end
    index = {}
    local GEN = E.GuideGen
    for id, g in pairs(E.GetAllGuides and E:GetAllGuides() or {}) do
        if GEN and GEN.IsSource(id, g, GEN.IsOwnRoute) then
            for _, s in ipairs(g.steps) do
                local q = tonumber(s.questId)
                if q and q > 0 and (s.action == "ACCEPT" or s.action == "TURNIN") then
                    local key = s.action .. ":" .. q
                    index[key] = index[key] or {}
                    -- One per route.
                    local list, dup = index[key], false
                    for _, x in ipairs(list) do if x.guide == g then dup = true; break end end
                    if not dup then list[#list + 1] = { step = s, guide = g } end
                end
            end
        end
    end
    indexRev = rev
    return index
end

function GR.Look()
    local GEN = E.GuideGen
    local own = GEN and GEN.IsOwnRoute or function() return false end
    return {
        own = own,
        entity = E.Entity and function(kind, id) return E:Entity(kind, id) end or nil,
        known = function(q)
            local ref = E.GuideQuestReference
            if type(ref) == "table" and ref[q] then return true end
            if E.questLevels and E.questLevels[q] then return true end
            if E.questNames and E.questNames[q] then return true end
            -- Without the quest data loaded we can't tell: count it as known.
            return type(ref) ~= "table" or next(ref) == nil
        end,
        elsewhere = function(q, gid)
            local idx = SourceIndex()
            for _, key in ipairs({ "ACCEPT:" .. q, "TURNIN:" .. q }) do
                for _, x in ipairs(idx[key] or {}) do if x.guide.id ~= gid then return true end end
            end
            return false
        end,
        givers = function(q)
            local QI = E.QuestIntel
            local R = E.ReferenceWorld
            if not (QI and QI.index and R and type(R.npcs) == "table") then return nil end
            local out = {}
            for _, id in ipairs(QI.index.givers[q] or {}) do
                local n = R.npcs[id]
                local spawns = {}
                for m, x, y in tostring(n and n.spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
                    spawns[#spawns + 1] = { map = tonumber(m), x = tonumber(x), y = tonumber(y) }
                end
                out[#out + 1] = { npc = id, name = n and n.name, spawns = spawns }
            end
            return out
        end,
        sourceSteps = function(action, q) return SourceIndex()[action .. ":" .. q] or {} end,
    }
end

if E.RegisterGuideCheck then
    E:RegisterGuideCheck("repairQuestGone", function(g) return GR.QuestGone(g, GR.Look()) end,
        { label = L["Quests that are gone"], weight = 1 })
    E:RegisterGuideCheck("repairGiverMoved", function(g) return GR.GiverMoved(g, GR.Look()) end,
        { label = L["Quest givers that moved"], weight = 1 })
    E:RegisterGuideCheck("repairPackMoved", function(g) return GR.PackMoved(g, GR.Look()) end,
        { label = L["Steps the packs place elsewhere now"], weight = 1 })
end
