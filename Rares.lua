-- AetherGuide/Rares.lua
-- Rares worth a detour (roadmap #69). Rare monsters near you or near your
-- next step, at a level you can take on, from the reference NPC data (the
-- same data as /ag npc). Each new zone says which rares are close; /ag rares
-- lists them and /ag rares <n> points the arrow at one.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Rares = {}
Engine.Rares = Rares

Engine:RegisterSetting({
    key = "rareAlerts", section = "quests",
    label = "Rares near your route",
    tooltip = "When you enter a zone, name rare monsters near you or your next step at a level you can take on. /ag rares lists them.",
    default = true,
})

Rares.RANGE = 600       -- yards from you or the step
Rares.BELOW, Rares.ABOVE = 4, 2 -- levels under and over yours that count

local function Data()
    local R = Engine.ReferenceWorld
    return R and R.Data and R:Data("npcs") or nil, R
end

-- Rares on map `mid` within reach of any of `points` (world positions: { cont, x, y }).
function Rares:Near(mid, points, level)
    local npcs = Data()
    local out = {}
    if not (npcs and mid) then return out end
    level = level or ((UnitLevel and UnitLevel("player")) or 1)
    for id, n in pairs(npcs) do
        if n.rare and not n.elite and (n.maxLevel or 0) >= level - self.BELOW and (n.minLevel or 99) <= level + self.ABOVE then
            local best
            for m, x, y in (n.spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
                if tonumber(m) == mid then
                    x, y = tonumber(x), tonumber(y)
                    local c, wx, wy = Engine:GetStepWorldPos({ zoneMapId = mid, x = x, y = y })
                    for _, p in ipairs(wx and points or {}) do
                        local yards = p.cont == c and math.sqrt((wx - p.x) ^ 2 + (wy - p.y) ^ 2) or nil
                        if yards and yards <= self.RANGE and (not best or yards < best.yards) then
                            best = { id = id, name = n.name, minLevel = n.minLevel, maxLevel = n.maxLevel, mapId = mid, x = x, y = y, yards = yards }
                        end
                    end
                end
            end
            if best then out[#out + 1] = best end
        end
    end
    table.sort(out, function(a, b) return a.yards < b.yards end)
    return out
end

-- Rares near you now and near the active step.
function Rares:Current()
    local _, R = Data()
    local mid = R and R.PlayerPoint and R:PlayerPoint()
    if not mid then return {} end
    local points = {}
    local c, x, y = Engine:GetPlayerWorldPos()
    if x then points[#points + 1] = { cont = c, x = x, y = y } end
    local step = Engine:GetActiveStep()
    if step then
        c, x, y = Engine:GetStepWorldPos(step)
        if x then points[#points + 1] = { cont = c, x = x, y = y } end
    end
    return self:Near(mid, points)
end

local function LevelText(r)
    if r.minLevel == r.maxLevel then return tostring(r.minLevel) end
    return ("%d-%d"):format(r.minLevel, r.maxLevel)
end

function Rares:Line(r, i)
    return (L["%d. %s (level %s), about %d yards"]):format(i, r.name, LevelText(r), math.floor(r.yards / 10 + 0.5) * 10)
end

local function Say(msg) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg) end

local last = {}
function Rares:Announce()
    if not Engine:GetSetting("rareAlerts") then return end
    local list = self:Current()
    if #list == 0 then return end
    local names = {}
    for i = 1, math.min(3, #list) do names[#names + 1] = list[i].name end
    local key = table.concat(names, "|")
    if last.key == key then return end
    last.key, last.list = key, list
    Say((L["rares nearby: %s. /ag rares to see them, /ag rares 1 to point the way."]):format(table.concat(names, ", ")))
end

local events = AetherGuide:EventFrame("Rares")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
events:SetScript("OnEvent", Engine:Guard("rares", function()
    local run = function() Rares:Announce() end
    if C_Timer and C_Timer.After then C_Timer.After(3, run) else run() end
end))

Engine:RegisterSlash("rares", function(rest)
    local n = tonumber((rest or ""):match("%d+"))
    local list = Rares:Current()
    if n then
        local r = list[n]
        if not r then Say(L["no rare with that number. Type /ag rares to see the list."]); return end
        Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = r.mapId, x = r.x, y = r.y, note = r.name }, true)
        Say((L["pointing at %s. Rares don't always stand where they spawn last time."]):format(r.name))
        return
    end
    if #list == 0 then Say(L["no rares at your level close to you or your next step."]); return end
    for i = 1, math.min(8, #list) do print("  " .. Rares:Line(list[i], i)) end
end, "rare monsters near you or your next step; /ag rares <n> points the way")
