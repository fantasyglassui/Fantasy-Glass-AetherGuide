-- AetherGuide/Danger.lua
-- Danger nearby: a line under the step (and a sound, if you want one) when
-- an elite or a much higher level enemy is close while you're near your
-- next step. Also shows the route's own warning for a step (step.warn).
--
-- Enemies are read from nameplates, so this sees what the game shows plates
-- for (enemy nameplates on; roughly 40 yards). Plates come and go with
-- NAME_PLATE_UNIT_ADDED / _REMOVED; while any enemy plate is up, they're
-- checked again every 1.5 seconds. Nothing runs inside dungeons and raids,
-- where everything is elite.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Danger = {}
Engine.Danger = Danger

Danger.NEAR_STEP = 150    -- yards: you're close to the step
Danger.LEVELS_ABOVE = 4   -- this many levels over you counts as much higher
Danger.ELITE_BELOW = 2    -- elites down to this many levels under you still count
Danger.SOUND_AGAIN = 60   -- seconds before the same enemy plays the sound again

Engine:RegisterSetting({
    key = "dangerNearby", section = "safety",
    label = "Warn about danger near the step",
    tooltip = "When an elite or a much higher level enemy is close while you're near your next step, say so under the step. Needs enemy nameplates on.",
    default = true,
    onChange = function() Danger:Refresh() end,
})
Engine:RegisterSetting({
    key = "dangerSound", section = "safety",
    label = "Sound for danger nearby",
    tooltip = "Play a warning sound when a new danger shows up near your step, or you reach a step the route warns about.",
    default = false,
})

local plates = {}   -- nameplate unit token -> true
Danger.plates = plates
Danger.threats = {} -- what's shown now: { { name, level, elite, guid }, ... }
local soundAt = {}  -- guid or step -> time the sound last played

local ELITE = { elite = true, rareelite = true, worldboss = true }

-- Is this enemy a danger to a player of this level? Pure, for tests.
-- info = { level, classification, hostile, dead, player }
function Danger.IsThreat(info, playerLevel)
    if type(info) ~= "table" or info.dead or info.player or not info.hostile then return false end
    local level = tonumber(info.level) or 0
    if level < 0 or info.classification == "worldboss" then return true end -- a skull: far above you
    if level == 0 then return false end
    playerLevel = tonumber(playerLevel) or 1
    if level >= playerLevel + Danger.LEVELS_ABOVE then return true end
    return ELITE[info.classification or ""] == true and level >= playerLevel - Danger.ELITE_BELOW
end

local function UnitInfo(unit)
    if not (UnitExists and AetherGuide.Plain(UnitExists(unit))) then return nil end
    local reaction = Engine.Plain(UnitReaction and UnitReaction(unit, "player"))
    return {
        name = Engine.Plain(UnitName and UnitName(unit)),
        guid = Engine.Plain(UnitGUID and UnitGUID(unit)),
        level = Engine.Plain(UnitLevel and UnitLevel(unit)),
        classification = Engine.Plain(UnitClassification and UnitClassification(unit)),
        hostile = (UnitCanAttack and AetherGuide.Plain(UnitCanAttack("player", unit))) and (reaction == nil or reaction <= 3) or false,
        dead = Engine.Plain(UnitIsDead and UnitIsDead(unit)),
        player = UnitIsPlayer and AetherGuide.Plain(UnitIsPlayer(unit)),
    }
end

local function InInstance()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    return inside and (kind == "party" or kind == "raid" or kind == "scenario")
end

local function Now() return GetTime and GetTime() or 0 end

local function PlayWarning(key)
    if not Engine:GetSetting("dangerSound") or not PlaySound then return end
    if Engine.InCutscene and Engine:InCutscene() then return end -- Cutscenes.lua
    local now = Now()
    if soundAt[key] and now - soundAt[key] < Danger.SOUND_AGAIN then return end
    soundAt[key] = now
    pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959)
end

-- Is the player close to the step in focus?
function Danger:NearStep(step)
    if not step then return false end
    local d = Engine:GetDistanceToStep(step)
    return d ~= nil and d <= (tonumber(step.radius) and math.max(Danger.NEAR_STEP, step.radius) or Danger.NEAR_STEP)
end

-- Look at the plates now and work out what to show.
function Danger:Scan()
    local threats = {}
    local step = Engine:GetActiveStep()
    if Engine:GetSetting("dangerNearby") and step and next(plates) and not InInstance() and self:NearStep(step) then
        local myLevel = UnitLevel and UnitLevel("player") or 1
        for unit in pairs(plates) do
            local info = UnitInfo(unit)
            if info and Danger.IsThreat(info, myLevel) then
                info.elite = ELITE[info.classification or ""] == true
                threats[#threats + 1] = info
            end
        end
        table.sort(threats, function(a, b)
            local la, lb = (a.level or 0) < 0 and 999 or a.level or 0, (b.level or 0) < 0 and 999 or b.level or 0
            if la ~= lb then return la > lb end
            return tostring(a.name) < tostring(b.name)
        end)
        for _, t in ipairs(threats) do
            if t.guid and not soundAt[t.guid] then PlayWarning(t.guid) break end
        end
    end
    self.threats = threats
    -- The route's own warning: sound once when you get near that step.
    if step and step.warn and Engine:GetSetting("dangerNearby") and self:NearStep(step) then
        PlayWarning(step)
    end
    return threats
end

local function Describe(t)
    local lvl = (tonumber(t.level) or 0) < 0 and "level ??" or ("level " .. tostring(t.level))
    return ("%s (%s%s)"):format(tostring(t.name or "enemy"), t.elite and "elite, " or "", lvl)
end

-- The route's own warning for a step (step.warn), or nil. This is the one
-- place it's shown: other features ask here and leave out what it already
-- says (the walkthrough's tips, a threat it already names). Not repeated when
-- the step's note already says it.
function Engine:GetStepWarning(step)
    if type(step) ~= "table" or type(step.warn) ~= "string" then return nil end
    local a=Engine.StudioDesk and Engine.StudioDesk.author
    local value=a and a.Warning(step,Engine.LOCALE) or step.warn
    local warn = value:gsub("^%s+", ""):gsub("%s+$", "")
    if warn == "" then return nil end
    local note = Engine.GetStepNote and Engine:GetStepNote(step) or step.note
    if type(note) == "string" and note:find(warn, 1, true) then return nil end
    return warn
end

-- The line under the step.
function Danger:NoteLine(step)
    local parts = {}
    local warn = Engine:GetStepWarning(step)
    if warn then
        parts[#parts + 1] = AetherGuide:ThemeText(L["|cffff6666Careful:|r "]) .. warn
    end
    local threats = {}
    -- An enemy the route's warning already names isn't listed again.
    for _, t in ipairs(self.threats) do
        if not (warn and t.name and warn:find(t.name, 1, true)) then threats[#threats + 1] = t end
    end
    if #threats > 0 and Engine:GetSetting("dangerNearby") then
        local names = { Describe(threats[1]) }
        if threats[2] then names[2] = Describe(threats[2]) end
        local more = #threats > 2 and (L[" and %d more"]):format(#threats - 2) or ""
        parts[#parts + 1] = AetherGuide:ThemeText(L["|cffff6666Danger nearby:|r "]) .. table.concat(names, ", ") .. more .. "."
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "\n")
end

Engine:RegisterNoteLine("danger", function(step) return Danger:NoteLine(step) end, 15)

---------------------------------------------------------------------------
-- Events: plates come and go; while any are up, look again now and then.
---------------------------------------------------------------------------
local events = AetherGuide:EventFrame("Danger")
Danger.frame = events
local elapsed = 0
local function Tick(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < 1.5 then return end
    elapsed = 0
    Danger:Scan()
end

function Danger:Refresh()
    local on = Engine:GetSetting("dangerNearby")
    if on then
        AetherGuide.SafeRegister(events, "NAME_PLATE_UNIT_ADDED")
        AetherGuide.SafeRegister(events, "NAME_PLATE_UNIT_REMOVED")
        -- Plates already up when this was turned on.
        if C_NamePlate and C_NamePlate.GetNamePlates then
            local ok, list = pcall(C_NamePlate.GetNamePlates)
            for _, plate in ipairs(ok and list or {}) do
                local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
                if unit then plates[unit] = true end
            end
        end
    else
        if events.UnregisterEvent then
            events:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
            events:UnregisterEvent("NAME_PLATE_UNIT_REMOVED")
        end
        for k in pairs(plates) do plates[k] = nil end
    end
    -- Only tick while there are plates to look at.
    events:SetScript("OnUpdate", (on and next(plates)) and Tick or nil)
    self:Scan()
end

events:SetScript("OnEvent", Engine:Guard("danger", function(_, event, unit)
    unit = Engine.Plain(unit) -- a secret unit token can't be used: skip it
    if event == "NAME_PLATE_UNIT_ADDED" and unit then
        plates[unit] = true
    elseif event == "NAME_PLATE_UNIT_REMOVED" and unit then
        plates[unit] = nil
    end
    if next(plates) and Engine:GetSetting("dangerNearby") then
        -- Many plates can arrive at once: look at them all a moment later.
        elapsed = math.max(elapsed, 1.2)
        events:SetScript("OnUpdate", Tick)
    else
        events:SetScript("OnUpdate", nil)
        if #Danger.threats > 0 then Danger:Scan() end
    end
end))

Engine:RegisterCallback("ENGINE_READY", function() Danger:Refresh() end)
Engine:RegisterCallback("STEP_CHANGED", function() Danger:Scan() end)
