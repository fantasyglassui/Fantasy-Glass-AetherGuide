-- AetherGuide/ExpeditionThemes.lua
-- 7.0 explorer expeditions (7029): themed adventures across your continent,
-- built on the treasure expeditions (Expeditions.lua) and the trip the arrow
-- follows (Discovery.lua). Each theme picks its stops from data the add-on
-- already has, near your level and on the continent you're on, nearest
-- first:
--   history   the story chains you haven't finished, where each one starts
--             (the Explorer pack's Lore chains)
--   secrets   the world secrets you haven't found (MapSecrets.lua)
--   frontier  the areas you haven't explored in zones at your level (Atlas.lua)
--   towns     the towns you haven't stamped in your passport (Settlements.lua,
--             Passport.lua), or every town when the passport is off
--   caves     caves and mines by name, and the ways in you know (Environment.lua)
--   rares     rares at your level you haven't killed (Rares.lua)
--   /ag expedition themes               the themes, with how many stops each has
--   /ag expedition theme <name> [zone]  go: the arrow takes you round
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local XT = {}
E.ExpeditionThemes = XT

XT.MAX_STOPS = 12
XT.TOO_HIGH = 3
XT.RARE_BELOW, XT.RARE_ABOVE = 8, 3

local function WI() return E.World end
local function DJ() return E.Discovery end

XT.ORDER = { "history", "secrets", "frontier", "towns", "caves", "rares" }
XT.LABEL = {
    history = L["History: the stories you haven't finished"],
    secrets = L["Secrets: world secrets you haven't found"],
    frontier = L["Frontier: areas you haven't explored"],
    towns = L["Towns: the towns of your side"],
    caves = L["Caves: caves, mines and ways underground"],
    rares = L["Rares: rares at your level you haven't killed"],
}
XT.TITLE = {
    history = L["History expedition"], secrets = L["Secrets expedition"], frontier = L["Frontier expedition"],
    towns = L["Grand tour of the towns"], caves = L["Underground expedition"], rares = L["Rare hunt"],
}

local function Fits(map, level)
    local ZL = E.ZoneLevels
    local low
    if ZL and ZL.Range then low = ZL:Range(map) end
    return not low or low <= level + XT.TOO_HIGH
end

---------------------------------------------------------------------------
-- Stops of each theme: { { map, x, y, label } } (before the continent cut)
---------------------------------------------------------------------------
XT.BUILD = {}

XT.BUILD.history = function(level)
    local out = {}
    local LO = E.Lore
    for _, c in ipairs(LO and LO.Chains and LO:Chains() or {}) do
        if #c.quests > 0 and c.done < #c.quests then
            local g = E:GetGuide(c.id)
            for _, s in ipairs(g and g.steps or {}) do
                if tonumber(s.x) and tonumber(s.y) and s.zoneMapId and (s.action == "ACCEPT" or s.action == "TRAVEL") then
                    if not E:IsQuestDone(tonumber(s.questId) or -1) then
                        out[#out + 1] = { map = s.zoneMapId, x = tonumber(s.x), y = tonumber(s.y), label = (L["Story: %s"]):format(c.title) }
                        break
                    end
                end
            end
        end
    end
    return out
end

XT.BUILD.secrets = function()
    local out = {}
    local MS = E.MapSecrets
    if MS then MS:EnsureData() end
    for map, list in pairs(MS and MS.spots or {}) do
        for _, s in ipairs(list) do
            if not DJ():FoundSecret(map, s) then out[#out + 1] = { map = map, x = s.x, y = s.y, label = s.name } end
        end
    end
    return out
end

XT.BUILD.frontier = function(level)
    local out = {}
    local AT = E.Atlas
    for _, z in ipairs(AT and AT:Zones() or {}) do
        if Fits(z.map, level) then
            for _, a in ipairs(z.left) do out[#out + 1] = { map = z.map, x = a.x, y = a.y, label = a.name or tostring(a.area) } end
        end
    end
    return out
end

XT.BUILD.towns = function()
    local out = {}
    local ST, PP = E.Settlements, E.Passport
    local got = PP and PP.On() and PP:GotSet() or {}
    local side = WI().Side()
    for _, t in ipairs(ST and ST:All() or {}) do
        if ST.Friendly(t, side) and not got["town:" .. t.key] then
            out[#out + 1] = { map = t.map, x = t.x, y = t.y, label = ST.Name(t) }
        end
    end
    return out
end

XT.BUILD.caves = function(level)
    local out = {}
    local EN = E.Environment
    if not EN then return out end
    for map in pairs(DJ():KnownZones()) do
        if Fits(map, level) then
            for _, a in ipairs(EN:CaveAreas(map)) do out[#out + 1] = { map = map, x = a.x, y = a.y, label = a.name } end
            for _, w in ipairs(EN:WaysIn(map)) do out[#out + 1] = { map = map, x = w.x, y = w.y, label = L["A way in"] } end
        end
    end
    return out
end

XT.BUILD.rares = function(level)
    local out = {}
    local R = E.Rares
    if not (R and R.Index) or not WI().NpcData(true) then return out end
    for map, ids in pairs(R:Index().byZone) do
        for _, id in ipairs(ids) do
            local e = R:Entry(id)
            if e and not e.killed and not e.elite and (e.maxLevel or 0) >= level - XT.RARE_BELOW and (e.minLevel or 99) <= level + XT.RARE_ABOVE then
                for _, p in ipairs(e.points) do
                    if p.map == map then out[#out + 1] = { map = map, x = p.x, y = p.y, label = (L["%s (rare)"]):format(e.name) }; break end
                end
            end
        end
    end
    return out
end

-- Keep the stops on continent `cont` (or in `zone`), give each its world
-- spot, put them nearest first from `me` and keep `max`. Pure but for
-- `world(map, x, y)`.
function XT.Pick(stops, world, me, cont, zone, max)
    local list = {}
    for _, s in ipairs(stops or {}) do
        if not zone or s.map == zone then
            local w = world(s.map, s.x, s.y)
            if w and (zone or not cont or w.cont == cont) then
                list[#list + 1] = { map = s.map, x = w.x, y = w.y, mx = s.x, my = s.y, label = s.label, world = w }
            end
        end
    end
    local D = DJ()
    local ordered = D.Order(list, me and { x = me.x, y = me.y } or nil)
    local out = {}
    for i = 1, math.min(max or XT.MAX_STOPS, #ordered) do
        local s = ordered[i]
        out[i] = { map = s.map, x = s.mx, y = s.my, label = s.label, world = s.world }
    end
    return out
end

function XT:Stops(theme, zone)
    local build = XT.BUILD[theme]
    if not build then return nil end
    local level = WI().Level()
    local ok, raw = pcall(build, level)
    if not ok then E:ReportError("expedition themes", raw); return {} end
    local me = DJ().Me()
    return XT.Pick(raw, DJ().World, me, me and me.cont, zone, XT.MAX_STOPS), #raw
end

function XT:ShowThemes()
    E:Print(L["Themed expeditions on your continent (/ag expedition theme <name> to go):"])
    for _, theme in ipairs(XT.ORDER) do
        local stops = self:Stops(theme)
        AetherGuide.Out(("  %s - %s"):format(theme, XT.LABEL[theme]) .. ": " .. (L["%d stops"]):format(#stops))
    end
end

function XT:Start(theme, zoneText)
    if not XT.BUILD[theme] then E:Print(L["Pick a theme: history, secrets, frontier, towns, caves or rares."]); return end
    local zone
    if zoneText and zoneText:match("%S") then
        zone = DJ():FindZone(zoneText)
        if not zone then E:Print(L["No zone by that name."]); return end
    end
    local stops = self:Stops(theme, zone)
    if #stops == 0 then E:Print(L["Nothing for that theme near you now."]); return end
    local n = E.Trip:Start(XT.TITLE[theme], stops, "theme:" .. theme)
    if n == 0 then E:Print(L["Those stops can't be placed on the map here."]); return end
    local names = {}
    for i = 1, math.min(4, #stops) do names[i] = stops[i].label end
    E:Print((L["%s: %d stops, nearest first, starting with %s. /ag trip next skips one, /ag trip stop ends it."]):format(
        XT.TITLE[theme], n, table.concat(names, ", ")))
end

-- /ag expedition: the themes are words of their own; everything else is the
-- treasure expedition as before.
local base = E.slashCommands and E.slashCommands.expedition
if base then
    local fn = base.fn
    base.fn = function(rest, ...)
        local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
        word = word:lower()
        if word == "themes" then return XT:ShowThemes() end
        if word == "theme" then
            local theme, zone = arg:lower():match("^(%S*)%s*(.-)$")
            if theme == "" then return XT:ShowThemes() end
            return XT:Start(theme, zone)
        end
        return fn(rest, ...)
    end
    base.help = L["the zones worth a trip for chests, rares and secrets, and themed expeditions (/ag expedition themes)"]
end
