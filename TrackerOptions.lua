-- AetherGuide/TrackerOptions.lua
-- How the tracker behaves around you (roadmap, 4.0):
--   * Combat fade: the tracker and arrow fade while you're in combat.
--   * Quiet places: hide them in cities, battlegrounds or dungeons and raids.
--   * Distance units: yards or meters.
--   * 5.0 #104: fade the tracker when you're not pointing at it, and hide it
--     (with the arrow) during combat.
-- Each place is its own setting; the tracker comes back as soon as you leave.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local T = {}
Engine.TrackerOptions = T

T.COMBAT_ALPHA = 0.25
T.AWAY_ALPHA = 0.4 -- not pointing at the tracker
T.inCombat = false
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
    key = "hideInCombat", section = "display", default = false,
    label = L["Hide in combat"],
    tooltip = L["Hide the tracker and the arrow while you fight. They come back when the fight ends."],
    onChange = function() T:Apply() end,
})
Engine:RegisterSetting({
    key = "fadeWhenAway", section = "display", default = false,
    label = L["Fade when not pointed at"],
    tooltip = L["The tracker fades until you point at it with the mouse."],
    onChange = function() T:ApplyAlpha() end,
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

-- Should the tracker hide here? place = { city, instanceType, walkthrough, combat }
function T.ShouldHide(place, settings)
    if place.combat and settings.hideInCombat == true then return true end
    if place.instanceType == "pvp" or place.instanceType == "arena" then return settings.hideInBattlegrounds == true end
    if place.instanceType == "party" or place.instanceType == "raid" then
        return settings.hideInDungeons == true and not place.walkthrough
    end
    return place.city == true and settings.hideInCities == true
end

-- How see-through a frame is, as a share of its own alpha.
-- state = { combat, mouseOver, tracker }: tracker is true for the tracker
-- itself (only it fades when you're not pointing at it).
function T.Alpha(state, settings)
    local a = 1
    if state.combat and settings.combatFade == true then a = math.min(a, T.COMBAT_ALPHA) end
    if state.tracker and settings.fadeWhenAway == true and not state.mouseOver then a = math.min(a, T.AWAY_ALPHA) end
    return a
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
    local map = C_Map and C_Map.GetBestMapForUnit and AetherGuide.Plain(C_Map.GetBestMapForUnit("player"))
    place.city = map ~= nil and T.CITIES[map] == true
    local guide = Engine:GetActiveGuide()
    place.walkthrough = guide ~= nil and guide.kind == "walkthrough"
    place.combat = T.InCombat()
    return place
end

-- Combat starts before InCombatLockdown says so: the events set T.inCombat.
function T.InCombat()
    return T.inCombat == true or (InCombatLockdown ~= nil and InCombatLockdown() == true)
end

local function Settings()
    return {
        hideInCombat = Engine:GetSetting("hideInCombat"),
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

-- Is the mouse over the tracker (its card, or the pill in compact mode)?
function T:MouseOverTracker()
    local f = _G.AetherGuideTrackerFrame
    if not (f and MouseIsOver) then return false end
    if f.IsVisible and f:IsVisible() and MouseIsOver(f) then return true end
    local pill = Engine.TrackerPill
    return pill ~= nil and pill.IsVisible ~= nil and pill:IsVisible() and MouseIsOver(pill) or false
end

-- Faded in combat or when you're not pointing at the tracker. The frame's
-- own alpha is kept and put back when nothing fades it.
function T:ApplyAlpha()
    local tracker = _G.AetherGuideTrackerFrame
    local settings = { combatFade = Engine:GetSetting("combatFade"), fadeWhenAway = Engine:GetSetting("fadeWhenAway") }
    local combat, over = T.InCombat(), self:MouseOverTracker()
    for _, f in ipairs(Frames()) do
        if f.SetAlpha then
            local share = T.Alpha({ combat = combat, mouseOver = over, tracker = f == tracker }, settings)
            if share < 1 then
                if not f.agAlpha then f.agAlpha = f:GetAlpha() or 1 end
                if f.agShare ~= share then f:SetAlpha(f.agAlpha * share) end
                f.agShare = share
            elseif f.agAlpha then
                f:SetAlpha(f.agAlpha)
                f.agAlpha, f.agShare = nil, nil
            end
        end
    end
end

-- Hidden here (or in combat): applied on top of whatever the player chose
-- (a tracker you hid yourself stays hidden).
T.hiddenHere = false
-- You showed the tracker yourself (/ag, the minimap button) where it would
-- hide: it stays until you leave the place.
T.shownByHand = false
function T:ShownByHand()
    if T.ShouldHide(self:Place(), Settings()) then
        T.shownByHand = true
        for _, f in ipairs(Frames()) do f.agHiddenHere = nil; if not f:IsShown() and f ~= _G.AetherGuideTrackerFrame then f:Show() end end
    end
end

function T:Apply()
    local hide = T.ShouldHide(self:Place(), Settings())
    if not hide then T.shownByHand = false end
    if hide and T.shownByHand then hide = false end
    for _, f in ipairs(Frames()) do
        if hide then
            if f:IsShown() then f.agHiddenHere = true; f:Hide() end
        elseif f.agHiddenHere then
            f.agHiddenHere = nil
            if not (AetherGuideDB and AetherGuideDB.hidden and f == _G.AetherGuideTrackerFrame) then f:Show() end
        end
    end
    self:ApplyAlpha()
    T.hiddenHere = hide
end

local events = AetherGuide:EventFrame("TrackerOptions")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
        "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("trackerOptions", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then T.inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then T.inCombat = false end
    T:Apply()
    -- The game says which map you're on a moment after the zone event: look again.
    if (event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA") and C_Timer and C_Timer.After then
        C_Timer.After(1, Engine:Guard("trackerOptions", function() T:Apply() end))
    end
end))
Engine:RegisterCallback("STEP_CHANGED", function() T:Apply() end)

-- Pointing at the tracker: checked a few times a second, only while
-- "Fade when not pointed at" is on.
Engine:RegisterNavigationTask("trackerFade", 0.2, function()
    return Engine:GetSetting("fadeWhenAway") or (_G.AetherGuideTrackerFrame and _G.AetherGuideTrackerFrame.agShare) and true or false
end, function() T:ApplyAlpha() end)
