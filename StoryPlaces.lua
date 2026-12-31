-- AetherGuide/StoryPlaces.lua
-- 8.3 Aether Lore and Storytelling: the places where the documented stories
-- happen. A story place is a spot where a step of one of the Explorer pack's
-- story chains (Lore.lua) takes, does or hands in a quest; spots close
-- together are one place, named after who stands there when a route note
-- says so. Nothing here is invented: no place exists without a pack step.
--
--   Lore tours (8205)         /ag lore tour [zone||story]: the story places of
--                             your zone (or of one story, in story order)
--                             put on your trip (Itinerary.lua), places you
--                             haven't found first. /ag trip go walks it.
--   Story places (8209)       /ag lore places [zone]: the zone's story places,
--                             found or not. A place counts as found when you
--                             finished a quest of it, or, with
--                             "Note story places you visit" on, when you
--                             walked by it. /ag challenges start lore makes
--                             "every story place in this zone" a challenge.
-- Visits are kept per character in AetherGuideCharDB.loreVisits (newest
-- SP.KEEP), only with the setting on; /ag lore places clear forgets them.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local LO, ST = E.Lore, E.Storytelling
if not (LO and ST) then return end

local SP = {}
E.StoryPlaces = SP

SP.KEEP = 500        -- places remembered as visited
SP.GRID = 3          -- map units (0-100): spots this close are one place
SP.NEAR = 40         -- yards: walking this close finds a place
SP.CACHE = 30        -- seconds the place list is kept
SP.LIST = 12         -- places listed in chat

E:RegisterSetting({
    key = "storyPlaceVisits", section = "quests", default = false,
    label = L["Note story places you visit"],
    tooltip = L["Remember the story places you walk by, for /ag lore places and the story place challenge. Kept on this computer for this character; /ag lore places clear forgets them."],
})

local function P(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Now() return (time and time()) or os.time() end
local function Clock() return (GetTime and P(GetTime())) or os.clock() end
local function ZoneName(map) return (E.Discovery and E.Discovery.ZoneName(map)) or ("#" .. tostring(map)) end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function On() return E:GetSetting("storyPlaceVisits") == true end

---------------------------------------------------------------------------
-- The places (pure)
---------------------------------------------------------------------------
function SP.Key(map, x, y)
    return ("%d:%d:%d"):format(map, math.floor(x / SP.GRID), math.floor(y / SP.GRID))
end

-- Places from stories: list = { { chain, steps } }. Returns places in story
-- order: { key, map, x, y (0-100), name, story (the first one's title), chain,
-- chains = { [id] = true }, quests = { q = true } }. Pure
-- but for ST.NoteNpc.
function SP.FromStories(list)
    local by, out = {}, {}
    for _, item in ipairs(list) do
        local c = item.chain
        for _, s in ipairs(item.steps or {}) do
            local map, x, y = tonumber(s.zoneMapId), tonumber(s.x), tonumber(s.y)
            local q = tonumber(s.questId)
            if map and x and y and q and (s.action == "ACCEPT" or s.action == "TURNIN" or s.action == "COMPLETE") then
                local key = SP.Key(map, x, y)
                local p = by[key]
                if not p then
                    p = { key = key, map = map, x = x, y = y, story = c.title, chain = c.id, chains = {}, quests = {} }
                    by[key] = p
                    out[#out + 1] = p
                end
                p.chains[c.id] = true
                p.quests[q] = true
                if not p.name and s.action ~= "COMPLETE" then p.name = ST.NoteNpc(s.note, s.action) end
            end
        end
    end
    for _, p in ipairs(out) do
        p.name = p.name or (L["a place in %s"]):format(p.story)
    end
    return out
end

-- Found: a quest of the place done or taken, or a visit kept. Pure.
function SP.Found(p, visits, isDone)
    if visits and visits[p.key] then return true end
    for q in pairs(p.quests) do if isDone(q) then return true end end
    return false
end

-- { done, total } for places on one map. Pure.
function SP.Count(places, map, visits, isDone)
    local done, total = 0, 0
    for _, p in ipairs(places) do
        if not map or p.map == map then
            total = total + 1
            if SP.Found(p, visits, isDone) then done = done + 1 end
        end
    end
    return { done = done, total = total }
end

-- Keep a visit; the oldest go past cap. Pure on the table.
function SP.Remember(visits, key, now, cap)
    visits[key] = { at = now }
    local n, oldest, oldestAt = 0, nil, nil
    for k, v in pairs(visits) do
        n = n + 1
        local at = type(v) == "table" and tonumber(v.at) or 0
        if not oldestAt or at < oldestAt then oldest, oldestAt = k, at end
    end
    if n > (cap or SP.KEEP) and oldest then visits[oldest] = nil end
    return visits
end

---------------------------------------------------------------------------
-- Live
---------------------------------------------------------------------------
SP.cache = nil
function SP:All()
    local now = Clock()
    if self.cache and now - self.cache.at < SP.CACHE then return self.cache.list end
    local list = {}
    for _, c in ipairs(ST:Chains()) do
        local g = E.GetGuide and E:GetGuide(c.id)
        if g and type(g.steps) == "table" then list[#list + 1] = { chain = c, steps = g.steps } end
    end
    local places = SP.FromStories(list)
    self.cache = { at = now, list = places }
    return places
end

function SP.Visits(create)
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local v = AetherGuideCharDB.loreVisits
    if type(v) ~= "table" then
        if not create then return nil end
        v = {}
        AetherGuideCharDB.loreVisits = v
    end
    return v
end

function SP:Here(map)
    local out = {}
    for _, p in ipairs(self:All()) do if p.map == map then out[#out + 1] = p end end
    return out
end

function SP:Part(map)
    return SP.Count(self:All(), map, SP.Visits(false), Done)
end

-- Walking by: the places of your zone within SP.NEAR yards.
function SP:Check()
    if not On() then return end
    local DJ = E.Discovery
    local map = DJ and DJ:CurrentZone()
    if not map then return end
    local me = DJ.Me()
    if not me then return end
    local visits = SP.Visits(true)
    for _, p in ipairs(self:Here(map)) do
        if not visits[p.key] then
            local at = DJ.World(p.map, p.x, p.y)
            local d = at and DJ.Yards(me, at)
            if d and d <= SP.NEAR then
                local was = SP.Found(p, visits, Done)
                SP.Remember(visits, p.key, Now())
                if not was then
                    local c = SP.Count(self:All(), map, visits, Done)
                    if E:GetSetting("mapSecrets")==false then return end
                    Say((L["Story place found: %s (%s). %d of %d here."]):format(p.name, p.story, c.done, c.total))
                end
            end
        end
    end
end

E:RegisterNavigationTask("storyPlaces", 5, function() return On() end, function()
    local ok, err = pcall(SP.Check, SP)
    if not ok and E.ReportError then E:ReportError("story places", err) end
end)

---------------------------------------------------------------------------
-- 8205 Lore tours
---------------------------------------------------------------------------
-- A tour's places: not found first (in their order), then found ones. Pure.
function SP.TourOrder(places, visits, isDone, max)
    local todo, seen = {}, {}
    for _, p in ipairs(places) do if not SP.Found(p, visits, isDone) then todo[#todo + 1] = p end end
    for _, p in ipairs(places) do if SP.Found(p, visits, isDone) then seen[#seen + 1] = p end end
    local out = {}
    for _, list in ipairs({ todo, seen }) do
        for _, p in ipairs(list) do
            if #out >= (max or 12) then return out end
            out[#out + 1] = p
        end
    end
    return out
end

function SP:Tour(arg)
    if E:GetSetting("mapSecrets")==false then return Say(L["Story places hidden."]) end
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local DJ = E.Discovery
    local places, head
    local c = arg ~= "" and ST.FindChain(ST:Chains(), arg) or nil
    if c then
        places = {}
        for _, p in ipairs(self:All()) do if p.chains[c.id] then places[#places + 1] = p end end
        head = (L["A tour of the story %s"]):format(c.title)
    else
        local map = arg ~= "" and DJ and DJ:FindZone(arg) or (DJ and DJ:CurrentZone())
        if not map then Say(L["No zone or story by that name."]); return end
        places = self:Here(map)
        head = (L["A story tour of %s"]):format(ZoneName(map))
    end
    if #places == 0 then Say(L["No story places known there. They come with the Explorer and achievements pack."]); return end
    local IT = E.Itinerary
    if not (IT and IT.AddStops) then Say(L["The trip planner isn't available."]); return end
    local trip = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.trip) == "table" and AetherGuideCharDB.trip.stops or {}
    local room = (IT.MAX or 12) - #trip
    if room <= 0 then Say(L["Your trip is full: /ag trip clear makes room."]); return end
    local list = SP.TourOrder(places, SP.Visits(false), Done, room)
    local stops = {}
    for _, p in ipairs(list) do
        stops[#stops + 1] = { name = ("%s (%s)"):format(p.name, p.story), map = p.map, x = p.x / 100, y = p.y / 100 }
    end
    local n = IT:AddStops(stops)
    Say((L["%s: %d stops on your trip. /ag trip go starts it."]):format(head, n))
    if #places > n then AetherGuide.Out("  " .. (L["%d more places didn't fit on the trip."]):format(#places - n)) end
    local Pl = E.Places
    if Pl and not c and Pl.notes and Pl.notes[places[1].map] then AetherGuide.Out("  " .. L["/ag lore tells the zone's history on the way."]) end
end

---------------------------------------------------------------------------
-- 8209 Story places and the challenge
---------------------------------------------------------------------------
function SP:Show(arg)
    if E:GetSetting("mapSecrets")==false then return Say(L["Story places hidden."]) end
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if arg:lower() == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.loreVisits = nil end
        Say(L["The story places you visited were forgotten."])
        return
    end
    local DJ = E.Discovery
    local map = arg ~= "" and DJ and DJ:FindZone(arg) or (DJ and DJ:CurrentZone())
    if not map then Say(L["No zone by that name."]); return end
    local places = self:Here(map)
    if #places == 0 then Say((L["No story places known in %s."]):format(ZoneName(map))); return end
    local visits = SP.Visits(false)
    local c = SP.Count(places, nil, visits, Done)
    Say((L["Story places in %s: %d of %d found."]):format(ZoneName(map), c.done, c.total))
    for i = 1, math.min(SP.LIST, #places) do
        local p = places[i]
        local mark = SP.Found(p, visits, Done) and L["found"] or L["not yet"]
        AetherGuide.Out(("  %s (%s), %.0f, %.0f: %s"):format(p.name, p.story, p.x, p.y, mark))
    end
    if #places > SP.LIST then AetherGuide.Out("  " .. (L["and %d more"]):format(#places - SP.LIST)) end
    if c.done < c.total then
        AetherGuide.Out("  " .. L["/ag lore tour puts them on your trip; /ag challenges start lore makes finding them all a challenge."])
        if not On() then AetherGuide.Out("  " .. L["Turn on \"Note story places you visit\" so walking by counts too."]) end
    end
end

-- The challenge part ("lore") for Challenges.lua.
local Ch = E.Challenges
if Ch and Ch.RegisterPart then
    Ch.RegisterPart("lore", function(map) return SP:Part(map) end)
end

-- The nearest story place of your zone you haven't found, for the Adventure Director.
if E.RegisterOpportunitySource then
    E:RegisterOpportunitySource("storyPlaces", function()
        if not On() or E:GetSetting("mapSecrets")==false then return {} end
        local DJ = E.Discovery
        local map = DJ and DJ:CurrentZone()
        if not map then return {} end
        local visits = SP.Visits(false)
        local me = DJ.Me()
        local best, bestD
        for _, p in ipairs(SP:Here(map)) do
            if not SP.Found(p, visits, Done) then
                local at = me and DJ.World(p.map, p.x, p.y)
                local d = at and DJ.Yards(me, at) or 1e6
                if not bestD or d < bestD then best, bestD = p, d end
            end
        end
        if not best then return {} end
        return { { id = "storyplace:" .. best.key, kind = "story", title = (L["Find a story place: %s"]):format(best.name),
            why = (L["A place in the story %s you haven't found"]):format(best.story),
            minutes = 5, difficulty = 1, reward = 0.2, relevance = 0.4, verified = true, command = "/ag lore tour" } }
    end)
end

function SP.HomeItem()
    local DJ = E.Discovery
    local map = DJ and DJ:CurrentZone()
    if not map then return nil end
    local c = SP:Part(map)
    if c.total == 0 then return nil end
    return { text = (L["Story places here: %d of %d"]):format(c.done, c.total),
        tip = function() return L["Story places"], { L["Places in this zone's stories. Click to list them; /ag lore tour puts them on your trip."] } end,
        click = function() SP:Show("") end }
end

ST.WORDS.tour = function(a) return SP:Tour(a) end
ST.WORDS.places = function(a) return SP:Show(a) end
