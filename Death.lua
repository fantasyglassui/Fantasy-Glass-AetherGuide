-- AetherGuide/Death.lua
-- Death helper (roadmap, 4.0): while you're dead, a line under the step says
-- how far your body is, roughly how long the run back takes, and what the
-- spirit healer would cost (resurrection sickness and durability), with a
-- plain suggestion. Nothing shows while you're alive.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Death = {}
Engine.Death = Death

Death.RUN_SPEED = 7       -- yards a second on foot; a ghost is no slower
Death.DURABILITY = 25     -- percent the spirit healer takes off your gear

Engine:RegisterSetting({
    key = "deathHelper", section = "safety",
    label = "Help when you die",
    tooltip = "While you're dead, show how far your body is, how long the run back takes, and what the spirit healer would cost.",
    default = true,
})

-- Seconds of resurrection sickness the spirit healer gives at this level:
-- none up to 10, a minute a level from 11 to 19, ten minutes from 20. Pure.
function Death.SicknessSeconds(level)
    level = tonumber(level) or 1
    if level <= 10 then return 0 end
    if level < 20 then return (level - 10) * 60 end
    return 600
end

-- Run back or take the spirit healer? Pure: yards to your body, your level.
-- Returns "run" or "healer", and the run time in seconds (nil if unknown).
function Death.Advice(yards, level)
    local sick = Death.SicknessSeconds(level)
    if not yards then return sick == 0 and "healer" or "run", nil end
    local runTime = yards / Death.RUN_SPEED
    if sick == 0 then return runTime > 60 and "healer" or "run", runTime end
    return runTime <= sick and "run" or "healer", runTime
end

-- Where your body is in world coordinates, { cont, x, y }, or nil (another
-- map, or unknown). The corpse arrow (CorpseArrow.lua) points here.
function Death:CorpseWorld()
    if not (C_Map and C_Map.GetBestMapForUnit and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then return nil end
    local map = AetherGuide.Plain(C_Map.GetBestMapForUnit("player"))
    if not map then return nil end
    local ok, corpse = pcall(C_DeathInfo.GetCorpseMapPosition, map)
    if not ok or not corpse or not C_Map.GetWorldPosFromMapPos then return nil end
    local cont, world = C_Map.GetWorldPosFromMapPos(map, corpse)
    local P = AetherGuide.Plain
    local wx, wy = world and P(world.x), world and P(world.y)
    if not wx or not wy then return nil end
    return { cont = P(cont), x = wx, y = wy }
end

-- Yards from where you are to your body, or nil (another map, or unknown).
function Death:CorpseYards()
    local c = self:CorpseWorld()
    local pCont, px, py = Engine:GetPlayerWorldPos()
    if not c or not px or c.cont ~= pCont then return nil end
    local dx, dy = c.x - px, c.y - py
    return math.sqrt(dx * dx + dy * dy)
end

local function Format(seconds)
    if Engine.Pace and Engine.Pace.FormatTime then return Engine.Pace.FormatTime(seconds) end
    return ("%dm"):format(math.floor((seconds or 0) / 60 + 0.5))
end

-- The line under the step while you're dead, or nil.
function Death:NoteLine()
    if not Engine:GetSetting("deathHelper") then return nil end
    if not (UnitIsDeadOrGhost and AetherGuide.Plain(UnitIsDeadOrGhost("player"))) then return nil end
    local level = UnitLevel and UnitLevel("player") or 1
    local sick = Death.SicknessSeconds(level)
    local ghost = UnitIsGhost and AetherGuide.Plain(UnitIsGhost("player"))
    local yards = ghost and self:CorpseYards() or nil
    local advice, runTime = Death.Advice(yards, level)
    local head = AetherGuide:ThemeText(L["|cffff6666You died.|r "])
    local parts = {}
    if not ghost then
        parts[#parts + 1] = L["Release your spirit, then head back to your body."]
    elseif yards then
        parts[#parts + 1] = (L["Your body is %d yards away, about %s on foot."]):format(math.floor(yards + 0.5), Format(runTime))
    else
        parts[#parts + 1] = L["Your body is marked on your minimap."]
    end
    if sick > 0 then
        parts[#parts + 1] = (L["The spirit healer costs %s of resurrection sickness and %d%% durability."]):format(Format(sick), Death.DURABILITY)
    else
        parts[#parts + 1] = (L["The spirit healer costs no sickness at your level, only %d%% durability."]):format(Death.DURABILITY)
    end
    if ghost and yards then
        parts[#parts + 1] = advice == "run" and L["Running back is the better deal."] or L["The spirit healer is worth it this time."]
    end
    return head .. table.concat(parts, " ")
end

Engine:RegisterNoteLine("death", function() return Death:NoteLine() end, 5)
