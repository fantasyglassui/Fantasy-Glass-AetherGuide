-- AetherGuide/Cutscenes.lua
-- Hide in cut scenes (roadmap 4.0): while an in-game cinematic or a movie
-- plays, every AetherGuide window steps aside (the tracker, the arrow, the
-- quest item and target buttons, any open AetherGuide window) and its sounds
-- and read-aloud steps wait. When the scene ends, what was shown comes back.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Cut = {}
Engine.Cutscenes = Cut
Cut.playing = false

-- AetherGuide's own top-level windows, by name; features can add theirs.
Cut.FRAME_NAMES = {
    "AetherGuideTrackerFrame", "AetherGuideArrowFrame", "AetherGuideArrowItemButton", "AetherGuideTargetButton",
    "AetherGuideRouteChoices", "AetherGuideDungeonFloorView", "AetherGuideGearOffer", "AetherGuideQuestTidy",
    "AetherGuideRouteEditor", "AetherGuideShareText", "AetherGuideImportDialog", "AetherGuideExportDialog",
    "AetherGuideInspectorDialog", "AetherGuideSettingsDialog", "AetherGuideMinimapArrow",
}
Cut.extra = {}
function Engine:RegisterCutsceneFrame(f)
    if f then Cut.extra[#Cut.extra + 1] = f end
end

Engine:RegisterSetting({
    key = "hideInCutscenes", section = "display", default = true,
    label = "Hide in cut scenes",
    tooltip = "Hide AetherGuide's windows, sounds and read-aloud steps while a cut scene or movie plays.",
})

local function Frames()
    local out = {}
    for _, name in ipairs(Cut.FRAME_NAMES) do
        local f = _G[name]
        if f then out[#out + 1] = f end
    end
    for _, f in ipairs(Cut.extra) do out[#out + 1] = f end
    return out
end

-- Protected (secure) frames can't be hidden in combat.
local function CanHide(f)
    if not (InCombatLockdown and InCombatLockdown()) then return true end
    return not (f.IsProtected and f:IsProtected())
end

function Cut:Start()
    if self.playing or Engine:GetSetting("hideInCutscenes") == false then return end
    self.playing = true
    for _, f in ipairs(Frames()) do
        if f.IsShown and f:IsShown() and CanHide(f) then
            f.agHiddenCutscene = true
            f:Hide()
        end
    end
end

function Cut:Stop()
    if not self.playing then return end
    self.playing = false
    for _, f in ipairs(Frames()) do
        if f.agHiddenCutscene then
            f.agHiddenCutscene = nil
            if CanHide(f) then f:Show() end
        end
    end
    -- Hidden in cities and the like stays hidden.
    if Engine.TrackerOptions and Engine.TrackerOptions.Apply then pcall(Engine.TrackerOptions.Apply, Engine.TrackerOptions) end
end

-- Sounds and speech ask this before they play.
function Engine:InCutscene() return Cut.playing end

local events = AetherGuide:EventFrame("Cutscenes")
for _, e in ipairs({ "CINEMATIC_START", "CINEMATIC_STOP", "PLAY_MOVIE", "STOP_MOVIE", "PLAYER_ENTERING_WORLD" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("cut scenes", function(_, event)
    if event == "CINEMATIC_START" or event == "PLAY_MOVIE" then
        Cut:Start()
    else
        Cut:Stop()
    end
end))
