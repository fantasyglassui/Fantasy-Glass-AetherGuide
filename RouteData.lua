-- AetherGuide/RouteData.lua
-- Extra route data that guide packs hand to the engine (4.0): grinding spots,
-- quest chains and pictures of hard-to-find spots. The data isn't tied to one
-- guide, so a pack registers it once and every route can use it:
--
--   AetherGuide:RegisterRouteData({
--       grindSpots = { { m = uiMapId, x = 0-100, y = 0-100, lo = minLevel, hi = maxLevel,
--                        n = spawns, mobs = "Name, Name" }, ... },
--       chains = { { name = "Chain name", quests = { questId, ... } }, ... },
--       pictures = { addon = "AddOnFolder", folder = "Art\\Spots",
--                    have = { [key] = "file" }, hints = { [key] = "what to look for" } },
--       -- 4.5: zone mastery tips (ZoneTips.lua) and the routes' time estimates
--       -- per guide and zone (RouteReview.lua), keyed like PaceLog.lua.
--       zoneTips = { { m = uiMapId, q = { questId, ... }, t = "tip text", s = minutesSaved }, ... },
--       paceEstimates = { [guideId] = { [uiMapId] = { minutes, steps, level }, ... }, ... },
--                         (or { m = minutes, n = steps, l = level })
--       -- 5.0: other places to do a quest's objectives (GuideEngine.lua, /ag alt).
--       altSpots = { [questId] = { { m = uiMapId, x = 0-100, y = 0-100, n = spawns }, ... }, ... },
--   })
--
-- Nothing is shipped in the engine itself: GrindSpots.lua, QuestChains.lua
-- and SpotPictures.lua read whatever packs registered.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local RD = { grindSpots = {}, chains = {}, chainOf = {}, pictures = {}, hints = {}, sources = 0,
             zoneTips = {}, tipsByQuest = {}, estimates = {}, alts = {}, questXP = {} }
Engine.RouteData = RD

local function valid(n, lo, hi) return type(n) == "number" and n == n and n >= lo and n <= hi end

function AetherGuide:RegisterRouteData(data)
    if type(data) ~= "table" then return false end
    for _, s in ipairs(type(data.grindSpots) == "table" and data.grindSpots or {}) do
        if type(s) == "table" and tonumber(s.m) and valid(s.x, 0, 100) and valid(s.y, 0, 100)
            and tonumber(s.lo) and tonumber(s.hi) then
            RD.grindSpots[#RD.grindSpots + 1] = s
        end
    end
    for _, c in ipairs(type(data.chains) == "table" and data.chains or {}) do
        if type(c) == "table" and type(c.quests) == "table" and #c.quests >= 2 then
            RD.chains[#RD.chains + 1] = c
            for _, q in ipairs(c.quests) do
                if tonumber(q) and not RD.chainOf[q] then RD.chainOf[q] = c end
            end
        end
    end
    local p = data.pictures
    if type(p) == "table" and type(p.addon) == "string" then
        local folder = type(p.folder) == "string" and p.folder or "Art"
        for key, file in pairs(type(p.have) == "table" and p.have or {}) do
            if type(key) == "string" and type(file) == "string" then
                RD.pictures[key] = ("Interface\\AddOns\\%s\\%s\\%s"):format(p.addon, folder, file)
            end
        end
        for key, hint in pairs(type(p.hints) == "table" and p.hints or {}) do
            if type(key) == "string" and type(hint) == "string" then RD.hints[key] = hint end
        end
    end
    for _, t in ipairs(type(data.zoneTips) == "table" and data.zoneTips or {}) do
        if type(t) == "table" and tonumber(t.m) and type(t.t) == "string" and type(t.q) == "table" and #t.q > 0 then
            RD.zoneTips[#RD.zoneTips + 1] = t
            for _, q in ipairs(t.q) do
                q = tonumber(q)
                if q then
                    RD.tipsByQuest[q] = RD.tipsByQuest[q] or {}
                    table.insert(RD.tipsByQuest[q], t)
                end
            end
        end
    end
    for gid, zones in pairs(type(data.paceEstimates) == "table" and data.paceEstimates or {}) do
        if type(gid) == "string" and type(zones) == "table" then
            local out = {}
            for map, e in pairs(zones) do
                -- { m = minutes, n = steps, l = level } or the same as { minutes, steps, level }.
                local m, n, l = type(e) == "table" and (e.m or e[1]), type(e) == "table" and (e.n or e[2]),
                    type(e) == "table" and (e.l or e[3])
                if tonumber(map) and tonumber(m) and tonumber(n) then
                    out[tostring(map)] = { m = tonumber(m), n = tonumber(n), l = tonumber(l) }
                end
            end
            RD.estimates[gid] = out
        end
    end
    for q, spots in pairs(type(data.altSpots) == "table" and data.altSpots or {}) do
        q = tonumber(q)
        if q and type(spots) == "table" then
            local keep = {}
            for _, a in ipairs(spots) do
                if type(a) == "table" and tonumber(a.m) and valid(a.x, 0, 100) and valid(a.y, 0, 100) then
                    keep[#keep + 1] = a
                end
            end
            if #keep > 0 then RD.alts[q] = keep end
        end
    end
    -- 8.0 leveling lab: { [questId] = { quest level, full XP } } from the pack's reference data.
    for q, v in pairs(type(data.questXP) == "table" and data.questXP or {}) do
        q = tonumber(q)
        local lvl, xp = type(v) == "table" and tonumber(v[1]), type(v) == "table" and tonumber(v[2])
        if q and lvl and xp and valid(lvl, 1, 70) and valid(xp, 1, 100000) then RD.questXP[q] = { lvl, xp } end
    end
    RD.sources = RD.sources + 1
    self:FireEvent("ROUTE_DATA_REGISTERED", data)
    return true
end

-- The route's time estimate for a guide, { [zoneKey] = { m, n, l } }, or nil.
function RD:EstimateFor(guideId)
    return self.estimates[guideId]
end

-- The chain a quest belongs to, or nil.
function RD:ChainFor(questId)
    return self.chainOf[tonumber(questId) or 0]
end
