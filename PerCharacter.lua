-- AetherGuide/PerCharacter.lua
-- A guide per character (roadmap #89).
--
-- What each character keeps for itself (AetherGuideCharDB, WoW's
-- SavedVariablesPerCharacter): the guide it's on (activeGuideId), its step
-- (stepIndex), its place in every guide (guideProgress), skipped steps and
-- what they dropped (skippedSteps, skipGroups), route choices (routeChoices)
-- and the place on each route path (pathProgress),
-- dismissed suggestions, travel spots and gear it turned down.
-- What the account shares (AetherGuideDB): settings, the tracker's look and
-- position, and guides you imported or recorded (the guides themselves, not
-- anyone's place in them).
--
-- This file stamps the character's data with its name and realm. When the
-- data was made by a different character (a WTF folder copied to a new alt),
-- the place in the route is someone else's: AetherGuide then offers to find
-- this character's own starting point (StartAnywhere.lua) instead of trusting it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

-- Fields that belong to one character. Anything here must never be read from
-- or written to AetherGuideDB.
Engine.PER_CHARACTER_FIELDS = {
    "activeGuideId", "stepIndex", "guideProgress", "skippedSteps", "skipGroups",
    "routeChoices", "pathProgress", "choiceProgress", "developmentSaveSchema", "dismissedZonePrompts", "levelStopsDismissed", "startOffer",
    "travel", "gearDismissed", "walkthroughRuns", "walkthroughReturn", "repeatLaps", "ownSettingsOn", "ownSettings", "splits",
    "guideSeen", -- SavedData.lua
    "talentSpec",
}

function Engine:CharacterKey()
    local name = UnitName and UnitName("player")
    if not name or name == "" then return nil end
    local realm = GetRealmName and GetRealmName() or ""
    return name .. "-" .. (realm or "")
end

-- Called when the engine is ready: notes whether this character is new to
-- AetherGuide (no guide saved) or its saved place came from another character.
Engine.charDataFresh = false
Engine.charDataFromElsewhere = false

local events = AetherGuide:EventFrame("PerCharacter")
AetherGuide.SafeRegister(events, "ADDON_LOADED")
events:SetScript("OnEvent", Engine:Guard("per character", function(_, event, name)
    if name ~= ADDON_NAME then return end
    -- Saved variables are in place now; Core may or may not have filled in
    -- defaults yet, so only look at what was saved.
    local cdb = AetherGuideCharDB
    Engine.charDataFromElsewhere = false
    Engine.charDataFresh = not (type(cdb) == "table" and cdb.activeGuideId)
end))

Engine:RegisterCallback("ENGINE_READY", function()
    local cdb = AetherGuideCharDB
    if not cdb then return end
    local me = Engine:CharacterKey()
    if not me then return end
    if cdb.owner and cdb.owner ~= me and not Engine.charDataFresh then
        Engine.charDataFromElsewhere = true
    end
    cdb.owner = me
end)
