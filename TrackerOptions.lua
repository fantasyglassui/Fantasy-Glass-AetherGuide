-- AetherGuide/TrackerOptions.lua
-- How the tracker behaves around you (roadmap, 4.0):
--   * Combat fade: the tracker and arrow fade while you're in combat.
--   * Quiet places: hide them in cities, battlegrounds or dungeons and raids.
--   * Distance units: yards or meters.
-- Each place is its own setting; the tracker comes back as soon as you leave.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local T = {}
Engine.TrackerOptions = T

T.COMBAT_ALPHA = 0.25
T.YARD = 0.9144 -- meters

Engine:RegisterSetting({
    key = "combatFade", section = "display", default = false,
    label = "Fade in combat",
    tooltip = "The tracker and the arrow fade while you're in combat.",
    onChange = function() T:Apply() end,
})
Engine:RegisterSetting({
    key = "hideInCities", section = "display", default = false,
    label = "Hide in cities",
    tooltip = "Hide the tracker and the arrow while you're in a capital city.",
    onChange = function() T:Apply() end,
})
Engine:RegisterSetting({
    key = "hideInBattlegrounds", section = "display", default = false,
    label = "Hide in battlegrounds",
    tooltip = "Hide the tracker and the arrow while you're in a battleground.",
    onChange = function() T:Apply() end,
})
Engine:RegisterSetting({
    key = "hideInDungeons", section = "display", default = false,
    label = "Hide in dungeons and raids",
    tooltip = "Hide the tracker and the arrow inside dungeons and raids (dungeon walkthroughs stay shown).",
    onChange = function() T:Apply() end,
})
Engine:RegisterSetting({
    key = "useMeters", section = "display", default = false,
    label = "Distances in meters",
    tooltip = "Show distances in meters instead of yards.",
})

---------------------------------------------------------------------------
-- Pure helpers (tested)
---------------------------------------------------------------------------
-- "%d yds" style text for a distance in yards, in the chosen unit.
function T.FormatDistance(yards, meters)
    if not yards then return nil end
    local n = meters and yards * T.YARD or yards
    if n >= 1000 then
        local tenths = math.floor(n / 100 + 0.5) / 10
        return meters and (L["%.1f km"]):format(tenths) or (L["%.1fk yds"]):format(tenths)
    end
    return (meters and L["%d m"] or L["%d yds"]):format(math.floor(n + 0.5))
end

-- Should the tracker hide here? place = { city, instanceType, walkthrough }
function T.ShouldHide(place, settings)
    if place.instanceType == "pvp" or place.instanceType == "arena" then return settings.hideInBattlegrounds == true end
    if place.instanceType == "party" or place.instanceType == "raid" then
        return settings.hideInDungeons == true and not place.walkthrough
    end
    return place.city == true and settings.hideInCities == true
end

---------------------------------------------------------------------------
-- Where you are
---------------------------------------------------------------------------
-- Capital cities by map ID (Stormwind, Ironforge, Darnassus, Orgrimmar,
-- Thunder Bluff, Undercity).
T.CITIES = { [1453] = true, [1455] = true, [1457] = true, [1454] = true, [1456] = true, [1458] = true }

function T:Place()
    local place = {}
    if IsInInstance then
        local inside, kind = IsInInstance()
        if inside then place.instanceType = kind end
    end
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    place.city = map ~= nil and T.CITIES[map] == true
    local guide = Engine:GetActiveGuide()
    place.walkthrough = guide ~= nil and guide.kind == "walkthrough"
    return place
end

local function Settings()
    return {
        hideInCities = Engine:GetSetting("hideInCities"),
        hideInBattlegrounds = Engine:GetSetting("hideInBattlegrounds"),
        hideInDungeons = Engine:GetSetting("hideInDungeons"),
    }
end

local function Frames()
    local list = {}
    if _G.AetherGuideTrackerFrame then list[#list + 1] = _G.AetherGuideTrackerFrame end
    if Engine.ArrowWindow and Engine.ArrowWindow.frame then list[#list + 1] = Engine.ArrowWindow.frame end
    return list
end

-- Hidden here, and faded in combat: applied on top of whatever the player
-- chose (a tracker you hid yourself stays hidden).
T.hiddenHere = false
function T:Apply()
    local hide = T.ShouldHide(self:Place(), Settings())
    local fade = Engine:GetSetting("combatFade") and InCombatLockdown and InCombatLockdown()
    for _, f in ipairs(Frames()) do
        if hide then
            if f:IsShown() then f.agHiddenHere = true; f:Hide() end
        elseif f.agHiddenHere then
            f.agHiddenHere = nil
            if not (AetherGuideDB and AetherGuideDB.hidden and f == _G.AetherGuideTrackerFrame) then f:Show() end
        end
        if f.SetAlpha then
            if fade then
                if not f.agAlpha then f.agAlpha = f:GetAlpha() or 1 end
                f:SetAlpha(T.COMBAT_ALPHA)
            elseif f.agAlpha then
                f:SetAlpha(f.agAlpha)
                f.agAlpha = nil
            end
        end
    end
    T.hiddenHere = hide
end

local events = AetherGuide:EventFrame("TrackerOptions")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("trackerOptions", function(_, event)
    -- Combat starts before InCombatLockdown says so: go by the event.
    if event == "PLAYER_REGEN_DISABLED" and Engine:GetSetting("combatFade") then
        for _, f in ipairs(Frames()) do
            if f.SetAlpha then
                if not f.agAlpha then f.agAlpha = f:GetAlpha() or 1 end
                f:SetAlpha(T.COMBAT_ALPHA)
            end
        end
        return
    end
    T:Apply()
end))
Engine:RegisterCallback("STEP_CHANGED", function() T:Apply() end)
