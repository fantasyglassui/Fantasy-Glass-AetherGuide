-- AetherGuide/WorldBosses.lua
-- World boss sightings (4.0, with the Endgame pack's world boss guide). The
-- data has no spawn or respawn times, so AetherGuide learns from the game:
-- when you target, mouse over or see the nameplate of a world boss a loaded
-- guide lists (guide.worldBosses = { { npcId = 6109, name = "Azuregos" } }),
-- or see one die, it's saved for the account. Steps with that npcId show when
-- you last saw it alive and killed, and /ag worldbosses lists them all.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local WB = {}
Engine.WorldBosses = WB

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Now() return time and time() or 0 end

local function Log()
    if not AetherGuideDB then return {} end
    AetherGuideDB.worldBossLog = AetherGuideDB.worldBossLog or {}
    return AetherGuideDB.worldBossLog
end

-- { [npcId] = name } from the loaded guides.
function WB:Watched()
    if self.watched and self.revision == Engine.registryRevision then return self.watched end
    local out = {}
    for _, g in pairs(Engine:GetAllGuides() or {}) do
        if type(g.worldBosses) == "table" then
            for _, b in ipairs(g.worldBosses) do
                if type(b) == "table" and tonumber(b.npcId) then out[tonumber(b.npcId)] = b.name or tostring(b.npcId) end
            end
        end
    end
    self.watched, self.revision = out, Engine.registryRevision
    return out
end

-- kind = "seen" or "killed". Returns true if it was saved.
function WB:Record(npcId, kind, at)
    npcId = tonumber(npcId)
    if not npcId or not self:Watched()[npcId] or (kind ~= "seen" and kind ~= "killed") then return false end
    local log = Log()
    local e = log[npcId] or {}
    e[kind] = at or Now()
    log[npcId] = e
    return true
end

-- "3 days", "5 hours", "12 minutes" or "just now".
function WB.Ago(seconds)
    seconds = math.max(0, seconds or 0)
    if seconds >= 86400 then return (L["%d days"]):format(math.floor(seconds / 86400)) end
    if seconds >= 3600 then return (L["%d hours"]):format(math.floor(seconds / 3600)) end
    if seconds >= 60 then return (L["%d minutes"]):format(math.floor(seconds / 60)) end
    return L["just now"]
end

function WB:Line(npcId, now)
    local e = Log()[tonumber(npcId) or 0]
    now = now or Now()
    if not e then return L["You haven't seen it yet. AetherGuide notes it when you do."] end
    local parts = {}
    if e.seen then parts[#parts + 1] = (L["seen alive %s ago"]):format(WB.Ago(now - e.seen)) end
    if e.killed then parts[#parts + 1] = (L["seen killed %s ago"]):format(WB.Ago(now - e.killed)) end
    return (L["You last saw it: %s."]):format(table.concat(parts, ", "))
end

Engine:RegisterNoteLine("worldBoss", function(step)
    if type(step) ~= "table" or not tonumber(step.npcId) or not WB:Watched()[tonumber(step.npcId)] then return nil end
    return AetherGuide:ThemeText(L["|cff99ccffSightings:|r "]) .. WB:Line(step.npcId)
end, 13)

---------------------------------------------------------------------------
-- Watching the game
---------------------------------------------------------------------------
local function NpcId(guid)
    guid = Engine.Plain(guid)
    if Engine.Walkthrough and Engine.Walkthrough.NpcIdFromGUID then return Engine.Walkthrough.NpcIdFromGUID(guid) end
    return nil
end

function WB:SeeUnit(unit)
    if not UnitGUID or not unit then return end
    local id = NpcId(UnitGUID(unit))
    if not id or not self:Watched()[id] then return end
    local dead = UnitIsDead and Engine.Plain(UnitIsDead(unit))
    self:Record(id, dead and "killed" or "seen")
end

local frame = AetherGuide:EventFrame("WorldBosses")
WB.frame = frame
for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED", "COMBAT_LOG_EVENT_UNFILTERED" }) do
    AetherGuide.SafeRegister(frame, e)
end
frame:SetScript("OnEvent", Engine:Guard("worldBosses", function(_, event, unit)
    if event == "PLAYER_TARGET_CHANGED" then WB:SeeUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then WB:SeeUnit("mouseover")
    elseif event == "NAME_PLATE_UNIT_ADDED" then WB:SeeUnit(unit)
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if not CombatLogGetCurrentEventInfo or not next(WB:Watched()) then return end
        local _, sub, _, _, _, _, _, destGUID = CombatLogGetCurrentEventInfo()
        if Engine.Plain(sub) ~= "UNIT_DIED" then return end
        local id = NpcId(destGUID)
        if id then WB:Record(id, "killed") end
    end
end))

Engine:RegisterSlash("worldbosses", function()
    local watched = WB:Watched()
    if not next(watched) then
        Say(L["no world boss guide is loaded. Open the Endgame pack's World bosses guide first."])
        return
    end
    Say(L["world bosses you've seen (saved for all your characters):"])
    local ids = {}
    for id in pairs(watched) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return tostring(watched[a]) < tostring(watched[b]) end)
    for _, id in ipairs(ids) do AetherGuide.Out("  " .. tostring(watched[id]) .. ": " .. WB:Line(id)) end
end, L["when you last saw each world boss alive or killed"])
