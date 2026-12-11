-- AetherGuide/FocusMode.lua
-- Focus mode (6.0 #6080): hide everything but the next step while you play.
-- It goes further than minimal mode (Personal.lua), across the tracker, the
-- side panel and chat:
--   * the tracker: minimal mode (no lines under the step), no upcoming-step
--     chips, one upcoming step, and the extra lines (time to the step, pace,
--     spot pictures...) off;
--   * the side panel: hidden;
--   * chat: AetherGuide's tips and alerts held back (Chat helpers off);
--     answers to /ag commands you type still show.
-- Like lite mode it remembers what each setting was and puts back exactly
-- those when focus ends, unless you changed one yourself meanwhile. When it
-- ends it says how many chat tips it held back.
--   /ag focus            on or off
--   /ag focus <minutes>  on for that long
--   /ag focus step       on until the step you're on is done
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local FM = {}
E.FocusMode = FM

FM.MAX_MINUTES = 600

-- What focus sets, and to what.
FM.CHANGES = {
    minimalMode = true, trackerNoteLines = "none", trackerUpcoming = 1, trackerChips = false,
    sidePanel = false, chatHelpers = false,
    spotPictures = false, timeToStep = false, trackerTimeLeft = false, classTimeLine = false,
    paceNote = false, pacePanel = false,
}

local function Now() return (time and time()) or os.time() end
function FM:On() return E:GetSetting("focusMode") == true end

local function Saved()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.focusSaved) ~= "table" then AetherGuideDB.focusSaved = {} end
    return AetherGuideDB.focusSaved
end

-- The settings to change: { key = value } for those there are. Pure on
-- has (key -> bool) and get (key -> current value).
function FM.ToChange(has, get)
    local out = {}
    for key, value in pairs(FM.CHANGES) do
        if has(key) and get(key) ~= value then out[key] = value end
    end
    return out
end

-- What to put back when focus ends: { key = old value } for settings still
-- at the value focus gave them. Pure on saved and get.
function FM.ToRestore(saved, get)
    local out = {}
    for key, old in pairs(saved or {}) do
        if FM.CHANGES[key] ~= nil and get(key) == FM.CHANGES[key] then out[key] = old end
    end
    return out
end

local function Has(key) return E.GetSettingDef and E:GetSettingDef(key) ~= nil end
local function Get(key) return E:GetSetting(key) end

function FM:Apply()
    local saved, n = Saved(), 0
    for key, value in pairs(FM.ToChange(Has, Get)) do
        if saved[key] == nil then saved[key] = Get(key) end
        E:SetSetting(key, value, true)
        n = n + 1
    end
    local Q = E.QuietChat
    FM.heldFrom = Q and Q.dropped or 0
    return n
end

function FM:Restore()
    local saved = Saved()
    local n = 0
    for key, old in pairs(FM.ToRestore(saved, Get)) do
        E:SetSetting(key, old, true)
        n = n + 1
    end
    if type(AetherGuideDB) == "table" then
        AetherGuideDB.focusSaved, AetherGuideDB.focusUntil, AetherGuideDB.focusStep = nil, nil, nil
    end
    local Q = E.QuietChat
    local held = Q and FM.heldFrom and math.max(0, (Q.dropped or 0) - FM.heldFrom) or 0
    FM.heldFrom = nil
    return n, held
end

local function Redraw()
    local step, idx, guide = E:GetActiveStep()
    if guide then E:FireEvent("STEP_CHANGED", guide, step, idx) end
    if E.SidePanel and E.SidePanel.Refresh then E.SidePanel:Refresh() end
end

-- Focus's own messages always show, even with chat tips held back.
local function Say(text)
    local Q = E.QuietChat
    if Q and Q.Allow then Q:Allow(E.Print, E, text) else E:Print(text) end
end

local busy = false
local function Changed(on)
    if busy then return end
    busy = true
    local ok, err = pcall(function()
        if on then
            FM:Apply()
            Say(L["Focus mode on: only the step and the arrow. /ag focus ends it."])
        else
            local _, held = FM:Restore()
            if held > 0 then
                Say((L["Focus mode off. %d chat tips were held back while you focused."]):format(held))
            else
                Say(L["Focus mode off."])
            end
        end
    end)
    busy = false
    if not ok then E:ReportError("focus mode", err) end
    Redraw()
end

E:RegisterSetting({
    key = "focusMode", section = "display", default = false,
    label = L["Focus mode"],
    tooltip = L["Hide everything but the next step: minimal tracker, no side panel and no chat tips. Ending it puts back exactly what it changed. /ag focus, /ag focus 30 for half an hour, /ag focus step until the step is done."],
    onChange = Changed,
})

-- When it ends by itself: after the minutes you gave, or when the step's done.
function FM:Expired(now, stepKey)
    local db = type(AetherGuideDB) == "table" and AetherGuideDB or {}
    if tonumber(db.focusUntil) and (now or Now()) >= db.focusUntil then return true end
    if db.focusStep and stepKey and db.focusStep ~= stepKey then return true end
    return false
end

local function StepKey()
    local _, idx, guide = E:GetActiveStep()
    return guide and (tostring(guide.id) .. "#" .. tostring(idx)) or nil
end

local function CheckEnd()
    if FM:On() and FM:Expired(Now(), StepKey()) then E:SetSetting("focusMode", false) end
end

E:RegisterCallback("STEP_CHANGED", function()
    if type(AetherGuideDB) == "table" and AetherGuideDB.focusStep then CheckEnd() end
end)
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("focusMode", 10, function()
        return type(AetherGuideDB) == "table" and AetherGuideDB.focusUntil ~= nil
    end, CheckEnd)
end

E:RegisterSlash("focus", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    local minutes = tonumber(word)
    if word == "off" then
        if FM:On() then E:SetSetting("focusMode", false) else E:Print(L["Focus mode is off."]) end
        return
    end
    if minutes or word == "step" or word == "on" then
        if minutes and (minutes < 1 or minutes > FM.MAX_MINUTES) then
            E:Print((L["Pick between 1 and %d minutes."]):format(FM.MAX_MINUTES))
            return
        end
        if not FM:On() then E:SetSetting("focusMode", true) end
        if type(AetherGuideDB) == "table" then
            AetherGuideDB.focusUntil = minutes and (Now() + math.floor(minutes * 60)) or nil
            AetherGuideDB.focusStep = word == "step" and StepKey() or nil
        end
        if minutes then Say((L["Focus ends in %d min."]):format(minutes))
        elseif word == "step" then Say(L["Focus ends when this step is done."]) end
        return
    end
    E:SetSetting("focusMode", not FM:On())
end, L["hide everything but the next step: tracker, side panel and chat tips (/ag focus 30 for half an hour)"])
