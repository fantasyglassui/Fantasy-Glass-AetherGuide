-- AetherGuide/Lite.lua
-- Lite mode (roadmap 4.5 #99): one switch turns off every helper except the
-- tracker and the arrow: map pins and overlays, reminders, gear and bag
-- help, party and travel tips, the arrow's extras and the tracker's extra
-- lines. It remembers which helpers it turned off and turns exactly those
-- back on when you switch it off again, so your own choices are kept.
-- The tracker, the arrow, quest pickup and hand-in, accessibility and your
-- look are never touched. /ag lite switches it too. Safe mode
-- (SafeMode.lua) uses it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Lite = {}
Engine.Lite = Lite

-- Helpers are the on/off settings on these pages, and a few tracker lines.
Lite.SECTIONS = { quests = true, gear = true, travel = true, map = true, party = true, other = true }
Lite.DISPLAY_HELPERS = { trackerChips = true, spotPictures = true, timeToStep = true, trackerTimeLeft = true,
    classTimeLine = true, paceNote = true, pacePanel = true, levelScreenshots = true }
-- Never turned off: the arrow itself, and things that keep AetherGuide working.
Lite.KEEP = { liteMode = true, arrowShown = true, arrowItem = true, smoothArrow = true, arrowLocked = true,
    arrowOnly = true, deferCampaign = true, errorCatch = true, awayPause = true, questieFewerPins = true,
    tomtomWaypoint = true, matchFantasyGlass = true, hideInCutscenes = true, snapTracker = true, chatHelpers = true }

function Lite:On() return Engine:GetSetting("liteMode") == true end

-- Is this setting a helper lite mode turns off? Pure on the definition.
function Lite.IsHelper(def)
    if type(def) ~= "table" or type(def.key) ~= "string" or Lite.KEEP[def.key] then return false end
    if def.choices or type(def.default) ~= "boolean" then return false end
    if def.key:match("^t_") then return false end -- test rows
    if Lite.DISPLAY_HELPERS[def.key] then return true end
    return Lite.SECTIONS[Engine:GetSettingSection(def)] == true
end

local function Saved()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.liteOff) ~= "table" then AetherGuideDB.liteOff = {} end
    return AetherGuideDB.liteOff
end

-- Turn the helpers that are on off, and remember them. Returns how many.
function Lite:TurnOff()
    local saved, n = Saved(), 0
    for _, def in ipairs(Engine.settingDefs) do
        if Lite.IsHelper(def) and Engine:GetSetting(def.key) == true then
            saved[def.key] = true
            Engine:SetSetting(def.key, false, true) -- not one by one in /ag undo
            n = n + 1
        end
    end
    return n
end

-- Turn back on the helpers lite mode turned off. Returns how many.
function Lite:TurnBack()
    local saved, n = Saved(), 0
    for key in pairs(saved) do
        if Engine:GetSetting(key) == false then
            Engine:SetSetting(key, true, true)
            n = n + 1
        end
    end
    if AetherGuideDB then AetherGuideDB.liteOff = nil end
    return n
end

local function Say(text) AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

local busy = false
local function Changed(on)
    if busy then return end
    busy = true
    local ok, err = pcall(function()
        if on then
            Say((L["lite mode on: %d helpers turned off. Only the tracker and the arrow are left."]):format(Lite:TurnOff()))
        else
            Say((L["lite mode off: %d helpers turned back on."]):format(Lite:TurnBack()))
        end
    end)
    busy = false
    if not ok then Engine:ReportError("lite mode", err) end
end

Engine:RegisterSetting({
    key = "liteMode", section = "display", default = false,
    label = "Lite mode",
    tooltip = "Turns off every helper except the tracker and the arrow. Switching it off again turns back on exactly the helpers it turned off.",
    onChange = Changed,
})

Engine:RegisterSlash("lite", function()
    Engine:SetSetting("liteMode", not Lite:On())
end, L["turn every helper off except the tracker and arrow, or back on"])
