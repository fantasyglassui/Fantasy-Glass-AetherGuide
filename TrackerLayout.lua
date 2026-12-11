-- AetherGuide/TrackerLayout.lua
-- 5.0 #104: your tracker, your way.
--   * Size: the tracker's width (or the width you dragged it to).
--   * Layout: how many upcoming steps show as buttons (one, three or five).
--   * How much it shows: all the lines under the step, the first two or
--     none; the step's number and the quest's level before its name.
--   * Behaviour: fold down to the slim bar when you leave it alone for a
--     while (TrackerOptions.lua has fading, and hiding in combat and in
--     cities, battlegrounds, dungeons and raids).
--   * /ag tracker compact|standard|detailed sets several of these at once.
-- Everything applies at once, without a reload.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local TL = {}
E.TrackerLayout = TL

---------------------------------------------------------------------------
-- Pure helpers (tested)
---------------------------------------------------------------------------
-- The lines under the step to show: mode "all", "two" or "none".
-- Minimal mode (Personal.lua) shows none whatever the mode says.
-- keepCritical (a Hardcore character): the danger lines (lines.critical, set
-- by Engine:GetNoteLines) show whatever the mode says (6.0 final #35).
function TL.PickLines(lines, mode, minimal, keepCritical)
    local out = {}
    if type(lines) ~= "table" then return out end
    local crit = keepCritical and type(lines.critical) == "table" and lines.critical or {}
    if (minimal or mode == "none") and not next(crit) then return out end
    local most = (minimal or mode == "none") and 0 or (mode == "two" and 2 or #lines)
    for i = 1, #lines do
        if i <= most or crit[i] then out[#out + 1] = lines[i] end
    end
    return out
end

-- The step's title with its number and the quest's level before it:
-- "12. [14] The Fargodeep Mine". info = { index, level }, opts = { numbers, level }.
function TL.Title(title, info, opts)
    title = title or ""
    info, opts = info or {}, opts or {}
    if opts.level and tonumber(info.level) then title = ("[%d] %s"):format(tonumber(info.level), title) end
    if opts.numbers and tonumber(info.index) then title = ("%d. %s"):format(tonumber(info.index), title) end
    return title
end

-- Fold the tracker down? state = { idle = seconds, compact, mouseOver, shown }.
-- seconds = 0 means never.
function TL.ShouldCollapse(state, seconds)
    seconds = tonumber(seconds) or 0
    if seconds <= 0 or state.compact or state.mouseOver or state.shown == false then return false end
    return (tonumber(state.idle) or 0) >= seconds
end

-- Presets: several settings at once (/ag tracker <name>). scale is the
-- tracker's size (the Look settings' slider).
TL.PRESETS = {
    compact = { scale = 0.9, settings = { trackerWidth = 392, trackerUpcoming = 1, trackerChips = true,
        trackerNoteLines = "none", trackerStepNumbers = false, trackerQuestLevel = false,
        fadeWhenAway = true, trackerAutoCollapse = 60 } },
    standard = { scale = 1.0, settings = { trackerWidth = 392, trackerUpcoming = 3, trackerChips = true,
        trackerNoteLines = "all", trackerStepNumbers = false, trackerQuestLevel = false,
        fadeWhenAway = false, trackerAutoCollapse = 0, minimalMode = false } },
    detailed = { scale = 1.0, settings = { trackerWidth = 480, trackerUpcoming = 5, trackerChips = true,
        trackerNoteLines = "all", trackerStepNumbers = true, trackerQuestLevel = true,
        fadeWhenAway = false, trackerAutoCollapse = 0, minimalMode = false } },
}
TL.PRESET_ORDER = { "compact", "standard", "detailed" }

function TL.Preset(name)
    return TL.PRESETS[type(name) == "string" and name:lower() or ""]
end

---------------------------------------------------------------------------
-- Applying them
---------------------------------------------------------------------------
local function Redraw()
    if E.RedrawTracker then E.RedrawTracker() end
    if E.RefreshTrackerChips then E.RefreshTrackerChips() end
end

local function ApplyWidth(value)
    value = tonumber(value) or 0
    if value <= 0 or not AetherGuideDB then return end
    local h = type(AetherGuideDB.size) == "table" and tonumber(AetherGuideDB.size.h) or nil
    AetherGuideDB.size = { w = value, h = h or 200 }
    if E.ApplyCompactMode then E.ApplyCompactMode() end
    Redraw()
end

E:RegisterSetting({ key = "trackerWidth", section = "display", default = 0,
    label = L["Tracker width"],
    tooltip = L["How wide the tracker is. Drag its corner to pick your own width."],
    choices = { { value = 0, label = L["As you sized it"] }, { value = 392, label = L["Standard"] },
        { value = 480, label = L["Wide"] }, { value = 600, label = L["Extra wide"] } },
    onChange = ApplyWidth })

E:RegisterSetting({ key = "trackerUpcoming", section = "display", default = 3,
    label = L["Upcoming steps"],
    tooltip = L["How many of the next steps show as buttons above the tracker's buttons. A narrow tracker fits fewer."],
    choices = { { value = 1, label = "1" }, { value = 3, label = "3" }, { value = 5, label = "5" } },
    onChange = function() if E.RefreshTrackerChips then E.RefreshTrackerChips() end end })

E:RegisterSetting({ key = "trackerNoteLines", section = "display", default = "all",
    label = L["Lines under the step"],
    tooltip = L["The extra lines under the step's note: tips, warnings, pace and so on. The note itself always shows."],
    choices = { { value = "all", label = L["All"] }, { value = "two", label = L["First 2"] }, { value = "none", label = L["None"] } },
    onChange = Redraw })

E:RegisterSetting({ key = "trackerStepNumbers", section = "display", default = false,
    label = L["Show step numbers"],
    tooltip = L["Put the step's number in the route before its name."],
    onChange = Redraw })

E:RegisterSetting({ key = "trackerQuestLevel", section = "display", default = false,
    label = L["Show quest level"],
    tooltip = L["Put the quest's level before its name."],
    onChange = Redraw })

E:RegisterSetting({ key = "trackerAutoCollapse", section = "display", default = 0,
    label = L["Fold when left alone"],
    tooltip = L["Fold the tracker down to the slim bar when the step hasn't changed and you haven't pointed at it for a while. It opens again on the next step or when you point at it."],
    choices = { { value = 0, label = L["Never"] }, { value = 60, label = L["After 1 minute"] },
        { value = 180, label = L["After 3 minutes"] }, { value = 300, label = L["After 5 minutes"] } },
    onChange = function(v) if tonumber(v) == 0 then TL:Expand() end end })

-- What the tracker reads.
function TL:UpcomingCount()
    return tonumber(E:GetSetting("trackerUpcoming")) or 3
end

function TL:NoteLines(lines)
    local keep = E.KeepsCriticalAlerts and E:KeepsCriticalAlerts() or false
    return TL.PickLines(lines, E:GetSetting("trackerNoteLines"), E:GetSetting("minimalMode") == true, keep)
end

-- The pill's title, with the step number and quest level when they're on.
local setStep0 = E.SetTrackerStep
if type(setStep0) == "function" then
    E.SetTrackerStep = function(title, kind, action, ...)
        local numbers, level = E:GetSetting("trackerStepNumbers") == true, E:GetSetting("trackerQuestLevel") == true
        if action and action ~= "DONE" and (numbers or level) then
            local step, idx = E:GetActiveStep()
            local info = { index = idx }
            if level and step and step.questId and E.QuestLevel then info.level = E:QuestLevel(step.questId) end
            title = TL.Title(title, info, { numbers = numbers, level = level })
        end
        return setStep0(title, kind, action, ...)
    end
end

---------------------------------------------------------------------------
-- Folding down when left alone
---------------------------------------------------------------------------
TL.autoCollapsed = false
local lastActive = GetTime and GetTime() or 0

function TL:Expand()
    if not self.autoCollapsed then return end
    self.autoCollapsed = false
    if AetherGuideDB and AetherGuideDB.compact then
        AetherGuideDB.compact = false
        if E.ApplyCompactMode then E.ApplyCompactMode() end
    end
end

function TL:Check(now)
    local seconds = tonumber(E:GetSetting("trackerAutoCollapse")) or 0
    local compact = AetherGuideDB and AetherGuideDB.compact == true
    if self.autoCollapsed and not compact then self.autoCollapsed = false; lastActive = now end -- you opened it
    local TO = E.TrackerOptions
    local over = TO and TO.MouseOverTracker and TO:MouseOverTracker() or false
    if over then
        lastActive = now
        if self.autoCollapsed then self:Expand() end
        return
    end
    local f = _G.AetherGuideTrackerFrame
    local shown = f ~= nil and f.IsShown ~= nil and f:IsShown()
    if TL.ShouldCollapse({ idle = now - lastActive, compact = compact, mouseOver = over, shown = shown }, seconds) then
        AetherGuideDB.compact = true
        self.autoCollapsed = true
        if E.ApplyCompactMode then E.ApplyCompactMode() end
    end
end

E:RegisterCallback("STEP_CHANGED", function()
    lastActive = GetTime and GetTime() or 0
    TL:Expand()
end)

E:RegisterNavigationTask("trackerLayout", 0.5, function()
    return (tonumber(E:GetSetting("trackerAutoCollapse")) or 0) > 0 or TL.autoCollapsed and true or false
end, function() TL:Check(GetTime and GetTime() or 0) end)

---------------------------------------------------------------------------
-- /ag tracker [compact|standard|detailed]
---------------------------------------------------------------------------
function TL:ApplyPreset(name)
    local preset = TL.Preset(name)
    if not preset then return false end
    for key, value in pairs(preset.settings) do
        if E:GetSettingDef(key) then E:SetSetting(key, value) end
    end
    if preset.scale and E.SyncExternalGlassTheme then E:SyncExternalGlassTheme({ scale = preset.scale }) end
    if not (preset.settings.trackerAutoCollapse and preset.settings.trackerAutoCollapse > 0) then self:Expand() end
    Redraw()
    return true
end

local PRESET_HELP = {
    compact = L["compact: smaller, one upcoming step, no extra lines, fades and folds when left alone"],
    standard = L["standard: the usual tracker"],
    detailed = L["detailed: wider, five upcoming steps, step numbers and quest levels"],
}

E:RegisterSlash("tracker", function(rest)
    local word = (rest or ""):match("^%s*(%S*)"):lower()
    if word ~= "" then
        if TL:ApplyPreset(word) then
            E:Print((L["Tracker set to %s."]):format(word))
            return
        end
        E:Print((L["No tracker preset called %s."]):format(word))
    end
    E:Print(L["Tracker presets (/ag tracker <name>):"])
    for _, name in ipairs(TL.PRESET_ORDER) do E:Print("  " .. PRESET_HELP[name]) end
    E:Print(L["Each setting is under Tracker and display in /ag config."])
end, L["set the tracker's size, layout and how much it shows: compact, standard or detailed"])
