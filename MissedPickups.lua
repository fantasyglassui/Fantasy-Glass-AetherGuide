-- AetherGuide/MissedPickups.lua
-- Missed pickup alert (4.5): when you open the flight map, or leave a zone,
-- with a quest the route picks up in that zone still not taken (and the
-- route needs it later: an objective or hand-in still ahead), a line in chat
-- names it before you go. Pickups you skipped on purpose (/ag skip), quests
-- you can no longer take and ones for other classes are left out.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local MP = {}
Engine.MissedPickups = MP

MP.MAX_NAMES = 4

Engine:RegisterSetting({
    key = "missedPickups", section = "quests", default = true,
    label = "Missed pickup alert",
    tooltip = "When you open the flight map or leave a zone, say if a quest the route needs later was never picked up there.",
})

local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) and true or false end
local function Done(q) return Engine.IsQuestDone and Engine:IsQuestDone(q) or false end

-- The zone a map belongs to (walks up from a city or cave to its zone).
function MP.ZoneOf(mapId)
    mapId = tonumber(mapId)
    local guard = 0
    while mapId and C_Map and C_Map.GetMapInfo and guard < 6 do
        local info = C_Map.GetMapInfo(mapId)
        local t = info and tonumber(Engine.Plain(info.mapType))
        if not info or not t or t <= 3 or not info.parentMapID or info.parentMapID == 0 then break end
        mapId, guard = info.parentMapID, guard + 1
    end
    return mapId
end

-- Pickups behind the current step, in zone, never taken, that the route
-- still needs: list of quest ids.
function MP.Find(guide, idx, zone)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not idx or not zone then return {} end
    local out, seen = {}, {}
    for i = 1, math.min(idx - 1, #guide.steps) do
        local s = guide.steps[i]
        local q = tonumber(s.questId)
        if q and not seen[q] and s.action == "ACCEPT" and MP.ZoneOf(s.zoneMapId) == zone
            and Engine:IsStepApplicable(s) and not Engine:IsStepSkipped(guide.id, i)
            and not OnQuest(q) and not Done(q) and Engine:QuestAvailability(s, guide) == "ok" then
            for k = idx, #guide.steps do
                local t = guide.steps[k]
                if tonumber(t.questId) == q and (t.action == "TURNIN" or t.action == "COMPLETE")
                    and Engine:IsStepApplicable(t) and not Engine:IsStepSkipped(guide.id, k) then
                    seen[q] = true
                    out[#out + 1] = q
                    break
                end
            end
        end
    end
    return out
end

MP.told = {}
-- why = "fly" or "leave". Returns the text said, or nil.
function MP:Check(zone, why)
    if not Engine:GetSetting("missedPickups") or not zone then return nil end
    local _, idx, guide = Engine:GetActiveStep()
    if not guide then return nil end
    local list, names = {}, {}
    for _, q in ipairs(MP.Find(guide, idx, zone)) do
        if not self.told[q] then list[#list + 1] = q end
    end
    if #list == 0 then return nil end
    for i, q in ipairs(list) do
        self.told[q] = true
        if i <= MP.MAX_NAMES then names[#names + 1] = Engine:QuestTitle(q) or ("#" .. q)
        elseif i == MP.MAX_NAMES + 1 then names[#names + 1] = (L["%d more"]):format(#list - MP.MAX_NAMES) end
    end
    local fmt = why == "fly" and L["before you fly: you never picked up %s here, and the route needs it later."]
        or L["you left without picking up %s, and the route needs it later."]
    local text = fmt:format(table.concat(names, ", "))
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. AetherGuide:ThemeText("|cffffb366") .. text .. "|r")
    return text
end

local function PlayerZone()
    local m = C_Map and C_Map.GetBestMapForUnit and Engine.Plain(C_Map.GetBestMapForUnit("player"))
    return MP.ZoneOf(m)
end

if CreateFrame then
    local lastZone
    local events = AetherGuide:EventFrame("MissedPickups")
    AetherGuide.SafeRegister(events, "TAXIMAP_OPENED")
    AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
    AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent", Engine:Guard("missedPickups", function(_, event)
        local zone = PlayerZone()
        if event == "TAXIMAP_OPENED" then
            MP:Check(zone, "fly")
        elseif event == "ZONE_CHANGED_NEW_AREA" and lastZone and zone and zone ~= lastZone then
            MP:Check(lastZone, "leave")
        end
        if zone then lastZone = zone end
    end))
end
