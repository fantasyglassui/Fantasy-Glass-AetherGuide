-- AetherGuide/Wayfinding.lua
-- 5.0 phase 5: finding the way. Smart travel (Travel.lua), the terrain paths
-- round cliffs and water (TerrainNavigation.lua) and the flight path
-- checklist (Flights.lua) were already there; this adds:
--
--   * Going the wrong way (#48): when you've been moving away from the step
--     for a while, a gentle line says so. Not on a flight, a boat or a
--     zeppelin, and not when the step is close.
--   * Back on route (#49): when the step is far off and a step a little
--     further on is much closer to where you are, a line offers it
--     (/ag closer picks it), instead of the arrow pointing at the old step.
--   * How sure the path is (#50): under the arrow, a word says whether it
--     follows a checked path (the terrain data), a straight line (no terrain
--     data for this map) or a path it couldn't finish. 6.0 final #8 adds how
--     sure the arrow is overall (sure, fairly sure, not sure) and why: where
--     the spot comes from, the terrain, another map, off the route. /ag sure.
--   * Where to bind (#45): /ag bind looks at where the route goes next and
--     names the inn to set your Hearthstone at: the town the route comes
--     back to most, or the one the route itself binds you at next.
--   * Is the flight worth it (#46): at a flight master, one line says what
--     the flight towards your step costs and how much time it saves over
--     running there.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local W = {}
E.Wayfinding = W

W.Now = function() return (GetTime and GetTime()) or os.time() end

E:RegisterSetting({ key = "wrongWayNudge", section = "map", default = true,
    label = L["Say when I'm going the wrong way"],
    tooltip = L["A line under the step when you've been moving away from it for a while."] })
E:RegisterSetting({ key = "backOnRoute", section = "map", default = true,
    label = L["Offer a closer step when I'm off the route"],
    tooltip = L["When the step is far away and one a little further on is close to you, say so (/ag closer picks it)."] })
E:RegisterSetting({ key = "pathConfidence", section = "map", default = true,
    label = L["Say how sure the arrow's path is"],
    tooltip = L["Under the arrow: a checked path, a straight line, or a path it couldn't finish."] })
E:RegisterSetting({ key = "flightWorth", section = "travel", default = true,
    label = L["Say if a flight is worth the gold"],
    tooltip = L["At a flight master, one line with what the flight towards your step costs and the time it saves."] })

---------------------------------------------------------------------------
-- Going the wrong way (48)
---------------------------------------------------------------------------

W.WRONG_WINDOW = 12       -- seconds of moving away
W.WRONG_GAIN = 40         -- yards further than at the start of it
W.WRONG_NEAR = 120        -- closer than this: no nudge (you're walking round something)

local trail = {}          -- { { at, yards } } for the current step, newest last
local trailStep

-- Speed and taxi state can be secret values on newer clients: read them through Plain.
local function OnTaxi() return (UnitOnTaxi and E.Plain(UnitOnTaxi("player"))) and true or false end
local function Moving()
    local speed = GetUnitSpeed and E.Plain(GetUnitSpeed("player"))
    return type(speed) == "number" and speed > 0 or false
end
W.OnTaxi, W.Moving = OnTaxi, Moving

-- Note the distance now; true when you've been going away for the whole window.
function W:NoteDistance(step, yards, now)
    now = now or self.Now()
    if step ~= trailStep then trail, trailStep = {}, step end
    if not yards then return false end
    trail[#trail + 1] = { at = now, yards = yards }
    while #trail > 2 and now - trail[2].at >= self.WRONG_WINDOW do table.remove(trail, 1) end
    local first = trail[1]
    if now - first.at < self.WRONG_WINDOW or yards < self.WRONG_NEAR then return false end
    -- Away the whole time: every reading at least as far as the one before (a little slack).
    for i = 2, #trail do
        if trail[i].yards + 3 < trail[i - 1].yards then return false end
    end
    return yards - first.yards >= self.WRONG_GAIN
end

W.wrong = false
function W:WrongWayTick()
    if E:GetSetting("wrongWayNudge") == false or OnTaxi() or not Moving() then
        if not Moving() then trail = {} end
        self.wrong = false
        return
    end
    local step = E.GetActiveStep and E:GetActiveStep()
    if not step then self.wrong = false; return end
    self.wrong = self:NoteDistance(step, E:GetDistanceToStep(step))
end

E:RegisterNoteLine("wrongWay", function()
    if W.wrong then return L["You seem to be heading away from this step: check the arrow."] end
end, 15)

---------------------------------------------------------------------------
-- Back on route (49)
---------------------------------------------------------------------------

W.FAR = 600               -- yards: the step counts as far off
W.LOOK = 25               -- steps ahead looked at
W.CLOSE_SHARE = 1 / 3     -- a closer step is at most this share of the distance

-- The closer step ahead: index, its distance, the current one's; or nil.
function W:Closer(g, idx, distance)
    if type(g) ~= "table" or not idx then return nil end
    distance = distance or function(s) return E:GetDistanceToStep(s) end
    local cur = distance(g.steps[idx])
    if cur and cur < self.FAR then return nil end
    local best, bestD
    local seen = 0
    for i = idx + 1, #g.steps do
        local s = g.steps[i]
        if s and not (E.IsStepDone and E:IsStepDone(g, i)) then
            seen = seen + 1
            local d = distance(s)
            if d and (not cur or d <= cur * self.CLOSE_SHARE) and d < self.FAR and (not bestD or d < bestD) then
                best, bestD = i, d
            end
            if seen >= self.LOOK then break end
        end
    end
    if best then return best, bestD, cur end
end

local closerCache = { at = -100 }
function W:CloserNow()
    local now = self.Now()
    local rev = E.routeRevision or 0
    if now - closerCache.at < 2 and closerCache.rev == rev then return closerCache.idx, closerCache.d end
    closerCache.at, closerCache.rev = now, rev
    closerCache.idx, closerCache.d = nil, nil
    if E:GetSetting("backOnRoute") == false or OnTaxi() then return nil end
    local _, idx, g = E:GetActiveStep()
    local i, d = self:Closer(g, idx)
    closerCache.idx, closerCache.d = i, d
    return i, d
end

E:RegisterNoteLine("backOnRoute", function(_, g)
    -- The way-back line (AdventureGPS.lua) already weighs the closer step.
    if E.ReturnRoute and E.ReturnRoute.off then return nil end
    local i, d = W:CloserNow()
    if not i then return nil end
    return (L["Off the route? Step %d is %d yards from you (/ag closer)."]):format(i, math.floor(d + 0.5))
end, 16)

E:RegisterSlash("closer", function()
    closerCache.at = -100
    local _, _, g = E:GetActiveStep()
    local i = W:CloserNow()
    if not (g and i) then E:Print(L["No step ahead is closer than this one."]); return end
    E:SelectGuide(g.id, i)
    E:Print((L["On to step %d, the closest one ahead."]):format(i))
end, L["when you're off the route: go on with the closest step ahead"])

---------------------------------------------------------------------------
-- How sure the path is (50)
---------------------------------------------------------------------------

-- "checked" (a path from the terrain data), "straight" (no terrain data for
-- this map: a straight line) or "incomplete" (the data couldn't find one), or
-- nil when there's nothing to say (no step, or the step is on another map).
function W:PathState()
    local N = E.TerrainNavigation
    local R = E.ReferenceWorld
    local step = E.GetActiveStep and E:GetActiveStep()
    if not step or E:GetSetting("referenceNavigation") == false then return nil end
    local mapId = E.GetStepPoint and E:GetStepPoint(step)
    local pm = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapId or pm ~= mapId then return nil end
    if not (R and R.Zone and R:Zone(mapId)) then return "straight" end
    local res = N and N.result
    if res and res.map == mapId and res.path then return "checked" end
    if res and res.map == mapId and not res.path then return "incomplete" end
    return nil      -- still working it out
end

W.PATH_TEXT = {
    checked = L["Path checked"],
    straight = L["Straight line"],
    incomplete = L["Path not found: straight line"],
}

---------------------------------------------------------------------------
-- How sure the arrow is, and why (6.0 final #8): where the spot comes from
-- (the game's quest marker, a checked guide, a hand-written one or a route
-- a player made), whether the way there follows the terrain data, and
-- whether you're off the route. Three levels: sure, fairly sure, not sure.
---------------------------------------------------------------------------
W.LEVEL_TEXT = { high = L["Sure"], medium = L["Fairly sure"], low = L["Not sure"] }
local RANK = { high = 3, medium = 2, low = 1 }

W.REASON_TEXT = {
    game = L["The spot is the game's own quest marker."],
    checked = L["The spot comes from a guide checked against the quest data."],
    hand = L["The spot is written by hand in the guide."],
    player = L["The spot comes from a route a player made, which nobody has checked."],
    pathChecked = L["The way there follows the terrain data around cliffs and water."],
    pathStraight = L["There's no terrain data for this map, so the arrow points in a straight line."],
    pathIncomplete = L["No way through the terrain was found, so the arrow points in a straight line."],
    pathOff = L["Terrain paths are off in the settings, so the arrow points in a straight line."],
    pathWorking = L["Still working out the way around the terrain."],
    otherMap = L["The step is on another map: the arrow shows the way there."],
    offRoute = L["You're off the route: the arrow points back to it, and the steps around you may not match."],
}

-- facts = { point = "game"|"guide"|nil, source = "checked"|"hand"|"player",
-- path = "checked"|"straight"|"incomplete"|"off"|"working"|nil, otherMap,
-- offRoute }. Returns level ("high"|"medium"|"low") and the reasons (text),
-- or nil when there's no spot to point at. Pure.
function W.Confidence(facts)
    if type(facts) ~= "table" or not facts.point then return nil end
    local level, why = "high", {}
    local function Add(key, lvl)
        why[#why + 1] = W.REASON_TEXT[key]
        if lvl and RANK[lvl] < RANK[level] then level = lvl end
    end
    if facts.point == "game" then Add("game")
    elseif facts.source == "player" then Add("player", "low")
    elseif facts.source == "hand" then Add("hand", "medium")
    else Add("checked") end
    if facts.otherMap then Add("otherMap", "medium")
    elseif facts.path == "checked" then Add("pathChecked")
    elseif facts.path == "straight" then Add("pathStraight", "medium")
    elseif facts.path == "incomplete" then Add("pathIncomplete", "low")
    elseif facts.path == "off" then Add("pathOff", "medium")
    elseif facts.path == "working" then Add("pathWorking") end
    if facts.offRoute then Add("offRoute", "medium") end
    return level, why
end

-- Where the active step's spot comes from: "game" (the quest marker the
-- game gives), "guide" (the guide's coordinates) or nil (no spot).
local function PointKind(step)
    if step.gameWaypoint and step.questId and C_QuestLog and C_QuestLog.GetNextWaypoint then
        local ok, m, x, y = pcall(C_QuestLog.GetNextWaypoint, step.questId)
        if ok and m and type(E.Plain(x)) == "number" and type(E.Plain(y)) == "number" then return "game" end
    end
    if E.GetStepPoint and E:GetStepPoint(step) then return "guide" end
    return nil
end

-- "checked" (played, checked or built from the quest data), "hand" or "player".
function W.SourceKind(guide, step)
    local GE = E.GuideEngine
    if not (GE and GE.Confidence) then return "hand" end
    local kind = GE:Confidence(guide)
    if kind == "player" then return "player" end
    if kind == "played" or kind == "checked" then return "checked" end
    local src = GE.Source and GE:Source(guide, step)
    if src and src.kind == "player" then return "player" end
    if src and src.kind == "data" then return "checked" end
    return "hand"
end

function W:ConfidenceFacts()
    local step, _, guide = E.GetActiveStep and E:GetActiveStep()
    if not step then return nil end
    local facts = { point = PointKind(step), source = W.SourceKind(guide, step) }
    if not facts.point then return facts end
    local mapId = E:GetStepPoint(step)
    local pm = C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player"))
    if mapId and pm and pm ~= mapId then
        facts.otherMap = true
    elseif E:GetSetting("referenceNavigation") == false then
        facts.path = "off"
    else
        facts.path = self:PathState() or (mapId and pm == mapId and "working") or nil
    end
    local RR = E.ReturnRoute
    facts.offRoute = RR and RR.off == true or false
    return facts
end

-- level, reasons for the arrow now (nil when there's nothing to point at).
function W:ConfidenceNow()
    local ok, facts = pcall(self.ConfidenceFacts, self)
    if not ok then return nil end
    return W.Confidence(facts)
end

-- The short text under the arrow: "Fairly sure: Straight line".
function W:ConfidenceShort()
    local level = self:ConfidenceNow()
    if not level then return nil end
    local state = self:PathState()
    local word = state and self.PATH_TEXT[state]
    if not word then return self.LEVEL_TEXT[level] end
    return (L["%s: %s"]):format(self.LEVEL_TEXT[level], word)
end

-- The lines /ag gps and /ag sure give.
function W:ConfidenceLines()
    local level, why = self:ConfidenceNow()
    if not level then return { L["There's no spot to point at for this step."] } end
    local out = { (L["How sure the arrow is: %s."]):format(self.LEVEL_TEXT[level]) }
    for _, r in ipairs(why) do out[#out + 1] = "  " .. r end
    return out
end

E:RegisterSlash("sure", function()
    for i, l in ipairs(W:ConfidenceLines()) do if i == 1 then E:Print(l) else AetherGuide.Out(l) end end
end, L["how sure the arrow is about your step, and why"])

local pathText
local function EnsurePathText()
    if pathText then return pathText end
    local AW = E.ArrowWindow
    if not (AW and AW.frame and AW.ring) then return nil end
    pathText = AW.frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pathText:SetPoint("TOP", AW.pill or AW.ring, "BOTTOM", 0, -3)
    pathText:Hide()
    W.pathText = pathText
    return pathText
end

function W:PathTick()
    local AW = E.ArrowWindow
    if AW and AW.conceptSkin then
        if pathText then pathText:Hide() end
        return
    end
    local t = EnsurePathText()
    if not t then return end
    local text = E:GetSetting("pathConfidence") ~= false and self:ConfidenceShort() or nil
    if text then t:SetText(text); t:Show() else t:Hide() end
end

---------------------------------------------------------------------------
-- Where to bind your Hearthstone (45)
---------------------------------------------------------------------------

W.BIND_LOOK = 150         -- steps ahead

-- { map, visits, steps } for the zones ahead (not the one the step is in now),
-- and the route's own next bind step: (zones, bindIdx).
function W.ZonesAhead(g, idx, look)
    local zones, order, last, bindIdx = {}, {}, nil, nil
    local first = g.steps[idx] and tonumber(g.steps[idx].zoneMapId)
    for i = idx, math.min(#g.steps, idx + (look or W.BIND_LOOK)) do
        local s = g.steps[i]
        if s and (not E.IsStepApplicable or E:IsStepApplicable(s)) then
            if s.action == "HEARTH" and s.hearth == "SET" and not bindIdx then bindIdx = i end
            local m = tonumber(s.zoneMapId)
            if m then
                local z = zones[m]
                if not z then z = { map = m, visits = 0, steps = 0 }; zones[m] = z; order[#order + 1] = z end
                if m ~= last then z.visits = z.visits + 1 end
                z.steps = z.steps + 1
                last = m
            end
        end
    end
    local out = {}
    for _, z in ipairs(order) do if z.map ~= first then out[#out + 1] = z end end
    return out, bindIdx
end

-- The zone to bind in: the one the route comes back to most, then the one
-- with the most steps. Only zones with an inn count.
function W.BestZone(zones, hasInn)
    local best
    for _, z in ipairs(zones) do
        if (not hasInn or hasInn(z.map)) and (not best or z.visits > best.visits
            or (z.visits == best.visits and z.steps > best.steps)) then best = z end
    end
    return best
end

local function Side() return UnitFactionGroup and UnitFactionGroup("player") or nil end
local function MapName(m)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return info and info.name or ("#" .. tostring(m))
end

function W:BindAdvice()
    local _, idx, g = E:GetActiveStep()
    if not (g and idx) then return nil end
    local zones, bindIdx = W.ZonesAhead(g, idx)
    if bindIdx then
        local s = g.steps[bindIdx]
        return (L["The route sets your Hearthstone itself at step %d (%s)."]):format(bindIdx, MapName(s.zoneMapId))
    end
    local R = E.ReferenceWorld
    local function Inns(m) return R and R.Services and R:Services(m, "inn", Side()) or {} end
    local z = W.BestZone(zones, function(m) return #Inns(m) > 0 end)
    if not z then return L["No inn on the route ahead: keep your Hearthstone where it is."] end
    local inn = Inns(z.map)[1]
    if z.visits >= 2 then
        return (L["Bind at %s in %s: the route comes back there %d times."]):format(inn[2], MapName(z.map), z.visits), inn, z
    end
    return (L["Bind at %s in %s: the route spends the most steps there next."]):format(inn[2], MapName(z.map)), inn, z
end

E:RegisterSlash("bind", function()
    local text = W:BindAdvice()
    E:Print(text or L["Pick a guide first."])
end, L["where to set your Hearthstone, from where the route goes next"])

---------------------------------------------------------------------------
-- Is the flight worth the gold (46)
---------------------------------------------------------------------------

W.FLY_SPEED = 32          -- yards a second on a flight
W.FLY_OVERHEAD = 20       -- seconds: talking to the flight master, take-off and landing
W.WORTH_MIN = 60          -- seconds saved before it's worth saying

-- Seconds saved by flying (flight to the node, then on to the step) instead of
-- running straight there.
function W.Saved(runYards, flyYards, onYards, runSpeed)
    runSpeed = runSpeed or 7
    local run = runYards / runSpeed
    local fly = W.FLY_OVERHEAD + flyYards / W.FLY_SPEED + (onYards or 0) / runSpeed
    return run - fly
end

local function Coins(c)
    if E.GuideSummary and E.GuideSummary.Coins then return E.GuideSummary.Coins(c) end
    return tostring(c)
end

-- At the flight master's map: the node closest to the step, its cost and the time saved.
function W:FlightLine()
    if E:GetSetting("flightWorth") == false then return nil end
    if not (NumTaxiNodes and TaxiNodeGetType and TaxiNodePosition and TaxiNodeCost and C_Map) then return nil end
    local step = E:GetActiveStep()
    if not step then return nil end
    local tCont, tx, ty = E:GetStepWorldPos(step)
    local pCont, px, py = E:GetPlayerWorldPos()
    if not (tx and px) or tCont ~= pCont then return nil end
    local cont = E.Flights and E.Flights.ContinentMap and E.Flights.ContinentMap()
    local best
    for i = 1, NumTaxiNodes() do
        if TaxiNodeGetType(i) == "REACHABLE" then
            local nx, ny = TaxiNodePosition(i)
            local w = cont and E.Travel and E.Travel.ToWorld and E.Travel.ToWorld(cont, nx, ny)
            if w and w.cont == tCont then
                local on = math.sqrt((w.x - tx) ^ 2 + (w.y - ty) ^ 2)
                if not best or on < best.on then
                    best = { i = i, on = on, fly = math.sqrt((w.x - px) ^ 2 + (w.y - py) ^ 2), name = TaxiNodeName and TaxiNodeName(i) }
                end
            end
        end
    end
    if not best then return nil end
    local run = math.sqrt((tx - px) ^ 2 + (ty - py) ^ 2)
    local speed = E.Travel and E.Travel.Speed and E.Travel:Speed() or 7
    local saved = W.Saved(run, best.fly, best.on, speed)
    local cost = TaxiNodeCost(best.i) or 0
    local name = tostring(best.name or ""):gsub(",.*", "")
    if saved < self.WORTH_MIN then
        return (L["Flying to %s saves little over riding to your step: keep the %s."]):format(name, Coins(cost))
    end
    return (L["Flying to %s costs %s and saves about %d minutes over riding to your step."]):format(name, Coins(cost), math.floor(saved / 60 + 0.5))
end

E:OnGameEvent("TAXIMAP_OPENED", "Wayfinding", function()
    local ok, line = pcall(W.FlightLine, W)
    if ok and line then E:Print(line) end
end)

---------------------------------------------------------------------------

E:RegisterNavigationTask("wayfinding", 1, function() return true end, function()
    W:WrongWayTick()
    W:PathTick()
end)
E:RegisterCallback("STEP_CHANGED", function() trail, W.wrong = {}, false; closerCache.at = -100 end)

---------------------------------------------------------------------------
-- 9.0 (9131): the way in, apart from the spot inside. A step whose spot is
-- inside a dungeon (or a cave or building with a known way in) has two
-- places: the entrance you walk to outside, and the spot inside the arrow
-- can't reach until you're in. They're shown apart, each with where it
-- comes from: "documented" (the walkthrough's entrance), "learned" (a way in
-- you used before, CaveEntrance.lua) or "shared" (IndoorData.lua). Without
-- one of those no entrance is shown: none is guessed.
---------------------------------------------------------------------------
W.ENTRANCE_SOURCE = { documented = L["documented"], learned = L["learned by you"], shared = L["shared data"] }

local function Pct(v) return math.floor((tonumber(v) or 0) * 10 + 0.5) / 10 end

-- The walkthrough a step belongs to: its own guide, or the one its dungeon names.
function W.WalkthroughFor(step, guide)
    if type(guide) == "table" and guide.kind == "walkthrough" then return guide end
    local DD = E.DungeonData
    if type(step) == "table" and type(step.dungeon) == "string" and DD and DD.GuideFor then
        local ok, g = pcall(DD.GuideFor, DD, step.dungeon)
        if ok and type(g) == "table" then return g end
    end
end

-- Is a map one of the walkthrough's own (inside the instance)? Pure.
function W.InsideMap(g, map, step)
    if not (g and map) then return false end
    if type(g.mapIds) == "table" and #g.mapIds > 0 then
        for _, m in ipairs(g.mapIds) do if m == map then return true end end
        return false
    end
    local e = g.entrance
    return type(step) == "table" and step.action == "BOSS" and e ~= nil and e.zoneMapId ~= map
end

-- { entrance = { map, x, y, source }, inside = { map, x, y } } (x, y in
-- percent) or nil. learned/shared = the way in CaveEntrance knows, as { map,
-- x, y (0-1) } with which it is. Pure on its inputs.
function W.EntranceSplit(step, guide, learned, shared)
    if type(step) ~= "table" then return nil end
    local map, x, y = E:GetStepPoint(step)
    local inside = map and { map = map, x = Pct(x * 100), y = Pct(y * 100) } or nil
    local g = W.WalkthroughFor(step, guide)
    local e = g and g.entrance
    if e and e.zoneMapId and tonumber(e.x) and tonumber(e.y) then
        if inside and not W.InsideMap(g, inside.map, step) then return nil end
        if not inside and step.action ~= "BOSS" and not (step.dungeon and step.action == "COMPLETE") then return nil end
        return { entrance = { map = e.zoneMapId, x = Pct(e.x), y = Pct(e.y), source = "documented", name = g.dungeon or g.title }, inside = inside }
    end
    local door, source = learned, "learned"
    if not door then door, source = shared, "shared" end
    if inside and type(door) == "table" and door.map and door.x and door.y then
        return { entrance = { map = door.map, x = Pct(door.x * 100), y = Pct(door.y * 100), source = source }, inside = inside }
    end
    return nil
end

function W.EntranceLines(split, mapName)
    if not split then return {} end
    mapName = mapName or MapName
    local e, i = split.entrance, split.inside
    local out = { (L["Entrance (%s): %s %.1f, %.1f."]):format(W.ENTRANCE_SOURCE[e.source] or e.source, mapName(e.map), e.x, e.y) }
    if i then
        out[#out + 1] = (L["Inside: %s %.1f, %.1f. The arrow can't point there until you're in."]):format(mapName(i.map), i.x, i.y)
    else
        out[#out + 1] = L["Inside: no map spot in the data; go in at the entrance."]
    end
    return out
end

local function BestMap() return C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player")) or nil end

-- The ways in CaveEntrance knows for a step: learned, shared.
local function Doors(step)
    local G, ID = E.Guidance, E.IndoorData
    local key = G and G.SpotKey and G.SpotKey(step)
    if not key then return nil, nil end
    local learned = G.Learned and G:Learned("entrances")[key] or nil
    local shared = ID and ID.Known and ID:Known("entrances", key) or nil
    return learned, shared
end

function W:EntranceNow(step, guide)
    local learned, shared = Doors(step)
    local split = W.EntranceSplit(step, guide, learned, shared)
    if not split then return nil end
    local here = BestMap()
    -- Inside already (on the spot's map, or one of the dungeon's): nothing to split.
    if here and split.inside and here == split.inside.map then return nil end
    local g = W.WalkthroughFor(step, guide)
    if here and g and W.InsideMap(g, here, step) then return nil end
    return split
end

E:RegisterNoteLine("entranceSplit", function(step, guide)
    if E:GetSetting("caveEntrances") == false then return nil end
    local ok, split = pcall(W.EntranceNow, W, step, guide)
    if not (ok and split) then return nil end
    return table.concat(W.EntranceLines(split), " ")
end, 15)

---------------------------------------------------------------------------
-- 9.0 (9134): how close counts as there. Doors and NPCs want you close;
-- a broad area to kill or collect in counts from further off. A step's own
-- radius wins (kept between MIN and MAX yards). purpose "arrow": the ring
-- turning to "you're there" (ArrowWindow), which keeps its 10 yards for an
-- ordinary spot.
---------------------------------------------------------------------------
W.ARRIVE = { npc = 8, door = 12, object = 10, area = 40, spot = 25 }
W.ARRIVE_ARROW_SPOT = 10
W.ARRIVE_MIN, W.ARRIVE_MAX = 3, 200
W.NPC_ACTIONS = { ACCEPT = true, TURNIN = true, TRAIN = true, BUY = true, FLY = true, VENDOR = true, TALK = true }
W.AREA_ACTIONS = { COMPLETE = true, GRIND = true, KILL = true, COLLECT = true, BOSS = false }

-- The kind of place a step is: npc, door, object, area or spot. Pure.
function W.ArrivalKind(step)
    if type(step) ~= "table" then return "spot" end
    local action = tostring(step.action or ""):upper()
    local note = type(step.note) == "string" and step.note:lower() or ""
    if W.NPC_ACTIONS[action] or step.npcId then return "npc" end
    if action == "TRAVEL" then
        if step.entrance or note:find("entrance", 1, true) or note:find("door", 1, true) or note:find("gate", 1, true)
            or note:find("way in", 1, true) then return "door" end
        return "spot"
    end
    if step.objectId or step.objectiveType == "object" then return "object" end
    if W.AREA_ACTIONS[action] then return "area" end
    return "spot"
end

-- Yards from the spot that count as arrived. Pure.
function W.ArrivalRadius(step, purpose)
    local own = type(step) == "table" and tonumber(step.radius) or nil
    if own and own == own and own > 0 then return math.max(W.ARRIVE_MIN, math.min(W.ARRIVE_MAX, own)), "own" end
    local kind = W.ArrivalKind(step)
    if purpose == "arrow" and kind == "spot" then return W.ARRIVE_ARROW_SPOT, kind end
    return W.ARRIVE[kind] or W.ARRIVE.spot, kind
end
function E:ArrivalRadius(step, purpose) return (W.ArrivalRadius(step, purpose)) end

---------------------------------------------------------------------------
-- 9.0 (9137): directions in words where the map has no position. Inside
-- many dungeons and some buildings the game gives no map position, so the
-- arrow can't help. When the data says where the step is (the walkthrough's
-- "where" for a boss, the floor a step names, the floor map's stop), that's
-- said in words. With no such evidence nothing is said.
---------------------------------------------------------------------------
local function PositionKnown()
    local map = BestMap()
    if not (map and C_Map and C_Map.GetPlayerMapPosition) then return false end
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
    if not ok or type(pos) ~= "table" then return false end
    local x, y = E.Plain(pos.x), E.Plain(pos.y)
    if pos.GetXY then x, y = pos:GetXY(); x, y = E.Plain(x), E.Plain(y) end
    return type(x) == "number" and type(y) == "number" and not (x == 0 and y == 0)
end
W.PositionKnown = PositionKnown

-- The evidence for where a step is, as sentences. floors = DungeonFloors
-- routes for the dungeon (or nil). Pure.
function W.IndoorDirections(step, guide, floors)
    if type(step) ~= "table" then return {} end
    local out = {}
    local g = W.WalkthroughFor(step, guide)
    local b = g and tonumber(step.bossIndex) and g.bosses and g.bosses[tonumber(step.bossIndex)]
    if b and type(b.where) == "string" and b.where ~= "" then
        out[#out + 1] = (L["From the walkthrough: %s is %s."]):format(b.name or "?", b.where)
    end
    local note = type(step.note) == "string" and step.note or ""
    local way = note:match("The way there: ([^%.]+)%.")
    local floor = note:match("Floor: ([^%.]+)%.")
    if way then out[#out + 1] = (L["The way there: %s."]):format(way)
    elseif floor then out[#out + 1] = (L["On the floor called %s."]):format(floor) end
    if b and not floor and not way then
        for _, route in ipairs(type(floors) == "table" and floors or {}) do
            for _, f in ipairs(route.floors or {}) do
                for _, s in ipairs(f.stops or {}) do
                    if s[1] == b.name then out[#out + 1] = (L["On the floor map: %s, on %s."]):format(b.name, f.name or "?") end
                end
            end
        end
    end
    return out
end

function W:IndoorLine(step, guide)
    if PositionKnown() then return nil end
    local g = W.WalkthroughFor(step, guide)
    local floors = g and E.DungeonFloors and E.DungeonFloors[tonumber(g.instanceId) or 0]
    local lines = W.IndoorDirections(step, guide, floors)
    if #lines == 0 then return nil end
    return L["No map position here."] .. " " .. table.concat(lines, " ")
end

E:RegisterNoteLine("indoorDirections", function(step, guide)
    local ok, line = pcall(W.IndoorLine, W, step, guide)
    return ok and line or nil
end, 15)
